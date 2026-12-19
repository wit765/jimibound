#!/usr/bin/env bash
# 分层测试入口：
#   tools/run_tests.sh            # 核心集（tests/core.txt，默认）
#   tools/run_tests.sh legacy     # 归档的历史回归（tests/legacy/）
#   tools/run_tests.sh all        # 核心 + 归档
#   tools/run_tests.sh verify_x   # 单个（核心/归档里按名字找）
#
# 环境变量：GODOT / TEST_TIMEOUT / TEST_LOG_DIR
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
TIMEOUT="${TEST_TIMEOUT:-180}"
LOG_DIR="${TEST_LOG_DIR:-/tmp/jimibound-tests}"
MODE="${1:-core}"
mkdir -p "$LOG_DIR"

core_list() {
  while IFS= read -r name; do
    [ -z "$name" ] && continue
    [ -f "$ROOT/tests/$name.gd" ] && echo "$ROOT/tests/$name.gd"
  done < "$ROOT/tests/core.txt"
}

legacy_list() {
  find "$ROOT/tests/legacy" -maxdepth 1 -name 'verify_*.gd' | sort
}

files=()
case "$MODE" in
  core)   mapfile -t files < <(core_list) ;;
  legacy) mapfile -t files < <(legacy_list) ;;
  all)    mapfile -t files < <( { core_list; legacy_list; } ) ;;
  *)
    name="${MODE%.gd}"
    if [ -f "$ROOT/tests/$name.gd" ]; then
      files=("$ROOT/tests/$name.gd")
    elif [ -f "$ROOT/tests/legacy/$name.gd" ]; then
      files=("$ROOT/tests/legacy/$name.gd")
    else
      echo "找不到测试：$name（核心 tests/core.txt / 归档 tests/legacy/）" >&2
      exit 2
    fi
    ;;
esac

if [ "${#files[@]}" -eq 0 ]; then
  echo "没有可运行的测试（mode=$MODE）" >&2
  exit 2
fi

echo "[tests] mode=$MODE count=${#files[@]} log=$LOG_DIR"
fails=()
pass_n=0
t0=$(date +%s)
for f in "${files[@]}"; do
  rel="${f#$ROOT/}"
  name="$(basename "$f" .gd)"
  log="$LOG_DIR/$name.log"
  timeout "$TIMEOUT" "$GODOT" --headless --path "$ROOT" --script "res://$rel" \
    > "$log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    pass_n=$((pass_n + 1))
    printf '  PASS %s\n' "$name"
  else
    fails+=("$name")
    printf '  FAIL %s (rc=%d)  %s\n' "$name" "$rc" "$log"
  fi
done

dt=$(( $(date +%s) - t0 ))
echo "[tests] 通过 $pass_n / ${#files[@]}，用时 ${dt}s"
if [ "${#fails[@]}" -ne 0 ]; then
  echo "[tests] 失败：${fails[*]}"
  exit 1
fi