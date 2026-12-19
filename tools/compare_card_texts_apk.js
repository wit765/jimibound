#!/usr/bin/env node
/**
 * 逐卡比对 v4：本地 data/cards.json 卡面文本 vs APK 官方客户端字符串流。
 *
 * v4 基于 extract_hermes_strings.js v2 的分段流（逐字节重同步，解决 ASCII 奇数
 * 长度导致的 UTF-16 对齐漂移）：段落按偏移拼接 → 归一化 → 子串搜索。
 *
 * 匹配口径：
 *   - APK 用 {{X}} 模板标记，本地用 [X] → 归一化统一。
 *   - 本地 desc 开头的共享关键词提示行在 APK 里是串尾的 {{X}}（…）或独立段，
 *     顺序可能不同 → 除整段比对外，再比「剥关键词提示」后的正文。
 *   - 命中类型：full（整段逐字）/ tail（正文逐字）/ partial（正文探针命中但全文有差异）。
 *
 * 用法：node tools/compare_card_texts_apk.js <segDir> <reportDir>
 */
"use strict";

const fs = require("fs");
const path = require("path");

const segDir = process.argv[2];
const outDir = process.argv[3];
if (!segDir || !outDir) {
  console.error("用法: node tools/compare_card_texts_apk.js <segDir> <reportDir>");
  process.exit(1);
}
const ROOT = path.resolve(__dirname, "..");

const cards = JSON.parse(fs.readFileSync(path.join(ROOT, "data", "cards.json"), "utf8"));
const arr = Array.isArray(cards) ? cards : (cards.cards || Object.values(cards));

const segs = JSON.parse(fs.readFileSync(path.join(segDir, "seg.json"), "utf8"));
const streamRaw = segs.map(s => s.text).join("\n");
// 段落在流中的归一化偏移（用于把命中位置映射回文件偏移段号）
function norm(t) {
  return String(t || "")
    .replace(/\{\{/g, "[").replace(/\}\}/g, "]")
    .replace(/[\s\u3000]+/g, "")
    .replace(/[“”]/g, "\"").replace(/[‘’]/g, "'")
    .trim();
}
const stream = norm(streamRaw);

function stripKeywordLines(desc) {
  const lines = String(desc || "").split("\n");
  let i = 0;
  while (i < lines.length && /^\[[^\]]+\]（/.test(lines[i].trim())) i++;
  return lines.slice(i).join("\n");
}
/** 去掉所有关键词标记及其括号提示（本地 [] 风格） */
function skeleton(t) {
  let s = String(t || "");
  s = s.replace(/^(?:\[[^\]]+\]（[^）]*）\n?)+/g, "");
  s = s.replace(/\[[^\]]+\]\s*（[^）]*）/g, "");
  s = s.replace(/\[[^\]]+(?:>|<)?\]/g, "");
  s = s.replace(/[—-]\s*$/gm, "");
  return norm(s);
}
function findAll(hay, needle, cap) {
  const out = [];
  let idx = hay.indexOf(needle);
  while (idx !== -1 && out.length < (cap || 6)) {
    out.push(idx);
    idx = hay.indexOf(needle, idx + 1);
  }
  return out;
}
/** 流位置 → 段号 */
function segOf(streamPos) {
  // 二分找段边界
  let lo = 0, hi = segs.length - 1, acc = 0;
  // 预计算累积长度会更快，但卡片数不大，这里线性扫描缓存
  return streamPos;
}
const report = [];
let full = 0, tail = 0, partial = 0, miss = 0;
for (const c of arr) {
  const id = String(c.id || "");
  const desc = String(c.description || "");
  if (!desc) continue;
  const entry = { id, name: String(c.name || ""), status: "miss" };
  const nFull = norm(desc);
  const nTail = norm(stripKeywordLines(desc));
  const sk = skeleton(desc);
  const fullHits = nFull.length >= 8 ? findAll(stream, nFull, 4) : [];
  if (fullHits.length) {
    entry.status = "full"; entry.stream_pos = fullHits; full++;
    report.push(entry); continue;
  }
  const tailHits = nTail.length >= 8 ? findAll(stream, nTail, 4) : [];
  if (tailHits.length) {
    entry.status = "tail"; entry.stream_pos = tailHits; tail++;
    report.push(entry); continue;
  }
  // partial：骨架探针（头/中段）
  let probe = null, pos = -1;
  for (const p of [sk.slice(0, 14), sk.slice(0, 10), sk.slice(3, 15), sk.slice(5, 17), sk.slice(8, 20)]) {
    if (p.length < 8) continue;
    const hits = findAll(stream, p, 1);
    if (hits.length) { probe = p; pos = hits[0]; break; }
  }
  if (pos >= 0) {
    // 官方文本 = 从命中点向后的流片段（到下一个串边界近似：取 300 归一化字符）
    entry.status = "partial"; entry.probe = probe; entry.stream_pos = [pos];
    entry.apk_text = stream.slice(pos, pos + 300);
    entry.local_text = desc;
    partial++;
    report.push(entry); continue;
  }
  entry.local_text = desc;
  miss++;
  report.push(entry);
}

fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, "apk_card_texts_report.json"), JSON.stringify(report, null, 1));
const parts = report.filter(r => r.status === "partial");
const enDesc = report.filter(r => r.status === "miss" && !/[\u4e00-\u9fff]/.test(String(r.local_text || "")));
let md = `# APK 卡面文本比对 v4（分段流，逐字节重同步）\n\n` +
  `- 带文本卡牌：${report.length}\n- full（整段逐字命中）：${full}\n` +
  `- tail（剥关键词提示后命中）：${tail}\n` +
  `- partial（探针命中，有字词/结构差异）：${partial}\n- miss：${miss}（英文描述 ${enDesc.length}）\n\n` +
  `## partial 清单\n\n`;
for (const r of parts) {
  md += `### ${r.id} 「${r.name}」\n\n` +
    `**本地：**\n\n\`\`\`\n${r.local_text}\n\`\`\`\n\n` +
    `**APK：**\n\n\`\`\`\n${r.apk_text}\n\`\`\`\n\n`;
}
fs.writeFileSync(path.join(outDir, "apk_card_texts_diff.md"), md);
console.log(`cards=${report.length} full=${full} tail=${tail} partial=${partial} miss=${miss}`);
