#!/usr/bin/env python3
"""生成 UNL（破限）卡池的 Godot 数据文件。

UNL 是第三弹：卡型与 VEN 相同（Unit / Spell / Gear / Battlefield / Legend），
数据源 cards.json 里 UNL 没有自己的符文卡，因此符文牌堆复用 OGN 的六色符文。

用法：
  python tools/build_unl_data.py [--seed 20261113] [--legend unl-227-219]
                                 [--out data/godot_game_data_unl.json]
"""
from __future__ import annotations

import argparse
import json
import random
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
OUT = DATA / "godot_game_data_unl.json"

SET_ID = "UNL"
SET_NAME = "破限"
DECK_SIZE = 39
RUNE_DECK_SIZE = 12

# UNL 传奇候选：id -> (名称, 领域组合)
# 领域身份决定整副卡组的可选范围，必须两色都在六色池内。
LEGEND_IDS = {
    "unl-227-219": "傲之追猎者",      # fury + body（雷恩加尔）
    "unl-183-219": "傲之追猎者",      # 另一幅传奇画
    "unl-230-219": "含羞蓓蕾",        # calm + mind（莉莉娅）
    "unl-237-219": "圣锤之毅",        # body + order（波比）
    "unl-232-219": "愁云使者",        # calm + chaos（薇古丝）
    "unl-226-219": "戏命师",          # fury + mind（烬）
    "unl-231-219": "无极宗师",        # calm + body（易）
    "unl-234-219": "皎月女神",        # mind + chaos（黛安娜）
    "unl-229-219": "皮城执法官",      # fury + order（蔚）
    "unl-195-219": "翠神",            # calm + order（艾翁）
    "unl-236-219": "虚空掠夺者",      # body + chaos（卡兹克）
    "unl-185-219": "血港鬼影",        # fury + chaos（派克）
    "unl-199-219": "诡术妖姬",        # mind + order（乐芙兰）
}

# 39 张费用曲线：沿用 VEN 的 4-5 费主轴（UNL 单位费用分布与 VEN 接近）。
# [PLACEHOLDER] 具体配比待 playtest 的「首回合可行动牌数」指标校准。
CURVE = {2: 4, 3: 7, 4: 11, 5: 8, 6: 5, 7: 2, 8: 1, 1: 1}

DOMAIN_PALETTE = {
    "fury":  {"name": "炽烈", "en": "Fury",  "hex": "#D9483E", "rgb": [0.85, 0.28, 0.24]},
    "calm":  {"name": "翠意", "en": "Calm",  "hex": "#48A87A", "rgb": [0.28, 0.66, 0.48]},
    "mind":  {"name": "灵光", "en": "Mind",  "hex": "#3E9BE0", "rgb": [0.24, 0.61, 0.88]},
    "body":  {"name": "摧破", "en": "Body",  "hex": "#E0873A", "rgb": [0.88, 0.53, 0.23]},
    "chaos": {"name": "混沌", "en": "Chaos", "hex": "#A45CD6", "rgb": [0.64, 0.36, 0.84]},
    "order": {"name": "序理", "en": "Order", "hex": "#E5C04A", "rgb": [0.90, 0.75, 0.29]},
}

KW_RE = re.compile(r"\[([^\[\]]{1,12})\]")

# UNL 沿用 VEN 的卡型定义
CT_UNIT = "Unit"
CT_SPELL = "Spell"
CT_GEAR = "Gear"
CT_BATTLEFIELD = "Battlefield"
CT_LEGEND = "Legend"
CT_RUNE = "Rune"


def jdump(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, indent=2)


def colored_domains(card: dict) -> list[str]:
    return [d for d in card.get("domains", []) if d and d != "colorless"]


def is_legal(card: dict, identity: set[str]) -> bool:
    """官方 Domain Identity：卡的所有领域都必须 ⊆ 传奇两色；无色卡合法。"""
    return all(d in identity for d in colored_domains(card))


def keywords(card: dict) -> list[str]:
    return [m for m in KW_RE.findall(card.get("description") or "")
            if re.search(r"[\u4e00-\u9fff]", m) and m != "无文本"]


def primary_type(card: dict) -> str:
    t = card.get("types") or []
    for ct in (CT_SPELL, CT_GEAR, CT_UNIT, CT_BATTLEFIELD, CT_RUNE, CT_LEGEND):
        if ct in t:
            return ct
    return CT_UNIT


def is_playable(card: dict) -> bool:
    """可编入主牌堆 = Unit（有战力）/ Spell（有法力费用）/ Gear（有法力费用）。

    Battlefield/Legend/Rune 走独立槽位，不进主牌堆。
    官方主牌堆允许装备卡（VEN 的装备是构筑的一部分），这里一并入池。
    """
    if any(s in ("Token", "Basic") for s in card.get("super_types") or []):
        return False
    if card.get("energy") is None:
        return False
    ct = primary_type(card)
    if ct in (CT_SPELL, CT_GEAR):
        return True
    if ct == CT_UNIT:
        return card.get("might") is not None
    return False


def slim(card: dict, identity: set[str]) -> dict:
    kw = keywords(card)
    wander = any(k.startswith("游走") for k in kw)
    mobile = any(k.startswith("急速") or k.startswith("游走") for k in kw)
    play = is_playable(card)
    legal = is_legal(card, identity)
    doms = colored_domains(card)
    power = int(card.get("power") or 0)
    might = int(card.get("might") or 0)
    ct = primary_type(card)
    if ct == CT_SPELL:
        impl = "法术效果已实装（结算逻辑见 BattleSim.EFFECTS）"
    elif ct == CT_GEAR:
        impl = "装备效果已实装（进入装备区，支持[装配]/[强化]/主动技能）"
    elif ct == CT_BATTLEFIELD:
        impl = "战场卡：常驻战场，持续生效"
    elif not play:
        impl = "该卡型不进主牌堆（独立槽位）"
    elif not legal:
        impl = "领域越界（不在传奇领域身份内），不可编入卡组"
    elif card.get("language") == "none":
        impl = "白板：数值直接生效"
    elif mobile:
        impl = "数值生效；移速档生效；其余技能文本已实装"
    else:
        impl = "数值生效；技能文本已实装"
    return {
        "id": card["id"],
        "name": card["name"],
        "code": card["public_code"],
        "types": card["types"],
        "card_type": ct,
        "rarity": card["rarity"],
        "domains": card["domains"],
        "domain_colors": [DOMAIN_PALETTE[d]["hex"] for d in doms if d in DOMAIN_PALETTE],
        "domain_labels": [DOMAIN_PALETTE[d]["name"] for d in doms if d in DOMAIN_PALETTE],
        "legal": legal,
        "energy": card["energy"],
        "might": might,
        "power": power,
        "power_domain": doms[0] if doms else "",
        "power_label": DOMAIN_PALETTE[doms[0]]["name"] if doms and doms[0] in DOMAIN_PALETTE else "",
        "desc": card.get("description") or "",
        "desc_zh": card.get("description_zh") or "",
        "lang": card.get("language") or "zh",
        "face": card.get("card_face_language") or "zh",
        "tags": card.get("tags") or [],
        "super_types": card.get("super_types") or [],
        "play": play,
        "move": 1,
        "wander": wander,
        "kw": kw,
        "impl": impl,
        "thumb": "res://proto/thumbs/%s.jpg" % card["id"],
        "image": "res://" + card["image_file"],
    }


def build_deck(pool: list[dict], seed: int, hero_name: str) -> list[str]:
    """构筑 39 张主牌。

    UNL 构筑口径：
      - 必进白板（数值卡，保证低费有可打的东西）
      - 法术配额：UNL 有 54 张法术，法术是系列核心（反应/流转/增益），
        官方主流构筑约 1/4 主牌是法术 → 39 张里给 8-10 个法术名额
      - 单位覆盖 [游走]/[急速] 各 3 张（验证 1 回合接敌的移速假设）
      - 其余按费用曲线补足
    """
    rng = random.Random(seed)
    playable = [c for c in pool if c["play"] and c["legal"] and c["name"] != hero_name]
    seen: set[str] = set()
    uniq: list[dict] = []
    for c in sorted(playable, key=lambda x: x["id"]):
        if c["name"] in seen:
            continue
        seen.add(c["name"])
        uniq.append(c)

    picked: list[dict] = []
    picked_ids: set[str] = set()

    def add(c: dict) -> None:
        if c["id"] not in picked_ids and len(picked) < DECK_SIZE:
            picked.append(c)
            picked_ids.add(c["id"])

    # 1) 白板单位
    for c in uniq:
        if c["card_type"] == CT_UNIT and c["lang"] == "none":
            add(c)
    # 2) 移速两档各 3 张（1 回合接敌假设的验证样本）
    for kw in ("急速", "游走"):
        cand = [c for c in uniq if c["card_type"] == CT_UNIT
                and any(k.startswith(kw) for k in c["kw"])]
        rng.shuffle(cand)
        for c in cand[:3]:
            add(c)
    # 3) 法术配额 8 张（UNL 系列特色：法术占比约 1/4）
    spells = [c for c in uniq if c["card_type"] == CT_SPELL]
    # 便宜的法术优先（1-2 费的反应/增益法术是这套系列的启动器）
    spells.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in spells[:8]:
        add(c)
    # 3b) 装备配额 3 张（官方构筑会带装备；装备打出去后进装备区，可[装配]到单位）
    gears = [c for c in uniq if c["card_type"] == CT_GEAR]
    gears.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in gears[:3]:
        add(c)
    # 4) 费用曲线补足（单位优先）
    for cost, n in CURVE.items():
        have = sum(1 for c in picked if c["energy"] == cost)
        cand = [c for c in uniq if c["energy"] == cost and c["id"] not in picked_ids
                and c["card_type"] == CT_UNIT]
        rng.shuffle(cand)
        for c in cand[:max(0, n - have)]:
            add(c)
    # 5) 兜底补到 39 张
    rest = [c for c in uniq if c["id"] not in picked_ids]
    rest.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in rest:
        if len(picked) >= DECK_SIZE:
            break
        add(c)
    return [c["id"] for c in picked]


def build_rune_deck(all_cards: list[dict], deck_cards: list[dict],
                    identity: list[str]) -> tuple[list[dict], dict]:
    """12 张符文牌堆：UNL 没有自己的符文卡，从全卡池（OGN 六色符文）取。"""
    rune_by_dom: dict[str, list[dict]] = {d: [] for d in identity}
    for c in all_cards:
        if primary_type(c) != CT_RUNE:
            continue
        for d in colored_domains(c):
            if d in rune_by_dom:
                rune_by_dom[d].append(c)
    for d in identity:
        if not rune_by_dom[d]:
            raise RuntimeError("领域 %s 没有可用符文卡" % d)

    need = {d: 0 for d in identity}
    for c in deck_cards:
        if c.get("power") and c.get("power_domain") in need:
            need[c["power_domain"]] += int(c["power"])
    total = sum(need.values())
    if total == 0:
        split = {d: RUNE_DECK_SIZE // len(identity) for d in identity}
    else:
        split = {}
        for d in identity:
            split[d] = max(1, round(RUNE_DECK_SIZE * need[d] / total))
    # 修正到恰好 12 张
    while sum(split.values()) > RUNE_DECK_SIZE:
        d = max(split, key=lambda x: split[x])
        if split[d] <= 1:
            break
        split[d] -= 1
    while sum(split.values()) < RUNE_DECK_SIZE:
        d = min(split, key=lambda x: need.get(x, 0))
        split[d] += 1

    runes: list[dict] = []
    for d in identity:
        src = sorted(rune_by_dom[d], key=lambda x: x["id"])[0]
        for _ in range(split[d]):
            runes.append({
                "id": src["id"],
                "name": src["name"],
                "domain": d,
                "label": DOMAIN_PALETTE[d]["name"],
                "thumb": "res://proto/thumbs/%s.jpg" % src["id"],
            })
    runes.sort(key=lambda r: (identity.index(r["domain"]), r["id"]))
    return runes, {"split": split, "need": need}


def validate(deck: list[str], cards: dict[str, dict], runes: list[dict],
             identity: list[str]) -> None:
    ident = set(identity)
    assert len(identity) == 2 and all(d in DOMAIN_PALETTE for d in identity), \
        "传奇领域身份必须是六色中的恰好两色，实际=%s" % identity
    assert len(deck) == DECK_SIZE, "主牌必须 %d 张，实际 %d" % (DECK_SIZE, len(deck))
    names: dict[str, int] = {}
    for cid in deck:
        c = cards[cid]
        assert c["legal"] and is_legal(c, ident), "主牌越界：%s %s domains=%s" % (
            cid, c["name"], c["domains"])
        assert c["card_type"] in (CT_UNIT, CT_SPELL, CT_GEAR), "主牌卡型非法：%s" % cid
        names[c["name"]] = names.get(c["name"], 0) + 1
        assert names[c["name"]] <= 3, "同名超过 3 张：%s" % c["name"]
    assert len(runes) == 12, "符文牌堆必须 12 张，实际 %d" % len(runes)
    assert all(r["domain"] in ident for r in runes), "符文牌堆出现身份外领域"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=20261111)
    ap.add_argument("--legend", default="unl-227-219",
                    help="UNL 传奇卡 id，决定领域身份")
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()
    out_path = Path(args.out)

    full = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    all_cards = full["cards"]
    ven_all = [c for c in all_cards if c["set_id"].upper() == SET_ID]
    by_id = {c["id"]: c for c in all_cards}

    # 同名异画去重（UNL 有大量 showcase 与普通版同名；按 collector_number 取最大）
    best: dict[str, dict] = {}
    for c in ven_all:
        k = c["name"]
        if k not in best or int(c.get("collector_number") or 0) > int(
                best[k].get("collector_number") or 0):
            best[k] = c
    ven = list(best.values())

    legend_card = by_id[args.legend]
    assert "Legend" in legend_card["types"], "指定卡不是传奇：%s" % args.legend
    identity = colored_domains(legend_card)
    ident_set = set(identity)

    # 同名英雄：与传奇共享 tag 的 Champion 单位
    legend_tags = set(legend_card.get("tags") or [])
    hero_cands = [c for c in ven
                  if "Unit" in c["types"] and "Champion" in (c.get("super_types") or [])
                  and legend_tags & set(c.get("tags") or [])
                  and is_legal(c, ident_set) and is_playable(c)]
    hero_card = None
    if hero_cands:
        hero_card = sorted(hero_cands, key=lambda c: c["id"])[0]

    pool = [slim(c, ident_set) for c in ven if is_playable(c)]
    by_pool = {c["id"]: c for c in pool}
    hero_name = hero_card["name"] if hero_card else ""
    deck_pool = [c for c in pool if c["name"] != hero_name]
    deck = build_deck(deck_pool, args.seed, hero_name)
    deck_cards = [by_pool[cid] for cid in deck]
    runes, rune_info = build_rune_deck(all_cards, deck_cards, identity)
    validate(deck, by_pool, runes, identity)

    legend = {
        "id": args.legend,
        "name": legend_card["name"],
        "code": legend_card["public_code"],
        "description": legend_card["description"],
        "thumb": "res://proto/thumbs/%s.jpg" % args.legend,
        "image": "res://" + legend_card["image_file"],
        "domains": identity,
        "domain_labels": [DOMAIN_PALETTE[d]["name"] for d in identity],
        "domain_colors": [DOMAIN_PALETTE[d]["hex"] for d in identity],
        "effect_id": "legend_" + args.legend.replace("-", "_"),
        "impl": "传奇效果已实装（BattleSim.legend_effect 分支）",
    }
    hero = {}
    if hero_card:
        hero_domains = colored_domains(hero_card)
        hero = {
            "id": hero_card["id"],
            "name": hero_card["name"],
            "code": hero_card["public_code"],
            "subtitle": hero_card.get("subtitle") or "",
            "description": hero_card["description"],
            "thumb": "res://proto/thumbs/%s.jpg" % hero_card["id"],
            "image": "res://" + hero_card["image_file"],
            "domains": hero_domains,
            "domain_labels": [DOMAIN_PALETTE[d]["name"] for d in hero_domains
                              if d in DOMAIN_PALETTE],
            "domain_colors": [DOMAIN_PALETTE[d]["hex"] for d in hero_domains
                              if d in DOMAIN_PALETTE],
            "energy": int(hero_card.get("energy") or 0),
            "might": int(hero_card.get("might") or 0),
            "power": int(hero_card.get("power") or 0),
            "power_domain": hero_domains[0] if hero_domains else "",
            "super_types": hero_card.get("super_types") or [],
            "tags": hero_card.get("tags") or [],
            "slot": "hero",
        }

    # 战场卡：UNL 有 17 张，每张带持续效果。原型棋盘固定 2 个战场，取前 2 张。
    bf_cards_raw = [c for c in ven if primary_type(c) == CT_BATTLEFIELD]
    bf_cards = [{"id": c["id"], "name": c["name"],
                 "description": c.get("description") or "",
                 "thumb": "res://proto/thumbs/%s.jpg" % c["id"]}
                for c in bf_cards_raw[:2]]

    meta = {
        "set": SET_ID,
        "set_name": SET_NAME,
        "pool_size": len(ven),
        "pool_size_raw": len(ven_all),
        "playable_units": len(pool),
        "legal_units": sum(1 for c in pool if c["legal"]),
        "illegal_units": sum(1 for c in pool if not c["legal"]),
        "by_type": {
            CT_UNIT: sum(1 for c in ven if primary_type(c) == CT_UNIT),
            CT_SPELL: sum(1 for c in ven if primary_type(c) == CT_SPELL),
            CT_GEAR: sum(1 for c in ven if primary_type(c) == CT_GEAR),
            CT_BATTLEFIELD: sum(1 for c in ven if primary_type(c) == CT_BATTLEFIELD),
            CT_LEGEND: sum(1 for c in ven if primary_type(c) == CT_LEGEND),
            CT_RUNE: sum(1 for c in ven if primary_type(c) == CT_RUNE),
        },
        "deck_size": len(deck),
        "deck_spells": sum(1 for c in deck_cards if c["card_type"] == CT_SPELL),
        "deck_gears": sum(1 for c in deck_cards if c["card_type"] == CT_GEAR),
        "legend_slot": 1,
        "hero_slot": 1 if hero_card else 0,
        "deck_total": len(deck) + 2,
        "deck_rule": "1 张传奇 + 1 张同名英雄（各自独立槽位，不进抽牌堆）+ 39 张主牌 + 12 张符文牌堆",
        "deck_seed": args.seed,
        "legend_effect": legend["effect_id"],
        "domain_identity": identity,
        "domain_identity_labels": legend["domain_labels"],
        "domain_palette": DOMAIN_PALETTE,
        "rune_deck_size": RUNE_DECK_SIZE,
        "rune_split": rune_info["split"],
        "rune_power_need": rune_info["need"],
        "cost_rule": "法力 Energy 横置任意已准备符文；符能 Power 回收指定色符文回符文牌库底",
        "start_hand": 4,
        "mulligan_max": 2,
        "draw_per_turn": 1,
        "runes_per_turn": 2,
        "rules_note": "UNL 破限：5 种卡型（单位/法术/装备/战场/传奇）+ 符文；"
                      "法术打出即结算后入废牌堆，装备进装备区可[装配]到单位。",
        "move_base": 1,
        "move_mobile": 2,
        "distance_D": 2,
        "score_to_win": 8,
        "turn_based": True,
    }

    out = {
        "meta": meta,
        "legend": legend,
        "hero": hero,
        "cards": pool,
        "deck": deck,
        "rune_deck": runes,
        "battlefields": bf_cards,
    }
    out_path.write_text(jdump(out), encoding="utf-8")

    curve: dict[int, int] = {}
    for c in deck_cards:
        curve[int(c["energy"])] = curve.get(int(c["energy"]), 0) + 1
    print("UNL 池 %d 张（去重后，原始 %d）/ 可打出 %d / 合法 %d" % (
        len(ven), len(ven_all), len(pool), meta["legal_units"]))
    print("卡型分布:", meta["by_type"])
    print("传奇 %s(%s) 领域=%s" % (legend_card["name"], args.legend, identity))
    print("卡组 %d 张（法术 %d / 装备 %d / 单位 %d）曲线=%s" % (
        len(deck), meta["deck_spells"], meta["deck_gears"],
        len(deck) - meta["deck_spells"] - meta["deck_gears"],
        dict(sorted(curve.items()))))
    print("符文牌堆 12 张 配比=%s 需求=%s" % (rune_info["split"], rune_info["need"]))
    print("输出:", out_path)


if __name__ == "__main__":
    main()
