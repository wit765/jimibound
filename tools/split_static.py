#!/usr/bin/env python3
"""把静态模块的一段 static func 搬到新模块，源模块留 static wrapper。

用法：
  python tools/split_static.py --src scripts/BattleTriggers.gd \
      --start _steal_spell_target_scope --end _resolve_counter_item \
      --module BattleSteal --const BATTLE_STEAL --out scripts/BattleSteal.gd \
      --sim-const BATTLE_TRIGGERS

规则：
  · 源模块与新模块都 extends RefCounted，函数保持 static func(sim, ...)；
  · 搬走的函数调用「留在源模块」的函数时，改走 sim.<wrapper>（源函数在
    BattleSim 有同名 wrapper），避免新模块反向 preload 源模块造成循环；
  · 源模块里搬走的函数改成 static wrapper 转发到新模块；
  · 不改函数逻辑，门禁同 sim_smoke 逐字节。
"""
from __future__ import annotations

import argparse
import re
import sys


def parse_sig(text: str, name: str):
    pat = re.compile(r"^static func " + re.escape(name) +
                     r"\(([\s\S]*?)\)\s*(?:->\s*([\w\[\]]+))?:", re.M)
    m = pat.search(text)
    if not m:
        return None
    return m.group(1), (m.group(2) or ""), m.end()


def split_params(params: str) -> list[str]:
    out, cur, depth, quote = [], [], 0, None
    for ch in params:
        if quote:
            cur.append(ch)
            if ch == quote:
                quote = None
            continue
        if ch in "\"'":
            quote = ch
            cur.append(ch)
        elif ch in "([{":
            depth += 1
            cur.append(ch)
        elif ch in ")]}":
            depth -= 1
            cur.append(ch)
        elif ch == "," and depth == 0:
            out.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if "".join(cur).strip():
        out.append("".join(cur).strip())
    return [p for p in out if p]


def pname(p: str) -> str:
    return p.split("=")[0].split(":")[0].strip()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--start", required=True)
    ap.add_argument("--end", default="")
    ap.add_argument("--module", required=True)
    ap.add_argument("--const", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sim-const", default="BATTLE_SIM")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    s = open(args.src, encoding="utf-8").read()
    m_start = re.search(r"^static func " + re.escape(args.start) + r"\(", s, re.M)
    m_end = re.search(r"^static func " + re.escape(args.end) + r"\(", s, re.M) if args.end else None
    if not m_start or (args.end and (not m_end or m_end.start() <= m_start.start())):
        print("找不到静态函数边界", file=sys.stderr)
        return 2
    block_start = m_start.start()
    block_end = m_end.start() if m_end else len(s)
    block = s[block_start:block_end]

    all_funcs = set(re.findall(r"^static func\s+(\w+)\(", s, re.M))
    fns = list(re.finditer(r"^static func\s+(\w+)\(", block, re.M))
    moved = {fm.group(1) for fm in fns}
    remaining = all_funcs - moved
    remaining_pat = re.compile(
        r"(?<![\w.])(" + "|".join(re.escape(x) for x in sorted(remaining, key=len, reverse=True)) + r")\(")

    lines = block.splitlines(keepends=True)
    offsets, pos = [], 0
    for ln in lines:
        offsets.append(pos)
        pos += len(ln)

    def line_at(off: int) -> int:
        lo, hi = 0, len(offsets)
        while lo + 1 < hi:
            mid = (lo + hi) // 2
            if offsets[mid] <= off:
                lo = mid
            else:
                hi = mid
        return lo

    pieces, names, reps = [], [], []
    for fm in fns:
        name = fm.group(1)
        li = line_at(fm.start())
        end_li = li + 1
        while end_li < len(lines):
            l = lines[end_li]
            if l.strip() == "" or l[:1] in (" ", "\t") or l.lstrip().startswith("#"):
                end_li += 1
                continue
            break
        a = block_start + offsets[li]
        b = block_start + offsets[end_li] if end_li < len(lines) else block_end
        fn_text = s[a:b]
        sig = parse_sig(fn_text, name)
        if sig is None:
            print("签名解析失败:", name, file=sys.stderr)
            return 2
        params, ret, sig_end = sig
        body = fn_text[sig_end:]
        body = remaining_pat.sub(lambda m: "sim." + m.group(1) + "(", body)
        module_ret = (" -> " + ret) if ret else ""
        pieces.append(f"static func {name}({params}){module_ret}:" + body)
        pnames = [pname(p) for p in split_params(params)]
        call = f"{args.const}.{name}(" + ", ".join(pnames) + ")"
        wbody = (f"\treturn {call}\n" if ret else f"\t{call}\n")
        reps.append((a, b, f"static func {name}({params}){module_ret}:\n{wbody}"))
        names.append(name)

    header = (
        "extends RefCounted\n"
        f"## {args.module}（从 {args.src.split('/')[-1]} 拆分，2026-12-11）。\n"
        "## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。\n\n"
    )
    module_text = header + "\n\n".join(pieces)

    new_src = s
    for a, b, w in sorted(reps, reverse=True):
        new_src = new_src[:a] + w + new_src[b:]
    preload_line = f'const {args.const} := preload("res://{args.out}")'
    if preload_line not in new_src:
        # 放在 extends 后的第一行空行处
        new_src = re.sub(r"(extends RefCounted\n(?:##[^\n]*\n)*)\n?",
                         r"\1" + preload_line + "\n", new_src, count=1)

    print(f"moved={len(names)} block_lines={block.count(chr(10))} module={args.out}")
    if args.dry_run:
        return 0
    open(args.out, "w", encoding="utf-8", newline="\n").write(module_text)
    open(args.src, "w", encoding="utf-8", newline="\n").write(new_src)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())