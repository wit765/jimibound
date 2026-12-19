#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""关键词覆盖审计：卡面关键词 ↔ 引擎字段。

用法：
    python tools/audit_keywords.py            # 汇总
    python tools/audit_keywords.py -v         # 列出缺字段的卡号
    python tools/audit_keywords.py --kw 伏击  # 只看某个关键词

判定口径（刻意保守，只做「有没有」不做「对不对」）：
  1. 卡面：data/cards.csv 的 description 里出现 [关键词] 或 [关键词N]。
  2. 引擎条目：scripts/BattleSim.gd 里存在 "cid": { ... } 或以 "cid" 为键的字典项。
  3. 引擎字段：该卡的条目所在行内出现 data/keywords_apk.json 里登记的 engine_field 任一片段。

输出三类：
  MISSING_CARD   卡面有关键词，但引擎里找不到这张卡
  MISSING_FIELD  卡在引擎里，但条目行内没有该关键词对应字段
  OK
"""
import argparse
import csv
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CSV = ROOT / "data" / "cards.csv"
ENGINE = ROOT / "scripts" / "BattleSim.gd"
KWJSON = ROOT / "data" / "keywords_apk.json"

# 卡面标记 -> keywords_apk.json 的 token
ALIAS = {
    "强攻": "强攻", "坚守": "坚守", "法盾": "法盾", "狩猎": "狩猎",
    "缴械": "缴械", "强化": "强化", "洞察": "洞察", "回响": "回响",
}

# 这些关键词在引擎里由 ops / ExtraEffects / 构筑层表达，不是单个字段，
# 强行统计会把「已实现」误报成 0%，故单列不参与覆盖率。
SKIP = {"获得", "眩晕", "亮出", "燃烧", "百炼", "流转", "鼓舞", "洞察",
        "绝念", "灵便", "唯我"}


def norm(tok: str) -> str:
    """去掉尾部的数字/颜色参数：强攻2 -> 强攻，强化3橙色 -> 强化。"""
    m = re.match(r"^([^\d]+)", tok)
    return m.group(1) if m else tok


def load_keywords():
    data = json.loads(KWJSON.read_text(encoding="utf-8"))
    reg = {}
    for k in data["keywords"]:
        reg[k["token"]] = k
    return reg


def load_cards():
    rows = []
    with CSV.open(encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            desc = r.get("description") or ""
            kws = {norm(t) for t in re.findall(r"\[([^\]\[]{1,10})\]", desc)}
            # 只保留登记过的关键词，滤掉 [A]/[C]/[S] 这类符号
            rows.append((r["id"], kws))
    return rows


def index_engine():
    """cid -> 该卡在引擎里的一段文本（多行字典项按 240 字符窗口截取）。"""
    idx = {}
    for path in sorted((ROOT / "scripts").glob("*.gd")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r'"([a-z]{2,4}-\d{3}[a-z]?-\d{3})"\s*:\s*\{', text):
            win = text[m.start():m.start() + 240]
            idx.setdefault(m.group(1), "")
            idx[m.group(1)] += "\n" + win
    return idx


def field_hit(line: str, spec: dict) -> bool:
    field = (spec.get("engine_field") or "").strip()
    if not field or field.startswith("("):
        return False
    # engine_field 可能是 "a / b / c"
    parts = [p.strip() for p in re.split(r"[/,、]", field) if p.strip()]
    for p in parts:
        p = p.split(" ")[0].strip()
        if len(p) < 3:
            continue
        if p in line:
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("--kw", default="")
    args = ap.parse_args()

    reg = load_keywords()
    cards = load_cards()
    eng = index_engine()

    stat = defaultdict(lambda: Counter())
    missing_field = defaultdict(list)
    missing_card = defaultdict(list)

    for cid, kws in cards:
        for kw in kws:
            if kw not in reg:
                continue
            stat[kw]["cards"] += 1
            line = eng.get(cid)
            if line is None:
                stat[kw]["no_card"] += 1
                missing_card[kw].append(cid)
            elif field_hit(line, reg[kw]):
                stat[kw]["ok"] += 1
            else:
                stat[kw]["no_field"] += 1
                missing_field[kw].append(cid)

    print("关键词覆盖审计（卡面 → 引擎字段）")
    print(f"  卡表 {CSV.name} · 引擎 scripts/*.gd · 条目 {len(eng)}")
    print("  说明：覆盖率只表示「引擎条目里出现了关键词登记字段名」，不代表语义正确；")
    print("        以 ops/构筑层表达的关键词单列在下表末尾，不计入合计。")
    print()
    hdr = f"{'关键词':<6}{'卡数':>6}{'有字段':>8}{'缺字段':>8}{'无条目':>8}  覆盖率"
    print(hdr)
    print("-" * len(hdr) + "------")
    total_c = total_ok = 0
    skipped = []
    for kw in sorted(stat, key=lambda k: -stat[k]["cards"]):
        if args.kw and kw != args.kw:
            continue
        s = stat[kw]
        if kw in SKIP:
            skipped.append((kw, s))
            continue
        total_c += s["cards"]
        total_ok += s["ok"]
        cov = 100.0 * s["ok"] / s["cards"] if s["cards"] else 0.0
        print(f"{kw:<8}{s['cards']:>6}{s['ok']:>8}{s['no_field']:>8}{s['no_card']:>8}  {cov:5.1f}%")
    if total_c:
        print("-" * len(hdr) + "------")
        print(f"{'合计':<8}{total_c:>6}{total_ok:>8}"
              f"{total_c - total_ok:>8}{'':>8}  {100.0 * total_ok / total_c:5.1f}%")
    if skipped:
        print("\n不参与统计（由 ops / ExtraEffects / 构筑层表达）：")
        for kw, s in skipped:
            print(f"  {kw:<6}{s['cards']:>5} 张")

    if args.verbose:
        for kw in sorted(stat, key=lambda k: -stat[k]["cards"]):
            if args.kw and kw != args.kw:
                continue
            if missing_field[kw]:
                print(f"\n[{kw}] 有条目但缺字段（{len(missing_field[kw])}）：")
                print("  " + " ".join(sorted(missing_field[kw])[:40]))
            if missing_card[kw]:
                print(f"\n[{kw}] 无引擎条目（{len(missing_card[kw])}）：")
                print("  " + " ".join(sorted(missing_card[kw])[:40]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
