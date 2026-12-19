#!/usr/bin/env python3
"""把候选集信念模型导出成 Godot 可读的 float32 二进制 + 元数据（2026-12-08）。

  python tools/export_belief_weights.py \
      --ckpt data/belief/belief_set_20261208.pt \
      --bin data/belief/belief_set_runtime.bin \
      --json data/belief/belief_set_runtime.json

布局（全部 little-endian float32，按 offsets 顺序拼接）：
  ctx_W [ctx × GLOBAL]  ctx_b [ctx]
  emb   [V × emb]
  h_W1  [128 × (ctx + emb + emb + 1)]  h_b1 [128]
  h_W2  [128]  h_b2 [1]
GDScript 侧按同样顺序读，不依赖 torch。
"""
from __future__ import annotations

import argparse
import json
import os

import numpy as np
import torch


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/belief/belief_set_20261208.pt")
    ap.add_argument("--bin", default="data/belief/belief_set_runtime.bin")
    ap.add_argument("--json", default="data/belief/belief_set_runtime.json")
    ap.add_argument("--blend", default="data/belief/belief_blend_std2.json",
                    help="逐卡组频率融合校准（可选，存在才写进 meta）")
    args = ap.parse_args()

    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    sd = ck["state"]
    vocab = [str(x) for x in ck["vocab"]]
    emb = int(ck.get("emb", sd["emb.weight"].shape[1]))
    ctx = int(ck.get("ctx", sd["ctx.0.weight"].shape[0]))
    gdim = int(ck.get("global_dim", sd["ctx.0.weight"].shape[1]))
    deck_dim = int(sd["deck_emb.weight"].shape[1])

    ctx_w = sd["ctx.0.weight"].numpy().astype(np.float32)      # [ctx, gdim]
    ctx_b = sd["ctx.0.bias"].numpy().astype(np.float32)
    emb_w = sd["emb.weight"].numpy().astype(np.float32)        # [V, emb]
    deck_w = sd["deck_emb.weight"].numpy().astype(np.float32)  # [ndecks, deck_dim]
    h_w1 = sd["head.0.weight"].numpy().astype(np.float32)      # [128, ctx+D+2*emb+1]
    h_b1 = sd["head.0.bias"].numpy().astype(np.float32)
    h_w2 = sd["head.2.weight"].numpy().reshape(-1).astype(np.float32)  # [128]
    h_b2 = sd["head.2.bias"].numpy().reshape(-1).astype(np.float32)    # [1]

    parts = [ctx_w.ravel(), ctx_b, emb_w.ravel(), deck_w.ravel(),
             h_w1.ravel(), h_b1, h_w2, h_b2]
    offsets = []
    pos = 0
    for p in parts:
        offsets.append({"offset": pos, "count": int(p.size)})
        pos += int(p.size)
    os.makedirs(os.path.dirname(args.bin), exist_ok=True)
    np.concatenate(parts).tofile(args.bin)
    blend_alpha: dict[str, float] = {}
    blend_freq: dict[str, dict[str, float]] = {}
    if args.blend and os.path.exists(args.blend):
        blend = json.load(open(args.blend, encoding="utf-8"))
        dnames = [str(x) for x in ck.get("deck_names", [])]
        dkeys = [str(x) for x in ck.get("deck_keys", [])]
        for i, n in enumerate(dnames):
            if i < len(dkeys) and n in blend.get("alpha", {}):
                k = dkeys[i]
                blend_alpha[k] = float(blend["alpha"][n])
                f = blend.get("freq", {}).get(n, {})
                blend_freq[k] = {str(cid): float(p) for cid, p in f.items()}

    meta = {
        "global_dim": gdim, "emb": emb, "ctx": ctx, "vocab": vocab,
        "deck_dim": deck_dim,
        "deck_names": [str(x) for x in ck.get("deck_names", [])],
        "deck_keys": [str(x) for x in ck.get("deck_keys", [])],
        "blend_alpha": blend_alpha,
        "blend_freq": blend_freq,
        "card_dim": int(h_w1.shape[1]) - ctx - deck_dim - emb - emb,  # 1（copies）
        "head_dim": int(h_w1.shape[0]),
        "offsets": {
            "ctx_w": offsets[0], "ctx_b": offsets[1], "emb": offsets[2],
            "deck_emb": offsets[3], "h_w1": offsets[4], "h_b1": offsets[5],
            "h_w2": offsets[6], "h_b2": offsets[7],
        },
    }
    with open(args.json, "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False)
    print(f"exported {args.bin} floats={pos} vocab={len(vocab)} "
          f"emb={emb} ctx={ctx} head={h_w1.shape[0]}")


if __name__ == "__main__":
    main()