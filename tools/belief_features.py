#!/usr/bin/env python3
"""信念特征（训练端）：与 scripts/BeliefFeatures.gd / BeliefHead.gd 逐位一致。

PPO 训练 actor 不跑 GDScript 信念前向（17ms/次，会把吞吐拖垮），改为把
公开观测 + 双方卡组发给服务端，由本模块用 numpy 计算 20 维特征，替换
global 末尾 20 维。线上推理仍由 GDScript 计算同一块（用固定 fixture 对账）。

依赖：
  data/belief/belief_set_runtime.json / .bin   —— 信念头权重（已导出）
  data/belief/card_feat_table.json             —— 卡面摘要（tools/export_card_feat_table.gd）

自测：
  .venv/Scripts/python.exe tools/belief_features.py --check path/to/fixture.json
"""
from __future__ import annotations

import json
import os
import sys

import numpy as np

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS_DIR)
BELIEF_DIR = os.path.join(ROOT, "data", "belief")
DIM = 20


class BeliefFeatures:
    def __init__(self, belief_dir: str = BELIEF_DIR):
        meta_path = os.path.join(belief_dir, "belief_set_runtime.json")
        bin_path = os.path.join(belief_dir, "belief_set_runtime.bin")
        table_path = os.path.join(belief_dir, "card_feat_table.json")
        self.active = all(os.path.exists(p) for p in (meta_path, bin_path, table_path))
        if not self.active:
            return
        with open(meta_path, encoding="utf-8") as f:
            m = json.load(f)
        self.gdim = int(m.get("global_dim", 1071))
        self.emb = int(m.get("emb", 64))
        self.ctx = int(m.get("ctx", 256))
        self.head = int(m.get("head_dim", 128))
        self.deck_dim = int(m.get("deck_dim", 16))
        self.vocab = [str(x) for x in m.get("vocab", [])]
        self.vidx = {c: i for i, c in enumerate(self.vocab)}
        self.deck_keys = [str(x) for x in m.get("deck_keys", [])]
        self.deck_idx = {k: i for i, k in enumerate(self.deck_keys)}
        self.blend_alpha = {str(k): float(v) for k, v in (m.get("blend_alpha") or {}).items()}
        self.blend_freq = {
            str(k): {str(c): float(p) for c, p in (v or {}).items()}
            for k, v in (m.get("blend_freq") or {}).items()
        }
        offs = m.get("offsets") or {}

        def off(key: str) -> int:
            v = offs.get(key)
            if isinstance(v, dict):
                return int(v.get("offset", 0))
            return 0

        w = np.fromfile(bin_path, dtype="<f4")
        self.ctx_w = w[off("ctx_w"):off("ctx_w") + self.ctx * self.gdim]
        self.ctx_w = self.ctx_w.reshape(self.ctx, self.gdim)
        self.ctx_b = w[off("ctx_b"):off("ctx_b") + self.ctx]
        self.emb_w = w[off("emb"):off("emb") + len(self.vocab) * self.emb].reshape(
            len(self.vocab), self.emb)
        self.deck_emb = w[off("deck_emb"):off("deck_emb") + len(self.deck_keys) * self.deck_dim]
        self.deck_emb = self.deck_emb.reshape(len(self.deck_keys), self.deck_dim)
        self.in_dim = self.ctx + self.deck_dim + self.emb * 2 + 1
        self.h_w1 = w[off("h_w1"):off("h_w1") + self.head * self.in_dim].reshape(
            self.head, self.in_dim)
        self.h_b1 = w[off("h_b1"):off("h_b1") + self.head]
        self.h_w2 = w[off("h_w2"):off("h_w2") + self.head]
        self.h_b2 = float(w[off("h_b2")]) if w.size > off("h_b2") else 0.0
        with open(table_path, encoding="utf-8") as f:
            table = json.load(f)
        self.card_feat = {str(k): np.asarray(v, dtype=np.float32) for k, v in table.items()}

    # ---------- 信念头前向（对齐 BeliefHead.score_deck） ----------
    def score_deck(self, g: np.ndarray, deck: list[str]) -> dict[str, float]:
        if not self.active or g.size < self.gdim:
            return {}
        dk_ids = sorted({str(c) for c in deck if str(c) in self.vidx})
        dkey = ",".join(dk_ids)
        if dkey in self.blend_alpha and self.blend_alpha[dkey] < 0.0:
            return {}
        cnt: dict[str, int] = {}
        uniq: list[str] = []
        for c in deck:
            cid = str(c)
            if cid not in self.vidx:
                continue
            if cid not in cnt:
                uniq.append(cid)
                cnt[cid] = 0
            cnt[cid] += 1
        if not uniq:
            return {}
        ctx = np.maximum(self.ctx_w @ g[: self.gdim] + self.ctx_b, 0.0)
        di = self.deck_idx.get(dkey, -1)
        deck_vec = self.deck_emb[di] if di >= 0 else np.zeros(self.deck_dim, np.float32)
        deck_ctx = np.mean([self.emb_w[self.vidx[c]] for c in uniq], axis=0)
        base_in = np.concatenate([ctx, deck_vec, deck_ctx])
        # 第一层里与候选无关的部分一次算好
        base_v = self.h_b1 + self.h_w1[:, : self.ctx + self.deck_dim + self.emb] @ base_in
        out: dict[str, float] = {}
        for cid in uniq:
            ei = self.vidx[cid]
            copies = min(3, cnt[cid]) / 3.0
            v = base_v + self.h_w1[:, self.ctx + self.deck_dim + self.emb:] @ \
                np.append(self.emb_w[ei], copies)
            v = np.maximum(v, 0.0)
            logit = self.h_b2 + float(self.h_w2 @ v)
            out[cid] = 1.0 / (1.0 + np.exp(-logit))
        if dkey in self.blend_alpha:
            a = self.blend_alpha[dkey]
            if a < 0.999:
                fm = self.blend_freq.get(dkey, {})
                out = {c: a * p + (1.0 - a) * fm.get(c, 0.0) for c, p in out.items()}
        return out

    # ---------- 20 维摘要（对齐 BeliefFeatures.summary） ----------
    def summary(self, g: np.ndarray, deck: list[str], hand_size: float) -> np.ndarray:
        out = np.zeros(DIM, np.float32)
        if not self.active:
            return out
        scores = self.score_deck(g, deck)
        if not scores:
            return out
        hs = max(1.0, float(hand_size))
        base_p = min(1.0, hs / max(1.0, float(len(deck))))
        agg = np.zeros(24, np.float64)
        cheap = 0.0
        top = 0.0
        wsum = 0.0
        uniq: dict[str, float] = {}
        for cid_v in deck:
            cid = str(cid_v)
            p = min(1.0, max(0.0, float(scores.get(cid, base_p))))
            if p > top:
                top = p
            vec = self.card_feat.get(cid)
            if vec is None:
                continue
            agg += p * vec
            if int(round(float(vec[0]) * 10.0)) <= 2:
                cheap += p
            wsum += p
            uniq[cid] = uniq.get(cid, 0.0) + p
        for i in range(6):
            out[i] = min(1.0, agg[4 + i] / hs)
        for i in range(8):
            out[6 + i] = min(1.0, agg[16 + i] / hs)
        out[14] = agg[0] / hs
        out[15] = agg[2] / hs
        out[16] = cheap / hs
        out[17] = top
        ent = 0.0
        if wsum > 0.0 and len(uniq) > 1:
            for q in uniq.values():
                qq = q / wsum
                if qq > 0.0:
                    ent -= qq * float(np.log(qq))
            ent /= float(np.log(float(len(uniq))))
        out[18] = min(1.0, max(0.0, ent))
        out[19] = 1.0
        return out


def _load_json(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main() -> int:
    if "--check" not in sys.argv:
        print("用法: belief_features.py --check fixture.json")
        return 2
    path = sys.argv[sys.argv.index("--check") + 1]
    fx = _load_json(path)
    bf = BeliefFeatures()
    if not bf.active:
        print("BELIEF_FEAT_CHECK inactive（缺权重或卡表）")
        return 3
    g = np.asarray(fx["global"], dtype=np.float32)
    deck = fx["deck"]
    hs = float(fx["hand_size"])
    got = bf.summary(g, deck, hs)
    want = np.asarray(fx["features"], dtype=np.float32)
    diff = np.abs(got - want)
    print("BELIEF_FEAT_CHECK cards=%d hand=%d max_abs=%.6g" % (len(deck), hs, float(diff.max())))
    if diff.max() > 1e-4:
        print("  got ", np.round(got, 6).tolist())
        print("  want", np.round(want, 6).tolist())
        return 1
    print("BELIEF_FEAT_CHECK PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())