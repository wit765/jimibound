extends "res://tests/EffectTestBase.gd"
## 回归 2026-12-08：
##  A) 牺牲 unl-173-219 [反应] 强制额外费用：人类响应窗弹选友军，选谁摧毁谁、真扣费。
##  B) 换备英雄槽：hero_candidates 只给同名英雄，切换后 sim.hero_side 同步。
## godot --headless --path . --script res://tests/verify_sacrifice_hero_20261208.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func mkunit(sim: Variant, cid: String, side: int, might: int, uid: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": uid, "cid": cid, "side": side,
		"col": 3, "row": 2, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.units.append(u)
	return u

func new_sim() -> Variant:
	var bundle: Dictionary = CardDB.bundle()
	var sim := SIM.new(bundle, 12345, {})
	sim.ui_reactions = true
	sim.new_game()
	sim.phase = "MAIN"
	return sim

func run() -> void:
	var bundle: Dictionary = CardDB.bundle()

	# ---- A1: 强制额外费用候选口径（≥5[S] 友军） ----
	var sim: Variant = new_sim()
	var u5: Dictionary = mkunit(sim, "rad-020-167", 0, 5, 9001)
	var u7: Dictionary = mkunit(sim, "rad-020a-167", 0, 7, 9002)
	var u3: Dictionary = mkunit(sim, "sfd-048-221", 0, 3, 9003)
	var foe: Dictionary = mkunit(sim, "rad-020-167", 1, 9, 9004)
	var spec: Dictionary = {"destroy_friendly": 1, "destroy_friendly_min_might": 5}
	var cands: Array = sim._extra_cost_destroy_candidates(0, spec)
	var cids: Array = []
	for u in cands:
		cids.append(int(u["uid"]))
	check(cids.has(9001) and cids.has(9002), "A1 ≥5[S]友军进候选")
	check(not cids.has(9003) and not cids.has(9004), "A1 3[S]与敌都不进候选")
	check(sim.extra_cost_affordable(0, spec), "A1 强制费用判定可支付")

	# ---- A2: pay_extra_cost 用 destroy_uid 精确摧毁所选单位 ----
	var before: int = sim.units.size()
	var payspec: Dictionary = (spec as Dictionary).duplicate(true)
	payspec["destroy_uid"] = 9002
	sim.pay_extra_cost(0, payspec)
	check(sim.unit_by_id(9002).is_empty(), "A2 所选 u7 被摧毁")
	check(not sim.unit_by_id(9001).is_empty(), "A2 未选 u5 仍在场")
	check(sim.units.size() == before - 1, "A2 只死一个")
	check(int(sim.extra_cost_destroyed_cost.get("energy", -1)) >= 0, "A2 摧毁费用入 play_extra 口径")

	# ---- A3: 反应路径 ec_r_ai 口径（人类侧非 AI → false，否则会自动付绕过选择） ----
	check(sim.ui_reactions and not sim._ai_side_of(0), "A3 测试前提：side0 为人类响应方")
	var ec_r: Dictionary = sim.all_kw_of("unl-173-219").get("extra_cost", {})
	check(int(ec_r.get("destroy_friendly", 0)) == 1, "A3 牺牲牌带强制摧毁费用")
	check(not bool(ec_r.get("optional", false)), "A3 牺牲费用非可选 → 走新增选择分支")

	# ---- B1: 铁男同名英雄候选（黄 rad-020 ↔ 红 rad-020a ↔ rad-137 / 137a） ----
	# 铁铠冥魂传奇 rad-170-167（seed_decks 里黄/红铁男卡组的传奇）
	var lid: String = "rad-170-167"
	var hs: Array = DeckStore.hero_candidates(bundle, lid)
	var hids: Array = []
	for h in hs:
		hids.append(String((h as Dictionary).get("id", "")))
	check(hids.size() >= 2, "B1 铁男有多个同名英雄候选（实际 %d）" % hids.size())
	check(hids.has("rad-020-167") and hids.has("rad-020a-167"),
		"B1 黄铁男/红铁男都在同名候选里: %s" % str(hids))
	for h in hs:
		check(DeckStore.hero_is_legal(bundle, String((h as Dictionary).get("id", "")), lid),
			"B1 候选合法 %s" % String((h as Dictionary).get("id", "")))

	# ---- B2: 切换英雄后 sim.hero_side 同步 ----
	var sim2: Variant = new_sim()
	var newhero: Dictionary = DeckStore.full_card_by_id(bundle, "rad-020a-167")
	check(not newhero.is_empty(), "B2 红铁男 full_card 可取")
	if newhero.is_empty():
		newhero = {"id": "rad-020a-167", "name": "莫德凯撒"}
	sim2.hero_side[0] = newhero
	check(String(sim2.hero_for_side(0).get("id", "")) == "rad-020a-167",
		"B2 hero_for_side 反映换后的英雄")
	var hbr: String = sim2.hero_block_reason(0)
	# 法力不足是正常资源状态；只允许这种或空串，不允许「数据缺失 / 未配置」
	check(hbr == "" or hbr.find("法力") >= 0 or hbr.find("符能") >= 0,
		"B2 换后英雄数据完整（无数据缺失）: %s" % hbr)

	# ---- A4: 端到端——响应窗打出牺牲 → 弹选择 → 选 u7 → 精确摧毁 u7、u5 留存 ----
	var sim3: Variant = new_sim()
	sim3.mana_pool[0] = 6   # 牺牲需 1 法力，给足走通响应流程
	var a5: Dictionary = mkunit(sim3, "rad-020-167", 0, 5, 9101)
	var a7: Dictionary = mkunit(sim3, "rad-020a-167", 0, 7, 9102)
	var hand3: Array = sim3.ps[0]["hand"]
	hand3.append("unl-173-219")
	var hi3: int = hand3.size() - 1
	# 构造响应窗（phase=closed，actor/priority = side0）
	sim3.pending_counter = {"actor": 0, "phase": "closed", "side": 0}
	sim3.priority_side = 0
	sim3._react_extra_decision = {}
	var ok3: bool = sim3.cycle_react(0, hi3)
	check(ok3, "A4 cycle_react 返回 true（已进入选择流程）")
	var pt3: Dictionary = sim3.pending_target
	check(String(pt3.get("kind", "")) == "choice", "A4 弹的是 choice 选择窗")
	check(String(pt3.get("title", "")).find("牺牲") >= 0 or
		String(pt3.get("title", "")).find("摧毁") >= 0, "A4 标题提示摧毁友军: %s" % String(pt3.get("title","")))
	var acts3: Array = pt3.get("option_actions", [])
	var pick_act: Dictionary = {}
	for ac in acts3:
		if String((ac as Dictionary).get("type","")) == "extra_cost_destroy_pick" \
				and int((ac as Dictionary).get("uid",-1)) == 9102:
			pick_act = ac
			break
	check(not pick_act.is_empty(), "A4 选 u7 的 action 存在（证明 UI 能选中红铁男）")
	if not pick_act.is_empty():
		# 走真实分派：resolve_target_index 会从 option_actions 找 idx 并调 _resolve_choice_action
		var idx3: int = acts3.find(pick_act)
		sim3.resolve_target_index(0, idx3)
		check(sim3.unit_by_id(9102).is_empty(), "A4 端到端：所选 u7 被摧毁")
		check(not sim3.unit_by_id(9101).is_empty(), "A4 端到端：未选 u5 存活")
		check(not hand3.has("unl-173-219"), "A4 端到端：牺牲牌已离手")

	print("SAC_HERO: pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL ", f)
	quit()
