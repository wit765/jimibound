#!/usr/bin/env node
/**
 * 随机对位循环赛：每对卡组两个方向各跑 G 局（先手按局交替），
 * 产出 tools/selfplay.gd 的标准 JSONL（可直接用于训练），并打印按座位的胜率。
 *
 * 用法：
 *   node tools/ladder.js [--games=40] [--workers=6] [--seed=70000]
 *
 * 设计口径：
 *   · 方向对调：A/B 与 B/A 都跑，抵消座位效应；
 *   · 先手交替：--first=alt（selfplay 默认），每局换先手方；
 *   · 输出：data/selfplay/l_<idx>.jsonl，前缀 l_ 便于分析只取本批。
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn } = require('child_process');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const GAMES = parseInt(args.games || '40', 10);
const WORKERS = Math.max(1, parseInt(args.workers || '6', 10));
const SEED = parseInt(args.seed || '70000', 10);
const STRENGTH = args.strength || 'normal';
const PREFIX = args.prefix || 'l_';
const GODOT = args.godot || 'godot';
const ROOT = path.join(__dirname, '..');
const OUT_DIR = path.join(ROOT, 'data', 'selfplay');

const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
const names = (JSON.parse(fs.readFileSync(userPath, 'utf8')).ALL || []).map((d) => d.name);
if (names.length < 2) {
  console.error('至少需要 2 套卡组');
  process.exit(1);
}
fs.mkdirSync(OUT_DIR, { recursive: true });

const jobs = [];
for (let i = 0; i < names.length; i++) {
  for (let j = i + 1; j < names.length; j++) {
    for (const swap of [0, 1]) {
      jobs.push({
        a: swap ? names[j] : names[i],
        b: swap ? names[i] : names[j],
        seed: SEED + jobs.length * 1000,
        idx: jobs.length,
      });
    }
  }
}

function runOne(j) {
  const argv = ['--headless', '--path', ROOT, '--script', 'res://tools/selfplay.gd', '--',
    `--a=${j.a}`, `--b=${j.b}`, `--games=${GAMES}`, `--seed=${j.seed}`,
    `--strength=${STRENGTH}`, '--first=alt',
    `--out=res://data/selfplay/${PREFIX}${j.idx}.jsonl`];
  return new Promise((res) => {
    const p = spawn(GODOT, argv, { stdio: ['ignore', 'pipe', 'pipe'] });
    let log = '';
    p.stdout.on('data', (d) => { log += d; });
    p.stderr.on('data', (d) => { log += d; });
    p.on('close', (code) => {
      const m = /a_wins=(\d+) b_wins=(\d+)/.exec(log);
      res({ ...j, code, aw: m ? +m[1] : null, bw: m ? +m[2] : null, log });
    });
  });
}

(async () => {
  const t0 = Date.now();
  let cur = 0;
  const out = [];
  async function worker() { while (cur < jobs.length) out.push(await runOne(jobs[cur++])); }
  await Promise.all(Array.from({ length: WORKERS }, worker));

  const stat = {};
  const init = (n) => (stat[n] = stat[n] || { win: 0, lose: 0 });
  for (const r of out) {
    if (r.aw == null) { console.error('FAIL', r.a, r.b, r.log.slice(-200)); continue; }
    init(r.a); init(r.b);
    stat[r.a].win += r.aw; stat[r.a].lose += r.bw;
    stat[r.b].win += r.bw; stat[r.b].lose += r.aw;
  }
  console.log(`\n=== 随机对位（每对每方向 ${GAMES} 局 · 先手交替 · ${WORKERS} 并发 · ${((Date.now() - t0) / 1000).toFixed(0)}s）`);
  const table = Object.entries(stat).map(([name, s]) => ({
    name, win: s.win, lose: s.lose, games: s.win + s.lose,
    winrate: +(s.win / Math.max(1, s.win + s.lose)).toFixed(4),
  })).sort((x, y) => y.winrate - x.winrate);
  for (const t of table) console.log(`  ${t.name.padEnd(16)} ${(t.winrate * 100).toFixed(1).padStart(5)}%  (${t.win}-${t.lose})`);
  fs.writeFileSync(path.join(ROOT, args.report || 'reports/ai_ladder.json'),
    JSON.stringify({ at: new Date().toISOString(), games_per_pair_per_side: GAMES,
      workers: WORKERS, strength: STRENGTH, table }, null, 1));
})();