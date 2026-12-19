#!/usr/bin/env python3
"""PPO 训练端：TCP 批量推理服务 + 轨迹收集 + PPO 更新（2026-11-20）。

配套 tools/ppo_actor.gd（Godot 无头 actor）。协议是小端定长帧，见 actor 头注释。

用法：
  .venv/Scripts/python.exe tools/ppo_server.py \
      --port 5560 --init data/bc/bc_model_dg.pt --out data/ppo/ppo_model.pt

  # 评估（不训练、贪心）：
  .venv/Scripts/python.exe tools/ppo_server.py --port 5560 --init data/ppo/ppo_model.pt --eval

设计（Stage 2 首版）：
  · 单进程 asyncio；每个 actor 一条长连接，逐决策同步请求。
  · 批量窗口默认 0（只合并已排队请求）：CPU 单条推理约 0.8ms，额外等窗口更慢；
    多路请求天然并发时仍会合并，GPU 推理时可调大 --batch-window-ms。
  · 奖励为终局奖励（胜负 + 比分差系数），每条轨迹是单侧视角。
  · 策略接管主阶段 + 待决（P0：响应窗/选目标/可选费用/弃牌/看顶）；
    无 options 的边缘待决仍由引擎启发式处理。
  · 更新默认在线程里跑（asyncio.to_thread），不再阻塞推理；--sync-update 回退。
  · 对手池（--pool）：自对弈局按 --pool-prob 抽冻结快照接管随机一侧，
    选池按当前胜率加权（PFSP-lite），新快照在存档时自动补池；
    池侧只推理，不进 PPO 轨迹。
  · 参考 KL（--kl-coef）：以 --init 权重为参考策略，防止长周期漂移。
"""
from __future__ import annotations

import argparse
import asyncio
import glob
import importlib.util
import json
import os
import random
import struct
import time
from collections import defaultdict, deque

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))


def _load_train_bc():
    spec = importlib.util.spec_from_file_location(
        "train_bc", os.path.join(TOOLS_DIR, "train_bc.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


BC = _load_train_bc()

# 信念特征（训练端 numpy 前向；与 scripts/BeliefFeatures.gd 对账 6e-8）。
try:
    from belief_features import BeliefFeatures
except Exception as _bf_err:  # 缺文件/依赖时退回全零，训练仍可跑
    BeliefFeatures = None
    print(f"[belief] 不可用：{_bf_err}", flush=True)

# ---- 协议常量（必须与 tools/ppo_actor.gd 一致）----
MAGIC = 0x31505053
HELLO_SIZE = 16
START_SIZE = 24
REPLY_SIZE = 16
END_SIZE = 24
HEADER_SIZE = 16
GLOBAL_FLOATS = BC.GLOBAL_DIM
# schema 2：卡面 40 维（24 语义 + 16 哈希桶）→ 单位 46、战场 48、盘面 3×1024。
HAND_FLOATS = 12 * 40
BOARD_FLOATS = 3 * (48 + 2 * 8 * 46 + 6 * 40)
# schema 2：动作维 18 + 卡面 40 = 58（原 42）。
HISTORY_FLOATS = 8 * 58
OPT_FLOATS = 32 * 58
HAND_MASK = 12
BOARD_MASK = 3 * 23
OPT_MASK = 32
DECIDE_SIZE = (HEADER_SIZE + GLOBAL_FLOATS * 4 + HAND_FLOATS * 4 + HAND_MASK
               + BOARD_FLOATS * 4 + BOARD_MASK + HISTORY_FLOATS * 4 + 4
               + OPT_FLOATS * 4 + OPT_MASK)


class PPOModel(BC.BCModel):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.value = nn.Linear(int(self.cfg["state_dim"]), 1)

    def forward_ppo(self, g, h, hm, b, bm, hist, opts, mask):
        s = self.encode(g, h, hm, b, bm, hist)
        logits = self.score_options(s, opts).masked_fill(mask == 0, -1e9)
        return logits, self.value(s).squeeze(-1)


def _parse_decide(buf: bytes) -> dict:
    if len(buf) != DECIDE_SIZE:
        raise ValueError(f"DECIDE 长度 {len(buf)} != {DECIDE_SIZE}")
    magic, = struct.unpack_from("<I", buf, 0)
    if magic != MAGIC:
        raise ValueError("bad magic")
    typ, side = buf[4], buf[5]
    if typ != 1:
        raise ValueError(f"bad type {typ}")
    gid, step = struct.unpack_from("<II", buf, 8)
    off = HEADER_SIZE

    def take(n, dtype):
        nonlocal off
        a = np.frombuffer(buf, dtype=dtype, count=n, offset=off)
        off += n * np.dtype(dtype).itemsize
        return a

    obs = {
        "global": take(GLOBAL_FLOATS, np.float32),
        "hand": take(HAND_FLOATS, np.float32),
        "hand_mask": take(HAND_MASK, np.uint8),
        "board": take(BOARD_FLOATS, np.float32),
        "board_mask": take(BOARD_MASK, np.uint8),
        "history": take(HISTORY_FLOATS, np.float32),
    }
    count, = struct.unpack_from("<I", buf, off)
    off += 4
    opts = take(OPT_FLOATS, np.float32)
    opt_mask = take(OPT_MASK, np.uint8)
    return {"side": int(side), "game_id": int(gid), "step": int(step),
            "obs": obs, "opts": np.array(opts, dtype=np.float32),
            "opt_mask": np.array(opt_mask, dtype=np.uint8),
            "count": int(count)}


def _stack_obs(items: list[dict], key: str, dtype=np.float32) -> torch.Tensor:
    arr = np.stack([it["obs"][key] for it in items]).astype(dtype, copy=False)
    # 引擎侧若因除零/未初始化产出 nan/inf，会顺着手工特征直接毒化整批梯度。
    # 这里就地清洗并保底告警，训练不至于因为单帧脏数据整体崩掉。
    if not np.isfinite(arr).all():
        print(f"[guard] non-finite obs in '{key}', sanitized batch", flush=True)
        arr = np.nan_to_num(arr, nan=0.0, posinf=0.0, neginf=0.0)
    return torch.from_numpy(np.ascontiguousarray(arr))


def _nonfinite_keys(state: dict) -> list[str]:
    """返回 state_dict 中 nan/inf 的浮点键；空列表表示健康。"""
    bad = []
    for k, v in state.items():
        if torch.is_tensor(v) and torch.is_floating_point(v):
            if not torch.isfinite(v).all():
                bad.append(k)
    return bad


def _masked_softmax(logits: torch.Tensor) -> torch.Tensor:
    return torch.softmax(logits, dim=-1)


def _adapt_state_dict(model: nn.Module, state: dict) -> dict:
    """旧 checkpoint → 当前 GLOBAL_DIM：第一层右侧补零。

    观测分块：0..31 基础，32..47 卡组身份，48..111 v2 公开信息，112.. v3 公共知识。
    旧权重只用前缀维，补零后行为完全不变，新维位从 0 开始学。
    pool 里的旧快照也走这条路径。
    """
    target = model.state_dict()
    # schema 门（2026-11-25）：schema 2 把卡面从 24 拉到 40，hand/board/act 的一层宽度
    # 全变了。除 global 之外没有「补零即可等价」的性质（偏移会错位），所以形状不符
    # 时直接失败，而不是把垃圾权重训下去。
    for k, v in state.items():
        t = target.get(k)
        if t is None or not hasattr(v, "shape"):
            continue
        if tuple(v.shape) != tuple(t.shape) and k != "g.0.weight":
            raise SystemExit(
                f"checkpoint 与当前观测 schema 不兼容：{k} {tuple(v.shape)} ≠ {tuple(t.shape)}；"
                "schema 2（CARD_DIM=40）需要重训，不能复用 schema 1 权重")
    out = {}
    for k, v in state.items():
        t = target.get(k)
        if t is not None and hasattr(v, "shape") and tuple(v.shape) != tuple(t.shape):
            if k == "g.0.weight" and v.dim() == 2 and v.shape[0] == t.shape[0]:
                if v.shape[1] < t.shape[1]:
                    pad = t.shape[1] - v.shape[1]
                    v = torch.cat([v, torch.zeros(v.shape[0], pad,
                                                  dtype=v.dtype, device=v.device)], dim=1)
                else:
                    v = v[:, :t.shape[1]]
        out[k] = v
    return out


class Server:
    def __init__(self, args):
        self.args = args
        self.device = torch.device(args.device)
        self.train_device = torch.device(args.train_device)
        # 信念特征：训练端需要双方卡组（DECKS 帧），按模型是否用满 1091 维决定。
        self.belief = BeliefFeatures() if BeliefFeatures is not None else None
        self.belief_mode = str(getattr(args, "belief_features", "auto"))
        if self.belief is not None and getattr(self.belief, "active", False):
            print(f"[belief] features ready mode={self.belief_mode}", flush=True)
        else:
            print("[belief] features unavailable (runtime/card table missing)", flush=True)
        self.model = self._build_model(args.init)
        self.model.eval()
        # 推理解码用小模型逐条前向（CPU 批量 1 最快）；更新放在 GPU。
        self.train_model = None
        if not args.eval:
            self.train_model = self._build_model(args.init)
            self.train_model.to(self.train_device)
            self.train_model.train()
            self.train_model.load_state_dict(
                {k: v.to(self.train_device) for k, v in self.model.state_dict().items()})
        self.ref_model = None
        if args.kl_coef > 0.0:
            self.ref_model = self._build_model(args.init).to(self.train_device)
            self.ref_model.eval()
            for p in self.ref_model.parameters():
                p.requires_grad_(False)
        # 对手池（PFSP-lite）：冻结快照，只负责陪练，不进入梯度更新。
        self.pool_entries: list[dict] = []
        self.pool_seen: set[str] = set()
        self.pool_games = 0
        self.pool_wins = 0
        self._refresh_pool()
        params = (self.train_model if self.train_model is not None else self.model).parameters()
        self.opt = torch.optim.AdamW(params, lr=args.lr,
                                     weight_decay=args.weight_decay)
        self.queue: asyncio.Queue = asyncio.Queue()
        self.episodes = deque()
        self.pending_decisions = 0
        self.episode_count = 0
        self.total_decisions = 0
        self.update_count = 0
        self.started = time.time()
        self.lat_us = 0.0
        self.lat_n = 0
        self.last_batch = 0
        self.infer_us = 0.0
        self.infer_n = 0
        self.amend_count = 0
        self.drop_count = 0
        self.nonfinite_infer = 0
        self.skipped_steps = 0
        self.rolled_back = 0

    def _belief_wanted(self, raw_g) -> bool:
        if self.belief_mode == "1":
            return True
        if self.belief_mode == "0":
            return False
        return (raw_g is not None and getattr(raw_g, "dim", lambda: 0)() == 2
                and int(raw_g.shape[1]) > int(getattr(BC, "BASE_GLOBAL_DIM", 1071)))

    def _build_model(self, path: str) -> PPOModel:
        if path and os.path.exists(path):
            ckpt = torch.load(path, map_location="cpu", weights_only=False)
            cfg = ckpt.get("cfg") or {}
            model = PPOModel(**cfg)
            model._belief_features = self._belief_wanted(
                (ckpt.get("model") or {}).get("g.0.weight"))
            state = _adapt_state_dict(model, ckpt["model"])
            missing, unexpected = model.load_state_dict(state, strict=False)
            print(f"init from {path} cfg={cfg} missing={list(missing)} "
                  f"unexpected={list(unexpected)}", flush=True)
            # 断点恢复时如果拿到的是已 NaN 的快照，继续训练只会全盘产出垃圾决策，
            # 直接拒绝启动比静默污染更安全。
            bad = _nonfinite_keys(model.state_dict())
            if bad:
                raise SystemExit(
                    f"init checkpoint {path} has non-finite weights: {bad[:5]} "
                    f"({len(bad)} keys). Use an earlier healthy snapshot.")
        elif path and not getattr(self.args, "allow_random_init", False):
            # 旧 checkpoint 已按计划删除，INIT 写错路径时若静默随机初始化，
            # 会白白烧掉整段训练。默认直接失败，确需随机初始化加 --allow-random-init。
            raise SystemExit(f"init checkpoint not found: {path} "
                             f"(use --allow-random-init to start from scratch)")
        else:
            model = PPOModel(state_dim=self.args.state_dim,
                             board_dim=self.args.board_dim,
                             score_hidden=self.args.score_hidden,
                             act_dim=self.args.act_dim)
            model._belief_features = self.belief_mode == "1"
            print(f"init random (cfg={model.cfg})", flush=True)
        return model.to(self.device)

    def _refresh_pool(self):
        """--pool 支持逗号分隔的路径或 glob；新出现的快照自动补进池子。"""
        if not self.args.pool:
            return
        paths: list[str] = []
        for part in self.args.pool.split(","):
            part = part.strip()
            if not part:
                continue
            hits = sorted(glob.glob(part)) if any(c in part for c in "*?[") else [part]
            paths.extend(hits)
        skip = {os.path.abspath(self.args.init), os.path.abspath(self.args.out)}
        added = 0
        for p in paths:
            ap = os.path.abspath(p)
            if not os.path.exists(ap) or ap in self.pool_seen or ap in skip:
                continue
            self.pool_seen.add(ap)
            try:
                ckpt = torch.load(ap, map_location="cpu", weights_only=False)
                m = PPOModel(**(ckpt.get("cfg") or {}))
                m._belief_features = self._belief_wanted(
                    (ckpt.get("model") or {}).get("g.0.weight"))
                m.load_state_dict(_adapt_state_dict(m, ckpt["model"]), strict=False)
                m.to(self.device).eval()
            except Exception as e:
                print(f"[pool] skip {p}: {e}", flush=True)
                continue
            self.pool_entries.append(
                {"path": p, "model": m, "wins": 0, "games": 0, "wr": 0.0})
            added += 1
        if added:
            print(f"[pool] +{added} opponents (total {len(self.pool_entries)}): "
                  + ", ".join(os.path.basename(e["path"]) for e in self.pool_entries),
                  flush=True)

    def _pick_pool(self, policy_sides: set[int]):
        """自对弈局中按 PFSP-lite 权重挑一个冻结对手；返回 (pool_side, entry)。"""
        if not self.pool_entries or policy_sides != {0, 1}:
            return -1, None
        if random.random() >= self.args.pool_prob:
            return -1, None
        # 对当前策略越强的对手权重越高：(1 - 当前胜率)^2，至少保留 5% 探索。
        weights = [max(0.05, (1.0 - e["wr"]) ** 2) for e in self.pool_entries]
        entry = random.choices(self.pool_entries, weights=weights, k=1)[0]
        # --pool-side=0|1：强制冻结对手坐该侧。配合 actor 的 --first=0，
        # 让策略固定练「后手」（pool side0 = 先手）或「先手」。
        if self.args.pool_side in (0, 1):
            side = int(self.args.pool_side)
            if side in policy_sides:
                return side, entry
            return -1, None
        return random.randint(0, 1), entry

    # ---------------- 推理批量服务 ----------------
    async def infer_loop(self):
        while True:
            first = await self.queue.get()
            batch = [first]
            # 先吃掉已经排队的请求（多个 actor 天然并发），不额外等待。
            await self._drain(batch)
            # 可选窗口：用 sleep(0) 自旋，不要用 wait_for 定时器——Windows 上
            # asyncio 的亚毫秒级定时器会把每次决策额外拖慢 ~12ms。
            if self.args.batch_window_ms > 0:
                deadline = time.monotonic() + self.args.batch_window_ms / 1000.0
                while len(batch) < self.args.max_batch:
                    await self._drain(batch)
                    if len(batch) >= self.args.max_batch:
                        break
                    if time.monotonic() >= deadline:
                        break
                    await asyncio.sleep(0)
            self.last_batch = len(batch)
            try:
                await self._infer_batch(batch)
            except Exception as e:  # 单批失败不要拖垮整个服务
                for it in batch:
                    if not it["future"].done():
                        it["future"].set_exception(e)

    async def _drain(self, batch: list[dict]):
        while len(batch) < self.args.max_batch:
            try:
                batch.append(self.queue.get_nowait())
            except asyncio.QueueEmpty:
                break

    async def _infer_batch(self, batch: list[dict]):
        t0 = time.monotonic()
        # 通常整批同一个模型；对手池局会混入冻结快照，按模型分组前向。
        groups: dict[int, tuple] = {}
        for it in batch:
            m = it.get("model") or self.model
            groups.setdefault(id(m), (m, []))[1].append(it)
        for model, items in groups.values():
            g = _stack_obs(items, "global")
            h = _stack_obs(items, "hand")
            hm = _stack_obs(items, "hand_mask", np.uint8).float()
            b = _stack_obs(items, "board")
            bm = _stack_obs(items, "board_mask", np.uint8).float()
            hist = _stack_obs(items, "history")
            opts = torch.from_numpy(np.stack([it["opts"] for it in items]))
            mask = torch.from_numpy(np.stack([it["opt_mask"] for it in items])).float()
            with torch.no_grad():
                logits, value = model.forward_ppo(
                    g.to(self.device), h.to(self.device), hm.to(self.device),
                    b.to(self.device), bm.to(self.device), hist.to(self.device),
                    opts.to(self.device), mask.to(self.device))
                # 兜底：权重若被外部污染，至少不让服务整体不可用（否则所有 actor
                # 都会被 "probability tensor contains inf/nan" 打掉连接）。
                if not torch.isfinite(logits).all() or not torch.isfinite(value).all():
                    self.nonfinite_infer += 1
                    if self.nonfinite_infer <= 5 or self.nonfinite_infer % 1000 == 0:
                        print(f"[guard] non-finite model output sanitized "
                              f"(n={self.nonfinite_infer})", flush=True)
                    logits = torch.nan_to_num(logits, nan=0.0, posinf=0.0, neginf=-1e4)
                    value = torch.nan_to_num(value, nan=0.0, posinf=0.0, neginf=0.0)
                logp = F.log_softmax(logits, dim=-1)
                if self.args.eval or self.args.greedy:
                    action = logits.argmax(dim=-1)
                else:
                    probs = _masked_softmax(logits)
                    action = torch.multinomial(probs, 1).squeeze(-1)
                chosen_logp = logp.gather(1, action.unsqueeze(-1)).squeeze(-1)
            for i, (it, a, lp, v) in enumerate(zip(
                    items, action.tolist(), chosen_logp.tolist(), value.tolist())):
                # 保存决策当时的 masked logits：AMEND 只换下标时可直接重算 logp，
                # 不需要用（可能已被更新线程替换的）当前权重再前向一次。
                it["logits"] = logits[i].detach().cpu().numpy()
                if not it["future"].done():
                    it["future"].set_result((int(a), float(lp), float(v)))
        self.infer_us += (time.monotonic() - t0) * 1e6
        self.infer_n += 1

    # ---------------- 连接处理 ----------------
    async def handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
        peer = writer.get_extra_info("peername")
        print(f"[conn] {peer} opened", flush=True)
        episode = defaultdict(list)
        policy_sides = {0, 1}
        game_id = -1
        first_side = -1
        decks = None
        pool_side = -1
        pool_entry = None
        try:
            while True:
                head = await reader.readexactly(HEADER_SIZE)
                magic, = struct.unpack_from("<I", head, 0)
                if magic != MAGIC:
                    raise ValueError("bad magic")
                typ = head[4]
                if typ == 0:  # HELLO（16B，无回复）
                    continue
                if typ == 3:  # START（24B）
                    rest = await reader.readexactly(START_SIZE - HEADER_SIZE)
                    frame = head + rest
                    gid, = struct.unpack_from("<I", frame, 8)
                    sides = frame[20]
                    game_id = gid
                    policy_sides = {s for s in (0, 1) if sides & (1 << s)}
                    # byte 21 = 1/2 → side0/side1 先手；0 = 旧 actor/未知。
                    fb = int(frame[21]) if len(frame) > 21 else 0
                    first_side = fb - 1 if fb in (1, 2) else -1
                    episode.clear()
                    pool_side, pool_entry = self._pick_pool(policy_sides)
                    continue
                if typ == 4:  # END（24B）
                    rest = await reader.readexactly(END_SIZE - HEADER_SIZE)
                    frame = head + rest
                    winner = struct.unpack_from("<b", frame, 12)[0]
                    s0, s1 = struct.unpack_from("<hh", frame, 14)
                    self._finish_episode(episode, policy_sides, winner, s0, s1,
                                         pool_side, pool_entry, first_side)
                    episode.clear()
                    pool_side, pool_entry = -1, None
                    continue
                if typ == 5:  # AMEND（16B，无回复）：守卫改写后同步实际动作下标
                    a_side = int(head[5])
                    a_act, = struct.unpack_from("<H", head, 6)
                    a_gid, a_step = struct.unpack_from("<II", head, 8)
                    self._amend(episode, a_side, a_gid, a_step, a_act)
                    continue
                if typ == 6:  # DROP（16B，无回复）：这条轨迹作废，不进梯度
                    a_side = int(head[5])
                    a_gid, a_step = struct.unpack_from("<II", head, 8)
                    self._drop(episode, a_side, a_gid, a_step)
                    continue
                if typ == 7:  # DECKS（16B 头 + JSON [deck0, deck1]）
                    n, = struct.unpack_from("<I", head, 8)
                    payload = await reader.readexactly(n)
                    try:
                        decks = json.loads(payload.decode("utf-8"))
                    except Exception as e:
                        print(f"[decks] parse error: {e}", flush=True)
                        decks = None
                    continue
                if typ != 1:
                    raise ValueError(f"unknown type {typ}")
                body = await reader.readexactly(DECIDE_SIZE - HEADER_SIZE)
                t_recv = time.monotonic()
                buf = head + body
                item = _parse_decide(buf)
                if pool_entry is not None and item["side"] == pool_side:
                    item["model"] = pool_entry["model"]
                # 信念特征：模型用满 1091 维时，用双方卡组在服务端算 20 维后验摘要，
                # 覆盖 actor 送来的末尾 20 位（actor 不算，避免 17ms/次拖垮吞吐）。
                m_for_belief = item.get("model", self.model)
                if (self.belief is not None and getattr(self.belief, "active", False)
                        and getattr(m_for_belief, "_belief_features", False)
                        and decks is not None):
                    opp = 1 - int(item["side"])
                    deck = decks[opp] if opp < len(decks) else []
                    # _parse_decide 的 obs 是只读视图；global 需要可写副本。
                    g = np.array(item["obs"]["global"], dtype=np.float32, copy=True)
                    hs = round(float(g[9]) * 12.0)
                    feats = self.belief.summary(g, deck, hs)
                    if os.getenv("BELIEF_SERVER_DEBUG") == "1" and self.total_decisions < 3:
                        print(f"[belief] side={item['side']} opp_hand={hs} "
                              f"deck={len(deck)} feat={np.round(feats, 4).tolist()}",
                              flush=True)
                    g[-20:] = feats
                    item["obs"]["global"] = g
                fut = asyncio.get_running_loop().create_future()
                item["future"] = fut
                await self.queue.put(item)
                action, logp, value = await fut
                writer.write(struct.pack("<IBBHff", MAGIC, 2, 0, action, logp, value))
                await writer.drain()
                self.lat_us += (time.monotonic() - t_recv) * 1e6
                self.lat_n += 1
                if self.lat_n % 100 == 0:
                    print(f"[lat] avg={self.lat_us/self.lat_n/1000:.2f}ms "
                          f"infer={self.infer_us/self.infer_n/1000:.2f}ms "
                          f"n={self.lat_n} last_batch={self.last_batch} "
                          f"amend={self.amend_count} drop={self.drop_count}", flush=True)
                if not self.args.eval and item["side"] != pool_side:
                    rec = {
                        "side": item["side"],
                        "game_id": int(item["game_id"]),
                        "step": int(item["step"]),
                        "obs": {k: v.copy() for k, v in item["obs"].items()},
                        "opts": item["opts"],
                        "opt_mask": item["opt_mask"],
                        "logits": item.get("logits"),
                        "action": action,
                        "logp": logp,
                        "value": value,
                    }
                    if self.args.shape_score or self.args.shape_control:
                        g = item["obs"]["global"]
                        # global[1]/[2] = 我/对手分数 ÷8；[16]/[17] = 我/对手控制战场数 ÷3。
                        score_pts = (float(g[1]) - float(g[2])) * 8.0
                        ctl_n = (float(g[16]) - float(g[17])) * 3.0
                        rec["phi_ctl_n"] = ctl_n
                        rec["phi"] = (self.args.shape_score * score_pts
                                      + self.args.shape_control * ctl_n)
                    episode[item["side"]].append(rec)
        except asyncio.IncompleteReadError:
            pass
        except Exception as e:
            print(f"[conn] {peer} error: {e}", flush=True)
        finally:
            writer.close()
            try:
                await writer.wait_closed()
            except Exception:
                pass
            print(f"[conn] {peer} closed", flush=True)

    def _drop(self, episode, side: int, gid: int, step: int):
        """作废该侧最后一条轨迹记录（actor 侧动作与 logp 无法对齐时用）。"""
        traj = episode.get(side)
        if not traj:
            return
        rec = traj[-1]
        if int(rec.get("step", -1)) != step or int(rec.get("game_id", -1)) != gid:
            return
        traj.pop()
        self.drop_count += 1

    def _amend(self, episode, side: int, gid: int, step: int, action: int):
        """守卫改写动作后，把上一条轨迹的 action/logp 换成实际执行的那一项。

        只允许改成原选项集里 mask=1 的下标；logits 用决策当时保存的 masked
        logits 重算 logp，保证与采样时的策略一致（不受并发更新影响）。
        """
        traj = episode.get(side)
        if not traj:
            return
        rec = traj[-1]
        if int(rec.get("step", -1)) != step or int(rec.get("game_id", -1)) != gid:
            return
        mask = rec.get("opt_mask")
        if mask is None or action < 0 or action >= len(mask) or int(mask[action]) != 1:
            return
        logits = rec.get("logits")
        if logits is None:
            return
        x = np.asarray(logits, dtype=np.float64)
        m = float(x.max())
        logp = float(x[action] - (m + np.log(np.exp(x - m).sum())))
        rec["action"] = int(action)
        rec["logp"] = logp
        self.amend_count += 1

    def _finish_episode(self, episode, policy_sides, winner, s0, s1,
                        pool_side=-1, pool_entry=None, first_side=-1):
        if self.args.eval:
            return
        if pool_entry is not None and pool_side in (0, 1):
            train_side = 1 - pool_side
            won = winner == train_side
            self.pool_games += 1
            if won:
                self.pool_wins += 1
            pool_entry["games"] += 1
            if won:
                pool_entry["wins"] += 1
            pool_entry["wr"] = pool_entry["wins"] / max(1, pool_entry["games"])
        decisions = sum(len(v) for v in episode.values())
        self.pending_decisions += decisions
        self.total_decisions += decisions
        self.episode_count += 1
        for side, traj in episode.items():
            if not traj:
                continue
            if winner == side:
                r = 1.0
            elif winner == -1:
                r = 0.0
            else:
                r = -1.0
            my, other = (s0, s1) if side == 0 else (s1, s0)
            r += self.args.score_coef * (my - other)
            # 座位标签：0=先手，1=后手（旧的/未知 actor 为 -1）。优势归一化按座位分组，
            # 避免先手局天生更高的回报把后手样本整体压成负优势。
            seat = 0 if side == first_side else 1 if first_side in (0, 1) else -1
            for t in traj:
                t["seat"] = seat
            if os.environ.get("SEAT_DEBUG") == "1":
                print(f"[seat] side={side} first={first_side} seat={seat} "
                      f"steps={len(traj)}", flush=True)
            if self.args.shape_score or self.args.shape_control:
                n = len(traj)
                phis = [float(t.get("phi", 0.0)) for t in traj]
                last_ctl_n = float(traj[-1].get("phi_ctl_n", 0.0))
                phi_term = (self.args.shape_score * (my - other)
                            + self.args.shape_control * last_ctl_n)
                gamma = self.args.gamma
                for i, t in enumerate(traj):
                    nxt = phis[i + 1] if i + 1 < n else phi_term
                    t["shape"] = gamma * nxt - phis[i]
            self.episodes.append({"traj": traj, "terminal": r, "seat": seat})

    # ---------------- PPO 更新 ----------------
    async def train_loop(self):
        if self.args.eval:
            return
        while True:
            await asyncio.sleep(0.25)
            if self.pending_decisions < self.args.rollout_decisions:
                continue
            batch = list(self.episodes)
            if not batch:
                continue
            self.episodes.clear()
            self.pending_decisions = 0
            # 更新放到线程：GPU/CPU 更新期间事件循环继续给 actor 推理，不再阻塞。
            # --sync-update 可退回旧行为（调试 / 排障用）。
            t_upd = time.monotonic()
            if self.args.sync_update:
                stats = self._update(batch)
            else:
                stats = await asyncio.to_thread(self._update, batch)
            if stats["n"] > 0:
                self._commit_update(stats, len(batch), time.monotonic() - t_upd)

    def _update(self, episodes: list[dict]):
        entries = []
        for ep in episodes:
            traj = ep["traj"]
            n = len(traj)
            adv = np.zeros(n, dtype=np.float32)
            ret = np.zeros(n, dtype=np.float32)
            gae = 0.0
            vals = [t["value"] for t in traj]
            for i in range(n - 1, -1, -1):
                next_v = 0.0 if i == n - 1 else vals[i + 1]
                shape_r = float(traj[i].get("shape", 0.0))
                delta = (ep["terminal"] if i == n - 1 else 0.0) + shape_r \
                    + self.args.gamma * next_v - vals[i]
                gae = delta + self.args.gamma * self.args.lam * gae
                adv[i] = gae
                ret[i] = gae + vals[i]
            for t, a, r in zip(traj, adv, ret):
                t["adv"] = float(a)
                t["ret"] = float(r)
                entries.extend([t])
        # 脏样本（logp/value 非有限）直接丢弃：它们会让 ratio 溢出成 inf，
        # 一次 minibatch 就足以把权重写成 nan。
        n_raw = len(entries)
        entries = [e for e in entries
                   if np.isfinite(e.get("logp", 0.0)) and np.isfinite(e.get("value", 0.0))]
        if len(entries) != n_raw:
            print(f"[guard] dropped {n_raw - len(entries)} non-finite samples", flush=True)
        entries = [e for e in entries if np.isfinite(e["adv"])]
        # 记录卫生（2026-11-26）：实测存在 old_logp = -24…-204 的样本——动作不可能是
        # 这条策略采出来的（logp 低于 -20 意味着概率 e^-20），多半来自守卫改写/回退路径
        # 与 logp 写回不同步。这类样本的 ratio 没有意义，却能在 adv<0 时把 minibatch
        # 均值顶到 1e5，直接劫持梯度。宁可不训，也不让它们进梯度。
        _floor = float(self.args.logp_floor)
        if _floor < 0:
            _n0 = len(entries)
            entries = [e for e in entries if float(e["logp"]) > _floor]
            _drop = _n0 - len(entries)
            if _drop:
                print(f"[guard] dropped {_drop}/{_n0} samples with logp <= {_floor:g} "
                      f"(action/logp mismatch)", flush=True)
            stats_ldrop = _drop
        else:
            stats_ldrop = 0
        if not entries:
            return {"n": 0, "m": 1, "episodes": len(episodes), "pg": 0.0, "v": 0.0,
                    "ent": 0.0, "kl": 0.0, "akl": 0.0, "rmax": 0.0, "rbig": 0,
                    "lsamp": 0.0, "ldropped": stats_ldrop, "skip": 0, "done": 0,
                    "early": 0, "early_epoch": -1}
        adv_all = np.array([e["adv"] for e in entries], dtype=np.float32)
        # 按座位分组归一化：先手局的期望回报天然更高，全局标准化会让后手样本
        # 整体偏负；分组后两组各以自己的均值为基线，后手动作的学习信号不被淹没。
        seats = np.array([int(e.get("seat", -1)) for e in entries], dtype=np.int32)
        for seat in np.unique(seats):
            idx = np.where(seats == seat)[0]
            a = adv_all[idx]
            if a.size > 1:
                a = (a - a.mean()) / (a.std() + 1e-8)
            else:
                a = a - a.mean()
            adv_all[idx] = a
        # 标准化后仍可能有极端值（value 崩坏时 std 极小会放大），再硬裁剪一道。
        adv_all = np.clip(adv_all, -self.args.adv_clip, self.args.adv_clip)
        for e, a in zip(entries, adv_all):
            e["adv"] = float(a)
        data = self._entries_to_tensors(entries)
        n = len(entries)
        bs = self.args.minibatch
        stats = defaultdict(float)
        stats["ldropped"] = stats_ldrop
        model = self.train_model
        model.train()
        # 近似 KL（Schulman 估计）：用 rollout 时的 old logp 对比当前策略，不需要 ref 模型。
        # 这是「本次更新把策略推了多远」的唯一廉价度量；旧口径 kl 依赖 --kl-coef>0 才建
        # ref_model，默认恒为 0.0000，等于没有护栏（2026-11-26 实测 #67 pg=135427：
        # 对数比被钳到 ±20 后 ratio 仍可达 4.8e8）。
        akl_before = 0.0
        if self.args.target_kl > 0:
            with torch.no_grad():
                for s0 in range(0, n, 4096):
                    sl = slice(s0, min(n, s0 + 4096))
                    logs0, _ = model.forward_ppo(*(data[k][sl] for k in
                                                   ("g", "h", "hm", "b", "bm", "hist", "opts", "mask")))
                    lp0 = F.log_softmax(logs0, dim=-1).gather(
                        1, data["action"][sl].unsqueeze(-1)).squeeze(-1)
                    akl_before += float((data["logp"][sl] - lp0).mean()) * (sl.stop - sl.start)
            akl_before /= max(1, n)
            # 断点恢复 / 池快照错位时，整批可能已远离 rollout 策略；这种批次直接丢弃，
            # 比让它把权重推一大步安全得多。
            if akl_before > self.args.target_kl * 4:
                print(f"[guard] skip batch: approx_kl={akl_before:.4f} > "
                      f"{self.args.target_kl * 4:.4f} (policy drifted from rollout)", flush=True)
                model.eval()
                return {"n": n, "m": 0, "episodes": len(episodes), "pg": 0.0, "v": 0.0,
                        "ent": 0.0, "kl": 0.0, "akl": akl_before, "skip": n,
                        "done": 0, "early": 0}
        early_epoch = -1
        for ep_i in range(self.args.ppo_epochs):
            perm = np.random.permutation(n)
            for start in range(0, n, bs):
                idx = torch.from_numpy(perm[start:start + bs].astype(np.int64))
                logs, v = model.forward_ppo(*(data[k][idx] for k in
                                              ("g", "h", "hm", "b", "bm", "hist", "opts", "mask")))
                logp = F.log_softmax(logs, dim=-1)
                new_logp = logp.gather(1, data["action"][idx].unsqueeze(-1)).squeeze(-1)
                # 先钳 log 差再 exp：直接 exp 在策略某一支概率塌到 1e-30 时会溢出 inf，
                # 随后 min 里出现 nan，整次更新的梯度就废了。#427 pg=21 → #428 NaN 即此路径。
                ratio = torch.exp(torch.clamp(new_logp - data["logp"][idx], -20.0, 20.0))
                adv = data["adv"][idx]
                pg1 = ratio * adv
                pg2 = torch.clamp(ratio, 1 - self.args.clip, 1 + self.args.clip) * adv
                sur = torch.min(pg1, pg2)
                # dual-clip（Ye et al. 2020）：adv<0 且 ratio 爆炸时，min() 那一支没有上界——
                # 单个样本 ratio=1e7 / adv=-5 就让 512 的 minibatch 均值冲到 1e5
                # （2026-11-26 实测 #50 pg=105145.7，一夜 14 次尖峰逼得看门狗重启）。
                # 用 c·adv 兜底后 |pg_loss| ≤ c·adv_clip，梯度方向不再被 1–2 个样本劫持。
                if self.args.dual_clip > 0:
                    sur = torch.where(adv < 0, torch.max(sur, adv * self.args.dual_clip), sur)
                pg_loss = -sur.mean()
                v_loss = 0.5 * ((v - data["ret"][idx]) ** 2).mean()
                probs = torch.softmax(logs, dim=-1)
                ent = -(probs * logp).sum(-1).mean()
                loss = pg_loss + self.args.vf_coef * v_loss - self.args.ent_coef * ent
                if self.ref_model is not None and self.args.kl_coef > 0:
                    with torch.no_grad():
                        ref_logits, _ = self.ref_model.forward_ppo(*(data[k][idx] for k in
                                                                     ("g", "h", "hm", "b", "bm", "hist", "opts", "mask")))
                        ref_logp = F.log_softmax(ref_logits, dim=-1)
                    kl = (torch.exp(ref_logp) * (ref_logp - logp)).sum(-1).mean()
                    loss = loss + self.args.kl_coef * kl
                    stats["kl"] += float(kl.item())
                self.opt.zero_grad(set_to_none=True)
                loss.backward()
                gn = nn.utils.clip_grad_norm_(model.parameters(), self.args.grad_clip)
                grads_ok = True
                for p in model.parameters():
                    if p.grad is not None and not torch.isfinite(p.grad).all():
                        grads_ok = False
                        break
                # clip_grad_norm_ 对已是 nan/inf 的梯度无效（会原样保留），
                # 所以必须显式拦下这一步，宁可少一个 minibatch 也不写坏权重。
                if not grads_ok or not bool(torch.isfinite(loss)) or not bool(torch.isfinite(gn)):
                    stats["skip"] += 1
                    self.skipped_steps += 1
                    self.opt.zero_grad(set_to_none=True)
                    continue
                self.opt.step()
                stats["done"] += 1
                stats["pg"] += float(pg_loss.item())
                stats["v"] += float(v_loss.item())
                stats["ent"] += float(ent.item())
                stats["akl"] += float((data["logp"][idx] - new_logp).mean().item())
                # 抽样层诊断：均值 akl 对离群样本毫无感觉（单样本 KL≈16 除以 8192 只剩 0.002），
                # 但离群样本的 ratio 可以直接决定整个 minibatch 的梯度方向。所以单独记 rmax。
                rm = float(ratio.max().item())
                if rm > stats["rmax"]:
                    stats["rmax"] = rm
                stats["lsamp"] += float(new_logp.shape[0])
                if self.args.ratio_alarm > 0 and rm > self.args.ratio_alarm:
                    stats["rbig"] += 1
                    if stats["rbig"] <= 3:
                        srt = torch.argsort(ratio, descending=True)[:3]
                        _rk = torch.argsort(logs, dim=-1, descending=True)
                        print(f"[ratio] minibatch {int(stats['rbig'])}: "
                              + " | ".join(
                                  f"ratio={float(ratio[i]):.3g} old={float(data['logp'][idx][i]):.2f} "
                                  f"new={float(new_logp[i]):.2f} adv={float(adv[i]):.2f} "
                                  f"nmask={int(data['mask'][idx][i].sum())} "
                                  f"rank={int((_rk[i] == data['action'][idx][i]).nonzero()[0][0])}"
                                  for i in srt), flush=True)
                # KL early-stop：本批已走过的 minibatch 平均近似 KL 超阈值就收手，
                # 不再把后几个 epoch 继续推远（PPO 的标准做法，替代拉不动的 lr 手调）。
                if (self.args.target_kl > 0 and
                        stats["akl"] / max(1, int(stats["done"]))
                        > self.args.target_kl):
                    early_epoch = ep_i
                    break
            if early_epoch >= 0:
                break
        model.eval()
        # 只返回统计；权重同步 / 日志 / 存档留给事件循环线程，
        # 避免更新线程与推理线程同时碰 self.model。
        return {"n": n, "m": max(1, int(stats["done"])), "episodes": len(episodes),
                "pg": stats["pg"], "v": stats["v"], "ent": stats["ent"],
                "kl": stats["kl"], "akl": stats["akl"], "skip": int(stats["skip"]),
                "rmax": stats["rmax"], "rbig": int(stats["rbig"]),
                "lsamp": stats["lsamp"], "ldropped": int(stats["ldropped"]),
                "done": int(stats["done"]), "early": 1 if early_epoch >= 0 else 0,
                "early_epoch": early_epoch}

    def _commit_update(self, stats: dict, n_episodes: int, wall: float):
        """事件循环里执行的收尾：同步权重回推理模型、打印、存档。"""
        if int(stats.get("done", 0)) == 0:
            print(f"[guard] update #{self.update_count + 1} skipped entirely "
                  f"(all {int(stats.get('skip', 0))} minibatches non-finite)", flush=True)
            return
        state = self.train_model.state_dict()
        bad = _nonfinite_keys(state)
        if bad:
            # 绝不把 nan 权重推到推理模型上：一次提交就会让所有 actor 报
            # "probability tensor contains inf/nan" 并空转（2026-11-25 #428）。
            self.rolled_back += 1
            print(f"[guard] update #{self.update_count + 1} produced non-finite weights "
                  f"({len(bad)} keys, e.g. {bad[:3]}); rolled back, not saved "
                  f"(rollbacks={self.rolled_back})", flush=True)
            self.train_model.load_state_dict(
                {k: v.to(self.train_device) for k, v in self.model.state_dict().items()})
            self.train_model.eval()
            return
        self.model.load_state_dict(
            {k: v.to(self.device) for k, v in state.items()})
        self.model.eval()
        self.update_count += 1
        m = max(1, int(stats["m"]))
        pool_wr = self.pool_wins / max(1, self.pool_games)
        kl = stats["kl"] / m if self.ref_model is not None else 0.0
        print(f"PPO update #{self.update_count} episodes={n_episodes} steps={stats['n']} "
              f"total={self.total_decisions} "
              f"pg={stats['pg']/m:.4f} v={stats['v']/m:.4f} ent={stats['ent']/m:.4f} "
              f"kl={kl:.4f} akl={stats.get('akl', 0.0)/m:.4f}"
              f"{'' if not stats.get('early') else ' early@' + str(int(stats.get('early_epoch', -1)) + 1)}"
              f" skip={int(stats.get('skip', 0))} "
              f"rmax={stats.get('rmax', 0.0):.3g} rbig={int(stats.get('rbig', 0))} "
              f"ldrop={int(stats.get('ldropped', 0))} "
              f"pool_games={self.pool_games} pool_wr={pool_wr:.3f} "
              f"elapsed={time.time()-self.started:.0f}s", flush=True)
        print(f"[update] wall={wall:.1f}s", flush=True)
        self.save()

    def _entries_to_tensors(self, entries):
        def col(key, dtype=np.float32):
            return torch.from_numpy(np.stack([e["obs"][key] for e in entries]).astype(dtype, copy=False))
        return {
            "g": col("global").to(self.train_device),
            "h": col("hand").to(self.train_device),
            "hm": col("hand_mask", np.uint8).float().to(self.train_device),
            "b": col("board").to(self.train_device),
            "bm": col("board_mask", np.uint8).float().to(self.train_device),
            "hist": col("history").to(self.train_device),
            "opts": torch.from_numpy(np.stack([e["opts"] for e in entries])).to(self.train_device),
            "mask": torch.from_numpy(np.stack([e["opt_mask"] for e in entries])).float().to(self.train_device),
            "action": torch.tensor([e["action"] for e in entries], dtype=torch.long, device=self.train_device),
            "logp": torch.tensor([e["logp"] for e in entries], dtype=torch.float32, device=self.train_device),
            "adv": torch.tensor([e["adv"] for e in entries], dtype=torch.float32, device=self.train_device),
            "ret": torch.tensor([e["ret"] for e in entries], dtype=torch.float32, device=self.train_device),
        }

    def save(self):
        """原子写：先写同目录 .tmp 再 os.replace，断电/崩溃不会留半截 checkpoint。

        tmp 必须与目标同目录（同盘 rename 才是原子操作）。
        """
        os.makedirs(os.path.dirname(self.args.out) or ".", exist_ok=True)
        state = self.model.state_dict()
        bad = _nonfinite_keys(state)
        if bad:
            # 坏权重绝不落盘：否则下一次断点恢复会直接从 nan 开始，整段训练报废。
            print(f"[guard] refuse to save non-finite checkpoint {self.args.out} "
                  f"({len(bad)} keys, e.g. {bad[:3]})", flush=True)
            return
        payload = {"model": state, "cfg": self.model.cfg,
                   "update": self.update_count, "steps": self.total_decisions}
        tmp_path = self.args.out + ".tmp"
        torch.save(payload, tmp_path)
        os.replace(tmp_path, self.args.out)
        if self.args.snapshot_every > 0 and self.update_count % self.args.snapshot_every == 0:
            stem, ext = os.path.splitext(self.args.out)
            snap = f"{stem}_u{self.update_count}{ext or '.pt'}"
            snap_tmp = snap + ".tmp"
            torch.save(payload, snap_tmp)
            os.replace(snap_tmp, snap)
            print(f"snapshot {snap}", flush=True)
            self._refresh_pool()
        print(f"saved {self.args.out}", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=5560)
    ap.add_argument("--init", default="data/bc/bc_model_dg.pt")
    ap.add_argument("--allow-random-init", action="store_true",
                    help="--init 不存在时允许随机初始化（默认直接报错，防止路径写错白练）")
    ap.add_argument("--out", default="data/ppo/ppo_model.pt")
    ap.add_argument("--device", default="cpu",
                    help="推理设备：CPU 小模型逐条前向最快（实测 ~1.7ms/决策）")
    ap.add_argument("--train-device", default="cuda" if torch.cuda.is_available() else "cpu",
                    help="PPO 更新设备：GPU 上单次更新只需 1–2s")
    ap.add_argument("--state-dim", type=int, default=384)
    ap.add_argument("--board-dim", type=int, default=384)
    ap.add_argument("--score-hidden", type=int, default=192)
    ap.add_argument("--act-dim", type=int, default=64)
    ap.add_argument("--eval", action="store_true", help="只推理不训练（贪心）")
    ap.add_argument("--greedy", action="store_true")
    ap.add_argument("--sync-update", action="store_true",
                    help="更新在事件循环里同步执行（旧行为；默认放到线程，不再阻塞推理）")
    ap.add_argument("--batch-window-ms", type=float, default=0.0,
                    help="额外等待合批的窗口（ms）；0=只合并已排队请求"
                         "（CPU 单条推理约 0.8ms，等窗口反而更慢）")
    ap.add_argument("--max-batch", type=int, default=64)
    ap.add_argument("--rollout-decisions", type=int, default=8192)
    ap.add_argument("--ppo-epochs", type=int, default=4)
    ap.add_argument("--minibatch", type=int, default=512)
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--gamma", type=float, default=0.99)
    ap.add_argument("--lam", type=float, default=0.95)
    ap.add_argument("--clip", type=float, default=0.2)
    ap.add_argument("--vf-coef", type=float, default=0.5)
    ap.add_argument("--ent-coef", type=float, default=0.01)
    ap.add_argument("--kl-coef", type=float, default=0.0)
    ap.add_argument("--dual-clip", type=float, default=3.0,
                    help="负优势时的 surrogate 下界系数 c（c·adv 兜底，0=关闭）。"
                         "防止单个大 ratio 样本劫持 minibatch 梯度")
    ap.add_argument("--logp-floor", type=float, default=-20.0,
                    help="丢弃 old logp 低于该值的样本（动作/logp 错位的记录）；<0 生效，0=关闭")
    ap.add_argument("--ratio-alarm", type=float, default=100.0,
                    help="ratio 超过该值的样本计数并打印诊断（0=不打印）")
    ap.add_argument("--target-kl", type=float, default=0.02,
                    help="近似 KL 早停阈值（对 rollout 策略）。0=关闭；"
                         "单批起始 KL > 4×该值时整批丢弃")
    ap.add_argument("--pool", default="",
                    help="对手池：逗号分隔的 .pt 路径或 glob；自对弈局按 PFSP-lite 抽冻结快照陪练")
    ap.add_argument("--pool-prob", type=float, default=0.5,
                    help="自对弈局启用对手池的概率（0=关闭）")
    ap.add_argument("--pool-seed", type=int, default=0,
                    help="对手池抽样种子；0=每次运行随机")
    ap.add_argument("--pool-side", type=int, default=-1,
                    help="强制冻结对手坐 0/1 侧（-1=随机）；配合 --first=0 专练后手")
    ap.add_argument("--grad-clip", type=float, default=0.5)
    # 标准化后的 advantage 硬上限：value 崩坏时 std 极小会把 adv 放大到几十，
    # #427 pg=21 就是这类尖峰，随后一次更新写成 nan。
    ap.add_argument("--adv-clip", type=float, default=5.0)
    ap.add_argument("--weight-decay", type=float, default=1e-4)
    ap.add_argument("--score-coef", type=float, default=0.05)
    ap.add_argument("--belief-features", default="auto", choices=["auto", "0", "1"],
                    help="信念特征：auto=按 checkpoint 是否用满 1091 维；1=强制开启（新训练）")
    # 势函数塑形（2026-12-04）：把终局才有的稀疏信号提前到每次决策。
    # Φ = shape_score * (分差) + shape_control * (控制战场数差)，
    # 每步奖励 r_t = γΦ(s_{t+1}) - Φ(s_t)，理论上不改变最优策略。
    # 后手短板的核心是「据守一边不打/不抢控制」，控制项给翻控制/被翻控制即时反馈。
    ap.add_argument("--shape-score", type=float, default=0.0)
    ap.add_argument("--shape-control", type=float, default=0.0)
    ap.add_argument("--torch-threads", type=int, default=1,
                    help="小模型推理用 1 线程，避免与多个 Godot actor 抢核")
    ap.add_argument("--snapshot-every", type=int, default=0,
                    help="每 N 次更新额外保存一个带步数后缀的快照（0=关闭）")
    args = ap.parse_args()
    torch.set_num_threads(max(1, args.torch_threads))
    if args.pool_seed:
        random.seed(args.pool_seed)

    server = Server(args)

    async def run():
        srv = await asyncio.start_server(server.handle, args.host, args.port)
        print(f"PPO server listening {args.host}:{args.port} "
              f"infer={args.device} train={args.train_device} "
              f"eval={args.eval} decide_bytes={DECIDE_SIZE}", flush=True)
        tasks = [asyncio.create_task(server.infer_loop()),
                 asyncio.create_task(server.train_loop())]
        async with srv:
            await srv.serve_forever()

    try:
        asyncio.run(run())
    except KeyboardInterrupt:
        print("server stopped", flush=True)


if __name__ == "__main__":
    main()