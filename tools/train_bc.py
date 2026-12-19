#!/usr/bin/env python3
"""BC 冷启动训练（schema 1，2026-11-20）。

输入：tools/export_bc.gd 产出的 JSONL / JSONL.GZ 分片。
输出：PyTorch checkpoint + 指标 JSON。

用法（在有 PyTorch 的机器上）：
  python tools/train_bc.py --data "data/bc/run_20261120/*.jsonl.gz" \
      --max-rows 80000 --epochs 12 --batch 256 --out data/bc/bc_model.pt

注意：
- 按 seed 划分训练/验证，同一局的所有决策不会跨集。
- 观测/动作特征已经是 DecisionInterface schema 1 的定长数组。
- 只做 Top-1 行为克隆；胜负辅助头只作为正则。
"""
from __future__ import annotations

import argparse
import glob
import gzip
import json
import os
import random
import struct
import time
import zlib
from typing import Iterable

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset, WeightedRandomSampler

# schema 2（2026-11-25）：卡面向量 24 → 40（+16 特征哈希桶）。
# global 743 → 1063（已揭示手牌/待命块也按 CARD_DIM 增长）；board 656 → 1024。
# 2026-11-26：末尾追加 8 位卡组身份 v2（azir/evelynn/vex + 5 余量）→ 1071。
# 2026-12-09：末尾追加 20 维信念特征（对手手牌后验摘要）→ 1091。
# 旧 1063/1071 维数据/权重仍可用：右侧补零 / 前 1071 维逐位不变。
# 注意：BC 数据只有导出时 BELIEF_FEATURES=1 才带新特征；旧数据训练时该块恒 0。
BASE_GLOBAL_DIM = 1071   # 旧策略权重的观测前缀（不含信念特征块）
GLOBAL_DIM = 1091  # 32 基础 + 16 卡组身份 + 64 v2 公开 + 951 v3 公共 + 8 卡组身份 v2 + 20 信念
MAX_HAND = 12
CARD_DIM = 40
BF_SLOTS = 3
BOARD_FEAT_DIM = 1024
BOARD_MASK_DIM = 23
HISTORY_LEN = 8
ACTION_DIM = 58   # schema 2：动作特征 18 + 卡面 40
MAX_OPTIONS = 32
EXPECT_SCHEMA = 2   # DecisionInterface.SCHEMA；与 hand 宽度一起做数据门


GCPF_MAGIC = b"GCPF"


def _iter_gcpf_lines(path: str):
    """读 Godot FileAccess.open_compressed 写出的 GCPF 容器（*.jsonl.gz）。

    格式：magic(4) + mode(u32) + block_size(u32) + total(u32)
          + block_count 个 u32 压缩块长度 + 逐块压缩数据。
    mode: 1=DEFLATE(zlib), 3=GZIP。逐块解压，避免整文件进内存。
    """
    with open(path, "rb") as f:
        head = f.read(16)
        if head[:4] != GCPF_MAGIC:
            raise SystemExit(f"不是 GCPF 文件：{path}")
        mode, block_size, total = struct.unpack("<III", head[4:16])
        block_count = total // block_size + 1
        sizes = struct.unpack(f"<{block_count}I", f.read(block_count * 4))
        remaining = total
        buf = b""
        for sz in sizes:
            if remaining <= 0:
                break
            raw = f.read(sz)
            if not sz:
                continue
            if mode == 3:
                dec = zlib.decompress(raw, 16 + zlib.MAX_WBITS)
            elif mode == 1:
                try:
                    dec = zlib.decompress(raw)
                except zlib.error:
                    dec = zlib.decompress(raw, -zlib.MAX_WBITS)
            else:
                raise SystemExit(f"不支持的 GCPF 压缩模式 {mode}：{path}")
            dec = dec[:remaining]
            remaining -= len(dec)
            buf += dec
            while True:
                i = buf.find(b"\n")
                if i < 0:
                    break
                yield buf[:i].decode("utf-8").rstrip("\r")
                buf = buf[i + 1:]
        if buf:
            yield buf.decode("utf-8").rstrip("\r")


def iter_lines(path: str):
    with open(path, "rb") as probe:
        magic = probe.read(4)
    if magic == GCPF_MAGIC:
        yield from _iter_gcpf_lines(path)
    elif path.endswith(".gz"):
        with gzip.open(path, "rt", encoding="utf-8") as f:
            yield from f
    else:
        with open(path, "r", encoding="utf-8") as f:
            yield from f


def iter_rows(paths: Iterable[str], max_rows: int, max_per_shard: int = 0,
              path_caps: dict | None = None):
    # max_rows <= 0 = 不限行数（旧实现会在这里立即 return，读不到任何行）。
    limit = int(max_rows) if max_rows and max_rows > 0 else 0
    n = 0
    for p in paths:
        seen = 0
        cap = path_caps.get(p, max_per_shard) if path_caps else max_per_shard
        for line in iter_lines(p):
            line = line.strip()
            if not line:
                continue
            if limit and n >= limit:
                return
            if cap and seen >= cap:
                break
            seen += 1
            try:
                o = json.loads(line)
            except json.JSONDecodeError:
                continue
            if "obs" not in o or "opts" not in o or "chosen" not in o:
                continue
            yield o
            n += 1


def _write_metrics(path: str, metrics: dict) -> None:
    """原子写指标：训练中每 epoch 落盘，监控端不会读到半截 JSON。"""
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(metrics, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)


def _vec(src, dim: int, dtype) -> np.ndarray:
    """定长向量：超长截断，短了补 0。"""
    a = np.asarray(src, dtype=dtype).reshape(-1)[:dim]
    if a.size == dim:
        return a
    b = np.zeros(dim, dtype=dtype)
    b[: a.size] = a
    return b


def load_rows(paths: list[str], max_rows: int, max_per_shard: int = 0,
              path_caps: dict | None = None) -> dict[str, np.ndarray]:
    """流式读入：按 max_rows 预分配连续数组，避免 list→stack 的 2x 峰值。

    旧实现先用 Python list 收每行的 numpy，最后 np.stack；峰值是数据量的 2 倍。
    预分配后 150 万行约 29GB（旧实现要 ~58GB），64GB 机器可以吃更大样本。
    `--max-rows 0` = 不限行数：从 256k 起步翻倍扩容，不会读不到行或越界。
    """
    limit = int(max_rows) if max_rows and max_rows > 0 else 0
    caps = limit if limit else 262144

    def _alloc(cap: int) -> dict[str, np.ndarray]:
        return {
            "global": np.empty((cap, GLOBAL_DIM), np.float32),
            "hand": np.empty((cap, MAX_HAND * CARD_DIM), np.float32),
            "hand_mask": np.empty((cap, MAX_HAND), np.uint8),
            "board": np.empty((cap, BF_SLOTS * BOARD_FEAT_DIM), np.float32),
            "board_mask": np.empty((cap, BF_SLOTS * BOARD_MASK_DIM), np.uint8),
            "history": np.empty((cap, HISTORY_LEN * ACTION_DIM), np.float32),
            "opts": np.empty((cap, MAX_OPTIONS * ACTION_DIM), np.float32),
            "mask": np.empty((cap, MAX_OPTIONS), np.uint8),
            "chosen": np.empty(cap, np.int64),
            "win": np.empty(cap, np.float32),
            "seed": np.empty(cap, np.int64),
            "atype": np.empty(cap, dtype=object),
            "actor": np.empty(cap, dtype=object),
        }

    cols = _alloc(caps)
    n = 0
    dropped = 0
    dropped_schema = 0
    for o in iter_rows(paths, max_rows, max_per_shard, path_caps):
        if n >= caps:
            # 只在 max_rows=0（不限）时发生；按 2 倍扩容，摊还成本 O(1)。
            new_cap = caps * 2
            grown = _alloc(new_cap)
            for k, arr in cols.items():
                grown[k][:n] = arr[:n]
            cols = grown
            caps = new_cap
        opt = o["opts"]
        mask = _vec(opt["mask"], MAX_OPTIONS, np.uint8)
        chosen = int(o["chosen"])
        # 丢掉 chosen 落在 mask 外/没有合法选项的行；否则 -1e9 的 masked logit
        # 会把 CE 放大到百万级，训练数值直接失控。
        if not (0 <= chosen < MAX_OPTIONS) or mask[chosen] != 1 or int(mask.sum()) == 0:
            dropped += 1
            continue
        obs = o["obs"]
        # schema 门：schema 1（hand=288）与 schema 2（hand=480）的卡面宽度不同，
        # _vec 的「短了补 0」会把旧分片静默混进来训成噪声，这里直接丢弃并计数。
        obs_schema = int(o.get("schema", 0) or 0)
        if obs_schema and obs_schema != EXPECT_SCHEMA:
            dropped_schema += 1
            continue
        if len(obs.get("hand") or ()) != MAX_HAND * CARD_DIM:
            dropped_schema += 1
            continue
        cols["global"][n] = _vec(obs["global"], GLOBAL_DIM, np.float32)
        cols["hand"][n] = _vec(obs["hand"], MAX_HAND * CARD_DIM, np.float32)
        cols["hand_mask"][n] = _vec(obs["hand_mask"], MAX_HAND, np.uint8)
        cols["board"][n] = _vec(obs["board"], BF_SLOTS * BOARD_FEAT_DIM, np.float32)
        cols["board_mask"][n] = _vec(obs["board_mask"], BF_SLOTS * BOARD_MASK_DIM, np.uint8)
        cols["history"][n] = _vec(obs["history"], HISTORY_LEN * ACTION_DIM, np.float32)
        cols["opts"][n] = _vec(opt["features"], MAX_OPTIONS * ACTION_DIM, np.float32)
        cols["mask"][n] = mask
        cols["chosen"][n] = chosen
        cols["win"][n] = float(o.get("win", 0))
        cols["seed"][n] = int(o.get("seed", 0))
        cols["atype"][n] = str(o.get("chosen_type", "") or "?")
        # 决策方传奇 id：用于 --focus-actors 过采样（主要训练指定卡组）。
        cols["actor"][n] = str(o.get("actor", "") or "")
        n += 1
    if n == 0:
        raise SystemExit("没有读到有效 BC 行；检查 --data / --max-rows")
    if dropped:
        print(f"drop_invalid_rows={dropped}")
    if dropped_schema:
        print(f"drop_schema_mismatch_rows={dropped_schema}"
              f"（只接受 schema {EXPECT_SCHEMA}，hand={MAX_HAND * CARD_DIM}）")
    # 视图保留预分配/扩容的尾部（未用尾部不释放）；精确给 max_rows 时可忽略。
    return {k: v[:n] for k, v in cols.items()}


class BCDataset(Dataset):
    def __init__(self, d: dict[str, np.ndarray], idx: np.ndarray):
        self.d = d
        self.idx = idx

    def __len__(self):
        return len(self.idx)

    def __getitem__(self, j):
        i = self.idx[j]
        return (
            torch.from_numpy(self.d["global"][i]),
            torch.from_numpy(self.d["hand"][i]),
            torch.from_numpy(self.d["hand_mask"][i]),
            torch.from_numpy(self.d["board"][i]),
            torch.from_numpy(self.d["board_mask"][i]),
            torch.from_numpy(self.d["history"][i]),
            torch.from_numpy(self.d["opts"][i]),
            torch.from_numpy(self.d["mask"][i]),
            int(self.d["chosen"][i]),
            float(self.d["win"][i]),
            str(self.d["atype"][i]),
        )


class BCModel(nn.Module):
    def __init__(self, state_dim=256, board_dim=256, score_hidden=128, act_dim=64):
        super().__init__()
        self.cfg = {"state_dim": state_dim, "board_dim": board_dim,
                    "score_hidden": score_hidden, "act_dim": act_dim}
        self.g = nn.Sequential(nn.Linear(GLOBAL_DIM, 64), nn.ReLU())
        self.h = nn.Sequential(nn.Linear(MAX_HAND * CARD_DIM + MAX_HAND, 128), nn.ReLU())
        self.b = nn.Sequential(nn.Linear(BF_SLOTS * BOARD_FEAT_DIM + BF_SLOTS * BOARD_MASK_DIM, board_dim),
                               nn.ReLU())
        self.hist = nn.Sequential(nn.Linear(HISTORY_LEN * ACTION_DIM, 128), nn.ReLU())
        self.state = nn.Sequential(nn.Linear(64 + 128 + board_dim + 128, state_dim),
                                   nn.ReLU(), nn.LayerNorm(state_dim))
        self.act = nn.Sequential(nn.Linear(ACTION_DIM, act_dim), nn.ReLU())
        self.score = nn.Sequential(nn.Linear(state_dim + act_dim, score_hidden),
                                   nn.ReLU(), nn.Linear(score_hidden, 1))
        self.win = nn.Linear(state_dim, 1)

    def encode(self, g, h, hm, b, bm, hist):
        """状态编码（BC / PPO 共用的 backbone 出口）。"""
        # 旧 checkpoint（32/48/112 维）兼容：新协议会送 GLOBAL_DIM 维，
        # 权重第一层更小时截断，旧模型继续可用。
        g = g[:, :self.g[0].in_features]
        s = torch.cat([self.g(g), self.h(torch.cat([h, hm.float()], 1)),
                       self.b(torch.cat([b, bm.float()], 1)), self.hist(hist)], 1)
        return self.state(s)

    def score_options(self, s, opts):
        opts = opts.view(opts.size(0), MAX_OPTIONS, ACTION_DIM)
        a = self.act(opts)                      # B,32,64
        s2 = s.unsqueeze(1).expand(-1, a.size(1), -1)
        return self.score(torch.cat([s2, a], -1)).squeeze(-1)

    def forward(self, g, h, hm, b, bm, hist, opts, mask):
        s = self.encode(g, h, hm, b, bm, hist)
        opts = opts.view(opts.size(0), MAX_OPTIONS, ACTION_DIM)
        a = self.act(opts)                      # B,32,64
        s2 = s.unsqueeze(1).expand(-1, a.size(1), -1)
        logits = self.score(torch.cat([s2, a], -1)).squeeze(-1)
        logits = logits.masked_fill(mask == 0, -1e9)
        return logits, self.win(s).squeeze(-1)


def _tally_by_type(acc: dict[str, list[int]], hit, atype) -> None:
    """按动作类型累计 Top-1（play/move/gear/end/...）。"""
    for h, t in zip(hit.tolist(), atype):
        slot = acc.setdefault(str(t), [0, 0])
        slot[0] += int(h)
        slot[1] += 1


def _print_by_type(acc: dict[str, list[int]]) -> None:
    for t, (c, n) in sorted(acc.items()):
        print(f"  top1[{t}]={c / max(1, n):.4f} ({c}/{n})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True, help="glob，例如 data/bc/run_*/*.jsonl.gz")
    ap.add_argument("--exclude", default="",
                    help="排除文件名包含该子串的分片，例如 p4_ 作为留出对位")
    ap.add_argument("--max-rows", type=int, default=80000)
    ap.add_argument("--max-per-shard", default="0",
                    help="每个分片最多读多少行；传逗号列表时按 --data 的 glob 顺序分别封顶"
                         "（如 600,1200,1200：标准/新卡/狂野）")
    ap.add_argument("--shuffle-files", action="store_true",
                    help="按固定种子打乱分片顺序")
    ap.add_argument("--epochs", type=int, default=12)
    ap.add_argument("--batch", type=int, default=256)
    ap.add_argument("--lr", type=float, default=1e-3)
    ap.add_argument("--val-ratio", type=float, default=0.1)
    ap.add_argument("--out", default="data/bc/bc_model.pt")
    ap.add_argument("--checkpoint", default="", help="eval-only 时加载的权重")
    ap.add_argument("--eval-only", action="store_true")
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    # 容量：GPU 上可以加宽；导出后 BCPolicy 按 JSON 里的层形状自动适配。
    ap.add_argument("--state-dim", type=int, default=256)
    ap.add_argument("--board-dim", type=int, default=256)
    ap.add_argument("--score-hidden", type=int, default=128)
    ap.add_argument("--act-dim", type=int, default=64)
    ap.add_argument("--lr-sched", choices=["none", "cos"], default="none")
    # 实验环境包含全部卡组，但主要训练这几套：按 actor（传奇 id）对训练样本过采样。
    ap.add_argument("--focus-actors", default="",
                    help="逗号分隔的传奇 id，例如 ven-192-166,rad-173-167")
    ap.add_argument("--focus-weight", type=float, default=2.0,
                    help="focus 样本的过采样权重（默认 2.0）")
    args = ap.parse_args()

    patterns = args.data.split(",")
    cap_vals = [int(x) for x in str(args.max_per_shard).split(",") if str(x).strip()]
    path_caps: dict[str, int] = {}
    for gi, g in enumerate(patterns):
        cap = cap_vals[gi] if gi < len(cap_vals) else (cap_vals[-1] if cap_vals else 0)
        for p in glob.glob(g):
            path_caps[p] = cap
    paths = sorted(path_caps)
    if args.exclude:
        paths = [p for p in paths if args.exclude not in os.path.basename(p)]
        path_caps = {p: c for p, c in path_caps.items() if args.exclude not in os.path.basename(p)}
    if args.shuffle_files:
        random.Random(42).shuffle(paths)
    if not paths:
        raise SystemExit(f"没有匹配到文件：{args.data}")
    print(f"shards={len(paths)} device={args.device}")
    mpath = os.path.splitext(args.out)[0] + "_metrics.json"
    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    # 数据加载可能要几分钟（150 万行约 29GB）；先落一个 loading 状态，
    # 监控端能立刻显示「BC 训练中 / 预计计算中」，不会误判成上一次的旧结果。
    _write_metrics(mpath, {"state": "loading", "rows": 0, "train_rows": 0,
                           "val_rows": 0, "epochs_planned": int(args.epochs),
                           "updated_at": time.time(), "epochs": []})
    data = load_rows(paths, args.max_rows, 0, path_caps)
    print(f"rows={len(data['chosen'])} seeds={len(set(data['seed'].tolist()))}")

    seeds = np.unique(data["seed"])
    rng = np.random.default_rng(42)
    rng.shuffle(seeds)
    n_val = max(1, int(len(seeds) * args.val_ratio))
    val_seeds = set(seeds[:n_val].tolist())
    is_val = np.array([int(s) in val_seeds for s in data["seed"]])
    train_idx = np.where(~is_val)[0]
    val_idx = np.where(is_val)[0]
    print(f"train_rows={len(train_idx)} val_rows={len(val_idx)} val_seeds={sorted(val_seeds)[:5]}")

    train_ds = BCDataset(data, train_idx)
    val_ds = BCDataset(data, val_idx)
    focus_set = {s.strip() for s in str(args.focus_actors).split(",") if s.strip()}
    if focus_set:
        actors = data["actor"]
        hit = np.array([str(actors[i]) in focus_set for i in range(len(actors))], dtype=bool)
        weights = np.ones(len(actors), dtype=np.float64)
        weights[hit] = max(0.01, float(args.focus_weight))
        sampler = WeightedRandomSampler(
            torch.as_tensor(weights[train_idx], dtype=torch.double),
            num_samples=len(train_idx), replacement=True)
        train_dl = DataLoader(train_ds, batch_size=args.batch, sampler=sampler, num_workers=0)
        print(f"focus_actors={sorted(focus_set)} focus_train_rows="
              f"{int(hit[train_idx].sum())}/{len(train_idx)} weight={args.focus_weight}")
    else:
        train_dl = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_dl = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    if args.eval_only:
        ckpt = torch.load(args.checkpoint or args.out, map_location=args.device)
        model = BCModel(**ckpt.get("cfg", {})).to(args.device)
        model.load_state_dict(ckpt["model"])
        model.eval()
        ds = BCDataset(data, np.arange(len(data["chosen"])))
        dl = DataLoader(ds, batch_size=args.batch, shuffle=False, num_workers=0)
        correct, total = 0, 0
        hit_by_type: dict[str, list[int]] = {}
        with torch.no_grad():
            for g, h, hm, b, bm, hist, opts, mask, chosen, win, atype in dl:
                g, h, hm, b, bm, hist, opts, mask, chosen, win = (
                    g.to(args.device), h.to(args.device), hm.to(args.device),
                    b.to(args.device), bm.to(args.device), hist.to(args.device),
                    opts.to(args.device), mask.to(args.device), chosen.to(args.device),
                    win.to(args.device))
                logits, _ = model(g, h, hm, b, bm, hist, opts, mask)
                hit = (logits.argmax(-1) == chosen)
                correct += int(hit.sum().item())
                total += len(chosen)
                _tally_by_type(hit_by_type, hit, atype)
        print(f"EVAL rows={total} top1={correct / max(1, total):.4f}")
        _print_by_type(hit_by_type)
        return
    model = BCModel(args.state_dim, args.board_dim, args.score_hidden,
                    args.act_dim).to(args.device)
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    sched = (torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs)
             if args.lr_sched == "cos" else None)

    best_acc = 0.0
    metrics = {"state": "running",
               "rows": int(len(data["chosen"])), "train_rows": int(len(train_idx)),
               "val_rows": int(len(val_idx)), "epochs_planned": int(args.epochs),
               "updated_at": time.time(), "epochs": []}
    # epoch 0 先落盘：监控端能立刻看到「BC 已开始」，不会误以为是上一次的旧结果。
    _write_metrics(mpath, metrics)

    for ep in range(1, args.epochs + 1):
        t_ep = time.time()
        model.train()
        tot, n = 0.0, 0
        for g, h, hm, b, bm, hist, opts, mask, chosen, win, atype in train_dl:
            g, h, hm, b, bm, hist, opts, mask, chosen, win = (
                g.to(args.device), h.to(args.device), hm.to(args.device),
                b.to(args.device), bm.to(args.device), hist.to(args.device),
                opts.to(args.device), mask.to(args.device), chosen.to(args.device),
                win.to(args.device))
            logits, win_logit = model(g, h, hm, b, bm, hist, opts, mask)
            loss = F.cross_entropy(logits, chosen) + 0.1 * F.binary_cross_entropy_with_logits(
                win_logit, win)
            opt.zero_grad()
            loss.backward()
            opt.step()
            tot += float(loss.item()) * len(chosen)
            n += len(chosen)
        model.eval()
        correct, total, vloss = 0, 0, 0.0
        hit_by_type: dict[str, list[int]] = {}
        with torch.no_grad():
            for g, h, hm, b, bm, hist, opts, mask, chosen, win, atype in val_dl:
                g, h, hm, b, bm, hist, opts, mask, chosen, win = (
                    g.to(args.device), h.to(args.device), hm.to(args.device),
                    b.to(args.device), bm.to(args.device), hist.to(args.device),
                    opts.to(args.device), mask.to(args.device), chosen.to(args.device),
                    win.to(args.device))
                logits, win_logit = model(g, h, hm, b, bm, hist, opts, mask)
                vloss += float(F.cross_entropy(logits, chosen).item()) * len(chosen)
                hit = (logits.argmax(-1) == chosen)
                correct += int(hit.sum().item())
                total += len(chosen)
                _tally_by_type(hit_by_type, hit, atype)
        by_type = {t: {"correct": c, "total": n, "top1": c / max(1, n)}
                   for t, (c, n) in sorted(hit_by_type.items())}
        train_loss = tot / max(1, n)
        val_loss = vloss / max(1, total)
        val_acc = correct / max(1, total)
        metrics["epochs"].append({"epoch": ep, "train_loss": train_loss,
                                  "val_loss": val_loss, "val_top1": val_acc,
                                  "seconds": round(time.time() - t_ep, 2),
                                  "val_top1_by_type": by_type})
        print(f"epoch {ep:2d} train_loss={train_loss:.4f} val_loss={val_loss:.4f} "
              f"val_top1={val_acc:.4f}")
        _print_by_type(hit_by_type)
        if val_acc >= best_acc:
            best_acc = val_acc
            os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
            torch.save({"model": model.state_dict(), "args": vars(args),
                        "cfg": model.cfg, "best_val_top1": best_acc}, args.out)
        if sched is not None:
            sched.step()
        # 每 epoch 原子写一次指标，监控端能看到实时进度（不必等训练结束）。
        metrics["best_val_top1"] = best_acc
        metrics["updated_at"] = time.time()
        _write_metrics(mpath, metrics)

    metrics["best_val_top1"] = best_acc
    metrics["state"] = "done"
    metrics["updated_at"] = time.time()
    _write_metrics(mpath, metrics)
    print(f"saved {args.out} best_val_top1={best_acc:.4f} metrics={mpath}")


if __name__ == "__main__":
    main()