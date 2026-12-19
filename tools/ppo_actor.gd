extends SceneTree
## PPO rollout actor：无头跑对局，主阶段决策走 Python 推理服务（TCP 长连接）。
##
##   godot --headless --path . --script res://tools/ppo_actor.gd -- \
##     --host=127.0.0.1 --port=5560 --a=虚空之女 --b=腕豪 --games=20 \
##     --seed=900000 --opp=policy|normal|easy --policy-side=both|0|1 \
##     [--pending=0] [--pay-plan=0] [--format=normal|wild]
##
## 决策覆盖（P0，2026-11-23）：主阶段 + 响应窗 / 有 options 的选目标 /
## 可选费用 / 弃 1 张 / 看顶 + 备牌计划 + 开局调度。
## --pending=0 退回只接管主阶段的旧口径（备牌/调度也回落启发式）。
##
## 协议（小端、定长帧，详见 tools/ppo_server.py）：
##   HELLO  16B  magic(4) type=0 pad(3) version(4) pad(4)
##   START  24B  magic(4) type=3 pad(3) game_id(4) seed(i64) policy_sides(u8) pad(3)
##   DECIDE 16 + obs(f32) + opt_count(u32) + opts(f32) + opt_mask(u8)
##           global 维数取 DecisionInterface.GLOBAL_DIM（当前 743：基础 + 卡组身份 + v2 公开信息 + v3 公共知识）
##   REPLY  16B  magic(4) type=2 pad(1) action(u16) logprob(f32) value(f32)
##   END    24B  magic(4) type=3 pad(3) game_id(4) winner(i8) pad(1) score0(i16) score1(i16) pad(6)
##   AMEND  16B  magic(4) type=5 side(u8) action(u16) game_id(4) step(u32)
##           （引擎守卫改写策略动作后，把实际执行的下标同步给 server；无回复）
##
## 参数用 OS.get_cmdline_user_args()（`--` 之后的部分）。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BCPOLICY := preload("res://scripts/BCPolicy.gd")

const MAGIC := 0x31505053            # "SPP1"
const HELLO_SIZE := 16
const START_SIZE := 24
const REPLY_SIZE := 16
const END_SIZE := 24
const HEADER_SIZE := 16
const GLOBAL_FLOATS := DI.GLOBAL_DIM
## schema 2：卡面 40 维（24 语义 + 16 哈希桶）→ 单位 46、战场 48、盘面 3×1024。
const HAND_FLOATS := 12 * 40
const BOARD_FLOATS := 3 * (48 + 2 * 8 * 46 + 6 * 40)
## schema 2：动作维 18 + 卡面 40 = 58（原 42）。
const HISTORY_FLOATS := 8 * 58
const OPT_FLOATS := 32 * 58
const DECIDE_SIZE := HEADER_SIZE \
	+ GLOBAL_FLOATS * 4 + HAND_FLOATS * 4 + 12 \
	+ BOARD_FLOATS * 4 + 3 * 23 \
	+ HISTORY_FLOATS * 4 + 4 + OPT_FLOATS * 4 + 32

var args: Dictionary = {}
var peer := StreamPeerTCP.new()
var game_id: int = 0
var step: int = 0
var policy_side_mode: String = "both"   # both | 0 | 1
var opp_strength: String = "policy"
var pending_policy: bool = true         # 策略是否接管响应窗/待决（--pending=0 关闭）
var conn_ok: bool = true


## 与服务端通信中断 → 立即终止本进程，绝不允许静默回退到本地 AI。
## 2026-11-25 事故：live 树把协议魔数/schema 改了，快照 server 对 6 个 actor
## 全部回 "bad magic"，actor 却各自用本地 BC 继续打满 2500 局 —— 15 分钟算力
## 换不来一条 update，看门狗只能从「日志不增长」侧面判断，白烧一个 wave。
func _fail(msg: String) -> void:
	conn_ok = false
	printerr("PPO actor 通信中断，终止本波：%s" % msg)
	quit(2)
var policy_us: int = 0
var policy_n: int = 0
var pending_decision_count: int = 0
# 策略动作被引擎守卫改写时，用 AMEND 帧把「实际执行的动作」同步给服务端，
# 避免 PPO 用未执行的动作和 logp 更新（off-policy）。
var amend_sent: int = 0
var amend_miss: int = 0
var drop_sent: int = 0
var _last_acts: Array = []
var _last_idx: int = -1
var _last_side: int = -1
var _last_step: int = -1
var _last_valid: bool = false
var dbg_n: int = 0
var pdbg: int = 0


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _arg("a", ""))
	var db: Dictionary = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("PPO actor 找不到卡组 a=%s b=%s" % [_arg("a", ""), _arg("b", "")])
		quit(2)
		return
	opp_strength = _arg("opp", "normal")
	policy_side_mode = _arg("policy-side", "both")
	pending_policy = _arg("pending", "1") != "0"
	if not _connect():
		quit(2)
		return
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), _arg("format", "wild"))
	var games := maxi(1, int(_arg("games", "1")))
	var seed0 := int(_arg("seed", "900000"))
	var first_mode := _arg("first", "alt")
	var wins := [0, 0]
	var draws := 0
	var total_decisions := 0
	for gi in range(games):
		var first := gi % 2 if first_mode == "alt" else (int(first_mode) & 1)
		var r := _run_one(bundle, da, db, seed0 + gi, first)
		var w := int(r["winner"])
		if w == 0 or w == 1:
			wins[w] += 1
		else:
			draws += 1
		total_decisions += int(r["decisions"])
		send_end(seed0 + gi, w, r["score0"], r["score1"])
		# 每 100 局打一行进度：wave 日志不再只在结束时才有内容，
		# 监控端能看到慢 actor 的局数（wave_1_3.log 这类久久不动的文件）。
		if (gi + 1) % 100 == 0 or gi + 1 == games:
			print("PPO_ACTOR progress a=%s b=%s games=%d/%d wins=%d:%d" % [
				String(da.get("name", "")), String(db.get("name", "")),
				gi + 1, games, wins[0], wins[1]])
	print("PPO_ACTOR done a=%s b=%s games=%d wins=%d:%d draws=%d avg_decisions=%.1f policy_ms=%.2f amend=%d amend_miss=%d" % [
		String(da.get("name", "")), String(db.get("name", "")), games,
		wins[0], wins[1], draws,
		float(total_decisions) / float(maxi(1, games)),
		float(policy_us) / 1000.0 / float(maxi(1, policy_n)),
		amend_sent, amend_miss])
	peer.disconnect_from_host()
	quit(0)


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _connect() -> bool:
	var host := _arg("host", "127.0.0.1")
	var port := int(_arg("port", "5560"))
	if peer.connect_to_host(host, port) != OK:
		printerr("PPO actor 连接失败 ", host, ":", port)
		return false
	var guard := 0
	while guard < 500:
		guard += 1
		peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTING:
			printerr("PPO actor 连接未建立")
			return false
		OS.delay_msec(10)
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		printerr("PPO actor 连接超时")
		return false
	# Windows 上必须在连接建立后设置，否则 winsock 报「Unable to set TCP no delay」。
	peer.set_no_delay(true)
	var b := PackedByteArray()
	b.resize(HELLO_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 0)
	b.encode_u32(8, 1)
	peer.put_data(b)
	return true


func _run_one(bundle: Dictionary, da: Dictionary, db: Dictionary,
		seed_v: int, first: int) -> Dictionary:
	var fmt := _arg("format", "wild")
	var custom := {
		"mode": "AI", "format": fmt, "ai_strength": opp_strength,
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
		"first_side": first,
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(bundle, seed_v, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.stalemate_limit = int(_arg("stalemate", "20"))
	sim.force_attack_after = int(_arg("force-attack", "8"))
	# 支付方案决策占每局约 15 个待决；--pay-plan=0 可换回吞吐（默认开启覆盖）。
	sim.policy_pay_plan = _arg("pay-plan", "1") != "0"
	var psides := _policy_sides()
	game_id = seed_v
	send_start(seed_v, psides, first)
	# 信念特征：服务端需要双方完整卡组；每局发一次（不参与 DECIDE 定长帧）。
	send_decks(da.get("deck", []) as Array, db.get("deck", []) as Array)
	step = 0
	# 钩子必须在 new_game 之前挂好：备牌/调度发生在 new_game 内部。
	sim.external_policy = Callable(self, "_policy_decide")
	sim.external_pending_policy = Callable(self, "_policy_pending")
	sim.external_mulligan_policy = Callable(self, "_policy_mulligan")
	sim.external_sideboard_policy = Callable(self, "_policy_sideboard")
	# 人类专属决策点（触发排序/中娅/待命费用/歌姬减费）也交给策略侧。
	# 只有 --pending=1 才挂：--pending=0 是文档承诺的「只接管主阶段」旧口径，
	# 挂了会让新待决（尤其支付方案）挂起后没人收口，整局空转作废。
	# --new-pending=0：Phase 1 只用旧待决集；=1 才启用新决策点。
	if pending_policy and _arg("new-pending", "1") != "0":
		sim.external_pending_sides = psides.duplicate()
	sim.new_game(true)
	pending_decision_count = 0
	var decisions := 0
	var guard := 0
	var guard_limit := 5000
	var pg_env := OS.get_environment("PPO_GUARD")
	if pg_env != "":
		guard_limit = int(pg_env)
	var recent: Array = []
	while int(sim.winner) == -1 and guard < guard_limit:
		guard += 1
		# 待决决策（P0）：响应窗 / 选目标 / 可选费用 / 弃牌 / 看顶等，
		# 与主阶段共用同一个观测 + 32 槽动作头。无选项时回落到启发式。
		var pa := int(sim.pending_actor())
		if pa >= 0:
			var handled := false
			if pending_policy and pa in psides:
				var opt: Dictionary = DI.options(sim, pa)
				if int(opt["count"]) > 0:
					var pidx := request_action(sim, pa, opt)
					decisions += 1
					handled = DI.apply(sim, pa, pidx) != "invalid"
			if not handled:
				if not sim.pending_counter.is_empty():
					sim._ai_cycle_decide(pa)
				else:
					sim._auto_resolve_pending()
			continue
		# 仍有不可枚举待决（无 options 的选目标 / 待攻击收尾）→ 启发式收尾。
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty() \
				or not sim.pending_attack.is_empty() or not sim.pending_counter.is_empty() \
				or not sim.pending_repeat_exec.is_empty() \
				or not sim.pending_trash_replay.is_empty() \
				or not sim.pending_alt_play.is_empty() \
				or not sim.pending_blade_ready.is_empty() \
				or not sim.pending_wrist_choice.is_empty() \
				or not sim.pending_echo_repeat.is_empty():
			if not sim.pending_counter.is_empty():
				var who := int(sim.pending_counter.get("actor", int(sim.side)))
				if who >= 0:
					sim._ai_cycle_decide(who)
				else:
					sim.pending_counter = {}
			else:
				sim._auto_resolve_pending()
			continue
		var sd: int = int(sim.side)
		if String(sim.phase) == "MULLIGAN":
			sim.auto_mulligan(0)
			sim.auto_mulligan(1)
			sim.finish_mulligan()
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var a: Dictionary = sim.plan_action(sd)
		_maybe_amend(sd, a)
		decisions += 1
		recent.append("s%d:%s" % [sd, str(a)])
		if recent.size() > 12:
			recent.pop_front()
		var kind: String = sim.apply_action(a)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	if int(sim.winner) == -1:
		var us: Array = []
		for u in sim.units:
			us.append("%d:%s:s%d:%s:m%d:d%d" % [int(u["uid"]), String(u["cid"]),
				int(u["side"]), sim.loc_of(u), sim._eff_might(u), int(u.get("damage", 0))])
		printerr("PPO_ACTOR_STALL seed=%d phase=%s side=%d score=%d:%d guard=%d pa=%d pp=%s pt=%s pc=%s chain=%d peek=%s discard=%s duel=%s combat=%s pcs=%s patk=%s pdmg=%s pbat=%d" % [
			seed_v, String(sim.phase), int(sim.side),
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"]), guard,
			int(sim.pending_actor()), str(sim.pending_payment.keys()),
			String(sim.pending_target.get("kind", "")), str(sim.pending_counter.keys()),
			(sim.spell_chain as Array).size(), String(sim.pending_peek.get("stage", "")),
			str(sim.pending_discard.keys()), str(sim.duel_active),
			str(sim._combat_active), str(sim.pending_combat_showdown.keys()),
			str(sim.pending_attack.keys()), str(sim.pending_damage.keys()),
			(sim.pending_battles as Array).size()])
		printerr("  hand0=", sim.ps[0]["hand"], " hand1=", sim.ps[1]["hand"])
		printerr("  units=", us)
		printerr("  recent=", recent)
	return {"winner": int(sim.winner),
		"decisions": decisions + pending_decision_count,
		"score0": int(sim.ps[0]["score"]), "score1": int(sim.ps[1]["score"])}


## 调试日志条数上限：默认 12，BC_DEBUG_MAX 可放开（整局 parity 排查用）。
func _dbg_cap() -> int:
	var e := OS.get_environment("BC_DEBUG_MAX")
	return int(e) if e != "" else 12


func _policy_sides() -> Array:
	match policy_side_mode:
		"0":
			return [0]
		"1":
			return [1]
		_:
			return [0, 1]


## BattleSim.external_policy 回调：只有被选中的一侧走服务器，其余回落启发式。
func _policy_decide(sim: Variant, s: int) -> Dictionary:
	if not (s in _policy_sides()):
		return {}
	var t0 := Time.get_ticks_usec()
	var a := _policy_decide_impl(sim, s)
	policy_us += Time.get_ticks_usec() - t0
	policy_n += 1
	return a


func _policy_decide_impl(sim: Variant, s: int) -> Dictionary:
	# 每次主阶段决策重新置位：枚举为空 / 请求失败时不能让上一局的记录
	# 被 _maybe_amend 误当成当前决策而回头改写。
	_last_valid = false
	if not conn_ok:
		return {}
	# 只枚举一次：选项下标与最后执行的动作必须来自同一份列表。
	var opt: Dictionary = DI.options(sim, s, false)
	var acts: Array = opt["actions"]
	if acts.is_empty():
		return {}
	# 必输进攻守卫：把「我方总战力 < 敌方总战力」的送死 move 从动作掩码里去掉，
	# 训练时策略不能选它，logp/优势与实际动作保持一致（不会产生错位样本）。
	var mask: PackedByteArray = opt["mask"]
	var any_valid := false
	for i in range(mini(acts.size(), mask.size())):
		if int(mask[i]) != 0 and sim.has_method("move_is_suicidal") \
				and sim.move_is_suicidal(s, acts[i] as Dictionary):
			mask[i] = 0
		if int(mask[i]) != 0:
			any_valid = true
	if not any_valid:
		# 极端情况：所有动作都被判自杀 → 不启用守卫，避免空掩码。
		var opt2: Dictionary = DI.options(sim, s, false)
		opt = opt2
		acts = opt["actions"]
	var dstep := step
	var idx := request_action(sim, s, opt)
	if OS.get_environment("BC_DEBUG") == "1" and dbg_n < _dbg_cap():
		dbg_n += 1
		print("[SRV] s=", s, " n=", acts.size(), " idx=", idx,
			" hist=", sim.bc_history.size(), " hand=", sim.ps[s]["hand"],
			" deckn=", sim.custom_player_deck.size(), " d0=", sim.custom_player_deck.slice(0, 4),
			" mana=", sim.available_energy(s), " turn=", int(sim.turn),
			" runes=", sim.ps[s]["rune_field"],
			" act=", acts[idx] if idx >= 0 and idx < acts.size() else {})
	if idx < 0 or idx >= acts.size():
		# 服务端已经为这次 DECIDE 建了记录，但实际执行的是启发式动作。
		# 不 DROP 就会把「动作 ≠ logp」的脏样本训进策略（实测占 1.4%）。
		send_drop(s, game_id, dstep)
		_last_valid = false
		return {}
	_last_acts = acts
	_last_idx = idx
	_last_side = s
	_last_step = dstep
	_last_valid = true
	return acts[idx] as Dictionary


## 动作身份（只比较会改变局面语义的字段）。
func _akey(a: Dictionary) -> String:
	var t := String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"equip":
			return "equip|%d" % int(a.get("gu", -1))
		"empower":
			return "empower|%d|%d" % [int(a.get("uid", -1)), int(a.get("guid", -1))]
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		"ambush_flip":
			return "ambush_flip|%d" % int(a.get("idx", -1))
		_:
			return t


## 引擎守卫（ai_guard_move/end/legion）可能在服务器打分之后改写动作；
## 把最终执行的动作用 AMEND 帧同步回服务端，保证 PPO 轨迹里 action/logp 一致。
func _maybe_amend(s: int, a: Dictionary) -> void:
	if not _last_valid or s != _last_side:
		return
	if _last_idx < 0 or _last_idx >= _last_acts.size():
		return
	var raw: Dictionary = _last_acts[_last_idx] as Dictionary
	if _akey(raw) == _akey(a):
		return
	var ni := -1
	for i in range(_last_acts.size()):
		if _akey(_last_acts[i] as Dictionary) == _akey(a):
			ni = i
			break
	if ni < 0:
		# 守卫改出的动作不在选项集里（极少见）：无法 amend，直接让服务端作废这条轨迹。
		# 旧版只计数、记录照旧进梯度，是「action 与 logp 错位」的主要来源。
		amend_miss += 1
		send_drop(s, game_id, _last_step)
		return
	if ni == _last_idx:
		return
	send_amend(s, game_id, _last_step, ni)
	amend_sent += 1


## DROP：16B 定长帧，告诉服务端「这条轨迹作废，别拿去训练」。
## 出现在两种情形：① 服务端给了非法下标、实际执行的是启发式动作；
## ② 引擎守卫改出的动作不在选项集里、无法用 AMEND 对齐 logp。
func send_drop(s: int, gid: int, step_v: int) -> void:
	if not conn_ok:
		return
	var b := PackedByteArray()
	b.resize(HEADER_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 6)                 # type=6 DROP
	b.encode_u8(5, s)
	b.encode_u16(6, 0)
	b.encode_u32(8, gid)
	b.encode_u32(12, step_v)
	peer.put_data(b)
	drop_sent += 1


## AMEND：16B 定长帧，告诉服务端「上一条决策实际执行的是第 action 项」。
func send_amend(s: int, gid: int, step_v: int, action: int) -> void:
	var b := PackedByteArray()
	b.resize(HEADER_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 5)                 # type=5 AMEND
	b.encode_u8(5, s)
	b.encode_u16(6, action)
	b.encode_u32(8, gid)
	b.encode_u32(12, step_v)
	peer.put_data(b)


## BattleSim.external_pending_policy 回调：响应窗 / 待选目标 / 可选费用 / 弃牌 / 看顶。
## 返回 true = 已处理；false = 引擎回落启发式。
func _policy_pending(sim: Variant, s: int) -> bool:
	if not conn_ok or not pending_policy or not (s in _policy_sides()):
		return false
	# 必须真的有待决：_ai_cycle_decide 开响应窗之前会先问一次钩子，
	# 此时 pending_actor()=-1；若放行，DI.options(allow_pending=true) 会回落到
	# 主阶段动作，把 end/move 当成响应结算（2026-11-26 游戏内 23% 的根因）。
	if int(sim.pending_actor()) != s:
		return false
	# allow_pending=true：待决时必须发待决选项，不能发主阶段动作（下标对不上）。
	var opt: Dictionary = DI.options(sim, s, true)
	if int(opt["count"]) <= 0:
		return false
	var pstep := step
	var idx := request_action(sim, s, opt)
	# 待决守卫（回响 / 多段伤害补刀）与游戏内 BCPolicy 共用同一份实现；
	# 改写后的下标必须 AMEND 回服务端，否则训练样本的 action/logp 会错位。
	if idx >= 0:
		var fidx: int = int(BCPOLICY.guard_pending_index(sim, s, opt, idx))
		if fidx != idx and fidx >= 0 and fidx < int(opt["count"]):
			send_amend(s, game_id, pstep, fidx)
			amend_sent += 1
			idx = fidx
	if OS.get_environment("BC_DEBUG") == "1" and pdbg < _dbg_cap():
		pdbg += 1
		print("[SRV_P] s=", s, " pa=", int(sim.pending_actor()),
			" n=", int(opt["count"]), " idx=", idx,
			" act=", (opt["actions"] as Array)[idx] if idx >= 0 and idx < (opt["actions"] as Array).size() else {})
	if idx < 0:
		return false
	if DI.apply(sim, s, idx) == "invalid":
		return false
	pending_decision_count += 1
	return true


## BattleSim.external_sideboard_policy 回调：发牌前选一套换备计划。
func _policy_sideboard(sim: Variant, s: int) -> bool:
	if not conn_ok or not pending_policy or not (s in _policy_sides()):
		return false
	var opt: Dictionary = DI.options(sim, s)
	if int(opt["count"]) <= 0:
		return false
	var idx := request_action(sim, s, opt)
	if idx < 0:
		return false
	if not sim.sideboard_apply(s, idx):
		return false
	pending_decision_count += 1
	return true


## BattleSim.external_mulligan_policy 回调：开局调度（换 0/1/2 张）。
func _policy_mulligan(sim: Variant, s: int) -> bool:
	if not conn_ok or not pending_policy or not (s in _policy_sides()):
		return false
	var opt: Dictionary = DI.mulligan_options(sim, s)
	if int(opt["count"]) <= 0:
		return false
	var pstep := step
	var idx := request_action(sim, s, opt)
	if idx < 0:
		return false
	# 与游戏内 BCPolicy 共用调度守卫；改写后 AMEND 回服务端。
	var fidx: int = int(BCPOLICY.guard_mulligan_index(sim, s, opt, idx))
	if fidx != idx and fidx >= 0 and fidx < int(opt["count"]):
		send_amend(s, game_id, pstep, fidx)
		amend_sent += 1
		idx = fidx
	if DI.mulligan_apply(sim, s, idx) == "invalid":
		return false
	pending_decision_count += 1
	return true


func request_action(sim: Variant, s: int, opt: Dictionary) -> int:
	var obs: Dictionary = DI.observe(sim, s, sim.bc_history)
	var b := PackedByteArray()
	b.resize(HEADER_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 1)                 # type=1 DECIDE
	b.encode_u8(5, s)
	b.encode_u32(8, game_id)
	b.encode_u32(12, step)
	b.append_array((obs["global"] as PackedFloat32Array).to_byte_array())
	b.append_array((obs["hand"] as PackedFloat32Array).to_byte_array())
	b.append_array(obs["hand_mask"] as PackedByteArray)
	b.append_array((obs["board"] as PackedFloat32Array).to_byte_array())
	b.append_array(obs["board_mask"] as PackedByteArray)
	b.append_array((obs["history"] as PackedFloat32Array).to_byte_array())
	var count := PackedByteArray()
	count.resize(4)
	count.encode_u32(0, int(opt["count"]))
	b.append_array(count)
	b.append_array((opt["features"] as PackedFloat32Array).to_byte_array())
	b.append_array(opt["mask"] as PackedByteArray)
	if b.size() != DECIDE_SIZE:
		printerr("PPO actor 帧长错误 %d != %d" % [b.size(), DECIDE_SIZE])
		_fail("帧长不符")
		return -1
	if OS.get_environment("AI_HANG_DEBUG") == "1":
		print("[REQ] s=", s, " step=", step, " n=", int(opt["count"]),
			" pa=", int(sim.pending_actor()),
			" pc=", sim.pending_counter.keys(),
			" chain=", (sim.spell_chain as Array).size(),
			" duel=", sim.duel_active, " combat=", sim._combat_active)
	peer.put_data(b)
	var r := _recv_exact(REPLY_SIZE)
	if OS.get_environment("AI_HANG_DEBUG") == "1":
		print("[REP] step=", step, " size=", r.size())
	if r.size() != REPLY_SIZE:
		_fail("读取回复失败（服务端可能已断开/协议不匹配）")
		return -1
	if r.decode_u32(0) != MAGIC or r.decode_u8(4) != 2:
		printerr("PPO actor 收到坏帧")
		_fail("回复帧魔数/类型不符（协议版本不一致）")
		return -1
	step += 1
	return int(r.decode_u16(6))


func _recv_exact(n: int) -> PackedByteArray:
	var buf := PackedByteArray()
	var t0 := Time.get_ticks_usec()
	while buf.size() < n:
		# 不要用 OS.delay_usec：Windows 调度量子约 15.6ms，会把每次决策拖慢
		# 一个数量级（实测 15ms/决策）。本地回环数据 1ms 内必到，忙等即可。
		# PPO 更新期间服务端会短暂阻塞（CPU 小模型几十秒），超时要给足。
		if Time.get_ticks_usec() - t0 > 180000000:
			printerr("PPO actor 读取超时")
			return PackedByteArray()
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return PackedByteArray()
		var avail := peer.get_available_bytes()
		if avail <= 0:
			continue
		var want := mini(avail, n - buf.size())
		var res: Array = peer.get_partial_data(want)
		if int(res[0]) != OK:
			return PackedByteArray()
		buf.append_array(res[1] as PackedByteArray)
	return buf


func send_start(seed_v: int, psides: Array, first_side: int) -> void:
	var b := PackedByteArray()
	b.resize(START_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 3)
	b.encode_u32(8, seed_v)
	b.encode_s64(12, seed_v)
	b.encode_u8(20, (1 if 0 in psides else 0) | (2 if 1 in psides else 0))
	# byte 21：先手座位（1=side0 先手，2=side1 先手，0=未知/旧 actor）。
	# 服务端用它把轨迹按「先/后手」分组做优势归一化，后手短板不再被先手样本吞掉。
	b.encode_u8(21, (int(first_side) & 1) + 1)
	peer.put_data(b)


## DECKS（type=7）：把双方完整卡组一次性发给服务端，供信念特征计算。
## 帧：16B 头（u32 长度在 8），后接 JSON [deck0, deck1]。每局发一次。
func send_decks(d0: Array, d1: Array) -> void:
	var payload := JSON.stringify([d0, d1]).to_utf8_buffer()
	var b := PackedByteArray()
	b.resize(HEADER_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 7)
	b.encode_u32(8, payload.size())
	b.append_array(payload)
	peer.put_data(b)


func send_end(seed_v: int, winner: int, score0: int, score1: int) -> void:
	var b := PackedByteArray()
	b.resize(END_SIZE)
	b.encode_u32(0, MAGIC)
	b.encode_u8(4, 4)
	b.encode_u32(8, seed_v)
	b.encode_s8(12, winner)
	b.encode_s16(14, score0)
	b.encode_s16(16, score1)
	peer.put_data(b)