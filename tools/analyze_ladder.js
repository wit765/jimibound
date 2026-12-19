#!/usr/bin/env node
/**
 * 汇总随机对位数据（data/selfplay/l_*.jsonl），按传奇输出「对局经验」：
 *   · 总胜率 / 分对位胜率 / 座位胜率
 *   · 平均终局比分、平均决策数
 *   · 胜局 vs 负局的动作构成（出牌/法术/移动/装备/待命/结束）
 *   · 领先/落后时的胜率（优势保持力、翻盘力）
 *
 * 用法：node tools/analyze_ladder.js [--out=reports/legend_stats.json]
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const ROOT = path.join(__dirname, '..');
const DIR = path.join(ROOT, 'data', 'selfplay');
const FILES = fs.existsSync(DIR)
  ? fs.readdirSync(DIR).filter((f) => /^l_/.test(f) && f.endsWith('.jsonl'))
  : [];
if (!FILES.length) {
  console.error('没有 data/selfplay/l_*.jsonl，先跑 node tools/ladder.js');
  process.exit(1);
}

const TYPES = ['play', 'spell', 'move', 'gear', 'ambush', 'end'];
const TYPE_CN = { play: '出牌', spell: '法术', move: '移动', gear: '装备', ambush: '待命', end: '结束' };
const stats = {};   // legend -> {...}
const pair = {};    // "x vs y" -> {games, wins:{x,y}}

function initLegend(name) {
  return stats[name] || (stats[name] = {
    games: 0, win: 0, lose: 0, score: 0, oppScore: 0,
    decisions: 0, winsDecisions: 0, lossesDecisions: 0,
    mixWin: new Array(6).fill(0), mixLoss: new Array(6).fill(0),
    seat: [{ games: 0, win: 0 }, { games: 0, win: 0 }],
    vs: {},
    ahead: { n: 0, win: 0 }, behind: { n: 0, win: 0 },
  });
}

let totalRows = 0;
let perFileMissingMap = 0;
for (const f of FILES) {
  const bySide = [{}, {}];
  const results = [];
  const rows = [];
  for (const line of fs.readFileSync(path.join(DIR, f), 'utf8').split('\n')) {
    if (!line.trim()) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (o.result !== undefined) { results.push(o); continue; }
    if (!o.f || o.f.length < 26 || o.actor == null) continue;
    totalRows++;
    rows.push(o);
    bySide[o.side][o.actor] = true;
  }
  const legendOf = bySide.map((m) => Object.keys(m)[0] || '');
  if (!legendOf[0] || !legendOf[1]) { perFileMissingMap++; continue; }

  for (const r of results) {
    const w = Number(r.result);
    if (w !== 0 && w !== 1) continue;
    const winner = legendOf[w];
    const loser = legendOf[1 - w];
    const lw = initLegend(winner);
    const ll = initLegend(loser);
    lw.games++; lw.win++;
    ll.games++; ll.lose++;
    lw.score += Number(r.score[w]); lw.oppScore += Number(r.score[1 - w]);
    ll.score += Number(r.score[1 - w]); ll.oppScore += Number(r.score[w]);
    lw.seat[w].games++; lw.seat[w].win++;
    ll.seat[1 - w].games++;
    lw.vs[loser] = lw.vs[loser] || { games: 0, win: 0 };
    lw.vs[loser].games++; lw.vs[loser].win++;
    ll.vs[winner] = ll.vs[winner] || { games: 0, win: 0 };
    ll.vs[winner].games++;
    const key = [winner, loser].sort().join(' vs ');
    pair[key] = pair[key] || { games: 0, wins: {} };
    pair[key].games++;
    pair[key].wins[winner] = (pair[key].wins[winner] || 0) + 1;
  }

  for (const o of rows) {
    const L = initLegend(o.actor);
    L.decisions++;
    let t = 0;
    for (let i = 0; i < 6; i++) if (o.f[20 + i] === 1) { t = i; break; }
    const diff = o.f[3] * 8;   // 分数差（我方-对方）
    if (o.win === 1) { L.winsDecisions++; L.mixWin[t]++; } else { L.lossesDecisions++; L.mixLoss[t]++; }
    if (diff >= 2) { L.ahead.n++; if (o.win === 1) L.ahead.win++; }
    if (diff <= -2) { L.behind.n++; if (o.win === 1) L.behind.win++; }
  }
}

const out = [];
for (const [name, s] of Object.entries(stats)) {
  const pct = (a, b) => (b ? +(100 * a / b).toFixed(1) : 0);
  const vs = Object.entries(s.vs).map(([n, v]) => ({
    vs: n, games: v.games, win: v.win, winrate: pct(v.win, v.games),
  })).sort((a, b) => b.games - a.games);
  out.push({
    name,
    games: s.games, win: s.win, lose: s.lose, winrate: pct(s.win, s.games),
    avgScore: +(s.score / Math.max(1, s.games)).toFixed(2),
    avgOppScore: +(s.oppScore / Math.max(1, s.games)).toFixed(2),
    decisionsPerGame: +(s.decisions / Math.max(1, s.games)).toFixed(1),
    seat: s.seat.map((x) => ({ games: x.games, winrate: pct(x.win, x.games) })),
    mixWin: s.mixWin.map((n, i) => ({ type: TYPES[i], cn: TYPE_CN[TYPES[i]], pct: pct(n, s.winsDecisions) })),
    mixLoss: s.mixLoss.map((n, i) => ({ type: TYPES[i], cn: TYPE_CN[TYPES[i]], pct: pct(n, s.lossesDecisions) })),
    ahead: { n: s.ahead.n, winrate: pct(s.ahead.win, s.ahead.n) },
    behind: { n: s.behind.n, winrate: pct(s.behind.win, s.behind.n) },
    vs,
  });
}
out.sort((a, b) => b.winrate - a.winrate);

console.log(`LADDER 文件 ${FILES.length - perFileMissingMap}/${FILES.length} · 决策行 ${totalRows}`);
console.log('\n=== 传奇总览（座位对调 + 先手交替）');
for (const o of out) {
  console.log(`  ${o.name.padEnd(10)} ${String(o.winrate).padStart(5)}%  ${o.win}-${o.lose}  均分 ${o.avgScore.toFixed(1)}:${o.avgOppScore.toFixed(1)}  ` +
    `座位 ${o.seat[0].winrate}%/${o.seat[1].winrate}%  决策/局 ${o.decisionsPerGame}`);
}
console.log('\n=== 动作构成（胜局 → 负局，按决策点）');
for (const o of out) {
  const a = o.mixWin.map((x) => `${x.cn}${x.pct}`).join(' ');
  const b = o.mixLoss.map((x) => `${x.cn}${x.pct}`).join(' ');
  console.log(`  ${o.name.padEnd(10)} 胜: ${a}`);
  console.log(`  ${''.padEnd(10)} 负: ${b}`);
}
console.log('\n=== 领先/落后（决策点口径）');
for (const o of out) {
  console.log(`  ${o.name.padEnd(10)} 领先≥2分 ${o.ahead.winrate}%（n=${o.ahead.n}）  落后≥2分 ${o.behind.winrate}%（n=${o.behind.n}）`);
}
console.log('\n=== 分对位（两方向合并）');
for (const [k, v] of Object.entries(pair)) {
  const [x, y] = k.split(' vs ');
  console.log(`  ${x.padEnd(10)} ${String(v.wins[x] || 0).padStart(3)} : ${String(v.wins[y] || 0).padEnd(3)} ${y}`);
}

const outPath = path.join(ROOT, args.out || 'reports/legend_stats.json');
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify({ files: FILES.length, rows: totalRows, legends: out, pairs: pair }, null, 1));
console.log(`\n明细：${path.relative(ROOT, outPath)}`);