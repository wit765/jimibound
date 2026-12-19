"""生成胜利奥义演出的底部字幕黑垫贴图（羽化边缘，非生硬矩形）。

输出： assets/ui/fx/cine_band.png（1024x180，中心 alpha≈0.62，边缘羽化到 0）
参数与 海报生成脚本 的黑垫口径一致（膨胀后高斯羽化）。

用法： python tools/gen_cine_band.py
"""
from PIL import Image, ImageDraw, ImageFilter

OUT = r".\assets\ui\fx\cine_band.png"
W, H = 1024, 180
FEATHER = 26          # 羽化半径
INSET = 44            # 实心区距边（越大边缘渐隐越宽）
ALPHA = 158           # 中心最高不透明度（≈0.62）


def main() -> None:
    pad = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(pad)
    d.rounded_rectangle([INSET, INSET, W - INSET, H - INSET], radius=36, fill=255)
    pad = pad.filter(ImageFilter.GaussianBlur(FEATHER))
    band = Image.new("RGBA", (W, H), (8, 8, 10, 0))
    band.putalpha(pad.point(lambda v: int(v * ALPHA / 255)))
    band.save(OUT)
    a = band.getchannel("A")
    print("saved", OUT, "alpha center", a.getpixel((W // 2, H // 2)), "edge", a.getpixel((2, 2)))


if __name__ == "__main__":
    main()
