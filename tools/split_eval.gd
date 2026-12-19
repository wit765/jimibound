extends SceneTree
## 分裂推演：在同一个决策点，把对局按候选动作分裂成多局（同种子），
## 各自继续打完，用胜负统计每个选择的胜率。
##
## godot --headless --path . --script res://tools/split_eval.gd -- \
##   --a=虚空之女 --b=腕豪 --side=1 --at=12 --top=3 --rollouts=10 --seed=100
##
## 口径：
##   · 每个 seed 下，先按正常 AI 打到第 at 个决策（side 指定哪一方）；
##   · 在该点枚举候选动作（最多 top 个），每条候选独立重放到终局；
##   · 同一条候选在多个 seed 上重复，得到胜率；种子相同保证「同局面」。
## 纯 CPU 运算，不调用本地大模型，不占用显存。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const LlmPilot := preload("res://scripts/LlmPilot.gd")

var args: Dictionary = {}
var last_sim: Variant = null
var bundle: Dictionary
var da: Dictionary
var db: Dictionary


func _arg(n: String, d: String) -> String:
	return String(args.get(n, d))


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	da = _find(recs, _arg("a", ""))
	db = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("SPLIT 找不到卡组")
		quit(2)
		return
	bundle = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), "wild")
	var side := int(_arg("side", "1"))
	var at := int(_arg("at", "10"))
	var top := maxi(2, int(_arg("top", "3")))
	var roll := maxi(1, int(_arg("rollouts", "10")))
	var seed0 := int(_arg("seed", "100"))
	var wins := {}
	var descs := {}
	var scores := {}
	var seen := 0
	for ri in range(roll):
		var sd := seed0 + ri
		var cands := _candidates(sd, side, at)
		if cands.is_empty():
			continue
		seen += 1
		var k := mini(top, cands.size())
		for i in range(k):
			var a: Dictionary = cands[i]
			var key := i
			descs[key] = LlmPilot.describe(last_sim, side, a)
			var r := _replay(sd, side, at, a)
			if int(r["winner"]) == side:
				wins[key] = int(wins.get(key, 0)) + 1
			scores[key] = float(scores.get(key, 0.0)) + float(r["diff"])
	print("SPLIT a=%s b=%s side=%d at=%d seeds=%d" % [
		String(da.get("name", "")), String(db.get("name", "")), side, at, seen])
	if seen == 0:
		print("  （没有跑到目标决策点，试试更小的 --at）")
		quit(0)
		return
	var keys: Array = wins.keys()
	for k in descs.keys():
		if not keys.has(k):
			keys.append(k)
	keys.sort()
	for k in keys:
		var w := int(wins.get(k, 0))
		var avg := float(scores.get(k, 0.0)) / float(seen)
		print("  [%d] 胜率 %.0f%%（%d/%d）· 平均分差 %+.1f · %s" % [
			int(k), 100.0 * float(w) / float(seen), w, seen, avg, String(descs.get(k, ""))])
	quit(0)


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _mk(seed_v: int) -> Variant:
	var custom := {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
	}
	var sim: Variant = SIM.new(bundle, seed_v, custom)
	sim.new_game(true)
	return sim


## 打到目标决策点，返回该点的候选动作。
func _candidates(seed_v: int, side: int, at: int) -> Array:
	var sim: Variant = _mk(seed_v)
	var n := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		var sd: int = int(sim.side)
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		if sd == side:
			if n == at:
				last_sim = sim
				return sim.enumerate_actions(sd)
			n += 1
		var a: Dictionary = sim.plan_action(sd)
		var kind: String = sim.apply_action(a)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	return []


## 同种子重放：目标决策点强制走 branch，其余走 plan_action。
func _replay(seed_v: int, side: int, at: int, branch: Dictionary) -> Dictionary:
	var sim: Variant = _mk(seed_v)
	var n := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		var sd: int = int(sim.side)
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var a: Dictionary
		if sd == side and n == at:
			a = branch
		else:
			a = sim.plan_action(sd)
		var kind: String = sim.apply_action(a)
		if sd == side:
			n += 1
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	var w := int(sim.winner)
	var diff := int(sim.ps[side]["score"]) - int(sim.ps[1 - side]["score"])
	return {"winner": w, "diff": diff}