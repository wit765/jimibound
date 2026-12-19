#!/usr/bin/env python3
"""Stage 3 信念模型：公共信息 → 对手手牌多标签预测（2026-12-08）。

输入由 tools/export_bc.gd --belief=1 采出的 JSONL/GCPF 行：
  obs.global = DecisionInterface.observe 的公共特征（对手手牌身份已遮蔽）
  opp_hand   = 该决策方对手的真实手牌（仅训练标签，绝不进输入）

输出：
  data/belief/belief_model_20261208.pt / .json
用法：
  python tools/train_belief.py --data "data/belief/shard_*.jsonl.gz" \
      --epochs 8 --batch 256 --out data/belief/belief_model_20261208.pt
"""
from __future__ import annotations

import argparse
import gc
import glob
import json
import os
import random
import sys
import time
from typing import Iterable

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, Dataset

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_bc import iter_lines  # 复用 GCPF/GZIP/JSONL 读取

GLOBAL_DIM = 1071
VOCAB_FILE = "data/cards.json"


def load_vocab() -> list[str]:
    with open(VOCAB_FILE, encoding="utf-8") as f:
        data = json.load(f)
    cards = data if isinstance(data, list) else data.get("cards", [])
    ids = sorted({str(c.get("id", "")) for c in cards if isinstance(c, dict) and c.get("id")})
    return ids


class BeliefDataset(Dataset):
    def __init__(self, rows: list[dict], vocab: dict[str, int]):
        self.x = np.zeros((len(rows), GLOBAL_DIM), dtype=np.float32)
        self.y = np.zeros((len(rows), len(vocab)), dtype=np.float32)
        for i, r in enumerate(rows):
            src = r.get("global")
            if src is None:
                src = r.get("obs", {}).get("global", [])
            g = np.asarray(src, dtype=np.float32).reshape(-1)
            n = min(GLOBAL_DIM, g.size)
            self.x[i, :n] = g[:n]
            # 手牌重复张数按出现次数累加，截断到 3，避免核心牌权重爆炸。
            for cid in r.get("opp_hand", []):
                j = vocab.get(str(cid))
                if j is not None:
                    self.y[i, j] = min(3.0, self.y[i, j] + 1.0)

    def __len__(self) -> int:
        return len(self.x)

    def __getitem__(self, i: int):
        return torch.from_numpy(self.x[i]), torch.from_numpy(self.y[i])


class BeliefNet(nn.Module):
    def __init__(self, out_dim: int):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(GLOBAL_DIM, 512),
            nn.ReLU(),
            nn.Dropout(0.10),
            nn.Linear(512, 256),
            nn.ReLU(),
            nn.Linear(256, out_dim),
        )

    def forward(self, x):
        return self.net(x)


def load_rows(paths: Iterable[str], max_rows: int = 0) -> list[dict]:
    rows: list[dict] = []
    # 分片按对位切分；文件名字典序会让 --max-rows 只吃到前几个对位，先打散。
    paths = list(paths)
    random.Random(20261208).shuffle(paths)
    for p in paths:
        try:
            if os.path.getsize(p) == 0:
                continue   # 采集中断留下的空分片
        except OSError:
            continue
        try:
            for line in iter_lines(p):
                line = line.strip()
                if not line:
                    continue
                try:
                    r = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if not r.get("opp_hand") or ("obs" not in r and "global" not in r):
                    continue
                # 只留训练真正要用的字段：整行还带着 opts.features（32×58 浮点），
                # 200k 行能吃掉 40GB+ 内存，v1 就是这样把机器挤到 0.5GB 的。
                rows.append({
                    "seed": r.get("seed", 0),
                    "global": r.get("global", (r.get("obs") or {}).get("global", [])),
                    "opp_hand": r.get("opp_hand", []),
                    "opp_deck": r.get("opp_deck", ""),
                    "actor": r.get("actor", ""),
                })
                if max_rows and len(rows) >= max_rows:
                    return rows
        except Exception:
            # 中断留下的半个 gzip / 坏分片：跳过，不要拖垮整夜训练。
            continue
    return rows


def split_rows(rows: list[dict], val_ratio: float = 0.2) -> tuple[list[dict], list[dict]]:
    seeds = sorted({int(r.get("seed", 0)) for r in rows})
    random.Random(20261208).shuffle(seeds)
    val_n = max(1, int(len(seeds) * val_ratio))
    val_seeds = set(seeds[:val_n])
    tr = [r for r in rows if int(r.get("seed", 0)) not in val_seeds]
    va = [r for r in rows if int(r.get("seed", 0)) in val_seeds]
    return tr, va


def grouped_recall(logits: torch.Tensor, y: torch.Tensor,
                   groups: list[str], k: int = 5, min_n: int = 20) -> dict:
    """按对手卡组拆 recall@k，防止总指标被高频对位掩盖（训练/验收口径）。"""
    prob = torch.sigmoid(logits)
    top = torch.topk(prob, k=min(k, prob.shape[1]), dim=1).indices
    stats: dict[str, list[int]] = {}
    for i, g in enumerate(groups):
        truth = set(torch.nonzero(y[i] > 0, as_tuple=False).flatten().tolist())
        if not truth:
            continue
        key = str(g or "?")
        s = stats.setdefault(key, [0, 0])
        s[0] += len(truth & set(top[i].tolist()))
        s[1] += len(truth)
    return {g: round(h / max(1, t), 4) for g, (h, t) in sorted(stats.items())
            if t >= min_n}


def metrics(logits: torch.Tensor, y: torch.Tensor, k: int = 5) -> dict:
    prob = torch.sigmoid(logits)
    # top-k recall / precision：只统计真实手牌 >0 的样本。
    top = torch.topk(prob, k=min(k, prob.shape[1]), dim=1).indices
    hit = 0
    total = 0
    for i in range(y.shape[0]):
        truth = set(torch.nonzero(y[i] > 0, as_tuple=False).flatten().tolist())
        if not truth:
            continue
        sel = set(top[i].tolist())
        hit += len(truth & sel)
        total += len(truth)
    recall = hit / max(1, total)
    brier = torch.mean((prob - torch.clamp(y, 0, 1)) ** 2).item()
    return {"recall_at_k": recall, "brier": brier}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--max-rows", type=int, default=0)
    ap.add_argument("--epochs", type=int, default=8)
    ap.add_argument("--batch", type=int, default=256)
    ap.add_argument("--lr", type=float, default=1e-3)
    ap.add_argument("--out", default="data/belief/belief_model_20261208.pt")
    ap.add_argument("--json", default="")
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()

    paths = sorted(glob.glob(args.data))
    if not paths:
        raise SystemExit(f"没有数据：{args.data}")
    vocab = load_vocab()
    vmap = {cid: i for i, cid in enumerate(vocab)}
    rows = load_rows(paths, args.max_rows)
    if len(rows) < 50:
        raise SystemExit(f"有效行太少：{len(rows)}")
    tr, va = split_rows(rows)
    groups_va = [str(r.get("opp_deck", "")) for r in va]
    n_rows, n_tr, n_va = len(rows), len(tr), len(va)
    print(f"rows={n_rows} train={n_tr} val={n_va} vocab={len(vocab)}")

    ds_tr = BeliefDataset(tr, vmap)
    ds_va = BeliefDataset(va, vmap)
    dl_tr = DataLoader(ds_tr, batch_size=args.batch, shuffle=True, num_workers=0)
    dl_va = DataLoader(ds_va, batch_size=args.batch, shuffle=False, num_workers=0)
    # 数据集已拷进 numpy，原始 dict 列表可以放掉（几十 GB 的 opts/hand 文本）。
    del rows, tr, va
    gc.collect()

    dev = torch.device(args.device)
    model = BeliefNet(len(vocab)).to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    # 正例很少：给正类加权，避免模型全预测 0。
    pos_weight = torch.full((len(vocab),), 6.0, device=dev)
    lossf = nn.BCEWithLogitsLoss(pos_weight=pos_weight)
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    metrics_path = args.out + ".metrics.json"
    best = -1.0
    hist: list[dict] = []
    for ep in range(1, args.epochs + 1):
        model.train()
        t0 = time.time()
        total = 0.0
        for x, y in dl_tr:
            x, y = x.to(dev), y.to(dev)
            opt.zero_grad()
            logits = model(x)
            # 标签里存了重复张数（1..3）用于 recall 统计；BCE 的 target 必须
            # 落在 [0,1]，否则 (1-y)·x 会让 loss 变负并把权重训散（12-08 实测）。
            loss = lossf(logits, torch.clamp(y, 0.0, 1.0))
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            opt.step()
            total += float(loss.item()) * x.shape[0]
        model.eval()
        with torch.no_grad():
            vtotal = 0.0
            vlogits = []
            vy = []
            for x, y in dl_va:
                x, y = x.to(dev), y.to(dev)
                logits = model(x)
                vtotal += float(lossf(logits, y).item()) * x.shape[0]
                vlogits.append(logits.cpu())
                vy.append(y.cpu())
        ml = metrics(torch.cat(vlogits), torch.cat(vy))
        gm = grouped_recall(torch.cat(vlogits), torch.cat(vy), groups_va)
        rec = {"epoch": ep, "train_loss": total / max(1, len(ds_tr)),
               "val_loss": vtotal / max(1, len(ds_va)), **ml,
               "opp_recall": gm, "seconds": round(time.time() - t0, 1)}
        hist.append(rec)
        print(rec, flush=True)
        gc.collect()
        if dev.type == "cuda":
            torch.cuda.empty_cache()
        if ml["recall_at_k"] > best:
            best = ml["recall_at_k"]
            torch.save({"state": model.state_dict(), "vocab": vocab,
                        "global_dim": GLOBAL_DIM}, args.out)
        with open(metrics_path + ".tmp", "w", encoding="utf-8") as f:
            json.dump({"state": "running", "rows": n_rows,
                       "train_rows": n_tr, "val_rows": n_va,
                       "epochs": hist, "best_recall_at_k": best}, f,
                      ensure_ascii=False, indent=2)
        os.replace(metrics_path + ".tmp", metrics_path)
    print(f"saved {args.out} best_recall_at5={best:.4f}")


if __name__ == "__main__":
    main()