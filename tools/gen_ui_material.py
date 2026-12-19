#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 UI 材质九宫格纹理（面板 / 弹窗 / 凹槽 / 按钮）。

设计口径（可复核）：
- 每张图都是"受光方向自上而下"的材质：顶部内高光 → 中部漫反射 → 底部内阴影。
- 噪点是**乘性灰度**噪声（±2%~3%），模拟石板/磨砂玻璃的微颗粒，避免大面积平涂感。
- 描边为多层：外暗轮廓 + 主描边 + 内亮线（1px），这是"金边不像黄线"的关键。
- 圆角外 alpha 置 0，九宫格拉伸时四角保持原样不糊。

用法：python tools/gen_ui_material.py
产物：assets/ui/themes/*.png + 同名 .import（force_alpha_border 关闭）
"""
import os
import math
import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "assets", "ui", "themes")

# ---------------------------------------------------------------- 基础工具


def vgrad(size, stops):
    """纵向多段线性渐变。stops = [(pos0..1, (r,g,b,a)), ...] 按 pos 升序。"""
    h = size
    out = np.zeros((h, 4), dtype=np.float64)
    for i in range(h):
        t = i / max(1, h - 1)
        for k in range(len(stops) - 1):
            p0, c0 = stops[k]
            p1, c1 = stops[k + 1]
            if p0 <= t <= p1:
                f = 0.0 if p1 == p0 else (t - p0) / (p1 - p0)
                # smoothstep 让过渡不生硬
                f = f * f * (3.0 - 2.0 * f)
                for ch in range(4):
                    out[i, ch] = c0[ch] + (c1[ch] - c0[ch]) * f
                break
        else:
            out[i] = stops[-1][1] if t > stops[-1][0] else stops[0][1]
    return np.repeat(out[:, None, :], size, axis=1)  # h,w,4


def grain(arr, strength, seed=7, blur=0.7, weight=None):
    """乘性灰度噪点：模拟材质表面颗粒。weight 可按行衰减（九宫格中心需要弱化）。"""
    rng = np.random.default_rng(seed)
    n = rng.normal(0.0, 1.0, arr.shape[:2])
    # 简易 3x3 模糊，避免噪点像电视雪花
    k = blur
    n = (n * (1 - k) + np.roll(n, 1, 0) * k / 4 + np.roll(n, -1, 0) * k / 4
         + np.roll(n, 1, 1) * k / 4 + np.roll(n, -1, 1) * k / 4)
    if weight is not None:
        n = n * weight
    f = 1.0 + n * strength
    arr[..., :3] *= f[..., None]
    return arr


def mottle(arr, strength, seed=21, cells=5, edge=44):
    """低频斑驳：给大面积面板一点"表面不匀"，这是平面色块唯一能读出材质的办法。

    为什么不用逐像素噪点：
    - 1px 噪点在 1920 宽的屏幕上会被九宫格拉伸成糊斑，看着像脏；
    - 高频噪点与"干净"互斥，要么看不见，要么像屏幕雪花。

    所以用 cells×cells 的低频随机场做双三次放大（波长 ~30px 源像素）。
    中心区在九宫格下被拉伸十余倍，斑驳会变成极缓的大尺度起伏 ——
    这正是亚光/喷砂材料的样子，且不会出现周期重复。

    边距区权重归零：那 44px 是 1:1 绘制，与中心拉伸比例不同，
    若两边都有花纹，接缝会显出一条横带。
    """
    rng = np.random.default_rng(seed)
    small = (rng.normal(0.0, 1.0, (cells, cells)) * 40 + 128).clip(0, 255).astype(np.uint8)
    up = Image.fromarray(small, "L").resize((arr.shape[1], arr.shape[0]), Image.BICUBIC)
    n = (np.asarray(up, np.float64) - 128.0) / 40.0
    h = arr.shape[0]
    w = np.zeros((h, 1), dtype=np.float64)
    for y in range(h):
        d = min(y, h - 1 - y)
        if d <= edge:
            w[y, 0] = 0.0
        elif d < edge + 14:
            w[y, 0] = smooth((d - edge) / 14.0)
        else:
            w[y, 0] = 1.0
    arr[..., :3] *= (1.0 + n[..., None] * strength * w[..., None])
    return arr


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def lerp3(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def panel_field(size, edge, top_col, mid_col, bot_col):
    """九宫格专用色场：受光渐变**只发生在上下边距内**，中心区恒为 mid_col。

    这是九宫格的核心约束——中心区会被平铺/拉伸。若中心仍是渐变，
    平铺时每个 tile 自带一次渐变，就会出现周期条纹（看着像脏横纹）。
    """
    arr = np.zeros((size, size, 4), dtype=np.float64)
    for y in range(size):
        if y < edge:
            c = lerp3(top_col, mid_col, smooth(y / edge))
        elif y > size - edge:
            c = lerp3(mid_col, bot_col, smooth((y - (size - edge)) / edge))
        else:
            c = mid_col
        arr[y, :, :3] = c
    return arr


def center_fade(size, edge):
    """噪点行权重：边距区 1.0（颗粒明显），中心区 0.35（平铺接缝不可见）。"""
    w = np.ones((size, 1), dtype=np.float64)
    for y in range(size):
        d = min(y, size - 1 - y)
        if d > edge:
            w[y, 0] = 0.35
        elif d > edge - 10:
            w[y, 0] = 0.35 + 0.65 * smooth((edge - d) / 10.0)
    return w


def band(arr, y0, y1, color, power=1.0, from_top=True):
    """在 y0..y1 区间叠加一条渐隐的光/影带。"""
    h = arr.shape[0]
    for y in range(max(0, y0), min(h, y1)):
        if from_top:
            t = (y - y0) / max(1, (y1 - y0 - 1))
        else:
            t = (y1 - 1 - y) / max(1, (y1 - y0 - 1))
        a = (1.0 - t) ** power * (color[3] if len(color) > 3 else 1.0)
        c = color[:3]
        arr[y, :, :3] = arr[y, :, :3] * (1.0 - a) + np.array(c) * a
    return arr


def to_img(arr, radius, ss=4):
    """float RGBA(0..1) → 圆角 PNG。radius 为像素，ss 为超采样倍率（抗锯齿）。"""
    h, w = arr.shape[:2]
    a8 = np.clip(arr * 255.0, 0, 255).astype(np.uint8)
    img = Image.fromarray(a8, "RGBA")
    # 高倍圆角遮罩后缩小，得到干净抗锯齿边缘
    mask = Image.new("L", (w * ss, h * ss), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([0, 0, w * ss - 1, h * ss - 1], radius=radius * ss, fill=255)
    mask = mask.resize((w, h), Image.LANCZOS)
    r, g, b, a = img.split()
    a = Image.fromarray((np.asarray(a, np.float64) * (np.asarray(mask, np.float64) / 255.0))
                        .astype(np.uint8), "L")
    return Image.merge("RGBA", (r, g, b, a))


def _c8(color):
    """把颜色统一成 0~255 字节。

    这里曾经埋了一个隐蔽且致命的 bug：ring() 直接 int(round(c))，
    而整套色值是按 0~1 浮点写的，于是 (0.94,0.76,0.38) 被截成 (1,1,0) ——
    金色描边实际画出来是**近黑**。表现出来就是"所有边框都是一圈黑粗框、
    金边不像金"，并且因为黑边对比度极高，整屏显得又重又脏。
    """
    r, g, b = color[0], color[1], color[2]
    a = color[3] if len(color) > 3 else 255.0
    if max(r, g, b) <= 1.0:            # 0~1 浮点口径
        r, g, b = r * 255.0, g * 255.0, b * 255.0
    if a <= 1.0:
        a = a * 255.0
    return (int(round(r)), int(round(g)), int(round(b)), int(round(a)))


def ring(draw, box, radius, color, width, ss=4):
    """在超采样画布上画圆角轮廓（用于 1px 精细描边）。"""
    x0, y0, x1, y1 = [v * ss for v in box]
    col = _c8(color)
    draw.rounded_rectangle([x0, y0, x1 - 1, y1 - 1], radius=radius * ss,
                           outline=col, width=max(1, int(round(width * ss))))


def finish(img, strokes, radius, ss=4):
    """在超采样画布上叠加描边，然后降采样，得到亚像素级干净的边。

    关键：描边必须重新乘回原始圆角 alpha。否则描边的直角轮廓会覆盖圆角外的
    透明像素（RGB 被涂成金色、alpha 变 255），四角就会长出一小块"金色月牙"。
    """
    w, h = img.size
    keep = np.asarray(img.split()[3], np.float64) / 255.0   # 原始圆角遮罩
    big = img.resize((w * ss, h * ss), Image.LANCZOS).convert("RGBA")
    d = ImageDraw.Draw(big)
    for box, rad, col, wid in strokes:
        ring(d, box, rad, col, wid, ss)
    out = big.resize((w, h), Image.LANCZOS)
    r, g, b, a = out.split()
    aa = Image.fromarray(
        (np.asarray(a, np.float64) * keep).astype(np.uint8), "L")
    return Image.merge("RGBA", (r, g, b, aa))


def hline(img, y, color, alpha):
    """在圆角图上压一条 1px 水平线，用于「顶边受光 / 底边压暗」的定向边。

    为什么需要它：均匀一圈的描边只能读出"线框"，读不出"一块板"。
    真实材质的上缘接收环境光、下缘积暗，所以边必须是**有方向**的。
    线本身受圆角遮罩衰减，四角不会长出直角。
    """
    arr = np.asarray(img, np.float64).copy()
    keep = arr[..., 3] / 255.0
    a = alpha / 255.0
    row = arr[y, :, :3]
    c = np.array(color[:3], dtype=np.float64)
    arr[y, :, :3] = row + (c - row) * (a * keep[y, :])[:, None]
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def save(img, name, folder=None):
    folder = folder or OUT
    os.makedirs(folder, exist_ok=True)
    p = os.path.join(folder, name + ".png")
    img.save(p, "PNG", optimize=True)
    # 自己写 .import：九宫格需要 fix_alpha_border=false，否则边缘 alpha 被邻居色污染
    rel = os.path.basename(folder)
    imp = os.path.join(folder, name + ".png.import")
    with open(imp, "w", encoding="utf-8") as f:
        f.write(IMPORT_TMPL % {"name": name, "rel": rel})
    print("  OK  %-18s %sx%s" % (name, img.size[0], img.size[1]))


IMPORT_TMPL = """[remap]

importer="texture"
type="CompressedTexture2D"
path="res://.godot/imported/%(name)s.png-00000000000000000000000000000000.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://assets/ui/%(rel)s/%(name)s.png"
dest_files=["res://.godot/imported/%(name)s.png-00000000000000000000000000000000.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=false
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""

# ---------------------------------------------------------------- 具体材质

S = 160      # 源尺寸
EDGE = 44    # 九宫格边距
R = 18       # 圆角


def panel(name, top_col, mid_col, bot_col, radius, edge, grain_s,
          top_glow, bot_shade, strokes, base_a,
          top_line=78, bot_line=96, top_line_col=(1.0, 0.98, 0.92)):
    """通用面板：边距内受光渐变 + 中心恒色 + 极弱噪点 + 定向边（九宫格安全）。"""
    arr = panel_field(S, edge, top_col, mid_col, bot_col)
    arr[..., 3] = base_a
    arr = grain(arr, grain_s, weight=center_fade(S, edge))
    arr = mottle(arr, 0.055, seed=21, edge=edge)
    arr = band(arr, 0, 10, (1.0, 0.98, 0.90, top_glow), power=1.6, from_top=True)
    arr = band(arr, S - 14, S, (0.0, 0.0, 0.0, bot_shade), power=1.4, from_top=False)
    img = to_img(arr, radius)
    img = finish(img, strokes, radius)
    # 定向边：顶受光、底积暗。线宽固定 1px，位于九宫格边距内 → 任意尺寸都不会被拉粗。
    if top_line > 0:
        img = hline(img, 1, top_line_col, top_line)
    if bot_line > 0:
        img = hline(img, S - 2, (0.0, 0.0, 0.0), bot_line)
    save(img, name)


def btn(name, stops, radius, grain_s, strokes, hi=0.06, lo=0.10, band_px=3,
        top_line=64, bot_line=76):
    """按钮材质：平面填充 + 发丝边，**不做浮雕**。

    踩过的坑（务必别再犯）：源图 160px 高，若按 160px 设计"顶部 7px 高光 +
    底部 6px 阴影"，而九宫格边距只有 14px、按钮实际高度只有 30px，
    则中间渐变被压成 2px，两条受光带却仍是原始像素尺寸 → 占掉按钮 43% 高度，
    读起来就是一个塑料凸块。按钮越小越明显。

    按钮的正确表达是「色相 + 明度」而不是「浮雕」：
    主按钮靠暖色，次按钮靠一层比面板略亮的底 + 1px 发丝边。
    受光只留 3px 极弱过渡，作用仅是提示厚度，不能形成高光条。
    """
    arr = vgrad(S, stops)
    arr[..., 3] = 1.0
    arr = grain(arr, grain_s, seed=13)
    if hi > 0.0:
        arr = band(arr, 0, band_px, (1.0, 0.98, 0.92, hi), power=1.6, from_top=True)
    if lo > 0.0:
        arr = band(arr, S - band_px, S, (0.0, 0.0, 0.0, lo), power=1.4, from_top=False)
    img = to_img(arr, radius)
    img = finish(img, strokes, radius)
    if top_line > 0:
        img = hline(img, 1, (1.0, 0.98, 0.94), top_line)
    if bot_line > 0:
        img = hline(img, S - 2, (0.0, 0.0, 0.0), bot_line)
    save(img, name)


def glass_btn(name, tint, edge, glow, seed=57):
    """玻璃质感按钮：半透明深色玻璃底 + 双层亮边 + 顶部柔光。

    转译金环素材的材质语言（2026-11-24 维护者拍板）：
    - 「透」：底色 alpha 0.78~0.88，露出下方背景 → 深色玻璃而非实心平涂；
      这是与旧 btn() 最大的区别，旧版 alpha=1 全是实心。
    - 「精边」：外描边（暗）+ 主亮边（金/冷）+ 内淡反光 1px，三层构成玻璃折射边。
    - 「内高光」：顶部 3px 极弱亮带 + 底 2px 压暗，只在九宫格边距(12px)内，
      中心区保持恒平，避免 30px 高的按钮被压出塑料高光条。

    注意：中心区 alpha 必须在整行一致，否则九宫格平铺时中间会出现竖向接缝。
    """
    # 1) 半透明玻璃底：纵向极弱渐变，alpha 随色值给到 0.82 左右（透出背景）
    arr = np.zeros((S, S, 4), dtype=np.float64)
    for y in range(S):
        t = y / (S - 1)
        # 顶部稍亮、底部稍暗的漫反射；幅度很小，玻璃不是金属不需要强渐变
        lum = 1.0 - 0.18 * smooth(t)
        for c in range(3):
            arr[y, :, c] = tint[c] * lum
        arr[y, :, 3] = tint[3]            # 整行同 alpha → 平铺无接缝
    arr = grain(arr, 0.010, seed=seed)
    # 顶部柔光带（3px，落在边距内）
    arr = band(arr, 0, 3, (1.0, 0.98, 0.92, 0.16), power=1.6, from_top=True)
    arr = band(arr, S - 2, S, (0.0, 0.0, 0.0, 0.10), power=1.4, from_top=False)
    img = to_img(arr, 10)
    # 2) 三层边：外暗轮廓 → 主亮边 → 内淡反光（玻璃折射感）
    strokes = [
        ((0, 0, S, S), 11, (0.01, 0.02, 0.05, 0.62), 3.2),       # 外暗轮廓（略厚，托住玻璃）
        ((1, 1, S - 1, S - 1), 10, edge, 2.4),                    # 主亮边（金/冷）
        ((3, 3, S - 3, S - 3), 8, glow, 1.2),                     # 内淡反光（玻璃内壁）
    ]
    img = finish(img, strokes, 10)
    img = hline(img, 1, glow[:3], 70)                             # 顶边受光
    save(img, name)


# ---------------------------------------------------------------- 积分轨节点

RAIL_OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                        "assets", "ui", "points_rail")


def rail_disk(size=128, radius=63.0):
    """积分节点圆盘：一张**白色亮度蒙版**，运行时用 modulate 上色。

    为什么不做成彩色贴图：同一颗节点要在「未到达（冷灰蓝）/ 已到达（阵营色）/
    当前（提亮）」三种状态间切换，而阵营色有蓝与朱砂两种。烘彩色图要烘 6 张、
    换色板还得全部重烘；烘亮度蒙版则一份纹理走完所有状态，色值全部留在 GDScript。

    盘面层次只有两层：中心略亮 → 边缘压暗（径向）、上缘受光（纵向）。
    缺了这两层，60px 的圆就是一块平贴片，看不出"圆片"。
    """
    ss = 4
    n = size * ss
    yy, xx = np.mgrid[0:n, 0:n]
    c = (n - 1) / 2.0
    d = np.sqrt((xx - c) ** 2 + (yy - c) ** 2) / (radius * ss)
    alpha = np.clip((1.0 - d) * radius * ss + 0.5, 0.0, 1.0)    # 0.5px 抗锯齿边
    radial = 0.60 + 0.40 * np.clip(1.0 - d ** 2, 0.0, 1.0)
    vert = 1.0 - 0.16 * (yy / (n - 1))
    lum = np.clip(radial * vert, 0.0, 1.0)
    arr = np.zeros((n, n, 4), dtype=np.float64)
    arr[..., 0:3] = lum[..., None]
    arr[..., 3] = alpha
    img = Image.fromarray(np.clip(arr * 255.0, 0, 255).astype(np.uint8), "RGBA")
    img = img.resize((size, size), Image.LANCZOS)
    # 极弱颗粒：纯渐变在暗底上会显得像塑料片
    a = np.asarray(img, np.float64)
    rng = np.random.default_rng(41)
    nz = rng.normal(0.0, 1.0, a.shape[:2])
    nz = (nz + np.roll(nz, 1, 0) + np.roll(nz, -1, 0)
          + np.roll(nz, 1, 1) + np.roll(nz, -1, 1)) / 5.0
    a[..., :3] *= (1.0 + nz * 0.014)[..., None]
    img = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")
    save(img, "rail_disk", RAIL_OUT)


def rail_glow(size=192):
    """节点光环：径向 alpha 衰减（RGB 恒 1，形状全在 alpha 里）。

    直接 draw_circle 画光环是硬边圆盘，半径 60px 以上时圆周在屏幕上接近直线，
    叠两层就是两道可见的圈。真正的光必须逐像素衰减。
    """
    yy, xx = np.mgrid[0:size, 0:size]
    c = (size - 1) / 2.0
    t = np.sqrt((xx - c) ** 2 + (yy - c) ** 2) / c
    fall = np.clip(1.0 - t, 0.0, 1.0)
    a = 0.94 * fall ** 3.2 + 0.06 * fall          # 近处陡降 + 极弱远散
    arr = np.zeros((size, size, 4), dtype=np.float64)
    arr[..., 0:3] = 1.0
    arr[..., 3] = a
    save(Image.fromarray(np.clip(arr * 255.0, 0, 255).astype(np.uint8), "RGBA"),
         "rail_glow", RAIL_OUT)


def main():
    print("[ui_material] 生成九宫格材质 → assets/ui/themes/")
    E = EDGE

    # 1. 标准面板（冷蓝边）—— E1 海拔：卡片容器、侧栏、战报栏
    panel("panel_e1",
          (0.152, 0.215, 0.345), (0.120, 0.178, 0.290), (0.092, 0.140, 0.232),
          R, E, 0.012, 0.08, 0.14,
          [((1, 1, S - 1, S - 1), R - 1, (0.62, 0.76, 1.0, 30), 1.0)],
          0.94, top_line=84, bot_line=104)

    # 2. 弹窗（金边厚装帧）—— E3 海拔：模态
    panel("panel_e3",
          (0.185, 0.250, 0.380), (0.150, 0.210, 0.330), (0.110, 0.160, 0.262),
          20, E, 0.010, 0.13, 0.18,
          [((1, 1, S - 1, S - 1), 19, (0.94, 0.76, 0.38, 205), 1.0),
           ((4, 4, S - 4, S - 4), 16, (0.94, 0.76, 0.38, 62), 1.0)],
          0.975, top_line=132, bot_line=132, top_line_col=(1.0, 0.90, 0.60))

    # 3. 凹槽（输入框 / 卡行 / 内嵌区）—— E0 海拔：内凹
    #    凹槽是"顶暗底亮"，与面板相反，这是内凹感的唯一来源。
    arr = panel_field(S, 30, (0.038, 0.064, 0.114), (0.062, 0.098, 0.168),
                      (0.078, 0.118, 0.196))
    arr[..., 3] = 0.90
    arr = grain(arr, 0.010, weight=center_fade(S, 30))
    arr = mottle(arr, 0.040, seed=33, edge=30)
    arr = band(arr, 0, 12, (0.0, 0.0, 0.0, 0.22), power=1.5, from_top=True)
    arr = band(arr, S - 6, S, (0.70, 0.84, 1.0, 0.06), power=1.2, from_top=False)
    img = to_img(arr, 10)
    img = finish(img, [((1, 1, S - 1, S - 1), 9, (0.035, 0.060, 0.105, 210), 1.0),
                       ((2, 2, S - 2, S - 2), 8, (0.62, 0.76, 1.0, 20), 1.0)], 10)
    save(img, "inset_slot")

    # 3b. 中性底板（灰度材质）—— 供战场/区域底板按控制方染色用。
    #     深蓝纹理乘暖色会溢色失真，所以染色类底板必须用中性灰基底 + modulate。
    panel("plate_soft",
          (0.720, 0.760, 0.860), (0.580, 0.620, 0.720), (0.420, 0.460, 0.550),
          19, E, 0.012, 0.10, 0.18,
          [((1, 1, S - 1, S - 1), 18, (1.0, 1.0, 1.0, 34), 1.0)],
          1.0, top_line=0, bot_line=0)

    # 4. 主按钮（玻璃暖金）：2026-11-24 换玻璃材质，转译计分器金环语言。
    #    半透明暖金底(alpha 0.84) + 三层金边 + 顶柔光；透出下方背景不再实心平涂。
    glass_btn("btn_gold",
        tint=(0.44, 0.34, 0.15, 0.84),
        edge=(0.96, 0.82, 0.46, 0.92),        # 主金边
        glow=(1.0, 0.95, 0.78, 0.55),         # 内壁暖白反光
        seed=57)

    # 5. 次按钮（玻璃冷蓝）：半透明冷蓝底 + 冷亮边，和面板拉开但不抢主按钮。
    glass_btn("btn_steel",
        tint=(0.15, 0.20, 0.32, 0.82),
        edge=(0.66, 0.84, 1.0, 0.78),         # 冷蓝亮边
        glow=(0.88, 0.95, 1.0, 0.42),         # 内壁冷白反光
        seed=58)

    # 6. 背景柔光（径向渐变）—— 不能用 draw_circle 模拟：
    #    draw_circle 是硬边纯色圆盘，600px 半径的圆周在屏幕上近乎一条直线，
    #    三层叠起来就是三道可见的弧形硬边，把画面切成互相错位的几块。
    #    真正的光必须有连续衰减，所以烘一张径向渐变图，用 modulate 上色。
    glow = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    ga = np.zeros((512, 512, 4), dtype=np.float64)
    yy, xx = np.mgrid[0:512, 0:512]
    r = np.sqrt((xx - 255.5) ** 2 + (yy - 255.5) ** 2) / 255.5
    fall = np.clip(1.0 - r, 0.0, 1.0) ** 2.4        # 中心 1 → 边缘 0，二次以上衰减避免"圆盘感"
    ga[..., 0:3] = 1.0
    ga[..., 3] = fall
    glow = Image.fromarray(np.clip(ga * 255, 0, 255).astype(np.uint8), "RGBA")
    save(glow, "bg_glow")

    # 7. 积分轨节点：亮度蒙版圆盘 + 径向光环（走 assets/ui/points_rail/）
    rail_disk()
    rail_glow()

    print("[ui_material] 完成。九宫格边距统一 = %dpx，圆角 10~20px。" % E)


if __name__ == "__main__":
    main()
