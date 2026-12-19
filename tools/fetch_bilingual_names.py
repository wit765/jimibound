#!/usr/bin/env python3
"""
补齐卡表缺失的中/英卡名，产出 data/card_name_overrides.json。

来源：
  中文名  https://riftatlas.com/zh-CN/card/<CODE> 的 <title>（官方简中卡名）
          —— 该站所有 locale 都重定向到 zh-CN，只能取中文名。
  英文名  data/_raw_cards_live.json 的 name（官方英文原名，覆盖 1406/1408）；
          剩下 2 张从 data/card_names.json 的 en 别名表反查。

只针对「缺少中文名」或「缺少英文名」的卡抓取，避免 1408 次请求。
用法：python tools/fetch_bilingual_names.py
"""
from __future__ import annotations

import csv
import html
import json
import re
import ssl
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "card_name_overrides.json"
CTX = ssl.create_default_context()
CTX.check_hostname = False
CTX.verify_mode = ssl.CERT_NONE
UA = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131 Safari/537.36",
      "Accept-Language": "zh-CN,zh;q=0.9"}


def cdn_code(cid: str) -> str:
    p = cid.split("-")
    return f"{p[0].upper()}-{p[1].upper()}" if len(p) >= 2 else ""


def zh_title(code: str) -> str:
    url = f"https://riftatlas.com/zh-CN/card/{code}"
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=25, context=CTX) as r:
                d = r.read().decode("utf-8", "replace")
            m = re.search(r"<title>([^<]+)</title>", d)
            if not m:
                return ""
            t = html.unescape(m.group(1)).strip()
            # "小菊！ - UNL-196 | RiftAtlas" -> "小菊！"
            return re.sub(r"\s*-\s*[A-Za-z0-9-]+\s*\|\s*RiftAtlas\s*$", "", t).strip()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return ""
        except Exception:  # noqa: BLE001
            time.sleep(0.4 + attempt * 0.3)
    return ""


def main() -> None:
    rows = list(csv.DictReader((ROOT / "data" / "cards.csv").open(encoding="utf-8-sig")))
    raw = {c["id"]: c.get("name", "") for c in json.load(
        (ROOT / "data" / "_raw_cards_live.json").open(encoding="utf-8"))}
    aliases = json.load((ROOT / "data" / "card_names.json").open(encoding="utf-8"))
    en_by_id: dict[str, list[str]] = {}
    for k, v in aliases.get("en", {}).items():
        for i in v:
            en_by_id.setdefault(i, []).append(k)

    def has_zh(s: str) -> bool:
        return any("\u4e00" <= ch <= "\u9fff" for ch in s)

    need_zh = [r["id"] for r in rows if not has_zh(r["name"] or "")]
    need_en = [r["id"] for r in rows if not (raw.get(r["id"]) or "").strip()]
    print(f"缺中文名 {len(need_zh)} 张 / 缺英文名 {len(need_en)} 张")

    out: dict[str, dict[str, str]] = {}
    with ThreadPoolExecutor(max_workers=5) as ex:
        futs = {ex.submit(zh_title, cdn_code(cid)): cid for cid in need_zh}
        for fu in as_completed(futs):
            cid = futs[fu]
            v = fu.result()
            if v:
                out.setdefault(cid, {})["name_zh"] = v

    # 异画 / token 可能没有独立页 → 回退基础编号
    fallback = {"ogn-066a-298": "OGN-066", "ven-t04": "OGN-272"}
    for cid, code in fallback.items():
        rec = out.setdefault(cid, {})
        if not rec.get("name_zh"):
            v = zh_title(code)
            if v:
                rec["name_zh"] = v

    for cid in need_en:
        cands = en_by_id.get(cid, [])
        # 别名表是规范化小写，取第一个非纯数字项即可
        if cands:
            out.setdefault(cid, {})["name_en"] = cands[0]

    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"写入 {OUT}：{len(out)} 张")
    for cid in dict.fromkeys(need_zh + need_en):
        print(" ", cid, out.get(cid, {}))


if __name__ == "__main__":
    main()
