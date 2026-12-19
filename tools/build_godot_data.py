#!/usr/bin/env python3
"""生成 Godot 原型专用数据：OGN 1 传奇 + 1 同名英雄 + 39 张主牌 + 12 张符文牌堆。

口径（用户拍板 2026-11-10）：
  - 卡组 = 39 张主牌（可打出的 OGN 单位 + 已实装法术）+ 1 张传奇（单独槽位，不进抽牌堆）
  - 传奇 effect 只启用官方原文可低成本实现的一条，其余技能文本仍标「未实现」
  - 移速、8 分、回合制、D=2 全部沿用 docs/PLAN_v0_board_grid.md

领域身份（2026-11-10 追加拍板「你没有区分卡牌色组！仔细看规则」）：
  - 传奇的两个领域 = Domain Identity，主牌堆与符文牌堆里每张卡的**所有**领域
    必须落在这两色内（双色卡两色都要匹配）；无色卡任意。
    依据：wiki.leagueoflegends.com/en-us/Riftbound:Domain + 官方入门规则
    https://playriftbound.com/en-us/news/dev/learning-the-game-part-1
  - 符文牌堆恰好 12 张，只能由身份两色的符文卡组成，配比按主牌符能需求加权。
  - 费用分两条：法力(Energy) 横置任意已准备符文，颜色无关；
    符能(Power) 需回收指定颜色的符文放回符文牌库底部。
    依据：官方中文规则页 https://lol.qq.com/news/detail.shtml?docid=3534671702877322508

用法：python tools/build_godot_data.py [--seed 20261110] [--legend ogn-251-298]
产物：data/godot_game_data.json
"""
from __future__ import annotations

import argparse
import json
import random
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
OUT = DATA / "godot_game_data.json"

SET_ID = "OGN"
DECK_SIZE = 39
LEGEND_ID = "ogn-251-298"          # 暴走萝莉 Fury+Chaos：Beginning 手牌 <2 抽 1（官方原文）
LEGEND_EFFECT = "beginning_draw_if_hand_lt_2"
BF_IDS = ["ogn-284-298", "ogn-275-298"]
MOBILE = ("急速", "游走")
KW_RE = re.compile(r"\[([^\[\]]{1,10})\]")

# 39 张的费用曲线：低费厚、高费薄，接近构筑主牌堆手感
CURVE = {2: 8, 3: 9, 4: 9, 5: 6, 6: 3, 7: 2, 8: 1, 9: 1}

# 主牌里的法术位（OGN 领域合法法术 23 张中的 17 种，各 1 张，共 17 个槽位）。
# 用法术替换费用曲线尾部的单位，主牌总数仍为 39。
DECK_SPELLS = [
    "ogn-009-298",  # 海克斯射线
    "ogn-004-298",  # 顺劈
    "ogn-005-298",  # 碎裂之火
    "ogn-024-298",  # 虚空索敌
    "ogn-252-298",  # Super Mega Death Rocket!
    "ogn-172-298",  # 责退
    "ogn-170-298",  # 亡者复生
    "ogn-029-298",  # 星落
    "ogn-008-298",  # Get Excited!
    "ogn-203-298",  # 据为己有
    "ogn-201-298",  # 反转时间线
    "ogn-180-298",  # 逝水如镜
    "ogn-014-298",  # 霹天雳地
    "ogn-183-298",  # 卡牌骗术
    "ogn-173-298",  # 驭风而行
    "ogn-025-298",  # 暴怒冲动
    "ogn-187-298",  # 飓风席卷
]

# 六领域：中文标签取官方 OGN 符文卡名，颜色取官方 Domain 配色（Fury 红 / Calm 绿 /
# Mind 蓝 / Body 橙 / Chaos 紫 / Order 黄）。英文 id 与 cards.json 的 domains 一致。
DOMAIN_PALETTE = {
    "fury":  {"name": "炽烈", "en": "Fury",  "hex": "#D9483E", "rgb": [0.85, 0.28, 0.24]},
    "calm":  {"name": "翠意", "en": "Calm",  "hex": "#48A87A", "rgb": [0.28, 0.66, 0.48]},
    "mind":  {"name": "灵光", "en": "Mind",  "hex": "#3E9BE0", "rgb": [0.24, 0.61, 0.88]},
    "body":  {"name": "摧破", "en": "Body",  "hex": "#E0873A", "rgb": [0.88, 0.53, 0.23]},
    "chaos": {"name": "混沌", "en": "Chaos", "hex": "#A45CD6", "rgb": [0.64, 0.36, 0.84]},
    "order": {"name": "序理", "en": "Order", "hex": "#E5C04A", "rgb": [0.90, 0.75, 0.29]},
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


def is_playable(card: dict) -> bool:
    """可打出 = Unit（需 energy/might）或 Spell（需 energy）；Token/Basic 除外。"""
    if any(s in ("Token", "Basic") for s in card["super_types"]):
        return False
    if card.get("energy") is None:
        return False
    if "Spell" in card["types"]:
        return True
    return "Unit" in card["types"] and card.get("might") is not None


def slim(card: dict, identity: set[str]) -> dict:
    kw = keywords(card)
    wander = any(k.startswith("游走") for k in kw)
    mobile = any(k.startswith(MOBILE) for k in kw)
    play = is_playable(card)
    legal = is_legal(card, identity)
    doms = colored_domains(card)
    # GDScript 里 JSON 的 null 不便参与 int()，统一落成 0（法术没有战力）
    power = int(card.get("power") or 0)
    might = int(card.get("might") or 0)
    is_spell = "Spell" in card["types"]
    # 官方卡面符能图标带领域颜色；官方图鉴 JSON 只给了数量没给颜色。
    # 取该卡的第一个有色领域（卡面抽样 ogn-252-298 fury/chaos 显示红色图标，与 domains[0]=fury 吻合）。
    power_domain = doms[0] if doms else None
    if is_spell:
        impl = "法术效果已实装（结算逻辑见 BattleSim.SPELLS）"
    elif not play:
        impl = "非单位卡 / 无数值，不可打出"
    elif not legal:
        impl = "领域越界（不在传奇领域身份内），不可编入卡组"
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
        # 卡型角标（BattleScreen）/ 卡池合并（DeckStore）都读 card_type；
        # 其它系列的生成器都会写，OGN 漏了会被当成 Unit。
        "card_type": "Spell" if is_spell else "Unit",
        # 星耀殿堂等战场按 Champion 超类型判定「英雄单位」；缺这个字段会把
        # OGN 卡莎等英雄当成普通单位，战场加成失效。
        "super_types": card.get("super_types") or [],
        "rarity": card["rarity"],
        "domains": card["domains"],
        "domain_colors": [DOMAIN_PALETTE[d]["hex"] for d in doms if d in DOMAIN_PALETTE],
        "domain_labels": [DOMAIN_PALETTE[d]["name"] for d in doms if d in DOMAIN_PALETTE],
        "legal": legal,
        "energy": card["energy"],
        "might": might,
        "power": power,
        # 无符能费用时给空串而不是 null：GDScript 里 String(null) 会抛构造错误
        "power_domain": power_domain if power and power_domain else "",
        "power_label": DOMAIN_PALETTE[power_domain]["name"] if power and power_domain else "",
        "desc": card["description"],
        "desc_zh": card.get("description_zh") or "",
        "lang": card["language"],
        "face": card["card_face_language"],
        "tags": card.get("tags") or [],
        "play": play and legal,
        "move": 2 if mobile else 1,
        "wander": wander,
        "kw": kw[:8],
        "impl": impl,
        "thumb": "res://proto/thumbs/%s.jpg" % card["id"],
        "image": "res://" + card["image_file"],
    }


def build_deck(pool: list[dict], seed: int) -> list[str]:
    rng = random.Random(seed)
    # 只从领域身份合法的卡里构筑；同名异画只留一张（官方同名上限 3，这里更严格）
    playable = [c for c in pool if c["play"] and c["legal"]]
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

    # 必进：全部白板（最易验证数值）+ 两档移速各 3 张（验证 1 回合接敌）
    for c in uniq:
        if c["lang"] == "none":
            add(c)
    for kw in MOBILE:
        cand = [c for c in uniq if any(k.startswith(kw) for k in c["kw"])]
        rng.shuffle(cand)
        for c in cand[:3]:
            add(c)

    # 费用曲线补足
    for cost, n in CURVE.items():
        have = sum(1 for c in picked if c["energy"] == cost)
        cand = [c for c in uniq if c["energy"] == cost and c["id"] not in picked_ids]
        rng.shuffle(cand)
        for c in cand[:max(0, n - have)]:
            add(c)

    # 兜底补到 39 张（按费用升序，优先便宜牌保证前期能出牌）
    rest = [c for c in uniq if c["id"] not in picked_ids]
    rest.sort(key=lambda x: (x["energy"], x["id"]))
    for c in rest:
        if len(picked) >= DECK_SIZE:
            break
        add(c)
    deck = [c["id"] for c in picked]
    # 法术位：主牌仍为 39 张，用尾部单位位置换成已实装的法术（同名上限 3）
    by_id = {c["id"]: c for c in pool}
    spell_ids = [sid for sid in DECK_SPELLS
                 if sid in by_id and by_id[sid]["play"] and by_id[sid]["legal"]]
    if spell_ids:
        deck = deck[:DECK_SIZE - len(spell_ids)] + spell_ids
    return deck


def build_rune_deck(ogn: list[dict], deck_cards: list[dict], identity: list[str]) -> tuple[list[dict], dict]:
    """12 张符文牌堆：只用身份两色；配比按主牌各色符能需求量加权，每色至少 2 张。"""
    rune_by_dom: dict[str, list[dict]] = {d: [] for d in identity}
    for c in ogn:
        if "Rune" not in c["types"]:
            continue
        for d in colored_domains(c):
            if d in rune_by_dom:
                rune_by_dom[d].append(c)
    for d in identity:
        if not rune_by_dom[d]:
            raise RuntimeError("领域 %s 在 OGN 里没有符文卡" % d)

    need = {d: 0 for d in identity}
    for c in deck_cards:
        if c.get("power") and c.get("power_domain") in need:
            need[c["power_domain"]] += int(c["power"])
    total = sum(need.values())
    if total == 0:
        split = {d: 6 for d in identity}
    else:
        split = {d: max(2, round(12 * need[d] / total)) for d in identity}
        # 校正到恰好 12
        while sum(split.values()) > 12:
            d = max(split, key=lambda x: split[x])
            split[d] -= 1
        while sum(split.values()) < 12:
            d = min(split, key=lambda x: split[x])
            split[d] += 1

    runes: list[dict] = []
    for d in identity:
        variants = sorted(rune_by_dom[d], key=lambda x: x["id"])
        for i in range(split[d]):
            src = variants[i % len(variants)]
            runes.append({
                "id": src["id"],
                "name": src["name"],
                "domain": d,
                "label": DOMAIN_PALETTE[d]["name"],
                "thumb": "res://proto/thumbs/%s.jpg" % src["id"],
            })
    # 固定洗牌顺序交给了 Godot 运行时；这里按色交替，便于人读
    runes.sort(key=lambda r: (identity.index(r["domain"]), r["id"]))
    return runes, {"split": split, "need": need}


def validate(deck: list[str], cards: dict[str, dict], runes: list[dict], identity: list[str]) -> None:
    ident = set(identity)
    assert len(identity) == 2 and all(d in DOMAIN_PALETTE for d in identity), \
        "传奇领域身份必须是六色中的恰好两色，实际=%s" % identity
    assert len(deck) == DECK_SIZE, "主牌必须 %d 张，实际 %d" % (DECK_SIZE, len(deck))
    names: dict[str, int] = {}
    for cid in deck:
        c = cards[cid]
        assert c["legal"] and is_legal(c, ident), "主牌越界：%s %s domains=%s" % (
            cid, c["name"], c["domains"])
        names[c["name"]] = names.get(c["name"], 0) + 1
        assert names[c["name"]] <= 3, "同名超过 3 张：%s" % c["name"]
    assert len(runes) == 12, "符文牌堆必须 12 张，实际 %d" % len(runes)
    assert all(r["domain"] in ident for r in runes), "符文牌堆出现身份外领域"
    for cid, c in cards.items():
        if c.get("power") and c.get("power_domain") is None:
            raise RuntimeError("有符能费用但没有领域：%s" % cid)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=20261110)
    ap.add_argument("--legend", default=LEGEND_ID, help="传奇卡 id，决定领域身份（默认暴走萝莉 Fury+Chaos）")
    ap.add_argument("--out", default=str(OUT), help="输出路径（换色组试算时可写到别处，不覆盖默认数据）")
    args = ap.parse_args()
    out_path = Path(args.out)

    full = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    all_cards = full["cards"]
    ogn = [c for c in all_cards if c["set_id"].upper() == SET_ID]
    by_id = {c["id"]: c for c in all_cards}

    legend_card = by_id[args.legend]
    assert "Legend" in legend_card["types"], "指定卡不是传奇：%s" % args.legend
    identity = colored_domains(legend_card)
    ident_set = set(identity)

    # 同名英雄：与传奇共享 tag 的 Champion 单位（默认为独立槽位，不进抽牌堆）
    legend_tags = set(legend_card.get("tags") or [])
    hero_cands = [c for c in ogn
                  if "Unit" in c["types"] and "Champion" in c["super_types"]
                  and legend_tags & set(c.get("tags") or [])
                  and is_legal(c, ident_set) and is_playable(c)]
    if not hero_cands:
        raise RuntimeError("找不到与传奇同名的 Champion 英雄：%s" % args.legend)
    hero_card = sorted(hero_cands, key=lambda c: c["id"])[0]

    # 卡池保留全部 OGN 可打出单位（含越界卡，供卡库展示与合法性对照）
    pool = [slim(c, ident_set) for c in ogn if is_playable(c)]
    by_pool = {c["id"]: c for c in pool}
    # 英雄单独占槽：同名卡全部不进 39 张主牌
    deck_pool = [c for c in pool if c["name"] != hero_card["name"]]
    deck = build_deck(deck_pool, args.seed)
    deck_cards = [by_pool[cid] for cid in deck]
    runes, rune_info = build_rune_deck(ogn, deck_cards, identity)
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
        # 只有暴走萝莉那条官方原文已实现；换其他传奇只切换领域身份，不张冠李戴启用别的效果
        "effect_id": LEGEND_EFFECT if args.legend == LEGEND_ID else "unimplemented",
        "impl": ("官方原文生效：Beginning 阶段若手牌 <2 张则抽 1 张；其余传奇效果未实现"
                 if args.legend == LEGEND_ID else
                 "该传奇效果未实现；本次仅用于切换领域身份与重新构筑卡组"),
    }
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
        "domain_labels": [DOMAIN_PALETTE[d]["name"] for d in hero_domains if d in DOMAIN_PALETTE],
        "domain_colors": [DOMAIN_PALETTE[d]["hex"] for d in hero_domains if d in DOMAIN_PALETTE],
        "energy": int(hero_card.get("energy") or 0),
        "might": int(hero_card.get("might") or 0),
        "power": int(hero_card.get("power") or 0),
        "power_domain": hero_domains[0] if hero_domains else "",
        "super_types": hero_card.get("super_types") or [],
        "tags": hero_card.get("tags") or [],
        "slot": "hero",
    }
    battlefields = [{"id": i, "name": by_id[i]["name"],
                     "description": by_id[i]["description"],
                     "thumb": "res://proto/thumbs/%s.jpg" % i} for i in BF_IDS]

    meta = {
        "set": SET_ID,
        "set_name": "起源",
        "pool_size": len(ogn),
        "playable_units": len(pool),
        "legal_units": sum(1 for c in pool if c["legal"]),
        "illegal_units": sum(1 for c in pool if not c["legal"]),
        "deck_size": len(deck),
        "legend_slot": 1,
        "hero_slot": 1,
        "deck_total": len(deck) + 2,
        "deck_rule": "1 张传奇 + 1 张同名英雄（各自独立槽位，不进抽牌堆）+ 39 张主牌 + 12 张符文牌堆",
        "deck_seed": args.seed,
        "legend_effect": legend["effect_id"],
        "domain_identity": identity,
        "domain_identity_labels": legend["domain_labels"],
        "domain_palette": DOMAIN_PALETTE,
        "domain_legality": "主牌/符文牌堆每张卡的所有领域 ⊆ 传奇两色；双色卡两色都要匹配；无色卡任意；同名 ≤3",
        "rune_deck_size": 12,
        "rune_split": rune_info["split"],
        "rune_power_need": rune_info["need"],
        "cost_rule": "法力横置任意已准备符文（不分色）；符能回收指定颜色符文放回符文牌库底部",
        "start_hand": 4,
        "mulligan_max": 2,
        "draw_per_turn": 1,
        "runes_per_turn": 2,
        "rules_note": "官方口径：起手 4 张 / 一次最多调度 2 张 / 每回合抽 1 张 / 召出 2 枚符文（后手首回合 3）",
        "move_base": 1,
        "move_mobile": 2,
        "distance_D": 2,
        "score_to_win": 8,
        "turn_based": True,
        "note": "严格回合制战棋；格子仅参与到达判定；战斗按 Might 汇总对拼，无 HP。"
                " 领域身份、分色符文与两条费用已实现；OGN 领域合法法术已全部实装 23 张"
                "（主牌 17 个法术位，其余留作数据层 / 换牌池），装备/反应链/其余技能文本仍在补全中。",
    }
    out = {"meta": meta, "legend": legend, "hero": hero, "cards": pool,
           "deck": deck, "rune_deck": runes, "battlefields": battlefields}
    out_path.write_text(jdump(out), encoding="utf-8")

    curve: dict[int, int] = {}
    for c in deck_cards:
        curve[c["energy"]] = curve.get(c["energy"], 0) + 1
    print("OGN %d 张 / 可打出单位 %d 张（领域合法 %d / 越界 %d）" % (
        len(ogn), len(pool), meta["legal_units"], meta["illegal_units"]))
    print("领域身份 %s（%s）· 传奇 %s %s" % (
        "+".join(identity), "/".join(legend["domain_labels"]), args.legend, legend["name"]))
    print("主牌 %d 张 + 传奇 1 张 + 同名英雄 1 张（%s）= %d · 费用曲线 %s" % (
        len(deck), hero["name"], len(deck) + 2, dict(sorted(curve.items()))))
    print("符文牌堆 12 张 · 配比 %s · 主牌符能需求 %s" % (
        rune_info["split"], rune_info["need"]))
    print("主牌领域分布 %s" % {
        d: sum(1 for c in deck_cards if d in c["domains"]) for d in identity})
    print("->", out_path)


if __name__ == "__main__":
    main()
