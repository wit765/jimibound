extends SceneTree
## 虚空遁地兽（雷克塞）卡组 AI 冒烟：全 AI 自动对局 6 局，验证
##   · 传奇识别生效（deck_ai_kind == "reksai"）；
##   · 挂上策略层后仍能正常分出胜负、无卡死/无非法状态。
## godot --headless --path . --script res://tests/sim_deck_ai_smoke.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DECKSTORE := preload("res://scripts/DeckStore.gd")

func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DECKSTORE.ALL_POOL)
	var bundle: Dictionary = DECKSTORE.legend_bundle(base, "sfd-243-221", "", "wild")
	var lg: Dictionary = (bundle.get("game", {}) as Dictionary).get("legend", {})
	print("legend=", lg.get("id", ""), " ", lg.get("name", ""))
	var ok := 0
	var fails: Array = []
	for gi in range(6):
		var sim: Variant = SIM.new(bundle, 9000 + gi, {"mode": "AI"})
		sim.new_game(true)
		if String(sim.deck_ai_kind) != "reksai":
			fails.append("局%d deck_ai_kind=%s" % [gi, sim.deck_ai_kind])
		var guard := 0
		while int(sim.winner) == -1 and guard < 4000:
			guard += 1
			var sd: int = int(sim.side)
			if String(sim.phase) != "MAIN":
				sim.end_turn()
				continue
			var a: Dictionary = sim.plan_action(sd)
			var kind: String = sim.apply_action(a)
			if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
				sim.end_turn()
		if int(sim.winner) == -1:
			fails.append("局%d 未分胜负（%d 步）" % [gi, guard])
		else:
			ok += 1
			print("局%d 胜者=%d 比分 %d:%d 回合=%d 步=%d" % [gi, int(sim.winner),
				int(sim.ps[0]["score"]), int(sim.ps[1]["score"]), int(sim.turn), guard])
	print("")
	if fails.is_empty():
		print("DECK_AI_SMOKE PASS %d/6" % ok)
	else:
		print("DECK_AI_SMOKE FAIL 完成 %d/6" % ok)
		for f in fails:
			print("  - ", f)
	quit(0 if fails.is_empty() else 1)
