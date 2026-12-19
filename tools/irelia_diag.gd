extends SceneTree
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
var args: Dictionary = {}
func _a(n:String,d:String)->String: return String(args.get(n,d))
func _find(recs:Array,k:String)->Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name","")).find(k)>=0: return r
	return {}
func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t:=String(a).trim_prefix("--"); var eq:=t.find("=")
		if eq>0: args[t.substr(0,eq)]=t.substr(eq+1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _a("a","刀锋"))
	var db: Dictionary = _find(recs, _a("b","腕豪"))
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da["legend"]), String(da["hero"]), "wild")
	for gi in range(int(_a("games","6"))):
		var sim: Variant = SIM.new(bundle, int(_a("seed","7000"))+gi, {"mode":"AI","format":"wild","ai_strength":"normal",
			"deck": da["deck"], "runes": da["runes"], "sideboard": da["sideboard"],
			"opp_deck": db["deck"], "opp_runes": db["runes"], "opp_sideboard": db["sideboard"],
			"opp_hero_id": String(db["hero"]),
			"opp_legend_id": String(db["legend"])})
		sim.ui_reactions = true; sim.ai_both_sides = true
		sim.new_game(true)
		var guard := 0
		while int(sim.winner)==-1 and guard<5000:
			guard+=1
			if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
				sim._auto_resolve_pending(); continue
			if not sim.pending_counter.is_empty():
				var who:=int(sim.pending_counter.get("actor",-1))
				if who>=0: sim._ai_cycle_decide(who)
				else: sim.pending_counter={}
				continue
			if String(sim.phase)!="MAIN": sim.end_turn(); continue
			var sd:=int(sim.side)
			var kind:String=sim.apply_action(sim.plan_action(sd))
			if kind=="end" and int(sim.side)==sd and int(sim.winner)==-1: sim.end_turn()
		var cnt := [0,0,0,0,0,0]   # 你打出 / AI打出 / 你移动 / AI移动 / 你施放 / AI施放
		var bird := 0
		var spells := [0,0]
		var keyhits := 0
		var mana_left := 0
		for e in (sim.battle_log as Array):
			var m:=String((e as Dictionary).get("m",""))
			if m.begins_with("你 ") and m.find("打出")>=0: cnt[0]+=1
			if m.begins_with("AI ") and m.find("打出")>=0: cnt[1]+=1
			if m.begins_with("你 ") and m.find("移动")>=0: cnt[2]+=1
			if m.begins_with("AI ") and m.find("移动")>=0: cnt[3]+=1
			if m.find("施放")>=0 and m.begins_with("你 "): cnt[4]+=1
			if m.find("施放")>=0 and m.begins_with("AI "): cnt[5]+=1
			if m.find("星界灵鹭")>=0: bird+=1
			if m.find("中娅沙漏")>=0 or m.find("纳什男爵")>=0 or m.find("轻灵之靴")>=0: keyhits+=1
		for s2 in range(2):
			for cid in (sim.ps[s2]["trash"] as Array):
				if (sim.cards.get(String(cid), {}).get("types", []) as Array).has("Spell"):
					spells[s2]+=1
		print("局%d winner=%d %d:%d | 刀锋 打出%d 移动%d 施放%d 手牌剩%d | 对手 打出%d 移动%d 施放%d 手牌剩%d | 大鸟出现%d" % [
			gi,int(sim.winner),int(sim.ps[0]["score"]),int(sim.ps[1]["score"]),
			cnt[0],cnt[2],cnt[4],(sim.ps[0]["hand"] as Array).size(),
			cnt[1],cnt[3],cnt[5],(sim.ps[1]["hand"] as Array).size(),bird])
		print("   弃牌堆法术 刀锋%d 对手%d · 关键牌出现%d · 结束法力 刀锋%d 对手%d" % [spells[0],spells[1],keyhits,int(sim.ready_runes(0)),int(sim.ready_runes(1))])
	quit(0)
