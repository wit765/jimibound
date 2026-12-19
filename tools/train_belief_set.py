#!/usr/bin/env python3
"""全卡组信念 v2：候选集（对手卡组）打分模型（2026-12-08 夜）。

与 train_belief.py 的区别：不再对全卡池 1599 张牌做独立多标签，而是
「公共全局特征 → 上下文」+「候选牌 ID 嵌入」逐牌打分。候选集就是对手
卡组的 39 张（按唯一 ID 去重），模型因此天然按卡组泛化，也更适合上机：
运行时只对对手剩余牌池里的 20~30 张牌打分。

数据行的 opp_deck（训练时写入的对手卡组名）用来查 seed_decks.json 的牌表；
opp_hand 是标签（只训练用，绝不进输入）。

  python tools/train_belief_set.py --data "data/belief/shards_full_20261208/*.jsonl.gz" \
      --epochs 10 --max-rows 250000 --out data/belief/belief_set_20261208.pt
"""
from __future__ import annotations

import argparse
import gc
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
from train_belief import load_rows  # 已裁剪字段；只留 global/opp_hand/opp_deck/seed

GLOBAL_DIM = 1071
SEED_DECKS = "data/seed_decks.json"
## wild 不参与任何 AI 训练（维护者口径）。名单由 tools/classify_decks.gd 按签名核对：
## wild 4 套（放逐之刃 / 刀锋舞者 / 导入·诡术妖姬 / 导入·无极剑圣）+ 无限龙杰斯。
NORMAL_DECKS = {
    "标准 · 皎月女神", "导入 · 虚空掠夺者", "导入 · 虚空遁地兽", "导入 · 沙漠死神",
    "导入 · 荒漠屠夫", "标准 · 傲之追猎者", "标准 · 山隐之焰", "标准 · 含羞蓓蕾",
    "标准 · 虚空之女", "导入 · 沙漠皇帝", "导入 · 愁云使者", "导入 · 痛苦之拥",
    "标准 · 无极剑圣", "导入 · 黑暗之女", "导入 · 无双剑姬", "标准 · 诡术妖姬",
    "导入 · 腕豪", "导入 · 铁铠冥魂",
}


def load_decks() -> dict[str, list[str]]:
    """卡组名 → 原始牌表（保留重复张数；候选集按唯一 ID 去重）。"""
    data = json.load(open(SEED_DECKS, encoding="utf-8"))
    decks = data["ALL"] if isinstance(data, dict) else data
    out: dict[str, list[str]] = {}
    for d in decks:
        name = str(d.get("name", ""))
        ids = [str(c) for c in d.get("deck", [])]
        if name and ids:
            out[name] = ids
    return out


class SetDataset(Dataset):
    """每行 = 全局向量 + 定长候选 ID + 候选张数 + 手牌标签。"""

    def __init__(self, rows: list[dict], deck_by_name: dict[str, list[str]],
                 dmap: dict[str, int], vmap: dict[str, int], kmax: int):
        n = len(rows)
        self.x = np.zeros((n, GLOBAL_DIM), dtype=np.float32)
        self.cand = np.zeros((n, kmax), dtype=np.int64)
        self.copies = np.zeros((n, kmax), dtype=np.float32)
        self.y = np.zeros((n, kmax), dtype=np.float32)
        self.mask = np.zeros((n, kmax), dtype=np.float32)
        self.deck = np.zeros((n,), dtype=np.int64)
        self.n = 0
        for r in rows:
            name = str(r.get("opp_deck", ""))
            raw = deck_by_name.get(name)
            if not raw:
                continue
            ids = sorted(set(raw))
            cnt: dict[str, int] = {}
            for cid in raw:
                cnt[cid] = cnt.get(cid, 0) + 1
            i = self.n
            self.deck[i] = dmap.get(name, 0)
            g = np.asarray(r.get("global", []), dtype=np.float32).reshape(-1)
            k = min(GLOBAL_DIM, g.size)
            self.x[i, :k] = g[:k]
            for j, cid in enumerate(ids[:kmax]):
                self.cand[i, j] = vmap.get(cid, 0)
                self.copies[i, j] = min(3, cnt.get(cid, 1)) / 3.0
                self.mask[i, j] = 1.0
            # 标签：手牌里每张候选牌出现几次（截断 3，避免核心牌权重爆炸）。
            for cid in r.get("opp_hand", []):
                if str(cid) in ids:
                    j = ids.index(str(cid))
                    if 0 <= j < kmax:
                        self.y[i, j] = min(3.0, self.y[i, j] + 1.0)
            self.n += 1
        self.x = self.x[:self.n]
        self.cand = self.cand[:self.n]
        self.copies = self.copies[:self.n]
        self.y = self.y[:self.n]
        self.mask = self.mask[:self.n]
        self.deck = self.deck[:self.n]

    def __len__(self) -> int:
        return self.n

    def __getitem__(self, i: int):
        return (torch.from_numpy(self.x[i]), torch.from_numpy(self.cand[i]),
                torch.from_numpy(self.copies[i]), torch.from_numpy(self.y[i]),
                torch.from_numpy(self.mask[i]), torch.tensor(self.deck[i]))


class SetBeliefNet(nn.Module):
    def __init__(self, vocab: int, ndecks: int, emb: int = 64, ctx: int = 256,
                 deck_dim: int = 16):
        super().__init__()
        self.emb = nn.Embedding(vocab, emb, padding_idx=0)
        # 对手卡组身份（公开信息）单独学一个嵌入；候选均值无法区分
        # 共用大量 staple 的两套牌（实测山隐 recall 卡在随机水平）。
        self.deck_emb = nn.Embedding(ndecks, deck_dim)
        self.ctx = nn.Sequential(nn.Linear(GLOBAL_DIM, ctx), nn.ReLU())
        # 输入 = 全局上下文 + 卡组身份 + 卡组上下文 + 本牌嵌入 + 卡组内张数。
        self.head = nn.Sequential(
            nn.Linear(ctx + deck_dim + emb + emb + 1, 128), nn.ReLU(),
            nn.Linear(128, 1),
        )

    def forward(self, g, cand, copies, mask, deck):
        e = self.emb(cand)                                   # B×K×E
        m = mask.unsqueeze(-1)
        dc = (e * m).sum(1) / m.sum(1).clamp_min(1.0)        # B×E
        c0 = self.ctx(g)                                     # B×C
        di = self.deck_emb(deck).unsqueeze(1)                # B×1×D
        ctx = torch.cat([c0, di[:, 0, :], dc], dim=-1).unsqueeze(1)
        h = torch.cat([ctx.expand(-1, e.shape[1], -1), e,
                       copies.unsqueeze(-1)], dim=-1)
        return self.head(h).squeeze(-1)                      # B×K


def split_rows(rows: list[dict], val_ratio: float = 0.2):
    seeds = sorted({int(r.get("seed", 0)) for r in rows})
    random.Random(20261208).shuffle(seeds)
    val_n = max(1, int(len(seeds) * val_ratio))
    vs = set(seeds[:val_n])
    tr = [r for r in rows if int(r.get("seed", 0)) not in vs]
    va = [r for r in rows if int(r.get("seed", 0)) in vs]
    return tr, va


def evaluate(model, dl, dev, k: int = 5):
    model.eval()
    tot_hit = tot_truth = 0
    brier_num = brier_den = 0.0
    with torch.no_grad():
        for x, cand, copies, y, mask, deck in dl:
            x, cand, copies = x.to(dev), cand.to(dev), copies.to(dev)
            y, mask, deck = y.to(dev), mask.to(dev), deck.to(dev)
            logits = model(x, cand, copies, mask, deck)
            prob = torch.sigmoid(logits) * mask
            top = torch.topk(prob, k=min(k, prob.shape[1]), dim=1).indices.cpu()
            brier_num += float((((prob - torch.clamp(y, 0, 1)) ** 2) * mask).sum())
            brier_den += float(mask.sum())
            yc = y.cpu()
            for i in range(y.shape[0]):
                truth = set(torch.nonzero(yc[i] > 0, as_tuple=False).flatten().tolist())
                if not truth:
                    continue
                tot_hit += len(truth & set(top[i].tolist()))
                tot_truth += len(truth)
    return {"recall_at_k": tot_hit / max(1, tot_truth),
            "brier": brier_num / max(1.0, brier_den)}


def evaluate_grouped(model, dl, dev, groups, k: int = 5, min_n: int = 20):
    model.eval()
    stats: dict[str, list[int]] = {}
    pos = 0
    with torch.no_grad():
        for x, cand, copies, y, mask, deck in dl:
            x, cand, copies = x.to(dev), cand.to(dev), copies.to(dev)
            y, mask, deck = y.to(dev), mask.to(dev), deck.to(dev)
            prob = torch.sigmoid(model(x, cand, copies, mask, deck)) * mask
            top = torch.topk(prob, k=min(k, prob.shape[1]), dim=1).indices.cpu()
            yc = y.cpu()
            for i in range(y.shape[0]):
                g = groups[pos] if pos < len(groups) else "?"
                pos += 1
                truth = set(torch.nonzero(yc[i] > 0, as_tuple=False).flatten().tolist())
                if not truth:
                    continue
                s = stats.setdefault(g, [0, 0])
                s[0] += len(truth & set(top[i].tolist()))
                s[1] += len(truth)
    return {g: round(h / max(1, t), 4) for g, (h, t) in sorted(stats.items())
            if t >= min_n}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--max-rows", type=int, default=250000)
    ap.add_argument("--epochs", type=int, default=20)
    ap.add_argument("--batch", type=int, default=256)
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--emb", type=int, default=64)
    ap.add_argument("--ctx", type=int, default=256)
    ap.add_argument("--out", default="data/belief/belief_set_20261208.pt")
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()

    paths = sorted(__import__("glob").glob(args.data))
    if not paths:
        raise SystemExit(f"没有数据：{args.data}")
    deck_by_name = {k: v for k, v in load_decks().items() if k in NORMAL_DECKS}
    deck_names = sorted(deck_by_name.keys())
    dmap = {n: i for i, n in enumerate(deck_names)}
    deck_keys = [",".join(sorted(set(deck_by_name[n]))) for n in deck_names]
    cards = sorted({c for ids in deck_by_name.values() for c in ids})
    vmap = {cid: i + 1 for i, cid in enumerate(cards)}   # 0 = padding
    vocab = ["<pad>"] + cards
    kmax = max(len(set(ids)) for ids in deck_by_name.values())
    print(f"decks={len(deck_by_name)} cards={len(cards)} kmax={kmax}", flush=True)

    rows = load_rows(paths, args.max_rows)
    rows = [r for r in rows if str(r.get("opp_deck", "")) in deck_by_name]
    if len(rows) < 50:
        raise SystemExit(f"有效行太少：{len(rows)}")
    tr, va = split_rows(rows)
    groups_va = [str(r.get("opp_deck", "")) for r in va]
    print(f"rows={len(rows)} train={len(tr)} val={len(va)}", flush=True)

    ds_tr = SetDataset(tr, deck_by_name, dmap, vmap, kmax)
    ds_va = SetDataset(va, deck_by_name, dmap, vmap, kmax)
    del rows, tr, va
    gc.collect()
    # SetDataset 可能跳过无牌表的行，分组标签按实际保留行对齐。
    groups_va = groups_va[:len(ds_va)]

    dl_tr = DataLoader(ds_tr, batch_size=args.batch, shuffle=True, num_workers=0)
    dl_va = DataLoader(ds_va, batch_size=args.batch, shuffle=False, num_workers=0)
    dev = torch.device(args.device)
    model = SetBeliefNet(len(vocab), len(deck_names), args.emb, args.ctx).to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-3)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=args.epochs)
    # 候选集里约 5/22 是正例，不需要 pos_weight；加了反而让概率过尖、Brier 变差。
    lossf = nn.BCEWithLogitsLoss(reduction="none")
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    metrics_path = args.out + ".metrics.json"
    best = -1.0
    hist: list[dict] = []
    for ep in range(1, args.epochs + 1):
        model.train()
        t0 = time.time()
        total = 0.0
        for x, cand, copies, y, mask, deck in dl_tr:
            x, cand, copies = x.to(dev), cand.to(dev), copies.to(dev)
            y, mask, deck = y.to(dev), mask.to(dev), deck.to(dev)
            opt.zero_grad()
            logits = model(x, cand, copies, mask, deck)
            # 同 train_belief：y 里的 2/3 只是重复张数，BCE target 要 clamp 到 [0,1]。
            loss = (lossf(logits, torch.clamp(y, 0.0, 1.0)) * mask).sum() \
                / mask.sum().clamp_min(1.0)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 5.0)
            opt.step()
            total += float(loss.item()) * int(mask.sum())
        ml = evaluate(model, dl_va, dev)
        gm = evaluate_grouped(model, dl_va, dev, groups_va)
        macro = sum(gm.values()) / max(1, len(gm))
        rec = {"epoch": ep, "train_loss": total / max(1.0, float(ds_tr.mask.sum())),
               "val_loss": ml["brier"], **ml, "opp_recall": gm,
               "macro_recall": macro, "seconds": round(time.time() - t0, 1)}
        hist.append(rec)
        print(rec, flush=True)
        # 选模按「每套牌等权」的 macro recall，避免高频对位掩盖弱卡组。
        if macro > best:
            best = macro
            torch.save({"state": model.state_dict(), "vocab": vocab,
                        "global_dim": GLOBAL_DIM, "emb": args.emb, "ctx": args.ctx,
                        "kmax": kmax, "deck_names": deck_names,
                        "deck_keys": deck_keys, "deck_dim": 16}, args.out)
        with open(metrics_path + ".tmp", "w", encoding="utf-8") as f:
            json.dump({"state": "running", "rows": len(ds_tr) + len(ds_va),
                       "train_rows": len(ds_tr), "val_rows": len(ds_va),
                       "epochs": hist, "best_macro_recall": best}, f,
                      ensure_ascii=False, indent=2)
        os.replace(metrics_path + ".tmp", metrics_path)
        sched.step()
        gc.collect()
        if dev.type == "cuda":
            torch.cuda.empty_cache()
    print(f"saved {args.out} best_macro_recall={best:.4f}", flush=True)


if __name__ == "__main__":
    main()