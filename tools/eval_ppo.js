#!/usr/bin/env node
// PPO 固定锚点 A/B：策略侧 vs 启发式（默认 easy），每对位双向换边。
//
// 前提：tools/ppo_server.py 已在 --eval 模式下监听（贪心）。
//   node tools/eval_ppo.js --port=5560 --games=200 --workers=4
//   node tools/eval_ppo.js --port=5560 --games=60 --focus='导入 · 沙漠死神'
//   FORMAT=normal node tools/eval_ppo.js --port=5560 --games=60 \
//     --pairs=0,1,...,135 --policy-deck=腕豪   # 只统计该卡组坐策略侧的对局
//   FORMAT=normal node tools/eval_ppo.js --port=5560 --games=400 --mirror=1 \
//     --report=reports/mirror.json            # 同卡组镜像：量决策质量，抵消卡组强度
//
// 口径与 tools/eval_policy.js 一致：每对位两个方向（策略坐 side0 / side1），
// 先手按局交替。--report 会落盘逐 job 结果（含座位/卡组/种子），汇总额外输出
// 「策略坐某卡组对全部对手」与「分座位」，不再只有一个双向合并的总胜率。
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
const PORT = args.port || '5560';
const GAMES = Math.max(1, parseInt(args.games || '50', 10));
const WORKERS = Math.max(1, parseInt(args.workers || '4', 10));
const SEED = parseInt(args.seed || '880000', 10);
// --pairs 接受 "0,1,2" 或 "p0,p1"（锚点脚本传裸下标）。
const ONLY = (args.pairs || '').split(',').filter(Boolean)
  .map((s) => (s.startsWith('p') ? s : `p${s}`));
const FOCUS = String(args.focus || '');
// --policy-deck=卡组名：只跑「策略侧坐该卡组」的方向，用于逐套牌统计。
// 配合默认 STD_PAIRINGS 全矩阵（--pairs=0..44）使用：每套牌得到
// 9 个对手 × 双向 = 18 个 job；不会把对手卡组的对局算进它的胜率。
const POLICY_DECK = String(args['policy-deck'] || '');
// --both-orders=1：每个对位再跑一次换边（b|a），配合 --policy-deck 让同一卡组
// 在两个座位各打 9 个对手。seed 偏移 +2500，避免与正向重复同一局。
const BOTH_ORDERS = String(args['both-orders'] || '') === '1';
// FORMAT=normal：标准禁卡表下只跑合法 17 套；wild 保持历史对位。
const FORMAT = String(args.format || process.env.FORMAT || 'wild');
// 新标准档 = easy（完整启发式）。锚点/评测必须和训练同一个老师。
const OPP = String(process.env.OPP || args.opp || 'easy');
// --report=<path>：落盘逐 job 结果与分卡组/分座位汇总（可选）。
const REPORT = String(args.report || '');
// --mirror=1：同卡组镜像（策略 vs 启发式都坐同一套牌）。用于把「卡组强度」
// 从「决策质量」里剥出来；搭配 --games 一次只跑几套即可。
const MIRROR = String(args.mirror || '') === '1';
// --first=alt|0|1：谁先手（0/1 固定座位，alt 按局交替）。默认口径不变；
// 固定先手用于把「先手/后手胜率」拆开，后手短板才不会被双向平均掩盖。
const FIRST = String(args.first || process.env.FIRST || 'alt');

const WILD_PAIRINGS = [
  ['虚空之女', '腕豪'],
  ['无极剑圣', '诡术妖姬'],
  ['虚空遁地兽', '刀锋舞者'],
  ['虚空之女', '诡术妖姬'],
  ['腕豪', '虚空遁地兽'],
  ['刀锋舞者', '无极剑圣'],
  // 2026-11-23：虚空掠夺者加入固定锚点。历史 6 对位对比用 --pairs=0,1,2,3,4,5。
  ['虚空掠夺者', '腕豪'],
  ['虚空掠夺者', '诡术妖姬'],
];
// 标准 17 套（可见卡组全集）；每个无序对位再双向换边。
// 全矩阵 = --pairs=0..135（136 无序对位 × 2 向 × GAMES）。
// 前 10 条前缀保持历史顺序，便于与旧锚点逐局对照。
const STD_DECKS = ["腕豪","虚空遁地兽","沙漠死神","标准 · 皎月女神","虚空掠夺者","荒漠屠夫","傲之追猎者","山隐之焰","含羞蓓蕾","虚空之女","沙漠皇帝","愁云使者","痛苦之拥","标准 · 无极剑圣","黑暗之女","无双剑姬","标准 · 诡术妖姬"];
const STD_PAIRINGS = [];
for (let i = 0; i < STD_DECKS.length; i++) for (let j = i + 1; j < STD_DECKS.length; j++) STD_PAIRINGS.push([STD_DECKS[i], STD_DECKS[j]]);

let pairings = FORMAT === 'normal' ? STD_PAIRINGS : WILD_PAIRINGS;
// --focus=卡组名：只跑「该卡组 vs 其余全部卡组」，用于单卡组训练后的固定锚点。
// 两个方向都保证策略侧坐 focus 卡组（与 eval_policy.js 同口径）。
if (FOCUS) {
  const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
  const names = (JSON.parse(require('fs').readFileSync(userPath, 'utf8')).ALL || []).map((d) => d.name);
  if (!names.includes(FOCUS)) {
    console.error(`找不到卡组「${FOCUS}」；现有：${names.join('、')}`);
    process.exit(2);
  }
  pairings = names.filter((n) => n !== FOCUS).map((n) => [FOCUS, n]);
}
// --mirror：双方同卡组。策略仍和启发式同口径（OPP），只换座位。
if (MIRROR) {
  if (FOCUS) {
    console.error('--mirror 与 --focus 不能同时使用');
    process.exit(2);
  }
  const decks = FORMAT === 'normal' ? STD_DECKS : [...new Set(WILD_PAIRINGS.flat())];
  pairings = decks.map((d) => [d, d]);
}

const jobs = [];
let ji = 0;
for (let p = 0; p < pairings.length; p++) {
  if (ONLY.length && !ONLY.includes('p' + p)) continue;
  const [pa, pb] = pairings[p];
  for (const dir of [0, 1]) {
    // focus 模式下 pair 是 [focus, 对手]：dir=1 时把对手换到 side0，
    // 保证策略侧始终是 focus 卡组（与 eval_policy.js 一致）。
    const a = FOCUS && dir === 1 ? pb : pa;
    const b = FOCUS && dir === 1 ? pa : pb;
    // policySide=dir，所以策略侧在 dir=0 时是 a、dir=1 时是 b。
    if (POLICY_DECK && (dir === 0 ? a : b) !== POLICY_DECK) continue;
    jobs.push({
      p, dir, a, b, jobIndex: ji++,
      policySide: dir,
      seed: SEED + p * 10000 + dir * 5000,
    });
  }
  if (BOTH_ORDERS && !FOCUS && !MIRROR) {
    // 反向座位：同一对位把两边换过来，strategies 仍只由 POLICY_DECK 过滤。
    for (const dir of [0, 1]) {
      if (POLICY_DECK && (dir === 0 ? pb : pa) !== POLICY_DECK) continue;
      jobs.push({
        p, dir, a: pb, b: pa, jobIndex: ji++, reverse: true,
        policySide: dir,
        seed: SEED + p * 10000 + dir * 5000 + 2500,
      });
    }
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
      '--headless', '--path', ROOT, '--script', 'res://tools/ppo_actor.gd', '--',
      `--a=${job.a}`, `--b=${job.b}`, `--games=${GAMES}`, `--seed=${job.seed}`,
      `--policy-side=${job.policySide}`, `--port=${PORT}`, `--format=${FORMAT}`, `--new-pending=${process.env.NEW_PENDING || '1'}`, `--opp=${OPP}`, `--first=${FIRST}`,
    ], { stdio: ['ignore', 'pipe', 'pipe'] });
    p.stdout.on('data', d => { buf += d.toString(); });
    p.stderr.on('data', d => { buf += d.toString(); });
    p.on('close', code => {
      running--;
      const m = buf.match(/wins=(\d+):(\d+) draws=(\d+)/);
      const rec = {
        ...job, code,
        s0_wins: m ? +m[1] : 0, s1_wins: m ? +m[2] : 0,
        draws: m ? +m[3] : 0,
        ok: !!m,
      };
      rec.policy_wins = job.policySide === 0 ? rec.s0_wins : rec.s1_wins;
      rec.heur_wins = job.policySide === 0 ? rec.s1_wins : rec.s0_wins;
      rec.policy_deck = job.policySide === 0 ? job.a : job.b;
      rec.opp_deck = job.policySide === 0 ? job.b : job.a;
      results.push(rec);
      if (!rec.ok) console.log(`[${job.jobIndex}] 失败 exit=${code}\n${buf.slice(-600)}`);
      next();
    });
  }
}

function wrOf(d) {
  const n = d.pw + d.hw;
  return n ? d.pw / n : 0;
}

// 95% 正态近似 CI（半宽，单位 pt）。
function ci95(p, n) {
  return n ? 1.96 * Math.sqrt(Math.max(0, p * (1 - p)) / n) * 100 : 0;
}

function bump(map, key, r) {
  const d = map[key] || (map[key] = { pw: 0, hw: 0, dr: 0 });
  d.pw += r.policy_wins;
  d.hw += r.heur_wins;
  d.dr += r.draws;
  return d;
}

function finish() {
  const wall = (Date.now() - t0) / 1000;
  let pw = 0, hw = 0, dr = 0;
  const byPair = {};
  const byDeck = {};
  const byOpp = {};
  const bySeat = { 0: { pw: 0, hw: 0, dr: 0 }, 1: { pw: 0, hw: 0, dr: 0 } };
  for (const r of results) {
    pw += r.policy_wins; hw += r.heur_wins; dr += r.draws;
    const k = `p${r.p}`;
    const d = bump(byPair, k, r);
    if (!d.a) { d.a = r.a; d.b = r.b; d.seats = { 0: { pw: 0, hw: 0, dr: 0 }, 1: { pw: 0, hw: 0, dr: 0 } }; }
    bump(d.seats, String(r.policySide), r);
    bump(byDeck, r.policy_deck, r);
    bump(byOpp, r.opp_deck, r);
    bump(bySeat, String(r.policySide), r);
  }
  const n = pw + hw;
  console.log(`EVAL_PPO${MIRROR ? ' mirror' : ''} port=${PORT} games=${pw + hw + dr} ` +
    `policy_wins=${pw} heur_wins=${hw} draws=${dr} ` +
    `policy_winrate=${(n ? pw / n : 0).toFixed(3)} ` +
    `seat0=${wrOf(bySeat[0]).toFixed(3)}(${bySeat[0].pw + bySeat[0].hw}) ` +
    `seat1=${wrOf(bySeat[1]).toFixed(3)}(${bySeat[1].pw + bySeat[1].hw}) ` +
    `wall=${wall.toFixed(1)}s`);
  // 逐套牌：策略坐该卡组时的胜率（对全部对手、双向合并）。
  const deckKeys = Object.keys(byDeck).sort((x, y) => wrOf(byDeck[x]) - wrOf(byDeck[y]));
  console.log('--- 策略侧分卡组（低 → 高，±95%CI）---');
  for (const k of deckKeys) {
    const d = byDeck[k];
    const w = wrOf(d);
    console.log(`  ${k}: ${(w * 100).toFixed(1)}% ±${ci95(w, d.pw + d.hw).toFixed(1)} ` +
      `(${d.pw}-${d.hw}, n=${d.pw + d.hw}, d=${d.dr})`);
  }
  // 对位：保留原来的合并行，并额外给两座位。
  for (const k of Object.keys(byPair).sort((x, y) => parseInt(x.slice(1)) - parseInt(y.slice(1)))) {
    const d = byPair[k];
    const w = wrOf(d), s0 = wrOf(d.seats[0]), s1 = wrOf(d.seats[1]);
    console.log(`  ${k} ${d.a} vs ${d.b}: policy=${d.pw} heur=${d.hw} draws=${d.dr} ` +
      `wr=${w.toFixed(3)} | 坐a=${s0.toFixed(3)}(${d.seats[0].pw + d.seats[0].hw}) ` +
      `坐b=${s1.toFixed(3)}(${d.seats[1].pw + d.seats[1].hw})`);
  }
  const bad = results.filter(r => !r.ok).length;
  if (bad) console.log(`  失败 job=${bad}`);

  if (REPORT) {
    const out = {
      at: new Date().toISOString(),
      port: PORT, format: FORMAT, opp: OPP, mirror: MIRROR,
      games_per_job: GAMES, workers: WORKERS, seed: SEED,
      wall_s: wall,
      overall: { pw, hw, dr, wr: n ? pw / n : 0, ci95: ci95(n ? pw / n : 0, n) },
      by_seat: bySeat,
      by_deck: byDeck,
      by_opp: byOpp,
      by_pair: byPair,
      results: results.slice().sort((x, y) => x.jobIndex - y.jobIndex),
    };
    fs.mkdirSync(path.dirname(REPORT), { recursive: true });
    fs.writeFileSync(REPORT, JSON.stringify(out, null, 1));
    console.log(`  report=${REPORT}`);
  }
}

next();