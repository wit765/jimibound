#!/usr/bin/env python3
"""信念模型的采样质量评估（2026-12-08 夜）。

回答的问题不是「top-5 里有没有」，而是：按信念 odds 不放回抽一手，
和真实手牌的重合度比均匀抽样高多少。PIMC 用的正是这个环节。

  python tools/eval_belief_sample.py \
      --ckpt data/belief/belief_set_20261208.pt \
      --data "data/belief/shards_full_20261208/*.jsonl.gz" --rows 3000
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import random
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_belief import load_rows
from train_belief_set import SetBeliefNet, load_decks, split_rows


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/belief/belief_set_20261208.pt")
    ap.add_argument("--data", default="data/belief/shards_full_20261208/*.jsonl.gz")
    ap.add_argument("--rows", type=int, default=3000)
    ap.add_argument("--seed", type=int, default=20261208)
    ap.add_argument("--blend", default="data/belief/belief_blend_std2.json")
    args = ap.parse_args()

    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    vocab = [str(x) for x in ck["vocab"]]
    vmap = {cid: i for i, cid in enumerate(vocab)}
    deck_names = [str(x) for x in ck.get("deck_names", [])]
    dmap = {n: i for i, n in enumerate(deck_names)}
    model = SetBeliefNet(len(vocab), max(1, len(deck_names)),
                         int(ck.get("emb", 64)), int(ck.get("ctx", 256)))
    model.load_state_dict(ck["state"])
    model.eval()
    decks = load_decks()
    blend = {}
    if args.blend and os.path.exists(args.blend):
        blend = json.load(open(args.blend, encoding="utf-8"))

    rows = load_rows(sorted(glob.glob(args.data)), 250000)
    rows = [r for r in rows if str(r.get("opp_deck", "")) in decks
            and str(r.get("opp_deck", "")) in dmap and r.get("opp_hand")]
    _, va = split_rows(rows)
    random.Random(args.seed).shuffle(va)
    va = va[:args.rows]

    rng = random.Random(args.seed)
    hit_b = hit_u = 0
    cov_b = cov_u = 0
    pos_p = []
    neg_p = []
    by_deck: dict[str, list[float]] = {}
    with torch.no_grad():
        for r in va:
            raw = decks[str(r["opp_deck"])]
            ids = sorted(set(raw))
            cnt: dict[str, int] = {}
            for cid in raw:
                cnt[cid] = cnt.get(cid, 0) + 1
            cand = torch.zeros((1, len(ids)), dtype=torch.long)
            copies = torch.zeros((1, len(ids)))
            mask = torch.ones((1, len(ids)))
            for j, cid in enumerate(ids):
                cand[0, j] = vmap.get(cid, 0)
                copies[0, j] = min(3, cnt[cid]) / 3.0
            g = torch.from_numpy(np.asarray(r["global"], dtype=np.float32)).unsqueeze(0)
            dk = torch.tensor([dmap[str(r["opp_deck"])]])
            probs = torch.sigmoid(model(g, cand, copies, mask, dk))[0].numpy()
            name = str(r["opp_deck"])
            a = float((blend.get("alpha") or {}).get(name, 1.0))
            if a < 0.0:
                probs = np.full(len(ids), 0.5, dtype=np.float32)   # skip → 均匀
            elif a < 0.999:
                fm = (blend.get("freq") or {}).get(name, {})
                probs = np.array([a * float(p) + (1.0 - a) * float(fm.get(c, 0.0))
                                  for c, p in zip(ids, probs)], dtype=np.float32)
            hs = min(len(r["opp_hand"]), len(ids))
            truth = set(str(c) for c in r["opp_hand"])
            for cid, p in zip(ids, probs):
                (pos_p if cid in truth else neg_p).append(float(p))
            # 均匀抽 vs 按 odds 抽（不放回），各抽一手比重合。
            uni = rng.sample(ids, hs)
            odds = np.clip(probs, 1e-3, 1 - 1e-3) / np.clip(1 - probs, 1e-3, 1.0)
            keys = [rng.random() ** (1.0 / max(float(o), 0.01)) for o in odds]
            order = sorted(range(len(ids)), key=lambda i: keys[i], reverse=True)[:hs]
            bel = [ids[i] for i in order]
            hu = len(set(uni) & truth)
            hb = len(set(bel) & truth)
            hit_u += hu
            hit_b += hb
            cov_u += hu
            cov_b += hb
            g = by_deck.setdefault(str(r["opp_deck"]), [0.0, 0.0, 0.0, 0.0])
            g[0] += 1
            g[1] += hu
            g[2] += hb
            g[3] += len(r["opp_hand"])

    n = max(1, len(va))
    out = {
        "rows": len(va),
        "avg_hand": round(sum(len(r["opp_hand"]) for r in va) / n, 3),
        "uniform_hits_per_hand": round(hit_u / n, 3),
        "belief_hits_per_hand": round(hit_b / n, 3),
        "pos_mean_p": round(float(np.mean(pos_p)), 4) if pos_p else None,
        "neg_mean_p": round(float(np.mean(neg_p)), 4) if neg_p else None,
        "pos_rate": round(len(pos_p) / max(1, len(pos_p) + len(neg_p)), 4),
        "hit_ratio": round((hit_b / n) / max(1e-9, hit_u / n), 3),
        "by_deck": {
            k: {"rows": int(v[0]), "avg_hand": round(v[3] / v[0], 2),
                "uniform_hits": round(v[1] / v[0], 3),
                "belief_hits": round(v[2] / v[0], 3),
                "ratio": round((v[2] / v[0]) / max(1e-9, v[1] / v[0]), 3)}
            for k, v in sorted(by_deck.items()) if v[0] > 0
        },
    }
    print(json.dumps(out, ensure_ascii=False, indent=2))
    out_path = args.ckpt + ".sample_eval.json"
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()