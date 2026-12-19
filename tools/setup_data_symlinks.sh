#!/usr/bin/env bash
# 幂等重建 data/ 下指向训练数据盘的链接（Windows 用 junction，Git Bash 用 symlink）。
#
# 背景：训练产物体积大，统一放 ./work\，仓库里只在 data/ 下建链接。
#       data/policy_bc 等目录被脚本/代码当作真实目录读取，命令零改动。
#
# 用法：
#   bash tools/setup_data_symlinks.sh                     # 默认源 ./work
#   DATA_ROOT=/d/jimibound-data bash tools/setup_data_symlinks.sh
#   bash tools/setup_data_symlinks.sh policy_bc policy    # 只处理指定项
#   FORCE=1 bash tools/setup_data_symlinks.sh policy_bc   # 真实目录先移到 _trash_env_*
#   DRY_RUN=1 bash tools/setup_data_symlinks.sh           # 只打印将做什么
#
# 幂等：
#   - 链接已指向正确源 → 跳过；
#   - 链接指向别处 → 只删链接、重建；
#   - 目标是真实目录 → 默认拒绝（保护本地数据）；FORCE=1 时先移到 _trash_env_<ts>/。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_ROOT="${DATA_ROOT:-./work}"
DATA_ROOT="${DATA_ROOT%/}"
DRY_RUN="${DRY_RUN:-0}"
FORCE="${FORCE:-0}"

TARGETS=("$@")
if [ ${#TARGETS[@]} -eq 0 ]; then
  # 主区当前实际使用的链接；源不存在的项会自动跳过。
  TARGETS=(policy_bc policy ppo_std bc ppo)
fi

say() { printf '%s\n' "$*"; }
run() {
  if [ "$DRY_RUN" = "1" ]; then
    say "  [dry-run] $*"
  else
    "$@"
  fi
}

# 统一成 Git Bash 风格绝对路径，便于比较：F:\a\b -> /f/a/b。
normalize_path() {
  local p="$1"
  p="${p//\\//}"
  if [[ "$p" =~ ^([A-Za-z]):/ ]]; then
    local d="${BASH_REMATCH[1],,}"
    p="/${d}${p:2}"
  fi
  p="${p%/}"
  printf '%s' "$p"
}

is_link() {
  [ -L "$1" ] || [ -n "$(readlink "$1" 2>/dev/null || true)" ]
}

link_target() {
  local link="$1" t
  t="$(readlink "$link" 2>/dev/null || true)"
  if [ -z "$t" ]; then
    return 1
  fi
  if [[ "$t" != /* && ! "$t" =~ ^[A-Za-z]: ]]; then
    t="$(dirname "$link")/$t"
  fi
  normalize_path "$t"
}

# Windows 的 cmd.exe 可能不在 Git Bash 的 PATH 里，按常见位置兜底。
CMD_BIN=""
if command -v cmd.exe >/dev/null 2>&1; then
  CMD_BIN="$(command -v cmd.exe)"
elif [ -x /c/Windows/System32/cmd.exe ]; then
  CMD_BIN="/c/Windows/System32/cmd.exe"
elif [ -n "${SYSTEMROOT:-}" ] && [ -x "$SYSTEMROOT/System32/cmd.exe" ]; then
  CMD_BIN="$SYSTEMROOT/System32/cmd.exe"
fi

create_link() {
  local src="$1" dst="$2"
  run mkdir -p "$(dirname "$dst")"
  if [ -n "$CMD_BIN" ] && command -v cygpath >/dev/null 2>&1; then
    # mklink /J 是目录 junction，不需要管理员权限。
    local wsrc wdst
    wsrc="$(cygpath -w "$src")"
    wdst="$(cygpath -w "$dst")"
    run "$CMD_BIN" //c mklink /J "$wdst" "$wsrc"
  else
    run ln -s "$src" "$dst"
  fi
}

trash_real_dir() {
  local dst="$1" name="$2" stamp trash
  stamp="$(date +%Y%m%d_%H%M%S)"
  trash="$ROOT/_trash_env_${stamp}/data"
  run mkdir -p "$trash"
  say "  真实目录移到可恢复位置：$trash/$name"
  run mv "$dst" "$trash/$name"
}

say "仓库根目录 : $ROOT"
say "数据源     : $DATA_ROOT"
say "目标       : ${TARGETS[*]}"
say ""

for name in "${TARGETS[@]}"; do
  src="$DATA_ROOT/$name"
  dst="$ROOT/data/$name"
  say "== $name =="

  if [ ! -d "$src" ]; then
    say "  跳过：源目录不存在（$src）"
    continue
  fi

  if is_link "$dst"; then
    cur="$(link_target "$dst" || true)"
    want="$(normalize_path "$src")"
    if [ "$cur" = "$want" ]; then
      say "  已就绪：$dst -> $cur"
      continue
    fi
    say "  重建链接：$dst（旧指向 ${cur:-未知}）"
    run rm -f "$dst"
    create_link "$src" "$dst"
    continue
  fi

  if [ -e "$dst" ]; then
    if [ ! -d "$dst" ]; then
      say "  跳过：目标已存在且不是目录（$dst）" >&2
      continue
    fi
    if [ -z "$(ls -A "$dst" 2>/dev/null)" ]; then
      say "  空目录，删除后建链接：$dst"
      run rmdir "$dst"
      create_link "$src" "$dst"
      continue
    fi
    if [ "$FORCE" != "1" ]; then
      say "  拒绝：$dst 是非空真实目录。确认可迁移后加 FORCE=1（会移到 _trash_env_*）。" >&2
      continue
    fi
    trash_real_dir "$dst" "$name"
    create_link "$src" "$dst"
    continue
  fi

  say "  新建链接：$dst -> $src"
  create_link "$src" "$dst"
done

say ""
say "完成。校验：ls -ld data/policy_bc && readlink data/policy_bc"