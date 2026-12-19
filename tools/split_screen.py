#!/usr/bin/env python3
"""把 BattleSim.gd 的一段函数搬到静态模块，并在原处留 thin wrapper。

用法：
  python tools/split_module.py --start pending_actor --end _process_pending_battles \
      --module BattlePendingUI --const BATTLE_PENDING --out scripts/BattlePendingUI.gd

规则：
  · 模块只含 `static func`，首参 `sim: Variant`；
  · 函数体里的 BattleSim 成员（var/func/const/signal）自动加 `sim.`；
  · `self` → `sim`；`emit_signal(` → `sim.emit_signal(`；
  · 局部 `var x :=` 改成 `var x =`，避免 Variant 推断失败；
  · BattleSim 原位置生成同名 wrapper（保持调用方/API 不变）；
  · 字符串/注释里的标识符不替换；
  · 不改函数顺序/逻辑，测试用 sim_smoke 逐字节 diff。
"""
from __future__ import annotations

import argparse
import re
import sys

SIM = "scripts/BattleScreen.gd"

KEYWORDS = {
    "true", "false", "null", "and", "or", "not", "in", "is", "if", "else",
    "elif", "for", "while", "match", "return", "var", "func", "static",
    "const", "enum", "class", "extends", "preload", "load", "self", "super",
    "await", "pass", "break", "continue", "as", "void", "int", "float",
    "String", "bool", "Array", "Dictionary", "Callable", "Variant",
    "PackedFloat32Array", "PackedInt32Array", "PackedByteArray", "Vector2",
    "Color", "Font", "Node",
}


def parse_sig(block: str, fn_name: str):
    """返回 (params_text, ret_text, end_index) 或 None。支持跨行签名。"""
    pat = re.compile(
        r"^func " + re.escape(fn_name) + r"\(([\s\S]*?)\)\s*(?:->\s*([\w\[\]]+))?:",
        re.M)
    m = pat.search(block)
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


def param_name(p: str) -> str:
    return p.split("=")[0].split(":")[0].strip()


NODE_MEMBERS = {
    "create_tween", "accept_event", "get_node_or_null", "get_global_transform_with_canvas",
    "get_global_transform", "get_transform", "get_canvas_transform",
    "get_global_mouse_position", "get_local_mouse_position", "get_mouse_position",
    "make_canvas_position_local", "make_input_local", "set_drag_preview", "force_drag",
    "get_drag_data", "can_drop_data", "drop_data", "grab_focus", "release_focus",
    "has_focus", "get_rect", "get_global_rect", "get_combined_minimum_size",
    "set_meta", "get_meta", "has_meta", "remove_meta",
    "set_anchors_preset", "set_anchors_and_offsets_preset",
    "add_theme_stylebox_override", "add_theme_constant_override",
    "add_theme_color_override", "add_theme_font_override",
    "add_theme_font_size_override", "get_theme_stylebox", "get_theme_color",
    "get_theme_constant", "get_theme_font", "get_theme_font_size",
    "get_theme_default_font", "is_hovered", "get_viewport_rect", "get_canvas_item",
    "get_child_count", "get_child", "find_child", "get_path", "set_owner", "get_owner",
    "add_sibling", "move_child", "raise", "lower", "show", "hide",
    "position", "global_position", "custom_minimum_size", "visible",
    "modulate", "self_modulate", "scale", "rotation", "rotation_degrees",
    "pivot_offset", "mouse_filter", "clip_contents", "z_index", "z_as_relative",
    "tooltip_text", "text", "icon", "disabled", "alignment", "autowrap_mode",
    "text_overrun_behavior", "size_flags_horizontal", "size_flags_vertical",
    "theme", "focus_mode", "show_behind_parent", "top_level", "material",
    "layout_mode", "anchors_preset", "offset_left", "offset_top", "offset_right",
    "offset_bottom", "flat", "button_pressed", "toggle_mode", "pressed",
    "icon_alignment", "expand_icon", "icon_max_width", "texture_filter",
    "clip_text", "ellipsis_char", "vertical_alignment", "horizontal_alignment",
    "line_spacing", "max_lines_visible", "visible_characters", "ratio", "value",
    "max_value", "min_value", "step", "editable", "placeholder_text", "selected",
    "item_count", "draw_polyline_colors",
}


def collect_members(sim_text: str):
    vars_ = set(re.findall(r"^(?:(?:@export|@onready|static)\s+)*var\s+(\w+)", sim_text, re.M))
    funcs = set(re.findall(r"^(?:static\s+)?func\s+(\w+)", sim_text, re.M))
    consts = set(re.findall(r"^const\s+(\w+)", sim_text, re.M))
    signals = set(re.findall(r"^signal\s+(\w+)", sim_text, re.M))
    enums = set(re.findall(r"^enum\s+(\w+)", sim_text, re.M))
    return vars_ | funcs | consts | signals | enums | NODE_MEMBERS


def _transform_code(code: str, pat: re.Pattern, locals_: set[str]) -> str:
    code = re.sub(r"\bself\b", "screen", code)
    # 隐式 self 的 Node/Object 方法：静态模块里必须显式走 screen。
    for m in ("call_deferred", "set_deferred", "call", "emit_signal",
              "get_script", "is_inside_tree", "is_queued_for_deletion",
              "get_tree", "get_viewport", "get_window", "get_parent",
              "get_children", "get_node", "add_child", "remove_child",
              "queue_redraw", "set_process", "set_process_input",
              "is_node_ready", "is_visible_in_tree", "has_node",
              "draw_rect", "draw_line", "draw_circle", "draw_string",
              "draw_texture", "draw_texture_rect", "draw_style_box",
              "draw_polygon", "draw_colored_polygon", "draw_arc",
              "draw_set_transform", "draw_multiline", "draw_string_outline"):
        code = re.sub(r"(?<![\w.])" + m + r"\(", "screen." + m + "(", code)
    # $Node / $Path → screen.get_node("...")；%Unique → screen.get_node("%...")
    code = re.sub(r"\$([A-Za-z0-9_/]+)", r'screen.get_node("\1")', code)
    code = re.sub(r"%([A-Za-z0-9_]+)", r'screen.get_node("%\1")', code)

    def repl(m):
        name = m.group(1)
        if name in KEYWORDS or name in locals_:
            return name
        return "screen." + name

    code = pat.sub(repl, code)
    code = re.sub(r"^(\s*var\s+\w+(?::[^=]+)?)\s*:=\s*", r"\1 = ", code)
    # `var x = sim.foo()` 仍会做类型推断而失败；无显式类型的本地量标成 Variant。
    code = re.sub(r"^(\s*var\s+\w+)\s*=\s*(.*\bscreen\..*)$", r"\1: Variant = \2", code)
    return code


def transform_body(body: str, members: set[str], extra_locals=None) -> str:
    locals_: set[str] = set(extra_locals or [])
    for m in re.finditer(r"(?:^|\n)\s*var\s+(\w+)", body):
        locals_.add(m.group(1))
    for m in re.finditer(r"\bfor\s+(\w+)\s+in\b", body):
        locals_.add(m.group(1))
    for m in re.finditer(r"\bfunc\s*\(([^)]*)\)", body):
        for p in m.group(1).split(","):
            n = param_name(p)
            if n:
                locals_.add(n)
    pat = re.compile(r"(?<![\w.])(" + "|".join(
        re.escape(x) for x in sorted(members, key=len, reverse=True)) + r")\b")

    out_lines = []
    for raw in body.splitlines(keepends=True):
        line = raw.rstrip("\n")
        out: list[str] = []
        buf: list[str] = []
        quote = None
        i = 0
        while i < len(line):
            ch = line[i]
            if quote:
                out.append(ch)
                if ch == "\\" and i + 1 < len(line):
                    out.append(line[i + 1])
                    i += 2
                    continue
                if ch == quote:
                    quote = None
                i += 1
                continue
            if ch == "#":
                out.append(_transform_code("".join(buf), pat, locals_))
                buf = []
                out.append(line[i:])
                i = len(line)
                break
            if ch in "\"'":
                out.append(_transform_code("".join(buf), pat, locals_))
                buf = []
                out.append(ch)
                quote = ch
                i += 1
                continue
            buf.append(ch)
            i += 1
        else:
            out.append(_transform_code("".join(buf), pat, locals_))
        out_lines.append("".join(out) + "\n")
    return "".join(out_lines)


def scan_quote(line: str, quote):
    """更新跨行字符串状态；返回未闭合的引号（None/'"'/'\\''/三引号）。"""
    i = 0
    while i < len(line):
        ch = line[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if line.startswith(quote, i):
                i += len(quote)
                quote = None
                continue
            i += 1
            continue
        if ch == "#":
            break
        if line.startswith('"""', i) or line.startswith("'''", i):
            quote = line[i:i + 3]
            i += 3
            continue
        if ch in "\"'":
            quote = ch
        i += 1
    return quote


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--start", required=True)
    ap.add_argument("--end", default="")
    ap.add_argument("--module", required=True)
    ap.add_argument("--const", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sim", default=SIM)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    s = open(args.sim, encoding="utf-8").read()
    m_start = re.search(r"^func " + re.escape(args.start) + r"\(", s, re.M)
    m_end = re.search(r"^func " + re.escape(args.end) + r"\(", s, re.M) if args.end else None
    if not m_start or (args.end and (not m_end or m_end.start() <= m_start.start())):
        print("找不到函数边界", file=sys.stderr)
        return 2
    block_start = m_start.start()
    block_end = m_end.start() if m_end else len(s)
    block = s[block_start:block_end]

    members = collect_members(s)
    fns = list(re.finditer(r"^func\s+(\w+)\(", block, re.M))
    if not fns:
        print("块内没有函数", file=sys.stderr)
        return 2

    # 行偏移：只替换函数体，块里的 const / var / enum 留在 BattleSim。
    lines = block.splitlines(keepends=True)
    line_offsets: list[int] = []
    pos = 0
    for ln in lines:
        line_offsets.append(pos)
        pos += len(ln)

    def line_index_at(off: int) -> int:
        lo, hi = 0, len(line_offsets)
        while lo + 1 < hi:
            mid = (lo + hi) // 2
            if line_offsets[mid] <= off:
                lo = mid
            else:
                hi = mid
        return lo

    pieces: list[str] = []
    module_names: list[tuple[str, str, str, list[str]]] = []
    replacements: list[tuple[int, int, str]] = []
    for fm in fns:
        name = fm.group(1)
        li = line_index_at(fm.start())
        end_li = li + 1
        quote = scan_quote(lines[li], None)
        cont = False
        while end_li < len(lines):
            l = lines[end_li]
            if quote:
                end_li += 1
                quote = scan_quote(l, quote)
                continue
            if l.strip() == "" or l[:1] in (" ", "\t") or cont:
                quote = scan_quote(l, None)
                cont = l.rstrip().endswith("\\")
                end_li += 1
                continue
            # 列 0 的注释仍是函数体（Godot 允许），不能提前结束。
            if l.lstrip().startswith("#"):
                end_li += 1
                continue
            break
        fn_start_abs = block_start + line_offsets[li]
        fn_end_abs = (block_start + line_offsets[end_li]
                      if end_li < len(lines) else block_end)
        fn_text = s[fn_start_abs:fn_end_abs]
        sig = parse_sig(fn_text, name)
        if sig is None:
            print("签名解析失败:", name, file=sys.stderr)
            return 2
        params, ret, sig_end = sig
        pnames = [param_name(p) for p in split_params(params)]
        module_params = "screen: Variant" + ((", " + params) if params.strip() else "")
        body = transform_body(fn_text[sig_end:], members, pnames)
        module_ret = (" -> " + ret) if ret else ""
        pieces.append(f"static func {name}({module_params}){module_ret}:" + body)
        module_names.append((name, params, ret, pnames))
        call = f"{args.const}.{name}(" + ", ".join(["self"] + pnames) + ")"
        wbody = (f"\treturn {call}\n" if ret else f"\t{call}\n")
        replacements.append((fn_start_abs, fn_end_abs,
                             f"func {name}({params}){module_ret}:\n{wbody}"))

    header = (
        "extends RefCounted\n"
        f"## {args.module}（从 BattleSim 拆分，2026-12-10）。\n"
        "## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。\n"
        "## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。\n\n"
    )
    module_text = header + "\n\n".join(pieces)

    new_sim = s
    for a, b, w in sorted(replacements, reverse=True):
        new_sim = new_sim[:a] + w + new_sim[b:]
    preload_line = f'const {args.const} := preload("res://{args.out}")'
    if preload_line not in new_sim:
        anchor = 'const DeckStore := preload("res://scripts/DeckStore.gd")'
        if anchor in new_sim:
            new_sim = new_sim.replace(anchor, anchor + "\n" + preload_line)
        else:
            new_sim = new_sim.replace(
                'const DeckStore := preload(',
                preload_line + '\nconst DeckStore := preload(', 1)

    print(f"functions={len(module_names)} block_lines={block.count(chr(10))} "
          f"module={args.out}")
    if args.dry_run:
        return 0
    open(args.out, "w", encoding="utf-8", newline="\n").write(module_text)
    open(args.sim, "w", encoding="utf-8", newline="\n").write(new_sim)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())