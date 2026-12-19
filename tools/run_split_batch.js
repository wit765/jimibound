#!/usr/bin/env node
/**
 * 批量分叉推演：对每一对卡组的每一侧跑 tools/split_batch.gd，
 * 产出 data/cf/*.jsonl（每个局面一行，候选动作带 43 维特征与重放胜负）。
 *
 * 用法：
 *   node tools/run_split_batch.js [--samples=15] [--top=3] [--workers=6] [--seed=90000]
 *
 * 成本：每行样本 = 1 次推进到决策点 + top 次完整重放。
 */
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');

const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const SAMPLES = parseInt(args.samples || '15', 10);
const TOP = parseInt(args.top || '3', 10);
const WORKERS = Math.max(1, parseInt(args.workers || '6', 10));
const SEED = parseInt(args.seed || '90000', 10);
const PREFIX = args.prefix || 'cf';
const ROLLOUTS = Math.max(1, parseInt(args.rollouts || '1', 10));
const ACTOR_STRENGTH = args.actor_strength || 'normal';
const POLICY_DIR = args.policy_dir || '';
const AT_MIN = parseInt(args.at_min || '3', 10);
const AT_MAX = parseInt(args.at_max || '14', 10);
// 只重跑指定 job（例如并发导致 GDScript::reload 的失败任务）：--only=14,15,16
const ONLY = String(args.only || '').split(',').map((s) => s.trim()).filter(Boolean).map(Number);
const GODOT = args.godot || 'godot';
const ROOT = path.join(__dirname, '..');
const OUT_DIR = path.join(ROOT, 'data', 'cf');
fs.mkdirSync(OUT_DIR, { recursive: true });

const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
const names = (JSON.parse(fs.readFileSync(userPath, 'utf8')).ALL || []).map((d) => d.name);

const allJobs = [];
for (let i = 0; i < names.length; i++) {
  for (let j = i + 1; j < names.length; j++) {
    for (const side of [0, 1]) {
      allJobs.push({ a: names[i], b: names[j], side, idx: allJobs.length });
    }
  }
}
const jobs = ONLY.length ? allJobs.filter((j) => ONLY.includes(j.idx)) : allJobs;
if (ONLY.length && jobs.length !== ONLY.length) {
  console.error(`--only 里有不存在的 job：${ONLY.filter((n) => !allJobs.some((j) => j.idx === n)).join(',')}`);
}

function runOne(j) {
  const argv = ['--headless', '--path', ROOT, '--script', 'res://tools/split_batch.gd', '--',
    `--a=${j.a}`, `--b=${j.b}`, `--side=${j.side}`, `--samples=${SAMPLES}`,
    `--top=${TOP}`, `--seed=${SEED + j.idx * 1000}`, `--rollouts=${ROLLOUTS}`,
    `--actor_strength=${ACTOR_STRENGTH}`,
    `--at_min=${AT_MIN}`, `--at_max=${AT_MAX}`, '--first=alt',
    `--out=res://data/cf/${PREFIX}_${j.idx}.jsonl`];
  return new Promise((res) => {
    const env = { ...process.env };
    if (POLICY_DIR) env.POLICY_DIR = POLICY_DIR;
    const p = spawn(GODOT, argv, { env, stdio: ['ignore', 'pipe', 'pipe'] });
    let log = '';
    p.stdout.on('data', (d) => { log += d; });
    p.stderr.on('data', (d) => { log += d; });
    p.on('close', (code) => {
      const m = /rows=(\d+) skipped=(\d+)/.exec(log);
      res({ ...j, code, rows: m ? +m[1] : 0, skipped: m ? +m[2] : 0, log });
    });
  });
}

(async () => {
  const t0 = Date.now();
  let cur = 0;
  const out = [];
  async function worker() { while (cur < jobs.length) out.push(await runOne(jobs[cur++])); }
  await Promise.all(Array.from({ length: WORKERS }, worker));
  let rows = 0, skipped = 0, failed = 0;
  for (const r of out) {
    if (r.rows === 0) { failed++; console.error('FAIL', r.a, r.b, r.side, r.log.slice(-200)); continue; }
    rows += r.rows; skipped += r.skipped;
    process.stdout.write(`\r完成 ${out.length}/${jobs.length} 局任务`);
  }
  console.log(`\nSPLIT_BATCH 全部完成：局面 ${rows} · 跳过 ${skipped} · 失败任务 ${failed} · ${((Date.now() - t0) / 1000).toFixed(0)}s`);
})();