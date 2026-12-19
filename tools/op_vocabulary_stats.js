#!/usr/bin/env node
/*
 * 只读统计：当前卡牌效果 op 词表规模、单次使用、rad_* 旧词表与卡名 op。
 *
 * 口径：op 的权威来源是 scripts/*.gd 里的 `"op": "<name>"` 字面量
 * （data/、tests/ 里的 op 是 scripts 的子集）。统计「出现次数」时不跨文件去重，
 * 同一 op 在多个文件出现即多次。
 *
 * 用法：
 *   node tools/op_vocabulary_stats.js            # Markdown 报告到 stdout
 *   node tools/op_vocabulary_stats.js --json     # 机器可读 JSON
 *   node tools/op_vocabulary_stats.js > reports/op_vocabulary_YYYYMMDD.md
 *
 * 不修改任何文件，也不替代 tools/audit_effect_ops.js（后者查 handler 覆盖）。
 */
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const SCRIPTS = path.join(ROOT, "scripts");
const OP_RE = /"op"\s*:\s*"([a-z0-9_]+)"/g;

// docs/effect_op_conventions.md §3.5 冻结的命名型卡名 op。
const FROZEN_CARD_OPS = {
  riven_exhaust_ready: "锐雯",
  azir_swap: "阿兹尔",
  udyr_mode: "乌迪尔",
  sand_soldier_pay_ready: "沙兵现身",
  sand_soldiers_per_gear: "沙兵现身",
  charlatan_coins: "大老千",
  self_double_might: "自身战力翻倍",
  gatekeeper_move: "看门人",
  swap_with_shadow_clone: "影分身",
  bomb_recycle_arm: "海克斯爆破雷区",
  hand_teemo: "迅捷斥候",
  wheel: "反转时间线",
  discharge: "放电",
  guillotine: "诺克萨斯断头台",
  harpoon: "海兽钓钩",
  sanctify: "圣裁之刻",
  promising_future: "光明未来",
  dock_replay: "码头囚笼",
  hire_on: "恶意收购",
  barrage: "弹幕时间",
  skirmish_move_attach: "冷酷追击",
  arcane_shift: "奥术跃迁",
};

// 绑定单张卡（或单个传奇）、但不是「命名型」的 op；同样属于最后手段层，不要照抄。
const SINGLE_CARD_OPS = {
  baron_pit: "男爵巢穴",
  spray_fruit: "喷射球果",
  grass: "翠神（草丛）",
  save_death_ward: "来路不明的武器",
  spawn_shadow_clone: "影分身",
  spawn_mirror: "诡术妖姬（映像）",
  echo_strike: "回音击",
  echo_repeat: "完美谢幕",
};

// 与 EffectOps.gd 的 COMMON_OPS 保持一致；用于标注「通用原语」。
const COMMON_OPS = new Set([
  "draw", "predict", "gain_xp", "ready_all_units", "damage_all_units_bf",
  "opponent_top_play", "anvil_banish", "spawn_token", "spawn_coin",
  "destroy_gear", "channel_rune", "burn", "ready_runes",
]);

function collect() {
  const files = fs
    .readdirSync(SCRIPTS)
    .filter((f) => f.endsWith(".gd"))
    .sort();
  const counts = new Map();
  const perFile = new Map();
  for (const file of files) {
    const text = fs.readFileSync(path.join(SCRIPTS, file), "utf8");
    let n = 0;
    for (const m of text.matchAll(OP_RE)) {
      n += 1;
      counts.set(m[1], (counts.get(m[1]) || 0) + 1);
    }
    perFile.set(file, n);
  }
  const ops = [...counts.keys()].sort();
  return { files, counts, perFile, ops };
}

function buildStats() {
  const { counts, perFile, ops } = collect();
  const rad = ops.filter((o) => o.startsWith("rad_"));
  const single = ops.filter((o) => counts.get(o) === 1);
  const frozenPresent = Object.keys(FROZEN_CARD_OPS).filter((o) => counts.has(o));
  const singleCardPresent = Object.keys(SINGLE_CARD_OPS).filter((o) => counts.has(o));
  const missing = [...Object.keys(FROZEN_CARD_OPS), ...Object.keys(SINGLE_CARD_OPS)]
    .filter((o) => !counts.has(o));
  const top = [...counts.entries()]
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .slice(0, 20);
  return {
    totalOps: ops.length,
    totalOccurrences: [...counts.values()].reduce((a, b) => a + b, 0),
    singleUseOps: single.length,
    radOps: rad.length,
    radSingleUse: rad.filter((o) => counts.get(o) === 1).length,
    commonOps: [...COMMON_OPS].filter((o) => counts.has(o)).length,
    ops,
    counts: Object.fromEntries([...counts.entries()].sort()),
    single,
    rad: rad.sort(),
    frozenCardOps: FROZEN_CARD_OPS,
    frozenPresent,
    singleCardOps: SINGLE_CARD_OPS,
    singleCardPresent,
    missing,
    top,
    perFile: Object.fromEntries(
      [...perFile.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    ),
  };
}

function renderMarkdown(s) {
  const lines = [];
  lines.push("## 自动统计（脚本原样输出）");
  lines.push("");
  lines.push("> 生成命令：`node tools/op_vocabulary_stats.js`。");
  lines.push("> 口径：`scripts/*.gd` 中的 `\"op\": \"<name>\"` 字面量；同一 op 出现多次计多次。");
  lines.push("");
  lines.push("### 总量");
  lines.push("");
  lines.push("| 指标 | 数值 |");
  lines.push("| --- | --- |");
  lines.push(`| 不同 op 数 | ${s.totalOps} |`);
  lines.push(`| op 出现总次数 | ${s.totalOccurrences} |`);
  lines.push(`| 只出现 1 次的 op | ${s.singleUseOps} |`);
  lines.push(`| \`rad_*\` op 数 | ${s.radOps}（其中单次 ${s.radSingleUse}） |`);
  lines.push(`| 已登记通用原语（COMMON_OPS） | ${s.commonOps} |`);
  lines.push("");
  lines.push("### 按文件分布");
  lines.push("");
  lines.push("| 文件 | op 出现次数 |");
  lines.push("| --- | --- |");
  for (const [f, n] of Object.entries(s.perFile)) lines.push(`| \`${f}\` | ${n} |`);
  lines.push("");
  lines.push("### 高频 op（前 20）");
  lines.push("");
  lines.push("| op | 次数 | 层 |");
  lines.push("| --- | --- | --- |");
  for (const [op, n] of s.top) {
    lines.push(`| \`${op}\` | ${n} | ${COMMON_OPS.has(op) ? "通用原语" : "数据/专用"} |`);
  }
  lines.push("");
  lines.push("### 卡名 / 单卡专用 op（冻结，不再新增）");
  lines.push("");
  lines.push(`命名型卡名 op：${s.frozenPresent.length} / ${Object.keys(s.frozenCardOps).length} 当前仍在使用。`);
  lines.push("");
  lines.push("| op | 关联卡/来源 |");
  lines.push("| --- | --- |");
  for (const [op, who] of Object.entries(s.frozenCardOps)) {
    lines.push(`| \`${op}\` | ${who}${s.counts[op] ? "" : "（当前未出现）"} |`);
  }
  lines.push("");
  lines.push("其它单卡专用 op（绑定单张卡、非命名型）：");
  lines.push("");
  lines.push("| op | 关联卡/来源 | 次数 |");
  lines.push("| --- | --- | --- |");
  for (const [op, who] of Object.entries(s.singleCardOps)) {
    lines.push(`| \`${op}\` | ${who} | ${s.counts[op] || 0} |`);
  }
  if (s.missing.length) {
    lines.push("");
    lines.push(`> 未在当前 scripts 中出现：${s.missing.map((o) => `\`${o}\``).join(", ")}`);
  }
  lines.push("");
  lines.push(`## \`rad_*\` 旧词表（${s.radOps} 个）`);
  lines.push("");
  lines.push(s.rad.map((o) => `\`${o}\``).join("、"));
  lines.push("");
  lines.push("> `rad_*` 是批量导入的旧词表，行为与通用 op 不完全一致；新数据不要写 `rad_` 前缀。");
  lines.push("> 只有 `docs/effect_op_conventions.md` §3.4 的 5 个别名可映射到通用原语。");
  lines.push("");
  lines.push(`## 单次使用 op（${s.singleUseOps} 个）`);
  lines.push("");
  lines.push(s.single.map((o) => `\`${o}\``).join("、"));
  lines.push("");
  return lines.join("\n");
}

const stats = buildStats();
if (process.argv.includes("--json")) {
  console.log(JSON.stringify(stats, null, 2));
} else {
  process.stdout.write(renderMarkdown(stats));
}