#!/usr/bin/env node
/**
 * 生成 SFD（铸魂淬炼，Set 6）卡池的 Godot 数据文件。
 *
 * 与 tools/build_ven_data.py 的口径一致（本机 python 是 Windows Store 占位程序，
 * 无法直接运行 python 生成器，故提供等价的 Node 入口）：
 *   1. 卡型：Unit / Spell / Gear / Battlefield / Legend（符文复用 VEN 的 6 张）
 *   2. 主牌 39 张 = 单位 + 法术 + 装备（SFD 是装备/百炼主题）
 *   3. 传奇决定领域身份；同名英雄从共享 tag 的 Champion 单位里取
 *   4. 12 张符文按主牌符能需求加权分配
 *
 * 用法：node tools/build_sfd_data.js [--legend sfd-185-221] [--seed 20261112]
 */
'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const SRC = path.join(ROOT, 'data', 'cards.json');
const OUT = path.join(ROOT, 'data', 'godot_game_data_sfd.json');

const SET_ID = 'SFD';
const SET_NAME = '铸魂淬炼';
const DECK_SIZE = 39;
const RUNE_DECK_SIZE = 12;

// 传奇候选（每种传奇有两个画师版本，id 取普通版；领域身份决定整副卡组）
const LEGEND_IDS = {
  'sfd-185-221': '荣耀行刑官', // fury + chaos（德莱文）
  'sfd-193-221': '武器大师',   // calm + body（贾克斯）
  'sfd-197-221': '沙漠皇帝',   // calm + order（阿兹尔）
  'sfd-199-221': '探险家',     // mind + chaos（伊泽瑞尔）
  'sfd-203-221': '战争女神',   // body + chaos（希维尔）
  'sfd-205-221': '无双剑姬',   // body + order（菲奥娜）
  'sfd-189-221': '山隐之焰',   // calm + mind（奥恩）
  'sfd-181-221': '机械公敌',   // fury + mind（兰博）
  'sfd-187-221': '虚空遁地兽', // fury + order（雷克塞）
  'sfd-240-221': '机械公敌',   // fury + mind（另一版）
};

const CURVE = { 1: 1, 2: 4, 3: 7, 4: 10, 5: 8, 6: 5, 7: 2, 8: 1 };

const DOMAIN_PALETTE = {
  fury: { name: '炽烈', en: 'Fury', hex: '#D9483E', rgb: [0.85, 0.28, 0.24] },
  calm: { name: '翠意', en: 'Calm', hex: '#48A87A', rgb: [0.28, 0.66, 0.48] },
  mind: { name: '灵光', en: 'Mind', hex: '#3E9BE0', rgb: [0.24, 0.61, 0.88] },
  body: { name: '摧破', en: 'Body', hex: '#E0873A', rgb: [0.88, 0.53, 0.23] },
  chaos: { name: '混沌', en: 'Chaos', hex: '#A45CD6', rgb: [0.64, 0.36, 0.84] },
  order: { name: '序理', en: 'Order', hex: '#E5C04A', rgb: [0.90, 0.75, 0.29] },
};

const KW_RE = /\[([^\[\]]{1,12})\]/g;

const CT_UNIT = 'Unit';
const CT_SPELL = 'Spell';
const CT_GEAR = 'Gear';
const CT_BATTLEFIELD = 'Battlefield';
const CT_LEGEND = 'Legend';
const CT_RUNE = 'Rune';

function coloredDomains(card) {
  return (card.domains || []).filter((d) => d && d !== 'colorless');
}

function keywords(card) {
  const out = [];
  const text = card.description || '';
  let m;
  while ((m = KW_RE.exec(text)) !== null) {
    if (/[一-鿿]/.test(m[1]) && m[1] !== '无文本') out.push(m[1]);
  }
  return out.slice(0, 10);
}

function primaryType(card) {
  const t = card.types || [];
  for (const ct of [CT_SPELL, CT_GEAR, CT_UNIT, CT_BATTLEFIELD, CT_RUNE, CT_LEGEND]) {
    if (t.includes(ct)) return ct;
  }
  return CT_UNIT;
}

function isPlayable(card) {
  const su = card.super_types || [];
  if (su.includes('Token') || su.includes('Basic')) return false;
  if (card.energy === null || card.energy === undefined) return false;
  const ct = primaryType(card);
  if (ct === CT_SPELL || ct === CT_GEAR) return true;
  if (ct === CT_UNIT) return card.might !== null && card.might !== undefined;
  return false;
}

function isLegal(card, identity) {
  return coloredDomains(card).every((d) => identity.includes(d));
}

function slim(card, identity) {
  const doms = coloredDomains(card);
  const kw = keywords(card);
  const wander = kw.some((k) => k.startsWith('游走'));
  const mobile = kw.some((k) => k.startsWith('急速') || k.startsWith('游走'));
  const play = isPlayable(card);
  const legal = isLegal(card, identity);
  const power = Number(card.power || 0);
  const might = Number(card.might || 0);
  const ct = primaryType(card);
  let impl;
  if (!play) impl = '该卡型不进主牌堆（独立槽位）';
  else if (!legal) impl = '领域越界（不在传奇领域身份内），不可编入卡组';
  else if (card.language === 'none') impl = '白板：数值直接生效';
  else if (mobile) impl = '数值生效；移速档生效；技能文本见 BattleSim.SFD_EFFECTS';
  else impl = '数值生效；技能文本见 BattleSim.SFD_EFFECTS';
  return {
    id: card.id,
    name: card.name,
    code: card.public_code,
    types: card.types,
    card_type: ct,
    rarity: card.rarity,
    domains: card.domains,
    domain_colors: doms.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].hex),
    domain_labels: doms.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].name),
    legal,
    energy: card.energy,
    might,
    power,
    power_domain: doms.length ? doms[0] : '',
    power_label: doms.length && DOMAIN_PALETTE[doms[0]] ? DOMAIN_PALETTE[doms[0]].name : '',
    desc: card.description || '',
    desc_zh: card.description_zh || '',
    lang: card.language || 'zh',
    face: card.card_face_language || 'zh',
    tags: card.tags || [],
    super_types: card.super_types || [],
    play,
    move: 1,
    wander,
    kw,
    impl,
    thumb: `res://proto/thumbs/${card.id}.jpg`,
    image: `res://${card.image_file}`,
  };
}

function buildDeck(pool, seed, heroName) {
  // 简易确定性 RNG（mulberry32）
  let a = seed >>> 0;
  const rng = () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const shuffle = (arr) => {
    const a2 = arr.slice();
    for (let i = a2.length - 1; i > 0; i--) {
      const j = Math.floor(rng() * (i + 1));
      [a2[i], a2[j]] = [a2[j], a2[i]];
    }
    return a2;
  };
  const playable = pool
    .filter((c) => c.play && c.legal && c.name !== heroName)
    .sort((x, y) => x.id.localeCompare(y.id));
  const seen = new Set();
  const uniq = [];
  for (const c of playable) {
    if (seen.has(c.name)) continue;
    seen.add(c.name);
    uniq.push(c);
  }
  const picked = [];
  const pickedIds = new Set();
  const add = (c) => {
    if (!pickedIds.has(c.id) && picked.length < DECK_SIZE) {
      picked.push(c);
      pickedIds.add(c.id);
    }
  };
  // 1) 白板
  for (const c of uniq) if (c.card_type === CT_UNIT && c.lang === 'none') add(c);
  // 2) 移速样本（急速/游走各 3 张）
  for (const kw of ['急速', '游走']) {
    const cand = shuffle(uniq.filter((c) => c.card_type === CT_UNIT && c.kw.some((k) => k.startsWith(kw))));
    for (const c of cand.slice(0, 3)) add(c);
  }
  // 3) 法术 8 张（便宜优先）
  const spells = uniq.filter((c) => c.card_type === CT_SPELL)
    .sort((x, y) => (Number(x.energy || 0) - Number(y.energy || 0)) || x.id.localeCompare(y.id));
  for (const c of spells.slice(0, 8)) add(c);
  // 4) 装备 4 张（SFD 是装备主题，配额略高）
  const gears = uniq.filter((c) => c.card_type === CT_GEAR)
    .sort((x, y) => (Number(x.energy || 0) - Number(y.energy || 0)) || x.id.localeCompare(y.id));
  for (const c of gears.slice(0, 4)) add(c);
  // 5) 费用曲线补足（单位优先）
  for (const [cost, n] of Object.entries(CURVE)) {
    const have = picked.filter((c) => Number(c.energy) === Number(cost)).length;
    const cand = shuffle(uniq.filter((c) => Number(c.energy) === Number(cost)
      && !pickedIds.has(c.id) && c.card_type === CT_UNIT));
    for (const c of cand.slice(0, Math.max(0, n - have))) add(c);
  }
  // 6) 兜底
  const rest = uniq.filter((c) => !pickedIds.has(c.id))
    .sort((x, y) => (Number(x.energy || 0) - Number(y.energy || 0)) || x.id.localeCompare(y.id));
  for (const c of rest) {
    if (picked.length >= DECK_SIZE) break;
    add(c);
  }
  return picked.map((c) => c.id);
}

function buildRuneDeck(allCards, deckCards, identity) {
  const runeByDom = {};
  for (const d of identity) runeByDom[d] = [];
  for (const c of allCards) {
    if (primaryType(c) !== CT_RUNE) continue;
    for (const d of coloredDomains(c)) {
      if (runeByDom[d]) runeByDom[d].push(c);
    }
  }
  for (const d of identity) {
    if (!runeByDom[d] || !runeByDom[d].length) throw new Error(`领域 ${d} 没有符文卡`);
  }
  const need = {};
  for (const d of identity) need[d] = 0;
  for (const c of deckCards) {
    if (c.power && need[c.power_domain] !== undefined) need[c.power_domain] += Number(c.power);
  }
  const total = Object.values(need).reduce((x, y) => x + y, 0);
  const split = {};
  if (total === 0) {
    for (const d of identity) split[d] = RUNE_DECK_SIZE / identity.length;
  } else {
    for (const d of identity) split[d] = Math.max(1, Math.round((RUNE_DECK_SIZE * need[d]) / total));
  }
  while (Object.values(split).reduce((x, y) => x + y, 0) > RUNE_DECK_SIZE) {
    const d = Object.keys(split).sort((x, y) => split[y] - split[x])[0];
    if (split[d] <= 1) break;
    split[d] -= 1;
  }
  while (Object.values(split).reduce((x, y) => x + y, 0) < RUNE_DECK_SIZE) {
    const d = Object.keys(split).sort((x, y) => need[x] - need[y])[0];
    split[d] += 1;
  }
  const runes = [];
  for (const d of identity) {
    const src = runeByDom[d].slice().sort((x, y) => x.id.localeCompare(y.id))[0];
    for (let i = 0; i < split[d]; i++) {
      runes.push({
        id: src.id,
        name: src.name,
        domain: d,
        label: DOMAIN_PALETTE[d].name,
        thumb: `res://proto/thumbs/${src.id}.jpg`,
      });
    }
  }
  runes.sort((x, y) => identity.indexOf(x.domain) - identity.indexOf(y.domain)
    || x.id.localeCompare(y.id));
  return { runes, split, need };
}

function main() {
  const args = process.argv.slice(2);
  let legendId = 'sfd-185-221';
  let seed = 20261112;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--legend') legendId = args[++i];
    else if (args[i] === '--seed') seed = Number(args[++i]);
  }

  const db = JSON.parse(fs.readFileSync(SRC, 'utf8'));
  const all = db.cards;
  const byId = new Map(all.map((c) => [c.id, c]));
  const sfdAll = all.filter((c) => String(c.set_id).toUpperCase() === SET_ID);

  // 同名异画去重：按 collector_number 取最大
  const best = new Map();
  for (const c of sfdAll) {
    const k = c.name;
    if (!best.has(k) || Number(c.collector_number || 0) > Number(best.get(k).collector_number || 0)) {
      best.set(k, c);
    }
  }
  const sfd = [...best.values()];

  const legendCard = byId.get(legendId);
  if (!legendCard || !(legendCard.types || []).includes('Legend')) {
    throw new Error(`指定传奇不存在或不是 Legend：${legendId}`);
  }
  const identity = coloredDomains(legendCard);

  // 同名英雄：与传奇共享 tag 的 Champion 单位
  const legendTags = new Set(legendCard.tags || []);
  const heroCands = sfd.filter((c) => (c.types || []).includes('Unit')
    && (c.super_types || []).includes('Champion')
    && (c.tags || []).some((t) => legendTags.has(t))
    && isLegal(c, identity) && isPlayable(c));
  heroCands.sort((x, y) => x.id.localeCompare(y.id));
  const heroCard = heroCands[0] || null;

  const pool = sfd.filter(isPlayable).map((c) => slim(c, identity));
  const byPool = new Map(pool.map((c) => [c.id, c]));
  const heroName = heroCard ? heroCard.name : '';
  const deck = buildDeck(pool, seed, heroName).filter((cid) => byPool.has(cid));
  const deckCards = deck.map((cid) => byPool.get(cid));
  const { runes, split, need } = buildRuneDeck(all, deckCards, identity);

  // 校验
  if (deck.length !== DECK_SIZE) throw new Error(`主牌必须 ${DECK_SIZE} 张，实际 ${deck.length}`);
  const names = {};
  for (const c of deckCards) {
    if (!c.legal) throw new Error(`主牌越界：${c.id} ${c.name}`);
    names[c.name] = (names[c.name] || 0) + 1;
    if (names[c.name] > 3) throw new Error(`同名超过 3 张：${c.name}`);
  }
  if (runes.length !== RUNE_DECK_SIZE) throw new Error(`符文牌堆必须 12 张，实际 ${runes.length}`);

  const legend = {
    id: legendCard.id,
    name: legendCard.name,
    code: legendCard.public_code,
    description: legendCard.description,
    thumb: `res://proto/thumbs/${legendCard.id}.jpg`,
    image: `res://${legendCard.image_file}`,
    domains: identity,
    domain_labels: identity.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].name),
    domain_colors: identity.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].hex),
    effect_id: 'legend_' + legendCard.id.replace(/-/g, '_'),
    impl: '传奇效果已实装（BattleSim.legend_effect 分支）',
  };

  let hero = {};
  if (heroCard) {
    const hd = coloredDomains(heroCard);
    hero = {
      id: heroCard.id,
      name: heroCard.name,
      code: heroCard.public_code,
      subtitle: heroCard.subtitle || '',
      description: heroCard.description,
      thumb: `res://proto/thumbs/${heroCard.id}.jpg`,
      image: `res://${heroCard.image_file}`,
      domains: hd,
      domain_labels: hd.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].name),
      domain_colors: hd.filter((d) => DOMAIN_PALETTE[d]).map((d) => DOMAIN_PALETTE[d].hex),
      energy: Number(heroCard.energy || 0),
      might: Number(heroCard.might || 0),
      power: Number(heroCard.power || 0),
      power_domain: hd[0] || '',
      super_types: heroCard.super_types || [],
      tags: heroCard.tags || [],
      slot: 'hero',
    };
  }

  const battlefields = sfd.filter((c) => primaryType(c) === CT_BATTLEFIELD).slice(0, 2).map((c) => ({
    id: c.id,
    name: c.name,
    description: c.description || '',
    thumb: `res://proto/thumbs/${c.id}.jpg`,
  }));

  const byType = {};
  for (const ct of [CT_UNIT, CT_SPELL, CT_GEAR, CT_BATTLEFIELD, CT_LEGEND, CT_RUNE]) {
    byType[ct] = sfd.filter((c) => primaryType(c) === ct).length;
  }

  const meta = {
    set: SET_ID,
    set_name: SET_NAME,
    pool_size: sfd.length,
    pool_size_raw: sfdAll.length,
    playable_units: pool.length,
    legal_units: pool.filter((c) => c.legal).length,
    illegal_units: pool.filter((c) => !c.legal).length,
    by_type: byType,
    deck_size: deck.length,
    deck_spells: deckCards.filter((c) => c.card_type === CT_SPELL).length,
    deck_gears: deckCards.filter((c) => c.card_type === CT_GEAR).length,
    legend_slot: 1,
    hero_slot: heroCard ? 1 : 0,
    deck_total: deck.length + 2,
    deck_rule: '1 张传奇 + 1 张同名英雄（各自独立槽位，不进抽牌堆）+ 39 张主牌 + 12 张符文牌堆',
    deck_seed: seed,
    legend_effect: legend.effect_id,
    domain_identity: identity,
    domain_identity_labels: legend.domain_labels,
    domain_palette: DOMAIN_PALETTE,
    rune_deck_size: RUNE_DECK_SIZE,
    rune_split: split,
    rune_power_need: need,
    cost_rule: '法力 Energy 横置任意已准备符文；符能 Power 回收指定色符文回符文牌库底',
    start_hand: 4,
    mulligan_max: 2,
    draw_per_turn: 1,
    runes_per_turn: 2,
    rules_note: 'SFD 铸魂淬炼：单位/法术/装备/战场/传奇 + 符文；装备进装备区，可[装配]到单位。',
    move_base: 1,
    move_mobile: 2,
    distance_D: 2,
    score_to_win: 8,
    turn_based: true,
  };

  const out = { meta, legend, hero, cards: pool, deck, rune_deck: runes, battlefields };
  fs.writeFileSync(OUT, JSON.stringify(out, null, 2) + '\n', 'utf8');

  const curve = {};
  for (const c of deckCards) curve[c.energy] = (curve[c.energy] || 0) + 1;
  const deckSpellNames = deckCards.filter((c) => c.card_type === CT_SPELL).map((c) => `${c.name}(${c.energy})`);
  const deckGearNames = deckCards.filter((c) => c.card_type === CT_GEAR).map((c) => `${c.name}(${c.energy})`);
  console.log(`SFD 池 ${sfd.length}（原始 ${sfdAll.length}）/ 可打出 ${pool.length} / 合法 ${meta.legal_units}`);
  console.log(`传奇 ${legendCard.name} ${identity.join('+')} / 英雄 ${heroCard ? heroCard.name : '-'}`);
  console.log(`主牌 ${deck.length}（法术 ${meta.deck_spells} / 装备 ${meta.deck_gears}）曲线 ${JSON.stringify(curve)}`);
  console.log(`法术: ${deckSpellNames.join(' / ')}`);
  console.log(`装备: ${deckGearNames.join(' / ')}`);
  console.log(`符文 ${JSON.stringify(split)} need=${JSON.stringify(need)} → ${OUT}`);
}

main();