extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08）：候选集信念头的 GDScript 前向与 PyTorch 对账。
## 样本由 tools/belief_parity.py 生成；逐牌概率误差应 < 1e-4。
## godot --headless --path . --script res://tests/verify_belief_head.gd

const BH := preload("res://scripts/BeliefHead.gd")
const FIXTURE := "res://tests/fixtures/belief_parity.json"



func run() -> void:
	check(BH.active(), "运行时权重文件应存在（先跑 export_belief_weights.py）")
	if not BH.active():
		_finish()
		return
	var head: Variant = BH.new()
	var txt := FileAccess.get_file_as_string(FIXTURE)
	var rows: Variant = JSON.parse_string(txt)
	check(typeof(rows) == TYPE_ARRAY and (rows as Array).size() > 0, "对账样本应可解析")
	if typeof(rows) != TYPE_ARRAY:
		_finish()
		return
	var max_err := 0.0
	var n_cards := 0
	for r_v in rows:
		var r: Dictionary = r_v
		var g := PackedFloat32Array()
		for x in (r["global"] as Array):
			g.append(float(x))
		var probs: Dictionary = head.score_global_deck(g, r["deck"] as Array)
		check(probs.size() == (r["probs"] as Dictionary).size(),
			"候选牌数量应一致：%s" % String(r.get("opp_deck", "")))
		for cid_v in (r["probs"] as Dictionary).keys():
			var cid := String(cid_v)
			var want := float((r["probs"] as Dictionary)[cid])
			if not probs.has(cid):
				check(false, "缺少候选牌 %s" % cid)
				continue
			var got := float(probs[cid])
			var err := absf(got - want)
			max_err = maxf(max_err, err)
			n_cards += 1
			check(got > 0.0 and got < 1.0, "概率应在 (0,1)：%s" % cid)
	check(n_cards > 0, "至少应比较到一张牌")
	check(max_err < 1e-4, "前向误差应 < 1e-4（实际 %.8f）" % max_err)
	print("verify_belief_head: %d/%d passed (max_err=%.8f)" % [
		passc, passc + fails.size(), max_err])
	_finish()


func _finish() -> void:
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)