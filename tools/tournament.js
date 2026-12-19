#!/usr/bin/env node
/**
 * 随机匹配 / 循环赛：把本地卡组两两对打，跑 tools/selfplay.gd，汇总胜率。
 *
 * 用法：
 *   node tools/tournament.js [--games=8] [--workers=3] [--seed=1000]
 *
 * 资源口径：
 *   · Godot 以 --headless 运行，纯 CPU；
 *   · 默认 3 个并发进程（可调），不调用本地大模型、不占显存；
 *   · 结果写入 reports/ai_tournament.json。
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
const GAMES = parseInt(args.games || '8', 10);
const WORKERS = Math.max(1, Math.min(parseInt(args.workers || '3', 10), Math.max(1, os.cpus().length - 1)));
const SEED = parseInt(args.seed || '1000', 10);
const GODOT = args.godot || 'godot';
const ROOT = path.join(__dirname, '..');
const OUT_DIR = path.join(ROOT, 'data', 'selfplay');
const REPORT = path.join(ROOT, 'reports', 'ai_tournament.json');

const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
const decks = JSON.parse(fs.readFileSync(userPath, 'utf8')).ALL || [];
const names = decks.map((d) => d.name);
if (names.length < 2) {
  console.error('至少需要 2 套卡组');
  process.exit(1);
}

fs.mkdirSync(OUT_DIR, { recursive: true });

const pairs = [];
for (let i = 0; i < names.length; i++) {
  for (let j = i + 1; j < names.length; j++) pairs.push([names[i], names[j]]);
}

function runOne(pair, idx) {
  const out = path.join(OUT_DIR, `t_${idx}.jsonl`);
  const argv = [
    '--headless', '--path', ROOT, '--script', 'res://tools/selfplay.gd', '--',
    `--a=${pair[0]}`, `--b=${pair[1]}`, `--games=${GAMES}`,
    `--seed=${SEED + idx * 1000}`, `--out=res://data/selfplay/t_${idx}.jsonl`,
  ];
  return new Promise((resolve) => {
    const p = spawn(GODOT, argv, { stdio: ['ignore', 'pipe', 'pipe'] });
    let log = '';
    p.stdout.on('data', (d) => { log += d; });
    p.stderr.on('data', (d) => { log += d; });
    p.on('close', (code) => resolve({ pair, idx, code, out, log }));
  });
}

async function main() {
  const t0 = Date.now();
  const results = [];
  let cursor = 0;
  async function worker() {
    while (cursor < pairs.length) {
      const i = cursor++;
      results.push(await runOne(pairs[i], i));
      process.stdout.write(`\r完成 ${results.length}/${pairs.length} 组`);
    }
  }
  await Promise.all(Array.from({ length: WORKERS }, worker));
  process.stdout.write('\n');

  const stat = {};
  const pairStat = [];
  const init = (n) => { stat[n] = stat[n] || { win: 0, lose: 0, games: 0 }; };
  for (const r of results) {
    init(r.pair[0]); init(r.pair[1]);
    let aWins = 0, bWins = 0;
    for (const line of fs.readFileSync(r.out, 'utf8').split('\n')) {
      if (!line.trim()) continue;
      let o; try { o = JSON.parse(line); } catch { continue; }
      if (o.result == null) continue;
      if (o.result === 0) { aWins++; stat[r.pair[0]].win++; stat[r.pair[1]].lose++; }
      else if (o.result === 1) { bWins++; stat[r.pair[1]].win++; stat[r.pair[0]].lose++; }
      else continue;
      stat[r.pair[0]].games++; stat[r.pair[1]].games++;
    }
    pairStat.push({ a: r.pair[0], b: r.pair[1], aWins, bWins });
  }

  const table = Object.entries(stat).map(([name, s]) => ({
    name, games: s.games, win: s.win, lose: s.lose,
    winrate: s.games ? +(s.win / s.games).toFixed(4) : 0,
  })).sort((x, y) => y.winrate - x.winrate);

  fs.mkdirSync(path.dirname(REPORT), { recursive: true });
  fs.writeFileSync(REPORT, JSON.stringify({
    at: new Date().toISOString(), games_per_pair: GAMES, workers: WORKERS,
    elapsed_s: +((Date.now() - t0) / 1000).toFixed(1), table, pairs: pairStat,
  }, null, 1));

  console.log(`\n=== 胜率（每对 ${GAMES} 局 · ${WORKERS} 并发 · ${((Date.now() - t0) / 1000).toFixed(0)}s）`);
  for (const t of table) {
    console.log(`  ${t.name.padEnd(18)} ${(t.winrate * 100).toFixed(1).padStart(5)}%  (${t.win}-${t.lose})`);
  }
  console.log(`\n明细：${path.relative(ROOT, REPORT)}`);
}

main();