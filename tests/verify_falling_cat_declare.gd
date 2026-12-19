extends SceneTree
## FAQ 32 坠落猫咪：宣告时机回归。
##   · 反应牌可以在「宣告卡牌前」打出（触发式技能结算前双方都有响应窗）；
##   · 宣告发生在触发式技能结算时（响应窗结束后才弹宣告选择）；
##   · 宣告后同名法术不能再被打出 / 放入结算链。
## godot --headless --path . --script res://tests/verify_falling_cat_declare.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CAT := "ven-132-166"

var passc: int = 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261209)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func run() -> void:
	var s: Variant = mk()
	for _i in range(3):
		(s.ps[0]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	s.ps[0]["hand"] = [CAT]
	s.recompute_control()

	# 打出坠落猫咪：触发式技能先上链，给反应窗（此时尚未宣告）。
	var ok: bool = s.play_card(0, 0, false, s.BF_ROW)
	check(ok, "坠落猫咪应能打出")
	check(not s.pending_counter.is_empty(), "打出后应先开响应窗（宣告之前）")
	check(String(s.spell_ban_name[1]) == "", "响应窗阶段不应已有宣告禁令")
	var cat: Dictionary = s.units[0]
	s._effect_move_to(cat, "bf0")
	s.recompute_control()
	check(s.bf_of(int(cat["col"]), int(cat["row"])) == 0, "猫咪应位于战场 0（禁令才生效）")

	# 响应窗 1：控制者；响应窗 2：对手。两个窗口都在宣告之前。
	check(not s.pending_counter.is_empty() \
		and int(s.pending_counter.get("actor", -1)) == 0,
		"宣告前先由控制者获得优先行动权（实际 %s）" % str(s.pending_counter))
	s.decline_counter(0)
	check(not s.pending_counter.is_empty(), "对手在宣告前也应获得响应窗")
	check(int(s.pending_counter.get("actor", -1)) == 1,
		"宣告前的第二个响应窗应轮到对手（实际 %s）" % str(s.pending_counter))
	check(String(s.spell_ban_name[1]) == "", "对手响应时宣告仍未发生")
	s.decline_counter(1)

	# 响应窗结束 → 触发式技能结算 → 宣告。
	check(not s.pending_target.is_empty(), "响应窗结束后应进入宣告选择")
	check(String(s.pending_target.get("kind", "")) == "flow_pick",
		"宣告应以 flow_pick 挂起（实际 %s）" % String(s.pending_target.get("kind", "")))
	check(String(s.pending_target.get("title", "")).contains("宣告"),
		"宣告提示应说明正在宣告法术")
	check(String(s.spell_ban_name[1]) == "", "玩家提交宣告前不应有禁令")

	var acts: Array = s.pending_target.get("option_actions", [])
	check(acts.size() > 0, "宣告应列出可选法术")
	var declared_cid := String((acts[0] as Dictionary).get("cid", ""))
	check(declared_cid != "", "宣告选项应带真实 cid")
	# 宣告之前，同名牌仍可正常打出的判定（禁令尚未生效）。
	check(not s.play_block_reason(1, declared_cid).contains("坠落猫咪"),
		"宣告前不应以坠落猫咪为由禁止同名牌")

	# 选择宣告 → 禁令生效。
	s.resolve_target_index(0, 0)
	check(String(s.spell_ban_name[1]) == s.card_name(declared_cid),
		"宣告后应记录所选法术名（实际 %s）" % String(s.spell_ban_name[1]))
	var reason: String = String(s.play_block_reason(1, declared_cid))
	check(reason.contains("坠落猫咪"),
		"宣告后同名法术不能再打出/入链（实际 %s）" % reason)

	print("FALLING_CAT pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)


func _init() -> void:
	run()