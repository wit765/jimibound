#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成「06 · 暗玻璃终版」通用按钮九宫格（纯标准库，无需 Pillow）。

参考：通用按钮视觉迭代总览第 06 号（12-07 glass_final，暗/亮背景自适应对比）。

视觉口径（维护者 2026-12-09 定档：去色标、加透明、底色比面板暗一档）：
- 冷灰蓝半透明玻璃底（alpha 0.42~0.78），在深蓝面板上比面板暗 10~14，
  既有独立控件感又不像黑条；
- 极细外描边 + 1px 内壁反光，不用浮雕高光条；
- 原先左侧「点 + 竖条」语义色标已移除，语义改由边框表达
  （normal 冷灰 / selected 青 / CTA 金 / danger 红 / disabled 灰）；
- Selected 用青色双层亮边；CTA 靠金色边框标识（右侧 chevron 已移除）；右下角小切角是 06 的造型指纹。

产物：assets/ui/themes/btn06_<variant>.png
      normal / hover / selected / cta / danger / disabled
九宫格边距：left 12 / right 12 / top 10 / bottom 10（源图 160px）。
"""

import math
import os
import struct
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "assets", "ui", "themes")

S = 160          # 源图边长
SS = 3           # 超采样倍率（抗锯齿）
M_LEFT = 12
M_RIGHT = 12
M_TOP = 10
M_BOTTOM = 10
RADIUS = 11.0    # 源图像素
CHAMFER = 5.0    # 右下角小切角


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else (hi if v > hi else v)


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(4))


def over(dst, src, cov):
    """src 以 cov 覆盖率叠到 dst（预乘 alpha 口径，返回 4 元组）。"""
    a = src[3] * cov
    if a <= 0.0:
        return dst
    out = [0.0] * 4
    for i in range(3):
        out[i] = src[i] * a + dst[i] * dst[3] * (1.0 - a)
    out[3] = a + dst[3] * (1.0 - a)
    if out[3] > 0.0:
        for i in range(3):
            out[i] /= out[3]
    return tuple(out)


def sd_round_rect(x, y, w, h, r):
    """到圆角矩形的 signed distance（负=内部）。"""
    qx = abs(x - w * 0.5) - (w * 0.5 - r)
    qy = abs(y - h * 0.5) - (h * 0.5 - r)
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


# variant -> (底色, 底色alpha, 外边框, 内壁反光, 外发光)
# 颜色为 0..1 浮点 RGBA。
# 2026-12-09 三次调整（定档）：开始面板主色实测 (44,55,78)。
# 近黑底 → 按钮 (20,29,44) 比面板暗 24+，成"黑条"；提亮到 .17/.22/.30
# → 按钮 (45,55,80) 与面板几乎同色，糊在一起。
# 本档取两者中间：按钮比面板暗约 10~14，既有独立控件感又不发闷。
# alpha 沿用上一档（透明度已达标），状态区分仍由边框承担。
VARIANTS = {
    "normal": dict(
        tint=(0.113, 0.150, 0.235), alpha=0.72,
        edge=(0.52, 0.63, 0.76, 0.52), glow=(0.68, 0.80, 0.94, 0.26),
        halo=None),
    "hover": dict(
        tint=(0.145, 0.190, 0.265), alpha=0.76,
        edge=(0.62, 0.74, 0.88, 0.68), glow=(0.78, 0.88, 1.00, 0.34),
        halo=None),
    "selected": dict(
        tint=(0.070, 0.200, 0.265), alpha=0.78,
        edge=(0.30, 0.88, 0.97, 0.96), glow=(0.72, 0.99, 1.00, 0.62),
        halo=(0.18, 0.82, 0.94, 0.34)),
    "cta": dict(
        tint=(0.120, 0.150, 0.210), alpha=0.74,
        edge=(0.94, 0.79, 0.44, 0.80), glow=(1.00, 0.92, 0.68, 0.30),
        halo=None),
    "danger": dict(
        tint=(0.190, 0.080, 0.110), alpha=0.76,
        edge=(0.92, 0.34, 0.40, 0.78), glow=(1.00, 0.60, 0.62, 0.28),
        halo=None),
    "disabled": dict(
        tint=(0.195, 0.215, 0.250), alpha=0.42,
        edge=(0.42, 0.48, 0.56, 0.26), glow=(0.60, 0.66, 0.74, 0.12),
        halo=None),
}


def render(variant):
    cfg = VARIANTS[variant]
    N = S * SS
    rows = []
    tint = cfg["tint"]
    alpha = cfg["alpha"]
    edge = cfg["edge"]
    glow = cfg["glow"]
    halo = cfg["halo"]

    for y in range(N):
        row = []
        fy = (y + 0.5) / SS
        for x in range(N):
            fx = (x + 0.5) / SS
            sd = sd_round_rect(fx, fy, float(S), float(S), RADIUS)

            # 右下角小切角：06 的造型指纹（只影响右下，其余仍是圆角矩形）
            u = S - fx
            v = S - fy
            cut_cov = clamp((u + v - CHAMFER) * SS * 0.7)
            body_cov = clamp(0.5 - sd * SS) * cut_cov

            # 底面：极弱纵向漫反射 + 低频颗粒；中心 alpha 恒定，九宫格平铺无接缝
            lum = 1.0 - 0.13 * clamp(fy / S) + 0.05 * (1.0 - clamp(fy / S))
            nz = (0.009 * math.sin(fx * 0.13) + 0.007 * math.sin(fy * 0.19)
                  + 0.005 * math.sin((fx + fy) * 0.07))
            lum *= 1.0 + nz
            base = (clamp(tint[0] * lum), clamp(tint[1] * lum),
                    clamp(tint[2] * lum), alpha)

            px = (0.0, 0.0, 0.0, 0.0)
            if body_cov > 0.0:
                px = over(px, base, body_cov)

                # 外描边：1px；内壁反光：再往内 1px（都在九宫格边距内）
                if -1.2 <= sd <= 0.3:
                    px = over(px, edge, clamp((sd + 1.2) * SS) * body_cov)
                elif -2.6 <= sd < -1.2:
                    px = over(px, glow, clamp((-sd - 1.2) * SS) * 0.7 * body_cov)
                elif halo is not None and -5.5 <= sd < -2.6:
                    px = over(px, halo, clamp((-sd - 2.6) / 2.9) * 0.45 * body_cov)

                # 顶边受光 / 底边压暗（1px，非浮雕）
                if 1.0 <= fy <= 2.2:
                    px = over(px, (0.92, 0.97, 1.0, 0.22), 0.55 * body_cov)
                if fy >= S - 2.5:
                    px = over(px, (0.0, 0.0, 0.0, 0.30), 0.7 * body_cov)

                # 切角斜边：给右下 5px 切角一条语义色细线，避免"缺一角"像破图
                if u + v >= CHAMFER - 0.2 and u + v <= CHAMFER + 1.2 and u < 16 and v < 16:
                    px = over(px, edge, 0.55 * body_cov)

            row.append(px)
        rows.append(row)

    # 降采样到 160×160：对预乘色求均值再反预乘
    img = bytearray()
    inv = 1.0 / (SS * SS)
    for y in range(S):
        img.append(0)  # PNG filter: none
        for x in range(S):
            acc = [0.0, 0.0, 0.0, 0.0]
            for dy in range(SS):
                for dx in range(SS):
                    p = rows[y * SS + dy][x * SS + dx]
                    for i in range(4):
                        acc[i] += p[i] * (p[3] if i < 3 else 1.0) * inv
            a = acc[3]
            if a > 0.0:
                r, g, b = [clamp(acc[i] / a) for i in range(3)]
            else:
                r = g = b = 0.0
            img.extend((int(r * 255 + 0.5), int(g * 255 + 0.5),
                        int(b * 255 + 0.5), int(clamp(a) * 255 + 0.5)))
    return bytes(img)


def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def write_png(path, raw):
    w = h = S
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9))
           + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(png)


def main():
    os.makedirs(OUT, exist_ok=True)
    print("[style06] 生成暗玻璃按钮 → assets/ui/themes/")
    for name in ("normal", "hover", "selected", "cta", "danger", "disabled"):
        raw = render(name)
        path = os.path.join(OUT, "btn06_%s.png" % name)
        write_png(path, raw)
        print("  OK  btn06_%-9s %d bytes" % (name, os.path.getsize(path)))
    print("[style06] 完成。九宫格边距 L%d R%d T%d B%d，圆角 %g，右下切角 %g。"
          % (M_LEFT, M_RIGHT, M_TOP, M_BOTTOM, RADIUS, CHAMFER))


if __name__ == "__main__":
    main()
