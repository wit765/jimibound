#!/usr/bin/env node
/**
 * 并行跑工具自对弈卡牌统计，合并结果并列出「AI 打不赢的卡」。
 *
 * 用法：
 *   node tools/run_card_stats.js [--games=1500] [--workers=8] [--seed=300000] [--min_plays=30]
 *
 * 每局记录双方实际打出的卡与胜负；卡牌胜率 = 打出该牌的一方最终获胜的比例。
 */
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const GAMES = parseInt(args.games || '1500', 10);
const WORKERS = Math.max(1, parseInt(args.workers || '8', 10));
const SEED = parseInt(args.seed || '300000', 10);
const MIN_PLAYS = parseInt(args.min_plays || '30', 10);
const MINUTES = parseFloat(args.minutes || '0');
const SECONDS = MINUTES > 0 ? Math.round(MINUTES * 60) : 0;
const FOCUS = args.focus || '';
const SHARD = args.shard || (FOCUS ? 'card_stats_focus' : 'card_stats');
const GODOT = args.godot || 'godot';
const ROOT = path.join(__dirname, '..');

function runOne(i) {
  const argv = ['--headless', '--path', ROOT, '--script', 'res://tools/card_stats.gd', '--',
    `--games=${GAMES}`, `--seed=${SEED + i * 100000}`, `--seconds=${SECONDS}`,
    `--out=res://reports/${SHARD}_${i}.json`, `--focus=${FOCUS}`];
  return new Promise((res) => {
    const t0 = Date.now();
    const p = spawn(GODOT, argv, { stdio: ['ignore', 'pipe', 'pipe'] });
    let log = '';
    p.stdout.on('data', (d) => { log += d; });
    p.stderr.on('data', (d) => { log += d; });
    p.on('close', (code) => {
      console.log(`worker ${i}: code=${code} ${((Date.now() - t0) / 1000).toFixed(0)}s`);
      res({ i, code, log });
    });
  });
}

(async () => {
  const t0 = Date.now();
  const outs = await Promise.all(Array.from({ length: WORKERS }, (_, i) => runOne(i)));
  const stats = {};
  const legends = {};
  let totalGames = 0;
  for (const o of outs) {
    const f = path.join(ROOT, 'reports', `${SHARD}_${o.i}.json`);
    if (!fs.existsSync(f)) continue;
    const j = JSON.parse(fs.readFileSync(f, 'utf8'));
    totalGames += Number(j.games || 0);
    for (const [cid, s] of Object.entries(j.cards || {})) {
      const cur = stats[cid] || { drawn: 0, draw_wins: 0, plays: 0, play_wins: 0 };
      cur.drawn += Number(s.drawn || 0);
      cur.draw_wins += Number(s.draw_wins || 0);
      cur.plays += Number(s.plays || 0);
      cur.play_wins += Number(s.play_wins || 0);
      stats[cid] = cur;
    }
    for (const [lid, s] of Object.entries(j.legends || {})) {
      const cur = legends[lid] || { games: 0, wins: 0 };
      cur.games += Number(s.games || 0);
      cur.wins += Number(s.wins || 0);
      legends[lid] = cur;
    }
  }
  // 当前导入卡组的传奇名
  const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
  const legName = {};
  try {
    for (const d of JSON.parse(fs.readFileSync(userPath, 'utf8')).ALL || []) {
      legName[String(d.legend || '')] = String(d.name || d.legend || '');
    }
  } catch { /* 忽略 */ }
  let cards = {};
  try { cards = require(path.join(ROOT, 'data', 'cards.json')); } catch { cards = {}; }
  const arr = Array.isArray(cards) ? cards : (cards.cards || Object.values(cards));
  const nameOf = {};
  for (const c of arr) nameOf[String(c.id)] = String(c.name || c.id);

  const rows = Object.entries(stats).map(([cid, s]) => ({
    cid, name: nameOf[cid] || cid,
    drawn: s.drawn, wins: s.draw_wins,
    winrate: s.drawn ? s.draw_wins / s.drawn : 0,
    plays: s.plays, play_wins: s.play_wins,
    play_winrate: s.plays ? s.play_wins / s.plays : 0,
  })).filter((r) => r.drawn >= MIN_PLAYS).sort((a, b) => a.winrate - b.winrate);

  const report = {
    at: new Date().toISOString(), games: totalGames, workers: WORKERS,
    elapsed_s: +((Date.now() - t0) / 1000).toFixed(1), min_plays: MIN_PLAYS, focus: FOCUS, minutes: MINUTES,
    cards: Object.entries(stats).map(([cid, s]) => ({
      cid, name: nameOf[cid] || cid,
      drawn: s.drawn, wins: s.draw_wins,
      winrate: s.drawn ? +(s.draw_wins / s.drawn).toFixed(4) : 0,
      plays: s.plays, play_wins: s.play_wins,
      play_winrate: s.plays ? +(s.play_wins / s.plays).toFixed(4) : 0,
    })).filter((c) => c.drawn > 0).sort((a, b) => a.winrate - b.winrate),
    legends: Object.entries(legends).map(([lid, s]) => ({
      lid, name: legName[lid] || lid, games: s.games, wins: s.wins,
      winrate: s.games ? +(s.wins / s.games).toFixed(4) : 0,
    })).sort((a, b) => b.winrate - a.winrate),
  };
  fs.writeFileSync(path.join(ROOT, 'reports', SHARD + '.json'), JSON.stringify(report, null, 1));

  console.log(`\n=== 传奇胜率（${totalGames} 局，当前导入卡组）`);
  for (const r of report.legends) {
    console.log(`  ${(r.name).padEnd(18)} ${(100 * r.winrate).toFixed(1).padStart(5)}%  (${r.wins}-${r.games - r.wins})`);
  }
  console.log(`\n=== 自对弈卡牌上手胜率（${totalGames} 局 · 抽到该牌后胜率 · drawn≥${MIN_PLAYS}）`);
  console.log('--- 最差 25 张 ---');
  for (const r of rows.slice(0, 25)) {
    console.log(`  ${(100 * r.winrate).toFixed(1).padStart(5)}%  ${r.cid.padEnd(14)} ${r.name}  (${r.wins}/${r.drawn})  打出率 ${(100 * r.plays / Math.max(1, r.drawn)).toFixed(0)}%`);
  }
  console.log('--- 最好 10 张 ---');
  for (const r of rows.slice(-10).reverse()) {
    console.log(`  ${(100 * r.winrate).toFixed(1).padStart(5)}%  ${r.cid.padEnd(14)} ${r.name}  (${r.wins}/${r.drawn})  打出率 ${(100 * r.plays / Math.max(1, r.drawn)).toFixed(0)}%`);
  }
  console.log(`\n明细：reports/${SHARD}.json`);
})();