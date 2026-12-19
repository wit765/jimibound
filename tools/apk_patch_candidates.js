#!/usr/bin/env node
/**
 * 从 compare v4 的 partial 结果生成「无歧义官方文本修正」候选：
 *   - 对每张 partial 卡，在流里找它的所有出现副本，逐副本取窗口（骨架长度+80，截到最后一个句号）；
 *   - 各副本骨架去重后必须只剩 1 种（所有副本文案一致）→ 无歧义；
 *   - 与本地骨架做字符级对齐，给出差异 span 与建议 new_text（在本地 desc 上做替换）。
 *
 * 输出：apk_patch_candidates.json（机读）+ apk_patch_review.md（人读审阅表）
 * 用法：node tools/apk_patch_candidates.js <segDir> <reportDir>
 */
"use strict";
const fs = require("fs");
const path = require("path");

const segDir = process.argv[2];
const reportDir = process.argv[3];
if (!segDir || !reportDir) {
  console.error("用法: node tools/apk_patch_candidates.js <segDir> <reportDir>");
  process.exit(1);
}
const ROOT = path.resolve(__dirname, "..");
const segs = JSON.parse(fs.readFileSync(path.join(segDir, "seg.json"), "utf8"));

function norm(t) {
  return String(t || "")
    .replace(/\{\{/g, "[").replace(/\}\}/g, "]")
    .replace(/[\s\u3000]+/g, "")
    .replace(/[“”]/g, "\"").replace(/[‘’]/g, "'")
    .trim();
}
function skeleton(t) {
  let s = String(t || "");
  s = s.replace(/^(?:\[[^\]]+\]（[^）]*）\n?)+/g, "");
  s = s.replace(/\[[^\]]+\]\s*（[^）]*）/g, "");
  s = s.replace(/\[[^\]]+(?:>|<)?\]/g, "");
  s = s.replace(/[—-]\s*$/gm, "");
  return norm(s);
}
const streamRaw = segs.map(s => s.text).join("\n");
const stream = norm(streamRaw);

// 段落累积长度 → 归一化偏移粗映射（用于估算文件偏移，仅供审阅参考）
const segStarts = [];
{
  let acc = 0;
  for (const s of segs) { segStarts.push(norm(s.text).length); acc += norm(s.text).length; }
}

function findAll(hay, needle, cap) {
  const out = [];
  let idx = hay.indexOf(needle);
  while (idx !== -1 && out.length < (cap || 8)) { out.push(idx); idx = hay.indexOf(needle, idx + 1); }
  return out;
}
/** 窗口截到最后一个句号（去相邻串尾部拼接） */
function trimSentence(w) {
  const last = w.lastIndexOf("。");
  return last >= 10 ? w.slice(0, last + 1) : w;
}
/** 字符级最长公共子序列 → 差异 span 列表 [{a0,a1,b0,b1,aText,bText}] */
function diffSpans(a, b) {
  const n = a.length, m = b.length;
  if (n > 260 || m > 260) {
    return [{ a0: 0, a1: n, b0: 0, b1: m, aText: a, bText: b }];
  }
  const W = m + 1;
  const dp = new Int32Array((n + 1) * W);
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      dp[i * W + j] = a[i] === b[j]
        ? dp[(i + 1) * W + j + 1] + 1
        : Math.max(dp[(i + 1) * W + j], dp[i * W + j + 1]);
    }
  }
  const spans = [];
  let i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] === b[j]) { i++; j++; continue; }
    const a0 = i, b0 = j;
    // 沿 LCS 回溯推进到两边字符相等处
    while (i < n || j < m) {
      if (i < n && j < m && a[i] === b[j]) break;
      if (i < n && (j >= m || dp[(i + 1) * W + j] >= dp[i * W + j + 1])) {
        i++; // a 侧多出的字符（删除）
      } else {
        j++; // b 侧多出的字符（插入）
      }
      // 连续差异段结束条件：下一步两边相等
      if (i < n && j < m && a[i] === b[j]) break;
    }
    spans.push({ a0, a1: i, b0, b1: j, aText: a.slice(a0, i), bText: b.slice(b0, j) });
  }
  if (i < n || j < m) {
    spans.push({ a0: i, a1: n, b0: j, b1: m, aText: a.slice(i), bText: b.slice(j) });
  }
  return spans.filter(x => (x.aText || '') !== (x.bText || ''));
}

const report = JSON.parse(fs.readFileSync(path.join(reportDir, "apk_card_texts_report.json"), "utf8"));
const parts = report.filter(x => x.status === "partial");

const candidates = [];
let multiVersion = 0, agreeMiss = 0;
for (const p of parts) {
  const sk = skeleton(p.local_text);
  if (sk.length < 8) continue;
  // 找该卡所有出现（探针复用 report 的 probe，也试头/中段）
  let hits = [];
  for (const t of [sk.slice(0, 14), sk.slice(0, 10)]) {
    if (t.length < 8) continue;
    hits = findAll(stream, t, 8);
    if (hits.length) break;
  }
  if (!hits.length) { agreeMiss++; continue; }
  // 每个副本的骨架（窗口截句号）
  const variants = new Set();
  for (const h of hits) {
    const w = trimSentence(stream.slice(h, h + sk.length + 80));
    variants.add(skeleton(w));
  }
  if (variants.size !== 1) { multiVersion++; continue; }   // 副本冲突（多版本），不自动修
  {
    // 相似度门槛：确认窗口确实是这张卡的文本（防教程/兑换码等无关区域误命中）
    const apkSk0 = [...variants][0];
    const headOk = apkSk0.slice(0, 10) === sk.slice(0, 10);
    const A = new Set(), B = new Set();
    for (let i = 0; i < sk.length - 1; i++) A.add(sk.slice(i, i + 2));
    for (let i = 0; i < apkSk0.length - 1; i++) B.add(apkSk0.slice(i, i + 2));
    let inter = 0; for (const x of A) if (B.has(x)) inter++;
    const sim0 = (A.size + B.size) ? 2 * inter / (A.size + B.size) : 0;
    if (!headOk || sim0 < 0.75) { agreeMiss++; continue; }
  }
  const apkSk = [...variants][0];
  if (apkSk === sk) continue;                              // 一致（仅标记差异）
  const spans = diffSpans(sk, apkSk);
  // 在本地 desc 上应用替换（骨架差异通常不跨标记）
  let newText = String(p.local_text);
  let applied = true;
  const normOf = s => norm(skeleton(s));
  // 逐 span 用原文定位替换
  for (const sp of spans) {
    if (!sp.aText) continue;
    if (newText.indexOf(sp.aText) === -1) { applied = false; break; }
    newText = newText.replace(sp.aText, sp.bText);
  }
  candidates.push({
    id: p.id, name: p.name,
    diff_spans: spans.map(s => ({ old: s.aText, new: s.bText })),
    old_text: p.local_text,
    new_text: applied ? newText : null,
    applied,
    n_copies: hits.length,
  });
}

candidates.sort((a, b) => (b.applied ? 1 : 0) - (a.applied ? 1 : 0) ||
  (a.diff_spans?.length || 9) - (b.diff_spans?.length || 9));
fs.writeFileSync(path.join(reportDir, "apk_patch_candidates.json"), JSON.stringify(candidates, null, 1));

let md = `# APK 官方文本修正候选（所有副本一致 + 与本地不同）\n\n` +
  `partial 卡 ${parts.length} 张 → 候选 ${candidates.length} 张（副本冲突跳过 ${multiVersion}，探针未命中 ${agreeMiss}）\n\n` +
  `## 可自动应用（applied=true）\n\n`;
for (const c of candidates.filter(x => x.applied).slice(0, 200)) {
  md += `### ${c.id} 「${c.name}」（副本 ×${c.n_copies}）\n\n` +
    c.diff_spans.map(s => `- 「${s.old}」→「${s.new}」`).join("\n") + "\n\n" +
    `**旧：**\n\n\`\`\`\n${c.old_text}\n\`\`\`\n\n**新：**\n\n\`\`\`\n${c.new_text}\n\`\`\`\n\n`;
}
md += `## 无法自动定位替换（applied=false，需手工）\n\n`;
for (const c of candidates.filter(x => !x.applied).slice(0, 100)) {
  md += `### ${c.id} 「${c.name}」\n\n` +
    c.diff_spans.map(s => `- 「${String(s.old).slice(0, 40)}」→「${String(s.new).slice(0, 60)}」`).join("\n") + "\n\n";
}
fs.writeFileSync(path.join(reportDir, "apk_patch_review.md"), md);
console.log(`partial=${parts.length} candidates=${candidates.length} applied=${candidates.filter(x => x.applied).length} multiVersion=${multiVersion} agreeMiss=${agreeMiss}`);
