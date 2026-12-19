#!/usr/bin/env node
/**
 * 重下全分辨率卡面原图到 assets/cards/images/<id>.png。
 * 数据源：data/cards.json 每张卡的 image_url（本地被误删后的恢复工具）。
 * 幂等：目标文件已存在且 >10KB 则跳过。
 * 用法：node tools/download_card_images.js [--force]
 */
"use strict";
const fs = require("fs");
const path = require("path");
const https = require("https");
const http = require("http");

const ROOT = path.resolve(__dirname, "..");
const cards = JSON.parse(fs.readFileSync(path.join(ROOT, "data", "cards.json"), "utf8"));
const arr = Array.isArray(cards) ? cards : (cards.cards || Object.values(cards));
const force = process.argv.includes("--force");

const OUT_DIR = path.join(ROOT, "assets", "cards", "images");
fs.mkdirSync(OUT_DIR, { recursive: true });
// 该目录刻意不进 Godot 导入管线（运行时 Image 直读）
const gdignore = path.join(OUT_DIR, ".gdignore");
if (!fs.existsSync(gdignore)) fs.writeFileSync(gdignore, "");
const cardsGd = path.join(ROOT, "assets", "cards", ".gdignore");
if (!fs.existsSync(cardsGd)) fs.writeFileSync(cardsGd, "");

const jobs = [];
for (const c of arr) {
  const id = String(c.id || "");
  const url = String(c.image_url || "");
  const target = path.join(OUT_DIR, id + ".png");
  if (!url.startsWith("http") || !id) continue;
  if (!force) {
    try {
      const st = fs.statSync(target);
      if (st.size > 10240) continue; // 已有，跳过
    } catch (_) { /* 需要下载 */ }
  }
  jobs.push({ id, url, target });
}

console.log(`需要下载 ${jobs.length} / ${arr.length}`);
let done = 0, fail = 0;
const failures = [];
const CONC = 8;
let idx = 0;

function fetchOne(job, attempt) {
  return new Promise((resolve) => {
    const mod = job.url.startsWith("https") ? https : http;
    const req = mod.get(job.url, { headers: { "User-Agent": "Mozilla/5.0 (riftbound-local-restore)" }, timeout: 30000 }, (res) => {
      if (res.statusCode !== 200) {
        res.resume();
        return resolve({ ok: false, code: res.statusCode });
      }
      const chunks = [];
      res.on("data", (d) => chunks.push(d));
      res.on("end", () => {
        try {
          const buf = Buffer.concat(chunks);
          fs.writeFileSync(job.target, buf);
          resolve({ ok: buf.length > 10240, code: 200, size: buf.length });
        } catch (e) { resolve({ ok: false, code: "write" }); }
      });
      res.on("error", () => resolve({ ok: false, code: "net" }));
    });
    req.on("timeout", () => { req.destroy(); resolve({ ok: false, code: "timeout" }); });
    req.on("error", () => resolve({ ok: false, code: "net" }));
  });
}

async function worker() {
  while (idx < jobs.length) {
    const job = jobs[idx++];
    let r = await fetchOne(job, 0);
    if (!r.ok && r.code !== 404) r = await fetchOne(job, 1); // 网络类失败重试一次
    done++;
    if (!r.ok) {
      fail++;
      failures.push({ id: job.id, url: job.url, code: r.code });
      if (fs.existsSync(job.target)) { try { fs.unlinkSync(job.target); } catch (_) {} }
    }
    if (done % 100 === 0) console.log(`进度 ${done}/${jobs.length} 失败 ${fail}`);
  }
}

(async () => {
  const t0 = Date.now();
  await Promise.all(Array.from({ length: CONC }, worker));
  fs.writeFileSync(path.join(ROOT, "reports", "download_card_images_result.json"),
    JSON.stringify({ total: jobs.length, ok: jobs.length - fail, fail, failures }, null, 1));
  console.log(`完成 ${done}，失败 ${fail}，用时 ${Math.round((Date.now() - t0) / 1000)}s`);
  if (failures.length) console.log("失败清单已写入 reports/download_card_images_result.json");
})();
