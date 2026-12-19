#!/usr/bin/env python3
"""低开销 AI 训练监控（纯标准库，2026-11-25）。

设计目标：监控本身不能影响训练。
  · 只做日志「增量 tail」：每次只读文件新增的字节，不重读全文、不解析大 JSON；
  · 首轮最多回看 256KB，13MB 的 campaign_server.log 启动也不卡；
  · 权重/指标目录每 10 秒才扫一次，进程列表/Godot/网络一律不碰；
  · 单线程、无第三方依赖，1 秒刷新实测 CPU 约 1–2% 单核、内存约 15MB。

用法：
  .venv/Scripts/python.exe tools/train_monitor.py            # 终端面板，1s 刷新
  .venv/Scripts/python.exe tools/train_monitor.py --once     # 打一张快照退出
  .venv/Scripts/python.exe tools/train_monitor.py --json     # 单次 JSON（脚本/手机集成）
  .venv/Scripts/python.exe tools/train_monitor.py --json --watch --interval 1   # NDJSON 流
  .venv/Scripts/python.exe tools/train_monitor.py --compact  # 单行状态条
  .venv/Scripts/python.exe tools/train_monitor.py --tk       # 无边框置顶悬浮窗
  .venv/Scripts/python.exe tools/train_monitor.py --selftest # 解析器自检
  bash tools/train_monitor.sh                                # Git Bash 包装
  bash tools/train_monitor_gui.sh                             # 悬浮窗包装

默认自动找 data/ppo_std、data/ppo 下最新的 campaign.log；
手工起的 ppo_server 可以用 --server-log 指定重定向日志。

监控内容：
  · PPO：wave / 更新数 / 决策数 / 更新速率 / 决策吞吐 / pg·v·ent·kl /
    固定锚点胜率（anchor_log.tsv）/ 延迟 / batch / amend / 最新权重；
  · BC：最新 *_metrics.json 的 epoch、val_loss、val_top1、best（每 epoch 落盘）。
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import re
import subprocess
import sys
import threading
import time
from collections import deque
from datetime import datetime, timedelta

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
try:
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import train_ctl as _ctl
except Exception:  # 控制模块缺失时只做监控
    _ctl = None


def _is_paused(kind: str | None = None) -> bool:
    return bool(_ctl and _ctl.is_paused(kind))

ANSI = {
    "reset": "\x1b[0m", "dim": "\x1b[2m", "bold": "\x1b[1m",
    "green": "\x1b[32m", "yellow": "\x1b[33m", "red": "\x1b[31m",
    "cyan": "\x1b[36m", "gray": "\x1b[90m",
}

RE_START = re.compile(
    r"=== campaign start (?P<start>\S+ \S+) max=(?P<max>\d+)s"
    r"(?: waves=(?P<waves>\d+))? init=(?P<init>\S+) out=(?P<out>\S+)")
RE_END = re.compile(r"=== campaign end (\S+ \S+) waves=(\d+)")
RE_WAVE = re.compile(r"--- wave (\d+) (start|done) (\d{2}:\d{2}:\d{2})(?: updates=(\d+))?")
RE_ANCHOR = re.compile(r"--- anchor (\S+) wr=([\d.]+) best=([\d.]+)")
RE_BEST = re.compile(r"=== best checkpoint (\S+) wr=([\d.]+) -> (\S+)")
RE_EVAL = re.compile(r"EVAL_PPO .*policy_winrate=([\d.]+).*wall=([\d.]+)s")
RE_UPDATE = re.compile(
    r"PPO update #(?P<upd>\d+) episodes=(?P<ep>\d+) steps=(?P<steps>\d+)"
    r"(?: total=(?P<total>\d+))? pg=(?P<pg>[-\d.]+) v=(?P<v>[-\d.]+) "
    r"ent=(?P<ent>[-\d.]+) kl=(?P<kl>[-\d.]+) pool_games=(?P<pgames>\d+) "
    r"pool_wr=(?P<pwr>[\d.]+) elapsed=(?P<elapsed>\d+)s")
RE_LAT = re.compile(
    r"\[lat\] avg=([\d.]+)ms infer=([\d.]+)ms n=(\d+) last_batch=(\d+)"
    r"(?: amend=(\d+))?")
RE_WALL = re.compile(r"\[update\] wall=([\d.]+)s")
RE_SAVED = re.compile(r"^saved (\S+)")
RE_SNAPSHOT = re.compile(r"^snapshot (\S+)")
RE_INIT = re.compile(r"^init from (\S+) cfg=.*")
RE_LISTEN = re.compile(r"PPO server listening .*infer=(\S+) train=(\S+) eval=(\S+)")
RE_ACTOR = re.compile(
    r"PPO_ACTOR done .*games=(\d+) wins=(\d+):(\d+) draws=(\d+) "
    r"avg_decisions=([\d.]+) policy_ms=([\d.]+)(?: amend=(\d+) amend_miss=(\d+))?")


def _num(v) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return 0.0


def fmt_age(sec: float) -> str:
    if sec < 0:
        return "?"
    if sec < 90:
        return f"{int(sec)}s"
    if sec < 5400:
        return f"{int(sec // 60)}m"
    if sec < 172800:
        return f"{sec / 3600:.1f}h"
    return f"{sec / 86400:.1f}d"


def fmt_dur(sec: float) -> str:
    if sec is None or sec < 0:
        return "?"
    sec = int(sec)
    d, rem = divmod(sec, 86400)
    h, rem = divmod(rem, 3600)
    m, s = divmod(rem, 60)
    if d:
        return f"{d}d {h:02d}:{m:02d}:{s:02d}"
    return f"{h:02d}:{m:02d}:{s:02d}"


def fmt_bar(ratio: float, width: int = 20) -> str:
    n = max(0, min(width, int(round(ratio * width))))
    return "█" * n + "░" * (width - n)


def fmt_num(n: float) -> str:
    if n >= 1e9:
        return f"{n / 1e9:.2f}B"
    if n >= 1e6:
        return f"{n / 1e6:.2f}M"
    if n >= 1e3:
        return f"{n / 1e3:.1f}k"
    return f"{int(n)}"


def _mtime(path: str) -> float:
    try:
        return os.path.getmtime(path)
    except OSError:
        return 0.0


class Tail:
    """只读新增字节的日志 tail；保留最后一条完整行之外的部分到下次。"""

    def __init__(self, path: str, tail_bytes: int = 262144):
        self.path = path
        self.tail_bytes = max(4096, int(tail_bytes))
        self.pos: int | None = None

    def poll(self) -> list[str]:
        try:
            size = os.path.getsize(self.path)
        except OSError:
            return []
        if size <= 0:
            return []
        skip_first = False
        if self.pos is None:
            # 首轮只回看尾部，避免 13MB 日志整份解析。
            self.pos = max(0, size - self.tail_bytes)
            skip_first = self.pos > 0
        elif size < self.pos:
            self.pos = 0          # 文件被截断（新一轮 campaign）
        if size - self.pos > self.tail_bytes:
            # 监控被挂起/休眠很久：只补最后一段，别一次解析几 MB。
            self.pos = size - self.tail_bytes
            skip_first = True
        if size <= self.pos:
            return []
        with open(self.path, "rb") as f:
            f.seek(self.pos)
            data = f.read(size - self.pos)
        # 只消费到最后一个换行，避免把写了一半的行当完整行。
        nl = data.rfind(b"\n")
        if nl < 0:
            return []
        consumed = data[: nl + 1]
        self.pos += len(consumed)
        lines = consumed.decode("utf-8", "replace").splitlines()
        if skip_first and lines:
            lines = lines[1:]
        return lines


class State:
    def __init__(self):
        self.run_dir = ""
        self.campaign_log = ""
        self.server_log = ""
        self.started_at: float = 0.0
        self.started_text = ""
        self.max_seconds = 0
        self.waves_planned = 0
        self.init_path = ""
        self.out_path = ""
        self.ended = False
        self.ended_at = 0.0
        self.waves_done = 0
        self.wave_current = 0
        self.last_wave = 0
        self.wave_started_at = 0.0
        self.wave_seconds: list[float] = []
        self.updates = 0
        self.episodes = 0
        self.steps = 0          # 本次 update 的步数（服务端 stats['n']）
        self.steps_total = 0    # 累计决策（新日志有 total=；旧日志用 n/估算）
        self.steps_exact = False
        self.pg = 0.0
        self.v = 0.0
        self.ent = 0.0
        self.kl = 0.0
        self.pool_games = 0
        self.pool_wr = 0.0
        self.elapsed = 0
        self.update_wall = 0.0
        self.lat_avg = 0.0
        self.lat_infer = 0.0
        self.lat_n = 0
        self.last_batch = 0
        self.amends = 0
        self.best_wr = 0.0
        self.best_tag = ""
        self.last_eval_wr = 0.0
        self.last_eval_wall = 0.0
        self.last_anchor_text = ""
        self.last_saved = ""
        self.infer_device = ""
        self.train_device = ""
        self.last_error = ""
        self.samples: deque = deque(maxlen=240)   # (wall, updates, steps)
        self.last_actor: dict = {}
        self.last_activity = 0.0
        
    # ---- 日志解析 ----
    def feed_campaign(self, line: str) -> None:
        m = RE_START.search(line)
        if m:
            self.started_text = m.group("start")
            try:
                self.started_at = datetime.strptime(
                    m.group("start"), "%Y-%m-%d %H:%M:%S").timestamp()
            except ValueError:
                self.started_at = time.time()
            self.max_seconds = int(m.group("max"))
            self.waves_planned = int(m.group("waves") or 0)
            self.init_path = m.group("init")
            self.out_path = m.group("out")
            self.ended = False
            self.ended_at = 0.0
            self.waves_done = 0
            self.wave_current = 0
            self.last_wave = 0
            self.wave_seconds.clear()
            return
        m = RE_END.search(line)
        if m:
            self.ended = True
            try:
                self.ended_at = datetime.strptime(
                    m.group(1), "%Y-%m-%d %H:%M:%S").timestamp()
            except ValueError:
                self.ended_at = time.time()
            return
        m = RE_WAVE.search(line)
        if m:
            n = int(m.group(1))
            when = self._today(m.group(3))
            if m.group(2) == "start":
                self.wave_current = n
                self.wave_started_at = when
            else:
                self.last_wave = n
                self.waves_done = max(self.waves_done, n)
                if self.wave_started_at > 0 and when > self.wave_started_at:
                    self.wave_seconds.append(when - self.wave_started_at)
                    if len(self.wave_seconds) > 50:
                        self.wave_seconds.pop(0)
                self.wave_current = 0
            return
        m = RE_ANCHOR.search(line)
        if m:
            tag, wr, best = m.group(1), _num(m.group(2)), _num(m.group(3))
            self.last_anchor_text = f"{tag} {wr * 100:.1f}%"
            self.last_eval_wr = wr
            if best >= self.best_wr:
                self.best_wr = best
            return
        m = RE_EVAL.search(line)
        if m:
            self.last_eval_wr = _num(m.group(1))
            self.last_eval_wall = _num(m.group(2))
            return
        m = RE_BEST.search(line)
        if m:
            self.best_wr = _num(m.group(2))
            self.best_tag = os.path.basename(m.group(1))
            return

    def feed_server(self, line: str) -> None:
        m = RE_UPDATE.search(line)
        if m:
            upd = int(m.group("upd"))
            if upd != self.updates:
                self.updates = upd
                self.episodes = int(m.group("ep"))
                self.steps = int(m.group("steps"))
                self.pg = _num(m.group("pg"))
                self.v = _num(m.group("v"))
                self.ent = _num(m.group("ent"))
                self.kl = _num(m.group("kl"))
                self.pool_games = int(m.group("pgames"))
                self.pool_wr = _num(m.group("pwr"))
                self.elapsed = int(m.group("elapsed"))
                total = m.group("total")
                if total is not None:
                    self.steps_total = int(total)
                    self.steps_exact = True
                else:
                    # 旧日志只有「本次 update 步数」；用 updates × 本次步数估算。
                    self.steps_total = max(self.steps_total, upd * self.steps,
                                           self.lat_n)
                # 采样用服务端 elapsed 作时间轴：一次 --once 回看多行 update 时，
                # 也能算出真实的近段速率（不用墙钟，不受解析时刻相同影响）。
                self.samples.append((float(self.elapsed), self.updates,
                                     self.steps_total))
            return
        m = RE_LAT.search(line)
        if m:
            self.lat_avg = _num(m.group(1))
            self.lat_infer = _num(m.group(2))
            self.lat_n = int(m.group(3))
            self.last_batch = int(m.group(4))
            self.amends = int(m.group(5) or 0)
            if not self.steps_exact and self.lat_n > self.steps_total:
                self.steps_total = self.lat_n
                if self.samples:
                    w, u, _ = self.samples[-1]
                    self.samples[-1] = (w, u, self.steps_total)
            return
        m = RE_WALL.search(line)
        if m:
            self.update_wall = _num(m.group(1))
            return
        m = RE_SAVED.search(line)
        if m:
            self.last_saved = m.group(1)
            return
        m = RE_SNAPSHOT.search(line)
        if m:
            self.last_saved = m.group(1)
            return
        m = RE_INIT.search(line)
        if m:
            self.init_path = m.group(1)
            return
        m = RE_LISTEN.search(line)
        if m:
            self.infer_device = m.group(1)
            self.train_device = m.group(2)
            return
        m = RE_ACTOR.search(line)
        if m:
            self.last_actor = {
                "games": int(m.group(1)), "wins": int(m.group(2)),
                "losses": int(m.group(3)), "draws": int(m.group(4)),
                "avg_decisions": _num(m.group(5)), "policy_ms": _num(m.group(6)),
                "amend": int(m.group(7) or 0), "amend_miss": int(m.group(8) or 0),
            }
            return
        low = line.lower()
        if "traceback" in low or (" error" in low and "conn" in low):
            self.last_error = line.strip()[:160]

    @staticmethod
    def _today(hhmmss: str) -> float:
        try:
            dt = datetime.strptime(hhmmss, "%H:%M:%S")
        except ValueError:
            return 0.0
        now = datetime.now()
        t = now.replace(hour=dt.hour, minute=dt.minute, second=dt.second,
                        microsecond=0).timestamp()
        # 日志跨零点：出现「未来时间」就按昨天算。
        if t > time.time() + 120:
            t -= 86400
        return t

    # ---- 派生指标 ----
    def rates(self) -> tuple[float, float]:
        """返回 (更新/分, 决策/秒)，按服务端 elapsed 的最近 >=60s 窗口。"""
        if len(self.samples) < 2:
            return 0.0, 0.0
        last = self.samples[-1]
        first = self.samples[0]
        for sample in self.samples:
            if last[0] - sample[0] >= 60:
                first = sample
            else:
                break
        span = last[0] - first[0]
        if span <= 1:
            return 0.0, 0.0
        upd = (last[1] - first[1]) * 60.0 / span
        dec = (last[2] - first[2]) / span
        return upd, dec

    def remaining(self) -> float:
        if self.ended or self.started_at <= 0 or self.max_seconds <= 0:
            return -1
        return self.started_at + self.max_seconds - time.time()

    def wp_eta(self) -> float:
        if not self.wave_seconds:
            return -1
        avg = sum(self.wave_seconds) / len(self.wave_seconds)
        return avg if self.wave_current else -1

    def wave_eta(self) -> float | None:
        """按已完成 wave 的平均时长估算剩余（含当前波剩余）。"""
        if self.waves_planned <= 0 or not self.wave_seconds:
            return None
        avg = sum(self.wave_seconds) / len(self.wave_seconds)
        remaining = max(0, self.waves_planned - self.waves_done)
        cur_left = 0.0
        if self.wave_current:
            elapsed = (max(0.0, time.time() - self.wave_started_at)
                       if self.wave_started_at > 0 else 0.0)
            cur_left = max(0.0, avg - elapsed)
            remaining = max(0, remaining - 1)
        return cur_left + avg * remaining

    def wave_ratio(self) -> float | None:
        if self.waves_planned <= 0:
            return None
        frac = 0.0
        if self.wave_current and self.wave_seconds and self.wave_started_at > 0:
            avg = sum(self.wave_seconds) / len(self.wave_seconds)
            frac = min(1.0, max(0.0, (time.time() - self.wave_started_at) / avg))
        return min(1.0, (self.waves_done + frac) / self.waves_planned)

    def progress(self) -> tuple[float | None, float | None]:
        """(百分比 0..1, 预计剩余秒数)。时间盒训练以 deadline 为主，wave 估算取更早者。"""
        now = self.ended_at if (self.ended and self.ended_at) else time.time()
        ratio = None
        if self.started_at > 0 and self.max_seconds > 0:
            ratio = min(1.0, max(0.0, (now - self.started_at) / self.max_seconds))
        elif self.waves_planned > 0:
            ratio = self.wave_ratio()
        if self.ended:
            return ratio, 0.0
        cands: list[float] = []
        d = self.remaining()
        if d >= 0:
            cands.append(d)
        w = self.wave_eta()
        if w is not None:
            cands.append(w)
        eta = max(0.0, min(cands)) if cands else None
        return ratio, eta


class Discovered:
    def __init__(self, run_dir: str, campaign_log: str, server_log: str):
        self.run_dir = run_dir
        self.campaign_log = campaign_log
        self.server_log = server_log


def _pick_newest(paths: list[str]) -> str:
    return max(paths, key=_mtime) if paths else ""


def _campaign_key(path: str) -> float:
    """campaign.log 只在 wave 边界写；用同目录 server 日志的 mtime 一起判断活跃度。"""
    srv = os.path.join(os.path.dirname(path), "campaign_server.log")
    return max(_mtime(path), _mtime(srv))


def discover(args) -> Discovered | None:
    if args.run_dir:
        run_dir = os.path.abspath(args.run_dir)
        camp = args.campaign_log or os.path.join(run_dir, "campaign.log")
        srv = args.server_log or os.path.join(run_dir, "campaign_server.log")
        if not os.path.exists(srv):
            cands = sorted(glob.glob(os.path.join(run_dir, "*server*.log")), key=_mtime)
            srv = cands[-1] if cands else srv
        return Discovered(run_dir, camp if os.path.exists(camp) else "", srv if os.path.exists(srv) else "")
    roots = args.root or [os.path.join(BASE, "data", "ppo_std"), os.path.join(BASE, "data", "ppo")]
    camps: list[str] = []
    for root in roots:
        root = os.path.abspath(root)
        if not os.path.isdir(root):
            continue
        # 递归：cont/ 这类续训目录也要能被找到。
        camps += glob.glob(os.path.join(root, "**", "campaign.log"), recursive=True)
    camp = args.campaign_log or (max(camps, key=_campaign_key) if camps else "")
    if camp:
        run_dir = os.path.dirname(camp)
        srv = args.server_log or os.path.join(run_dir, "campaign_server.log")
        if not os.path.exists(srv):
            cands = sorted(glob.glob(os.path.join(run_dir, "*server*.log")), key=_mtime)
            srv = cands[-1] if cands else srv
        return Discovered(run_dir, camp, srv if os.path.exists(srv) else "")
    # 没有 campaign.log：退化为按 server 日志找（手工运行）。
    srv = args.server_log
    if not srv:
        cands: list[str] = []
        for root in roots:
            root = os.path.abspath(root)
            if not os.path.isdir(root):
                continue
            cands += glob.glob(os.path.join(root, "**", "campaign_server.log"),
                               recursive=True)
            cands += glob.glob(os.path.join(root, "**", "*server*.log"),
                               recursive=True)
        # 没有 campaign 日志时优先 campaign_server.log，其次最新的 server 日志。
        camp_srv = [p for p in cands if os.path.basename(p) == "campaign_server.log"]
        srv = _pick_newest(camp_srv or cands)
    if not srv or not os.path.exists(srv):
        return None
    return Discovered(os.path.dirname(srv), "", os.path.abspath(srv))


def scan_checkpoint(run_dir: str, out_path: str) -> dict:
    # 现役输出文件最有意义；不存在再退化为目录里最新的 .pt。
    if out_path and os.path.isfile(out_path):
        try:
            st = os.stat(out_path)
            m = re.search(r"_u(\d+)", os.path.basename(out_path))
            info = {"name": os.path.basename(out_path), "mtime": st.st_mtime,
                    "size": st.st_size,
                    "updates": int(m.group(1)) if m else None}
            bestp = os.path.splitext(out_path)[0] + "_best.pt"
            if os.path.isfile(bestp):
                bs = os.stat(bestp)
                info["best_name"] = os.path.basename(bestp)
                info["best_mtime"] = bs.st_mtime
            return info
        except OSError:
            pass
    d = os.path.dirname(out_path) if out_path else run_dir
    if not d or not os.path.isdir(d):
        d = run_dir
    best = None
    try:
        for e in os.scandir(d):
            if not e.name.endswith(".pt") or not e.is_file():
                continue
            try:
                st = e.stat()
            except OSError:
                continue
            if best is None or st.st_mtime > best[0]:
                best = (st.st_mtime, e.name, st.st_size)
    except OSError:
        pass
    if not best:
        return {}
    m = re.search(r"_u(\d+)", best[1])
    return {"name": best[1], "mtime": best[0], "size": best[2],
            "updates": int(m.group(1)) if m else None}


def scan_anchor_tsv(run_dir: str, out_path: str) -> dict:
    d = os.path.dirname(out_path) if out_path else run_dir
    for base in (d, run_dir):
        p = os.path.join(base or "", "anchor_log.tsv")
        if os.path.exists(p):
            break
    else:
        return {}
    rows = []
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 3:
                    rows.append((parts[0], _num(parts[1]), int(_num(parts[2])),
                                 parts[3] if len(parts) > 3 else ""))
    except OSError:
        return {}
    if not rows:
        return {}
    # 探索性小样本锚点（如 30 局）不参与 best；优先 60 局以上的稳定锚点。
    stable = [r for r in rows if r[2] >= 60] or rows
    best = max(stable, key=lambda r: r[1])
    return {"best_tag": best[0], "best_wr": best[1], "best_games": best[2],
            "last_tag": rows[-1][0], "last_wr": rows[-1][1],
            "last_games": rows[-1][2], "last_time": rows[-1][3], "count": len(rows)}


RE_ACTOR_DONE = re.compile(r"PPO_ACTOR done .*games=(\d+)")
RE_ACTOR_PROG = re.compile(r"PPO_ACTOR progress .*games=(\d+)/(\d+)")


def scan_wave_actors(run_dir: str, wave: int) -> tuple[int, int, int, int]:
    """当前 wave 的 actor 完成数 / 局数进度：读各 wave_N_i.log 尾部。"""
    if not run_dir or wave <= 0:
        return 0, 0, 0, 0
    files = glob.glob(os.path.join(run_dir, f"wave_{wave}_*.log"))
    done = 0
    games = 0
    target = 0
    known: list[int] = []
    unknown = 0
    for p in files:
        try:
            size = os.path.getsize(p)
            with open(p, "rb") as f:
                f.seek(max(0, size - 16384))
                tail = f.read().decode("utf-8", "replace")
        except OSError:
            unknown += 1
            continue
        m = RE_ACTOR_DONE.search(tail)
        if m:
            g = int(m.group(1))
            done += 1
            games += g
            target += g
            known.append(g)
            continue
        m = RE_ACTOR_PROG.search(tail)
        if m:
            g, t = int(m.group(1)), int(m.group(2))
            games += g
            target += t
            known.append(t)
            continue
        unknown += 1
    per = max(known) if known else 2500
    target += unknown * per
    return done, len(files), games, target


## 开发期产物（冒烟/诊断/回收站）不参与监控，否则会盖掉正式训练状态。
def _is_dev_artifact(path: str) -> bool:
    b = os.path.basename(path)
    if b.startswith("_"):
        return True
    if "_trash" in path.replace("\\", "/"):
        return True
    return any(tag in b for tag in ("_smoke", "_diag", "_cap"))


## BC 数据导出进行中（还没有 metrics 文件时）：找最近的 export.log + shard 数。
## 这样只有 export_bc.gd 在跑时，面板也能显示「BC 导出中」而不是「未找到训练日志」。
def scan_bc_export() -> dict:
    cands = glob.glob(os.path.join(BASE, "data", "bc", "*", "export.log"))
    cands += glob.glob(os.path.join(BASE, "data", "bc", "*_export.log"))
    best: dict = {}
    now = time.time()
    for p in cands:
        if _is_dev_artifact(p):
            continue
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                txt = f.read()
        except OSError:
            continue
        # 两种导出器的完成标记：bash 脚本写 "export done"，JS 写 "BC_MULTI"。
        if "export done" in txt or "BC_MULTI" in txt:
            continue
        mt = _mtime(p)
        if now - mt > 300:
            continue   # 日志不再增长 = 导出已停（被中断/结束），不再显示“导出中”
        d = os.path.dirname(p)
        # data/bc/<name>_export.log 的输出目录通常叫 <name>_YYYYMMDD；
        # 老逻辑会错误地数 data/bc 根目录。按前缀找最近的真实目录。
        if p.endswith("_export.log"):
            prefix = os.path.basename(p)[: -len("_export.log")]
            ds = [x for x in glob.glob(os.path.join(d, prefix + "*")) if os.path.isdir(x)]
            if ds:
                d = max(ds, key=_mtime)
            elif os.path.basename(d) == "bc":
                continue
        n = len(glob.glob(os.path.join(d, "*.jsonl.gz")))
        man: dict = {}
        mp = os.path.join(d, "_export_manifest.json")
        if os.path.isfile(mp):
            try:
                with open(mp, "r", encoding="utf-8", errors="replace") as f:
                    man = json.load(f)
            except (OSError, json.JSONDecodeError):
                man = {}
        rec = {
            "dir": os.path.relpath(d, BASE), "shards": n, "mtime": mt,
            "total": int(man.get("total_shards", 0) or 0),
            "started_at": float(man.get("started_at", 0) or 0),
            "strength": str(man.get("strength", "")),
            "format": str(man.get("format", "")),
            "pairs": int(man.get("pairs", 0) or 0),
        }
        if not best or mt > best.get("mtime", 0):
            best = rec
    return best


def export_progress(e: dict) -> tuple[str, float | None, float | None]:
    """返回 (文字, 0..1 进度, 预计剩余秒)。没有 manifest 时只显示 shard 数。"""
    n = int(e.get("shards", 0))
    total = int(e.get("total", 0))
    if total <= 0:
        return f"{n} 个 shard", None, None
    pct = min(1.0, n / total)
    eta = None
    started = float(e.get("started_at", 0) or 0)
    if started > 0 and n > 0 and time.time() > started:
        rate = n / (time.time() - started)
        if rate > 0:
            eta = max(0.0, (total - n) / rate)
    return f"{n}/{total} ({pct * 100:.0f}%)", pct, eta


def scan_bc(globs: list[str], paused: bool = False) -> dict:
    paths: list[str] = []
    for g in globs:
        paths += glob.glob(os.path.join(BASE, g))
    paths = [p for p in set(paths) if os.path.isfile(p) and not _is_dev_artifact(p)]
    if not paths:
        return {}
    # 从最新往回找第一份「有效」指标：aborted/failed 的残档不能当成训练状态。
    skipped = {"aborted", "failed", "error"}
    p, d = "", {}
    for cand in sorted(paths, key=_mtime, reverse=True):
        try:
            with open(cand, "r", encoding="utf-8", errors="replace") as f:
                obj = json.load(f)
        except (OSError, json.JSONDecodeError):
            continue
        if str(obj.get("state", "")).lower() in skipped:
            continue
        p, d = cand, obj
        break
    if not p:
        return {}
    eps = d.get("epochs") or []
    last = eps[-1] if eps else {}
    planned = int(d.get("epochs_planned", len(eps) or 0))
    epoch = int(last.get("epoch", len(eps)))
    secs = [_num(e.get("seconds")) for e in eps if _num(e.get("seconds")) > 0]
    avg = (sum(secs[-5:]) / len(secs[-5:])) if secs else 0.0
    updated = _num(d.get("updated_at", _mtime(p)))
    age = max(0.0, time.time() - updated)
    done = str(d.get("state", "")) == "done" or (planned > 0 and epoch >= planned)
    # BC 每个 epoch 落盘一次；阈值取「2.5 个 epoch + 2 分钟」，避免长 epoch 误判停止。
    alive_for = max(300.0, avg * 2.5 + 120.0) if avg > 0 else 900.0
    running = (not done) and (age < alive_for or paused)
    eta = None
    if running and planned > 0 and avg > 0:
        eta = max(0.0, avg * (planned - epoch))
    return {
        "path": p, "mtime": _mtime(p), "rows": int(d.get("rows", 0)),
        "train_rows": int(d.get("train_rows", 0)),
        "epoch": epoch,
        "epochs_planned": planned,
        "progress": (min(1.0, epoch / planned) if planned > 0 else None),
        "eta_seconds": eta,
        "running": running,
        "paused": bool(paused and running),
        "done": done,
        "age": age,
        "avg_epoch": avg,
        "val_loss": _num(last.get("val_loss")),
        "val_top1": _num(last.get("val_top1")),
        "best_top1": _num(d.get("best_val_top1", 0)),
        "seconds": _num(last.get("seconds", 0)),
        "updated_at": updated,
    }


class Monitor:
    def __init__(self, args):
        self.args = args
        self.state = State()
        self.disc = None
        self.tail_camp = None
        self.tail_srv = None
        self.ckpt: dict = {}
        self.ckpt_at = 0.0
        self.bc: dict = {}
        self.bc_at = 0.0
        self.bc_export: dict = {}
        self.bc_export_at = 0.0
        self.anchors: dict = {}
        self.anchors_at = 0.0
        self.discover_at = 0.0
        # GUI 模式每 60 秒异步查一次进程，用来区分「日志是旧的」与「训练还在跑」。
        self.check_procs = False
        self.proc_info: dict = {}
        self.proc_at = 0.0
        self.proc_busy = False
        self.actors_done = 0
        self.actors_total = 0
        self.actors_games = 0
        self.actors_target = 0
        self.actors_wave = -1
        self.actors_at = 0.0
        self._bind(discover(args))

    def refresh_processes_async(self) -> None:
        if not self.check_procs or _ctl is None or self.proc_busy:
            return
        now = time.time()
        if now - self.proc_at < 60:
            return
        self.proc_at = now
        self.proc_busy = True

        def work():
            try:
                self.proc_info = _ctl.status()
            except Exception:
                self.proc_info = {}
            finally:
                self.proc_busy = False

        threading.Thread(target=work, daemon=True).start()

    def _bind(self, disc) -> None:
        self.disc = disc
        self.state = State()
        self.tail_camp = None
        self.tail_srv = None
        self.ckpt = {}
        self.ckpt_at = 0.0
        self.anchors = {}
        self.anchors_at = 0.0
        if not disc:
            return
        self.state.run_dir = disc.run_dir
        self.state.campaign_log = disc.campaign_log
        self.state.server_log = disc.server_log
        if disc.campaign_log:
            self.tail_camp = Tail(disc.campaign_log, self.args.tail_bytes)
        if disc.server_log:
            self.tail_srv = Tail(disc.server_log, self.args.tail_bytes)

    def rebind_if_needed(self) -> bool:
        """窗口模式：先于训练启动也能等待；换了一次新训练会自动切过去。"""
        if getattr(self.args, "fixed_run", False):
            return False
        now = time.time()
        wait = 5.0 if self.disc is None else 30.0
        if now - self.discover_at < wait:
            return False
        self.discover_at = now
        d = discover(self.args)
        if not d:
            return False
        if self.disc is None or (d.run_dir, d.campaign_log) != (
                self.disc.run_dir, self.disc.campaign_log):
            self._bind(d)
            return True
        return False

    def poll(self) -> None:
        st = self.state
        if self.tail_camp:
            for line in self.tail_camp.poll():
                st.feed_campaign(line)
        if self.tail_srv:
            for line in self.tail_srv.poll():
                st.feed_server(line)
        now = time.time()
        mt = max(_mtime(self.disc.campaign_log) if self.disc and self.disc.campaign_log else 0,
                 _mtime(self.disc.server_log) if self.disc and self.disc.server_log else 0)
        st.last_activity = mt
        if now - self.ckpt_at >= 10:
            self.ckpt_at = now
            self.ckpt = scan_checkpoint(st.run_dir, st.out_path)
        if now - self.anchors_at >= 10:
            self.anchors_at = now
            self.anchors = scan_anchor_tsv(st.run_dir, st.out_path)
            if self.anchors.get("best_wr", 0) > st.best_wr:
                st.best_wr = self.anchors["best_wr"]
                st.best_tag = self.anchors.get("best_tag", "")
        if not self.args.no_bc and now - self.bc_at >= 10:
            self.bc_at = now
            self.bc = scan_bc(self.args.bc_glob, paused=_is_paused("bc"))
        if now - self.bc_export_at >= 5:
            self.bc_export_at = now
            self.bc_export = scan_bc_export()
        wave_n = st.wave_current or st.last_wave
        if wave_n != self.actors_wave or now - self.actors_at >= 5:
            self.actors_wave = wave_n
            self.actors_at = now
            self.actors_done, self.actors_total, self.actors_games, \
                self.actors_target = scan_wave_actors(st.run_dir, wave_n)

    # ---- 渲染 ----
    def status(self) -> tuple[str, str, str]:
        st = self.state
        if _is_paused("ppo"):
            return "已暂停（墙钟仍在走）", "yellow", "paused"
        if st.ended:
            return "已结束", "dim", "ended"
        if not st.last_activity:
            return "无训练记录", "dim", "stopped"
        age = time.time() - st.last_activity
        if age < 90:
            return f"运行中（{fmt_age(age)}前活动）", "green", "running"
        if age < 900:
            return f"可能卡住（{fmt_age(age)}无更新）", "yellow", "stalled"
        return f"已停止（{fmt_age(age)}前）", "red", "stopped"

    def color(self, text: str, key: str) -> str:
        if not self.args.color or key not in ANSI:
            return text
        return ANSI[key] + text + ANSI["reset"]

    ## 无 PPO 日志时也能显示 BC 导出/训练状态（原先会直接「未找到训练日志」）。
    def _bc_summary_line(self) -> str:
        b = self.bc
        # 训练中 > 正在导出 > 上一次已完成（导出期间不能被旧 metrics 盖住）
        if b and b.get("running"):
            planned = b.get("epochs_planned") or 0
            ep = f"{b.get('epoch', 0)}/{planned}" if planned else str(b.get("epoch", 0))
            return (f"BC     训练中 · epoch {ep} · {fmt_num(int(b.get('rows', 0)))} 行 · "
                    f"val_top1 {float(b.get('val_top1', 0.0)) * 100.0:.2f}%")
        e = self.bc_export
        if e:
            label, _, eta = export_progress(e)
            tail = f" · 预计还剩 {fmt_dur(eta)}" if eta is not None else ""
            teacher = f" · 老师 {e.get('strength')}" if e.get("strength") else ""
            return (f"BC     导出中 · {label} 个 shard · "
                    f"{str(e.get('dir', ''))}{teacher}{tail}")
        if b:
            live = "已结束" if b.get("done") else "已停止"
            planned = b.get("epochs_planned") or 0
            ep = f"{b.get('epoch', 0)}/{planned}" if planned else str(b.get("epoch", 0))
            return (f"BC     最近一次 · epoch {ep} · {fmt_num(int(b.get('rows', 0)))} 行 · "
                    f"val_top1 {float(b.get('val_top1', 0.0)) * 100.0:.2f}% · {live}")
        p = self.proc_info or {}
        kinds = p.get("kinds", {}) if isinstance(p, dict) else {}
        if isinstance(kinds, dict) and kinds.get("bc"):
            return "BC     进程运行中（export_bc.gd / train_bc.py）· 等待 metrics"
        return ""


    def render(self) -> str:
        st = self.state
        a = self.args
        status, skey, status_code = self.status()
        upd_pm, dec_s = st.rates()
        rem = st.remaining()
        lines: list[str] = []
        title = f"AI 训练监控  {datetime.now().strftime('%F %T')}"
        lines.append(self.color(title, "bold"))
        if not self.disc or not (st.campaign_log or st.server_log):
            bc_line = self._bc_summary_line()
            if bc_line:
                lines.append(self.color(bc_line, "bold"))
                if self.bc_export:
                    lines.append("（BC 数据仍在导出；metrics 出现后自动切到训练进度）")
            else:
                lines.append("未找到训练日志。")
                lines.append("用 --run-dir data/ppo_std/<run> 或 --server-log <日志> 指定。")
            return "\n".join(lines)
        ratio, eta = st.progress()
        if ratio is not None and not st.ended:
            if status_code == "paused":
                pline = f"PPO    {ratio * 100:5.1f}%（已暂停）"
            elif st.remaining() < 0:
                pline = f"PPO    {ratio * 100:5.1f}%  已到时间盒，等待本波收尾"
            elif status_code == "stopped":
                pline = f"PPO    最后 {ratio * 100:5.1f}%（已停止）"
            elif status_code == "stalled":
                age = time.time() - st.last_activity if st.last_activity else 0
                pline = f"PPO    {ratio * 100:5.1f}%  {fmt_bar(ratio)}  {fmt_age(age)}无更新"
            else:
                pline = f"PPO    {ratio * 100:5.1f}%  {fmt_bar(ratio)}"
                if eta is not None:
                    pline += f"  预计还剩 {fmt_dur(eta)}"
            lines.append(self.color(pline, "bold"))
        bc_run = self.bc if (self.bc and self.bc.get("running")) else None
        if bc_run and bc_run.get("progress") is not None:
            bline = f"BC     {bc_run['progress'] * 100:5.1f}%  {fmt_bar(bc_run['progress'])}"
            beta = bc_run.get("eta_seconds")
            if beta is not None:
                bline += f"  预计还剩 {fmt_dur(beta)}"
            elif bc_run.get("epoch", 0) == 0:
                bline += "  预计计算中（等待首个 epoch）"
            lines.append(self.color(bline, "bold"))
        lines.append("")
        lines.append(f"状态   {self.color(status, skey)}")
        src = st.run_dir or (os.path.dirname(self.disc.server_log) if self.disc else "")
        lines.append(f"本次   {src}")
        if st.out_path:
            lines.append(f"       out={st.out_path}")
        if st.init_path:
            lines.append(f"       init={st.init_path}")
        if st.infer_device:
            lines.append(f"       推理={st.infer_device}  更新={st.train_device}")
        lines.append("")

        wave_n = st.wave_current or st.last_wave
        wave = f"wave {wave_n}"
        if st.waves_planned > 0:
            wave += f"（上限 {st.waves_planned}）"
        if self.actors_total > 0:
            wave += f" · actor {self.actors_done}/{self.actors_total}"
        if self.actors_target > 0:
            wave += (f" · 局 {fmt_num(self.actors_games)}/"
                     f"{fmt_num(self.actors_target)}")
        wave += " 进行中" if st.wave_current else (" 已完成" if st.last_wave else "")
        if st.wave_current and st.wave_started_at > 0:
            wave += f"（本波 {fmt_dur(time.time() - st.wave_started_at)}"
            eta_w = st.wp_eta()
            wave += f" / 均值 {fmt_dur(eta_w)}）" if eta_w > 0 else "）"
        steps_txt = fmt_num(st.steps_total) + ("" if st.steps_exact else "≈")
        lines.append(f"波次   {wave} · 更新 {st.updates} · 决策 {steps_txt}")
        if st.elapsed > 0:
            avg_upd = st.updates * 60.0 / st.elapsed
            avg_dec = st.steps_total / st.elapsed
            lines.append(f"节奏   近段 {upd_pm:.1f} 更新/分 · {fmt_num(dec_s)} 决策/s"
                         + f" · 全程均 {avg_upd:.1f} 更新/分 · {fmt_num(avg_dec)} 决策/s")
        elif st.samples:
            span = st.samples[-1][0] - st.samples[0][0]
            lines.append(f"节奏   {upd_pm:.1f} 更新/分 · {fmt_num(dec_s)} 决策/s · "
                         f"样本窗口 {fmt_dur(span)}")
        run_end = st.ended_at if st.ended_at else time.time()
        run_txt = (fmt_dur(run_end - st.started_at) if st.started_at
                   else (fmt_dur(st.elapsed) if st.elapsed else "?"))
        if st.ended:
            lines.append(f"时间   总时长 {run_txt}")
        elif rem >= 0:
            lines.append(f"时间   已跑 {run_txt} / 还剩 {fmt_dur(rem)}（deadline）")
        elif st.started_at:
            lines.append(f"时间   已跑 {run_txt}")
        if st.update_wall:
            lines.append(f"       上次更新 {st.update_wall:.1f}s")
        lines.append("")

        lines.append(f"质量   pg {st.pg:+.4f} · v {st.v:.4f} · ent {st.ent:.4f} · kl {st.kl:.4f}"
                     + (f" · pool {st.pool_games}局/{st.pool_wr * 100:.1f}%" if st.pool_games else ""))
        best = (self.anchors.get("best_wr") if self.anchors else st.best_wr)
        best_tag = (self.anchors.get("best_tag") if self.anchors else st.best_tag)
        anchor_txt = ""
        if best > 0:
            anchor_txt = f"best {best * 100:.1f}%"
            if best_tag:
                anchor_txt += f" ({best_tag})"
        if self.anchors.get("last_tag"):
            last = f"{self.anchors['last_tag']} {self.anchors['last_wr'] * 100:.1f}%"
            anchor_txt += (" · " if anchor_txt else "") + f"最近 {last}"
        elif st.last_anchor_text:
            anchor_txt += (" · " if anchor_txt else "") + f"最近 {st.last_anchor_text}"
        if anchor_txt:
            lines.append(f"锚点   {anchor_txt}")
        lines.append("")

        perf = []
        if st.lat_n:
            perf.append(f"延迟 {st.lat_avg:.2f}ms")
            perf.append(f"推理 {st.lat_infer:.2f}ms")
        if st.last_batch:
            perf.append(f"batch {st.last_batch}")
        if st.amends:
            perf.append(f"amend {st.amends}")
        if st.lat_n:
            perf.append(f"n={st.lat_n}")
        if perf:
            lines.append("性能   " + " · ".join(perf))
        if self.ckpt:
            age = time.time() - self.ckpt.get("mtime", 0)
            wtxt = (f"权重   {self.ckpt['name']} · "
                    f"{self.ckpt['size'] / 1048576:.1f}MB · {fmt_age(age)}前")
            if self.ckpt.get("best_name"):
                bage = time.time() - self.ckpt.get("best_mtime", 0)
                wtxt += f" · best {self.ckpt['best_name']} ({fmt_age(bage)}前)"
            lines.append(wtxt)
        if st.last_actor:
            la = st.last_actor
            lines.append(f"Actor  最近 {la['games']}局 {la['wins']}:{la['losses']}"
                         f"（平 {la['draws']}）· {la['avg_decisions']:.1f}决策/局"
                         f" · {la['policy_ms']:.2f}ms/决策"
                         + (f" · amend {la['amend']}" if la["amend"] else ""))
        if st.last_error:
            lines.append(self.color(f"错误  {st.last_error}", "red"))
        lines.append("")

        bc = self.bc
        if bc:
            age = bc.get("age", 0)
            if bc.get("running"):
                live = "已暂停" if bc.get("paused") else "训练中"
            elif bc.get("done"):
                live = ("已完成" if age < 3600
                        else f"最近一次（{fmt_age(age)}前）")
            else:
                live = f"{fmt_age(age)}前"
            ep = f"{bc['epoch']}/{bc['epochs_planned']}" if bc["epochs_planned"] else str(bc["epoch"])
            pct = (f" ({bc['progress'] * 100:.0f}%)"
                   if bc.get("progress") is not None else "")
            eta_txt = ""
            if bc.get("running"):
                if bc.get("eta_seconds") is not None:
                    eta_txt = f" · 预计还剩 {fmt_dur(bc['eta_seconds'])}"
                elif bc.get("epoch", 0) == 0:
                    eta_txt = " · 预计计算中"
            lines.append(f"BC     epoch {ep}{pct} · {fmt_num(bc['rows'])} 行 · "
                         f"val_top1 {bc['val_top1'] * 100:.2f}% · "
                         f"best {bc['best_top1'] * 100:.2f}% · {live}{eta_txt}")
        if st.last_saved:
            lines.append(f"存档   {st.last_saved}")
        return "\n".join(lines)

    def compact(self) -> str:
        st = self.state
        upd_pm, dec_s = st.rates()
        status, _, _ = self.status()
        wave = f"w{st.wave_current}" if st.wave_current else f"w{st.last_wave}"
        if self.actors_total > 0:
            wave += f" a{self.actors_done}/{self.actors_total}"
            if self.actors_target > 0:
                wave += (f" {fmt_num(self.actors_games)}/"
                         f"{fmt_num(self.actors_target)}局")
        ratio, eta = st.progress()
        if st.ended:
            ptxt = "100%"
        else:
            ptxt = f"{ratio * 100:.0f}%" if ratio is not None else "—"
            if eta is not None:
                ptxt += f" ~{fmt_age(eta)}"
        best = st.best_wr * 100
        bc = ""
        if self.bc:
            b = self.bc
            if b.get("running"):
                bp = f"{b['progress'] * 100:.0f}%" if b.get("progress") is not None else "?"
                be = f" ~{fmt_age(b['eta_seconds'])}" \
                    if b.get("eta_seconds") is not None else ""
                bc = f" | BC {bp}{be} ep{b['epoch']}/{b['epochs_planned'] or '?'}"
            else:
                bc = f" | BC ep{b['epoch']} {b['val_top1'] * 100:.1f}%"
        return (f"{datetime.now().strftime('%H:%M:%S')} {status} | {ptxt} | {wave} | "
                f"upd {st.updates} ({upd_pm:.0f}/min) | {fmt_num(dec_s)} dec/s | "
                f"best {best:.1f}% | lat {st.lat_avg:.2f}ms{bc}")

    def as_json(self) -> str:
        st = self.state
        upd_pm, dec_s = st.rates()
        status_text, _, status_code = self.status()
        ratio, eta = st.progress()
        exp = export_progress(self.bc_export) if self.bc_export else ("", None, None)
        payload = {
            "ts": time.time(),
            "status": status_code,
            "status_text": status_text,
            "progress": round(ratio, 4) if ratio is not None else None,
            "eta_seconds": round(eta) if eta is not None else None,
            "waves_planned": st.waves_planned,
            "run_dir": st.run_dir,
            "out": st.out_path,
            "updates": st.updates,
            "steps": st.steps_total,
            "steps_exact": st.steps_exact,
            "updates_per_min": round(upd_pm, 2),
            "decisions_per_sec": round(dec_s, 1),
            "wave": st.wave_current or st.last_wave,
            "wave_running": bool(st.wave_current),
            "wave_actors_done": self.actors_done,
            "wave_actors_total": self.actors_total,
            "wave_games_done": self.actors_games,
            "wave_games_target": self.actors_target,
            "waves_done": st.waves_done,
            "elapsed": st.elapsed,
            "remaining": round(st.remaining(), 1),
            "best_wr": round(st.best_wr, 4),
            "last_eval_wr": round(st.last_eval_wr, 4),
            "pg": round(st.pg, 5), "v": round(st.v, 5),
            "ent": round(st.ent, 5), "kl": round(st.kl, 5),
            "pool_games": st.pool_games, "pool_wr": round(st.pool_wr, 4),
            "lat_avg_ms": round(st.lat_avg, 3),
            "lat_infer_ms": round(st.lat_infer, 3),
            "batch": st.last_batch, "amend": st.amends,
            "checkpoint": self.ckpt.get("name", ""),
            "bc": {
                "epoch": self.bc.get("epoch"), "epochs": self.bc.get("epochs_planned"),
                "progress": (round(self.bc["progress"], 4)
                             if self.bc.get("progress") is not None else None),
                "eta_seconds": (round(self.bc["eta_seconds"])
                                if self.bc.get("eta_seconds") is not None else None),
                "running": bool(self.bc.get("running")),
                "paused": bool(self.bc.get("paused")),
                "avg_epoch_seconds": round(self.bc.get("avg_epoch", 0), 1),
                "val_top1": round(self.bc.get("val_top1", 0), 4),
                "best_top1": round(self.bc.get("best_top1", 0), 4),
                "rows": self.bc.get("rows", 0),
            } if self.bc else None,
            "bc_export": ({
                "dir": self.bc_export.get("dir", ""),
                "shards": self.bc_export.get("shards", 0),
                "total": self.bc_export.get("total", 0),
                "percent": round(exp[1], 3) if exp[1] is not None else None,
                "eta_seconds": round(exp[2]) if exp[2] is not None else None,
                "strength": self.bc_export.get("strength", ""),
                "format": self.bc_export.get("format", ""),
            } if self.bc_export else None),
        }
        return json.dumps(payload, ensure_ascii=True)


def _gui_log(msg: str) -> None:
    """pythonw 没有控制台：异常写到用户临时目录，方便排查。"""
    try:
        import tempfile
        p = os.path.join(tempfile.gettempdir(), "jimibound-train-monitor.log")
        with open(p, "a", encoding="utf-8") as f:
            f.write(f"{datetime.now().strftime('%F %T')} {msg}\n")
    except OSError:
        pass


def _pos_path() -> str:
    base = os.environ.get("APPDATA") or os.path.expanduser("~")
    d = os.path.join(base, "jimibound")
    try:
        os.makedirs(d, exist_ok=True)
    except OSError:
        return ""
    return os.path.join(d, "train_monitor_pos.json")


def _short(text: str, cols: int = 58) -> str:
    """按显示宽度截断（中文算 2 列）。"""
    out: list[str] = []
    w = 0
    for ch in text:
        cw = 2 if ord(ch) > 0x2E80 else 1
        if w + cw > cols:
            return "".join(out) + "…"
        out.append(ch)
        w += cw
    return text


def run_tk(mon: "Monitor", args) -> int:
    """无边框置顶悬浮窗。Tkinter 只在 --tk 时导入，控制台模式零依赖。"""
    try:
        import tkinter as tk
        from tkinter import messagebox
    except Exception as e:  # pragma: no cover
        _gui_log(f"tkinter import failed: {e}")
        try:
            import ctypes
            ctypes.windll.user32.MessageBoxW(0, f"无法启动悬浮窗：{e}",
                                             "AI 训练监控", 0x10)
        except Exception:
            pass
        return 2

    import threading
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import train_ctl as ctl
    except Exception as e:  # 控制按钮降级为只读监控
        _gui_log(f"train_ctl import failed: {e}")
        ctl = None
    mon.check_procs = ctl is not None
    mon.refresh_processes_async()

    BG, PANEL, BORDER = "#14171d", "#1b1f27", "#2c3240"
    FG, DIM, ACCENT = "#e8eaf0", "#8b93a7", "#7cc7ff"
    COL = {"running": "#5fd38d", "stalled": "#e6c07b",
           "stopped": "#ff6b6b", "ended": "#8b93a7"}
    scale = max(0.7, min(2.0, float(args.scale)))
    fs = max(8, int(round(10 * scale)))
    pad = max(4, int(round(8 * scale)))
    font = ("Microsoft YaHei UI", fs)
    font_b = ("Microsoft YaHei UI", fs, "bold")

    if os.name == "nt":
        try:
            import ctypes
            ctypes.windll.shcore.SetProcessDpiAwareness(1)  # 高 DPI 下字体不模糊
        except Exception:
            pass

    root = tk.Tk()
    root.withdraw()
    root.title("AI 训练监控")
    # 用基米战场的图标（icons/icon.png）做窗口/任务栏图标。
    try:
        _icon_png = os.path.join(BASE, "icons", "icon_192.png")
        if os.path.isfile(_icon_png):
            _icon_img = tk.PhotoImage(file=_icon_png)
            root.iconphoto(True, _icon_img)
            root._icon_ref = _icon_img  # 防止被 GC
    except Exception:
        pass
    try:
        root.overrideredirect(True)          # 无边框；任务栏不占位
    except tk.TclError:
        pass
    root.attributes("-topmost", True)
    try:
        root.attributes("-alpha", max(0.25, min(1.0, float(args.alpha))))
    except tk.TclError:
        pass
    root.configure(bg=BORDER)
    outer = tk.Frame(root, bg=BORDER)
    outer.pack(fill="both", expand=True)
    inner = tk.Frame(outer, bg=BG, padx=pad, pady=pad)
    inner.pack(fill="both", expand=True, padx=1, pady=1)

    head = tk.Frame(inner, bg=BG)
    head.pack(fill="x")
    status_lbl = tk.Label(head, text="等待训练日志…", font=font_b, fg=DIM,
                          bg=BG, anchor="w", width=24)
    status_lbl.pack(side="left")
    close_lbl = tk.Label(head, text="×", font=font_b, fg=DIM, bg=BG,
                         cursor="hand2", padx=4)
    close_lbl.pack(side="right")
    time_lbl = tk.Label(head, text="", font=font, fg=DIM, bg=BG, anchor="e")
    time_lbl.pack(side="right", padx=(0, 6))

    # 主视觉：进度百分比 + 剩余时间 + 进度条
    pct_lbl = tk.Label(inner, text="进度 —", font=(font[0], fs + 7, "bold"),
                       fg=ACCENT, bg=BG, anchor="w")
    pct_lbl.pack(fill="x", pady=(6, 0))
    bar = tk.Canvas(inner, height=max(8, int(10 * scale)), bg="#2a3040",
                    highlightthickness=0, bd=0)
    bar.pack(fill="x", pady=(3, 2))
    bar_rect = bar.create_rectangle(0, 0, 0, 100, fill=ACCENT, outline="")

    def set_bar(ratio: float) -> None:
        bar.update_idletasks()
        w = max(1, bar.winfo_width())
        h = max(1, bar.winfo_height())
        bar.coords(bar_rect, 0, 0, int(w * max(0.0, min(1.0, ratio))), h)

    row_fgs = [FG, FG, FG, DIM, FG, DIM]
    labels: list[tk.Label] = []
    for i, fg in enumerate(row_fgs):
        lbl = tk.Label(inner, text="", font=font, fg=fg, bg=BG,
                       anchor="w", justify="left")
        lbl.pack(fill="x", pady=(6 if i == 0 else 2, 0))
        labels.append(lbl)

    # ---- 训练控制（启动 / 暂停 / 停止） ----
    def _hint(text: str, color: str = DIM) -> None:
        hint_lbl.config(text=text, fg=color)

    def start_click(mode: str = "auto", fmt: str = "normal") -> None:
        if ctl is None:
            messagebox.showerror("训练控制", "缺少 tools/train_ctl.py，只能监控。")
            return
        if ctl.is_paused():
            messagebox.showinfo("训练控制", "当前训练已暂停，请先「继续」或「停止」。")
            return
        init = ""
        if mon.state.out_path:
            p = mon.state.out_path if os.path.isabs(mon.state.out_path) \
                else os.path.join(BASE, mon.state.out_path)
            if os.path.isfile(p):
                init = p
        btn_start.config(state="disabled", text="启动中…")
        _hint("正在启动训练…", ACCENT)

        def work():
            try:
                info = ctl.start_training(mode=mode, fmt=fmt, init=init)
            except Exception as e:
                root.after(0, lambda: _start_err(e))
                return
            root.after(0, lambda: _start_ok(info))

        threading.Thread(target=work, daemon=True).start()

    def _start_err(e) -> None:
        btn_start.config(state="normal", text="启动")
        _hint("启动失败（详见弹窗）", COL["stopped"])
        messagebox.showerror("启动失败", str(e))

    def _start_ok(info) -> None:
        btn_start.config(state="normal", text="启动")
        _hint(f"已启动 PID {info['pid']} · {os.path.basename(info['out'])}",
              COL["running"])
        # 新 run 会写新的 campaign.log；解除固定目录并立即重找。
        mon.args.fixed_run = False
        mon.discover_at = 0.0
        try:
            mon.rebind_if_needed()
        except Exception:
            pass

    def start_bc_click() -> None:
        if ctl is None:
            messagebox.showerror("训练控制", "缺少 tools/train_ctl.py，只能监控。")
            return
        data = ctl.latest_bc_data()
        if not data:
            messagebox.showerror("启动 BC", "data/bc 下找不到 *.jsonl.gz 数据集。")
            return
        if not messagebox.askyesno(
                "启动 BC 训练",
                f"数据集：{data}\n"
                f"epochs=20 · max-rows=1,500,000 · batch=1024 · device=cuda\n"
                f"输出：data/bc/monitor_bc_<时间>/\n\n"
                "加载数据可能需要几分钟，期间进度显示 0% / 预计计算中。\n继续？"):
            return
        _hint("正在启动 BC 训练…", ACCENT)

        def work():
            try:
                info = ctl.start_bc()
            except Exception as e:
                root.after(0, lambda: _bc_err(e))
                return
            root.after(0, lambda: _bc_ok(info))

        threading.Thread(target=work, daemon=True).start()

    def _bc_err(e) -> None:
        _hint("BC 启动失败（详见弹窗）", COL["stopped"])
        messagebox.showerror("BC 启动失败", str(e))

    def _bc_ok(info) -> None:
        _hint(f"BC 已启动 PID {info['pid']} · {os.path.basename(info['out'])}",
              COL["running"])
        mon.bc_at = 0.0   # 下一轮立刻重扫指标

    def pause_click() -> None:
        if ctl is None:
            return
        if ctl.is_paused():
            done, _ = ctl.resume_training()
            _hint(f"已继续（{len(done)} 个进程）" if done else "没有可继续的进程",
                  COL["running"] if done else DIM)
        else:
            done, _ = ctl.pause_training()
            _hint(f"已暂停（{len(done)} 个进程，墙钟仍在走）" if done
                  else "没有找到训练进程", COL["stalled"] if done else DIM)

    def stop_click() -> None:
        if ctl is None:
            return
        roots = ctl.training_roots()
        details = "\n".join(
            f"· {r.get('Name', '')} {str(r.get('CommandLine', ''))[:90]}"
            for r in roots[:6]) or "（没有找到训练进程）"
        if not messagebox.askyesno(
                "停止全部训练",
                f"将停止以下训练进程（整棵进程树）：\n{details}\n\n"
                "未保存的 rollout 会丢失。想保留进度请用「暂停」，之后可「继续」。\n"
                "确定停止？"):
            return
        done, _ = ctl.stop_training()
        mon.state.last_activity = 0.0   # 立即显示「已停止」
        _hint(f"已停止（{len(done)} 个进程）" if done else "没有找到训练进程",
              COL["stopped"] if done else DIM)

    tk.Frame(inner, bg=BORDER, height=1).pack(fill="x", pady=(6, 4))
    ctrl = tk.Frame(inner, bg=BG)
    ctrl.pack(fill="x")
    btn_style = dict(font=font, bg="#252b36", fg=FG, activebackground="#323a4a",
                     activeforeground=FG, relief="flat", bd=0,
                     highlightthickness=0, padx=9, pady=2, cursor="hand2",
                     takefocus=0)
    btn_start = tk.Button(ctrl, text="启动", command=start_click, **btn_style)
    btn_pause = tk.Button(ctrl, text="暂停", command=pause_click, **btn_style)
    btn_stop = tk.Button(ctrl, text="停止全部", command=stop_click, **btn_style)
    for b in (btn_start, btn_pause, btn_stop):
        b.pack(side="left", padx=(0, 6))
    hint_lbl = tk.Label(ctrl, text="", font=font, fg=DIM, bg=BG, anchor="e")
    hint_lbl.pack(side="right")

    # ---- 拖动 / 右键菜单 ----
    drag = {"dx": 0, "dy": 0}

    def drag_start(e):
        drag["dx"] = e.x_root - root.winfo_x()
        drag["dy"] = e.y_root - root.winfo_y()

    def drag_move(e):
        root.geometry(f"+{e.x_root - drag['dx']}+{e.y_root - drag['dy']}")

    def bind_drag(w):
        w.bind("<Button-1>", drag_start)
        w.bind("<B1-Motion>", drag_move)

    menu = tk.Menu(root, tearoff=0)
    topmost_var = tk.BooleanVar(master=root, value=True)

    def toggle_top():
        root.attributes("-topmost", bool(topmost_var.get()))

    def open_dir():
        d = mon.state.run_dir
        if d and os.path.isdir(d):
            try:
                if hasattr(os, "startfile"):
                    os.startfile(d)  # type: ignore[attr-defined]
            except OSError as e:
                _gui_log(f"open dir failed: {e}")

    pos_file = _pos_path()

    def on_close():
        try:
            if pos_file:
                with open(pos_file, "w", encoding="utf-8") as f:
                    json.dump({"x": root.winfo_x(), "y": root.winfo_y()}, f)
        except OSError:
            pass
        root.destroy()

    def refresh_now() -> None:
        """清掉扫描缓存，强制重读日志/指标/权重（不等 5–30s 的自动重试）。"""
        mon.discover_at = 0.0
        mon.bc_at = 0.0
        mon.bc_export_at = 0.0
        mon.anchors_at = 0.0
        mon.ckpt_at = 0.0
        mon.proc_at = 0.0
        mon.tail_camp = None
        mon.tail_srv = None
        try:
            mon.rebind_if_needed()
            mon.poll()
        except Exception as e:   # 刷新失败不能拖垮 GUI
            _gui_log(f"refresh failed: {e}")
        _hint("已刷新", COL["running"])

    def restart_monitor() -> None:
        """用同一组参数重启监控进程（面板卡死/状态脏时用）。"""
        try:
            subprocess.Popen(
                [sys.executable, os.path.abspath(__file__)] + sys.argv[1:],
                cwd=BASE)
        except OSError as e:
            messagebox.showerror("重启监控", f"无法启动新的监控进程：{e}")
            return
        on_close()

    menu.add_checkbutton(label="总在最前", variable=topmost_var, command=toggle_top)
    menu.add_separator()
    menu.add_command(label="刷新数据（F5）", command=refresh_now)
    menu.add_command(label="重启监控", command=restart_monitor)
    menu.add_separator()
    menu.add_command(label="启动标准训练（auto）",
                     command=lambda: start_click("auto", "normal"))
    menu.add_command(label="启动狂野训练（auto）",
                     command=lambda: start_click("auto", "wild"))
    menu.add_command(label="启动短训练（normal · 30m）",
                     command=lambda: start_click("short", "normal"))
    menu.add_command(label="启动 BC（最近数据集 · 20 epoch）…",
                     command=start_bc_click)
    menu.add_command(label="暂停 / 继续（全部训练）", command=pause_click)
    menu.add_command(label="停止全部训练", command=stop_click)
    menu.add_separator()
    menu.add_command(label="打开训练目录", command=open_dir)
    menu.add_separator()
    menu.add_command(label="退出", command=on_close)

    def popup(e):
        try:
            menu.tk_popup(e.x_root, e.y_root)
        finally:
            menu.grab_release()

    for w in [outer, inner, head, status_lbl, time_lbl, pct_lbl, bar] + labels:
        bind_drag(w)
        w.bind("<Button-3>", popup)
    for w in [ctrl, btn_start, btn_pause, btn_stop, hint_lbl]:
        w.bind("<Button-3>", popup)
    close_lbl.bind("<Button-1>", lambda e: on_close())
    root.bind("<Escape>", lambda e: on_close())
    root.bind("<F5>", lambda e: refresh_now())

    # ---- 布局/位置 ----
    W = int(540 * scale)
    # 标题 + 大号进度 + 进度条 + 6 行明细 + 控制按钮；留足高度。
    H = int(302 * scale)
    root.update_idletasks()
    sw, sh = root.winfo_screenwidth(), root.winfo_screenheight()
    x, y = sw - W - 24, sh - H - 76
    if pos_file and os.path.isfile(pos_file):
        try:
            with open(pos_file, "r", encoding="utf-8") as f:
                p = json.load(f)
            px, py = int(p.get("x", x)), int(p.get("y", y))
            if 0 <= px <= sw - W and 0 <= py <= sh - H:
                x, y = px, py
        except (OSError, ValueError, json.JSONDecodeError):
            pass
    root.geometry(f"{W}x{H}+{x}+{y}")
    for lbl in labels:
        lbl.configure(wraplength=W - 2 * pad - 2)
    root.deiconify()

    def refresh():
        try:
            mon.rebind_if_needed()
            mon.poll()
            mon.refresh_processes_async()
            st = mon.state
            proc = mon.proc_info or {}
            have_proc = isinstance(proc, dict) and "kinds" in proc
            kinds = proc.get("kinds", {}) if have_proc else {}
            ppo_proc = bool(kinds.get("ppo"))
            bc_proc = bool(kinds.get("bc"))
            anchor_proc = bool(kinds.get("anchor"))
            no_train = have_proc and not ppo_proc and not bc_proc
            _act = []
            if ppo_proc:
                _act.append("PPO")
            if bc_proc:
                _act.append("BC")
            if anchor_proc:
                _act.append("锚点评估")
            if _act:
                proc_txt = "+".join(_act) + " 运行中"
            elif have_proc:
                proc_txt = "无训练进程"
            else:
                proc_txt = ""
            time_lbl.config(text=datetime.now().strftime("%H:%M:%S"))
            if not (st.campaign_log or st.server_log) and not mon.bc:
                if bc_proc or mon.bc_export:
                    if mon.bc_export:
                        e = mon.bc_export
                        label, pct, eta = export_progress(e)
                        teacher = (f" · 老师 {e.get('strength')}"
                                   if e.get("strength") else "")
                        status_lbl.config(text=f"● BC 数据导出中 · {label}",
                                          fg=COL["running"])
                        pct_lbl.config(
                            text=f"BC 导出 {label}"
                                 + (f" · 约剩 {fmt_dur(eta)}" if eta is not None else ""),
                            fg=ACCENT)
                        labels[0].config(
                            text=f"export_bc.gd 运行中 · {e.get('dir', '')}{teacher}；"
                                 "导出完成后自动训练", fg=FG)
                        set_bar(pct or 0.0)
                    else:
                        status_lbl.config(text="● BC 训练中（等待首个 epoch 指标）",
                                          fg=COL["running"])
                        pct_lbl.config(text="BC 启动中…", fg=ACCENT)
                        labels[0].config(text="train_bc.py 运行中，正在加载数据 / 写 metrics…",
                                         fg=FG)
                    set_bar(0.0)
                elif have_proc and ppo_proc:
                    status_lbl.config(text="● PPO 训练启动中（等待日志）", fg=COL["running"])
                    pct_lbl.config(text="启动中…", fg=ACCENT)
                    set_bar(0.0)
                    labels[0].config(text="进程已启动，正在写 campaign.log / 指标…",
                                     fg=FG)
                else:
                    status_lbl.config(text="● 等待训练日志…", fg=DIM)
                    pct_lbl.config(text="等待训练开始…", fg=DIM)
                    set_bar(0.0)
                    bar.itemconfig(bar_rect, fill=DIM)
                    labels[0].config(text="启动训练后会自动接入（每 5s 重试）", fg=DIM)
                for lbl in labels[1:]:
                    lbl.config(text="", fg=DIM)
                if ctl is not None:
                    btn_start.config(
                        state="disabled" if (have_proc and (ppo_proc or bc_proc))
                        else "normal", text="启动")
                    btn_pause.config(
                        state="normal" if (have_proc and (ppo_proc or bc_proc))
                        else "disabled", text="暂停")
                    btn_stop.config(
                        state="normal" if (have_proc and (ppo_proc or bc_proc))
                        else "disabled")
                root.after(int(max(1.0, args.interval) * 1000), refresh)
                return
            text, _, code = mon.status()
            paused = _is_paused()
            ppo_paused = _is_paused("ppo")
            has_ppo = bool(st.campaign_log or st.server_log)
            ppo_ratio, ppo_eta = st.progress()
            bc = mon.bc or {}
            bc_running = bool(bc.get("running")) and (not have_proc or bc_proc)
            bc_ratio = bc.get("progress")
            bc_eta = bc.get("eta_seconds")
            if have_proc:
                ppo_active = ppo_proc
            else:
                ppo_active = has_ppo and code in ("running", "stalled", "paused")

            # 主显示：PPO 在跑→PPO；否则 BC 在跑/导出→BC；再否则显示最近一次。
            bc_proc_view = bool(mon.bc_export or bc_proc)
            if (bc_running or bc_proc_view) and not ppo_active:
                primary = "BC"
            elif has_ppo:
                primary = "PPO"
            elif bc:
                primary = "BC"
            else:
                primary = ""
            bar_color = ACCENT

            if primary == "PPO":
                if ppo_paused:
                    ptxt = (f"PPO {ppo_ratio * 100:.1f}% · 已暂停"
                            if ppo_ratio is not None else "PPO 已暂停")
                    bar_ratio = ppo_ratio or 0.0
                    pf, bar_color = COL["stalled"], COL["stalled"]
                elif st.ended:
                    dur = (st.ended_at - st.started_at) \
                        if (st.ended_at and st.started_at) else float(st.elapsed)
                    ptxt = f"PPO 已结束 · 总时长 {fmt_dur(dur)}"
                    bar_ratio, pf, bar_color = 1.0, DIM, DIM
                elif no_train or code == "stopped":
                    if ppo_ratio is not None:
                        ptxt = f"PPO 已停止 · 最后进度 {ppo_ratio * 100:.1f}%"
                        bar_ratio = ppo_ratio
                    else:
                        ptxt, bar_ratio = "PPO 已停止", 0.0
                    pf, bar_color = DIM, DIM
                elif st.remaining() < 0:
                    ptxt = (f"PPO {ppo_ratio * 100:.0f}% · 已到时间盒，等待本波收尾"
                            if ppo_ratio is not None else "已到时间盒，等待本波收尾")
                    bar_ratio = ppo_ratio or 0.0
                    pf, bar_color = COL["stalled"], COL["stalled"]
                elif code == "stalled":
                    age = time.time() - st.last_activity if st.last_activity else 0
                    ptxt = (f"PPO {ppo_ratio * 100:.1f}% · {fmt_age(age)}无更新"
                            if ppo_ratio is not None else f"PPO 无更新 {fmt_age(age)}")
                    bar_ratio, pf = (ppo_ratio or 0.0), COL["stalled"]
                    bar_color = COL["stalled"]
                elif ppo_ratio is not None:
                    ptxt = f"PPO 进度 {ppo_ratio * 100:.1f}%"
                    if ppo_eta is not None:
                        ptxt += f"   预计还剩 {fmt_dur(ppo_eta)}"
                    bar_ratio, pf = ppo_ratio, ACCENT
                else:
                    ptxt, bar_ratio, pf = "PPO 进度 —", 0.0, DIM
                set_bar(bar_ratio)
                bar.itemconfig(bar_rect, fill=bar_color)
                pct_lbl.config(text=ptxt, fg=pf)
                if no_train:
                    status_lbl.config(
                        text="● 锚点评估中（没有训练在运行）" if anchor_proc
                        else "● 没有训练在运行",
                        fg=COL["stalled"] if anchor_proc else DIM)
                else:
                    status_lbl.config(
                        text="● " + ("已暂停（墙钟仍在走）" if ppo_paused else text),
                        fg=COL["stalled"] if ppo_paused else COL.get(code, DIM))
            elif primary == "BC":
                if bc_proc_view:
                    e = mon.bc_export or {}
                    if e:
                        label, pct, eta = export_progress(e)
                        teacher = (f" · 老师 {e.get('strength')}"
                                   if e.get("strength") else "")
                        ptxt = f"BC 导出中 · {label}"
                        if eta is not None:
                            ptxt += f" · 约剩 {fmt_dur(eta)}"
                        status_lbl.config(text=f"● BC 数据导出中 · {label.split()[0]}",
                                          fg=COL["running"])
                        labels[0].config(
                            text=_short(f"export_bc.gd · {e.get('dir', '')}{teacher}"),
                            fg=FG)
                        labels[1].config(
                            text="导出完成后自动训练；metrics 出现后切换到训练进度",
                            fg=DIM)
                    else:
                        ptxt = "BC 训练中（等待首个 epoch 指标）"
                        status_lbl.config(text="● BC 训练中", fg=COL["running"])
                        labels[0].config(
                            text="train_bc.py 运行中，正在加载数据 / 写 metrics…",
                            fg=FG)
                        labels[1].config(text="", fg=DIM)
                    pct_lbl.config(text=ptxt, fg=ACCENT)
                    bar_ratio, bar_color = (pct if e else 0.0), ACCENT
                elif bc_running:
                    ptxt = (f"BC 进度 {bc_ratio * 100:.1f}%"
                            if bc_ratio is not None else "BC 训练中")
                    if bc_eta is not None:
                        ptxt += f"   预计还剩 {fmt_dur(bc_eta)}"
                    elif bc.get("epoch", 0) == 0:
                        ptxt += "   预计计算中（等待首个 epoch）"
                    if bc.get("paused"):
                        ptxt += " · 已暂停"
                    bar_ratio = bc_ratio or 0.0
                    pct_lbl.config(text=ptxt, fg=COL["stalled"]
                                   if bc.get("paused") else ACCENT)
                    status_lbl.config(
                        text="● BC " + ("已暂停" if bc.get("paused")
                                        else f"训练中（{fmt_age(bc.get('age', 0))}前更新）"),
                        fg=COL["stalled"] if bc.get("paused") else COL["running"])
                    bar_color = COL["stalled"] if bc.get("paused") else ACCENT
                elif bc.get("done"):
                    _done_lbl = ("BC 已完成" if bc.get("age", 0) < 3600
                                 else "BC 最近一次")
                    ptxt = (f"{_done_lbl} · ep{bc.get('epoch', 0)}/"
                            f"{bc.get('epochs_planned', 0)} · "
                            f"top1 {bc.get('val_top1', 0) * 100:.2f}%")
                    pct_lbl.config(text=ptxt, fg=DIM)
                    status_lbl.config(text="● BC 已完成", fg=DIM)
                    bar_ratio, bar_color = 1.0, DIM
                else:
                    ptxt = (f"BC 已停止 · ep{bc.get('epoch', 0)}/"
                            f"{bc.get('epochs_planned', 0)}")
                    pct_lbl.config(text=ptxt, fg=COL["stopped"])
                    status_lbl.config(text="● BC 已停止", fg=COL["stopped"])
                    bar_ratio, bar_color = (bc_ratio or 0.0), DIM
                set_bar(bar_ratio)
                bar.itemconfig(bar_rect, fill=bar_color)
                if no_train:
                    status_lbl.config(
                        text="● 锚点评估中（没有训练在运行）" if anchor_proc
                        else "● 没有训练在运行",
                        fg=COL["stalled"] if anchor_proc else DIM)
            else:
                pct_lbl.config(text="等待训练开始…" if not bc else "进度 —", fg=DIM)
                status_lbl.config(text="● 等待训练日志…", fg=DIM)
                set_bar(0.0)
                bar.itemconfig(bar_rect, fill=DIM)

            upd_pm, dec_s = st.rates()
            if primary == "BC" and not bc_proc_view:
                # 主显示是 BC 时，明细行让给 BC；第 5 行显示 PPO 状态。
                ep_txt = (f"{bc.get('epoch', 0)}/{bc.get('epochs_planned', 0)}"
                          if bc.get("epochs_planned") else str(bc.get("epoch", 0)))
                labels[0].config(
                    text=_short(f"BC epoch {ep_txt} · {fmt_num(bc.get('rows', 0))} 行 · "
                                f"平均 {bc.get('avg_epoch', 0):.0f}s/epoch"), fg=FG)
                labels[1].config(
                    text=_short(f"val_loss {bc.get('val_loss', 0):.4f} · "
                                f"val_top1 {bc.get('val_top1', 0) * 100:.2f}% · "
                                f"best {bc.get('best_top1', 0) * 100:.2f}%"), fg=FG)
                labels[2].config(
                    text=_short(f"状态 {'训练中' if bc_running else ('已完成' if bc.get('done') else '已停止')}"
                                + (f" · 预计还剩 {fmt_dur(bc_eta)}"
                                   if bc_running and bc_eta is not None else "")), fg=DIM)
                labels[3].config(
                    text=_short(f"指标 {os.path.basename(bc.get('path', ''))} · "
                                f"{fmt_age(bc.get('age', 0))}前更新"), fg=DIM)
                if has_ppo:
                    if st.ended:
                        ppo_txt = "PPO 已结束"
                    elif ppo_ratio is not None:
                        ppo_txt = f"PPO {ppo_ratio * 100:.0f}%"
                        if ppo_eta is not None:
                            ppo_txt += f" · 还剩 {fmt_dur(ppo_eta)}"
                    else:
                        ppo_txt = "PPO 无可读进度"
                else:
                    ppo_txt = "PPO 未在训练"
                labels[4].config(text=_short(ppo_txt), fg=DIM)
                labels[5].config(
                    text=_short(f"{os.path.basename(bc.get('path', ''))}"
                                + (f" · {proc_txt}" if proc_txt else " · 右键菜单")),
                    fg=DIM)
            else:
                wave = f"wave {st.wave_current}" if st.wave_current else f"wave {st.last_wave}"
                if st.waves_planned > 0:
                    wave += f"（上限 {st.waves_planned}）"
                if mon.actors_total > 0:
                    wave += f" · actor {mon.actors_done}/{mon.actors_total}"
                if mon.actors_target > 0:
                    wave += (f" · 局 {fmt_num(mon.actors_games)}/"
                             f"{fmt_num(mon.actors_target)}")
                if st.wave_current and st.wave_started_at > 0:
                    wave += f" · 本波 {fmt_dur(time.time() - st.wave_started_at)}"
                steps = fmt_num(st.steps_total) + ("" if st.steps_exact else "≈")
                labels[0].config(
                    text=_short(f"{wave} · 更新 {st.updates} · 决策 {steps}"), fg=FG)
                labels[1].config(
                    text=_short(f"{upd_pm:.1f} 更新/分 · {fmt_num(dec_s)} 决策/s"),
                    fg=FG)
                best = mon.anchors.get("best_wr") if mon.anchors else st.best_wr
                best_txt = f"{best * 100:.1f}%" if best > 0 else "—"
                labels[2].config(
                    text=_short(f"best {best_txt} · pg {st.pg:+.3f} · "
                                f"v {st.v:.3f} · ent {st.ent:.3f}"), fg=FG)
                labels[3].config(
                    text=_short(f"延迟 {st.lat_avg:.2f}ms · 推理 {st.lat_infer:.2f}ms · "
                                f"batch {st.last_batch} · amend {st.amends}"), fg=DIM)
                if bc:
                    bep = (f"{bc.get('epoch', 0)}/{bc.get('epochs_planned', 0)}"
                           if bc.get("epochs_planned") else str(bc.get("epoch", 0)))
                    if bc_running:
                        bpt = (f" {bc_ratio * 100:.0f}%" if bc_ratio is not None else "")
                        bet = (f" · 还剩 {fmt_dur(bc_eta)}"
                               if bc_eta is not None else "")
                        labels[4].config(
                            text=_short(f"BC 训练中{bpt} · ep{bep}{bet} · "
                                        f"top1 {bc.get('val_top1', 0) * 100:.1f}%"),
                            fg=FG)
                    elif bc.get("done"):
                        _age = bc.get("age", 0)
                        labels[4].config(
                            text=_short(f"BC 最近一次 ep{bep} · "
                                        f"top1 {bc.get('val_top1', 0) * 100:.2f}%"
                                        + (f" · {fmt_age(_age)}前"
                                           if _age >= 3600 else "")),
                            fg=DIM)
                    else:
                        labels[4].config(
                            text=_short(f"BC 最近 ep{bep} · "
                                        f"top1 {bc.get('val_top1', 0) * 100:.1f}% · "
                                        f"{fmt_age(bc.get('age', 0))}前"), fg=DIM)
                else:
                    labels[4].config(text="BC 无指标记录", fg=DIM)
                age = time.time() - st.last_activity if st.last_activity else 0
                name = os.path.basename(st.run_dir.rstrip("/\\")) or ""
                tail = f" · {proc_txt}" if proc_txt else " · 右键菜单"
                labels[5].config(
                    text=_short(f"{name} · {fmt_age(age)}前活动{tail}"), fg=DIM)

            # 按钮状态
            if ctl is not None:
                busy = (ppo_proc or bc_proc) if have_proc else (ppo_active or bc_running)
                btn_start.config(state="disabled" if (busy or paused) else "normal",
                                 text="启动")
                btn_pause.config(text="继续" if paused else "暂停",
                                 state="normal" if (busy or paused) else "disabled")
                btn_stop.config(state="normal" if (busy or paused) else "disabled")
                if paused:
                    _hint("暂停中：deadline 仍在走", COL["stalled"])
                elif str(hint_lbl.cget("text")).startswith("已暂停"):
                    _hint("", DIM)
            root.after(int(max(1.0, args.interval) * 1000), refresh)
        except Exception:
            import traceback
            _gui_log(traceback.format_exc())
            status_lbl.config(text="● 监控异常（详见临时目录日志）", fg=COL["stopped"])
            root.after(5000, refresh)

    refresh()
    try:
        root.mainloop()
    except KeyboardInterrupt:
        pass
    return 0


def selftest() -> int:
    """不依赖日志的解析自检：--selftest。"""
    st = State()
    st.feed_campaign("=== campaign start 2026-11-25 10:00:00 max=3600s "
                     "init=a.pt out=/tmp/out.pt")
    st.feed_campaign("--- wave 1 start 10:00:10")
    st.feed_campaign("--- wave 1 done 10:20:10 updates=60")
    st.feed_campaign("--- anchor w1 wr=0.813 best=0.813 (x.pt)")
    st.feed_server("PPO update #60 episodes=300 steps=8192 total=491520 "
                   "pg=-0.02 v=0.12 ent=0.55 kl=0.004 pool_games=12 "
                   "pool_wr=0.583 elapsed=1200s")
    st.feed_server("[lat] avg=1.20ms infer=0.80ms n=491600 last_batch=2 amend=4")
    errs = []
    if st.updates != 60:
        errs.append(f"updates={st.updates}")
    if st.steps_total != 491520 or not st.steps_exact:
        errs.append(f"steps={st.steps_total} exact={st.steps_exact}")
    if st.waves_done != 1 or st.wave_current != 0:
        errs.append(f"waves={st.waves_done}/{st.wave_current}")
    if abs(st.best_wr - 0.813) > 1e-9:
        errs.append(f"best={st.best_wr}")
    if st.lat_n != 491600 or st.amends != 4 or st.last_batch != 2:
        errs.append(f"lat={st.lat_n}/{st.amends}/{st.last_batch}")
    if abs(st.pool_wr - 0.583) > 1e-9 or st.pool_games != 12:
        errs.append(f"pool={st.pool_games}/{st.pool_wr}")

    st2 = State()
    now = datetime.now()
    hhmm = lambda sec: (now - timedelta(seconds=sec)).strftime("%H:%M:%S")
    st2.feed_campaign(
        f"=== campaign start {(now - timedelta(seconds=600)).strftime('%F %H:%M:%S')} "
        "max=3600s waves=4 init=a.pt out=b.pt")
    st2.feed_campaign(f"--- wave 1 start {hhmm(500)}")
    st2.feed_campaign(f"--- wave 1 done {hhmm(100)} updates=10")
    st2.feed_campaign(f"--- wave 2 start {hhmm(100)}")
    ratio, eta = st2.progress()
    if st2.waves_planned != 4:
        errs.append(f"waves_planned={st2.waves_planned}")
    if ratio is None or not (0.1 < ratio < 0.3):
        errs.append(f"progress={ratio}")
    if eta is None or not (0 < eta < 3600):
        errs.append(f"eta={eta}")

    # 监控数据源必须排除开发期产物，否则冒烟/回收站会盖掉正式状态。
    if not _is_dev_artifact("data/bc/_smoke_cap_metrics.json"):
        errs.append("dev artifact _smoke not filtered")
    if not _is_dev_artifact("data/bc/_trash_20261126/std_v2_partial/x.jsonl.gz"):
        errs.append("dev artifact _trash not filtered")
    if _is_dev_artifact("data/bc/bc_model_v2_20261126_metrics.json"):
        errs.append("normal metrics filtered by mistake")

    if errs:
        print("SELFTEST FAIL: " + ", ".join(errs))
        return 1
    print("SELFTEST OK")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="低开销 AI 训练监控（只读日志增量）")
    ap.add_argument("--run-dir", default="", help="指定一次训练目录（含 campaign.log）")
    ap.add_argument("--root", action="append", default=[],
                    help="搜索根目录，可重复；默认 data/ppo_std 与 data/ppo")
    ap.add_argument("--campaign-log", default="")
    ap.add_argument("--server-log", default="", help="手工运行 ppo_server 的重定向日志")
    ap.add_argument("--bc-glob", action="append", default=[],
                    help="BC 指标 glob（相对仓库根），可重复")
    ap.add_argument("--no-bc", action="store_true")
    ap.add_argument("--interval", type=float, default=1.0,
                    help="刷新秒数（默认 1s；日志仍是增量读取）")
    ap.add_argument("--tail-bytes", type=int, default=262144)
    ap.add_argument("--once", action="store_true", help="只打印一次（JSON/面板默认一次）")
    ap.add_argument("--watch", action="store_true",
                    help="配合 --json/--compact 持续输出（NDJSON/状态条）")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--compact", action="store_true")
    ap.add_argument("--no-color", dest="color", action="store_false")
    ap.add_argument("--selftest", action="store_true", help="解析器自检后退出")
    ap.add_argument("--tk", action="store_true", help="无边框置顶悬浮窗（Tkinter）")
    ap.add_argument("--alpha", type=float, default=0.94, help="悬浮窗不透明度 0.25–1.0")
    ap.add_argument("--scale", type=float, default=1.0, help="悬浮窗缩放 0.7–2.0")
    ap.set_defaults(color=True)
    args = ap.parse_args()
    if args.selftest:
        return selftest()
    args.interval = max(1.0, args.interval)
    # 显式指定日志/目录时不要自动切到别的训练。
    args.fixed_run = bool(args.run_dir or args.campaign_log or args.server_log)
    if not args.bc_glob:
        args.bc_glob = ["data/bc/*_metrics.json", "data/bc/*/*_metrics.json"]

    if os.name == "nt":
        try:
            os.system("")          # 打开 Windows 控制台的 ANSI 支持
        except Exception:
            args.color = False
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

    mon = Monitor(args)
    if args.tk:
        return run_tk(mon, args)
    if not mon.disc:
        # 没有 PPO campaign.log 时，BC 导出/训练仍应可见（例如新卡组补数据）。
        mon.poll()
        if not (mon.bc or mon.bc_export):
            print("未找到训练日志：默认搜索 data/ppo_std、data/ppo 下的 campaign.log。", file=sys.stderr)
            print("手工运行请用 --server-log <日志路径> 或 --run-dir <目录>。", file=sys.stderr)
            return 2

    def tick() -> None:
        mon.poll()

    if args.json:
        if args.once or not args.watch:
            tick()
            print(mon.as_json())
            return 0
        try:
            while True:
                tick()
                print(mon.as_json(), flush=True)
                time.sleep(args.interval)
        except KeyboardInterrupt:
            return 0

    if args.once or (not args.watch and not sys.stdout.isatty()):
        tick()
        print(mon.compact() if args.compact else mon.render())
        return 0

    hide = "\x1b[?25l"
    show = "\x1b[?25h"
    sys.stdout.write(hide)
    try:
        while True:
            tick()
            body = mon.compact() if args.compact else mon.render()
            # 光标回左上，逐行清尾，减少整屏闪烁。
            out = ["\x1b[H"]
            for ln in body.splitlines():
                out.append(ln + "\x1b[K\n")
            out.append("\x1b[J")
            sys.stdout.write("".join(out))
            sys.stdout.flush()
            time.sleep(args.interval)
    except KeyboardInterrupt:
        pass
    finally:
        sys.stdout.write(show + "\x1b[J\n")
        sys.stdout.flush()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())