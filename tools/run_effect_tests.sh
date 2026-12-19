#!/bin/bash
# 统一效果回归 runner（2026-12-09 修订：Windows 超时可杀进程树）。
#
# 用法：
#   bash tools/run_effect_tests.sh                 # 核心集（tests/core.txt）
#   bash tools/run_effect_tests.sh --effect        # 效果回归集（含 legacy 基础池 + sim_smoke）
#   bash tools/run_effect_tests.sh --root          # 根目录 tests/verify_*.gd 全量
#   bash tools/run_effect_tests.sh --legacy        # tests/legacy/verify_*.gd 全量
#   bash tools/run_effect_tests.sh --all           # 根目录 + legacy 全量
#   bash tools/run_effect_tests.sh --list          # 只列出本模式会跑哪些，不启动 Godot
#   bash tools/run_effect_tests.sh verify_xxx      # 单测（先找 tests/，再找 tests/legacy/）
#
# 环境变量：
#   GODOT=/path/to/godot_console.exe   覆盖 Godot 可执行文件
#   TIMEOUT=240                        单个测试超时（秒），超时用 taskkill /F /T 杀整棵进程树
#   OUT=reports/xxx.txt                结果文件
#   ALLOW_PARALLEL=1                   允许在已有 Godot 进程时继续（默认拒绝，保证同一时刻最多 1 个）
#
# Windows 说明：
#   Git Bash 自带的 GNU timeout 对 Godot 的 console 包装器只杀得到父进程，
#   真正的 Godot 子进程会残留并让顺序 runner 卡住。这里改用 PowerShell
#   Start-Process 拿 Windows PID，超时后 `taskkill /F /T /PID` 杀整棵树。
#   没有 PowerShell 时退回 `timeout --kill-after`（尽力而为）。
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
OUT="${OUT:-$ROOT/reports/effect_tests_latest.txt}"
TIMEOUT="${TIMEOUT:-240}"
MODE="core"
SELECTED=""

# 保护 peer 新增测试：只做存在性提醒，绝不删除/移动。
PEER_FILES=(
  "tests/verify_conquer_triggers_replaced.gd"
  "tests/verify_move_gating_pending.gd"
  "tests/legacy/verify_diana_duel_start.gd"
  "tests/legacy/verify_fizz_recycle.gd"
  "tests/_tmp_kaisa_conquer.gd"
)

case "${1:-}" in
  --all)      MODE="all" ;;
  --root)     MODE="root" ;;
  --legacy)   MODE="legacy" ;;
  --effect)   MODE="effect" ;;
  --core)     MODE="core" ;;
  --list)
    LIST_ONLY=1
    _lm="${2:-core}"; _lm="${_lm#--}"
    case "$_lm" in
      core|effect|root|legacy|all) MODE="$_lm" ;;
      *) MODE="single"; SELECTED="${_lm%.gd}" ;;
    esac
    ;;
  "")         MODE="core" ;;
  -h|--help)  sed -n '2,30p' "$0"; exit 0 ;;
  *)          MODE="single"; SELECTED="${1%.gd}" ;;
esac
LIST_ONLY="${LIST_ONLY:-0}"

resolve_one() {
  local name="$1"
  if [ -f "$ROOT/tests/$name.gd" ]; then
    echo "tests/$name.gd"
  elif [ -f "$ROOT/tests/legacy/$name.gd" ]; then
    echo "tests/legacy/$name.gd"
  else
    return 1
  fi
}

core_list() {
  while IFS= read -r name; do
    [ -z "$name" ] && continue
    resolve_one "$name" || echo "MISSING:$name"
  done < "$ROOT/tests/core.txt"
}

root_list() {
  ls "$ROOT"/tests/verify_*.gd 2>/dev/null | sed "s#^$ROOT/##"
}

legacy_list() {
  ls "$ROOT"/tests/legacy/verify_*.gd 2>/dev/null | sed "s#^$ROOT/##"
}

effect_list() {
  printf '%s\n' \
    tests/verify_effect_schema.gd \
    tests/verify_effect_ops.gd \
    tests/verify_card_fixes_20261202.gd \
    tests/verify_card_fixes_20261123.gd \
    tests/verify_combat_effects.gd \
    tests/verify_effects2.gd \
    tests/verify_legend_fixes.gd \
    tests/verify_anvil_20261207.gd \
    tests/verify_rad_fight_pick.gd \
    tests/verify_rad_damage_spell_shield.gd \
    tests/sim_smoke.gd \
    tests/legacy/verify_rad_all.gd \
    tests/legacy/verify_ven.gd \
    tests/legacy/verify_sfd.gd \
    tests/legacy/verify_unl.gd \
    tests/legacy/verify_card_templates.gd
}

TESTS=""
case "$MODE" in
  core)   TESTS="$(core_list)" ;;
  effect) TESTS="$(effect_list)" ;;
  root)   TESTS="$(root_list)" ;;
  legacy) TESTS="$(legacy_list)" ;;
  all)    TESTS="$({ root_list; legacy_list; } | awk 'NF && !seen[$0]++')" ;;
  single) TESTS="$(resolve_one "$SELECTED")" || { echo "找不到测试：$SELECTED" >&2; exit 2; } ;;
  *)      echo "未知模式：$MODE" >&2; exit 2 ;;
esac

# 去重 + 去掉空行。
TESTS="$(printf '%s\n' "$TESTS" | awk 'NF && !seen[$0]++')"
COUNT=$(printf '%s\n' "$TESTS" | grep -c . || true)

if [ "$COUNT" -eq 0 ]; then
  echo "没有可运行的测试（mode=$MODE）" >&2
  exit 2
fi

if [ "$LIST_ONLY" = "1" ]; then
  printf '%s\n' "$TESTS"
  echo "# mode=$MODE count=$COUNT"
  exit 0
fi

mkdir -p "$(dirname "$OUT")"
: > "$OUT"

# peer 文件只提醒，不阻断（并行会话可能还在写）。
for p in "${PEER_FILES[@]}"; do
  [ -f "$ROOT/$p" ] || echo "WARN peer test missing: $p" | tee -a "$OUT"
done

# 训练窗口保护：默认拒绝在已有 Godot 时再起一个，确保同一时刻最多 1 个。
if [ "${ALLOW_PARALLEL:-0}" != "1" ] && command -v tasklist >/dev/null 2>&1; then
  running=$(tasklist //NH 2>/dev/null | grep -ci 'Godot_v4\.7\.2-stable_win64' || true)
  if [ "${running:-0}" -gt 0 ]; then
    echo "已有 $running 个 Godot 进程在跑；为避免抢 CPU/训练窗口冲突，本次退出。" >&2
    echo "确认可并行时用 ALLOW_PARALLEL=1 重跑。" >&2
    exit 3
  fi
fi

[ -x "$GODOT" ] || [ -f "$GODOT" ] || command -v "$GODOT" >/dev/null 2>&1 \
  || { echo "找不到 Godot：$GODOT（用 GODOT=... 覆盖）" >&2; exit 2; }

# ---- Windows 可靠超时封装 -------------------------------------------------
GODOT_WIN="$(cygpath -w "$GODOT" 2>/dev/null || echo "$GODOT")"
ROOT_WIN="$(cygpath -w "$ROOT" 2>/dev/null || echo "$ROOT")"
PS_EXE=""
if [ -x /c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe ]; then
  PS_EXE="/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
elif command -v pwsh.exe >/dev/null 2>&1; then
  PS_EXE="pwsh.exe"
fi

PS_HELPER=""
if [ -n "$PS_EXE" ]; then
  PS_HELPER="$(mktemp "${TMPDIR:-/tmp}/run_godot_timeout.XXXXXX.ps1")"
  cat > "$PS_HELPER" <<'PS'
param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$Project,
  [Parameter(Mandatory=$true)][string]$Script,
  [Parameter(Mandatory=$true)][string]$OutFile,
  [Parameter(Mandatory=$true)][string]$ErrFile,
  [int]$TimeoutSec = 240
)
$ErrorActionPreference = 'Stop'
try {
  $p = Start-Process -FilePath $Exe `
    -ArgumentList @('--headless', '--path', $Project, '--script', ('res://' + $Script)) `
    -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput $OutFile -RedirectStandardError $ErrFile
} catch {
  [Console]::Error.WriteLine('START_FAILED: ' + $_.Exception.Message)
  exit 127
}
$ms = [Math]::Max(1, $TimeoutSec) * 1000
if (-not $p.WaitForExit($ms)) {
  $tk = Join-Path $env:SystemRoot 'System32\taskkill.exe'
  & $tk /F /T /PID $p.Id 2>&1 | Out-Null
  if (-not $p.WaitForExit(10000)) { try { $p.Kill() } catch {} }
  exit 124
}
exit $p.ExitCode
PS
  trap 'rm -f "$PS_HELPER" "${TMPDIR:-/tmp}"/effect_test_*.log "${TMPDIR:-/tmp}"/effect_test_*.err 2>/dev/null' EXIT
fi

run_one() { # $1=rel script, $2=log file -> prints exit code
  local rel="$1" log="$2" rc
  local err="${log%.log}.err"
  if [ -n "$PS_HELPER" ]; then
    local ps_win out_win err_win
    ps_win="$(cygpath -w "$PS_HELPER" 2>/dev/null || echo "$PS_HELPER")"
    out_win="$(cygpath -w "$log" 2>/dev/null || echo "$log")"
    err_win="$(cygpath -w "$err" 2>/dev/null || echo "$err")"
    "$PS_EXE" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
      -File "$ps_win" -Exe "$GODOT_WIN" -Project "$ROOT_WIN" \
      -Script "$rel" -OutFile "$out_win" -ErrFile "$err_win" \
      -TimeoutSec "$TIMEOUT" >/dev/null 2>&1
    rc=$?
    [ -f "$err" ] && cat "$err" >> "$log"
  else
    timeout --kill-after=10 "$TIMEOUT" "$GODOT" --headless --path "$ROOT" \
      --script "res://$rel" > "$log" 2>&1
    rc=$?
  fi
  rm -f "$err"
  return "$rc"
}

# ---- 主循环 ---------------------------------------------------------------
fails=0
pass=0
count=0
missing=0
t0=$(date +%s)
echo "[effect-tests] mode=$MODE count=$COUNT timeout=${TIMEOUT}s" | tee -a "$OUT"

for t in $TESTS; do
  case "$t" in
    MISSING:*) echo "SKIP ${t#MISSING:} (missing)" | tee -a "$OUT"; missing=$((missing+1)); continue ;;
  esac
  [ -f "$ROOT/$t" ] || { echo "SKIP $t (missing)" | tee -a "$OUT"; missing=$((missing+1)); continue; }
  count=$((count + 1))
  safe="$(echo "$t" | tr '/.' '__')"
  log="${TMPDIR:-/tmp}/effect_test_${safe}.log"
  t1=$(date +%s)
  run_one "$t" "$log"
  rc=$?
  dt=$(( $(date +%s) - t1 ))
  status=PASS
  if [ "$rc" -ne 0 ] \
    || grep -qE "SCRIPT ERROR|Parse Error|fails=[1-9]|FAILS=[1-9]|fail[:=][[:space:]]*[1-9]|FAIL[[:space:]]+([A-Za-z]|[1-9])|FAIL[:=][[:space:]]*[1-9]|RESULT[^\n]*:[[:space:]]*FAIL|失败[[:space:]]*[1-9]" "$log" 2>/dev/null; then
    status=FAIL
    fails=$((fails + 1))
  else
    pass=$((pass + 1))
  fi
  if [ "$rc" -eq 124 ]; then summary="TIMEOUT(${TIMEOUT}s)"; else
    summary=$(grep -E "pass=|fails=|PASS|FAIL|RESULT|EFFECT_SCHEMA|SUMMARY|通过" "$log" 2>/dev/null | tail -2 | tr '\n' ' | ')
  fi
  printf '%s %s rc=%s %ss %s\n' "$status" "$t" "$rc" "$dt" "$summary" | tee -a "$OUT"
  rm -f "$log"
done

dt=$(( $(date +%s) - t0 ))
echo "DONE mode=$MODE tests=$count pass=$pass fails=$fails missing=$missing time=${dt}s" | tee -a "$OUT"
[ "$fails" -eq 0 ] && [ "$missing" -eq 0 ]