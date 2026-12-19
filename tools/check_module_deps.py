#!/usr/bin/env python3
"""模块依赖检查：拆分出的模块不得反向 preload BattleSim.gd。

允许的入口/集成层（白名单）：
  BattleScreen.gd / StartScreen.gd / DecisionInterface.gd / MatchServer.gd

用法：python tools/check_module_deps.py
"""
from __future__ import annotations

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIM = "res://scripts/BattleSim.gd"
WHITELIST = {
    "scripts/BattleScreen.gd",
    "scripts/StartScreen.gd",
    "scripts/DecisionInterface.gd",
    "scripts/MatchServer.gd",
}
PAT = re.compile(r'(?:preload|load)\(\s*["\']' + re.escape(SIM) + r'["\']\s*\)')


def main() -> int:
    bad: list[str] = []
    scripts = os.path.join(ROOT, "scripts")
    for fn in sorted(os.listdir(scripts)):
        if not fn.endswith(".gd"):
            continue
        rel = f"scripts/{fn}"
        if rel in WHITELIST:
            continue
        with open(os.path.join(scripts, fn), encoding="utf-8", errors="replace") as f:
            text = f.read()
        if PAT.search(text):
            bad.append(rel)
    if bad:
        print("FAIL: 以下模块反向依赖 BattleSim（应改为 static func(sim: Variant, ...)）：")
        for p in bad:
            print(f"  {p}")
        return 1
    print("OK: 无模块反向 preload BattleSim")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())