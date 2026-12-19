#!/usr/bin/env node
// 多对位 BC 数据并行导出（2026-11-21，2026-11-24 补标准 6 套）。
// 覆盖全部已导入卡组的两两对位；每个对位拆成多个 shard，8 路并发。
//
// 用法：
//   GAMES_PER_PAIR=600 SHARDS=4 WORKERS=8 OUTDIR=data/bc/run_20261121 \
//     node tools/export_bc_multi.js
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const GODOT = 'godot';
const ROOT = '.';
const GAMES_PER_PAIR = Number(process.env.GAMES_PER_PAIR || 600);
const SHARDS = Number(process.env.SHARDS || 4);
const WORKERS = Number(process.env.WORKERS || 8);
const SEED = Number(process.env.SEED || 20261121);
const OUTDIR = process.env.OUTDIR || 'data/bc/run_20261121';
// BC 老师默认关闭走位随机抖动（0）。设 MOVE_NOISE=0.2 可复现旧（有噪声）数据。
const MOVE_NOISE = process.env.MOVE_NOISE || '0';
// ACT=bc 走 DAgger：BC 实际出手，老师只给标签（观测覆盖 BC 自己的分布）。
const ACT = process.env.ACT || 'teacher';
// PENDING=1 同时导出响应窗/待决行（P0；老师标签为启发式）。
const PENDING = process.env.PENDING || '0';
// 老师档位：默认沿用 export_bc.gd 的 normal；新“标准”档必须显式 STRENGTH=easy。
const STRENGTH = process.env.STRENGTH || '';
// PAIRS=2,4,5 只重跑指定对位（修 bug 后补数据用，种子不变）。
const ONLY = (process.env.PAIRS || '').split(',').filter(Boolean).map(Number);
// FORMAT=normal 时按标准禁卡表跑（默认 wild，旧数据口径不变）。
const FORMAT = process.env.FORMAT || 'wild';
const per = Math.ceil(GAMES_PER_PAIR / SHARDS);

const pairings = [
  ['虚空之女', '腕豪'],
  ['无极剑圣', '诡术妖姬'],
  ['虚空遁地兽', '刀锋舞者'],
  ['虚空之女', '诡术妖姬'],
  ['腕豪', '虚空遁地兽'],
  ['刀锋舞者', '无极剑圣'],
  // 2026-11-23：虚空掠夺者（Kha'Zix）加入 P0 BC 数据；放在末尾，旧 PAIRS 下标不变。
  ['虚空掠夺者', '腕豪'],
  ['虚空掠夺者', '虚空之女'],
  ['虚空掠夺者', '诡术妖姬'],
  // 2026-11-23：标准禁卡表下仅 5 套合法，标准 BC 专用有向对位（下标 9..28）。
  // 只给 FORMAT=normal + PAIRS=9..28 使用；旧对位下标保持不变。
  ['腕豪', '虚空遁地兽'], ['虚空遁地兽', '腕豪'],
  ['腕豪', '沙漠死神'], ['沙漠死神', '腕豪'],
  ['腕豪', '皎月女神'], ['皎月女神', '腕豪'],
  ['腕豪', '虚空掠夺者'], ['虚空掠夺者', '腕豪'],
  ['虚空遁地兽', '沙漠死神'], ['沙漠死神', '虚空遁地兽'],
  ['虚空遁地兽', '皎月女神'], ['皎月女神', '虚空遁地兽'],
  ['虚空遁地兽', '虚空掠夺者'], ['虚空掠夺者', '虚空遁地兽'],
  ['沙漠死神', '皎月女神'], ['皎月女神', '沙漠死神'],
  ['沙漠死神', '虚空掠夺者'], ['虚空掠夺者', '沙漠死神'],
  ['皎月女神', '虚空掠夺者'], ['虚空掠夺者', '皎月女神'],
  // 2026-11-24：荒漠屠夫也合法（禁卡表 2026-11-23 下 6 套合法）→
  // 补 10 条有向对位（下标 29..38）；PAIRS=9..38 覆盖标准全对位。
  ['腕豪', '荒漠屠夫'], ['荒漠屠夫', '腕豪'],
  ['虚空遁地兽', '荒漠屠夫'], ['荒漠屠夫', '虚空遁地兽'],
  ['沙漠死神', '荒漠屠夫'], ['荒漠屠夫', '沙漠死神'],
  ['皎月女神', '荒漠屠夫'], ['荒漠屠夫', '皎月女神'],
  ['虚空掠夺者', '荒漠屠夫'], ['荒漠屠夫', '虚空掠夺者'],
  // 2026-11-24：标准模式实际可见 10 套（6 套导入 + 4 套自带「标准 ·」卡组）。
  // 新卡组放末尾，旧下标 9..38 不变；标准全对位 = PAIRS=9..98（10×9 有向）。
  ['腕豪', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '腕豪'], ['虚空遁地兽', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '虚空遁地兽'],
  ['沙漠死神', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '沙漠死神'], ['皎月女神', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '皎月女神'],
  ['虚空掠夺者', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '虚空掠夺者'], ['荒漠屠夫', '标准 · 傲之追猎者'], ['标准 · 傲之追猎者', '荒漠屠夫'],
  ['腕豪', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '腕豪'], ['虚空遁地兽', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '虚空遁地兽'],
  ['沙漠死神', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '沙漠死神'], ['皎月女神', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '皎月女神'],
  ['虚空掠夺者', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '虚空掠夺者'], ['荒漠屠夫', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '荒漠屠夫'],
  ['标准 · 傲之追猎者', '标准 · 山隐之焰'], ['标准 · 山隐之焰', '标准 · 傲之追猎者'],
  ['腕豪', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '腕豪'],
  ['虚空遁地兽', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '虚空遁地兽'], ['沙漠死神', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '沙漠死神'],
  ['皎月女神', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '皎月女神'], ['虚空掠夺者', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '虚空掠夺者'],
  ['荒漠屠夫', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '荒漠屠夫'], ['标准 · 傲之追猎者', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '标准 · 傲之追猎者'],
  ['标准 · 山隐之焰', '标准 · 含羞蓓蕾'], ['标准 · 含羞蓓蕾', '标准 · 山隐之焰'],
  ['腕豪', '标准 · 虚空之女'], ['标准 · 虚空之女', '腕豪'],
  ['虚空遁地兽', '标准 · 虚空之女'], ['标准 · 虚空之女', '虚空遁地兽'], ['沙漠死神', '标准 · 虚空之女'], ['标准 · 虚空之女', '沙漠死神'],
  ['皎月女神', '标准 · 虚空之女'], ['标准 · 虚空之女', '皎月女神'], ['虚空掠夺者', '标准 · 虚空之女'], ['标准 · 虚空之女', '虚空掠夺者'],
  ['荒漠屠夫', '标准 · 虚空之女'], ['标准 · 虚空之女', '荒漠屠夫'], ['标准 · 傲之追猎者', '标准 · 虚空之女'], ['标准 · 虚空之女', '标准 · 傲之追猎者'],
  ['标准 · 山隐之焰', '标准 · 虚空之女'], ['标准 · 虚空之女', '标准 · 山隐之焰'], ['标准 · 含羞蓓蕾', '标准 · 虚空之女'], ['标准 · 虚空之女', '标准 · 含羞蓓蕾'],
];

// 2026-11-26：STD13=1 → 标准 13 套矩阵（10 旧 + 3 新导入），13×12 有向对位。
const STD_DECK13 = ["腕豪", "虚空遁地兽", "沙漠死神", "标准 · 皎月女神", "虚空掠夺者",
  "荒漠屠夫", "傲之追猎者", "山隐之焰", "含羞蓓蕾", "虚空之女",
  "沙漠皇帝", "愁云使者", "痛苦之拥"];
if (process.env.STD13 === "1") {
  pairings.length = 0;
  for (const a of STD_DECK13) for (const b of STD_DECK13) if (a !== b) pairings.push([a, b]);
}

// 2026-11-30：STD17=1 → 标准 17 套矩阵（13 旧 + 4 套新导入），17×16 有向对位。
const STD_DECK17 = [...STD_DECK13,
  "标准 · 无极剑圣", "黑暗之女", "无双剑姬", "标准 · 诡术妖姬"];
if (process.env.STD17 === "1") {
  pairings.length = 0;
  for (const a of STD_DECK17) for (const b of STD_DECK17) if (a !== b) pairings.push([a, b]);
}

const absOut = path.join(ROOT, OUTDIR);
fs.mkdirSync(absOut, { recursive: true });

const jobs = [];
let ji = 0;
for (let p = 0; p < pairings.length; p++) {
  if (ONLY.length > 0 && !ONLY.includes(p)) continue;
  for (let s = 0; s < SHARDS; s++) {
    const [a, b] = pairings[p];
    jobs.push({
      p, s, a, b,
      seed: SEED + p * 10000 + s * 1000,
      out: `res://${OUTDIR}/p${p}_s${s}.jsonl.gz`,
      log: path.join(absOut, `p${p}_s${s}.log`),
      jobIndex: ji++,
    });
  }
}

// 给监控用的 manifest：总 shard 数 / 老师档位 / 开始时间，面板才能显示百分比和 ETA。
fs.writeFileSync(path.join(absOut, "_export_manifest.json"), JSON.stringify({
  kind: "multi", dir: OUTDIR, pairs: pairings.length, shards_per_pair: SHARDS,
  total_shards: jobs.length, games_per_shard: per,
  strength: STRENGTH || "normal", format: FORMAT, pending: Number(PENDING),
  started_at: Date.now() / 1000, pid: process.pid,
}));

const t0 = Date.now();
const results = [];
let running = 0;
let cursor = 0;

function next() {
  if (cursor >= jobs.length && running === 0) return finish();
  while (running < WORKERS && cursor < jobs.length) {
    const job = jobs[cursor++];
    running++;
    const log = fs.createWriteStream(job.log);
    const p = spawn(GODOT, [
      '--headless', '--path', ROOT, '--script', 'res://tools/export_bc.gd', '--',
      `--a=${job.a}`, `--b=${job.b}`, `--games=${per}`, `--seed=${job.seed}`,
      `--out=${job.out}`, '--gzip=1', '--stalemate=20', '--force-attack=8',
      `--move-noise=${MOVE_NOISE}`, `--act=${ACT}`, `--pending=${PENDING}`,
      `--format=${FORMAT}`,
      ...(STRENGTH ? [`--strength=${STRENGTH}`] : []),
    ], { stdio: ['ignore', 'pipe', 'pipe'] });
    let buf = '';
    p.stdout.on('data', d => { buf += d.toString(); log.write(d); });
    p.stderr.on('data', d => { buf += d.toString(); log.write(d); });
    p.on('close', code => {
      running--;
      const m = buf.match(/BC done games=(\d+) rows=(\d+) unmatched=(\d+)/);
      const rec = { ...job, code, games: m ? +m[1] : 0, rows: m ? +m[2] : 0,
        unmatched: m ? +m[3] : 0, ok: !!m };
      results.push(rec);
      console.log(`[${job.jobIndex}] ${job.a} vs ${job.b} shard=${job.s} exit=${code} ` +
        `games=${rec.games} rows=${rec.rows} unmatched=${rec.unmatched}` +
        (rec.ok ? '' : '\n' + buf.slice(-1000)));
      log.end();
      next();
    });
  }
}

function finish() {
  const wall = (Date.now() - t0) / 1000;
  const games = results.reduce((a, r) => a + r.games, 0);
  const rows = results.reduce((a, r) => a + r.rows, 0);
  const unmatched = results.reduce((a, r) => a + r.unmatched, 0);
  console.log(`BC_MULTI dir=${OUTDIR} pairs=${pairings.length} shards=${SHARDS} ` +
    `games=${games} rows=${rows} unmatched=${unmatched} ` +
    `wall_secs=${wall.toFixed(1)} games_per_sec=${(games / wall).toFixed(2)}`);
}

next();