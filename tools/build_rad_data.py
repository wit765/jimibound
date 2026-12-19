#!/usr/bin/env python3
"""生成 RAD（辉耀群星）卡池的 Godot 数据文件。

RAD = Riftbound Set 5「Radiance / 熠耀光彩」，2026-10-23 发售。
官方系列特征（决定这一套和 OGN/VEN 的引擎差异）：
  1. 卡型 6 种：Unit / Spell / Gear / Battlefield / Legend（+ Rune 独立牌堆）
  2. 三个新关键词：
       [部署] Deploy  —— 装备关键词；只能打到战场（敌/友/无主皆可），
                           对手据守该战场时该装备被摧毁
       [缴械] Disarm  —— 单位关键词；进攻触发，每次战斗首次进攻时
                           使该战场一名敌方单位本回合 [S]-1（[缴械2] 则 -2），
                           多来源叠加为一次触发、数值合并（与[强攻]/[坚守]同）
       [亮出] Show Off —— 单位/法术关键词；揭示手牌中符合条件的卡，
                           或挑选盘面上符合条件的友方对象，参照其信息且信息锁定
  3. 新衍生物「炸弹」：装备衍生物，具有[部署]，被摧毁时对该战场一名敌方单位造成2点伤害
  4. 9 张传奇（每张都有普通版 + showcase 版），领域身份两两组合各不同

用法：
  python tools/build_rad_data.py [--seed 20261110] [--legend rad-141-167]
                                 [--out data/godot_game_data_rad.json]
"""
from __future__ import annotations

import argparse
import json
import random
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
OUT = DATA / "godot_game_data_rad.json"

SET_ID = "RAD"
SET_NAME = "辉耀群星"
DECK_SIZE = 39
RUNE_DECK_SIZE = 12

# RAD 传奇候选：id -> (名称, 领域组合)。9 张传奇覆盖 6 色的两两组合。
LEGEND_IDS = {
    "rad-139-167": "时间刺客",      # fury + mind（艾克）
    "rad-141-167": "爆破鬼才",      # fury + chaos（吉格斯）
    "rad-143-167": "铁铠冥魂",      # fury + order（莫德凯撒）
    "rad-145-167": "发条魔灵",      # calm + mind（奥莉安娜）
    "rad-147-167": "纳祖芒荣耀",    # calm + body（奎桑提）
    "rad-149-167": "放逐之刃",      # calm + chaos（锐雯）
    "rad-151-167": "星籁歌姬",      # mind + order（萨勒芬妮）
    "rad-153-167": "痛苦之拥",      # body + chaos（伊芙琳）
    "rad-155-167": "德玛西亚皇子",  # body + order（嘉文四世）
}

# 39 张费用曲线。RAD 单位费用主流 3-5 费（比 VEN 略左移，因为多了大量
# 1-2 费的装备/法术），曲线按 RAD 单位费用分布重算。
CURVE = {1: 2, 2: 8, 3: 9, 4: 9, 5: 7, 6: 3, 7: 1}

DOMAIN_PALETTE = {
    "fury":  {"name": "炽烈", "en": "Fury",  "hex": "#D9483E", "rgb": [0.85, 0.28, 0.24]},
    "calm":  {"name": "翠意", "en": "Calm",  "hex": "#48A87A", "rgb": [0.28, 0.66, 0.48]},
    "mind":  {"name": "灵光", "en": "Mind",  "hex": "#3E9BE0", "rgb": [0.24, 0.61, 0.88]},
    "body":  {"name": "摧破", "en": "Body",  "hex": "#E0873A", "rgb": [0.88, 0.53, 0.23]},
    "chaos": {"name": "混沌", "en": "Chaos", "hex": "#A45CD6", "rgb": [0.64, 0.36, 0.84]},
    "order": {"name": "序理", "en": "Order", "hex": "#E5C04A", "rgb": [0.90, 0.75, 0.29]},
}

KW_RE = re.compile(r"\[([^\[\]]{1,12})\]")

CT_UNIT = "Unit"
CT_SPELL = "Spell"
CT_GEAR = "Gear"
CT_BATTLEFIELD = "Battlefield"
CT_LEGEND = "Legend"
CT_RUNE = "Rune"

# RAD 三个新关键词 + 相关衍生关键词
RAD_NEW_KWS = ("部署", "缴械", "亮出", "炸弹")

# 「机械」（Mech）特质白名单。
#
# 官方内容 API 的 tags 字段只给部分卡打了 "Mech"（全库 19 张，RAD 内仅钟塔守护者一张），
# 但卡面类型行里确实印着「机械」——[亮出]一个「机械」（冥顽构装体 RAD-011）
# 与「你的『机械』具有[缴械]」（叮响巡警 RAD-055）都依赖这个特质。
#
# 口径来源：官方 Pre-Rift 套牌清单（riftbound.zone）+ 官方卡面扫描件（微信全卡图鉴）
# + 官方规则更新公告（"海克斯注力刚壁会在特质变更层赋予『机械』标签"）。
# 只收录可交叉确认的卡，不做推测性扩张。
RAD_MECH_IDS = {
    "rad-011-167",   # 冥顽构装体 Incorrigible Construct
    "rad-055-167",   # 叮响巡警 Clanging Sentry（官方规则示例：两张叮响巡警 → [缴械2]）
    "rad-009-167",   # 分裂强袭机 Antagonistic Apparatus
    "rad-049-167",   # 勤勉的机械匠 Industrious Mechsmith
    "rad-057-167",   # 皮城向导机器人 Piltovan Guidebot
    "rad-067-167",   # 钟塔守护者（API 已带 Mech tag）
}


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

    RAD 的装备是系列核心（[部署] 装备 + 炸弹衍生物），必须能进主牌堆。
    Battlefield/Legend/Rune 走独立槽位，不进主牌堆。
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
    deploy = any(k.startswith("部署") for k in kw)
    disarm = any(k.startswith("缴械") for k in kw)
    showoff = any(k.startswith("亮出") for k in kw)
    bomb = any(k.startswith("炸弹") for k in kw)
    mech = card["id"] in RAD_MECH_IDS

    if ct == CT_SPELL:
        impl = "法术效果已实装（结算逻辑见 BattleSim.RAD_SPELLS）"
    elif ct == CT_GEAR:
        impl = "装备效果已实装（进入装备区，支持[装配]/[部署]/主动技能）"
    elif ct == CT_BATTLEFIELD:
        impl = "战场卡：常驻战场，持续生效"
    elif not play:
        impl = "该卡型不进主牌堆（独立槽位）"
    elif not legal:
        impl = "领域越界（不在传奇领域身份内），不可编入卡组"
    elif card.get("language") == "none":
        impl = "白板：数值直接生效"
    else:
        bits = ["数值生效"]
        if deploy:
            bits.append("[部署]已实装（可打向任意战场，对手据守时被摧毁）")
        if disarm:
            bits.append("[缴械]已实装（进攻触发，敌方单位本回合[S]-1，可叠加）")
        if showoff:
            bits.append("[亮出]已实装（揭示手牌/挑选友方对象，参照信息锁定）")
        if bomb:
            bits.append("[炸弹]衍生物已实装（部署装备，被摧毁时造成2点伤害）")
        if mobile:
            bits.append("移速档生效")
        impl = "；".join(bits)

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
        "rad": {
            "deploy": deploy,
            "disarm": disarm,
            "showoff": showoff,
            "bomb": bomb,
            "mech": mech,
        },
        "impl": impl,
        "thumb": "res://proto/thumbs/%s.jpg" % card["id"],
        "image": "res://" + card["image_file"],
    }


def build_deck(pool: list[dict], seed: int, hero_name: str) -> list[str]:
    """构筑 39 张主牌。

    RAD 构筑口径：
      - 必进白板（数值卡，保证低费有可打的东西）
      - 装备配额 4 张：RAD 装备是系列核心（[部署] 装备 + 炸弹），
        官方主流构筑会带 3-5 件装备
      - 法术配额 7 张：RAD 有 32 张法术，但系列重心在装备/单位
      - [部署]/[缴械]/[亮出] 各至少 2 张（新关键词必须能实际抽到验证）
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
    # 2) 新关键词各 2 张（保证卡组能实际抽到这三个机制）
    for flag in ("deploy", "disarm", "showoff"):
        cand = [c for c in uniq if c["rad"].get(flag)]
        rng.shuffle(cand)
        for c in cand[:2]:
            add(c)
    # 3) 装备配额 4 张（RAD 核心：装备 + [部署]）
    gears = [c for c in uniq if c["card_type"] == CT_GEAR]
    gears.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in gears[:4]:
        add(c)
    # 4) 法术配额 7 张
    spells = [c for c in uniq if c["card_type"] == CT_SPELL]
    spells.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in spells[:7]:
        add(c)
    # 5) 费用曲线补足（单位优先）
    for cost, n in CURVE.items():
        have = sum(1 for c in picked if c["energy"] == cost)
        cand = [c for c in uniq if c["energy"] == cost and c["id"] not in picked_ids
                and c["card_type"] == CT_UNIT]
        rng.shuffle(cand)
        for c in cand[:max(0, n - have)]:
            add(c)
    # 6) 兜底补到 39 张
    rest = [c for c in uniq if c["id"] not in picked_ids]
    rest.sort(key=lambda x: (int(x["energy"] or 0), x["id"]))
    for c in rest:
        if len(picked) >= DECK_SIZE:
            break
        add(c)
    return [c["id"] for c in picked]


def build_rune_deck(rad: list[dict], deck_cards: list[dict],
                    identity: list[str]) -> tuple[list[dict], dict]:
    """12 张符文牌堆：RAD 每色 1 张符文卡（+1 异画），按主牌符能需求量加权复制。"""
    rune_by_dom: dict[str, list[dict]] = {d: [] for d in identity}
    for c in rad:
        if primary_type(c) != CT_RUNE:
            continue
        for d in colored_domains(c):
            if d in rune_by_dom:
                rune_by_dom[d].append(c)
    for d in identity:
        if not rune_by_dom[d]:
            raise RuntimeError("领域 %s 在 RAD 里没有符文卡" % d)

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
    ap.add_argument("--seed", type=int, default=20261110)
    ap.add_argument("--legend", default="rad-141-167",
                    help="RAD 传奇卡 id，决定领域身份")
    ap.add_argument("--bf-offset", type=int, default=0,
                    help="战场选取偏移：多传奇批量生成时错开，让 10 张战场都能出现在卡池里")
    ap.add_argument("--out", default=str(OUT))
    args = ap.parse_args()
    out_path = Path(args.out)

    full = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    all_cards = full["cards"]
    rad_all = [c for c in all_cards if c["set_id"].upper() == SET_ID]
    by_id = {c["id"]: c for c in all_cards}

    # 同名异画去重（RAD 有 46 张 showcase 与普通版同名；按 collector_number 取最大）
    best: dict[str, dict] = {}
    for c in rad_all:
        k = c["name"]
        if k not in best or int(c.get("collector_number") or 0) > int(
                best[k].get("collector_number") or 0):
            best[k] = c
    rad = list(best.values())

    legend_card = by_id[args.legend]
    assert "Legend" in legend_card["types"], "指定卡不是传奇：%s" % args.legend
    identity = colored_domains(legend_card)
    ident_set = set(identity)

    # 同名英雄：与传奇同一角色的 Champion 单位。
    # 官方规则里英雄不是「同名」而是「同一角色」（传奇「爆破鬼才」= 英雄「吉格斯」），
    # 所以用 tag 定位角色：优先 tag 文本等于英雄卡名的精确匹配
    # （吉格斯卡的 tags 含「吉格斯」），再退化到任意 tag 交集。
    # 这一步必须排除通用种族 tag（如 Yordle），否则会误选到璐璐/黑默丁格。
    legend_tags = set(legend_card.get("tags") or [])
    champ_cands = [c for c in rad
                   if "Unit" in c["types"] and "Champion" in (c.get("super_types") or [])
                   and legend_tags & set(c.get("tags") or [])
                   and is_legal(c, ident_set) and is_playable(c)]
    exact = [c for c in champ_cands if c["name"] in legend_tags]
    hero_card = None
    if exact:
        hero_card = sorted(exact, key=lambda c: c["id"])[0]
    elif champ_cands:
        hero_card = sorted(champ_cands, key=lambda c: c["id"])[0]

    pool = [slim(c, ident_set) for c in rad if is_playable(c)]
    by_pool = {c["id"]: c for c in pool}
    hero_name = hero_card["name"] if hero_card else ""
    deck_pool = [c for c in pool if c["name"] != hero_name]
    deck = build_deck(deck_pool, args.seed, hero_name)
    deck_cards = [by_pool[cid] for cid in deck]
    runes, rune_info = build_rune_deck(rad, deck_cards, identity)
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

    # 战场卡：RAD 有 10 张，每张带持续效果。原型棋盘固定 2 个战场。
    # --bf-offset 让每个传奇变体取不同的一组，9 个变体合计覆盖全部 10 张。
    bf_cards_raw = [c for c in rad if primary_type(c) == CT_BATTLEFIELD]
    if bf_cards_raw and args.bf_offset > 0:
        off = args.bf_offset % len(bf_cards_raw)
        bf_cards_raw = bf_cards_raw[off:] + bf_cards_raw[:off]
    bf_cards = [{"id": c["id"], "name": c["name"],
                 "description": c.get("description") or "",
                 "thumb": "res://proto/thumbs/%s.jpg" % c["id"]}
                for c in bf_cards_raw[:2]]

    meta = {
        "set": SET_ID,
        "set_name": SET_NAME,
        "pool_size": len(rad),
        "pool_size_raw": len(rad_all),
        "playable_units": len(pool),
        "legal_units": sum(1 for c in pool if c["legal"]),
        "illegal_units": sum(1 for c in pool if not c["legal"]),
        "by_type": {
            CT_UNIT: sum(1 for c in rad if primary_type(c) == CT_UNIT),
            CT_SPELL: sum(1 for c in rad if primary_type(c) == CT_SPELL),
            CT_GEAR: sum(1 for c in rad if primary_type(c) == CT_GEAR),
            CT_BATTLEFIELD: sum(1 for c in rad if primary_type(c) == CT_BATTLEFIELD),
            CT_LEGEND: sum(1 for c in rad if primary_type(c) == CT_LEGEND),
            CT_RUNE: sum(1 for c in rad if primary_type(c) == CT_RUNE),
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
        "rules_note": "RAD 辉耀群星（第五弹 / Set 5）：6 种卡型 + 符文；"
                      "新关键词 [部署]（装备打向任意战场，对手据守时被摧毁）、"
                      "[缴械]（进攻触发，敌方单位本回合[S]-1，可叠加）、"
                      "[亮出]（揭示手牌/挑选友方对象，参照信息锁定）；"
                      "新衍生物「炸弹」为具有[部署]的装备衍生物。",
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
    n_dep = sum(1 for c in deck_cards if c["rad"]["deploy"])
    n_dis = sum(1 for c in deck_cards if c["rad"]["disarm"])
    n_show = sum(1 for c in deck_cards if c["rad"]["showoff"])
    print("RAD 池 %d 张（去重后，原始 %d）/ 可打出 %d / 合法 %d" % (
        len(rad), len(rad_all), len(pool), meta["legal_units"]))
    print("卡型分布:", meta["by_type"])
    print("传奇 %s(%s) 领域=%s" % (legend_card["name"], args.legend, identity))
    print("英雄 %s(%s)" % (hero_card["name"] if hero_card else "-",
                          hero_card["id"] if hero_card else "-"))
    print("卡组 %d 张（法术 %d / 装备 %d / 单位 %d）曲线=%s" % (
        len(deck), meta["deck_spells"], meta["deck_gears"],
        len(deck) - meta["deck_spells"] - meta["deck_gears"],
        dict(sorted(curve.items()))))
    print("新关键词覆盖: 部署 %d / 缴械 %d / 亮出 %d" % (n_dep, n_dis, n_show))
    print("符文牌堆 12 张 配比=%s 需求=%s" % (rune_info["split"], rune_info["need"]))
    print("输出:", out_path)


if __name__ == "__main__":
    main()
