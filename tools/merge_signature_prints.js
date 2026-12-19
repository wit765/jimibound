#!/usr/bin/env node
/**
 * 补齐传奇 / 英雄的「签名版」（RiftAtlas 用 …S 标记，例如 UNL-234S）。
 *
 * 来源：
 *   - 卡表：docs/reference/riftatlas/cards_en.json（从站点 JS 提取，baseCardId 指向母卡）
 *   - 卡图：https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/original/<ID>.webp
 * 只追加同卡的异画印刷，不引入新功能卡。
 *
 * 用法：node tools/merge_signature_prints.js
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const IMG_DIR = path.join(ROOT, "assets", "cards", "images");
const RIFT = path.join(ROOT, "docs", "reference", "riftatlas", "cards_en.json");
const IMG_BASES = [
  "https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/original/",
  "https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/small-v2/",
  "https://assets.riftatlas-workers.com/riftbound/cards/original/",
];
const UA = { "user-agent": "Mozilla/5.0" };

(async () => {
  const local = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8"));
  const cards = local.cards || [];
  const have = new Set(cards.map((c) => c.id));
  const byCode = {};
  for (const c of cards) {
    const code = String(c.public_code || "").split("/")[0].toUpperCase();
    if (code && !byCode[code]) byCode[code] = c;
  }
  const sigs = JSON.parse(fs.readFileSync(RIFT, "utf8"))
    .filter((c) => c.baseCardId && /S$/.test(c.id) && (c.type === "Legend" || c.type === "Unit"));

  const added = [];
  for (const s of sigs) {
    const baseCode = String(s.baseCardId);
    const base = byCode[baseCode] || byCode[baseCode + "*"]
      || cards.find((c) => String(c.public_code || "").toUpperCase().startsWith(baseCode + "/"))
      || cards.find((c) => String(c.public_code || "").toUpperCase().startsWith(baseCode + "*/"));
    if (!base) {
      console.log(`SKIP ${s.id}: no base card ${baseCode}`);
      continue;
    }
    const total = String(base.id).split("-").pop();
    const set = String(s.id).split("-")[0].toLowerCase();
    const rest = String(s.id).split("-").slice(1).join("-").toLowerCase();
    const nid = `${set}-${rest}-${total}`;
    if (have.has(nid)) continue;

    let url = "";
    let buf = null;
    for (const baseUrl of IMG_BASES) {
      const u = baseUrl + encodeURIComponent(s.id) + ".webp";
      const r = await fetch(u, { headers: UA });
      if (r.ok) {
        url = u;
        buf = Buffer.from(await r.arrayBuffer());
        break;
      }
    }
    if (!buf) {
      console.log(`SKIP ${nid}: image 404 in all slots`);
      continue;
    }
    const file = `${nid}.webp`;
    fs.writeFileSync(path.join(IMG_DIR, file), buf);

    const entry = JSON.parse(JSON.stringify(base));
    entry.id = nid;
    entry.public_code = `${String(s.id).split("-")[0]}-${String(s.id).split("-").slice(1).join("-")}/${total}`;
    entry.collector_number = base.collector_number;
    entry.rarity = "showcase";
    entry.image_url = url;
    entry.image_file = `assets/cards/images/${file}`;
    entry.image = "res://" + entry.image_file;
    cards.push(entry);
    have.add(nid);
    added.push(entry);
    console.log(`+ ${nid} ${entry.public_code} ${entry.name} (${entry.set_id})`);
  }

  if (!added.length) {
    console.log("nothing to add");
    return;
  }
  local.cards = cards;
  fs.writeFileSync(path.join(DATA, "cards.json"), JSON.stringify(local, null, 2) + "\n");

  const csvPath = path.join(DATA, "cards.csv");
  let csv = fs.readFileSync(csvPath, "utf8");
  if (!csv.endsWith("\n")) csv += "\n";
  for (const c of added) {
    const row = [
      c.id, c.name, c.public_code, c.set_id, c.set_name,
      (c.types || []).join("|"), c.rarity, (c.domains || []).join("|"),
      c.energy == null ? "" : c.energy, c.might == null ? "" : c.might,
      c.language || "", c.has_ability_text ? "True" : "False",
      c.description_source || "", c.card_face_language || "",
      String(c.description || "").replace(/\r?\n/g, " ").replace(/,/g, "，"),
      "", "", c.image_file,
    ];
    csv += row.join(",") + "\n";
  }
  fs.writeFileSync(csvPath, csv);
  console.log(`wrote ${added.length} signature cards`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});