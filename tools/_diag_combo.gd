extends SceneTree
## 验证「风箱 1 伤 + 千尾 -3[S]」的同回合致死（伤害标记 + 临时减力）。
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261121, {"mode": "AI", "format": "wild"})
	s.ui_reactions = false
	s.new_game(true)
	s.finish_mulligan()
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.pending_target = {}
	s.spell_chain.clear()
	return s


func unit(s: Variant, side: int, cid: String, col: int, row: int) -> Dictionary:
	var u: Dictionary = {"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid], "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u


func _report(tag: String, s: Variant, u: Dictionary) -> void:
	var alive := false
	for x in s.units:
		if int(x["uid"]) == int(u["uid"]):
			alive = true
	print("%s: 存活=%s damage=%d buff_s=%d eff_might=%d" % [
		tag, str(alive), int(u.get("damage", 0)), int(u.get("buff_s", 0)),
		int(s._eff_might(u)) if alive else -1])


func _init() -> void:
	# A. 先 1 伤，再千尾 -3
	var s1: Variant = mk()
	var u1 := unit(s1, 1, "ogn-012-298", 1, 3)   # 4/4
	s1._rad_hit(u1, 1, "sfd-080-221")
	_report("A 先风箱后千尾（伤害后）", s1, u1)
	s1.apply_on_play(0, s1.cards["ogn-116-298"], -1)
	_report("A 先风箱后千尾（减力后）", s1, u1)
	s1.cleanup()
	_report("A cleanup 后", s1, u1)

	# B. 先千尾 -3，再 1 伤
	var s2: Variant = mk()
	var u2 := unit(s2, 1, "ogn-012-298", 1, 3)
	s2.apply_on_play(0, s2.cards["ogn-116-298"], -1)
	_report("B 先千尾后风箱（减力后）", s2, u2)
	s2._rad_hit(u2, 1, "sfd-080-221")
	_report("B 先千尾后风箱（伤害后）", s2, u2)
	s2.cleanup()
	_report("B cleanup 后", s2, u2)

	# C. 只有 1 伤，不应死
	var s3: Variant = mk()
	var u3 := unit(s3, 1, "ogn-012-298", 1, 3)
	s3._rad_hit(u3, 1, "sfd-080-221")
	s3.cleanup()
	_report("C 仅 1 伤（应存活）", s3, u3)
	quit(0)