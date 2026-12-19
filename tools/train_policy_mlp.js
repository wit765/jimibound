#!/usr/bin/env node
/**
 * 用反事实样本训练小 MLP 打分器（pairwise ranking）。
 *
 * 结构：43 → 32 → 16 → 1（ReLU），pairwise logistic 损失，Adam。
 * 输出：data/policy_mlp/<actor>.json
 *   {"dim":43,"layers":[{"w":[[...]],"b":[...]}, ...], "trained":{...}}
 *
 * 用法：
 *   node tools/train_policy_mlp.js [--epochs=40] [--lr=0.001] [--l2=0.0001] [--out=data/policy_mlp]
 */
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const EPOCHS = parseInt(args.epochs || '40', 10);
const LR = parseFloat(args.lr || '0.001');
const L2 = parseFloat(args.l2 || '0.0001');
const H1 = parseInt(args.h1 || '32', 10);
const H2 = parseInt(args.h2 || '16', 10);
const BATCH = parseInt(args.batch || '64', 10);
let DIM = 0;
const inDir = path.join(__dirname, '..', 'data', 'cf');
const outDir = path.join(__dirname, '..', args.out || 'data/policy_mlp');
fs.mkdirSync(outDir, { recursive: true });

const files = fs.existsSync(inDir) ? fs.readdirSync(inDir).filter((f) => f.endsWith('.jsonl')) : [];
if (!files.length) {
  console.error('没有 data/cf/*.jsonl');
  process.exit(1);
}

const groups = new Map();
let rows = 0;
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
        const dw = ci.win - cj.win;
        let y, wgt;
        if (Math.abs(dw) > 1e-6) { y = dw > 0 ? 1 : 0; wgt = Math.min(1, Math.abs(dw)); }
        else if (Math.abs(ci.diff - cj.diff) > 1e-6) { y = ci.diff > cj.diff ? 1 : 0; wgt = 0.25; }
        else continue;
        wgt *= Math.min(1, Math.min(ci.n || 1, cj.n || 1) / 3);
        list.push({ x: ci.f, z: cj.f, y, wgt });
      }
    }
    rows++;
  }
}
if (!rows) { console.error('反事实样本为空'); process.exit(1); }

function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
function shuffle(a, rnd) {
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
}
function sigmoid(z) { return 1 / (1 + Math.exp(-z)); }

function initLayer(nIn, nOut, rnd) {
  const scale = Math.sqrt(2 / nIn);
  const w = [];
  for (let o = 0; o < nOut; o++) {
    const row = new Array(nIn);
    for (let i = 0; i < nIn; i++) row[i] = (rnd() * 2 - 1) * scale;
    w.push(row);
  }
  return { w, b: new Array(nOut).fill(0), mw: w.map((r) => r.map(() => 0)), vw: w.map((r) => r.map(() => 0)), mb: new Array(nOut).fill(0), vb: new Array(nOut).fill(0) };
}
function forward(layers, x) {
  const acts = [x];
  let cur = x;
  for (let li = 0; li < layers.length; li++) {
    const L = layers[li];
    const out = new Array(L.w.length);
    for (let o = 0; o < L.w.length; o++) {
      let s = L.b[o];
      const row = L.w[o];
      for (let i = 0; i < row.length; i++) s += row[i] * cur[i];
      out[o] = (li === layers.length - 1) ? s : Math.max(0, s);
    }
    acts.push(out);
    cur = out;
  }
  return acts;
}
function backward(layers, acts, gradOut) {
  // gradOut: dL/d(output) for the final 1-dim output
  let g = gradOut;
  const grads = new Array(layers.length);
  for (let li = layers.length - 1; li >= 0; li--) {
    const L = layers[li];
    const input = acts[li];
    const out = acts[li + 1];
    if (li < layers.length - 1) {
      g = g.map((v, i) => (out[i] > 0 ? v : 0));
    }
    const gw = L.w.map((row) => new Array(row.length).fill(0));
    const gb = new Array(L.w.length).fill(0);
    for (let o = 0; o < L.w.length; o++) {
      gb[o] = g[o];
      for (let i = 0; i < input.length; i++) gw[o][i] = g[o] * input[i];
    }
    grads[li] = { gw, gb };
    if (li > 0) {
      const gi = new Array(input.length).fill(0);
      for (let o = 0; o < L.w.length; o++) {
        for (let i = 0; i < input.length; i++) gi[i] += L.w[o][i] * g[o];
      }
      g = gi;
    }
  }
  return grads;
}

const summary = [];
for (const [actor, data] of groups) {
  if (data.length < 100) {
    console.log(`跳过 ${actor}：偏好对只有 ${data.length}`);
    continue;
  }
  const rnd = mulberry32(7788);
  shuffle(data, rnd);
  const cut = Math.floor(data.length * 0.8);
  const train = data.slice(0, cut);
  const test = data.slice(cut);
  const layers = [
    initLayer(DIM, H1, rnd),
    initLayer(H1, H2, rnd),
    initLayer(H2, 1, rnd),
  ];
  let step = 0;
  for (let ep = 0; ep < EPOCHS; ep++) {
    shuffle(train, rnd);
    for (let start = 0; start < train.length; start += BATCH) {
      const batch = train.slice(start, start + BATCH);
      const accG = layers.map((L) => ({
        gw: L.w.map((r) => new Array(r.length).fill(0)),
        gb: new Array(L.b.length).fill(0),
      }));
      let count = 0;
      for (const r of batch) {
        const ax = forward(layers, r.x);
        const az = forward(layers, r.z);
        const p = sigmoid(ax[ax.length - 1][0] - az[az.length - 1][0]);
        const dz = (p - r.y) * (r.wgt == null ? 1 : r.wgt);
        const gx = backward(layers, ax, [dz]);
        const gz = backward(layers, az, [-dz]);
        for (let li = 0; li < layers.length; li++) {
          for (let o = 0; o < layers[li].w.length; o++) {
            for (let i = 0; i < layers[li].w[o].length; i++) {
              accG[li].gw[o][i] += gx[li].gw[o][i] + gz[li].gw[o][i];
            }
            accG[li].gb[o] += gx[li].gb[o] + gz[li].gb[o];
          }
        }
        count++;
      }
      step++;
      const b1 = 0.9, b2 = 0.999, eps = 1e-8;
      for (let li = 0; li < layers.length; li++) {
        const L = layers[li];
        for (let o = 0; o < L.w.length; o++) {
          for (let i = 0; i < L.w[o].length; i++) {
            const g = accG[li].gw[o][i] / Math.max(1, count) + L2 * L.w[o][i];
            L.mw[o][i] = b1 * L.mw[o][i] + (1 - b1) * g;
            L.vw[o][i] = b2 * L.vw[o][i] + (1 - b2) * g * g;
            const mh = L.mw[o][i] / (1 - Math.pow(b1, step));
            const vh = L.vw[o][i] / (1 - Math.pow(b2, step));
            L.w[o][i] -= LR * mh / (Math.sqrt(vh) + eps);
          }
          const gb = accG[li].gb[o] / Math.max(1, count);
          L.mb[o] = b1 * L.mb[o] + (1 - b1) * gb;
          L.vb[o] = b2 * L.vb[o] + (1 - b2) * gb * gb;
          const mh = L.mb[o] / (1 - Math.pow(b1, step));
          const vh = L.vb[o] / (1 - Math.pow(b2, step));
          L.b[o] -= LR * mh / (Math.sqrt(vh) + eps);
        }
      }
    }
  }
  let ok = 0;
  for (const r of test) {
    const ax = forward(layers, r.x);
    const az = forward(layers, r.z);
    const pred = ax[ax.length - 1][0] > az[az.length - 1][0] ? 1 : 0;
    if (pred === r.y) ok++;
  }
  const acc = ok / Math.max(1, test.length);
  const outLayers = layers.map((L) => ({
    w: L.w.map((row) => row.map((v) => +v.toFixed(5))),
    b: L.b.map((v) => +v.toFixed(5)),
  }));
  fs.writeFileSync(path.join(outDir, `${actor}.json`), JSON.stringify({
    dim: DIM, layers: outLayers,
    trained: { pairs: data.length, test_acc: +acc.toFixed(4), epochs: EPOCHS, hidden: [H1, H2], source: 'counterfactual-mlp' },
  }, null, 1));
  summary.push({ actor, pairs: data.length, acc: +acc.toFixed(3) });
  console.log(`MLP ${actor}: 偏好对 ${data.length} · 验证准确率 ${(acc * 100).toFixed(1)}%`);
}

fs.writeFileSync(path.join(outDir, '_summary.json'), JSON.stringify({
  trained_at: new Date().toISOString(), rows, summary,
}, null, 1));
console.log(`完成：${summary.length} 个 MLP → ${path.relative(path.join(__dirname, '..'), outDir)}`);