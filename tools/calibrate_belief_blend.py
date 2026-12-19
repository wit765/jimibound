#!/usr/bin/env python3
"""信念模型与「卡组先验频率」的逐卡组融合校准（2026-12-08 夜）。

问题：山隐之焰的牌组里 3 张同名牌很多，单看模型输出反而不如「按出现频率
猜」。这里在验证集上为每套牌搜一个 α：
    p_final = α · p_model + (1-α) · p_freq(deck, card)
输出 blend JSON，导出器会写进运行时 meta，BeliefHead 直接融合。

  python tools/calibrate_belief_blend.py \
      --ckpt data/belief/belief_set_std2_20261208.pt \
      --data "data/belief/shards_std_20261208/*.jsonl.gz" \
      --out data/belief/belief_blend_std2.json
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import sys
from collections import Counter

import numpy as np
import torch
from torch.utils.data import DataLoader

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_belief import load_rows, split_rows
from train_belief_set import (NORMAL_DECKS, SetBeliefNet, SetDataset, load_decks)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/belief/belief_set_std2_20261208.pt")
    ap.add_argument("--data", default="data/belief/shards_std_20261208/*.jsonl.gz")
    ap.add_argument("--out", default="data/belief/belief_blend_std2.json")
    ap.add_argument("--max-rows", type=int, default=250000)
    args = ap.parse_args()

    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    vocab = [str(x) for x in ck["vocab"]]
    vmap = {c: i for i, c in enumerate(vocab)}
    deck_names = [str(x) for x in ck["deck_names"]]
    dmap = {n: i for i, n in enumerate(deck_names)}
    model = SetBeliefNet(len(vocab), len(deck_names),
                         int(ck.get("emb", 64)), int(ck.get("ctx", 256)))
    model.load_state_dict(ck["state"])
    model.eval()
    decks = {k: v for k, v in load_decks().items() if k in NORMAL_DECKS}
    kmax = max(len(set(v)) for v in decks.values())

    rows = load_rows(sorted(glob.glob(args.data)), args.max_rows)
    rows = [r for r in rows if r.get("opp_hand") and str(r.get("opp_deck", "")) in dmap]
    tr, va = split_rows(rows)
    print(f"rows={len(rows)} train={len(tr)} val={len(va)}", flush=True)

    # 频率先验只用训练集，避免验证泄漏。
    cnt = {n: Counter() for n in deck_names}
    tot = Counter()
    for r in tr:
        n = str(r["opp_deck"])
        tot[n] += 1
        for cid in set(str(c) for c in r["opp_hand"]):
            cnt[n][cid] += 1
    freq = {n: {cid: cnt[n][cid] / max(1, tot[n]) for cid in cnt[n]} for n in deck_names}

    ds = SetDataset(va, decks, dmap, vmap, kmax)
    names = [str(r["opp_deck"]) for r in va][:len(ds)]
    dl = DataLoader(ds, batch_size=512, shuffle=False)
    probs = []
    with torch.no_grad():
        for x, cand, copies, y, mask, deck in dl:
            probs.append(torch.sigmoid(model(x, cand, copies, mask, deck)).numpy())
    P = np.concatenate(probs, axis=0)
    cand = ds.cand
    mask = ds.mask
    y = ds.y
    print(f"eval rows={P.shape[0]}", flush=True)

    alphas = [i / 10.0 for i in range(11)]
    best_alpha: dict[str, float] = {}
    report: dict[str, dict] = {}
    for n in deck_names:
        idx = [i for i, nm in enumerate(names) if nm == n]
        if not idx:
            best_alpha[n] = 1.0
            continue
        prior = np.zeros_like(P)
        for j in range(P.shape[1]):
            for i in idx:
                cid = vocab[int(cand[i, j])]
                prior[i, j] = freq[n].get(cid, 0.0)
        results = []
        for a in alphas:
            B = a * P[idx] + (1.0 - a) * prior[idx]
            hit = truth = 0
            for row_i, i in enumerate(idx):
                t = set(np.nonzero(y[i] > 0)[0].tolist())
                if not t:
                    continue
                k = min(5, int(mask[i].sum()))
                top = set(np.argsort(-B[row_i])[:k].tolist())
                hit += len(t & top)
                truth += len(t)
            results.append(hit / max(1, truth))
        b = int(np.argmax(results))
        best_alpha[n] = alphas[b]
        report[n] = {"alpha": alphas[b], "recall": round(results[b], 4),
                     "model_only": round(results[-1], 4),
                     "freq_only": round(results[0], 4),
                     "n_rows": len(idx)}
        print(f"{n}: alpha={alphas[b]:.1f} recall={results[b]:.3f} "
              f"(model={results[-1]:.3f} freq={results[0]:.3f})", flush=True)

    out = {"ckpt": args.ckpt, "alpha": best_alpha, "freq": freq, "report": report}
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=2)
    print(f"saved {args.out}", flush=True)


if __name__ == "__main__":
    main()