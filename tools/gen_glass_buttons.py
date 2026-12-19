#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成玻璃质感按钮九宫格纹理（纯 PIL，无需 numpy）。

与 tools/gen_ui_material.py 的 glass_btn() 参数一致；之所以单开一份，
是因为当前环境系统 Python 只有 PIL、venv 只有 numpy，两者版本不兼容，
官方材质脚本在任一环境都跑不起来。本脚本用 ImageChops 做 alpha 混合，
等价实现玻璃按钮，直接覆盖 assets/ui/themes/btn_gold.png / btn_steel.png
（.import 已存在，无需改动，Godot 换图后自动重导入）。

玻璃语言（转译计分器金环，2026-11-24 维护者拍板深色玻璃 + 亮边）：
- 「透」：底色 alpha 0.82~0.84，露出下方背景，不再是实心平涂；
- 「精边」：外暗轮廓 + 主亮边（金/冷）+ 内淡反光，三层构成玻璃折射边；
- 「内高光」：顶部 3px 柔光带 + 底 2px 压暗，全部落在九宫格边距(12px)内，
  中心区保持恒平，避免 30px 高的按钮被压出塑料高光条。
"""
import os
import random
from PIL import Image, ImageDraw, ImageChops

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "assets", "ui", "themes")
S = 160


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def c8(color):
    """0..1 浮点色 → 0..255 RGBA 元组。"""
    r, g, b = color[0], color[1], color[2]
    a = color[3] if len(color) > 3 else 1.0
    if max(r, g, b) <= 1.0:
        r, g, b = r * 255.0, g * 255.0, b * 255.0
    if a <= 1.0:
        a = a * 255.0
    return (int(round(r)), int(round(g)), int(round(b)), int(round(a)))


def make(name, tint, edge, glow, seed):
    rnd = random.Random(seed)
    # 低频颗粒：先 20×20 随机场再双三次放大，避免逐像素雪花
    small = Image.new("L", (20, 20))
    small.putdata([max(0, min(255, int(rnd.gauss(128, 16)))) for _ in range(400)])
    noise = small.resize((S, S), Image.BICUBIC)
    npx = noise.load()

    # 1) 半透明玻璃底 + 顶部柔光 + 底部压暗
    px = []
    for y in range(S):
        t = y / (S - 1)
        lum = 1.0 - 0.18 * smooth(t)
        for x in range(S):
            nz = (npx[x, y] - 128) / 128.0 * 0.012
            l = lum * (1.0 + nz)
            r, g, b = [max(0, min(255, int(tint[c] * l * 255))) for c in range(3)]
            if y < 3:                       # 顶部柔光带（3px，边距内）
                a_top = (1.0 - y / 3.0) ** 1.6 * 0.16
                r = int(r + (255 - r) * a_top)
                g = int(g + (252 - g) * a_top)
                b = int(b + (235 - b) * a_top)
            if y >= S - 2:                  # 底边压暗（2px）
                r, g, b = int(r * 0.90), int(g * 0.90), int(b * 0.90)
            px.append((r, g, b, int(tint[3] * 255)))
    img = Image.new("RGBA", (S, S))
    img.putdata(px)

    # 2) 三层描边在 4× 超采样画布上画，降采样得亚像素干净的边
    ss = 4
    big = img.resize((S * ss, S * ss), Image.LANCZOS)
    d = ImageDraw.Draw(big)
    d.rounded_rectangle([0, 0, S * ss - 1, S * ss - 1], radius=11 * ss,
                        outline=c8((0.01, 0.02, 0.05, 0.62)), width=int(3.2 * ss))
    d.rounded_rectangle([ss, ss, S * ss - ss - 1, S * ss - ss - 1], radius=10 * ss,
                        outline=c8(edge), width=int(2.4 * ss))
    d.rounded_rectangle([3 * ss, 3 * ss, S * ss - 3 * ss - 1, S * ss - 3 * ss - 1],
                        radius=8 * ss, outline=c8(glow), width=int(1.2 * ss))
    # 顶边受光 1px（降采样前画，随后一起乘圆角遮罩，四角不会长直角）
    d.line([(4 * ss, ss), (S * ss - 4 * ss, ss)], fill=c8(glow[:3] + (70 / 255.0,)),
           width=ss)
    out = big.resize((S, S), Image.LANCZOS)

    # 3) 重新乘回圆角遮罩：描边的直角轮廓不能覆盖圆角外的透明像素
    mask = Image.new("L", (S * ss, S * ss), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S * ss - 1, S * ss - 1],
                                           radius=10 * ss, fill=255)
    mask = mask.resize((S, S), Image.LANCZOS)
    r, g, b, a = out.split()
    a = ImageChops.multiply(a, mask)
    out = Image.merge("RGBA", (r, g, b, a))

    os.makedirs(OUT, exist_ok=True)
    p = os.path.join(OUT, name + ".png")
    out.save(p, "PNG", optimize=True)
    print("OK  %-12s center=%s top=%s corner=%s" % (
        name, out.getpixel((80, 80)), out.getpixel((80, 8)), out.getpixel((3, 3))))


if __name__ == "__main__":
    # 主按钮：玻璃暖金
    make("btn_gold",
         tint=(0.44, 0.34, 0.15, 0.84),
         edge=(0.96, 0.82, 0.46, 0.92),
         glow=(1.0, 0.95, 0.78, 0.55),
         seed=57)
    # 次按钮：玻璃冷蓝
    make("btn_steel",
         tint=(0.15, 0.20, 0.32, 0.82),
         edge=(0.66, 0.84, 1.0, 0.78),
         glow=(0.88, 0.95, 1.0, 0.42),
         seed=58)
