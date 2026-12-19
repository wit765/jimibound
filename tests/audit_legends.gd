extends SceneTree
## 传奇实装盘点（只读审计，不改任何东西）。
## 输出每名传奇：系列 | 名称 | id | effect_id | 表项事件 | 是否有 [T] | special | 描述
##
## godot --headless --path . --script res://tests/audit_legends.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

const EVENTS := [
	"beginning", "end_turn", "play_unit", "play_spell", "play_gear",
	"play_outside_hand", "conquer", "hold", "win_combat",
	"enemy_unit_destroyed", "friendly_unit_destroyed", "enemy_attack_bf",
	"recycle_rune", "banish_own", "empower_other", "target_friendly",
	"target_enemy", "stun_enemy", "gear_deployed", "ambush_flip", "discard",
]


func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var lgs: Array = DeckStore.legends(base)
	print("LEGEND_COUNT %d" % lgs.size())
	for lg_v in lgs:
		var lg: Dictionary = lg_v
		var lid := String(lg.get("id", ""))
		var nm := String(lg.get("name", ""))
		var setn := String(lg.get("set", ""))
		var b: Dictionary = DeckStore.legend_bundle(base, lid)
		var sim: Variant = SIM.new(b, 1)
		var d: Dictionary = sim.legend_def()
		var evs: Array = []
		for k in EVENTS:
			if d.has(k):
				evs.append(k)
		var desc := String(lg.get("description", "")).replace("\n", " ").replace("|", "/")
		var keys: Array = d.keys()
		print("%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s" % [
			setn, nm, lid, String(sim.legend_effect), ",".join(evs),
			"T" if bool(sim.has_legend_t()) else "-",
			String(d.get("special", "")), ",".join(keys), desc])
		print("DEF\t%s\t%s" % [nm, JSON.stringify(d)])
	quit(0)