#!/usr/bin/env python3
"""批量生成 RAD 9 传奇变体卡池。

每个变体用该传奇的两色领域身份构建 39 张主牌 + 12 张符文，
并按 --bf-offset 错开战场选取，使 10 张战场都能在游戏里出现。

输出文件名与 scripts/CardDB.gd 的 POOLS key 一一对应：
    godot_game_data_rad_L1.json .. L9.json

用法：
    python tools/build_rad_all_legends.py [--seed 20261110]
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILDER = ROOT / "tools" / "build_rad_data.py"
DATA = ROOT / "data"

# (传奇卡 id, 传奇名, CardDB.POOLS 里的 pool key)
LEGENDS = [
    ("rad-168-167", "时间刺客", "RAD·时间刺客"),
    ("rad-169-167", "爆破鬼才", "RAD·爆破鬼才"),
    ("rad-170-167", "铁铠冥魂", "RAD·铁铠冥魂"),
    ("rad-171-167", "发条魔灵", "RAD·发条魔灵"),
    ("rad-172-167", "纳祖芒荣耀", "RAD·纳祖芒荣耀"),
    ("rad-173-167", "放逐之刃", "RAD·放逐之刃"),
    ("rad-174-167", "星籁歌姬", "RAD·星籁歌姬"),
    ("rad-175-167", "痛苦之拥", "RAD·痛苦之拥"),
    ("rad-176-167", "德玛西亚皇子", "RAD·德玛西亚皇子"),
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=20261110)
    args = ap.parse_args()

    index = []
    for i, (lid, name, pool_key) in enumerate(LEGENDS, start=1):
        out = DATA / ("godot_game_data_rad_L%d.json" % i)
        cmd = [sys.executable, str(BUILDER), "--legend", lid,
               "--bf-offset", str(i - 1), "--seed", str(args.seed),
               "--out", str(out)]
        r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8")
        if r.returncode != 0:
            print("生成失败 %s(%s):\n%s\n%s" % (name, lid, r.stdout, r.stderr))
            return 1
        data = json.loads(out.read_text(encoding="utf-8"))
        meta = data["meta"]
        # 回写 UI 可读的标签（pool_btn 显示 pool key，hint 用 set_name）
        meta["legend_name"] = name
        meta["pool_label"] = pool_key
        meta["legend_variant"] = i
        out.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")

        cards = data["cards"]
        legal_ids = {c["id"] for c in cards if c.get("legal")}
        bfs = [b["name"] for b in data["battlefields"]]
        assert len(data["deck"]) == 39, "%s 主牌不是 39 张" % name
        assert len(data["rune_deck"]) == 12, "%s 符文不是 12 张" % name
        assert data["legend"]["id"] == lid, "%s 传奇 id 不符" % name
        assert len(bfs) == 2, "%s 战场不是 2 张" % name
        index.append({
            "file": out.name, "pool_key": pool_key, "legend_id": lid,
            "legend_name": name, "identity": meta["domain_identity"],
            "legal_cards": len(legal_ids), "battlefields": bfs,
            "legal_ids": sorted(legal_ids),
        })
        print("L%d %-8s %-16s 合法 %3d 张 | 战场 %s" % (
            i, name, "/".join(meta["domain_identity"]), len(legal_ids), " + ".join(bfs)))

    # 并集覆盖：所有可打出卡是否至少被一个传奇身份接纳
    all_playable = {c["id"] for c in json.loads(
        (DATA / "godot_game_data_rad.json").read_text(encoding="utf-8"))["cards"]}
    union = set()
    for row in index:
        union |= set(row["legal_ids"])
    missing = sorted(all_playable - union)
    (DATA / "rad_legend_pools.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=2), encoding="utf-8")
    print("\n9 传奇并集可编组 %d / %d 张；仍不可编组 %d 张" % (
        len(union & all_playable), len(all_playable), len(missing)))
    if missing:
        print("  未被覆盖:", missing[:20])
    print("索引输出: data/rad_legend_pools.json")
    return 0 if not missing else 2


if __name__ == "__main__":
    raise SystemExit(main())
