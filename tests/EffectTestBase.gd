extends SceneTree
## 效果测试基类（2026-12-09；2026-12-09 补充新测试模板约定）。
##
## ===== 新测试模板（必须照此写）=====
##   extends "res://tests/EffectTestBase.gd"
##
##   func run() -> void:
##       var sim := et_mk()                       # 空场对局（MAIN / 玩家 0）
##       et_add_unit(sim, "ogn-001-298", 0, 0, sim.DEPLOY[0])
##       check(true, "可读断言说明")
##       finish("verify_xxx")                     # 打印 pass/fails 并按结果 quit
##
## 约定：
##   · 只实现 run()；不要写 _init()、不要自己 quit()，基类统一生命周期。
##   · 不要重复声明 passc / fails / check / finish，直接用基类。
##   · 构造工具统一 et_ 前缀：et_mk / et_add_unit / et_add_dummy /
##     et_add_gear / et_last_token；避免与测试自带的同名函数冲突。
##   · 基类常量用 ET_SIM / ET_CARDDB / ET_DECK_STORE。
##   · 文件名 `tests/verify_<主题>.gd`；快速必跑项再加到 tests/core.txt
##     （一行一个名字，不带 tests/ 前缀和 .gd）。
##   · 跑单个：`bash tools/run_effect_tests.sh verify_xxx`
##     跑核心：`bash tools/run_effect_tests.sh`
##     跑全量：`bash tools/run_effect_tests.sh --all`
##
## 存量 verify_*.gd 已迁移到本基类（2026-12-09）：保留各自的 mk/add_unit，
## 共用 check/passc/fails/生命周期。5 个刻意不迁移的例外见
## reports/effect_test_migration_20261209.md。

const ET_SIM := preload("res://scripts/BattleSim.gd")
const ET_CARDDB := preload("res://scripts/CardDB.gd")
const ET_DECK_STORE := preload("res://scripts/DeckStore.gd")

var passc: int = 0
var fails: Array = []


func _init() -> void:
	run()


## 子类必须实现。
func run() -> void:
	push_error("EffectTestBase: 子类必须实现 run()")
	quit(1)


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


## 测试用空场对局（MAIN / 玩家 0 / 无交互）。
func et_mk(mode: String = "hotseat") -> Variant:
	var s: Variant = ET_SIM.new(ET_DECK_STORE.legend_bundle(
		ET_CARDDB.bundle_of("OGN"), "", "", "wild"), 424242)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = mode
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	s.ui_reactions = false
	return s


func et_add_unit(sim: Variant, cid: String, side: int, col: int, row: int,
		exhausted: bool = false) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": exhausted, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


## 不带卡 id 的测试随从（in-play 指示物）。
func et_add_dummy(sim: Variant, side: int, col: int, row: int, might: int,
		tags: Array = []) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": "", "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": true,
		"card": {"might": might, "energy": 0, "move": 1, "tags": tags,
			"types": ["Unit"], "domains": ["calm"], "name": "测试随从"},
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


## 在装备区放一件测试装备。
func et_add_gear(sim: Variant, cid: String, side: int = 0) -> Dictionary:
	var g: Dictionary = {
		"uid": sim.gear_uid_seq, "cid": cid, "side": side, "host_uid": -1,
		"empowered": 0, "exhausted": false, "card": sim.cards.get(cid, {}),
	}
	sim.gear_uid_seq += 1
	(sim.gear[side] as Array).append(g)
	return g


func et_last_token(sim: Variant) -> Dictionary:
	for i in range(sim.units.size() - 1, -1, -1):
		if bool((sim.units[i] as Dictionary).get("is_token", false)):
			return sim.units[i]
	return {}


## 打印并退出。退出码 0 = 全过。
func finish(test_name: String) -> void:
	for f in fails:
		print("FAIL ", f)
	print("%s pass=%d fails=%d" % [test_name, passc, fails.size()])
	quit(0 if fails.is_empty() else 1)