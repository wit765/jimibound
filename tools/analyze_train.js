#!/usr/bin/env node
/**
 * 5 小时训练复盘：从 selfplay JSONL 的 result 行提取「对位胜负」，
 * 输出：总体胜率、对位矩阵、Bradley-Terry 强度（Elo 尺度）、每轮强度趋势、
 * 以及可选的对最终 policy 的独立评估。
 *
 * 用法：
 *   node tools/analyze_train.js --dir=reports/train_9h_20261122 \
 *     --data=data/selfplay_9h --eval-prefix=eval_final_
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const ROOT = path.join(__dirname, '..');
const OUT_DIR = path.join(ROOT, args.dir || 'reports/train_9h_20261122');
const DATA_DIR = path.join(ROOT, args.data || 'data/selfplay_9h');
const EVAL_PREFIX = args['eval-prefix'] || 'eval_final_';
const DECKS = JSON.parse(fs.readFileSync(
  path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json'), 'utf8')).ALL;
const NAMES = DECKS.map((d) => String(d.name));
const LEGENDS = DECKS.map((d) => String(d.legend));
const idxOf = Object.fromEntries(NAMES.map((n, i) => [n, i]));

const RESULT_RE = /"result":([01]),"score":\[[^\]]*\],"seed":(\d+)/g;
const DECISION_RE = /"seed":(\d+),"side":(\d+),"turn":\d+,"win":([01])/g;

function emptyMatrix(n) {
  return Array.from({ length: n }, () => Array.from({ length: n }, () => ({ w: 0, g: 0 })));
}
function addGame(h2h, a, b, aWins) {
  const i = idxOf[a], j = idxOf[b];
  if (i == null || j == null) return;
  h2h[i][j].g++;
  if (aWins) h2h[i][j].w++;
}

/** 读一个文件里的所有对局结果：result 行优先，旧文件回退到 side0 决策行。 */
function readGames(file) {
  const text = fs.readFileSync(file, 'utf8');
  const out = [];
  RESULT_RE.lastIndex = 0;
  let m;
  while ((m = RESULT_RE.exec(text))) out.push({ seed: +m[2], winner: +m[1] });
  if (out.length) return out;
  const s0 = new Map();
  const s1 = new Map();
  DECISION_RE.lastIndex = 0;
  while ((m = DECISION_RE.exec(text))) {
    if (m[2] === '0') s0.set(+m[1], +m[3]);
    else s1.set(+m[1], +m[3]);
  }
  for (const seed of new Set([...s0.keys(), ...s1.keys()])) {
    if (s0.has(seed)) out.push({ seed, winner: s0.get(seed) === 1 ? 0 : 1 });
    else if (s1.has(seed)) out.push({ seed, winner: s1.get(seed) === 1 ? 1 : 0 });
  }
  return out;
}

function mergeMatrix(dst, src) {
  for (let i = 0; i < dst.length; i++) {
    for (let j = 0; j < dst.length; j++) {
      dst[i][j].g += src[i][j].g;
      dst[i][j].w += src[i][j].w;
    }
  }
}

function summaryFromMatrix(h2h) {
  const n = NAMES.length;
  const stats = NAMES.map((name, i) => ({ name, games: 0, wins: 0 }));
  for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) {
      stats[i].games += h2h[i][j].g + h2h[j][i].g;
      stats[i].wins += h2h[i][j].w + (h2h[j][i].g - h2h[j][i].w);
    }
  }
  // 每局只记录在一个方向；非镜像对局对每名传奇各算 1 局，
  // 镜像对局在 h2h[i][i] 里被上面两个方向各加一次 → 2 个 side-game，均为 50%。
  return stats;
}

function btRatings(h2h) {
  const n = NAMES.length;
  const p = new Array(n).fill(1);
  const pseudo = 0.75;   // 每对位的先验（0.75 胜/负），防止稀疏轮次爆炸
  for (let it = 0; it < 400; it++) {
    const next = p.slice();
    for (let i = 0; i < n; i++) {
      let wins = 0;
      let denom = 0;
      for (let j = 0; j < n; j++) {
        if (i === j) continue;
        const g = h2h[i][j].g + h2h[j][i].g;
        if (g <= 0) continue;
        wins += h2h[i][j].w + pseudo;
        denom += g / (p[i] + p[j]);
      }
      if (denom > 0) next[i] = wins / denom;
    }
    const logMean = next.reduce((s, x) => s + Math.log(x), 0) / n;
    for (let i = 0; i < n; i++) next[i] /= Math.exp(logMean);
    for (let i = 0; i < n; i++) p[i] = next[i];
  }
  const scale = 400 / Math.LN10;
  return p.map((x) => +(scale * Math.log(x)).toFixed(1));
}

function epochWorkerPairs(e) {
  // metrics 在 reports 里，原始 JSONL 在 data/selfplay_5h 里。
  const m = JSON.parse(fs.readFileSync(path.join(OUT_DIR, e, 'metrics.json'), 'utf8'));
  return (m.workers || []).map((w, i) => ({
    file: path.join(DATA_DIR, e, `w${String(i).padStart(2, '0')}.jsonl`),
    a: w.a, b: w.b,
  }));
}

function ladderPairs() {
  const jobs = [];
  for (let i = 0; i < NAMES.length; i++) {
    for (let j = i + 1; j < NAMES.length; j++) {
      for (const swap of [0, 1]) {
        jobs.push({ a: swap ? NAMES[j] : NAMES[i], b: swap ? NAMES[i] : NAMES[j] });
      }
    }
  }
  return jobs;
}

function collect(pairs, tag) {
  const h2h = emptyMatrix(NAMES.length);
  let games = 0;
  for (const p of pairs) {
    if (!fs.existsSync(p.file)) continue;
    const gs = readGames(p.file);
    for (const g of gs) {
      addGame(h2h, p.a, p.b, g.winner === 0);
      games++;
    }
  }
  return { tag, games, h2h, stats: summaryFromMatrix(h2h), bt: btRatings(h2h) };
}

const epochs = fs.readdirSync(DATA_DIR)
  .filter((d) => /^e\d+$/.test(d))
  .sort();
if (args.debug) console.error('DBG epochs', epochs, 'from', DATA_DIR);
const allH2h = emptyMatrix(NAMES.length);
const perEpoch = [];
for (const e of epochs) {
  if (!fs.existsSync(path.join(OUT_DIR, e, 'metrics.json'))) continue;
  const pairs = epochWorkerPairs(e);
  if (args.debug) console.error('DBG', e, 'pairs', pairs.length, 'first', pairs[0]);
  const res = collect(pairs, e);
  if (args.debug) console.error('DBG', e, 'games', res.games);
  mergeMatrix(allH2h, res.h2h);
  perEpoch.push(res);
}
const overall = collect([], 'all');
overall.h2h = allH2h;
overall.stats = summaryFromMatrix(allH2h);
overall.bt = btRatings(allH2h);
overall.games = perEpoch.reduce((n, x) => n + x.games, 0);

// 最终 policy 独立评估（ladder 的 20 个有序对位）
let evalRes = null;
const evalFiles = fs.readdirSync(path.join(ROOT, 'data', 'selfplay'))
  .filter((f) => f.startsWith(EVAL_PREFIX) && f.endsWith('.jsonl'))
  .sort((a, b) => parseInt(a.match(/(\d+)\.jsonl$/)?.[1] || '0') - parseInt(b.match(/(\d+)\.jsonl$/)?.[1] || '0'));
if (evalFiles.length) {
  const jobs = ladderPairs();
  const pairs = evalFiles.map((f) => {
    const idx = parseInt(f.match(/(\d+)\.jsonl$/)?.[1] || '-1');
    const j = jobs[idx] || {};
    return { file: path.join(ROOT, 'data', 'selfplay', f), a: j.a, b: j.b };
  }).filter((p) => p.a && p.b);
  evalRes = collect(pairs, 'eval_final');
}
if (evalRes) evalRes.files = evalFiles.length;

// ---------- 最终训练型差异：相对 5 个传奇平均权重的突出特征 ----------
const F_NAMES = new Array(72).fill('特征');
Object.assign(F_NAMES, {
  0: '偏置', 1: '己方比分', 2: '对手比分', 3: '比分差', 4: '回合', 5: '己方手牌',
  6: '对手手牌', 7: '可用符文', 8: '对手可用符文',
  9: 'A己方单位', 10: 'A己方战力', 11: 'A敌方单位',
  12: 'B己方单位', 13: 'B己方战力', 14: 'B敌方单位',
  15: '控制A', 16: '控制B', 17: '基地单位', 18: '距胜利分', 19: '目标场敌方战力',
  20: '打出单位', 21: '打出法术', 22: '移动', 23: '打出装备', 24: '盖待命', 25: '结束回合',
  26: '费用', 27: '战力', 28: '战场', 29: '战斗余量', 30: '与启发式一致',
  39: '目标战力', 40: '目标在战场', 41: '目标阵营', 42: '目标瞬息',
  43: '低费手牌', 44: '中费手牌', 45: '高费手牌', 46: '手牌法术数', 47: '手牌单位数',
  48: '手牌最高战力', 49: '手牌总费用', 50: '可支付手牌数',
  51: '己方休眠单位', 52: '敌方休眠单位', 53: '己方单位数',
  54: '己方基地战力', 55: '敌方基地战力',
  56: 'A己方最高战力', 57: 'A敌方最高战力', 58: 'B己方最高战力', 59: 'B敌方最高战力',
  60: '场上符文数', 61: '休眠符文数', 62: '己方控制战场', 63: '敌方控制战场',
  64: '本回合出牌数', 65: '本回合单位数', 66: '本回合法术数',
  67: '费用≤可用符文', 68: '剩余符文', 69: '可翻控', 70: '战场有争夺',
});
const SEM = [...Array(72).keys()].filter((i) => i !== 0 && !(i >= 31 && i <= 38) && i !== 71);
const CATS = {
  '进攻/翻控': [1, 3, 19, 29, 69],
  '铺场/单位': [20, 27, 47, 53, 65],
  '法术/反应': [21, 46, 66],
  '资源/节奏': [7, 26, 50, 67, 68, 64],
  '控场/防守': [15, 16, 54, 55, 62, 63],
  '手牌/后期': [5, 18, 45, 49],
};
const finalModels = NAMES.map((name, i) => {
  const f = path.join(ROOT, 'data', 'policy', `${LEGENDS[i]}.json`);
  if (!fs.existsSync(f)) return { name, legend: LEGENDS[i], missing: true };
  const j = JSON.parse(fs.readFileSync(f, 'utf8'));
  return { name, legend: LEGENDS[i], w: j.w || [], trained: j.trained || {} };
});
const have = finalModels.filter((m) => m.w && m.w.length);
const meanW = new Array(72).fill(0);
for (const m of have) for (const i of SEM) meanW[i] += Number(m.w[i] || 0) / have.length;
for (const m of finalModels) {
  if (!m.w || !m.w.length) continue;
  const pick = SEM.map((i) => ({ i, name: F_NAMES[i], d: +Number(m.w[i] || 0) - meanW[i] }));
  m.topPos = [...pick].sort((a, b) => b.d - a.d).slice(0, 5);
  m.topNeg = [...pick].sort((a, b) => a.d - b.d).slice(0, 5);
  let best = '', bestV = -1e9, cats = {};
  for (const [k, ids] of Object.entries(CATS)) {
    const v = ids.reduce((n, i) => n + (Number(m.w[i] || 0) - meanW[i]), 0) / Math.max(1, ids.length);
    cats[k] = +v.toFixed(3);
    if (v > bestV) { bestV = v; best = k; }
  }
  m.relativeTendency = best; m.relativeCats = cats;
}

const out = {
  at: new Date().toISOString(), total_games: overall.games,
  training_types: finalModels.map((m) => ({
    name: m.name, legend: m.legend, trained: m.trained,
    relativeTendency: m.relativeTendency, relativeCats: m.relativeCats,
    topPositive: m.topPos, topNegative: m.topNeg,
  })),
  legends: NAMES.map((name, i) => ({
    name, legend: LEGENDS[i],
    games: overall.stats[i].games, wins: overall.stats[i].wins,
    winrate: +(overall.stats[i].wins / Math.max(1, overall.stats[i].games)).toFixed(4),
    bt: overall.bt[i],
  })).sort((a, b) => b.bt - a.bt),
  h2h: NAMES.map((a, i) => Object.fromEntries(NAMES.map((b, j) => {
    const g = allH2h[i][j].g;
    return [b, g ? +(allH2h[i][j].w / g).toFixed(4) : null];
  }))),
  epochs: perEpoch.map((e) => ({
    tag: e.tag, games: e.games,
    stats: NAMES.map((name, i) => ({
      name, games: e.stats[i].games, wins: e.stats[i].wins,
      winrate: +(e.stats[i].wins / Math.max(1, e.stats[i].games)).toFixed(4), bt: e.bt[i],
    })).sort((a, b) => b.bt - a.bt),
  })),
  eval_final: evalRes ? {
    games: evalRes.games,
    stats: NAMES.map((name, i) => ({
      name, games: evalRes.stats[i].games, wins: evalRes.stats[i].wins,
      winrate: +(evalRes.stats[i].wins / Math.max(1, evalRes.stats[i].games)).toFixed(4),
      bt: evalRes.bt[i],
    })).sort((a, b) => b.bt - a.bt),
  } : null,
};
fs.writeFileSync(path.join(OUT_DIR, 'analysis.json'), JSON.stringify(out, null, 1));

// ---------- markdown ----------
const L = [];
L.push('# 5 小时自适应训练 · 控制对位后的复盘');
L.push('');
L.push(`- 统计对局：${out.total_games}（从每轮 JSONL 的 result 行去重；含镜像/双向）`);
L.push('- 说明：每轮 12 路只跑 12 个对位，直接把某传奇的「当轮胜率」横向比较会被对手构成严重污染；下表用 Bradley-Terry（Elo 尺度）控制对手强度。');
L.push('');
L.push('## 总体强度（全部 10 轮）');
L.push('');
L.push('| 排名 | 传奇 | BT 强度 | 原始胜率 | 局数 |');
L.push('|---:|---|---:|---:|---:|');
out.legends.forEach((x, i) => L.push(`| ${i + 1} | ${x.name} | ${x.bt} | ${(x.winrate * 100).toFixed(1)}% | ${x.games} |`));
L.push('');
L.push('## 训练型差异（相对 5 个传奇的平均权重）');
L.push('');
L.push('> 同一个「比分差」特征会让所有传奇都偏向进攻，所以这里先减去 5 个模型的平均权重，再看每个传奇**额外**重视什么。');
L.push('');
L.push('| 传奇 | 相对倾向 | 突出正向（相对平均） | 突出负向（相对平均） |');
L.push('|---|---|---|---|');
for (const m of out.training_types) {
  const pos = (m.topPositive || []).slice(0, 3).map((x) => `${F_NAMES[x.i]} ${x.d.toFixed(2)}`).join(' / ');
  const neg = (m.topNegative || []).slice(0, 3).map((x) => `${F_NAMES[x.i]} ${x.d.toFixed(2)}`).join(' / ');
  L.push(`| ${m.name} | ${m.relativeTendency || '-'} | ${pos} | ${neg} |`);
}
L.push('');
L.push('## 对位矩阵（行胜率）');
L.push('');
L.push(`| 行 \\ 列 | ${NAMES.map((n) => n.replace('导入 · ', '')).join(' | ')} |`);
L.push(`|---|${NAMES.map(() => '---:').join('|')}|`);
NAMES.forEach((a, i) => {
  const cells = NAMES.map((b, j) => {
    if (i === j) return '-';
    const g = allH2h[i][j].g;
    return g ? `${(100 * allH2h[i][j].w / g).toFixed(1)}%` : '-';
  });
  L.push(`| ${a.replace('导入 · ', '')} | ${cells.join(' | ')} |`);
});
L.push('');
L.push('## 每轮原始胜率（对手构成不同，只适合看趋势）');
L.push('');
L.push('> 每轮只有 12 个对位，同一传奇在不同轮遇到的对手不同；这一节的百分比不能直接横向比较谁变强了，控制对手后的总评见上面的 BT。');
L.push('');
L.push(`| 轮 | 局数 | ${NAMES.map((n) => n.replace('导入 · ', '')).join(' | ')} |`);
L.push(`|---:|---:|${NAMES.map(() => '---:').join('|')}|`);
for (const e of out.epochs) {
  const by = Object.fromEntries(e.stats.map((x) => [x.name, x]));
  const cells = NAMES.map((n) => {
    const x = by[n];
    return x && x.games ? `${(100 * x.winrate).toFixed(1)}% (${x.games})` : '-';
  });
  L.push(`| ${e.tag} | ${e.games} | ${cells.join(' | ')} |`);
}
L.push('');
if (out.eval_final) {
  L.push('## 最终 policy 独立评估');
  L.push('');
  L.push(`- 对局：${out.eval_final.games}（5 组传奇的 20 个有序对位 × 每对固定局数，先手交替）`);
  L.push('');
  L.push('| 传奇 | 胜率 | BT 强度 | 局数 |');
  L.push('|---|---:|---:|---:|');
  for (const x of out.eval_final.stats) {
    L.push(`| ${x.name} | ${(x.winrate * 100).toFixed(1)}% | ${x.bt} | ${x.games} |`);
  }
  L.push('');
}
L.push('> BT 强度以 400/ln10 缩放，400 分约等于 10:1 的胜率比；稀疏轮次加了 0.75 对位先验，仍只适合看趋势，不宜当绝对分。');
fs.writeFileSync(path.join(OUT_DIR, 'analysis.md'), L.join('\n'));
console.log(`wrote ${path.relative(ROOT, path.join(OUT_DIR, 'analysis.md'))}`);
console.log(L.join('\n'));