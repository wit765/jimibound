#!/usr/bin/env node
/**
 * 汇总反事实样本（data/cf/*.jsonl）：
 *   · 启发式选择在多少局面下不是最优（有候选重放后赢得更多/分差更大）；
 *   · 选错时启发式选的是什么动作、更好的替代是什么动作；
 *   · 按传奇分开统计，供 gen_legend_notes.js 写进经验笔记。
 *
 * 用法：node tools/analyze_cf.js [--out=reports/cf_stats.json]
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const ROOT = path.join(__dirname, '..');
const DIR = path.join(ROOT, 'data', 'cf');
const PREFIXES = String(args.prefixes || '').split(',').map((s) => s.trim()).filter(Boolean);
const files = fs.existsSync(DIR) ? fs.readdirSync(DIR).filter((f) => f.endsWith('.jsonl')
  && (!PREFIXES.length || PREFIXES.some((p) => f.startsWith(p + '_')))) : [];
if (!files.length) {
  console.error('没有 data/cf/*.jsonl，先跑 node tools/run_split_batch.js');
  process.exit(1);
}

const TYPES = ['play', 'spell', 'move', 'gear', 'ambush', 'end'];
const TYPE_CN = { play: '出牌', spell: '法术', move: '移动', gear: '装备', ambush: '待命', end: '结束' };
const typeOf = (f) => {
  for (let i = 0; i < 6; i++) if (f[20 + i] === 1) return TYPES[i];
  return 'end';
};

const stats = new Map();
function initLegend(id) {
  if (!stats.has(id)) stats.set(id, {
    rows: 0, regret: 0, strongRegret: 0,
    regretHeurType: {}, betterType: {}, typeRows: {}, rowsByType: {},
    paired: 0,
  });
  return stats.get(id);
}

let totalRows = 0;
for (const f of files) {
  for (const line of fs.readFileSync(path.join(DIR, f), 'utf8').split('\n')) {
    if (!line.trim()) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (!o.cands || o.cands.length < 2) continue;
    const actor = o.side === 0 ? o.a : o.b;
    if (!actor) continue;
    const L = initLegend(actor);
    L.rows++;
    totalRows++;
    const h = o.cands.find((c) => c.heur) || o.cands[0];
    const alts = o.cands.filter((c) => c !== h);
    let best = h;
    for (const c of alts) {
      if (c.win > best.win + 1e-6 || (Math.abs(c.win - best.win) <= 1e-6 && c.diff > best.diff + 1e-6)) best = c;
    }
    const isRegret = best !== h && (best.win > h.win + 1e-6 || (Math.abs(best.win - h.win) <= 1e-6 && best.diff > h.diff + 1e-6));
    const ht = typeOf(h.f);
    L.rowsByType[ht] = (L.rowsByType[ht] || 0) + 1;
    if (isRegret) {
      L.regret++;
      L.regretHeurType[ht] = (L.regretHeurType[ht] || 0) + 1;
      const bt = typeOf(best.f);
      L.betterType[bt] = (L.betterType[bt] || 0) + 1;
      if (best.win - h.win >= 0.5 - 1e-6) L.strongRegret++;
    } else {
      // 启发式就是最优：记录「这个动作类型在这里是对的」
      L.typeRows[ht] = (L.typeRows[ht] || 0) + 1;
    }
  }
}

const out = [];
for (const [id, s] of stats) {
  const rate = (a, b) => (b ? +(100 * a / b).toFixed(1) : 0);
  out.push({
    legend: id, rows: s.rows,
    regretRate: rate(s.regret, s.rows),
    strongRegretRate: rate(s.strongRegret, s.rows),
    regretByHeurType: Object.entries(s.regretHeurType)
      .map(([t, n]) => ({ type: t, cn: TYPE_CN[t], n, rate: rate(n, s.rowsByType[t] || 0) }))
      .sort((a, b) => b.n - a.n),
    betterType: Object.entries(s.betterType)
      .map(([t, n]) => ({ type: t, cn: TYPE_CN[t], n })).sort((a, b) => b.n - a.n),
  });
}
out.sort((a, b) => a.regretRate - b.regretRate);

console.log(`CF 文件 ${files.length} · 局面 ${totalRows}`);
console.log('\n=== 启发式失误率（存在赢面更好的候选）');
for (const o of out) {
  console.log(`  ${o.legend.padEnd(14)} 失误 ${String(o.regretRate).padStart(5)}%（强失误 ${o.strongRegretRate}%）  n=${o.rows}`);
  if (o.regretByHeurType.length) {
    console.log(`    选错时启发式动作: ${o.regretByHeurType.slice(0, 3).map((x) => `${x.cn} ${x.n}`).join(' / ')}`);
    console.log(`    更好的替代: ${o.betterType.slice(0, 3).map((x) => `${x.cn} ${x.n}`).join(' / ')}`);
  }
}

const outPath = path.join(ROOT, args.out || 'reports/cf_stats.json');
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify({ files: files.length, rows: totalRows, legends: out }, null, 1));
console.log(`\n明细：${path.relative(ROOT, outPath)}`);