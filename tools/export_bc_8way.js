#!/usr/bin/env node
// BC 数据并行导出（2026-11-20）。
// 8 个无头 Godot 各跑一段启发式对局，直接写 gzip JSONL 分片。
// 用法：N=8 GAMES=5000 SEED=500000 node tools/export_bc_8way.js
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const GODOT = 'godot';
const ROOT = '.';
const N = Number(process.env.N || 8);
const GAMES = Number(process.env.GAMES || 5000);
const SEED = Number(process.env.SEED || 500000);
const A = process.env.A || '虚空之女';
const B = process.env.B || '腕豪';
const OUTDIR = process.env.OUTDIR || `data/bc/run_${new Date().toISOString().slice(0, 10).replace(/-/g, '')}`;
// PENDING=1 同时导出响应窗/待决行（P0）。
const PENDING = process.env.PENDING || '0';
// FORMAT=normal 时按标准禁卡表跑（默认 wild）。
const FORMAT = process.env.FORMAT || 'wild';
const per = Math.ceil(GAMES / N);
const absOut = path.join(ROOT, OUTDIR);
fs.mkdirSync(absOut, { recursive: true });

const t0 = Date.now();
const results = [];
let running = 0;

for (let i = 0; i < N; i++) {
  const seed = SEED + i * 100000;
  const out = `res://${OUTDIR}/shard_${i}.jsonl.gz`;
  const logPath = path.join(absOut, `worker_${i}.log`);
  const log = fs.createWriteStream(logPath);
  const p = spawn(GODOT, [
    '--headless', '--path', ROOT, '--script', 'res://tools/export_bc.gd', '--',
    `--a=${A}`, `--b=${B}`, `--games=${per}`, `--seed=${seed}`,
    `--out=${out}`, '--gzip=1', '--stalemate=20', '--force-attack=8',
    `--pending=${PENDING}`, `--format=${FORMAT}`,
  ], { stdio: ['ignore', 'pipe', 'pipe'] });
  running++;
  let buf = '';
  p.stdout.on('data', d => { buf += d.toString(); log.write(d); });
  p.stderr.on('data', d => { buf += d.toString(); log.write(d); });
  p.on('close', code => {
    running--;
    const m = buf.match(/BC done games=(\d+) rows=(\d+) unmatched=(\d+)/);
    const rec = { i, seed, code, games: m ? +m[1] : 0, rows: m ? +m[2] : 0,
      unmatched: m ? +m[3] : 0, ok: !!m };
    results.push(rec);
    console.log(`[${i}] exit=${code} games=${rec.games} rows=${rec.rows} unmatched=${rec.unmatched}` +
      (rec.ok ? '' : '\n' + buf.slice(-1200)));
    log.end();
    if (running === 0) finish();
  });
}

function finish() {
  const wall = (Date.now() - t0) / 1000;
  const games = results.reduce((a, r) => a + r.games, 0);
  const rows = results.reduce((a, r) => a + r.rows, 0);
  const unmatched = results.reduce((a, r) => a + r.unmatched, 0);
  console.log(`BC_8WAY dir=${OUTDIR} n=${N} games=${games} rows=${rows} ` +
    `unmatched=${unmatched} wall_secs=${wall.toFixed(1)} games_per_sec=${(games / wall).toFixed(2)}`);
}