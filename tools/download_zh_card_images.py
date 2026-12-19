#!/usr/bin/env python3
"""
把本地英文卡图替换为 RiftAtlas 的简体中文卡图。

数据源（实测）：
    https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/original/<SET>-<NUM>.webp
注意必须走**源图路径**；cdn-cgi/image/... 变换端点会被 TLS 指纹拦截（http 403 / ssl reset）。

本地 ID → CDN 编号：
    ogn-066-298       -> OGN-066
    ogn-007a-298      -> OGN-007A      (异画 a 大写)
    ogn-299-star-298  -> OGN-299       (star 超编与发行号都去掉)
    rad-sp1-005       -> RAD-SP1
    rad-r01a          -> RAD-R01A

两套文件都会换，否则 UI 仍显示英文：
    assets/cards/images/<id>.png   大图（战场卡 / 兜底，运行时 Image.load_from_file）
    proto/thumbs/<id>.jpg          150x210 缩略图（手牌、单位卡面实际使用）

用法：
    python tools/download_zh_card_images.py --dry-run
    python tools/download_zh_card_images.py --limit 20
    python tools/download_zh_card_images.py            # 全量
    python tools/download_zh_card_images.py --restore  # 从 backup_en 还原英文原图
"""
from __future__ import annotations

import argparse
import io
import json
import os
import random
import shutil
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import requests
import urllib3
from PIL import Image

urllib3.disable_warnings()

ROOT = Path(__file__).resolve().parents[1]
IMG_DIR = ROOT / "assets" / "cards" / "images"
THUMB_DIR = ROOT / "proto" / "thumbs"
BACKUP = ROOT / "backup_en"
CACHE = ROOT / "reports" / "_zh_webp"
REPORT = ROOT / "reports" / "zh_card_images_result.json"

CDN = "https://assets.riftatlas-workers.com/riftbound/cards/zh-CN/original/"
HEADERS = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                  "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
    "Accept-Language": "zh-CN,zh;q=0.9",
    "Referer": "https://riftatlas.com/",
}
THUMB_SIZE = (150, 210)


def cdn_code(cid: str) -> str:
    """本地卡 id -> RiftAtlas 中文卡图编号。"""
    p = cid.split("-")
    if len(p) < 2:
        return ""
    return f"{p[0].upper()}-{p[1].upper()}"


def local_ids() -> list[str]:
    return sorted(f.stem for f in IMG_DIR.glob("*.png"))


def fetch(code: str) -> tuple[str, str]:
    """下载单个编号的 webp 到缓存目录；返回 (code, 错误串)。空串 = 成功。"""
    dst = CACHE / f"{code}.webp"
    if dst.exists() and dst.stat().st_size > 10000:
        return code, ""
    url = CDN + code + ".webp"
    last = "unknown"
    for attempt in range(6):
        try:
            # 每次新建连接：该 CDN 对长连接的 TLS 复用会随机 reset
            r = requests.get(url, headers=HEADERS, timeout=25, verify=False)
            if r.status_code == 200 and len(r.content) > 10000 \
                    and "image" in r.headers.get("Content-Type", ""):
                tmp = dst.with_suffix(".part")
                tmp.write_bytes(r.content)
                os.replace(tmp, dst)
                return code, ""
            if r.status_code == 404:
                return code, "404"
            last = f"HTTP {r.status_code} / {len(r.content)}B"
        except Exception as e:  # noqa: BLE001
            last = type(e).__name__
        time.sleep(0.25 + random.random() * 0.5)
    return code, last


def ensure_gdignore(d: Path) -> None:
    """备份目录/缓存目录不能被 Godot 扫描导入（1GB+ 图片会炸导入缓存）。"""
    d.mkdir(parents=True, exist_ok=True)
    f = d / ".gdignore"
    if not f.exists():
        f.write_text("", encoding="utf-8")


def backup_once(src: Path, dst: Path) -> None:
    if dst.exists():
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def convert_one(cid: str, code: str, do_backup: bool) -> tuple[str, str]:
    """把缓存的 webp 转成 <id>.png 大图 + <id>.jpg 缩略图。"""
    src = CACHE / f"{code}.webp"
    if not src.exists():
        return cid, "no source"
    try:
        im = Image.open(src).convert("RGBA")
        # 大图：保持 744x1040 原分辨率，PNG 无损；本地英文图为 744x1039，UI 自适应缩放
        big_tmp = IMG_DIR / f".{cid}.tmp.png"
        im.save(big_tmp, "PNG", compress_level=3)
        if do_backup:
            backup_once(IMG_DIR / f"{cid}.png", BACKUP / "images" / f"{cid}.png")
        os.replace(big_tmp, IMG_DIR / f"{cid}.png")

        thumb_src = THUMB_DIR / f"{cid}.jpg"
        if thumb_src.exists():
            small = im.convert("RGB").resize(THUMB_SIZE, Image.LANCZOS)
            th_tmp = THUMB_DIR / f".{cid}.tmp.jpg"
            small.save(th_tmp, "JPEG", quality=88, optimize=True)
            if do_backup:
                backup_once(thumb_src, BACKUP / "thumbs" / f"{cid}.jpg")
            os.replace(th_tmp, thumb_src)
        return cid, ""
    except Exception as e:  # noqa: BLE001
        return cid, f"{type(e).__name__}: {e}"


def restore() -> None:
    n = 0
    for sub, target in (("images", IMG_DIR), ("thumbs", THUMB_DIR)):
        d = BACKUP / sub
        if not d.exists():
            continue
        for f in d.iterdir():
            if f.is_file():
                shutil.copy2(f, target / f.name)
                n += 1
    print(f"已从 backup_en 还原 {n} 个文件")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true", help="只打印映射，不联网不写文件")
    ap.add_argument("--limit", type=int, default=0, help="只处理前 N 张（试跑）")
    ap.add_argument("--force", action="store_true", help="忽略缓存重新下载")
    ap.add_argument("--no-backup", action="store_true", help="不备份英文原图")
    ap.add_argument("--restore", action="store_true", help="从 backup_en 还原英文原图")
    ap.add_argument("--workers", type=int, default=6)
    args = ap.parse_args()

    if args.restore:
        restore()
        return 0

    ids = local_ids()
    if args.limit:
        ids = ids[: args.limit]
    mapping = {cid: cdn_code(cid) for cid in ids}
    codes = sorted(set(v for v in mapping.values() if v))
    print(f"本地卡图 {len(ids)} 张 → 中文编号 {len(codes)} 个")
    print("映射样本:", ", ".join(f"{a}→{b}" for a, b in list(mapping.items())[:5]))
    if args.dry_run:
        for cid in ids[:12]:
            print(f"  {cid:<26} {mapping[cid]}")
        return 0

    ensure_gdignore(CACHE.parent)
    ensure_gdignore(BACKUP)
    if args.force:
        for f in CACHE.glob("*.webp"):
            f.unlink()

    # 阶段 1：并发下载（可重入，已缓存跳过）
    failures: dict[str, str] = {}
    t0 = time.time()
    for round_no, (todo, workers) in enumerate(
            ((codes, args.workers), ([], 3)), start=1):
        if round_no == 2:
            # 补漏轮：该 CDN 有间歇性 TLS reset，降并发再试一轮
            todo = sorted(failures)
            failures = {}
            if not todo:
                break
            print(f"  补漏轮：{len(todo)} 个编号，并发 {workers}", flush=True)
            time.sleep(2)
        done = 0
        with ThreadPoolExecutor(max_workers=workers) as ex:
            futs = {ex.submit(fetch, c): c for c in todo}
            for fu in as_completed(futs):
                code, err = fu.result()
                done += 1
                if err:
                    failures[code] = err
                if done % 100 == 0 or done == len(todo):
                    print(f"  [轮{round_no}] 下载 {done}/{len(todo)}  "
                          f"失败 {len(failures)}  {int(time.time()-t0)}s", flush=True)

    # 阶段 2：转码 + 替换
    conv_fail: dict[str, str] = {}
    ok = 0
    for cid in ids:
        code = mapping[cid]
        if code in failures:
            conv_fail[cid] = f"download: {failures[code]}"
            continue
        _, err = convert_one(cid, code, not args.no_backup)
        if err:
            conv_fail[cid] = err
        else:
            ok += 1

    result = {
        "source": CDN,
        "total_ids": len(ids),
        "unique_codes": len(codes),
        "download_failures": failures,
        "converted": ok,
        "convert_failures": conv_fail,
        "backup": None if args.no_backup else str(BACKUP),
        "elapsed_sec": round(time.time() - t0, 1),
    }
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"完成：{ok}/{len(ids)} 替换成功，下载失败 {len(failures)}，转换失败 {len(conv_fail)}")
    print(f"报告：{REPORT}")
    if failures:
        print("下载失败编号样本:", list(failures.items())[:10])
    return 0


if __name__ == "__main__":
    sys.exit(main())
