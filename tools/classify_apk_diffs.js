#!/usr/bin/env node
/**
 * 对 compare v4 的 partial 结果分类：bleed（仅相邻串拼接/排版）vs diff（真实字词差异）。
 * 用法：node tools/classify_apk_diffs.js <reportDir> <outJson>
 */
"use strict";
const fs = require("fs");
const path = require("path");

const reportDir = process.argv[2];
const outPath = process.argv[3];
if (!reportDir || !outPath) {
  console.error("用法: node tools/classify_apk_diffs.js <reportDir> <outJson>");
  process.exit(1);
}
const r = JSON.parse(fs.readFileSync(path.join(reportDir, "apk_card_texts_report.json"), "utf8"));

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
function dice(a, b) {
  if (a === b) return 1;
  const A = new Set(), B = new Set();
  for (let i = 0; i < a.length - 1; i++) A.add(a.slice(i, i + 2));
  for (let i = 0; i < b.length - 1; i++) B.add(b.slice(i, i + 2));
  let n = 0;
  for (const x of A) if (B.has(x)) n++;
  return (A.size + B.size) ? 2 * n / (A.size + B.size) : 0;
}

const parts = r.filter(x => x.status === "partial");
const out = [];
for (const p of parts) {
  const sk = skeleton(p.local_text);
  const apkSk = skeleton(p.apk_text || "");
  // bleed：APK 骨架以本地骨架开头（后面是相邻串），或本地骨架以 APK 骨架开头（本地多尾注）
  const head = sk.slice(0, Math.max(6, sk.length - 4));
  const isBleed = (apkSk.startsWith(head) && apkSk.length <= sk.length + 120) ||
    (sk.startsWith(apkSk.slice(0, Math.max(6, apkSk.length - 4))) && sk.length <= apkSk.length + 8);
  const cmpLen = Math.max(sk.length, 24);
  const sim = dice(sk, apkSk.slice(0, cmpLen));
  out.push({
    id: p.id, name: p.name,
    kind: isBleed ? "bleed" : "diff",
    sim: Math.round(sim * 1000) / 1000,
    local: p.local_text, apk: p.apk_text,
  });
}
fs.writeFileSync(outPath, JSON.stringify(out, null, 1));
const bleed = out.filter(x => x.kind === "bleed").length;
const real = out.filter(x => x.kind === "diff").sort((a, b) => b.sim - a.sim);
console.log(`partial=${out.length} bleed=${bleed} diff=${real.length}`);
console.log(`diff sim: >=0.95=${real.filter(x => x.sim >= 0.95).length} 0.85-0.95=${real.filter(x => x.sim >= 0.85 && x.sim < 0.95).length} <0.85=${real.filter(x => x.sim < 0.85).length}`);
