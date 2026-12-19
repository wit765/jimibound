#!/usr/bin/env python3
"""AI 训练进程控制（启动 / 暂停 / 继续 / 停止），纯标准库。

供 tools/train_monitor.py --tk 的按钮调用，也可单独命令行使用：

  python tools/train_ctl.py status
  python tools/train_ctl.py start --mode auto --format normal
  python tools/train_ctl.py pause
  python tools/train_ctl.py resume
  python tools/train_ctl.py stop

暂停 = NtSuspendProcess 挂起整棵训练进程树（bash 编排、ppo_server、Godot actor、
锚点评估）。恢复 = NtResumeProcess。注意：MAX_SECONDS/STOP_EPOCH 是墙钟时间，
暂停不会延长训练窗口；长时间暂停后恢复可能已过停止点。
"""
from __future__ import annotations

import argparse
import ctypes
import glob
import json
import os
import shutil
import subprocess
import sys
import time
from ctypes import wintypes

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 训练相关进程的命令行特征（ppo_server --eval 单独跑不参与）。
TRAIN_PATTERNS = (
    "run_ppo_campaign.sh", "train_slot.sh", "ppo_server.py", "ppo_actor.gd",
    "ppo_anchor_eval.sh", "eval_ppo.js", "train_bc.py", "export_bc.gd",
)
EXCLUDE_PATTERNS = ("train_monitor.py", "train_ctl.py")

PS = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"),
                  "System32", "WindowsPowerShell", "v1.0", "powershell.exe")

TH32CS_SNAPPROCESS = 0x00000002
PROCESS_TERMINATE = 0x0001
PROCESS_SUSPEND_RESUME = 0x0800
CREATE_NO_WINDOW = 0x08000000
CREATE_NEW_PROCESS_GROUP = 0x00000200


class PROCESSENTRY32W(ctypes.Structure):
    _fields_ = [
        ("dwSize", wintypes.DWORD),
        ("cntUsage", wintypes.DWORD),
        ("th32ProcessID", wintypes.DWORD),
        ("th32DefaultHeapID", ctypes.POINTER(ctypes.c_ulong)),
        ("th32ModuleID", wintypes.DWORD),
        ("cntThreads", wintypes.DWORD),
        ("th32ParentProcessID", wintypes.DWORD),
        ("pcPriClassBase", ctypes.c_long),
        ("dwFlags", wintypes.DWORD),
        ("szExeFile", ctypes.c_wchar * 260),
    ]


def _state_path() -> str:
    base = os.environ.get("APPDATA") or os.path.expanduser("~")
    d = os.path.join(base, "jimibound")
    try:
        os.makedirs(d, exist_ok=True)
    except OSError:
        return ""
    return os.path.join(d, "train_ctl_state.json")


def _paused_state() -> dict:
    p = _state_path()
    if not p:
        return {}
    try:
        with open(p, "r", encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def is_paused(kind: str | None = None) -> bool:
    """kind=None 全局；"ppo" / "bc" 只看对应训练。"""
    d = _paused_state()
    if not d.get("paused", False):
        return False
    if kind is None:
        return True
    target = str(d.get("target", "all"))
    return target in (kind, "all")


def set_paused(paused: bool, pids: list[int] | None = None,
               target: str = "all") -> None:
    p = _state_path()
    if not p:
        return
    try:
        with open(p, "w", encoding="utf-8") as f:
            json.dump({"paused": bool(paused), "since": time.time(),
                       "pids": pids or [], "target": target}, f)
    except OSError:
        pass


# ---------------- 进程枚举 ----------------
def list_processes() -> list[dict]:
    """PowerShell 查命令行（只在点击按钮时调用，不参与轮询）。"""
    if not os.path.isfile(PS):
        return []
    cmd = (
        "$OutputEncoding=[Console]::OutputEncoding=[Text.UTF8Encoding]::UTF8;"
        "@(Get-CimInstance Win32_Process | "
        "Select-Object ProcessId,ParentProcessId,Name,CommandLine) | "
        "ConvertTo-Json -Compress"
    )
    try:
        out = subprocess.run(
            [PS, "-NoProfile", "-Command", cmd],
            capture_output=True, timeout=20, creationflags=CREATE_NO_WINDOW)
        text = out.stdout.decode("utf-8", "replace").strip()
        if not text:
            return []
        data = json.loads(text)
        if isinstance(data, dict):
            data = [data]
        return [d for d in data if isinstance(d, dict)]
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return []


def _is_training_cmd(cmd: str) -> bool:
    if not cmd:
        return False
    if any(x in cmd for x in EXCLUDE_PATTERNS):
        return False
    if "ppo_server.py" in cmd and "--eval" in cmd:
        return False
    return any(p in cmd for p in TRAIN_PATTERNS)


def training_roots() -> list[dict]:
    procs = list_processes()
    matched = {int(p["ProcessId"]): p for p in procs
               if _is_training_cmd(str(p.get("CommandLine") or ""))}
    if not matched:
        return []
    parents = {int(p["ProcessId"]): int(p.get("ParentProcessId") or 0)
               for p in procs if p.get("ProcessId") is not None}
    roots = []
    for pid in matched:
        cur = parents.get(pid, 0)
        seen = 0
        is_child = False
        while cur and seen < 64:
            if cur in matched:
                is_child = True
                break
            cur = parents.get(cur, 0)
            seen += 1
        if not is_child:
            roots.append(matched[pid])
    return roots or list(matched.values())


def _snapshot() -> dict[int, tuple[int, str]]:
    k32 = ctypes.windll.kernel32
    snap = k32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if snap == ctypes.c_void_p(-1).value:
        return {}
    out: dict[int, tuple[int, str]] = {}
    try:
        entry = PROCESSENTRY32W()
        entry.dwSize = ctypes.sizeof(PROCESSENTRY32W)
        ok = k32.Process32FirstW(snap, ctypes.byref(entry))
        while ok:
            out[int(entry.th32ProcessID)] = (int(entry.th32ParentProcessID),
                                             str(entry.szExeFile))
            ok = k32.Process32NextW(snap, ctypes.byref(entry))
    finally:
        k32.CloseHandle(snap)
    return out


def _tree(root_pids: list[int]) -> list[tuple[int, int]]:
    """返回 [(pid, depth)]，包含根与全部后代。"""
    snap = _snapshot()
    children: dict[int, list[int]] = {}
    for pid, (ppid, _) in snap.items():
        children.setdefault(ppid, []).append(pid)
    out: list[tuple[int, int]] = []
    seen: set[int] = set()
    stack = [(pid, 0) for pid in root_pids if pid in snap]
    while stack:
        pid, depth = stack.pop()
        if pid in seen:
            continue
        seen.add(pid)
        out.append((pid, depth))
        for ch in children.get(pid, []):
            stack.append((ch, depth + 1))
    return out


def _open(pid: int, access: int):
    return ctypes.windll.kernel32.OpenProcess(access, False, pid)


def _call_tree(root_pids: list[int], access: int, fn) -> tuple[list[int], list[str]]:
    done: list[int] = []
    errs: list[str] = []
    me = os.getpid()
    for pid, _ in _tree(root_pids):
        if pid == me:
            continue
        h = _open(pid, access)
        if not h:
            continue
        try:
            if fn(h):
                done.append(pid)
            else:
                errs.append(f"pid {pid}: op failed")
        finally:
            ctypes.windll.kernel32.CloseHandle(h)
    return done, errs


def _suspend_handle(h) -> bool:
    return ctypes.windll.ntdll.NtSuspendProcess(h) == 0


def _resume_handle(h) -> bool:
    return ctypes.windll.ntdll.NtResumeProcess(h) == 0


def _terminate_handle(h) -> bool:
    return bool(ctypes.windll.kernel32.TerminateProcess(h, 1))


def training_pids() -> list[int]:
    roots = training_roots()
    if not roots:
        return []
    ids = [int(r["ProcessId"]) for r in roots]
    return [pid for pid, _ in _tree(ids)]


def pause_training() -> tuple[list[int], list[str]]:
    roots = training_roots()
    if not roots:
        return [], ["no training process found"]
    # 先挂起子进程，再挂起编排父进程，避免父进程继续派生。
    pids = [int(r["ProcessId"]) for r in roots]
    tree = sorted(_tree(pids), key=lambda x: -x[1])
    done: list[int] = []
    errs: list[str] = []
    me = os.getpid()
    for pid, _ in tree:
        if pid == me:
            continue
        h = _open(pid, PROCESS_SUSPEND_RESUME)
        if not h:
            continue
        try:
            if _suspend_handle(h):
                done.append(pid)
            else:
                errs.append(f"pid {pid}: suspend failed")
        finally:
            ctypes.windll.kernel32.CloseHandle(h)
    if done:
        cmds = [str(r.get("CommandLine") or "") for r in roots]
        has_ppo = any("train_bc.py" not in c for c in cmds)
        has_bc = any("train_bc.py" in c for c in cmds)
        target = "all" if (has_ppo and has_bc) else ("bc" if has_bc else "ppo")
        set_paused(True, done, target)
    return done, errs


def resume_training() -> tuple[list[int], list[str]]:
    roots = training_roots()
    pids = [int(r["ProcessId"]) for r in roots] if roots else []
    done: list[int] = []
    errs: list[str] = []
    me = os.getpid()
    if pids:
        tree = sorted(_tree(pids), key=lambda x: x[1])   # 先恢复父进程
        for pid, _ in tree:
            if pid == me:
                continue
            h = _open(pid, PROCESS_SUSPEND_RESUME)
            if not h:
                continue
            try:
                if _resume_handle(h):
                    done.append(pid)
                else:
                    errs.append(f"pid {pid}: resume failed")
            finally:
                ctypes.windll.kernel32.CloseHandle(h)
    set_paused(False)
    return done, errs


def stop_training() -> tuple[list[int], list[str]]:
    roots = training_roots()
    if not roots:
        set_paused(False)
        return [], ["no training process found"]
    pids = [int(r["ProcessId"]) for r in roots]
    tree = sorted(_tree(pids), key=lambda x: -x[1])       # 先杀子进程
    done: list[int] = []
    errs: list[str] = []
    me = os.getpid()
    for pid, _ in tree:
        if pid == me:
            continue
        h = _open(pid, PROCESS_TERMINATE)
        if not h:
            continue
        try:
            if _terminate_handle(h):
                done.append(pid)
            else:
                errs.append(f"pid {pid}: terminate failed")
        finally:
            ctypes.windll.kernel32.CloseHandle(h)
    set_paused(False)
    return done, errs


# ---------------- 启动训练 ----------------
def find_bash() -> str:
    cands = [shutil.which("bash"),
             r"C:\Program Files\Git\bin\bash.exe",
             r"C:\Program Files\Git\usr\bin\bash.exe",
             r"C:\Program Files (x86)\Git\bin\bash.exe"]
    for p in cands:
        if p and os.path.isfile(p):
            return p
    return ""


def latest_bc_data() -> str:
    """最新的 BC 数据集目录（含 *.jsonl.gz），返回绝对 glob。"""
    base = os.path.join(BASE, "data", "bc")
    cands: list[tuple[float, str]] = []
    try:
        for name in os.listdir(base):
            d = os.path.join(base, name)
            if not os.path.isdir(d):
                continue
            hits = glob.glob(os.path.join(d, "*.jsonl.gz"))
            if hits:
                cands.append((max(os.path.getmtime(h) for h in hits), d))
    except OSError:
        return ""
    if not cands:
        return ""
    d = max(cands)[1]
    return os.path.join(d, "*.jsonl.gz")


def _launch(cmd: list[str], env: dict, log: str) -> subprocess.Popen:
    try:
        os.makedirs(os.path.dirname(log), exist_ok=True)
    except OSError:
        pass
    with open(log, "ab") as f:
        f.write((f"\n=== monitor launch {time.strftime('%F %T')} "
                 f"cmd={' '.join(cmd)}\n").encode("utf-8"))
        return subprocess.Popen(
            cmd, cwd=BASE, env=env, stdin=subprocess.DEVNULL,
            stdout=f, stderr=subprocess.STDOUT,
            creationflags=CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP)


def start_bc(max_rows: int = 1_500_000, epochs: int = 20,
             dry_run: bool = False) -> dict:
    roots = training_roots()
    bc_running = any("train_bc.py" in str(r.get("CommandLine") or "") for r in roots)
    if bc_running:
        raise RuntimeError("已有 BC 训练在运行，请先停止或暂停")
    data = latest_bc_data()
    if not data:
        raise RuntimeError("data/bc 下找不到 *.jsonl.gz 数据集")
    py = os.path.join(BASE, ".venv", "Scripts", "python.exe")
    if not os.path.isfile(py):
        py = sys.executable
    stamp = time.strftime("%Y%m%d_%H%M%S")
    out = os.path.join(BASE, "data", "bc", f"monitor_bc_{stamp}", "bc_model.pt")
    cmd = [py, "tools/train_bc.py", "--data", data,
           "--max-rows", str(max_rows), "--epochs", str(epochs),
           "--batch", "1024", "--lr", "1e-3", "--lr-sched", "cos",
           "--state-dim", "384", "--board-dim", "384", "--score-hidden", "192",
           "--device", "cuda", "--out", out]
    log = os.path.join(BASE, "data", "bc", "monitor_bc_launch.log")
    if dry_run:
        return {"cmd": cmd, "data": data, "out": out, "log": log, "dry_run": True}
    env = os.environ.copy()
    proc = _launch(cmd, env, log)
    time.sleep(2.0)
    rc = proc.poll()
    if rc is not None:
        tail = ""
        try:
            with open(log, "r", encoding="utf-8", errors="replace") as f:
                tail = "".join(f.readlines()[-12:])
        except OSError:
            pass
        raise RuntimeError(f"BC 启动后 2 秒内退出（rc={rc}）。日志：{log}\n{tail}")
    return {"pid": proc.pid, "cmd": cmd, "data": data, "out": out, "log": log}


def latest_checkpoint() -> str:
    files: list[str] = []
    for root in ("data/ppo_std", "data/ppo"):
        d = os.path.join(BASE, root)
        if os.path.isdir(d):
            files += glob.glob(os.path.join(d, "**", "*.pt"), recursive=True)
    files = [f for f in files if os.path.isfile(f)]
    if not files:
        return ""
    # 略偏好 best，其次最新。
    best = [f for f in files if f.endswith("_best.pt")]
    pool = best or files
    return max(pool, key=os.path.getmtime)


def start_training(mode: str = "auto", fmt: str = "normal",
                   init: str = "", out: str = "", dry_run: bool = False) -> dict:
    roots = training_roots()
    if roots:
        ids = [int(r["ProcessId"]) for r in roots]
        raise RuntimeError(f"已有训练在运行（PID {ids}），请先停止或继续")
    if is_paused():
        # 没有训练进程但状态文件残留（崩溃/强杀）→ 清掉，允许重新启动。
        set_paused(False)
    bash = find_bash()
    if not bash:
        raise RuntimeError("找不到 Git Bash（bash.exe）；请安装 Git for Windows")
    init = init or latest_checkpoint()
    if not init:
        fb = os.path.join(BASE, "data", "bc", "bc_model_std.pt")
        init = fb if os.path.isfile(fb) else ""
    if not init:
        raise RuntimeError("找不到可用的 .pt 初始权重（--init）")
    if not os.path.isabs(init):
        init_abs = os.path.join(BASE, init)
    else:
        init_abs = init
    if not os.path.isfile(init_abs):
        raise RuntimeError(f"初始权重不存在：{init}")
    stamp = time.strftime("%Y%m%d_%H%M%S")
    if not out:
        out = f"data/ppo_std/monitor_{stamp}/ppo_std.pt"
    out_abs = out if os.path.isabs(out) else os.path.join(BASE, out)
    log = os.path.join(BASE, "data", "ppo_std", "monitor_launch.log")
    env = os.environ.copy()
    env.update({"FORMAT": fmt, "INIT": init_abs, "OUT": out_abs})
    cmd = [bash, "tools/train_slot.sh", mode]
    if dry_run:
        return {"cmd": cmd, "env": {k: env[k] for k in ("FORMAT", "INIT", "OUT")},
                "log": log, "out": out_abs, "dry_run": True}
    try:
        os.makedirs(os.path.dirname(log), exist_ok=True)
    except OSError:
        pass
    with open(log, "ab") as f:
        f.write((f"\n=== monitor start {time.strftime('%F %T')} "
                 f"mode={mode} format={fmt} init={init_abs} out={out_abs}\n")
                .encode("utf-8"))
        proc = subprocess.Popen(
            cmd, cwd=BASE, env=env, stdin=subprocess.DEVNULL,
            stdout=f, stderr=subprocess.STDOUT,
            creationflags=CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP)
    time.sleep(2.0)
    rc = proc.poll()
    if rc is not None:
        tail = ""
        try:
            with open(log, "r", encoding="utf-8", errors="replace") as f:
                tail = "".join(f.readlines()[-12:])
        except OSError:
            pass
        raise RuntimeError(f"启动后 2 秒内退出（rc={rc}）。日志：{log}\n{tail}")
    return {"pid": proc.pid, "cmd": cmd, "init": init_abs, "out": out_abs,
            "log": log}


def status() -> dict:
    roots = training_roots()
    ids = [int(r["ProcessId"]) for r in roots]
    kinds = {"ppo": False, "bc": False, "anchor": False}
    for r in roots:
        cmd = str(r.get("CommandLine") or "")
        if "train_bc.py" in cmd or "export_bc.gd" in cmd:
            kinds["bc"] = True
        elif ("ppo_anchor_eval.sh" in cmd or "eval_ppo.js" in cmd
              or ("ppo_server.py" in cmd and "--eval" in cmd)):
            kinds["anchor"] = True
        else:
            kinds["ppo"] = True
    return {
        "paused": is_paused(),
        "kinds": kinds,
        "roots": [{"pid": int(r["ProcessId"]),
                   "name": str(r.get("Name", "")),
                   "cmd": str(r.get("CommandLine", ""))[:160]} for r in roots],
        "pids": [pid for pid, _ in _tree(ids)] if ids else [],
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="AI 训练进程控制")
    sub = ap.add_subparsers(dest="cmd", required=True)
    st = sub.add_parser("status")
    st.set_defaults(fn="status")
    for name in ("pause", "resume", "stop"):
        sp = sub.add_parser(name)
        sp.set_defaults(fn=name)
    sp = sub.add_parser("start")
    sp.add_argument("--mode", default="auto", choices=["auto", "day", "night", "short"])
    sp.add_argument("--format", default="normal", choices=["normal", "wild"])
    sp.add_argument("--init", default="")
    sp.add_argument("--out", default="")
    sp.add_argument("--dry-run", action="store_true")
    sp.set_defaults(fn="start")
    sp = sub.add_parser("start-bc")
    sp.add_argument("--max-rows", type=int, default=1_500_000)
    sp.add_argument("--epochs", type=int, default=20)
    sp.add_argument("--dry-run", action="store_true")
    sp.set_defaults(fn="start-bc")
    args = ap.parse_args()
    try:
        if args.fn == "status":
            print(json.dumps(status(), ensure_ascii=False, indent=2))
        elif args.fn == "pause":
            done, errs = pause_training()
            print(json.dumps({"suspended": done, "errors": errs}, ensure_ascii=False))
        elif args.fn == "resume":
            done, errs = resume_training()
            print(json.dumps({"resumed": done, "errors": errs}, ensure_ascii=False))
        elif args.fn == "stop":
            done, errs = stop_training()
            print(json.dumps({"stopped": done, "errors": errs}, ensure_ascii=False))
        elif args.fn == "start-bc":
            info = start_bc(args.max_rows, args.epochs, args.dry_run)
            print(json.dumps(info, ensure_ascii=False, indent=2))
        else:
            info = start_training(args.mode, args.format, args.init, args.out,
                                  args.dry_run)
            print(json.dumps(info, ensure_ascii=False, indent=2))
        return 0
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())