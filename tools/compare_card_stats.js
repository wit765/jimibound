#!/usr/bin/env node
/**
 * 对比两轮自对弈卡牌统计（reports/card_stats_prev.json vs card_stats.json）。
 * 用法：node tools/compare_card_stats.js
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.join(__dirname, '..');
const A = path.join(ROOT, 'reports', 'card_stats_prev.json');
const B = path.join(ROOT, 'reports', 'card_stats.json');
for (const p of [A, B]) {
  if (!fs.existsSync(p)) { console.error('缺少', p); process.exit(1); }
}
const a = JSON.parse(fs.readFileSync(A, 'utf8'));
const b = JSON.parse(fs.readFileSync(B, 'utf8'));

const pct = (x) => (100 * x).toFixed(1) + '%';
console.log(`上一轮 ${a.games} 局  →  本轮 ${b.games} 局`);
console.log('\n=== 传奇胜率变化');
const la = Object.fromEntries((a.legends || []).map((l) => [l.lid, l]));
for (const l of b.legends || []) {
  const old = la[l.lid];
  const d = old ? (l.winrate - old.winrate) * 100 : 0;
  console.log(`  ${String(l.name).padEnd(18)} ${pct(old ? old.winrate : 0)} → ${pct(l.winrate)}  (${d >= 0 ? '+' : ''}${d.toFixed(1)}pp)`);
}

const ma = Object.fromEntries((a.cards || []).map((c) => [c.cid, c]));
const rows = [];
for (const c of b.cards || []) {
  const old = ma[c.cid];
  if (!old || old.plays < 30 || c.plays < 30) continue;
  rows.push({ ...c, old: old.winrate, d: c.winrate - old.winrate });
}
rows.sort((x, y) => y.d - x.d);
console.log('\n=== 提升最大 15 张');
for (const c of rows.slice(0, 15)) {
  console.log(`  ${(c.d * 100 >= 0 ? '+' : '')}${(c.d * 100).toFixed(1)}pp  ${c.cid.padEnd(14)} ${c.name}  ${pct(c.old)} → ${pct(c.winrate)}  (${c.wins}/${c.plays})`);
}
console.log('\n=== 下滑最大 15 张');
for (const c of rows.slice(-15).reverse()) {
  console.log(`  ${(c.d * 100).toFixed(1)}pp  ${c.cid.padEnd(14)} ${c.name}  ${pct(c.old)} → ${pct(c.winrate)}  (${c.wins}/${c.plays})`);
}

const bottom = [...(b.cards || [])].filter((c) => c.plays >= 30).sort((x, y) => x.winrate - y.winrate);
console.log('\n=== 本轮最差 20 张（plays≥30）');
for (const c of bottom.slice(0, 20)) {
  const old = ma[c.cid];
  console.log(`  ${pct(c.winrate)}  ${c.cid.padEnd(14)} ${c.name}  (${c.wins}/${c.plays})${old ? '  上一轮 ' + pct(old.winrate) : ''}`);
}