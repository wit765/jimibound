#!/usr/bin/env python3
"""补齐 proto/thumbs/ 里缺失的卡面缩略图（按 id 逐一核对）。

为什么需要它
------------
build_{rad,ven,unl}_thumbs.py 都按「卡名去重」只给收藏号最大的异画 id 生成缩略图，
于是同名异画的**另一个 id** 永远没有 jpg：

    rad-169-167（爆破鬼才 异画）有图 → rad-141-167（普通版，默认 RAD 池传奇）没图
    ogs-021-024 ...          OGS 试炼之地整个系列此前一张缩略图都没生成

而 UI 的传奇选择列表与战斗界面传奇区都只查 proto/thumbs/<id>.jpg，
取不到就把 TextureRect 留空 —— 玩家看到的就是「传奇卡图不见了」。

本脚本做两件事：
  1. 全局扫描 data/cards.json，凡有 image_file 但缺 .jpg 的卡一律补图；
  2. 不改动已存在的缩略图，可安全重复执行（幂等）。

与 build_rad_thumbs.py 同规格：150x210 普通卡 / 非 5:7 横版卡（战场）保留完整卡面。

用法：
    python tools/build_missing_thumbs.py          # 全局补缺（默认）
    python tools/build_missing_thumbs.py --set OGS  # 只补某个系列
    python tools/build_missing_thumbs.py --force    # 无视已有，强制重建指定系列
产物：proto/thumbs/<id>.jpg
注意：新生成的 jpg 需要 Godot 导入一次才会被 ResourceLoader 看到：
    godot --headless --path . --import
"""
from __future__ import annotations

import argparse
import io
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
THUMB_DIR = ROOT / "proto" / "thumbs"


def make_thumb(src: Path, size=(150, 210), keep_full: bool = False) -> bytes:
    """缩略图：普通卡居中裁成 5:7；非 5:7 的横版卡（战场）保留完整卡面。"""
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
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="", help="只处理该系列（默认全局扫描）")
    ap.add_argument("--force", action="store_true", help="无视已有缩略图，强制重建")
    args = ap.parse_args()

    THUMB_DIR.mkdir(parents=True, exist_ok=True)
    db = json.loads((DATA / "cards.json").read_text(encoding="utf-8"))
    want_set = args.set.upper()

    built = skipped = no_src = 0
    missed: list[str] = []
    by_set: dict[str, int] = {}

    for c in db["cards"]:
        sid = str(c.get("set_id", "")).upper()
        if want_set and sid != want_set:
            continue
        cid = str(c.get("id", ""))
        if not cid:
            continue
        dst = THUMB_DIR / (cid + ".jpg")
        if dst.exists() and not args.force:
            skipped += 1
            continue
        rel = c.get("image_file") or ""
        src = ROOT / rel if rel else None
        if src is None or not src.exists():
            no_src += 1
            missed.append(cid)
            continue
        keep_full = "Battlefield" in (c.get("types") or [])
        dst.write_bytes(make_thumb(src, keep_full=keep_full))
        built += 1
        by_set[sid] = by_set.get(sid, 0) + 1

    print("补齐缩略图 %d 张 · 已存在跳过 %d 张 · 无大图 %d 张" % (built, skipped, no_src))
    if by_set:
        print("  按系列: " + " ".join("%s=%d" % (k, v) for k, v in sorted(by_set.items())))
    if missed:
        print("  缺大图: %s" % ", ".join(missed[:12]))
    if built:
        print("\n下一步让 Godot 导入：")
        print("  godot --headless --path . --import")


if __name__ == "__main__":
    main()
