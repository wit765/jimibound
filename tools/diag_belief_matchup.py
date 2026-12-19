#!/usr/bin/env python3
"""诊断：对手手牌分布是否随「我方卡组」变化（2026-12-08 夜）。

山隐在聚合频率先验下只有 0.21，但在单个对位分片里能到 0.6。这里按
(opp_deck, actor) 拆频率，验证「对位条件化」能否救回山隐。
"""
from __future__ import annotations

import glob
import sys
from collections import Counter, defaultdict

sys.path.insert(0, "tools")
from train_belief import load_rows, split_rows

TARGET = "标准 · 山隐之焰"


def main() -> None:
    rows = load_rows(sorted(glob.glob("data/belief/shards_std_20261208/*.jsonl.gz")), 250000)
    rows = [r for r in rows if r.get("opp_hand") and r.get("opp_deck") == TARGET]
    tr, va = split_rows(rows)
    print(f"target rows={len(rows)} train={len(tr)} val={len(va)}", flush=True)

    # 全局频率
    cnt = Counter()
    for r in tr:
        for c in set(r["opp_hand"]):
            cnt[c] += 1
    top = [c for c, _ in cnt.most_common(5)]

    # 对位频率
    by_actor: dict[str, Counter] = defaultdict(Counter)
    n_actor: Counter = Counter()
    for r in tr:
        a = str(r.get("actor", ""))
        n_actor[a] += 1
        for c in set(r["opp_hand"]):
            by_actor[a][c] += 1

    def recall(rows, tops):
        hit = tot = 0
        for r in rows:
            t = set(r["opp_hand"])
            a = str(r.get("actor", ""))
            k = tops.get(a, top)
            hit += len(t & set(k))
            tot += len(t)
        return hit / max(1, tot)

    global_tops = {a: top for a in n_actor}
    actor_tops = {a: [c for c, _ in by_actor[a].most_common(5)] for a in by_actor}
    print(f"global_freq_recall={recall(va, global_tops):.3f}")
    print(f"matchup_freq_recall={recall(va, actor_tops):.3f}")
    for a in sorted(n_actor):
        sub = [r for r in va if str(r.get("actor", "")) == a]
        if not sub:
            continue
        print(f"  actor={a} n={len(sub)} global={recall(sub, global_tops):.3f} "
              f"matchup={recall(sub, actor_tops):.3f}")


if __name__ == "__main__":
    main()