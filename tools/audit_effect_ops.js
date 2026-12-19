#!/usr/bin/env node
/*
 * 只读静态审计：检查「数据里声明了效果 / op」与「引擎里是否有对应处理」。
 *
 * 用法：node tools/audit_effect_ops.js > reports/effect_audit.txt
 *
 * 输出六类：
 *   1. OPS-NO-HANDLER   数据里的 op 没有任何 match / 比较分支处理（会静默「未识别 op」）。
 *   2. KEY-NO-READ     效果表里的字段只出现一次（定义处），引擎/测试/工具都从未读取（可能没生效）。
 *   3. IMPL-STALE      数据 impl 写「未实现」但效果表已有数据（只是描述过时）。
 *   4. TEXT-NO-EFFECT  有卡面文本但没有任何效果数据（真正没接）。
 *   5. HANDLER-UNUSED  有处理分支、当前数据/动态构造都不使用（旧兼容/测试项）。
 *   6. KEY-ALLOWLIST   运行时状态 / AI 临时键 / BC 配置 / 诊断输出等，非效果字段。
 *
 * 扫描范围：
 *   - 引擎定义 / handler / 效果表：scripts/*.gd
 *   - 引用补充（避免假阳性）：data/、tests/、tools/ 下的文本/源码/JSON
 *   - 动态拼接 "prefix_" + var 同时从引擎与引用侧识别
 *
 * 退出码：OPS-NO-HANDLER 或 TEXT-NO-EFFECT 非空时返回 1，否则 0。
 */
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const SELF = path.resolve(__filename);

// ---- 文件收集 ----
const TEXT_EXTS = new Set([
  ".gd", ".js", ".json", ".py", ".md", ".csv", ".txt", ".sh", ".bat",
  ".ps1", ".ts", ".translation", ".html", ".jsonl", ".cfg",
]);
// 备份 / 回收站 / 缓存不是权威数据，不参与「已引用」判定。
const SKIP_DIR_RE = /^(_backup|_trash|__pycache__|node_modules|\.git)/;

function walkFiles(dir, out) {
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const e of entries) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) {
      if (!SKIP_DIR_RE.test(e.name)) walkFiles(p, out);
    } else if (TEXT_EXTS.has(path.extname(e.name).toLowerCase())) {
      out.push(p);
    }
  }
}

const readText = (f) => {
  try {
    return fs.readFileSync(f, "utf8");
  } catch {
    return "";
  }
};

const scriptFiles = fs
  .readdirSync(path.join(ROOT, "scripts"))
  .filter((f) => f.endsWith(".gd"))
  .map((f) => path.join(ROOT, "scripts", f));
const scriptTexts = scriptFiles.map((file) => ({ file, text: readText(file) }));

const refFiles = [];
for (const d of ["data", "tests", "tools"]) walkFiles(path.join(ROOT, d), refFiles);
const refTexts = refFiles
  .filter((f) => path.resolve(f) !== SELF)
  .map((file) => ({ file, text: readText(file) }));

const source = scriptTexts.map((x) => x.text).join("\n");
const refSource = refTexts.map((x) => x.text).join("\n");

function countKeys(text, re) {
  const m = new Map();
  for (const x of text.matchAll(re)) m.set(x[1], (m.get(x[1]) || 0) + 1);
  return m;
}

function collectOps(texts) {
  const m = new Map();
  for (const { file, text } of texts) {
    for (const x of text.matchAll(/"op"\s*:\s*"([a-z0-9_]+)"/g)) {
      if (!m.has(x[1])) m.set(x[1], new Set());
      m.get(x[1]).add(path.basename(file));
    }
  }
  return m;
}

// ---- 1) op 覆盖率（引擎 + 引用侧） ----
const engineOps = collectOps(scriptTexts);
const refOps = collectOps(refTexts);
const dataOps = new Map();
for (const [k, v] of engineOps) dataOps.set(k, new Set(v));
for (const [k, v] of refOps) {
  if (!dataOps.has(k)) dataOps.set(k, new Set());
  for (const f of v) dataOps.get(k).add(f);
}
const refOnlyOps = [...refOps.keys()].filter((k) => !engineOps.has(k));

const handlers = new Set();
for (const m of source.matchAll(/^\s*((?:"[a-z0-9_]+"\s*,\s*)*"[a-z0-9_]+")\s*:\s*$/gm)) {
  for (const q of m[1].matchAll(/"([a-z0-9_]+)"/g)) handlers.add(q[1]);
}
// 变量名比较：name / op / nm / opn（_rad_finish_text 用的是 nm，旧版漏扫会误报）。
for (const m of source.matchAll(/\b(?:name|op|nm|opn)\s*==\s*"([a-z0-9_]+)"/g)) handlers.add(m[1]);
// 也识别 String(op.get("op", "")) == "xxx" 这类写法
for (const m of source.matchAll(/get\("op"[^\n]*?==\s*"([a-z0-9_]+)"/g)) handlers.add(m[1]);
const prefixes = [...source.matchAll(/begins_with\("([a-z0-9_]+)"\)/g)].map((m) => m[1]);
const opsNoHandler = [...dataOps.keys()].filter(
  (op) => !handlers.has(op) && !prefixes.some((p) => op.startsWith(p))
);
// rad_* 走 _apply_rad_op 的独立 match，旧逻辑被 begins_with("rad_") 前缀掩盖了；
// 这里按「是否真的有同名 match 分支」单独检查。
const radNoHandler = [...dataOps.keys()]
  .filter((op) => op.startsWith("rad_") && !handlers.has(op))
  .sort();

// ---- 2) 只定义、从不被读取的效果字段 ----
// 动态拼出来的内部键（如 "bf_" + trigger / "pouch_return_" + kind / "legend_" + cid）。
// 引擎与 data/tests/tools 都算，避免只写在测试/工具里的构造漏识别。
const dynPrefixes = [
  ...new Set([
    ...[...source.matchAll(/["']([a-z0-9_]+_)["']\s*\+/g)].map((m) => m[1]),
    ...[...refSource.matchAll(/["']([a-z0-9_]+_)["']\s*\+/g)].map((m) => m[1]),
  ]),
];

const defs = countKeys(source, /^\s{1,16}"([a-z][a-z0-9_]{2,})"\s*:/gm);
const engineTotals = countKeys(source, /"([a-z][a-z0-9_]{2,})"/g);
const refTotals = countKeys(refSource, /"([a-z][a-z0-9_]{2,})"/g);

// 状态 / 载荷字段（不是卡牌效果开关），以及动态按变量读取的 hooks 事件名
const PAYLOAD_KEYS = new Set([
  "from_flexible", "target_side", "power_paid", "rune_total", "gear_animated",
  "comet_uid", "chain_trigger", "count_target", "costs", "curve_vals",
  "cards", "card", "units", "gear", "hand", "deck", "trash", "score", "xp",
  "turn", "side", "phase", "winner", "mode", "title", "hint", "options",
  "labels", "text", "tone", "kind", "op", "ops", "then", "steps", "choice",
  "on_exhaust_self", "on_hold", "on_conquer", "on_conquer_uncontrolled",
  "on_attack", "on_defend", "on_attack_here", "on_turn_end", "on_move",
  "on_play_card", "on_play_card_high", "on_friendly_destroyed",
  "on_enemy_might_reduced", "on_equip", "on_hand_nine", "on_gear_destroyed",
  "on_stunned_enemy_destroyed_here", "on_other_friendly_destroyed",
]);
const DATA_FIELDS = new Set(["desc_zh", "domain_colors", "power_label"]);

// 运行时 / 配置 / AI / 诊断键：不是卡牌效果字段，不能算「效果没生效」。
// 这些键在快照、联机推送、AI 评估、BC 权重、审计输出里合法存在。
const RUNTIME_STATE_KEYS = new Set([
  "spell_chain", "unknown_ops",
  "manual_coin", "manual_recycle", "manual_tap",
  "preplay_choice", "trash_replay_depth",
  "extra_cost_declined_cid", "gear_recycle_prepaid",
]);
const STATIC_CONFIG_KEYS = new Set([
  "hero_side", "custom_player_runes", "custom_player_sideboard",
]);
const AI_TEMP_KEYS = new Set([
  "both_dead", "my_dead", "foe_dead", "foe_after", "mine_after", "my_after",
]);
const BC_CONFIG_KEYS = new Set(["max_options"]);
const DIAGNOSTIC_KEYS = new Set(["data_ops", "duplicate_ids"]);
const LEGEND_CONFIG_RE = /^legend_[a-z]+_\d+_\d+$/;

function allowlistCategory(k) {
  if (k.startsWith("pending_") || RUNTIME_STATE_KEYS.has(k)) return "runtime_state";
  if (STATIC_CONFIG_KEYS.has(k)) return "static_config";
  if (AI_TEMP_KEYS.has(k)) return "ai_temp";
  if (BC_CONFIG_KEYS.has(k) || k.startsWith("bc_")) return "bc_config";
  if (DIAGNOSTIC_KEYS.has(k)) return "diagnostic";
  if (k === "legend_effect" || LEGEND_CONFIG_RE.test(k)) return "legend_config";
  return "";
}

const keysNoRead = [];
const unusedHandlers = [];
const allowlisted = new Map();
const refReferenced = [];
const dynDerived = [];
for (const [k, n] of defs) {
  if (!k.includes("_") || PAYLOAD_KEYS.has(k) || DATA_FIELDS.has(k)) continue;
  const engineRead = (engineTotals.get(k) || 0) - n;
  // 有处理分支、只是当前卡池没有卡使用它 → 不是缺陷
  if (handlers.has(k)) {
    if (engineRead > 0) continue;
    if (dynPrefixes.some((p) => k.startsWith(p))) continue;
    unusedHandlers.push(k);
    continue;
  }
  if (engineRead > 0) continue;
  const cat = allowlistCategory(k);
  if (cat) {
    if (!allowlisted.has(cat)) allowlisted.set(cat, []);
    allowlisted.get(cat).push(k);
    continue;
  }
  // data/tests/tools 里有字面量引用 → 不是「没人读」的效果字段
  if ((refTotals.get(k) || 0) > 0) {
    refReferenced.push(k);
    continue;
  }
  if (dynPrefixes.some((p) => k.startsWith(p))) {
    dynDerived.push(k);
    continue;
  }
  keysNoRead.push(k);
}
keysNoRead.sort();
unusedHandlers.sort();
refReferenced.sort();
dynDerived.sort();
for (const arr of allowlisted.values()) arr.sort();

// ---- 3/4) 数据侧：impl 与效果数据是否一致 ----
// 效果数据是否存在于脚本（按卡号出现在效果表里即可；宁可误报，人工复核）
const dataDir = path.join(ROOT, "data");
const implStale = [];
const textNoEffect = [];
const seen = new Set();
for (const f of fs.readdirSync(dataDir)) {
  if (!/^godot_game_data.*\.json$/.test(f)) continue;
  let j;
  try {
    j = JSON.parse(fs.readFileSync(path.join(dataDir, f), "utf8"));
  } catch {
    continue;
  }
  const arr = j.cards || [];
  // 卡号 → 是否在策划脚本里出现过（用于判断是否有对应效果表条目）
  for (const c of arr) {
    const id = String(c.id || "");
    if (!id || seen.has(id)) continue;
    seen.add(id);
    const hasEntry = source.includes(`"${id}":`);
    const desc = String(c.desc || "").trim();
    const impl = String(c.impl || "");
    if (hasEntry && impl.includes("未实现")) implStale.push(`${id} | ${c.name}`);
    if (!hasEntry && desc && desc !== "[无文本]" && !impl.includes("领域越界")) {
      textNoEffect.push(`${id} | ${c.name} | ${desc.replace(/\n/g, " ")}`);
    }
  }
}

// ---- 输出（保留原 [1]..[4] 段落格式） ----
console.log("effect audit (static, read-only)");
console.log("scripts:", scriptFiles.length, " data ops:", engineOps.size, " handler labels:", handlers.size);
console.log(
  "refs:", refTexts.length, " files | ref-only ops:", refOnlyOps.length,
  " | dynamic prefixes:", dynPrefixes.length
);
console.log("");
console.log(`[1] OPS-NO-HANDLER (${opsNoHandler.length})`);
for (const op of opsNoHandler.sort()) console.log("  " + op + "  (" + [...dataOps.get(op)].join(",") + ")");
console.log("");
console.log(`[1b] RAD-OPS-NO-HANDLER (${radNoHandler.length}) — 会走「尚未实装」分支`);
for (const op of radNoHandler) console.log("  " + op + "  (" + [...dataOps.get(op)].join(",") + ")");
console.log("");
console.log(`[2] KEY-NO-READ (${keysNoRead.length})  — 真正没有被引擎读取的效果字段`);
for (const k of keysNoRead) console.log("  " + k);
console.log("");
console.log(`[2b] HANDLER-UNUSED (${unusedHandlers.length}) — 有处理分支、当前卡池暂无卡使用`);
for (const k of unusedHandlers) console.log("  " + k);
console.log("");
console.log(`[3] IMPL-STALE (${implStale.length}) — 数据写「未实现」，但效果表已有条目`);
for (const s of implStale) console.log("  " + s);
console.log("");
console.log(`[4] TEXT-NO-EFFECT (${textNoEffect.length}) — 有文本但脚本里没有该卡号的效果条目`);
for (const s of textNoEffect.slice(0, 200)) console.log("  " + s);
if (textNoEffect.length > 200) console.log(`  ...（省略 ${textNoEffect.length - 200} 条）`);

// 分类计数：运行时 / 配置 / AI / 诊断 / 引用补充，避免混进 KEY-NO-READ。
const allowTotal =
  [...allowlisted.values()].reduce((a, b) => a + b.length, 0) +
  refReferenced.length + dynDerived.length;
console.log("");
console.log(`[5] KEY-ALLOWLIST (${allowTotal}) — 运行时/AI/配置/改写键，不是效果字段`);
for (const cat of [...allowlisted.keys()].sort()) {
  const arr = allowlisted.get(cat);
  console.log(`  ${cat} (${arr.length}): ${arr.join(", ")}`);
}
if (refReferenced.length) {
  console.log(`  ref_referenced (${refReferenced.length}): ${refReferenced.join(", ")}`);
}
if (dynDerived.length) {
  console.log(`  dyn_derived (${dynDerived.length}): ${dynDerived.join(", ")}`);
}

console.log("");
console.log(
  `[summary] OPS-NO-HANDLER=${opsNoHandler.length} RAD-OPS-NO-HANDLER=${radNoHandler.length} ` +
  `KEY-NO-READ=${keysNoRead.length} HANDLER-UNUSED=${unusedHandlers.length} ` +
  `IMPL-STALE=${implStale.length} TEXT-NO-EFFECT=${textNoEffect.length} KEY-ALLOWLIST=${allowTotal}`
);

// 真正的失败信号：数据声明了 op 却没处理，或卡面有文本却完全没接。
process.exitCode = opsNoHandler.length > 0 || textNoEffect.length > 0 ? 1 : 0;