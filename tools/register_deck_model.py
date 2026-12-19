#!/usr/bin/env python3
"""按主牌签名登记训练权重（2026-11-24）。

签名 = 排序后主牌 id 列表的 SHA-256 前 16 位。训练 actor 读的是
user://decks.json 里的卡组记录，所以登记时用那份记录的主牌即可。

例子：
  # 已知签名
  python tools/register_deck_model.py --format normal --signature 91b8feec4defd211 \
      --kind ppo --path res://data/policy_bc/model_ppo_std.json \
      --legend ogn-310-298 --label 腕豪

  # 或直接从主牌 JSON 数组算签名
  python tools/register_deck_model.py --format normal --deck-file deck.json \
      --kind ppo --path res://data/policy_bc/model_ppo_std.json --label 腕豪

未登记的签名在开始页只有「入门」档。
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os

REG = "data/policy_bc/deck_models.json"


_BASE_MAP = None


def _base_map() -> dict:
    """id -> 基卡身份（public_code 去掉异画后缀/斜杠/星号）。
    与 GDScript DeckStore.base_card_code 同口径；跨系列重印的 print family
    可能比这里更宽，登记时优先用界面显示的签名（--signature）。"""
    global _BASE_MAP
    if _BASE_MAP is not None:
        return _BASE_MAP
    _BASE_MAP = {}
    if not os.path.exists("data/cards.json"):
        return _BASE_MAP
    with open("data/cards.json", encoding="utf-8") as f:
        data = json.load(f)
    cards = data if isinstance(data, list) else data.get("cards", [])
    for c in cards:
        if not isinstance(c, dict):
            continue
        cid = str(c.get("id", ""))
        raw = str(c.get("public_code") or c.get("code") or "")
        x = raw.strip().upper().replace(" ", "").strip("[]")
        x = x.split("/")[0].replace("*", "")
        base = x.rstrip("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        _BASE_MAP[cid] = base or cid
    return _BASE_MAP


def deck_signature(deck: list) -> str:
    by = _base_map()
    keys = sorted(by.get(str(x), str(x)) for x in deck)
    return hashlib.sha256(",".join(keys).encode("utf-8")).hexdigest()[:16]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--format", choices=["normal", "wild"], required=True)
    ap.add_argument("--signature", default="",
                    help="主牌签名；与 --deck-file 二选一")
    ap.add_argument("--deck-file", default="",
                    help="主牌 id 的 JSON 数组文件；自动计算签名")
    ap.add_argument("--kind", choices=["bc", "ppo"], required=True)
    ap.add_argument("--path", required=True,
                    help="权重 JSON 路径，通常 res://data/policy_bc/...")
    ap.add_argument("--legend", default="", help="传奇 id（仅元数据）")
    ap.add_argument("--label", default="", help="UI 显示用传奇名（可选）")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    sig = args.signature.strip().lower()
    if not sig and args.deck_file:
        with open(args.deck_file, encoding="utf-8") as f:
            deck = json.load(f)
        if not isinstance(deck, list):
            raise SystemExit("--deck-file 必须是主牌 id 的 JSON 数组")
        sig = deck_signature(deck)
        print(f"signature {sig}")
    if not sig:
        raise SystemExit("需要 --signature 或 --deck-file")

    if not os.path.exists(REG):
        raise SystemExit(f"找不到注册表：{REG}")
    with open(REG, encoding="utf-8") as f:
        data = json.load(f)

    data["version"] = 2
    fmt = data.setdefault(args.format, {})
    entry = fmt.setdefault(sig, {})
    if args.label:
        entry["label"] = args.label
    if args.legend:
        entry["legend"] = args.legend
    entry[args.kind] = args.path
    if args.dry_run:
        print(json.dumps(data, ensure_ascii=False, indent=2))
        return

    tmp = REG + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.replace(tmp, REG)
    print(f"registered {args.format}/{sig}/{args.kind} -> {args.path}")


if __name__ == "__main__":
    main()