#!/usr/bin/env node
/**
 * 长时间自适应训练编排器：
 *   · 12 路并发 selfplay；
 *   · 固定 30 分钟一轮（默认 24 分钟出牌 + 最多 6 分钟训练/汇总）；
 *   · 每轮用「本轮 + 上一轮」数据重训每个传奇的 PolicyScorer 权重；
 *   · 下一轮 worker 是新进程，启动时读取 <policy-dir>/<legend>.json，即完成「策略赋予」；
 *   · 每轮落盘胜率/样本/验证准确率与 policy 快照，最后生成 summary.md/json；
 *   · 按传奇晋级闸门：训练写候选目录；闸门用 eval_policy.js 对普通档评分，
 *     只有不劣于 live 现役（默认容差 10pt）的传奇才写入 --incumbent-dir。
 *
 * 用法：
 *   node tools/train_5h.js --hours=5 --policy-dir=data/policy_candidate \
 *     --incumbent-dir=data/policy --workers=12 --epoch-min=30 --selfplay-min=24
 *   # 冒烟测试（不跑闸门）：
 *   node tools/train_5h.js --epochs=2 --epoch-min=1 --selfplay-min=0.5 \
 *     --workers=2 --min_samples=10 --train_epochs=3 --max_samples=2000 \
 *     --policy-dir=data/policy_smoke --gate=0 --out=reports/train_smoke
 *
 * 重要：worker 通过环境变量 POLICY_DIR 读取权重；每个 epoch 都是新进程，
 * 所以训练完成后无需重启编排器，下一轮自动使用新模型。
 */
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawn } = require('child_process');
const readline = require('readline');

const ROOT = path.join(__dirname, '..');
const args = {};
for (const a of process.argv.slice(2)) {
  const m = /^--([^=]+)=(.*)$/.exec(a);
  if (m) args[m[1]] = m[2];
}
const HOURS = parseFloat(args.hours || '5');
const EPOCH_MIN = parseFloat(args['epoch-min'] || '30');
const EPOCHS = parseInt(args.epochs || String(Math.max(1, Math.round(HOURS * 60 / EPOCH_MIN))), 10);
const SELFPLAY_MIN = parseFloat(args['selfplay-min'] || String(Math.max(1, EPOCH_MIN - 6)));
const WORKERS = Math.max(1, parseInt(args.workers || '12', 10));
const SEED = parseInt(args.seed || '800000', 10);
const TRAIN_EPOCHS = parseInt(args.train_epochs || '20', 10);
const MIN_SAMPLES = parseInt(args.min_samples || '200', 10);
const MAX_SAMPLES = parseInt(args.max_samples || '40000', 10);
const POLICY_DIR = String(args['policy-dir'] || 'data/policy').replace(/\\/g, '/').replace(/\/$/, '');
const INCUMBENT_DIR = String(args['incumbent-dir'] || 'data/policy').replace(/\\/g, '/').replace(/\/$/, '');
const GATE = String(args.gate ?? '1') !== '0';
const GATE_GAMES = Math.max(1, parseInt(args['gate-games'] || '20', 10));
const GATE_SEED = parseInt(args['gate-seed'] || '160000', 10);
const GATE_WORKERS = Math.max(1, parseInt(args['gate-workers'] || String(WORKERS), 10));
const GATE_TOL = parseFloat(args['gate-tolerance'] || '0.10');
const OUT = path.join(ROOT, String(args.out || `reports/train_${EPOCHS}x${EPOCH_MIN}min_${stamp()}`));
const SP_DIR = path.join(ROOT, String(args['selfplay-dir'] || 'data/selfplay_5h').replace(/^res:\/\//, ''));
const GODOT = args.godot || 'godot';
const START_EPOCH = Math.max(1, parseInt(args['start-epoch'] || '1', 10));

if (GATE && POLICY_DIR === INCUMBENT_DIR) {
  console.error('gate 模式要求 --policy-dir 与 --incumbent-dir 不同：训练写候选目录，晋级再写 live。');
  console.error('示例：--policy-dir=data/policy_candidate --incumbent-dir=data/policy');
  console.error('只为冒烟测试请加 --gate=0。');
  process.exit(1);
}

function stamp() {
  return new Date().toISOString().replace(/[-:T]/g, '').slice(0, 12);
}
function pad(n, w = 2) { return String(n).padStart(w, '0'); }
function rel(p) { return path.relative(ROOT, p).replace(/\\/g, '/'); }
function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }
function log(msg) {
  const line = `[${new Date().toISOString()}] ${msg}`;
  console.log(line);
  try { fs.appendFileSync(path.join(OUT, 'progress.log'), line + '\n'); } catch { /* ignore */ }
}
function copyDir(src, dst) {
  fs.mkdirSync(dst, { recursive: true });
  for (const f of fs.readdirSync(src)) {
    const s = path.join(src, f);
    if (fs.statSync(s).isDirectory()) copyDir(s, path.join(dst, f));
    else fs.copyFileSync(s, path.join(dst, f));
  }
}

function readDecks() {
  const p = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
  const d = JSON.parse(fs.readFileSync(p, 'utf8'));
  const list = (d.ALL || []).map((x) => ({
    name: String(x.name || ''),
    legend: String(x.legend || ''),
    no_train: Boolean(x.no_train),
  })).filter((x) => x.name && x.legend && !x.no_train);
  if (list.length < 2) throw new Error('至少需要 2 套导入卡组');
  return list;
}

/** 全部有序对 + 镜像，保证每个传奇/对位都能覆盖到。 */
function buildPairings(decks) {
  const out = [];
  for (const a of decks) for (const b of decks) out.push({ a: a.name, b: b.name });
  return out;
}

function spawnWorker(job) {
  return new Promise((resolve) => {
    const logPath = job.logPath;
    const out = fs.createWriteStream(logPath, { flags: 'a' });
    const t0 = Date.now();
    const p = spawn(GODOT, ['--headless', '--path', ROOT, '--script', 'res://tools/selfplay.gd', '--',
      `--a=${job.a}`, `--b=${job.b}`, '--games=1000000', `--seconds=${job.seconds}`,
      `--seed=${job.seed}`, `--out=res://${rel(job.out)}`, '--strength=learned', '--first=alt',
    ], {
      cwd: ROOT,
      env: { ...process.env, POLICY_DIR: `res://${POLICY_DIR}/` },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    p.stdout.on('data', (d) => out.write(d));
    p.stderr.on('data', (d) => out.write(d));
    const hard = setTimeout(() => {
      try { p.kill(); } catch { /* ignore */ }
    }, (job.seconds + 180) * 1000);
    p.on('close', (code) => {
      clearTimeout(hard);
      out.end();
      resolve({ ...job, code, secs: Math.round((Date.now() - t0) / 1000) });
    });
  });
}

async function analyzeEpoch(dir) {
  const files = fs.existsSync(dir) ? fs.readdirSync(dir).filter((f) => f.endsWith('.jsonl')) : [];
  const games = new Map(); // "seed|side" -> {actor, win}
  const decisions = new Map();
  for (const f of files) {
    const rl = readline.createInterface({
      input: fs.createReadStream(path.join(dir, f), { encoding: 'utf8' }),
      crlfDelay: Infinity,
    });
    for await (const line of rl) {
      if (!line.trim()) continue;
      let o;
      try { o = JSON.parse(line); } catch { continue; }
      if (o.actor == null) continue;
      decisions.set(o.actor, (decisions.get(o.actor) || 0) + 1);
      if (o.seed == null || o.side == null || o.win == null) continue;
      const k = `${o.seed}|${o.side}`;
      if (!games.has(k)) games.set(k, { actor: o.actor, win: o.win ? 1 : 0, side: o.side });
    }
  }
  const legends = {};
  let sideGames = 0;
  for (const g of games.values()) {
    sideGames++;
    const a = g.actor;
    const L = legends[a] || (legends[a] = { games: 0, wins: 0, decisions: 0 });
    L.games++;
    L.wins += g.win;
    L.decisions += decisions.get(a) || 0;
  }
  return {
    files: files.length,
    side_games: sideGames,
    games: Math.round(sideGames / 2),
    decisions: [...decisions.values()].reduce((a, b) => a + b, 0),
    legends,
  };
}

function runNode(argsArr, logPath) {
  return new Promise((resolve) => {
    const out = fs.createWriteStream(logPath, { flags: 'a' });
    const p = spawn(process.execPath, argsArr, { cwd: ROOT, stdio: ['ignore', 'pipe', 'pipe'] });
    p.stdout.on('data', (d) => out.write(d));
    p.stderr.on('data', (d) => out.write(d));
    p.on('close', (code) => { out.end(); resolve(code); });
  });
}

// ---------- 按传奇晋级闸门 ----------
// 用 eval_policy.js 的镜像 A/B（学习型 vs 普通档）给候选打分；每个传奇单独比较，
// 只有不劣于现役超过 GATE_TOL 才写入 live 目录，否则把候选回退成现役。
// eval_policy 是镜像对局，每个传奇的分数只取决于自己的权重，因此可以安全缓存基线。
function policyFile(dir, lid) {
  return path.join(ROOT, dir, `${lid}.json`);
}

function readEvalScores(reportPath, decks) {
  const j = JSON.parse(fs.readFileSync(reportPath, 'utf8'));
  const out = {};
  for (const d of decks) {
    const rows = (j.rows || []).filter((r) => r.deck === d.name);
    const win = rows.reduce((s, r) => s + r.win, 0);
    const games = rows.reduce((s, r) => s + r.games, 0);
    out[d.legend] = { deck: d.name, win, games, rate: games ? win / games : null };
  }
  return out;
}

async function runGateEval(policyDir, reportPath, logPath, decks) {
  const code = await runNode([
    path.join(ROOT, 'tools', 'eval_policy.js'),
    `--policy=res://${policyDir}/`,
    `--games=${GATE_GAMES}`,
    `--workers=${GATE_WORKERS}`,
    `--seed=${GATE_SEED}`,
    `--report=${rel(reportPath)}`,
    '--prefix=gate_',
  ], logPath);
  if (code !== 0 || !fs.existsSync(reportPath)) return null;
  return readEvalScores(reportPath, decks);
}

function dirHasJsonl(dir) {
  return fs.existsSync(dir) && fs.readdirSync(dir).some((f) => f.endsWith('.jsonl'));
}

function restoreIncumbent(policyDir, decks) {
  for (const d of decks) {
    const inc = policyFile(INCUMBENT_DIR, d.legend);
    if (fs.existsSync(inc)) fs.copyFileSync(inc, policyFile(policyDir, d.legend));
  }
}

async function applyGate(eOut, decks, baseline) {
  const candScores = await runGateEval(POLICY_DIR, path.join(eOut, 'gate_candidate.json'),
    path.join(eOut, 'gate_candidate.log'), decks);
  if (!candScores) {
    restoreIncumbent(POLICY_DIR, decks);
    return { error: 'candidate_eval_failed' };
  }
  if (!baseline) {
    restoreIncumbent(POLICY_DIR, decks);
    return { error: 'baseline_missing', scores: candScores };
  }
  const decisions = {};
  for (const d of decks) {
    const lid = d.legend;
    const cand = candScores[lid];
    const base = baseline[lid];
    const candFile = policyFile(POLICY_DIR, lid);
    const incFile = policyFile(INCUMBENT_DIR, lid);
    if (!fs.existsSync(candFile) || !cand || cand.rate == null) {
      if (fs.existsSync(incFile)) fs.copyFileSync(incFile, candFile);
      decisions[lid] = { deck: d.name, action: 'keep', reason: 'candidate_missing' };
      continue;
    }
    if (!fs.existsSync(incFile) || !base || base.rate == null) {
      fs.copyFileSync(candFile, incFile);
      baseline[lid] = cand;
      decisions[lid] = { deck: d.name, action: 'promote', reason: 'no_incumbent', cand: +cand.rate.toFixed(4) };
      continue;
    }
    if (cand.rate >= base.rate - GATE_TOL) {
      fs.copyFileSync(candFile, incFile);
      baseline[lid] = cand;
      decisions[lid] = { deck: d.name, action: 'promote', cand: +cand.rate.toFixed(4), base: +base.rate.toFixed(4) };
    } else {
      fs.copyFileSync(incFile, candFile);
      decisions[lid] = { deck: d.name, action: 'keep', cand: +cand.rate.toFixed(4), base: +base.rate.toFixed(4) };
    }
  }
  copyDir(path.join(ROOT, INCUMBENT_DIR), path.join(eOut, 'promoted_policy'));
  return { tolerance: GATE_TOL, games_per_seat: GATE_GAMES, seed: GATE_SEED, scores: candScores, decisions };
}

// ---------- 策略可读化：72 维特征名 + 倾向分类 ----------
const FEATURE_NAMES = (() => {
  const n = new Array(72).fill('特征');
  Object.assign(n, {
    0: '偏置', 1: '己方比分', 2: '对手比分', 3: '比分差', 4: '回合', 5: '己方手牌',
    6: '对手手牌', 7: '可用符文', 8: '对手可用符文',
    9: 'A己方单位', 10: 'A己方战力', 11: 'A敌方单位',
    12: 'B己方单位', 13: 'B己方战力', 14: 'B敌方单位',
    15: '控制A', 16: '控制B', 17: '基地单位', 18: '距胜利分', 19: '目标场敌方战力',
    20: '打出单位', 21: '打出法术', 22: '移动', 23: '打出装备', 24: '盖待命', 25: '结束回合',
    26: '费用', 27: '战力', 28: '战场', 29: '战斗余量', 30: '与启发式一致',
    39: '目标战力', 40: '目标在战场', 41: '目标阵营', 42: '目标瞬息',
    43: '低费手牌', 44: '中费手牌', 45: '高费手牌', 46: '手牌法术数', 47: '手牌单位数',
    48: '手牌最高战力', 49: '手牌总费用', 50: '可支付手牌数',
    51: '己方休眠单位', 52: '敌方休眠单位', 53: '己方单位数',
    54: '己方基地战力', 55: '敌方基地战力',
    56: 'A己方最高战力', 57: 'A敌方最高战力', 58: 'B己方最高战力', 59: 'B敌方最高战力',
    60: '场上符文数', 61: '休眠符文数', 62: '己方控制战场', 63: '敌方控制战场',
    64: '本回合出牌数', 65: '本回合单位数', 66: '本回合法术数',
    67: '费用≤可用符文', 68: '剩余符文', 69: '可翻控', 70: '战场有争夺',
    71: '空',
  });
  for (let i = 31; i <= 38; i++) n[i] = `卡牌身份哈希${i - 30}`;
  return n;
})();
const SEMANTIC = [...Array(72).keys()].filter((i) => i !== 0 && !(i >= 31 && i <= 38) && i !== 71);
const CATEGORIES = {
  '进攻/翻控': [1, 3, 19, 29, 69],
  '铺场/单位': [20, 27, 47, 53, 65],
  '法术/反应': [21, 46, 66],
  '资源/节奏': [7, 26, 50, 67, 68, 64],
  '控场/防守': [15, 16, 54, 55, 62, 63],
  '手牌/后期': [5, 18, 45, 49],
};

function modelReadable(lid, legendName) {
  const f = path.join(ROOT, POLICY_DIR, `${lid}.json`);
  if (!fs.existsSync(f)) return { lid, legend: legendName, missing: true };
  const j = JSON.parse(fs.readFileSync(f, 'utf8'));
  const w = j.w || [];
  const picks = SEMANTIC.map((i) => ({ i, name: FEATURE_NAMES[i], w: +Number(w[i] || 0).toFixed(4) }));
  const topPos = [...picks].sort((a, b) => b.w - a.w).slice(0, 5);
  const topNeg = [...picks].sort((a, b) => a.w - b.w).slice(0, 5);
  let bestCat = '', bestScore = -1e9, catScores = {};
  for (const [name, ids] of Object.entries(CATEGORIES)) {
    const s = ids.reduce((n, i) => n + Number(w[i] || 0), 0) / Math.max(1, ids.length);
    catScores[name] = +s.toFixed(4);
    if (s > bestScore) { bestScore = s; bestCat = name; }
  }
  return {
    lid, legend: legendName, trained: j.trained || {},
    topPositive: topPos, topNegative: topNeg,
    tendency: bestCat, categoryScores: catScores,
  };
}

async function main() {
  fs.mkdirSync(OUT, { recursive: true });
  fs.mkdirSync(SP_DIR, { recursive: true });
  const decks = readDecks();
  const pairings = buildPairings(decks);
  const config = {
    hours: HOURS, epochs: EPOCHS, epoch_min: EPOCH_MIN, selfplay_min: SELFPLAY_MIN,
    workers: WORKERS, seed: SEED, policy_dir: POLICY_DIR,
    incumbent_dir: INCUMBENT_DIR, gate: GATE,
    gate_games: GATE_GAMES, gate_seed: GATE_SEED,
    gate_workers: GATE_WORKERS, gate_tolerance: GATE_TOL,
    selfplay_dir: rel(SP_DIR), reuse_selfplay: String(args['reuse-selfplay'] || '0') === '1',
    train_epochs: TRAIN_EPOCHS, min_samples: MIN_SAMPLES, max_samples: MAX_SAMPLES,
    decks: decks.map((d) => d.name), pairings: pairings.length,
    godot: GODOT, started_at: new Date().toISOString(),
  };
  fs.writeFileSync(path.join(OUT, 'config.json'), JSON.stringify(config, null, 1));
  const policyAbs = path.join(ROOT, POLICY_DIR);
  if (fs.existsSync(policyAbs)) copyDir(policyAbs, path.join(OUT, 'policy_before'));
  const incumbentAbs = path.join(ROOT, INCUMBENT_DIR);
  if (GATE && fs.existsSync(incumbentAbs)) copyDir(incumbentAbs, path.join(OUT, 'incumbent_before'));
  log(`启动：${EPOCHS} 轮 × ${EPOCH_MIN} 分钟，${WORKERS} 并发；selfplay ${SELFPLAY_MIN} 分钟/轮`);
  log(`卡组：${decks.map((d) => d.name).join(' / ')}`);
  log(`策略目录：${POLICY_DIR}；输出：${rel(OUT)}`);

  let gateBaseline = null;
  if (GATE) {
    fs.mkdirSync(incumbentAbs, { recursive: true });
    log(`闸门：候选 ${POLICY_DIR} → live ${INCUMBENT_DIR}；${GATE_GAMES} 局/侧/卡组 · seed ${GATE_SEED} · 容差 ${GATE_TOL}`);
    gateBaseline = await runGateEval(INCUMBENT_DIR, path.join(OUT, 'gate_baseline.json'),
      path.join(OUT, 'gate_baseline.log'), decks);
    if (gateBaseline) {
      log(`闸门基线：${decks.map((d) => {
        const r = gateBaseline[d.legend];
        return `${d.name} ${r && r.rate != null ? (100 * r.rate).toFixed(1) + '%' : '-'}`;
      }).join(' · ')}`);
    } else {
      log('闸门基线评估失败：后续候选不写 live');
    }
  }

  const epochResults = [];
  for (let e = START_EPOCH; e <= EPOCHS; e++) {
    const eTag = `e${pad(e)}`;
    const eDir = path.join(SP_DIR, eTag);
    const eOut = path.join(OUT, eTag);
    fs.mkdirSync(eDir, { recursive: true });
    fs.mkdirSync(eOut, { recursive: true });
    const metricsPath = path.join(eOut, 'metrics.json');
    if (fs.existsSync(metricsPath)) {
      log(`epoch ${e} 已有 metrics，跳过（resume）`);
      epochResults.push(JSON.parse(fs.readFileSync(metricsPath, 'utf8')));
      continue;
    }
    if (String(args['reuse-selfplay'] || '0') !== '1' && dirHasJsonl(eDir)) {
      log(`epoch ${e} 的 selfplay 目录已有数据：${rel(eDir)}；为避免覆盖，退出。请指定新的 --selfplay-dir（或加 --reuse-selfplay=1）。`);
      process.exit(1);
    }
    const t0 = Date.now();
    log(`epoch ${e}/${EPOCHS} 开始：${WORKERS} 路 selfplay`);
    const jobs = [];
    for (let w = 0; w < WORKERS; w++) {
      const pair = pairings[(e * WORKERS + w) % pairings.length];
      const seed = SEED + e * 100000000 + w * 1000000;
      jobs.push({
        a: pair.a, b: pair.b, seed, seconds: Math.round(SELFPLAY_MIN * 60),
        out: path.join(eDir, `w${pad(w)}.jsonl`),
        logPath: path.join(eOut, `w${pad(w)}.log`),
      });
    }
    // 12 路全并发；只错开启动（每个 1s），避免同时读同一批资源。
    const promises = [];
    for (const job of jobs) {
      promises.push(spawnWorker(job));
      await sleep(1000);
    }
    const results = await Promise.all(promises);
    const bad = results.filter((r) => r.code !== 0);
    log(`epoch ${e} selfplay 结束：${results.length} workers，失败 ${bad.length}，用时 ${Math.round((Date.now() - t0) / 1000)}s`);
    for (const r of bad) log(`  worker 失败 ${rel(r.out)} code=${r.code}`);

    const stats = await analyzeEpoch(eDir);
    log(`epoch ${e} 数据：${stats.games} 局 / ${stats.decisions} 决策；开始训练`);

    const trainIn = [eDir, e > 1 ? path.join(SP_DIR, `e${pad(e - 1)}`) : ''].filter(Boolean).join(',');
    const tTrain0 = Date.now();
    const trCode = await runNode([
      path.join(ROOT, 'tools', 'train_policy.js'),
      `--in=${trainIn}`, `--out=${POLICY_DIR}`, `--epochs=${TRAIN_EPOCHS}`,
      `--min_samples=${MIN_SAMPLES}`, `--max_samples=${MAX_SAMPLES}`,
    ], path.join(eOut, 'train.log'));
    const trainSecs = Math.round((Date.now() - tTrain0) / 1000);
    log(`epoch ${e} 训练结束 code=${trCode} 用时 ${trainSecs}s`);

    let policySummary = null;
    const psPath = path.join(ROOT, POLICY_DIR, '_summary.json');
    if (fs.existsSync(psPath)) policySummary = JSON.parse(fs.readFileSync(psPath, 'utf8'));
    copyDir(path.join(ROOT, POLICY_DIR), path.join(eOut, 'policy'));

    const gate = GATE ? await applyGate(eOut, decks, gateBaseline) : null;
    if (gate && gate.decisions) {
      log(`epoch ${e} 闸门：${decks.map((d) => {
        const x = gate.decisions[d.legend];
        if (!x) return `${d.name} ?`;
        const c = x.cand != null ? (100 * x.cand).toFixed(0) + '%' : '-';
        const b = x.base != null ? (100 * x.base).toFixed(0) + '%' : '-';
        return `${d.name} ${x.action} ${c}/${b}`;
      }).join(' · ')}`);
    } else if (gate) {
      log(`epoch ${e} 闸门：${gate.error}`);
    }

    const metrics = {
      epoch: e, started_at: new Date(t0).toISOString(),
      selfplay_secs: Math.round((Date.now() - t0) / 1000) - trainSecs,
      train_secs: trainSecs, train_code: trCode,
      stats, policy_summary: policySummary, gate,
      workers: results.map((r) => ({ a: r.a, b: r.b, code: r.code, secs: r.secs })),
    };
    fs.writeFileSync(metricsPath, JSON.stringify(metrics, null, 1));
    epochResults.push(metrics);
    log(`epoch ${e} 完成：${stats.games} 局，训练 ${trainSecs}s，policy 快照 ${rel(path.join(eOut, 'policy'))}`);

    const elapsed = Date.now() - t0;
    const wait = EPOCH_MIN * 60 * 1000 - elapsed;
    if (wait > 0) {
      log(`等待 ${Math.round(wait / 1000)}s 对齐 ${EPOCH_MIN} 分钟节拍`);
      await sleep(wait);
    } else {
      log(`本轮超出节拍 ${Math.round(-wait / 1000)}s`);
    }
  }

  // ---------- 总结 ----------
  const legends = decks.map((d) => modelReadable(d.legend, d.name));
  const summary = {
    config, finished_at: new Date().toISOString(),
    epochs: epochResults.map((m) => ({
      epoch: m.epoch, games: m.stats.games, decisions: m.stats.decisions,
      train_secs: m.train_secs, legends: m.stats.legends,
      trained: (m.policy_summary && m.policy_summary.summary) || [],
      skipped: (m.policy_summary && m.policy_summary.skipped) || [],
    })),
    final_policy: legends,
    total_games: epochResults.reduce((n, m) => n + (m.stats.games || 0), 0),
    total_decisions: epochResults.reduce((n, m) => n + (m.stats.decisions || 0), 0),
  };
  fs.writeFileSync(path.join(OUT, 'summary.json'), JSON.stringify(summary, null, 1));
  copyDir(path.join(ROOT, POLICY_DIR), path.join(OUT, 'final_policy'));

  const nameOf = Object.fromEntries(decks.map((d) => [d.legend, d.name]));
  const lines = [];
  lines.push(`# 5 小时自适应训练总结`);
  lines.push('');
  lines.push(`- 运行：${config.started_at} → ${summary.finished_at}`);
  lines.push(`- 配置：${WORKERS} 并发 · ${EPOCHS} 轮 × ${EPOCH_MIN} 分钟 · selfplay ${SELFPLAY_MIN} 分钟/轮 · seed ${SEED}`);
  lines.push(`- 总量：${summary.total_games} 局 · ${summary.total_decisions} 决策`);
  lines.push(`- 策略目录：\`${POLICY_DIR}\` · 最终快照：\`${rel(path.join(OUT, 'final_policy'))}\``);
  lines.push('');
  lines.push('## 每轮传奇胜率');
  lines.push('');
  const lids = decks.map((d) => d.legend);
  lines.push(`| 轮 | 局数 | 训练s | ${lids.map((l) => nameOf[l]).join(' | ')} |`);
  lines.push(`|---|---:|---:|${lids.map(() => '---:').join('|')}|`);
  for (const ep of summary.epochs) {
    const cells = lids.map((l) => {
      const x = ep.legends[l];
      return x ? `${(100 * x.wins / Math.max(1, x.games)).toFixed(1)}% (${x.games})` : '-';
    });
    lines.push(`| ${ep.epoch} | ${ep.games} | ${ep.train_secs} | ${cells.join(' | ')} |`);
  }
  lines.push('');
  lines.push('## 最终训练型 / 策略倾向');
  lines.push('');
  lines.push('| 传奇 | 验证准确率 | 样本 | 倾向（权重均值） | 最正向特征 | 最负向特征 |');
  lines.push('|---|---:|---:|---|---|---|');
  for (const m of legends) {
    const tr = m.trained || {};
    const pos = (m.topPositive || []).slice(0, 3).map((x) => `${x.name} ${x.w}`).join(' / ');
    const neg = (m.topNegative || []).slice(0, 3).map((x) => `${x.name} ${x.w}`).join(' / ');
    lines.push(`| ${m.legend} | ${tr.test_acc != null ? (100 * tr.test_acc).toFixed(1) + '%' : '-'} | ${tr.samples || '-'} | ${m.tendency || '-'} | ${pos} | ${neg} |`);
  }
  lines.push('');
  lines.push('> “倾向”是按各特征权重均值做的启发式归类（进攻/翻控、铺场/单位、法术/反应、资源/节奏、控场/防守、手牌/后期），仅用于解读，不是硬性风格标签。');
  lines.push('');
  fs.writeFileSync(path.join(OUT, 'summary.md'), lines.join('\n'));

  log(`全部完成：${rel(OUT)}/summary.md`);
  console.log('\n' + lines.join('\n'));
  process.exit(0);
}

main().catch((e) => {
  console.error(e && e.stack || e);
  try { log(`FATAL: ${e && e.message || e}`); } catch { /* ignore */ }
  process.exit(1);
});