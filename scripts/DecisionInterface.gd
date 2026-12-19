extends RefCounted
## 统一决策接口（训练就绪层，2026-11-20）
##
## 把 BattleSim 的嵌套决策摊平成：
##   observe()  → 固定形状的观测（卡牌属性向量，不是 ID one-hot；隐藏信息已遮蔽）
##   options()  → 合法选项列表 + 0/1 掩码 + 每个选项的特征向量
##   apply()    → 按选项下标执行动作（RL / BC / 搜索共用）
##   snapshot() / restore() / clone() / fork() → 确定性复制与分叉
##
## 当前 schema = 2。所有长度都是常量，消费端可直接 reshape。
## 观测里绝不包含对手手牌/牌库顺序；对手只有数量与公开区信息。
## v3 例外：只有该侧实际「展示手牌」看到过的牌（BattleSim.known_hand）会进入观测。
##
## schema 2（2026-11-25）：卡面向量 24 → 40 维，追加 16 个「特征哈希桶」。
## 起因：24 维里只有 8 个效果桶（16..23），且只映射了 254 种 op 里的 21 种，
## 大量卡的效果写成布尔标志键（`{"on_attack_damage_self_might": true}`）或只有
## `kw` 关键词，两种写法都读不到 → 1042 张规则唯一卡里 902 张（87%）效果位全零，
## 实战卡组池 21% 的牌彼此向量完全相同（「控潮者/旅行商人/祸心陌客/伊芙琳」四张逐位相同）。
## 修法：把 kw + 布尔标志键 + op 名 + op 数值全部当 token 哈希进 16 个计数桶。
## 实测（tests/diag_hash_dims.gd）：全卡池有害碰撞 51% → 6.8%，卡组池 21% → 1.4%。
## schema 2 与 schema 1 权重不兼容（CARD_DIM 变了，手牌块不再是 288 维）。

const SIM := preload("res://scripts/BattleSim.gd")

const SCHEMA := 2
const MAX_OPTIONS := 32
const MAX_HAND := 12
const MAX_UNITS := 8
const MAX_GEAR := 6
const BF_SLOTS := 3                 # A / B / 男爵巢穴（未激活的槽 mask=0）
const HISTORY_LEN := 8

## 卡牌属性向量（schema 2，共 40 维）：
## 0 费用/10, 1 符能/5, 2 战力/15, 3 移速/5,
## 4..9 类型 one-hot（单位/法术/装备/传奇/战场/符文）,
## 10..15 领域 one-hot（炽烈/翠意/灵光/摧破/混沌/序理）,
## 16..23 效果类别桶（伤害/摧毁/弹回/抽牌/增益/减益/生成/移动）,
## 24..39 特征哈希桶（kw 关键词 + 布尔标志键 + op 名 + op 数值，FNV-1a 取模）。
## 语义位（0..23）负责「这类牌大概做什么」，哈希位（24..39）负责「这是哪张牌」。
const CARD_SEM_DIM := 24
const CARD_HASH_DIM := 16
const CARD_DIM := CARD_SEM_DIM + CARD_HASH_DIM
## 单位 = 卡牌向量 + 横置/伤害比/增益/移速/防御/进攻
const UNIT_DIM := CARD_DIM + 6
## 战场 = 卡牌向量 + 控制方/双方单位数/双方部署装备数/巢穴标记
const BF_DIM := CARD_DIM + 8
## 全局观测 = 原 32 维 + 16 维「卡组身份」条件（2.x）。
## 条件位放在末尾：旧权重第一层是 32 维，前向时只会读前 32 维（BCPolicy 按
## 权重 in 维截断），因此旧 model.json / model_ppo.json 继续可用；新训练用满 1071 维。
const DECK_DIM := 16
## 公开信息扩展块（v2）：对手资源 + 弃牌堆内容。追加在 48..111，
## 旧模型第一层只有 48 维，前向时自动截断，行为逐位不变。
const EXT_DIM := 64
## 公共知识扩展块（v3），追加在 112 之后：
##   64 己方放逐区 + 64 对手放逐区（8 构成 + 24 均值 + 24 最近 + 8 保留）
##   302 已揭示手牌（12×24 卡面 + 12 掩码 + 张数 + 新鲜度）
##   201 已查看待命（8×24 卡面 + 8 掩码 + 本回合可查看标记）
const V3_BANISH_DIM := 64
const V3_REVEAL_HAND_DIM := MAX_HAND * CARD_DIM + MAX_HAND + 2   # 302
const V3_AMBUSH_SLOTS := 8
const V3_AMBUSH_DIM := V3_AMBUSH_SLOTS * CARD_DIM + V3_AMBUSH_SLOTS + 1   # 201
const EXT_V3_DIM := V3_BANISH_DIM * 2 + V3_REVEAL_HAND_DIM + V3_AMBUSH_DIM
## 卡组身份 v2（2026-11-26）：16 位身份块已满（10 旧 + 4 追加 + unknown），
## 新档位只能追加在 global 末尾。旧权重读前 1063 位，行为逐位不变；
## 新权重用满 1071 位。以后再加卡组只加名字、不加维度（8 位留 5 个余量）。
const DECK_V2_ORDER := ["azir", "evelynn", "vex", "mordekaiser"]
const DECK_V2_DIM := 8
const DECK_V2_BASE := 32 + DECK_DIM + EXT_DIM + EXT_V3_DIM   # 1063
const BASE_GLOBAL_DIM := DECK_V2_BASE + DECK_V2_DIM          # 1071
## 信念特征块（2026-12-09）：学习型信念头把「对手手牌分布」压成 20 维，
## 追加在末尾。旧权重只读前 1071 维（BCPolicy 按第一层宽度截断），行为不变；
## 新策略训练用满 1091 维。缺信念运行时/未启用时该块恒为 0。
const BELIEF_FEAT_DIM := 20
const GLOBAL_DIM := BASE_GLOBAL_DIM + BELIEF_FEAT_DIM        # 1091
## 由 BCPolicy 在载入「需要信念特征」的权重时置 true，保证线上推理与训练同分布。
static var belief_feat_force := false
static var _belief_feat_script: GDScript = null
## 信念头内部读观测时置 true：它只需要前 1071 维，避免「算特征 → 再跑信念头」
## 的重复前向。
static var _belief_skip := false
## 与 DeckAI 的档案标签一致（顺序即 one-hot 下标）。
const DECK_COND_ORDER := ["irelia", "kaisa", "sett", "leblanc", "reksai",
	"yi", "nasus", "riven", "diana", "khazix"]
## 追加档案位：标准 10 套里后加入的 4 套。放在旧 unknown 位（32+10=42）之后，
## 旧模型在 32..42 上学到的含义逐位不变；43..46 对旧权重是恒零输入。
const DECK_COND_EXTRA := ["renekton", "rengar", "ornn", "lillia"]
const DECK_EXTRA_BASE := 11   # 追加位起始下标（10 留给 unknown）
const DECK_UNKNOWN_BIT := 10  # 旧布局：32 + 10 = 42
const DECK_COND_NAMES := {
	"irelia": "irelia", "刀锋舞者": "irelia", "艾瑞莉娅": "irelia",
	"kaisa": "kaisa", "虚空之女": "kaisa", "卡莎": "kaisa",
	"sett": "sett", "腕豪": "sett", "瑟提": "sett",
	"leblanc": "leblanc", "诡术妖姬": "leblanc", "乐芙兰": "leblanc",
	"reksai": "reksai", "虚空遁地兽": "reksai", "雷克塞": "reksai",
	"yi": "yi", "无极剑圣": "yi", "无极宗师": "yi", "易": "yi",
	"nasus": "nasus", "沙漠死神": "nasus", "内瑟斯": "nasus",
	"riven": "riven", "放逐之刃": "riven", "锐雯": "riven",
	"diana": "diana", "皎月女神": "diana", "黛安娜": "diana",
	"khazix": "khazix", "kha'zix": "khazix", "虚空掠夺者": "khazix",
	"卡兹克": "khazix", "kha'zix, voidreaver": "khazix",
	"renekton": "renekton", "荒漠屠夫": "renekton", "雷克顿": "renekton",
	"rengar": "rengar", "傲之追猎者": "rengar", "雷恩加尔": "rengar",
	"ornn": "ornn", "山隐之焰": "ornn", "奥恩": "ornn",
	"lillia": "lillia", "含羞蓓蕾": "lillia", "莉莉娅": "lillia",
	"azir": "azir", "沙漠皇帝": "azir", "阿兹尔": "azir",
	"evelynn": "evelynn", "痛苦之拥": "evelynn", "伊芙琳": "evelynn",
	"vex": "vex", "愁云使者": "vex", "薇克丝": "vex",
	"mordekaiser": "mordekaiser", "铁铠冥魂": "mordekaiser",
	"iron revenant": "mordekaiser",
}
## 动作 = 类型 one-hot(10) + 参数(8) + 关联卡牌向量(CARD_DIM，schema 2 = 40)
const ACTION_TYPES := ["play", "hero", "gear", "spell", "move", "equip",
	"ambush_set", "legend_t", "end", "other"]
const ACTION_DIM := 18 + CARD_DIM
const BOARD_FEAT_DIM := BF_DIM + 2 * MAX_UNITS * UNIT_DIM + MAX_GEAR * CARD_DIM
const BOARD_MASK_DIM := 1 + 2 * MAX_UNITS + MAX_GEAR

const DOMAINS := ["fury", "calm", "mind", "body", "chaos", "order"]
const EFFECT_TAGS := ["damage", "destroy", "bounce", "draw", "buff", "debuff",
	"token", "move"]


# ======================== 观测 ========================

## 当前侧卡组身份（DeckAI 档案标签）；识别不出返回空串（走 unknown 位）。
static func _deck_label(sim: Variant, s: int) -> String:
	var nm := ""
	var lnames: Variant = sim.get("legend_name_side")
	if typeof(lnames) == TYPE_ARRAY and s >= 0 and s < (lnames as Array).size():
		nm = String((lnames as Array)[s])
	if nm == "" and s == 1:
		nm = String(sim.get("custom_opp_legend"))
	if nm == "":
		var lg: Variant = sim.get("legend")
		if typeof(lg) == TYPE_DICTIONARY:
			nm = String((lg as Dictionary).get("name", ""))
	if nm == "":
		return ""
	var lab := String(DECK_COND_NAMES.get(nm, ""))
	if lab != "":
		return lab
	# 英文传奇名兜底（"Irelia, Blade Dancer" 之类）：按关键词命中。
	var low := nm.strip_edges().to_lower()
	for k in ["irelia", "kaisa", "sett", "leblanc", "reksai", "yi", "nasus",
			"riven", "diana", "khazix", "kha'zix", "renekton", "rengar", "ornn",
			"lillia", "azir", "evelynn", "vex"]:
		if low.find(String(k)) >= 0:
			return String(k)
	return ""

## 当前玩家视角的固定形状观测。
## history：调用方维护的最近动作（apply() 的原始 action dict），最多取最后 8 条。
static func observe(sim: Variant, s: int, history: Array = []) -> Dictionary:
	var p: Dictionary = sim.ps[s]
	var q: Dictionary = sim.ps[1 - s]
	var g := PackedFloat32Array()
	g.resize(GLOBAL_DIM)
	g[0] = float(sim.turn) / 20.0
	g[1] = float(p["score"]) / 8.0
	g[2] = float(q["score"]) / 8.0
	g[3] = (float(p["score"]) - float(q["score"])) / 8.0
	g[4] = float(sim.ready_runes(s)) / 12.0
	g[5] = float((p["rune_field"] as Array).size()) / 12.0
	g[6] = float((p["hand"] as Array).size()) / 12.0
	g[7] = float((p["deck"] as Array).size()) / 40.0
	g[8] = float((p["trash"] as Array).size()) / 40.0
	g[9] = float((q["hand"] as Array).size()) / 12.0
	g[10] = float((q["deck"] as Array).size()) / 40.0
	g[11] = float((q["trash"] as Array).size()) / 40.0
	g[12] = 1.0 if bool(sim.legend_ready[s]) else 0.0
	g[13] = 1.0 if bool(sim.legend_ready[1 - s]) else 0.0
	g[14] = 1.0 if bool(sim.hero_played[s]) else 0.0
	g[15] = 1.0 if bool(sim.hero_played[1 - s]) else 0.0
	var own_ctrl := 0
	var foe_ctrl := 0
	for b in range(BF_SLOTS):
		if int(sim.control[b]) == s:
			own_ctrl += 1
		elif int(sim.control[b]) == 1 - s:
			foe_ctrl += 1
	g[16] = float(own_ctrl) / 3.0
	g[17] = float(foe_ctrl) / 3.0
	g[18] = 1.0 if String(sim.phase) == "MAIN" else 0.0
	g[19] = 1.0 if String(sim.phase) == "MULLIGAN" else 0.0
	g[20] = 1.0 if bool(sim.duel_active) else 0.0
	g[21] = 1.0 if int(sim.priority_side) == s else 0.0
	g[22] = 1.0 if int(sim.priority_side) == 1 - s else 0.0
	g[23] = 1.0 if int(sim.winner) == s else 0.0
	g[24] = 1.0 if int(sim.winner) == 1 - s else 0.0
	g[25] = float((sim.extra_turns as Array).size()) / 3.0
	g[26] = float((sim.ambush[s] as Array).size()) / 5.0
	g[27] = float((sim.gear[s] as Array).size()) / 10.0
	g[28] = float((sim.deployed[0] as Array).size() + (sim.deployed[1] as Array).size()) / 10.0
	g[29] = float(sim.xp[s]) / 10.0
	g[30] = float(sim.xp[1 - s]) / 10.0
	g[31] = 1.0
	# 卡组身份条件：旧 16 维块（10 旧 + 4 追加 + unknown），
	# 块满后新增档位写末尾 8 维 v2（旧权重看不到，但前 1063 位逐位不变）。
	var dlabel := _deck_label(sim, s)
	var di: int = DECK_COND_ORDER.find(dlabel) if dlabel != "" else -1
	if di >= 0:
		g[32 + di] = 1.0
	else:
		var ei: int = DECK_COND_EXTRA.find(dlabel) if dlabel != "" else -1
		if ei >= 0:
			g[32 + DECK_EXTRA_BASE + ei] = 1.0
		else:
			var vi: int = DECK_V2_ORDER.find(dlabel) if dlabel != "" else -1
			if vi >= 0:
				g[DECK_V2_BASE + vi] = 1.0
			else:
				g[32 + DECK_UNKNOWN_BIT] = 1.0
	# ---------- 公开信息扩展块（48..111，v2） ----------
	# 旧 48 维模型只读前 48 维，以下输入对它们不可见。
	var eb := 32 + DECK_DIM   # 48
	var opp := 1 - s
	var opp_units: Array = []
	var opp_ex_n := 0
	for u in (sim.units as Array):
		var ud := u as Dictionary
		if int(ud["side"]) != opp:
			continue
		opp_units.append(ud)
		if bool(ud.get("exhausted", false)):
			opp_ex_n += 1
	var opp_rune_field: Array = sim.ps[opp]["rune_field"] as Array
	var opp_trash: Array = sim.ps[opp]["trash"] as Array
	# 0..7 对手资源 / 公开状态
	g[eb] = float(sim.ready_runes(opp)) / 12.0
	g[eb + 1] = float(opp_rune_field.size()) / 12.0
	g[eb + 2] = float((sim.ambush[opp] as Array).size()) / 5.0
	g[eb + 3] = float(opp_ex_n) / 8.0
	g[eb + 4] = float(opp_units.size()) / 8.0
	g[eb + 5] = float(int(sim.plays_this_turn[opp])) / 5.0
	g[eb + 6] = float((sim.ps[opp]["hand"] as Array).size()) / 12.0
	g[eb + 7] = 1.0 if String(sim.format) == "normal" else 0.0
	# 8..63 对手弃牌堆（构成 + 卡面均值 + 最近一张）
	_write_pile_block(sim, g, eb + 8, opp_trash)
	# ---------- 公共知识扩展块（112..742，v3） ----------
	var v3 := 32 + DECK_DIM + EXT_DIM   # 112
	_write_pile_block(sim, g, v3, sim.banished[s] as Array)
	_write_pile_block(sim, g, v3 + V3_BANISH_DIM, sim.banished[1 - s] as Array)
	_write_revealed_hand(sim, g, s, v3 + V3_BANISH_DIM * 2)
	_write_viewed_ambush(sim, g, s,
		v3 + V3_BANISH_DIM * 2 + V3_REVEAL_HAND_DIM)
	# ---------- 信念特征块（BASE_GLOBAL_DIM..，可选） ----------
	# 旧权重忽略这段；启用时由信念头把对手手牌后验压成 20 维。
	if _belief_features_on():
		var feat: PackedFloat32Array = _belief_feat_script.summary(sim, s, 1 - s)
		for bi in range(mini(feat.size(), BELIEF_FEAT_DIM)):
			g[BASE_GLOBAL_DIM + bi] = feat[bi]

	var hand := PackedFloat32Array()
	hand.resize(MAX_HAND * CARD_DIM)
	var hand_mask := PackedByteArray()
	hand_mask.resize(MAX_HAND)
	var h: Array = p["hand"]
	for i in range(mini(h.size(), MAX_HAND)):
		_write(hand, i * CARD_DIM, _card_vec(sim, String(h[i])))
		hand_mask[i] = 1

	var board := PackedFloat32Array()
	board.resize(BF_SLOTS * BOARD_FEAT_DIM)
	var board_mask := PackedByteArray()
	board_mask.resize(BF_SLOTS * BOARD_MASK_DIM)
	for b in range(BF_SLOTS):
		var base := b * BOARD_FEAT_DIM
		var mb := b * BOARD_MASK_DIM
		var active := _bf_active(sim, b)
		board_mask[mb] = 1 if active else 0
		if not active:
			continue
		_write(board, base, _bf_vec(sim, b))
		var ubase := base + BF_DIM
		var own_units: Array = sim.units_in_bf(s, b)
		var foe_units: Array = sim.units_in_bf(1 - s, b)
		for i in range(mini(own_units.size(), MAX_UNITS)):
			_write(board, ubase + i * UNIT_DIM,
				_unit_vec(sim, own_units[i] as Dictionary))
			board_mask[mb + 1 + i] = 1
		ubase += MAX_UNITS * UNIT_DIM
		for i in range(mini(foe_units.size(), MAX_UNITS)):
			_write(board, ubase + i * UNIT_DIM,
				_unit_vec(sim, foe_units[i] as Dictionary))
			board_mask[mb + 1 + MAX_UNITS + i] = 1
		var gbase := base + BF_DIM + 2 * MAX_UNITS * UNIT_DIM
		var gi := 0
		# 男爵巢穴（pit_active）会激活第 3 个战场槽，但 deployed 固定只有 2 项。
		var bf_gear: Array = (sim.deployed[b] as Array) \
			if b >= 0 and b < (sim.deployed as Array).size() else []
		for gd in bf_gear:
			var gdd: Dictionary = gd
			if gi >= MAX_GEAR:
				break
			_write(board, gbase + gi * CARD_DIM,
				_card_vec(sim, String(gdd.get("cid", "")), gdd.get("card", {}) as Dictionary))
			board_mask[mb + 1 + 2 * MAX_UNITS + gi] = 1
			gi += 1

	var hist := PackedFloat32Array()
	hist.resize(HISTORY_LEN * ACTION_DIM)
	var hstart: int = maxi(0, history.size() - HISTORY_LEN)
	var hlen: int = mini(history.size(), HISTORY_LEN)
	for i in range(hlen):
		_write(hist, i * ACTION_DIM,
			_action_vec(sim, s, history[hstart + i] as Dictionary))

	return {
		"schema": SCHEMA, "side": s,
		"global": g,
		"hand": hand, "hand_mask": hand_mask,
		"board": board, "board_mask": board_mask,
		"history": hist, "history_len": hlen,
	}


## 信念特征是否计算：环境变量优先；模型需要（BCPolicy 置 force）时也开。
## 递归保护：信念头内部会重新 observe，此时 computing()=true，必须跳过本块。
static func _belief_features_on() -> bool:
	if _belief_skip:
		return false
	var env := OS.get_environment("BELIEF_FEATURES")
	if env == "0":
		return false
	if env != "1" and not belief_feat_force:
		return false
	if _belief_feat_script == null:
		_belief_feat_script = load("res://scripts/BeliefFeatures.gd") as GDScript
	if _belief_feat_script == null:
		return false
	if _belief_feat_script.computing():
		return false
	return true


## 合法选项 + 掩码 + 选项特征（定长 MAX_OPTIONS，mask 标记哪些有效）。
## 有待决（响应窗 / 选目标 / 可选费用等）时，自动切换到待决选项集；
## 没有可枚举待决时仍返回主阶段动作（调用方应先判断 pending_actor）。
static func options(sim: Variant, s: int, allow_pending: bool = true) -> Dictionary:
	var acts: Array = []
	if allow_pending and sim.has_method("sideboard_actor") \
			and int(sim.sideboard_actor()) == s:
		acts = sim.sideboard_options(s)
		if acts.is_empty():
			return {"schema": SCHEMA, "count": 0,
				"mask": PackedByteArray(), "features": PackedFloat32Array(),
				"actions": []}
	elif allow_pending and sim.has_method("pending_actor") \
			and int(sim.pending_actor()) == s:
		acts = sim.pending_choice_options(s)
		if acts.is_empty():
			return {"schema": SCHEMA, "count": 0,
				"mask": PackedByteArray(), "features": PackedFloat32Array(),
				"actions": []}
	else:
		acts = sim.enumerate_actions(s)
	var n: int = mini(acts.size(), MAX_OPTIONS)
	var feats := PackedFloat32Array()
	feats.resize(MAX_OPTIONS * ACTION_DIM)
	var mask := PackedByteArray()
	mask.resize(MAX_OPTIONS)
	for i in range(n):
		_write(feats, i * ACTION_DIM, _action_vec(sim, s, acts[i] as Dictionary))
		mask[i] = 1
	return {"schema": SCHEMA, "count": n, "mask": mask,
		"features": feats, "actions": acts.slice(0, n)}


## 开局调度（P0）：换 0/1/2 张的子集，与主阶段共用观测/动作头。
static func mulligan_options(sim: Variant, s: int) -> Dictionary:
	return _pack_actions(sim.mulligan_options(s))


## 按 mulligan_options() 的下标执行；成功返回 "mulligan"。
static func mulligan_apply(sim: Variant, s: int, idx: int) -> String:
	return "mulligan" if sim.mulligan_apply(s, idx) else "invalid"


static func _pack_actions(acts: Array) -> Dictionary:
	var n: int = mini(acts.size(), MAX_OPTIONS)
	var feats := PackedFloat32Array()
	feats.resize(MAX_OPTIONS * ACTION_DIM)
	var mask := PackedByteArray()
	mask.resize(MAX_OPTIONS)
	for i in range(n):
		_write(feats, i * ACTION_DIM, _action_vec(null, 0, acts[i] as Dictionary))
		mask[i] = 1
	return {"schema": SCHEMA, "count": n, "mask": mask,
		"features": feats, "actions": acts.slice(0, n)}


## 把「启发式实际选择但 enumerate_actions 没列出」的合法动作追加进选项集。
## 用于 BC 导出：避免 chosen=-1 时把标签错写成第 0 项。
static func append_option(opt: Dictionary, sim: Variant, s: int, a: Dictionary) -> int:
	if int(opt["count"]) >= MAX_OPTIONS:
		return -1
	var i: int = int(opt["count"])
	_write(opt["features"], i * ACTION_DIM, _action_vec(sim, s, a))
	(opt["mask"] as PackedByteArray)[i] = 1
	(opt["actions"] as Array).append(a)
	opt["count"] = i + 1
	return i


## 按 options() 的下标执行。返回 apply_action 的 kind；非法下标返回 "invalid"。
## 待决决策走 sim.pending_choice_apply，成功返回 "pending"。
static func apply(sim: Variant, s: int, idx: int) -> String:
	if sim.has_method("sideboard_actor") and int(sim.sideboard_actor()) == s:
		return "sideboard" if sim.sideboard_apply(s, idx) else "invalid"
	if sim.has_method("pending_actor") and int(sim.pending_actor()) == s:
		return "pending" if sim.pending_choice_apply(s, idx) else "invalid"
	var acts: Array = sim.enumerate_actions(s)
	if idx < 0 or idx >= acts.size():
		return "invalid"
	var a: Dictionary = acts[idx]
	var kind: String = sim.apply_action(a)
	# 与 selfplay 同口径：end 动作若没有真正切换回合，补一次 end_turn。
	if kind == "end" and int(sim.side) == s and int(sim.winner) == -1:
		sim.end_turn()
	return kind


## 稳定决策点（没有待决目标/链/弃牌）才适合快照分叉。
static func is_stable(sim: Variant) -> bool:
	return sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
		and sim.pending_discard.is_empty() and sim.pending_counter.is_empty() \
		and sim.spell_chain.is_empty() and sim.pending_attack.is_empty()


# ======================== 快照 / 克隆 ========================

static func snapshot(sim: Variant) -> Dictionary:
	return {"schema": SCHEMA, "state": sim.capture_snapshot(),
		"rng_state": int(sim.rng.state)}


static func restore(sim: Variant, snap: Dictionary) -> void:
	sim.restore_snapshot(snap.get("state", {}) as Dictionary)
	sim.rng.state = int(snap.get("rng_state", sim.rng.state))


## 复制一份同卡池、同 RNG、同完整状态的 sim（调用方应在稳定点使用）。
static func clone(sim: Variant) -> Variant:
	var c: Variant = SIM.new(sim._bundle, int(sim.run_seed), {})
	restore(c, snapshot(sim))
	# 快照会恢复原 sim 的这些开关；克隆体用于搜索/训练时保持安静。
	c.ui_reactions = sim.ui_reactions
	c.ai_both_sides = sim.ai_both_sides
	c.log_enabled = false
	c.fx_enabled = false
	return c


static func fork(sim: Variant, n: int) -> Array:
	var out: Array = []
	for i in range(maxi(0, n)):
		out.append(clone(sim))
	return out


## 保留瞬态/待决的克隆：PIMC 在响应窗 / 战斗对决 / 伤害分配中分叉时必须用这个。
## 普通 clone/fork 会走 replay 口径清空 pending_*，分叉后会丢掉当前决策点。
static func snapshot_live(sim: Variant) -> Dictionary:
	return {"schema": SCHEMA, "state": sim.capture_snapshot(true),
		"rng_state": int(sim.rng.state)}


static func restore_live(sim: Variant, snap: Dictionary) -> void:
	sim.restore_snapshot(snap.get("state", {}) as Dictionary, true)
	sim.rng.state = int(snap.get("rng_state", sim.rng.state))


static func clone_live(sim: Variant) -> Variant:
	var c: Variant = SIM.new(sim._bundle, int(sim.run_seed), {})
	restore_live(c, snapshot_live(sim))
	c.ui_reactions = sim.ui_reactions
	c.ai_both_sides = sim.ai_both_sides
	c.log_enabled = false
	c.fx_enabled = false
	return c


static func fork_live(sim: Variant, n: int) -> Array:
	var out: Array = []
	for i in range(maxi(0, n)):
		out.append(clone_live(sim))
	return out


# ======================== 编码 helper ========================

static func _write(dst: PackedFloat32Array, at: int, src: PackedFloat32Array) -> void:
	for i in range(mini(src.size(), dst.size() - at)):
		dst[at + i] = src[i]


## 卡面字段可能是 null（例如法术没有 power/might），`int(null)` 会直接报错。
static func _num(v: Variant, def: float = 0.0) -> float:
	if v == null:
		return def
	var t := typeof(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v)
	var s := String(v)
	return s.to_float() if s.is_valid_float() else def


## 公开牌堆编码（64 维）：0..7 构成，8..31 卡面均值，32..55 最近一张，56..63 保留。
## 与 v2 弃牌堆完全同构；v3 复用于双方放逐区。
## 注意：牌堆块固定用**语义 24 维**（CARD_SEM_DIM）而不是完整 CARD_DIM ——
## 哈希桶是「这是哪张牌」的身份信号，堆在均值里会被稀释、在 64 维布局里也放不下；
## 布局保持 64 维后，v2/v3 的偏移量全部不变。
static func _write_pile_block(sim: Variant, g: PackedFloat32Array,
		base: int, pile: Array) -> void:
	var n_units := 0
	var n_spells := 0
	var n_gears := 0
	var n_react := 0
	var n_removal := 0
	var n_drawbuff := 0
	var n_hi := 0
	var n_tok := 0
	var acc := PackedFloat32Array()
	acc.resize(CARD_SEM_DIM)
	var last := PackedFloat32Array()
	last.resize(CARD_SEM_DIM)
	for cid_v in pile:
		var cid := String(cid_v)
		var cd: Dictionary = sim.cards.get(cid, {}) as Dictionary
		if cd.is_empty():
			continue
		if bool(cd.get("is_token", false)) or bool(cd.get("token", false)):
			n_tok += 1
		elif sim.primary_type(cd) == sim.CT_GEAR:
			n_gears += 1
		elif sim.is_spell(cid):
			n_spells += 1
		else:
			n_units += 1
		if sim.has_method("card_is_counter") and bool(sim.card_is_counter(cid)):
			n_react += 1
		elif sim.has_method("card_has_reaction") and bool(sim.card_has_reaction(cid)):
			n_react += 1
		var sp: Dictionary = sim.spell_of(cid)
		var rem := false
		var db := false
		for op_v in (sp.get("ops", []) as Array):
			var on := String((op_v as Dictionary).get("op", ""))
			if on in ["damage", "damage_marked", "destroy_unit", "banish_unit",
					"bounce", "move_base", "steal", "fleeting"]:
				rem = true
			elif on in ["draw", "buff_s", "buff_s_per_enemy", "buff_s_per_enemy_here",
					"buff_and_debuff", "empower"]:
				db = true
		if rem:
			n_removal += 1
		if db:
			n_drawbuff += 1
		if int(cd.get("energy", 0)) >= 6:
			n_hi += 1
		var cv := _card_vec(sim, cid, cd)
		for i in range(CARD_SEM_DIM):
			acc[i] += cv[i]
		last = cv.slice(0, CARD_SEM_DIM)
	var total := maxi(1, n_units + n_spells + n_gears + n_tok)
	g[base] = float(n_units) / 40.0
	g[base + 1] = float(n_spells) / 40.0
	g[base + 2] = float(n_gears) / 40.0
	g[base + 3] = float(n_react) / 10.0
	g[base + 4] = float(n_removal) / 10.0
	g[base + 5] = float(n_drawbuff) / 10.0
	g[base + 6] = float(n_hi) / 10.0
	g[base + 7] = float(n_tok) / 10.0
	for i in range(CARD_SEM_DIM):
		g[base + 8 + i] = acc[i] / float(total)
	for i in range(CARD_SEM_DIM):
		g[base + 32 + i] = last[i]


## 已揭示手牌（302 维）：12×24 卡面 + 12 掩码 + 张数 + 新鲜度。
## 只编码 viewer 实际展示看过的牌，并与当前手牌对账（离手的已知牌自动移除）。
static func _write_revealed_hand(sim: Variant, g: PackedFloat32Array,
		viewer: int, base: int) -> void:
	var kh_v: Variant = sim.get("known_hand")
	if not (kh_v is Array) or (kh_v as Array).size() < 2:
		return
	var kh: Dictionary = (kh_v as Array)[viewer] as Dictionary
	var seen_turn := int(kh.get("turn", -1))
	var known_cards: Dictionary = kh.get("cards", {}) as Dictionary
	if seen_turn < 0 or known_cards.is_empty():
		return
	var cur: Dictionary = {}
	for cid_v in (sim.ps[1 - viewer]["hand"] as Array):
		var cid := String(cid_v)
		cur[cid] = int(cur.get(cid, 0)) + 1
	var known: Array = []
	for cid_v in known_cards.keys():
		var cid2 := String(cid_v)
		var n := mini(int(known_cards[cid_v]), int(cur.get(cid2, 0)))
		for _i in range(n):
			known.append(cid2)
	known.sort()
	var n_show := mini(known.size(), MAX_HAND)
	for i in range(n_show):
		_write(g, base + i * CARD_DIM, _card_vec(sim, String(known[i])))
		g[base + MAX_HAND * CARD_DIM + i] = 1.0
	g[base + MAX_HAND * CARD_DIM + MAX_HAND] = float(n_show) / float(MAX_HAND)
	var age := clampf(float(int(sim.turn) - seen_turn) / 20.0, 0.0, 1.0)
	g[base + MAX_HAND * CARD_DIM + MAX_HAND + 1] = 1.0 - age


## 已查看待命（201 维）：8×24 卡面 + 8 掩码 + 本回合可查看标记。
## 只有迅捷蟹那类「本回合可查看对手正面朝下卡牌」生效时才编码。
static func _write_viewed_ambush(sim: Variant, g: PackedFloat32Array,
		viewer: int, base: int) -> void:
	if not sim.has_method("can_view_foe_facedown"):
		return
	if not bool(sim.can_view_foe_facedown(viewer)):
		return
	var az: Array = sim.ambush[1 - viewer] as Array
	var n := mini(az.size(), V3_AMBUSH_SLOTS)
	for i in range(n):
		_write(g, base + i * CARD_DIM, _card_vec(sim, String(az[i])))
		g[base + V3_AMBUSH_SLOTS * CARD_DIM + i] = 1.0
	g[base + V3_AMBUSH_SLOTS * CARD_DIM + V3_AMBUSH_SLOTS] = 1.0


## 效果表里不是「效果」的结构性键，不参与 token / 桶统计。
const _STRUCT_KEYS := ["ops", "on_play", "hooks", "spell", "keyword", "kw", "cost",
	"target", "mode", "modes", "choice", "choices", "text", "name", "id",
	"power_domain", "power_label"]
## 卡面特征缓存：cid -> {"buckets": Array[int], "hash": PackedFloat32Array}。
## 效果表在进程内是静态的，按 cid 缓存安全；观测每步要编码 40–60 张牌，
## 不缓存会让 hash 计算成为推理热点。
static var _card_feat_cache: Dictionary = {}


static func _card_vec(sim: Variant, cid: String, card: Dictionary = {}) -> PackedFloat32Array:
	var c: Dictionary = card
	if c.is_empty():
		c = sim.cards.get(cid, {}) as Dictionary
	var v := PackedFloat32Array()
	v.resize(CARD_DIM)
	if c.is_empty():
		return v
	v[0] = _num(c.get("energy"), 0) / 10.0
	v[1] = _num(c.get("power"), 0) / 5.0
	v[2] = _num(c.get("might"), 0) / 15.0
	v[3] = _num(c.get("move"), 1) / 5.0
	var ty := ""
	if sim != null:
		ty = String(sim.primary_type(c))
	v[4] = 1.0 if ty == "Unit" else 0.0
	v[5] = 1.0 if ty == "Spell" else 0.0
	v[6] = 1.0 if ty == "Gear" else 0.0
	v[7] = 1.0 if ty == "Legend" else 0.0
	v[8] = 1.0 if ty == "Battlefield" else 0.0
	v[9] = 1.0 if ty == "Rune" else 0.0
	for d in (c.get("domains", []) as Array):
		var di: int = DOMAINS.find(String(d))
		if di >= 0:
			v[10 + di] = 1.0
	if sim == null or cid == "":
		return v
	var feat := _card_feat(sim, cid, c)
	for bi in (feat["buckets"] as Array):
		v[16 + int(bi)] = 1.0
	var hv: PackedFloat32Array = feat["hash"]
	for i in range(CARD_HASH_DIM):
		v[CARD_SEM_DIM + i] = hv[i]
	return v


## 卡面特征（语义桶 + 哈希桶），按 cid 缓存。
static func _card_feat(sim: Variant, cid: String, card: Dictionary = {}) -> Dictionary:
	if _card_feat_cache.has(cid):
		return _card_feat_cache[cid] as Dictionary
	var buckets: Array = []
	var hv := PackedFloat32Array()
	hv.resize(CARD_HASH_DIM)
	var counts := PackedInt32Array()
	counts.resize(CARD_HASH_DIM)
	for tok_v in _card_tokens(sim, cid, card):
		var tok := String(tok_v)
		# 语义桶只看「效果」类 token（op / 布尔标志键）；关键词进哈希桶即可。
		if tok.begins_with("op:") or tok.begins_with("flag:"):
			var bi := _bucket_index(tok)
			if bi >= 0 and not buckets.has(bi):
				buckets.append(bi)
		counts[_hash32(tok) % CARD_HASH_DIM] += 1
	for i in range(CARD_HASH_DIM):
		hv[i] = minf(1.0, float(counts[i]) / 3.0)
	var feat := {"buckets": buckets, "hash": hv}
	_card_feat_cache[cid] = feat
	return feat


## 卡面 token：kw 关键词 + 效果表布尔标志键 + op 名 + op 数值参数。
## 效果表有两种等价写法——数组（`on_play: [{"op": ...}]`）与布尔标志键
## （`{"on_attack_damage_self_might": true}`）；平台只读前者会漏掉一半的牌，
## 这里两种都读，且 op 的数值参数也进 token（区分 1 点伤害与 4 点伤害）。
static func _card_tokens(sim: Variant, cid: String, card: Dictionary = {}) -> Array:
	var out: Array = []
	# 优先用 sim.cards 的权威卡面：_card_feat 按 cid 缓存，若按调用方传入的
	# 局部字典（战场卡 / 装备实例）算 token，同 cid 会因字段缺失缓存出不同结果。
	var c: Dictionary = {}
	if sim != null:
		c = sim.cards.get(cid, {}) as Dictionary
	if c.is_empty():
		c = card
	for k in (c.get("kw", []) as Array):
		out.append("kw:" + String(k))
	if sim == null or cid == "":
		return out
	var eff: Dictionary = sim.eff_of(cid)
	for ek in eff.keys():
		var nm := String(ek)
		if nm in _STRUCT_KEYS:
			continue
		var val: Variant = eff[ek]
		if typeof(val) == TYPE_BOOL and bool(val):
			out.append("flag:" + nm)
	var ops: Array = (eff.get("ops", []) as Array).duplicate()
	ops.append_array(eff.get("on_play", []) as Array)
	var hooks: Dictionary = eff.get("hooks", {}) as Dictionary
	for hk in hooks.keys():
		for o in (hooks[hk] as Array):
			ops.append(o)
	var sp: Dictionary = sim.spell_of(cid)
	ops.append_array(sp.get("ops", []) as Array)
	for op_v in ops:
		var op: Dictionary = op_v
		var name := String(op.get("op", ""))
		if name == "":
			continue
		out.append("op:" + name)
		for nk in ["n", "amount", "value", "s", "might", "count", "times"]:
			if op.has(nk):
				out.append("mag:%s:%s=%s" % [name, nk, str(op[nk])])
	# 兜底：效果表与关键词都没给出任何结构化信息的卡（107/1042，10%。例如德莱厄斯
	# 「打出第二张牌时 +2」这类规则直接写在 BattleSim 代码里），用卡 id / 卡名做
	# 签名 token —— 等价于「只对这批卡生效的弱 id embedding」，至少让它们彼此可分。
	if out.is_empty():
		var nm2 := String(c.get("name", ""))
		out.append("id:" + cid)
		var parts := cid.split("-")
		if parts.size() >= 2:
			out.append("idset:" + String(parts[0]))
		if nm2 != "":
			out.append("name:" + nm2)
	return out


## op / 标志键名 → 8 个语义桶下标（-1 = 不属于任何桶）。
## 用子串规则而不是穷举 op 名：效果表里有 254 种 op，穷举只覆盖了 21 种（8%）。
static func _bucket_index(tok: String) -> int:
	var s := tok
	if s.begins_with("op:"):
		s = s.substr(3)
	elif s.begins_with("flag:"):
		s = s.substr(5)
	if s.contains("damage"):
		return 0
	if s.contains("destroy") or s.contains("banish") or s.contains("execute") \
			or s.contains("kill"):
		return 1
	if s.contains("bounce") or s.contains("return_hand") or s.contains("recall") \
			or s.contains("move_base"):
		return 2
	if s.contains("draw") or s.contains("peek") or s.contains("predict") \
			or s.contains("forecast") or s.contains("scry"):
		return 3
	if s.contains("buff") or s.contains("gain") or s.contains("empower") \
			or s.contains("ready"):
		return 4
	if s.contains("debuff") or s.contains("stun") or s.contains("weaken") \
			or s.contains("reduce_might"):
		return 5
	if s.contains("token") or s.contains("spawn") or s.contains("summon") \
			or s.contains("create"):
		return 6
	if s.contains("move") or s.contains("wander") or s.contains("teleport") \
			or s.contains("swap"):
		return 7
	return -1


## FNV-1a 32 位：稳定、跨语言可复现（Python 侧不参与，纯 GDScript 编码）。
static func _hash32(tok: String) -> int:
	var h := 2166136261
	for i in range(tok.length()):
		h = h ^ tok.unicode_at(i)
		h = (h * 16777619) & 0xFFFFFFFF
	return h


## 兼容旧口径：返回语义桶名集合（诊断与测试用）。
static func _effect_tag_set(sim: Variant, cid: String) -> Dictionary:
	var out: Dictionary = {}
	if cid == "" or sim == null:
		return out
	var feat := _card_feat(sim, cid)
	for bi in (feat["buckets"] as Array):
		out[EFFECT_TAGS[int(bi)]] = true
	return out


static func _unit_vec(sim: Variant, u: Dictionary) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(UNIT_DIM)
	_write(v, 0, _card_vec(sim, String(u.get("cid", "")), u.get("card", {}) as Dictionary))
	var m := maxi(1, sim._eff_might(u))
	v[CARD_DIM] = 1.0 if bool(u.get("exhausted", false)) else 0.0
	v[CARD_DIM + 1] = float(int(u.get("damage", 0))) / float(m)
	v[CARD_DIM + 2] = float(int(u.get("buff_s", 0))) / 5.0
	v[CARD_DIM + 3] = float(int(u.get("gain", 0))) / 3.0
	v[CARD_DIM + 4] = 1.0 if bool(u.get("defending", false)) else 0.0
	v[CARD_DIM + 5] = 1.0 if bool(u.get("attacking", false)) else 0.0
	return v


static func _bf_vec(sim: Variant, b: int) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(BF_DIM)
	var card: Dictionary = {}
	if b >= 0 and b < (sim.bf_cards as Array).size():
		card = (sim.bf_cards as Array)[b] as Dictionary
	_write(v, 0, _card_vec(sim, String(card.get("id", "")), card))
	var ctrl := int(sim.control[b]) if b < (sim.control as Array).size() else -1
	v[CARD_DIM] = 1.0 if ctrl == 0 else 0.0
	v[CARD_DIM + 1] = 1.0 if ctrl == 1 else 0.0
	v[CARD_DIM + 2] = float(sim.units_in_bf(0, b).size()) / float(MAX_UNITS)
	v[CARD_DIM + 3] = float(sim.units_in_bf(1, b).size()) / float(MAX_UNITS)
	var own_g := 0
	var foe_g := 0
	# 男爵巢穴（pit_active）会激活第 3 个战场槽，但 deployed 固定只有 2 项。
	var bf_gear: Array = (sim.deployed[b] as Array) \
		if b >= 0 and b < (sim.deployed as Array).size() else []
	for gd in bf_gear:
		var side := int((gd as Dictionary).get("side", -1))
		if side == 0:
			own_g += 1
		elif side == 1:
			foe_g += 1
	v[CARD_DIM + 4] = float(own_g) / float(MAX_GEAR)
	v[CARD_DIM + 5] = float(foe_g) / float(MAX_GEAR)
	v[CARD_DIM + 6] = 1.0 if b == 2 else 0.0
	return v


static func _action_vec(sim: Variant, s: int, a: Dictionary) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(ACTION_DIM)
	var ty := String(a.get("type", "other"))
	var ti: int = ACTION_TYPES.find(ty)
	if ti < 0:
		ti = ACTION_TYPES.size() - 1
	v[ti] = 1.0
	v[10] = float(int(a.get("hi", -1))) / 12.0
	if ty in ["option", "finish_multi_select", "sideboard_plan", "pay_plan"]:
		# 待决选择没有 hi 时用选项下标，保证「选项 A / 选项 B」在特征上可分。
		v[10] = float(int(a.get("i", 0))) / 12.0
	v[17] = 1.0 if bool(a.get("sel", false)) else 0.0   # 多选链：已选中
	if a.has("recycle_mask"):
		# 开局调度：4 张起手的 0..15 子集掩码（0 = 不调度）。
		v[17] = float(int(a["recycle_mask"])) / 15.0
	# 英雄动作使用 col/row（不是 move 的 c/r）；row 必须进特征，
	# 否则「英雄落基地 / 落战场」两个候选在策略输入里完全同形。
	var row_v := int(a.get("r", a.get("row", -1)))
	v[11] = float(int(a.get("col", -1))) / 6.0
	v[12] = float(row_v) / 7.0
	v[13] = 1.0 if int(a.get("uid", -1)) >= 0 else 0.0
	v[14] = float(int(a.get("c", -1))) / 6.0
	v[15] = float(row_v) / 7.0
	v[16] = 1.0 if int(a.get("gu", -1)) >= 0 else 0.0
	if ty == "unit_skill":
		# 单位 [T] 仍落到 other one-hot（不改 ACTION_TYPES 长度），但必须写 uid：
		# 同卡多单位（复制/被夺）与同单位多技能都要在特征上可分，否则策略无法区分。
		# v[10] 借用空闲的 hi 槽写技能序号；v[13] 写归一化 uid。
		v[13] = clampf(float(int(a.get("uid", -1)) + 1) / 256.0, 0.001, 1.0)
		v[10] = float(int(a.get("si", -1)) + 1) / 8.0
	var card := PackedFloat32Array()
	if ty in ["play", "spell", "gear"]:
		var hand: Array = sim.ps[s]["hand"]
		var hi := int(a.get("hi", -1))
		if hi >= 0 and hi < hand.size():
			card = _card_vec(sim, String(hand[hi]))
	elif ty == "hero":
		var hc: Dictionary = sim.hero_for_side(s)
		card = _card_vec(sim, String(hc.get("id", "")), hc)
	elif ty in ["move", "equip", "legend_t", "unit_skill"]:
		var u: Dictionary = sim.unit_by_id(int(a.get("uid", -1)))
		if not u.is_empty():
			card = _card_vec(sim, String(u.get("cid", "")), u.get("card", {}) as Dictionary)
		elif ty == "unit_skill" and String(a.get("cid", "")) != "":
			# 历史动作：单位已离场（如艾克放逐重打后 uid 失效）时按动作自带的 cid 还原。
			card = _card_vec(sim, String(a.get("cid", "")))
		elif int(a.get("gu", -1)) >= 0:
			var g: Dictionary = sim.gear_by_uid(int(a.get("gu", -1)))
			if not g.is_empty():
				card = _card_vec(sim, String(g.get("cid", "")), g.get("card", {}) as Dictionary)
	elif ty == "ambush_set":
		var ah: Array = sim.ps[s]["hand"]
		var ahi := int(a.get("hi", -1))
		if ahi >= 0 and ahi < ah.size():
			card = _card_vec(sim, String(ah[ahi]))
	elif ty in ["option", "discard", "respond", "sideboard_plan"]:
		# 待决选项：带单位 / 手牌 / 指定卡牌的卡面向量，让共享动作头能区分目标。
		var opt_uid := int(a.get("uid", -1))
		var opt_hi := int(a.get("hi", -1))
		var opt_cid := String(a.get("cid", a.get("in", "")))
		if opt_uid >= 0:
			var opt_u: Dictionary = sim.unit_by_id(opt_uid)
			if not opt_u.is_empty():
				card = _card_vec(sim, String(opt_u.get("cid", "")),
					opt_u.get("card", {}) as Dictionary)
		elif opt_hi >= 0:
			var opt_hand: Array = sim.ps[s]["hand"]
			if opt_hi < opt_hand.size():
				card = _card_vec(sim, String(opt_hand[opt_hi]))
		elif opt_cid != "":
			card = _card_vec(sim, opt_cid)
	_write(v, 18, card)
	return v


static func _bf_active(sim: Variant, b: int) -> bool:
	if b < 0 or b >= BF_SLOTS:
		return false
	if b == 2:
		return bool(sim.pit_active)
	return b < (sim.bf_cards as Array).size() \
		and not ((sim.bf_cards as Array)[b] as Dictionary).is_empty()