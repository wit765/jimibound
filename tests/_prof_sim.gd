extends "res://scripts/BattleSim.gd"
## 临时性能剖析用子类：只包住 AI 决策的顶层入口，避免改变热路径行为。
## 由 tools/selfplay.gd 在 --prof=1 时加载；不作为正式测试。

var prof: Dictionary = {}
var prof_n: Dictionary = {}


func _add(key: String, t0: int) -> void:
	prof[key] = int(prof.get(key, 0)) + (Time.get_ticks_usec() - t0)
	prof_n[key] = int(prof_n.get(key, 0)) + 1


func _plan_action_heuristic(s: int) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var r: Dictionary = super._plan_action_heuristic(s)
	_add("plan", t0)
	return r


func apply_action(a: Dictionary) -> String:
	var t0 := Time.get_ticks_usec()
	var r: String = super.apply_action(a)
	_add("apply", t0)
	_add("apply:" + String(a.get("type", "?")), t0)
	return r


func _ai_buff_commit(s: int, u: Dictionary, gain: int) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var r: Dictionary = super._ai_buff_commit(s, u, gain)
	_add("buff_commit", t0)
	return r


func _spell_targets(s: int, bf_only: bool, max_might: int, who: String = "any") -> Array:
	var t0 := Time.get_ticks_usec()
	var r: Array = super._spell_targets(s, bf_only, max_might, who)
	_add("spell_targets", t0)
	return r


func play_card(hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	var t0 := Time.get_ticks_usec()
	var ok: bool = super.play_card(hi, col, haste_pay, row, allow_uncontrolled_bf)
	_add("play_card", t0)
	return ok


func end_turn() -> void:
	var t0 := Time.get_ticks_usec()
	super.end_turn()
	_add("end_turn", t0)


func _ai_move_actions(s: int, top_n: int) -> Array:
	var t0 := Time.get_ticks_usec()
	var r: Array = super._ai_move_actions(s, top_n)
	_add("moves", t0)
	return r


func _ai_opp_threat(opp: int) -> float:
	var t0 := Time.get_ticks_usec()
	var r: float = super._ai_opp_threat(opp)
	_add("threat", t0)
	return r


func _ai_establish(s: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var r: bool = super._ai_establish(s)
	_add("establish", t0)
	return r


func _ai_spell_action(s: int, hi: int) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var r: Dictionary = super._ai_spell_action(s, hi)
	_add("spell_action", t0)
	return r


func _ai_equip_candidate(s: int) -> int:
	var t0 := Time.get_ticks_usec()
	var r: int = super._ai_equip_candidate(s)
	_add("equip_cand", t0)
	return r


func _eff_might(u: Dictionary) -> int:
	var t0 := Time.get_ticks_usec()
	var r: int = super._eff_might(u)
	_add("eff_might", t0)
	return r


func kw_of(u: Dictionary) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var r: Dictionary = super.kw_of(u)
	_add("kw_of", t0)
	return r