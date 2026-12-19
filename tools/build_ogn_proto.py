#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
OGN 回合制战棋原型生成器。

从 data/cards.json 取「起源 OGN」系列，产出：
    proto/battle.html          自包含可玩原型（数据内嵌，双击即玩）
    proto/thumbs/*.jpg         OGN 卡面缩略图
    data/playable_cards.json   可玩卡白名单 + 移速派生标注（供 Godot 复用）

设计口径见 docs/PLAN_v0_board_grid.md v0.2 · 5.4 / 5.5 / 5.6：
    - 严格回合制、逐单位下令（战棋手感），格子参与到达判定
    - 战斗按官方 Might 汇总对拼，无 HP，damage_this_turn 回合末清零
    - 移速两档：基础 1 格/回合；官方 [急速] / [游走] 关键字派生 2 格/回合
    - 官方 energy / might / power / domains 直接复用，不改数值

用法：
    python tools/build_ogn_proto.py                # 全量生成
    python tools/build_ogn_proto.py --no-thumbs    # 跳过缩略图（快速迭代）
"""
from __future__ import annotations

import argparse
import base64
import io
import json
import random
import re
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
PROTO = ROOT / "proto"
THUMB_DIR = PROTO / "thumbs"
TEMPLATE = PROTO / "battle.template.html"
OUTPUT = PROTO / "battle.html"

SET_ID = "OGN"
DECK_SIZE = 28
SEED = 20261110
# 费用曲线：保证前期有牌可出、后期有大哥，学习原型的可玩性约束
CURVE = {2: 5, 3: 6, 4: 6, 5: 5, 6: 4, 7: 2}
MOBILE = ("急速", "游走")
KW_RE = re.compile(r"\[([^\]\[]{1,8})\]")

# 棋盘上两个战场用真实 OGN 战场卡命名（效果未实现，仅用名称 + 原文展示）
BF_IDS = ["ogn-284-298", "ogn-275-298"]


def jdump(obj) -> str:
    """紧凑 JSON；转义 </ 以免提前闭合 <script>。"""
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


def keywords(card: dict) -> list[str]:
    return [m for m in KW_RE.findall(card.get("description") or "")
            if re.search(r"[\u4e00-\u9fff]", m) and m != "无文本"]


def is_playable(card: dict) -> bool:
    """可打出 = Unit + 有 energy/might + 非 Token/Basic。效果文本不在此判定。"""
    return ("Unit" in card["types"]
            and card.get("energy") is not None
            and card.get("might") is not None
            and not any(s in ("Token", "Basic") for s in card["super_types"]))


def slim(card: dict) -> dict:
    kw = keywords(card)
    wander = any(k.startswith("游走") for k in kw)
    mobile = any(k.startswith(MOBILE) for k in kw)
    play = is_playable(card)
    if not play:
        impl = "非单位卡 / 无数值，不可打出"
    elif card["language"] == "none":
        impl = "白板：数值直接生效"
    elif mobile:
        impl = "数值生效；移速档生效；其余技能文本未实现"
    else:
        impl = "数值生效；技能文本未实现"
    return {
        "id": card["id"],
        "name": card["name"],
        "code": card["public_code"],
        "types": card["types"],
        "rarity": card["rarity"],
        "domains": card["domains"],
        "energy": card["energy"],
        "might": card["might"],
        "power": card.get("power"),
        "desc": card["description"],
        "desc_zh": card.get("description_zh") or "",
        "lang": card["language"],
        "face": card["card_face_language"],
        "tags": card.get("tags") or [],
        "play": play,
        "move": 2 if mobile else 1,
        "wander": wander,
        "kw": kw[:8],
        "impl": impl,
        "img": "../" + card["image_file"],
        "abs": (ROOT / card["image_file"]).as_uri(),
    }


def build_deck(pool: list[dict]) -> list[str]:
    """从 OGN 可玩单位按费用曲线挑 28 张；白板 5 张 + 机动关键字各若干必进。"""
    rng = random.Random(SEED)
    playable = [c for c in pool if c["play"]]
    # 同名异画只留一张（按编号升序），避免卡组里出现 7 个亚索
    seen: set[str] = set()
    uniq = []
    for c in sorted(playable, key=lambda x: (x["id"])):
        if c["name"] in seen:
            continue
        seen.add(c["name"])
        uniq.append(c)

    picked: list[dict] = []
    picked_ids: set[str] = set()

    def add(c: dict) -> None:
        if c["id"] not in picked_ids:
            picked.append(c)
            picked_ids.add(c["id"])

    # T0：白板全量（WBS 5.1）
    for c in uniq:
        if c["lang"] == "none":
            add(c)
    # 两档移速各取 3 张，保证战棋原型能验证「1 回合接敌」
    for kw in MOBILE:
        cand = [c for c in uniq if any(k.startswith(kw) for k in c["kw"])]
        rng.shuffle(cand)
        for c in cand[:3]:
            add(c)
    # 费用曲线补足
    for cost, n in CURVE.items():
        cand = [c for c in uniq if c["energy"] == cost and c["id"] not in picked_ids]
        rng.shuffle(cand)
        for c in cand[:n]:
            add(c)
    # 兜底补到 28 张
    rest = [c for c in uniq if c["id"] not in picked_ids]
    rng.shuffle(rest)
    for c in rest:
        if len(picked) >= DECK_SIZE:
            break
        add(c)
    return [c["id"] for c in picked[:DECK_SIZE]]


def make_thumb(src: Path, size=(150, 210), keep_full: bool = False) -> bytes:
    """缩略图：普通卡居中裁成 5:7；战场卡是横版，保留完整卡面不裁切。"""
    with Image.open(src) as im:
        im = im.convert("RGB")
        if keep_full:
            im.thumbnail((320, 320), Image.LANCZOS)
        else:
            tw, th = size
            ratio = tw / th
            w, h = im.size
            if w / h > ratio:            # 太宽 → 裁左右
                nw = int(h * ratio)
                left = (w - nw) // 2
                im = im.crop((left, 0, left + nw, h))
            else:                        # 太高 → 裁上下（保留卡名区）
                nh = int(w / ratio)
                top = int((h - nh) * 0.28)
                im = im.crop((0, top, w, top + nh))
            im = im.resize(size, Image.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, "JPEG", quality=85 if keep_full else 80, optimize=True)
        return buf.getvalue()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--no-thumbs", action="store_true", help="跳过缩略图生成")
    args = ap.parse_args()

    db = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    ogn = [c for c in db["cards"] if c["set_id"].upper() == SET_ID]
    pool = [slim(c) for c in ogn]
    by_id = {c["id"]: c for c in pool}
    deck = build_deck(pool)

    # 缩略图：全量落盘（本地打开可读），卡组 28 张额外内嵌 base64（预览面板也一定有图）
    thumbs: dict[str, str] = {}
    if not args.no_thumbs:
        THUMB_DIR.mkdir(parents=True, exist_ok=True)
        for i, c in enumerate(pool):
            src = ROOT / c["img"][3:]
            jpg = make_thumb(src, keep_full=("Battlefield" in (c.get("types") or [])))
            (THUMB_DIR / (c["id"] + ".jpg")).write_bytes(jpg)
            if c["id"] in deck:
                thumbs[c["id"]] = "data:image/jpeg;base64," + base64.b64encode(jpg).decode()
            if (i + 1) % 100 == 0:
                print(f"  缩略图 {i + 1}/{len(pool)}", flush=True)
    else:
        # 快速迭代：缩略图已落盘时直接复用，不重复解码 352 张大图
        for cid in deck:
            f = THUMB_DIR / (cid + ".jpg")
            if f.exists():
                thumbs[cid] = "data:image/jpeg;base64," + base64.b64encode(f.read_bytes()).decode()

    bf = [{"id": i, "name": by_id[i]["name"], "code": by_id[i]["code"],
           "desc": by_id[i]["desc"], "img": by_id[i]["img"]} for i in BF_IDS]

    meta = {
        "set": SET_ID,
        "set_name": "起源",
        "pool_size": len(pool),
        "playable_units": sum(1 for c in pool if c["play"]),
        "deck_size": len(deck),
        "deck_seed": SEED,
        "move_base": 1,
        "move_mobile": 2,
        "distance_D": 2,
        "score_to_win": 8,
        "turn_based": True,
        "note": "严格回合制战棋；格子仅参与到达判定；战斗按 Might 汇总对拼，无 HP。",
    }

    # Godot 侧可复用的白名单（源数据只读，设计标注独立存放）
    (DATA / "playable_cards.json").write_text(jdump({
        "meta": meta,
        "cards": [{k: c[k] for k in ("id", "name", "energy", "might", "power",
                                     "domains", "move", "wander", "kw", "impl", "play")}
                  for c in pool if c["play"]],
        "deck": deck,
        "battlefields": BF_IDS,
    }), encoding="utf-8")

    tpl = TEMPLATE.read_text(encoding="utf-8")
    html = (tpl.replace("__POOL__", jdump(pool))
               .replace("__DECK__", jdump(deck))
               .replace("__THUMBS__", jdump(thumbs))
               .replace("__BFS__", jdump(bf))
               .replace("__META__", jdump(meta)))
    if "__POOL__" in html or "__DECK__" in html:
        raise RuntimeError("模板占位符未全部替换")
    OUTPUT.write_text(html, encoding="utf-8")

    print(f"完成: {OUTPUT} ({OUTPUT.stat().st_size / 1024:.0f} KB)")
    print(f"  OGN {meta['pool_size']} 张 / 可打出单位 {meta['playable_units']} 张 / 卡组 {len(deck)} 张")
    print(f"  内嵌缩略图 {len(thumbs)} 张 / 落盘缩略图 {len(pool) if not args.no_thumbs else 0} 张")
    print(f"  data/playable_cards.json 已更新")


if __name__ == "__main__":
    main()
