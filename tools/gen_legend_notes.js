#!/usr/bin/env node
/**
 * 由 reports/legend_stats.json 生成每个传奇的「对局经验」笔记：
 *   reports/legend_notes/<legend_id>.md
 *
 * 口径说明：动作构成、领先/落后都是相关性观察，不是因果；
 * 标「待验证」的条目交给 tools/split_batch.gd 的反事实推演确认。
 *
 * 用法：node tools/gen_legend_notes.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const statsPath = path.join(ROOT, 'reports', 'legend_stats.json');
if (!fs.existsSync(statsPath)) {
  console.error('没有 reports/legend_stats.json，先跑 node tools/analyze_ladder.js');
  process.exit(1);
}
const data = JSON.parse(fs.readFileSync(statsPath, 'utf8'));

const userPath = path.join(process.env.APPDATA, 'Godot', 'app_userdata', 'jimibound', 'decks.json');
const decks = JSON.parse(fs.readFileSync(userPath, 'utf8')).ALL || [];
const labelOf = {};
for (const d of decks) {
  const nm = String(d.name || '');
  const cn = nm.includes('·') ? nm.split('·').pop().trim() : nm;
  labelOf[String(d.legend || '')] = cn;
}
const name = (id) => labelOf[id] || id;

const outDir = path.join(ROOT, 'reports', 'legend_notes');
fs.mkdirSync(outDir, { recursive: true });

const cfPath = path.join(ROOT, 'reports', 'cf_stats.json');
const cf = fs.existsSync(cfPath) ? JSON.parse(fs.readFileSync(cfPath, 'utf8')) : null;
const cfOf = (id) => (cf ? cf.legends.find((x) => x.legend === id) : null);

function fmtPct(x) { return `${x}%`; }
function strongestMatchup(l) {
  const sorted = [...l.vs].sort((a, b) => b.winrate - a.winrate);
  return { best: sorted[0], worst: sorted[sorted.length - 1] };
}
function mixDelta(l, type) {
  const a = l.mixWin.find((m) => m.type === type)?.pct || 0;
  const b = l.mixLoss.find((m) => m.type === type)?.pct || 0;
  return { win: a, loss: b, delta: +(a - b).toFixed(1) };
}

const files = [];
for (const l of data.legends) {
  const { best, worst } = strongestMatchup(l);
  const move = mixDelta(l, 'move');
  const play = mixDelta(l, 'play');
  const spell = mixDelta(l, 'spell');
  const gear = mixDelta(l, 'gear');
  const end = mixDelta(l, 'end');
  const seatGap = Math.abs(l.seat[0].winrate - l.seat[1].winrate);

  const insights = [];
  if (best.winrate < 50) {
    insights.push(`**对全部对手都不占优**（最好也只有 ${best.winrate}%），问题在自身节奏/结构，而不是某个天敌。`);
  } else if (worst.winrate >= 50) {
    insights.push(`对全部对手都不落下风（最差 ${worst.winrate}%），优势来自牌组本身，正常发挥即可。`);
  } else if (worst.winrate < 40) {
    insights.push(`对 **${name(worst.vs)}** 只有 ${worst.winrate}%，是全表唯一明显下风的对位，需要针对性的开局/备牌方案。`);
  }
  if (seatGap >= 8) {
    insights.push(`座位表现不一致（侧0 ${l.seat[0].winrate}% / 侧1 ${l.seat[1].winrate}%），` +
      `说明这套牌对先后手/信息差敏感，先手调度要区别对待。`);
  } else {
    insights.push(`两座位胜率接近（${l.seat[0].winrate}% / ${l.seat[1].winrate}%），牌组本身不吃座位。`);
  }
  if (move.delta >= 3) {
    insights.push(`**胜局里「移动」占比明显更高**（${move.win}% vs 负局 ${move.loss}%），` +
      `主动换线 / 抢战场比留在原地堆牌更有效（相关性，待分叉推演确认）。`);
  } else if (move.delta <= -3) {
    insights.push(`胜局里「移动」反而更少（${move.win}% vs 负局 ${move.loss}%），` +
      `可能这套牌更该站桩守点，乱动会丢节奏（待验证）。`);
  }
  if (end.delta >= 3) {
    insights.push(`胜局「结束回合」更频繁（${end.win}% vs ${end.loss}%），节奏偏快、每回合把该做的做完就收。`);
  } else if (end.delta <= -3) {
    insights.push(`负局「结束回合」更多（${end.loss}% vs 胜局 ${end.win}%），` +
      `空过回合是被拖死的信号——手里有可执行动作时不要提前收手（待验证）。`);
  }
  if (play.delta <= -2) {
    insights.push(`**负局出牌占比更高**（负 ${play.loss}% vs 胜 ${play.win}%），` +
      `有「铺得多但没换成分」的倾向：铺场要服务于抢点/战斗，不是越多越好。`);
  }
  if (spell.delta <= -2) {
    insights.push(`负局法术占比更高（负 ${spell.loss}% vs 胜 ${spell.win}%）：法术可能是被动应对（被打才交），` +
      `要争取主动交在大节奏点上。`);
  }
  if (gear.delta <= -1.5) {
    insights.push(`负局装备占比更高（负 ${gear.loss}% vs 胜 ${gear.win}%）：装备投入没有换成场面/分差，` +
      `优先保证单位与抢分（待验证）。`);
  }
  if (l.ahead.winrate < 85 && l.ahead.n > 500) {
    insights.push(`**领先 ≥2 分时只有 ${l.ahead.winrate}% 拿下**（其余四套 89–94%），优势局收不住：` +
      `领先后的目标应是「稳住控制 + 拿 8 分」，不要继续换血。`);
  }
  if (l.behind.winrate < 10 && l.behind.n > 500) {
    insights.push(`落后 ≥2 分时翻盘率只有 ${l.behind.winrate}%：前期丢分基本等于输，开局两回合就要抢分。`);
  }
  if (insights.length <= 2) {
    insights.push(`统计层面没有明显的行为差异（胜/负局动作构成接近），说明差距更多在具体决策点，` +
      `直接看分叉推演的候选胜率。`);
  }

  const md = [];
  md.push(`# ${name(l.name)}（\`${l.name}\`）对局经验`);
  md.push('');
  md.push(`> 数据：data/selfplay/l_*.jsonl（${data.rows} 条决策行，800 局，座位对调 + 先手交替）`);
  md.push(`> 生成：\`node tools/analyze_ladder.js && node tools/gen_legend_notes.js\``);
  md.push('');
  md.push('## 战绩');
  md.push('');
  md.push('| 项 | 数值 |');
  md.push('|---|---|');
  md.push(`| 总战绩 | ${l.win}-${l.lose}（${l.winrate}%） |`);
  md.push(`| 平均终局比分 | ${l.avgScore.toFixed(1)} : ${l.avgOppScore.toFixed(1)} |`);
  md.push(`| 座位胜率 | 侧0 ${l.seat[0].winrate}% / 侧1 ${l.seat[1].winrate}% |`);
  md.push(`| 平均决策数/局 | ${l.decisionsPerGame} |`);
  md.push(`| 领先 ≥2 分胜率 | ${l.ahead.winrate}%（n=${l.ahead.n}） |`);
  md.push(`| 落后 ≥2 分胜率 | ${l.behind.winrate}%（n=${l.behind.n}） |`);
  md.push('');
  md.push('## 对位');
  md.push('');
  md.push('| 对手 | 战绩 | 胜率 |');
  md.push('|---|---|---|');
  for (const v of l.vs) md.push(`| ${name(v.vs)} | ${v.win}-${v.games - v.win} | ${v.winrate}% |`);
  md.push('');
  md.push(`最强对位：**${name(best.vs)}**（${best.winrate}%）；最弱对位：**${name(worst.vs)}**（${worst.winrate}%）。`);
  md.push('');
  md.push('## 动作构成（决策点口径，胜局 vs 负局）');
  md.push('');
  md.push('| 动作 | 胜局占比 | 负局占比 | 差 |');
  md.push('|---|---|---|---|');
  for (let i = 0; i < l.mixWin.length; i++) {
    const a = l.mixWin[i], b = l.mixLoss[i];
    md.push(`| ${a.cn} | ${a.pct}% | ${b.pct}% | ${(a.pct - b.pct).toFixed(1)} |`);
  }
  md.push('');
  md.push('> 注意：负局通常更长，绝对占比会整体漂移；只把「差 ≥3pp」当信号，且需反事实验证。');
  md.push('');
  md.push('## 经验 / 思路');
  md.push('');
  for (const s of insights) md.push(`- ${s}`);
  md.push('');
  const c = cfOf(l.name);
  if (c) {
    md.push('## 反事实发现（分叉推演）');
    md.push('');
    md.push(`样本 ${c.rows} 个局面：启发式在 **${c.regretRate}%** 的局面下不是最优（其中 ${c.strongRegretRate}% 是「选别的能赢、启发式输」）。`);
    if (c.regretByHeurType.length) {
      md.push('');
      md.push('| 启发式选错的动作 | 次数 | 该动作出现时的失误率 |');
      md.push('|---|---|---|');
      for (const x of c.regretByHeurType) md.push(`| ${x.cn} | ${x.n} | ${x.rate}% |`);
      md.push('');
      md.push(`更好的替代：${c.betterType.map((x) => `${x.cn} ${x.n} 次`).join('、')}。`);
      md.push('');
      md.push('> 单个局面是确定性重放，存在样本噪声；方向性结论以「同一动作类型反复出现」为准。');
    }
    md.push('');
  }
  md.push('## 待分叉推演验证');
  md.push('');
  md.push('- 动作构成差异是否真是「选错」，看上面的反事实表；样本够了再写进对应卡组的打法优先级；');
  md.push('- 重跑口径：`node tools/run_split_batch.js` → `node tools/analyze_cf.js` → 本脚本。');
  md.push('');
  const p = path.join(outDir, `${l.name}.md`);
  fs.writeFileSync(p, md.join('\n'));
  files.push(path.relative(ROOT, p));
}

fs.writeFileSync(path.join(outDir, '_index.md'), [
  '# 传奇对局经验（自动生成）',
  '',
  ...data.legends.map((l) => `- [${name(l.name)}](${l.name}.md) — ${l.winrate}%（${l.win}-${l.lose}）`),
  '',
  '> 数据口径：800 局随机对位，座位对调 + 先手交替；见 docs/AI.md §11。',
].join('\n'));
console.log(`生成 ${files.length} 份笔记 → reports/legend_notes/`);
for (const f of files) console.log('  ' + f);