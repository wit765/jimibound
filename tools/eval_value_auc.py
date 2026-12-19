#!/usr/bin/env python3
"""BC value/win 头验收：整体与分回合 AUC + 校准（ECE）。

用法：
  .venv/Scripts/python.exe tools/eval_value_auc.py \
    --ckpt data/bc/bc_model_v2_20261126.pt \
    --data "data/bc/*_v2_20261126/*.jsonl.gz" \
    --max-rows 120000 --out reports/value_auc_20261126.json
"""
from __future__ import annotations

import argparse
import glob
import json
import math
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_bc import BCModel, BCDataset, load_rows  # noqa: E402


def auc_score(y: np.ndarray, s: np.ndarray) -> float:
    """秩和 AUC（处理同分：平均秩）。"""
    n1 = int((y > 0.5).sum())
    n0 = int(len(y) - n1)
    if n1 == 0 or n0 == 0:
        return float("nan")
    order = np.argsort(s, kind="mergesort")
    ranks = np.empty(len(s), dtype=np.float64)
    xs = s[order]
    i = 0
    while i < len(xs):
        j = i
        while j + 1 < len(xs) and xs[j + 1] == xs[i]:
            j += 1
        ranks[order[i:j + 1]] = (i + j) / 2.0 + 1.0
        i = j + 1
    return float((ranks[y > 0.5].sum() - n1 * (n1 + 1) / 2.0) / (n1 * n0))


def ece_score(y: np.ndarray, p: np.ndarray, bins: int = 10) -> float:
    idx = np.clip((p * bins).astype(int), 0, bins - 1)
    e = 0.0
    for b in range(bins):
        m = idx == b
        if not m.any():
            continue
        e += abs(float(y[m].mean()) - float(p[m].mean())) * float(m.mean())
    return float(e)


def bucket_of(turn: np.ndarray) -> np.ndarray:
    return np.where(turn <= 3, "1-3", np.where(turn <= 6, "4-6",
                    np.where(turn <= 9, "7-9", "10+")))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/bc/bc_model_v2_20261126.pt")
    ap.add_argument("--data", required=True)
    ap.add_argument("--max-rows", type=int, default=120000)
    ap.add_argument("--max-per-shard", type=int, default=0)
    ap.add_argument("--batch", type=int, default=512)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--out", default="reports/value_auc.json")
    args = ap.parse_args()

    paths = sorted(set(sum((glob.glob(g) for g in args.data.split(",")), [])))
    if not paths:
        raise SystemExit(f"没有匹配到文件：{args.data}")
    ck = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    model = BCModel(**ck.get("cfg", {}))
    state = {k: v for k, v in ck["model"].items() if not k.startswith("value.")}
    model.load_state_dict(state, strict=False)
    model.eval().to(args.device)

    data = load_rows(paths, args.max_rows, args.max_per_shard)
    n = len(data["chosen"])
    ds = BCDataset(data, np.arange(n))
    dl = torch.utils.data.DataLoader(ds, batch_size=args.batch, shuffle=False, num_workers=0)
    logits: list[np.ndarray] = []
    with torch.no_grad():
        for batch in dl:
            g, h, hm, b, bm, hist = [x.to(args.device) for x in batch[:6]]
            s = model.encode(g, h, hm, b, bm, hist)
            logits.append(model.win(s).squeeze(-1).float().cpu().numpy())
    logit = np.concatenate(logits)
    y = data["win"].astype(np.float64)
    p = 1.0 / (1.0 + np.exp(-logit))
    turn = np.rint(data["global"][:, 0] * 20.0)
    buck = bucket_of(turn)

    out: dict = {"rows": int(n), "ckpt": args.ckpt,
                 "overall": {"auc": auc_score(y, logit), "ece": ece_score(y, p),
                             "pos_rate": float(y.mean())},
                 "buckets": {}}
    for name in ("1-3", "4-6", "7-9", "10+"):
        m = buck == name
        if m.sum() < 50:
            continue
        out["buckets"][name] = {
            "rows": int(m.sum()), "pos_rate": float(y[m].mean()),
            "auc": auc_score(y[m], logit[m]), "ece": ece_score(y[m], p[m])}
    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=2)
    print(json.dumps(out, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())