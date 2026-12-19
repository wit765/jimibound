#!/usr/bin/env bash
# 生成远程更新清单 build/update.json。
#
# 用法：
#   APK_URL="https://你的域名/jimi-battlefield.apk" tools/make_update_manifest.sh
#   APK_URL="https://.../jimi-battlefield.apk" UPDATE_NOTES="修复..." \
#     MIN_VERSION_CODE=8 FORCE=false tools/make_update_manifest.sh build/jimi-battlefield.apk
#
# 版本号取自 export_presets.cfg（version/code、version/name）。
# 上传：把 APK 和 build/update.json 放到同一个 HTTPS 静态地址；
# 游戏里 project.godot 的 application/config/update_manifest_url 指向 update.json。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APK="${1:-$ROOT/build/jimi-battlefield.apk}"
APK_URL="${APK_URL:-}"
UPDATE_NOTES="${UPDATE_NOTES:-常规更新。}"
MIN_VERSION_CODE="${MIN_VERSION_CODE:-0}"
FORCE="${FORCE:-false}"
OUT="${OUT:-$ROOT/build/update.json}"
PRESET="$ROOT/export_presets.cfg"

if [ -z "$APK_URL" ]; then
  echo "[错误] 请设置 APK_URL，例如："
  echo "  APK_URL=\"https://你的域名/jimi-battlefield.apk\" tools/make_update_manifest.sh"
  exit 1
fi
if [ ! -f "$APK" ]; then
  echo "[错误] 找不到 APK：$APK"
  exit 1
fi

VERSION_CODE="$(grep -m1 '^version/code=' "$PRESET" | cut -d= -f2 | tr -d '\r' || true)"
VERSION_NAME="$(grep -m1 '^version/name=' "$PRESET" | cut -d= -f2- | tr -d '"\r' || true)"
if [ -z "$VERSION_CODE" ] || [ -z "$VERSION_NAME" ]; then
  echo "[错误] export_presets.cfg 里没有 version/code 或 version/name"
  exit 1
fi

SHA="$(sha256sum "$APK" | cut -d' ' -f1)"
SIZE="$(wc -c < "$APK" | tr -d ' \r\n')"

node - "$OUT" "$APK_URL" "$VERSION_CODE" "$VERSION_NAME" "$MIN_VERSION_CODE" \
  "$FORCE" "$SHA" "$SIZE" "$UPDATE_NOTES" <<'JS'
const fs = require("fs");
const [out, url, code, name, minCode, force, sha, size, notes] = process.argv.slice(2);
const data = {
  version_code: Number(code),
  version_name: String(name),
  min_version_code: Number(minCode || 0),
  apk_url: String(url),
  sha256: String(sha),
  size: Number(size || 0),
  notes: String(notes || ""),
  force: String(force).toLowerCase() === "true",
};
fs.writeFileSync(out, JSON.stringify(data, null, 2) + "\n");
console.log(`manifest: ${out}`);
console.log(`version: ${data.version_name} (${data.version_code})`);
console.log(`apk: ${url}`);
console.log(`sha256: ${data.sha256}`);
JS

echo ""
echo "下一步：把 APK 与 $OUT 上传到 HTTPS 静态地址；"
echo "游戏内 project.godot → application/config/update_manifest_url 指向 update.json。"
echo "注意：新 APK 必须用同一把 release keystore 签名，且 version/code 大于旧版。"