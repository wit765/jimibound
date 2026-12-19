#!/usr/bin/env python3
"""BC 权重导出：PyTorch checkpoint → Godot 可读的 JSON（2026-11-20）。

只导出推理需要的部分（BCModel 的 g/h/b/hist/state/act/score，win 头不要）。
权重保留 6 位小数，体积约为 float32 的 1/4；Godot 侧一次解析约 0.2–0.5s。

用法：
  uv run --python 3.12 --with torch --with numpy python tools/export_bc_weights.py \
      --ckpt data/bc/bc_model_multi.pt --out data/policy_bc/model.json
"""
from __future__ import annotations

import argparse
import json
import os
import sys

import torch

# 与 scripts/DecisionInterface.gd 的常量保持一致
DIMS = {
    "global": 32,
    "hand": 12 * 40,          # schema 2：卡面 40 维（24 语义 + 16 哈希桶）
    "hand_mask": 12,
    "board": 3 * 1024,
    "board_mask": 3 * 23,
    "history": 8 * 58,
    "action": 58,
    "max_options": 32,
}

TRUNKS = ["g", "h", "b", "hist", "state", "act", "score"]


def _round(x, n=6):
    return round(float(x), n)


def export_trunk(model, name: str) -> list[dict]:
    """按 nn.Sequential 的真实顺序导出，保留 ReLU / LayerNorm。"""
    import torch.nn as nn

    modules = list(getattr(model, name))
    layers = []
    for m in modules:
        if isinstance(m, nn.Linear):
            layers.append({
                "op": "linear",
                "w": [[_round(v) for v in row] for row in m.weight.detach().tolist()],
                "b": [_round(v) for v in m.bias.detach().tolist()] if m.bias is not None else [],
            })
        elif isinstance(m, nn.ReLU):
            layers.append({"op": "relu"})
        elif isinstance(m, nn.LayerNorm):
            layers.append({
                "op": "layernorm",
                "w": [_round(v) for v in m.weight.detach().tolist()],
                "b": [_round(v) for v in m.bias.detach().tolist()],
                "eps": float(m.eps),
            })
        else:
            raise SystemExit(f"{name} 里有未支持的层：{type(m).__name__}")
    if not layers:
        raise SystemExit(f"checkpoint 里没有 {name}.*")
    return layers


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/bc/bc_model_multi.pt")
    ap.add_argument("--out", default="data/policy_bc/model.json")
    ap.add_argument("--belief-features", default="auto", choices=["auto", "0", "1"],
                    help="权重是否依赖 20 维信念特征；BC 默认建议显式 0")
    args = ap.parse_args()

    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from train_bc import BCModel
    model = BCModel(**ck.get("cfg", {}))
    # PPO checkpoint 多了 value.* 头；推理只用策略头，过滤后严格校验其余键。
    state = {k: v for k, v in ck["model"].items() if not k.startswith("value.")}
    missing, unexpected = model.load_state_dict(state, strict=False)
    if missing or unexpected:
        raise SystemExit(f"权重键不匹配 missing={list(missing)} unexpected={list(unexpected)}")
    model.eval()

    out = {
        "schema": 1,
        "kind": "bc_policy",
        "dims": dict(DIMS),
        "source": os.path.basename(args.ckpt),
        "best_val_top1": ck.get("best_val_top1"),
        "trunks": {},
    }
    # PPO checkpoint 的价值头：value = Linear(state_dim, 1)，输入就是 state trunk 输出。
    # 只给 PIMC/搜索用；策略 logits 完全不变（旧消费端会忽略这个键）。
    vw = ck["model"].get("value.weight")
    vb = ck["model"].get("value.bias")
    if vw is not None:
        row = vw.detach().tolist()[0]
        out["value"] = {
            "w": [_round(v) for v in row],
            "b": [_round(v) for v in (vb.detach().tolist() if vb is not None else [])],
        }
    # global 维数随观测扩展变化（32 → 48 → 112 → 743），以权重实际输入为准。
    g_in = int(model.g[0].in_features)
    out["dims"]["global"] = g_in
    if args.belief_features == "1":
        out["belief_features"] = True
    elif args.belief_features == "0":
        out["belief_features"] = False
    else:
        out["belief_features"] = g_in > 1071
    for t in TRUNKS:
        out["trunks"][t] = export_trunk(model, t)

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    mb = os.path.getsize(args.out) / 1e6
    n = sum(len(layer["w"]) * len(layer["w"][0]) + len(layer.get("b", []))
            for t in TRUNKS for layer in out["trunks"][t] if layer["op"] == "linear")
    print(f"wrote {args.out} {mb:.2f} MB params={n} "
          f"best_val_top1={out['best_val_top1']}")


if __name__ == "__main__":
    main()