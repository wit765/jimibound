#!/usr/bin/env node
/**
 * 训练「学习型」打分器：读取 tools/selfplay.gd 产出的 JSONL，
 * 按出牌方传奇 id 各训一个逻辑回归，输出 data/policy/<legend_id>.json。
 *
 * 用法：
 *   node tools/train_policy.js [--epochs=80] [--lr=0.1] [--l2=0.0001]
 *
 * 口径：
 *   · 特征维度 = PolicyScorer.gd 的 FEATURE_DIM（生成与推理共用，自动读取）；
 *   · 标签 = 该决策所在对局，出牌方最终是否获胜；
 *   · 纯 CPU（Node），不占显存。
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const EPOCHS = parseInt(args.epochs || '80', 10);
const LR = parseFloat(args.lr || '0.1');
const L2 = parseFloat(args.l2 || '0.0001');
// 与 PolicyScorer.gd 的 FEATURE_DIM 保持一致：直接读源码，避免手工改漏。
const SCORER_SRC = fs.readFileSync(path.join(__dirname, '..', 'scripts', 'PolicyScorer.gd'), 'utf8');
const DIM_MATCH = /const\s+FEATURE_DIM\s*:=\s*(\d+)/.exec(SCORER_SRC);
const DIM = DIM_MATCH ? parseInt(DIM_MATCH[1], 10) : 72;
console.log(`特征维度：${DIM}（来自 PolicyScorer.gd）`);
const MODE = args.mode || 'outcome';   // outcome | bc（只学实际被选中的动作）
const MIN_SAMPLES = parseInt(args.min_samples || '200', 10);
const MAX_SAMPLES = parseInt(args.max_samples || '0', 10);   // 每传奇上限，0=不设限

// --in 支持逗号分隔的多个目录（滚动窗口：当前轮 + 上一轮）。
const inDirs = String(args.in || 'data/selfplay').split(',')
  .map((d) => d.trim()).filter(Boolean)
  .map((d) => path.isAbsolute(d) ? d : path.join(__dirname, '..', d.replace(/^res:\/\//, '')));
const outDir = path.join(__dirname, '..', args.out || 'data/policy');
fs.mkdirSync(outDir, { recursive: true });

let files = [];
for (const d of inDirs) {
  if (!fs.existsSync(d)) continue;
  files = files.concat(fs.readdirSync(d).filter((f) => f.endsWith('.jsonl')).map((f) => path.join(d, f)));
}
if (!files.length) {
  console.error(`没有可训练的 JSONL（${inDirs.join(' , ')}）`);
  process.exit(1);
}

const groups = new Map();
let rows = 0;
for (const f of files) {
  const lines = fs.readFileSync(f, 'utf8').split('\n');
  for (const line of lines) {
    if (!line.trim()) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (!o.f || o.f.length !== DIM || o.actor == null || o.win == null) continue;
    var y = o.win ? 1 : 0;
    if (MODE === 'bc') { if (!o.chosen) continue; }
    if (MODE === 'imitate') { y = o.chosen ? 1 : 0; }
    if (!groups.has(o.actor)) groups.set(o.actor, []);
    const g = groups.get(o.actor);
    // 长时间滚动训练时限制内存：每个传奇最多保留 2×max_samples 行，足够随机截断。
    if (MAX_SAMPLES > 0 && g.length >= MAX_SAMPLES * 2) { rows++; continue; }
    g.push({ f: o.f, y, seed: o.seed || 0 });
    rows++;
  }
}
if (!rows) {
  console.error('JSONL 里没有可训练的行');
  process.exit(1);
}

function sigmoid(z) { return 1 / (1 + Math.exp(-z)); }
function dot(w, x) { let s = 0; for (let i = 0; i < DIM; i++) s += w[i] * x[i]; return s; }

function shuffle(arr, rnd) {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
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
const skipped = [];
for (const [actor, data] of groups) {
  const collected = data.length;
  if (collected < MIN_SAMPLES) {
    console.log(`跳过 ${actor}：样本只有 ${collected}（< ${MIN_SAMPLES}）`);
    skipped.push({ actor, collected, reason: 'below_min_samples' });
    continue;
  }
  const rnd = mulberry32(1234);
  shuffle(data, rnd);
  if (MAX_SAMPLES > 0 && data.length > MAX_SAMPLES) data.length = MAX_SAMPLES;
  const cut = Math.floor(data.length * 0.8);
  const train = data.slice(0, cut);
  const test = data.slice(cut);
  const w = new Array(DIM).fill(0);
  for (let ep = 0; ep < EPOCHS; ep++) {
    for (const r of train) {
      const p = sigmoid(dot(w, r.f));
      const g = p - r.y;
      for (let i = 0; i < DIM; i++) {
        w[i] -= LR * (g * r.f[i] + L2 * w[i]);
      }
    }
  }
  const acc = test.reduce((n, r) => n + (((dot(w, r.f) > 0) ? 1 : 0) === r.y ? 1 : 0), 0) / test.length;
  fs.writeFileSync(path.join(outDir, `${actor}.json`), JSON.stringify({
    dim: DIM, w: w.map((x) => +x.toFixed(6)),
    trained: { samples: data.length, collected, test_acc: +acc.toFixed(4),
      epochs: EPOCHS, mode: MODE, inputs: inDirs },
  }, null, 1));
  summary.push({ actor, samples: data.length, collected, acc: +acc.toFixed(3) });
  console.log(`训练 ${actor}: 样本 ${data.length}/${collected} · 验证准确率 ${(acc * 100).toFixed(1)}%`);
}

fs.writeFileSync(path.join(outDir, '_summary.json'), JSON.stringify({
  trained_at: new Date().toISOString(), rows, summary, skipped,
  inputs: inDirs, epochs: EPOCHS, min_samples: MIN_SAMPLES, max_samples: MAX_SAMPLES, mode: MODE,
}, null, 1));
console.log(`完成：${summary.length} 个打分器 → ${outDir}`);