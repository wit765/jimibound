#!/usr/bin/env node
/**
 * 修复异画 / 星标印刷的中文名：
 *   - 官方中文描述回退（description_source = official_zh_twin:<id>）只复制了文本，
 *     没复制 name / subtitle，导致 SFD-*** 星标异画仍显示英文名；
 *   - 个别 `a` 变体（OGN-066a）名称为空。
 * 从同系列同编号的中文孪生卡 / 显式 twin 复制 name + subtitle。
 *
 * 目标：data/cards.json + 全部 data/godot_game_data*.json
 * 用法：node tools/fix_alt_art_names.js [--check]
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const doc = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8"));
const cards = doc.cards || [];
const byId = new Map(cards.map((c) => [c.id, c]));

const hasCJK = (s) => /[一-鿿]/.test(String(s || ""));

function twinIdFor(c) {
  const m = /official_zh_(?:twin|same_name):(.+)/.exec(String(c.description_source || ""));
  if (m && byId.has(m[1])) return m[1];
  // 无显式 twin：尝试 id 变体（xxx-225-star-221 -> xxx-225-221；ogn-066a-298 -> ogn-066-298）
  let base = "";
  if (String(c.id).includes("-star-")) base = String(c.id).replace("-star-", "-");
  else base = String(c.id).replace(/([0-9])a(-|$)/, "$1$2");
  const cand = cards.find(
    (x) => x.id === base && x.set_id === c.set_id && hasCJK(x.name),
  );
  return cand ? cand.id : "";
}

const repairs = [];
for (const c of cards) {
  if (hasCJK(c.name)) continue; // 只修英文名 / 空名
  const tid = twinIdFor(c);
  if (!tid) continue;
  const twin = byId.get(tid);
  if (!twin || !hasCJK(twin.name)) continue;
  // 无显式 twin 时，避免把指示物 / 符文 / 战场 / 传奇误配
  if (!/official_zh_(?:twin|same_name):/.test(String(c.description_source || ""))) {
    const types = c.types || [];
    const sup = c.super_types || [];
    if (types.includes("Rune") || types.includes("Battlefield") || types.includes("Legend")) continue;
    if (sup.includes("Token") || sup.includes("Basic")) continue;
  }
  repairs.push({
    id: c.id,
    from: tid,
    oldName: c.name,
    name: twin.name,
    subtitle: twin.subtitle || c.subtitle || null,
  });
}

const checkOnly = process.argv.includes("--check");
if (!checkOnly) {
  for (const r of repairs) {
    const c = byId.get(r.id);
    c.name = r.name;
    if (r.subtitle) c.subtitle = r.subtitle;
    c.name_source = "zh_twin:" + r.from;
  }
  fs.writeFileSync(path.join(DATA, "cards.json"), JSON.stringify(doc, null, 2) + "\n");
}

let runtime = 0;
if (!checkOnly) {
  const files = fs.readdirSync(DATA).filter((f) => /^godot_game_data.*\.json$/.test(f));
  for (const f of files) {
    const p = path.join(DATA, f);
    const d = JSON.parse(fs.readFileSync(p, "utf8"));
    let n = 0;
    for (const c of d.cards || []) {
      const r = repairs.find((x) => x.id === c.id);
      if (!r) continue;
      c.name = r.name;
      if (r.subtitle) c.subtitle = r.subtitle;
      n++;
    }
    if (n > 0) {
      runtime += n;
      fs.writeFileSync(p, JSON.stringify(d, null, 2) + "\n");
      console.log(`  ${f}: ${n} 张`);
    }
  }
}

console.log((checkOnly ? "[check] " : "") + "repairs: " + repairs.length);
for (const r of repairs) {
  console.log(`  ${r.id}  ${JSON.stringify(r.oldName)} -> ${r.name}${r.subtitle ? " · " + r.subtitle : ""}  (${r.from})`);
}
console.log("runtime records:", runtime);