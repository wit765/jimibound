#!/usr/bin/env python3
"""校验导出的 JSON 权重与 PyTorch 模型逐位一致（2026-11-20）。

同时产出 data/bc/_infer_sample.json：
  {rows: [{obs, opts, torch_choice, chosen}], ...}
供 tests/verify_bcpolicy.gd 用 GDScript 前向复算，三方（torch / numpy / GDScript）
argmax 必须一致。

用法：
  uv run --python 3.12 --with torch --with numpy python tools/check_bc_weights.py \
      --ckpt data/bc/bc_model_multi.pt --json data/policy_bc/model.json \
      --data "data/bc/run_20261121d/*.jsonl.gz" --samples 32
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_bc import ACTION_DIM, BCModel, load_rows  # noqa: E402


def run_layers(x: np.ndarray, layers: list[dict]) -> np.ndarray:
    for l in layers:
        op = l["op"]
        if op == "linear":
            w = np.asarray(l["w"], dtype=np.float32)
            b = np.asarray(l.get("b", []), dtype=np.float32)
            # 与 BCModel.encode / BCPolicy._linear 对齐：样本维度不足时右侧补零
            # （训练期 train_bc._vec 同样补齐），超出时截断。
            in_n = w.shape[1]
            if x.shape[0] < in_n:
                x = np.pad(x, (0, in_n - x.shape[0]))
            elif x.shape[0] > in_n:
                x = x[:in_n]
            x = w @ x
            if b.size:
                x = x + b
        elif op == "relu":
            x = np.maximum(x, 0.0)
        elif op == "layernorm":
            g = np.asarray(l["w"], dtype=np.float32)
            b = np.asarray(l["b"], dtype=np.float32)
            mu = x.mean()
            var = x.var()
            x = (x - mu) / np.sqrt(var + float(l.get("eps", 1e-5))) * g + b
        else:
            raise SystemExit(f"未知层 {op}")
    return x


def json_forward(spec: dict, obs: dict, opts: dict) -> np.ndarray:
    t = spec["trunks"]
    g = np.asarray(obs["global"], np.float32)
    hand = np.concatenate([np.asarray(obs["hand"], np.float32),
                           np.asarray(obs["hand_mask"], np.float32)])
    board = np.concatenate([np.asarray(obs["board"], np.float32),
                            np.asarray(obs["board_mask"], np.float32)])
    hist = np.asarray(obs["history"], np.float32)
    state = np.concatenate([
        run_layers(g, t["g"]), run_layers(hand, t["h"]),
        run_layers(board, t["b"]), run_layers(hist, t["hist"]),
    ])
    state = run_layers(state, t["state"])
    # 动作维随卡面宽度变化（schema 1 = 42，schema 2 = 58），从 --with 的 dims 里读。
    feats = np.asarray(opts["features"], np.float32).reshape(-1, ACTION_DIM)
    mask = np.asarray(opts["mask"], np.uint8)
    logits = np.full(len(mask), -1e9, np.float32)
    for i in range(len(mask)):
        if not mask[i]:
            continue
        a = run_layers(feats[i], t["act"])
        logits[i] = run_layers(np.concatenate([state, a]), t["score"])[0]
    return logits


def _adapt_state(model, state):
    """旧 checkpoint（32/48 维 global）→ 当前模型的 g.0.weight：右侧补零/截断。
    与 ppo_server._adapt_state_dict 同口径，保证老权重仍可对账。"""
    target = model.state_dict()
    out = {}
    for k, v in state.items():
        t = target.get(k)
        if t is not None and hasattr(v, "shape") and tuple(v.shape) != tuple(t.shape):
            if k == "g.0.weight" and v.dim() == 2 and v.shape[0] == t.shape[0]:
                if v.shape[1] < t.shape[1]:
                    v = torch.cat([v, torch.zeros(v.shape[0], t.shape[1] - v.shape[1],
                                                 dtype=v.dtype)], dim=1)
                else:
                    v = v[:, :t.shape[1]]
        out[k] = v
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/bc/bc_model_multi.pt")
    ap.add_argument("--json", default="data/policy_bc/model.json")
    ap.add_argument("--data", default="data/bc/run_20261121d/*.jsonl.gz")
    ap.add_argument("--samples", type=int, default=32)
    ap.add_argument("--out", default="data/bc/_infer_sample.json")
    args = ap.parse_args()

    with open(args.json, encoding="utf-8") as f:
        spec = json.load(f)
    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    model = BCModel(**ck.get("cfg", {}))
    state = {k: v for k, v in ck["model"].items() if not k.startswith("value.")}
    state = _adapt_state(model, state)
    model.load_state_dict(state, strict=False)
    model.eval()

    # 直接读原始行（不走 load_rows 的定长补齐，保持 JSON 原样给 GDScript）。
    # --data 支持逗号分隔的多个 glob（与 train_bc.py 同口径）。
    paths = []
    for pat in str(args.data).split(","):
        pat = pat.strip()
        if pat:
            paths.extend(glob.glob(pat))
    paths = sorted(set(paths))
    rows = []
    for p in paths:
        from train_bc import iter_lines
        for line in iter_lines(p):
            line = line.strip()
            if not line:
                continue
            o = json.loads(line)
            if "obs" not in o or "opts" not in o:
                continue
            rows.append(o)
            if len(rows) >= args.samples:
                break
        if len(rows) >= args.samples:
            break

    mismatch = 0
    out_rows = []
    for o in rows:
        obs = o["obs"]
        opts = o["opts"]
        mt = torch.from_numpy
        # 样本 global 维度可能小于权重输入（旧数据对新观测）：训练期
        # train_bc._vec 同样右侧补零，这里保持同一口径。
        gin = np.asarray(obs["global"], np.float32)
        gwant = model.g[0].in_features
        if gin.shape[0] < gwant:
            gin = np.pad(gin, (0, gwant - gin.shape[0]))
        elif gin.shape[0] > gwant:
            gin = gin[:gwant]
        with torch.no_grad():
            logits, _ = model(
                mt(gin).unsqueeze(0),
                mt(np.asarray(obs["hand"], np.float32)).unsqueeze(0),
                mt(np.asarray(obs["hand_mask"], np.uint8)).unsqueeze(0),
                mt(np.asarray(obs["board"], np.float32)).unsqueeze(0),
                mt(np.asarray(obs["board_mask"], np.uint8)).unsqueeze(0),
                mt(np.asarray(obs["history"], np.float32)).unsqueeze(0),
                mt(np.asarray(opts["features"], np.float32)).unsqueeze(0),
                mt(np.asarray(opts["mask"], np.uint8)).unsqueeze(0),
            )
        tc = int(logits.argmax(-1))
        jl = json_forward(spec, obs, opts)
        jc = int(np.argmax(jl))
        tmax = float(logits.max())
        jmax = float(jl.max())
        ok = tc == jc and abs(tmax - jmax) < 2e-3
        mismatch += 0 if ok else 1
        out_rows.append({
            "obs": obs, "opts": opts,
            "torch_choice": tc, "json_choice": jc,
            "chosen": int(o["chosen"]), "chosen_type": o.get("chosen_type", ""),
            "torch_logit": round(tmax, 6), "json_logit": round(jmax, 6),
        })

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump({"rows": out_rows}, f, ensure_ascii=False)
    print(f"samples={len(out_rows)} mismatch={mismatch} wrote {args.out}")
    if mismatch:
        for r in out_rows:
            if r["torch_choice"] != r["json_choice"]:
                print("  MISMATCH torch=%d json=%d chosen=%d %s" % (
                    r["torch_choice"], r["json_choice"], r["chosen"],
                    r["chosen_type"]))
                break


if __name__ == "__main__":
    main()