#!/usr/bin/env node
/**
 * 生成 data/card_names.json：英文名 / 中文名 → 卡牌 id 列表。
 * 英文名来源：RiftRef 卡表 https://riftref.org/data/cards-catalog.json
 *   （卡名采用构筑站格式，如 "Vex, Apathetic" / "Gloomist"）
 * 中文名来源：本地 data/cards.json。
 * 用法：node tools/build_card_names.js
 */
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const RIFTREF = "https://riftref.org/data/cards-catalog.json";

function norm(s) {
  return String(s || "")
    .replace(/[‘’]/g, "'")
    .replace(/[“”]/g, '"')
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase();
}

function add(map, key, id) {
  const k = norm(key);
  if (!k || !id) return;
  if (!map[k]) map[k] = [];
  if (!map[k].includes(id)) map[k].push(id);
}

(async () => {
  const res = await fetch(RIFTREF, { headers: { "user-agent": "jimibound/1.0" } });
  if (!res.ok) throw new Error(`RiftRef HTTP ${res.status}`);
  const catalog = await res.json();
  const enCards = catalog.cards || [];
  if (enCards.length < 1000) throw new Error("RiftRef 卡表不完整：" + enCards.length);

  const local = JSON.parse(fs.readFileSync(path.join(ROOT, "data", "cards.json"), "utf8"));
  const localCards = Array.isArray(local) ? local : (local.cards || []);

  const en = {};
  const zh = {};
  const legends = {};
  const localById = new Map(localCards.map((c) => [c.id, c]));
  const typeOverrides = {};
  const TYPES = ["Unit", "Spell", "Gear", "Battlefield", "Legend", "Rune"];
  for (const c of enCards) {
    add(en, c.name, c.id);
    if ((c.cardTypes || []).includes("Legend")) {
      add(legends, c.name, c.id);
      // 构筑站把传奇写成「英雄名, 副标题」（如 Irelia, Blade Dancer）；
      // RiftRef 图鉴只给副标题，这里用本地 tags 补出组合别名。
      const lc = localById.get(c.id);
      const tags = (lc && lc.tags) || [];
      const champ = tags.length ? tags[tags.length - 1] : "";
      if (champ) add(en, `${champ}, ${c.name}`, c.id);
    }
    const l = localById.get(c.id);
    if (!l) continue;
    const lt = (l.types || []).filter((t) => TYPES.includes(t)).sort();
    const rt = (c.cardTypes || []).filter((t) => TYPES.includes(t)).sort();
    if (JSON.stringify(lt) !== JSON.stringify(rt)) typeOverrides[c.id] = rt;
  }
  // RiftRef 图鉴没覆盖的异画 / 新系列（star / a / sp / SGN 等）：
  // 用本地卡表已有的 name_en / name_zh 兜底，保证异画也有英文名映射。
  for (const c of localCards) {
    if (c.name_en) add(en, c.name_en, c.id);
    if (c.name_zh) add(zh, c.name_zh, c.id);
    // 「中文 (English)」双语名：导入双名卡表也要能解析。
    if (c.name_full) {
      add(en, c.name_full, c.id);
      add(zh, c.name_full, c.id);
    }
    add(zh, c.name, c.id);
  }

  const doc = {
    source: RIFTREF + " + data/cards.json",
    generated_at: new Date().toISOString(),
    en,
    zh,
    legends,
  };
  const out = path.join(ROOT, "data", "card_names.json");
  fs.writeFileSync(out, JSON.stringify(doc));
  const typeOut = path.join(ROOT, "data", "card_type_overrides.json");
  fs.writeFileSync(typeOut, JSON.stringify({ source: RIFTREF, overrides: typeOverrides }));
  console.log(`wrote ${out}  en=${Object.keys(en).length} zh=${Object.keys(zh).length} legends=${Object.keys(legends).length} cards=${enCards.length}`);
  console.log(`wrote ${typeOut}  overrides=${Object.keys(typeOverrides).length}`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});