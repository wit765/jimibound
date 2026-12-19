#!/usr/bin/env node
/**
 * 用 RiftAtlas 卡表补齐剩余的异画印刷（符文之夜 BP 版、活动 P 版等）。
 *
 * 只追加「母卡已存在」的同卡印刷；token 与真正的新卡跳过。
 * 来源：docs/reference/riftatlas/cards_en.json
 * 卡图：https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/original/<ID>.webp
 *
 * 用法：node tools/merge_riftatlas_alts.js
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
const DOMAIN = { Fury: "fury", Calm: "calm", Mind: "mind", Body: "body", Chaos: "chaos", Order: "order" };

(async () => {
  const local = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8"));
  const cards = local.cards || [];
  const have = new Set(cards.map((c) => String(c.public_code || "").split("/")[0].toUpperCase()));
  const byCode = {};
  for (const c of cards) {
    const code = String(c.public_code || "").split("/")[0].toUpperCase();
    if (code && !byCode[code]) byCode[code] = c;
  }
  const ra = JSON.parse(fs.readFileSync(RIFT, "utf8"));
  const todo = ra.filter((c) => {
    if (have.has(String(c.id).toUpperCase())) return false;
    if (/-T\d+/i.test(c.id)) return false;           // token
    if (c.type === "Rune") return true;               // 符文异画
    return !!c.baseCardId;                            // 母卡异画
  });

  const added = [];
  for (const s of todo) {
    const isRune = s.type === "Rune";
    const base = isRune ? null : (byCode[s.baseCardId] || byCode[s.baseCardId + "*"]);
    if (!isRune && !base) {
      console.log(`SKIP ${s.id}: no base ${s.baseCardId}`);
      continue;
    }
    const total = isRune ? "" : String(base.id).split("-").pop();
    const set = String(s.id).split("-")[0].toLowerCase();
    const rest = String(s.id).split("-").slice(1).join("-").toLowerCase();
    const nid = isRune ? `${set}-${rest}` : `${set}-${rest}-${total}`;
    if (cards.some((c) => c.id === nid)) continue;

    let url = "", buf = null;
    for (const baseUrl of IMG_BASES) {
      const u = baseUrl + encodeURIComponent(s.id) + ".webp";
      const r = await fetch(u, { headers: UA });
      if (r.ok) { url = u; buf = Buffer.from(await r.arrayBuffer()); break; }
    }
    if (!buf) { console.log(`SKIP ${nid}: image 404`); continue; }
    const file = `${nid}.webp`;
    fs.writeFileSync(path.join(IMG_DIR, file), buf);

    let tpl = base;
    if (isRune) {
      const d = DOMAIN[(s.domains || [])[0]] || String((s.domains || [])[0] || "").toLowerCase();
      const sameSet = cards.find((c) => (c.types || []).includes("Rune") && (c.domains || []).includes(d) && c.set_id === set.toUpperCase());
      tpl = sameSet || cards.find((c) => (c.types || []).includes("Rune") && (c.domains || []).includes(d));
    }
    if (!tpl) { console.log(`SKIP ${nid}: no template`); continue; }

    const entry = JSON.parse(JSON.stringify(tpl));
    entry.id = nid;
    entry.public_code = isRune ? String(s.id) : `${String(s.id).split("-")[0]}-${String(s.id).split("-").slice(1).join("-")}/${total}`;
    entry.collector_number = isRune ? 0 : base.collector_number;
    entry.rarity = "showcase";
    entry.image_url = url;
    entry.image_file = `assets/cards/images/${file}`;
    entry.image = "res://" + entry.image_file;
    if (isRune) {
      entry.set_id = set.toUpperCase();
      entry.set_name = String(tpl.set_name || "");
      entry.types = ["Rune"];
      entry.super_types = ["Basic"];
      entry.domains = (s.domains || []).map((x) => DOMAIN[x] || String(x).toLowerCase());
      entry.description = "[无文本]";
      entry.description_source = "no_text_official";
      entry.has_ability_text = false;
      entry.language = "none";
    }
    cards.push(entry);
    added.push(entry);
    console.log(`+ ${nid} ${entry.public_code} ${entry.name} (${entry.set_id})`);
  }

  if (!added.length) { console.log("nothing to add"); return; }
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
  console.log(`wrote ${added.length} alt prints`);
})().catch((e) => { console.error(e); process.exit(1); });