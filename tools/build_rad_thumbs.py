#!/usr/bin/env python3
"""为 RAD（辉耀群星 / Set 5）卡池生成卡面缩略图。

与 OGN / VEN 的缩略图同规格（150x210 普通卡 / 战场卡保留完整卡面），
但只处理 RAD 卡，不动其它卡池已有文件。

用法：python tools/build_rad_thumbs.py
产物：proto/thumbs/rad-*.jpg
"""
from __future__ import annotations

import io
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
THUMB_DIR = ROOT / "proto" / "thumbs"
SET_ID = "RAD"


def make_thumb(src: Path, size=(150, 210), keep_full: bool = False) -> bytes:
    """缩略图：普通卡居中裁成 5:7；战场卡是横版，保留完整卡面不裁切。"""
    with Image.open(src) as im:
        im = im.convert("RGB")
        if keep_full:
            im.thumbnail((320, 320), Image.LANCZOS)
        else:
            tw, th = size
            ratio = tw / th
            w, h = im.size
            if w / h > ratio:            # 太宽 → 裁左右
                nw = int(h * ratio)
                left = (w - nw) // 2
                im = im.crop((left, 0, left + nw, h))
            else:                        # 太高 → 裁上下（保留卡名区）
                nh = int(w / ratio)
                top = int((h - nh) * 0.28)
                im = im.crop((0, top, w, top + nh))
            im = im.resize(size, Image.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, "JPEG", quality=80 if not keep_full else 85, optimize=True)
        return buf.getvalue()


def main() -> None:
    db = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    rad = [c for c in db["cards"] if c["set_id"].upper() == SET_ID]
    # 不按名称去重：同名异画（showcase / 普通版）是不同 id，
    # UI 会用任一 id 查缩略图，去重会让其中一张永久空白（rad-141 / OGS 曾因此缺图）。
    cards = rad

    THUMB_DIR.mkdir(parents=True, exist_ok=True)
    ok = 0
    miss: list[str] = []
    for i, c in enumerate(cards):
        src = ROOT / c["image_file"]
        if not src.exists():
            miss.append(c["id"])
            continue
        keep_full = "Battlefield" in (c.get("types") or [])
        jpg = make_thumb(src, keep_full=keep_full)
        (THUMB_DIR / (c["id"] + ".jpg")).write_bytes(jpg)
        ok += 1
        if (i + 1) % 50 == 0:
            print("  ... %d/%d" % (i + 1, len(cards)))
    print("RAD 缩略图 %d/%d 张 → proto/thumbs/" % (ok, len(cards)))
    if miss:
        print("缺图 %d 张: %s" % (len(miss), ", ".join(miss[:10])))


if __name__ == "__main__":
    main()
