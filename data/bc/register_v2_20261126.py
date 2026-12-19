#!/usr/bin/env python3
"""把 v2 老师重训的 BC 权重换装为标准档，并登记 3 套新卡组 + 狂野放逐之刃。

默认 dry-run，只打印计划；确认后加 --apply 执行：
  .venv/Scripts/python.exe data/bc/register_v2_20261126.py
  .venv/Scripts/python.exe data/bc/register_v2_20261126.py --apply
"""
from __future__ import annotations

import json
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NEW = os.path.join(ROOT, "data", "policy_bc", "model_bc_v2_20261126.json")
DST = os.path.join(ROOT, "data", "policy_bc", "model_bc_std.json")
REG = os.path.join(ROOT, "data", "policy_bc", "deck_models.json")
BACKUP = os.path.join(ROOT, "data", "policy_bc", "_backup_bc_20261126")

# 签名来自 tools/_deck_sigs.gd（2026-11-26）。
ENTRIES = [
    ("normal", "9c82a75f9e525829", {"label": "沙漠皇帝", "legend": "sfd-247-221",
                                    "bc": "res://data/policy_bc/model_bc_std.json"}),
    ("normal", "8fda3230392aec8b", {"label": "愁云使者", "legend": "unl-193-219",
                                    "bc": "res://data/policy_bc/model_bc_std.json"}),
    ("normal", "7983424c3e84c3be", {"label": "痛苦之拥", "legend": "rad-153-167",
                                    "bc": "res://data/policy_bc/model_bc_std.json"}),
    ("wild", "d19ccfaec2eb2c8d", {"label": "放逐之刃", "legend": "rad-173-167",
                                  "bc": "res://data/policy_bc/model_bc_std.json"}),
]


def main() -> int:
    apply = "--apply" in sys.argv
    if not os.path.exists(NEW):
        print(f"缺少新权重：{NEW}")
        return 1
    with open(NEW, encoding="utf-8") as f:
        model = json.load(f)
    dims = model.get("dims", {})
    print(f"新权重 {NEW}")
    print(f"  source={model.get('source')} best_val_top1={model.get('best_val_top1')}")
    print(f"  global={dims.get('global')} hand={dims.get('hand')} board={dims.get('board')}")
    if int(dims.get("global", 0)) != 1071:
        print("  ! global 维不是 1071，拒绝换装")
        return 2

    with open(REG, encoding="utf-8") as f:
        reg = json.load(f)
    for fmt, sig, entry in ENTRIES:
        old = reg.get(fmt, {}).get(sig)
        print(f"  {fmt} {sig} {entry['label']}: "
              + (f"覆盖 {old.get('label')}" if old else "新增"))
        if apply:
            reg.setdefault(fmt, {})[sig] = entry

    print(f"换装：{DST} ← {NEW}")
    if apply:
        os.makedirs(BACKUP, exist_ok=True)
        if os.path.exists(DST):
            shutil.copyfile(DST, os.path.join(BACKUP, "model_bc_std_1063.json"))
        shutil.copyfile(NEW, DST)
        tmp = REG + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(reg, f, ensure_ascii=False, indent=2)
        os.replace(tmp, REG)
        print(f"  备份旧权重 → {BACKUP}/model_bc_std_1063.json")
        print("  已写入 deck_models.json")
    else:
        print("  (dry-run；加 --apply 执行)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())