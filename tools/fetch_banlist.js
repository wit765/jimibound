#!/usr/bin/env node
/**
 * 从 RiftRef 官方卡牌目录生成 data/banlist.json。
 * 来源：https://riftref.org/zh/cards/banned/（读取目录里的 bannedStandard / banned2v2 标记）
 * 字段：standard = 标准构筑禁卡；constructed2v2 = 双人构筑 2v2 禁卡。
 * 2026-11-23 更新：标准 25 条 / 2v2 26 条。
 *
 * 游戏内的「正常模式」使用标准构筑禁卡；「狂野模式」不使用任何禁卡。
 * 用法：node tools/fetch_banlist.js
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const SOURCE = "https://riftref.org/data/cards-catalog.zh-CN.json";
const PAGE = "https://riftref.org/zh/cards/banned/";

function norm(s) {
  return String(s || "").replace(/\s+/g, " ").trim().toLowerCase();
}

function keyOf(card, localById) {
  const l = localById.get(card.id);
  const name = (l && l.name) || card.localizedBaseName || card.name || "";
  const sub = (l && l.subtitle) || card.localizedSubtitle || "";
  return norm(name) + "|" + norm(sub);
}

(async () => {
  const res = await fetch(SOURCE, { headers: { "user-agent": "jimibound/1.0" } });
  if (!res.ok) throw new Error(`RiftRef HTTP ${res.status}`);
  const catalog = await res.json();
  const cards = catalog.cards || [];
  if (cards.length < 1000) throw new Error("RiftRef 卡表不完整：" + cards.length);

  const local = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8"));
  const localById = new Map((local.cards || []).map((c) => [c.id, c]));

  const standard = cards.filter((c) => c.bannedStandard).map((c) => c.id).sort();
  const constructed2v2 = cards.filter((c) => c.banned2v2).map((c) => c.id).sort();
  const standardNames = Array.from(new Set(
    cards.filter((c) => c.bannedStandard).map((c) => keyOf(c, localById)),
  )).sort();

  const doc = {
    source: PAGE,
    catalog: SOURCE,
    official_effective: "2026-11-23",
    checked_at: new Date().toISOString().slice(0, 10),
    generated_at: new Date().toISOString(),
    standard,
    standard_names: standardNames,
    constructed2v2,
  };
  const out = path.join(DATA, "banlist.json");
  fs.writeFileSync(out, JSON.stringify(doc, null, 2) + "\n");
  console.log(`wrote ${out}`);
  console.log(`standard=${standard.length} names=${standardNames.length} constructed2v2=${constructed2v2.length}`);
  for (const id of standard) {
    const c = localById.get(id);
    console.log(`  ${id}  ${c ? c.name + (c.subtitle ? " · " + c.subtitle : "") : ""}`);
  }
})().catch((e) => {
  console.error(e);
  process.exit(1);
});