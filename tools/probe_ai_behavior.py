#!/usr/bin/env python3
"""从 AI_TRACE 统计「主阶段打出后落在哪里」的行为探针。

用法：
  python tools/probe_ai_behavior.py --trace reports/trace.txt \
      --card sfd-025-221 --card unl-120-219

输出每个卡：打出次数、落基地、落战场（bf0/bf1/bf2）、其他。
只依赖标准库；trace 由 AIPlanner._trace_decision 写（AI_TRACE=<file>）。
"""
from __future__ import annotations

import argparse
import collections
import json
import sys


def unit_map(parts: list[str]) -> dict[str, dict[str, str]]:
    for seg in parts:
        if not seg.startswith("u="):
            continue
        out: dict[str, dict[str, str]] = {}
        body = seg[2:]
        if not body:
            return out
        for item in body.split(","):
            f = item.split(":")
            if len(f) >= 4:
                out[f[0]] = {"cid": f[1], "side": f[2], "loc": f[3]}
        return out
    return {}


def hand_of(parts: list[str]) -> list[str]:
    for seg in parts:
        if seg.startswith("hand="):
            body = seg[5:]
            return body.split(",") if body else []
    return []


def action_of(parts: list[str]) -> dict:
    raw = parts[-1]
    if not raw.startswith("a="):
        return {}
    try:
        return json.loads(raw[2:])
    except json.JSONDecodeError:
        return {}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--trace", required=True)
    ap.add_argument("--card", action="append", default=[],
                    help="要统计的手牌卡 id，可重复")
    ap.add_argument("--hero", action="append", default=[],
                    help="要统计的英雄槽卡 id，可重复")
    args = ap.parse_args()

    try:
        lines = open(args.trace, encoding="utf-8", errors="replace").read().splitlines()
    except OSError as exc:
        print(f"probe: 无法读取 {args.trace}: {exc}", file=sys.stderr)
        return 2

    cards = set(args.card)
    heroes = set(args.hero)
    stats: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)

    for i, line in enumerate(lines):
        parts = line.split("|")
        if len(parts) < 10 or not parts[0].startswith("M"):
            continue
        act = action_of(parts)
        ty = str(act.get("type", ""))
        hand = hand_of(parts)
        cur = unit_map(parts)
        nxt = unit_map(lines[i + 1].split("|")) if i + 1 < len(lines) else {}
        new_ids = [uid for uid in nxt if uid not in cur]

        target = ""
        if ty == "play":
            hi = int(act.get("hi", -1))
            if 0 <= hi < len(hand):
                target = hand[hi]
            if target not in cards:
                continue
        elif ty == "hero":
            # 英雄动作自身不带 cid；用新出现的单位反查。
            for uid in new_ids:
                if nxt[uid]["cid"] in heroes:
                    target = nxt[uid]["cid"]
                    break
            if target not in heroes:
                continue
        else:
            continue

        loc = "?"
        for uid in new_ids:
            u = nxt[uid]
            if u["cid"] == target:
                loc = u["loc"]
                break
        bucket = "base" if loc == "base" else (
            "bf" if loc.startswith("bf") else "other")
        stats[target][bucket] += 1
        stats[target]["plays"] += 1

    rc = 0
    for cid in sorted(set(args.card) | set(args.hero)):
        c = stats.get(cid)
        if not c:
            print(f"{cid}: 未出现")
            continue
        plays = c["plays"]
        base = c["base"]
        bf = c["bf"]
        other = c["other"]
        pct = (100.0 * base / plays) if plays else 0.0
        print(f"{cid}: plays={plays} base={base} ({pct:.1f}%) bf={bf} other={other}")
    return rc


if __name__ == "__main__":
    raise SystemExit(main())