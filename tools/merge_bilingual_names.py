#!/usr/bin/env python3
"""
把卡名统一为「中文 + 英文」双语口径，并补强卡组导入别名表。

设计（保持现有行为，纯增量）：
  name       显示名，统一为中文（26 张原本是英文/空的卡用官方中文名补齐）
  name_zh    中文名（机读）
  name_en    英文原名（机读，来自 _raw_cards_live.json；2 张缺的用别名表还原）
  name_full  「中文 (English)」双名字符串，供外部卡表对照 / 导出使用

  card_names.json 的 en / zh 别名表补入上述双人，导入时中文卡表、英文卡表、
  双名卡表都能解析到卡 id。

注意：data/cards.csv 是 Godot 的 csv_translation 导入源（列头被当 locale），
      **只改 name 列的值、不新增列**，否则会污染 translation 资源。

用法：python tools/merge_bilingual_names.py [--dry-run]
      python tools/merge_bilingual_names.py --restore   # 从 data/_backup_names 还原
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import shutil
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
BACKUP = DATA / "_backup_names"
EXPORT_DIR = DATA / "names"
REPORT = ROOT / "reports" / "bilingual_names_result.json"

CSV = DATA / "cards.csv"
FULL = DATA / "cards.json"
RAW = DATA / "_raw_cards_live.json"
RIFTREF = DATA / "_raw_riftref_catalog.json"   # 官方英文原名（原始大小写）
ALIASES = DATA / "card_names.json"
OVERRIDES = DATA / "card_name_overrides.json"
OFFICIAL_ZH = DATA / "riftatlas_zh_names.json"
POOLS = sorted(DATA.glob("godot_game_data*.json"))


def has_zh(s: str) -> bool:
    return any("\u4e00" <= ch <= "\u9fff" for ch in s)


def norm(s: str) -> str:
    x = str(s or "").replace("\t", " ").replace("\u00a0", " ").strip().lower()
    x = x.replace("\u2019", "'").replace("\u2018", "'")
    x = x.replace("\u201c", '"').replace("\u201d", '"')
    return " ".join(x.split())


def cdn_code(cid: str) -> str:
    p = cid.split("-")
    return f"{p[0].upper()}-{p[1].upper()}" if len(p) >= 2 else ""


def restore_en_case(s: str) -> str:
    """别名表里的英文名是规范化小写，还原成构筑站写法。"""
    s = ", ".join(p[:1].upper() + p[1:] for p in s.split(", "))
    return re.sub(r"\(([a-z]{1,3})\)", lambda m: "(" + m.group(1).upper() + ")", s)


def add_alias(table: dict, key: str, cid: str) -> None:
    k = norm(key)
    if not k or not cid:
        return
    table.setdefault(k, [])
    if cid not in table[k]:
        table[k].append(cid)


def backup(p: Path) -> None:
    BACKUP.mkdir(parents=True, exist_ok=True)
    (BACKUP / ".gdignore").write_text("", encoding="utf-8")
    dst = BACKUP / p.relative_to(DATA)
    if dst.exists():
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(p, dst)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--restore", action="store_true")
    args = ap.parse_args()

    if args.restore:
        n = 0
        for f in BACKUP.rglob("*"):
            if f.is_file() and f.name != ".gdignore":
                shutil.copy2(f, DATA / f.relative_to(BACKUP))
                n += 1
        print(f"已从 _backup_names 还原 {n} 个文件")
        return

    rows = list(csv.DictReader(CSV.open(encoding="utf-8-sig")))
    raw_by_id = {c["id"]: (c.get("name") or "").strip() for c in json.load(RAW.open(encoding="utf-8"))}
    catalog = json.load(RIFTREF.open(encoding="utf-8"))
    en_by_id = {c["id"]: (c.get("name") or "").strip() for c in catalog.get("cards", [])}
    al0 = json.load(ALIASES.open(encoding="utf-8"))
    en_alias_by_id: dict[str, list[str]] = {}
    for k, v in al0.get("en", {}).items():
        for i in v:
            en_alias_by_id.setdefault(i, []).append(k)
    ov = json.load(OVERRIDES.open(encoding="utf-8"))
    official = json.load(OFFICIAL_ZH.open(encoding="utf-8"))

    # 1) 构造 id -> 双语名
    table: dict[str, dict[str, str]] = {}
    for r in rows:
        cid = r["id"]
        old = (r["name"] or "").strip()
        rec = ov.get(cid, {})
        zh = old if has_zh(old) else (rec.get("name_zh") or old)
        # 英文原名优先 RiftRef 卡表；缺失时按「本地英文 name → 别名表」回退
        en = en_by_id.get(cid, "")
        if not en and re.search(r"[A-Za-z]", raw_by_id.get(cid, "")) and not has_zh(raw_by_id.get(cid, "")):
            en = raw_by_id[cid]
        if not en and en_alias_by_id.get(cid):
            en = restore_en_case(en_alias_by_id[cid][0])
        if not en:
            en = zh
        full = zh if (not en or en == zh or has_zh(en)) else f"{zh} ({en})"
        table[cid] = {"name": zh, "name_zh": zh, "name_en": en, "name_full": full}

    changed = [cid for cid, t in table.items()
               if t["name"] != next(r["name"] for r in rows if r["id"] == cid)]
    stat = {
        "cards": len(table),
        "name_changed_to_zh": len(changed),
        "name_en_has_latin": sum(1 for t in table.values() if re.search(r"[A-Za-z]", t["name_en"])),
        "name_full_dual": sum(1 for t in table.values() if "(" in t["name_full"]),
    }
    print("统计:", stat)
    print("中文补齐样本:", [(c, table[c]["name"], table[c]["name_en"]) for c in changed[:6]])
    if args.dry_run:
        return

    touched = [CSV, FULL, ALIASES] + POOLS
    for p in touched:
        backup(p)

    # 2) cards.csv：只更新 name 列的值（26 张），不新增列
    with CSV.open("r", encoding="utf-8-sig", newline="") as f:
        rd = csv.DictReader(f)
        cols = list(rd.fieldnames or [])
        csv_rows = list(rd)
    for r in csv_rows:
        r["name"] = table[r["id"]]["name"]
    with CSV.open("w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols)
        w.writeheader()
        w.writerows(csv_rows)

    # 3) cards.json：填 name_zh / name_en / name_full，name 统一中文
    full = json.load(FULL.open(encoding="utf-8"))
    arr = full if isinstance(full, list) else full.get("cards", [])
    for c in arr:
        t = table.get(c.get("id", ""))
        if not t:
            continue
        c["name"] = t["name"]
        c["name_zh"] = t["name_zh"]
        c["name_en"] = t["name_en"]
        c["name_full"] = t["name_full"]
    FULL.write_text(json.dumps(full, ensure_ascii=False, indent=1), encoding="utf-8")

    # 4) 运行时卡池：cards 列表 + legend/hero 同样处理
    pool_cards = 0
    for p in POOLS:
        d = json.load(p.open(encoding="utf-8"))
        items = []
        c = d.get("cards")
        if isinstance(c, list):
            items += c
        elif isinstance(c, dict):
            items += list(c.values())
        for key in ("legend", "hero"):
            v = d.get(key)
            if isinstance(v, dict):
                items.append(v)
            elif isinstance(v, list):
                items += [x for x in v if isinstance(x, dict)]
        n = 0
        for it in items:
            t = table.get(str(it.get("id", "")))
            if not t or "name" not in it:
                continue
            it["name"] = t["name"]
            it["name_zh"] = t["name_zh"]
            it["name_en"] = t["name_en"]
            it["name_full"] = t["name_full"]
            n += 1
        pool_cards += n
        p.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")
    stat["pool_entries_updated"] = pool_cards

    # 5) 导入别名表补强：en 加英文原名，zh 加中文名 + 官方中文别名 + 双名
    al = json.load(ALIASES.open(encoding="utf-8"))
    en_tab, zh_tab = al.setdefault("en", {}), al.setdefault("zh", {})
    before = (len(en_tab), len(zh_tab))
    for cid, t in table.items():
        add_alias(en_tab, t["name_en"], cid)
        add_alias(en_tab, t["name_full"], cid)
        add_alias(zh_tab, t["name_zh"], cid)
        add_alias(zh_tab, t["name_full"], cid)
        code = cdn_code(cid)
        off = official.get(code, "")
        if off:
            official_name = re.sub(r"\s*\([A-Za-z0-9-]+\)\s*$", "", off).strip()
            add_alias(zh_tab, official_name, cid)
    al["bilingual_merged_at"] = datetime.now().isoformat(timespec="seconds")
    al["bilingual_source"] = "data/card_name_overrides.json + data/riftatlas_zh_names.json + _raw_cards_live.json"
    ALIASES.write_text(json.dumps(al, ensure_ascii=False, indent=1), encoding="utf-8")
    stat["alias_keys_before"] = before
    stat["alias_keys_after"] = (len(en_tab), len(zh_tab))

    # 6) 可读双语卡表（独立目录 + .gdignore，避免 Godot 当 translation 导入）
    EXPORT_DIR.mkdir(parents=True, exist_ok=True)
    (EXPORT_DIR / ".gdignore").write_text("", encoding="utf-8")
    out = EXPORT_DIR / "cards_bilingual.csv"
    with out.open("w", encoding="utf-8-sig", newline="") as f:
        w = csv.writer(f)
        w.writerow(["id", "public_code", "set_id", "name", "name_zh", "name_en", "name_full"])
        for r in csv_rows:
            t = table[r["id"]]
            w.writerow([r["id"], r.get("public_code", ""), r.get("set_id", ""),
                        t["name"], t["name_zh"], t["name_en"], t["name_full"]])

    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps(stat | {"changed_ids": changed}, ensure_ascii=False, indent=1),
                      encoding="utf-8")
    print("完成，报告:", REPORT)
    print("双语卡表:", out)


if __name__ == "__main__":
    main()
