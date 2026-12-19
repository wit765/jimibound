extends SceneTree
## 实战冒烟：完整 AI 对局中统计新机制真实触发次数。
## godot --headless --path . --script res://tests/probe_mechanisms.gd

const BattleSim := preload("res://scripts/BattleSim.gd")

func _init() -> void:
	var bundle: Dictionary = load("res://scripts/CardDB.gd").bundle()
	var keys := {
		"ambush_set": "面朝下搁置",
		"ambush_flip": "翻开[待命]：",
		"haste": "[急速]额外",
		"peek": "[预知]",
		"forecast_play": "从牌库顶直接打出",
		"reveal": "展示符文牌库顶",
		"bulwark_first": "首先承担伤害",  # 无法直接从日志判序，仅占位
		"move_base": "移回基地",
		"swap": "交换位置",
		"shield": "[法盾]",
		"alt_play": "弃置改为打出",
		"open_bf": "打出到开放战场",
		"follow": "[跟随]",
		"discount": "下一个法术费用",
	}
	var totals := {}
	for k in keys:
		totals[k] = 0
	var games := 12
	var concluded := 0
	var bad_total := 0
	for g in range(games):
		var sim = BattleSim.new(bundle, 777000 + g * 13)
		sim.mode = "AI"
		var res: Dictionary = sim.run_game(60)
		if int(res.get("winner", -1)) != -1:
			concluded += 1
		bad_total += sim.invariants().size()
		for l in sim.lines:
			var m := String(l["m"])
			for k in keys:
				if m.contains(String(keys[k])):
					totals[k] = int(totals[k]) + 1
	print("PROBE games=%d/%d concluded ambush_set=%d flip=%d haste=%d peek=%d forecast_play=%d reveal=%d move_base=%d swap=%d shield=%d alt_play=%d open_bf=%d follow=%d discount=%d bad=%d" % [
		concluded, games, totals["ambush_set"], totals["ambush_flip"], totals["haste"],
		totals["peek"], totals["forecast_play"], totals["reveal"], totals["move_base"],
		totals["swap"], totals["shield"], totals["alt_play"], totals["open_bf"],
		totals["follow"], totals["discount"], bad_total])
	quit(0)
