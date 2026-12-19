#!/usr/bin/env node
/**
 * RÄD 预组卡池修复：让 godot_game_data_rad*.json 的 legal 标记 / 预构筑主牌 /
 * 符文牌堆重新与「按卡图修正后的 domains」对齐。
 *
 * 背景（2026-11-24）：RAD 卡牌领域早前按官方卡图修正过（例如 能量聚合体
 * 由 mind 改为 fury），但 9 套传奇预组 + 基础池是更早生成的：deck 里仍留着
 * 现在已越界的卡（卡面要求回收的符能颜色，符文牌堆里根本没有），legal 标记
 * 也停在旧快照。本脚本按 build_rad_data.py 的口径原地修复：
 *   1. 按 legend.domains 重算每张卡的 legal；合法性翻转时同步 impl 文案；
 *   2. deck 里越界的牌换成同池合法的同卡型、费用最接近的未用卡（39 张不变）；
 *   3. 按主牌符能需求重算符文牌堆配比（12 张、每色至少 1）。
 *
 * 用法：
 *   node tools/repair_rad_pools.js --check   # 只打印问题，不写文件
 *   node tools/repair_rad_pools.js          # 原地修复
 */

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const DATA = path.join(ROOT, 'data');
const DECK_SIZE = 39;
const RUNE_DECK_SIZE = 12;

const CT_UNIT = 'Unit';
const CT_SPELL = 'Spell';
const CT_GEAR = 'Gear';

function coloredDomains(card) {
  return (card.domains || []).filter(d => d && d !== 'colorless');
}

function primaryType(card) {
  const t = card.types || [];
  for (const ct of [CT_SPELL, CT_GEAR, CT_UNIT]) {
    if (t.includes(ct)) return ct;
  }
  return CT_UNIT;
}

function isPlayable(card) {
  if ((card.super_types || []).some(s => s === 'Token' || s === 'Basic')) return false;
  if (card.energy === null || card.energy === undefined) return false;
  const ct = primaryType(card);
  if (ct === CT_SPELL || ct === CT_GEAR) return true;
  if (ct === CT_UNIT) return card.might !== null && card.might !== undefined;
  return false;
}

function isLegal(card, identity) {
  return coloredDomains(card).every(d => identity.has(d));
}

// 与 build_rad_data.py slim() 的 impl 口径一致（只处理会翻转的 Unit 文案）。
function unitImpl(card) {
  const kw = card.kw || [];
  const bits = ['数值生效'];
  if (kw.some(k => k.startsWith('部署'))) bits.push('[部署]已实装（可打向任意战场，对手据守时被摧毁）');
  if (kw.some(k => k.startsWith('缴械'))) bits.push('[缴械]已实装（进攻触发，敌方单位本回合[S]-1，可叠加）');
  if (kw.some(k => k.startsWith('亮出'))) bits.push('[亮出]已实装（揭示手牌/挑选友方对象，参照信息锁定）');
  if (kw.some(k => k.startsWith('炸弹'))) bits.push('[炸弹]衍生物已实装（部署装备，被摧毁时造成2点伤害）');
  if (kw.some(k => k.startsWith('急速') || k.startsWith('游走'))) bits.push('移速档生效');
  return bits.join('；');
}

const OUT_OF_IDENTITY_IMPL = '领域越界（不在传奇领域身份内），不可编入卡组';

function fixPool(file, write) {
  const p = path.join(DATA, file);
  const raw = fs.readFileSync(p, 'utf8');
  const j = JSON.parse(raw);
  const identityArr = (j.legend && j.legend.domains)
    || (j.meta && j.meta.domain_identity) || [];
  const identity = new Set(coloredDomains({ domains: identityArr }));
  const cards = j.cards || [];
  const byId = new Map(cards.map(c => [c.id, c]));

  let legalFlips = 0;
  for (const c of cards) {
    const ok = isLegal(c, identity);
    if (!!c.legal === ok) continue;
    legalFlips++;
    c.legal = ok;
    // 只有 Unit 的 impl 承载合法性文案（法术/装备的 impl 与领域无关）。
    if (primaryType(c) === CT_UNIT && isPlayable(c) && (c.card_type === CT_UNIT)) {
      if (!ok) c.impl = OUT_OF_IDENTITY_IMPL;
      else c.impl = unitImpl(c);
    }
  }

  const deck = j.deck || [];
  const used = new Set(deck);
  const nameCount = new Map();
  for (const id of deck) {
    const c = byId.get(id);
    if (c) nameCount.set(c.name, (nameCount.get(c.name) || 0) + 1);
  }
  const reservedNames = new Set();
  if (j.legend && j.legend.name) reservedNames.add(j.legend.name);
  if (j.hero && j.hero.name) reservedNames.add(j.hero.name);

  const swaps = [];
  for (let i = 0; i < deck.length; i++) {
    const oldId = deck[i];
    const old = byId.get(oldId);
    if (!old || isLegal(old, identity)) continue;
    // 合法池不一定有 39 张不同的牌（例如 发条魔灵 只有 37 张），允许
    // 同名 ≤3 的重复副本——真实卡组本来就是 2~3 张同名。
    const cands = cards.filter(c => c.legal && isPlayable(c)
      && !reservedNames.has(c.name) && (nameCount.get(c.name) || 0) < 3
      && (c.id !== oldId || (nameCount.get(c.name) || 0) < 3));
    const typeOf = c => primaryType(c);
    cands.sort((a, b) => {
      const ta = typeOf(a) === typeOf(old) ? 0 : 1;
      const tb = typeOf(b) === typeOf(old) ? 0 : 1;
      if (ta !== tb) return ta - tb;
      const ua = used.has(a.id) ? 1 : 0;
      const ub = used.has(b.id) ? 1 : 0;
      if (ua !== ub) return ua - ub;
      const ea = Math.abs((a.energy ?? 0) - (old.energy ?? 0));
      const eb = Math.abs((b.energy ?? 0) - (old.energy ?? 0));
      if (ea !== eb) return ea - eb;
      const ca = a.energy ?? 0, cb = b.energy ?? 0;
      if (ca !== cb) return ca - cb;
      return String(a.id).localeCompare(String(b.id));
    });
    const pick = cands[0];
    if (!pick) throw new Error(`${file}: 找不到替换 ${old.name} 的合法卡`);
    used.delete(oldId);
    used.add(pick.id);
    nameCount.set(old.name, (nameCount.get(old.name) || 1) - 1);
    nameCount.set(pick.name, (nameCount.get(pick.name) || 0) + 1);
    swaps.push(`${old.name} → ${pick.name}`);
    deck[i] = pick.id;
  }

  // 符文牌堆：按主牌符能需求重算配比，沿用原有每色符文牌（id/name/thumb 不变）。
  const need = {};
  for (const d of identity) need[d] = 0;
  for (const id of deck) {
    const c = byId.get(id);
    if (!c || !c.power) continue;
    // 多色卡的 [c] 两种颜色任选（135.2.e.6.c）→ 需求按领域等分，与
    // DeckStore.power_need_of / auto_runes 同口径。
    const doms = coloredDomains(c);
    const list = doms.length > 0 ? doms : (c.power_domain ? [c.power_domain] : []);
    if (list.length === 0) continue;
    for (const d of list) {
      if (d in need) need[d] += Number(c.power) / list.length;
    }
  }
  const total = Object.values(need).reduce((a, b) => a + b, 0);
  const split = {};
  for (const d of identity) {
    split[d] = total === 0
      ? Math.floor(RUNE_DECK_SIZE / identity.size)
      : Math.max(1, Math.round(RUNE_DECK_SIZE * need[d] / total));
  }
  const sum = () => Object.values(split).reduce((a, b) => a + b, 0);
  while (sum() > RUNE_DECK_SIZE) {
    const d = Object.keys(split).sort((a, b) => split[b] - split[a])[0];
    if (split[d] <= 1) break;
    split[d]--;
  }
  while (sum() < RUNE_DECK_SIZE) {
    const d = Object.keys(split).sort((a, b) => need[a] - need[b])[0];
    split[d]++;
  }
  const runeTpl = {};
  for (const r of j.rune_deck || []) {
    if (!runeTpl[r.domain]) runeTpl[r.domain] = r;
  }
  const runes = [];
  for (const d of identity) {
    const tpl = runeTpl[d];
    if (!tpl) throw new Error(`${file}: 符文牌堆缺少 ${d} 模板`);
    for (let i = 0; i < split[d]; i++) runes.push({ ...tpl });
  }
  const order = [...identity];
  runes.sort((a, b) => {
    const ia = order.indexOf(a.domain), ib = order.indexOf(b.domain);
    if (ia !== ib) return ia - ib;
    return String(a.id).localeCompare(String(b.id));
  });
  const oldRunes = JSON.stringify(j.rune_deck || []);
  j.rune_deck = runes;

  const changed = legalFlips > 0 || swaps.length > 0 || oldRunes !== JSON.stringify(runes);
  console.log(`${file} | 身份 ${[...identity].join('+')} | legal 翻转 ${legalFlips} | 换牌 ${swaps.length}` +
    (swaps.length ? ' : ' + swaps.join(' / ') : '') +
    ` | 符文 ${JSON.stringify(split)}${changed ? '' : '（无变化）'}`);
  if (write && changed) fs.writeFileSync(p, JSON.stringify(j, null, 1));
  return changed;
}

function main() {
  const write = !process.argv.includes('--check');
  const files = fs.readdirSync(DATA)
    .filter(f => /^godot_game_data_rad(_L\d+)?\.json$/.test(f))
    .sort();
  let n = 0;
  for (const f of files) if (fixPool(f, write)) n++;
  console.log(`共 ${n}/${files.length} 个文件有改动${write ? '（已写回）' : '（--check 未写）'}`);
}

main();