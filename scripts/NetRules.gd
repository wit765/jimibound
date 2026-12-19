extends RefCounted
## 联机意图规则：房主代执行（局域网）与专用服务器共用同一份白名单与归属校验。
##
## 只放「能不能执行」的判定，不碰 UI、不发网络包。
## side = 这条意图的发起方（房主模式固定 1；专用服务器按 peer 分配 0/1）。

## 允许远端发起的 sim 方法白名单（防止客机随便调任意 sim 方法）。
const INTENT_WHITELIST := [
	# 主阶段动作
	"play_card", "play_hero", "play_spell", "move_unit", "move_unit_loc",
	"cycle_react", "cycle_react_hero", "end_turn", "apply_action",
	"activate_gear", "activate_legend", "activate_unit", "begin_equip",
	"empower_unit", "empower_gear", "move_group",
	"resolve_equip_pay", "resolve_equip_dynamic_pay",
	"use_black_market", "open_anvil_choice", "open_trash_play",
	"play_card_from_trash", "resolve_fizz_pay", "resolve_exhaust_pay",
	"ambush_set", "ambush_flip", "ambush_withdraw",
	# 结算链 / 响应窗
	"cast_counter", "decline_counter", "pass_counter", "flip_ready",
	"cycle_react_confirm", "resolve_pending",
	# 待决选择
	"discard", "discard_select", "choose_target", "resolve_target",
	"resolve_discard", "resolve_discard_index", "resolve_target_index",
	"resolve_move_dest", "finalize_multi_damage_pick",
	"resolve_peek", "abandon_peek", "resolve_predict", "confirm_reveal",
	"confirm_academy_reveal", "forecast_play", "pick_peek",
	"resolve_extra_cost", "pay_extra_cost", "resolve_echo_repeat",
	"resolve_blade_ready", "resolve_wrist_choice", "resolve_zhonya_choice",
	"resolve_trash_replay", "resolve_repeat_exec",
	"resolve_chain_multi", "chain_toggle_multi",
	"resolve_choice_pay", "cancel_choice_pay",
	"cancel_equip_pay", "cancel_equip_dynamic_pay",
	"cancel_fizz_pay", "cancel_exhaust_pay",
	"alt_play", "auto_alt_play", "cancel_alt_play", "cancel_target",
	"choose_alt_play", "skip_alt_play", "choose_wrist", "choose_zhonya",
	"replay_trash", "assign_damage", "commit_damage",
	"choose_damage_target", "auto_damage_assign", "confirm_damage_assign",
	# 准备流程 / 手动支付偏好
	"mulligan", "mulligan_apply", "finish_mulligan", "auto_mulligan",
	"deal_opening", "set_side_deck", "set_manual_pay", "set_ai_takeover",
]

## 意图里「第几个参数是本端 side」：0 = args[0]，1 = args[1]，-1 = 无 side 参数。
const SIDE_ARG := {
	"mulligan": 0, "mulligan_apply": 0, "cycle_react": 0, "cycle_react_hero": 0,
	"decline_counter": 0, "pass_counter": 0, "ambush_flip": 0, "ambush_set": 0,
	"ambush_withdraw": 0, "discard": 0, "assign_damage": 0, "commit_damage": 0,
	"resolve_move_dest": 0, "finalize_multi_damage_pick": 0,
	"resolve_peek": 0, "abandon_peek": 0, "resolve_predict": 0, "confirm_reveal": 0,
	"confirm_academy_reveal": 0, "forecast_play": 0, "resolve_extra_cost": 0,
	"resolve_echo_repeat": 0, "resolve_blade_ready": 0, "resolve_trash_replay": 0,
	"resolve_repeat_exec": 0, "alt_play": 0, "auto_alt_play": 0, "cancel_alt_play": 0,
	"resolve_chain_multi": 0, "resolve_choice_pay": 0, "cancel_choice_pay": 0,
	"cancel_equip_pay": 0, "cancel_equip_dynamic_pay": 0,
	"cancel_fizz_pay": 0, "cancel_exhaust_pay": 0,
	"cancel_target": 0, "resolve_equip_pay": 0, "resolve_equip_dynamic_pay": 0,
	"use_black_market": 0, "open_anvil_choice": 0, "open_trash_play": 0,
	"play_card_from_trash": 0, "resolve_fizz_pay": 0,
	"resolve_exhaust_pay": 0, "choose_damage_target": 0, "auto_damage_assign": 0,
	"confirm_damage_assign": 0, "set_manual_pay": 0, "activate_legend": 0,
	"set_side_deck": 0, "set_ai_takeover": 0,
	"play_spell": 1, "play_hero": 1, "activate_gear": 1, "activate_unit": 1,
	"begin_equip": 1, "empower_unit": 1, "empower_gear": 1,
}


## 这条意图是否允许由 side 发起 / 代执行。
static func side_ok(sim: Variant, side: int, method: String, args: Array) -> bool:
	if sim == null:
		return false
	var ai: int = int(SIDE_ARG.get(method, -1))
	if ai >= 0 and ai < args.size() and typeof(args[ai]) == TYPE_INT:
		if int(args[ai]) != side:
			return false
	# 反制窗 / 腕豪：没有 side 参数，按当前待决的归属校验。
	if method == "cast_counter" and int(sim.pending_counter.get("actor", -1)) != side:
		return false
	# 编队移动：每个 uid 都必须是发起方自己的单位。
	if method == "move_group":
		if int(sim.side) != side or args.is_empty() or typeof(args[0]) != TYPE_ARRAY:
			return false
		for gu in (args[0] as Array):
			var gu_obj: Dictionary = sim.unit_by_id(int(gu))
			if gu_obj.is_empty() or int(gu_obj.get("side", -1)) != side:
				return false
	# 装备 / 单位操作：uid 必须属于发起方自己的那一侧。
	if method in ["activate_gear", "begin_equip", "empower_gear"] and not args.is_empty():
		var gear_ok := false
		for gg in (sim.gear[side] as Array):
			if int((gg as Dictionary).get("uid", -1)) == int(args[0]):
				gear_ok = true
				break
		if not gear_ok:
			return false
	if method in ["activate_unit", "empower_unit"] and not args.is_empty():
		var au_obj: Dictionary = sim.unit_by_id(int(args[0]))
		if au_obj.is_empty() or int(au_obj.get("side", -1)) != side:
			return false
	# 没有 side 参数、又直接按 sim.side 结算的主阶段动作：只能在自己回合做。
	if method in ["play_card", "play_hero", "move_unit", "move_unit_loc"] \
			and int(sim.side) != side:
		return false
	# 法术：自己回合，或响应窗里发起方持有优先行动权时。
	if method == "play_spell" and int(sim.side) != side:
		var react_ok: bool = not bool(sim.pending_counter.is_empty()) \
			and int(sim.pending_counter.get("actor", -1)) == side
		if not react_ok:
			return false
	# apply_action 的动作字典里带 side 时同理。
	if method == "apply_action" and not args.is_empty() and typeof(args[0]) == TYPE_DICTIONARY:
		var a: Dictionary = args[0]
		if a.has("side"):
			return int(a["side"]) == side
	# end_turn 无参数，只能靠回合归属校验。
	if method == "end_turn" and int(sim.side) != side:
		return false
	# 其余（响应窗 / 待决选择）由引擎自身的回合/优先级门禁兜底。
	return true