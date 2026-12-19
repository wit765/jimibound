#!/usr/bin/env bash
# 后手长训收尾（v12/v13 共用）：
#   候选 = 周期座位锚点 best 与末轮 final 中，80 局镜像座位分更高的那个；
#   → 导出 JSON → 冻结树 + live 双 parity → 候选 vs v10 镜像座位 →
#   镜像达标再跑全矩阵座位 → 双护栏都过才替换 model_ppo_std.json。
#
# 判据（后手为主）：
#   mirror.second  >= base.second + 1.5pt 且 mirror.overall >= base.overall - 1.0pt
#   full.second    >= base.second - 0.5pt 且 full.overall  >= base.overall - 0.5pt
#   不达标保留 v10。
set -u
export PROJ_ROOT="${PROJ_ROOT:-.}"
cd "$PROJ_ROOT"

RUN="${RUN:-data/ppo_std/v12_seat_20261204/long}"
BASE="${BASE:-data/ppo_std/v10_20261130/long/ppo_std_best.pt}"
LOG="$RUN/finish.log"
MIRROR_GAMES="${MIRROR_GAMES:-80}"
FULL_GAMES="${FULL_GAMES:-20}"
DRY="${DRY:-0}"
REPORT="${REPORT:-reports/ppo_v12_seat_20261207.md}"
BKDATE="$(date '+%Y%m%d')"
PY=.venv/Scripts/python.exe
: > "$LOG"
say() { echo "$@" | tee -a "$LOG"; }

for _i in $(seq 1 20); do
  [ -f "$RUN/ppo_std_best.pt" ] && break
  sleep 30
done
BEST="$RUN/ppo_std_best.pt"
FINAL="$RUN/ppo_std.pt"
[ -f "$BEST" ] || BEST="$FINAL"
say "=== finish start $(date '+%F %T') best=$BEST final=$FINAL base=$BASE"
[ -f "$BEST" ] || { say "FINISH_FAILED: no checkpoint"; exit 3; }

seat_eval() { # $1=ckpt $2=tag $3=mirror $4=games $5=pairs $6=port
  MIRROR="$3" FORMAT=normal OPP=easy ANCHOR_WORKERS=6 \
    bash tools/seat_anchor_eval.sh "$1" "$4" 995500 "$6" "$2" "$5" 2>&1
}
pick() { # $1=out $2=key
  printf '%s\n' "$1" | grep -o "$2=[0-9.]*" | head -1 | cut -d= -f2
}
better() { # $1 > $2 ? (0.005 容差)
  awk -v a="${1:-0}" -v b="${2:-0}" 'BEGIN{exit !(a > b + 0.005)}'
}

MIRROR_PAIRS="$(seq -s, 0 16)"
say "--- mirror baseline eval"
OUT_BM="$(seat_eval "$BASE" "${RUN##*/}_base_mirror" 1 "$MIRROR_GAMES" "$MIRROR_PAIRS" 8841)"
say "BASE_MIRROR $(printf '%s\n' "$OUT_BM" | grep -m1 '^EVAL_SEAT')"
b_m_first="$(pick "$OUT_BM" first_wr)"; b_m_second="$(pick "$OUT_BM" second_wr)"
b_m_overall="$(pick "$OUT_BM" overall)"
b_m_first="${b_m_first:-0}"; b_m_second="${b_m_second:-0}"; b_m_overall="${b_m_overall:-0}"

say "--- mirror anchor-best eval"
OUT_CM="$(seat_eval "$BEST" "${RUN##*/}_best_mirror" 1 "$MIRROR_GAMES" "$MIRROR_PAIRS" 8842)"
say "BEST_MIRROR $(printf '%s\n' "$OUT_CM" | grep -m1 '^EVAL_SEAT')"
c_m_first="$(pick "$OUT_CM" first_wr)"; c_m_second="$(pick "$OUT_CM" second_wr)"
c_m_overall="$(pick "$OUT_CM" overall)"; c_m_score="$(pick "$OUT_CM" score)"
CAND="$BEST"; CAND_TAG=best
c_m_first="${c_m_first:-0}"; c_m_second="${c_m_second:-0}"
c_m_overall="${c_m_overall:-0}"; c_m_score="${c_m_score:-0}"

if [ -f "$FINAL" ] && [ "$FINAL" != "$BEST" ]; then
  say "--- mirror final eval"
  OUT_FM="$(seat_eval "$FINAL" "${RUN##*/}_final_mirror" 1 "$MIRROR_GAMES" "$MIRROR_PAIRS" 8845)"
  say "FINAL_MIRROR $(printf '%s\n' "$OUT_FM" | grep -m1 '^EVAL_SEAT')"
  f_m_first="$(pick "$OUT_FM" first_wr)"; f_m_second="$(pick "$OUT_FM" second_wr)"
  f_m_overall="$(pick "$OUT_FM" overall)"; f_m_score="$(pick "$OUT_FM" score)"
  f_m_score="${f_m_score:-0}"
  if better "$f_m_score" "$c_m_score"; then
    CAND="$FINAL"; CAND_TAG=final
    c_m_first="${f_m_first:-0}"; c_m_second="${f_m_second:-0}"
    c_m_overall="${f_m_overall:-0}"; c_m_score="$f_m_score"
    say "=== candidate = final (score $f_m_score > best)"
  else
    say "=== candidate = best (score $c_m_score >= final $f_m_score)"
  fi
fi
say "CANDIDATE=$CAND tag=$CAND_TAG"

$PY tools/export_bc_weights.py --ckpt "$CAND" \
  --out data/policy_bc/model_ppo_std_seatlong.json >> "$LOG" 2>&1
say "export_rc=$?"
[ -s data/policy_bc/model_ppo_std_seatlong.json ] || { say "FINISH_FAILED: export empty"; exit 3; }

# parity：临时把候选 JSON 放到游戏侧路径，比完还原。
BK="$(mktemp /tmp/ppo_json_bk.XXXXXX)"
cp -f data/policy_bc/model_ppo_std.json "$BK"
cp -f data/policy_bc/model_ppo_std_seatlong.json data/policy_bc/model_ppo_std.json
OPP=easy bash tools/check_ppo_parity.sh "$CAND" "881000 881001 771234" >> "$LOG" 2>&1
PRC=$?
# 训练在冻结树，live 树可能被其它会话继续改。换装前必须再跑一次 live 代码的
# parity：live 的观测/决策口径若与冻结树分叉，权重即使能加载也不该上。
LRC=0
case "$PROJ_ROOT" in
  "."|"."|".") ;;
  *)
    ( cd . && OPP=easy bash tools/check_ppo_parity.sh "$CAND" "881000 881001 771234" ) >> "$LOG" 2>&1
    LRC=$?
    ;;
esac
[ "$LRC" -ne 0 ] && PRC=1
cp -f "$BK" data/policy_bc/model_ppo_std.json
rm -f "$BK"
say "parity_rc=$PRC live_parity_rc=$LRC"

MIRROR_OK="$(awk -v cs="$c_m_second" -v bs="$b_m_second" -v co="$c_m_overall" -v bo="$b_m_overall" \
  'BEGIN{print ((cs >= bs + 0.015) && (co >= bo - 0.010)) ? 1 : 0}')"
say "MIRROR_OK=$MIRROR_OK (second ${b_m_second}->${c_m_second}, overall ${b_m_overall}->${c_m_overall})"

FULL_OK=0
FULL_ATTEMPTED=0
b_f_first="-1"; b_f_second="-1"; b_f_overall="-1"
c_f_first="-1"; c_f_second="-1"; c_f_overall="-1"
if [ "$PRC" = "0" ] && [ "$MIRROR_OK" = "1" ]; then
  FULL_ATTEMPTED=1
  FULL_PAIRS="$(seq -s, 0 135)"
  say "--- full matrix baseline eval"
  OUT_BF="$(seat_eval "$BASE" "${RUN##*/}_base_full" 0 "$FULL_GAMES" "$FULL_PAIRS" 8843)"
  say "--- full matrix candidate eval"
  OUT_CF="$(seat_eval "$CAND" "${RUN##*/}_cand_full" 0 "$FULL_GAMES" "$FULL_PAIRS" 8844)"
  say "BASE_FULL $(printf '%s\n' "$OUT_BF" | grep -m1 '^EVAL_SEAT')"
  say "CAND_FULL $(printf '%s\n' "$OUT_CF" | grep -m1 '^EVAL_SEAT')"
  b_f_first="$(pick "$OUT_BF" first_wr)"
  b_f_second="$(pick "$OUT_BF" second_wr)"; b_f_overall="$(pick "$OUT_BF" overall)"
  c_f_first="$(pick "$OUT_CF" first_wr)"
  c_f_second="$(pick "$OUT_CF" second_wr)"; c_f_overall="$(pick "$OUT_CF" overall)"
  b_f_first="${b_f_first:--1}"; b_f_second="${b_f_second:--1}"; b_f_overall="${b_f_overall:--1}"
  c_f_first="${c_f_first:--1}"; c_f_second="${c_f_second:--1}"; c_f_overall="${c_f_overall:--1}"
  FULL_OK="$(awk -v cs="$c_f_second" -v bs="$b_f_second" -v co="$c_f_overall" -v bo="$b_f_overall" \
    'BEGIN{print ((cs >= bs - 0.005) && (co >= bo - 0.005)) ? 1 : 0}')"
  say "FULL_OK=$FULL_OK (second ${b_f_second}->${c_f_second}, overall ${b_f_overall}->${c_f_overall})"
else
  say "FULL_OK skipped (parity=$PRC mirror_ok=$MIRROR_OK)"
fi

APPLY=0
if [ "$DRY" != "1" ] && [ "$PRC" = "0" ] && [ "$MIRROR_OK" = "1" ] \
    && { [ "$FULL_ATTEMPTED" = "0" ] || [ "$FULL_OK" = "1" ]; }; then
  APPLY=1
fi

say "APPLY=$APPLY"
if [ "$APPLY" = "1" ]; then
  cp -f data/policy_bc/model_ppo_std.json \
    "data/policy_bc/_backup_model_ppo_std_${BKDATE}.json"
  cp -f data/policy_bc/model_ppo_std_seatlong.json data/policy_bc/model_ppo_std.json
  say "=== applied seatlong -> data/policy_bc/model_ppo_std.json (backup _backup_model_ppo_std_${BKDATE}.json)"
else
  say "=== not applied; live model_ppo_std.json unchanged"
fi

mkdir -p "$(dirname "$REPORT")"
{
  echo "# 后手专项长训收尾（\`$RUN\`）"
  echo
  echo "- 候选：\`$CAND\`（$CAND_TAG；锚点 best=\`$BEST\`，末轮 final=\`$FINAL\`）"
  echo "- 基线：\`$BASE\`（v10 w28，现役）"
  echo "- 协议：同卡组镜像 17 套 × 双向 × $MIRROR_GAMES 局；全矩阵 17 套 × 136 无向 × 双向 × $FULL_GAMES 局。"
  echo "- 判据：后手为主，镜像后手 +1.5pt 且总胜率 -1.0pt 内；全矩阵后手/总胜率 -0.5pt 内。"
  echo "- parity：冻结树 + live 各 3 seed；live 分叉直接拒绝换装。"
  echo
  echo "| 口径 | 基线先手 | 基线后手 | 基线总 | 候选先手 | 候选后手 | 候选总 |"
  echo "|---|---|---|---|---|---|---|"
  echo "| 镜像 | $b_m_first | $b_m_second | $b_m_overall | $c_m_first | $c_m_second | $c_m_overall |"
  echo "| 全矩阵 | $b_f_first | $b_f_second | $b_f_overall | $c_f_first | $c_f_second | $c_f_overall |"
  echo
  echo "## 结论"
  echo
  if [ "$APPLY" = "1" ]; then
    echo "**已换装**：候选后手提升且全矩阵护栏通过；v10 权重保留在 \`$BASE\`，旧 JSON 备份为 \`data/policy_bc/_backup_model_ppo_std_${BKDATE}.json\`。"
  elif [ "$DRY" = "1" ]; then
    echo "**DRY-RUN**：仅验证收尾链路，未换装。"
  else
    echo "**未换装**：候选未同时满足后手提升与全矩阵护栏，现役仍为 v10。"
  fi
  echo
  echo "原始输出见 \`$LOG\` 与 \`$RUN/seat_anchor_log.tsv\`。"
} > "$REPORT"
say "report=$REPORT"
say "=== finish done $(date '+%F %T')"