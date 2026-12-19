extends RefCounted
## 候选集信念模型的前向（2026-12-08 夜）
##
## 与 tools/train_belief_set.py 对齐：
##   全局特征(1071) → ctx(256)
##   对手卡组候选牌 ID → 嵌入(64)；候选均值 = 卡组上下文
##   逐牌输入 [ctx, 卡组上下文, 本牌嵌入, 卡组内张数/3] → 128 → 1 → sigmoid
##
## 权重由 tools/export_belief_weights.py 导出为 float32 bin + json；
## 文件不存在时 active()=false，调用方回落均匀采样（不报错）。
## 只给联赛档 PIMC 用；训练/无头回归不加载。

const DI := preload("res://scripts/DecisionInterface.gd")

const META_PATH := "res://data/belief/belief_set_runtime.json"
const BIN_PATH := "res://data/belief/belief_set_runtime.bin"

static var _inst: RefCounted = null

var gdim := 0
var emb_dim := 0
var ctx_dim := 0
var head_dim := 0
var deck_dim := 0
var deck_keys: Array = []
var deck_key_idx: Dictionary = {}
var blend_alpha: Dictionary = {}
var blend_freq: Dictionary = {}
var vocab: Array = []
var vidx: Dictionary = {}
var offs: Dictionary = {}
var w := PackedFloat32Array()


static func active() -> bool:
	return FileAccess.file_exists(META_PATH) and FileAccess.file_exists(BIN_PATH)


static func instance() -> RefCounted:
	if _inst == null and active():
		_inst = load("res://scripts/BeliefHead.gd").new()
	return _inst


func _init() -> void:
	var txt := FileAccess.get_file_as_string(META_PATH)
	var meta: Variant = JSON.parse_string(txt)
	if typeof(meta) != TYPE_DICTIONARY:
		push_warning("BeliefHead: meta 解析失败")
		return
	gdim = int(meta.get("global_dim", 1071))
	emb_dim = int(meta.get("emb", 64))
	ctx_dim = int(meta.get("ctx", 256))
	head_dim = int(meta.get("head_dim", 128))
	deck_dim = int(meta.get("deck_dim", 16))
	deck_keys = meta.get("deck_keys", []) as Array
	for i in range(deck_keys.size()):
		deck_key_idx[String(deck_keys[i])] = i
	blend_alpha = meta.get("blend_alpha", {}) as Dictionary
	blend_freq = meta.get("blend_freq", {}) as Dictionary
	vocab = meta.get("vocab", []) as Array
	offs = meta.get("offsets", {}) as Dictionary
	for i in range(vocab.size()):
		vidx[String(vocab[i])] = i
	var bytes := FileAccess.get_file_as_bytes(BIN_PATH)
	if bytes.is_empty():
		push_warning("BeliefHead: bin 为空")
		return
	w = bytes.to_float32_array()


## 对手完整卡组（custom_opp_deck / deck_template）——运行时从 sim 取。
static func opponent_deck(sim: Variant, opp: int) -> Array:
	if opp == 1 and not (sim.custom_opp_deck as Array).is_empty():
		return sim.custom_opp_deck
	if opp == 0 and not (sim.custom_player_deck as Array).is_empty():
		return sim.custom_player_deck
	return sim.deck_template


## 对对手完整卡组逐张打分；返回 {card_id: p}（重复牌只算一次）。
func score_deck(sim: Variant, viewer: int, opp: int) -> Dictionary:
	if w.is_empty() or gdim <= 0:
		return {}
	# 只需公共观测前缀；跳过信念特征块，避免「特征块 → 再跑信念头」重复前向。
	DI._belief_skip = true
	var obs: Dictionary = DI.observe(sim, viewer, sim.bc_history)
	DI._belief_skip = false
	var g: PackedFloat32Array = obs["global"]
	if g.size() < gdim:
		return {}
	var deck: Array = opponent_deck(sim, opp)
	if deck.is_empty():
		return {}
	return score_global_deck(g, deck)


## 纯函数入口：给定已算好的公共特征与完整卡组，返回每张牌的手牌概率。
func score_global_deck(g: PackedFloat32Array, deck: Array) -> Dictionary:
	if w.is_empty() or g.size() < gdim:
		return {}
	# 校准为 skip 的卡组直接返回空 → 调用方回落均匀采样（避免负收益）。
	var dk_ids: Array = []
	for c_v in deck:
		var cid0 := String(c_v)
		if vidx.has(cid0) and not dk_ids.has(cid0):
			dk_ids.append(cid0)
	dk_ids.sort()
	var dkey0 := ",".join(dk_ids)
	if blend_alpha.has(dkey0) and float(blend_alpha[dkey0]) < 0.0:
		return {}
	var cnt: Dictionary = {}
	var uniq: Array = []
	var key_ids: Array = []
	for c_v in deck:
		var cid := String(c_v)
		if not vidx.has(cid):
			continue
		if not cnt.has(cid):
			uniq.append(cid)
			key_ids.append(cid)
			cnt[cid] = 0
		cnt[cid] = int(cnt[cid]) + 1
	if uniq.is_empty():
		return {}
	# ctx = relu(W1·g + b1)
	var ctx := PackedFloat32Array()
	ctx.resize(ctx_dim)
	for j in range(ctx_dim):
		var s: float = w[_off("ctx_b") + j]
		var base := j * gdim
		for i in range(gdim):
			s += w[base + i] * g[i]
		ctx[j] = s if s > 0.0 else 0.0
	# 卡组身份嵌入（按排序后的唯一牌表查表；查不到用零向量）
	key_ids.sort()
	var dkey := ",".join(key_ids)
	var di: int = int(deck_key_idx.get(dkey, -1))
	var deck_off := _off("deck_emb")
	var deck_vec := PackedFloat32Array()
	deck_vec.resize(deck_dim)
	if di >= 0:
		for d in range(deck_dim):
			deck_vec[d] = w[deck_off + di * deck_dim + d]
	# 卡组上下文 = 候选嵌入均值
	var emb_off := _off("emb")
	var deck_ctx := PackedFloat32Array()
	deck_ctx.resize(emb_dim)
	for cid in uniq:
		var ei: int = int(vidx[cid]) * emb_dim
		for d in range(emb_dim):
			deck_ctx[d] += w[emb_off + ei + d]
	var inv := 1.0 / float(uniq.size())
	for d in range(emb_dim):
		deck_ctx[d] *= inv
	# 第一层里 [ctx, 卡组身份, deck_ctx] 部分对所有候选相同，先算好
	var hw := _off("h_w1")
	var hb := _off("h_b1")
	var in_dim := ctx_dim + deck_dim + emb_dim + emb_dim + 1
	var base_v := PackedFloat32Array()
	base_v.resize(head_dim)
	for k in range(head_dim):
		var s: float = w[hb + k]
		var row := hw + k * in_dim
		for d in range(ctx_dim):
			s += w[row + d] * ctx[d]
		for d in range(deck_dim):
			s += w[row + ctx_dim + d] * deck_vec[d]
		for d in range(emb_dim):
			s += w[row + ctx_dim + deck_dim + d] * deck_ctx[d]
		base_v[k] = s
	# 逐牌只补嵌入 + 张数部分
	var w2 := _off("h_w2")
	var b2: float = w[_off("h_b2")]
	var out: Dictionary = {}
	for cid in uniq:
		var ei: int = int(vidx[cid]) * emb_dim
		var copies: float = minf(3.0, float(cnt[cid])) / 3.0
		var logit := b2
		for k in range(head_dim):
			var v: float = base_v[k]
			var row := hw + k * in_dim + ctx_dim + deck_dim + emb_dim
			for d in range(emb_dim):
				v += w[row + d] * w[emb_off + ei + d]
			v += w[row + emb_dim] * copies
			if v > 0.0:
				logit += w[w2 + k] * v
		out[cid] = 1.0 / (1.0 + exp(-logit))
	# 逐卡组频率融合：山隐这类 3 张同名牌多的卡组，纯模型不如频率先验。
	if blend_alpha.has(dkey):
		var a: float = float(blend_alpha[dkey])
		if a < 0.999:
			var fm: Dictionary = blend_freq.get(dkey, {}) as Dictionary
			for cid in out.keys():
				var pm: float = float(out[cid])
				var pf: float = float(fm.get(cid, 0.0))
				out[cid] = a * pm + (1.0 - a) * pf
	return out


func _off(key: String) -> int:
	if offs.has(key):
		var e: Variant = offs[key]
		if typeof(e) == TYPE_DICTIONARY:
			return int((e as Dictionary).get("offset", 0))
	return 0