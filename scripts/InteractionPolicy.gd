extends RefCounted
## 交互策略集中层（照官方 APK 的 getHandCardGesturePolicy 思路）：
## UI 组件不各自复写「此刻能不能拖 / 点 / 右键待命」的一长串 pending 条件，
## 统一问这里。新增待决状态时只改这一处，避免各处判定漂移。
##
## 口径来自 docs/OFFICIAL_APK_UI_PAGES.md 第 11 节第 1 / 3 条。

const AppState := preload("res://scripts/AppState.gd")


## 还存在必须由玩家先处理的待决 → 返回原因（空串 = 没有阻塞）。
## opts:
##   discard (默认 true)  弃牌浮层
##   fx      (默认 true)  结算呈现浮层
##   panels  (默认 true)  [急速] / 刀锋 / 调度浮层
##   counter (默认 true)  把响应窗（pending_counter）也算作阻塞
static func pending_reason(ui: Variant, opts: Dictionary = {}) -> String:
	if ui == null or ui.sim == null:
		return "对局尚未开始"
	if bool(ui.replay_mode):
		return "回放模式"
	if bool(opts.get("discard", true)) and bool(ui.discard_pending):
		return "先完成弃牌"
	if bool(opts.get("fx", true)) and bool(ui.fx_open):
		return "先关闭结算呈现"
	if bool(opts.get("panels", true)):
		if ui.haste_panel != null and ui.haste_panel.visible:
			return "先完成 [急速] 确认"
		if ui.blade_panel != null and ui.blade_panel.visible:
			return "先完成刀锋舞者确认"
		if ui.mulligan_panel != null and ui.mulligan_panel.visible:
			return "先完成调度"
	var sim: Variant = ui.sim
	if ui._pending_mine(sim.pending_target):
		return "先完成当前选目标"
	if ui._pending_mine(sim.pending_alt_play):
		return "先完成当前替代打出"
	if not (sim.pending_peek as Dictionary).is_empty():
		return "先完成看顶"
	if not (ui.ambush_pick as Dictionary).is_empty():
		return "先完成待命选格"
	if bool(ui.peek_play_pick):
		return "先完成看顶打出"
	if not (sim.pending_extra_cost as Dictionary).is_empty():
		return "先完成额外费用确认"
	if not (sim.pending_blade_ready as Dictionary).is_empty():
		return "先完成刀锋舞者待决"
	if ui._pending_chain_block():
		return "先结算或取消当前待决效果"
	if bool(opts.get("counter", true)) and not (sim.pending_counter as Dictionary).is_empty():
		return "先完成响应窗"
	return ""


## 能否在这一刻发起手牌拖曳（官方 dragEnabled）。
static func can_start_drag(ui: Variant) -> bool:
	if AppState.play_mode != "drag":
		return false
	if not ui._human_turn():
		return false
	# 拖曳不需要等响应窗：响应窗有独立的「从手牌续招」路径。
	return pending_reason(ui, {"panels": true, "counter": false}) == ""


## 一张手牌此刻可用的手势（官方 getHandCardGesturePolicy 的精简版）：
##   click    左键单击 = 选中放置 / 施放法术
##   drag     按住拖动 = 拖到基地 / 战场 / 待命区
##   standby  可拖到待命区（带 [待命] 的牌；法术只允许以待命方式拖拽）
static func hand_card_gesture(ui: Variant, cid: String) -> Dictionary:
	var busy: bool = pending_reason(ui, {"panels": true, "counter": true}) != ""
	var can_act: bool = bool(ui._human_turn()) and not busy
	var is_spell: bool = ui.sim != null and bool(ui.sim.is_spell(cid))
	var has_ambush: bool = ui.sim != null and bool(ui.sim.eff_of(cid).get("ambush", false))
	return {
		"click": can_act,
		"drag": can_start_drag(ui) and (not is_spell or has_ambush),
		"standby": can_act and has_ambush,
	}


## 英雄槽能否点击（左下英雄卡）。
static func can_click_hero(ui: Variant) -> String:
	if not ui._human_turn():
		return "现在不是你的回合"
	return pending_reason(ui, {"panels": false, "counter": false})