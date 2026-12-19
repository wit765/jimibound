#!/usr/bin/env node
// 固定锚点 A/B：同一批对位、双方换边，比较两个 AI 档位的胜率。
//
// 用法：
//   node tools/eval_policy.js --cand=bc --base=normal --games=60 --workers=8
//   node tools/eval_policy.js --cand=learned --base=normal --pairs=p0,p3 --games=100
//
// 口径：
//   · 每个对位跑两个方向（cand 在 side0 / cand 在 side1），抵消先手与座位效应；
//   · 先手按局交替（selfplay 默认 first=alt）；
//   · 只统计胜负，不落盘（--no-disk=1）。
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const GODOT = args.godot || 'godot';
const ROOT = path.join(__dirname, '..');
const FOCUS = String(args.focus || '');
const CAND = args.cand || (FOCUS ? 'learned' : 'bc');
const BASE = args.base || 'normal';
const GAMES = Math.max(1, parseInt(args.games || '60', 10));
const WORKERS = Math.max(1, parseInt(args.workers || '8', 10));
const SEED = parseInt(args.seed || '880000', 10);
const ONLY = (args.pairs || '').split(',').filter(Boolean);
const POLICY = String(args.policy || '');
const REPORT = String(args.report || '');
const PREFIX = String(args.prefix || '');

// FORMAT=normal：标准 10 套代表对位（每套出现 2 次，覆盖全部卡组）。
// 默认 wild，保持历史锚点口径不变。
const FORMAT = String(args.format || process.env.FORMAT || 'wild');
let pairings = FORMAT === 'normal' ? [
  ['腕豪', '虚空遁地兽'],
  ['腕豪', '沙漠死神'],
  ['虚空遁地兽', '皎月女神'],
  ['沙漠死神', '虚空掠夺者'],
  ['虚空掠夺者', '荒漠屠夫'],
  ['荒漠屠夫', '傲之追猎者'],
  ['傲之追猎者', '山隐之焰'],
  ['山隐之焰', '含羞蓓蕾'],
  ['含羞蓓蕾', '虚空之女'],
  ['虚空之女', '腕豪'],
] : [
  ['虚空之女', '腕豪'],
  ['无极剑圣', '诡术妖姬'],
  ['虚空遁地兽', '刀锋舞者'],
  ['虚空之女', '诡术妖姬'],
  ['腕豪', '虚空遁地兽'],
  ['刀锋舞者', '无极剑圣'],
  // 2026-11-23：虚空掠夺者加入固定锚点。历史 6 对位对比用 --pairs=p0,p1,p2,p3,p4,p5。
  ['虚空掠夺者', '腕豪'],
  ['虚空掠夺者', '诡术妖姬'],
];
// --focus=卡组名：只跑「该卡组 vs 其余全部卡组」，用于单卡组训练后的固定锚点 A/B。
if (FOCUS) {
  const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
  const names = (JSON.parse(require('fs').readFileSync(userPath, 'utf8')).ALL || []).map((d) => d.name);
  if (!names.includes(FOCUS)) {
    console.error(`找不到卡组「${FOCUS}」；现有：${names.join('、')}`);
    process.exit(2);
  }
  pairings = names.filter((n) => n !== FOCUS).map((n) => [FOCUS, n]);
}

// 每个 job：一个对位的一个方向，拆给一个 selfplay 进程跑 GAMES 局。
const jobs = [];
let ji = 0;
for (let p = 0; p < pairings.length; p++) {
  if (ONLY.length && !ONLY.includes('p' + p)) continue;
  const [a, b] = pairings[p];
  // dir=0：cand 坐 side0（a）；dir=1：cand 坐 side1（b）。
  // focus 模式下 pair 是 [focus, 对手]：dir=1 时把对手换到 side0，保证候选始终是 focus。
  for (const dir of [0, 1]) {
    const ja = FOCUS && dir === 1 ? b : a;
    const jb = FOCUS && dir === 1 ? a : b;
    jobs.push({
      p, dir, a: ja, b: jb, jobIndex: ji++,
      s0: dir === 0 ? CAND : BASE,
      s1: dir === 1 ? CAND : BASE,
      seed: SEED + p * 10000 + dir * 5000,
    });
  }
}

const results = [];
let running = 0, cursor = 0;
const t0 = Date.now();

function next() {
  if (cursor >= jobs.length && running === 0) return finish();
  while (running < WORKERS && cursor < jobs.length) {
    const job = jobs[cursor++];
    running++;
    let buf = '';
    const p = spawn(GODOT, [
      '--headless', '--path', ROOT, '--script', 'res://tools/selfplay.gd', '--',
      `--a=${job.a}`, `--b=${job.b}`, `--games=${GAMES}`, `--seed=${job.seed}`,
      `--strength0=${job.s0}`, `--strength1=${job.s1}`, '--no-disk=1',
      '--stalemate=20', '--force-attack=8', `--format=${FORMAT}`,
    ], { stdio: ['ignore', 'pipe', 'pipe'],
      env: POLICY ? { ...process.env, POLICY_DIR: POLICY } : process.env });
    p.stdout.on('data', d => { buf += d.toString(); });
    p.stderr.on('data', d => { buf += d.toString(); });
    p.on('close', code => {
      running--;
      const m = buf.match(/a_wins=(\d+) b_wins=(\d+) draws=(\d+)/);
      const rec = {
        ...job, code,
        a_wins: m ? +m[1] : 0, b_wins: m ? +m[2] : 0, draws: m ? +m[3] : 0,
        ok: !!m,
      };
      // cand 的胜负：dir=0 时 cand 是 a；dir=1 时 cand 是 b。
      rec.cand_wins = job.dir === 0 ? rec.a_wins : rec.b_wins;
      rec.base_wins = job.dir === 0 ? rec.b_wins : rec.a_wins;
      results.push(rec);
      if (!rec.ok) console.log(`[${job.jobIndex}] 失败 exit=${code}\n${buf.slice(-800)}`);
      next();
    });
  }
}

function finish() {
  const wall = (Date.now() - t0) / 1000;
  let cw = 0, bw = 0, dr = 0;
  const byPair = {};
  const byDeck = {};
  for (const r of results) {
    cw += r.cand_wins; bw += r.base_wins; dr += r.draws;
    const k = `p${r.p}`;
    byPair[k] = byPair[k] || { cw: 0, bw: 0, dr: 0 };
    byPair[k].cw += r.cand_wins; byPair[k].bw += r.base_wins;
    byPair[k].dr += r.draws;
    // 候选方实际坐的卡组（focus 模式下恒为 focus 卡组）。
    const deck = r.dir === 0 ? r.a : r.b;
    byDeck[deck] = byDeck[deck] || { win: 0, games: 0 };
    byDeck[deck].win += r.cand_wins;
    byDeck[deck].games += r.cand_wins + r.base_wins;
  }
  const n = cw + bw;
  console.log(`EVAL cand=${CAND} base=${BASE} games=${cw + bw + dr} ` +
    `cand_wins=${cw} base_wins=${bw} draws=${dr} ` +
    `cand_winrate=${(n ? cw / n : 0).toFixed(3)} wall=${wall.toFixed(1)}s`);
  for (const k of Object.keys(byPair).sort()) {
    const d = byPair[k];
    const dn = d.cw + d.bw;
    console.log(`  ${k}: cand=${d.cw} base=${d.bw} draws=${d.dr} ` +
      `wr=${(dn ? d.cw / dn : 0).toFixed(3)}`);
  }
  for (const k of Object.keys(byDeck)) {
    const d = byDeck[k];
    console.log(`  ${k}: cand=${d.win} games=${d.games} ` +
      `wr=${(d.games ? d.win / d.games : 0).toFixed(3)}`);
  }
  if (REPORT) {
    fs.mkdirSync(path.dirname(path.resolve(ROOT, REPORT)), { recursive: true });
    fs.writeFileSync(path.resolve(ROOT, REPORT), JSON.stringify({
      at: new Date().toISOString(), cand: CAND, base: BASE, games: GAMES,
      workers: WORKERS, seed: SEED, focus: FOCUS, prefix: PREFIX,
      policy: POLICY, wall_s: +wall.toFixed(1),
      rows: Object.entries(byDeck).map(([deck, d]) => ({
        deck, win: d.win, games: d.games,
        rate: d.games ? +(d.win / d.games).toFixed(4) : null,
      })),
      pairs: results.map((r) => ({
        a: r.a, b: r.b, dir: r.dir, seed: r.seed,
        cand_wins: r.cand_wins, base_wins: r.base_wins, draws: r.draws, ok: r.ok,
      })),
    }, null, 1));
  }
  const bad = results.filter(r => !r.ok).length;
  if (bad) console.log(`  失败 job=${bad}`);
}

next();