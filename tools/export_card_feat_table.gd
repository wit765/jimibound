extends SceneTree
## 导出「卡牌特征表」：训练端（Python）算信念特征时用的卡面摘要，必须与
## DecisionInterface._card_vec 的前 24 维逐位一致。
##
## godot --headless --path . --script res://tools/export_card_feat_table.gd
##
## 输出 data/belief/card_feat_table.json：{cid: [类型 6, 效果桶 8, 费用/10, 战力/15]}

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const SIM := preload("res://scripts/BattleSim.gd")

const OUT := "res://data/belief/card_feat_table.json"


func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	# 只借 sim 的卡面/效果查询（eff_of / spell_of / primary_type），不开局。
	var sim: Variant = SIM.new(base, 1, {"mode": "AI", "format": "normal"})
	var cards: Dictionary = {}
	for c_v in ((base.get("game", {}) as Dictionary).get("cards", []) as Array):
		var cd: Dictionary = c_v
		cards[String(cd.get("id", ""))] = cd
	var out: Dictionary = {}
	for cid_v in cards.keys():
		var cid := String(cid_v)
		var v: PackedFloat32Array = DI._card_vec(sim, cid, cards[cid] as Dictionary)
		var row: Array = []
		for i in range(24):
			row.append(snappedf(v[i], 0.000001))
		out[cid] = row
	var f := FileAccess.open(ProjectSettings.globalize_path(OUT), FileAccess.WRITE)
	if f == null:
		printerr("写不了 ", OUT)
		quit(1)
		return
	f.store_string(JSON.stringify(out))
	f.close()
	print("CARD_FEAT_TABLE wrote=%s cards=%d" % [OUT, out.size()])
	quit(0)