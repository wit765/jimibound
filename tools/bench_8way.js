#!/usr/bin/env node
// 8 路并发纯模拟吞吐测试（2026-11-20，临时入口）。
// 8 个 --headless Godot 同时跑 tools/bench_games.gd，每个 100 局、随机合法动作。
// 记录：墙钟总吞吐、单实例吞吐之和、8 进程工作集合计峰值。
const { spawn, execFile } = require('child_process');

const GODOT = 'godot';
const PROJECT = '.';
const N = Number(process.env.N || 8);
const GAMES = Number(process.env.GAMES || 100);
const BASE_SEED = Number(process.env.SEED || 930000);

let peakKB = 0;
let polling = false;
let timer = null;

function pollMemory() {
  if (polling) return;
  polling = true;
  execFile('C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe', [
    '-NoProfile', '-Command',
    "$p=Get-Process 'Godot_v4.7.2-stable_win64*' -ErrorAction SilentlyContinue; if($p){($p|Measure-Object WorkingSet64 -Sum).Sum}else{0}"
  ], { timeout: 5000 }, (err, stdout) => {
    polling = false;
    const kb = Math.round(Number(String(stdout).trim() || 0) / 1024);
    if (kb > peakKB) peakKB = kb;
  });
}

const results = [];
const children = [];
const t0 = Date.now();
timer = setInterval(pollMemory, 500);

for (let i = 0; i < N; i++) {
  const seed = BASE_SEED + i * 1000;
  const child = spawn(GODOT, [
    '--headless', '--path', PROJECT, '--script', 'res://tools/bench_games.gd',
    '--', `--games=${GAMES}`, `--seed=${seed}`
  ], { stdio: ['ignore', 'pipe', 'pipe'] });
  children.push(child);
  let out = '';
  child.stdout.on('data', d => { out += d.toString(); });
  child.stderr.on('data', d => { out += d.toString(); });
  child.on('exit', code => {
    const m = out.match(/BENCH_GAMES done=(\d+) aborted=(\d+) attempts=(\d+) decisions=(\d+) secs=([\d.]+) games_per_sec=([\d.]+) dec_per_sec=(\d+) mem_peak_mb=([\d.]+)/);
    const rec = {
      i, seed, code,
      done: m ? Number(m[1]) : 0,
      aborted: m ? Number(m[2]) : 0,
      decisions: m ? Number(m[4]) : 0,
      secs: m ? Number(m[5]) : 0,
      gps: m ? Number(m[6]) : 0,
      mem: m ? Number(m[8]) : 0,
      ok: !!m
    };
    results.push(rec);
    console.log(`[${i}] exit=${code} done=${rec.done} gps=${rec.gps.toFixed(2)} mem=${rec.mem.toFixed(1)}MB` +
      (rec.ok ? '' : '\n' + out.slice(-800)));
    if (results.length === N) finish();
  });
}

function finish() {
  clearInterval(timer);
  pollMemory();
  const wall = (Date.now() - t0) / 1000;
  const done = results.reduce((a, r) => a + r.done, 0);
  const dec = results.reduce((a, r) => a + r.decisions, 0);
  const sumGps = results.reduce((a, r) => a + r.gps, 0);
  const sumMem = results.reduce((a, r) => a + r.mem, 0);
  setTimeout(() => {
    console.log(`BENCH_8WAY n=${N} games_each=${GAMES} wall_secs=${wall.toFixed(2)} ` +
      `total_done=${done} aggregate_gps=${(done / wall).toFixed(2)} ` +
      `sum_instance_gps=${sumGps.toFixed(2)} dec_per_sec=${(dec / wall).toFixed(0)} ` +
      `sum_reported_peak_mb=${sumMem.toFixed(0)} os_working_set_peak_mb=${peakKB ? (peakKB / 1024).toFixed(0) : 'n/a'}`);
  }, 800);
}