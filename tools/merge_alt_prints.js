#!/usr/bin/env node
/**
 * 补齐官方卡表里的「异画印刷」到本地 cards.json / cards.csv。
 *
 * 范围（只补同卡的其它印刷，不引入新卡）：
 *   1. 全部符文印刷（含 SFD/UNL/VEN 的 a/b、符文之夜 b 版）；
 *   2. 带 -P 的促销异画，按「主标题 + 副标题」匹配已有本地母卡；
 *   3. 其它同卡异画不在此脚本处理（签名版无官方数字卡图）。
 *
 * 来源：https://riftref.org/data/cards-catalog.zh-CN.json
 * 用法：node tools/merge_alt_prints.js
 * 产物：data/cards.json、data/cards.csv、assets/cards/images/<id>.<ext>
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const IMG_DIR = path.join(ROOT, "assets", "cards", "images");
const CATALOG = "https://riftref.org/data/cards-catalog.zh-CN.json";
const UA = { "user-agent": "jimibound/1.0" };

const RARITY = { "普通": "common", "不凡": "uncommon", "稀有": "rare", "史诗": "epic", "异画": "showcase" };
const DOMAIN = { Fury: "fury", Calm: "calm", Mind: "mind", Body: "body", Chaos: "chaos", Order: "order", Colorless: "colorless" };

const norm = (s) => String(s || "").replace(/\s+/g, " ").trim();

function findRuneTemplate(cards, set_id, domain) {
  const pool = cards.filter((c) => (c.types || []).includes("Rune") && (c.domains || []).includes(domain));
  return pool.find((c) => c.set_id === set_id)
    || pool.find((c) => c.set_id === "OGN")
    || pool[0] || null;
}

function findCardTemplate(cards, base, sub) {
  const n = norm(base);
  const s = norm(sub);
  return cards.find((c) => norm(c.name) === n && norm(c.subtitle || "") === s)
    || cards.find((c) => n === norm(c.name) + (norm(c.subtitle || "") !== "" ? " " + norm(c.subtitle) : ""))
    || cards.find((c) => norm(c.name) === n) || null;
}

function localEntry(src, tpl, set_id, set_name, public_code, collector, rarity, image_file, image_url) {
  const out = JSON.parse(JSON.stringify(tpl || {}));
  out.id = src.id;
  out.public_code = public_code;
  out.collector_number = collector;
  out.set_id = set_id;
  out.set_name = set_name;
  out.rarity = rarity;
  out.image_url = image_url;
  out.image_file = image_file;
  out.image = "res://" + image_file;
  out.language = tpl ? tpl.language : "none";
  out.card_face_language = tpl ? tpl.card_face_language : "zh";
  out.orientation = src.orientation || (tpl ? tpl.orientation : "portrait");
  delete out.image_width;
  delete out.image_height;
  return out;
}

(async () => {
  const local = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8"));
  const cards = local.cards || [];
  const have = new Set(cards.map((c) => c.id));
  const res = await fetch(CATALOG, { headers: UA });
  if (!res.ok) throw new Error(`RiftRef HTTP ${res.status}`);
  const catalog = (await res.json()).cards || [];

  const runes = catalog.filter((c) => (c.cardTypes || []).includes("符文") && !have.has(c.id));
  const promos = catalog.filter((c) => /-P(\/|$)/i.test(c.publicCode || "") && !have.has(c.id))
    .filter((c) => !!findCardTemplate(cards, c.localizedBaseName || c.name, c.localizedSubtitle || ""));
  const todo = [...runes, ...promos];
  console.log(`missing runes=${runes.length} promos=${promos.length}`);

  const added = [];
  for (const src of todo) {
    const isRune = (src.cardTypes || []).includes("符文");
    const set_id = String(src.setId || "");
    const set_name = String(src.set || "");
    const public_code = String(src.publicCode || "");
    const rarity = RARITY[String(src.rarity || "")] || "showcase";
    let tpl = null, name = "", subtitle = "";
    if (isRune) {
      const d = (src.domains || [])[0] || "";
      tpl = findRuneTemplate(cards, set_id, DOMAIN[d] || String(d).toLowerCase());
    } else {
      name = src.localizedBaseName || src.name || "";
      subtitle = src.localizedSubtitle || "";
      tpl = findCardTemplate(cards, name, subtitle);
    }
    if (!tpl) {
      console.log(`SKIP ${src.id}: no template`);
      continue;
    }
    const imgRes = await fetch(src.imageUrl, { headers: UA });
    if (!imgRes.ok) {
      console.log(`SKIP ${src.id}: image HTTP ${imgRes.status}`);
      continue;
    }
    const buf = Buffer.from(await imgRes.arrayBuffer());
    const ct = String(imgRes.headers.get("content-type") || "").toLowerCase();
    const ext = ct.includes("webp") ? "webp" : (ct.includes("jpeg") ? "jpg" : "png");
    const file = `${src.id}.${ext}`;
    fs.writeFileSync(path.join(IMG_DIR, file), buf);
    const entry = localEntry(src, tpl, set_id, set_name, public_code,
      Number(src.collectorNumber || 0), rarity, `assets/cards/images/${file}`, src.imageUrl);
    if (isRune) {
      entry.name = tpl.name;
      entry.subtitle = tpl.subtitle || null;
      entry.name_full = tpl.name_full || tpl.name;
      entry.types = ["Rune"];
      entry.super_types = ["Basic"];
      entry.domains = (src.domains || []).map((d) => DOMAIN[d] || String(d).toLowerCase());
      entry.tags = [];
      entry.description = "[无文本]";
      entry.description_html = "<p>[无文本]</p>";
      entry.description_source = "no_text_official";
      entry.has_ability_text = false;
      entry.language = "none";
    }
    cards.push(entry);
    have.add(entry.id);
    added.push(entry);
    console.log(`+ ${entry.id} ${public_code} ${entry.name} (${entry.set_id}) ${file}`);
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
  console.log(`wrote ${added.length} cards`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});