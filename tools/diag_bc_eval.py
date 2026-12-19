#!/usr/bin/env python3
"""BC 模型诊断：Top-k、标签歧义、按动作类型拆解（2026-11-20）。

回答两个问题：
  1. 现有准确率是「模型学不会」还是「标签本身有噪声/歧义」？
  2. 哪一类动作最值得优化？

用法：
  uv run --python 3.12 --with torch --with numpy python tools/diag_bc_eval.py \
      --ckpt data/bc/bc_model_multi.pt --data "data/bc/run_20261121/*.jsonl.gz"

歧义口径：同一局面下，如果多个合法选项的特征向量与「被选中的选项」完全相同，
模型无论怎么训都分不出来。dup_top1 把预测命中任意同特征选项都算对，
即这个模型的**理论天花板**。
"""
from __future__ import annotations

import argparse
import json
import os
import sys

import numpy as np
import torch
import torch.nn.functional as F

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from train_bc import BCDataset, BCModel, load_rows  # noqa: E402


def split_by_seed(seeds: np.ndarray, val_ratio: float):
    uniq = np.unique(seeds)
    rng = np.random.default_rng(42)
    rng.shuffle(uniq)
    n_val = max(1, int(len(uniq) * val_ratio))
    val = set(uniq[:n_val].tolist())
    is_val = np.array([int(s) in val for s in seeds])
    return np.where(~is_val)[0], np.where(is_val)[0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", default="data/bc/bc_model_multi.pt")
    ap.add_argument("--data", default="data/bc/run_20261121/*.jsonl.gz")
    ap.add_argument("--max-rows", type=int, default=120000)
    ap.add_argument("--max-per-shard", type=int, default=5000)
    ap.add_argument("--batch", type=int, default=512)
    ap.add_argument("--split", choices=["val", "all"], default="val")
    ap.add_argument("--device", default="cpu")
    args = ap.parse_args()

    ckpt = torch.load(args.ckpt, map_location="cpu", weights_only=False)
    print(f"ckpt={args.ckpt} best_val_top1={ckpt.get('best_val_top1')}")

    import glob
    paths = sorted(glob.glob(args.data))
    data = load_rows(paths, args.max_rows, args.max_per_shard)
    n = len(data["chosen"])
    print(f"rows={n} seeds={len(set(data['seed'].tolist()))}")

    _, val_idx = split_by_seed(data["seed"], 0.1)
    idx = np.arange(n) if args.split == "all" else val_idx
    print(f"split={args.split} rows={len(idx)}")

    model = BCModel().to(args.device)
    model.load_state_dict(ckpt["model"])
    model.eval()

    ds = BCDataset(data, idx)
    from torch.utils.data import DataLoader
    dl = DataLoader(ds, batch_size=args.batch, shuffle=False)

    k_list = [1, 2, 3, 5]
    hit_k = {k: 0 for k in k_list}
    dup_hit = 0
    dup_avail = 0          # 存在同特征重复选项的行数
    ambig_margin_ok = 0    # 选中项与最优项 logit 差 < 0.5 的行数（近似并列）
    total = 0
    by_type: dict[str, dict] = {}
    opt_hist: dict[str, list[int]] = {}
    ce_sum = 0.0

    with torch.no_grad():
        for g, h, hm, b, bm, hist, opts, mask, chosen, win, atype in dl:
            logits, _ = model(g, h, hm, b, bm, hist, opts, mask)
            _, order = torch.sort(logits, dim=-1, descending=True)
            pos = (order == chosen.unsqueeze(1)).nonzero(as_tuple=False)[:, 1]
            opt = opts.view(opts.size(0), 32, -1)
            cho = opt[torch.arange(opt.size(0)), chosen]        # B,42
            # 与选中项特征完全相同的其它合法选项数
            dup_cnt = ((opt - cho.unsqueeze(1)).abs().sum(-1) < 1e-6).sum(-1) - 1
            legal_n = mask.sum(-1)
            ce_sum += float(F.cross_entropy(logits, chosen, reduction="sum").item())

            for k in k_list:
                hit_k[k] += int((pos < k).sum().item())
            best = logits.argmax(-1)
            pred_same = ((opt[torch.arange(opt.size(0)), best] - cho).abs()
                         .sum(-1) < 1e-6)
            dup_hit += int(pred_same.sum().item())
            has_dup = dup_cnt > 0
            dup_avail += int(has_dup.sum().item())
            gap = (logits.max(-1).values - logits[torch.arange(len(chosen)), chosen])
            ambig_margin_ok += int((gap < 0.5).sum().item())

            for j in range(len(chosen)):
                t = str(atype[j])
                d = by_type.setdefault(t, {"n": 0, "top1": 0, "top3": 0, "top5": 0,
                                           "dup": 0, "dup_avail": 0,
                                           "legal": 0, "single": 0, "single_hit": 0,
                                           "gap_sum": 0.0})
                d["n"] += 1
                d["top1"] += int(pos[j] < 1)
                d["top3"] += int(pos[j] < 3)
                d["top5"] += int(pos[j] < 5)
                d["dup"] += int(pred_same[j])
                d["dup_avail"] += int(dup_cnt[j] > 0)
                d["legal"] += int(legal_n[j])
                d["gap_sum"] += float(gap[j])
                if int(legal_n[j]) == 1:
                    d["single"] += 1
                    d["single_hit"] += int(pos[j] < 1)
                opt_hist.setdefault(t, []).append(int(legal_n[j]))
            total += len(chosen)

    print(f"\n== overall rows={total} ce={ce_sum / max(1, total):.4f}")
    for k in k_list:
        print(f"  top{k}={hit_k[k] / max(1, total):.4f}")
    print(f"  dup_aware_top1={dup_hit / max(1, total):.4f}  "
          f"(rows_with_dup={dup_avail / max(1, total):.3f})")
    print(f"  chosen_within_0.5_of_best={ambig_margin_ok / max(1, total):.4f}")

    print("\n== by type")
    for t, d in sorted(by_type.items(), key=lambda kv: -kv[1]["n"]):
        n_t = d["n"]
        legal = d["legal"] / n_t
        print(f"  {t:12s} n={n_t:6d} top1={d['top1'] / n_t:.4f} "
              f"top3={d['top3'] / n_t:.4f} top5={d['top5'] / n_t:.4f} "
              f"dup1={d['dup'] / n_t:.4f} dup_avail={d['dup_avail'] / n_t:.3f} "
              f"avg_opts={legal:.2f} single={d['single']} "
              f"single_top1={(d['single_hit'] / max(1, d['single'])):.3f} "
              f"gap={d['gap_sum'] / n_t:.3f}")

    out = {
        "ckpt": args.ckpt, "split": args.split, "rows": total,
        "topk": {str(k): hit_k[k] / max(1, total) for k in k_list},
        "dup_aware_top1": dup_hit / max(1, total),
        "dup_avail": dup_avail / max(1, total),
        "by_type": {t: {"n": d["n"], "top1": d["top1"] / d["n"],
                        "top3": d["top3"] / d["n"], "top5": d["top5"] / d["n"],
                        "dup_aware_top1": d["dup"] / d["n"],
                        "dup_avail": d["dup_avail"] / d["n"]}
                    for t, d in by_type.items()},
    }
    op = os.path.splitext(args.ckpt)[0] + "_diag.json"
    with open(op, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=2)
    print(f"\nwrote {op}")


if __name__ == "__main__":
    main()