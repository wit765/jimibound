#!/usr/bin/env node
/**
 * 合并多份卡牌统计（同一套 AI 版本的多次跑批）。
 * 用法：node tools/merge_card_stats.js [--a=reports/card_stats.json] [--b=reports/card_stats_aux.json] [--out=reports/card_stats_merged.json]
 */
const fs = require('fs');
const path = require('path');
const args = {};
for (const x of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(x);
  if (m) args[m[1]] = m[2];
}
const ROOT = path.join(__dirname, '..');
const A = path.join(ROOT, args.a || 'reports/card_stats.json');
const B = path.join(ROOT, args.b || 'reports/card_stats_aux.json');
const OUT = path.join(ROOT, args.out || 'reports/card_stats_merged.json');
for (const p of [A, B]) {
  if (!fs.existsSync(p)) { console.error('缺少', p); process.exit(1); }
}
const a = JSON.parse(fs.readFileSync(A, 'utf8'));
const b = JSON.parse(fs.readFileSync(B, 'utf8'));

const cards = {};
const legends = {};
let games = 0;
for (const src of [a, b]) {
  games += Number(src.games || 0);
  for (const c of src.cards || []) {
    const cur = cards[c.cid] || { cid: c.cid, name: c.name, plays: 0, wins: 0 };
    cur.plays += Number(c.plays || 0);
    cur.wins += Number(c.wins || 0);
    cards[c.cid] = cur;
  }
  for (const l of src.legends || []) {
    const cur = legends[l.lid] || { lid: l.lid, name: l.name, games: 0, wins: 0 };
    cur.games += Number(l.games || 0);
    cur.wins += Number(l.wins || 0);
    legends[l.lid] = cur;
  }
}
const report = {
  at: new Date().toISOString(),
  games,
  sources: [path.relative(ROOT, A), path.relative(ROOT, B)],
  cards: Object.values(cards).map((c) => ({ ...c, winrate: c.plays ? +(c.wins / c.plays).toFixed(4) : 0 }))
    .sort((x, y) => x.winrate - y.winrate),
  legends: Object.values(legends).map((l) => ({ ...l, winrate: l.games ? +(l.wins / l.games).toFixed(4) : 0 }))
    .sort((x, y) => y.winrate - x.winrate),
};
fs.writeFileSync(OUT, JSON.stringify(report, null, 1));
console.log(`合并 ${games} 局 → ${path.relative(ROOT, OUT)}`);
console.log('\n=== 传奇胜率');
for (const l of report.legends) {
  console.log(`  ${String(l.name).padEnd(18)} ${(100 * l.winrate).toFixed(1)}%  (${l.wins}-${l.games - l.wins})`);
}
console.log('\n=== 最差 15 张（plays≥30）');
for (const c of report.cards.filter((c) => c.plays >= 30).slice(0, 15)) {
  console.log(`  ${(100 * c.winrate).toFixed(1)}%  ${c.cid.padEnd(14)} ${c.name}  (${c.wins}/${c.plays})`);
}