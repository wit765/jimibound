# -*- coding: utf-8 -*-
"""
《jimibound》星辉美术资产构建脚本 v1
====================================
把 assets/_art_v1/ 下的 AI 源图 + 程序化绘制，统一处理成可入工程的成品。

用法：
    python tools/art_pipeline/build_art_v1.py all
    python tools/art_pipeline/build_art_v1.py icons
    python tools/art_pipeline/build_art_v1.py stills
    python tools/art_pipeline/build_art_v1.py sheets

设计原则
--------
1. 加法混合资产一律黑底 #000000，不抠图（亮度即强度）。
2. 透明混合资产（图标）由程序化绘制直接产出真 alpha，不走品红 keyout。
3. 序列帧不逐帧硬画：从单张静帧程序化派生（缩放 / 亮度 / 位移 / 揭示遮罩 / 叠加旋转层）。
4. 水印：背景类靠裁切避开；1:1 类靠「中性灰判据」抹除（金/青线条不受影响）。
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "assets", "_art_v1")

# 成品落位（跟工程现有目录约定对齐）
OUT_BG = os.path.join(ROOT, "assets", "ui", "themes", "backgrounds")
OUT_FX = os.path.join(ROOT, "assets", "ui", "fx")
OUT_ICON = os.path.join(ROOT, "assets", "ui", "icons")
OUT_ANIM = os.path.join(ROOT, "assets", "ui", "anim")
OUT_ART = os.path.join(ROOT, "assets", "ui", "art")

GOLD = (240, 199, 97)
CYAN = (79, 227, 208)
ICON_BASE = (220, 230, 242)   # #DCE6F2 单色底，引擎按 domain_palette 染
ICON_HI = (255, 255, 255)

DOMAINS = {
    "fury":  (217, 72, 62),    # #D9483E 炽烈
    "calm":  (72, 168, 122),   # #48A87A 翠意
    "mind":  (62, 155, 224),   # #3E9BE0 灵光
    "body":  (224, 135, 58),   # #E0873A 摧破
    "chaos": (164, 92, 214),   # #A45CD6 混沌
    "order": (229, 192, 74),   # #E5C04A 序理
}

STATES = ["stun", "bulwark", "backline", "immune", "exhausted", "fleeting",
          "spell_shield", "empowered"]

PAD = 2  # 精灵表帧间缓冲


def ensure(*dirs):
    for d in dirs:
        os.makedirs(d, exist_ok=True)


# ---------------------------------------------------------------- 通用工具

def strip_watermark(im, fill=(0, 0, 0)):
    """抹掉右下角「AI生成 WORKBUDDY」水印。

    判据：中性灰（max-min < 50）且亮度 > 40。金线（R-B 大）与青线（B-R 大）
    都不是中性灰，因此不会被误伤。遮罩膨胀 3px 吃掉抗锯齿边。
    """
    im = im.convert("RGB")
    w, h = im.size
    px = im.load()
    x0, y0 = int(w * 0.76), int(h * 0.84)
    mask = set()
    for y in range(y0, h):
        for x in range(x0, w):
            r, g, b = px[x, y]
            mx, mn = max(r, g, b), min(r, g, b)
            if mn > 40 and (mx - mn) < 50:
                mask.add((x, y))
    if not mask:
        return im, 0
    grown = set()
    for (x, y) in mask:
        for dy in range(-3, 4):
            for dx in range(-3, 4):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h:
                    grown.add((nx, ny))
    for (x, y) in grown:
        px[x, y] = fill
    return im, len(grown)


def crop_169(im):
    """1536x1024 源图裁成 16:9（裁掉底部 160px，正好避开水印区）。"""
    w, h = im.size
    th = int(w * 9 / 16)
    return im.crop((0, 0, w, th))


def crop_square(im, side=None):
    """居中裁正方形。"""
    w, h = im.size
    s = side or min(w, h)
    x0 = (w - s) // 2
    y0 = (h - s) // 2
    return im.crop((x0, y0, x0 + s, y0 + s))


def crush_black(im, pct=0.90):
    """压黑位：AI 生成图的「黑底」实测常带 2~16 的灰雾。

    若不压掉，静帧缩放后贴到纯黑画布上会露出一块可见矩形。
    取四边 6% 环带的 pct 分位作黑位 B，做 out = (v-B) * 255/(255-B)。
    """
    w, h = im.size
    px = im.load()
    band = []
    for y in range(h):
        for x in range(w):
            if x < int(w * 0.06) or x >= int(w * 0.94) \
                    or y < int(h * 0.06) or y >= int(h * 0.94):
                r, g, b = px[x, y]
                band.append(max(r, g, b))
    band.sort()
    B = band[int(len(band) * pct)]
    if B <= 0:
        return im, 0
    k = 255.0 / (255 - B)
    lut = [max(0, min(255, int((v - B) * k))) for v in range(256)]
    return im.point(lut * 3), B


def add(a, b):
    """加法混合两张同尺寸 RGB 图。"""
    return Image.blend(a, b, 0.5) if False else _add(a, b)


def _add(a, b):
    pa, pb = a.load(), b.load()
    w, h = a.size
    out = Image.new("RGB", (w, h), (0, 0, 0))
    po = out.load()
    for y in range(h):
        for x in range(w):
            r1, g1, b1 = pa[x, y]
            r2, g2, b2 = pb[x, y]
            po[x, y] = (min(255, r1 + r2), min(255, g1 + g2), min(255, b1 + b2))
    return out


def scale_alpha(im, k):
    """整体乘亮度系数 k（加法混合资产用）。"""
    if k >= 0.999:
        return im
    return im.point(lambda v: int(v * k))


def tint_from_mask(mask, color):
    """L 遮罩 -> 纯色 RGB（黑底）。"""
    w, h = mask.size
    out = Image.new("RGB", (w, h), (0, 0, 0))
    pm, po = mask.load(), out.load()
    for y in range(h):
        for x in range(w):
            a = pm[x, y]
            if a:
                po[x, y] = (color[0] * a // 255, color[1] * a // 255, color[2] * a // 255)
    return out


def reveal_mask(size, frac, soft=0.06):
    """从左到右的揭示遮罩，frac=1 全开。"""
    w, h = size
    m = Image.new("L", (w, h), 0)
    pm = m.load()
    edge = frac * w
    softpx = max(1, int(soft * w))
    for x in range(w):
        if x < edge - softpx:
            v = 255
        elif x < edge:
            v = int(255 * (edge - x) / softpx)
        else:
            v = 0
        for y in range(h):
            pm[x, y] = v
    return m


def apply_mask(im, mask):
    return Image.composite(im, Image.new("RGB", im.size, (0, 0, 0)), mask)


def make_sheet(frames, cols, pad=PAD):
    """合成精灵表：四周与帧间统一 pad 缓冲。"""
    fw, fh = frames[0].size
    rows = (len(frames) + cols - 1) // cols
    W = cols * fw + (cols + 1) * pad
    H = rows * fh + (rows + 1) * pad
    sheet = Image.new("RGB", (W, H), (0, 0, 0))
    for i, f in enumerate(frames):
        cx = pad + (i % cols) * (fw + pad)
        cy = pad + (i // cols) * (fh + pad)
        sheet.paste(f, (cx, cy))
    return sheet


# ---------------------------------------------------------------- 程序化图标

class Cv:
    """在 96 单位坐标系里作画，ss 倍超采样后缩到 size。"""

    def __init__(self, size=96, ss=8):
        self.size = size
        self.ss = ss
        self.k = size * ss / 96.0
        self.main = Image.new("L", (size * ss, size * ss), 0)
        self.hi = Image.new("L", (size * ss, size * ss), 0)
        self.dm = ImageDraw.Draw(self.main)
        self.dh = ImageDraw.Draw(self.hi)

    def _p(self, x, y):
        return (x * self.k, y * self.k)

    def _w(self, w):
        return max(1, int(round(w * self.k)))

    def poly(self, pts, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.polygon([self._p(x, y) for x, y in pts], fill=fill)

    def circ(self, cx, cy, r, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.ellipse([self._p(cx - r, cy - r), self._p(cx + r, cy + r)], fill=fill)

    def ring(self, cx, cy, r, w, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.ellipse([self._p(cx - r, cy - r), self._p(cx + r, cy + r)],
                  outline=fill, width=self._w(w))

    def line(self, x0, y0, x1, y1, w, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.line([self._p(x0, y0), self._p(x1, y1)], fill=fill, width=self._w(w))

    def polyline(self, pts, w, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.line([self._p(x, y) for x, y in pts], fill=fill, width=self._w(w),
               joint="curve")

    def arc(self, cx, cy, r, a0, a1, w, fill=255, layer="main"):
        d = self.dm if layer == "main" else self.dh
        d.arc([self._p(cx - r, cy - r), self._p(cx + r, cy + r)], a0, a1,
              fill=fill, width=self._w(w))

    def finish(self, path, base=ICON_BASE, hi=ICON_HI, hi_amt=0.55):
        a = self.main.resize((self.size, self.size), Image.LANCZOS)
        h = self.hi.resize((self.size, self.size), Image.LANCZOS)
        img = Image.new("RGBA", (self.size, self.size), (0, 0, 0, 0))
        pa, ph, po = a.load(), h.load(), img.load()
        for y in range(self.size):
            for x in range(self.size):
                av = pa[x, y]
                if not av:
                    continue
                t = ph[x, y] / 255.0 * hi_amt
                po[x, y] = (
                    int(base[0] + (hi[0] - base[0]) * t),
                    int(base[1] + (hi[1] - base[1]) * t),
                    int(base[2] + (hi[2] - base[2]) * t),
                    av,
                )
        img.save(path)
        return img


def _rot(pts, deg, cx=48, cy=48):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * ca - (y - cy) * sa,
             cy + (x - cx) * sa + (y - cy) * ca) for x, y in pts]


# ---- 六个领域：轮廓必须互不相同（色觉障碍可辨）

def g_fury(c):
    """炽烈：尖角外张 —— 实心六芒尖星。"""
    pts = []
    for i in range(12):
        ang = math.pi * 2 * i / 12 - math.pi / 2
        r = 40 if i % 2 == 0 else 15
        pts.append((48 + r * math.cos(ang), 48 + r * math.sin(ang)))
    c.poly(pts)
    inner = []
    for i in range(12):
        ang = math.pi * 2 * i / 12 - math.pi / 2
        r = 21 if i % 2 == 0 else 8
        inner.append((48 + r * math.cos(ang), 48 + r * math.sin(ang)))
    c.polyline(inner + [inner[0]], 1.2, layer="hi")


def g_calm(c):
    """翠意：圆润闭合 —— 叶片（两尖 + 中脉）。"""
    left = [(48 - 25 * math.sin(math.pi * t), 8 + 80 * t) for t in
            [i / 60.0 for i in range(61)]]
    right = [(48 + 25 * math.sin(math.pi * t), 8 + 80 * t) for t in
             [i / 60.0 for i in range(60, -1, -1)]]
    c.poly(left + right)
    c.line(48, 22, 48, 74, 1.4, layer="hi")


def g_mind(c):
    """灵光：放射对称 —— 中心圆 + 八道分离射线（镂空）。"""
    c.circ(48, 48, 10)
    for i in range(8):
        ang = math.pi * 2 * i / 8 - math.pi / 2
        c.line(48 + 18 * math.cos(ang), 48 + 18 * math.sin(ang),
               48 + 40 * math.cos(ang), 48 + 40 * math.sin(ang), 4.5)
    c.ring(48, 48, 14, 1.2, layer="hi")


def g_body(c):
    """摧破：方形厚重 —— 倒角实心方块。"""
    a, b, ch = 12, 84, 11
    c.poly([(a + ch, a), (b - ch, a), (b, a + ch), (b, b - ch),
            (b - ch, b), (a + ch, b), (a, b - ch), (a, a + ch)])
    i = 9
    c.polyline([(a + ch + i, a + i), (b - ch - i, a + i), (b - i, a + ch + i),
                (b - i, b - ch - i), (b - ch - i, b - i), (a + ch + i, b - i),
                (a + i, b - ch - i), (a + i, a + ch + i),
                (a + ch + i, a + i)], 1.3, layer="hi")


def g_chaos(c):
    """混沌：不对称螺旋 —— 线宽随半径增长的单条螺旋。"""
    pts = []
    for i in range(0, 361):
        t = i / 360.0
        ang = t * 2.25 * 2 * math.pi + math.pi / 2
        r = 7 + 32 * t
        pts.append((48 + r * math.cos(ang), 48 + r * math.sin(ang)))
    for i in range(len(pts) - 1):
        t = i / float(len(pts))
        c.line(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1],
               2.0 + 6.5 * t)
    c.polyline(pts, 1.2, layer="hi")


def g_order(c):
    """序理：正多边形规整 —— 空心正六边形 + 实心内核。"""
    hexo = [(48 + 40 * math.cos(math.pi * 2 * i / 6 - math.pi / 2),
             48 + 40 * math.sin(math.pi * 2 * i / 6 - math.pi / 2))
            for i in range(6)]
    c.polyline(hexo + [hexo[0]], 6.5)
    hexi = [(48 + 14 * math.cos(math.pi * 2 * i / 6 - math.pi / 2),
             48 + 14 * math.sin(math.pi * 2 * i / 6 - math.pi / 2))
            for i in range(6)]
    c.poly(hexi)
    hexh = [(48 + 30 * math.cos(math.pi * 2 * i / 6 - math.pi / 2),
             48 + 30 * math.sin(math.pi * 2 * i / 6 - math.pi / 2))
            for i in range(6)]
    c.polyline(hexh + [hexh[0]], 1.2, layer="hi")


DOMAIN_GLYPH = {"fury": g_fury, "calm": g_calm, "mind": g_mind,
                "body": g_body, "chaos": g_chaos, "order": g_order}


# ---- 八个状态图标

def s_stun(c):
    """眩晕：三颗散落的小四芒星（眼冒金星）。"""
    def spark(cx, cy, r):
        p = []
        for i in range(8):
            ang = math.pi * 2 * i / 8 - math.pi / 2
            rr = r if i % 2 == 0 else r * 0.34
            p.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
        c.poly(p)
    spark(29, 30, 25)
    spark(71, 37, 17)
    spark(42, 73, 20)


def s_bulwark(c):
    """壁垒：盾形。"""
    c.poly([(48, 9), (80, 20), (80, 47), (48, 89), (16, 47), (16, 20)])
    c.polyline([(48, 24), (68, 31), (68, 46), (48, 72), (28, 46), (28, 31),
                (48, 24)], 1.4, layer="hi")


def s_backline(c):
    """后排：双层后退箭头。"""
    for dx in (0, 24):
        c.polyline([(40 + dx, 20), (17 + dx, 48), (40 + dx, 76)], 9)


def s_immune(c):
    """免疫：圆环 + 斜杠（效果无效）。"""
    c.ring(48, 48, 35, 7)
    c.line(24, 24, 72, 72, 7)


def s_exhausted(c):
    """横置：270° 旋转箭头。"""
    c.arc(48, 48, 31, -90, 180, 7)
    ang = math.radians(180)
    tx, ty = 48 + 31 * math.cos(ang), 48 + 31 * math.sin(ang)
    c.poly([(tx - 12, ty - 9), (tx + 11, ty), (tx - 12, ty + 9)])
    c.arc(48, 48, 21, -60, 150, 1.3, layer="hi")


def s_fleeting(c):
    """迅逝：三道错落疾风线。"""
    c.line(14, 33, 78, 33, 8)
    c.line(28, 49, 90, 49, 8)
    c.line(14, 65, 62, 65, 8)


def s_spell_shield(c):
    """法盾：菱形护罩 + 内核。"""
    d = [(48, 8), (88, 48), (48, 88), (8, 48)]
    c.polyline(d + [d[0]], 7)
    c.poly([(48, 34), (62, 48), (48, 62), (34, 48)])
    dh = [(48, 20), (76, 48), (48, 76), (20, 48)]
    c.polyline(dh + [dh[0]], 1.2, layer="hi")


def s_empowered(c):
    """已强化：实心上箭头（与 backline 的 V 形拉开）。"""
    c.poly([(48, 8), (82, 50), (14, 50)])
    c.poly([(36, 50), (60, 50), (60, 88), (36, 88)])
    c.polyline([(48, 22), (66, 44), (30, 44), (48, 22)], 1.3, layer="hi")


STATE_GLYPH = {"stun": s_stun, "bulwark": s_bulwark, "backline": s_backline,
               "immune": s_immune, "exhausted": s_exhausted,
               "fleeting": s_fleeting, "spell_shield": s_spell_shield,
               "empowered": s_empowered}


def build_icons():
    ensure(OUT_ICON)
    for name, fn in DOMAIN_GLYPH.items():
        c = Cv(96, 8)
        fn(c)
        c.finish(os.path.join(OUT_ICON, "icon_domain_%s_v1.png" % name))
    for name, fn in STATE_GLYPH.items():
        c = Cv(96, 8)
        fn(c)
        c.finish(os.path.join(OUT_ICON, "icon_state_%s_v1.png" % name))
    print("[icons] 6 领域 + %d 状态 -> %s" % (len(STATES), OUT_ICON))


# ---------------------------------------------------------------- 静帧处理

BG_MAP = {
    "env_lobby_bg_aurora_v1": "env_lobby_bg_aurora_v1_src.png",
    "env_battle_bg_bamboo_v1": "env_battle_bg_bamboo_v1_src.png",
    "env_battle_bg_paper_v1": "env_battle_bg_paper_v1b_src.png",
    "env_battle_bg_catwindow_v1": "env_battle_bg_catwindow_v1b_src.png",
    "env_battle_bg_aurora_v1": "env_battle_bg_aurora_v1_src.png",
}

STILL_MAP = {
    # 名称: (源文件, 成品边长, 是否先裁白边, 内缩比例)
    "anim_bf_ambient_ogn284_v1": ("anim_bf_ambient_ogn284_v1_src.png", 256, False, 1.0),
    "anim_bf_ambient_ogn275_v1": ("anim_bf_ambient_ogn275_v1_src.png", 256, False, 1.0),
    "anim_bf_ambient_ogn276_v1": ("anim_bf_ambient_ogn276_v1_src.png", 256, True, 0.76),
    "fx_hit_slash_v1": ("fx_hit_slash_v1_src.png", 256, False, 1.0),
    "fx_hit_blunt_v1": ("fx_hit_blunt_v1_src.png", 256, False, 1.0),
    "fx_hit_pierce_v1": ("fx_hit_pierce_v1_src.png", 256, False, 1.0),
    "fx_chain_link_v1": ("fx_chain_link_v1_src.png", 256, False, 1.0),
    "fx_score_pulse_v1": ("fx_score_pulse_v1_src.png", 256, False, 1.0),
    "env_bf_panel_deco_v1": ("env_bf_panel_deco_v1b_src.png", 1024, False, 1.0),
}

# 环境循环整体增益：叠加在战场面板上，卡面必须在它之上清晰可读。
AMBIENT_GAIN = 0.50
AMBIENT_ORBIT_ALPHA = 0.34


def build_stills():
    ensure(OUT_BG, OUT_FX, OUT_ANIM, OUT_ART)
    for name, src in BG_MAP.items():
        im = Image.open(os.path.join(SRC, src)).convert("RGB")
        out = crop_169(im).resize((2048, 1152), Image.LANCZOS)
        out.save(os.path.join(OUT_BG, name + ".png"))
        print("[bg] %s -> 2048x1152" % name)

    for name, (src, side, border, inner) in STILL_MAP.items():
        im = Image.open(os.path.join(SRC, src)).convert("RGB")
        if border:                       # ogn276 源图带 24px 白边
            w, h = im.size
            im = im.crop((28, 28, w - 28, h - 28))
        im, n = strip_watermark(im, (0, 0, 0))
        if name == "env_bf_panel_deco_v1":
            im = crop_169(im).resize((1024, 576), Image.LANCZOS)
            im, B = crush_black(im)
            im.save(os.path.join(OUT_ART, name + ".png"))
            print("[still] %s -> 1024x576 (水印 %d px, 黑位 %d)" % (name, n, B))
            continue
        if inner < 1.0:                  # 裁掉源图自带的装饰外框
            w, h = im.size
            cw, ch = int(w * inner), int(h * inner)
            im = im.crop(((w - cw) // 2, (h - ch) // 2,
                          (w - cw) // 2 + cw, (h - ch) // 2 + ch))
        im = crop_square(im).resize((side, side), Image.LANCZOS)
        im, B = crush_black(im)
        im.save(os.path.join(SRC, name + "_still.png"))
        print("[still] %s -> %dx%d (水印 %d px, 黑位 %d)" % (name, side, side, n, B))

    # 胜利主视觉：不透明图，水印用周边中值填
    im = Image.open(os.path.join(SRC, "img_victory_keyart_v1_src.png")).convert("RGB")
    im, n = strip_watermark(im, (10, 16, 48))
    im.save(os.path.join(OUT_ART, "img_victory_keyart_v1.png"))
    print("[still] img_victory_keyart_v1 -> 1024x1024 (水印抹除 %d px)" % n)


# ---------------------------------------------------------------- 序列帧派生

def _load_still(name):
    return Image.open(os.path.join(SRC, name + "_still.png")).convert("RGB")


def _scaled(im, k):
    """以画布中心为锚点缩放（k<1 缩小，k>1 放大），黑底补齐。"""
    if abs(k - 1.0) < 1e-3:
        return im
    w, h = im.size
    nw, nh = max(1, int(w * k)), max(1, int(h * k))
    s = im.resize((nw, nh), Image.LANCZOS)
    out = Image.new(im.mode, (w, h), 0)
    out.paste(s, ((w - nw) // 2, (h - nh) // 2))
    return out


def _shifted(im, dx):
    w, h = im.size
    out = Image.new(im.mode, (w, h), 0)
    out.paste(im, (dx, 0))
    return out


def frames_pulse(base):
    """得分脉冲 6 帧：弹出 → 外扩 → 消散。"""
    ks = [0.50, 0.64, 0.76, 0.86, 0.94, 1.00]
    al = [1.00, 1.00, 0.92, 0.75, 0.45, 0.00]
    return [scale_alpha(_scaled(base, k), a) for k, a in zip(ks, al)]


def frames_slash(base):
    """命中刀光 6 帧：左→右揭示 + 轻微外扩 + 消散。hit_frame = 3。"""
    out = []
    rv = [0.50, 0.80, 1.00, 1.00, 1.00, 1.00]
    ks = [0.94, 0.98, 1.02, 1.06, 1.10, 1.14]
    al = [0.60, 1.00, 1.00, 0.75, 0.45, 0.15]
    for r, k, a in zip(rv, ks, al):
        f = _scaled(base, k)
        if r < 1.0:
            f = apply_mask(f, reveal_mask(f.size, r))
        out.append(scale_alpha(f, a))
    return out


def frames_blunt(base):
    """命中钝击 6 帧：同心环外扩 + 消散。hit_frame = 3。"""
    ks = [0.45, 0.60, 0.75, 0.88, 0.96, 1.00]
    al = [1.00, 1.00, 0.90, 0.70, 0.42, 0.00]
    return [scale_alpha(_scaled(base, k), a) for k, a in zip(ks, al)]


def frames_pierce(base):
    """命中穿刺 6 帧：针体自左贯入 → 到位 → 消散。hit_frame = 3。"""
    dx = [-80, -48, -16, 0, 0, 0]
    al = [1.00, 1.00, 1.00, 0.90, 0.55, 0.20]
    return [scale_alpha(_shifted(base, d), a) for d, a in zip(dx, al)]


def frames_chain(base):
    """结算链 8 帧：能量自左向右贯通 → 满亮 → 消散。fx_frame = 4。"""
    out = []
    rv = [0.15, 0.40, 0.70, 1.00, 1.00, 1.00, 1.00, 1.00]
    al = [0.70, 1.00, 1.00, 1.00, 1.15, 0.80, 0.50, 0.20]
    for r, a in zip(rv, al):
        f = base
        if r < 1.0:
            f = apply_mask(f, reveal_mask(f.size, r))
        out.append(scale_alpha(f, min(a, 1.0)) if a <= 1.0
                   else _brighten(f, a))
    return out


def _brighten(im, k):
    return im.point(lambda v: min(255, int(v * k)))


def _orbit_layer(size, t, color=GOLD, alpha=0.5):
    """程序化旋转层：两段 120° 能量弧，24 帧转满一圈（无缝循环）。"""
    ss = 4
    w = size * ss
    m = Image.new("L", (w, w), 0)
    d = ImageDraw.Draw(m)
    r = w * 0.46
    wdt = max(2, int(w * 0.012))
    base = t * 360.0
    for k in range(2):
        a0 = base + k * 180.0
        d.arc([w / 2 - r, w / 2 - r, w / 2 + r, w / 2 + r],
              a0, a0 + 120.0, fill=int(255 * alpha), width=wdt)
    m = m.resize((size, size), Image.LANCZOS)
    return tint_from_mask(m, color)


def frames_ambient(base, n=24):
    """战场环境 24 帧循环：静帧呼吸（缩放 + 亮度）+ 旋转能量弧。2 秒一圈。"""
    out = []
    for i in range(n):
        t = i / float(n)
        k = 1.0 + 0.030 * math.sin(2 * math.pi * t)
        b = (0.84 + 0.16 * math.sin(2 * math.pi * t + math.pi / 2)) * AMBIENT_GAIN
        f = scale_alpha(_scaled(base, k), b)
        out.append(_add(f, _orbit_layer(base.size[0], t, GOLD, AMBIENT_ORBIT_ALPHA)))
    return out


def frames_rune_activate(domain, size=128):
    """符文激活 8 帧：暗 → 爆亮 + 金环外扩 → 回落定格。fx_frame = 3。"""
    color = DOMAINS[domain]
    c = Cv(size, 8)
    DOMAIN_GLYPH[domain](c)
    glyph = c.main.resize((size, size), Image.LANCZOS)
    bloom = glyph.filter(ImageFilter.GaussianBlur(size * 0.055))

    bright = [0.30, 0.55, 0.85, 1.20, 1.10, 1.00, 0.95, 0.90]
    gscale = [0.86, 0.92, 0.98, 1.04, 1.02, 1.00, 1.00, 1.00]
    ring_r = [0.00, 0.22, 0.36, 0.50, 0.62, 0.72, 0.80, 0.00]
    ring_a = [0.00, 0.50, 0.85, 1.00, 0.75, 0.45, 0.20, 0.00]
    bl_amt = [0.10, 0.30, 0.60, 1.00, 0.80, 0.50, 0.30, 0.20]

    out = []
    for i in range(8):
        g = _scaled(glyph, gscale[i])
        b = _scaled(bloom, gscale[i])
        gb = min(1.0, bright[i])
        layer = _add(scale_alpha(tint_from_mask(g, color), gb),
                     scale_alpha(tint_from_mask(b, color), bl_amt[i] * 0.8))
        if bright[i] > 1.0:
            layer = _brighten(layer, bright[i])
        if ring_r[i] > 0:
            ss = 4
            W = size * ss
            m = Image.new("L", (W, W), 0)
            d = ImageDraw.Draw(m)
            rr = W * ring_r[i] * 0.5
            d.ellipse([W / 2 - rr, W / 2 - rr, W / 2 + rr, W / 2 + rr],
                      outline=int(255 * ring_a[i]), width=max(2, int(W * 0.02)))
            m = m.resize((size, size), Image.LANCZOS)
            layer = _add(layer, tint_from_mask(m, GOLD))
        out.append(layer)
    return out


def build_sheets():
    ensure(OUT_FX, OUT_ANIM)
    jobs = [
        ("fx_score_pulse_v1", frames_pulse, 6, OUT_FX),
        ("fx_hit_slash_v1", frames_slash, 6, OUT_FX),
        ("fx_hit_blunt_v1", frames_blunt, 6, OUT_FX),
        ("fx_hit_pierce_v1", frames_pierce, 6, OUT_FX),
        ("fx_chain_link_v1", frames_chain, 4, OUT_FX),
    ]
    for name, fn, cols, outdir in jobs:
        fr = fn(_load_still(name))
        sh = make_sheet(fr, cols)
        sh.save(os.path.join(outdir, name + ".png"))
        print("[sheet] %s %d 帧 %dx%d" % (name, len(fr), sh.size[0], sh.size[1]))

    for name in ("anim_bf_ambient_ogn284_v1", "anim_bf_ambient_ogn275_v1",
                 "anim_bf_ambient_ogn276_v1"):
        fr = frames_ambient(_load_still(name), 24)
        sh = make_sheet(fr, 4)
        sh.save(os.path.join(OUT_ANIM, name + ".png"))
        print("[sheet] %s 24 帧 %dx%d" % (name, sh.size[0], sh.size[1]))

    for d in DOMAINS:
        fr = frames_rune_activate(d, 128)
        sh = make_sheet(fr, 4)
        sh.save(os.path.join(OUT_ANIM, "anim_rune_activate_%s_v1.png" % d))
        print("[sheet] anim_rune_activate_%s_v1 8 帧 %dx%d" % (d, sh.size[0], sh.size[1]))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "all"
    if cmd in ("all", "icons"):
        build_icons()
    if cmd in ("all", "stills"):
        build_stills()
    if cmd in ("all", "sheets"):
        build_sheets()


if __name__ == "__main__":
    main()
