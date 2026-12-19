#!/usr/bin/env node
/**
 * 把 FAQ/勘误涉及、但未进入运行时卡池的战场补进对应卡池。
 * 只追加缺失项，可重复执行。
 *   OGN 攀圣长阶 / SFD 遗忘丰碑、沉没神庙 / UNL 草丛
 * 运行时仍按 2 个战场开局；BattleSim 会按种子在这组战场中轮换一对。
 */
"use strict";

const fs = require("fs");
const path = require("path");
const ROOT = path.resolve(__dirname, "..");
const DATA = path.join(ROOT, "data");
const CARDS = JSON.parse(fs.readFileSync(path.join(DATA, "cards.json"), "utf8")).cards;

const PLAN = {
  "godot_game_data.json": ["ogn-276-298"],
  "godot_game_data_sfd.json": ["sfd-209-221", "sfd-218-221"],
  "godot_game_data_unl.json": ["unl-t03"],
};

for (const [file, ids] of Object.entries(PLAN)) {
  const p = path.join(DATA, file);
  const doc = JSON.parse(fs.readFileSync(p, "utf8"));
  if (!Array.isArray(doc.battlefields)) doc.battlefields = [];
  const have = new Set(doc.battlefields.map(x => String(x.id || x)));
  let added = 0;
  for (const id of ids) {
    if (have.has(id)) continue;
    const card = CARDS.find(c => c.id === id);
    if (!card) {
      console.warn(`skip ${id}: not in cards.json`);
      continue;
    }
    const thumb = `res://proto/thumbs/${id}.jpg`;
    doc.battlefields.push({
      id,
      name: card.name,
      description: card.description || "",
      ...(fs.existsSync(path.join(ROOT, "proto/thumbs", id + ".jpg"))
        ? { thumb } : {}),
    });
    added++;
    console.log(`${file}: + ${id} ${card.name}`);
  }
  if (added > 0) fs.writeFileSync(p, JSON.stringify(doc, null, 2) + "\n");
}
console.log("done");