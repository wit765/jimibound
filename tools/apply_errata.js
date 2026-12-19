#!/usr/bin/env node
/**
 * 把 data/errata.json（riftref.org/zh/errata 官方中文勘误汇总）覆盖到卡牌数据。
 *
 * 目标：
 *   - data/cards.json                    主数据（后续 build_*.py 的输入）
 *   - data/godot_game_data*.json         运行时卡池（desc 字段）
 *
 * 只在 id 命中时覆盖文本；不动费用/战力/关键词等数值。可重复执行。
 * 用法：node tools/apply_errata.js [--check]
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const ERRATA = JSON.parse(fs.readFileSync(path.join(DATA, "errata.json"), "utf8"));
const CARDS_PATH = path.join(DATA, "cards.json");
const CARDS_DOC = JSON.parse(fs.readFileSync(CARDS_PATH, "utf8"));

/** 官方勘误用中文「战力」/「横置」；运行时数据用 [S] / [T]。 */
function normalize(text) {
  return String(text || "")
    .replace(/\[M\]/g, "[S]")
    // 数值战力：2战力 → 2[S]；不高于3战力 → 不高于3[S]
    .replace(/(\d+)\s*战力/g, "$1[S]")
    // 战力+3 / 战力 -2 → [S]+3 / [S]-2
    .replace(/战力\s*([+\-])\s*(\d+)/g, "[S]$1$2")
    // +战力 / -战力（如「等同于我战力的+战力加成」）
    .replace(/([+\-])\s*战力/g, "$1[S]")
    .replace(/横置/g, "[T]")
    .replace(/[ \t]+/g, " ")
    .replace(/ *\n */g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

/**
 * 同一张卡常有多个印刷编号（如 SFD-116 与 SFD-233、VEN-086 与 VEN-181，
 * 以及跨系列重印如 OGN-121 / SFD-230 提莫），运行时卡池按其中一个编号入库。
 * 勘误按官方编号给出，因此以「卡名 + 副标题」把同卡归组；无副标题的通用卡
 * 退回「系列 + 卡名」，避免同名战场/指示物跨系列误套。
 */
function cardKey(c) {
  const set = String(c.set_id || c.set || "").toLowerCase();
  const name = String(c.name || "").replace(/\s+/g, "");
  const sub = String(c.subtitle || "").replace(/\s+/g, "");
  return sub !== "" ? name + "|" + sub : set + "|" + name;
}

const checkOnly = process.argv.includes("--check");

/** 同一张卡在多个系列勘误里出现时，取「最新系列」的条目。
 *  系列/勘误更新时间：OGN 2025-10 < SFD 2026-01 < UNL 2026-04 < VEN 2026-07 < RAD 2026-10；
 *  core 为跨系列通用勘误，优先级最高。 */
const SET_RANK = { ogn: 1, sfd: 2, unl: 3, ven: 4, rad: 5, core: 6 };
function setRank(e) {
  return SET_RANK[String(e.set || "").toLowerCase()] || 0;
}
function latestEntry(list) {
  let best = null;
  for (const e of list) {
    if (!best || setRank(e) >= setRank(best)) best = e;
  }
  return best;
}

const cardsById = new Map((CARDS_DOC.cards || []).map(c => [c.id, c]));
const errataByKey = new Map();
for (const e of ERRATA.entries) {
  const self = cardsById.get(e.id);
  if (!self) continue;
  const k = cardKey(self);
  if (!errataByKey.has(k)) errataByKey.set(k, []);
  errataByKey.get(k).push(e);
}

function pickErrata(card) {
  const exact = ERRATA.entries.filter(e => e.id === card.id);
  if (exact.length > 0) return latestEntry(exact);
  // 跨系列重印：精确编号不在勘误里，用「卡名+副标题」归组。
  return latestEntry(errataByKey.get(cardKey(card)) || []);
}

function applyToCard(card) {
  const e = pickErrata(card);
  if (!e) return false;
  const text = normalize(e.new_text);
  if (!text) return false;
  const cur = card.desc !== undefined ? card.desc
    : (card.description !== undefined ? card.description : undefined);
  if (cur === text) return false;
  if (checkOnly) return true;
  if (Object.prototype.hasOwnProperty.call(card, "desc")) card.desc = text;
  if (Object.prototype.hasOwnProperty.call(card, "description")) card.description = text;
  if (!Object.prototype.hasOwnProperty.call(card, "desc") &&
      !Object.prototype.hasOwnProperty.call(card, "description")) card.description = text;
  if (Object.prototype.hasOwnProperty.call(card, "description_source")) {
    card.description_source = "official_errata:" + e.id;
  }
  return true;
}
let touched = 0;
const report = [];

// 1) 主数据
for (const c of CARDS_DOC.cards || []) {
  if (applyToCard(c)) {
    touched++;
    report.push(c.id + " " + c.name);
  }
}
if (!checkOnly) fs.writeFileSync(CARDS_PATH, JSON.stringify(CARDS_DOC, null, 2) + "\n");

// 2) 运行时卡池
const gameFiles = fs.readdirSync(DATA).filter(f => /^godot_game_data.*\.json$/.test(f));
for (const f of gameFiles) {
  const p = path.join(DATA, f);
  const doc = JSON.parse(fs.readFileSync(p, "utf8"));
  let n = 0;
  for (const c of doc.cards || []) {
    if (applyToCard(c)) n++;
  }
  if (n > 0) {
    touched += n;
    report.push(`  ${f}: ${n} 张`);
    if (!checkOnly) fs.writeFileSync(p, JSON.stringify(doc, null, 2) + "\n");
  }
}

console.log((checkOnly ? "[check] " : "") + "errata entries: " + ERRATA.entries.length);
console.log(report.join("\n"));
console.log("changed card records: " + touched);