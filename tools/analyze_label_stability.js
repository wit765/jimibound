#!/usr/bin/env node
/**
 * 标签稳定性：同一批局面在 3 续局与 5 续局下的标注一致率。
 *
 * 比较口径：
 *   · 最优候选（胜率最高，平局比分差）是否一致；
 *   · 「胜率更高」这个符号在候选两两之间是否一致；
 *   · 候选胜率的相关性。
 *
 * 用法：node tools/analyze_label_stability.js [--a3=lab3 --a5=lab5]
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const P3 = args.a3 || 'lab3';
const P5 = args.a5 || 'lab5';
const DIR = path.join(__dirname, '..', 'data', 'cf');

function load(prefix) {
  const out = new Map();
  for (const f of fs.readdirSync(DIR)) {
    if (!f.startsWith(prefix + '_') || !f.endsWith('.jsonl')) continue;
    for (const line of fs.readFileSync(path.join(DIR, f), 'utf8').split('\n')) {
      if (!line.trim()) continue;
      let o;
      try { o = JSON.parse(line); } catch { continue; }
      if (!o.cands || o.cands.length < 2) continue;
      out.set(`${o.seed}|${o.side}|${o.at}`, o);
    }
  }
  return out;
}
const m3 = load(P3);
const m5 = load(P5);
if (!m3.size || !m5.size) {
  console.error('缺少 lab3/lab5 数据（先跑 S2d 两条命令）');
  process.exit(1);
}

const round = (x) => Math.round(x * 6) / 6;   // 3 续局的分辨率
let keys = 0, bestSame = 0, pairs = 0, signSame = 0;
let corrN = 0, sx = 0, sy = 0, sxx = 0, syy = 0, sxy = 0;
for (const [k, o3] of m3) {
  const o5 = m5.get(k);
  if (!o5) continue;
  keys++;
  // 按特征向量对齐候选（两次运行的候选顺序可能不同）
  const keyOf = (c) => c.f.join(',');
  const map5 = new Map(o5.cands.map((c) => [keyOf(c), c]));
  const common = o3.cands.filter((c) => map5.has(keyOf(c)));
  if (common.length < 2) continue;
  const best3 = common.reduce((a, b) => (b.win > a.win + 1e-6 || (Math.abs(b.win - a.win) <= 1e-6 && b.diff > a.diff)) ? b : a);
  // 重新算 5 续局集合的最优
  let bw5 = common[0];
  for (const c of common) {
    const c5 = map5.get(keyOf(c));
    const b5 = map5.get(keyOf(bw5));
    if (c5.win > b5.win + 1e-6 || (Math.abs(c5.win - b5.win) <= 1e-6 && c5.diff > b5.diff)) bw5 = c;
  }
  if (keyOf(best3) === keyOf(bw5)) bestSame++;
  for (let i = 0; i < common.length; i++) {
    const a3 = common[i];
    const a5 = map5.get(keyOf(a3));
    corrN++; sx += a3.win; sy += a5.win; sxx += a3.win * a3.win; syy += a5.win * a5.win; sxy += a3.win * a5.win;
  }
  // 两两符号一致率
  for (let i = 0; i < common.length; i++) {
    for (let j = i + 1; j < common.length; j++) {
      const a3i = common[i], a3j = common[j];
      const a5i = map5.get(keyOf(a3i)), a5j = map5.get(keyOf(a3j));
      const s3 = Math.sign(round(a3i.win - a3j.win));
      const s5 = Math.sign(a5i.win - a5j.win);
      if (s3 === 0 || s5 === 0) continue;
      pairs++;
      if (s3 === s5) signSame++;
    }
  }
}
const corr = corrN
  ? (corrN * sxy - sx * sy) / Math.sqrt((corrN * sxx - sx * sx) * (corrN * syy - sy * sy))
  : 0;
console.log(`对齐局面 ${keys} · 最优候选一致 ${bestSame}/${keys} = ${(100 * bestSame / Math.max(1, keys)).toFixed(1)}%`);
console.log(`候选两两符号一致 ${signSame}/${pairs} = ${(100 * signSame / Math.max(1, pairs)).toFixed(1)}%`);
console.log(`候选胜率相关系数 r=${corr.toFixed(3)}（n=${corrN}）`);
fs.writeFileSync(path.join(__dirname, '..', 'reports', 'label_stability.json'), JSON.stringify({
  at: new Date().toISOString(), matched: keys, bestAgree: +(bestSame / Math.max(1, keys)).toFixed(4),
  pairSigned: pairs, signAgree: +(signSame / Math.max(1, pairs)).toFixed(4), corr: +corr.toFixed(4),
}, null, 1));