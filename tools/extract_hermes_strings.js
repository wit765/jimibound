#!/usr/bin/env node
/**
 * 从 Riftbound 官方 APK 的 Hermes 字节码提取字符串区（v2，对齐重同步版）。
 *
 * 口径来自 docs/apk_rules_extract.md §1.2–1.3，并补一个关键认知：
 *   ASCII 串长度为奇数时，后续 UTF-16 串的文件偏移奇偶性会漂移；
 *   固定偶对齐的整区解码会把部分串打成哨兵。因此本版逐字节重同步：
 *   · 16 字节前瞻全部可打印 → ASCII 段（连吃可打印 run）
 *   · 否则 8 个字符对中 ≥3 个合法 → UTF-16 段
 *   · 都不行 → 前进 1 字节（重同步）
 *
 * 用法：node tools/extract_hermes_strings.js <bundle> <outDir>
 * 输出：outDir/seg.json  = [{off, len, enc, text}]（按文件偏移排序）
 *        outDir/stream.txt = 段落按偏移拼接的完整文本流（\n 分隔）
 */
"use strict";

const fs = require("fs");
const path = require("path");

const bundle = process.argv[2];
const outDir = process.argv[3];
if (!bundle || !outDir) {
  console.error("用法: node tools/extract_hermes_strings.js <bundle> <outDir>");
  process.exit(1);
}

const START = 984900;
const END = 3000000;   // 表项偏移显示字符串延伸到 2M 之后，取 3M 上界

const buf = fs.readFileSync(bundle);

function isAsciiPrint(b) { return b >= 0x20 && b <= 0x7e; }
function okCh(cp) {
  return (cp >= 0x20 && cp <= 0x7e) ||
    (cp >= 0x4e00 && cp <= 0x9fff) ||
    (cp >= 0x3000 && cp <= 0x303f) ||
    (cp >= 0xff01 && cp <= 0xff5e) ||
    (cp >= 0x2018 && cp <= 0x201d);
}

const segs = [];
let i = START;
while (i < END) {
  // 1) ASCII 前瞻：16 字节全部可打印才进入 ASCII 模式
  let allPrint = true;
  for (let k = 0; k < 16 && i + k < END; k++) {
    if (!isAsciiPrint(buf[i + k])) { allPrint = false; break; }
  }
  if (allPrint) {
    let j = i;
    while (j < END && isAsciiPrint(buf[j])) j++;
    // 太短的 ASCII run 也接受（UI 标签短串很常见）
    segs.push({ off: i, len: j - i, enc: "ascii", text: buf.toString("latin1", i, j) });
    i = j;
    continue;
  }
  // 2) UTF-16 前瞻：8 个字符对中至少 3 个合法
  let good = 0;
  for (let k = 0; k < 16 && i + k + 1 < END; k += 2) {
    const cp = buf[i + k] | (buf[i + k + 1] << 8);
    if (okCh(cp)) good++;
  }
  if (good >= 3) {
    let j = i, text = "";
    while (j + 1 < END) {
      const cp = buf[j] | (buf[j + 1] << 8);
      if (!okCh(cp)) break;
      text += String.fromCharCode(cp);
      j += 2;
    }
    if (text.length >= 2) {
      // 反向过滤：整段字节全是可打印 ASCII → 是 ASCII 串被误读成 UTF-16
      let allA = true;
      for (let b = i; b < j; b++) if (!isAsciiPrint(buf[b])) { allA = false; break; }
      if (!allA) segs.push({ off: i, len: j - i, enc: "utf16", text });
    }
    i = Math.max(j, i + 2);
    continue;
  }
  // 3) 重同步：前进 1 字节
  i += 1;
}

segs.sort((a, b) => a.off - b.off);
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, "seg.json"), JSON.stringify(segs));
fs.writeFileSync(path.join(outDir, "stream.txt"),
  segs.map(s => s.text).join("\n"));
const cn = segs.filter(s => /[\u4e00-\u9fff]/.test(s.text)).length;
console.log(`segments=${segs.length} cn=${cn} -> ${outDir}{seg.json,stream.txt}`);
