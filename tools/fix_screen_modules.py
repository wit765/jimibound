#!/usr/bin/env python3
"""修复从 BattleScreen 拆出的静态模块：给裸用的 Node/Control 成员补 screen.。

拆分器只认 BattleScreen 自己声明的成员，继承来的 position/size/create_tween
等会漏掉。本脚本对模块 body 做一次幂等修复（已有 screen. 的不重复加）。
"""
from __future__ import annotations

import argparse
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

NODE_MEMBERS = {
    # 方法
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
    "queue_redraw", "get_child_count", "get_child", "find_child", "get_children",
    "get_parent", "get_tree", "get_viewport", "get_window", "is_inside_tree",
    "get_node", "has_node", "get_path", "set_owner", "get_owner", "add_sibling",
    "move_child", "raise", "lower", "show", "hide",
    # 属性
    "position", "global_position", "size", "custom_minimum_size", "visible",
    "modulate", "self_modulate", "scale", "rotation", "rotation_degrees",
    "pivot_offset", "mouse_filter", "clip_contents", "z_index", "z_as_relative",
    "tooltip_text", "text", "icon", "disabled", "alignment", "autowrap_mode",
    "text_overrun_behavior", "size_flags_horizontal", "size_flags_vertical",
    "theme", "focus_mode", "name", "show_behind_parent", "top_level", "material",
    "layout_mode", "anchors_preset", "offset_left", "offset_top", "offset_right",
    "offset_bottom", "flat", "button_pressed", "toggle_mode", "pressed",
    "icon_alignment", "expand_icon", "icon_max_width", "texture_filter",
    "clip_text", "ellipsis_char", "vertical_alignment", "horizontal_alignment",
    "line_spacing", "max_lines_visible", "visible_characters", "ratio", "value",
    "max_value", "min_value", "step", "editable", "placeholder_text", "selected",
    "item_count",
}

KEYWORDS = {
    "true", "false", "null", "and", "or", "not", "in", "is", "if", "else",
    "elif", "for", "while", "match", "return", "var", "func", "static",
    "const", "enum", "class", "extends", "preload", "load", "self", "super",
    "await", "pass", "break", "continue", "as", "void", "int", "float",
    "String", "bool", "Array", "Dictionary", "Callable", "Variant", "Vector2",
    "Color", "Font", "Node", "Control",
}

PAT = re.compile(r"(?<![\w.])(" + "|".join(
    re.escape(x) for x in sorted(NODE_MEMBERS, key=len, reverse=True)) + r")\b")


def transform(body: str, extra: set[str]) -> str:
    locals_ = set(extra)
    for m in re.finditer(r"(?:^|\n)\s*var\s+(\w+)", body):
        locals_.add(m.group(1))
    for m in re.finditer(r"\bfor\s+(\w+)\s+in\b", body):
        locals_.add(m.group(1))
    for m in re.finditer(r"\bfunc\s*\(([^)]*)\)", body):
        for p in m.group(1).split(","):
            n = p.split("=")[0].split(":")[0].strip()
            if n:
                locals_.add(n)

    def repl(m):
        n = m.group(1)
        return n if (n in KEYWORDS or n in locals_) else "screen." + n

    out = []
    for raw in body.splitlines(keepends=True):
        line = raw.rstrip("\n")
        # 保护字符串/注释
        out_line = []
        buf = []
        quote = None
        i = 0
        while i < len(line):
            ch = line[i]
            if quote:
                out_line.append(ch)
                if ch == "\\" and i + 1 < len(line):
                    out_line.append(line[i + 1]); i += 2; continue
                if ch == quote:
                    quote = None
                i += 1
                continue
            if ch == "#":
                out_line.append(PAT.sub(repl, "".join(buf)))
                out_line.append(line[i:])
                i = len(line); break
            if ch in "\"'":
                out_line.append(PAT.sub(repl, "".join(buf)))
                out_line.append(ch); quote = ch; i += 1; continue
            buf.append(ch); i += 1
        else:
            out_line.append(PAT.sub(repl, "".join(buf)))
        out.append("".join(out_line) + "\n")
    return "".join(out)


def funcs(text: str):
    ms = list(re.finditer(r"^static func\s+(\w+)\(", text, re.M))
    for i, m in enumerate(ms):
        end = ms[i + 1].start() if i + 1 < len(ms) else len(text)
        yield m, text[m.start():end]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glob", default="scripts/BattleScreen*.gd")
    ap.add_argument("--write", action="store_true")
    args = ap.parse_args()
    files = sorted(glob.glob(os.path.join(ROOT, args.glob)))
    total = 0
    for p in files:
        if os.path.basename(p) == "BattleScreen.gd":
            continue
        s = open(p, encoding="utf-8").read()
        pieces = []
        last = 0
        changed = 0
        for m, ft in funcs(s):
            # 签名保留，body 修复
            sig_end = ft.index(":", ft.index(")")) + 1
            body = ft[sig_end:]
            # 参数名（含 screen）加入局部
            params = ft[ft.index("(") + 1: ft.rindex(")")]
            names = {x.split("=")[0].split(":")[0].strip()
                     for x in params.split(",") if x.strip()}
            nb = transform(body, names)
            if nb != body:
                changed += 1
            pieces.append((m.start(), m.start() + sig_end, nb))
        if not changed:
            continue
        new = s
        for a, b, nb in reversed(pieces):
            new = new[:a] + s[a:b] + nb + new[b:]
        # 上面 b 是基于原 s 的绝对位置，new 修改后需从后往前，a/b 仍有效
        if args.write:
            open(p, "w", encoding="utf-8", newline="\n").write(new)
        total += changed
        print(f"{os.path.basename(p)} bodies_changed={changed}")
    print("total_bodies", total)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())