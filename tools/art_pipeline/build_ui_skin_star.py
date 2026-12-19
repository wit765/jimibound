#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成「星辉」UI 材质皮肤（assets/ui/themes/star/*.png）。

口径：
  * 输入是现行「墨玉」九宫格（assets/ui/themes/*.png），**只换配色**：
    尺寸 / 圆角 / 九宫格边距 / 明暗结构 / 颗粒全部原样保留，
    因此 UISkin 的 NINE_* 边距与海拔层级不需要跟着改。
  * 冷色（深蓝底 + 钢蓝描边）→ 靛蓝底（#070B20 → #16245C）+ 极光青描边（#4FE3D0）。
    映射按「本图冷色像素的亮度分位」归一，保证每张图的描边都能吃到青色，
    不会因为某张图整体偏暗而换不出效果。
  * 金色描边（弹窗金边 / CTA）保留暖金语义（往 #F0C761 轻靠），不参与冷色换色。
  * 红色危险语义保留（含暗红填充）。
  * 近中性灰（禁用态）保留原色：压灰是语义，换成靛蓝会读成「另一种按钮」。
  * 「已选中」的青绿填充保留一层极光青，换皮后仍能与常规态区分。
  * plate_soft / bg_glow 是**中性**材质（靠 modulate 上色），不生成星辉版，
    UISkin.tex() 找不到就回退经典版 —— 这两张必须保持中性，否则乘色会溢色。

用法：
    python tools/art_pipeline/build_ui_skin_star.py
"""
import os
import sys

from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC_DIR = os.path.join(ROOT, "assets", "ui", "themes")
OUT_DIR = os.path.join(SRC_DIR, "star")

# 需要换色的材质（中性材质 plate_soft / bg_glow 不在内）
NAMES = [
    "panel_e1", "panel_e3", "inset_slot",
    "btn06_normal", "btn06_hover", "btn06_selected",
    "btn06_cta", "btn06_danger", "btn06_disabled",
    "btn_gold", "btn_steel",
]

INDIGO_DEEP = (0.027, 0.043, 0.125)   # #070B20
INDIGO_MID = (0.086, 0.141, 0.361)    # #16245C
CYAN = (0.310, 0.890, 0.816)          # #4FE3D0
GOLD = (0.941, 0.780, 0.380)          # #F0C761


def lum(r, g, b):
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def smoothstep(e0, e1, x):
    if e1 == e0:
        return 0.0 if x < e0 else 1.0
    t = (x - e0) / (e1 - e0)
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return t * t * (3.0 - 2.0 * t)


def lerp3(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def saturation(r, g, b):
    mx = max(r, g, b)
    mn = min(r, g, b)
    return 0.0 if mx <= 0.0 else (mx - mn) / mx


def is_gold(r, g, b):
    # 暖金：红 > 绿 > 蓝 且有一定饱和度（弹窗金边 / CTA 金边 / 旧 btn_gold）
    return r > 0.28 and r > g * 1.06 and g > b * 1.12 and (r - b) > 0.10


def is_red(r, g, b):
    # 危险语义红（含暗红填充）：红明显压过绿蓝
    return r > 0.10 and g < r * 0.78 and b < r * 0.90 and r > b * 1.25


def is_teal(r, g, b):
    # 「已选中」青绿填充：绿蓝都远高于红，且蓝绿接近（深蓝底 b/g 远大于 1，不算）
    return g > r * 1.6 and b < g * 1.35 and b > r * 1.6 and lum(r, g, b) < 0.34


def remap_gold(r, g, b):
    """金色只做轻微归一（往 #F0C761 靠 35%），不改变亮度结构。"""
    l = lum(r, g, b)
    target = (GOLD[0] * l / 0.75, GOLD[1] * l / 0.75, GOLD[2] * l / 0.75)
    return lerp3((r, g, b), target, 0.35)


def remap_cool(r, g, b, lmax):
    """冷色像素 → 靛蓝底 + 极光青描边；t = 亮度 / 本图冷色亮度分位。

    lmax 有下限 0.42：整张图只有暗填充（CTA / 弹窗，冷色只占底色）时，
    不能把暗底也归一成青色。t>1 的高光按比例再提亮，保住 hover 比 normal 亮一档。
    """
    l = lum(r, g, b)
    t = 0.0 if lmax <= 0.0 else min(1.8, l / lmax)
    tc = min(1.0, t)
    base = lerp3(INDIGO_DEEP, INDIGO_MID, smoothstep(0.0, 0.45, tc))
    cyan = smoothstep(0.55, 1.0, tc) * 0.90
    out = lerp3(base, CYAN, cyan)
    if t > 1.0:
        k = 1.0 + 0.30 * min(1.0, (t - 1.0) / 0.8)
        out = (out[0] * k, out[1] * k, out[2] * k)
    if is_teal(r, g, b):
        # 选中态填充：保留一层极光青，让「已选中」在换皮后仍然一眼可辨
        out = lerp3(out, CYAN, 0.16)
    return out


def convert(src_path, dst_path):
    im = Image.open(src_path).convert("RGBA")
    px = im.load()
    w, h = im.size
    # 本图冷色像素的亮度分位（98%）：描边是每张图里最亮的冷色特征
    cool_l = []
    for y in range(h):
        for x in range(w):
            r8, g8, b8, a8 = px[x, y]
            if a8 == 0:
                continue
            r, g, b = r8 / 255.0, g8 / 255.0, b8 / 255.0
            if is_red(r, g, b) or is_gold(r, g, b) or saturation(r, g, b) < 0.30:
                continue
            cool_l.append(lum(r, g, b))
    lmax = 0.0
    if cool_l:
        cool_l.sort()
        lmax = cool_l[int(len(cool_l) * 0.98)]
        lmax = max(lmax, 0.42)

    out = Image.new("RGBA", (w, h))
    opx = out.load()
    for y in range(h):
        for x in range(w):
            r8, g8, b8, a8 = px[x, y]
            if a8 == 0:
                opx[x, y] = (0, 0, 0, 0)
                continue
            r, g, b = r8 / 255.0, g8 / 255.0, b8 / 255.0
            if is_red(r, g, b) or saturation(r, g, b) < 0.30:
                nr, ng, nb = r, g, b           # 语义色 / 中性灰：原样保留
            elif is_gold(r, g, b):
                nr, ng, nb = remap_gold(r, g, b)
            else:
                nr, ng, nb = remap_cool(r, g, b, lmax)
            opx[x, y] = (
                max(0, min(255, int(round(nr * 255.0)))),
                max(0, min(255, int(round(ng * 255.0)))),
                max(0, min(255, int(round(nb * 255.0)))),
                a8,
            )
    os.makedirs(os.path.dirname(dst_path), exist_ok=True)
    out.save(dst_path)
    return im.size


def main():
    if not os.path.isdir(SRC_DIR):
        print("源目录不存在：%s" % SRC_DIR)
        return 1
    made = 0
    for name in NAMES:
        src = os.path.join(SRC_DIR, name + ".png")
        if not os.path.exists(src):
            print("跳过（源缺失）：%s" % name)
            continue
        dst = os.path.join(OUT_DIR, name + ".png")
        size = convert(src, dst)
        made += 1
        print("%-16s %s → star/%s.png" % (name, size, name))
    print("完成 %d 张星辉材质 → %s" % (made, OUT_DIR))
    return 0


if __name__ == "__main__":
    sys.exit(main())
