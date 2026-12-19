#!/usr/bin/env bash
# 座位拆分锚点：同一 checkpoint 分别以「固定先手 / 固定后手」跑两次，
# 输出策略坐先手、坐后手的胜率。用于避免双向平均把后手短板掩盖掉。
#
#   bash tools/seat_anchor_eval.sh <ckpt.pt> [games=10] [seed=882000] [port=8801] [tag] [pairs]
#
# 环境变量：
#   FORMAT=normal|wild   OPP=easy    ANCHOR_WORKERS=4    MIRROR=0|1
#   PAIRS 走第 6 个参数（与 ppo_anchor_eval.sh 相同）。
#
# 口径：FIRST=0 时策略坐 side0 = 先手、side1 = 后手；FIRST=1 相反。
# 两次结果取平均，抵消 side0/side1 的牌组/位置偏差。
set -u
cd "$(dirname "$0")/.."
CKPT="${1:?usage: seat_anchor_eval.sh <ckpt> [games] [seed] [port] [tag] [pairs]}"
GAMES="${2:-10}"
SEED="${3:-882000}"
PORT="${4:-8801}"
TAG="${5:-$(basename "$CKPT" .pt)}"
PAIRS="${6:-}"
LOGDIR="$(dirname "$CKPT")"
mkdir -p "$LOGDIR"
OUT0="$(FIRST=0 OPP="${OPP:-easy}" FORMAT="${FORMAT:-normal}" MIRROR="${MIRROR:-0}" \
  ANCHOR_WORKERS="${ANCHOR_WORKERS:-4}" \
  bash tools/ppo_anchor_eval.sh "$CKPT" "$GAMES" "$SEED" "$PORT" "${TAG}_seat_f0" "$PAIRS" 2>&1)"
RC0=$?
OUT1="$(FIRST=1 OPP="${OPP:-easy}" FORMAT="${FORMAT:-normal}" MIRROR="${MIRROR:-0}" \
  ANCHOR_WORKERS="${ANCHOR_WORKERS:-4}" \
  bash tools/ppo_anchor_eval.sh "$CKPT" "$GAMES" "$SEED" "$PORT" "${TAG}_seat_f1" "$PAIRS" 2>&1)"
RC1=$?
printf '%s\n' "$OUT0"
printf '%s\n' "$OUT1"
if [ "$RC0" -ne 0 ] || [ "$RC1" -ne 0 ]; then
  echo "SEAT_ANCHOR_FAILED tag=$TAG rc0=$RC0 rc1=$RC1" >&2
  exit 3
fi

line0="$(printf '%s\n' "$OUT0" | grep -m1 '^EVAL_PPO')"
line1="$(printf '%s\n' "$OUT1" | grep -m1 '^EVAL_PPO')"
if [ -z "$line0" ] || [ -z "$line1" ]; then
  echo "SEAT_ANCHOR_FAILED tag=$TAG (no EVAL_PPO line)" >&2
  exit 3
fi

parse_seat() { # $1=EVAL line $2=seat -> "wr n"
  local tok
  tok="$(printf '%s\n' "$1" | grep -o "seat$2=[0-9.]*([0-9]*)" | head -1)"
  tok="${tok#seat$2=}"
  printf '%s' "$tok" | sed 's/(/ /; s/)//'
}
read -r f0_s0 f0_s0_n <<<"$(parse_seat "$line0" 0)"
read -r f0_s1 f0_s1_n <<<"$(parse_seat "$line0" 1)"
read -r f1_s0 f1_s0_n <<<"$(parse_seat "$line1" 0)"
read -r f1_s1 f1_s1_n <<<"$(parse_seat "$line1" 1)"
# FIRST=0：side0=先手，side1=后手。FIRST=1 相反。
FIRST_WR="$(awk -v a="${f0_s0:-0}" -v b="${f1_s1:-0}" 'BEGIN{printf "%.4f",(a+b)/2}')"
SECOND_WR="$(awk -v a="${f0_s1:-0}" -v b="${f1_s0:-0}" 'BEGIN{printf "%.4f",(a+b)/2}')"
FIRST_N=$(( ${f0_s0_n:-0} + ${f1_s1_n:-0} ))
SECOND_N=$(( ${f0_s1_n:-0} + ${f1_s0_n:-0} ))
OVERALL="$(awk -v a="${f0_s0:-0}" -v b="${f0_s1:-0}" -v c="${f1_s0:-0}" -v d="${f1_s1:-0}" \
  -v an="${f0_s0_n:-0}" -v bn="${f0_s1_n:-0}" -v cn="${f1_s0_n:-0}" -v dn="${f1_s1_n:-0}" \
  'BEGIN{ n=an+bn+cn+dn; if(n<=0){print "0"} else {printf "%.4f",(a*an+b*bn+c*cn+d*dn)/n} }')"
# 选择分数：后手为主（用户口径），先手只作 15% 的防回退项；先手低于 65% 再扣 0.20。
SCORE="$(awk -v s="$SECOND_WR" -v f="$FIRST_WR" 'BEGIN{printf "%.4f", 0.85*s + 0.15*f - ((f<0.65)?0.20:0)}')"
LINE="EVAL_SEAT tag=${TAG} first_wr=${FIRST_WR} second_wr=${SECOND_WR} overall=${OVERALL} score=${SCORE} first_n=${FIRST_N} second_n=${SECOND_N} games=${GAMES}"
echo "$LINE"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$TAG" "$FIRST_WR" "$SECOND_WR" "$OVERALL" "$SCORE" "$GAMES" "$(date '+%F %T')" \
  >> "$LOGDIR/seat_anchor_log.tsv"