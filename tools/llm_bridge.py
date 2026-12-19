#!/usr/bin/env python3
"""本地 Claude 牌手桥：Godot --POST--> 本进程 --> `claude -p` --> text。

只监听 127.0.0.1，不做公网暴露。游戏侧（BattleScreen._request_claude_action）
把 LlmPilot.build() 的 system/user 两段发过来，这里原样喂给本机 Claude Code
CLI，再把 stdout 原样返回；动作编号由游戏侧 LlmPilot.parse_pick() 解析，
所以「只能选合法动作」的真值仍在引擎里。

用法:
  .venv/Scripts/python.exe tools/llm_bridge.py
  .venv/Scripts/python.exe tools/llm_bridge.py --port 8765 --timeout 90

健康检查:
  curl http://127.0.0.1:8765/health
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

_LOCK = threading.Lock()
_ARGS = None
# 独立工作目录：避免 claude -p 读到项目 CLAUDE.md / 自动上下文，拖慢且干扰出牌。
_WORKDIR = os.path.join(tempfile.gettempdir(), "aifuwen_llm_bridge")
os.makedirs(_WORKDIR, exist_ok=True)


def _claude_cmd() -> list[str]:
    """找到可执行的 claude。Windows 下优先直接跑 .exe，避免 .cmd 的引号/编码问题。"""
    if os.name == "nt":
        candidates = [
            os.path.join(os.environ.get("APPDATA", ""), "npm", "node_modules",
                         "@anthropic-ai", "claude-code", "bin", "claude.exe"),
            shutil.which("claude.exe"),
        ]
        for c in candidates:
            if c and os.path.isfile(c):
                return [c]
        cmd = shutil.which("claude.cmd") or os.path.join(
            os.environ.get("APPDATA", ""), "npm", "claude.cmd")
        if os.path.isfile(cmd):
            return [os.environ.get("COMSPEC", "cmd.exe"), "/c", cmd]
        return ["claude"]
    return [shutil.which("claude") or "claude"]


def _run_claude(system: str, user: str, timeout: float) -> tuple[int, str, str, str, float]:
    """返回 (rc, text, thinking, stderr, ms)。

    stream-json 能同时拿到最终动作和模型的 thinking 块；--bare 跳过
    hooks/插件/大段默认上下文，实测单步从 ~5s 降到 ~2-3s。
    """
    prompt = (system.strip() + "\n\n" + user.strip()).strip()
    cmd = _claude_cmd() + [
        "-p",
        "--bare",
        "--input-format", "stream-json",
        "--output-format", "stream-json",
        "--verbose",
    ]
    if _ARGS.model:
        cmd += ["--model", _ARGS.model]
    msg = json.dumps({
        "type": "user",
        "message": {"role": "user", "content": [{"type": "text", "text": prompt}]},
    }, ensure_ascii=False)
    t0 = time.time()
    with _LOCK:
        p = subprocess.run(
            cmd,
            input=msg + "\n",
            text=True,
            encoding="utf-8",
            errors="replace",
            capture_output=True,
            timeout=timeout,
            cwd=_WORKDIR,
        )
    ms = (time.time() - t0) * 1000.0
    text_parts: list[str] = []
    thinking_parts: list[str] = []
    result_text = ""
    for line in p.stdout.splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            ev = json.loads(line)
        except json.JSONDecodeError:
            continue
        if ev.get("type") == "assistant":
            for block in (ev.get("message", {}) or {}).get("content", []) or []:
                if not isinstance(block, dict):
                    continue
                if block.get("type") == "thinking":
                    t = str(block.get("thinking", ""))
                    if t:
                        thinking_parts.append(t)
                elif block.get("type") == "text":
                    t = str(block.get("text", ""))
                    if t:
                        text_parts.append(t)
        elif ev.get("type") == "result":
            result_text = str(ev.get("result", "") or "")
    text = result_text.strip() or "".join(text_parts).strip()
    thinking = "\n".join(thinking_parts).strip()
    if p.returncode != 0 or not text:
        # 兼容老版本 CLI / stream 解析失败：回落纯文本模式（慢，但不会把整局卡死）。
        rc, text2, err2, ms2 = _run_claude_text(prompt, timeout)
        if rc == 0 and text2.strip():
            return rc, text2, thinking, err2, ms + ms2
        return p.returncode, text, thinking, (p.stderr or err2), ms
    return p.returncode, text, thinking, p.stderr, ms


def _run_claude_text(prompt: str, timeout: float) -> tuple[int, str, str, float]:
    cmd = _claude_cmd() + ["-p", "--bare", "--output-format", "text"]
    if _ARGS.model:
        cmd += ["--model", _ARGS.model]
    t0 = time.time()
    with _LOCK:
        p = subprocess.run(
            cmd, input=prompt, text=True, encoding="utf-8", errors="replace",
            capture_output=True, timeout=timeout, cwd=_WORKDIR,
        )
    return p.returncode, p.stdout, p.stderr, (time.time() - t0) * 1000.0


class Handler(BaseHTTPRequestHandler):
    server_version = "aifuwen-llm-bridge/1.0"

    def _json(self, code: int, obj: dict) -> None:
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        path = urlparse(self.path).path
        if path == "/health":
            self._json(200, {"ok": True, "cmd": _claude_cmd(), "model": _ARGS.model})
            return
        self._json(404, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802
        path = urlparse(self.path).path
        if path != "/decide":
            self._json(404, {"error": "not found"})
            return
        req_id = -1
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if n <= 0 or n > 2 * 1024 * 1024:
                self._json(400, {"req_id": req_id, "error": "bad body size"})
                return
            raw = self.rfile.read(n)
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                # 手动用 Windows 控制台 curl 调试时可能是 GBK；游戏内固定 UTF-8。
                text = raw.decode("gbk", "replace")
            req = json.loads(text)
            req_id = int(req.get("req_id", -1))
            system = str(req.get("system", ""))
            user = str(req.get("user", ""))
            if not user.strip():
                self._json(400, {"req_id": req_id, "error": "empty user prompt"})
                return
            timeout = float(req.get("timeout", _ARGS.timeout))
            timeout = max(5.0, min(timeout, 300.0))
            rc, out, thinking, err, ms = _run_claude(system, user, timeout)
            _log_line(req_id, len(system) + len(user), len(out), len(thinking), ms, rc)
            if rc != 0:
                self._json(502, {
                    "req_id": req_id,
                    "error": (err or out or "claude rc=%d" % rc)[-800:],
                })
                return
            self._json(200, {
                "req_id": req_id,
                "text": out,
                "thinking": thinking,
                "ms": round(ms, 1),
            })
        except subprocess.TimeoutExpired:
            _log_line(req_id, 0, 0, 0, 0, "timeout")
            self._json(504, {"req_id": req_id, "error": "claude timeout"})
        except Exception as e:  # noqa: BLE001
            _log_line(req_id, 0, 0, 0, 0, "error")
            self._json(500, {"req_id": req_id, "error": str(e)})

    def log_message(self, fmt: str, *args) -> None:  # noqa: A003
        # 默认每请求一行 access log 太吵；只保留错误。
        if args and str(args[1]).startswith(("4", "5")):
            sys.stderr.write("[bridge] " + (fmt % args) + "\n")


def _log_line(req_id: int, pin: int, pout: int, pthink: int, ms: float, rc) -> None:
    line = ("%s req=%s prompt_chars=%d output_chars=%d thinking_chars=%d ms=%.0f rc=%s\n"
            % (time.strftime("%F %T"), req_id, pin, pout, pthink, ms, rc))
    sys.stderr.write("[bridge] " + line)
    if _ARGS.log:
        try:
            with open(_ARGS.log, "a", encoding="utf-8") as f:
                f.write(line)
        except OSError:
            pass


def main() -> int:
    global _ARGS
    ap = argparse.ArgumentParser(description="Godot <-> Claude Code CLI 本地桥")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--timeout", type=float, default=90.0)
    ap.add_argument("--model", default="", help="传给 claude -p 的 --model（留空用默认）")
    ap.add_argument("--log", default="reports/llm_bridge.log")
    _ARGS = ap.parse_args()

    srv = ThreadingHTTPServer((_ARGS.host, _ARGS.port), Handler)
    srv.daemon_threads = True
    print("[bridge] listening on http://%s:%d  cmd=%s"
          % (_ARGS.host, _ARGS.port, _claude_cmd()), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\n[bridge] bye", flush=True)
    finally:
        srv.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())