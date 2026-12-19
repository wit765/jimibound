#!/usr/bin/env node
/**
 * 用反事实样本训练打分器：data/cf/*.jsonl（tools/split_batch.gd 产出）。
 *
 * 标签：同一局面下，候选动作「重放后的胜负」更高的优先；胜负相同则比分差更高者优先。
 * 损失：pairwise logistic（Bradley-Terry），在特征差 (f_i - f_j) 上做逻辑回归。
 *
 * 用法：
 *   node tools/train_policy_cf.js [--epochs=200] [--lr=0.05] [--l2=0.001] [--out=data/policy_cf]
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const EPOCHS = parseInt(args.epochs || '200', 10);
const LR = parseFloat(args.lr || '0.05');
const L2 = parseFloat(args.l2 || '0.001');
const MIN_DWIN = parseFloat(args.min_dwin || '0');   // 只学「胜率差 ≥ 阈值」的强偏好
const LABEL = args.label || 'outcome';               // outcome | diff
const NO_TIE = args.no_tiebreak === '1' || args.no_tiebreak === 'true'; // 只用胜负差，不让分差兜底
let DIM = 0;
const inDir = path.join(__dirname, '..', 'data', 'cf');
const outDir = path.join(__dirname, '..', args.out || 'data/policy_cf');
fs.mkdirSync(outDir, { recursive: true });

const PREFIXES = String(args.prefixes || '').split(',').map((s) => s.trim()).filter(Boolean);
const pickFiles = (dir) => fs.readdirSync(dir).filter((f) => f.endsWith('.jsonl')
  && (!PREFIXES.length || PREFIXES.some((p) => f.startsWith(p + '_'))));
const files = fs.existsSync(inDir) ? pickFiles(inDir) : [];
if (!files.length) {
  console.error('没有 data/cf/*.jsonl，先跑 tools/split_batch.gd');
  process.exit(1);
}

const groups = new Map();   // actor -> [ {fi, fj, y} ]
let rows = 0;
let pairs = 0;
for (const f of files) {
  for (const line of fs.readFileSync(path.join(inDir, f), 'utf8').split('\n')) {
    if (!line.trim()) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (!o.cands || o.cands.length < 2) continue;
    const actor = o.side === 0 ? o.a : o.b;
    if (!actor) continue;
    if (!groups.has(actor)) groups.set(actor, []);
    const list = groups.get(actor);
    for (let i = 0; i < o.cands.length; i++) {
      for (let j = i + 1; j < o.cands.length; j++) {
        const ci = o.cands[i], cj = o.cands[j];
        if (!ci.f || !cj.f) continue;
        if (!DIM) DIM = ci.f.length;
        if (ci.f.length !== DIM || cj.f.length !== DIM) continue;
        // 多续局样本的 win 是 0–1 的小数：用胜率差做置信度权重，胜率相同再比平均分差。
        const dw = ci.win - cj.win;
        let y, wgt;
        if (LABEL === 'reg') {
          // 直接回归胜率差（带符号、带幅度），而不是二分类
          if (Math.abs(dw) < 1e-6) continue;
          list.push({ d: ci.f.map((v, k) => v - cj.f[k]), y: dw, wgt: 1, mode: 'reg' });
          pairs++;
          continue;
        }
        if (LABEL === 'diff') {
          const dd = ci.diff - cj.diff;
          if (Math.abs(dd) < 1e-6) continue;
          y = dd > 0 ? 1 : 0;
          wgt = Math.min(1, Math.abs(dd) / 3);
        } else if (Math.abs(dw) > 1e-6) {
          if (Math.abs(dw) < MIN_DWIN - 1e-9) continue;
          y = dw > 0 ? 1 : 0;
          wgt = Math.min(1, Math.abs(dw));
        } else if (!NO_TIE && MIN_DWIN <= 0 && Math.abs(ci.diff - cj.diff) > 1e-6) {
          y = ci.diff > cj.diff ? 1 : 0;
          wgt = 0.25;
        } else continue;
        // 多续局样本更可信：单次重放（n=1）按 1/3 计权，n≥3 满权。
        const conf = Math.min(1, Math.min(ci.n || 1, cj.n || 1) / 3);
        wgt *= conf;
        const d = new Array(DIM);
        for (let k = 0; k < DIM; k++) d[k] = ci.f[k] - cj.f[k];
        list.push({ d, y, wgt });
        pairs++;
      }
    }
    rows++;
  }
}
if (!rows) {
  console.error('反事实样本为空');
  process.exit(1);
}

function sigmoid(z) { return 1 / (1 + Math.exp(-z)); }
function dot(w, x) { let s = 0; for (let i = 0; i < DIM; i++) s += w[i] * x[i]; return s; }
function shuffle(a, rnd) {
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
}
function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const summary = [];
for (const [actor, data] of groups) {
  if (data.length < 40) {
    console.log(`跳过 ${actor}：偏好对只有 ${data.length}`);
    continue;
  }
  const rnd = mulberry32(4321);
  shuffle(data, rnd);
  const cut = Math.floor(data.length * 0.8);
  const train = data.slice(0, cut);
  const test = data.slice(cut);
  const w = new Array(DIM).fill(0);
  for (let ep = 0; ep < EPOCHS; ep++) {
    for (const r of train) {
      const z = dot(w, r.d);
      const g = r.mode === 'reg' ? (z - r.y) : (sigmoid(z) - r.y) * (r.wgt == null ? 1 : r.wgt);
      for (let i = 0; i < DIM; i++) w[i] -= LR * (g * r.d[i] + L2 * w[i]);
    }
  }
  const acc = test.reduce((n, r) => {
    const z = dot(w, r.d);
    const ok = r.mode === 'reg' ? ((z > 0) === (r.y > 0)) : ((z > 0 ? 1 : 0) === r.y);
    return n + (ok ? 1 : 0);
  }, 0) / Math.max(1, test.length);
  fs.writeFileSync(path.join(outDir, `${actor}.json`), JSON.stringify({
    dim: DIM, w: w.map((x) => +x.toFixed(6)),
    trained: { pairs: data.length, test_acc: +acc.toFixed(4), epochs: EPOCHS, source: 'counterfactual' },
  }, null, 1));
  summary.push({ actor, pairs: data.length, acc: +acc.toFixed(3) });
  console.log(`训练 ${actor}: 偏好对 ${data.length} · 验证准确率 ${(acc * 100).toFixed(1)}%`);
}

fs.writeFileSync(path.join(outDir, '_summary.json'), JSON.stringify({
  trained_at: new Date().toISOString(), rows, pairs, summary,
}, null, 1));
console.log(`完成：${summary.length} 个打分器 → ${path.relative(path.join(__dirname, '..'), outDir)}`);