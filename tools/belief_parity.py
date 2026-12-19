#!/usr/bin/env python3
"""生成信念头 GDScript 对账样本：同一行数据在 PyTorch 里的输出概率。

  python tools/belief_parity.py --ckpt data/belief/belief_set_20261208.pt \
      --shard data/belief/shards_full_20261208/w0_003.jsonl.gz \
      --out tests/fixtures/belief_parity.json

GDScript 侧 tests/verify_belief_head.gd 会用同样的 global/deck 走 BeliefHead.gd，
逐牌概率误差应 < 1e-4。
"""
from __future__ import annotations

import argparse
import json
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_belief import load_rows
from train_belief_set import SetBeliefNet, load_decks


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/belief/belief_set_20261208.pt")
    ap.add_argument("--shard", default="data/belief/shards_full_20261208/w0_003.jsonl.gz")
    ap.add_argument("--rows", type=int, default=4)
    ap.add_argument("--out", default="tests/fixtures/belief_parity.json")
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
    rows = load_rows([args.shard], 4000)
    picked = []
    for r in rows:
        name = str(r.get("opp_deck", ""))
        raw = decks.get(name)
        if not raw or not r.get("opp_hand") or name not in dmap:
            continue
        if float((blend.get("alpha") or {}).get(name, 1.0)) < 0.0:
            continue
        picked.append(r)
        if len(picked) >= args.rows:
            break
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    out = []
    with torch.no_grad():
        for r in picked:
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
            g = np.asarray(r["global"], dtype=np.float32)
            gv = torch.from_numpy(g).unsqueeze(0)
            dk = torch.tensor([dmap[str(r["opp_deck"])]])
            prob = torch.sigmoid(model(gv, cand, copies, mask, dk))[0].tolist()
            name = str(r["opp_deck"])
            a = float((blend.get("alpha") or {}).get(name, 1.0))
            fmap = (blend.get("freq") or {}).get(name, {})
            probs = {cid: a * float(p) + (1.0 - a) * float(fmap.get(cid, 0.0))
                     for cid, p in zip(ids, prob)}
            out.append({
                "opp_deck": name,
                "global": [float(x) for x in g],
                "deck": raw,
                "probs": probs,
            })
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False)
    print(f"wrote {args.out} rows={len(out)}")


if __name__ == "__main__":
    main()