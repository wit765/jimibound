#!/usr/bin/env python3
"""GDScript 文件行数 ratchet（防止 BattleSim 拆分后回涨）。

用法：
  python tools/check_file_sizes.py            # 检查：任何文件不得高于基线
  python tools/check_file_sizes.py --init     # 初始化/更新基线（只允许下降）
  python tools/check_file_sizes.py --target   # 报告离目标还有多远

规则：
  · 基线文件 tools/file_size_baseline.json（{相对路径: 行数}）；
  · 已存在文件：当前行数 > 基线 → 失败（ratchet）；
  · 新文件：> 3000 行 → 失败；
  · --init 时若某文件高于旧基线，拒绝更新（需 --force 才覆盖）。
  · 目标：BattleSim 8000，其它业务 .gd 3000。
"""
from __future__ import annotations

import argparse
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASELINE = os.path.join(ROOT, "tools", "file_size_baseline.json")
HARD_TARGET = 3000
SIM_TARGET = 8000
SIM_PATH = "scripts/BattleSim.gd"


def scan() -> dict[str, int]:
    out: dict[str, int] = {}
    for dirpath, _dirnames, filenames in os.walk(os.path.join(ROOT, "scripts")):
        for fn in filenames:
            if not fn.endswith(".gd"):
                continue
            p = os.path.join(dirpath, fn)
            rel = os.path.relpath(p, ROOT).replace("\\", "/")
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    out[rel] = sum(1 for _ in f)
            except OSError:
                pass
    return out


def load() -> dict[str, int]:
    if not os.path.exists(BASELINE):
        return {}
    with open(BASELINE, encoding="utf-8") as f:
        return {str(k): int(v) for k, v in json.load(f).items()}


def save(data: dict[str, int]) -> None:
    os.makedirs(os.path.dirname(BASELINE), exist_ok=True)
    with open(BASELINE, "w", encoding="utf-8") as f:
        json.dump(dict(sorted(data.items())), f, ensure_ascii=False, indent=1)
        f.write("\n")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--init", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--target", action="store_true")
    args = ap.parse_args()
    cur = scan()
    base = load()

    if args.init:
        bad = [k for k, v in cur.items() if k in base and v > base[k]]
        if bad and not args.force:
            print("拒绝更新：以下文件比基线更大（先拆分/回退，或 --force）：")
            for k in bad:
                print(f"  {k}: {base[k]} -> {cur[k]}")
            return 1
        save(cur)
        print(f"baseline updated: {len(cur)} files")
        return 0

    if args.target:
        rows = sorted(cur.items(), key=lambda kv: kv[1], reverse=True)
        for k, v in rows:
            tgt = SIM_TARGET if k == SIM_PATH else HARD_TARGET
            if v > tgt:
                print(f"{k}: {v} (target {tgt}, +{v - tgt})")
        return 0

    failed = 0
    if not base:
        print("没有基线，先运行 --init")
        return 2
    for k, v in cur.items():
        if k not in base:
            if v > HARD_TARGET:
                print(f"新文件过大：{k} {v} > {HARD_TARGET}")
                failed += 1
            continue
        if v > base[k]:
            print(f"文件增长：{k} {base[k]} -> {v}")
            failed += 1
    # 基线里有、当前已不存在的文件不报错（拆分后删除是目标）
    if failed:
        print(f"FAIL: {failed} 个文件超过基线")
        return 1
    print(f"OK: {len(cur)} 个 .gd 文件均未超过基线")
    return 0


def target_mark(v: int, target: int) -> str:
    return f"(+{v-target})"


if __name__ == "__main__":
    raise SystemExit(main())