#!/usr/bin/env node
/**
 * 把已实装的法术卡补进 data/godot_game_data.json。
 * 主牌 39 张里有 17 个法术位（DECK_SPELLS，17 种各 1 张）；另有 6 张已实装但暂不入组
 * （IMPLEMENTED_ONLY），只进 cards 数据层，供测试 / 后续换牌使用。
 *
 * 为什么是 JS：本机 python 是 Windows Store 占位程序，跑不了 build_godot_data.py；
 * 这个脚本与 build_godot_data.py 的 slim() / DECK_SPELLS 口径保持一致，作为等价的补丁入口。
 * 以后 python 可用时，直接跑 python tools/build_godot_data.py 即可重新生成。
 *
 * 用法：node tools/patch_godot_spells.js
 */
'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const SRC = path.join(ROOT, 'data', 'cards.json');
const OUT = path.join(ROOT, 'data', 'godot_game_data.json');

const DECK_SPELLS = [
  'ogn-009-298', // 海克斯射线
  'ogn-004-298', // 顺劈
  'ogn-005-298', // 碎裂之火
  'ogn-024-298', // 虚空索敌
  'ogn-252-298', // Super Mega Death Rocket!
  'ogn-172-298', // 责退
  'ogn-170-298', // 亡者复生
  'ogn-029-298', // 星落
  'ogn-008-298', // Get Excited!
  'ogn-203-298', // 据为己有
  'ogn-201-298', // 反转时间线
  'ogn-180-298', // 逝水如镜
  'ogn-014-298', // 霹天雳地
  'ogn-183-298', // 卡牌骗术
  'ogn-173-298', // 驭风而行
  'ogn-025-298', // 暴怒冲动
  'ogn-187-298', // 飓风席卷
];

// 已实装但暂不入主牌组（数据层可用；测试与后续换牌可调用）
const IMPLEMENTED_ONLY = [
  'ogn-033-298', // 巧取豪夺
  'ogn-198-298', // 蚀魂夜
  'ogn-179-298', // 折戟再战
  'ogn-022-298', // 热电光束
  'ogn-169-298', // 罡风
  'ogn-168-298', // 战或逃
];

const SPELL_IDS = [...new Set([...DECK_SPELLS, ...IMPLEMENTED_ONLY])];

const PALETTE = {
  fury: { name: '炽烈', hex: '#D9483E' },
  calm: { name: '翠意', hex: '#48A87A' },
  mind: { name: '灵光', hex: '#3E9BE0' },
  body: { name: '摧破', hex: '#E0873A' },
  chaos: { name: '混沌', hex: '#A45CD6' },
  order: { name: '序理', hex: '#E5C04A' },
};

const KW_RE = /\[([^\[\]]{1,10})\]/g;

function keywords(card) {
  const out = [];
  const text = card.description || '';
  let m;
  while ((m = KW_RE.exec(text)) !== null) {
    if (/[一-鿿]/.test(m[1]) && m[1] !== '无文本') out.push(m[1]);
  }
  return out.slice(0, 8);
}

function coloredDomains(card) {
  return (card.domains || []).filter((d) => d && d !== 'colorless');
}

function slimSpell(card) {
  const doms = coloredDomains(card);
  const legal = doms.every((d) => d === 'fury' || d === 'chaos');
  const power = Number(card.power || 0);
  const pd = doms.length ? doms[0] : '';
  return {
    id: card.id,
    name: card.name,
    code: card.public_code,
    types: card.types,
    rarity: card.rarity,
    domains: card.domains,
    domain_colors: doms.filter((d) => PALETTE[d]).map((d) => PALETTE[d].hex),
    domain_labels: doms.filter((d) => PALETTE[d]).map((d) => PALETTE[d].name),
    legal,
    energy: card.energy,
    might: 0,
    power,
    power_domain: power && pd ? pd : '',
    power_label: power && pd && PALETTE[pd] ? PALETTE[pd].name : '',
    desc: card.description,
    desc_zh: card.description_zh || '',
    lang: card.language,
    face: card.card_face_language,
    tags: card.tags || [],
    play: legal,
    move: 1,
    wander: false,
    kw: keywords(card),
    impl: '法术效果已实装（结算逻辑见 BattleSim.SPELLS）',
    thumb: `res://proto/thumbs/${card.id}.jpg`,
    image: `res://${card.image_file}`,
  };
}

function main() {
  const db = JSON.parse(fs.readFileSync(SRC, 'utf8'));
  const byId = new Map(db.cards.map((c) => [c.id, c]));
  const game = JSON.parse(fs.readFileSync(OUT, 'utf8'));

  for (const id of SPELL_IDS) {
    const src = byId.get(id);
    if (!src) throw new Error(`cards.json 缺少法术卡 ${id}`);
    if (!src.types.includes('Spell')) throw new Error(`${id} 不是 Spell`);
    const spell = slimSpell(src);
    const at = game.cards.findIndex((c) => c.id === id);
    if (at >= 0) game.cards[at] = spell;
    else game.cards.push(spell);
  }

  // 主牌：保留前 39-len 张单位，尾部换成法术位（总张数仍为 39）
  const spells = DECK_SPELLS.filter((id) => game.cards.some((c) => c.id === id && c.play));
  game.deck = game.deck.slice(0, 39 - spells.length).concat(spells);

  game.meta.spell_count = SPELL_IDS.length;
  game.meta.spell_deck_total = spells.length;

  fs.writeFileSync(OUT, JSON.stringify(game, null, 2) + '\n', 'utf8');

  const units = game.deck.filter((cid) => {
    const c = game.cards.find((x) => x.id === cid);
    return c && c.types.includes('Unit');
  }).length;
  console.log(`OK cards=${game.cards.length} deck=${game.deck.length} (units=${units} spells=${spells.length}) spells=${SPELL_IDS.length}`);
}

main();