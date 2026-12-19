#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""汇总 sim_bench.gd 各分片战报：python tools/aggregate_reports.py [目录=res://reports 对应项目 reports/]"""
import glob
import io
import json
import os
import sys

d = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "reports")
shards = sorted(glob.glob(os.path.join(d, "shard*.json")))
if not shards:
    print("未找到 shard*.json 于 %s" % d)
    sys.exit(1)

games = []
for p in shards:
    with io.open(p, encoding="utf-8") as f:
        games.extend(json.load(f)["games"])

n = len(games)
w0 = sum(1 for g in games if g["winner"] == 0)
w1 = sum(1 for g in games if g["winner"] == 1)
und = n - w0 - w1
avg_turn = sum(g["turn"] for g in games) / float(n)
avg_steps = sum(g["steps"] for g in games) / float(n)
avg_ms = sum(g["ms"] for g in games) / float(n)
avg_s0 = sum(g["score0"] for g in games) / float(n)
avg_s1 = sum(g["score1"] for g in games) / float(n)

print("=== 胜率推演汇总 · %s ===" % os.path.abspath(d))
print("对局数 %d（来自 %d 个分片）" % (n, len(shards)))
print("side0 胜 %d（%.1f%%） / side1 胜 %d（%.1f%%） / 未分 %d" % (
    w0, 100.0 * w0 / n, w1, 100.0 * w1 / n, und))
print("平均回合 %.1f · 平均步数 %.0f · 单局 %.0f ms" % (avg_turn, avg_steps, avg_ms))
print("平均比分 side0 %.1f : side1 %.1f" % (avg_s0, avg_s1))
