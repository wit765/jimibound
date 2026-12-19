"""用官方三局胜率曲线反向试探本地启发式胜率模型的权重。

只读 reports/_baseline/*_converted.json（RiftatlasReplay 转换后的本机数据），
不改任何游戏代码。输出候选权重及其 MAE / 方向一致率 / 变化符号一致率，
供决定 P0 判据如何改。

特征（side0 视角）：
  sd  比分差
  md  场面战力差（双方场上单位牌面战力之和之差）
  rd  未横置符文差
  hd  手牌数差
  bf  战场控制代理：双方在各战场单位的「战力优势场数」之差
"""
import json, glob, math, itertools

# 官方曲线（blue/side0-nefertari, ZG/HZ 的 blue 是 Nicholas=side1）
OFFICIAL = {
    "9H3TS": {
        # side0=nefertari=官方蓝方
        "o": {2: 61, 3: 71, 4: 79, 5: 80, 6: 79, 7: 53, 8: 52, 9: 92, 10: 99},
        "flip": False,
    },
    "HZ5A2": {
        # 官方 blue=Nicholas=side1；本地 side0=Slygo → 官方值 = 100-side0
        "o": {2: 40, 3: 28, 4: 51, 5: 49, 6: 42, 7: 39, 8: 26, 9: 41, 10: 41, 11: 53, 12: 88, 13: 91, 14: 99},
        "flip": True,
    },
    "ZGHTD": {
        "o": {3: 53, 4: 78, 5: 83, 6: 78, 7: 69, 8: 77, 9: 79, 10: 83, 11: 72, 12: 80, 13: 58, 14: 85, 15: 95},
        "flip": True,
    },
}

CARD_MIGHT = {}
try:
    cards = json.load(open("data/cards.json", encoding="utf-8"))
    for c in cards.get("cards", []):
        CARD_MIGHT[str(c.get("id", ""))] = int(c.get("might", 0) or 0)
except Exception:
    pass


def unit_might(u):
    cid = str(u.get("cid", ""))
    base = CARD_MIGHT.get(cid, int((u.get("card", {}) or {}).get("might", 0) or 0))
    return base + int(u.get("buff_s", 0) or 0) + int(u.get("gain", 0) or 0)


def features_of(st, next_actor):
    ps = st.get("ps", [])
    sc = [int((ps[i] or {}).get("score", 0)) for i in (0, 1)]
    might = [0, 0]
    bf_might = {}
    for u in st.get("units", []):
        s = int(u.get("side", 0))
        loc = str(u.get("loc", "base"))
        m = max(0, unit_might(u))
        might[s] += m
        if loc.startswith("bf"):
            bf_might.setdefault(loc, [0, 0])[s] += m
    runes = [int((ps[i] or {}).get("mana", 0)) for i in (0, 1)]
    hands = [len((ps[i] or {}).get("hand", [])) for i in (0, 1)]
    # 战场控制代理：每个 bf 上战力高的一方算控制 1 场
    ctrl = [0, 0]
    for loc, mm in bf_might.items():
        if mm[0] > mm[1]:
            ctrl[0] += 1
        elif mm[1] > mm[0]:
            ctrl[1] += 1
    return {
        "sd": float(sc[0] - sc[1]),
        "md": float(might[0] - might[1]),
        "rd": float(runes[0] - runes[1]),
        "hd": float(hands[0] - hands[1]),
        "bf": float(ctrl[0] - ctrl[1]),
        "turn": int(st.get("turn", 0)),
        "next": next_actor,
    }


def load_features():
    out = {}
    for path in sorted(glob.glob("reports/_baseline/*_converted.json")):
        key = next(k for k in OFFICIAL if k in path)
        d = json.load(open(path, encoding="utf-8"))
        snaps = d["snapshots"]
        # 每回合取最后一个 snapshot 的 state
        by_turn = {}
        for s in snaps:
            t = int(s.get("turn", 0))
            by_turn[t] = s
        feats = {}
        turns_sorted = sorted(by_turn.keys())
        for i, t in enumerate(turns_sorted):
            s = by_turn[t]
            st = s["state"]
            actor = int(s.get("side", 0))
            nxt = 1 - actor
            f = features_of(st, nxt)
            f["turn"] = t
            f["actor"] = actor
            feats[t] = f
        out[key] = feats
    return out


def sigmoid(z):
    if z > 30:
        return 1.0
    if z < -30:
        return 0.0
    return 1.0 / (1.0 + math.exp(-z))


def predict(f, w):
    z = (w["sd"] * f["sd"] + w["md"] * f["md"] + w["rd"] * f["rd"]
         + w["hd"] * f["hd"] + w["bf"] * f["bf"]
         + (w["act"] if f["next"] == 0 else -w["act"]))
    if max(abs(f["sd"]), 0) >= 5 and f["sd"] != 0:
        z += w["lead"] * f["sd"] * (max(abs(f["sd"]), 0) - 4)
    return sigmoid(z)


def score(w, feats):
    errs, dir_ok, sign_ok, total_dir, total_sign = [], 0, 0, 0, 0
    sig_rev = []
    for key, cfg in OFFICIAL.items():
        o = cfg["o"]
        fmap = feats[key]
        ks = sorted(set(o) & set(fmap.keys()))
        vals = []
        for t in ks:
            p0 = predict(fmap[t], w)
            pv = p0 if not cfg["flip"] else 1.0 - p0
            vals.append((t, int(round(pv * 100)), o[t]))
        for t, pv, ov in vals:
            errs.append(abs(pv - ov))
            if (pv >= 50) == (ov >= 50):
                dir_ok += 1
            total_dir += 1
        for (t0, pv0, ov0), (t1, pv1, ov1) in zip(vals, vals[1:]):
            if t1 != t0 + 1:
                continue
            od = ov1 - ov0
            ld = pv1 - pv0
            if od == 0 or ld == 0:
                continue
            total_sign += 1
            if (od > 0) == (ld > 0):
                sign_ok += 1
            else:
                sig_rev.append((key, t1, od, ld))
    return {
        "mae": sum(errs) / len(errs),
        "dir": f"{dir_ok}/{total_dir}",
        "sign": f"{sign_ok}/{total_sign}",
        "sign_rate": sign_ok / total_sign if total_sign else 0,
        "rev": sig_rev,
    }


def random_search(feats, n=4000):
    import random
    random.seed(42)
    best = None
    for _ in range(n):
        w = {
            "sd": random.uniform(0.05, 0.6),
            "md": random.uniform(0.0, 0.25),
            "rd": random.uniform(0.0, 0.35),
            "hd": random.uniform(0.0, 0.2),
            "bf": random.uniform(0.0, 0.5),
            "act": random.uniform(0.0, 0.15),
            "lead": random.uniform(-0.1, 0.9),
        }
        s = score(w, feats)
        if best is None or s["mae"] < best[0]["mae"]:
            best = (s, w)
    return best


if __name__ == "__main__":
    feats = load_features()
    # 现行权重
    cur = {"sd": 0.45, "md": 0.075, "rd": 0.16, "hd": 0.065, "bf": 0.0, "act": 0.06, "lead": 0.85}
    print("现行权重:", score(cur, feats))
    # 关掉极端 lead 放大
    cur2 = dict(cur, lead=0.0)
    print("去掉 lead 放大:", score(cur2, feats))
    best = random_search(feats)
    print("\n最优 MAE:", round(best[0]["mae"], 2), "方向", best[0]["dir"], "符号", best[0]["sign"])
    print("权重:", {k: round(v, 4) for k, v in best[1].items()})
    print("判反回合(前12):", best[0]["rev"][:12])
    # 输出各局逐回合对比
    for key, cfg in OFFICIAL.items():
        print("\n===", key)
        for t in sorted(set(cfg["o"]) & set(feats[key].keys())):
            pv = predict(feats[key][t], best[1])
            if cfg["flip"]:
                pv = 1 - pv
            print(f"  T{t:<2} 官方{cfg['o'][t]:>3}%  试探{int(round(pv*100)):>3}%  "
                  f"f={ {k: round(feats[key][t][k],1) for k in ('sd','md','rd','hd','bf')} }")
