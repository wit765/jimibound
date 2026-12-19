#!/usr/bin/env python3
"""PPO 训练看门狗：异常告警 → 自动修复 → 自动重跑（纯标准库，2026-11-25）。

设计目标：
  · 只读「增量 tail」，不重读全文（13MB 的 campaign_server.log 也不卡）；
  · WARN 只记录不打断训练；CRIT 才停训练 → 选健康权重 → 用同参数重跑；
  · 重启有上限（默认 3 次），超过后停在 CRIT 等人工，避免死循环烧掉整夜；
  · 每一次判定与动作都落盘，手机/脚本可直接读 status.json。

判据：
  CRIT · 训练根进程消失，而 campaign 尚未正常结束
  CRIT · 服务器日志 15 分钟无新增（卡死）
  CRIT · 日志出现 nan / inf / Traceback / 权重加载失败 / 保存失败
  CRIT · |pg| > 5 连续 3 次，或 skip>0 连续 6 次
  WARN · 5 分钟无 update；ent < 0.25 连续 5 次；单次 pg 尖峰；SCRIPT ERROR 增量

用法：
  .venv/Scripts/python.exe tools/train_watchdog.py --once           # 判一次
  .venv/Scripts/python.exe tools/train_watchdog.py --loop           # 常驻（60s）
  .venv/Scripts/python.exe tools/train_watchdog.py --once --dry-run # 只看不动手
  .venv/Scripts/python.exe tools/train_watchdog.py --status         # 打印最近状态
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

try:
    import train_ctl as _ctl
except Exception:  # 控制模块缺失 → 只能告警
    _ctl = None

RE_UPDATE = re.compile(
    r"PPO update #(?P<n>\d+).*?pg=(-?[\d.]+)\s+v=([\d.]+)\s+ent=([\d.]+)"
    r"\s+kl=([\d.]+)(?:\s+akl=[\d.]+)?(?:\s+early@\d+)?\s+skip=(\d+)")
RE_START = re.compile(
    r"=== campaign start (?P<ts>\S+ \S+) max=(?P<max>\d+)s(?: waves=(?P<waves>\d+))?")
RE_END = re.compile(r"=== campaign end")
RE_BAD = re.compile(r"\b(nan|NaN|inf|Inf)\b|Traceback|权重.*(失败|损坏)|CUDA error")
RE_SCRIPT_ERR = re.compile(r"SCRIPT ERROR")
# 启动即失败：这类错误是确定性的，重启 N 次也一样，不能消耗重启额度。
# 典型：actor 与 server 读的 scripts/ 不是同一份 → 观测维度/schema 不匹配。
RE_FATAL = re.compile(
    r"schema 不兼容|观测.*不兼容|Address already in use|ModuleNotFoundError"
    r"|No such file or directory|ImportError|checkpoint.*(不兼容|无法)")

# 阈值
IDLE_WARN = 300          # 5 分钟无 update
IDLE_CRIT = 900          # 15 分钟无日志增长
# 阈值可按 run 调整：从高熵 run 漂移过来（如 BC-s2 冷启 ent≈0.12）时会全程误报「熵塌缩」。
ENT_LOW = float(os.environ.get("WATCHDOG_ENT_LOW", "0.25"))
ENT_LOW_STREAK = 5
PG_SPIKE = 5.0
PG_SPIKE_STREAK = 3
PG_EXTREME = 100.0       # 单次极端尖峰：负 advantage × 被钳到 e^20 的 ratio
SKIP_STREAK = 6


def now_s() -> float:
    return time.time()


def _pid_alive(pid: int) -> bool:
    """进程是否还活着（锁的持有者判活；跨平台，失败时保守当作已死）。"""
    if pid <= 0:
        return False
    try:
        if os.name == "nt":
            import ctypes
            k32 = ctypes.windll.kernel32
            # PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE 兜底
            h = k32.OpenProcess(0x1000, False, pid) or k32.OpenProcess(0x00100000, False, pid)
            if not h:
                return False
            try:
                code = ctypes.c_ulong()
                if k32.GetExitCodeProcess(h, ctypes.byref(code)):
                    return code.value == 259   # STILL_ACTIVE
                return True
            finally:
                k32.CloseHandle(h)
        os.kill(pid, 0)
        return True
    except Exception:  # noqa: BLE001
        return False


def ts() -> str:
    return datetime.now().strftime("%F %T")


class Tail:
    """按字节增量读取，文件被截断/轮转时自动重置。"""

    def __init__(self, path: str, start_off: int = -1):
        self.path = path
        self.off = 0
        self.inode = None
        self.reads = 0
        self.start_off = start_off   # -1 = 首轮只回看 256KB；>=0 = 从该偏移续读

    def read(self) -> list[str]:
        if not os.path.isfile(self.path):
            return []
        st = os.stat(self.path)
        key = (st.st_ino, st.st_dev)
        if self.inode is None:
            self.inode = key
            if self.start_off >= 0:
                # 续读：文件没变短才信这个偏移（被截断过就从头来）
                self.off = self.start_off if st.st_size >= self.start_off else 0
            else:
                # 首轮只回看 256KB，避免一上来读整份历史
                self.off = max(0, st.st_size - 262144)
        elif key != self.inode or st.st_size < self.off:
            self.inode = key
            self.off = 0
        if st.st_size <= self.off:
            self.mtime = st.st_mtime
            return []
        with open(self.path, "rb") as f:
            f.seek(self.off)
            chunk = f.read()
            self.off = f.tell()
        self.mtime = st.st_mtime
        self.reads += 1
        return chunk.decode("utf-8", "replace").splitlines()

    mtime = 0.0

class Watchdog:
    def __init__(self, run_dir: str, args):
        self.run_dir = run_dir
        self.args = args
        self.wd_dir = os.path.join(run_dir, "watchdog")
        os.makedirs(self.wd_dir, exist_ok=True)
        self.alert_path = os.path.join(self.wd_dir, "alerts.log")
        self.state_path = os.path.join(self.wd_dir, "status.json")
        self.srv_log = os.path.join(run_dir, "campaign_server.log")
        self.camp_log = os.path.join(run_dir, "campaign.log")
        self.ups = 0
        self.ent_low = 0
        self.pg_spike = 0
        self.skip_streak = 0
        self.pg_extreme = 0
        self.script_err_total = 0
        # 以服务器日志最后写入时间为基线：看门狗自身重启时不会把「已经卡死」误判成正常
        try:
            self.last_update_at = os.path.getmtime(self.srv_log)
        except OSError:
            self.last_update_at = now_s()
        self.grace_until = 0.0
        self.restarts = 0
        self.campaign_done = False
        self.fatal = False   # 出现不可自愈的启动错误 → 停止自动重跑
        self.last_metrics: dict = {}
        self.state = self._load_state()
        # 续读偏移：进程重启后不会把历史 nan 当成本轮新异常（否则每轮都重启）
        self.tail_srv = Tail(self.srv_log, int(self.state.get("srv_off", -1)))
        self.tail_camp = Tail(self.camp_log, int(self.state.get("camp_off", -1)))

    # ---------- 单实例 ----------
    def _lock_path(self) -> str:
        return os.path.join(self.wd_dir, "wd.lock")

    def acquire(self) -> bool:
        """同一 run 目录只允许一个看门狗在跑（常驻 + 定时兜底不会双重重启）。

        2026-11-26 事故：只看 180 秒心跳不看持有者是否活着 —— 抢到锁的进程一死
        就留下死锁文件，把真正在跑的常驻看门狗顶掉（00:32 起夜里有 20 分钟无人监控）。
        现改为「持有者进程还活着才拒绝」，并允许死锁立即接管。
        """
        lp = self._lock_path()
        try:
            if os.path.isfile(lp):
                other = -1
                try:
                    other = int(open(lp, encoding="utf-8").read().split()[0])
                except Exception:
                    other = -1
                fresh = now_s() - os.path.getmtime(lp) < 180
                if other != os.getpid():
                    if other > 0 and _pid_alive(other):
                        return False
                    if other <= 0 and fresh:
                        return False
                    # 持有者已死 → 归我，不问心跳新旧
            with open(lp, "w", encoding="utf-8") as f:
                f.write("%d %s" % (os.getpid(), ts()))
        except OSError:
            return True
        return True

    def release(self) -> None:
        """退出时把属于自己的锁摘掉，避免残留死锁把下一任挤出去。"""
        try:
            lp = self._lock_path()
            if not os.path.isfile(lp):
                return
            pid = int(open(lp, encoding="utf-8").read().split()[0])
            if pid == os.getpid():
                os.remove(lp)
        except Exception:  # noqa: BLE001
            pass

    def heartbeat(self) -> None:
        try:
            os.utime(self._lock_path(), None)
        except OSError:
            pass

    # ---------- 落盘 ----------
    def _load_state(self) -> dict:
        try:
            with open(self.state_path, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return {"restarts": 0, "history": []}

    def _save_state(self) -> None:
        self.state["updated"] = ts()
        self.state["restarts"] = self.restarts
        self.state["campaign_done"] = self.campaign_done
        self.state["updates"] = self.ups
        self.state["last_metrics"] = self.last_metrics
        self.state["run_dir"] = self.run_dir
        self.state["srv_off"] = self.tail_srv.off
        self.state["camp_off"] = self.tail_camp.off
        try:
            tmp = self.state_path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(self.state, f, ensure_ascii=False, indent=1)
            os.replace(tmp, self.state_path)
        except OSError:
            pass
        self.heartbeat()   # 心跳跟状态一起刷新，grace/done 阶段也不会让锁过期

    def alert(self, level: str, event: str, detail: str = "", action: str = "") -> None:
        line = "[%s] %-4s %s" % (ts(), level, event)
        if detail:
            line += " | " + detail
        if action:
            line += " | 动作: " + action
        print(line, flush=True)
        try:
            with open(self.alert_path, "a", encoding="utf-8") as f:
                f.write(line + "\n")
        except OSError:
            pass
        self.state.setdefault("history", []).append(
            {"t": ts(), "level": level, "event": event,
             "detail": detail, "action": action})
        self.state["history"] = self.state["history"][-200:]

    # ---------- 解析 ----------
    def _scan(self) -> None:
        for ln in self.tail_camp.read():
            m_start = RE_START.search(ln)
            if m_start:
                self.campaign_done = False   # 同目录又开了一轮 → 重新监控
                self.fatal = False           # 新一轮重启重跑，清掉上一轮的不可自愈标记
                # 重启参数从 start 行回填（manifest 没有 waves；旧默认 40 会让
                # 长训在第一次 watchdog 重启后提前 24h 收工）。
                if m_start.group("waves"):
                    self.state["waves"] = int(m_start.group("waves"))
                    self._save_state()
            if RE_END.search(ln):
                self.campaign_done = True
        for ln in self.tail_srv.read():
            if RE_SCRIPT_ERR.search(ln):
                self.script_err_total += 1
                continue
            if RE_FATAL.search(ln) and "PPO update" not in ln:
                if not self.fatal:
                    self.fatal = True
                    self.alert("CRIT", "服务端启动即失败（不可自愈）", ln.strip()[:200],
                               "停止自动重跑：重启同一套代码只会复现，需人工修代码树/权重维度")
                continue
            if RE_BAD.search(ln) and "PPO update" not in ln:
                self._crit("数值异常", ln.strip()[:200])
                continue
            m = RE_UPDATE.search(ln)
            if not m:
                continue
            self.ups += 1
            # 首轮会把历史 update 也读进来（只看指标），不能拿它刷新「最近更新时刻」
            if self.tail_srv.reads >= 1:
                self.last_update_at = now_s()
            pg = float(m.group(2))
            ent = float(m.group(4))
            skip = int(m.group(6))
            self.last_metrics = {"update": int(m.group(1)), "pg": pg,
                                 "ent": ent, "skip": skip, "t": ts()}
            self.ent_low = self.ent_low + 1 if ent < ENT_LOW else 0
            self.pg_spike = self.pg_spike + 1 if abs(pg) > PG_SPIKE else 0
            self.skip_streak = self.skip_streak + 1 if skip > 0 else 0
            if self.ent_low == ENT_LOW_STREAK:
                self.alert("WARN", "熵塌缩", "ent=%.4f 连续 %d 次" % (ent, self.ent_low),
                           "建议下次重启时提高 entropy bonus / 降 lr")
            if self.pg_spike >= PG_SPIKE_STREAK:
                self._crit("pg 连续尖峰", "pg=%.2f 连续 %d 次" % (pg, self.pg_spike))
            if self.skip_streak == SKIP_STREAK:
                self._crit("update 连续跳过", "skip>0 连续 %d 次" % self.skip_streak)
            if abs(pg) > PG_EXTREME:
                # |pg|>100 只可能来自「负 advantage × 极大 ratio」的悲观 min 分支，
                # 梯度已被 grad_clip 截断，不至于写坏权重；但要盯住频次是否上升。
                self.pg_extreme += 1
                self.alert("WARN", "pg 极端尖峰",
                           "pg=%.1f（累计第 %d 次，梯度已按 grad_clip 截断）"
                           % (pg, self.pg_extreme))

    # ---------- 判定 ----------
    def tick(self) -> None:
        self._scan()
        if self.campaign_done:
            self.alert("INFO", "训练已正常结束", "campaign end 已出现")
            self._save_state()
            return
        if now_s() < self.grace_until:
            self._save_state()
            return

        srv_alive = True
        if _ctl is not None:
            try:
                st = _ctl.status()
                srv_alive = bool(st.get("kinds", {}).get("ppo"))
            except Exception:
                srv_alive = True
        if not srv_alive:
            self._crit("训练进程消失", "train_ctl 未找到 ppo 训练根进程")
            return

        # 卡死：服务器日志完全停止写入（lat 行每几秒一条，停写 = 进程假死）
        try:
            log_idle = now_s() - os.path.getmtime(self.srv_log)
        except OSError:
            log_idle = 0.0
        if log_idle > IDLE_CRIT:
            self._crit("训练卡死",
                       "服务器日志 %.0f 秒无写入（阈值 %d）" % (log_idle, IDLE_CRIT))
            return

        idle = now_s() - self.last_update_at
        if idle > IDLE_WARN and idle % 300 < self.args.interval:
            self.alert("WARN", "update 变慢", "%.0f 秒无 update" % idle)

        size = os.path.getsize(self.srv_log) if os.path.isfile(self.srv_log) else 0
        self.state["srv_bytes"] = size
        self._save_state()

    # ---------- 修复 ----------
    def _crit(self, event: str, detail: str) -> None:
        if self.fatal:
            self.alert("CRIT", event, detail,
                       "已有不可自愈的启动错误，停止自动重跑，等待人工介入")
            self._save_state()
            return
        if self.args.dry_run:
            self.alert("CRIT", event, detail, "dry-run：未执行")
            self._save_state()
            return
        if self.restarts >= self.args.max_restarts:
            self.alert("CRIT", event, detail,
                       "重启次数已达上限 %d，停止自动修复，等待人工介入" % self.restarts)
            self._save_state()
            return
        self.restarts += 1
        numeric = event in ("数值异常", "pg 连续尖峰", "update 连续跳过")
        ok, msg = self._restart(prefer_snapshot=numeric)
        self.alert("CRIT" if not ok else "FIX", event, detail,
                   ("重启失败：" + msg) if not ok else msg)
        self._save_state()

    def _pick_init(self, prefer_snapshot: bool = False) -> tuple[str, str]:
        """选一个仍可用的权重。

        数值类异常（nan / pg 尖峰 / skip）优先回滚到最近一次 --snapshot-every 快照
        （最多损失几十个 update），避免拿已经坏掉的 out 当 init 再崩一次；
        进程被杀/卡死则直接用 out，训练量损失最小。
        """
        out = self.state.get("out", "")
        snap: list[str] = []
        if out:
            d = os.path.dirname(out)
            try:
                for f in os.listdir(d):
                    m = re.search(r"_u(\d+)\.pt$", f)
                    if m:
                        snap.append((int(m.group(1)), os.path.getmtime(
                            os.path.join(d, f)), os.path.join(d, f)))
                snap.sort(reverse=True)   # 按 update 序号降序，不按 mtime（写入中的档最不可信）
            except OSError:
                pass
        snaps = [p for _n, _m, p in snap]
        cands = (snaps + [out]) if prefer_snapshot else ([out] + snaps)
        for c in cands:
            if c and os.path.isfile(c) and os.path.getsize(c) > 512 * 1024:
                kind = "快照" if c in snaps else "当前权重"
                return c, "续训自%s %s" % (kind, os.path.basename(c))
        return self.state.get("init", ""), "退回原始 init"

    def _restart(self, prefer_snapshot: bool = False) -> tuple[bool, str]:
        bash = _ctl.find_bash() if _ctl else None
        if not bash:
            return False, "找不到 Git Bash"
        try:
            if _ctl is not None:
                _ctl.stop_training()
        except Exception as e:  # noqa: BLE001
            return False, "停止旧训练失败：%s" % e
        # 保留现场，别让新一轮把历史日志截断后无从追溯
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        try:
            if os.path.isfile(self.srv_log):
                os.replace(self.srv_log,
                           os.path.join(self.wd_dir, "campaign_server_%s.log" % stamp))
        except OSError:
            pass
        init, why = self._pick_init(prefer_snapshot)
        out = self.state.get("out", "")
        if not init or not out:
            return False, "缺少 init/out 配置，无法重跑"
        deadline = float(self.state.get("deadline", 0) or 0)
        remain = int(max(1800, deadline - now_s())) if deadline else 43200
        env = os.environ.copy()
        env.update({
            "FORMAT": self.state.get("format", "normal"),
            "INIT": init, "OUT": out,
            "ACTS": str(self.state.get("acts", 6)),
            "GAMES": str(self.state.get("games", 2500)),
            "ANCHOR_EVERY": str(self.state.get("anchor_every", 5)),
            "ANCHOR_GAMES": str(self.state.get("anchor_games", 120)),
            "ANCHOR_WORKERS": str(self.state.get("anchor_workers", 4)),
            "NEW_PENDING": str(self.state.get("new_pending", 0)),
            "WAVES": str(self.state.get("waves", 40)),
            "MAX_SECONDS": str(remain),
            "OPP": str(self.state.get("opp", "easy")),
            "ANCHOR_PAIRS": str(self.state.get("anchor_pairs", "")),
            "SERVER_ARGS": str(self.state.get("server_args", "")),
            "DEVICE": str(self.state.get("device", "cpu")),
            "TRAIN_DEVICE": str(self.state.get("train_device", "cuda")),
            "LOW_PRIO": str(self.state.get("low_prio", 0)),
            "HEUR_ACTORS": str(self.state.get("heur_actors", 1)),
            "HEUR_SEATS": str(self.state.get("heur_seats", "")),
            "MIRROR": str(self.state.get("mirror", 0)),
            "FIRST_MODE": str(self.state.get("first_mode", "alt")),
            "SEAT_ANCHOR": str(self.state.get("seat_anchor", 0)),
        })
        log = os.path.join(self.wd_dir, "restart.log")
        try:
            with open(log, "ab") as f:
                f.write(("\n=== watchdog restart %s init=%s remain=%ds\n"
                         % (stamp, init, remain)).encode("utf-8"))
                subprocess.Popen(
                    [bash, "tools/run_ppo_campaign.sh"], cwd=BASE, env=env,
                    stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT,
                    creationflags=0x08000200)  # CREATE_NO_WINDOW|CREATE_NEW_PROCESS_GROUP
        except Exception as e:  # noqa: BLE001
            return False, "启动失败：%s" % e
        self.grace_until = now_s() + 180
        self.tail_srv = Tail(self.srv_log)
        self.tail_camp = Tail(self.camp_log)
        self.state["srv_off"] = self.tail_srv.off
        self.state["camp_off"] = self.tail_camp.off
        self.last_update_at = now_s()
        self.ent_low = self.pg_spike = self.skip_streak = 0
        return True, "第 %d 次重跑（%s，剩余 %ds）" % (self.restarts, why, remain)

    # ---------- 初始化 ----------
    def bootstrap(self) -> None:
        """从 campaign.log / run.out 还原训练参数，供重跑使用。"""
        if self.state.get("out"):
            return
        start_ts, maxs = "", 43200
        try:
            with open(self.camp_log, "r", encoding="utf-8", errors="replace") as f:
                for ln in f:
                    m = RE_START.search(ln)
                    if m:
                        start_ts, maxs = m.group("ts"), int(m.group("max"))
                    m2 = re.search(r"init=(\S+) out=(\S+)", ln)
                    if m2:
                        self.state["init"] = m2.group(1)
                        self.state["out"] = m2.group(2)
        except OSError:
            pass
        # manifest.json 是本轮 campaign 的完整参数（座位/镜像/塑形/对手池都在
        # server_args 里）。旧实现只回填默认值，看门狗重启会把后手专属配置悄悄
        # 丢掉（2026-12-04 后手长训前补）。
        man_path = os.path.join(os.path.dirname(self.camp_log), "manifest.json")
        try:
            with open(man_path, "r", encoding="utf-8") as f:
                man = json.load(f)
            for k in ("format", "acts", "games", "anchor_every", "anchor_games",
                      "anchor_workers", "new_pending", "waves", "max_seconds",
                      "opp", "anchor_pairs", "server_args", "device",
                      "train_device", "low_prio", "heur_actors", "heur_seats",
                      "mirror", "first_mode", "seat_anchor"):
                if k in man:
                    self.state[k] = man[k]
        except Exception:  # noqa: BLE001
            pass
        self.state.setdefault("format", "normal")
        self.state.setdefault("acts", 6)
        self.state.setdefault("games", 2500)
        self.state.setdefault("anchor_every", 5)
        self.state.setdefault("anchor_games", 120)
        self.state.setdefault("anchor_workers", 4)
        self.state.setdefault("new_pending", 0)
        self.state.setdefault("waves", 40)
        self.state.setdefault("opp", "easy")
        self.state.setdefault("anchor_pairs", "")
        self.state.setdefault("server_args", "")
        self.state.setdefault("device", "cpu")
        self.state.setdefault("train_device", "cuda")
        self.state.setdefault("low_prio", 0)
        self.state.setdefault("heur_actors", 1)
        self.state.setdefault("heur_seats", "")
        self.state.setdefault("mirror", 0)
        self.state.setdefault("first_mode", "alt")
        self.state.setdefault("seat_anchor", 0)
        try:
            t0 = time.mktime(time.strptime(start_ts, "%Y-%m-%d %H:%M:%S"))
        except Exception:
            t0 = os.path.getmtime(self.camp_log) if os.path.isfile(self.camp_log) else now_s()
        self.state["deadline"] = t0 + maxs
        self.state["started"] = ts()
        # 相对路径（data/...）→ 绝对，供子进程与大小校验用
        for k in ("init", "out"):
            v = self.state.get(k, "")
            if v and not os.path.isabs(v):
                self.state[k] = os.path.join(BASE, v)
        self._save_state()


def find_run_dir() -> str:
    root = os.path.join(BASE, "data", "ppo_std")
    best, best_m = "", 0.0
    for d in glob_dirs(root):
        p = os.path.join(d, "campaign_server.log")
        if os.path.isfile(p) and os.path.getmtime(p) > best_m:
            best, best_m = d, os.path.getmtime(p)
    return best


def glob_dirs(root: str) -> list[str]:
    out = []
    if not os.path.isdir(root):
        return out
    for name in os.listdir(root):
        p = os.path.join(root, name)
        if name.startswith("_") or not os.path.isdir(p):
            continue   # _smoke*/_tmp* 是手工冒烟目录，不能当成被监控的正式 run
        out.append(p)
        for sub in ("night", "day", "short"):
            q = os.path.join(p, sub)
            if os.path.isdir(q):
                out.append(q)
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="PPO 训练看门狗")
    ap.add_argument("--run-dir", default="", help="训练输出目录（默认自动找最新的）")
    ap.add_argument("--interval", type=int, default=60)
    ap.add_argument("--once", action="store_true")
    ap.add_argument("--loop", action="store_true")
    ap.add_argument("--dry-run", action="store_true", help="只判定不重启")
    ap.add_argument("--max-restarts", type=int, default=3)
    ap.add_argument("--status", action="store_true")
    ap.add_argument("--set-param", default="", help="key=value，写入状态（重跑参数覆盖）")
    args = ap.parse_args()

    run_dir = args.run_dir or find_run_dir()
    if not run_dir:
        print("找不到训练输出目录（data/ppo_std/*/night 之类）", file=sys.stderr)
        return 2

    if args.status:
        p = os.path.join(run_dir, "watchdog", "status.json")
        print(open(p, encoding="utf-8").read() if os.path.isfile(p) else "（无状态）")
        return 0

    wd = Watchdog(run_dir, args)
    if args.set_param:
        k, _, v = args.set_param.partition("=")
        if k:
            try:
                wd.state[k] = json.loads(v)
            except Exception:
                wd.state[k] = v
            wd._save_state()
        print("已设置 %s=%r" % (k, wd.state.get(k)))
        return 0

    wd.bootstrap()
    if not wd.acquire():
        print("已有看门狗实例在监控 %s（3 分钟内有心跳），本实例退出" % run_dir)
        return 0
    print("看门狗启动 · run=%s · 重启上限=%d · 间隔=%ds%s"
          % (run_dir, args.max_restarts, args.interval,
             " · DRY-RUN" if args.dry_run else ""), flush=True)
    if args.once:
        try:
            wd.tick()
        finally:
            wd.release()
        return 0
    try:
        while True:
            try:
                wd.tick()
            except Exception as e:  # noqa: BLE001
                wd.alert("WARN", "看门狗自身异常", repr(e)[:200], "忽略本轮")
            time.sleep(max(10, args.interval))
    except KeyboardInterrupt:
        return 0
    finally:
        wd.release()


if __name__ == "__main__":
    sys.exit(main())
