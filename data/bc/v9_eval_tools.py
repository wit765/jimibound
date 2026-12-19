#!/usr/bin/env python3
"""v9 流水线的评测解析工具（纯标准库）。

两个子命令：

  weak    全矩阵锚点输出 → 选弱对位，写 FOCUS_PAIRS=... 的环境文件。
  compare 终评输出 → 与 v8 基线对比，给出是否换装的判定。

输入是 `tools/ppo_anchor_eval.sh` 的 stdout（EVAL_PPO 汇总行 + `p<idx>: ... wr=` 明细）。
"""
from __future__ import annotations

import argparse
import glob
import json
import re
import sys

RE_PAIR = re.compile(r"^\s*p(\d+): policy=(\d+) heur=(\d+) draws=(\d+) wr=([\d.]+)")
RE_TOTAL = re.compile(
    r"EVAL_PPO .*?policy_wins=(\d+) heur_wins=(\d+) draws=(\d+) "
    r"policy_winrate=([\d.]+)")


def load_pairings(js_path: str) -> list[tuple[str, str]]:
    """从 eval_ppo.js 读取 STD_PAIRINGS（78 条无序对位），顺序即 p 下标。"""
    src = open(js_path, encoding="utf-8").read()
    m = re.search(r"const STD_PAIRINGS = \[(.*?)\n\];", src, re.S)
    if not m:
        raise SystemExit("找不到 STD_PAIRINGS")
    pairs = re.findall(r"\['([^']+)', '([^']+)'\]", m.group(1))
    if len(pairs) != 78:
        raise SystemExit("STD_PAIRINGS 数量异常：%d（应为 78）" % len(pairs))
    return pairs


def parse_files(patterns: list[str]):
    """聚合多个评测输出。返回 (按 p 的胜场, 总胜场)。"""
    paths: list[str] = []
    for pat in patterns:
        paths.extend(sorted(glob.glob(pat)))
    agg: dict[int, dict] = {}
    tot = {"pw": 0, "hw": 0, "dr": 0}
    for p in paths:
        try:
            f = open(p, encoding="utf-8", errors="replace")
        except OSError:
            continue
        for ln in f:
            m = RE_PAIR.match(ln)
            if m:
                i = int(m.group(1))
                d = agg.setdefault(i, {"pw": 0, "hw": 0, "dr": 0})
                d["pw"] += int(m.group(2))
                d["hw"] += int(m.group(3))
                d["dr"] += int(m.group(4))
                continue
            m = RE_TOTAL.search(ln)
            if m:
                tot["pw"] += int(m.group(1))
                tot["hw"] += int(m.group(2))
                tot["dr"] += int(m.group(3))
        f.close()
    return agg, tot


def _wr(pw: float, hw: float) -> float:
    n = pw + hw
    return pw / n if n else 0.0


def cmd_weak(args) -> int:
    pairings = load_pairings(args.js)
    agg, tot = parse_files([args.eval])
    rows = []
    for i, (a, b) in enumerate(pairings):
        d = agg.get(i)
        if not d:
            continue
        n = d["pw"] + d["hw"]
        if n < args.min_games:
            continue
        rows.append({"p": i, "a": a, "b": b, "n": n, "wr": _wr(d["pw"], d["hw"])})
    if not rows:
        print("没有可用的对位数据", file=sys.stderr)
        return 2
    rows.sort(key=lambda r: r["wr"])
    weak = rows[: args.count]
    focus = []
    for r in weak:
        focus.append("%s|%s" % (r["a"], r["b"]))
        focus.append("%s|%s" % (r["b"], r["a"]))
    with open(args.out, "w", encoding="utf-8") as f:
        f.write('FOCUS_PAIRS="%s"\n' % ",".join(focus))
    payload = {
        "files": args.eval,
        "total": tot,
        "overall_wr": _wr(tot["pw"], tot["hw"]),
        "weak_pairs": weak,
        "focus_pairs": focus,
        "all_pairs": rows,
    }
    with open(args.json, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, indent=1)
    print("overall=%.3f games=%d weak=%d"
          % (payload["overall_wr"], tot["pw"] + tot["hw"], len(weak)))
    for r in weak:
        print("  p%-2d %s|%s  %.1f%%  n=%d"
              % (r["p"], r["a"], r["b"], 100 * r["wr"], r["n"]))
    return 0


def _summary(patterns: list[str]):
    agg, tot = parse_files(patterns)
    n = tot["pw"] + tot["hw"]
    return {
        "pw": tot["pw"], "hw": tot["hw"], "draws": tot["dr"],
        "games": n, "wr": _wr(tot["pw"], tot["hw"]), "pairs": agg,
    }


def cmd_compare(args) -> int:
    v12 = _summary([args.v9_12])
    vfull = _summary([args.v9_full]) if args.v9_full else None
    bfull = _summary([args.base_full]) if args.base_full else None

    base12 = args.base12_wr
    d12 = v12["wr"] - base12
    dfull = (vfull["wr"] - bfull["wr"]) if (vfull and bfull) else None

    if vfull and bfull:
        # 全矩阵是产品面（13 套全对位），12 对位是历史可比口径。
        # 允许某一项小幅回落，但另一项必须给出有意义的提升。
        if dfull >= args.gain_full and d12 >= -args.tol12:
            improved, nonregress = True, True
        elif d12 >= args.gain12 and dfull >= -args.tol_full:
            improved, nonregress = True, True
        else:
            improved = False
            nonregress = d12 >= -args.tol12 and dfull >= -args.tol_full
    else:
        nonregress = d12 >= -args.tol12
        improved = d12 >= args.gain12

    apply = bool(args.parity_ok and nonregress and improved)
    out = {
        "base12": base12,
        "v9_12": v12,
        "delta12": d12,
        "base_full": bfull,
        "v9_full": vfull,
        "delta_full": dfull,
        "tol12": args.tol12,
        "tol_full": args.tol_full,
        "gain12": args.gain12,
        "gain_full": args.gain_full,
        "nonregress": nonregress,
        "improved": improved,
        "parity_ok": bool(args.parity_ok),
        "apply": apply,
    }
    with open(args.json, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("12pair: v9=%.3f (%d-%d) vs v8=%.3f  delta=%+.3f"
          % (v12["wr"], v12["pw"], v12["hw"], base12, d12))
    if vfull and bfull:
        print("full  : v9=%.3f (%d-%d) vs v8=%.3f  delta=%+.3f"
              % (vfull["wr"], vfull["pw"], vfull["hw"], bfull["wr"], dfull))
    else:
        print("full  : 缺少基线或 v9 全矩阵数据，只用 12 对位判定")
    print("nonregress=%s improved=%s parity=%s apply=%s"
          % (nonregress, improved, args.parity_ok, apply))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    w = sub.add_parser("weak")
    w.add_argument("--eval", required=True, help="评测输出 glob")
    w.add_argument("--js", default="tools/eval_ppo.js")
    w.add_argument("--count", type=int, default=24, help="取最弱的前 N 条无序对位")
    w.add_argument("--min-games", type=int, default=30)
    w.add_argument("--out", required=True, help="FOCUS_PAIRS 环境文件")
    w.add_argument("--json", required=True)
    w.set_defaults(func=cmd_weak)

    c = sub.add_parser("compare")
    c.add_argument("--v9-12", required=True)
    c.add_argument("--v9-full", default="")
    c.add_argument("--base-full", default="")
    c.add_argument("--base12-wr", type=float, default=0.579)
    c.add_argument("--parity-ok", type=int, default=0)
    c.add_argument("--tol12", type=float, default=0.008)
    c.add_argument("--tol-full", type=float, default=0.003)
    c.add_argument("--gain12", type=float, default=0.005)
    c.add_argument("--gain-full", type=float, default=0.004)
    c.add_argument("--json", required=True)
    c.set_defaults(func=cmd_compare)

    args = ap.parse_args()
    args.js = getattr(args, "js", "tools/eval_ppo.js")
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())