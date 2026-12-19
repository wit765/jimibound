extends RefCounted
## 规则内核（纯 GDScript，不依赖任何 Node / UI，可在 --headless 下整局回归）。
## 口径 1:1 对齐 proto/battle.template.html 已验证的 JS 状态机：
##   7x7 棋盘 / 官方 6 阶段 / Might 汇总对拼无 HP / 8 分末分规则 / 按格移动。
##
## 领域（v0.4）：传奇两色 = Domain Identity，主牌/符文牌堆均受其约束。
##   法力 Energy：横置任意已准备符文，不分色。
##   符能 Power ：回收指定颜色符文，放回符文牌库底部；可回收已横置的符文。
##   符文总数守恒 12（场上 + 牌库），Awaken 只重置自己的符文。

## 战场禁卡判定（正常模式）；卡片数据层，不反向依赖本规则内核。
const BATTLE_MOVEMENT := preload("res://scripts/BattleMovement.gd")
const BATTLE_AI_DECISION := preload("res://scripts/BattleAiDecision.gd")
const BATTLE_POSITIONS := preload("res://scripts/BattlePositions.gd")
const BATTLE_VEN_SYS := preload("res://scripts/BattleVenSystems.gd")
const BATTLE_SFD := preload("res://scripts/BattleSfd.gd")
const BATTLE_COMBAT_FLOW := preload("res://scripts/BattleCombatFlow.gd")
const BATTLE_AI_MISC := preload("res://scripts/BattleAiMisc.gd")
const BATTLE_AI_SKILL_EVAL := preload("res://scripts/BattleAiSkillEval.gd")
const BATTLE_AI_DEPLOY := preload("res://scripts/BattleAiDeploy.gd")
const BATTLE_RUN := preload("res://scripts/BattleRun.gd")
const BATTLE_BANISH := preload("res://scripts/BattleBanishReplay.gd")
const BATTLE_AI_MOVES := preload("res://scripts/BattleAiMoves.gd")
const BATTLE_APPLY_ACTION := preload("res://scripts/BattleApplyAction.gd")
const BATTLE_TARGETING := preload("res://scripts/BattleTargeting.gd")
const BATTLE_CHAIN_STEP := preload("res://scripts/BattleChainStep.gd")
const BATTLE_AI_SPELL := preload("res://scripts/BattleAiSpellActions.gd")
const BATTLE_AI_SKILL := preload("res://scripts/BattleAiSkillValues.gd")
const BATTLE_BF := preload("res://scripts/BattleBfTriggers.gd")
const BATTLE_RAD_TEXT := preload("res://scripts/BattleRadText.gd")
const BATTLE_HEURISTICS := preload("res://scripts/BattleHeuristics.gd")
const BATTLE_MECHANICS := preload("res://scripts/BattleMechanics.gd")
const BATTLE_CARD_EFFECTS := preload("res://scripts/BattleCardEffects.gd")
const BATTLE_ECHO := preload("res://scripts/BattleEcho.gd")
const BATTLE_MOVE_ACTIONS := preload("res://scripts/BattleMoveActions.gd")
const BATTLE_SCORING := preload("res://scripts/BattleScoring.gd")
const BATTLE_TURN := preload("res://scripts/BattleTurn.gd")
const BATTLE_DUEL_CHAIN := preload("res://scripts/BattleDuelChain.gd")
const BATTLE_POOLS := preload("res://scripts/BattlePools.gd")
const BATTLE_REPLAY := preload("res://scripts/BattleReplayOps.gd")
const BATTLE_EMPOWER := preload("res://scripts/BattleEmpower.gd")
const BATTLE_LEGEND := preload("res://scripts/BattleLegend.gd")
const BATTLE_AMBUSH := preload("res://scripts/BattleAmbush.gd")
const BATTLE_KEYWORDS := preload("res://scripts/BattleKeywords.gd")
const BATTLE_GEAR := preload("res://scripts/BattleGear.gd")
const BATTLE_PLAY := preload("res://scripts/BattlePlay.gd")
const BATTLE_RESPONSE := preload("res://scripts/BattleResponse.gd")
const BATTLE_CHAIN_FLOW := preload("res://scripts/BattleChainFlow.gd")
const BATTLE_TRIGGERS := preload("res://scripts/BattleTriggers.gd")
const BATTLE_DEATH := preload("res://scripts/BattleDeath.gd")
const BATTLE_PENDING := preload("res://scripts/BattlePendingUI.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
## RAD 全量补完效果表（74 张此前未接效果的卡），独立于主表便于逐卡核对卡面。
const RAD_EXT := preload("res://scripts/RadEffects.gd")
## 通用效果原语（draw / spawn_token / destroy_gear 等）：三个 dispatcher 共用一份实现。
const EFFECT_OPS := preload("res://scripts/EffectOps.gd")
## 效果运行时共享层（rad op 派发 / 未识别 op 记账）。
const EFFECT_RUNTIME := preload("res://scripts/EffectRuntime.gd")
## 目标选项枚举共享层（pending_target 候选 / 预测 / 移动落点 / 多段伤害选目标）。
const EFFECT_TARGETING := preload("res://scripts/EffectTargeting.gd")
## 单位移动共享层（移动解析 + 「当我移动时」触发组）。
const UNIT_MOVEMENT := preload("res://scripts/UnitMovement.gd")
const BATTLE_SNAPSHOT := preload("res://scripts/BattleSnapshot.gd")  # 复盘/联机快照序列化
## 链/对决结算共享层（链 tick、反制结算、战斗对决、挑选链收尾）。
const BATTLE_CHAIN := preload("res://scripts/BattleChain.gd")
const BATTLE_PRESENTATION := preload("res://scripts/BattlePresentation.gd")
const BATTLE_SETUP := preload("res://scripts/BattleSetup.gd")
## 计分 / 胜利判定共享层（计分入口、征服/据守得分钩子、胜负判定）。
const BATTLE_SCORE := preload("res://scripts/BattleScore.gd")
## 战斗结算共享层（showdown / 伤害结算收尾 / 替换链暂停续跑）。
const BATTLE_COMBAT := preload("res://scripts/BattleCombat.gd")
## 单位技能执行层（技能 op 分发 + 专用 helper）。
const BATTLE_SKILLS := preload("res://scripts/BattleSkills.gd")
## 动作空间（待决 actor / 选项枚举 / 执行 / 训练动作集）。
const ACTION_SPACE := preload("res://scripts/ActionSpace.gd")
## AI 主阶段规划共享层（决策入口 + 主规划 / 搜索老师）。
const AIPLANNER := preload("res://scripts/AIPlanner.gd")
## 效果表查找（按卡池优先级 / 别名 / 异画 / 模板展开）；缓存仍在 BattleSim。
const EFFECT_TABLE := preload("res://scripts/EffectTable.gd")
## 传奇效果补充表（按传奇名索引，覆盖各系列异画 / 重印 id）
const LEGEND_EXT := preload("res://scripts/LegendEffects.gd")
## 宇宙卡池补完表（按卡 id 索引，覆盖主线牌组之外的 VEN/SFD/UNL 卡）。
## 作为 eff_of / spell_of 的最后一级回落，优先级低于各卡池专属表。
const EXTRA := preload("res://scripts/ExtraEffects.gd")
## 卡组专用 AI 策略层（按传奇识别；只提供偏置/否决钩子，不改写通用启发式）。
const DeckAI := preload("res://scripts/DeckAI.gd")
## 指示物卡图 id（按卡名映射官方 token 图）。规则层与 UI 共用一份，
## 结算呈现事件（战斗击杀 / 炸弹 / 对手指向）也要带卡图，否则 cid 为空的
## 指示物与妖姬「镜像」复制体在弹窗里会变成空白/「?」。
const TOKEN_UNIT_ART := {
	"机器人": "sfd-t01",   # SFD-T01 Mech token（RiftAtlas tokens/Mech.webp）
	"随从": "ven-t04",
	"精灵": "unl-t07",
	"战鹰": "unl-t02",
	"映像": "unl-t06",
	# 黄沙士兵 SFD-T02 / 影分身与触手 VEN-T05 双面 token。
	"黄沙士兵": "sfd-t02",
	"影分身": "ven-t05",
	"触手": "ven-t05t",
}
const EffectFlow := preload("res://scripts/EffectFlow.gd")
## 学习型打分器（有 data/policy/<legend>.json 时接管决策）。
const PolicyScorer := preload("res://scripts/PolicyScorer.gd")
## 同文本重印/异画卡的效果表别名（自动生成，见 tests/audit_effects_full.gd）。
const EFFECT_ALIASES := preload("res://scripts/EffectAliases.gd").MAP
## 异画条目只差若干键时，从基准印刷补齐缺失键（变体已有键不覆盖）。
const VARIANT_BASES := preload("res://scripts/EffectAliases.gd").VARIANT_BASES
const CARD_TEMPLATES := preload("res://scripts/CardTemplates.gd")

## ---------- 效果数据（已拆分到 EffectData.gd，以下为兼容别名） ----------
## 保留旧常量名，BattleSim 内其余代码与外部引用无需改动。
const EFFECT_DATA := preload("res://scripts/EffectData.gd")
const EFFECTS := EFFECT_DATA.EFFECTS
const SPELLS := EFFECT_DATA.SPELLS
const VEN_EFFECTS := EFFECT_DATA.VEN_EFFECTS
const VEN_SPELLS := EFFECT_DATA.VEN_SPELLS
const VEN_GEAR := EFFECT_DATA.VEN_GEAR
const RAD_EFFECTS := EFFECT_DATA.RAD_EFFECTS
const RAD_SPELLS := EFFECT_DATA.RAD_SPELLS
const RAD_GEAR := EFFECT_DATA.RAD_GEAR
const SFD_EFFECTS := EFFECT_DATA.SFD_EFFECTS
const SFD_SPELLS := EFFECT_DATA.SFD_SPELLS
const SFD_GEAR := EFFECT_DATA.SFD_GEAR
const UNL_EFFECTS := EFFECT_DATA.UNL_EFFECTS
const UNL_SPELLS := EFFECT_DATA.UNL_SPELLS
const UNL_GEAR := EFFECT_DATA.UNL_GEAR
const EFFECT_TABLES := EFFECT_DATA.EFFECT_TABLES
const EFFECT_TABLE_ORDER := EFFECT_DATA.EFFECT_TABLE_ORDER
const COUNTER_SPELLS := EFFECT_DATA.COUNTER_SPELLS
const COUNTER_UNIT_TARGET_OPS := EFFECT_DATA.COUNTER_UNIT_TARGET_OPS
const SPELL_GEAR_PRECHAIN_OPS := EFFECT_DATA.SPELL_GEAR_PRECHAIN_OPS

## RAD 九位传奇的池内变体 id：宇宙构筑可能选中原始 id，统一折算到既有分支。
const RAD_LEGEND_CANON := {
	"时间刺客": "legend_rad_168_167",
	"爆破鬼才": "legend_rad_169_167",
	"铁铠冥魂": "legend_rad_170_167",
	"发条魔灵": "legend_rad_171_167",
	"纳祖芒荣耀": "legend_rad_172_167",
	"放逐之刃": "legend_rad_173_167",
	"星籁歌姬": "legend_rad_174_167",
	"痛苦之拥": "legend_rad_175_167",
	"德玛西亚皇子": "legend_rad_176_167",
}

## 异画 / 重印传奇 → 正主（按名称查补充表）。只影响效果查询，显示名与卡 id 不变。
const LEGEND_NAME_ALIAS := {
	"卡莎": "虚空之女",
	"阿狸": "九尾妖狐",
	"阿卡丽": "离群之刺",
	"伊芙琳": "痛苦之拥",
	"莉莉娅": "含羞蓓蕾",
	"艾翁": "翠神",
}
## 异画 / 重印传奇 → 正主 effect_id（专用代码按 effect 判定时使用）。
const LEGEND_EFFECT_ALIAS := {
	"legend_kda_002_004": "legend_rad_175_167",  # KDA 伊芙琳 = 痛苦之拥
	"legend_rad_153_167": "legend_rad_175_167",  # 痛苦之拥普通印刷 = 展示印刷
	"legend_sfd_242_221": "legend_sfd_185_221",  # 荣耀行刑官异画 = SFD-185
}

const W := 7
const H := 7
const BF_ROW := 3
const RIFT := 3
const DEPLOY := [5, 1]        # side 0 / side 1 部署行
const ADVANCE := [4, 2]
const HOME_ROWS := [6, 0]
const WIN_SCORE := 8
const NO_CTRL := -1
const START_HAND := 4              # 官方：起手 4 张
const DRAW_PER_TURN := 1           # 官方：Draw 阶段抽 1 张
const MULLIGAN_MAX := 2            # 官方：每局一次，最多换 2 张
enum FeprStage { IDLE, CONFIRM, EXECUTE, PASS, RESOLVE }
const RUNE_DECK_SIZE := 12         # 官方：符文牌堆恰好 12 张
const RUNES_PER_TURN := 2          # 官方：Channel 每回合召出 2 枚（后手首回合 3）
const HASTE_EXTRA := 1             # [急速] 额外法力；另需 1 枚对应色符能（见 haste_extra_cost）

## AI 每回合出牌张数**不受战术限制**。
## 官方规则 316.5.a：主阶段玩家可进行任意数量的自决行动，出牌张数只受法力/符能约束
## （`play_block_reason` 负责资源校验），没有任何「每回合最多 N 张」的规则。
## 此常量纯属**防死循环熔断**：万一某张牌打出后未离开手牌、又未被资源检查拦住，
## 循环会在此刹车，避免无头对局挂死。正常对局远达不到（一回合实际出牌 3–6 张）。
const AI_PLAYS_FUSE := 200



## ---------- VEN：强化（Empower） ----------
##
## 官方原文：「支付此费用：强化我。仅在未强化时可用。」
## 强化是一张单位/装备/传奇上的**可重复授予状态**（凯尔可强化 3 次）。
## 支付方式有四种，EFFECTS 里用 empower_cost 声明：
##   {"energy":N}            支付 N 法力
##   {"power":N,"domain":D}  支付 N 符能（指定领域 D；"own" = 该卡自身任一领域）
##   {"either":[A,B]}        二选一（军团掠阵兵「支付[1]或[C]」）
##   {"rune_reduce":N}       基础费用 N，每控制一枚符文减 1（凶暴的岩熊 [强化][12]）
##
## 返回空串 = 可支付；否则是拒绝原因。

func empower_cost_of(kw: Dictionary, s: int, u: Dictionary = {}) -> Dictionary:
	return BATTLE_EMPOWER.empower_cost_of(self, kw, s, u)
## 检查强化费用是否付得起（只判定不扣费）
func empower_block_reason(s: int, u: Dictionary) -> String:
	return BATTLE_EMPOWER.empower_block_reason(self, s, u)
func _cost_desc(opts: Array) -> String:
	return BATTLE_EMPOWER._cost_desc(self, opts)
## unit_scope = 该费用属于「单位或单位主动技」时，荒漠屠夫的限单位法力可抵付。
## restricted_scope = 该费用属于「打出单位/装备」（含废牌堆重播）：铁铠冥魂的
##   限用符能（rad_restricted_power）可抵付其符能费用（官方 FAQ 4）。
func _cost_affordable(s: int, cost: Dictionary, unit_scope: bool = false,
		gear_scope: bool = false, restricted_scope: bool = false) -> bool:
	return BATTLE_EMPOWER._cost_affordable(self, s, cost, unit_scope, gear_scope, restricted_scope)
## 伊泽瑞尔（官方 FAQ VEN 70-72）：你支付的可选额外费用减少 [1] 或 [A]。
## 只作用于「可以选择」的额外费用（[回响] / [急速] 等），不减免装配费用与 [法盾]。
func optional_extra_cost_reduce(s: int) -> int:
	return BATTLE_EMPOWER.optional_extra_cost_reduce(self, s)
## [急速] 的官方额外费用：1 点法力 + 1 枚与卡牌领域同色的符能
## （例如千尾监视者是灵光 → 回收 1 枚灵光符文）。
## 805.1.b.1：多色单位可用其中任一领域的符能（键 "a|b"）；
## 805.1.b.2：无特性单位按 [a]（任意色，域键为空）支付。
## 伊泽瑞尔等「可选额外费用 -[1]」先减法力，再减符能。
func haste_extra_cost(s: int, cid: String) -> Dictionary:
	return BATTLE_EMPOWER.haste_extra_cost(self, s, cid)
## 是否付得起 [急速] 的「基础费用 + 额外费用」（法力看总量，符能看对应色）。
func can_pay_haste(s: int, cid: String) -> bool:
	return BATTLE_EMPOWER.can_pay_haste(self, s, cid)
## 只检查 [急速] 的「额外费用」本身是否付得起（基础费用被其他效果无视时用，
## 例如时空裂隙把单位无视费用打回：规则 356.1.b.3 允许选择支付 [急速] 额外费用）。
func can_pay_haste_extra(s: int, cid: String) -> bool:
	return BATTLE_EMPOWER.can_pay_haste_extra(self, s, cid)
## 额外费用「将一件友方装备返回其所属手牌」（鹰翼中队 / 军团军需官）。
## 费用减免在 unit_energy_cost 里按装备区非空计算；这里在付款后真正执行返回。
func _pay_return_gear_cost(s: int, cid: String) -> void:
	return BATTLE_EMPOWER._pay_return_gear_cost(self, s, cid)
## 把可选额外费用的减免套到费用字典上：优先减法力，再减任意符能。
func _apply_optional_cost_reduce(s: int, cost: Dictionary) -> Dictionary:
	return BATTLE_EMPOWER._apply_optional_cost_reduce(self, s, cost)
## 支付强化费用（二选一时挑付得起的第一个）
## unit_scope = 单位费用：荒漠屠夫的限单位法力优先抵付法力部分。
func _pay_cost(s: int, cost: Dictionary, unit_scope: bool = false,
		gear_scope: bool = false) -> bool:
	return BATTLE_EMPOWER._pay_cost(self, s, cost, unit_scope, gear_scope)
## 实际支付：unit_scope 且有 unit_mana 时，先从限单位法力里扣掉法力部分。
func _pay_cost_single_with_unit_mana(s: int, cost: Dictionary, unit_scope: bool,
		gear_scope: bool = false) -> void:
	return BATTLE_EMPOWER._pay_cost_single_with_unit_mana(self, s, cost, unit_scope, gear_scope)
func _pay_single(s: int, cost: Dictionary, manual_cid: String = "",
		gear_scope: bool = false, restricted_scope: bool = false) -> void:
	return BATTLE_EMPOWER._pay_single(self, s, cost, manual_cid, gear_scope, restricted_scope)
## 把指定下标的场上符文回收进符文牌库底；返回其中「活跃」符文产生的浮空法力点数。
## grant_mana=false 用于「法力已在结算横置前预发」的支付路径，避免重复加池。
func _recycle_field_runes(s: int, field: Array, idxs: Array,
		grant_mana: bool = true) -> int:
	return BATTLE_EMPOWER._recycle_field_runes(self, s, field, idxs, grant_mana)
## 执行强化：支付 → 强化次数 +1 → 触发 [已强化] 生效时的一次性效果
## allow_free：由效果直接强化任意物体（旋风武者「翻出时强化此处一个物体」），
## 不要求目标有 [强化] 能力、不支付费用；若目标已 [已强化] 则不产生效果（规则 442.1.c）。
func do_empower(s: int, u: Dictionary, allow_free: bool = false) -> bool:
	return BATTLE_EMPOWER.do_empower(self, s, u, allow_free)
## 强化时的一次性效果（复用 apply_on_play 的 op 解释器，但目标限定到该单位）
func _run_empower_op(s: int, u: Dictionary, op: Dictionary) -> void:
	return BATTLE_EMPOWER._run_empower_op(self, s, u, op)
## 燃尽 Burn Out（规则 432）——「从主牌堆取牌但数量超过剩余」时触发的替换效果。
## 432.2 步骤：① 尽可能完成原本行动 ② 废牌堆回收至主牌堆并洗匀
##            ③ 选择一名对手使其获得 1 分 ④ 完成原本的剩余行动。
## 432.3：洗回后主牌堆仍空（废牌堆也空）→ 每次尝试都会再次燃尽，每次令一名对手 +1 分，
##        直至有人达到胜利得分（432.3.c.1：立即获胜，无需等清理步骤）。
## 返回值：true 表示洗回后主牌堆已有牌，调用方可继续原本行动。
func _burn_out(s: int) -> bool:
	return BATTLE_EMPOWER._burn_out(self, s)
## [燃烧]：把主牌堆顶 N 张放入废牌堆（官方 Burn）。
## 432.1.b：数量超过主牌堆剩余 → 尽可能放置，执行燃尽，再放置剩余。
func burn_cards(s: int, n: int) -> void:
	return BATTLE_EMPOWER.burn_cards(self, s, n)
## ---------- VEN：[获得] / [狩猎]/[等级] / [洞察] / [流转] ----------

## [获得] Add：补充费用资源（官方 Add）。
## 官方中文：「获得[1]」= 获得 1 点法力；「获得[C]」= 获得 1 点符能（任意领域）。
## 资源进入法力池/符能池，不再召出符文（见 add_resource）。


func add_resource(s: int, n_energy: int, n_power: int, power_domain: String = "") -> void:
	return BATTLE_EMPOWER.add_resource(self, s, n_energy, n_power, power_domain)
## UNL：唤醒（横置 → 准备）至多 N 枚已横置的符文。
func _ready_runes_n(s: int, n: int) -> int:
	return BATTLE_EMPOWER._ready_runes_n(self, s, n)
## [洞察] Predict：查看主牌堆顶 N 张，可回收任意张，其余按任意顺序放回。
## N = 1 时等同 OGN 的 [预知]。
func predict(s: int, n: int, cid: String,
		then_reveal_draw_if_spell: bool = false) -> void:
	return BATTLE_EMPOWER.predict(self, s, n, cid, then_reveal_draw_if_spell)
## [流转] Flow：可从废牌堆打出（付流转费用），打出后放逐。
## 官方：「你可以选择支付此牌的流转费用，以此将其从你的废牌堆中打出。然后将其放逐。」
func flow_block_reason(s: int, cid: String) -> String:
	return BATTLE_EMPOWER.flow_block_reason(self, s, cid)
## 从废牌堆打出（[流转]）：支付流转费用 → 打出 → 结算后放逐
func play_from_trash(s: int, cid: String, col: int) -> bool:
	return BATTLE_EMPOWER.play_from_trash(self, s, cid, col)
## ---------- UNL 第 14 批：废牌堆重播 / 重复执行 原语 ----------

## [鼓舞] Legion（Core Rules 812.1.c）：
## 「只要本回合由你 Finalize 过一张不同于该 Legion 卡的牌，该 Dependent Ability 即为 Active。」
## 注意「不同于该卡」——自己打出的这张牌不计入。
func legion_active(s: int, cid: String) -> bool:
	for c2 in (played_cids_this_turn[s] as Array):
		if String(c2) != cid:
			return true
	return false


## AI 模式下由 AI 代为决策的一侧（AI 永远在 side 1）；hotseat 两侧都是人类。
## 该侧是否由 AI 操作。默认 AI 模式只有 side 1；ai_sides=[true,false]
## 可把 side 0 交给 AI（战报继续 / 任意一侧接管）；ai_both_sides 仍是双 AI。
func _ai_side_of(s: int) -> bool:
	if s < 0 or s > 1:
		return false
	if ai_both_sides:
		return true
	if mode != "AI":
		return false
	if ai_sides.size() == 2:
		return bool(ai_sides[s])
	return s == 1


func _ai_decides(s: int) -> bool:
	return _ai_side_of(s)


## 该侧是否由真人操作（默认 AI 模式只有 side 0 是真人；热座两边都是真人）。
func _human_controls(s: int) -> bool:
	if not ui_reactions:
		return false
	if mode != "AI":
		return true
	return not _ai_side_of(s)


## 该侧是否由外部策略（PPO actor / BC 导出）接管待决。
## 与 _human_controls 的区别：不要求 ui_reactions，无头训练也成立。
func _policy_controls(s: int) -> bool:
	return external_pending_sides.has(s)


## UNL 第 15 批：找本方刚打出的「喷射球果」装备（按 cid 反查，兼容 [装配]/复制体）。
func _fruit_gear_uid(s: int, cid: String) -> int:
	var gl: Array = gear[s] as Array
	for i in range(gl.size() - 1, -1, -1):
		var g: Dictionary = gl[i] as Dictionary
		if String(g.get("cid", "")) == cid:
			return int(g.get("uid", -1))
	return -1


## 喷射球果：把一名敌方单位真实移动到指定格（不受「只能移动己方」限制）。
## 落点合法性按效果移动 355.4.a（不要求 [游走]/未横置）；
## 移动后不额外横置它（眩晕是另一段可选费用）。
func _fruit_move_enemy(s: int, uid: int, c: int, r: int) -> bool:
	var u := unit_by_id(uid)
	if u.is_empty() or int(u["side"]) == s:
		return false
	var legal := false
	for t in effect_move_cells(uid):
		if int((t as Dictionary).get("c", -1)) == c \
				and int((t as Dictionary).get("r", -1)) == r:
			legal = true
			break
	if not legal:
		return false
	var oc := int(u["col"])
	var orow := int(u["row"])
	# 必须走 place_unit：同步 u["loc"]（否则 loc_of/units_in_bf 仍读到旧战场）。
	var tbf := bf_of(c, r)
	_effect_move_to(u, LOC_BASE if tbf < 0 else ("bf%d" % tbf))
	recompute_control()
	legend_trigger("move_enemy", s, {"uid": uid})
	log_line("%s「喷射球果」把敌方「%s」从 (%d,%d) 移动到 (%d,%d)" % [
		side_name(s), card_name(String(u["cid"])), oc, orow, c, r], "good")
	return true


## 喷射球果三段链统一推进：resolve_target_index 的 fruit_* 分支都调这里。
## 彗 [精确]：「当我移动时，抽一张牌，然后弃置一张手牌。随后，根据被弃置卡牌
## 的类型：法术 — 抽一张牌；装备 — 让最多两枚符文变为活跃状态；单位 — 让我本
## 回合内 [S]+3。」挂 pending_discard（带 comet_uid），弃完在 resolve_discard 分支。
func _comet_on_move(s: int, u: Dictionary) -> void:
	draw_cards(s, 1)
	log_line("  「彗」移动 → 抽 1 张，随后弃置 1 张手牌（按弃牌类型触发后续）", "sys")
	if (ps[s]["hand"] as Array).is_empty():
		log_line("  「彗」：手牌为空 → 无弃置、无后续", "sys")
		return
	pending_discard = {"side": s, "count": 1, "cid": String(u["cid"]),
		"comet_uid": int(u["uid"])}
	if not _ai_decides(s):
		return
	# AI / 无头：按 auto_resolve_discard 的估值弃最没用的，并立即分支
	auto_resolve_discard(s)


func _comet_resolve_discard(s: int, removed: Array, comet_uid: int = -1) -> void:
	# removed[0] 为被弃置卡牌；按类型逐条生成内嵌触发。
	var dcid := String(removed[0]) if not removed.is_empty() else ""
	if dcid == "":
		return
	var dcard: Dictionary = cards.get(dcid, {})
	var ctype := primary_type(dcard)
	# 单位装备（散装机械魄罗等）同时满足「装备」和「单位」两条分支，
	# 不能只走 primary_type 的 Unit 分支（2026-12-03 维护者战报）。
	var is_spell := ctype == CT_SPELL
	var is_gear := ctype == CT_GEAR or is_unit_gear(dcid)
	var is_unit := ctype == CT_UNIT
	if not is_spell and not is_gear and not is_unit:
		log_line("  「彗」：弃置了「%s」→ 无类型分支" % card_name(dcid), "sys")
		return
	# FAQ 30：一张牌同时具有多类型时，每种类型是**各自的内嵌触发**。
	# 有结算链时逐条入链（同方多个触发由控制者决定顺序），对手可响应；
	# 无交互/无头路径直接按原顺序同步结算，保持旧回归口径。
	var items: Array = []
	if is_spell:
		items.append({"owner": s, "cid": dcid, "kind": "comet_discard_spell",
			"payload": {"discard_cid": dcid, "comet_uid": comet_uid}})
	if is_gear:
		items.append({"owner": s, "cid": dcid, "kind": "comet_discard_gear",
			"payload": {"discard_cid": dcid, "comet_uid": comet_uid}})
	if is_unit:
		items.append({"owner": s, "cid": dcid, "kind": "comet_discard_unit",
			"payload": {"discard_cid": dcid, "comet_uid": comet_uid}})
	if _use_trigger_chain():
		_place_trigger_items(items)
		return
	for it in items:
		_dispatch_trigger_item({"trigger_kind": String(it["kind"]), "side": s,
			"cid": dcid, "payload": (it["payload"] as Dictionary)})


func _comet_discard_spell_branch(s: int, dcid: String) -> void:
	draw_cards(s, 1)
	log_line("  「彗」：弃置了法术「%s」→ 抽 1 张牌" % card_name(dcid), "good")


func _comet_discard_gear_branch(s: int, dcid: String) -> void:
	# 装备分支：让最多两枚符文变为活跃；如果已经没有休眠符文，
	# 按维护者口径改为直接在该方法力池添加 1 点法力（每枚缺口 1 点）。
	var field: Array = ps[s]["rune_field"]
	var woken := 0
	var mana_gain := 0
	for _gi in range(2):
		var wi := -1
		for ri in range(field.size()):
			if bool((field[ri] as Dictionary).get("exhausted", false)):
				wi = ri
				break
		if wi >= 0:
			(field[wi] as Dictionary)["exhausted"] = false
			woken += 1
		else:
			mana_pool[s] = int(mana_pool[s]) + 1
			mana_gain += 1
	sync_rune_counters(s)
	log_line("  「彗」：弃置了装备「%s」→ %d 枚符文变为活跃%s" % [
		card_name(dcid), woken,
		("，%d 点法力入池" % mana_gain) if mana_gain > 0 else ""], "good")


func _comet_discard_unit_branch(s: int, dcid: String, comet_uid: int) -> void:
	var comet := unit_by_id(comet_uid)
	if not comet.is_empty():
		comet["buff_s"] = int(comet.get("buff_s", 0)) + 3
		log_line("  「彗」：弃置了单位「%s」→ 我本回合 [S]+3" % [
			card_name(dcid)], "good")
	else:
		log_line("  「彗」：弃置了单位，但彗已离场 → [S]+3 无处生效", "sys")


## 沙兵现身第二段：让其中最多两名变为活跃。人类/策略真实选择 0/1/2；
## AI / 无交互路径与旧口径一致，取最多两名。
func _resolve_sand_soldiers_ready(s: int, n: int, cid: String) -> void:
	if n <= 0:
		return
	if (_human_controls(s) or _policy_controls(s)) \
			and pending_target.is_empty() and pending_discard.is_empty() \
			and pending_peek.is_empty() and pending_counter.is_empty():
		var ss_opts: Array = []
		var ss_acts: Array = []
		for ss_n in [2, 1, 0]:
			if ss_n > n:
				continue
			ss_opts.append("唤醒 %d 名" % ss_n if ss_n > 0 else "不唤醒")
			ss_acts.append({"type": "sand_soldiers_ready", "n": ss_n, "s": s})
		pending_target = {"side": s, "kind": "choice", "cid": cid,
			"src_uid": -1,
			"title": "沙兵现身：要让几名黄沙士兵变为活跃？",
			"options": ss_opts, "option_actions": ss_acts}
		log_line("%s「%s」：打出 %d 名 2[S]「黄沙士兵」→ 等待选择唤醒数量" % [
			side_name(s), card_name(cid), n], "sys")
		changed.emit()
		return
	var rdy := 0
	for u in units:
		if rdy >= 2:
			break
		if (int(u["side"]) == s and bool(u.get("is_token", false))
				and String((u.get("card", {}) as Dictionary).get("name", "")) == "黄沙士兵"
				and bool(u.get("exhausted", false))):
			u["exhausted"] = false
			rdy += 1
	log_line("%s「%s」：按装备数打出 %d 名 2[S]「黄沙士兵」，其中 %d 名变为活跃" % [
		side_name(s), card_name(cid), n, rdy], "good")


## 实现见 BattleSkills。
func _gatekeeper_targets(us: int, uid: int) -> Array:
	return BATTLE_SKILLS._gatekeeper_targets(self, us, uid)


## 搜魔人巡管 [精确]：对手把多名单位同时移动到我所在战场时，
## 除第一名外每名各须额外支付 1 枚 [A]。返回该名需额外支付的数量。
## ordinal 从 1 计（第一名免费）；覆盖边界：仅对显式走批量移动收口的效果生效。
func group_move_tax_due(mover: int, bf: int, ordinal: int) -> int:
	if ordinal <= 1 or bf < 0:
		return 0
	for u in units:
		if int(u["side"]) == 1 - mover and bf_of(int(u["col"]), int(u["row"])) == bf \
				and bool(eff_of(String(u["cid"])).get("group_move_tax", false)):
			return ordinal - 1
	return 0


func _fruit_advance(s: int, idx: int) -> bool:
	var pt: Dictionary = pending_target
	var kind := String(pt.get("kind", ""))
	var cid := String(pt.get("cid", ""))
	var gu := int(pt.get("gear_uid", -1))
	if kind == "fruit_move_choice":
		if idx != 0:
			log_line("%s 选择不移动敌方单位 → 「喷射球果」留在场上" % side_name(s), "sys")
			pending_target = {}
			changed.emit()
			return true
		var foes: Array = []
		for fu in units:
			if int(fu["side"]) != s:
				foes.append(int(fu["uid"]))
		if foes.is_empty():
			pending_target = {}
			changed.emit()
			return true
		pending_target = {"side": s, "kind": "fruit_pick_unit", "cid": cid,
			"gear_uid": gu, "options": foes,
			"title": "喷射球果 · 选择要移动的敌方单位",
			"hint": "官方原文：你可以选择移动一名敌方单位。"}
		changed.emit()
		return true
	if kind == "fruit_pick_unit":
		var opts: Array = pt.get("options", []) as Array
		if idx < 0 or idx >= opts.size():
			return false
		var uid := int(opts[idx])
		# 效果移动 355.4.a：不要求 [游走]/未横置，基地 ↔ 战场 ↔ 任意其他战场均可。
		var cells: Array = effect_move_cells(uid)
		if cells.is_empty():
			log_line("「喷射球果」：所选敌方单位没有合法落点 → 效果空放" % [], "sys")
			pending_target = {}
			changed.emit()
			return true
		var dest_opts: Array = []
		for cl in cells:
			var cd: Dictionary = cl as Dictionary
			var cc := int(cd.get("c", -1))
			var rr := int(cd.get("r", -1))
			var lab := "格 (%d,%d)" % [cc, rr]
			var bf := bf_of(cc, rr)
			if bf >= 0:
				lab = "%s · 格 (%d,%d)" % [bf_label(bf), cc, rr]
			elif rr == DEPLOY[int(unit_by_id(uid).get("side", 0))]:
				lab = "基地 · 格 (%d,%d)" % [cc, rr]
			if bool(cd.get("attack", false)):
				lab += "（进入敌方战场）"
			dest_opts.append(lab)
		pending_target = {"side": s, "kind": "fruit_pick_dest", "cid": cid,
			"gear_uid": gu, "moved_uid": uid, "cells": cells,
			"options": dest_opts,
			"title": "喷射球果 · 选择移动落点",
			"hint": "官方原文：移动一名敌方单位（落点必须合法）。"}
		changed.emit()
		return true
	if kind == "fruit_pick_dest":
		var cells2: Array = pt.get("cells", []) as Array
		if idx < 0 or idx >= cells2.size():
			return false
		var cell: Dictionary = cells2[idx] as Dictionary
		var muid := int(pt.get("moved_uid", -1))
		if not _fruit_move_enemy(s, muid, int(cell.get("c", -1)), int(cell.get("r", -1))):
			log_line("「喷射球果」：移动落点已失效 → 效果空放" % [], "sys")
			pending_target = {}
			changed.emit()
			return true
		fx_push("fruit_move", {"cid": cid, "name": card_name(cid),
			"target": card_name(String(unit_by_id(muid).get("cid", ""))),
			"cell": "%d,%d" % [int(cell.get("c", -1)), int(cell.get("r", -1))], "side": s})
		pending_target = {"side": s, "kind": "fruit_stun_choice", "cid": cid,
			"gear_uid": gu, "moved_uid": muid,
			"options": ["让此牌变为休眠，[眩晕]该单位", "不眩晕"],
			"title": "喷射球果 · 是否休眠本牌以眩晕",
			"hint": "官方原文：当你移动一名敌方单位时，你可以选择让此牌变为休眠状态，以此[眩晕]该敌方单位。"}
		changed.emit()
		return true
	if kind == "fruit_stun_choice":
		var tuid := int(pt.get("moved_uid", -1))
		var tu := unit_by_id(tuid)
		if idx == 0 and not tu.is_empty():
			var fg := gear_by_uid(gu)
			if not fg.is_empty():
				fg["exhausted"] = true
			tu["stunned"] = true
			legend_trigger("stun_enemy", s, {"uid": tuid})
			log_line("%s「喷射球果」变为休眠 → [眩晕]刚移动的「%s」（本回合无法造成战斗伤害）" % [
				side_name(s), card_name(String(tu["cid"]))], "good")
			fx_push("fruit_stun", {"cid": cid, "name": card_name(cid),
				"target": card_name(String(tu["cid"])), "side": s})
		else:
			log_line("%s 选择不休眠「喷射球果」→ 不 [眩晕]" % side_name(s), "sys")
		pending_target = {}
		changed.emit()
		return true
	return false


## 从自己的废牌堆再次打出指定卡牌（第 14 批通用原语）。
## 官方对应：
##   · 涌泉之恨「以此将此牌从废牌堆中打出」（法术重播，结算后再次进废牌堆）
##   · 不死军团「将我从废牌堆中打出」（单位重进战场）
## mode: "spell" | "unit"
## opts: {ops_override:Array}
func play_from_trash_generic(s: int, cid: String, cost: Dictionary, mode: String,
		opts: Dictionary = {}) -> bool:
	if trash_replay_depth >= 8:
		log_line("「%s」：废牌堆重播链过深（上限 8）→ 停止" % card_name(cid), "sys")
		return false
	var c: Dictionary = cards.get(cid, {})
	if c.is_empty():
		log_line("「%s」：卡面数据缺失 → 无法从废牌堆打出" % card_name(cid), "sys")
		return false
	var restricted_ok := mode != "spell"
	if not cost.is_empty():
		if not _cost_affordable(s, cost, false, false, restricted_ok):
			log_line("%s：费用不足（%s）→ 无法从废牌堆打出「%s」" % [
				side_name(s), _cost_desc([cost]), card_name(cid)], "sys")
			return false
		_pay_single(s, cost, "", false, restricted_ok)
		sync_rune_counters(s)
	var trash: Array = ps[s]["trash"]
	var at := trash.rfind(cid)
	if at < 0:
		log_line("「%s」已不在废牌堆 → 无法重播" % card_name(cid), "sys")
		return false
	trash.remove_at(at)
	log_line("%s 从废牌堆打出「%s」· 费用 %s" % [
		side_name(s), card_name(cid),
		(_cost_desc([cost]) if not cost.is_empty() else "无")], "gold")
	fx_push("trash_replay", {"cid": cid, "name": card_name(cid),
		"cost": (_cost_desc([cost]) if not cost.is_empty() else "无"),
		"mode": mode, "side": s})
	trash_replay_depth += 1
	if mode == "spell":
		# 法术：与常规打出同一条结算路径（选目标 → 结算 → 再次进废牌堆）
		pending_spell = {"side": s, "cid": cid}
		spell_damage_hits[cid] = 0
		var ops: Array = opts.get("ops_override", []) as Array
		_apply_spell(s, cid, ops)
		if pending_target.is_empty() and pending_peek.is_empty() \
				and pending_discard.is_empty() and pending_repeat_exec.is_empty():
			_finish_spell(s, cid)
			if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == cid:
				pending_spell = {}
		spell_played_this_turn[s] = int(spell_played_this_turn[s]) + 1
		_on_spell_cast_triggers(s, cid, 0)
	elif mode == "gear":
		# 装备：从废牌堆进入装备区（细心的修复师「以[C]费用将我打出」）。
		var pay_g: Dictionary = {"energy": int(cost.get("energy", 0)),
			"power": int(cost.get("power", 0)),
			"domain": String(cost.get("domain", ""))}
		_enter_gear(s, cid, c, eff_of(cid), pay_g)
	else:
		# 单位：直接放到基地（费用已付，跳过手牌路径）
		var new_uid := uid_seq
		uid_seq += 1
		units.append({
			"uid": new_uid, "cid": cid, "side": s, "col": _first_deploy_col(s),
			"row": DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
			"move_count": 0, "immune": false, "card": c, "empowered": 0
		})
		_apply_offhand_entry(s, units[units.size() - 1])
		legend_trigger("play_outside_hand", s, {"cid": cid})
		apply_on_play(s, c, new_uid)
	_note_card_played(s, cid)
	trash_replay_depth -= 1
	recompute_control()
	changed.emit()
	return true


## 从废牌堆「打出单位」的合法落点：基地 + open_bf_cells 允许的战场。
## 卡面只说「打出」，应按正常打出规则选落点；旧实现硬编码到基地
## （2026-12-04 维护者：咂魂者拉人应该能打战场，不是非要基地）。
func trash_play_dest_cells(s: int, cid: String) -> Array:
	var out: Array = [{
		"c": _first_deploy_col(s), "r": DEPLOY[s], "bf": -1, "label": "基地",
	}]
	var seen := {}
	for cell_v in open_bf_cells(s, cid):
		var cell: Dictionary = cell_v
		var bf := bf_of(int(cell["c"]), int(cell["r"]))
		if bf < 0 or seen.has(bf):
			continue
		seen[bf] = true
		out.append({"c": int(cell["c"]), "r": int(cell["r"]), "bf": bf,
			"label": bf_label(bf)})
	return out


## 真正把废牌堆单位放到指定格：咂魂者只付符能、强行复活免费；
## 进场休眠，照常触发打出/离手效果。
func _trash_play_place(s: int, cid: String, cell: Dictionary, mode: String,
		src_uid: int, src_name: String) -> bool:
	var tc: Dictionary = cards.get(cid, {})
	if tc.is_empty() or not _is_unit_card(cid):
		log_line("%s「%s」：所选牌不是单位 → 效果取消" % [side_name(s), src_name], "sys")
		return false
	var pay_pw := 0
	if mode == "power":
		var pw := int(tc.get("power", 0))
		var pd := domain_key_of(tc)
		if pw > 0 and field_runes_of(s, pd) < pw:
			log_line("%s「%s」：符能不足（需 %d 枚%s符文），无法打出「%s」" % [
				side_name(s), src_name, pw, domain_label(pd), card_name(cid)], "sys")
			return false
		var pay_card: Dictionary = tc.duplicate()
		pay_card["energy"] = 0
		pay_card["_no_dynamic_cost"] = true
		var pay3: Dictionary = spend_runes(s, pay_card, 0)
		pay_pw = int(pay3.get("power", 0))
	var tr: Array = ps[s]["trash"]
	var at := tr.rfind(cid)
	if at < 0:
		log_line("%s「%s」：所选牌已不在废牌堆 → 效果取消" % [side_name(s), src_name], "sys")
		return false
	tr.remove_at(at)
	var bf := int(cell.get("bf", -1))
	var new_uid := uid_seq
	uid_seq += 1
	units.append({
		"uid": new_uid, "cid": cid, "side": s,
		"col": int(cell.get("c", _first_deploy_col(s))),
		"row": int(cell.get("r", DEPLOY[s])),
		"loc": "base" if bf < 0 else ("bf%d" % bf),
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": tc, "empowered": 0,
	})
	var where := "基地" if bf < 0 else bf_label(bf)
	if mode == "power":
		log_line("%s「%s」：从废牌堆打出「%s」到%s（无视法力，支付符能 %d）" % [
			side_name(s), src_name, card_name(cid), where, pay_pw], "good")
	else:
		log_line("%s「%s」：从废牌堆打出「%s」到%s（无视费用）" % [
			side_name(s), src_name, card_name(cid), where], "good")
	_apply_offhand_entry(s, units[units.size() - 1])
	legend_trigger("play_outside_hand", s, {"cid": cid})
	apply_on_play(s, tc, new_uid)
	recompute_control()
	changed.emit()
	return true


## 选好废牌堆单位后：人类弹落点选择（基地/己方战场），AI 直接按铺场启发式落地。
func _begin_trash_unit_place(s: int, cid: String, mode: String, src_uid: int,
		src_cid: String) -> void:
	var tc: Dictionary = cards.get(cid, {})
	if tc.is_empty() or not _is_unit_card(cid):
		log_line("%s：所选牌不是单位 → 效果取消" % side_name(s), "sys")
		return
	if mode == "power":
		var pw := int(tc.get("power", 0))
		if pw > 0 and field_runes_of(s, domain_key_of(tc)) < pw:
			log_line("%s：符能不足，无法从废牌堆打出「%s」" % [
				side_name(s), card_name(cid)], "sys")
			return
	var cells := trash_play_dest_cells(s, cid)
	var sname := card_name(src_cid) if src_cid != "" else "效果"
	if _ai_decides(s):
		_trash_play_place(s, cid, cells[_ai_trash_play_dest(s, cid, cells)],
			mode, src_uid, sname)
		return
	if cells.size() <= 1:
		_trash_play_place(s, cid, cells[0], mode, src_uid, sname)
		return
	var labels: Array = []
	var acts: Array = []
	for cell_v in cells:
		var cell: Dictionary = cell_v
		labels.append(String(cell["label"]))
		acts.append({"type": "trash_place", "s": s, "cid": cid, "mode": mode,
			"cell": cell, "src_uid": src_uid, "src_cid": src_cid})
	pending_target = {"side": s, "kind": "choice", "src_uid": src_uid,
		"cid": src_cid, "options": labels, "option_actions": acts,
		"title": "从废牌堆打出「%s」· 选择落点" % card_name(cid),
		"description": "按正常打出规则选择落点：基地，或你控制的战场（增援）。"}
	changed.emit()


## AI 的废牌堆单位落点：沿用 _ai_deploy_col（基地/增援），映射回 cells 下标。
func _ai_trash_play_dest(s: int, cid: String, cells: Array) -> int:
	if cells.size() <= 1:
		return 0
	var col := _ai_deploy_col(s, cards.get(cid, {}))
	var pick_bf := unit_play_landing_bf(s, cid, col)
	if pick_bf >= 0:
		for i in range(cells.size()):
			if int((cells[i] as Dictionary).get("bf", -1)) == pick_bf:
				return i
	return 0


## 挂起 / 排队一次「从废牌堆重播」的确认（涌泉之恨 / 不死军团）。
func request_trash_replay(s: int, cid: String, cost: Dictionary, mode: String,
		opts: Dictionary = {}, title: String = "", hint: String = "") -> void:
	return BATTLE_REPLAY.request_trash_replay(self, s, cid, cost, mode, opts, title, hint)
## 队列中的下一条重播请求上位。
func _promote_trash_replay() -> void:
	return BATTLE_REPLAY._promote_trash_replay(self)
## 玩家确认「从废牌堆重播」：接受 = 付费用并打出；拒绝 = 放弃。
## cid 为空时用待决状态里记录的卡（多候选时由界面指定具体一张）。
func resolve_trash_replay(s: int, accept: bool, cid: String = "") -> bool:
	return BATTLE_REPLAY.resolve_trash_replay(self, s, accept, cid)
## AI 侧自动决策「是否支付费用从废牌堆重播」：能付则付。
func auto_resolve_trash_replay(s: int) -> void:
	return BATTLE_REPLAY.auto_resolve_trash_replay(self, s)
## 可从自己废牌堆「打出自己」的候选卡（不死军团等）。
## 官方：卡面写着「将我从废牌堆中打出」的能力，在卡位于废牌堆时生效；
## [鼓舞] 条件成立（Core Rules 812.1.c）且费用付得起时可激活。
func trash_self_replay_candidates(s: int) -> Array:
	return BATTLE_REPLAY.trash_self_replay_candidates(self, s)
## 废牌堆里出现「可打出自己」的牌时挂起确认。
## 官方时机：这类能力没有 [反应]/[迅捷] 标记 → 只能在控制者自己的主阶段激活。
func _offer_trash_self_replays(s: int) -> void:
	return BATTLE_REPLAY._offer_trash_self_replays(self, s)
## 挂起 / 排队一次「重复执行本法术」的确认（曼舞手雷）。
## 官方 Core Rules 820.3.a：重复执行效果不等于重新施放，整张牌只算施放一次。
func request_repeat_exec(s: int, owner_side: int, cid: String, n: int, base_n: int,
		cost: Dictionary, title: String = "", hint: String = "") -> void:
	return BATTLE_REPLAY.request_repeat_exec(self, s, owner_side, cid, n, base_n, cost, title, hint)
## 决定方确认「重复执行」：接受 = 付费用并由决定方重新指定目标；拒绝 = 放弃。
func resolve_repeat_exec(s: int, accept: bool) -> bool:
	return BATTLE_REPLAY.resolve_repeat_exec(self, s, accept)
## AI 侧自动决策「是否支付费用重复执行」：能付则付。
func auto_resolve_repeat_exec(s: int) -> void:
	return BATTLE_REPLAY.auto_resolve_repeat_exec(self, s)
## 把挂起的「从废牌堆重播」请求转成待决确认。
## 法术有两条结算路径：play_card → _finish_spell（结算后进废牌堆）
## 与 play_spell（旧路径，打出即进废牌堆）→ 都在这里统一转正。
func _promote_replay_req(default_side: int, only_cid: String = "") -> void:
	return BATTLE_REPLAY._promote_replay_req(self, default_side, only_cid)
## 法术收尾（重复执行链走完 / 无人追加时）：由法术控制者结算进废牌堆。
func _finish_spell_owner(owner_side: int, cid: String) -> void:
	return BATTLE_REPLAY._finish_spell_owner(self, owner_side, cid)
## [狩猎] Hunt：征服/据守时获得经验
func hunt_on_score(s: int, bf: int) -> void:
	return BATTLE_REPLAY.hunt_on_score(self, s, bf)
## [等级] Level：经验 ≥ N 时获得附加能力（checked 动态）
func level_bonus_s(u: Dictionary) -> int:
	return BATTLE_REPLAY.level_bonus_s(self, u)
## [等级] 是否已达标（单位）
func unit_level_ok(u: Dictionary) -> bool:
	return BATTLE_REPLAY.unit_level_ok(self, u)
## [等级] 是否达标（按卡 id + 所属方）
func level_of_card_ok(s: int, cid: String) -> bool:
	return BATTLE_REPLAY.level_of_card_ok(self, s, cid)
## UNL 啃啃：对手是否控制着任意一名被眩晕的单位。
func _opp_has_stunned_unit(s: int) -> bool:
	return BATTLE_REPLAY._opp_has_stunned_unit(self, s)
## UNL：你打出法术后的触发（传承者雷芙纳：法术费用 ≥N → 我变为活跃）。
## 烬 [精确]：替代费用是否可用——本回合已消耗 ≥4 法力打出一个法术（单次）。
## 返回替代费用 spec（{"min_spell_cost":4, "power":1, "domain":"mind"}），不可用返回 {}。
func _jhin_alt_cost(s: int, cid: String) -> Dictionary:
	return BATTLE_REPLAY._jhin_alt_cost(self, s, cid)
func _on_spell_cast_triggers(s: int, cid: String, paid_energy: int) -> void:
	return BATTLE_REPLAY._on_spell_cast_triggers(self, s, cid, paid_energy)
## 约德尔探险家：当你打出一张符能费用 ≥N 的卡牌时 → 抽 1 张。
func _on_power_card_triggers(s: int, cid: String, power_paid: int) -> void:
	return BATTLE_REPLAY._on_power_card_triggers(self, s, cid, power_paid)
## ---------- VEN：法术 / 装备 出牌路径 ----------

## 法术：官方规则「按描述效果执行，随后放入废牌堆。法术不会留在场上」。
## 若效果需要选择目标，先挂 pending_target，等目标选定后再结算并入废牌堆。
## pending_spell 记录「正在结算中的法术」，用于结算完成后的收尾。
var pending_spell: Dictionary = {}
## 菲兹：本次链上法术结算后应回收进牌库底（而不是进废牌堆）。
var _trash_spell_recycle_cid: String = ""
## 本次施放是否「从废牌堆无视法力重放」的法术（菲兹）→ 用于收尾幂等：
## 同一张牌在一次施放里只能收尾一次（挑选链完成时一次、回到 _continue_play_spell_card
## 再一次会把它重复塞进废牌堆）。
var _trash_replay_cid: String = ""


## 战场对法术费用的修正（VEN）。
##   · 神秘星旋 ven-160：法术对决中，拥有 [反应]（含 [待命]/[潜伏]）的牌额外支付 [A]。
##   · 沙蚀墓穴 ven-164：以该处友方单位为目标的法术费用减少 [A]。
## 返回 {"power_any_extra": N, "power_reduce": M}。
func _bf_spell_cost_mod(s: int, cid: String) -> Dictionary:
	var mod := {"power_any_extra": 0, "power_reduce": 0}
	var c: Dictionary = cards.get(cid, {})
	if not _is_spell_card(c):
		return mod
	var tf := _timing_flags(cid)
	var eff := eff_of(cid)
	var reaction_like := bool(tf.get("reaction", false)) \
		or bool(eff.get("ambush", false)) or bool(eff.get("hidden", false))
	for b in range(3 if pit_active else 2):
		var bid := bf_id(b)
		# 神秘星旋：法术对决进行中（结算链非空）时，[反应] 牌 +[A]。
		if bid == "ven-160-166" and reaction_like and chain_depth() > 0:
			mod["power_any_extra"] = int(mod["power_any_extra"]) + 1
		# 沙蚀墓穴：只有目标已经确定（反应预选等）且是「此处的友方单位」才减 [A]。
		# 主动施法在付费时还没选目标，不走这里；由目标选定后的 _sandswept_refund 返还。
		if bid == "ven-164-166" and _prechain_target >= 0:
			var tt := unit_by_id(_prechain_target)
			if not tt.is_empty() and int(tt.get("side", -1)) == s \
					and bf_of(int(tt.get("col", -1)), int(tt.get("row", -1))) == b:
				mod["power_reduce"] = int(mod["power_reduce"]) + 1
	return mod


## 沙蚀墓穴的「目标确定后返还」：主动施法先按全费支付，选定此处友方目标后退 1 符能。
## 只对本次施放生效（last_play_extra 记录 cid），同一法术最多返还一次。
func _sandswept_refund(s: int, cid: String, t: Dictionary) -> bool:
	if cid == "" or t.is_empty():
		return false
	if String(last_play_extra.get("sandswept_cid", "")) != cid:
		return false
	if bool(last_play_extra.get("sandswept_refunded", false)):
		return false
	var cd: Dictionary = cards.get(cid, {})
	if cd.is_empty() or not _is_spell_card(cd):
		return false
	# 只有真有符能费用的法术才需要这次返还（[A] 减不到 0 费法术）。
	if int(cd.get("power", 0)) <= 0:
		return false
	if int(t.get("side", -1)) != s:
		return false
	var b := bf_of(int(t.get("col", -1)), int(t.get("row", -1)))
	if b < 0 or bf_id(b) != "ven-164-166":
		return false
	power_pool[s][""] = int((power_pool[s] as Dictionary).get("", 0)) + 1
	last_play_extra["sandswept_refunded"] = true
	log_line("  沙蚀墓穴：以此处友方「%s」为目标 → 费用 -[A]（返还 1 符能）" % [
		card_name(String(t.get("cid", "")))], "good")
	return true


func _play_spell(hi: int, cid: String, c: Dictionary, eff: Dictionary) -> bool:
	if bool(spell_ban[side]) or not pending_counter.is_empty():
		return false
	if _spell_name_banned_for(side, cid):
		log_line("%s 无法打出「%s」：对手的「坠落猫咪」已宣告禁止此法术" % [
			side_name(side), card_name(cid)], "sys")
		return false
	last_cast_countered = false
	var p: Dictionary = ps[side]
	# 法术费用减免（狂暴龙怪 -5 / 实干研究员 -1/[A]）已在 spend_runes 内处理
	var spell_c := c
	# 神秘星旋 / 沙蚀墓穴：按 [A]（回收任意符文）修正费用，而不是法力。
	var bf_mod := _bf_spell_cost_mod(side, cid)
	var bf_any := int(bf_mod.get("power_any_extra", 0))
	var bf_red := int(bf_mod.get("power_reduce", 0))
	if bf_any > 0 or bf_red > 0:
		spell_c = c.duplicate(true)
		if bf_red > 0:
			spell_c["power"] = maxi(0, int(spell_c.get("power", 0)) - bf_red)
		if bf_any > 0:
			spell_c["power_any_extra"] = bf_any
	# 荣耀召唤：已用「消耗增益」支付 → 无视本牌费用。
	# 注意：spend_runes 对法术按卡面 id 重算费用，光改 spell_c 的 energy 不生效，
	# 付钱那一步必须显式跳过（见下面的 pay）。
	var ignore_cost := bool(play_extra.get("ignore_cost", false))
	if ignore_cost:
		spell_c = c.duplicate(true)
		spell_c["energy"] = 0
		spell_c["power"] = 0
		spell_c["power_any_extra"] = 0
	# 星籁歌姬：可选「休眠我 + 3 名友方单位」作为额外费用 → 本法术费用 -2。
	# 减费走 spend_runes 的 discount 参数：它对法术会按卡面重算费用，改 spell_c 无效。
	var siren_use := 0
	if int(siren_discount[side]) > 0:
		siren_use = int(siren_discount[side])
		log_line("  传奇「星籁歌姬」：额外休眠费用已支付 → 本法术费用 -%d" % [
			int(siren_discount[side])], "gold")
		siren_discount[side] = 0
	elif not ignore_cost and not bool(siren_skip[side]) \
			and _siren_discount_available(side, cid):
		if _human_controls(side) or _policy_controls(side):
			pending_siren_play = {"side": side, "hi": hi, "cid": cid}
			pending_target = {"side": side, "kind": "choice", "cid": cid,
				"src_uid": -1,
				"options": ["休眠传奇 + 3 名友方单位 → 本法术费用 -2", "不发动"],
				"option_actions": [
					{"type": "legend_siren_confirm", "s": side},
					{"type": "legend_siren_skip", "s": side}],
				"title": "星籁歌姬：是否用传奇减费？",
				"description": "卡面：你可以选择让我及三名友方单位变为休眠状态，作为打出此法术的额外费用，以此让该法术的费用减少 [2]。"}
			log_line("%s：传奇「星籁歌姬」可减费 → 等待确认" % side_name(side), "sys")
			changed.emit()
			return true
		# AI：付不起或费用较高时才用（避免为了小法术睡三名单 位）
		if not _cost_affordable(side, spell_c) or int(c.get("energy", 0)) >= 5:
			_apply_legend_siren(side)
			siren_use = int(siren_discount[side])
			siren_discount[side] = 0
	# 玩家这次放弃了减费：可打出性校验是「按会付」算的，这里补一次真实校验，
	# 只能靠 -2 才够得着的法术不能静默少付。
	if siren_use == 0 and bool(siren_skip[side]) and not ignore_cost \
			and play_block_reason(side, cid) != "":
		siren_skip[side] = false
		log_line("%s「%s」：放弃星籁歌姬减费后法力不足 → 取消打出" % [
			side_name(side), card_name(cid)], "sys")
		return false
	siren_skip[side] = false
	var pay: Dictionary = {"energy": 0, "power": 0} \
		if ignore_cost else spend_runes(side, spell_c, 0, siren_use)
	last_play_extra["sandswept_cid"] = cid
	last_play_extra["sandswept_refunded"] = bf_red > 0 or ignore_cost
	_pay_return_gear_cost(side, cid)
	# FAQ 5 / 357.1-357.2：法力/符能付完后再付「摧毁友方单位」。
	_resolve_deferred_destroy_cost(side, cid)
	_resolve_deferred_extra_destroy_cost(side, cid)
	(p["hand"] as Array).remove_at(hi)
	_fx_notify_play(side, cid, pay)
	log_line("%s 打出法术「%s」· 法力 %d%s" % [
		side_name(side), card_name(cid), int(pay["energy"]),
		(" + 符能 %d" % int(pay["power"])) if int(pay["power"]) > 0 else ""], "good")
	# 约德尔探险家：打出高符能费用卡牌的触发
	_on_power_card_triggers(side, cid, int(pay["power"]))
	# 先结算效果：apply_on_play 可能挂起 pending_target（需要选目标）
	pending_spell = {"side": side, "cid": cid}
	# 邪鸦魔典：「下一个法术」的伤害加成在打出时消耗（即使被反制也算用掉）。
	cast_spell_damage_plus[side] = int(next_spell_damage_plus[side])
	next_spell_damage_plus[side] = 0
	# UNL 第 14 批：本次施放重新开始统计「此法术已造成伤害次数」（曼舞手雷）
	spell_damage_hits[cid] = 0
	# [反应] 窗口：对手可在效果结算前无效化本法术。
	if _open_counter_window(side, cid, int(pay["energy"]), "_play_spell", false):
		return true
	_continue_play_spell_card(side, cid, int(pay["energy"]))
	return true


## _play_spell 的结算段（也可能由「放行反制」后恢复执行）
func _continue_play_spell_card(s: int, cid: String, paid_energy: int) -> void:
	var c: Dictionary = cards[cid]
	var gate_echo := int(next_spell_echo[s]) > 0
	if gate_echo:
		next_spell_echo[s] = 0
		log_line("  「预时之门」：本回合下一个法术获得 [回响]（需选择性支付）", "good")
	# 该入口不提供 [回响] 付费选项 → 只消耗授权，不再免费重复结算。
	spell_echo_this_cast = false
	spell_echo_suppress = false
	apply_on_play(s, c, -1)
	spell_echo_this_cast = false
	# 若效果未挂起待选目标，则立即收尾进废牌堆
	# UNL 第 14 批：曼舞手雷的「重复执行」待决期间，法术仍留在链上，不进废牌堆
	# 菲兹路径：效果内部的挑选链/选目标可能已经收尾过（回收标记被消费），
	# 此时不能再收尾，否则同一张法术会被 to_trash 塞回废牌堆（牌库+废牌堆各一张）。
	var fz_already_closed := _trash_replay_cid == cid and _trash_spell_recycle_cid != cid
	if pending_target.is_empty() and pending_peek.is_empty() \
			and pending_discard.is_empty() and pending_repeat_exec.is_empty() \
			and not fz_already_closed:
		_finish_spell(s, cid)
	if _trash_replay_cid == cid:
		_trash_replay_cid = ""
	_on_spell_cast_triggers(s, cid, paid_energy)
	recompute_control()
	changed.emit()


## 法术结算收尾：进废牌堆（[流转] 打出则改为放逐）
func _finish_spell(s: int, cid: String) -> void:
	# 完美谢幕重复结算：整张牌只在第一次收尾时进废牌堆，后续重复不再重复送牌。
	if not echo_repeat.is_empty() and String(echo_repeat.get("cid", "")) == cid:
		if bool(echo_repeat.get("card_moved", false)):
			if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == cid:
				pending_spell = {}
			return
		echo_repeat["card_moved"] = true
	# 所有权不随控制权变更（灵魂折镜）：结算后的法术回到确认者/所有者的牌堆。
	var owner := s
	if _spell_owner_override.has(cid):
		owner = int(_spell_owner_override[cid])
		_spell_owner_override.erase(cid)
	var eff := eff_of(cid)
	# 凯南：以 [流转] 从废牌堆打出的法术结算后放逐（而不是回收/进废牌堆）。
	if _kennen_banish_cid == cid:
		_kennen_banish_cid = ""
		_trash_spell_recycle_cid = ""
		to_banish(owner, cid, "凯南：以 [流转] 打出后放逐")
	elif _trash_spell_recycle_cid == cid:
		# 菲兹：从废牌堆打出的法术结算完 → 回收进牌库底。
		_trash_spell_recycle_cid = ""
		(ps[owner]["deck"] as Array).insert(0, cid)
		_on_cards_recycled(owner, 1)
		log_line("  「%s」：结算后回收（放回牌库底）" % card_name(cid), "sys")
	elif bool(eff.get("flow", false)):
		to_banish(owner, cid)
	else:
		to_trash(owner, cid)
	# UNL 第 14 批：卡已进废牌堆 → 「从废牌堆再次打出」的请求现在才成立
	_promote_replay_req(owner, cid)
	if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == cid:
		pending_spell = {}
	# 邪鸦魔典的伤害加成随本次法术结算一起结束。
	cast_spell_damage_plus[s] = 0
	_chain_tick()   # 340：链上法术结算完成 → 继续后续判定（340.2/340.4）

## ---------- 反制反应窗口 ----------
##
## 原型实现「单层法术链」：施法者支付并宣布法术后、效果结算前，对手可用
## COUNTER_SPELLS 里的 [反应] 牌将其无效化。响应者放行后，原法术才继续结算。
## 交互模式由 ui_reactions 控制（BattleScreen 打开；无头测试默认关闭）。

## 当前是否有待响应的反制窗口
func has_pending_counter() -> bool:
	return BATTLE_RESPONSE.has_pending_counter(self)


func _cycle_target_item() -> Dictionary:
	return BATTLE_RESPONSE._cycle_target_item(self)


func _counter_target_item(s: int) -> Dictionary:
	return BATTLE_RESPONSE._counter_target_item(self, s)


func _counter_candidates(s: int, ccid: String) -> Array:
	return BATTLE_RESPONSE._counter_candidates(self, s, ccid)


func _counter_target_block(s: int, ccid: String, it: Dictionary) -> String:
	return BATTLE_RESPONSE._counter_target_block(self, s, ccid, it)


func _note_spell_confirmed(s: int, cid: String, seq: int) -> void:
	return BATTLE_RESPONSE._note_spell_confirmed(self, s, cid, seq)


func _opp_confirmed_other_spell(side: int, seq: int) -> bool:
	return BATTLE_RESPONSE._opp_confirmed_other_spell(self, side, seq)


func _default_counter_target(s: int, ccid: String) -> Dictionary:
	return BATTLE_RESPONSE._default_counter_target(self, s, ccid)


func _chain_index_of_seq(seq: int) -> int:
	return BATTLE_RESPONSE._chain_index_of_seq(self, seq)


func counter_options(s: int) -> Array:
	return BATTLE_RESPONSE.counter_options(self, s)


func counter_blocked_options(s: int) -> Array:
	return BATTLE_RESPONSE.counter_blocked_options(self, s)


func respond_block_reason(s: int, hi: int) -> String:
	return BATTLE_RESPONSE.respond_block_reason(self, s, hi)


func duel_react_options(s: int) -> Array:
	return BATTLE_RESPONSE.duel_react_options(self, s)


func duel_react_hero_option(s: int) -> Dictionary:
	return BATTLE_RESPONSE.duel_react_hero_option(self, s)


func counter_card_block(s: int, hi: int) -> String:
	return BATTLE_RESPONSE.counter_card_block(self, s, hi)


func _spell_can_hit_responder_bf(caster: int, cid: String, responder: int) -> bool:
	return BATTLE_RESPONSE._spell_can_hit_responder_bf(self, caster, cid, responder)


func _find_duel_start_trigger(caster: int) -> Dictionary:
	return BATTLE_CHAIN_FLOW._find_duel_start_trigger(self, caster)


func _duel_start_trigger_items() -> Array:
	return BATTLE_CHAIN_FLOW._duel_start_trigger_items(self)


func _resolve_duel_start_trigger(owner: int, cid: String, n: int) -> void:
	return BATTLE_CHAIN_FLOW._resolve_duel_start_trigger(self, owner, cid, n)


func _pay_duel_start_predict(owner: int, cid: String, n: int) -> void:
	return BATTLE_CHAIN_FLOW._pay_duel_start_predict(self, owner, cid, n)


func _trigger_duel_start(caster: int) -> void:
	return BATTLE_CHAIN_FLOW._trigger_duel_start(self, caster)


func _open_counter_window(caster: int, cid: String, paid_energy: int,
		via: String, echo: bool) -> bool:
	return BATTLE_CHAIN_FLOW._open_counter_window(self, caster, cid, paid_energy, via, echo)


func grant_priority(s: int) -> void:
	return BATTLE_CHAIN_FLOW.grant_priority(self, s)


func grant_focus(s: int) -> void:
	return BATTLE_CHAIN_FLOW.grant_focus(self, s)


func next_player(s: int) -> int:
	return BATTLE_CHAIN_FLOW.next_player(self, s)


func turn_state() -> String:
	return BATTLE_CHAIN_FLOW.turn_state(self)


func voluntary_block_reason(s: int) -> String:
	return BATTLE_CHAIN_FLOW.voluntary_block_reason(self, s)


func _hang_debug(tag: String) -> void:
	return BATTLE_CHAIN_FLOW._hang_debug(self, tag)


func _advance_cycle() -> void:
	return BATTLE_CHAIN_FLOW._advance_cycle(self)


func _do_pass(s: int, auto: bool = false, silent: bool = false) -> void:
	return BATTLE_CHAIN_FLOW._do_pass(self, s, auto, silent)


func pass_priority(s: int) -> bool:
	return BATTLE_CHAIN_FLOW.pass_priority(self, s)


func _open_cycle_window(actor: int, opts: Array, phase: String) -> void:
	return BATTLE_CHAIN_FLOW._open_cycle_window(self, actor, opts, phase)


func _cycle_react_gear(s: int, hi: int, cid: String, c: Dictionary) -> bool:
	return BATTLE_CHAIN_FLOW._cycle_react_gear(self, s, hi, cid, c)


func _is_react_unit_card(cid: String) -> bool:
	return BATTLE_CHAIN_FLOW._is_react_unit_card(self, cid)


func _ambush_react_bfs(s: int, cid: String) -> Array:
	return BATTLE_CHAIN_FLOW._ambush_react_bfs(self, s, cid)


func _cycle_react_vanguard(s: int, hi: int, cid: String, phase: String) -> bool:
	return BATTLE_CHAIN_FLOW._cycle_react_vanguard(self, s, hi, cid, phase)


func _auto_ambush_bf(s: int, bfs: Array) -> int:
	return BATTLE_CHAIN_FLOW._auto_ambush_bf(self, s, bfs)


func _commit_ambush_react(s: int, hi: int, bf: int, phase: String = "") -> bool:
	return BATTLE_CHAIN_FLOW._commit_ambush_react(self, s, hi, bf, phase)


func cycle_react_hero(s: int) -> bool:
	return BATTLE_CHAIN_FLOW.cycle_react_hero(self, s)


func _commit_hero_react(s: int, bf: int, phase: String = "") -> bool:
	return BATTLE_CHAIN_FLOW._commit_hero_react(self, s, bf, phase)


func cycle_react(s: int, hi: int) -> bool:
	return BATTLE_CHAIN_FLOW.cycle_react(self, s, hi)


func cast_counter(hi: int) -> bool:
	return BATTLE_CHAIN_FLOW.cast_counter(self, hi)


func decline_counter(s: int = -1) -> bool:
	return BATTLE_CHAIN_FLOW.decline_counter(self, s)


func _decline_counter_impl(s: int = -1) -> bool:
	return BATTLE_CHAIN_FLOW._decline_counter_impl(self, s)


func _duel_open_advance(actor: int, passed: bool) -> void:
	return BATTLE_CHAIN_FLOW._duel_open_advance(self, actor, passed)


func _duel_open_after_action(actor: int) -> void:
	return BATTLE_CHAIN_FLOW._duel_open_after_action(self, actor)


func _resume_react_after_choice(rs: Dictionary) -> void:
	return BATTLE_CHAIN_FLOW._resume_react_after_choice(self, rs)


func _resolve_duel_after_both_passed() -> void:
	return BATTLE_CHAIN_FLOW._resolve_duel_after_both_passed(self)


func _is_combat_trick_cid(cid: String) -> bool:
	return BATTLE_CHAIN_FLOW._is_combat_trick_cid(self, cid)


func _ai_force_trick_when_losing(s: int, ropts: Array) -> int:
	return BATTLE_CHAIN_FLOW._ai_force_trick_when_losing(self, s, ropts)


func _ai_cycle_decide(s: int) -> void:
	return BATTLE_CHAIN_FLOW._ai_cycle_decide(self, s)


func _ai_legend_before_reaction(s: int, hi: int) -> void:
	return BATTLE_CHAIN_FLOW._ai_legend_before_reaction(self, s, hi)


func _ai_pick_reaction(s: int, opts: Array, tail: Dictionary) -> int:
	return BATTLE_CHAIN_FLOW._ai_pick_reaction(self, s, opts, tail)


func _debuff_fight_value(s: int, u: Dictionary, n: int, is_stun: bool,
		only_bf: int = -1) -> float:
	return BATTLE_CHAIN_FLOW._debuff_fight_value(self, s, u, n, is_stun, only_bf)


func _ai_flex_gear_react_value(s: int, cid: String) -> float:
	return BATTLE_CHAIN_FLOW._ai_flex_gear_react_value(self, s, cid)


func _ai_react_value(s: int, hi: int, tail: Dictionary) -> float:
	return BATTLE_CHAIN_FLOW._ai_react_value(self, s, hi, tail)


func _ai_react_value_cid(s: int, cid: String, tail: Dictionary) -> float:
	return BATTLE_CHAIN_FLOW._ai_react_value_cid(self, s, cid, tail)


func _ai_counter_target(s: int, ccid: String) -> Dictionary:
	return BATTLE_CHAIN_FLOW._ai_counter_target(self, s, ccid)


func _counter_swing_flips_showdown(s: int, cid: String) -> bool:
	return BATTLE_CHAIN_FLOW._counter_swing_flips_showdown(self, s, cid)


func _counter_item_threat(s: int, it: Dictionary) -> bool:
	return BATTLE_CHAIN_FLOW._counter_item_threat(self, s, it)


func _ai_pick_counter(s: int) -> int:
	return BATTLE_CHAIN_FLOW._ai_pick_counter(self, s)


func _resolve_chain_top() -> void:
	return BATTLE_CHAIN_FLOW._resolve_chain_top(self)


func _resolve_chain_top_impl() -> void:
	return BATTLE_CHAIN_FLOW._resolve_chain_top_impl(self)


func _dispatch_spell_item(item: Dictionary) -> void:
	return BATTLE_CHAIN_FLOW._dispatch_spell_item(self, item)


func _use_trigger_chain() -> bool:
	return BATTLE_TRIGGERS._use_trigger_chain(self)


func _card_has_on_play_swap(cid: String) -> bool:
	return BATTLE_TRIGGERS._card_has_on_play_swap(self, cid)


func _has_swap_target(s: int, uid: int) -> bool:
	return BATTLE_TRIGGERS._has_swap_target(self, s, uid)


func _only_swap_ops(cid: String, paid: bool) -> bool:
	return BATTLE_TRIGGERS._only_swap_ops(self, cid, paid)


func _merged_damage_op_count(ops: Array) -> int:
	return BATTLE_TRIGGERS._merged_damage_op_count(self, ops)


func _prechain_spec_for_ops(ops: Array, cid: String) -> Dictionary:
	return BATTLE_TRIGGERS._prechain_spec_for_ops(self, ops, cid)


func _each_location_has_enemy(s: int, loc: int = -2) -> bool:
	return BATTLE_TRIGGERS._each_location_has_enemy(self, s, loc)


func _prechain_has_candidate(s: int, uid: int, pt: Dictionary) -> bool:
	return BATTLE_TRIGGERS._prechain_has_candidate(self, s, uid, pt)


func _prechain_choose(s: int, pt: Dictionary, uid: int) -> void:
	return BATTLE_TRIGGERS._prechain_choose(self, s, pt, uid)


func _prechain_shield_choice(s: int, idx: int) -> void:
	return BATTLE_TRIGGERS._prechain_shield_choice(self, s, idx)


func _prechain_skip_location(s: int, loc: int) -> bool:
	return BATTLE_TRIGGERS._prechain_skip_location(self, s, loc)


func finalize_multi_damage_pick(s: int) -> bool:
	return BATTLE_TRIGGERS.finalize_multi_damage_pick(self, s)


func _prechain_finalize(s: int, pt: Dictionary, uid: int) -> void:
	return BATTLE_TRIGGERS._prechain_finalize(self, s, pt, uid)


func _prechain_cancel(s: int) -> void:
	return BATTLE_TRIGGERS._prechain_cancel(self, s)


func _op_prechain_kind(name: String) -> String:
	return BATTLE_TRIGGERS._op_prechain_kind(self, name)


func _without_on_play_ops(items: Array) -> Array:
	return BATTLE_TRIGGERS._without_on_play_ops(self, items)


func _finalize_swap_preconfirm(s: int, pt: Dictionary, chosen_uid: int) -> void:
	return BATTLE_TRIGGERS._finalize_swap_preconfirm(self, s, pt, chosen_uid)


func _collect_play_triggers(s: int, cid: String, uid: int,
		earlier: bool, paid: bool, src_gear_uid: int = -1) -> Array:
	return BATTLE_TRIGGERS._collect_play_triggers(self, s, cid, uid, earlier, paid, src_gear_uid)


func _place_trigger_items(items: Array) -> void:
	return BATTLE_TRIGGERS._place_trigger_items(self, items)


func _place_trigger_items_now(items: Array) -> void:
	return BATTLE_TRIGGERS._place_trigger_items_now(self, items)


func _trigger_label(it: Dictionary) -> String:
	return BATTLE_TRIGGERS._trigger_label(self, it)


func _open_permutation_prompt() -> void:
	return BATTLE_TRIGGERS._open_permutation_prompt(self)


func resolve_permutation(idx: int) -> bool:
	return BATTLE_TRIGGERS.resolve_permutation(self, idx)


func _apply_bf_start_damage(bf: int, n: int) -> void:
	return BATTLE_TRIGGERS._apply_bf_start_damage(self, bf, n)


func _flush_death_triggers() -> void:
	return BATTLE_TRIGGERS._flush_death_triggers(self)


func _flush_move_triggers() -> void:
	return BATTLE_TRIGGERS._flush_move_triggers(self)


func _flush_deferred_triggers() -> void:
	return BATTLE_TRIGGERS._flush_deferred_triggers(self)


func _dispatch_trigger_item(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._dispatch_trigger_item(self, item)


func _trigger_on_play_swap(s: int, uid: int, cid: String) -> void:
	return BATTLE_TRIGGERS._trigger_on_play_swap(self, s, uid, cid)


func _chain_tick() -> void:
	return BATTLE_TRIGGERS._chain_tick(self)


func _chain_tick_impl() -> void:
	return BATTLE_TRIGGERS._chain_tick_impl(self)


func _spell_uncounterable(cid: String) -> bool:
	return BATTLE_TRIGGERS._spell_uncounterable(self, cid)


func _controller_spells_uncounterable(s: int) -> bool:
	return BATTLE_TRIGGERS._controller_spells_uncounterable(self, s)


func _controller_debuff_extra(s: int) -> int:
	return BATTLE_TRIGGERS._controller_debuff_extra(self, s)


func _steal_spell_target_scope(s: int, orig: Dictionary) -> Dictionary:
	return BATTLE_TRIGGERS._steal_spell_target_scope(self, s, orig)


func _steal_spell_retarget_candidates(s: int, orig: Dictionary) -> Array:
	return BATTLE_TRIGGERS._steal_spell_retarget_candidates(self, s, orig)


func _apply_stolen_retarget(orig: Dictionary, uid: int) -> void:
	return BATTLE_TRIGGERS._apply_stolen_retarget(self, orig, uid)


func _steal_retarget_multi_candidates(s: int, pk: String, cid: String,
		extra: Dictionary) -> Array:
	return BATTLE_TRIGGERS._steal_retarget_multi_candidates(self, s, pk, cid, extra)


func _steal_retarget_plan_groups(s: int, orig: Dictionary) -> Array:
	return BATTLE_TRIGGERS._steal_retarget_plan_groups(self, s, orig)


func _steal_retarget_multi_slot_ok(s: int, g: Dictionary, k: int, uid: int) -> bool:
	return BATTLE_TRIGGERS._steal_retarget_multi_slot_ok(self, s, g, k, uid)


func _steal_retarget_live_candidates(s: int, g: Dictionary) -> Array:
	return BATTLE_TRIGGERS._steal_retarget_live_candidates(self, s, g)


func _steal_retarget_group_invalid(s: int, g: Dictionary) -> bool:
	return BATTLE_TRIGGERS._steal_retarget_group_invalid(self, s, g)


func _steal_retarget_done_ok(s: int, pt: Dictionary) -> bool:
	return BATTLE_TRIGGERS._steal_retarget_done_ok(self, s, pt)


func _apply_steal_retarget_plan(orig: Dictionary, pt: Dictionary) -> void:
	return BATTLE_TRIGGERS._apply_steal_retarget_plan(self, orig, pt)


func _steal_retarget_uid_label(s: int, g: Dictionary, uid: int) -> String:
	return BATTLE_TRIGGERS._steal_retarget_uid_label(self, s, g, uid)


func _steal_retarget_plan_options(s: int, pt: Dictionary) -> Array:
	return BATTLE_TRIGGERS._steal_retarget_plan_options(self, s, pt)


func _resolve_steal_retarget_plan(s: int, idx: int) -> bool:
	return BATTLE_TRIGGERS._resolve_steal_retarget_plan(self, s, idx)


func _take_stolen_spell_control(s: int, ccid: String, orig: Dictionary,
		item: Dictionary, confirm_side: int, caster: int) -> void:
	return BATTLE_TRIGGERS._take_stolen_spell_control(self, s, ccid, orig, item, confirm_side, caster)


func _resolve_steal_pay_choice(s: int, sp: Dictionary, idx: int) -> bool:
	return BATTLE_TRIGGERS._resolve_steal_pay_choice(self, s, sp, idx)


func _steal_spell_retarget(s: int, orig: Dictionary) -> int:
	return BATTLE_TRIGGERS._steal_spell_retarget(self, s, orig)


func _resolve_counter_item(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._resolve_counter_item(self, item)


func _resolve_counter_item_effect(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._resolve_counter_item_effect(self, item)


func _after_resolution(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._after_resolution(self, item)


func _resume_decree_combat_if_ready() -> bool:
	return BATTLE_TRIGGERS._resume_decree_combat_if_ready(self)


func _after_chain_empty(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._after_chain_empty(self, item)


func _after_chain_empty_impl(item: Dictionary) -> void:
	return BATTLE_TRIGGERS._after_chain_empty_impl(self, item)


func _advance_duel_open() -> void:
	return BATTLE_TRIGGERS._advance_duel_open(self)


func _start_combat_duel(bf: int, atk: int) -> void:
	return BATTLE_TRIGGERS._start_combat_duel(self, bf, atk)


func _start_noncombat_duel(bf: int, atk: int, control_before: int = -999) -> bool:
	return BATTLE_TRIGGERS._start_noncombat_duel(self, bf, atk, control_before)


func _ask_combat_duel(s: int, who: String) -> void:
	return BATTLE_TRIGGERS._ask_combat_duel(self, s, who)


func _ai_pick_duel_spell(s: int, opts: Array) -> int:
	return BATTLE_TRIGGERS._ai_pick_duel_spell(self, s, opts)


func _ai_duel_spell_plan(s: int, hi: int, bf: int, mine: int, foe: int) -> Dictionary:
	return BATTLE_TRIGGERS._ai_duel_spell_plan(self, s, hi, bf, mine, foe)


func _unit_is_fleeting(u: Dictionary) -> bool:
	return BATTLE_TRIGGERS._unit_is_fleeting(self, u)


func _ai_mirror_pair_value(s: int, a: Dictionary, b: Dictionary) -> float:
	return BATTLE_TRIGGERS._ai_mirror_pair_value(self, s, a, b)


func _ai_mirror_best_after(s: int, bf: int, mine: int) -> int:
	return BATTLE_TRIGGERS._ai_mirror_best_after(self, s, bf, mine)


func _ai_mirror_swap_value(s: int, bf: int) -> float:
	return BATTLE_TRIGGERS._ai_mirror_swap_value(self, s, bf)


func _ai_line_trick_gain(s: int, solo: bool, bf: int = -1) -> int:
	return BATTLE_TRIGGERS._ai_line_trick_gain(self, s, solo, bf)


func _ai_lillia_swap_attack_value(s: int, tb: int, u: Dictionary) -> float:
	return BATTLE_TRIGGERS._ai_lillia_swap_attack_value(self, s, tb, u)


func _ai_mirror_chain_pick(s: int, opts: Array) -> int:
	return BATTLE_TRIGGERS._ai_mirror_chain_pick(self, s, opts)


func _duel_open_options(s: int) -> Array:
	return BATTLE_TRIGGERS._duel_open_options(self, s)


func _end_duel() -> void:
	return BATTLE_TRIGGERS._end_duel(self)


func _resolve_all_chain_now() -> void:
	return BATTLE_TRIGGERS._resolve_all_chain_now(self)


func _play_gear(hi: int, cid: String, c: Dictionary, eff: Dictionary,
		free: bool = false, deploy_bf: int = -1) -> bool:
	return BATTLE_TRIGGERS._play_gear(self, hi, cid, c, eff, free, deploy_bf)


func _offer_flexible_target(s: int, cid: String, pay: Dictionary) -> void:
	return BATTLE_TRIGGERS._offer_flexible_target(self, s, cid, pay)


func _strongest_ally_uid(s: int, bf: int = -1) -> int:
	return BATTLE_TRIGGERS._strongest_ally_uid(self, s, bf)


func _push_gear_play_chain(s: int, cid: String, host_uid: int, pay: Dictionary) -> void:
	return BATTLE_TRIGGERS._push_gear_play_chain(self, s, cid, host_uid, pay)


func _resolve_deploy_gear(s: int, cid: String, gu: int, bf_i: int) -> void:
	return BATTLE_TRIGGERS._resolve_deploy_gear(self, s, cid, gu, bf_i)


func _note_gear_played(s: int, c: Dictionary) -> void:
	return BATTLE_TRIGGERS._note_gear_played(self, s, c)


func _trigger_gear_played_ready(s: int, cid: String) -> void:
	return BATTLE_TRIGGERS._trigger_gear_played_ready(self, s, cid)


func _enter_gear(s: int, cid: String, c: Dictionary, eff: Dictionary,
		pay: Dictionary, host_uid: int = -1, deploy_bf: int = -1) -> void:
	return BATTLE_TRIGGERS._enter_gear(self, s, cid, c, eff, pay, host_uid, deploy_bf)


func _dock_offer_exile(s: int, gu: int, bf: int) -> void:
	return BATTLE_TRIGGERS._dock_offer_exile(self, s, gu, bf)


func _dock_exile_unit(s: int, gu: int, u: Dictionary) -> void:
	return BATTLE_TRIGGERS._dock_exile_unit(self, s, gu, u)


func _dock_replay(s: int, gu: int) -> void:
	return BATTLE_TRIGGERS._dock_replay(self, s, gu)


func gear_by_uid(gu: int) -> Dictionary:
	return BATTLE_TRIGGERS.gear_by_uid(self, gu)


func _equip_cost_for(g: Dictionary) -> Dictionary:
	return BATTLE_TRIGGERS._equip_cost_for(self, g)


func begin_equip(gu: int, s: int = -1, from_flexible: bool = false,
		cost_mode: String = "", destroy_paid: bool = false) -> bool:
	return BATTLE_TRIGGERS.begin_equip(self, gu, s, from_flexible, cost_mode, destroy_paid)


func _offer_equip_exhaust_ally(gu: int, s: int) -> bool:
	return BATTLE_TRIGGERS._offer_equip_exhaust_ally(self, gu, s)


func _open_bf_free(_s: int) -> int:
	return BATTLE_TRIGGERS._open_bf_free(self, _s)


func _aphelios_attach(u: Dictionary, instance_key: String = "unit",
		instance_label: String = "") -> void:
	return BATTLE_TRIGGERS._aphelios_attach(self, u, instance_key, instance_label)


func _aphelios_effect_name(pick: int) -> String:
	return BATTLE_TRIGGERS._aphelios_effect_name(self, pick)


func _open_aphelios_choice(u: Dictionary, instance_key: String,
		instance_label: String) -> void:
	return BATTLE_TRIGGERS._open_aphelios_choice(self, u, instance_key, instance_label)


func _open_next_aph_choice() -> void:
	return BATTLE_TRIGGERS._open_next_aph_choice(self)


func _apply_aphelios_effect(u: Dictionary, pick: int, instance_key: String,
		instance_label: String = "") -> void:
	return BATTLE_TRIGGERS._apply_aphelios_effect(self, u, pick, instance_key, instance_label)


func _on_cards_recycled(s: int, n: int) -> void:
	return BATTLE_TRIGGERS._on_cards_recycled(self, s, n)


func _voidling_precheck(s: int) -> void:
	return BATTLE_TRIGGERS._voidling_precheck(self, s)


func _teemo_reveal(s: int, bf: int, n: int = 5) -> void:
	return BATTLE_TRIGGERS._teemo_reveal(self, s, bf, n)


func _rexai_reveal_play(s: int, to: int) -> void:
	return BATTLE_TRIGGERS._rexai_reveal_play(self, s, to)


func attach_gear(gear_uid: int, host_uid: int) -> void:
	return BATTLE_TRIGGERS.attach_gear(self, gear_uid, host_uid)


func _apply_gear_copy(g: Dictionary, host_uid: int) -> void:
	return BATTLE_TRIGGERS._apply_gear_copy(self, g, host_uid)


func _apply_gear_copy_to(g: Dictionary, host_uid: int, best: Dictionary) -> void:
	return BATTLE_TRIGGERS._apply_gear_copy_to(self, g, host_uid, best)


func _restore_gear_copy(g: Dictionary) -> void:
	return BATTLE_TRIGGERS._restore_gear_copy(self, g)


func detach_gear_of(uid: int) -> void:
	for s in range(2):
		for g in (gear[s] as Array):
			if int(g.get("host_uid", -1)) == uid:
				_restore_gear_copy(g)
				g.erase("copied_eff")
				g["host_uid"] = -1
				_gear_attach_gen += 1
				log_line("「%s」离开战场 → 回到装备区" % card_name(String(g["cid"])), "sys")


## ---------- VEN 关键词引擎 ----------
##
## VEN（化神争锋）引入 9 个新关键词。与 OGN 的「每张卡一个 flag」不同，
## VEN 的关键词是**可授予的**：一张未强化的单位可以被强化后获得 [已强化] 分支，
## 所以关键词必须建模成「状态 → 能力」而不是「卡 → 能力」。
##
## 关键词字典（挂在单位/装备上，随强化/装配变化而变化）：
##   empower_cost   [强化] 费用：{"energy":N} 或 {"power":N,"domain":D} 或二选一 {"either":[...]} 或 {"rune_reduce":N}
##   empower_max    最多可强化次数（凯尔 = 3）
##   on_empowered   [已强化] 分支：可含 might_plus / assault / shield / bulwark / spell_shield /
##                            wander / on_play_op / on_attack_op / on_death_op 等
##  equip          [装配]：装备需指定宿主单位
##   add            [获得]：主动技能补充法力/符能
##   flow           [流转]：可从废牌堆打出（付流转费用），打出后放逐
##   ambush         [伏击]：可作为反应牌打到有己方单位的战场
##   deathknell     [绝念]：被摧毁时触发
##   weaponmaster   [百炼]：可把己方装备装配到自己身上
##   hunt           [狩猎]：征服/据守时获得经验
##   level          [等级]：经验 ≥ N 时获得附加能力
##   predict        [洞察]：看顶 N 张，可回收任意张
##
## 状态存储：
##   单位  u["empowered"]  = 强化次数
##   装备  g["empowered"]  = 强化次数
##   经验  xp[side]

## 该单位当前是否已强化（[已强化] 分支是否生效）
func is_empowered(u: Dictionary) -> bool:
	return BATTLE_KEYWORDS.is_empowered(self, u)
## 读取单位当前生效的关键词集合（基础 EFFECTS + [已强化] 分支）
func kw_of(u: Dictionary) -> Dictionary:
	return BATTLE_KEYWORDS.kw_of(self, u)
## 巨腕加藤：本回合被赠予关键词的友方单位在 kw_of 中叠加这些关键词。
func _kw_with_gift(u: Dictionary, d: Dictionary) -> Dictionary:
	return BATTLE_KEYWORDS._kw_with_gift(self, u, d)
## 装备当前生效的关键词集合
func gear_kw(g: Dictionary) -> Dictionary:
	return BATTLE_KEYWORDS.gear_kw(self, g)
## ---------- RAD（辉耀群星 / Set 5）关键词引擎 ----------
##
## 三个新关键词 + 一个新衍生物：
##   [部署] deploy   装备关键词：只能打到战场；对手据守该战场时该装备被摧毁
##   [缴械] disarm   单位关键词：进攻触发，首次进攻时此处敌方单位本回合 [S]-N
##   [亮出] showoff  单位/法术关键词：揭示手牌或挑选友方对象，参照信息锁定
##   「炸弹」炸弹        衍生物：具有[部署]的装备，被摧毁时 2 伤 + 摧毁己方其他炸弹
##   「金币」金币        衍生物：装备，「[反应][>] 摧毁此牌，[T]：[获得][A]」
##   「机械」机械        标签：单位标签（用于[亮出]一个「机械」）

## 该装备是否带 [部署]
func is_deploy_gear(g: Dictionary) -> bool:
	return BATTLE_KEYWORDS.is_deploy_gear(self, g)
## 该单位当前 [缴械] 的数值（0 = 无）
## 官方：多来源叠加与[强攻]/[坚守]相同 → 数值合并，一次触发
func disarm_value(u: Dictionary) -> int:
	return BATTLE_KEYWORDS.disarm_value(self, u)
## 该卡牌是否带 [亮出]（单位/法术）
func showoff_of(cid: String) -> Dictionary:
	return BATTLE_KEYWORDS.showoff_of(self, cid)
## 找出「可亮出」的候选：
##   kind = "unit" → 只看单位；kind = "card" → 手牌 + 场上友方卡牌/衍生物
##   tag  → 该卡牌必须带此标签（中文标签，如「机械」）
##   kw   → 该卡牌描述里必须含此关键词（如「待命」）
## 返回候选数组，每项 {"id": cid, "where": "hand"|"board"|"gear", "uid": uid}
func showoff_candidates(s: int, spec: Dictionary) -> Array:
	return BATTLE_KEYWORDS.showoff_candidates(self, s, spec)
## 卡牌是否带指定特质（trait）。
##
## 官方内容 API 的 tags 字段只给部分卡打了标签（例如 RAD 内带 Mech 的六张卡里
## 只有钟塔守护者被标了），但卡面类型行确实印着该特质。因此这里除读 tags 外，
## 还读数据层写入的 rad.mech 标记（由 tools/build_rad_data.py 的官方白名单产出）。
func _has_trait(cid: String, trait_name: String) -> bool:
	return BATTLE_KEYWORDS._has_trait(self, cid, trait_name)
## 卡牌是否含指定关键词（描述或效果表）
func _card_has_kw(cid: String, kw: String) -> bool:
	return BATTLE_KEYWORDS._card_has_kw(self, cid, kw)
## ---------- [部署] 装备：放到战场 ----------
##
## 官方：具有部署的装备可以打到任何战场（敌方占领、友方占领、无主皆可）。
## 当对手据守你有部署装备的战场，该装备便被摧毁。
## 原型棋盘固定 2 个战场，因此部署装备挂在 deployed[bf] 上。
func deploy_gear(gu: int, bf: int) -> void:
	return BATTLE_KEYWORDS.deploy_gear(self, gu, bf)
## 部署装备被摧毁（对手据守该战场，或被其他效果摧毁）
func destroy_deployed_gear(g: Dictionary) -> void:
	return BATTLE_KEYWORDS.destroy_deployed_gear(self, g)
## 「炸弹」爆炸：对该处一名敌方单位造成 2 点伤害，并摧毁你在该处的其他「炸弹」
func _bomb_explode(s: int, bf: int) -> void:
	return BATTLE_KEYWORDS._bomb_explode(self, s, bf)
## 某方「据守」一处战场 → 摧毁对手部署在该战场的 [部署] 装备。
## 注意：只在实际发生据守（开始阶段得分行动）时调用；单纯征服 / 控制权易手不触发。
func _destroy_deploy_gears_held_by(holder: int, bf: int) -> void:
	return BATTLE_KEYWORDS._destroy_deploy_gears_held_by(self, holder, bf)
## 战场上的部署装备数量（某方 / 某战场）
func deployed_count(s: int, bf: int = -1) -> int:
	return BATTLE_KEYWORDS.deployed_count(self, s, bf)
## 某战场的「炸弹」数量（某方）
func bomb_count(s: int, bf: int) -> int:
	return BATTLE_KEYWORDS.bomb_count(self, s, bf)
## 打出「炸弹」衍生物（具有[部署]的装备）到指定战场
func _deploy_bomb_at(s: int, bf: int) -> void:
	return BATTLE_KEYWORDS._deploy_bomb_at(self, s, bf)
## 打出「金币」衍生物（装备）
func deploy_coin(s: int, active: bool) -> void:
	return BATTLE_KEYWORDS.deploy_coin(self, s, active)
## ---------- [缴械] 进攻触发 ----------
##
## 官方：解除武装为进攻触发。每次战斗，拥有缴械的单位首次进攻时，
## 会在本回合让所在战场的一个敌方单位 -1 [M]（缴械2 则 -2）。
## 叠加方式与强攻/坚守相同：多来源只触发一次，数值合并。
func trigger_disarm(u: Dictionary, bf: int) -> bool:
	return BATTLE_KEYWORDS.trigger_disarm(self, u, bf)
## ---------- [亮出] Show Off ----------
##
## 官方：当你亮出时，你揭示手牌中一张符合条件的卡牌，或挑选盘面上一个拥有
## 相应特性的友方游戏对象（卡牌或衍生物）。被亮出的信息在亮出时锁定。
## 注意：牌面朝下的卡牌正面没有任何可供参照的特性，不能被亮出。
func start_showoff(s: int, cid: String, spec: Dictionary) -> bool:
	return BATTLE_KEYWORDS.start_showoff(self, s, cid, spec)
## 亮出已确定（手牌揭示 或 场上挑选）
func do_showoff(s: int, cid: String, opt: Dictionary, spec_in: Dictionary = {}) -> void:
	return BATTLE_KEYWORDS.do_showoff(self, s, cid, opt, spec_in)
## 最近一次亮出的结果
var last_showoff: Dictionary = {}


## ---------- RAD op 辅助函数 ----------

## 业余爆破狂：打出「炸弹」指示物到一处战场（需选战场）
func _rad_op_deploy_bomb(s: int, cid: String, n: int) -> void:
	return BATTLE_KEYWORDS._rad_op_deploy_bomb(self, s, cid, n)
## 战争集结：选择一处敌方占领的战场 → 在该处打出 n 名 1[S]「随从」指示物
func _rad_op_spawn_enemy_bf_tokens(s: int, cid: String, n: int, might: int) -> void:
	return BATTLE_KEYWORDS._rad_op_spawn_enemy_bf_tokens(self, s, cid, n, might)
## 巧言说客：你与一名对手各抽 1 张
func _rad_op_both_draw(s: int, n: int) -> void:
	return BATTLE_KEYWORDS._rad_op_both_draw(self, s, n)
## 爆破增幅器：可摧毁另一个友方单位或装备 → 抽 1 张
func _rad_op_destroy_friendly_then_draw(s: int, cid: String, n: int) -> void:
	return BATTLE_KEYWORDS._rad_op_destroy_friendly_then_draw(self, s, cid, n)
## ---------- VEN（化神争锋）新增系统 ----------
## 官方 VEN 引入 5 种卡型与 9 个新关键词，卡型不再是「都是单位」。
## 卡型常量（对齐官方中文规则「主牌组卡牌类型」）：
##   Unit       单位：在你的回合中以休眠状态打出，放置到基地或你控制的战场
##   Spell      法术：按描述效果执行，随后放入废牌堆（不留场）
##   Gear       装备：在你的回合中以活跃状态打出，放置到基地；无战力、不受伤害、不参与战斗
##   Battlefield战场：持续存在于战场，不进入抽牌堆
##   Legend     传奇：独立槽位
##   Rune       符文：独立牌堆
const CT_UNIT := "Unit"
## UNL 第 12 批：宣告属性标签。官方示例「厄运小姐 / 德玛西亚 / 魄罗」均为属性标签；
## 数据里的 tags 为英文，这里给出可选标签与中文显示名。
const TAG_CHOICES := ["Demacia", "Noxus", "Ionia", "Freljord", "Piltover", "Zaun",
	"Shadow Isles", "Bilgewater", "Shurima", "Mount Targon", "Bandle City", "Ixtal",
	"Poro", "Bird", "Cat", "Dog"]
const TAG_CN := {
	"Demacia": "德玛西亚", "Noxus": "诺克萨斯", "Ionia": "艾欧尼亚",
	"Freljord": "弗雷尔卓德", "Piltover": "皮尔特沃夫", "Zaun": "祖安",
	"Shadow Isles": "暗影岛", "Bilgewater": "比尔吉沃特", "Shurima": "恕瑞玛",
	"Mount Targon": "巨神峰", "Bandle City": "班德尔城", "Ixtal": "以绪塔尔",
	"The Void": "虚空", "Poro": "魄罗", "Bird": "鸟类", "Cat": "猫科",
	"Dog": "犬形", "Dragon": "龙族", "Fae": "仙灵", "Mech": "机械",
	"Elite": "精英", "Pirate": "海盗",
}
func tag_display(t: String) -> String:
	return BATTLE_VEN_SYS.tag_display(self, t)
func _unit_has_tag(u: Dictionary, tag: String) -> bool:
	return BATTLE_VEN_SYS._unit_has_tag(self, u, tag)
func _has_ivern_all_tags(s: int) -> bool:
	return BATTLE_VEN_SYS._has_ivern_all_tags(self, s)
const CT_SPELL := "Spell"
const CT_GEAR := "Gear"
const CT_BATTLEFIELD := "Battlefield"
const CT_LEGEND := "Legend"
const CT_RUNE := "Rune"

## 卡的类型集合（一张卡可能同时是 Unit 与 Legend）
func card_types(c: Dictionary) -> Array:
	return BATTLE_VEN_SYS.card_types(self, c)
func primary_type(c: Dictionary) -> String:
	return BATTLE_VEN_SYS.primary_type(self, c)
func is_combatant(c: Dictionary) -> bool:
	return BATTLE_VEN_SYS.is_combatant(self, c)
var gear: Array = [[], []]        # [side] -> 装备数组
var banished: Array = [[], []]    # [side] -> 放逐区
# 符刃铁砧：被它放逐、可在许可期内支付费用打出的牌。
# 放逐区本身按玩家分开；铁砧的许可也不共通——每条记录带来源 anvil_uid，
# 只有放逐这张牌的那张铁砧才能把它打出来（两张铁砧的牌池不混）。
# 记录：{"side": int, "anvil_uid": int, "cid": String, "expire": int}
var anvil_entries: Array = []
# 是否处在「回合结束阶段」（end_turn 开始后、_end_turn_finish 之前）。
# 该阶段里摧毁铁砧 → 许可窗口顺延到「下一个自己的回合结束阶段」。
var in_end_phase: bool = false
var xp: Array = [0, 0]            # 经验值（[狩猎] 获得 / [等级] 阈值）
var gear_uid_seq: int = 1

## UNL 第 13 批：具名放逐区。
## banished 是官方意义的「放逐区」（离场、不可再用）；pocket 额外记录
## 「以此方式放逐」的那一部分，供指定效果（受诅咒的石棺 [T]）取回并付费打出。
## 取回后同时在两个区域移除，保证一张牌不会被重复打出。
var exile_pockets: Array = [{}, {}]  # [side] -> { key -> [cid, ...] }
## 基兰「每回合限一次」的指示物复制体，按每位玩家的回合重置
var token_copy_used: Array = [false, false]

## 新区域（RAD 辉耀群星 / Set 5）：
##   deployed  战场上的[部署]装备：按 battlefield(0/1) 索引存放
##             官方：「具有部署的装备可以打到任何战场……当对手据守你有部署装备的战场，该装备便被摧毁」
##   disarm_used [缴械]本场战斗是否已触发（官方：每次战斗首次进攻时触发一次）
##   bomb_seq  「炸弹」衍生物编号
var deployed: Array = [[], []]      # [battlefield 0/1] -> 部署装备数组
var disarm_used: Dictionary = {}   # "uid_combatKey" -> true
var bomb_seq: int = 1
var rad_bomb_pending: Array = [0, 0]  # [side] → 回合结束待重新部署的「炸弹」数量
var rad_friendly_destroyed: Array = [0, 0]  # [side] → 本回合己方单位/装备被摧毁次数

## 新状态（UNL 破限 / 第三弹）：
##   xp_gained_turn      本回合各方获得的经验（蝾螈/视死如归等条件）
##   units_destroyed_turn 本回合被摧毁的单位总数（莽林巨象的活跃进场条件）
var xp_gained_turn: Array = [0, 0]
var units_destroyed_turn: int = 0
var enemy_units_destroyed_turn: Array = [0, 0]   # 按侧：本回合「敌方」单位被摧毁数（以战养战等）

## [灵便] 判定：装备自身带 flexible，或其控制者场上有贾克斯
## （sfd-054/sfd-054a「你各处的武装都获得 [灵便]」）。
## 统一入口，避免各打出/响应路径各写一份漏掉贾克斯光环。
func _gear_is_flexible(s: int, cid: String) -> bool:
	return BATTLE_VEN_SYS._gear_is_flexible(self, s, cid)
func all_gear(s: int) -> Array:
	return BATTLE_VEN_SYS.all_gear(self, s)
func gear_of_unit(uid: int) -> Array:
	return BATTLE_VEN_SYS.gear_of_unit(self, uid)
const UNIT_GEAR_CIDS := {"ven-058-166": true}   # 散装机械魄罗


func is_unit_gear(cid: String) -> bool:
	return BATTLE_VEN_SYS.is_unit_gear(self, cid)
func power_domain_for_card(cid: String) -> String:
	return BATTLE_VEN_SYS.power_domain_for_card(self, cid)
func gear_count(s: int) -> int:
	return BATTLE_VEN_SYS.gear_count(self, s)
func gear_count_other(s: int, exclude_uid: int) -> int:
	return BATTLE_VEN_SYS.gear_count_other(self, s, exclude_uid)
func empowered_count(cid: String, uid: int = -1) -> int:
	return BATTLE_VEN_SYS.empowered_count(self, cid, uid)
func xp_of(s: int) -> int:
	return BATTLE_VEN_SYS.xp_of(self, s)
func level_ok(s: int, n: int) -> bool:
	return BATTLE_VEN_SYS.level_ok(self, s, n)
func gain_xp(s: int, n: int) -> void:
	return BATTLE_VEN_SYS.gain_xp(self, s, n)
func _ven022_active(s: int) -> bool:
	return BATTLE_VEN_SYS._ven022_active(self, s)
func _ven022_playable(s: int) -> bool:
	return BATTLE_VEN_SYS._ven022_playable(self, s)
func _trash_add(s: int, cid: String, at_top: bool = false) -> void:
	return BATTLE_VEN_SYS._trash_add(self, s, cid, at_top)
func to_trash(s: int, cid: String) -> void:
	return BATTLE_VEN_SYS.to_trash(self, s, cid)
func to_banish(s: int, cid: String, reason: String = "") -> void:
	return BATTLE_VEN_SYS.to_banish(self, s, cid, reason)
func anvil_cards_for(s: int, gu: int = -1) -> Array:
	return BATTLE_VEN_SYS.anvil_cards_for(self, s, gu)
func _anvil_entry_index(s: int, cid: String, gu: int = -1) -> int:
	return BATTLE_VEN_SYS._anvil_entry_index(self, s, cid, gu)
func anvil_banish_top(s: int, cid: String, anvil_uid: int = -1) -> void:
	return BATTLE_VEN_SYS.anvil_banish_top(self, s, cid, anvil_uid)
func _on_gear_leave_field(s: int, cid: String, anvil_uid: int = -1) -> void:
	return BATTLE_VEN_SYS._on_gear_leave_field(self, s, cid, anvil_uid)
func play_anvil_card(s: int, cid: String, anvil_uid: int = -1) -> bool:
	return BATTLE_VEN_SYS.play_anvil_card(self, s, cid, anvil_uid)
func open_anvil_choice(s: int, gu: int = -1) -> bool:
	return BATTLE_VEN_SYS.open_anvil_choice(self, s, gu)
func trash_playable_cards(s: int) -> Array:
	return BATTLE_VEN_SYS.trash_playable_cards(self, s)
func open_trash_play_choice(s: int) -> bool:
	return BATTLE_VEN_SYS.open_trash_play_choice(self, s)
func play_card_from_trash(s: int, cid: String) -> bool:
	return BATTLE_VEN_SYS.play_card_from_trash(self, s, cid)
func exile_pocket(s: int, key: String) -> Array:
	return BATTLE_VEN_SYS.exile_pocket(self, s, key)
func exile_to_pocket(s: int, key: String, cid: String, reason: String = "") -> void:
	return BATTLE_VEN_SYS.exile_to_pocket(self, s, key, cid, reason)
func take_from_pocket(s: int, key: String, cid: String) -> void:
	return BATTLE_VEN_SYS.take_from_pocket(self, s, key, cid)
func _instant_win_gear_ready(s: int) -> bool:
	return BATTLE_VEN_SYS._instant_win_gear_ready(self, s)
signal changed
signal logged(line, kind)
signal finished(who)
## 音频语义事件通道。只发字符串 + 字典，本类永不持有音频引用；
## 无人监听时 emit 为空操作，故 108 个无头测试行为不受影响。
signal cue_fired(cue, data)

var cards: Dictionary = {}        # id -> 卡 Dictionary
var names: Dictionary = {}        # id -> 卡名（全库，用于战场卡等非单位卡）
var deck_template: Array = []
## 无头训练/基准：关掉战报与视觉事件队列，避免每步字符串/深拷贝开销。
var log_enabled: bool = true
var fx_enabled: bool = true
## 构造本局时的卡池 bundle，供 DecisionInterface.clone() 重建同池 sim。
var _bundle: Dictionary = {}
## 静态效果表查询缓存（卡池数据在一局内不变）。eff_of/spell_of/all_kw_of
## 每次都会跨十余张表查表并 deep-duplicate 模板；候选生成/费用计算每步反复调用。
var _eff_cache: Dictionary = {}
var _spell_cache: Dictionary = {}
var _allkw_cache: Dictionary = {}
## 时机/反应单位判定是纯静态卡数据：plan_action 每个决策会对所有手牌重复问，
## 缓存后可显著减少 BC/自对弈热路径的重复解析。
var _timing_flags_cache: Dictionary = {}
var _react_unit_cache: Dictionary = {}
var rune_deck_template: Array = []  # 12 张分色符文卡
var domain_identity: Array = []     # 传奇两色，如 ["fury","chaos"]
var domain_palette: Dictionary = {} # domain -> {name, hex, rgb}
var bf_names: Array = []
var bf_grass: Array = [false, false, false]      # 翠神：该战场已替换为「草丛」
var bf_grass_owner: Array = [-1, -1, -1]         # 放置草丛的一方（得分后自动换回）
## 战场卡完整数据（name/thumb/description）：UI 用它在战场区域铺卡图背景
var bf_cards: Array = []
var meta: Dictionary = {}
var legend: Dictionary = {}       # 传奇单独槽位，不进抽牌堆
var hero: Dictionary = {}         # 同名英雄（Champion）单独槽位，不进抽牌堆（side 0）
## 每侧英雄槽：AI 对手可以带自己的英雄（opp_hero_id），不再共享 side 0 的英雄。
## 没有对手英雄信息时：预构筑镜像沿用 bundle 的 hero，自定义对手卡组则留空。
var hero_side: Array = [{}, {}]
var hero_played: Array = [false, false]  # 每方英雄只能从槽位打出一次
var legend_effect: String = ""
## 每侧传奇名（[0]=玩家卡组，[1]=对手卡组记录）；空 = 沿用全局。
var legend_name_side: Array = ["", ""]
var legend_effect_side: Array = ["", ""]
var legend_t_used: Array = [false, false]   # 每方传奇 [T] 主动技每回合限一次
var extra_legend_effect: String = ""        # 妮蔻：临时加入传奇区域的第二传奇 effect_id（生态兼容：side 0 镜像）
var extra_legend_name: String = ""          # 妮蔻：临时加入传奇区域的传奇名（side 0 镜像）
## 妮蔻按玩家记录：一个妮蔻只把传奇加入「其控制者」的传奇区域（官方 FAQ 2）。
## 对手通过卡洛克斯从你的废牌堆打出你的妮蔻时，用的是对手自己的构筑选择，
## 不是你选的；对手主牌/备牌不含妮蔻则整段忽略。
var extra_legend_effect_side: Array = ["", ""]
var extra_legend_name_side: Array = ["", ""]
## 构筑时「妮蔻」勾选的最多三名不同传奇（按 side）。为空时回落到旧的三选一。
var neeko_legend_options_side: Array = [[], []]
var rng := RandomNumberGenerator.new()

var turn: int = 1
var run_seed: int = 0          # 本局种子（人类决策采集用于标注数据来源）
## 每侧「自己已开始的第几个回合」。旧 own_turn_number 用 (turn-1-s)/2 反推，
## 但 turn 只在回到玩家 0 时 +1（每轮一次），先手=0 时两人的推算全部错位
## —— 战场「第一个回合」类效果会重复触发。改为 start_turn 里直接计数。
var own_turns: Array = [0, 0]
var side: int = 0
## 先手方（官方 115：准备阶段用公平随机方式决定回合顺序）。
## 由战前准备环节掷硬币定下，经 custom.first_side 传入；缺省 0 保持旧行为。
var first_side: int = 0
var winner: int = -1
## 僵局治理（训练/自对弈用；默认关闭，正常对局不受影响）。
## stalemate_limit：连续多少个 end_turn 比分/控制/战场单位完全没变化后强制裁定。
## force_attack_after：连续无进展达到该回合数后，启发式 AI 强制进攻一次。
var stalemate_limit: int = 0
var force_attack_after: int = 0
var no_progress_turns: int = 0
## 比分连续不变的半回合数。单位在两处战场/基地之间来回移动时，
## _stall_signature 每回合都会变，旧逻辑会把 no_progress_turns 清零，
## 振荡局可以一直跑到 5000 步（2026-11-21 闸门：沙漠死神/放逐之刃两个对位）。
var no_score_turns: int = 0
var forced_attacks: int = 0
var adjudicated: bool = false
var adjudication_reason: String = ""
var _stall_sig: Array = []
var _last_score_pair: Array = []
var phase: String = "MULLIGAN"    # MULLIGAN -> MAIN
var mulligan_done: Array = [false, false]
var mode: String = "AI"           # "AI" | "hotseat"
var deck_ai_kind: String = ""     # 卡组专用 AI 策略（见 scripts/DeckAI.gd）；空 = 通用 AI
var ai_strength: String = "normal" # easy/normal/learned/guard/bcg/bc/ppo（见 AppState.AI_TIERS）
var ai_strength_side: Array = []   # 无头推演可按侧覆盖强度（["learned","normal"]）
## 外部策略钩子（PPO）：Callable(sim, side) -> Dictionary。
## 只在主阶段、且在启发式/BC 之前调用；返回空字典表示回落原有 AI。
## 由 tools/ppo_actor.gd 注入；正常对局为无效 Callable，零开销。
var external_policy: Callable = Callable()
## 待决策略钩子（PPO actor）：响应窗 / 待选目标 / 可选费用等。
## 返回 true = 已处理；false = 回落引擎启发式。签名 (sim, side) -> bool。
var external_pending_policy: Callable = Callable()
## 备牌阶段（训练 actor 专用）：设置后 new_game 不替双方自动换备，
## 而是挂起「备牌」待决，让策略选一套换备计划；未设置时保持原启发式。
var external_sideboard_policy: Callable = Callable()
## 开局调度策略钩子（P0）：返回 true = 已处理；false = 走启发式。
var external_mulligan_policy: Callable = Callable()
## 由外部策略接管的侧（PPO actor / BC 导出）：这些侧遇到「人类专属」决策点
## （触发排序 / 中娅 / 待命费用 / 歌姬减费 / 伤害分配等）时也挂起待决，
## 交给 pending_choice_options，而不是走引擎的 AI 自动选择。
var external_pending_sides: Array = []
## 策略侧是否把「支付方案（自动/保主色/保副色）」也作为待决动作。
## 关掉可恢复约 15 决策/局（抓吞吐），代价是策略学不到手动支付偏好。
var policy_pay_plan: bool = true
var _pending_hook_depth: int = 0
var _cycle_hook_depth: int = 0
## AI 主阶段施法时计划好的目标 uid。apply_action 打完法术立即清空；
## auto_resolve_target 见到它时优先按计划选目标（否则 buff 类会自作主张选
## 「战力最高的友方」，战报出现「决策写哀哀魄罗、实际加给易」的错位）。
var ai_target_hint: int = -1
## 卡组专用 AI 档案缓存（整局内传奇/卡组不变）：profile_for 会扫 40 张卡，
## 而移动评分对每个候选都要问一次，不缓存是自对弈的主要热点之一。
var _deckai_prof_cache: Array = ["", ""]
var _deckai_prof_cached: Array = [false, false]

func deckai_profile(s: int) -> String:
	return BATTLE_VEN_SYS.deckai_profile(self, s)
func ai_strength_for(s: int) -> String:
	return BATTLE_VEN_SYS.ai_strength_for(self, s)
func _heur_v(s: int) -> int:
	return BATTLE_VEN_SYS._heur_v(self, s)
var units: Array = []
var ps: Array = []
var control: Array = [NO_CTRL, NO_CTRL, NO_CTRL]  # bf 2 = 男爵巢穴（纳什男爵）
var scored: Dictionary = {}       # "side_bf" -> bool
var academy_revealed: Dictionary = {}  # "bf_turn_atk" -> 学院本次防守已展示
var lines: Array = []
var plays_this_turn: Array = [0, 0]
var burnouts: Array = [0, 0]                   # 燃尽次数（规则 432）
var extra_turns: Array = []                    # 待执行的额外回合所属 side 队列（规则 734-738）
var in_extra_turn: bool = false                # 当前正在执行的回合是否为额外回合
var unit_played_this_turn: Array = [0, 0]      # 本回合打出的非指示物单位数（斯维因）
var spell_played_this_turn: Array = [0, 0]     # 本回合打出的法术数（斯维因）
var spell_mana: Array = [0, 0]                 # 拉克丝：[获得] 仅能用于法术的法力
var spell_power: Array = [0, 0]                # 卡莎：[获得] 仅能用于法术的符能
## 荒漠屠夫：[T][获得][2]，该法力仅能用于打出单位或单位的主动技能。
## 与 spell_mana 同口径：作为「限用途抵扣池」，优先抵付单位费用，回合开始清零。
var unit_mana: Array = [0, 0]
# 「金币」指示物 [T]：[获得][A] —— 任意色符能池，可抵付任意卡牌 1 点符能费（回合结束清空）
var coin_power: Array = [0, 0]
## ---------- 符能池 / 法力池（Core Rules 164.2 / 166 / 204.4.b.1）----------
## 符文产出先进入「池」，不再把资源挂在符文上：
##   · 横置一枚符文 → 法力池 +1；
##   · 回收一枚符文 → 符能池 +1（按该符文领域记账）；
##   · 回收一枚「活跃」符文 → 符能 +1 且法力 +1（等价于先横置再回收）。
## 池只在当前回合内有效：回合交界处双方清零（start_turn / 换边时清），
## 皎月的对决专用法力在 _end_duel 时额外清空。
var mana_pool: Array = [0, 0]
## 符能池：domain -> 剩余点数；"any" = [C]/[A] 这类任意领域符能。
var power_pool: Array = [{}, {}]
## 限装备符能池：山隐之焰 `[T]：[获得][A]，仅可用于打出装备或使用装备技能`。
## 单独记账，只有支付装备费用 / [装配] 费用 / 装备主动技时才会动用
## （gear_scope 显式打开）；否则退回 power_pool 口径，不会漏给法术/单位。
var gear_power: Array = [0, 0]
## 手动回费（设置项 AppState.manual_power_pay）：人类打牌前弹窗点选的回收符文
## （rune_field 下标，按点选顺序）。只对 manual_recycle_cid 登记的那张牌生效一次。
var manual_recycle: Array = [[], []]
var manual_recycle_cid: Array = ["", ""]
## 手动支付（法力段）：人类在弹窗里点选要横置产法力的符文（rune_field 下标，
## 按点选顺序）；与 manual_recycle 共用 cid 键，只对本次支付生效一次。
var manual_tap: Array = [[], []]
var manual_tap_cid: Array = ["", ""]
## UI 是否开启「手动支付」：菲兹这类内部施法据此决定是否挂起等玩家选符文。
var manual_pay_ui: bool = false
## UI 是否开启「法力横置手动」：动态装配等差额法力支付据此决定是否弹窗。
var manual_mana_ui: bool = false
## 手动的金币 [A]：人类在支付弹窗里点选使用几枚金币符能（0..coin_power[s]）。
## 与 manual_recycle 共用 cid 键，只对本次支付生效一次；不选则不动用金币。
var manual_coin: Array = [0, 0]
var manual_coin_cid: Array = ["", ""]
## 皎月女神：[获得][1]「仅可在本次法术对决期间消耗」——单独记，对决结束清空。
var duel_mana_pool: Array = [0, 0]
var enemy_targeted_this_turn: Array = [0, 0]   # 本回合已指定过敌方单位作为效果目标
# 秘奥义！慈悲度魂落：本回合该方单位的 [增益] 额外 +1[S]（值为生效的回合号，-1 = 无）
var gain_bonus_turn: Array = [-1, -1]
# 帝国谕令：本回合内任意单位承受伤害 → 直接摧毁（值为生效的回合号，-1 = 无）
var damage_destroys_turn: int = -1
## 帝国谕令的控制者（触发式技能由谁控制/入链）。-1 = 未生效。
var damage_destroys_side: int = -1
## 生成该延迟触发的法术 cid（FAQ 51：摧毁责任归属该触发，生成法术同源）。
var damage_destroys_src: String = ""
## 本次战斗里已为哪些单位把「帝国谕令」摧毁触发放入结算链（战斗结果要等链清空）。
var _decree_trigger_uids: Array = []
## 坚毅不倒：本回合内所有法术或技能的伤害被无效化（比较 turn）。
var deny_spell_damage_turn: int = -1
# 游击战：本回合该方可以无视费用正面朝下布置 [待命] 牌
var ambush_free_turn: Array = [-1, -1]
## 「战力 ≥5 即为强力」的条件关键词判定防重入（菲奥娜：强力时获得 [法盾]/[坚守]）。
var _mighty_eval_busy: bool = false
var uid_seq: int = 1
var stat_showdowns: int = 0
var stat_holds: int = 0
var stat_conquers: int = 0
var stat_legend_draws: int = 0
## 按阵营分别记账：胜利弹窗必须显示玩家个人数据。
## 旧的全局 stat_* 是双方合计（holds+conquers == 全场比分），摆进玩家结算页会与比分对不上。
var stat_side: Array = [
	{"showdowns": 0, "holds": 0, "conquers": 0, "legend_draws": 0},
	{"showdowns": 0, "holds": 0, "conquers": 0, "legend_draws": 0}
]
var stat_power_paid: int = 0        # 累计支付的符能点数
var stat_runes_recycled: int = 0    # 累计回收（放回符文牌库）的符文张数
var pending_discard: Dictionary = {}  # 待结算的弃牌：{side, count, cid}；空 = 无
var play_ban: Array = [false, false]   # 某方本回合被禁止出牌（颂雷者等）
var spell_ban: Array = [false, false]  # 某方本回合被禁止打出「法术」（夜阑谣）
var spell_ban_name: Array = ["", ""]   # 坠落猫咪：被宣告禁止打出的法术名（按对手方索引）
# 迅捷蟹 [绝念]：本回合内可查看对手正面朝下（[待命]）的卡牌
var view_foe_facedown_turn: Array = [-1, -1]
## 公共知识（观测 v3）：viewer 实际看到过的对手手牌快照。
## [side] -> {"turn": 看到时的回合, "cards": {cid: 张数}}；观测时与当前手牌对账，
## 只保留仍在手里的已知牌，避免泄漏后来抽到的未知牌。
var known_hand: Array = [{}, {}]
# ---- 反制反应窗口（[反应] 无效化对手法术） ----
# pending_counter 非空 = 一个法术已支付、尚未结算，等待对手响应。
# BattleScreen 在创建 sim 后置 ui_reactions = true；无头测试默认关闭，避免随机手牌改变回归结果。
var ui_reactions: bool = false
## 法术「先选目标再入链」的 UI 开关：只有 BattleScreen 打开，无头测试保持旧时序。
var prechain_spells_ui: bool = false
## 战斗伤害交互分配开关：只有 BattleScreen 打开；无头回归/自对弈保持自动分配。
var damage_assign_ui: bool = false
## 热座 / 联机房主是否启用交互式伤害分配（两侧都问）。
## 无头热座模拟 / 老测试默认 false → 仍按默认序自动分配；只有真正的 BattleScreen 才打开。
var damage_assign_hotseat: bool = false
var _pending_spell_cast: Dictionary = {}
## [反应] 牌「先选目标再入链」：选完后用 _react_prechain_commit 重入 cycle_react。
## 与 _pending_spell_cast 分开：反应路径的付款/入链时机不同（不退还整次施放）。
var _react_prechain: Dictionary = {}
var _react_prechain_commit: Dictionary = {}
## [反应] 链上打出的可选额外费用决定（cid/hi/paid）；付款在入链付款处执行。
## 挂起浮层期间保留：选完目标后重入 cycle_react 才真正扣费 / 跳过费用。
var _react_extra_decision: Dictionary = {}
## 羽毛旋风（unl-044）：响应窗二选一的模式选择（counter / tokens）。
var _counter_mode_choice: Dictionary = {}
## 全量战报（不随侧栏 240 行滚动裁剪），导出用。
var battle_log: Array = []
## 无头推演：让「人类侧」也走 AI 决策（响应窗/触发链都用 AI 处理）。
var ai_both_sides: bool = false
## AI 模式下哪一侧由 AI 操作：空 = 默认 [false, true]（side 0 人类 / side 1 AI）。
## [true, false] = side 0 AI / side 1 人类；用于战报继续与任意一侧接管。
var ai_sides: Array = []
## 走位评分的随机抖动幅度（每个候选额外加 0..2*ai_move_noise 分）。
## 默认 0.2 → 0/0.2/0.4 三档，用来打散同分走位；BC 采样时置 0 得到确定性老师，
## 否则标签里混入纯随机 tie-break，Move 的 Top-1 会被压在 67% 左右。
var ai_move_noise: float = 0.2
## BC 推理用的最近决策历史（口径同 tools/export_bc.gd：只记主阶段动作，最多 64 条）。
var bc_history: Array = []
var _bc_policy_script: GDScript = null
var _pimc_script_cache: GDScript = null
var pending_counter: Dictionary = {}
var last_cast_countered: bool = false   # 最近一次施放是否被反制（供 UI 提示）

# ---- 规则 311–313：优先行动权与焦点（2026-11-13 完整版） ----
# 312：任意时间点至多一位玩家拥有优先行动权（-1 = 无人；312.3 授予时生成或接管）。
# 313：任意时间点至多一位玩家拥有焦点（-1 = 无人；普通状态恒无焦点 313.5；
#       获得焦点同时获得优先行动权 313.2；让过优先行动权保留焦点 313.3）。
var priority_side: int = -1
var focus_side: int = -1
# 308.1 口径：法术对决进行中（首个结算链项目进入 → 链清空且全员让过为止）。
var duel_active: bool = false
# 战斗开始的法术对决：先问进攻方，再问防守方；双方让过后继续战斗结算。
var pending_combat_showdown: Dictionary = {}
## 战斗伤害交互分配（人类侧）：{side,total,remaining,order,targets,ctx}
## 只暂停「人类自己那一半伤害」；AI 侧照常按默认序自动分配。
var pending_damage: Dictionary = {}
var _combat_duel_asked_defender: bool = false
## 战斗法术对决开环：本轮已经让过的玩家集合。出牌会重置本轮；
## 双方都让过才进入战斗结算（保证「你出牌 → 对手让过 → 焦点回你」）。
var _duel_open_passed: Dictionary = {}
## 本场战斗的序号：用于「每个进攻单位每场战斗只触发一次」的入战事件去重。
## 战斗结束时清空 key，下一场战斗重新编号。
var _combat_serial: int = 0
var _combat_serial_key: String = ""
## 开战触发（敌方进攻此处等）上链后挂起的战斗：链结算完再以「跳过对决」重入。
var _resume_showdown: Dictionary = {}
## 「对决在此处开始」触发（黛安娜）先上链时，挂起的对决开环询问：
## 触发链结算完再补 _ask_combat_duel，避免非战斗对决漏掉开环窗口。
var _duel_open_resume: Dictionary = {}
# 339：连续让过计数（1v1：2 = 所有玩家依次让过且无人加项 → 步骤 4 结算）。
var pass_count: int = 0
# 结算链项的唯一序号（反制牌定位目标用）与结算重入守卫。
var _chain_seq: int = 0
var _chain_busy: bool = false
# ---------- FAQ 59：FEPR 阶段与延后清理（318–323 / 187.4.c） ----------
# 确认（CONFIRM）、结算（EXECUTE/RESOLVE）、让过（PASS）期间绝不运行 cleanup；
# 期间触发的清理只登记到 cleanup_pending，等阶段退出后的安全泵点再跑。
const CLEANUP_REASON_PHASE := 1    # 319.2 阶段转换
const CLEANUP_REASON_CHAIN := 2    # 319.3/319.4 链项增删/确认
const CLEANUP_REASON_OBJECT := 4   # 319.5 物体进出场地（战斗收尾等）
const CLEANUP_REASON_STATE := 8    # 319.6 状态改变
const CLEANUP_REASON_MOVE := 16    # 319.8 移动完成
const CLEANUP_REASON_SCORE := 32   # 计分/胜利判定后
var fepr_stage: int = FeprStage.IDLE
var fepr_depth: int = 0
var cleanup_pending: bool = false
var cleanup_pending_reason: int = 0
## 本回合已「确认」的法术（FAQ 31 崩解之沙）：{side, cid, seq, turn}。
## 只记确认，不记结算——被无效化/未结算的法术同样算「打出过」。
var spell_confirm_log: Array = []
## 当前正在选目标的法术/技能是否因「世界之壳 亥宿」全局无视法盾（FAQ 50）。
## 只在该次施放的选目标/付盾期间为 true，收尾即清空。
var _cast_shield_ignore: bool = false
## 灵魂折镜夺取控制权后，法术仍回到原施法者的牌堆（所有权不随控制权变更）。
## cid -> 原施法者 side；_finish_spell / 被反制时的牌张归处读取后清除。
var _spell_owner_override: Dictionary = {}

# ---- 法术对决链（后发先至 LIFO） ----
# 官方时机模型（维护者 2026-11-11 拍板）：
#   · [迅捷] = Action：你的回合 / 法术对决 / 对手回合都能打出，但**不能插队**，
#     只能在链为空时打出，占据链头；因后发先至，链头最后结算 → [迅捷] 只能最后结算。
#   · [反应] = Reaction：可一直插队，链任意深度都能响应；压到链尾 → 先结算。
#   · 链头 = index 0（最先打出，最后结算）；链尾 = 末尾（最后打出，最先结算）。
# 简化引擎里链由「反制响应窗口」驱动；常规出牌链恒空，故不影响既有即时结算路径。
var spell_chain: Array = []            # [{side, cid, timing:"quick"|"reaction"|"normal"}]
# 触发式技能：链忙 / 有待决时先暂存，等当前结算完再按 383.3.d 入链。
var deferred_trigger_items: Array = []
# [绝念]：同一摧毁事件中同时死亡的多个单位先收集，事件结束后按 383.3.d 一起入链。
var pending_death_triggers: Array = []
# 同一次移动的多个同时触发（莉莉娅 / 远见面具 / 卡兹克…）先收集，移动事件结束再一起入链。
# 不批量的话，先入链者会立刻开响应窗，后面的触发被 defer 到窗口之后、单独再开一次窗。
var _move_trigger_batch: Array = []
var _move_trigger_batching: bool = false
var _effect_move_depth: int = 0
var _death_batch_depth: int = 0
# 控潮者「可以换位」：确认阶段先选目标，选定后才把触发式技能放入结算链；
# 不选目标则本次技能不触发、不入链（383.3.a）。
var pending_trigger_placement: Array = []
# 厄斐琉斯：同一贴附事件里原技能与复制技能同时触发 → 逐个询问人类选择。
var _aph_choice_queue: Array = []
var _dispatch_swap_target: int = -1
var _dispatch_swap_uid: int = -1
var _dispatch_swap_declined: bool = false
# 预选目标（通用触发效果）：链项结算时直接使用，不再二次询问
var _prechain_target: int = -1
var _prechain_kind: String = ""
var _prechain_extra: Dictionary = {}
var _prechain_consumed: bool = false
## 上链前选定的装备目标（法术指向装备时使用；-1 = 无）。链项会记录 target_gear_uid，
## 供「极速反制」等按真实目标判定，而不是按「法术能不能指定装备」近似。
var _prechain_gear_uid: int = -1
# ---- 定向效果 / 看顶 / 待命（本轮新增，均带完整交互） ----
var pending_target: Dictionary = {}    # 待选目标：{side, kind:"swap"|"move_base", src_uid, cid}
var flow_state: Dictionary = {}             # 声明式效果流程的当前状态（EffectFlow）
var pending_permutation: Dictionary = {}   # 多个同方触发同时结算 → 人类排序浮层
var _perm_bypass: bool = false             # 排序完成后直接入链，避免再次弹排序
var pending_peek: Dictionary = {}      # 看顶：{side, stage:"view"|"predict"|"reveal"|"forecast_play", cid}
var promise_future: Dictionary = {}    # 光明未来：看顶/放逐/免费打出的分步状态
var pending_alt_play: Dictionary = {}  # 嚼火者弃置改打出：{side, cid, cost}
var ambush: Array = [[], []]           # [待命] 面朝下搁置的卡（按 side 持续跨回合）
## 与 ambush 逐项对齐：每张待命牌「被放置时，其主人正处在自己的第几个回合」。
## 官方校验（APK 实证）：「刚放置的待命牌本回合不能打出」——放置与翻出必须跨回合。
## 注意用 own_turn_number 而不是全局 turn：后者是「轮」，
## 同一轮里 P1 放置、P2 回合翻出属于合法操作，不能被误伤。
var ambush_turn: Array = [[], []]
var ambush_loc: Array = [[], []]     # 与 ambush 平行：面朝下牌所在位置（bf0/bf1）
## 与 ambush 平行：本张待命牌支付的费用种类（{"kind":"power"} / {"kind":"energy"}），
## 供「同回合撤回」精确返还；旧的直接构造数据缺项时按 power 处理。
var ambush_paid: Array = [[], []]
## 本次 ambush_flip 是否刚为翻出的 [待命] 法术新开了反制窗口（见 ambush_flip）。
var _ambush_flip_new_window: bool = false
## 本次 ambush_flip 是否把翻出的 [待命] 法术压进了已有结算链（嵌套响应窗场景）。
var _ambush_flip_chain_item: bool = false
## 从正面朝下打出的单位所在战场：811.1.d.3 要求其 on-play 目标也只能在这里选
## （811.1.d 的例外：该处没有合法目标 / 效果明确要求其他位置，如控潮者）。
var _ambush_flip_unit_bf: int = -1
var next_spell_discount: Array = [0, 0] # 狂暴龙怪：本回合下一个法术费用 -N（原型无法术，惰性）
var next_spell_echo: Array = [0, 0]     # 预时之门：本回合打出的下一个法术获得 [回响]
## 邪鸦魔典：本回合打出的下一个法术每段伤害 +N（打出时转移到 cast_spell_damage_plus）
var _kennen_banish_cid: String = ""
var next_spell_damage_plus: Array = [0, 0]
## 当前正在结算的法术继承的伤害加成（多段法术每段都 +N，收尾/被反制时清零）
var cast_spell_damage_plus: Array = [0, 0]
var next_card_discount: Array = [{}, {}] # 星界灵鹭：本回合下一张卡费用 -[2] 和 -[A][A]
## 本次打出的可选额外费用记录（厄塔汗 / 追猎雪狼 / 安全检查员 / 波比 / 娜美等）
var play_extra: Dictionary = {}
## UNL 第 10 批：额外费用确认浮层（仅 ui_reactions 开启时挂起）
## {side, cid, hi, col, row, haste_pay, via, gear_uid, spec, title, options}
var pending_extra_cost: Dictionary = {}
## 策略侧：带 [急速] 的单位是否支付额外费用，作为独立待决给 PPO 决策。
var pending_haste_choice: Dictionary = {}
# 「打出前选择任意数量」：海妖猎手（消耗增益降费）/ 莱卓斯（摧毁友方降费）
var preplay_choice: Dictionary = {}
var preplay_discount: Array = [0, 0]
## 星籁歌姬：打出法术时「休眠传奇 + 3 名友方单位 → 费用 -2」的待确认/已生效状态。
var pending_siren_play: Dictionary = {}
var siren_discount: Array = [0, 0]
var siren_skip: Array = [false, false]
## 迅捷斥候：待命卡费用「[1] 还是 [C]」的待确认。
var pending_ambush_cost: Dictionary = {}
## 雷克塞光环：「从手牌以外打出 → 获得[急速]」的单位可选择支付额外费用。
## 按进场顺序排队，等没有其它待决浮层时逐个询问人类（AI 侧进场时即时结算）。
## 元素：{s, uid, cid}
var pending_offhand_haste: Array = []
## 策略侧手动支付：出牌前挂起，让策略选「横置/回收哪几枚符文」的偏好方案。
## plans = [{label, tap:[rune idx], recycle:[rune idx]}]；0 号恒为「自动」。
var pending_payment: Dictionary = {}
var _pay_plan_active: bool = false
## 表驱动传奇 [T] 的目标选择（人类侧）：{side, t}；选中后由 legend_t_target 携带 uid 重入。
var pending_legend_t: Dictionary = {}
var legend_t_target: Array = [-1, -1]
var preplay_decided: Array = [false, false]
## 追猎雪狼：玩家选定的「要摧毁的友方单位」与「已确认」标记（重入 play_card 时消费）。
var preplay_tag_destroy_uid: Array = [-1, -1]
var preplay_tag_destroy_decided: Array = [false, false]
## UNL 第 11 批：多步挑选链。官方大量卡牌要求「选 A 和 B」「选战场 + 选单位」
## 「移动任意数量…」，此前原型自动挑最强/第一个，玩家看不见也改不了。
## {side, cid, steps, step, choices, multi_selected, then, spec, echo_again}
var pick_chain: Dictionary = {}
## 挑选链效果移动后的「进入战场」待结算：{bf, side, before}
##（316.8.b.1 / 344.2：单位进入未控制的空战场 → 非战斗法术对决）
var _chain_move_entries: Array = []
## 玩家对本次额外费用的决定：{cid, paid}；play_card 消费后清空
var extra_cost_decision: Dictionary = {}
var extra_cost_declined_cid: String = ""   # 已放弃「消耗增益免费用」的牌：本次不再绕过费用校验
## UNL 第 12 批：完美谢幕 [回响] 多费用重复结算。
## 官方三种额外费用 [1] / [A] / [1]+[A] 可各付一次，最多把「选一个未选过的
## 效果」重复 4 次。用独立待决状态而非 pending_target，避免与模式内 damage /
## debuff 的选目标浮层抢同一条待决链。
## echo_repeat: {side, cid, costs, modes, used_costs, used_modes, casts, await}
## pending_echo_repeat: {side, phase: mode|cost, options, indices, title, hint}
var echo_repeat: Dictionary = {}
var pending_echo_repeat: Dictionary = {}
## 宣告属性标签：declared_tag[装备 cid] = 标签；unit_extra_tags[单位 uid] = 额外标签数组
var declared_tag: Dictionary = {}
var unit_extra_tags: Dictionary = {}
## 「强行复活」：本回合因额外费用被摧毁的友方单位费用，作为废牌堆打出的上限
var extra_cost_destroyed_cost: Dictionary = {}
## 最近一次打出的额外费用记录：供 apply_on_play 的 op 读取（on_play_if_paid 等）
var last_play_extra: Dictionary = {}
## 「下一个主阶段开始时」延迟队列：{side, op, bf, ...}
var next_main_queue: Array = []
## UNL 第 11 批延迟状态：
##  - 艾希「放逐的牌在该对手据守时返回手牌」：{owner, cid}
##  - 逆转碎片「每回合首次开始阶段摧毁」是否已触发（按玩家每回合重置）
var exiled_return_on_hold: Array = []
var reverse_shard_fired: Array = [false, false]
## 娜美：据守后本回合下一名单位以活跃状态进场并获得 [增益]
var next_unit_ready_gain: Array = [false, false]
var stat_ambush_set: int = 0
var stat_ambush_flips: int = 0
var stat_forecast_plays: int = 0
var stat_shield_pays: int = 0
## 本回合各side「已弃置手牌」张数：肆虐狂魂的[强攻]+[游走]条件（官方原文「如果你本回合内已经弃置过手牌」）
var discarded_this_turn: Array = [0, 0]
## 进攻触发挂起（崔斯特展示符文需选目标时，showdown 延后到目标结算之后）
var pending_attack: Dictionary = {}
## 战斗待发生队列：一处战斗/对决还没结算完时，又有单位进入另一处有敌军的战场 →
## 该场战斗排队，等当前战斗全部收尾后再按进入顺序开始（316.8/348 的「待发生」口径）。
var pending_battles: Array = []
## 远见面具：本次「进入战场」事件是否已结算过独战加成（避免同一场战斗重复入链）。
## 由 move_unit_loc / _finish_attack_entry 在新一次进入时清掉；start_turn 也会清。
var _far_sight_bf: Dictionary = {}
## 远见面具的「战斗场次」：每个战场每开一场新战斗 +1。去重键 = 场次+战场+uid，
## 同一场战斗同一单位只触发一次；一场打完后拉人再开新战斗可以再次触发。
var _far_sight_epoch: Dictionary = {}
## 每个战场「最后进入的单位所属方」：用于 323.8 自动开战时的进攻方推断。
var _bf_last_entrant: Array = [-1, -1, -1]
## 190.3.a / 466.2.c.1：每个战场「令它进入争夺状态的玩家」= 进攻方。
## 争夺状态一旦产生就保持到确立控制权（190.3.b），期间后续进场的单位不改变进攻方。
var _bf_contested_by: Array = [-1, -1, -1]
var _pending_battle_busy: bool = false
# 编队同时移动：逐单位走 move_unit_loc，但把「进入战场后的 showdown」压到全部落位后只开一次。
var _group_move_suppress_duel: bool = false
## ---------- UNL 第 14 批：废牌堆重播链 / 重复执行链 ----------
## 官方口径（Riftbound Core Rules，2026-10-09 版；UNL「破限」）：
##   · 涌泉之恨 unl-186-219：摧毁战场上 ≤3[S] 的单位后「进行一次：你可以选择支付[A]，
##     以此将此牌从废牌堆中打出」→ 真正的「从自己的废牌堆再次打出」。
##   · 不死军团 unl-025-219：[鼓舞] 条件下「你可以选择支付[3]和[C]，将我从废牌堆中打出」
##     → 同样是「从自己的废牌堆再次打出」（卡牌随单位离场进废牌堆后再被打出）。
##   · 曼舞手雷 unl-020-219：「其控制者可以选择支付[A]，以此再次打出此法术」
##     → 官方 FAQ 口径：重复执行效果不等于重新施放（Core Rules 820.3.a），
##       整张牌只算施放一次，因此走「重复执行」而非「废牌堆重播」。
## pending_trash_replay：等待确认「从废牌堆再次打出」
##   {side, cid, options, cost, mode:"spell"|"unit", title, hint, opts}
var pending_trash_replay: Dictionary = {}
## 废牌堆重播请求队列（同一时刻只弹一条确认，其余排队，避免互相覆盖）
var trash_replay_queue: Array = []
## 本回合已拒绝过重播的卡（避免「拒绝 → 立刻再问」死循环；下回合可再问）
var trash_replay_declined: Array = []
## 法术结算收尾（卡牌已进废牌堆）后才可确认的废牌堆重播请求
var pending_replay_req: Dictionary = {}
## 等待「是否支付费用以重复执行本法术」的待决状态（曼舞手雷）
##   {side(决定方), owner_side(法术控制者), cid, n, base_n, cost, title, hint}
var pending_repeat_exec: Dictionary = {}
## 本回合该法术已造成伤害的次数（曼舞手雷：每造成过一次伤害便额外 +1）
var spell_damage_hits: Dictionary = {}
## 本回合各 side 打出的卡牌 id（[鼓舞] 812.1.c「不同于该 Legion 卡的牌」精确判定）
var played_cids_this_turn: Array = [[], []]
## 废牌堆重播链深度（代码级防递归；费用本身也会限制链长）
var trash_replay_depth: int = 0

# ---------- UNL 第 17 批状态 ----------
var max_spell_cost_turn: Array = [0, 0]  # 烬：本回合单次施放的最高法力费用
var pit_active: bool = false             # 纳什男爵：「男爵巢穴」战场指示物已添置
var pit_ctrl: int = 0                    # 男爵巢穴归属（添置者）

## ---------- UNL 第 15 批：喷射球果「可选移动敌方 → 可选横置眩晕」链 ----------
## 官方原文 unl-133-219：
##   「当你打出此牌时，你可以选择移动一名敌方单位。
##     当你移动一名敌方单位时，你可以选择让此牌变为休眠状态，以此[眩晕]该敌方单位。」
## 全程复用 pending_target 的三种 kind（fruit_unit / fruit_dest / fruit_stun），
## 上下文（gear_uid / moved_uid）随待决字典传递，不新增独立状态，避免死锁。
# ---------- SFD（铸魂淬炼）状态 ----------
## 本回合各 side 已支付的符能点数（希维尔：支付过 [A][A] 后获得 [S]+2 与 [游走]）
var power_spent_this_turn: Array = [0, 0]
var spell_energy_spent_turn: Array = [0, 0]
## 丛林伏击：本回合所有友方单位以活跃状态进场
var mass_active_entry: Array = [false, false]
## 太阳圆盘：本回合打出的下一名单位以活跃状态进场（只消耗一次）
var next_unit_active_entry: Array = [false, false]
## 大喇叭：本回合接下来 N 次打出单位时抽 1 张。
var next_unit_draw: Array = [0, 0]
## 集结部队：本回合友方单位被打出时获得 [增益]
var mass_gain_play: Array = [false, false]
## 恶意收购：本回合夺取控制权的敌方单位 uid（回合结束归还并召回基地）
var temp_stolen: Array = [[], []]
## 德莱文：每回合首次赢得战斗已得分
var hero_win_scored: Array = [false, false]
## 荣耀行刑官：本回合征服过的战场（栖息的冥龙只能打到这些战场）
var conquered_this_turn: Array = [[], []]
## 正在结算战斗（用于「在战斗中被摧毁」类触发）
var _combat_active: bool = false
## FAQ 29 嵌套：当前正在分配的是「第一段替死暂停后的第二段战斗伤害」。
## 此时触发的替死只能用不贡献本场战斗伤害的友方，避免回滚已分配的第一段伤害。
var _combat_second_pass: bool = false
## 本次战斗中被替死献祭的单位战力（按侧）：这些单位不造成战斗伤害。
var _combat_sacrifice_might: Dictionary = {}
var _combat_bf: int = -1
## 同一次伤害分配中将被摧毁的单位快照（含当前仍在场上的）。
## 红铁男替死：和铁男一起死的友方单位也是合法替死目标（死了也算「改为摧毁」），
## 但它们在批次结算中可能已被移出 units → 用快照保住候选，不能按「已离场」拒掉。
var _death_batch_dying: Array = []
## 红铁男替死：战斗伤害结算中途挂起时保存续结算上下文（确认后从这里继续）。
var _combat_resume: Dictionary = {}
## 本次施法是否支付了 [回响]
var spell_echo_this_cast: bool = false
var spell_echo_suppress: bool = false
## 玩家自建卡组（空 = 用卡池预构筑）。由开始页通过 custom 参数传入。
var custom_player_deck: Array = []
var custom_opp_deck: Array = []     # AI 对手的卡组（空 = 卡池预构筑）
var custom_opp_sideboard: Array = [] # AI 对手的备牌（按对局自动换备用）
var custom_opp_runes: Array = []     # AI 对手的符文牌堆（跨卡组对局用）
var custom_player_sideboard: Array = [] # 玩家侧备牌（无头推演里也给这一侧换备用）
var custom_opp_legend: String = ""   # AI 对手卡组的传奇名（对局识别用）
var custom_opp_legend_id: String = "" # AI 对手卡组的传奇 id（打分器权重用）
var bf_peak_pending: Array = [0, 0]  # 巨神峰之巅：本回合结束时要唤醒的符文数
## 巨神峰唤符已作为触发式技能上链时的「待续回合结束」标记（-1 = 无）。
var _end_turn_resume: int = -1
var bf_turn_flags: Dictionary = {}  # 战场「每回合首次」标记（key 含回合号）
var bf_extra_ambush: Array = [0, 0] # 班德尔树：本回合额外待命部署数
var bf_next_unit_haste: Array = [false, false] # 野火帮秘密基地
var bf_unit_penalty_turn: Array = [-1, -1] # 海力亚秘库
var bf_gear_t_used: Array = [false, false] # 皮城锻炉：每回合首次装备主动技
var gear_recycle_prepaid: Dictionary = {} # 装备 [T] 的「回收 N 张废牌」费用已由 UI 手动选好
var bf_black_market_used: Array = [false, false] # 黑市：每回合一次
var custom_player_runes: Array = []

## 对局格式："normal" = 标准禁卡；其它（含空串 / "wild"）= 无限制。
## 由 custom.format 传入；训练/推理与权重选择都按它分流。
var format: String = "wild"
## 备牌决策阶段：side -> {"pool": Array, "done": bool}；空 = 该侧无备牌待决。
var sideboard_pending: Array = [{}, {}]

## 延迟发牌：「备牌调整」必须发生在发牌之前。
## 否则起手 4 张是从**换备前**的牌库抽出来的 —— 玩家可能一边把某张牌换出主牌，
## 一边把它留在自己手里，规则与观感同时崩。传 defer_deal=true 时 new_game() 不发牌，
## 由 UI 在备牌锁定（改完抽牌堆）之后再调 deal_opening()。
var defer_deal := false
var hand_dealt := false
## 预设开局牌序（官方回放「同牌序开局」/ 种子导入）：
##   {"decks": [[side0 全牌库], [side1 全牌库]], "runes": [[符文...], [符文...]]}
## decks 末尾是牌库顶（deal_opening 从末尾抽 4 张即得记录的起手）；空 = 正常洗牌。
var preset_opening: Dictionary = {}
## 统计用「上手」记录：本局调度完成后的手牌 + 之后从牌库进入手牌的卡。
## 每侧每张牌只记一次；供 tools/card_stats.gd 计算「上手胜率」。
var drawn_cards: Array = [[], []]
var _drawn_seen: Array = [{}, {}]


func _init(bundle: Dictionary, seed_value: int = 20261110, custom: Dictionary = {}) -> void:
	_bundle = bundle
	# 不传 format 的纯模拟调用（审计 / 压测）按「不限」处理，保持既有战场组合；
	# 真实对局一定经 AppState.battle_setup() 带上 normal / wild。
	run_seed = seed_value
	defer_deal = bool(custom.get("defer_deal", false))
	preset_opening = {}
	var op_v: Variant = custom.get("opening", null)
	if typeof(op_v) == TYPE_DICTIONARY:
		preset_opening = (op_v as Dictionary).duplicate(true)
	format = String(custom.get("format", "wild"))
	var fmt := format
	var playable: Dictionary = bundle.get("game", {})
	names = bundle.get("names", {})
	meta = playable.get("meta", {})
	legend = playable.get("legend", {})
	hero = playable.get("hero", {})
	legend_effect = String(legend.get("effect_id", ""))
	# 宇宙构筑可能选中 RAD 原始 id（如 rad-139-167）→ 折算到池内变体的既有分支，
	# 让同一名传奇无论用哪一版都能命中同一套已实装效果。
	legend_name_side[0] = String(legend.get("name", ""))
	legend_effect_side[0] = legend_effect
	var canon_name := String(legend.get("name", ""))
	if RAD_LEGEND_CANON.has(canon_name):
		legend_effect = String(RAD_LEGEND_CANON[canon_name])
	# 卡组专用 AI：按传奇识别（目前只有虚空遁地兽 / 雷克塞）。
	deck_ai_kind = DeckAI.kind_of(self)
	for c in playable.get("cards", []):
		# power_domain 保持数据里的单色原值（工具 / 测试 / 构筑按它取「主色」）；
		# 多色卡的 [c] 用 domain_key_of() 在支付/校验处现算 "a|b" 键。
		cards[String(c["id"])] = c
	deck_template = (playable.get("deck", []) as Array).duplicate()
	rune_deck_template = (playable.get("rune_deck", []) as Array).duplicate(true)
	# 开始页带来的玩家自建卡组 / 符文（只作用于 side 0；AI 仍用卡池预构筑）。
	# 过滤掉本卡池不认识的 id，避免手改存档导致抽牌时 cards[cid] 崩溃。
	for cid in (custom.get("deck", []) as Array):
		if cards.has(String(cid)):
			custom_player_deck.append(String(cid))
	for cid in (custom.get("opp_deck", []) as Array):
		custom_opp_deck.append(String(cid))
	# 英雄槽按侧拆开：side 0 用 bundle 英雄；AI 对手优先用 opp_hero_id。
	hero_side[0] = hero
	var ohid := String(custom.get("opp_hero_id", ""))
	if ohid != "":
		if cards.has(ohid):
			hero_side[1] = cards[ohid]
	elif custom_opp_deck.is_empty():
		# 没给对手卡组 = AI 用同一份预构筑 → 镜像同一英雄。
		hero_side[1] = hero
	custom_opp_runes = (custom.get("opp_runes", []) as Array).duplicate(true)
	custom_opp_legend = String(custom.get("opp_legend", ""))
	if custom_opp_legend != "":
		legend_name_side[1] = custom_opp_legend
	legend_effect_side[1] = String(custom.get("opp_legend_effect", ""))
	# 对手的普通印刷 / 异画传奇也折算到池内正主效果：
	# 卡组记录里可能是 rad-153（痛苦之拥普通印刷），而专用代码只认 rad-175。
	if custom_opp_legend != "" and RAD_LEGEND_CANON.has(custom_opp_legend):
		legend_effect_side[1] = String(RAD_LEGEND_CANON[custom_opp_legend])
	custom_opp_legend_id = String(custom.get("opp_legend_id", ""))
	for cid in (custom.get("opp_sideboard", []) as Array):
		if cards.has(String(cid)):
			custom_opp_sideboard.append(String(cid))
	# 玩家侧备牌：无头推演（未 defer_deal）用来自动换备；UI 手动换备窗直接读 AppState。
	for cid in (custom.get("sideboard", []) as Array):
		if cards.has(String(cid)):
			custom_player_sideboard.append(String(cid))
	# 妮蔻（FAQ 2）：构筑时勾选的最多 3 名传奇，按 side 分开记录。
	var nk0: Variant = custom.get("neeko_legends", [])
	if nk0 is Array:
		var nk0_ids: Array = []
		for lid in (nk0 as Array):
			if String(lid) != "" and not nk0_ids.has(String(lid)):
				nk0_ids.append(String(lid))
			if nk0_ids.size() >= 3:
				break
		if not nk0_ids.is_empty():
			set_neeko_legend_options(0, nk0_ids)
	var nk1: Variant = custom.get("opp_neeko_legends", [])
	if nk1 is Array:
		var nk1_ids: Array = []
		for lid in (nk1 as Array):
			if String(lid) != "" and not nk1_ids.has(String(lid)):
				nk1_ids.append(String(lid))
			if nk1_ids.size() >= 3:
				break
		if not nk1_ids.is_empty():
			set_neeko_legend_options(1, nk1_ids)
	custom_player_runes = (custom.get("runes", []) as Array).duplicate(true)
	var st0 := String(custom.get("ai_strength0", ""))
	var st1 := String(custom.get("ai_strength1", ""))
	if st0 != "" or st1 != "":
		ai_strength_side = [st0, st1]
	var st := String(custom.get("ai_strength", ""))
	if st in ["easy", "normal", "learned", "guard", "bcg", "bc", "ppo", "league", "claude"]:
		ai_strength = st
	var cm := String(custom.get("mode", ""))
	if cm == "AI" or cm == "hotseat":
		mode = cm
	domain_identity = (meta.get("domain_identity", []) as Array).duplicate()
	domain_palette = meta.get("domain_palette", {})
	for x in playable.get("battlefields", []):
		var bid := ""
		if x is Dictionary:
			bid = String((x as Dictionary).get("id", ""))
		else:
			bid = String(x)
		if bid != "" and fmt == "normal" \
				and DeckStore.is_banned_battlefield(bundle, bid, fmt):
			continue
		if x is Dictionary:
			bf_cards.append((x as Dictionary).duplicate(true))
			bf_names.append(String((x as Dictionary).get("name", bid)))
		else:
			var bn := String(names.get(bid, bid))
			bf_names.append(bn)
			bf_cards.append({"id": bid, "name": bn})
	# 标准模式过滤禁卡后可能凑不满 2 个战场位，按编辑器同一套默认候选补齐
	# （同系列优先），保证开局战场与卡组里显示的 3 张一致。
	if bf_cards.size() < 2:
		for cand in DeckStore.default_battlefields(bundle, 3, fmt):
			var bid2 := String(cand)
			var dup := false
			for c in bf_cards:
				if String((c as Dictionary).get("id", "")) == bid2:
					dup = true
					break
			if dup:
				continue
			var fc := DeckStore.battlefield_by_id(bundle, bid2)
			if fc.is_empty():
				continue
			bf_cards.append(fc.duplicate(true))
			bf_names.append(String(fc.get("name", bid2)))
			if bf_cards.size() >= 2:
				break
	# 自建卡组携带 3 张战场：本局玩家使用第 1 张；对手（AI）从卡池战场中
# 选一张不同的。1v1 桌面仍只有 2 个战场位（官方：双方各放置 1 张）。
	var custom_bfs: Array = (custom.get("battlefields", []) as Array)
	if not custom_bfs.is_empty():
		var full_by_id := {}
		for c in ((bundle.get("full", {}) as Dictionary).get("cards", []) as Array):
			full_by_id[String((c as Dictionary).get("id", ""))] = c
		var player_bid := String(custom_bfs[0])
		var ai_bid := ""
		# 对手卡组自带 3 张战场时，优先用对手所选的第 1 张，而不是卡池默认。
		for cand_o in (custom.get("opp_battlefields", []) as Array):
			var oc := String(cand_o)
			if oc == "" or oc == player_bid:
				continue
			if fmt == "normal" and DeckStore.is_banned_battlefield(bundle, oc, fmt):
				continue
			ai_bid = oc
			break
		if ai_bid == "":
			for x in (playable.get("battlefields", []) as Array):
				var cand := ""
				if x is Dictionary:
					cand = String((x as Dictionary).get("id", ""))
				else:
					cand = String(x)
				if cand == "" or cand == player_bid:
					continue
				# AI 的战场同样不能是正常模式禁卡（此前会直接拿到力量方尖碑）。
				if fmt == "normal" and DeckStore.is_banned_battlefield(bundle, cand, fmt):
					continue
				ai_bid = cand
				break
		if ai_bid == "":
			for c in bf_cards:
				var cand2 := String((c as Dictionary).get("id", ""))
				if cand2 != "" and cand2 != player_bid:
					ai_bid = cand2
					break
		if ai_bid == "":
			ai_bid = player_bid
		bf_cards = []
		bf_names = []
		for bid_c in [player_bid, ai_bid]:
			var fc: Dictionary = full_by_id.get(bid_c, {})
			var nm_c := String(fc.get("name", names.get(bid_c, bid_c)))
			bf_names.append(nm_c)
			bf_cards.append({"id": bid_c, "name": nm_c,
				"description": String(fc.get("description", ""))})
	if bf_names.size() < 2:
		bf_names = ["战场 A", "战场 B"]
	# 卡池可能收录 3~4 个战场，而棋盘只有 2 个战场位。
	# 按种子轮换一对，让补入的战场（攀圣长阶 / 遗忘丰碑 / 沉没神庙 / 草丛）
	# 也能实际出现在对局中。
	if bf_cards.size() > 2:
		var off_bf := absi(int(seed_value)) % bf_cards.size()
		if off_bf > 0:
			bf_cards = (bf_cards as Array).slice(off_bf) \
				+ (bf_cards as Array).slice(0, off_bf)
			bf_names = (bf_names as Array).slice(off_bf) \
				+ (bf_names as Array).slice(0, off_bf)
	rng.seed = seed_value
	# 战前准备掷硬币的结果：先手方由 UI 传入（官方 115.1 公平随机）；缺省 0 保持旧行为。
	first_side = 1 if int(custom.get("first_side", 0)) == 1 else 0
	new_game()


# ---------- 基础工具 ----------

## 单位所属者（owner）：卡牌的拥有者，与控制者 side 不同。
## 普通单位从未被夺取，缺少 owner 字段 → 兜底为 side（旧快照兼容）。
## 临时夺取（恶意收购）尚未盖章时，用 temp_owner 兜底。
func unit_owner(u: Dictionary) -> int:
	return int(u.get("owner", u.get("temp_owner", u.get("side", 0))))


func side_name(s: int) -> String:
	if mode == "AI":
		return "AI" if _ai_side_of(s) else "你"
	return "你" if s == 0 else "对手"


func log_line(msg: String, kind: String = "") -> void:
	if not log_enabled:
		return
	battle_log.append({"t": "T%d" % turn, "m": msg, "c": kind})
	# 复盘快照用 battle_log 的下标定位时间点：上限放宽，避免长局裁剪后下标错位。
	if battle_log.size() > 20000:
		battle_log.pop_front()
	lines.append({"t": "T%d" % turn, "m": msg, "c": kind})
	if lines.size() > 240:
		lines.pop_front()
	logged.emit(msg, kind)


func bf_of(c: int, r: int) -> int:
	if r == BF_ROW and c < RIFT:
		return 0
	if r == BF_ROW and c > RIFT:
		return 1
	# 纳什男爵 [精确]：「男爵巢穴」战场指示物添置在中缝格 (RIFT, BF_ROW)
	if r == BF_ROW and c == RIFT and pit_active:
		return 2
	return -1


# ---------- 复盘快照（战报回放），实现见 BattleSnapshot ----------
const SNAPSHOT_EXCLUDE := BATTLE_SNAPSHOT.SNAPSHOT_EXCLUDE
const NET_LIVE_KEYS := BATTLE_SNAPSHOT.NET_LIVE_KEYS

## 全量日志（含复盘快照）；导出时原样带走。
var fx_journal: Array = []
var fx_seq: int = 0

## 未知 op 记账（effect-debt）：数据声明了 op 但引擎没处理时追加一条。
## 只用于开发审计/回归断言，不进快照、不进训练观测。
var unknown_ops: Array = []

func capture_snapshot(include_live: bool = false) -> Dictionary:
	return BATTLE_SNAPSHOT.capture_snapshot_impl(self, include_live)

func restore_snapshot(st: Dictionary, keep_live: bool = false) -> void:
	BATTLE_SNAPSHOT.restore_snapshot_impl(self, st, keep_live)

func snapshot_signature() -> String:
	return BATTLE_SNAPSHOT.snapshot_signature_impl(self)


# ---------- 位置模型（官方核心规则 197 / 146.1 / 170.6） ----------
## 官方规则里单位只有「位置」：所属基地 或 某处战场；战场内部没有坐标，
## 同一战场可同时存在任意数量单位（170.6）。
## 引擎口径：
##   * `u["loc"]` 是唯一的规则位置（"base" / "bf0" / "bf1" / "bf2"）；
##   * `col` / `row` 降级为**显示序号**（UI 排布用），不再参与移动/到达判定；
##   * loc 缺失时由 col/row 反推（兼容旧存档 / 旧测试构造的单位）。
const LOC_BASE := "base"


func loc_of(u: Dictionary) -> String:
	return BATTLE_POSITIONS.loc_of(self, u)
func loc_bf(loc: String) -> int:
	return BATTLE_POSITIONS.loc_bf(self, loc)
func is_base_loc(loc: String) -> bool:
	return BATTLE_POSITIONS.is_base_loc(self, loc)
func loc_label(loc: String) -> String:
	return BATTLE_POSITIONS.loc_label(self, loc)
func units_at_loc(loc: String, side_filter: int = -1) -> Array:
	return BATTLE_POSITIONS.units_at_loc(self, loc, side_filter)
func place_unit(u: Dictionary, loc: String) -> void:
	return BATTLE_POSITIONS.place_unit(self, u, loc)
func place_unit_at(u: Dictionary, c: int, r: int) -> void:
	return BATTLE_POSITIONS.place_unit_at(self, u, c, r)
func move_unit_to_loc(u: Dictionary, loc: String) -> void:
	return BATTLE_POSITIONS.move_unit_to_loc(self, u, loc)
func swap_unit_locs(a: Dictionary, b: Dictionary) -> bool:
	return BATTLE_POSITIONS.swap_unit_locs(self, a, b)
func _swap_might_between(s: int, a: Dictionary, b: Dictionary, cid: String) -> void:
	return BATTLE_POSITIONS._swap_might_between(self, s, a, b, cid)
func _swap_with_shadow_clone(s: int, zed_uid: int, clone_uid: int) -> bool:
	return BATTLE_POSITIONS._swap_with_shadow_clone(self, s, zed_uid, clone_uid)
func zone_key(c: int, r: int) -> String:
	return BATTLE_POSITIONS.zone_key(self, c, r)
func zone_label(c: int, r: int) -> String:
	return BATTLE_POSITIONS.zone_label(self, c, r)
func bf_label(b: int) -> String:
	return BATTLE_POSITIONS.bf_label(self, b)
func bf_id(b: int) -> String:
	return BATTLE_POSITIONS.bf_id(self, b)
func black_market_usable(s: int) -> bool:
	return BATTLE_POSITIONS.black_market_usable(self, s)
func use_black_market(s: int) -> bool:
	return BATTLE_POSITIONS.use_black_market(self, s)
func win_score() -> int:
	return BATTLE_POSITIONS.win_score(self)
func _bf_blocks_scoring(bf: int, s: int) -> bool:
	return BATTLE_POSITIONS._bf_blocks_scoring(self, bf, s)
func _bf_powerful_conquer_draw(bf: int, s: int, force_optional: bool = false) -> bool:
	return BATTLE_POSITIONS._bf_powerful_conquer_draw(self, bf, s, force_optional)
func _gale_ready(s: int, bf: int) -> bool:
	return BATTLE_POSITIONS._gale_ready(self, s, bf)
func _bf_first(s: int, bf: int, key: String) -> bool:
	return BATTLE_POSITIONS._bf_first(self, s, bf, key)
func _bf_grants_bulwark(u: Dictionary) -> bool:
	return BATTLE_POSITIONS._bf_grants_bulwark(self, u)
const BF_CONQUER_EFFECTS: Array = [
	"sfd-210-221", "ogn-287-298", "ogn-298-298", "sfd-212-221", "sfd-220-221",
	"sfd-207-221", "unl-217-219", "sfd-221-221", "sfd-217-221", "ogn-282-298",
	"ogn-291-298", "ven-162-166", "rad-166-167", "rad-162-167",
	"sfd-218-221", "ogn-289-298",
]
const BF_HOLD_EFFECTS: Array = [
	"ogn-275-298", "ogn-280-298", "ogn-288-298", "rad-160-167", "ven-165-166",
	"sfd-219-221", "sfd-214-221", "unl-207-219", "ogn-281-298", "ogn-293-298",
	"ogn-283-298", "unl-216-219", "unl-219-219", "ogn-286-298",
]


## 把战场触发压入结算链（383.3：给对手响应机会）。返回 true = 已上链，
## 调用方不要再同步结算；false = 无 UI / 没实装效果 → 走原来的同步路径。
func _bf_place_trigger(bf: int, s: int, trigger: String) -> bool:
	return BATTLE_POSITIONS._bf_place_trigger(self, bf, s, trigger)
func _bf_offer_optional(s: int, bf: int, bid: String, trigger: String, desc: String) -> bool:
	return BATTLE_POSITIONS._bf_offer_optional(self, s, bf, bid, trigger, desc)
func _offer_springs_move(s: int, bf: int, new_uid: int) -> bool:
	return BATTLE_POSITIONS._offer_springs_move(self, s, bf, new_uid)
func _bf_on_conquer(bf: int, s: int, force_optional: bool = false) -> void:
	return BATTLE_POSITIONS._bf_on_conquer(self, bf, s, force_optional)
func _bf_on_hold(bf: int, s: int, force_optional: bool = false) -> void:
	return BATTLE_POSITIONS._bf_on_hold(self, bf, s, force_optional)
func _first_deploy_col(s: int) -> int:
	return BATTLE_POSITIONS._first_deploy_col(self, s)
func domain_key_of(card: Dictionary) -> String:
	var doms: Array = []
	for d in (card.get("domains", []) as Array):
		var dd := String(d)
		if dd != "" and dd != "colorless" and not doms.has(dd):
			doms.append(dd)
	if doms.size() >= 2:
		return "|".join(doms)
	var pd := String(card.get("power_domain", ""))
	if pd != "" and not pd.contains("|"):
		return pd
	return String(doms[0]) if doms.size() == 1 else ""


## 领域键 → 领域列表；空串 / "own" = 任意色（返回空数组 = 不过滤）。
func domain_key_list(key: String) -> Array:
	if key == "" or key == "own":
		return []
	return key.split("|", false)


## 卡牌是否具有某领域（多色卡的 power_domain 是 "a|b"，不能用 == 判）。
func card_has_domain(card: Dictionary, d: String) -> bool:
	if d == "":
		return true
	for x in (card.get("domains", []) as Array):
		if String(x) == d:
			return true
	return false


func domain_label(d: String) -> String:
	var parts := domain_key_list(d)
	if parts.size() > 1:
		var labels: Array = []
		for p in parts:
			labels.append(domain_label(String(p)))
		return "/".join(labels)
	if domain_palette.has(d):
		return String((domain_palette[d] as Dictionary).get("name", d))
	return d


func domain_rgb(d: String) -> Array:
	var parts := domain_key_list(d)
	if parts.size() > 1:
		# 多色键：取各领域颜色的平均值（UI 边框/角标用），避免落到默认灰。
		var acc := [0.0, 0.0, 0.0]
		for p in parts:
			var rgb: Array = domain_rgb(String(p))
			for k in range(3):
				acc[k] = float(acc[k]) + float(rgb[k]) / float(parts.size())
		return acc
	if domain_palette.has(d):
		return (domain_palette[d] as Dictionary).get("rgb", [0.7, 0.7, 0.7]) as Array
	return [0.7, 0.7, 0.7]


func ready_runes(s: int) -> int:
	var n := 0
	for r in (ps[s]["rune_field"] as Array):
		if not bool(r["exhausted"]):
			n += 1
	return n


## ---------- 法力池 / 符能池 ----------

## 当前可用于支付法力的点数：已准备符文 + 法力池（含对决专用）。
## 皎月女神的传奇 [T] 产「仅对决可用」法力：对决中还没发动时也算作 1 点可用，
## 真正支付时由 _prefer_duel_legend 自动横置传奇（2026-12-04 维护者：
## 「有能用皎月传奇头付费的时候优先他」）。
func available_energy(s: int) -> int:
	return BATTLE_POOLS.available_energy(self, s)
## 传奇 [T] 的「仅对决可用」法力是否还能发动（=1）。不调用
## legend_t_block_reason，避免 available_energy ↔ 阻挡原因 递归。
func _duel_legend_potential(s: int) -> int:
	return BATTLE_POOLS._duel_legend_potential(self, s)
var _prefer_legend_busy: bool = false


## 资源型传奇 [T] 的潜在产出（尚未发动）：scope = gear/spell/unit/duel。
## 只返回与 scope 匹配的「专用」资源；通用资源不在这里自动发动。
func _legend_resource_potential(s: int, scope: String) -> Dictionary:
	return BATTLE_POOLS._legend_resource_potential(self, s, scope)
## 这张牌/这笔费用对应的传奇资源用途（用于支付前自动发动 [T]）。
func _legend_scope_for_card(c: Dictionary) -> String:
	return BATTLE_POOLS._legend_scope_for_card(self, c)
## 支付对应类型的费用前，优先自动发动资源型传奇 [T]（山隐之焰装备符能 /
## 卡莎限法术符能 / 荒漠屠夫限单位法力 / 皎月对决法力）。人类 / AI 共用。
func _prefer_legend_resource(s: int, scope: String,
		need_energy: int = -1, need_power: int = -1) -> void:
	return BATTLE_POOLS._prefer_legend_resource(self, s, scope, need_energy, need_power)
## 对决中优先把「仅对决可用」的传奇 [T] 打掉：这笔法力回合结束就清空，
## 留到后面没有额外收益。由 _pay_single / spend_runes 在真正扣费前调用。
func _prefer_duel_legend(s: int) -> void:
	return BATTLE_POOLS._prefer_duel_legend(self, s)
## AI 付符能前自动横置「印」（0 费、[T]：[获得][C]），按领域匹配，
## 先印/池再回收符文（与支付优先级一致）。
func _ai_use_seal_power(s: int, need: int, domain: String) -> void:
	return BATTLE_POOLS._ai_use_seal_power(self, s, need, domain)
## 手牌里的「印」下标（0 费、[T] 产符能）；-1 = 没有。
func _ai_seal_in_hand(s: int) -> int:
	return BATTLE_POOLS._ai_seal_in_hand(self, s)
## 符能池总点数（任意领域合并）。
func power_pool_total(s: int) -> int:
	return BATTLE_POOLS.power_pool_total(self, s)
## 指定领域可用的符能池点数：同色符文产出的符能 + [C]/[A] 任意领域符能。
## domain 为空 = 任意色（[A]），所有池内符能都可用；
## "mind|order" 这样的多色键 = 两种颜色的池合计（多色卡的 [c]，任一领域可付）。
func power_pool_for(s: int, domain: String) -> int:
	return BATTLE_POOLS.power_pool_for(self, s, domain)
## 手动回费：登记玩家点选的回收符文（rune_field 下标），只对 cid 这一次支付生效。
func set_manual_recycle(s: int, idxs: Array, cid: String) -> void:
	return BATTLE_POOLS.set_manual_recycle(self, s, idxs, cid)
func clear_manual_recycle(s: int) -> void:
	return BATTLE_POOLS.clear_manual_recycle(self, s)
## 手动支付（法力段）：登记玩家点选的要横置产法力的符文（rune_field 下标）。
## 与 set_manual_recycle 共用 cid 键；支付一次后清空。
func set_manual_tap(s: int, idxs: Array, cid: String) -> void:
	return BATTLE_POOLS.set_manual_tap(self, s, idxs, cid)
func clear_manual_tap(s: int) -> void:
	return BATTLE_POOLS.clear_manual_tap(self, s)
## 手动支付（金币 [A] 段）：登记玩家点选使用几枚金币符能；支付一次后清空。
## cid 键与 manual_recycle 同口径（"__ability__" = 无卡牌 id 的技能费用）。
func set_manual_coin(s: int, n: int, cid: String) -> void:
	return BATTLE_POOLS.set_manual_coin(self, s, n, cid)
func clear_manual_coin(s: int) -> void:
	return BATTLE_POOLS.clear_manual_coin(self, s)
## 支付预览：本次打牌还需要横置几枚符文来产法力（池/限用途资源之后的缺口）。
## 与 spend_runes 的前半段同口径；不消耗任何资源。
## 本张牌当前的名义法力费用（动态费用/减费后，未扣法力池 / 限费用法力）。
## 支付弹窗用它判断「这张牌到底要不要法力」，避免费用被池子抵掉时整段隐藏。
func energy_cost_total(s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> int:
	return BATTLE_POOLS.energy_cost_total(self, s, c, extra, discount)
func energy_tap_preview(s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> int:
	return BATTLE_POOLS.energy_tap_preview(self, s, c, extra, discount)
## 主动技能 / 装备 / 休眠触发等「纯费用」预览：法力池自动抵扣后还要横置几枚。
## 与 _pay_single 同口径（先扣对决专用，再扣普通法力池）；限用途法力不适用于这类费用。
func energy_tap_gap(s: int, raw: int) -> int:
	return BATTLE_POOLS.energy_tap_gap(self, s, raw)
## 指定领域当前可支付的总符能：场上该色符文 + 符能池。
## domain 为空 / "own" = 任意色（[A] 口径）。
func available_power(s: int, domain: String, gear_scope: bool = false) -> int:
	return BATTLE_POOLS.available_power(self, s, domain, gear_scope)
## 场上未横置的「印」能产出的符能（匹配领域时）。支付时会自动发动。
func _seal_power_potential(s: int, domain: String) -> int:
	return BATTLE_POOLS._seal_power_potential(self, s, domain)
## 从池里扣法力（先扣对决专用，避免过期浪费）；返回实际扣到的点数。
func _consume_mana_pool(s: int, need: int) -> int:
	return BATTLE_POOLS._consume_mana_pool(self, s, need)
## 从池里扣符能；domain 为空 = 任意领域，"a|b" = 这两种领域任选。返回实际扣到的点数。
func _consume_power_pool(s: int, need: int, domain: String) -> int:
	return BATTLE_POOLS._consume_power_pool(self, s, need, domain)
## 回收一枚「活跃」符文时，它的横置产能也一并进入法力池（先横置再回收）。
func _grant_recycled_rune_mana(s: int, r: Dictionary) -> void:
	return BATTLE_POOLS._grant_recycled_rune_mana(self, s, r)
func field_runes_of(s: int, d: String) -> int:
	return BATTLE_POOLS.field_runes_of(self, s, d)
## mana / runes 两个旧字段保留给 UI，恒等于「已准备符文数 / 场上符文总数」。
func sync_rune_counters(s: int) -> void:
	return BATTLE_POOLS.sync_rune_counters(self, s)
func rune_summary(s: int) -> String:
	return BATTLE_POOLS.rune_summary(self, s)
## 官方 Channel：从符文牌库顶召出 n 枚进场（后手首回合 3），总数守恒 12。
func channel_runes(s: int, n: int) -> void:
	return BATTLE_POOLS.channel_runes(self, s, n)
## 召出 N 枚休眠符文（内瑟斯等「召出一枚休眠的符文」）。
func channel_exhausted_rune(s: int, n: int = 1) -> int:
	return BATTLE_POOLS.channel_exhausted_rune(self, s, n)
## 单位的实付法力。SFD 动态费用：
##   攻城锤：本回合每打出过一张牌费用 -1（不低于 cost_floor）
##   虚空蜢：从手牌以外打出时费用 -2
## 是否控制着一处「有且仅有两名单位」的战场（律法守护者减费条件）。
func _owns_bf_with_two_units(s: int) -> bool:
	return BATTLE_POOLS._owns_bf_with_two_units(self, s)
## UNL 第 11 批：按场上 / 废牌堆实况动态减少法力费用。
## 在 can_play 与实际支付两端统一生效（不是事后返还），对未配置的卡原样返回。
## 海克斯科技护手：付费时按「己方最高战力」预减，选定宿主后需补收的差额。
func _equip_host_gap(s: int, host_uid: int) -> int:
	return BATTLE_POOLS._equip_host_gap(self, s, host_uid)
func _dynamic_cost_reduce(s: int, cid: String, base: int) -> int:
	return BATTLE_POOLS._dynamic_cost_reduce(self, s, cid, base)
## 易（UNL）：按经验档位减少法力/符能费用，取满足的最高档。
func _unit_level_cost_reduce(s: int, cid: String) -> Dictionary:
	return BATTLE_POOLS._unit_level_cost_reduce(self, s, cid)
func unit_energy_cost(s: int, cid: String, source: String = "hand") -> int:
	return BATTLE_POOLS.unit_energy_cost(self, s, cid, source)
## 「你的法术费用减少[1]和[A]」类光环（实干研究员 [已强化]）。
## 光环单位须在战场上；多个同名来源不叠加（取一份）。
func _spell_cost_reduce_aura(s: int) -> Dictionary:
	return BATTLE_POOLS._spell_cost_reduce_aura(self, s)
## 法术的实付法力。个别法术有动态费用：
##   霹天雳地：基础费用减去你控制单位中的最高战力（最低 0）。
##   薇古丝：处于战斗中时，友方法术 -1（不低于 1），敌方法术 +1。
func spell_energy_cost(s: int, cid: String) -> int:
	return BATTLE_POOLS.spell_energy_cost(self, s, cid)
## 抑制之盔：敌方装备让你打出的法术更贵。返回 {energy, power} 增量。
func _spell_cost_increase_aura(s: int) -> Dictionary:
	return BATTLE_POOLS._spell_cost_increase_aura(self, s)
## 两条费用必须同时满足：法力看已准备符文数（不分色）；符能看指定色符文数（含已横置）。

## ---------- 法术对决链操作 ----------

## 链深度（待结算项数）。0 = 链为空，此时可占链头开新链。
func chain_depth() -> int:
	return BATTLE_DUEL_CHAIN.chain_depth(self)
## 是否可占链头：链为空时才成立。[迅捷] Action 必须满足此条件。
func chain_is_head() -> bool:
	return BATTLE_DUEL_CHAIN.chain_is_head(self)
## 把一张牌压到链尾（后打出）。[反应] 插队即走这里。
func chain_push(s: int, cid: String, timing: String) -> void:
	return BATTLE_DUEL_CHAIN.chain_push(self, s, cid, timing)
## 后发先至的结算顺序：链尾（最后打出）→ 链头（最先打出）。
## 链头（含 [迅捷]）必然排在最后 → 「迅捷只能最后结算」。
func chain_resolve_order() -> Array:
	return BATTLE_DUEL_CHAIN.chain_resolve_order(self)
## 链头那一项的时机标记（用于验证「迅捷占链头 → 最后结算」）。
func chain_head_timing() -> String:
	return BATTLE_DUEL_CHAIN.chain_head_timing(self)
## 对决结束（放行 / 反制完成 / 回合切换）时清空链。
func chain_clear() -> void:
	return BATTLE_DUEL_CHAIN.chain_clear(self)
## 终局清理：把结算链、响应窗、选目标/弃牌/看顶/支付/额外费用等瞬态全部抹掉，
## 避免胜负弹窗被残留浮层盖住。保留 battle_log / fx_journal / 分数 / winner。
## 由 BattleScreen 在 finished 信号返回后 call_deferred 调用，避免在同步结算栈里
## 改掉调用方还在读的 pending_*。
func clear_transients_for_victory() -> void:
	return BATTLE_DUEL_CHAIN.clear_transients_for_victory(self)
## 时机许可标记：从效果表读取 [反应]/[迅捷]（all_kw_of 已合并 RAD_EFFECTS/RAD_SPELLS/RAD_GEAR）。
func _timing_flags(cid: String) -> Dictionary:
	return BATTLE_DUEL_CHAIN._timing_flags(self, cid)
## 时机门禁（维护者 2026-11-11 修正口径）：
##   [迅捷] = Action  —— 你的回合 / 法术对决 / 对手回合**都能打出**（"先于结算"在简化引擎里
##                      表现为可在响应窗口打出），但**无法随意插队**：结算是一条链，它必须
##                      占链头（链为空时打出）；后发先至 → [迅捷] 只能最后结算。
##   [反应] = Reaction —— 可一直插队，链任意深度、任意时机都能响应；压到链尾 → 先结算。
##   [待命]/[潜伏]    —— 反应窗口翻面打出，等同 [反应]。
##   普通牌           —— 仅你的行动阶段，且链必须已结算完毕。
## 常规出牌路径链恒空（ui_reactions 默认关闭），故此处对既有行为是纯增量、零回归。
func timing_block_reason(s: int, cid: String) -> String:
	return BATTLE_DUEL_CHAIN.timing_block_reason(self, s, cid)
func play_block_reason(s: int, cid: String) -> String:
	return BATTLE_DUEL_CHAIN.play_block_reason(self, s, cid)
## 场上「活跃」的金币指示物（装备区 cid=coin_token 且未横置）。
## 支付时可直接动用：横置并摧毁此牌 → [获得][A]（规则 187.5），
## 玩家不必先手动点金币发动、再去付符能。
func active_coin_tokens(s: int) -> Array:
	return BATTLE_DUEL_CHAIN.active_coin_tokens(self, s)
## 当前能付出的「金币 [A]」总数：已发动产出的 coin_power + 场上活跃金币。
func available_coin_power(s: int) -> int:
	return BATTLE_DUEL_CHAIN.available_coin_power(self, s)
## 实际消耗 n 点金币 [A]：先用已发动产出的 coin_power，不足的部分把场上
## 活跃金币逐个横置并摧毁（等价于玩家自己点金币发动）。返回实际支付点数。
func _spend_coin_power(s: int, n: int) -> int:
	return BATTLE_DUEL_CHAIN._spend_coin_power(self, s, n)
## 本次支付动用几枚金币 [A]（并立即消耗：已发动产出优先，再摧毁活跃金币）。
##   ① 手动支付窗点了金币：按点的枚数（cid 键匹配，支付一次即清空）；
##   ② 自动模式（AI / 无头 / 关闭「手动回费」）：用于「池 + 符文」不够的缺口，
##      不要无谓烧掉金币；
##   ③ 人类手动模式的无弹窗路径（响应窗等）：同样只补缺口，
##      避免不经过玩家选择就烧掉金币。
func _coin_use_for(s: int, pw: int, pd: String, cost_key: String) -> int:
	return BATTLE_DUEL_CHAIN._coin_use_for(self, s, pw, pd, cost_key)
## 支付：横置 energy 枚已准备符文（优先非符能色），回收 power 枚指定色符文回牌库底。
## 官方中文规则明确「可以回收已消耗的符文来支付此消耗」，故优先回收刚横置的符文。
## extra：[急速] 等可选额外支付的法力。
func spend_runes(s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> Dictionary:
	return BATTLE_DUEL_CHAIN.spend_runes(self, s, c, extra, discount)
func shuffled(src: Array) -> Array:
	return BATTLE_DUEL_CHAIN.shuffled(self, src)
## 开局发牌：双方各 START_HAND 张。可重复调用，只有第一次生效。
func deal_opening() -> void:
	return BATTLE_DUEL_CHAIN.deal_opening(self)
## 备牌互换后重建某一侧的抽牌堆：整堆重洗后写回，抽牌顺序与互换前的牌库无关。
func set_side_deck(s: int, ids: Array) -> void:
	return BATTLE_DUEL_CHAIN.set_side_deck(self, s, ids)
## 旧入口：等价于 set_side_deck(0, ids)。
func set_player_deck(ids: Array) -> void:
	return BATTLE_DUEL_CHAIN.set_player_deck(self, ids)
func unit_by_id(uid: int) -> Dictionary:
	return BATTLE_DUEL_CHAIN.unit_by_id(self, uid)
const TOKEN_NAMES := {
	"coin_token": "金币",
	"bomb_token": "炸弹",
	# 指示物没有 cid 时，链项/战报用官方 token 卡图 id 作为展示 id（卡名仍可读）。
	"ven-t05": "影分身",
}


func card_name(cid: String) -> String:
	return BATTLE_DUEL_CHAIN.card_name(self, cid)
## 单位显示名：镜像 / 复制体等 cid 为空的单位用其 card 名称。
## 战报里的移动 / [瞬息] 到期等事件不能只写空字符串「」。
func unit_name(u: Dictionary) -> String:
	return BATTLE_DUEL_CHAIN.unit_name(self, u)
## 单位卡图 id（UI 与结算呈现共用）：
## · 妖姬「镜像」复制体：cid 为空 → 用被复制单位的卡图（copied_from），再兜底映像本身；
## · 其它指示物：cid 为空 → 按卡名映射官方 token 图；
## · 普通单位：直接用 cid。
## 所有会画单位卡的窗口都必须走这里（或 UI 的 _unit_art_id，它委托本函数），
## 否则镜像/指示物会显示空白。
func unit_art_id(u: Dictionary) -> String:
	return BATTLE_DUEL_CHAIN.unit_art_id(self, u)
# ---------- 牌库 / 开局 / 回合 ----------

## 统计「上手」：每侧每张牌一局只记一次。
func _mark_drawn(s: int, cid: String) -> void:
	return BATTLE_TURN._mark_drawn(self, s, cid)
## 调度结束后的最终手牌 = 本局「上手」的起点（被换走的牌不算，除非之后又抽到）。
func _seed_drawn_after_mulligan() -> void:
	return BATTLE_TURN._seed_drawn_after_mulligan(self)
func draw_cards(s: int, n: int) -> void:
	return BATTLE_TURN.draw_cards(self, s, n)
func new_game(keep_mode: bool = true) -> void:
	return BATTLE_TURN.new_game(self, keep_mode)
## 官方调度：把最多 2 张放到主牌堆底部，先抽等量新牌，再把旧牌放回底部。
## 本实现 deck 从数组末尾抽牌，因此「底部」= 数组开头。
func mulligan(s: int, indices: Array) -> bool:
	return BATTLE_TURN.mulligan(self, s, indices)
## ==================== 开局调度（P0） ====================
## 起手 4 张、每局最多换 2 张 → 全部子集 = 11 个选项，正好放进 32 槽动作头。

## 当前需要做调度决策的一方；-1 = 双方都已完成。
func mulligan_actor() -> int:
	return BATTLE_TURN.mulligan_actor(self)
func mulligan_options(s: int) -> Array:
	return BATTLE_TURN.mulligan_options(self, s)
func mulligan_apply(s: int, idx: int) -> bool:
	return BATTLE_TURN.mulligan_apply(self, s, idx)
func mulligan_indices_for(s: int) -> Array:
	return BATTLE_TURN.mulligan_indices_for(self, s)
func mulligan_heuristic_index(s: int) -> int:
	return BATTLE_TURN.mulligan_heuristic_index(self, s)
func auto_mulligan(s: int) -> void:
	return BATTLE_TURN.auto_mulligan(self, s)
# ---- 备牌阶段（训练 actor，实现见 BattleSetup.gd） ----

func sideboard_actor() -> int:
	return BATTLE_TURN.sideboard_actor(self)
func sideboard_options(s: int) -> Array:
	return BATTLE_TURN.sideboard_options(self, s)
func sideboard_heuristic_index(s: int) -> int:
	return BATTLE_TURN.sideboard_heuristic_index(self, s)
func sideboard_apply(s: int, idx: int) -> bool:
	return BATTLE_TURN.sideboard_apply(self, s, idx)
func auto_sideboard(s: int) -> void:
	return BATTLE_TURN.auto_sideboard(self, s)
func _finish_sideboard_phase() -> void:
	return BATTLE_TURN._finish_sideboard_phase(self)
func finish_mulligan() -> void:
	return BATTLE_TURN.finish_mulligan(self)
## 记录「打出一张牌」：维护本回合出牌计数，并结算星界灵鹭的首张牌折扣。
## 先用折扣支付（费用函数读取 next_card_discount），再在出牌后消耗掉。
func _note_card_played(s: int, cid: String = "") -> void:
	return BATTLE_TURN._note_card_played(self, s, cid)
## 单位变为活跃时的通用触发（VEN 焦躁的猫咪：变为活跃 → 本回合 [S]+2）。
## 搜魔人典狱长：对手在战场上时，敌方的单位/装备不能通过技能变为活跃。
func _enemy_ready_prevented(u: Dictionary) -> bool:
	return BATTLE_TURN._enemy_ready_prevented(self, u)
func _on_unit_ready(u: Dictionary) -> void:
	return BATTLE_TURN._on_unit_ready(self, u)
## 遗落圣物：燃烧牌库顶 1 张；若是单位牌 → 一名友方单位本回合获得其战力值的 [S]。
## auto_pick = false 时挂起挑选（打出时），true 时自动选战力最高的友方（开始阶段）。
func _burn1_unit_buff(s: int, auto_pick: bool) -> void:
	return BATTLE_TURN._burn1_unit_buff(self, s, auto_pick)
## 闪耀极光（OGN-160）：回合结束时，从主牌堆顶逐一展示直到翻出单位；
## 将该单位放逐后无视费用打出，其余回收。
func _end_turn_reveal_play_unit(s: int) -> void:
	return BATTLE_TURN._end_turn_reveal_play_unit(self, s)
## 瓶中星海：主阶段开始时，可摧毁另外三个友方单位或装备，获得 1 分。
func _start_main_destroy3_score(s: int, self_g: Dictionary) -> void:
	return BATTLE_TURN._start_main_destroy3_score(self, s, self_g)
## 把单位直接移回其拥有者的基地（腐化巨龙）。
func _move_unit_to_base(u: Dictionary) -> void:
	return BATTLE_TURN._move_unit_to_base(self, u)
## 闪现（ogs-011）：最多 N 名友方单位从战场移回基地，可少选。
## 每一步用通用 choice 浮层点选；选满 N 名或点「完成选择」后收尾法术。
func _offer_move_base_own_multi(s: int, cid: String, remaining: int,
		moved: Array = []) -> void:
	return BATTLE_TURN._offer_move_base_own_multi(self, s, cid, remaining, moved)
## 闪现的单步结算：移回所选友方，随后继续下一步或收尾。
func _move_base_own_pick(s: int, act: Dictionary) -> void:
	return BATTLE_TURN._move_base_own_pick(self, s, act)
## 法术/效果移动单位：先选目标，再进入第二段「选择落点」。
## enemy_move = 强制移动敌方单位（魅惑妖术）；落点走效果移动规则 355.4.a，
## 不强制回基地，也不受标准移动的 [游走] 限制（战场 → 任意另一处战场）。
func _offer_move_dest(s: int, cid: String, uid: int, enemy_move: bool) -> void:
	return BATTLE_TURN._offer_move_dest(self, s, cid, uid, enemy_move)
## 强制移动（魅惑妖术）：不经己方 move_unit_loc 的 side 门禁，只做位置移动。
## 注意：魅惑妖术只移动单位，不会让它横置（不触发 on_exhaust、也不消耗活跃状态）。
func _forced_move_unit_loc(u: Dictionary, to_loc: String) -> bool:
	return BATTLE_TURN._forced_move_unit_loc(self, u, to_loc)
func _forced_move_unit(u: Dictionary, c: int, r: int) -> bool:
	return BATTLE_TURN._forced_move_unit(self, u, c, r)
## 魅惑妖术：若把敌方基地单位拖到我方某处战场，我方能否在战斗中击杀它。
## 返回可击杀的战场下标（-1 = 没有）。只算未横置的友方单位（它们能参与战斗）。
func _charm_kill_bf(s: int, u: Dictionary) -> int:
	return BATTLE_TURN._charm_kill_bf(self, s, u)
## 雷克顿：当我的战力**变为** ≥N 时，强化我（免费）。
## 官方 FAQ 49：要求此前低于 N；11 战力被解除强化后再被「敲诈」减到 10 不触发，
## 9→10 才触发。因此记录 might_was_ge_at 的跨阈值状态，而不是只看当前战力。
func _maybe_self_empower(u: Dictionary) -> void:
	return BATTLE_TURN._maybe_self_empower(self, u)
## 扫一遍具备「战力变为 ≥N 时强化」的单位；由 _scan_strong_units 统一调用
## （出牌落地、效果结算、战斗收尾等所有会改变战力的稳定点）。
func _scan_self_empower_units() -> void:
	return BATTLE_TURN._scan_self_empower_units(self)
## 自走角子机（RAD-111）：开始阶段开始时，每名玩家展示主牌堆顶一张；
## 展示牌法力费用最低者抽之，其余回收（放回主牌堆底）。
func _start_reveal_lowest(s: int) -> void:
	return BATTLE_TURN._start_reveal_lowest(self, s)
## 实验室献祭的 AI 决策：挑最低战力的单位，判断「1 张牌 vs 这个单位」是否划算。
## 不写死「只能献祭 [瞬息]/指示物」——正常单位在可弃/手牌少时也可以献祭。
func _ai_lab_pick(s: int, cands: Array) -> Dictionary:
	return BATTLE_TURN._ai_lab_pick(self, s, cands)
## 暮色玫瑰实验室：开始阶段开始时，「你可以选择」摧毁此处一名己方单位 → 抽 1。
## 人类弹选择（含「不摧毁」）；AI/无头走同一套 AI 决策，也能选择献祭正常单位。
## 返回 true = 已挂起选择，开始阶段等玩家选完再续跑。
func _offer_lab_sacrifice(s: int) -> bool:
	return BATTLE_TURN._offer_lab_sacrifice(self, s)
## 实验室选择结算完 → 从「[瞬息] 清算」继续开始阶段。
func _resume_start_after_lab(s: int) -> void:
	return BATTLE_TURN._resume_start_after_lab(self, s)
## 实验室结算之后的开始阶段：\[瞬息\] 清算、精灵女王、传奇、冰霜要塞 → 得分/召出/抽牌。
func _start_phase_after_lab(s: int) -> void:
	return BATTLE_TURN._start_phase_after_lab(self, s)
func start_turn(s: int, extra_turn: bool = false) -> void:
	return BATTLE_TURN.start_turn(self, s, extra_turn)
## 开始阶段触发式技能结算完之后的段落：据守计分 → 召出符文 → 抽牌 → 进入主阶段。
## 拆出来是因为冰霜要塞等「开始阶段开始时」技能必须先结算（官方：得分前进行）。
func _start_phase_after_triggers(s: int) -> void:
	return BATTLE_TURN._start_phase_after_triggers(self, s)
## 结算「下一个主阶段开始时」队列中属于该方的条目。
func _process_next_main_queue(s: int) -> void:
	return BATTLE_TURN._process_next_main_queue(self, s)
func end_turn() -> void:
	return BATTLE_TURN.end_turn(self)
## 巨神峰之巅：把最多 n 枚休眠符文变为活跃（回合结束触发 / 链结算时执行）。
func _ready_runes_end_turn(s: int, n: int) -> void:
	return BATTLE_TURN._ready_runes_end_turn(self, s, n)
## 僵局检测：比分、战场控制、战场单位数/总战力连续不变 → 计数。
## 达到 stalemate_limit 后按固定优先级裁定，保证训练对局能结束。
## 返回 true 表示已裁定（winner 已写入），调用方不要继续切回合。
func _stalemate_gate() -> bool:
	return BATTLE_TURN._stalemate_gate(self)
func _stall_signature() -> Array:
	return BATTLE_TURN._stall_signature(self)
## 僵局裁定优先级：比分 → 控制战场数 → 战场总战力 → 手牌数（少者判负）
## → 最后给「刚结束回合、未能推进」的一方判负。始终产生胜者，避免 5000 步空转。
func _adjudicate_stalemate() -> void:
	return BATTLE_TURN._adjudicate_stalemate(self)
## 回合结束的后半段（巨神峰唤符之后）：临时状态清理、Ending、交给下一位玩家。
## 拆出来是为了让「巨神峰唤符」作为触发式技能上链，链结算完再继续。
## 调用时 side 仍是「刚结束回合的玩家」。
func _end_turn_finish() -> void:
	return BATTLE_TURN._end_turn_finish(self)
# ---------- 计分（官方 8 分末分规则） ----------

## 某玩家当前是「自己的第几个回合」。
## 旧实现 (turn-1-s)/2+1 隐含「turn 每半个轮 +1」的假设，而 turn 实际每轮才 +1：
## 先手=0 时 P0 的第 2 回合算成第 1 回合（「力量方尖碑」等第一个回合效果重复触发）。
## 现在 own_turns[s] 在 start_turn 里逐次计数，含额外回合。
func own_turn_number(s: int) -> int:
	return BATTLE_SCORING.own_turn_number(self, s)
## 本回合该玩家已产生过几次得分（用于「每据守得 1 分减费」类效果）。
func _holds_this_turn(s: int) -> int:
	return BATTLE_SCORING._holds_this_turn(self, s)
## 缇亚娜：战场上的敌方单位令本玩家无法获得分数。
func _enemy_score_blocked(s: int) -> bool:
	return BATTLE_SCORING._enemy_score_blocked(self, s)
## 单位「征服」效果统一激活入口（try_score 的真征服与清算人竞技场的
## 「激活征服效果但不实际征服」共用）。allow_uncontrolled=false 时，
## 需要「未受控制战场」条件的永恩效果不会触发（FAQ 65）。
func _apply_unit_conquer_effects(s: int, bf: int, u: Dictionary,
		allow_uncontrolled: bool = true) -> void:
	return BATTLE_SCORING._apply_unit_conquer_effects(self, s, bf, u, allow_uncontrolled)
## 计分主入口（实现见 BattleScore）：本回合在某战场得分与胜利判定。
func try_score(s: int, bf: int, kind: String) -> void:
	return BATTLE_SCORING.try_score(self, s, bf, kind)
## 给予 [增益]（每个 [增益] 提供 +1[S]）。
## SFD 山猿老祖：当你给予我 [增益] 时，让我变为活跃。
## ---------- 黑心商人：解除一个受控物体的强化 → 强化一个传奇/单位/装备 ----------
## 人类分两步真实选择（先选解除谁，再选强化谁）；AI / 无头保持自动（最高战力优先）。
func _move_empower_offer(s: int, cid: String) -> void:
	return BATTLE_SCORING._move_empower_offer(self, s, cid)
func _move_empower_src_candidates(s: int) -> Array:
	return BATTLE_SCORING._move_empower_src_candidates(self, s)
func _move_empower_tgt_candidates(s: int) -> Array:
	return BATTLE_SCORING._move_empower_tgt_candidates(self, s)
func _move_empower_name(s: int, d: Dictionary) -> String:
	return BATTLE_SCORING._move_empower_name(self, s, d)
func _move_empower_remove(s: int, d: Dictionary) -> void:
	return BATTLE_SCORING._move_empower_remove(self, s, d)
func _move_empower_grant(s: int, d: Dictionary) -> void:
	return BATTLE_SCORING._move_empower_grant(self, s, d)
func _grant_gain(u: Dictionary, n: int = 1) -> void:
	return BATTLE_SCORING._grant_gain(self, u, n)
## 破例额外得分（泰达米尔/亚索等官方卡允许超出每战场每回合 1 分上限）。
func _grant_bonus_score(s: int, reason: String) -> void:
	return BATTLE_SCORING._grant_bonus_score(self, s, reason)
# ---------- 控制与战斗（Might 汇总，无 HP） ----------

## 精确格匹配（显示 / 落点辅助用）：规则判定请走 units_in_bf / units_at_loc。
func units_at(c: int, r: int) -> Array:
	var out := []
	for u in units:
		if int(u["col"]) == c and int(u["row"]) == r:
			out.append(u)
	return out


func units_in_bf(s: int, bf: int) -> Array:
	var out := []
	for u in units:
		if int(u["side"]) == s and loc_bf(loc_of(u)) == bf:
			out.append(u)
	return out


## allow_loss：-1 = 按当前阶段自动判定；0 = 只刷新占领、不失守；1 = 允许失守。
## FAQ 58 / 187.4.c：闭环（结算链非空）或 FEPR 阶段中间不结算控制权失守；
## 323.5 的清理在开环间隙调用时才允许。自动判定让效果路径的直接调用也受门禁，
## 不必依赖每个调用点自己传参。
## exempt_bf：该战场正在战斗/对决，按 190.4.b 单独豁免；-1 表示按当前对决/战斗自动取。
func recompute_control(allow_loss: int = -1, exempt_bf: int = -1) -> void:
	if allow_loss < 0:
		allow_loss = 1 if (fepr_depth == 0 and fepr_stage == FeprStage.IDLE \
			and winner == -1 and spell_chain.is_empty()) else 0
	var loss_bf := exempt_bf
	if loss_bf < 0 and not pending_combat_showdown.is_empty():
		loss_bf = int(pending_combat_showdown.get("bf", -1))
	if loss_bf < 0 and _combat_active:
		loss_bf = _combat_bf
	# 一次扫描统计双方单位数（原来每处战场各 units_in_bf 两次 = 6 次全场扫描）。
	var cnt := [[0, 0, 0], [0, 0, 0]]
	for u in units:
		var ub := loc_bf(loc_of(u))
		if ub >= 0 and ub < 3:
			cnt[int(u["side"])][ub] += 1
	for b in range(control.size()):
		var mine: int = cnt[0][b]
		var foe: int = cnt[1][b]
		var can_lose := allow_loss == 1 and b != loss_bf
		if mine > 0 and foe == 0:
			control[b] = 0
		elif foe > 0 and mine == 0:
			control[b] = 1
		elif mine == 0 and foe == 0 and can_lose:
			control[b] = NO_CTRL
		# 双方都有单位 / 闭环且无人 → 维持上一次的控制归属
		# 323.10：令战场进入争夺的玩家已不在此处持有单位，且该处没有待发生的
		# 对决/战斗 → 移除争夺状态（之后进入的单位重新引发争夺）。
		if can_lose and b < _bf_contested_by.size() and int(_bf_contested_by[b]) >= 0:
			var cb := int(_bf_contested_by[b])
			if cnt[cb][b] == 0 and not _battle_scheduled_for(b) \
					and not _combat_active:
				_bf_contested_by[b] = -1
	# 注：[部署] 装备只在「对手据守」时摧毁（见 try_score 的 hold 分支），
	# 控制权易手（征服）不摧毁。
	_check_fiona()
	# [待命]：丢失战场控制权且结算链已空 → 已盖在该战场的牌送入废牌堆
	_cleanup_lost_control_ambush()


## 规则 468.5.c：控制权确立后，移除该战场上「控制者并非该战场控制者」的待命牌。
## 维护者口径：结算链未清空时先不动，链空后再清理，避免把待响应窗口里的牌提前丢进废牌堆。
func _cleanup_lost_control_ambush() -> void:
	if not spell_chain.is_empty() or not pending_counter.is_empty():
		return
	for side in range(2):
		var arr: Array = ambush[side]
		var locs: Array = ambush_loc[side]
		var turns: Array = ambush_turn[side]
		var pays: Array = ambush_paid[side]
		while pays.size() < arr.size():
			pays.append({"kind": "power"})
		for i in range(arr.size() - 1, -1, -1):
			var loc := String(locs[i]) if i < locs.size() else ""
			var bf := loc_bf(loc)
			if bf < 0:
				continue
			var ctrl := int(control[bf])
			if ctrl == side:
				continue
			var cid := String(arr[i])
			arr.remove_at(i)
			if i < locs.size():
				locs.remove_at(i)
			if i < turns.size():
				turns.remove_at(i)
			if i < pays.size():
				pays.remove_at(i)
			_trash_add(side, cid)
			log_line("  [待命]「%s」：%s 已失去 %s 的控制权 → 送入废牌堆" % [
				card_name(cid), side_name(side), bf_label(bf)], "bad")


# ---------- 清理步骤（官方核心规则 318–323） ----------
## 清理在以下时机变为未决：开环/闭环转换、阶段转换、结算链项目增删/确认、
## 游戏物体进出场地、状态改变、移动完成（319）。本函数按 323 的固定顺序执行，
## 并在状态继续变化时重复，直到稳定（322）。
var _cleanup_depth: int = 0
var _cleanup_tie_logged_turn: int = -1


## 194.2 / 194.2.b：分数 ≥ 胜利分且严格高于所有对手才获胜；
## 同分达到胜利分时游戏继续，等待清理时拉开分差。
func _cleanup_check_victory() -> bool:
	return BATTLE_COMBAT_FLOW._cleanup_check_victory(self)
func _cleanup_state_sig() -> String:
	return BATTLE_COMBAT_FLOW._cleanup_state_sig(self)
## FAQ 59：FEPR 阶段是否允许立即清理。确认/结算/让过阶段内一律延后；
## 清理自身重入（_cleanup_depth > 0）也视为不安全。
func can_run_cleanup() -> bool:
	return BATTLE_COMBAT_FLOW.can_run_cleanup(self)
## 待决选择/响应窗期间不清理（人类确认中的暂停同样属于「确认步骤中间」）。
## 只对交互模式生效：无头/AI 原子结算，保持原有时点与 RNG 轨迹。
func _cleanup_blocked_by_pending() -> bool:
	return BATTLE_COMBAT_FLOW._cleanup_blocked_by_pending(self)
## 进入 FEPR 阶段。可重入：只有最外层阶段决定当前 stage，最外层退出时才泵清理。
func _fepr_enter(stage: int) -> void:
	return BATTLE_COMBAT_FLOW._fepr_enter(self, stage)
func _fepr_exit() -> void:
	return BATTLE_COMBAT_FLOW._fepr_exit(self)
## 登记一次清理需求（319.1–319.8）。阶段内只挂起，阶段外立即执行。
func request_cleanup(reason: int = 0) -> void:
	return BATTLE_COMBAT_FLOW.request_cleanup(self, reason)
func _pump_cleanup_if_safe() -> void:
	return BATTLE_COMBAT_FLOW._pump_cleanup_if_safe(self)
func _run_cleanup_pending() -> void:
	return BATTLE_COMBAT_FLOW._run_cleanup_pending(self)
func cleanup() -> void:
	return BATTLE_COMBAT_FLOW.cleanup(self)
## 菲奥娜：当你控制的一名单位变为 [强力]（战力 ≥5）时，可支付 [C] 让其变为活跃。
## 原型挂在 recompute_control 上：任何改变战力/状态的动作结算后检查一次（每单位每回合一次）。
func _check_fiona() -> void:
	return BATTLE_COMBAT_FLOW._check_fiona(self)
func _wrist_eligible(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._wrist_eligible(self, u)
func _wrist_should_ask(s: int) -> bool:
	return BATTLE_COMBAT_FLOW._wrist_should_ask(self, s)
func _wrist_worth_it(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._wrist_worth_it(self, u)
func _queue_wrist_choice(board_u: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._queue_wrist_choice(self, board_u)
func _legend_wrist_replace(u: Dictionary, used: Dictionary = {}) -> bool:
	return BATTLE_COMBAT_FLOW._legend_wrist_replace(self, u, used)
func resolve_wrist_choice(accept: bool) -> bool:
	return BATTLE_COMBAT_FLOW.resolve_wrist_choice(self, accept)
func _on_start_first_destroy(s: int, dead_uid: int) -> void:
	return BATTLE_COMBAT_FLOW._on_start_first_destroy(self, s, dead_uid)
func _return_exiled_on_hold(s: int) -> void:
	return BATTLE_COMBAT_FLOW._return_exiled_on_hold(self, s)
func _opponent_score_hooks(scorer: int) -> void:
	return BATTLE_COMBAT_FLOW._opponent_score_hooks(self, scorer)
func _zhonya_replace(u: Dictionary, used: Dictionary = {}) -> bool:
	return BATTLE_COMBAT_FLOW._zhonya_replace(self, u, used)
func _side_has_death_replace(s: int, bf: int) -> bool:
	return BATTLE_COMBAT_FLOW._side_has_death_replace(self, s, bf)
func _combat_contrib(u: Dictionary, bf: int) -> int:
	return BATTLE_COMBAT_FLOW._combat_contrib(self, u, bf)
func _mordekaiser_eligible(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._mordekaiser_eligible(self, u)
func _mordekaiser_victims(u: Dictionary, second_pass: bool = false) -> Array:
	return BATTLE_COMBAT_FLOW._mordekaiser_victims(self, u, second_pass)
func _second_pass_sacrifice_safe(v: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._second_pass_sacrifice_safe(self, v)
func _mordekaiser_replace(u: Dictionary, used: Dictionary = {},
		second_pass: bool = false) -> bool:
	return BATTLE_COMBAT_FLOW._mordekaiser_replace(self, u, used, second_pass)
func _build_morde_choice(u: Dictionary, victims: Array) -> Dictionary:
	return BATTLE_COMBAT_FLOW._build_morde_choice(self, u, victims)
func _queue_morde_choice(u: Dictionary, victims: Array) -> void:
	return BATTLE_COMBAT_FLOW._queue_morde_choice(self, u, victims)
func _start_morde_pick_from_chain(u: Dictionary, victims: Array,
		used: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._start_morde_pick_from_chain(self, u, victims, used)
func _resolve_morde_choice(s: int, accept: bool) -> bool:
	return BATTLE_COMBAT_FLOW._resolve_morde_choice(self, s, accept)
func _finish_morde_choice(q: Dictionary, accept: bool, victim: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._finish_morde_choice(self, q, accept, victim)
func _mordekaiser_execute(u: Dictionary, victim: Dictionary,
		used: Dictionary = {}) -> void:
	return BATTLE_COMBAT_FLOW._mordekaiser_execute(self, u, victim, used)
func resolve_zhonya_choice(uid: int) -> bool:
	return BATTLE_COMBAT_FLOW.resolve_zhonya_choice(self, uid)
func _has_zhonya(s: int) -> bool:
	return BATTLE_COMBAT_FLOW._has_zhonya(self, s)
func _kill_units_together(list: Array) -> void:
	return BATTLE_COMBAT_FLOW._kill_units_together(self, list)
func _begin_death_batch() -> Dictionary:
	return BATTLE_COMBAT_FLOW._begin_death_batch(self)
func _end_death_batch() -> void:
	return BATTLE_COMBAT_FLOW._end_death_batch(self)
func _replacement_key(rid: String, owner: int) -> String:
	return BATTLE_COMBAT_FLOW._replacement_key(self, rid, owner)
func _replacement_key_used(used: Dictionary, key: String) -> bool:
	return BATTLE_COMBAT_FLOW._replacement_key_used(self, used, key)
func _mark_replacement_used(used: Dictionary, key: String) -> void:
	return BATTLE_COMBAT_FLOW._mark_replacement_used(self, used, key)
func _kill_lethal_damaged() -> void:
	return BATTLE_COMBAT_FLOW._kill_lethal_damaged(self)
func _retreat_replace(u: Dictionary, used: Dictionary = {}) -> bool:
	return BATTLE_COMBAT_FLOW._retreat_replace(self, u, used)
func _soraka_provider(u: Dictionary, used: Dictionary = {}) -> Dictionary:
	return BATTLE_COMBAT_FLOW._soraka_provider(self, u, used)
func _soraka_redirect(u: Dictionary, used: Dictionary = {}) -> bool:
	return BATTLE_COMBAT_FLOW._soraka_redirect(self, u, used)
func _zhonya_gear_uid(u: Dictionary, used: Dictionary = {}) -> int:
	return BATTLE_COMBAT_FLOW._zhonya_gear_uid(self, u, used)
func _altar_bf_for(u: Dictionary) -> int:
	return BATTLE_COMBAT_FLOW._altar_bf_for(self, u)
func _altar_replace(u: Dictionary, used: Dictionary = {}) -> bool:
	return BATTLE_COMBAT_FLOW._altar_replace(self, u, used)
func _replacement_chain_candidates(u: Dictionary, used: Dictionary = {},
		morde_victims: Array = [], second_pass: bool = false) -> Array:
	return BATTLE_COMBAT_FLOW._replacement_chain_candidates(self, u, used, morde_victims, second_pass)
func _present_next_replacement_chain() -> void:
	return BATTLE_COMBAT_FLOW._present_next_replacement_chain(self)
func _apply_replacement_choice(u: Dictionary, cand: Dictionary,
		used: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._apply_replacement_choice(self, u, cand, used)
func _resolve_replacement_chain(s: int, idx: int) -> bool:
	return BATTLE_COMBAT_FLOW._resolve_replacement_chain(self, s, idx)
func _ai_replacement_chain_index(s: int) -> int:
	return BATTLE_COMBAT_FLOW._ai_replacement_chain_index(self, s)
func kill_unit(u: Dictionary, skip_chain: bool = false) -> void:
	return BATTLE_COMBAT_FLOW.kill_unit(self, u, skip_chain)
func _kill_unit_impl(u: Dictionary, skip_chain: bool = false) -> void:
	return BATTLE_COMBAT_FLOW._kill_unit_impl(self, u, skip_chain)
func _has_death_trigger(cid: String) -> bool:
	return BATTLE_COMBAT_FLOW._has_death_trigger(self, cid)
func _run_deathknell_effects(us: int, board_u: Dictionary, cid: String,
		dead_bf: int, dk_start_snap: bool) -> void:
	return BATTLE_COMBAT_FLOW._run_deathknell_effects(self, us, board_u, cid, dead_bf, dk_start_snap)
func _run_death_op(s: int, u: Dictionary, op: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._run_death_op(self, s, u, op)
func _on_token_played_triggers(s: int) -> void:
	return BATTLE_COMBAT_FLOW._on_token_played_triggers(self, s)
## 雷克塞（SFD）：从手牌以外位置被打出的友方单位获得 [急速]。
func _offhand_haste_aura(s: int) -> bool:
	return BATTLE_COMBAT_FLOW._offhand_haste_aura(self, s)
## 非手牌打出的单位在雷克塞光环下获得 [急速]。
## 官方口径： [急速] 是「可以选择额外支付 [1] + [C]」——付了才活跃进场，
## 不付 / 付不起按普通休眠进场。旧实现直接置 active，等于白送额外费用。
## 指示物没有领域 → 符能费用任选（[A] 任意色，805.1.b.2）。
func _offhand_haste_is_token(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._offhand_haste_is_token(self, u)
## 弹窗/战报里的称呼：「指示物「随从」」/「卡名」。
func _offhand_subject(u: Dictionary) -> String:
	return BATTLE_COMBAT_FLOW._offhand_subject(self, u)
## 该单位支付 [急速] 的额外费用：{energy, power/power_any, domain}。
func _offhand_haste_cost_for(s: int, u: Dictionary) -> Dictionary:
	return BATTLE_COMBAT_FLOW._offhand_haste_cost_for(self, s, u)
func _apply_offhand_entry(s: int, u: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._apply_offhand_entry(self, s, u)
## 弹出下一项「雷克塞光环 · 是否支付 [急速]」。只在没有其它待决浮层时弹，
## 由“本次打出结算完全结束”的位置（call_deferred / _chain_tick）驱动。
func _pump_offhand_haste() -> void:
	return BATTLE_COMBAT_FLOW._pump_offhand_haste(self)
## 生成指示物单位（官方 Tokens：游戏内生成的单位，不来自卡组）
## 烈娜塔：你的指示物以活跃状态进场。
## 雷克塞光环不在这里处理：指示物同样要显式支付 [急速] 额外费用
## （见 `_apply_offhand_entry`；指示物无领域 → 符能费用任选）。
func _tokens_enter_active(s: int) -> bool:
	return BATTLE_COMBAT_FLOW._tokens_enter_active(self, s)
## 「影分身」指示物（劫）：0[S]，进攻时可放逐废牌堆单位 → 本回合 [强攻4]。
## 生成到该侧基地；持有标识性 token_eff，供劫的 [T] 互换与进攻触发识别。
func _spawn_shadow_clone_token(s: int) -> int:
	return BATTLE_COMBAT_FLOW._spawn_shadow_clone_token(self, s)
## 实现见 BattleSkills。
func _shadow_clones_of(s: int) -> Array:
	return BATTLE_COMBAT_FLOW._shadow_clones_of(self, s)
func _spawn_token(s: int, might: int, tname: String = "随从",
		kw: Dictionary = {}, active: bool = false, fleeting: bool = false) -> void:
	return BATTLE_COMBAT_FLOW._spawn_token(self, s, might, tname, kw, active, fleeting)
## 传奇「沙漠皇帝」被动：你打出的「黄沙士兵」获得 [百炼]。
## 覆盖所有打出路径（传奇 [T] / 沙兵现身 / 点沙成兵 / 护驾 / 皇家守卫 / 帝王神坛）。
func _sand_soldier_weaponmaster(s: int, tok: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._sand_soldier_weaponmaster(self, s, tok)
## 复制体：以 src 为样板打出一名「映像」，继承卡面数据（战力/费用/标签/技能关键词）。
## 复制体是指示物，不进废牌堆循环；cid 保留源卡 id 以便卡图正常显示。
## UNL 第 13 批：bf >= 0 时打到指定战场（赐面守侍「在此处」/ 基兰「同一位置」）；
## 同时继承源的赠予关键词与 [瞬息] 标记，避免「复制体」只复制一个空壳。
func _spawn_copy_of(s: int, src: Dictionary, cid: String, op: Dictionary,
		bf: int = -1) -> void:
	return BATTLE_COMBAT_FLOW._spawn_copy_of(self, s, src, cid, op, bf)
## 基兰（UNL 第 13 批）：每回合限一次，位于战场上时，
## 打出一名指示物单位 → 改为打出该指示物及其一名属性完全相同的复制体。
func _token_copy_once(s: int, tok: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._token_copy_once(self, s, tok)
## 指定战场内第一个空格列（战场三个小格：[0,1,2] / [4,5,6]）
func _first_bf_col(bf: int) -> int:
	return BATTLE_COMBAT_FLOW._first_bf_col(self, bf)
## 在指定战场生成一名 n[S] 指示物单位（RAD：战争集结的「随从」/ 机器人等）
func _spawn_token_at(s: int, might: int, bf: int, active: bool,
		tname: String = "随从", kw: Dictionary = {}, fleeting: bool = false) -> void:
	return BATTLE_COMBAT_FLOW._spawn_token_at(self, s, might, bf, active, tname, kw, fleeting)
## UNL 气势逼人的挑战者：把此处一名战力低于我的敌方单位推到另一处战场。
func _push_weak_enemy(mover: Dictionary, bf: int) -> void:
	return BATTLE_COMBAT_FLOW._push_weak_enemy(self, mover, bf)
## 找某单位的一个可达落点（供 RAD 的「移动敌方单位」类效果使用）
## 优先同战场内的空格，其次回基地。
func _ai_move_dest(s: int, uid: int) -> Dictionary:
	return BATTLE_COMBAT_FLOW._ai_move_dest(self, s, uid)
## 妲姆 [已强化]：选择此处一名单位，把自身战力提升至与其相同，然后额外 +N（每回合一次）。
## 勘误（2026-10-16）删除了「战力大于我的单位」限制：即使此处没有更高战力单位，
## 仍可选择一名单位（含自身）并照常获得 +N。原型自动取此处最高单位。
func _apply_match_might(u: Dictionary, bf: int, plus_n: int) -> void:
	return BATTLE_COMBAT_FLOW._apply_match_might(self, u, bf, plus_n)
## replacement_double_first：FAQ 29 的替换顺序选择（uid → true = 先翻倍再护盾）。
## 人类控制者通过 pending_target.kind=replacement_order 选择；AI / 无头不传此表，
## 保持旧口径（先护盾再翻倍）。
## 实现见 BattleCombat。
func assign_damage(targets: Array, dmg: int, prefer_uids: Array = [],
		replacement_double_first: Dictionary = {}) -> void:
	return BATTLE_COMBAT_FLOW.assign_damage(self, targets, dmg, prefer_uids, replacement_double_first)
## UNL 卑鄙之喉：此处的敌方单位中若有战力高于我的「卑鄙之喉」，则我不造成战斗伤害。
func _combat_damage_suppressed(u: Dictionary, bf: int) -> bool:
	return BATTLE_COMBAT_FLOW._combat_damage_suppressed(self, u, bf)
## 323.2.a/b/c：按本场战斗的攻守方重设单位身份。
## 323.8 自动开战（法术/效果把单位移入战场，如魅惑妖术）不经过 move_unit_loc 的
## 进攻标记；若不在开战处统一刷新，`defending` 会沿用上一场战斗的陈旧状态，
## 防守方效果（无极剑圣独守 +2、[坚守] 等）全部失效。
func _mark_combat_identities(bf: int, atk: int) -> void:
	return BATTLE_COMBAT_FLOW._mark_combat_identities(self, bf, atk)
## 传奇「敌方进攻此处」（九尾妖狐 / KDA 阿狸）：
## 在真正的开战入口触发，而不是只在 move_unit_loc 里挂。
##   · 魅惑妖术 / 诱人仙灵等效果把单位移入战场后由 323.8 开战 → 同样触发；
##   · 每个进攻单位每场战斗只触发一次（383.4.e.2.a 口径），对决结束后重入不会重复。
func _trigger_enemy_attack_bf(bf: int, atk: int) -> void:
	return BATTLE_COMBAT_FLOW._trigger_enemy_attack_bf(self, bf, atk)
## 拉文布鲁姆学院：展示牌按规则结算——法术入手，非法术回收到主牌堆底。
func _academy_apply(def_side: int, cid: String, is_spell: bool) -> void:
	return BATTLE_COMBAT_FLOW._academy_apply(self, def_side, cid, is_spell)
## 拉文布鲁姆学院「当你防守此处时」：战斗开始的触发式技能（466.2.b/d），
## 先展示牌库顶，确认后才进入战斗法术对决。
## 返回 true = 人类防守、已挂起展示弹窗（调用方必须 return）。
## duel_done 记录这场战斗的法术对决是否已经打完：确认后据此决定要不要开对决。
func _academy_defense_step(bf: int, atk: int, def: int, duel_done: bool) -> bool:
	return BATTLE_COMBAT_FLOW._academy_defense_step(self, bf, atk, def, duel_done)
## 人类确认学院展示 → 应用结果并继续：对决还没打就先开战斗法术对决，
## 对决已打完（兜底路径）才直接进战斗结算。
func confirm_academy_reveal(s: int = -1) -> bool:
	return BATTLE_COMBAT_FLOW.confirm_academy_reveal(self, s)
## 实现见 BattleCombat。
func showdown(bf: int, atk: int, skip_spell_duel: bool = false) -> void:
	return BATTLE_COMBAT_FLOW.showdown(self, bf, atk, skip_spell_duel)
## 战斗伤害交互分配：人类参与时暂停。
## - 有多个可杀目标 → 人类决定「先打谁/杀谁」（交互分配）。
## - 没有选择空间，但本次战斗确实会摧毁单位 → 仍先弹「战斗结算预览」，
##   让玩家看到双方战力/伤害对比，确认后才结算（避免「学生突然没了」）。
## 某一侧的伤害分配是否存在「真正的选择」：伤害能杀至少一个、但杀不光全部目标。
func _damage_choice_info(ctx: Dictionary, hs: int) -> Dictionary:
	return BATTLE_COMBAT_FLOW._damage_choice_info(self, ctx, hs)
## 策略侧伤害分配：按 ctx["ask"] 队列逐个侧挂起；都选完再真正结算。
func _open_next_damage_pending(ctx: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._open_next_damage_pending(self, ctx)
## 无分配选择、但本次战斗会摧毁单位：给 side hs 一个 confirm_only 预览。
func _damage_confirm_info(ctx: Dictionary, hs: int) -> Dictionary:
	return BATTLE_COMBAT_FLOW._damage_confirm_info(self, ctx, hs)
func _begin_damage_assignment(ctx: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._begin_damage_assignment(self, ctx)
## 交互式伤害分配待确认时，把「伤害结算后补记征服分」的口径写进 ctx。
## 返回 true = 已推迟，调用方不要再按当前控制权计分（此刻伤害还没结算）。
## score_side = -2 表示「按伤害结算后的实际控制方」计分（非战斗对决转入战斗）。
func _defer_conquer_to_damage(score_before: int, score_side: int) -> bool:
	return BATTLE_COMBAT_FLOW._defer_conquer_to_damage(self, score_before, score_side)
## 本次战斗是否可能摧毁任意一方单位（用于确认-only 预览）。
func _combat_has_kill_risk(my_units: Array, targets: Array,
		my_dmg: int, enemy_dmg: int) -> bool:
	return BATTLE_COMBAT_FLOW._combat_has_kill_risk(self, my_units, targets, my_dmg, enemy_dmg)
func _damage_target_units() -> Array:
	return BATTLE_COMBAT_FLOW._damage_target_units(self)
func _is_backline_unit(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._is_backline_unit(self, u)
## 「当我进攻时：眩晕此处一名敌方单位」（蔚 / 蕾欧娜）的公共结算，
## 标准移动与「[伏击] 打出到战场」两条进场路径共用。
## 人类有交互时必须自己选目标（2026-12-08 战报：伏击蔚直接晕了最强敌人，
## 没有选择窗）；AI / 无头 / 策略路径保持自动选最高战力，避免改变训练候选集。
func _attack_stun_offer(s: int, u: Dictionary, bf: int, from_move: bool = false) -> void:
	return BATTLE_COMBAT_FLOW._attack_stun_offer(self, s, u, bf, from_move)
## 凯南：进攻时可支付 [N] 眩晕此处一名敌人。人类/策略先问是否支付，
## 支付后再走 _attack_stun_offer 的目标选择；AI 保持自动。
func _attack_pay_stun_offer(s: int, u: Dictionary, bf: int, n: int) -> void:
	return BATTLE_COMBAT_FLOW._attack_pay_stun_offer(self, s, u, bf, n)
func _fire_played_attack_stun(s: int, uid: int, bf: int) -> void:
	return BATTLE_COMBAT_FLOW._fire_played_attack_stun(self, s, uid, bf)
## 薇古丝（UNL）：当你眩晕战场上一名敌方单位时，可选择让她移动到该战场。
func _vex_on_enemy_stunned(s: int, target: Dictionary) -> void:
	return BATTLE_COMBAT_FLOW._vex_on_enemy_stunned(self, s, target)
## 沙丘冲浪者：你在该处的战斗伤害分配无视 [壁垒]。
func _bulwark_ignored_at(side: int, bf: int) -> bool:
	return BATTLE_COMBAT_FLOW._bulwark_ignored_at(self, side, bf)
func _is_bulwark_unit(u: Dictionary) -> bool:
	return BATTLE_COMBAT_FLOW._is_bulwark_unit(self, u)
## 击杀价值：默认伤害分配序的最后一级排序键（分越高越先杀）。
## 分配伤害的一方打的总是敌方单位，所以这里衡量的是「留下它会亏多少」：
## 低战力但带持续收益的引擎（登场抽牌/灵光/触发/死亡遗言）比高战力白板更该先处理；
## 纯白板大块头可以晚点。
## 分项权重刻意保守：只在战力相近时决胜负，不改变 [壁垒] 先扛、[后排] 后扛的硬约束。
func _damage_kill_value(u: Dictionary) -> float:
	return BATTLE_COMBAT_FLOW._damage_kill_value(self, u)
## 交互选目标的词条约束：后排必须等其他友方先选；非壁垒不能越过未选的壁垒。
func _damage_order_ok(uid: int, order: Array) -> bool:
	return BATTLE_COMBAT_FLOW._damage_order_ok(self, uid, order)
## 战斗伤害自动分配序：先保证 [壁垒] 必须承伤、[后排] 最后；
## 在可自由分配的范围内优先「当前剩余战力最低、最容易击杀」的目标，
## 避免把伤害灌进高战力目标后，后面的残血目标差一点杀不掉。
## budget >= 0 时，能在此预算内击杀的目标优先（同样按所需伤害从低到高）。
func _default_damage_order(targets: Array, budget: int = -1) -> Array:
	return BATTLE_COMBAT_FLOW._default_damage_order(self, targets, budget)
## 人类点击一个目标：加入/移出优先顺序（再次点击可取消）。
## 第一段战斗伤害里出现替换待决（铁男替死 / 规则 372 替换链）时，保存第二段
## 伤害续结算上下文。不返回给 _finish_showdown 继续，避免替死随从的伤害或
## 替换链的生死结果在玩家选择前已经结算（2026-12-10 FAQ29 战斗替换链边界）。
## 实现见 BattleCombat。
func _pause_showdown_for_replacement(ctx: Dictionary, ap: int, dp: int,
		order_atk: Array, order_def: Array, branch: String) -> void:
	return BATTLE_COMBAT_FLOW._pause_showdown_for_replacement(self, ctx, ap, dp, order_atk, order_def, branch)
## 战斗伤害暂停后是否还有替换类待决：有则不能提前续跑伤害。
## 实现见 BattleCombat。
func _combat_replacement_resume_blocked() -> bool:
	return BATTLE_COMBAT_FLOW._combat_replacement_resume_blocked(self)
## 实现见 BattleCombat。
func _resume_combat_after_morde() -> void:
	return BATTLE_COMBAT_FLOW._resume_combat_after_morde(self)
func choose_damage_target(s: int, uid: int) -> bool:
	return BATTLE_COMBAT_FLOW.choose_damage_target(self, s, uid)
func auto_damage_assign(s: int) -> bool:
	return BATTLE_COMBAT_FLOW.auto_damage_assign(self, s)
func confirm_damage_assign(s: int) -> bool:
	return BATTLE_COMBAT_FLOW.confirm_damage_assign(self, s)
## FAQ 29：受影响单位的控制者选择两个替换效果的顺序。
## 先护盾 = 0 伤、护盾有剩余；先翻倍 = 翻倍后护盾抵消、可能仍受 1 伤。
## 只有人类控制者会被询问；AI / 无头保持旧口径（先护盾）。
## 返回 true = 已挂起 pending_target，调用方必须 return，等待选择后恢复。
## 实现见 BattleCombat。
func _replacement_order_gate(ctx: Dictionary, human_order: Array) -> bool:
	return BATTLE_COMBAT_FLOW._replacement_order_gate(self, ctx, human_order)
## 记录人类选择：true = 先护盾（旧口径），false = 先伤害翻倍。
## 实现见 BattleCombat。
func _record_replacement_order(uid: int, shield_first: bool) -> void:
	return BATTLE_COMBAT_FLOW._record_replacement_order(self, uid, shield_first)
## 选择完成后继续被挂起的战斗结算（仍在同一 ctx 里，伤害尚未打出）。
## 实现见 BattleCombat。
func _resume_combat_after_replacement() -> void:
	return BATTLE_COMBAT_FLOW._resume_combat_after_replacement(self)
## 战斗伤害结算：交互分配确认后（或无人可交互）从这里继续。
## human_order = 人类选择的优先目标 uid 顺序；只作用于人类那一半伤害。
## 实现见 BattleCombat。
func _finish_showdown(ctx: Dictionary, human_order: Array = []) -> void:
	return BATTLE_COMBAT_FLOW._finish_showdown(self, ctx, human_order)
# ---------- 出牌 / 移动 ----------

func can_play_for(s: int, cid: String) -> bool:
	# 查询可打出性时清空上一次的可选额外费用记录，避免减费状态残留
	play_extra = {}
	return play_block_reason(s, cid) == ""


func can_play(cid: String) -> bool:
	return can_play_for(side, cid)


func is_spell(cid: String) -> bool:
	if not cards.has(cid):
		return false
	var ty: Array = (cards[cid] as Dictionary).get("types", []) as Array
	return ty.has("Spell")


## 公开信息编码（DecisionInterface 用）：反制牌 / [反应] 时机。
func card_is_counter(cid: String) -> bool:
	return COUNTER_SPELLS.has(cid)


func card_has_reaction(cid: String) -> bool:
	return bool(_timing_flags(cid).get("reaction", false))


func _is_spell_card(c: Dictionary) -> bool:
	var ty: Array = c.get("types", []) as Array
	return ty.has("Spell")


func _is_unit_card(cid: String) -> bool:
	if not cards.has(cid):
		return false
	var ty: Array = (cards[cid] as Dictionary).get("types", []) as Array
	return ty.has("Unit")


## 法术效果表按卡池分流：UNL → SFD → RAD → VEN → OGN。
## 法术效果表入口：本印刷没有独立条目时，回落到同文本重印/异画的实现。
func spell_of(cid: String) -> Dictionary:
	if _spell_cache.has(cid):
		return _spell_cache[cid]
	var sp: Dictionary = EFFECT_TABLE.spell_of(cid, EFFECT_TABLES)
	_spell_cache[cid] = sp
	return sp


func _spell_of_raw(cid: String) -> Dictionary:
	# 兼容入口：测试/旧代码按原名读取未展开的原始表。
	return EFFECT_TABLE.spell_of_raw(cid, EFFECT_TABLES)


## 卡牌的全部关键词（单位表 + 装备表 + 法术表合并）。
## [流转] 等关键词可能写在法术表里，查表必须把所有表都看。
func all_kw_of(cid: String) -> Dictionary:
	if _allkw_cache.has(cid):
		return _allkw_cache[cid]
	var merged: Dictionary = EFFECT_TABLE.all_kw_of(cid, EFFECT_TABLE_ORDER)
	_allkw_cache[cid] = merged
	return merged


## 单位/装备效果表入口：本印刷没有独立条目时，回落到同文本重印/异画的实现。
## 单位表查不到时再回落到法术表：SPELLS/UNL_SPELLS 等表里的 [待命]/[反应]/[迅捷]
## 时机标记也要能被 eff_of 读到（ambush_card_ok / UI 待命入口都按 eff_of 判定）。
func eff_of(cid: String) -> Dictionary:
	if _eff_cache.has(cid):
		return _eff_cache[cid]
	var e: Dictionary = EFFECT_TABLE.eff_of(cid, EFFECT_TABLES)
	_eff_cache[cid] = e
	return e


func _eff_of_raw(cid: String) -> Dictionary:
	# 兼容入口：测试/旧代码按原名读取原始表（RAD 新旧表合并逻辑在 EffectTable）。
	return EFFECT_TABLE.eff_of_raw(cid, EFFECT_TABLES)



## 装备当前生效的效果表（含斯弗尔尚歌复制来的宿主技能）。
func gear_eff_of(g: Dictionary) -> Dictionary:
	var base: Dictionary = eff_of(String(g.get("cid", "")))
	var cp: Dictionary = g.get("copied_eff", {})
	if cp.is_empty():
		return base
	var merged := base.duplicate(true)
	for k in cp.keys():
		if not merged.has(k):
			merged[k] = cp[k]
	return merged


## UNL 第 15 批：该装备的 [T] 能力是否带 [迅捷→]（可在非自己回合启动）。
func gear_action_timing(gu: int) -> bool:
	var g := _gear_by_uid(gu)
	if g.is_empty():
		return false
	var gt: Dictionary = (gear_eff_of(g).get("gear_t", {}) as Dictionary)
	return bool(gt.get("action_timing", false))


## 该装备的 [T] 能力是否带 [反应]（对手回合也能发动）。
func gear_reaction_timing(gu: int) -> bool:
	var g := _gear_by_uid(gu)
	if g.is_empty():
		return false
	var gt: Dictionary = (gear_eff_of(g).get("gear_t", {}) as Dictionary)
	return bool(gt.get("reaction", false))


## 该装备此刻能否启动（供 UI 按钮显隐 / 提示用，与 activate_gear 同一套判定）。
func gear_activatable(gu: int) -> bool:
	var g := _gear_by_uid(gu)
	if g.is_empty():
		return false
	var gs := int(g.get("side", -1))
	# 金币是 [反应] 时机：活跃时随时可横置摧毁自己换 [A]；休眠中不可用。
	# 费用只有「横置 + 摧毁」，不额外收法力（187.5 / 卡面原文）。
	if String(g.get("cid", "")) == "coin_token":
		return winner == -1 and not bool(play_ban[gs]) \
			and not bool(g.get("exhausted", false))
	if phase != "MAIN" or winner != -1 or bool(play_ban[gs]):
		return false
	var geff: Dictionary = gear_eff_of(g)
	# [装配] 不需要横置装备，休眠状态也可启动。
	if bool(geff.get("equip", false)) and int(g.get("host_uid", -1)) < 0:
		return gs == side
	if bool(g.get("exhausted", false)):
		return false
	var gt: Dictionary = (geff.get("gear_t", {}) as Dictionary)
	if int(gt.get("recycle_trash", 0)) > (ps[gs]["trash"] as Array).size():
		return false
	if bool(gt.get("action_timing", false)):
		return chain_is_head()
	if gs == side:
		return true
	return bool(gt.get("reaction", false))


## 该装备的 [T] 是否还有「从废牌堆回收 N 张」的人选需要玩家手动挑。
func gear_needs_recycle_pick(gu: int) -> bool:
	var g := _gear_by_uid(gu)
	if g.is_empty():
		return false
	var gt: Dictionary = (gear_eff_of(g).get("gear_t", {}) as Dictionary)
	var need := int(gt.get("recycle_trash", 0))
	if need <= 0:
		return false
	return (ps[int(g.get("side", 0))]["trash"] as Array).size() > need


## 打开「从废牌堆回收」的选择浮层；need 为还需要选几张。
func begin_gear_recycle_pick(gu: int, s: int, need: int) -> void:
	var g := _gear_by_uid(gu)
	if g.is_empty() or need <= 0:
		return
	var trash: Array = ps[s]["trash"]
	var opts: Array = []
	var acts: Array = []
	for i in range(trash.size()):
		var cid := String(trash[i])
		opts.append("回收「%s」（废牌堆）" % card_name(cid))
		acts.append({"type": "gear_recycle_pick", "gu": gu, "side": s,
			"trash_index": i, "left": need - 1})
	pending_target = {"side": s, "kind": "choice", "cid": String(g["cid"]),
		"options": opts, "option_actions": acts,
		"title": "「%s」：从废牌堆回收（还需选 %d 张）" % [
			card_name(String(g["cid"])), int(need)],
		"description": "点选一张废牌放回主牌堆底；选够后自动继续发动 [T]。"}


## 是否额外允许「打开放战场」：部署行空格始终合法；
## 己方控制的战场对所有单位合法（见 open_bf_cells），此函数只管无主战场。
func open_bf_allowed(s: int, cid: String) -> bool:
	var eff := eff_of(cid)
	if bool(eff.get("open_bf_deploy", false)):
		return true
	# 注：[反应] 单位「能打出到你控制的战场」由 open_bf_cells 的 control==s 缺省覆盖；
	# 雷恩加尔「正在进攻的战场」另走 deploy_attacking_bf（见 open_bf_cells），
	# 不能在这里放行无主战场。
	# SFD 栖息的冥龙：只能打到本回合征服过的战场
	if bool(eff.get("play_only_conquered_bf", false)):
		return not (conquered_this_turn[s] as Array).is_empty()
	# 厄运小姐在场：友方单位均可打出到开放的战场
	for u in units:
		if int(u["side"]) == s and eff_of(String(u["cid"])).get("open_bf_ally", false):
			return true
	# UNL 恐怖蛛怪：敌方单位在某处战场落单 → 我这名单位可打到该战场
	if bool(eff.get("open_bf_if_enemy_alone", false)):
		for b in range(2):
			if _enemy_alone_in_bf(s, b):
				return true
	# UNL 恐怖蛛怪光环：友方单位均可打到「敌方落单」的战场
	for u in units:
		if int(u["side"]) == s and bool(eff_of(String(u["cid"])).get("open_bf_ally_if_enemy_alone", false)):
			for b in range(2):
				if _enemy_alone_in_bf(s, b):
					return true
	return false


## 某处战场上是否只有一名敌方单位（没有我方单位、也没有其他敌方单位）。
func _enemy_alone_in_bf(s: int, bf: int) -> bool:
	if bf < 0 or bf > 1:
		return false
	if not units_in_bf(s, bf).is_empty():
		return false
	return units_in_bf(1 - s, bf).size() == 1


## 可打出到战场的格子：
##   · 己方控制的战场 —— 任何单位都可以，直接增援；
##   · 无主（开放）战场 —— 仅限带「打开放战场」能力的牌 / 光环。
## 该战场是否硬性禁止单位被打出到这里（落岩之径）。
func unit_play_banned_at(bf: int) -> bool:
	return bf >= 0 and bf_id(bf) == "sfd-216-221"


## 「只能打到本回合征服过的战场」类卡（栖息的冥龙）覆盖上述默认规则。
func open_bf_cells(s: int, cid: String) -> Array:
	var eff := eff_of(cid)
	# 搜魔人典狱长：位于战场上时，对手只能把单位打到自己的基地。
	for sg_u in units:
		if int(sg_u["side"]) == 1 - s \
				and bool(eff_of(String(sg_u["cid"])).get("opp_units_only_base", false)) \
				and bf_of(int(sg_u["col"]), int(sg_u["row"])) >= 0:
			return []
	var can_open := open_bf_allowed(s, cid)
	var only_conquered := bool(eff.get("play_only_conquered_bf", false))
	# RAD 最终抚慰：本回合打出的下一名单位可打到任意战场。
	var any_bf := _is_unit_card(cid) and bool(rad_next_unit_any_bf[s])
	var out := []
	# 男爵巢穴添置后为合法战场（可增援 / 开放）；未添置时 bf 2 不存在
	for bf in range(3 if pit_active else 2):
		# 落岩之径：单位无法被打出到此处。
		if unit_play_banned_at(bf):
			continue
		# 龙栖峰：支付 [A][A] 的额外费用后，可将「龙」单位打到此处。
		var dragon_roost := bf_id(bf) == "ven-157-166" \
			and ((cards.get(cid, {}) as Dictionary).get("tags", []) as Array).has("Dragon")
		var allow_other := false
		if any_bf:
			allow_other = true  # 最终抚慰：本回合下一名单位可打到任意战场
		if int(control[bf]) == s:
			allow_other = true  # 规则：己方控制的战场随时可以增援
		elif bool(eff.get("vanguard", false)) and not units_in_bf(s, bf).is_empty():
			allow_other = true  # [伏击] 822.1.b：可以打到「有己方单位」的战场
		elif bool(eff.get("vanguard_enemy_bf", false)) and not units_in_bf(1 - s, bf).is_empty():
			allow_other = true  # 雷恩加尔：可以 [伏击] 到「有敌方单位」的战场（该处可没有己方单位）
		elif bool(eff.get("deploy_attacking_bf", false)) \
				and not pending_combat_showdown.is_empty() \
				and int(pending_combat_showdown.get("atk", -1)) == s \
				and int(pending_combat_showdown.get("bf", -1)) == bf:
			allow_other = true  # SFD 雷恩加尔：可打出到你正在进攻的战场（含敌方控制的战场）
		elif can_open and int(control[bf]) == NO_CTRL:
			allow_other = true  # 打开放战场能力 → 无主战场
		elif bool(eff.get("play_to_enemy_bf", false)) and int(control[bf]) == 1 - s:
			allow_other = true  # SFD 无畏先锋：可以打到敌方控制的战场
		elif _enemy_alone_in_bf(s, bf):
			# UNL 恐怖蛛怪：敌方落单 → 允许打到该战场
			if bool(eff.get("open_bf_if_enemy_alone", false)):
				allow_other = true
			else:
				for au in units:
					if int(au["side"]) == s and bool(eff_of(String(au["cid"])).get("open_bf_ally_if_enemy_alone", false)):
						allow_other = true
						break
		if only_conquered:
			# FAQ SFD 28：只能打本回合征服战场的限制压过龙栖峰的「可以」。
			allow_other = (conquered_this_turn[s] as Array).has(bf)
			dragon_roost = false
		if not (allow_other or dragon_roost):
			continue
		for c in ([0, 1, 2] if bf == 0 else [4, 5, 6]):
			out.append({"c": c, "r": BF_ROW,
				"roost_only": dragon_roost and not allow_other})
	return out


## 该格子是否只能通过龙栖峰的额外费用授权打出（己方控制/其它授权落点返回 false）。
func _roost_route_only(s: int, cid: String, col: int) -> bool:
	for cell in open_bf_cells(s, cid):
		if int((cell as Dictionary).get("c", -1)) == col:
			return bool((cell as Dictionary).get("roost_only", false))
	return false


## 规则 355.17.b（FAQ 45）：通过效果（前来相助 / 时空裂隙打回 / 龙栖峰 [A][A] 等）
## 把单位打出到某位置时，仍必须满足该单位卡面上的打出限制；否则「该卡牌将无法
## 完成确认」，调用方必须在付款 / 离手前撤销整次行动，牌留在原区域。
## 这里只检查限制，不检查「通常允许」（控制权 / 开放战场由调用方决定）。
func _confirm_unit_land_ok(s: int, cid: String, bf: int, row: int = BF_ROW) -> bool:
	# 落岩之径：单位无法被打出到此处。
	if unit_play_banned_at(bf):
		return false
	# 基地落点必须属于该单位当前控制者（FAQ 48：恶意收购后的旧基地非法）。
	if bf < 0 and _base_row_owner(row) != s:
		return false
	var eff := eff_of(cid)
	# FAQ 45 / SFD 28：栖息的冥龙只能打到本回合征服过的战场。
	# 该限制压过龙栖峰的 [A][A] 授权、纳什男爵的巢穴进场等强制要求。
	if bool(eff.get("play_only_conquered_bf", false)):
		if bf < 0 or not (conquered_this_turn[s] as Array).has(bf):
			return false
	# 搜魔人典狱长：只要它在战场上，对手只能把单位打到自己的基地。
	for u in units:
		if int(u["side"]) != 1 - s:
			continue
		if not bool(eff_of(String(u["cid"])).get("opp_units_only_base", false)):
			continue
		if bf_of(int(u["col"]), int(u["row"])) < 0:
			continue
		if bf != -1:
			return false
	return true


## 基地显示行归属：打出到基地的单位在 DEPLOY 行，召回/移动用 HOME_ROWS；
## 两者都视为该方的基地。返回 -1 = 不是任何一方的基地行。
func _base_row_owner(row: int) -> int:
	if row == HOME_ROWS[0] or row == DEPLOY[0]:
		return 0
	if row == HOME_ROWS[1] or row == DEPLOY[1]:
		return 1
	return -1


## 时空裂隙（FAQ 44 / 48）：放逐后打回的合法落点。
## 「必须打回同一位置」与「龙栖峰：支付 [A][A] 可打到此处」冲突时，由拥有者选择其一、
## 忽略其余。返回 [] = 没有合法落点（保持放逐）。
func _banish_replay_lands(s: int, cid: String, col: int, row: int) -> Array:
	return BATTLE_BANISH._banish_replay_lands(self, s, cid, col, row)
## 执行时空裂隙的打回：可选的龙栖峰 [A][A] → 生成新实例 → [急速] 确认 → 打出效果。
## owner_side：原所属者（FAQ 17 Phase 3）。默认 -1 = 与打回者相同，保持旧行为。
func _banish_replay_land(s: int, cid: String, col: int, row: int, roost: bool,
		owner_side: int = -1) -> bool:
	return BATTLE_BANISH._banish_replay_land(self, s, cid, col, row, roost, owner_side)
## 「play」动作（只有 col、没有 row）实际会落到哪处战场：沿用 play_card 的战场列分支复核
## open_bf_cells；返回 -1 表示落到基地。战报文案与结算共用同一口径，避免
## 「决策 → 战场 A」与实际落点（基地）不一致。
func unit_play_landing_bf(s: int, cid: String, col: int) -> int:
	return BATTLE_MOVE_ACTIONS.unit_play_landing_bf(self, s, cid, col)
## 可选/强制「摧毁友方单位」额外费用的候选：优先战力最低者（同战力取最先找到的）。
## 返回 {energy, power, uid}；没有合法候选时返回空字典。
func _cost_destroy_preview(s: int, eff: Dictionary) -> Dictionary:
	return BATTLE_MOVE_ACTIONS._cost_destroy_preview(self, s, eff)
## 打出前的可选额外费用（原型按「能付则付」自动结算）。
## 记录到 play_extra / last_play_extra，供减费与 apply_on_play 的条件 op 读取。
func _prepay_optional(s: int, cid: String, c: Dictionary, eff: Dictionary) -> void:
	return BATTLE_MOVE_ACTIONS._prepay_optional(self, s, cid, c, eff)
## 付款之后才执行「摧毁友方单位」额外费用（FAQ 357.1/357.2）。
## 这样铁铠冥魂等「从废牌堆放逐」的符能不能把本次牺牲的单位算进付款可用池。
func _resolve_deferred_destroy_cost(s: int, cid: String) -> void:
	return BATTLE_MOVE_ACTIONS._resolve_deferred_destroy_cost(self, s, cid)
## FAQ 5 / 357.1-357.2：通用 extra_cost.destroy_friendly 的延后执行。
## 付款阶段只选目标（pay_extra_cost defer_destroy），法力/符能付完后再从这里摧毁。
func _resolve_deferred_extra_destroy_cost(s: int, cid: String) -> void:
	return BATTLE_MOVE_ACTIONS._resolve_deferred_extra_destroy_cost(self, s, cid)
## ================= 通用额外费用（UNL 第 10 批） =================
## spec 字段：xp / energy / power / power_any / discard / destroy_friendly /
## destroy_friendly_min_might / destroy_friendly_max_might / destroy_self /
## optional / label。与基础费用完全分离：基础费用走 spend_runes，
## 这里只结算卡面上「作为打出此牌的额外费用」的那一段。
func extra_cost_desc(spec: Dictionary) -> String:
	return BATTLE_MOVE_ACTIONS.extra_cost_desc(self, spec)
func _extra_cost_domain(s: int, spec: Dictionary) -> String:
	return BATTLE_MOVE_ACTIONS._extra_cost_domain(self, s, spec)
## 可作为额外费用摧毁的友方单位（按战力上限/下限过滤）
func _extra_cost_destroy_candidates(s: int, spec: Dictionary) -> Array:
	return BATTLE_MOVE_ACTIONS._extra_cost_destroy_candidates(self, s, spec)
func extra_cost_affordable(s: int, spec: Dictionary) -> bool:
	return BATTLE_MOVE_ACTIONS.extra_cost_affordable(self, s, spec)
## 可选费用「消耗增益」的候选：拥有 [增益] 的友方单位。
func _gain_units(s: int) -> Array:
	return BATTLE_MOVE_ACTIONS._gain_units(self, s)
## 「消耗一个增益」额外费用的实际扣减顺序：
##   人类在浮层里点过就按点的那名（spec.gain_uid）；
##   否则按「最不心疼」排序——增益数多的先扣，其次战力低的先扣。
## 之前固定取 _gain_units() 的第一名，等于玩家没法选择消耗谁的增益（08:10 战报）。
func _extra_cost_gain_candidates(s: int, spec: Dictionary) -> Array:
	return BATTLE_MOVE_ACTIONS._extra_cost_gain_candidates(self, s, spec)
## 真正支付额外费用。返回是否成功；每一步都写战报，便于肉眼验收。
## defer_destroy：只选好要摧毁的友方并写入 deferred_uids，真正的 kill_unit 推迟到
## 法力/符能付完之后（FAQ 5 / 规则 357.1-357.2）。
func pay_extra_cost(s: int, spec: Dictionary, gear_uid: int = -1,
		defer_destroy: bool = false, deferred_uids: Array = []) -> bool:
	return BATTLE_MOVE_ACTIONS.pay_extra_cost(self, s, spec, gear_uid, defer_destroy, deferred_uids)
## 强制额外费用付不起时，直接阻止打出（并给出 UI 可读的原因）
func extra_cost_block_reason(s: int, cid: String) -> String:
	return BATTLE_MOVE_ACTIONS.extra_cost_block_reason(self, s, cid)
## UI 点击「支付 / 不支付」后恢复被打断的出牌或装备激活
## ---------- UNL 第 12 批：完美谢幕 [回响] 多费用重复结算 ----------
## 官方原文：「[回响] — 支付[1] / 支付[A] / 支付[1]和[A]（你可以选择支付各
## 额外费用一次，以重复多次此法术效果）」。四种效果、三种费用各一次，最多结算
## 4 次且每次必须选未选过的效果。这里用独立待决状态，不占用 pending_target，
## 因此模式内的「对一名单位造成伤害」等选目标浮层仍可正常展开。
func _er_open_mode(s: int) -> void:
	return BATTLE_ECHO._er_open_mode(self, s)
func _er_open_cost(s: int) -> void:
	return BATTLE_ECHO._er_open_cost(self, s)
func _er_maybe_resume(s: int) -> void:
	return BATTLE_ECHO._er_maybe_resume(self, s)
func _er_close(s: int, why: String) -> void:
	return BATTLE_ECHO._er_close(self, s, why)
## UI / 回归测试调用：选中当前浮层的一项。
func resolve_echo_repeat(s: int, idx: int) -> bool:
	return BATTLE_ECHO.resolve_echo_repeat(self, s, idx)
## 每次 render 由 UI 幂等调用：模式内的选目标浮层结算完后，续上重复询问。
func resume_echo_repeat() -> bool:
	return BATTLE_ECHO.resume_echo_repeat(self)
func _resolve_haste_choice(s: int, accept: bool) -> bool:
	return BATTLE_ECHO._resolve_haste_choice(self, s, accept)
func resolve_extra_cost(s: int, accept: bool) -> bool:
	return BATTLE_ECHO.resolve_extra_cost(self, s, accept)
## 额外费用确认后的续跑：accept + gain_uid 决定支付方式。
## react 与 play_card / gear_t 两条入口共用，避免「选完增益又走错路径」。
func _resume_extra_cost(s: int, q: Dictionary, accept: bool, gain_uid: int = -1) -> bool:
	return BATTLE_ECHO._resume_extra_cost(self, s, q, accept, gain_uid)
## 打出前「任意数量」选择：可减费上限。
func _preplay_max_discount(s: int, cid: String) -> int:
	return BATTLE_ECHO._preplay_max_discount(self, s, cid)
## 打开打出前的数量/目标选择浮层。
func _open_preplay_choice(s: int) -> void:
	return BATTLE_ECHO._open_preplay_choice(self, s)
## 选择完成 → 重新进入 play_card（已带减费）。
func _resume_preplay(s: int) -> void:
	return BATTLE_ECHO._resume_preplay(self, s)
## FAQ 59：打出是 CONFIRM（选目标/付费）→ EXECUTE（结算）的整体步骤；
## 期间 cleanup 只登记，等本次打出退出后的安全泵点执行。
func play_card(hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	return BATTLE_ECHO.play_card(self, hi, col, haste_pay, row, allow_uncontrolled_bf)
func _play_card_impl(hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	return BATTLE_ECHO._play_card_impl(self, hi, col, haste_pay, row, allow_uncontrolled_bf)
func _on_unit_played_opp_triggers(owner_side: int, played_uid: int) -> void:
	return BATTLE_ECHO._on_unit_played_opp_triggers(self, owner_side, played_uid)
## 薇古丝「冷眼旁观」的结算：眩晕刚打出的单位并锁其本回合移动。
## 触发条件在入链时已判定（383.2.a.1）→ 结算时不再要求薇古丝仍在场。
func _apply_opp_stun(vex_side: int, vex_cid: String, played_uid: int) -> void:
	return BATTLE_ECHO._apply_opp_stun(self, vex_side, vex_cid, played_uid)
## 打出方的对手是否在场上有薇古丝（用于决定触发式异能的入链先后）。
func _opp_has_unit_play_stun(by_side: int) -> bool:
	return BATTLE_ECHO._opp_has_unit_play_stun(self, by_side)
## 旋风武者：「此处」的物体（单位 + 装备）。bf = -1 表示基地 / 装备区。
## 已贴附装备跟随宿主位置；[部署] 装备按部署战场；未贴附装备在装备区（基地）。
func _objects_here(bf: int) -> Array:
	return BATTLE_ECHO._objects_here(self, bf)
func _gear_is_here(g: Dictionary, bf: int) -> bool:
	return BATTLE_ECHO._gear_is_here(self, g, bf)
func _object_by_kind(kind: String, uid: int) -> Dictionary:
	return BATTLE_ECHO._object_by_kind(self, kind, uid)
## 旋风武者翻出时：可以选择强化此处的一个物体（可跳过）；AI 只挑有强化收益的友方物体。
func _offer_ambush_flip_empower(s: int, src_uid: int, bf: int) -> void:
	return BATTLE_ECHO._offer_ambush_flip_empower(self, s, src_uid, bf)
## 该侧英雄槽里的英雄（AI 对手可以在 custom.opp_hero_id 里带自己的英雄）。
func hero_for_side(s: int) -> Dictionary:
	return BATTLE_ECHO.hero_for_side(self, s)
## 英雄槽：同名英雄独立于手牌，每方每局只能从槽位打出一次。
func hero_block_reason(s: int) -> String:
	return BATTLE_ECHO.hero_block_reason(self, s)
## 从英雄槽打出英雄：落点、费用、on-play 结算与手牌打出完全一致。
## row >= 0 时按点中的格精确落点（部署行 / 战场行），否则按列推断。
func play_hero(col: int, s: int = -1, row: int = -1, haste_pay: bool = false) -> bool:
	return BATTLE_ECHO.play_hero(self, col, s, row, haste_pay)
## 法术：支付后立刻移入废牌堆，再结算 SPELLS[cid].ops。
## 需要选目标的 op 写入 pending_target；无合法目标时记录日志并跳过（不空转）。
## FAQ 59：法术打出的确认/付费/选目标属于 CONFIRM 阶段；清理延后到退出后。
func play_spell(hi: int, s: int = -1, echo: bool = false) -> bool:
	return BATTLE_ECHO.play_spell(self, hi, s, echo)
func _play_spell_action_impl(hi: int, s: int = -1, echo: bool = false) -> bool:
	return BATTLE_ECHO._play_spell_action_impl(self, hi, s, echo)
## play_spell 的结算段（也可能由「放行反制」后恢复执行）
func _continue_play_spell(s: int, cid: String, paid_energy: int, echo: bool,
		confirm_side: int = -1) -> void:
	return BATTLE_ECHO._continue_play_spell(self, s, cid, paid_energy, echo, confirm_side)
## 法术可选目标：who = any|enemy|own；bf_only 限战场；max_might 限战力上限。
## 把单位弹回其所属手牌（VEN 法术「返回其所属的手牌」）
func _bounce_to_hand(t: Dictionary) -> void:
	return BATTLE_ECHO._bounce_to_hand(self, t)
## 把一名单位从场上返回其所属手牌（不触发「被摧毁」）
## 禁军之墙：把指定战场上的全部友方单位移回其所属基地。
func _retreat_friendly_bf(s: int, bf: int, cid: String = "") -> void:
	return BATTLE_ECHO._retreat_friendly_bf(self, s, bf, cid)
func _return_unit_to_hand(u: Dictionary) -> void:
	return BATTLE_ECHO._return_unit_to_hand(self, u)
## 阿克尚：来源单位离场（被摧毁/返回手牌）→ 被夺取的敌方装备控制权归还。
func _revert_stolen_gear(uid: int) -> void:
	return BATTLE_ECHO._revert_stolen_gear(self, uid)
## 装备被「摧毁」时的当前价值评分（AI 自动选目标用）。
## 2026-12-02 维护者：优先拆敌方「当前回合真在起作用」的装备——挂在活跃 /
## 战场单位上的、带 [T] 主动技且未横置的、费用/战力高的；资源印（专注之印等）
## 在终局价值低，金币指示物不拆。自己的装备通常不拆，除非没有敌方目标或带 [绝念] 收益。
func _gear_destroy_score(g: Dictionary, s: int) -> float:
	return BATTLE_ECHO._gear_destroy_score(self, g, s)
## 选一件最值得摧毁的装备（AI 自动选；人类多候选时仍由 UI 自己选）。
func _pick_gear_to_destroy(s: int) -> Dictionary:
	return BATTLE_ECHO._pick_gear_to_destroy(self, s)
## 无法拒绝的提议：摧毁指定装备，其控制者打出一个休眠「金币」。
func _destroy_gear_then_coin(s: int, cid: String, gu: int) -> void:
	return BATTLE_ECHO._destroy_gear_then_coin(self, s, cid, gu)
## 摧毁一件装备
func _destroy_gear_by_uid(gu: int) -> void:
	return BATTLE_ECHO._destroy_gear_by_uid(self, gu)
## [T] 装备启动式异能：横置装备 → [获得] 资源。每回合开始由 start_turn 唤醒。
## 装备 [T] 发动时自带的符能费用预览（人类手动回费时先弹支付页）。
## 只覆盖「点一下必定付符能」的 op；extra_cost 等复合费用仍由 sim 自动结算。
func gear_activate_pay_preview(gu: int) -> Dictionary:
	return BATTLE_ECHO.gear_activate_pay_preview(self, gu)
## FAQ 59：装备主动技的确认/付费属于 CONFIRM 阶段。
func activate_gear(gu: int, s: int = -1) -> bool:
	return BATTLE_ECHO.activate_gear(self, gu, s)
func _activate_gear_impl(gu: int, s: int = -1) -> bool:
	return BATTLE_ECHO._activate_gear_impl(self, gu, s)
func _on_unit_played_gear_triggers(s: int, uid: int = -1) -> void:
	return BATTLE_ECHO._on_unit_played_gear_triggers(self, s, uid)
## 焰烙劫掠者在场 → 全局「其他单位以活跃状态进场 / 所有单位无法在唤醒阶段变为活跃」。
## 用实时查询而非持久 flag：单位离场后规则自动失效，无需额外清理。
## 「当你在本回合打出第二张牌时」触发（德莱厄斯等）：自身本回合 [S]+N 并变为活跃。
## 在 plays_this_turn 递增之后调用，此时第二张牌已在场，能够正确选中自己。
func _trigger_second_card_play(s: int) -> void:
	return BATTLE_ECHO._trigger_second_card_play(self, s)
## 面具之母：当你弃置我时，可支付 [1] → 给予一名友方单位本回合 [S]+N。
func _on_card_discarded(s: int, cid: String) -> void:
	return BATTLE_ECHO._on_card_discarded(self, s, cid)
## 「每当你弃置任意数量手牌时」触发（金克丝等）：变为活跃且本回合 [S]+N。
func _trigger_discard_ready_buff(s: int) -> void:
	return BATTLE_ECHO._trigger_discard_ready_buff(self, s)
func global_active_lock_on() -> bool:
	return BATTLE_ECHO.global_active_lock_on(self)
## 妮蔻临时加入「本侧」传奇区域的第二传奇（按玩家，不共用全局单值）。
func extra_legend_effect_for(side_idx: int) -> String:
	return BATTLE_ECHO.extra_legend_effect_for(self, side_idx)
func extra_legend_name_for(side_idx: int) -> String:
	return BATTLE_ECHO.extra_legend_name_for(self, side_idx)
## 写入某一侧的临时传奇；side 0 同步旧的单值字段，保持既有调用/测试兼容。
func _set_extra_legend(side_idx: int, legend_cid: String) -> void:
	return BATTLE_ECHO._set_extra_legend(self, side_idx, legend_cid)
## 妮蔻：该侧构筑时勾选的传奇（最多三名）。未配置时回落到旧的三选一。
func neeko_legend_options_for(side_idx: int) -> Array:
	return BATTLE_ECHO.neeko_legend_options_for(self, side_idx)
## 测试 / 构筑接入：设置某一侧妮蔻勾选的传奇。
func set_neeko_legend_options(side_idx: int, ids: Array) -> void:
	return BATTLE_ECHO.set_neeko_legend_options(self, side_idx, ids)
## 该玩家「卡组中包含妮蔻」：主牌/备牌（或开局牌堆）里有妮蔻。
## 显式配置了妮蔻选项也视为构筑包含（供测试与 UI 接入）。
func _side_has_neeko(side_idx: int) -> bool:
	return BATTLE_ECHO._side_has_neeko(self, side_idx)
## 当前是否拥有「爆破鬼才」的 [T]（起始传奇或妮蔻临时加入传奇区域的第二传奇）。
func is_bomb_legend(side_idx: int = 0) -> bool:
	return BATTLE_ECHO.is_bomb_legend(self, side_idx)
## RAD 传奇「爆破鬼才」[T] 主动技：支付[1]和[A]，将一个「炸弹」装备指示物打到一处战场。
## 复用 deploy_bomb 待决流程（玩家选战场），炸弹被摧毁时按既有规则结算。
## ---------- RAD 8 个传奇异能（爆破鬼才 rad-169 已单独实装） ----------
## 状态：强化 / 限定符能 / 每回合限次 / 减费 / 装备活化。
# ---------- 传奇补充表状态（LegendEffects.gd） ----------
var legend_ready: Array = [true, true]        # 传奇是否活跃（休眠后本回合不可再触发/启动）
var legend_empowered: Array = [false, false]  # [强化] 型传奇（铁血狼母/影流之主/流光镜影/狂暴之心）
var legend_target_count: Array = [0, 0]       # 探险家：本回合指定敌方单位/装备的次数
var legend_banished_spells: Array = [[], []]  # 戏命师：已放逐的法术
var gear_played_this_turn: Array = [0, 0]     # 斯维因 / 奥恩的锻炉：本回合打出的装备数
## 沙漠皇帝：本回合打出的「武装」（带 [武装] 标签的装备，规则 150）数。
## 与 gear_played_this_turn 分开：暴怒之印这类纯装备也算装备，但不是武装。
var equipment_played_this_turn: Array = [0, 0]
var free_gear_limit: Array = [0, 0]           # 杰斯：本回合可无视法力费用打出的装备费用上限（0 = 无）
var in_start_phase: bool = false              # 正在结算开始阶段（UNL：开始阶段被摧毁/触发判断）
var pending_start_resume: int = -1            # 开始阶段被触发链打断 → 链清空后续跑的 side
var pending_start_stage: int = -1             # 0 = 实验室选择后从 after_lab 续跑；-1 = 从 after_triggers 续跑
var start_phase_destroyed: Array = [0, 0]     # 本回合开始阶段被摧毁的己方单位数
var draw_count_turn: Array = [0, 0]           # 本回合已抽牌数（UNL 冰封宝石）
var legend_mirror_seq: int = 0                # 诡术妖姬：映像指示物序号
var _pending_mirror: Dictionary = {}          # 妖姬：弃牌完成后要压链的复制项 {bf, uid}
var pending_zhonya_choice: Dictionary = {}   # 中娅：多单位同死时等待控制者选择保谁
## FAQ 29 / 规则 372：同一摧毁事件上多个替换效果同时适用时，由受影响单位的
## 控制者选择生效顺序。人类/策略侧把待决单位移出 units，挂 pending_target
## kind="replacement_chain"；AI / 无头仍按旧固定顺序（见 _ai_replacement_chain_index）。
var pending_replacement_chain: Array = []
## 规则 373.2：同一批同时摧毁事件里，同一个替换效果只能应用一次。
## 「批」= 一次 _kill_units_together（同一清理步 / 同一伤害分配步）或一次独立 kill_unit。
## 每个批分配一个全新的「已用替换键」字典；链项在入队时持有该字典的引用，
## 所以同一批的多个单位依次挂起时会共享它，跨批次则重新分配、可再次使用。
var _death_batch_seq: int = 0
var _death_batch_used: Dictionary = {}
var _death_batch_scope: int = 0
var _death_batch_used_stack: Array = []
## 刀锋舞者：把友方单位选为目标时，「支付 [A] + 休眠传奇 → 该单位活跃」是可选费用。
## 人类侧不自动付 → 挂在这里等浮层确认（{side, uid, cid, cost_power, cost_energy}）；
## AI 侧按收益自动（见 legend_trigger 的 confirm_optional 分支）。
var pending_blade_ready: Dictionary = {}
## [百炼]：人类侧「是否为刚打出的单位装配一件武装 / 装哪一件」的可选确认队列。
## 每个元素 {side, uid}；一次只弹一项，结算完由 _chain_tick 继续下一项。
## AI / 无头路径不走队列，直接在 _weaponmaster_attach 里选最优并装配。
var pending_weaponmaster: Array = []
## 腕豪：拥有 [增益] 的友方单位将被摧毁时，「回收 1 枚符文 + 休眠传奇 → 召回基地」是可选替换。
## 人类侧把单位先移出 units 进待决队列，等浮层确认；AI 侧按收益自动决定。
var pending_wrist_choice: Array = []
## 莫德凯撒（红铁男）：我将被摧毁时「改为摧毁一名友方单位」是可选替换。
## 人类/策略侧把铁男先移出 units 进待决队列，确认发动后再选替死目标；
## AI 侧按收益自动决定（保持旧战斗时序）。
var pending_morde_choice: Array = []
var last_combat_overkill: int = 0             # 最近一场战斗的过量伤害（皮城执法官）
## 最近一场战斗里每个单位**实际承担的伤害**（uid → 点数）。
## 战斗清理（468.1.a.1）会把 damage 清零，回归测试要断言分配结果只能看这份快照。
var last_combat_damage: Dictionary = {}
var _legend_busy: bool = false                # 传奇效果结算中（防止触发递归）

var rad_legend_empowered: Array = [false, false]
var rad_restricted_power: Array = [0, 0]
var rad_legend_once: Array = [false, false]
var rad_legend_discount: Array = [{}, {}]
var rad_animated_uid: Array = [-1, -1]
var next_unit_fleeting: Array = [false, false]

# ---------- 结算呈现队列（战斗击杀 / 炸弹击杀 / 回响）----------
#
# 引擎是同步结算的：一次移动可能瞬间跑完 showdown，结果只落进战报文本，
# 人类玩家点完那一下就被吞掉了。这里把「必须让玩家看见」的结算事实
# 结构化地排进队列，由 UI 逐条弹窗呈现、玩家点确认后才继续。
# 无头测试不消费队列，仅断言其内容。
# FX_MAX 与呈现队列实现见 BattlePresentation.gd。
var fx_queue: Array = []
# [回响] 实际支付的额外费用（供呈现层如实写出「额外支付了什么」）
var _echo_last_cost: Dictionary = {}


## 对手（AI）打出卡牌 → 压一条展示事件进呈现队列：玩家确认后才继续，
## 留出看清牌面、决定是否接反应的时间。玩家侧与热座模式不弹（本来就看得到）。
func _fx_notify_play(s: int, cid: String, pay: Dictionary) -> void:
	return BATTLE_LEGEND._fx_notify_play(self, s, cid, pay)
## 对手（AI）把法术 / 技能 / [待命] 的效果指向「你的单位」→ 压一条展示事件。
## 维护者 2026-12-07：对面翻开「走开」看不出它指了谁；战报有结算结果，
## 但反应窗里必须直接看到指向。复用它同时覆盖 AI 回合与 AI 在玩家回合的反应。
func _fx_note_foe_target(s: int, kind: String, t: Dictionary, src_cid: String) -> void:
	return BATTLE_LEGEND._fx_note_foe_target(self, s, kind, t, src_cid)
## 压入一条结算呈现事件（kind: combat_kill / bomb_kill / echo）。
func fx_push(kind: String, data: Dictionary) -> void:
	return BATTLE_LEGEND.fx_push(self, kind, data)
## UI 查看队首事件但不消费：用于「非阻塞动画事件要立刻播、弹窗事件要等」
## 的分流判断（拿不到队首就没法决定要不要 take）。
func fx_peek() -> Dictionary:
	return BATTLE_LEGEND.fx_peek(self)
## UI 取走一条事件；空队列返回空字典。
func fx_take() -> Dictionary:
	return BATTLE_LEGEND.fx_take(self)
func fx_pending() -> int:
	return BATTLE_LEGEND.fx_pending(self)
func fx_clear() -> void:
	return BATTLE_LEGEND.fx_clear(self)
func _legend_is(lid: String, side_idx: int = 0) -> bool:
	return BATTLE_LEGEND._legend_is(self, lid, side_idx)
## 拥有可用 [T] 的传奇（UI 按钮可见性用）。
func has_legend_t(side_idx: int = 0) -> bool:
	return BATTLE_LEGEND.has_legend_t(self, side_idx)
## RAD 传奇 [T] 的可用性（def 不在补充表里，legend_t_block_reason 需要单独判定）。
func _rad_legend_t_reason(s: int) -> String:
	return BATTLE_LEGEND._rad_legend_t_reason(self, s)
func _activate_rad_legend(s: int) -> bool:
	return BATTLE_LEGEND._activate_rad_legend(self, s)
## 发条魔灵：主阶段开始，可选支付[1]让一件友方装备变为单位装备（战力 = 其法力费用）。
func _rad_legend_orianna(s: int) -> void:
	return BATTLE_LEGEND._rad_legend_orianna(self, s)
# ==========================================================================
# 传奇补充表（LegendEffects.gd）：按传奇名索引，事件触发 + 主动 [T]
# ==========================================================================

## 按侧取传奇 effect_id（对手侧来自传入的卡组记录）。
func legend_name_for(side_idx: int) -> String:
	return BATTLE_LEGEND.legend_name_for(self, side_idx)
## 按侧取传奇卡 id（链项 / 战报显示用）：side 1 用对手卡组记录的传奇 id，
## 否则 AI 的传奇技能会被错误标成玩家的传奇（战报里「对手触发刀锋舞者」的假象）。
func legend_id_for(side_idx: int) -> String:
	return BATTLE_LEGEND.legend_id_for(self, side_idx)
func legend_effect_for(side_idx: int) -> String:
	return BATTLE_LEGEND.legend_effect_for(self, side_idx)
func legend_def() -> Dictionary:
	return BATTLE_LEGEND.legend_def(self)
## 按侧取传奇定义：side 1 有对手卡组时用它自己的传奇名。
## 异画 / 重印（名称不同、效果相同）通过 LEGEND_NAME_ALIAS / LEGEND_EFFECT_ALIAS 命中正主。
func legend_def_for(side_idx: int) -> Dictionary:
	return BATTLE_LEGEND.legend_def_for(self, side_idx)
func legend_name_is(nm: String) -> bool:
	return BATTLE_LEGEND.legend_name_is(self, nm)
func legend_passive(key: String, default_value: Variant = null) -> Variant:
	return BATTLE_LEGEND.legend_passive(self, key, default_value)
## 触发式传奇技能的这一条 op 是否「付了有收益」。
## 纯 ready_legend 且传奇已活跃、需要休眠传奇但传奇已休眠、费用付不起、
## 没有可活跃/可召回的合法目标 → 视为无收益：不触发、不开链、不弹「是否发动」。
## 维护者 2026-11-17：每次征服都问传奇是否发动，但传奇本来就活跃，点了也什么都不做。
func _legend_op_useful(s: int, op: Dictionary, ctx: Dictionary) -> bool:
	return BATTLE_LEGEND._legend_op_useful(self, s, op, ctx)
## 事件触发入口。cond 不满足时整条事件跳过；返回是否实际结算了效果。
func legend_trigger(event: String, s: int, ctx: Dictionary = {}) -> bool:
	return BATTLE_LEGEND.legend_trigger(self, event, s, ctx)
## 可选确认浮层的说明文案：优先用 op 自带的 confirm_hint。
func _legend_event_desc(s: int, ops: Array) -> String:
	return BATTLE_LEGEND._legend_event_desc(self, s, ops)
## 触发式传奇的实际结算（上链 / 即时）。确认浮层选「发动」后也走这里。
func _legend_resolve_event(s: int, event: String, ops: Array, ctx: Dictionary) -> bool:
	return BATTLE_LEGEND._legend_resolve_event(self, s, event, ops, ctx)
## confirm_optional 型传奇异能的处置入口（刀锋舞者：支付 [A] + 休眠传奇 → 目标单位活跃）。
##   无收益（目标本来就活跃）或付不起 → 静默跳过，不弹窗也不扣费；
##   人类侧 → 挂 pending_blade_ready 等 UI 询问「是否支付」；
##   AI 侧 → 按收益自动：休眠中的战场单位（可立即进攻/移动）值得，基地里战力 <3 的不值。
func _legend_offer_optional(s: int, op: Dictionary, ctx: Dictionary) -> bool:
	return BATTLE_LEGEND._legend_offer_optional(self, s, op, ctx)
## 刀锋舞者：浮层确认结果。accept=true → 支付 [A] + 传奇休眠，目标单位变为活跃。
func resolve_blade_ready(s: int, accept: bool) -> bool:
	return BATTLE_LEGEND.resolve_blade_ready(self, s, accept)
func _legend_cond_ok(cond: Dictionary, s: int, ctx: Dictionary) -> bool:
	return BATTLE_LEGEND._legend_cond_ok(self, cond, s, ctx)
func _legend_run_ops(s: int, ops: Array, ctx: Dictionary = {}) -> bool:
	return BATTLE_LEGEND._legend_run_ops(self, s, ops, ctx)
## 执行单个传奇 op：费用/休眠判定 + 实际效果。确认浮层选「使用」后也走这里。
func _legend_apply_op(s: int, op: Dictionary, ctx: Dictionary = {}) -> bool:
	return BATTLE_LEGEND._legend_apply_op(self, s, op, ctx)
## 选择一名友方单位（默认最强的；可限定在战场 / 处于休眠）。
func _legend_friendly(s: int, bf_only: bool = false, exhausted_only: bool = false) -> Dictionary:
	return BATTLE_LEGEND._legend_friendly(self, s, bf_only, exhausted_only)
func _legend_enemy_unit(s: int, bf: int = -1) -> Dictionary:
	return BATTLE_LEGEND._legend_enemy_unit(self, s, bf)
## 玩家在浮层选好目标后，把 uid 放进 ctx；这里优先采用，缺省才自动选。
func _legend_pick_from_ctx(s: int, ctx: Dictionary, friendly: bool = true,
		bf_only: bool = false, exhausted_only: bool = false) -> Dictionary:
	return BATTLE_LEGEND._legend_pick_from_ctx(self, s, ctx, friendly, bf_only, exhausted_only)
func _legend_op(s: int, op: Dictionary, ctx: Dictionary = {}) -> bool:
	return BATTLE_LEGEND._legend_op(self, s, op, ctx)
## 传奇 [T] 是否可用（0 = 可用，否则为原因）。UI 与 AI 共用。
func legend_t_block_reason(s: int) -> String:
	return BATTLE_LEGEND.legend_t_block_reason(self, s)
## 当前实际生效的 [T] 定义（未来守护者已强化后换成 t_empowered）。
func _legend_t_def_for(s: int) -> Dictionary:
	return BATTLE_LEGEND._legend_t_def_for(self, s)
## 武器大师只能贴附「武装」（带装配能力的装备）；力量之印等启动式装备不算。
func _legend_attachable_gear(s: int) -> Array:
	return BATTLE_LEGEND._legend_attachable_gear(self, s)
## 传奇 op 列表是否需要选单位目标；返回 "own" / "enemy" / ""。
func _legend_ops_target_kind(ops: Array) -> String:
	return BATTLE_LEGEND._legend_ops_target_kind(self, ops)
func _legend_ops_target_candidates(s: int, ops: Array) -> Array:
	return BATTLE_LEGEND._legend_ops_target_candidates(self, s, ops)
func _legend_t_target_kind(t: Dictionary) -> String:
	return BATTLE_LEGEND._legend_t_target_kind(self, t)
func _legend_t_target_candidates(s: int, t: Dictionary) -> Array:
	return BATTLE_LEGEND._legend_t_target_candidates(self, s, t)
func _legend_unattached_gear(s: int) -> Dictionary:
	return BATTLE_LEGEND._legend_unattached_gear(self, s)
## [T] 的实际费用：武器大师贴未贴附装备付[1]，单纯重贴已贴附装备免费。
func _legend_t_cost(s: int, t: Dictionary) -> Dictionary:
	return BATTLE_LEGEND._legend_t_cost(self, s, t)
## 传奇 [T]/[强化] 本次预计要付的符能（手动回费弹窗预览；与 activate_legend 同口径）。
## RAD 代码分支的 [T] 目前只付 [1]/经验/休眠（铁铠冥魂只放逐换符能）；
## 炸弹传奇是 [1]+[A]；表驱动传奇按 [强化] 优先、再 [T] 的实际费用。
func legend_pay_preview(s: int) -> Dictionary:
	return BATTLE_LEGEND.legend_pay_preview(self, s)
func _activate_table_legend(s: int) -> bool:
	return BATTLE_LEGEND._activate_table_legend(self, s)
## [强化] 型传奇（未来守护者 / 离群之刺）：支付费用 → 传奇 [已强化]。
## 官方把 [强化] 与 [T] 视作两个动作；原型合并到同一个 [T] 按钮：
## 未强化时先强化，强化后同一按钮执行 [T]。
func _activate_legend_empower(s: int, emp: Dictionary) -> bool:
	return BATTLE_LEGEND._activate_legend_empower(self, s, emp)
## 虚空掠夺者：1 经验给一名单位 [增益]；2 经验把休眠的友方战场单位移回基地。
## 人类侧 [T] 一律先弹二选一；当前付不起 / 没有合法目标的一项暗置不可点，
## 不替玩家按优先级自动挑一项。AI / 无交互路径仍按原优先级直接执行。
func _activate_khazix_t(s: int) -> bool:
	return BATTLE_LEGEND._activate_khazix_t(self, s)
## 卡兹克是否容易被敌方下回合击杀：看敌方场下（基地）单位的总战力。
## 威胁 ≥ 卡兹克当前战力 → 用 2 经验把它移回基地。
func _ai_khazix_recall_uid(s: int) -> int:
	return BATTLE_LEGEND._ai_khazix_recall_uid(self, s)
## 执行虚空掠夺者 [T] 的某一模式（人类选择或 AI 自动）。
## 虚空掠夺者 [T] 的合法目标。
func _khazix_targets(s: int, mode: String) -> Array:
	return BATTLE_LEGEND._khazix_targets(self, s, mode)
## 选定模式后：人类从合法目标里点选；AI/无头取战力最高。
func _khazix_do_mode(s: int, mode: String) -> bool:
	return BATTLE_LEGEND._khazix_do_mode(self, s, mode)
## 对指定目标执行虚空掠夺者 [T]（人类选完目标 / AI 自动）。
func _khazix_apply(s: int, mode: String, uid: int) -> bool:
	return BATTLE_LEGEND._khazix_apply(self, s, mode, uid)
## FAQ 59：传奇技能激活的确认/付费属于 CONFIRM 阶段。
func activate_legend(s: int) -> bool:
	return BATTLE_LEGEND.activate_legend(self, s)
func _activate_legend_impl(s: int) -> bool:
	return BATTLE_LEGEND._activate_legend_impl(self, s)
## 单位 [T] 主动技：费用为「横置该单位」+ 可选资源费用。
## 返回空串 = 可使用；否则为不可用原因（UI 直接显示）。
## 手牌中是否有指定类型的牌（天际漫游者：弃置一张装备牌作为费用）。
func _hand_has_type(s: int, ty: String) -> bool:
	return BATTLE_LEGEND._hand_has_type(self, s, ty)
func unit_t_block_reason(uid: int, s: int = -1) -> String:
	return BATTLE_LEGEND.unit_t_block_reason(self, uid, s)
## 单位可用技能：自身 unit_skills / unit_t；黑默丁格再叠加其他友方传奇/单位/装备的 [T] 技能。
func unit_skill_entries(uid: int, s: int = -1) -> Array:
	return BATTLE_LEGEND.unit_skill_entries(self, uid, s)
## 黑默丁格：复制场上其他友方传奇 / 单位 / 装备的 [T] 技能。
func _copied_friendly_skills(uid: int, us: int, _my_cid: String) -> Array:
	return BATTLE_LEGEND._copied_friendly_skills(self, uid, us, _my_cid)
func _gear_skill_label(gt: Dictionary) -> String:
	return BATTLE_LEGEND._gear_skill_label(self, gt)
## 单个单位技能/复制技能是否可用；返回空串 = 可用。
func unit_skill_block_reason(uid: int, sk: Dictionary, s: int = -1) -> String:
	return BATTLE_LEGEND.unit_skill_block_reason(self, uid, sk, s)
## 实现见 BattleSkills。
func _unit_skill_use_key(sk: Dictionary) -> String:
	return BATTLE_LEGEND._unit_skill_use_key(self, sk)
## 实现见 BattleSkills。
func _unit_t_cost(u: Dictionary, ut: Dictionary) -> Dictionary:
	return BATTLE_LEGEND._unit_t_cost(self, u, ut)
## 结算单位 [T]：支付费用 → 横置该单位 → 挂起目标或立即结算。
## skill 为空时按技能列表自动选择；多技能会先弹技能菜单。
## FAQ 59：单位技能激活的确认/付费属于 CONFIRM 阶段。
func activate_unit(uid: int, s: int = -1, skill: Dictionary = {}) -> bool:
	return BATTLE_LEGEND.activate_unit(self, uid, s, skill)
func _activate_unit_impl(uid: int, s: int = -1, skill: Dictionary = {}) -> bool:
	return BATTLE_LEGEND._activate_unit_impl(self, uid, s, skill)
## 已通过可用性检查的单位技能发动：付费 → 横置/记账 → 入链或即时结算。
func _unit_skill_pay_and_fire(u: Dictionary, us: int, cid: String,
		ut: Dictionary) -> bool:
	return BATTLE_LEGEND._unit_skill_pay_and_fire(self, u, us, cid, ut)
## 实现见 BattleSkills。
func _open_ekko_discard_choice(uid: int, us: int, cid: String, ut: Dictionary) -> void:
	return BATTLE_LEGEND._open_ekko_discard_choice(self, uid, us, cid, ut)
## 弃牌待决选中后：先弃所选牌，再付款、横置并入链。
func _ekko_recall_pay(s: int, uid: int, skill: Dictionary, hi: int) -> bool:
	return BATTLE_LEGEND._ekko_recall_pay(self, s, uid, skill, hi)
## 实现见 BattleSkills。
func _ekko_discard_lowest(s: int) -> String:
	return BATTLE_LEGEND._ekko_discard_lowest(self, s)
## 多技能单位：弹出技能菜单（黑默丁格 / 烈娜塔）。
func _open_unit_skill_menu(uid: int, entries: Array, s: int) -> bool:
	return BATTLE_LEGEND._open_unit_skill_menu(self, uid, entries, s)
## 实现见 BattleSkills。
func _udyr_modes_left(u: Dictionary) -> Array:
	return BATTLE_LEGEND._udyr_modes_left(self, u)
## 实现见 BattleSkills。
func _exec_unit_skill_op(us: int, cid: String, ut: Dictionary, uid: int,
		src_col: int, src_row: int) -> void:
	return BATTLE_LEGEND._exec_unit_skill_op(self, us, cid, ut, uid, src_col, src_row)
## 实现见 BattleSkills。
func _ekko_recall_replay(us: int, cid: String, owner: int) -> bool:
	return BATTLE_LEGEND._ekko_recall_replay(self, us, cid, owner)
## 「让一个休眠物体变为活跃」的候选：单位 / 装备 / 符文 / 传奇。
## exclude_uid：排除指定单位（杰斯「除我以外」）。
func _ready_object_candidates(s: int, exclude_uid: int = -1,
		include_legend: bool = true) -> Array:
	return BATTLE_LEGEND._ready_object_candidates(self, s, exclude_uid, include_legend)
## 直接结算一个「变为活跃」候选。
func _ready_object_apply(s: int, cand: Dictionary) -> bool:
	return BATTLE_LEGEND._ready_object_apply(self, s, cand)
## 打开「选择要变为活跃的物体」浮层；left = 还能选几个。
func begin_ready_object_pick(s: int, left: int, title: String,
		exclude_uid: int = -1, include_legend: bool = true) -> bool:
	return BATTLE_LEGEND.begin_ready_object_pick(self, s, left, title, exclude_uid, include_legend)
## AI / 无头：按价值自动唤醒最多 n 个候选。
func _auto_ready_best(s: int, cands: Array, n: int, exclude_uid: int = -1) -> int:
	return BATTLE_LEGEND._auto_ready_best(self, s, cands, n, exclude_uid)
## 实现见 BattleSkills。
func _exec_copied_gear_skill(us: int, cid: String, uid: int, gt: Dictionary) -> void:
	return BATTLE_LEGEND._exec_copied_gear_skill(self, us, cid, uid, gt)
## 技能上链（维护者口径 2026-11-15：所有技能与法术都要开链问对手是否响应）。
## 费用与横置在发动时已支付；效果由 _dispatch_spell_item 在链结算时回放。
## 返回 false = 链忙等异常（调用方退回即时结算）。
## 诡术妖姬：把「映像变复制体」压入结算链（触发式项，可被对手响应）。
## 传奇 [T] / 技能的通用上链入口：把 ops 作为触发式技能入链，对手可响应。
## 费用与「本回合已用」在发动时已结算；效果在链结算时执行。
## 纯「获得费用资源」的传奇 ops（卡莎的限法术符能）：按官方口径不入链，
## 立刻把资源放进池子，让同一响应窗里的 [迅捷]/[反应] 法术马上付得起。
func _legend_ops_resource_only(ops: Array) -> bool:
	return BATTLE_LEGEND._legend_ops_resource_only(self, ops)
func _push_legend_ops_chain(s: int, ops: Array, ctx: Dictionary = {}) -> bool:
	return BATTLE_LEGEND._push_legend_ops_chain(self, s, ops, ctx)
## 装配开链（2026-11-17 维护者口径）：装备的 [装配] 也是技能，目标选定后入链。
## 装备能力项先入链，随后触发「选友方为目标」的传奇（刀锋舞者等）再入链，
## 后发先至 → 传奇先结算（例如先让宿主活跃），装备最后贴附。
func _begin_equip_chain(s: int, gear_cid: String, host_uid: int, gu: int,
		from_flexible: bool = false, cost_paid: bool = false) -> void:
	return BATTLE_LEGEND._begin_equip_chain(self, s, gear_cid, host_uid, gu, from_flexible, cost_paid)
func _push_legend_copy_chain(s: int, bf: int, uid: int) -> bool:
	return BATTLE_LEGEND._push_legend_copy_chain(self, s, bf, uid)
## 弃牌付完后：能压链就压链（对手可响应），否则立即结算复制。
func _finish_mirror_copy(s: int) -> void:
	var bf := int(_pending_mirror.get("bf", -1))
	var uid := int(_pending_mirror.get("uid", -1))
	_pending_mirror = {}
	if bf < 0 or uid < 0:
		return
	if _push_legend_copy_chain(s, bf, uid):
		_advance_cycle()
	else:
		_apply_mirror_copy(s, bf, uid)


## 结算时复制：目标可能已被罡风/造化弄人弹走 → 映像保持 0[S]。
func _apply_mirror_copy(s: int, bf: int, uid: int) -> void:
	var tok := unit_by_id(uid)
	if tok.is_empty() or int(tok.get("side", -1)) != s:
		log_line("  诡术妖姬：映像已不在场 → 复制失败，保持 0[S]", "bad")
		return
	if int(bf_of(int(tok["col"]), int(tok["row"]))) != bf:
		log_line("  诡术妖姬：映像已离开该战场 → 复制失败，保持 0[S]", "bad")
		return
	var best: Dictionary = {}
	for u in units_in_bf(s, bf):
		if int(u["uid"]) == uid:
			continue
		if best.is_empty() or _eff_might(u) > _eff_might(best):
			best = u
	if best.is_empty():
		log_line("  诡术妖姬：该处没有其它单位可复制 → 映像保持 0[S]", "sys")
		return
	var m := _eff_might(best)
	(tok["card"] as Dictionary)["might"] = m
	(tok["card"] as Dictionary)["name"] = card_name(String(best["cid"]))
	tok["copied_from"] = String(best["cid"])
	tok["fleeting"] = true
	log_line("  诡术妖姬：映像变为「%s」的复制体 → %d[S]" % [
		card_name(String(best["cid"])), m], "good")


func _push_skill_chain(caster: int, cid: String, ut: Dictionary, uid: int,
		src_col: int, src_row: int) -> bool:
	if not ui_reactions:
		return false
	if not pending_target.is_empty() or not pending_peek.is_empty() \
			or not pending_discard.is_empty() or not pending_repeat_exec.is_empty() \
			or not pending_counter.is_empty() or _chain_busy:
		return false
	spell_chain.append({
		"side": caster, "cid": cid, "timing": "skill",
		"seq": _chain_seq, "confirmed": true, "resolving": false,
		"via": "unit_skill", "echo": false, "paid_energy": 0,
		"trashed": false,
		"energy": 0, "power": 0,
		"counter": false, "counter_target_seq": -1,
		"skill": ut.duplicate(true),
		"src_uid": uid, "src_col": src_col, "src_row": src_row,
	})
	_chain_seq += 1
	log_line("  「%s」的 [T] 技能进入结算链（链深 %d）· 对手可响应" % [
		card_name(cid), spell_chain.size()], "sys")
	pass_count = 0
	grant_priority(caster)
	# 原型口径：发动者对自己的技能不设响应窗 → 直接让过，优先行动权交给对手。
	_do_pass(caster, true)
	return true


## ---------- SFD（铸魂淬炼）辅助结算 ----------

## [回响] 额外费用。未指定领域时沿用该法术的符能色（[C] = 本牌领域）。
## 辛德拉 [精确]：她的 echo 授权是否生效（在己方场上存活）。
## 官方「如果我处于法术对决中」——本引擎的法术结算窗口即对决窗口，
## 故按「辛德拉在场」判定；离场立即失效。
func _syndra_on_field(s: int) -> bool:
	return BATTLE_SFD._syndra_on_field(self, s)
func _echo_cost_of(cid: String, s: int = -1) -> Dictionary:
	return BATTLE_SFD._echo_cost_of(self, cid, s)
func _echo_affordable(s: int, cid: String) -> bool:
	return BATTLE_SFD._echo_affordable(self, s, cid)
func _pay_spell_echo(s: int, cid: String, skip_hi: int = -1) -> Dictionary:
	return BATTLE_SFD._pay_spell_echo(self, s, cid, skip_hi)
func _replay_spell_echo(s: int, cid: String) -> void:
	return BATTLE_SFD._replay_spell_echo(self, s, cid)
func _schedule_echo_after_target(s: int, cid: String) -> void:
	return BATTLE_SFD._schedule_echo_after_target(self, s, cid)
func _gear_by_uid(gu: int) -> Dictionary:
	return BATTLE_SFD._gear_by_uid(self, gu)
func _first_gear_prechain_op(cid: String) -> String:
	return BATTLE_SFD._first_gear_prechain_op(self, cid)
func _gear_prechain_auto_uid(s: int, cid: String) -> int:
	return BATTLE_SFD._gear_prechain_auto_uid(self, s, cid)
func _all_gears_for_scope(s: int, scope: String) -> Array:
	return BATTLE_SFD._all_gears_for_scope(self, s, scope)
func _any_gear_by_uid(gu: int) -> Dictionary:
	return BATTLE_SFD._any_gear_by_uid(self, gu)
func _return_gear_to_hand(gu: int) -> void:
	return BATTLE_SFD._return_gear_to_hand(self, gu)
func _return_facedown_to_hand(s: int, idx: int) -> bool:
	return BATTLE_SFD._return_facedown_to_hand(self, s, idx)
func _harpoon_open_choice(s: int, gcid: String) -> void:
	return BATTLE_SFD._harpoon_open_choice(self, s, gcid)
func _harpoon_after_victim(s: int, gcid: String, victim: Dictionary) -> void:
	return BATTLE_SFD._harpoon_after_victim(self, s, gcid, victim)
func _offer_trash_phoenix(s: int) -> void:
	return BATTLE_SFD._offer_trash_phoenix(self, s)
func _phoenix_play(s: int) -> void:
	return BATTLE_SFD._phoenix_play(self, s)
func _sanctify_side(sd: int) -> void:
	return BATTLE_SFD._sanctify_side(self, sd)
func _open_peek_pick_pending(s: int, cid: String, spec: Dictionary) -> bool:
	return BATTLE_SFD._open_peek_pick_pending(self, s, cid, spec)
func _forge_open_pick(s: int, left: int) -> void:
	return BATTLE_SFD._forge_open_pick(self, s, left)
func _pouch_return_candidates(s: int, self_gu: int) -> Array:
	return BATTLE_SFD._pouch_return_candidates(self, s, self_gu)
func pay_power_any(s: int, n: int) -> bool:
	return BATTLE_SFD.pay_power_any(self, s, n)
func _weaponmaster_attach(s: int, uid: int) -> void:
	return BATTLE_SFD._weaponmaster_attach(self, s, uid)
func _weaponmaster_candidates(s: int, uid: int) -> Array:
	return BATTLE_SFD._weaponmaster_candidates(self, s, uid)
func _weaponmaster_best_for_ai(cands: Array, host_uid: int = -1) -> Dictionary:
	return BATTLE_SFD._weaponmaster_best_for_ai(self, cands, host_uid)
func _weaponmaster_apply(s: int, uid: int, g: Dictionary) -> void:
	return BATTLE_SFD._weaponmaster_apply(self, s, uid, g)
func _counter_window_open() -> bool:
	return BATTLE_SFD._counter_window_open(self)
func _process_weaponmaster_queue() -> void:
	return BATTLE_SFD._process_weaponmaster_queue(self)
func _try_attack_free_gear(s: int, host: Dictionary, max_energy: int) -> void:
	return BATTLE_SFD._try_attack_free_gear(self, s, host, max_energy)
func _move_ally_paid(s: int, bf: int, exclude_uid: int, cost: int) -> void:
	return BATTLE_SFD._move_ally_paid(self, s, bf, exclude_uid, cost)
func _defender_reinforce(bf: int, def: int) -> void:
	return BATTLE_SFD._defender_reinforce(self, bf, def)
func _on_combat_win(s: int, bf: int) -> void:
	return BATTLE_SFD._on_combat_win(self, s, bf)
func _play_unit_from_trash_free(s: int, cid: String) -> void:
	return BATTLE_SFD._play_unit_from_trash_free(self, s, cid)
func _banish_unit(t: Dictionary) -> void:
	return BATTLE_SFD._banish_unit(self, t)
func _untargetable_by_enemy(u: Dictionary) -> bool:
	return BATTLE_SFD._untargetable_by_enemy(self, u)
func _spell_targets(s: int, bf_only: bool, max_might: int, who: String = "any") -> Array:
	return BATTLE_SFD._spell_targets(self, s, bf_only, max_might, who)
func _spell_targets_domain(s: int, bf_only: bool, domain: String, who: String = "any") -> Array:
	return BATTLE_SFD._spell_targets_domain(self, s, bf_only, domain, who)
func _pick_group_by_total_might(s: int, domain: String, cap: int) -> Array:
	return BATTLE_SFD._pick_group_by_total_might(self, s, domain, cap)
var rad_persistent: Array = [[], []]          # 持续型法术 cid（按 side）
var rad_choice_used: Dictionary = {}          # 多选一时本回合已选过的模式
var rad_next_unit_any_bf: Array = [false, false]
var rad_gear_cost_used: Array = [false, false]
var last_played_energy: int = 0               # 最近打出的卡牌法力费用（皮城向导机器人用）


## 己方全部光环的某个整数值之和（单位 + 持续法术）。
func _rad_aura_int(s: int, key: String) -> int:
	return BATTLE_SFD._rad_aura_int(self, s, key)
func _rad_aura_has(s: int, key: String) -> bool:
	return BATTLE_SFD._rad_aura_has(self, s, key)
func _rad_hook(ev: String, s: int, ctx: Dictionary = {}) -> void:
	return BATTLE_SFD._rad_hook(self, ev, s, ctx)
func _rad_units(s: int, scope: String, bf_only: bool) -> Array:
	return BATTLE_SFD._rad_units(self, s, scope, bf_only)
func _any_damage_lethal(s: int) -> bool:
	return BATTLE_SFD._any_damage_lethal(self, s)
func _outside_combat_immune(u: Dictionary) -> bool:
	return BATTLE_SFD._outside_combat_immune(self, u)
func _rad_hit(t: Dictionary, n: int, cid: String) -> void:
	return BATTLE_SFD._rad_hit(self, t, n, cid)
func _lethal_or_replacement(t: Dictionary) -> bool:
	return BATTLE_SFD._lethal_or_replacement(self, t)
func _decree_trigger_destroy(t: Dictionary) -> bool:
	return BATTLE_SFD._decree_trigger_destroy(self, t)
func _attack_spread_damage(s: int, bf: int, src: Dictionary, total: int) -> void:
	return BATTLE_SFD._attack_spread_damage(self, s, bf, src, total)
func _rad_pick(s: int, cid: String, opts: Array, op: Dictionary, uid: int,
		pk: String, title: String, hint_txt: String = "") -> bool:
	return BATTLE_SFD._rad_pick(self, s, cid, opts, op, uid, pk, title, hint_txt)
func _rad_self(uid: int) -> Dictionary:
	return BATTLE_SFD._rad_self(self, uid)
func _do_rad_pick(s: int, idx: int, opts: Array, o: Dictionary, uid: int, pk: String) -> void:
	return BATTLE_SFD._do_rad_pick(self, s, idx, opts, o, uid, pk)
func _rad_finish_bf(s: int, cid: String, o: Dictionary, uid: int, bf: int) -> void:
	return BATTLE_SFD._rad_finish_bf(self, s, cid, o, uid, bf)
func _rad_finish_text(s: int, cid: String, o: Dictionary, uid: int, idx: int) -> void:
	return BATTLE_SFD._rad_finish_text(self, s, cid, o, uid, idx)
func _rad_run_ops(s: int, cid: String, ops: Array, uid: int) -> void:
	return BATTLE_SFD._rad_run_ops(self, s, cid, ops, uid)
func _apply_rad_op(s: int, cid: String, op: Dictionary, uid: int, from_spell: bool) -> void:
	return BATTLE_SFD._apply_rad_op(self, s, cid, op, uid, from_spell)
func _rad_extra_unit_cost(s: int, cid: String, mode: String, uid: int,
		then_ops: Array, src_uid: int) -> void:
	return BATTLE_SFD._rad_extra_unit_cost(self, s, cid, mode, uid, then_ops, src_uid)
func _rad_optional(s: int, cid: String, op: Dictionary, uid: int) -> void:
	return BATTLE_SFD._rad_optional(self, s, cid, op, uid)
func _rad_odd_ask_target(s: int, cid: String) -> void:
	return BATTLE_SFD._rad_odd_ask_target(self, s, cid)
func _note_unknown_op(cid: String, op_name: String, where: String) -> void:
	return BATTLE_SFD._note_unknown_op(self, cid, op_name, where)
func _apply_spell(s: int, cid: String, override_ops: Array = [],
		src_gear_uid: int = -1) -> void:
	return BATTLE_SFD._apply_spell(self, s, cid, override_ops, src_gear_uid)
func _opponent_top_free_play(s: int, spell_cid: String) -> void:
	return BATTLE_SFD._opponent_top_free_play(self, s, spell_cid)
func _play_banished_free(s: int, cid: String, owner_side: int = -1) -> bool:
	return BATTLE_SFD._play_banished_free(self, s, cid, owner_side)
func _play_revealed_free(s: int, cid: String, owner_side: int = -1) -> void:
	return BATTLE_SFD._play_revealed_free(self, s, cid, owner_side)
func _play_revealed_paid(s: int, cid: String, discount: int) -> bool:
	return BATTLE_SFD._play_revealed_paid(self, s, cid, discount)
func _play_trash_unit_reduced(s: int, cid: String, discount: int) -> bool:
	return BATTLE_SFD._play_trash_unit_reduced(self, s, cid, discount)
func _start_promising_future(s: int, cid: String) -> void:
	return BATTLE_SFD._start_promising_future(self, s, cid)
func _promise_look_advance() -> void:
	return BATTLE_SFD._promise_look_advance(self)
func _promise_banish_apply(s: int, banished_cid: String) -> void:
	return BATTLE_SFD._promise_banish_apply(self, s, banished_cid)
func _start_bounce_each(cast_side: int, cid: String) -> void:
	return BATTLE_SFD._start_bounce_each(self, cast_side, cid)
func _bounce_each_advance(cast_side: int, cid: String, order: Array, step: int,
		auto_all: bool = false) -> void:
	return BATTLE_SFD._bounce_each_advance(self, cast_side, cid, order, step, auto_all)
func _ai_bounce_pick(who: int) -> Dictionary:
	return BATTLE_SFD._ai_bounce_pick(self, who)
func resolve_move_dest(s: int, c: int, r: int) -> bool:
	return BATTLE_SFD.resolve_move_dest(self, s, c, r)
var _might_memo: Dictionary = {}
var _might_memo_on: bool = false
## 搜索老师正在模拟 → 禁止递归搜索（对手的自动反应走启发式）。
var _search_active: bool = false
var _dbg_final: int = 0
var _dbg_play: int = 0
var _dbg_pend: int = 0
## 移动评分的战场战力总和缓存（同一次决策内局面不变；buff 试算用 _move_buff_ctx 补差）。
var _move_sums_cache: Dictionary = {}
var _move_scored_cache: Dictionary = {}
var _move_buff_ctx: Dictionary = {}
## 对手威胁评估缓存（同一次决策内只依赖公开信息，不变）。
var _threat_memo: Dictionary = {}
## 战斗预测的「身份战力」缓存（attacking / defending 两套口径）。
## 同一次决策内单位与光环不变；buff 试算（_move_buff_ctx）期间不缓存。
var _fc_might: Dictionary = {}
## 光环 / 装备加成缓存（同一次决策内单位与装备都不变）。
var _aura_memo: Dictionary = {}
var _gear_unit_memo: Dictionary = {}
## apply_action 期间的光环/贴附缓存：按「单位/装备序列 + 贴附代数」失效。
## plan_action 走上面的 _aura_memo；这里只救 apply 阶段的重复全表扫描。
var _apply_aura_cache: Dictionary = {}
var _apply_gear_cache: Dictionary = {}
var _gear_attach_gen: int = 0
## 单位卡面被「复制/还原」时 cid 原地变化，光环来源也随之变化。
var _cid_gen: int = 0
## 部署装备增删（不改变 gear[s] 数量，但会影响 deployed_gear_sum）。
var _deployed_gen: int = 0
## apply 阶段的有效战力缓存：每单位只留一份「状态 key + 值」。
## key 含单位自身状态 + 单位/装备序列 + 贴附代数；状态变化会自动失效。
var _might_global_memo: Dictionary = {}
## 诊断开关：false 时所有 _eff_might/光环/贴附缓存都走无缓存路径，用于差分测试。
var might_cache_enabled: bool = true
## 诊断：缓存命中时再算一遍无缓存值，打印第一个不一致。
var verify_might_cache: bool = false


func _apply_aura_key() -> Array:
	return BATTLE_SFD._apply_aura_key(self)
func _eff_might(u: Dictionary) -> int:
	return BATTLE_SFD._eff_might(self, u)
func _verify_might_cached(u: Dictionary, cached: int) -> void:
	return BATTLE_SFD._verify_might_cached(self, u, cached)
func _plan_aura_data(s: int) -> Dictionary:
	return BATTLE_SFD._plan_aura_data(self, s)
func _plan_gear_of(uid: int) -> Array:
	return BATTLE_SFD._plan_gear_of(self, uid)
func _unit_is_mighty(u: Dictionary) -> bool:
	return BATTLE_SFD._unit_is_mighty(self, u)
func _base_card_might(u: Dictionary) -> int:
	return BATTLE_SFD._base_card_might(self, u)
func _power_floor_of(cid: String) -> int:
	return BATTLE_SFD._power_floor_of(self, cid)
func _eff_might_uncached(u: Dictionary) -> int:
	return BATTLE_SFD._eff_might_uncached(self, u)
func gear_aura_might(s: int) -> int:
	return BATTLE_SFD.gear_aura_might(self, s)
func gear_eff_sum(s: int, key: String) -> int:
	return BATTLE_SFD.gear_eff_sum(self, s, key)
func deployed_gear_sum(s: int, bf: int, key: String) -> int:
	return BATTLE_SFD.deployed_gear_sum(self, s, bf, key)
func eff_might_display(u: Dictionary) -> int:
	return BATTLE_SFD.eff_might_display(self, u)
func apply_on_play(s: int, c: Dictionary, uid: int = -1, ops_only: bool = false,
		earlier_snap: bool = false, paid_snap: bool = false,
		src_gear_uid: int = -1) -> void:
	return BATTLE_SFD.apply_on_play(self, s, c, uid, ops_only, earlier_snap, paid_snap, src_gear_uid)
func _spell_name_banned_for(s: int, cid: String) -> bool:
	return BATTLE_SFD._spell_name_banned_for(self, s, cid)
func _queue_discard(s: int, cid: String, count: int, then_draw: int = 0,
		src_label: String = "") -> void:
	return BATTLE_SFD._queue_discard(self, s, cid, count, then_draw, src_label)
func _auto_discard(s: int, n: int) -> void:
	return BATTLE_SFD._auto_discard(self, s, n)
func resolve_discard(s: int, indices: Array) -> void:
	return BATTLE_SFD.resolve_discard(self, s, indices)
func _finish_pending_discard(s: int, removed: Array) -> void:
	return BATTLE_SFD._finish_pending_discard(self, s, removed)
func discard_one_pending(s: int, hi: int) -> bool:
	return BATTLE_SFD.discard_one_pending(self, s, hi)
func ai_discard_value(s: int, cid: String) -> float:
	return BATTLE_SFD.ai_discard_value(self, s, cid)
func auto_resolve_discard(s: int) -> void:
	return BATTLE_SFD.auto_resolve_discard(self, s)
func _has_aura_tag_kw(u: Dictionary, key: String) -> bool:
	return BATTLE_SFD._has_aura_tag_kw(self, u, key)
func spell_shield_cost(target: Dictionary, cast_targets: Array = []) -> int:
	return BATTLE_SFD.spell_shield_cost(self, target, cast_targets)
func _unit_at_world_shell(u: Dictionary) -> bool:
	return BATTLE_SFD._unit_at_world_shell(self, u)
func _cast_has_world_shell_target(cast_targets: Array) -> bool:
	return BATTLE_SFD._cast_has_world_shell_target(self, cast_targets)
func _selected_has_world_shell(chosen: Array) -> bool:
	return BATTLE_SFD._selected_has_world_shell(self, chosen)
func _pay_multi_damage_shields(s: int, pt: Dictionary) -> bool:
	return BATTLE_SFD._pay_multi_damage_shields(self, s, pt)
func shield_ok(by_side: int, target: Dictionary) -> bool:
	return BATTLE_SFD.shield_ok(self, by_side, target)
func shield_gate(by_side: int, target: Dictionary, cast_targets: Array = []) -> bool:
	return BATTLE_SFD.shield_gate(self, by_side, target, cast_targets)
func shield_affordable(by_side: int, target: Dictionary) -> bool:
	return BATTLE_SFD.shield_affordable(self, by_side, target)
func _ai_should_pay_shield(s: int, pt: Dictionary, t: Dictionary, cost: int) -> bool:
	return BATTLE_SFD._ai_should_pay_shield(self, s, pt, t, cost)
func _ai_shield_play_value(s: int, pt: Dictionary, t: Dictionary) -> float:
	return BATTLE_SFD._ai_shield_play_value(self, s, pt, t)
func resolve_target(s: int, uid: int) -> bool:
	return BATTLE_SFD.resolve_target(self, s, uid)
func _resolve_target_impl(s: int, uid: int) -> bool:
	return BATTLE_SFD._resolve_target_impl(self, s, uid)
func _restore_multi_pending(extra: Dictionary, chosen: Array) -> void:
	return BATTLE_SFD._restore_multi_pending(self, extra, chosen)
func _multi_targets_remain(s: int, extra: Dictionary, chosen: Array) -> bool:
	return BATTLE_SFD._multi_targets_remain(self, s, extra, chosen)
func _multi_damage_apply(s: int, src_cid: String, chosen: Array,
		extra: Dictionary) -> void:
	return BATTLE_SFD._multi_damage_apply(self, s, src_cid, chosen, extra)
func _redirect_event_happens(t: Dictionary, kind: String, extra: Dictionary) -> bool:
	return BATTLE_SFD._redirect_event_happens(self, t, kind, extra)
func _card_has_domain(cid: String, dom: String) -> bool:
	return BATTLE_SFD._card_has_domain(self, cid, dom)
func _ven040_target_ok(s: int, u: Dictionary) -> bool:
	return BATTLE_SFD._ven040_target_ok(self, s, u)
func _do_target(s: int, kind: String, src_uid: int, uid: int, extra: Dictionary = {}) -> bool:
	return BATTLE_SFD._do_target(self, s, kind, src_uid, uid, extra)
func _recruit_commit(s: int, spell_cid: String, unit_cid: String, bf: int,
		disc: int, roost: bool = false) -> bool:
	return BATTLE_SFD._recruit_commit(self, s, spell_cid, unit_cid, bf, disc, roost)
func _ai_should_pull(s: int, to_bf: int, pull_v: Dictionary) -> bool:
	return BATTLE_SFD._ai_should_pull(self, s, to_bf, pull_v)
func _effect_move_to(u: Dictionary, to_loc: String) -> bool:
	return BATTLE_SFD._effect_move_to(self, u, to_loc)
func _effect_move_at(u: Dictionary, c: int, r: int) -> bool:
	return BATTLE_SFD._effect_move_at(self, u, c, r)
func _effect_swap(a: Dictionary, b: Dictionary) -> bool:
	return BATTLE_SFD._effect_swap(self, a, b)
func _pull_enemy_to_bf(eu: Dictionary, bf: int) -> void:
	return BATTLE_SFD._pull_enemy_to_bf(self, eu, bf)
func resolve_equip_pay(s: int) -> void:
	return BATTLE_SFD.resolve_equip_pay(self, s)
func cancel_equip_pay(s: int) -> void:
	return BATTLE_SFD.cancel_equip_pay(self, s)
func resolve_equip_dynamic_pay(s: int) -> void:
	return BATTLE_SFD.resolve_equip_dynamic_pay(self, s)
func cancel_equip_dynamic_pay(s: int) -> void:
	return BATTLE_SFD.cancel_equip_dynamic_pay(self, s)
func _choice_pay_cost(s: int, act: Dictionary, src_cid: String = "") -> Dictionary:
	return BATTLE_MECHANICS._choice_pay_cost(self, s, act, src_cid)
## 人类可选的付费用选项：挂起 `choice_pay`，等支付页确认后再执行 `act`。
## 符能 / 法力两个手动开关任一开启都可能需要玩家选符文。
func _defer_choice_pay(s: int, act: Dictionary, src_cid: String = "") -> bool:
	return BATTLE_MECHANICS._defer_choice_pay(self, s, act, src_cid)
## 支付页确认后：按玩家点选的符文偏好执行被挂起的选项。
func resolve_choice_pay(s: int) -> void:
	return BATTLE_MECHANICS.resolve_choice_pay(self, s)
## 取消支付 = 该选项不结算（不付费用，也不产生效果）。
func cancel_choice_pay(s: int) -> void:
	return BATTLE_MECHANICS.cancel_choice_pay(self, s)
func _resolve_choice_action(s: int, act: Dictionary) -> void:
	return BATTLE_MECHANICS._resolve_choice_action(self, s, act)
func resolve_target_index(s: int, idx: int) -> bool:
	return BATTLE_MECHANICS.resolve_target_index(self, s, idx)
func _resolve_target_index_impl(s: int, idx: int) -> bool:
	return BATTLE_MECHANICS._resolve_target_index_impl(self, s, idx)
## AI 主阶段已经选好的单目标，在预选 / 待决窗里优先沿用（校验合法后）。
## 多段伤害（星落 / 星芒 / 比港）仍交给 _ai_prechain_target 逐发选择：
## 那里按「能否击杀 / 战力高低」重新排序，不能拿单个 hint 覆盖。
func _ai_hint_pick(s: int, kind: String, pt: Dictionary, hint: int) -> int:
	return BATTLE_MECHANICS._ai_hint_pick(self, s, kind, pt, hint)
## 预选目标（prechain）的 AI 通用选目标：返回 uid（-1 = 无合法目标）。
## 战斗法术对决中的 [S]+N 只给「正在这场战斗」的友方，避免先打再问空放。
func _ai_prechain_target(s: int, ppt: Dictionary) -> int:
	return BATTLE_MECHANICS._ai_prechain_target(self, s, ppt)
## AI / 无头回归：自动选目标。换位选战力最高的友方；移回基地优先对手战场单位
## （战力最高者，[法盾] 挡下则顺延次优）。
## rad_pick「选择一名单位」的 AI 取向：
##   +Might / 增益 / 设定战力 → 己方；伤害 / 减益 / 放逐 → 敌方；
##   弹回己方单位是费用 → 挑最弱的己方。
## 旧实现无条件选第一个候选，战报里出现过 AI 用「战前仪式」给我方诱人仙灵 +2。
func _ai_rad_unit_pick(s: int, opts: Array, op: Dictionary) -> int:
	return BATTLE_MECHANICS._ai_rad_unit_pick(self, s, opts, op)
func auto_resolve_target(s: int) -> void:
	return BATTLE_MECHANICS.auto_resolve_target(self, s)
# ---------- [待命]：支付 [A] 面朝下搁置，对手回合反应窗支付 [0] 翻开打出 ----------

## [待命] 只能布置到「你控制的战场」：该方至少控制一处战场才可布防。
func has_controlled_bf(s: int) -> bool:
	return BATTLE_AMBUSH.has_controlled_bf(self, s)
## 该战场的待命区域是否已有正面朝下的卡牌。
## 规则 107.3.b：每个待命区域容量上限 1 张（双方共用同一区域，811.1.b 要求布置前为空）。
func ambush_zone_count(loc: String) -> int:
	return BATTLE_AMBUSH.ambush_zone_count(self, loc)
## 待命区容量：默认 1；伏击陷阱（rad-108）允许该战场的控制者额外布置一张。
func _ambush_capacity_at(s: int, bf: int) -> int:
	return BATTLE_AMBUSH._ambush_capacity_at(self, s, bf)
func ambush_zone_used(loc: String, s: int = -1) -> bool:
	return BATTLE_AMBUSH.ambush_zone_used(self, loc, s)
## 该战场能否布置待命牌：你控制 且 待命区域未满（811.1.b）。
func ambush_zone_free(s: int, loc: String) -> bool:
	return BATTLE_AMBUSH.ambush_zone_free(self, s, loc)
func ambush_card_ok(s: int, hi: int) -> bool:
	return BATTLE_AMBUSH.ambush_card_ok(self, s, hi)
## 我方主阶段：支付 [A]，把手牌中的待命卡面朝下搁置到一处你控制的战场。
func ambush_set(s: int, hi: int, loc: String = "") -> bool:
	return BATTLE_AMBUSH.ambush_set(self, s, hi, loc)
func _finish_ambush_set(s: int, hi: int, place_loc: String, pay_energy: bool) -> bool:
	return BATTLE_AMBUSH._finish_ambush_set(self, s, hi, place_loc, pay_energy)
## 同回合撤回：只有「本回合刚盖下、还没翻开的」待命牌可以撤回。
## 对手回合、上回合盖下的牌、已翻开的牌都不行（官方口径：放置与翻出必须跨回合）。
func ambush_can_withdraw(s: int, idx: int) -> bool:
	return BATTLE_AMBUSH.ambush_can_withdraw(self, s, idx)
## 撤回本回合盖下的待命牌：返还 [A]/[1]，卡牌回到手牌，并从待命区移除。
## 放置时触发的效果（班德尔斥候学院金币、卡特琳娜活跃）不做无损回滚；
## 这里只保证「费用 + 卡牌」一致，日志里注明。
func ambush_withdraw(s: int, idx: int) -> bool:
	return BATTLE_AMBUSH.ambush_withdraw(self, s, idx)
## 列所属战场半区：0 = 战场 A（裂隙左侧）、1 = 战场 B（右侧）、裂隙返回 -1。
## 部署带横跨两处战场，"此处"按列归属判定而不是按行。
func bf_side_of_col(c: int) -> int:
	return BATTLE_AMBUSH.bf_side_of_col(self, c)
## 该部署列是否被对手的[待命]压制者（诺克萨斯破坏者）封锁。
## 官方原文：「对手的[待命]卡牌无法在此处被翻开打出」→ 只在同半区生效，不是全场压制。
func ambush_blocked_at(s: int, col: int) -> bool:
	return BATTLE_AMBUSH.ambush_blocked_at(self, s, col)
## 迅捷蟹 [绝念]：viewer 本回合是否可查看对手正面朝下（[待命]）的卡牌。
func can_view_foe_facedown(viewer: int) -> bool:
	return BATTLE_AMBUSH.can_view_foe_facedown(self, viewer)
## 观测 v3：记录「viewer 看到 side 的整手牌」。所有「展示手牌」效果都走这里，
## 观测只在双方实际展示过时才编码，不会泄漏未公开的手牌。
func mark_hand_revealed(viewer: int, side: int) -> void:
	return BATTLE_AMBUSH.mark_hand_revealed(self, viewer, side)
## 反应窗判定：主阶段 · 有已搁置的待命卡 · 至少存在一个未被封锁的空落点。
## 维护者规则（2026-11-25）：[待命] 只能在「法术对决 / 开链响应窗」里翻；
## 单纯在基地打单位、没有上链时不产生任何响应窗，谁都不能翻。
## 进入空场 / 有敌人的战场会开启非战斗或战斗法术对决，因此同样落入下面的
## duel_active 窗口。`allow_own_turn` 保留参数兼容，但自己回合也必须持有窗口。
## 开始阶段（Awaken/Channel/Draw）没有结算链时没有任何优先权窗口，
## 谁都不能凭空翻牌（2026-11-25 战报：AI 在你 T3 开始阶段直接翻派克）。
func can_ambush_flip(s: int, allow_own_turn: bool = false) -> bool:
	return BATTLE_AMBUSH.can_ambush_flip(self, s, allow_own_turn)
## 单张待命牌此刻能否翻开：包含「自己回合不能翻本回合刚放置的牌」与半区压制。
## 用于 UI 显示「翻开 [待命] 牌」入口 / 点卡背时给出准确提示。
func ambush_index_flippable(s: int, idx: int, allow_own_turn: bool = true) -> bool:
	return BATTLE_AMBUSH.ambush_index_flippable(self, s, idx, allow_own_turn)
## 是否存在至少一张此刻真正能翻开的待命牌（UI 入口用）。
func has_flippable_ambush(s: int, allow_own_turn: bool = true) -> bool:
	return BATTLE_AMBUSH.has_flippable_ambush(self, s, allow_own_turn)
## 反应打出：支付 [0]，部署到我方部署带空格；on-play 效果照常触发；
## 不计入每回合 2 张出牌上限（官方反应牌独立结算）。
## 反应打出（[待命] 翻开）成功后的链推进：
## 在响应窗中翻牌等于用掉了本步优先行动权（338.1.a），窗口应收起；
## 新入链的触发式技能按 337.4 交给链尾控制者。链未结算时翻牌不需要己方单位在场。
func ambush_flip(s: int, idx: int, col: int) -> bool:
	return BATTLE_AMBUSH.ambush_flip(self, s, idx, col)
## [待命] 法术翻出时先把目标定下来（官方 811.1.d：目标随打出一起入链）。
## 旧流程把选目标留到结算，反应窗里的对手看不到要打的是谁。
## 811.1.d.2：从正面朝下打出的法术只能选「原待命战场」上的目标；
## `face_bf` 就是原待命战场（-1 = 位置未知的旧存档/测试，退回不限制）。
func _ambush_preselect_target(s: int, cid: String, face_bf: int = -1) -> int:
	return BATTLE_AMBUSH._ambush_preselect_target(self, s, cid, face_bf)
## 嵌套翻牌：把翻出的 [待命] 法术压进已有结算链（不新开窗口）。
## 推进（关旧窗 → 逐人让过）交给 ambush_flip 包装层。
func _push_ambush_spell_item(s: int, cid: String) -> void:
	return BATTLE_AMBUSH._push_ambush_spell_item(self, s, cid)
## 811.1.d.2 的例外判断：该待决是否属于「单目标、且原待命战场上有合法目标」。
##   · 多步链 / 带 options 的挑选（镜中幻影第二个目标可在任意位置）不受限；
##   · 原待命战场上一个合法目标都没有时，按「选择无法达成」的例外放开。
func _ambush_bf_has_candidate(s: int, pt: Dictionary, amb_bf: int) -> bool:
	return BATTLE_AMBUSH._ambush_bf_has_candidate(self, s, pt, amb_bf)
## 翻开[待命]法术的结算段（链结算时或无反制窗口时调用）：
## 效果、on-play 触发、出牌计数与普通施放同一口径。
func _resolve_flipped_spell(s: int, cid: String, amb_bf: int = -1) -> void:
	return BATTLE_AMBUSH._resolve_flipped_spell(self, s, cid, amb_bf)
## 传奇「痛苦之拥」：从正面朝下打出「一张牌」（单位/法术/装备）→ 每回合限一次抽 1；
## 不在自己的回合则再弃 1。旧实现只挂在单位路径，翻法术/装备不触发（2026-11-26）。
func _trigger_eve_legend_flip(s: int) -> void:
	return BATTLE_AMBUSH._trigger_eve_legend_flip(self, s)
func _ambush_flip_impl(s: int, idx: int, col: int) -> bool:
	return BATTLE_AMBUSH._ambush_flip_impl(self, s, idx, col)
## [待命] 翻出的 AI 估值：这是一个决策点，不是「有就翻」。
## 有的待命是防守牌（如「换换乐」），要留到对应战场真的在打、翻出能改变结果时再用。
const AI_AMBUSH_FLIP_MIN := 10.0
## 搜索老师覆盖启发式所需的最小静态评估优势（约 0.12 分 + 0.5 控制）。
const AI_SEARCH_MARGIN := 12.0
const AI_AMBUSH_SET_MIN := 8.0

## AI 是否值得把这张手牌盖成 [待命]（盖下也是决策点，不是「能盖就盖」）。
## 防守型法术/反应牌最适合留到对手回合反击；低战力单位不如直接正面打出。
func _ai_ambush_set_value(s: int, hi: int) -> float:
	return BATTLE_AMBUSH._ai_ambush_set_value(self, s, hi)
func _ai_wants_ambush_set(s: int, hi: int) -> bool:
	return BATTLE_AMBUSH._ai_wants_ambush_set(self, s, hi)
## 伊芙琳「翻出时拉一名敌方单位到此处」的击杀估值：
## 我方此处战力（含翻出的她） vs 被拉单位 + 该处原有敌军；打不死就不算收益。
func _ai_ambush_pull_kill_value(s: int, bf: int, flip_might: int) -> float:
	return BATTLE_AMBUSH._ai_ambush_pull_kill_value(self, s, bf, flip_might)
## 盖下时的拉人估值：待命落点由 ambush_card_ok 选「你控制的空待命区」，
## 这里取所有受控战场里最值的一处。
func _ai_ambush_set_pull_value(s: int, flip_might: int) -> float:
	return BATTLE_AMBUSH._ai_ambush_set_pull_value(self, s, flip_might)
## AI 自己回合是否主动翻一张 [待命]（目前只对「翻出拉人」这类主动效果）。
## 返回 -1 = 不翻。自己回合的翻牌要在主阶段、且不是本回合刚盖下的那张。
func _ai_own_turn_flip_best(s: int) -> int:
	return BATTLE_AMBUSH._ai_own_turn_flip_best(self, s)
func _ai_ambush_flip_value(s: int, idx: int) -> float:
	return BATTLE_AMBUSH._ai_ambush_flip_value(self, s, idx)
## AI 在合法响应窗里「决定是否」翻开一张 [待命]（811.6 / 312.2）。
## 没有优先权窗口时不翻；有窗口时按 _ai_ambush_flip_value 选最值的一张，
## 低于阈值就继续保留（例如把换换乐留到防守战斗）。
## 无窗时先挂一个空窗：ambush_flip 的收尾依靠 pending_counter 判断
## 「用掉本步优先行动权」并推进结算链。
## 当前最值得翻的 [待命] 下标；-1 = 没有值得翻的/不能翻。
## 策略侧也用它做启发式标签（与旧 AI 口径一致）。
func _ai_ambush_flip_best(s: int) -> int:
	return BATTLE_AMBUSH._ai_ambush_flip_best(self, s)
func _ai_ambush_flip_now(s: int) -> bool:
	return BATTLE_AMBUSH._ai_ambush_flip_now(self, s)
# ---------- [预知] 看顶 + 魔腾查顶打出 ----------

func peek_top_cid(s: int) -> String:
	var deck: Array = ps[s]["deck"]
	if deck.is_empty():
		return ""
	return String(deck[deck.size() - 1])


## 看顶浮层确认：recycle=true → 将看到的牌回收（放回主牌堆底）。
## 任意一次"看顶"结算后，若牌库顶是魔腾 → 链式提示可支付 [A] 打出。
## [洞察] 结算：把选中的牌回收（放回主牌堆底），其余按原顺序留在牌顶。
## recycle_idx 为空表示一张都不回收。
func resolve_predict(s: int, recycle_idx: Array, order: Array = []) -> void:
	if pending_peek.is_empty() or int(pending_peek.get("side", -1)) != s \
			or String(pending_peek.get("stage", "")) != "predict":
		return
	var opts: Array = pending_peek.get("options", [])
	var cid := String(pending_peek.get("cid", ""))
	var then_reveal_draw := bool(pending_peek.get("then_reveal_draw_if_spell", false))
	var then_draw := int(pending_peek.get("then_draw", 0))
	pending_peek = {}
	var p: Dictionary = ps[s]
	var deck: Array = p["deck"]
	# 把这 N 张从牌顶摘下来。picked 与 opts 同序（top → bottom）。
	var picked: Array = []
	for i in range(opts.size()):
		if deck.is_empty():
			break
		picked.append(String(deck.pop_back()))
	# recycle_idx 指向 opts / picked 的下标
	var recycle_set := {}
	for x in recycle_idx:
		recycle_set[int(x)] = true
	# 未回收的牌按玩家选择的顺序放回牌顶；order 存的是 opts 下标（top→bottom）。
	var order_idx: Array = order
	if order_idx.is_empty():
		order_idx = range(picked.size())
	var seen := {}
	var keep: Array = []
	for oi in order_idx:
		var ii := int(oi)
		if ii < 0 or ii >= picked.size() or recycle_set.has(ii) or seen.has(ii):
			continue
		seen[ii] = true
		keep.append(String(picked[ii]))
	# order 漏掉的未回收牌按原顺序补到末尾，避免丢牌。
	for i in range(picked.size()):
		if recycle_set.has(i) or seen.has(i):
			continue
		seen[i] = true
		keep.append(String(picked[i]))
	# 官方 417.1：回收 = 放回主牌堆底（牌堆底 = 数组头），不是废牌堆。
	var recycled := 0
	for i in range(picked.size()):
		if recycle_set.has(i):
			deck.insert(0, String(picked[i]))
			recycled += 1
	# 牌堆顶是数组尾：按 top→bottom 的反序 append，keep[0] 最终在最上面。
	for i in range(keep.size() - 1, -1, -1):
		deck.append(String(keep[i]))
	log_line("%s [洞察]：回收 %d 张到牌堆底，其余 %d 张按选择顺序放回牌堆顶" % [
		side_name(s), recycled, keep.size()], "sys")
	_on_cards_recycled(s, recycled)
	# 苍穹腾蛟等：「洞察」结算完再抽牌（官方顺序：先看牌/放回，再抽）。
	if then_draw > 0:
		draw_cards(s, then_draw)
		log_line("  「%s」：[洞察] 后抽 %d 张" % [card_name(cid), then_draw], "good")
	# 黛安娜 · 皎月化身：[洞察] 后展示主牌堆顶；若为法术则抽取该卡牌。
	# 官方两段式：先「预知/洞察」由玩家决定放顶还是放底，再展示新牌顶；
	# 展示是公开信息，人类必须看到牌面并「确认」后才继续抽/收尾。
	if then_reveal_draw and not deck.is_empty():
		var top_r := String(deck[deck.size() - 1])
		var top_c: Dictionary = cards.get(top_r, {})
		pending_peek = {"side": s, "stage": "reveal", "cid": cid,
			"revealed": top_r, "is_spell": _is_spell_card(top_c)}
		log_line("%s [展示]：主牌堆顶为「%s」（%s）→ 等待确认" % [
			side_name(s), card_name(top_r),
			"法术，确认后抽取" if _is_spell_card(top_c) else "非法术，留在牌顶"], "sys")
		changed.emit()
		return
	# 法术结算收尾（若这是一张法术）
	if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == cid:
		_finish_spell(s, cid)
	# 看顶是某个结算链项目（或它的触发式异能）的一部分：决策完成后让链继续 340 收尾。
	_chain_tick()
	changed.emit()


func resolve_peek(s: int, recycle: bool) -> void:
	if pending_peek.is_empty() or int(pending_peek.get("side", -1)) != s:
		return
	var stage := String(pending_peek["stage"])
	if stage == "predict":
		resolve_predict(s, [] if recycle else [])
		return
	if stage == "reveal":
		confirm_reveal(s)
		return
	pending_peek = {}
	var deck: Array = ps[s]["deck"]
	if stage == "view" and not deck.is_empty():
		var top := String(deck[deck.size() - 1])
		if recycle:
			deck.insert(0, deck.pop_back())
			log_line("%s [预知]：将「%s」回收（放回主牌堆底）" % [side_name(s), card_name(top)], "sys")
			_on_cards_recycled(s, 1)
		else:
			log_line("%s [预知]：保留「%s」在主牌堆顶" % [side_name(s), card_name(top)], "sys")
	if not deck.is_empty():
		var nt := String(deck[deck.size() - 1])
		if eff_of(nt).get("forecast_play", false):
			pending_peek = {"side": s, "stage": "forecast_play", "cid": nt}
			log_line("%s 看顶见到「%s」→ 可支付 [A] 将其打出" % [side_name(s), card_name(nt)], "gold")
	_chain_tick()
	changed.emit()


## 黛安娜 · 皎月化身：[洞察] 后的公开展示——人类看到牌顶后点「确认」，
## 若展示的是法术牌则抽取该卡牌（官方：展示是公开的，抽取必须发生）。
func confirm_reveal(s: int) -> void:
	if pending_peek.is_empty() or int(pending_peek.get("side", -1)) != s \
			or String(pending_peek.get("stage", "")) != "reveal":
		return
	var pk := pending_peek
	pending_peek = {}
	var cid := String(pk.get("cid", ""))
	var top_r := String(pk.get("revealed", ""))
	var is_spell := bool(pk.get("is_spell", false))
	if is_spell:
		draw_cards(s, 1)
		log_line("  「%s」：展示顶牌「%s」→ 是法术，抽取该卡牌" % [
			card_name(cid), card_name(top_r)], "good")
	else:
		log_line("  「%s」：展示顶牌「%s」→ 不是法术，留在牌堆顶" % [
			card_name(cid), card_name(top_r)], "sys")
	# 展示是某个法术结算的最后一环 → 现在才收尾该法术。
	if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == cid:
		_finish_spell(s, cid)
	_chain_tick()
	changed.emit()


## 魔腾：看顶见到它时支付 [A]（1 法力，替代其 4 费）直接打出。
func forecast_play(s: int, col: int) -> bool:
	if pending_peek.is_empty() or int(pending_peek.get("side", -1)) != s \
			or String(pending_peek["stage"]) != "forecast_play":
		return false
	var cid := String(pending_peek["cid"])
	if col == RIFT:
		return false
	if available_energy(s) < 1:
		return false
	pending_peek = {}
	(ps[s]["deck"] as Array).pop_back()
	_pay_single(s, {"energy": 1})
	sync_rune_counters(s)
	var c: Dictionary = cards[cid]
	var new_uid := uid_seq
	units.append({
		"uid": new_uid, "cid": cid, "side": s, "col": col, "row": DEPLOY[s],
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c
	})
	_apply_offhand_entry(s, units[units.size() - 1])
	uid_seq += 1
	stat_forecast_plays += 1
	sync_rune_counters(s)
	log_line("%s 支付 [A]：「%s」从牌库顶直接打出（替代 4 费）于 (%d,%d) · 进场休眠" % [
		side_name(s), card_name(cid), col, DEPLOY[s]], "gold")
	legend_trigger("play_outside_hand", s, {"cid": cid})
	apply_on_play(s, c, new_uid)
	if mode == "AI" and (_ai_side_of(s) or not ui_reactions):
		_auto_resolve_pending()
	recompute_control()
	changed.emit()
	return true


## 一张牌「现在就抽到」的 AI 估值（预知 / 洞察控顶用；越大越值得留在牌顶）。
## 口径：眼下打得出的法术/装备更值钱；单位按战力；太贵、短期用不上的降权；
## 有额外效果的牌略加分。人类不参与该估值，只用来给 AI / 无头做控顶决策。
func _ai_card_draw_value(s: int, cid: String) -> float:
	var c: Dictionary = cards.get(cid, {})
	if c.is_empty():
		return 2.0
	var e := int(c.get("energy", 0))
	var avail := available_energy(s)
	var ty: Array = c.get("types", []) as Array
	var v := 1.0
	if _is_spell_card(c):
		# 法术：现在打得出 → 很值；两回合内打得出 → 一般；太贵 → 先沉底。
		v = 6.0 if e <= avail else (4.0 if e <= avail + 2 else 2.0)
	elif ty.has("Unit"):
		v = 3.0 + float(int(c.get("might", 0)))
		if e > avail + 1:
			v -= 1.0
	elif ty.has("Gear"):
		v = 3.5 if e <= avail + 1 else 2.0
	# 越贵越难马上用上；有效果的牌比白板略优。
	v -= float(e) * 0.15
	if not eff_of(cid).is_empty():
		v += 0.5
	return maxf(0.0, v)


## 预知 / 洞察的 AI 决策：把低于「自己牌库平均想要度」的看牌回收到底部（滤牌），
## 其余保留控顶。黛安娜后续「展示，若是法术则抽取」时，法术永远不会被滤掉
## （放顶 = 确认后直接抽走）。人类用「放回牌顶 / 放回牌底」浮层，共用同一套评估。
## 返回回收下标（opts 顺序 = 牌顶→牌底）。
func _ai_predict_recycle(s: int, opts: Array) -> Array:
	var out: Array = []
	if opts.is_empty():
		return out
	var reveal_spell := bool(pending_peek.get("then_reveal_draw_if_spell", false))
	var deck: Array = ps[s]["deck"]
	var total := 0.0
	for cid_d in deck:
		total += _ai_card_draw_value(s, String(cid_d))
	var base := total / float(deck.size()) if not deck.is_empty() else 3.0
	for i in range(opts.size()):
		var cid := String(opts[i])
		if reveal_spell and _is_spell_card(cards.get(cid, {})):
			continue   # 法术放顶 = 直接抽走，绝不滤掉
		if _ai_card_draw_value(s, cid) + 0.25 < base:
			out.append(i)
	return out


## AI / 无头：看顶自动决策——[预知] 费 ≥5 回收到底；[洞察] 按价值控顶/滤牌；
## 公开展示自动确认；魔腾能打则打。
func auto_resolve_peek(s: int) -> void:
	if pending_peek.is_empty() or int(pending_peek.get("side", -1)) != s:
		return
	var stage := String(pending_peek["stage"])
	if stage == "view":
		var top := peek_top_cid(s)
		var e := int(cards[top].get("energy", 0)) if cards.has(top) else 0
		resolve_peek(s, e >= 5)
		return
	if stage == "predict":
		# AI / 无头也走真实的「控顶 or 滤牌」评估，不是一律保留。
		resolve_predict(s, _ai_predict_recycle(s, pending_peek.get("options", [])))
		return
	if stage == "reveal":
		# 公开展示无决策可做（是否抽取由牌面决定）→ 自动确认。
		confirm_reveal(s)
		return
	if stage == "forecast_play":
		var col := _first_deploy_col(s)
		if available_energy(s) >= 1:
			forecast_play(s, col)
		else:
			pending_peek = {}


# ---------- 嚼火者：被弃置时可支付 [C] 改为打出到场上 ----------

func offer_alt_play(s: int, cid: String) -> void:
	if not pending_alt_play.is_empty():
		# 上一个待改打出的放回废牌堆（同回合多张的边缘情况）
		_trash_add(int(pending_alt_play["side"]), String(pending_alt_play["cid"]))
	if available_energy(s) >= 1:
		pending_alt_play = {"side": s, "cid": cid, "cost": 1}
		log_line("%s 「%s」被弃置 → 可支付 [C]（1 法力）改为打出到场上" % [
			side_name(s), card_name(cid)], "gold")
	else:
		_trash_add(s, cid)


## 人类点部署带空格落子（替代费用 1，进场休眠）。
func alt_play(s: int, col: int) -> bool:
	if pending_alt_play.is_empty() or int(pending_alt_play.get("side", -1)) != s:
		return false
	var cid := String(pending_alt_play["cid"])
	if col == RIFT:
		return false
	if available_energy(s) < 1:
		return false
	pending_alt_play = {}
	_pay_single(s, {"energy": 1})
	sync_rune_counters(s)
	var c: Dictionary = cards[cid]
	var new_uid := uid_seq
	units.append({
		"uid": new_uid, "cid": cid, "side": s, "col": col, "row": DEPLOY[s],
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c
	})
	_apply_offhand_entry(s, units[units.size() - 1])
	uid_seq += 1
	sync_rune_counters(s)
	log_line("%s 支付 [C]：「%s」弃置改为打出于 (%d,%d) · 进场休眠" % [
		side_name(s), card_name(cid), col, DEPLOY[s]], "gold")
	apply_on_play(s, c, new_uid)
	if mode == "AI" and (_ai_side_of(s) or not ui_reactions):
		_auto_resolve_pending()
	recompute_control()
	changed.emit()
	return true


func auto_alt_play(s: int) -> void:
	if pending_alt_play.is_empty() or int(pending_alt_play.get("side", -1)) != s:
		return
	if not alt_play(s, _first_deploy_col(s)):
		pending_alt_play = {}


## 人类放弃待决效果：换位可选放弃 / 看顶放弃打出 / 嚼火者放弃改打出（回废牌堆）。
# ==================== 通用多步挑选链（UNL 第 11 批） ====================
# 官方卡面里「选择一名 A 和一名 B」「选择一处战场 + 一名单位」「任意数量」
# 这类复合选择，过去一律由 AI 挑最强/第一个，玩家既看不见也改不了。
# 这里把每一步都挂成真实浮层，全部选完再一次性结算，因此后一步可以引用
# 前一步的结果（例如「所选战场上的敌方单位」）。所有结算同步完成、逐步写战报，
# 不额外引入时机链状态，和 [回响] / 反制窗 / 结算弹窗互不干扰。
#

## 启动一条挑选链；若首步无合法目标则整条链空放（写战报，不静默吞效果）
func _chain_open(s: int, cid: String, op: Dictionary) -> void:
	pick_chain = {
		"side": s, "cid": cid,
		# UNL 第 15 批：链发起者（法术/装备控制者）。某一步的 decider 可能是对手，
		# 但候选范围、结算归属、法术进谁的废牌堆都必须按发起者算。
		"owner": s,
		"steps": (op.get("steps", []) as Array).duplicate(true),
		"step": 0, "choices": [], "multi_selected": [],
		"then": String(op.get("then", "")),
		"spec": (op.get("spec", {}) as Dictionary).duplicate(true),
		"echo_again": false,
	}
	if not _chain_step():
		_chain_abort(s, "没有合法目标")


## 当前步描述（供 UI 取标题 / 提示 / 进度）
func chain_step_info() -> Dictionary:
	if pick_chain.is_empty():
		return {}
	var ci_steps: Array = pick_chain.get("steps", [])
	var ci: int = int(pick_chain.get("step", 0))
	if ci < 0 or ci >= ci_steps.size():
		return {}
	var ci_st: Dictionary = (ci_steps[ci] as Dictionary).duplicate(true)
	ci_st["index"] = ci
	ci_st["total"] = ci_steps.size()
	return ci_st


## 挑选链「移动落点」的 AI 选择（不永远取第一个）：
##   己方单位：空且不受控的战场（可征服）> 打得赢的战场 > 别送头；回基地无收益。
##   敌方单位：送回它自己的基地 > 移到没有它友军的战场（避免增援）。
func _ai_chain_move_loc(s: int) -> int:
	var st := chain_step_info()
	var opts: Array = pending_target.get("options", [])
	if st.is_empty() or opts.is_empty():
		return 0
	var ref := int(st.get("unit_from_step", -1))
	var ch: Array = pick_chain.get("choices", [])
	if ref < 0 or ref >= ch.size() or typeof(ch[ref]) != TYPE_INT:
		return 0
	var u := unit_by_id(int(ch[ref]))
	if u.is_empty():
		return 0
	var us := int(u["side"])
	var um := _eff_might(u)
	var best_i := 0
	var best_v := -1.0e9
	for i in range(opts.size()):
		var loc := String(opts[i])
		var v := 0.0
		if loc == LOC_BASE:
			v = 6.0 if us != s else -6.0
		else:
			var b := loc_bf(loc)
			var mine := 0
			for mu in units_in_bf(us, b):
				if int(mu["uid"]) != int(u["uid"]):
					mine += _eff_might(mu)
			var foes := 0
			for fu in units_in_bf(1 - us, b):
				foes += _eff_might(fu)
			if us == s:
				if foes == 0:
					v = 8.0 if int(control[b]) != s else 0.0
				else:
					v = 7.0 if mine + um > foes else -7.0
					if int(control[b]) != s:
						v += 1.0
			else:
				# 虚空来袭：把敌方拖到友方刚落点的同一战场 → 我方进攻并击杀。
				# 链 choices = [友方 uid, 友方落点, 敌方 uid, ...]。
				var ally_loc := ""
				if ch.size() >= 2 and typeof(ch[1]) == TYPE_STRING:
					ally_loc = String(ch[1])
				var drag_win := false
				if ally_loc == loc:
					var ally_u := unit_by_id(int(ch[0]))
					if not ally_u.is_empty():
						var at := _eff_might(ally_u)
						for mu2 in units_in_bf(int(ally_u["side"]), b):
							if int(mu2["uid"]) != int(ally_u["uid"]):
								at += _eff_might(mu2)
						var et := um
						for fu2 in units_in_bf(us, b):
							if int(fu2["uid"]) != int(u["uid"]):
								et += _eff_might(fu2)
						if at > et:
							drag_win = true
							v = 12.0
							if int(control[b]) != s:
								v += 2.0
				if drag_win:
					pass
				elif foes > 0:
					v = -4.0
				elif int(control[b]) == us:
					v = 1.0
				else:
					v = 3.0
		if v > best_v:
			best_v = v
			best_i = i
	return best_i


## 生成当前步候选并挂起浮层；返回 false 表示无候选
func _chain_step() -> bool:
	return BATTLE_CHAIN_STEP._chain_step(self)
## 记下本步选择，推进到下一步；全部选完则结算整条链
func _chain_advance(s: int, value: Variant) -> void:
	if pick_chain.is_empty():
		return
	# s 可能是本步的对手决策方；结算归属与法术收尾必须回到链发起者。
	s = int(pick_chain.get("owner", s))
	(pick_chain["choices"] as Array).append(value)
	pick_chain["step"] = int(pick_chain.get("step", 0)) + 1
	pending_target = {}
	var ca_steps: Array = pick_chain.get("steps", [])
	if int(pick_chain["step"]) < ca_steps.size():
		if not _chain_step():
			_chain_abort(s, "后续步骤没有合法目标")
		else:
			changed.emit()
		return
	_chain_finish(s)


## 整条链放弃：写战报 + 收尾法术，避免 pending_spell 卡住
func _chain_abort(s: int, why: String) -> void:
	var ca_cid: String = String(pick_chain.get("cid", ""))
	s = int(pick_chain.get("owner", s))
	log_line("%s「%s」：%s → 效果空放" % [
		side_name(s), card_name(ca_cid), why], "sys")
	pick_chain = {}
	pending_target = {}
	if not pending_spell.is_empty() and String(pending_spell.get("cid", "")) == ca_cid:
		_finish_spell(s, ca_cid)
	changed.emit()


## 多选步骤：切换选中态（合计战力不得超过 max_total，控制者必须相同）
func chain_toggle_multi(uid: int) -> void:
	if pick_chain.is_empty():
		return
	var cm_sel: Array = pick_chain.get("multi_selected", [])
	if cm_sel.has(uid):
		cm_sel.erase(uid)
		pick_chain["multi_selected"] = cm_sel
		changed.emit()
		return
	var cm_st: Dictionary = chain_step_info()
	var cm_cap: int = int(cm_st.get("max_total", 8))
	var cm_owner: int = -1
	var cm_total: int = 0
	for cm_id in cm_sel:
		var cm_u: Dictionary = unit_by_id(int(cm_id))
		if cm_u.is_empty():
			continue
		cm_total += _eff_might(cm_u)
		if cm_owner < 0:
			cm_owner = int(cm_u["side"])
	var cm_new: Dictionary = unit_by_id(uid)
	if cm_new.is_empty():
		return
	if cm_owner >= 0 and int(cm_new["side"]) != cm_owner:
		log_line("  只能选择同一控制者的单位 → 忽略", "sys")
		return
	if cm_total + _eff_might(cm_new) > cm_cap:
		log_line("  合计战力 %d[S] 将超过 %d[S] → 忽略" % [
			cm_total + _eff_might(cm_new), cm_cap], "sys")
		return
	cm_sel.append(uid)
	pick_chain["multi_selected"] = cm_sel
	changed.emit()


func chain_multiselected() -> Array:
	if pick_chain.is_empty():
		return []
	return (pick_chain.get("multi_selected", []) as Array).duplicate()


## 多选步骤点「完成选择」后提交数组作为本步结果
func resolve_chain_multi(s: int) -> void:
	if pick_chain.is_empty():
		return
	var rm_sel: Array = (pick_chain.get("multi_selected", []) as Array).duplicate()
	pick_chain["multi_selected"] = []
	_chain_advance(s, rm_sel)


## 全链结算：每种 then 对应一张官方卡的复合效果
## 实现见 BattleChain。
func _chain_finish(s: int) -> void:
	BATTLE_CHAIN.chain_finish(self, s)


## 挑选链效果移动后的「进入战场」结算：与普通移动共用 _finish_attack_entry。
## 只有进入方单位、且该战场不受进入方控制 → 非战斗法术对决（348.2.a 对决结束
## 才确立控制/计征服分）；有敌方单位的一律留给 323.8 扫描开战（战斗前对决照常）。
func _flush_chain_move_entries() -> void:
	var ents: Array = _chain_move_entries.duplicate()
	_chain_move_entries.clear()
	for e_v in ents:
		var e: Dictionary = e_v as Dictionary
		var ebf := int(e.get("bf", -1))
		var eside := int(e.get("side", -1))
		if ebf < 0 or eside < 0:
			continue
		var before := int(e.get("before", int(control[ebf])))
		# 双方同场 → 323.8 开战（战斗前的法术对决照常）；进攻方 = 引发争夺者
		# （466.2.c.1；与 _scan_contested_battles 同口径），已排队的战斗不重复开。
		if not units_in_bf(1 - eside, ebf).is_empty():
			if _battle_scheduled_for(ebf):
				continue
			var eatk := eside
			if ebf < _bf_contested_by.size() and int(_bf_contested_by[ebf]) >= 0:
				eatk = int(_bf_contested_by[ebf])
			elif ebf < _bf_last_entrant.size() and int(_bf_last_entrant[ebf]) >= 0:
				eatk = int(_bf_last_entrant[ebf])
			_finish_attack_entry(ebf, eatk, before, true)
			continue
		if units_in_bf(eside, ebf).is_empty():
			continue
		# 空且不受进入方控制 → 非战斗法术对决（348.2.a：对决结束才确立控制/计分）。
		_finish_attack_entry(ebf, eside, before, false)


func cancel_target(s: int) -> void:
	return BATTLE_TARGETING.cancel_target(self, s)
## 看顶放弃：待决清空后同样收尾结算链（[洞察] 是法术效果的一部分）。
func abandon_peek(s: int) -> void:
	if not pending_peek.is_empty() and int(pending_peek.get("side", -1)) == s:
		# 公开展示不能「放弃」（会漏掉法术抽取）→ 取消键等同确认。
		if String(pending_peek.get("stage", "")) == "reveal":
			confirm_reveal(s)
			return
		pending_peek = {}
		_chain_tick()
		changed.emit()


func cancel_alt_play(s: int) -> void:
	if not pending_alt_play.is_empty() and int(pending_alt_play.get("side", -1)) == s:
		_trash_add(s, String(pending_alt_play["cid"]))
		pending_alt_play = {}
		changed.emit()


## 非交互路径（AI / 无头回归 / 代走一步）：链式自动结算全部待决效果。
## ==================== 待决决策接口（策略训练用） ====================
## 把「响应窗 / 待选目标 / 可选费用 / 弃牌 / 看顶」等非主阶段决策，统一成
## 与主阶段相同的「动作列表」，供 DecisionInterface / PPO actor / BC 导出复用。
## 没有可枚举选项的待决（例如无 options 的单位选目标）仍由 auto_resolve_* 收尾，
## 避免训练卡在边缘路径；这些路径会在 pending_choice_options() 返回空数组。

## 当前需要谁做待决选择；-1 = 没有可枚举待决（或由 auto 收尾即可）。
func pending_actor() -> int:
	return BATTLE_PENDING.pending_actor(self)


func pending_choice_options(s: int) -> Array:
	return BATTLE_PENDING.pending_choice_options(self, s)


func _response_choice_options(s: int) -> Array:
	return BATTLE_PENDING._response_choice_options(self, s)


func _pending_target_options(s: int) -> Array:
	return BATTLE_PENDING._pending_target_options(self, s)


func _pending_option_is_unit(pt: Dictionary, v: int) -> bool:
	return BATTLE_PENDING._pending_option_is_unit(self, pt, v)


func _pending_options_are_units(pt: Dictionary) -> bool:
	return BATTLE_PENDING._pending_options_are_units(self, pt)


func pending_target_ok(u: Dictionary) -> bool:
	return BATTLE_PENDING.pending_target_ok(self, u)


func pending_target_candidates(s: int) -> Array:
	return BATTLE_PENDING.pending_target_candidates(self, s)


func _predict_options(pp: Dictionary) -> Array:
	return BATTLE_PENDING._predict_options(self, pp)


func _move_dest_options(s: int, pt: Dictionary) -> Array:
	return BATTLE_PENDING._move_dest_options(self, s, pt)


func _multi_damage_candidates(s: int, pt: Dictionary) -> Array:
	return BATTLE_PENDING._multi_damage_candidates(self, s, pt)


func pending_choice_apply(s: int, idx: int) -> bool:
	return BATTLE_PENDING.pending_choice_apply(self, s, idx)


func _pass_response(s: int, phase: String) -> void:
	return BATTLE_PENDING._pass_response(self, s, phase)


func pending_heuristic_index(s: int) -> int:
	return BATTLE_PENDING.pending_heuristic_index(self, s)


func _ai_rad_fight_pick(s: int, kind: String, fixed_enemy: int = -1) -> Dictionary:
	return BATTLE_PENDING._ai_rad_fight_pick(self, s, kind, fixed_enemy)


func _ai_friendly_buff_target(s: int, opts: Array, kind: String) -> int:
	return BATTLE_PENDING._ai_friendly_buff_target(self, s, opts, kind)


func _pending_target_heuristic(s: int, opts: Array) -> int:
	return BATTLE_PENDING._pending_target_heuristic(self, s, opts)


func _auto_resolve_pending() -> void:
	return BATTLE_PENDING._auto_resolve_pending(self)


func _follow_check(mover: Dictionary, oc: int, orow: int, land_c: int, land_r: int) -> void:
	return BATTLE_PENDING._follow_check(self, mover, oc, orow, land_c, land_r)


func _battle_in_progress() -> bool:
	return BATTLE_PENDING._battle_in_progress(self)


func _pending_choice_open() -> bool:
	return BATTLE_PENDING._pending_choice_open(self)


func _process_pending_battles() -> void:
	if _pending_battle_busy or pending_battles.is_empty():
		return
	if _battle_in_progress():
		return
	_pending_battle_busy = true
	var guard := 0
	while not pending_battles.is_empty() and guard < 8:
		guard += 1
		# 上一场结算又开了链/对决 → 先等它收尾，队列留到下一次链清空再处理。
		if _battle_in_progress():
			break
		var pb: Dictionary = pending_battles.pop_front() as Dictionary
		var bf := int(pb.get("bf", -1))
		var atk := int(pb.get("atk", -1))
		if bf < 0 or atk < 0:
			continue
		var before := int(pb.get("before", int(control[bf])))
		var has_enemy := not units_in_bf(1 - atk, bf).is_empty()
		var has_atk := not units_in_bf(atk, bf).is_empty()
		# FAQ 140：恶意收购夺走唯一敌军后，先开非战斗法术对决，再征服/得分。
		if bool(pb.get("noncombat", false)):
			recompute_control()
			log_line("  → 处理「恶意收购」：%s 在 %s 先进行非战斗法术对决" % [
				side_name(atk), bf_label(bf)], "sys")
			if has_enemy:
				# 对决窗口期间又有敌方单位进入 → 转为普通战斗结算。
				_finish_attack_entry(bf, atk, before, true, false)
				if _battle_in_progress():
					break
				continue
			if has_atk and int(control[bf]) == atk \
					and _start_noncombat_duel(bf, atk, before):
				break
			if int(control[bf]) == atk and before != atk:
				try_score(atk, bf, "conquer")
			continue
		log_line("  → 处理「战斗待发生」：%s（%s 进攻%s）" % [
			bf_label(bf), side_name(atk), "" if has_enemy else " · 敌方已不在"], "sys")
		if not has_enemy:
			recompute_control()
			if bf < _bf_contested_by.size():
				_bf_contested_by[bf] = -1
			if int(control[bf]) == atk and before != atk:
				try_score(atk, bf, "conquer")
			continue
		if not has_atk:
			recompute_control()
			if bf < _bf_contested_by.size():
				_bf_contested_by[bf] = -1
			continue
		# 重入：本次进入的远见面具触发已经结算过，传 false 防重复加成。
		_finish_attack_entry(bf, atk, before, true, false)
		# 新开的对决/链需要等它结算；下一次链清空时会再进来继续队列。
		if _battle_in_progress():
			break
	_pending_battle_busy = false


## 该战场是否还有未结算的战斗（用于判断「新一场战斗」）。
func _combat_pending_at(bf: int) -> bool:
	if bf < 0:
		return false
	if not pending_attack.is_empty() and int(pending_attack.get("bf", -1)) == bf:
		return true
	if not pending_combat_showdown.is_empty() \
			and int(pending_combat_showdown.get("bf", -1)) == bf:
		return true
	if not _resume_showdown.is_empty() and int(_resume_showdown.get("bf", -1)) == bf:
		return true
	for pb in pending_battles:
		if int((pb as Dictionary).get("bf", -1)) == bf:
			return true
	return false


## 单位进入一处有敌方的战场：若这是该战场的新一场战斗，场次 +1。
## 同一场战斗中（镜中幻影换位 / 拉人进来）沿用当前场次：
## 新进来的单位可以触发一次，已经触发过的单位不会重复加。
func _far_sight_begin_entry(bf: int) -> void:
	if bf < 0:
		return
	if not _combat_pending_at(bf):
		_far_sight_epoch[bf] = int(_far_sight_epoch.get(bf, 0)) + 1
	elif not _far_sight_epoch.has(bf):
		_far_sight_epoch[bf] = 1


## 远见面具：每当一名友方单位独自进攻或防守时 → 本回合 [S]+N。
## 条件在「单位进入战斗」的当下判定，效果上链；链结算时只给触发时锁定的
## 单位加战力，不再复查场上人数（维护者口径 2026-11-27：每次满足条件触发一次）。
## 去重：**同一场战斗里**同一名单位只触发一次（防止 move_unit_loc /
## _finish_attack_entry 重复调用算两遍）；一场战斗打完后拉人再开新战斗
## （_far_sight_epoch +1）可以再次触发。
func _trigger_far_sight_solo(bf: int) -> void:
	if bf < 0:
		return
	var items: Array = []
	for sd in [0, 1]:
		var n := gear_eff_sum(sd, "on_solo_attack_defend_buff_s")
		var here: Array = units_in_bf(sd, bf)
		if here.size() != 1:
			continue
		var solo: Dictionary = here[0]
		# 同名字段也可能直接写在单位上。
		n += int(eff_of(String(solo["cid"])).get("on_solo_attack_defend_buff_s", 0))
		if n <= 0:
			continue
		# 去重键 = 战斗场次 + 战场 + 单位：同一场战斗里同一名单位只触发一次；
		# 一场打完后再拉人开新战斗（场次 +1）可以再次触发。
		if not _far_sight_epoch.has(bf):
			_far_sight_epoch[bf] = 1
		var key := "%d_%d_%d" % [int(_far_sight_epoch[bf]), bf, int(solo["uid"])]
		if bool(_far_sight_bf.get(key, false)):
			continue
		_far_sight_bf[key] = true
		if _use_trigger_chain():
			# 链窗显示装备本体（远见面具），而不是被加成的单位，避免看成「莉莉娅的触发」。
			var fg_cid := ""
			for fg in (gear[sd] as Array):
				if int(gear_eff_of(fg).get("on_solo_attack_defend_buff_s", 0)) > 0:
					fg_cid = String((fg as Dictionary).get("cid", ""))
					break
			items.append({"owner": sd, "cid": String(solo["cid"]),
				"display_cid": fg_cid,
				"kind": "far_sight_solo",
				"payload": {"side": sd, "uid": int(solo["uid"]), "n": n}})
		else:
			solo["buff_s"] = int(solo.get("buff_s", 0)) + n
			log_line("  「远见面具」：独自战斗的「%s」本回合 [S]+%d（现 %d）" % [
				card_name(String(solo["cid"])), n, _eff_might(solo)], "good")
	if not items.is_empty():
		_place_trigger_items(items)
		log_line("  「远见面具」：独战加成的触发进入结算链", "sys")


## UNL 卡兹克（恐怖畸变）：进攻或防守时，若此处只有一名敌方单位 →
## 本回合 [S]+N 并获得经验。触发式技能默认上链，链结算后才改状态。
func _trigger_khazix_solo(bf: int) -> void:
	if bf < 0:
		return
	var items: Array = []
	for ku in units_in_bf(0, bf) + units_in_bf(1, bf):
		var ke: Dictionary = eff_of(String(ku["cid"])).get("on_attack_defend_solo_enemy", {})
		if ke.is_empty() or int(ku.get("kha_turn", -1)) == turn:
			continue
		if units_in_bf(1 - int(ku["side"]), bf).size() != 1:
			continue
		ku["kha_turn"] = turn
		if _use_trigger_chain():
			items.append({"owner": int(ku["side"]), "cid": String(ku["cid"]),
				"kind": "khazix_solo_enemy",
				"payload": {"side": int(ku["side"]), "uid": int(ku["uid"]),
					"buff_s": int(ke.get("buff_s", 0)), "xp": int(ke.get("xp", 0))}})
		else:
			ku["buff_s"] = int(ku.get("buff_s", 0)) + int(ke.get("buff_s", 0))
			gain_xp(int(ku["side"]), int(ke.get("xp", 0)))
			log_line("  「%s」进攻/防守：此处敌方落单 → 本回合 [S]+%d 并获得 %d 经验" % [
				card_name(String(ku["cid"])), int(ke.get("buff_s", 0)),
				int(ke.get("xp", 0))], "good")
	if not items.is_empty():
		_place_trigger_items(items)
		log_line("  「卡兹克」落单敌方触发进入结算链", "sys")


## 崔斯特：作为进攻方进入战场时，展示符文牌库顶 1 张并回收，按领域分支：
## fury[R]=一名敌方 2 伤+其余 1 伤 / mind[B]=抽 1 / order[Y]=眩晕一名敌方。
## 进入战场的收尾：有守军 → Showdown；无守军 → 直接重算控制；随后按控制变化计征服分。
func _finish_attack_entry(bf: int, atk: int, before: int, has_enemy: bool,
		fs_fresh: bool = true) -> void:
	# 远见面具：「独自进攻或防守」要求该处真的发生了战斗 → 只有 has_enemy 时才结算。
	# 空场进入（敌方已不在）不算战斗，不触发。
	# 去重已改为「回合 + 战场 + 单位 uid」：同一进入被移动路径/收尾路径重复调用时
	# 不会重复触发；fs_fresh 参数保留只为兼容旧调用点。
	if has_enemy:
		_trigger_far_sight_solo(bf)
		if _battle_in_progress():
			pending_battles.append({"bf": bf, "atk": atk, "before": before,
				"has_enemy": true})
			log_line("  ⚔ %s（%s 进攻）进入「战斗待发生」：等远见面具触发结算" % [
				bf_label(bf), side_name(atk)], "sys")
			return
	# 卡兹克（恐怖畸变）的落单触发同样先上链再开战。
	if has_enemy:
		_trigger_khazix_solo(bf)
		if _battle_in_progress():
			pending_battles.append({"bf": bf, "atk": atk, "before": before,
				"has_enemy": true})
			log_line("  ⚔ %s（%s 进攻）进入「战斗待发生」：等卡兹克触发结算" % [
				bf_label(bf), side_name(atk)], "sys")
			return
	# 战斗待发生：当前战斗还没结算完（或已有排队）→ 本场排队，不插队开战。
	if not _pending_battle_busy:
		if _battle_in_progress():
			pending_battles.append({"bf": bf, "atk": atk, "before": before,
				"has_enemy": has_enemy})
			log_line("  ⚔ %s（%s 进攻）进入「战斗待发生」：等当前战斗结算" % [
				bf_label(bf), side_name(atk)], "sys")
			return
		# 「当我移动时」触发先于战斗结算：它挂起的选择（弃牌 / 选目标）可能改战力，
		# 必须等玩家处理完再开战，否则预览按触发前的战力显示（彗 +3 的漏算）。
		if has_enemy and _pending_choice_open():
			pending_battles.append({"bf": bf, "atk": atk, "before": before,
				"has_enemy": has_enemy})
			log_line("  ⚔ %s（%s 进攻）进入「战斗待发生」：等当前选择结算" % [
				bf_label(bf), side_name(atk)], "sys")
			return
		if not pending_battles.is_empty():
			pending_battles.append({"bf": bf, "atk": atk, "before": before,
				"has_enemy": has_enemy})
			_process_pending_battles()
			return
	if has_enemy:
		showdown(bf, atk)
		# 法术对决会把 showdown 推到对决结束后（decline_counter 收尾）；
		# 学院展示也会先挂起弹窗——此刻控制权还没变，计分与重算都交给那边补，
		# 避免提前判定/漏记征服。
		if not pending_combat_showdown.is_empty() or not _resume_showdown.is_empty() \
				or not pending_peek.is_empty():
			return
		# 交互式伤害分配待确认：伤害尚未结算，计分口径写进 ctx 等确认后补记。
		if _defer_conquer_to_damage(before, -2):
			return
		recompute_control()   # 战斗后先刷新控制，避免控制仍停留在旧归属导致漏记征服分
	else:
		# 316.8.b.1 / 344.2：单位进入未控制的空战场 → 该战场进入争夺，
		# 先开一次「非战斗法术对决」（双方可打 [迅捷]/[反应]），对决结束后
		# 才按 348.2.a 确立控制 / 318.2 计征服分。控制权在对决期间不变（190.4.b）。
		if before != atk and not units_in_bf(atk, bf).is_empty() \
				and _start_noncombat_duel(bf, atk, before):
			return
		recompute_control()
		# 190.3.b：没开对决（无交互/窗口被占用）→ 直接确立控制，争夺状态结束。
		if bf >= 0 and bf < _bf_contested_by.size():
			_bf_contested_by[bf] = -1
	# 计分方取战斗/进入后的实际控制方：守方被拉进战斗并打赢、夺下原本无主/
	# 敌方控制的战场，同样算征服（FAQ：防守突袭可触发征服）。
	var ctrl_after := int(control[bf])
	if ctrl_after >= 0 and before != ctrl_after:
		try_score(ctrl_after, bf, "conquer")
	elif ctrl_after >= 0 and ctrl_after == before:
		log_line("  （该战场本就是你控制的：不再计征服分）", "sys")


## 规则 323.8：只要某战场同时存在双方单位、且该战场没有已排队的战斗，
## 就把该战场的战斗标记为待发生（没有其他战斗时立即开战）。
## 进攻方（466.2.c.1）= 令该战场进入争夺状态的玩家：优先用调用方给的 actor，
## 否则用 _bf_contested_by（争夺状态在确立控制权前保持不变，后续进场的单位
## 不改变进攻方）；没有记录时才退回「最后进入者 / 非控制方」。
## 与玩家出牌/移动触发的开战共用 pending_battles 队列。
func _scan_contested_battles(actor: int = -1) -> void:
	# 编队同时移动时，单位逐个落位会各自触发 cleanup；若此时就把「双方同处
	# 一战场」排进 pending_battles，后续单位会因 _standard_move_block_reason()
	# 被挡下，整组移动半途失败。编队收尾由 move_group 统一开一次战斗 /
	# 非战斗对决，因此编队过程中不扫描争夺战场。
	if _group_move_suppress_duel:
		return
	var bf_total := 3 if pit_active else 2
	# 单次扫描统计双方每处战场的人数（units_in_bf 每次都会遍历全场，
	# 在 BC/自对弈热路径里按 bf 反复调用会放大开销）。
	var cnt := [[0, 0, 0], [0, 0, 0]]
	for u in units:
		var ub := loc_bf(loc_of(u))
		if ub >= 0 and ub < 3:
			cnt[int(u["side"])][ub] += 1
	for bf in range(bf_total):
		if cnt[0][bf] == 0 or cnt[1][bf] == 0:
			continue
		if _battle_scheduled_for(bf):
			continue
		var atk := actor
		if atk < 0 and bf < _bf_contested_by.size():
			atk = int(_bf_contested_by[bf])
		if atk < 0:
			atk = int(_bf_last_entrant[bf])
		if atk < 0:
			atk = (1 - int(control[bf])) if int(control[bf]) >= 0 else 0
		pending_battles.append({"bf": bf, "atk": atk,
			"before": int(control[bf]), "has_enemy": true})
		log_line("  ⚔ %s 同时存在双方单位且无其他战斗 → 战斗待发生（%s 为进攻方）" % [
			bf_label(bf), side_name(atk)], "sys")


## 某战场的战斗是否已在队列 / 本次对决中（避免重复排队）。
func _battle_scheduled_for(bf: int) -> bool:
	if not pending_combat_showdown.is_empty() \
			and int(pending_combat_showdown.get("bf", -1)) == bf:
		return true
	if not pending_attack.is_empty() and int(pending_attack.get("bf", -1)) == bf:
		return true
	for pb in pending_battles:
		if int((pb as Dictionary).get("bf", -1)) == bf:
			return true
	return false


## 选目标结算完 → 补上被挂起的 showdown（崔斯特展示符文路径专用；幂等）
func _finish_pending_attack() -> void:
	if pending_attack.is_empty():
		return
	# 先摘下本次 pending_attack 再 flush：_flush_deferred_triggers() 可能递归
	# 触发 pending 选择并再次进入本函数；若等 flush 后再取，会拿到已被内层
	# 清空的 {}，随后 pa["bf"] 报错并陷入决策循环（2026-11-26）。
	var pa := pending_attack
	pending_attack = {}
	# 选择窗会把同一次进攻的其他同时触发（远见面具等）压进 deferred：
	# 先补入链，否则它们会拖到战斗伤害结算之后才加战力。
	_flush_deferred_triggers()
	if not (pa.has("bf") and pa.has("atk") and pa.has("before") and pa.has("has_enemy")):
		printerr("PENDING_ATTACK_BAD keys=", pa.keys())
		_process_pending_battles()
		return
	# 选择期间的触发可能改变战场：例如诱人仙灵移动时先把进攻挂起，选择「拉人」
	# 之后敌方单位才进入战场。此时 pa.has_enemy 还是移动前的 false，不能直接沿用
	# ——否则拉进来也不会开战，要等后面别的动作触发扫描（2026-12-03 战报）。
	var pa_bf := int(pa["bf"])
	var pa_atk := int(pa["atk"])
	var pa_has := not units_in_bf(1 - pa_atk, pa_bf).is_empty() \
		and not units_in_bf(pa_atk, pa_bf).is_empty()
	# 选择结算后如果又开了链（卡兹克伤害触发 / 远见面具等），先等链收尾再开战，
	# 不能带着链直接用 busy=true 绕过 _battle_in_progress 检查提前 showdown。
	# 补入链时若弹出「同时触发排序」浮层，也会挂 pending_target → 同样先排队。
	if _battle_in_progress() or not pending_target.is_empty():
		pending_battles.append({"bf": pa_bf, "atk": pa_atk,
			"before": int(pa["before"]), "has_enemy": pa_has})
		_process_pending_battles()
		return
	# 当前这场是被进攻触发挂起的「进行中的战斗」，必须插到队列前面先结算。
	_pending_battle_busy = true
	_finish_attack_entry(pa_bf, pa_atk, int(pa["before"]), pa_has, false)
	_pending_battle_busy = false
	_process_pending_battles()


## 崔斯特「当我进攻时」：展示符文牌堆顶并回收，按领域分支：
##   [R] 对此处一名敌方单位 2 伤 + 此处其余敌方各 1 伤（需选目标）
##   [B] 抽 1 张
##   [Y] 眩晕此处一名敌方单位（需选目标）
## 返回 true 表示已挂起 pending_target，showdown 需等目标结算后再走。
func _attack_reveal_rune(u: Dictionary, bf: int) -> bool:
	if not eff_of(String(u["cid"])).get("attack_reveal_rune", false):
		return false
	var s := int(u["side"])
	var rd: Array = ps[s]["rune_deck"]
	if rd.is_empty():
		log_line("%s 「%s」进攻：符文牌库为空，无符文可展示" % [
			side_name(s), card_name(String(u["cid"]))], "sys")
		return false
	var r: Dictionary = rd.pop_back()
	rd.insert(0, r)  # 回收（放回符文牌库底）
	stat_runes_recycled += 1
	var d := String(r["domain"])
	log_line("%s 「%s」进攻：展示符文牌库顶 [%s] 并回收" % [
		side_name(s), card_name(String(u["cid"])), domain_label(d)], "sys")
	var foes := units_in_bf(1 - s, bf)
	if d == "fury" or d == "order":
		if foes.is_empty():
			log_line("  此战场无敌方单位 → [%s] 无目标，跳过" % ["R" if d == "fury" else "Y"], "sys")
			return false
		pending_target = {
			"side": s,
			"kind": "reveal_dmg" if d == "fury" else "reveal_stun",
			"src_uid": int(u["uid"]),
			"cid": String(u["cid"]),
			"bf": bf,
		}
		log_line("  请选择此处一名敌方单位作为 [%s] 的目标" % ["R" if d == "fury" else "Y"], "sys")
		return true
	if d == "mind":
		draw_cards(s, 1)
		log_line("  [B] 抽 1 张牌", "good")
	else:
		# 其余领域（calm/body/chaos）：官方未定义分支 → 仅展示回收
		log_line("  [%s] 无对应分支效果（仅展示并回收）" % domain_label(d), "sys")
	return false


## SFD 牛头人清算者：所有单位无法移动到基地
func _no_move_to_base() -> bool:
	for u in units:
		if bool(eff_of(String(u["cid"])).get("no_move_to_base_aura", false)):
			return true
	return false


## ---------- 位置制移动（官方核心规则 144.4） ----------
## 官方标准移动只有三种去向：
##   基地 → 战场（144.4.a）、战场 → 己方基地（144.4.b）、
##   战场 → 另一战场（144.4.c，需 [游走] 810）。
## 战场内部没有坐标，因此不再有「移动力 / 格距」概念：活跃单位每回合可移动一次，
## 费用 = 变为休眠（144.2）。144.4.a.1 的「两名其他玩家单位」在 1v1 中无其他玩家，
## 天然不触发（多人模式再补）。
func unit_wander_ok(u: Dictionary) -> bool:
	return BATTLE_MOVEMENT.unit_wander_ok(self, u)


func unit_move_locked(u: Dictionary) -> bool:
	return BATTLE_MOVEMENT.unit_move_locked(self, u)


func _standard_move_block_reason() -> String:
	return BATTLE_MOVEMENT._standard_move_block_reason(self)


func reachable_locs(uid: int, ignore_exhausted: bool = false,
		effect_move: bool = false) -> Array:
	return BATTLE_MOVEMENT.reachable_locs(self, uid, ignore_exhausted, effect_move)


func effect_move_locs(uid: int) -> Array:
	return BATTLE_MOVEMENT.effect_move_locs(self, uid)


func reachable(uid: int, ignore_exhausted: bool = false,
		effect_move: bool = false) -> Array:
	return BATTLE_MOVEMENT.reachable(self, uid, ignore_exhausted, effect_move)


func effect_move_cells(uid: int) -> Array:
	return BATTLE_MOVEMENT.effect_move_cells(self, uid)


func move_unit(uid: int, c: int, r: int) -> bool:
	return BATTLE_MOVEMENT.move_unit(self, uid, c, r)


func _move_tax_for(mover: int, to_bf: int) -> Dictionary:
	return BATTLE_MOVEMENT._move_tax_for(self, mover, to_bf)


func _ai_heart_guard_pick(s: int) -> Dictionary:
	var combat_bf := -1
	if not pending_combat_showdown.is_empty():
		combat_bf = int(pending_combat_showdown.get("bf", -1))
	var best: Dictionary = {}
	var best_v := -1.0e30
	for u in units:
		var ud: Dictionary = u as Dictionary
		if int(ud["side"]) != s:
			continue
		var bf := loc_bf(loc_of(ud))
		var v := float(_eff_might(ud))
		if bf >= 0 and bf == combat_bf:
			v += 100.0
		if not bool(ud.get("exhausted", false)):
			v += 40.0
		if bf >= 0:
			v += 10.0
		if v > best_v:
			best_v = v
			best = ud
	return best


## 活跃的友方[强力]单位（有效战力 ≥5，且尚未休眠）。
func _strong_ally_unit_list(s: int) -> Array:
	var out: Array = []
	for u in units:
		if int(u["side"]) != s or bool(u.get("exhausted", false)):
			continue
		if _eff_might(u) >= 5:
			out.append(u)
	return out


## 醒神花休眠费的 AI 选择：尽量挑最不影响战斗的 Mighty 单位。
## 优先级：最弱 → 基地/不在战场 → 不在当前 showdown。
func _ai_exhaust_ally_pick(cands: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_v := 1.0e30
	var combat_bf := -1
	if not pending_combat_showdown.is_empty():
		combat_bf = int(pending_combat_showdown.get("bf", -1))
	for u in cands:
		var ud: Dictionary = u as Dictionary
		var bf := loc_bf(loc_of(ud))
		var v := float(_eff_might(ud)) * 10.0
		if bf >= 0:
			v += 5.0
		if bf >= 0 and bf == combat_bf:
			v += 10.0
		if v < best_v:
			best_v = v
			best = ud
	return best


## 位置制移动（官方核心规则 144）：把单位移动到目标位置，费用 = 横置（144.2）。
## 合法性完全由 reachable_locs 决定（基地↔战场 / [游走] 跨战场）。
## 单位变为休眠（横置）：触发「当我变为休眠时」类效果（RAD hooks / on_exhaust）。
## 只在「活跃 → 休眠」的状态变化时触发一次；交互模式下作为触发式技能入链。
func _exhaust_unit(u: Dictionary) -> void:
	if u.is_empty() or bool(u.get("exhausted", false)):
		return
	u["exhausted"] = true
	var cid := String(u.get("cid", ""))
	var us := int(u.get("side", 0))
	# 萨勒芬妮：当你同时让不少于三名友方单位变为休眠时 → 每回合一次抽 1。
	for sn_u in units:
		if int(sn_u["side"]) != us:
			continue
		var sn_n := int(eff_of(String(sn_u.get("cid", "")))
			.get("on_exhaust_three_allies_draw", 0))
		if sn_n <= 0 or int(sn_u.get("sat_draw_turn", -1)) == turn:
			continue
		var sn_ex := 0
		for sn_a in units:
			if int(sn_a["side"]) == us and bool(sn_a.get("exhausted", false)):
				sn_ex += 1
		if sn_ex >= 3:
			sn_u["sat_draw_turn"] = turn
			draw_cards(us, sn_n)
			log_line("  「%s」：你同时休眠了 %d 名友方 → 抽 %d 张" % [
				card_name(String(sn_u["cid"])), sn_ex, sn_n], "good")
	# 锐雯：当另一名友方单位变为休眠状态时 → 我本回合 [S]+N
	for oe_u in units:
		if int(oe_u["side"]) != us or int(oe_u["uid"]) == int(u["uid"]):
			continue
		var oe_n := int(eff_of(String(oe_u.get("cid", ""))).get("on_ally_exhaust_buff_s", 0))
		if oe_n > 0:
			oe_u["buff_s"] = int(oe_u.get("buff_s", 0)) + oe_n
			log_line("  「%s」：另一名友方变为休眠 → 本回合 [S]+%d（现 %d）" % [
				card_name(String(oe_u.get("cid", ""))), oe_n, _eff_might(oe_u)], "good")
	var eff := eff_of(cid)
	var has_ex := not (eff.get("on_exhaust", []) as Array).is_empty() \
		or not (eff.get("exhaust_modes", []) as Array).is_empty() \
		or not (eff.get("exhaust_choices", []) as Array).is_empty() \
		or not ((eff.get("hooks", {}) as Dictionary).get("on_exhaust_self", []) as Array).is_empty()
	if not has_ex:
		return
	if _use_trigger_chain():
		_place_trigger_items([{"owner": us, "cid": cid, "kind": "exhaust",
			"payload": {"uid": int(u.get("uid", -1)), "cid": cid}}])
	else:
		_run_exhaust_effects(us, int(u.get("uid", -1)), cid)


## 「变为休眠时」效果结算（同步路径与链项结算共用）。
func _run_exhaust_effects(owner: int, uid: int, cid: String) -> void:
	var eff := eff_of(cid)
	var h: Dictionary = eff.get("hooks", {})
	for op in (h.get("on_exhaust_self", []) as Array):
		_apply_rad_op(owner, cid, op as Dictionary, uid, false)
	# 锐雯·断剑之誓：三选一（每回合各效果只能用一次）
	var modes: Array = eff.get("exhaust_modes", []) as Array
	if not modes.is_empty():
		_run_exhaust_modes(owner, uid, cid, modes)
	var choices: Array = eff.get("exhaust_choices", []) as Array
	if not choices.is_empty():
		_run_exhaust_choices(owner, uid, cid, choices)
	# 鲁莽的发明家：二选一 — 付 [C] 抽 1（付得起则选），否则打一个休眠「金币」
	var ex: Array = eff.get("on_exhaust", []) as Array
	if ex.is_empty():
		return
	var did := false
	for op in ex:
		if String((op as Dictionary).get("op", "")) == "gain_self":
			var gu := unit_by_id(uid)
			if not gu.is_empty():
				_grant_gain(gu)
				log_line("  「%s」变为休眠 → 获得 [增益]（现 %d[S]）" % [
					card_name(cid), _eff_might(gu)], "good")
				did = true
	for op in ex:
		if String((op as Dictionary).get("op", "")) == "pay_power_draw":
			var cost := {"power": int(op.get("power", 1))}
			if _cost_affordable(owner, cost):
				_pay_single(owner, cost)
				sync_rune_counters(owner)
				draw_cards(owner, int(op.get("n", 1)))
				log_line("  「%s」变为休眠 → 支付 [C] 抽 %d 张" % [
					card_name(cid), int(op.get("n", 1))], "good")
				did = true
	if not did:
		for op in ex:
			if String((op as Dictionary).get("op", "")) == "spawn_coin":
				deploy_coin(owner, false)
				log_line("  「%s」变为休眠 → 打出一个休眠「金币」" % card_name(cid), "good")


## 锐雯·断剑之誓：变为休眠时的三选一。每回合每个模式只能选一次。
func _run_exhaust_modes(owner: int, uid: int, cid: String, modes: Array) -> void:
	var u := unit_by_id(uid)
	if u.is_empty():
		return
	var used: Array = (u.get("exhaust_modes_used", []) as Array)
	var avail: Array = []
	for m_v in modes:
		var mode := String(m_v)
		if used.has(mode):
			continue
		if mode == "gain":
			avail.append(mode)
		elif mode == "stun":
			if int(u.get("gain", 0)) > 0 \
					and not _spell_targets(owner, false, 0, "enemy").is_empty():
				avail.append(mode)
		elif mode == "ready":
			if int(u.get("gain", 0)) > 0 and bool(u.get("exhausted", false)):
				avail.append(mode)
	if avail.is_empty():
		log_line("  「%s」变为休眠 → 本回合可用的三选一效果已用尽（或无合法目标），不触发" % [
			card_name(cid)], "sys")
		return
	if ui_reactions and not _ai_decides(owner):
		var names := {"gain": "获得 [增益]", "stun": "消耗 [增益] 眩晕一名敌方",
			"ready": "消耗 [增益] 让我变为活跃"}
		var opts: Array = []
		var acts: Array = []
		for mode in avail:
			opts.append(String(names.get(mode, mode)))
			acts.append({"type": "exhaust_mode", "uid": uid, "cid": cid,
				"mode": mode})
		pending_target = {"side": owner, "kind": "choice", "cid": cid,
			"src_uid": uid, "options": opts, "option_actions": acts,
			"title": "锐雯·断剑之誓：选择本回合未用过的效果"}
		log_line("%s「%s」变为休眠 → 选择三选一效果（本回合未用过）" % [
			side_name(owner), card_name(cid)], "sys")
		return
	# AI / 无头：优先眩晕有威胁的敌方；否则再动；都不行才拿增益。
	var pick := "gain"
	if avail.has("stun"):
		pick = "stun"
	elif avail.has("ready"):
		pick = "ready"
	_apply_exhaust_mode(owner, uid, cid, pick)


func _apply_exhaust_mode(owner: int, uid: int, cid: String, mode: String) -> void:
	var u := unit_by_id(uid)
	if u.is_empty():
		return
	var used: Array = (u.get("exhaust_modes_used", []) as Array).duplicate()
	if used.has(mode):
		log_line("  「%s」：本回合已选过「%s」→ 不重复触发" % [
			card_name(cid), mode], "sys")
		return
	if mode != "gain" and int(u.get("gain", 0)) <= 0:
		log_line("  「%s」：没有 [增益] 可消耗 → 无法选择「%s」" % [
			card_name(cid), mode], "sys")
		return
	used.append(mode)
	u["exhaust_modes_used"] = used
	match mode:
		"gain":
			_grant_gain(u)
			log_line("  「%s」变为休眠 → 获得 [增益]（现 %d[S]）" % [
				card_name(cid), _eff_might(u)], "good")
		"ready":
			u["gain"] = int(u["gain"]) - 1
			u["exhausted"] = false
			_on_unit_ready(u)
			log_line("  「%s」：消耗 1 个 [增益] → 让我变为活跃" % [
				card_name(cid)], "good")
		"stun":
			u["gain"] = int(u["gain"]) - 1
			var cands: Array = []
			for e in _spell_targets(owner, false, 0, "enemy"):
				if shield_affordable(owner, e):
					cands.append(e)
			if cands.is_empty():
				log_line("  「%s」：消耗 [增益] 后没有可眩晕的敌方单位 → 效果落空" % [
					card_name(cid)], "sys")
				return
			if ui_reactions and not _ai_decides(owner):
				var opts: Array = []
				var acts: Array = []
				for e2 in cands:
					opts.append("眩晕「%s」%d[S]" % [
						card_name(String(e2["cid"])), _eff_might(e2)])
					acts.append({"type": "stun_enemy_unit", "uid": int(e2["uid"])})
				pending_target = {"side": owner, "kind": "choice", "cid": cid,
					"src_uid": uid, "options": opts, "option_actions": acts,
					"title": "锐雯：选择要眩晕的敌方单位"}
				log_line("  「%s」：选择要眩晕的敌方单位" % card_name(cid), "sys")
			else:
				var best: Dictionary = cands[0]
				for e3 in cands:
					if _eff_might(e3) > _eff_might(best):
						best = e3
				if shield_gate(owner, best):
					best["stunned"] = true
					log_line("  「%s」：消耗 1 个 [增益] → 眩晕「%s」" % [
						card_name(cid), card_name(String(best["cid"]))], "bad")


## 休眠二选一的费用：卡面 [C] = 本牌领域（未写 domain 时按卡牌领域补齐）。
func _exhaust_choice_cost(cid: String, cdef: Dictionary) -> Dictionary:
	var cost: Dictionary = (cdef.get("cost", {}) as Dictionary).duplicate()
	if int(cost.get("power", 0)) > 0 and String(cost.get("domain", "")) == "":
		cost["domain"] = domain_key_of(cards.get(cid, {}))
	return cost


## 鲁莽的发明家：变为休眠时的二选一。付不起 [C] 时只有「金币」可选。
func _run_exhaust_choices(owner: int, uid: int, cid: String, choices: Array) -> void:
	var avail: Array = []
	for cv in choices:
		var cdef: Dictionary = cv as Dictionary
		var cost: Dictionary = _exhaust_choice_cost(cid, cdef)
		if not cost.is_empty() and not _cost_affordable(owner, cost):
			continue
		avail.append(cdef)
	if avail.is_empty():
		log_line("  「%s」变为休眠 → 没有可支付的二选一效果" % card_name(cid), "sys")
		return
	if ui_reactions and not _ai_decides(owner):
		var opts: Array = []
		var acts: Array = []
		for cdef2 in avail:
			opts.append(String(cdef2.get("label", cdef2.get("id", ""))))
			acts.append({"type": "exhaust_choice", "uid": uid, "cid": cid,
				"id": String(cdef2.get("id", ""))})
		pending_target = {"side": owner, "kind": "choice", "cid": cid,
			"src_uid": uid, "options": opts, "option_actions": acts,
			"title": "鲁莽的发明家：选择一个效果"}
		log_line("%s「%s」变为休眠 → 选择二选一效果" % [
			side_name(owner), card_name(cid)], "sys")
		return
	# AI / 无头：付得起 [C] 就抽牌，否则金币（与旧行为一致）
	var pick_id := ""
	for cdef3 in avail:
		if String(cdef3.get("id", "")) == "draw":
			pick_id = "draw"
			break
	if pick_id == "":
		pick_id = String((avail[0] as Dictionary).get("id", ""))
	_apply_exhaust_choice(owner, uid, cid, pick_id)


func _apply_exhaust_choice(owner: int, uid: int, cid: String, choice_id: String) -> void:
	var eff: Dictionary = eff_of(cid)
	var choices: Array = eff.get("exhaust_choices", []) as Array
	var cdef: Dictionary = {}
	for cv in choices:
		if String((cv as Dictionary).get("id", "")) == choice_id:
			cdef = cv
			break
	if cdef.is_empty():
		log_line("  「%s」：未知的二选一效果 %s" % [card_name(cid), choice_id], "sys")
		return
	var cost: Dictionary = _exhaust_choice_cost(cid, cdef)
	if not cost.is_empty():
		if not _cost_affordable(owner, cost):
			log_line("  「%s」：支付 %s 不足 → 不发动" % [
				card_name(cid), _cost_desc([cost])], "sys")
			return
		# 真人 + 手动回费：挂起等玩家在符能支付页选回收哪几枚符文，再结算效果。
		if manual_pay_ui and _human_controls(owner) and int(cost.get("power", 0)) > 0:
			pending_target = {"side": owner, "kind": "exhaust_pay",
				"cid": cid, "uid": uid, "choice": choice_id,
				"pw": int(cost.get("power", 0)),
				"pd": String(cost.get("domain", ""))}
			log_line("  「%s」变为休眠 → 请选择回收哪几枚符文支付 [C]" % [
				card_name(cid)], "sys")
			return
		_pay_single(owner, cost)
		sync_rune_counters(owner)
	_apply_exhaust_choice_effect(owner, cid, choice_id)


## 二选一效果本体（费用由 _apply_exhaust_choice / resolve_exhaust_pay 先付清）。
func _apply_exhaust_choice_effect(owner: int, cid: String, choice_id: String) -> void:
	match choice_id:
		"coin":
			deploy_coin(owner, false)
			log_line("  「%s」变为休眠 → 打出一个休眠「金币」" % card_name(cid), "good")
		"draw":
			draw_cards(owner, 1)
			log_line("  「%s」变为休眠 → 支付 [C] 抽 1 张" % card_name(cid), "good")
		_:
			log_line("  「%s」：二选一效果 %s 尚未实现" % [card_name(cid), choice_id], "sys")


## 鲁莽的发明家：玩家在符能支付页确认后 → 支付 [C]（回收符文偏好已登记）并抽 1。
func resolve_exhaust_pay(s: int) -> void:
	if pending_target.is_empty() \
			or String(pending_target.get("kind", "")) != "exhaust_pay" \
			or int(pending_target.get("side", -1)) != s:
		return
	var p := pending_target
	pending_target = {}
	var cid := String(p.get("cid", ""))
	var choice_id := String(p.get("choice", ""))
	var cost := {"power": int(p.get("pw", 0)), "domain": String(p.get("pd", ""))}
	if not _cost_affordable(s, cost):
		clear_manual_recycle(s)
		log_line("  「%s」：符能不足以支付 [C] → 不抽牌" % card_name(cid), "sys")
		_chain_tick()
		changed.emit()
		return
	_pay_single(s, cost)
	sync_rune_counters(s)
	_apply_exhaust_choice_effect(s, cid, choice_id)
	_chain_tick()
	changed.emit()


## 玩家取消支付：不付 [C]、不抽牌，休眠触发直接收尾。
func cancel_exhaust_pay(s: int) -> void:
	if pending_target.is_empty() \
			or String(pending_target.get("kind", "")) != "exhaust_pay" \
			or int(pending_target.get("side", -1)) != s:
		return
	var cid := String(pending_target.get("cid", ""))
	pending_target = {}
	clear_manual_recycle(s)
	log_line("  「%s」：取消支付 [C] → 不抽牌" % card_name(cid), "sys")
	_chain_tick()
	changed.emit()


## 菲兹：把废牌堆里指定的法术无视法力打出（支付符能），随后回收。
func _fizz_play_trash_spell(s: int, src_cid: String, trash_cid: String) -> void:
	var tr: Array = ps[s]["trash"]
	var at := tr.rfind(trash_cid)
	if at < 0:
		log_line("  「%s」：所选法术已不在废牌堆 → 不打出" % card_name(src_cid), "sys")
		return
	var fz_card: Dictionary = cards.get(trash_cid, {})
	if primary_type(fz_card) != CT_SPELL:
		log_line("  「%s」：所选牌不是法术 → 不打出" % card_name(src_cid), "sys")
		return
	tr.remove_at(at)
	var fz_pw2 := int(fz_card.get("power", 0))
	var fz_pd := String(fz_card.get("power_domain", ""))
	if fz_pw2 > 0 and ui_reactions and _human_controls(s) \
			and not _ai_decides(s) and manual_pay_ui:
		# 挂起等玩家在手动支付弹窗里点选回收哪几枚符文。
		pending_target = {"side": s, "kind": "fizz_pay", "cid": trash_cid,
			"src": src_cid, "pw": fz_pw2, "pd": fz_pd}
		log_line("  「%s」：请选择回收哪几枚符文支付「%s」的 %d 点%s符能" % [
			card_name(src_cid), card_name(trash_cid), fz_pw2,
			domain_label(fz_pd) if fz_pd != "" else "任意色"], "sys")
		return
	if fz_pw2 > 0:
		if not _cost_affordable(s, {"power": fz_pw2, "domain": fz_pd}):
			tr.insert(at, trash_cid)
			log_line("  「%s」：符能不足以支付「%s」→ 不打出" % [
				card_name(src_cid), card_name(trash_cid)], "sys")
			return
		_pay_single(s, {"power": fz_pw2, "domain": fz_pd})
		sync_rune_counters(s)
		log_line("  「%s」：为「%s」支付 %d 点%s符能（回收符文）" % [
			card_name(src_cid), card_name(trash_cid), fz_pw2,
			domain_label(fz_pd) if fz_pd != "" else "任意色"], "sys")
	_fizz_continue_cast(s, src_cid, trash_cid, fz_card)


## 菲兹付完符能后：把法术压进结算链（或同步结算）。
func _fizz_continue_cast(s: int, src_cid: String, trash_cid: String,
		fz_card: Dictionary) -> void:
	log_line("  「%s」：从废牌堆无视法力打出法术「%s」" % [
		card_name(src_cid), card_name(trash_cid)], "good")
	# 打出的法术本身要进结算链，给对手响应窗（不能直接 apply_on_play）。
	# 菲兹触发本身已在链上结算，这里临时放开 _chain_busy 让新法术压到链上。
	if _use_trigger_chain():
		var was_busy := _chain_busy
		_chain_busy = false
		# 新链项的 seq 由 _open_counter_window 取当前 _chain_seq，先记下来做定位。
		var fz_seq := _chain_seq
		var fz_opened := _open_counter_window(s, trash_cid, 0, "trash_replay", false)
		_chain_busy = was_busy
		if fz_opened:
			# 开窗时对手若已自动让过（AI / 无响应牌），_do_pass 会当场把链结算到空，
			# 返回后 spell_chain.back() 已无效 —— 直接取 back() 会抛
			# 「Invalid cast: could not convert value to 'Dictionary'」
			# （2026-11-25 夜间训练实测 85 次，全部落在这行）。
			# 因此按 seq 精确定位本项：找到 = 仍在链上等响应；找不到 = 已结算完。
			for i in range(spell_chain.size() - 1, -1, -1):
				var it_v: Variant = spell_chain[i]
				if it_v is Dictionary and int((it_v as Dictionary).get("seq", -1)) == fz_seq:
					(it_v as Dictionary)["trashed"] = true
					log_line("  「%s」：打出的法术进入结算链（链深 %d）" % [
						card_name(src_cid), spell_chain.size()], "sys")
					return
			# 已在开窗内结算完毕：_dispatch_spell_item 走过 _continue_play_spell_card，
			# _finish_spell 也已按 _trash_spell_recycle_cid 把法术回收进牌库底。
			# 这里不能再 apply_on_play（会二次结算），也不能再手动回收（会重复进牌库）。
			log_line("  「%s」：法术已在响应窗内直接结算并回收" % card_name(src_cid), "sys")
			return
	# 无交互/嵌套施放：同步结算。
	# 效果可能挂起（选目标 / 挑选链）→ 收尾由 _finish_spell 负责，那里必须认得
	# 「回收进牌库底」而不是「进废牌堆」，否则法术会同时出现在废牌堆与牌库
	#（2026-11-25 回归测试实测：deck[0] 已回收，挑选链一结束又被 to_trash 塞回）。
	var fz_prev_recycle := _trash_spell_recycle_cid
	_trash_replay_cid = trash_cid
	_trash_spell_recycle_cid = trash_cid
	pending_spell = {"side": s, "cid": trash_cid}
	apply_on_play(s, fz_card, -1)
	pending_spell = {}
	if _trash_spell_recycle_cid == trash_cid:
		# 效果即时收尾（没有待选目标/看顶/弃牌/重复）→ 这里必须补 _finish_spell；
		# 旧实现只等 _continue_play_spell_card 的正常路径收尾，直接 apply_on_play
		# （无头/AI 同步施放）时法术会从废牌堆消失且不进牌库（2026-11-26 SDF8 K4）。
		if pending_target.is_empty() and pending_peek.is_empty() 				and pending_discard.is_empty() and pending_repeat_exec.is_empty() 				and pending_echo_repeat.is_empty() and pending_alt_play.is_empty() 				and pending_extra_cost.is_empty():
			_finish_spell(s, trash_cid)
			_trash_spell_recycle_cid = fz_prev_recycle
			_trash_replay_cid = ""
	else:
		# 已即时收尾（_finish_spell 消费了标记，已放回牌库）→ 恢复原值。
		_trash_spell_recycle_cid = fz_prev_recycle
		_trash_replay_cid = ""
	_on_spell_cast_triggers(s, trash_cid, 0)


## 菲兹手动支付：玩家在弹窗确认后继续（manual_recycle 已按 trash cid 登记）。
func resolve_fizz_pay(s: int) -> void:
	if pending_target.is_empty() or String(pending_target.get("kind", "")) != "fizz_pay":
		return
	var p := pending_target
	pending_target = {}
	var src := String(p.get("src", ""))
	var trash := String(p.get("cid", ""))
	var fz_card: Dictionary = cards.get(trash, {})
	var fz_pw2 := int(p.get("pw", 0))
	var fz_pd := String(p.get("pd", ""))
	if not _cost_affordable(s, {"power": fz_pw2, "domain": fz_pd}):
		(ps[s]["trash"] as Array).insert(0, trash)
		log_line("  「%s」：符能不足以支付「%s」→ 不打出" % [
			card_name(src), card_name(trash)], "sys")
		_chain_tick()
		changed.emit()
		return
	_pay_single(s, {"power": fz_pw2, "domain": fz_pd}, trash)
	sync_rune_counters(s)
	log_line("  「%s」：为「%s」支付 %d 点%s符能（手动选择回收）" % [
		card_name(src), card_name(trash), fz_pw2,
		domain_label(fz_pd) if fz_pd != "" else "任意色"], "sys")
	_fizz_continue_cast(s, src, trash, fz_card)
	_chain_tick()
	changed.emit()


## 菲兹手动支付取消 = 不打出这张废牌堆法术（放回废牌堆）。
func cancel_fizz_pay(s: int) -> void:
	if pending_target.is_empty() or String(pending_target.get("kind", "")) != "fizz_pay":
		return
	var trash := String(pending_target.get("cid", ""))
	pending_target = {}
	(ps[s]["trash"] as Array).insert(0, trash)
	clear_manual_recycle(s)
	log_line("  「菲兹」：取消支付 → 不从废牌堆打出「%s」" % card_name(trash), "sys")
	_chain_tick()
	changed.emit()


var prof_seg: bool = false
var prof_seg_data: Dictionary = {}
var prof_seg_n: Dictionary = {}

func _pseg(key: String, t0: int) -> void:
	if prof_seg:
		prof_seg_data[key] = int(prof_seg_data.get(key, 0)) + (Time.get_ticks_usec() - t0)
		prof_seg_n[key] = int(prof_seg_n.get(key, 0)) + 1

## 移动后的「当我移动时」触发组（实现见 UnitMovement）。
## from/to 为战场下标（-1 = 基地）；oc/orow 是移动前的格子（跟随判定用）。
func _fire_move_triggers(side: int, u: Dictionary, from: int, to: int,
		oc: int, orow: int) -> void:
	UNIT_MOVEMENT.fire_move_triggers(self, side, u, from, to, oc, orow)


## 先锋之眼：「在此处打出一名 1[S] 随从」。
## 「此处」在结算时检查（规则 359.3.f.2）：装备仍须装配在同一单位上；
## 单位被弹回 / 摧毁（装备已卸下）则不生成。单位移动到基地 → 在基地打出。
func _resolve_gear_host_move_spawn(side: int, gear_uid: int, host_uid: int,
		spec: Dictionary) -> void:
	var host := unit_by_id(host_uid)
	var g := _gear_by_uid(gear_uid)
	if host.is_empty() or g.is_empty() or int(g.get("host_uid", -1)) != host_uid:
		log_line("  「先锋之眼」：结算时已不在该单位身上（被弹回/摧毁/卸下）→ 不生成「随从」", "sys")
		return
	var bf := bf_of(int(host["col"]), int(host["row"]))
	var n := int(spec.get("n", 1))
	var might := int(spec.get("might", 1))
	var tname := String(spec.get("token_name", "随从"))
	for _i in range(n):
		if bf >= 0:
			_spawn_token_at(side, might, bf, false, tname)
		else:
			_spawn_token(side, might, tname)
	log_line("  「先锋之眼」：装配单位移动 → 在%s打出 %d 名 %d[S]「%s」" % [
		bf_label(bf) if bf >= 0 else "基地", n, might, tname], "good")


## FAQ 59：移动是独立步骤；319.8 的清理延后到移动退出后的安全泵点
##（效果移动嵌套在链结算里时，延后到整段结算退出）。
func move_unit_loc(uid: int, to_loc: String, force: bool = false) -> bool:
	if not ui_reactions:
		return UNIT_MOVEMENT.move_unit_loc_impl(self, uid, to_loc, force)
	_fepr_enter(FeprStage.EXECUTE)
	var ok := UNIT_MOVEMENT.move_unit_loc_impl(self, uid, to_loc, force)
	_fepr_exit()
	return ok


## 编队同时移动：所有单位先全部落到目标位置，再只开一次进入结算（战斗 / 非战斗对决）。
## 例：基地两名单位 + 战场上一名 [游走] 单位同时进入另一处战场 → 一次战斗。
func move_group(uids: Array, to_loc: String) -> bool:
	if uids.size() < 2:
		return false
	var to_bf := loc_bf(to_loc)
	var before: int = control[to_bf] if to_bf >= 0 else NO_CTRL
	# 一次性校验，避免移到一半才发现某个单位不合法。
	var seen: Dictionary = {}
	for uid_v in uids:
		var uid := int(uid_v)
		if seen.has(uid):
			return false
		seen[uid] = true
		var u := unit_by_id(uid)
		if u.is_empty() or int(u["side"]) != side or bool(u["exhausted"]):
			return false
		var ok_loc := false
		for p in reachable_locs(uid):
			if String(p["loc"]) == to_loc:
				ok_loc = true
				break
		if not ok_loc:
			return false
	_group_move_suppress_duel = true
	var all_ok := true
	for uid_v in uids:
		if not move_unit_loc(int(uid_v), to_loc):
			all_ok = false
			break
	_group_move_suppress_duel = false
	if not all_ok:
		changed.emit()
		return false
	log_line("%s 编队同时移动 %d 名单位 → %s" % [
		side_name(side), uids.size(), loc_label(to_loc)], "gold")
	if to_bf >= 0 and pending_attack.is_empty():
		var has_enemy := not units_in_bf(1 - side, to_bf).is_empty()
		if has_enemy:
			_far_sight_begin_entry(to_bf)
		# 逐单位移动时的 cleanup() 可能已提前重算 control；这里用移动前的 before 判断，
		# 否则「同时进入空战场」的非战斗对决会被跳过。
		if not has_enemy and before != side and _start_noncombat_duel(to_bf, side, before):
			changed.emit()
			return true
		_finish_attack_entry(to_bf, side, before, has_enemy, false)
	else:
		recompute_control()
	changed.emit()
	return true


# ---------- 自动决策（AI 与 headless 回归共用同一套逻辑） ----------

## ---------- AI 决策 helper（plan_action / enumerate_actions 共用） ----------

## 铺场优先判定：场上部署单位不足 2 且手里还有打得起的单位 → 本步只铺单位。
func _ai_establish(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_establish(self, s)
func _ai_legion_setup(s: int, allow_non_unit: bool = true) -> Dictionary:
	return BATTLE_AI_DECISION._ai_legion_setup(self, s, allow_non_unit)
func _ai_fake_unit(s: int, cid: String, bf: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_fake_unit(self, s, cid, bf)
func _ai_deploy_land_value(s: int, cid: String, bf: int) -> float:
	return BATTLE_AI_DECISION._ai_deploy_land_value(self, s, cid, bf)
func _ai_deploy_col(s: int, c: Dictionary) -> int:
	return BATTLE_AI_DECISION._ai_deploy_col(self, s, c)
func _ai_hold_react_unit(s: int, cid: String) -> bool:
	return BATTLE_AI_DECISION._ai_hold_react_unit(self, s, cid)
func _ai_hero_deploy(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_hero_deploy(self, s)
func _ai_def_sum(side: int, bf: int, base_sum: int) -> int:
	return BATTLE_AI_DECISION._ai_def_sum(self, side, bf, base_sum)
func _ai_base_only_col(s: int, landing_cols: Dictionary) -> int:
	return BATTLE_AI_DECISION._ai_base_only_col(self, s, landing_cols)
func _ai_harpoon_worth(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_harpoon_worth(self, s)
func _legend_t_resource_scope(s: int) -> String:
	return BATTLE_AI_DECISION._legend_t_resource_scope(self, s)
func _ai_card_wants_power(s: int, kind: String) -> bool:
	return BATTLE_AI_DECISION._ai_card_wants_power(self, s, kind)
func _ai_wants_legend_t(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_wants_legend_t(self, s)
const AI_UNIT_SKILL_MIN := 2.5


## AI 单位 [T] 的净收益估值：>0 才值得列为候选；启发式再用 AI_UNIT_SKILL_MIN
## 决定是否真的发动。口径按 op 的真实局面 payoff 估值，再扣费用/横置/弃牌成本。
## 艾克放逐重打单独按「基地/战场位置价值 + 保留 owner」评估。
func _ai_unit_skill_value(s: int, uid: int, sk: Dictionary) -> float:
	return BATTLE_AI_DECISION._ai_unit_skill_value(self, s, uid, sk)
func _ai_draw_skill_value(s: int, n: int) -> float:
	return BATTLE_AI_DECISION._ai_draw_skill_value(self, s, n)
func _ai_score_skill_value(s: int) -> float:
	return BATTLE_AI_DECISION._ai_score_skill_value(self, s)
func _ai_damage_skill_value(s: int, n: int, bf_only: bool) -> float:
	return BATTLE_AI_DECISION._ai_damage_skill_value(self, s, n, bf_only)
func _ai_buff_skill_value(s: int, n: int) -> float:
	return BATTLE_AI_DECISION._ai_buff_skill_value(self, s, n)
func _ai_self_buff_value(s: int, u: Dictionary, n: int, bf: int, foe_bf: int) -> float:
	return BATTLE_AI_DECISION._ai_self_buff_value(self, s, u, n, bf, foe_bf)
func _ai_resource_gain_value(s: int, energy: int, power: int) -> float:
	return BATTLE_AI_DECISION._ai_resource_gain_value(self, s, energy, power)
func _ai_hand_has_spell(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_hand_has_spell(self, s)
func _ai_stun_skill_value(s: int) -> float:
	return BATTLE_AI_DECISION._ai_stun_skill_value(self, s)
func _ai_riven_skill_value(s: int) -> float:
	return BATTLE_AI_DECISION._ai_riven_skill_value(self, s)
func _ai_udyr_skill_value(s: int, u: Dictionary) -> float:
	return BATTLE_AI_DECISION._ai_udyr_skill_value(self, s, u)
func _ai_ekko_recall_value(s: int, u: Dictionary) -> float:
	return BATTLE_AI_DECISION._ai_ekko_recall_value(self, s, u)
func _ai_bounce_ally_value(s: int) -> float:
	return BATTLE_AI_DECISION._ai_bounce_ally_value(self, s)
func _ai_force_move_value(s: int, bf: int) -> float:
	return BATTLE_AI_DECISION._ai_force_move_value(self, s, bf)
func _ai_sacrifice_gain_power_value(s: int, uid: int) -> float:
	return BATTLE_AI_DECISION._ai_sacrifice_gain_power_value(self, s, uid)
func _ai_unknown_skill_value(s: int, op: String, n: int,
		u: Dictionary, bf: int, foe_bf: int) -> float:
	return BATTLE_AI_DECISION._ai_unknown_skill_value(self, s, op, n, u, bf, foe_bf)
func _ai_unit_skill_tap_cost(s: int, u: Dictionary, bf: int) -> float:
	return BATTLE_AI_DECISION._ai_unit_skill_tap_cost(self, s, u, bf)
func _ai_unit_skill_action(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_unit_skill_action(self, s)
func _ai_empower_action(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_empower_action(self, s)
func _side_is_ai(s: int) -> bool:
	return BATTLE_AI_DECISION._side_is_ai(self, s)
func _begin_cleanup_destroy(caster: int, cid: String, done: Array = []) -> void:
	return BATTLE_AI_DECISION._begin_cleanup_destroy(self, caster, cid, done)
func _resolve_cleanup_choice(s: int, uid: int) -> bool:
	return BATTLE_AI_DECISION._resolve_cleanup_choice(self, s, uid)
func _weakest_enemy_might(s: int) -> int:
	return BATTLE_AI_DECISION._weakest_enemy_might(self, s)
func _each_player_destroy_gain(s: int) -> float:
	return BATTLE_AI_DECISION._each_player_destroy_gain(self, s)
func _ai_spell_kill_cover(s: int, cid: String) -> int:
	return BATTLE_AI_DECISION._ai_spell_kill_cover(self, s, cid)
func _ai_spell_action(s: int, hi: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_spell_action(self, s, hi)
func _ai_comet_combo_pick(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_comet_combo_pick(self, s)
func _ai_comet_swap_pick(s: int, src_uid: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_comet_swap_pick(self, s, src_uid)
func move_is_suicidal(s: int, a: Dictionary) -> bool:
	return BATTLE_AI_DECISION.move_is_suicidal(self, s, a)
func _ai_opp_hero_soon(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_opp_hero_soon(self, s)
func _is_enemy_hero_unit(u: Dictionary, s: int) -> bool:
	return BATTLE_AI_DECISION._is_enemy_hero_unit(self, u, s)
func _ai_void_rush_value(s: int) -> float:
	return BATTLE_AI_DECISION._ai_void_rush_value(self, s)
func _ai_moon_fall_bf_value(s: int, b: int) -> float:
	return BATTLE_AI_DECISION._ai_moon_fall_bf_value(self, s, b)
func _ai_moon_fall_value(s: int, only_bf: int = -1) -> float:
	return BATTLE_AI_DECISION._ai_moon_fall_value(self, s, only_bf)
func _ai_moon_fall_bf(s: int) -> int:
	return BATTLE_AI_DECISION._ai_moon_fall_bf(self, s)
func _ai_moon_fall_chain_pick(s: int, opts: Array) -> int:
	return BATTLE_AI_DECISION._ai_moon_fall_chain_pick(self, s, opts)
func _hand_has_other_unit(s: int, cid: String) -> bool:
	return BATTLE_AI_DECISION._hand_has_other_unit(self, s, cid)
func _ai_spell_pressure(s: int, cid: String) -> bool:
	return BATTLE_AI_DECISION._ai_spell_pressure(self, s, cid)
func _spell_is_draw_trick(sp: Dictionary) -> bool:
	return BATTLE_AI_DECISION._spell_is_draw_trick(self, sp)
func _ai_pressure_target(s: int, cid: String) -> int:
	return BATTLE_AI_DECISION._ai_pressure_target(self, s, cid)
func _ai_azir_legend(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_azir_legend(self, s)
func _ai_azir_t_pending(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_azir_t_pending(self, s)
func _ai_hand_has_equipment(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_hand_has_equipment(self, s)
func _ai_azir_combat_pressure(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_azir_combat_pressure(self, s)
func _ai_azir_gear_combat_value(s: int, gcid: String) -> bool:
	return BATTLE_AI_DECISION._ai_azir_gear_combat_value(self, s, gcid)
func _ai_azir_more_gear_ok(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_azir_more_gear_ok(self, s)
func _ai_azir_combo_reserve(s: int) -> int:
	return BATTLE_AI_DECISION._ai_azir_combo_reserve(self, s)
func _ai_flex_gear_proactive_ok(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_flex_gear_proactive_ok(self, s)
func _ai_has_enemy_bf(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_has_enemy_bf(self, s)
func _ai_gear_ok(s: int, gcid: String) -> bool:
	return BATTLE_AI_DECISION._ai_gear_ok(self, s, gcid)
func _ai_equip_host_score(s: int, u: Dictionary, gear_cid: String) -> float:
	return BATTLE_AI_DECISION._ai_equip_host_score(self, s, u, gear_cid)
func _ai_equip_need(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_equip_need(self, s)
func _ai_has_active_ally(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_has_active_ally(self, s)
func _ai_has_active_base_ally(s: int) -> bool:
	return BATTLE_AI_DECISION._ai_has_active_base_ally(self, s)
func _ai_equip_candidate(s: int) -> int:
	return BATTLE_AI_DECISION._ai_equip_candidate(self, s)
func _ai_opp_threat(opp: int) -> float:
	return BATTLE_AI_DECISION._ai_opp_threat(self, opp)
func _ai_opp_threat_uncached(opp: int) -> float:
	return BATTLE_AI_DECISION._ai_opp_threat_uncached(self, opp)
func _ai_card_is_threat(cid: String) -> bool:
	return BATTLE_AI_DECISION._ai_card_is_threat(self, cid)
func _ai_bf_value(b: int) -> float:
	return BATTLE_AI_DECISION._ai_bf_value(self, b)
func _ai_forced_attack(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_forced_attack(self, s)
func _ai_role_might(u: Dictionary, role: String) -> int:
	return BATTLE_AI_DECISION._ai_role_might(self, u, role)
func _irelia_target_discount(s: int) -> bool:
	return BATTLE_AI_DECISION._irelia_target_discount(self, s)
func _gear_skill_damage_bonus(s: int) -> int:
	return BATTLE_AI_DECISION._gear_skill_damage_bonus(self, s)
func _spells_reaction_in_duel(s: int) -> bool:
	return BATTLE_AI_DECISION._spells_reaction_in_duel(self, s)
func _has_gear_deploy_quick_aura(s: int) -> bool:
	return BATTLE_AI_DECISION._has_gear_deploy_quick_aura(self, s)
func _assault_value_of(u: Dictionary) -> int:
	return BATTLE_AI_DECISION._assault_value_of(self, u)
func _global_tag_assault_bonus(u: Dictionary) -> int:
	return BATTLE_AI_DECISION._global_tag_assault_bonus(self, u)
func _ai_assault_bonus(u: Dictionary, bf: int, A: Array, D: Array) -> int:
	return BATTLE_AI_DECISION._ai_assault_bonus(self, u, bf, A, D)
func _ai_combat_might(u: Dictionary, role: String, bf: int, A: Array, D: Array) -> int:
	return BATTLE_AI_DECISION._ai_combat_might(self, u, role, bf, A, D)
func _ai_unit_value(u: Dictionary) -> float:
	return BATTLE_AI_DECISION._ai_unit_value(self, u)
func _ai_assign_forecast(entries: Array, dmg: int) -> Array:
	return BATTLE_AI_DECISION._ai_assign_forecast(self, entries, dmg)
func _react_forecast_worth(s: int, cid: String, bf: int) -> bool:
	return BATTLE_AI_DECISION._react_forecast_worth(self, s, cid, bf)
func _ai_react_unit_value(s: int, cid: String, bf: int) -> float:
	return BATTLE_AI_DECISION._ai_react_unit_value(self, s, cid, bf)
func _ai_forecast_combat(s: int, bf: int, extra: Dictionary = {},
		extra_def: Dictionary = {}) -> Dictionary:
	return BATTLE_AI_DECISION._ai_forecast_combat(self, s, bf, extra, extra_def)
func _ai_damage_enabler(s: int, n: int, targets: Array) -> int:
	return BATTLE_AI_DECISION._ai_damage_enabler(self, s, n, targets)
func _ai_defender_might(u: Dictionary) -> int:
	return BATTLE_AI_DECISION._ai_defender_might(self, u)
func _compute_move_sums(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._compute_move_sums(self, s)
func _ai_move_actions(s: int, top_n: int) -> Array:
	return BATTLE_AI_DECISION._ai_move_actions(self, s, top_n)
func _plan_scored_moves(s: int) -> Array:
	return BATTLE_AI_DECISION._plan_scored_moves(self, s)
func _ai_scored_moves(s: int, only_uid: int = -1, only_tb: int = -99) -> Array:
	return BATTLE_AI_DECISION._ai_scored_moves(self, s, only_uid, only_tb)
func _ai_buff_commit(s: int, u: Dictionary, gain: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_buff_commit(self, s, u, gain)
func _ai_holds_only(opp: int, tb: int) -> bool:
	return BATTLE_AI_DECISION._ai_holds_only(self, opp, tb)
func ai_guard_legion(s: int, a: Dictionary) -> Dictionary:
	return BATTLE_AI_DECISION.ai_guard_legion(self, s, a)
func ai_guard_move(s: int, a: Dictionary) -> Dictionary:
	return BATTLE_AI_DECISION.ai_guard_move(self, s, a)
func _free_conquest_move(s: int, moves: Array = []) -> Dictionary:
	return BATTLE_AI_DECISION._free_conquest_move(self, s, moves)
func ai_guard_end(s: int, a: Dictionary) -> Dictionary:
	return BATTLE_AI_DECISION.ai_guard_end(self, s, a)
func _move_scores_now(s: int, a: Dictionary) -> bool:
	return BATTLE_AI_DECISION._move_scores_now(self, s, a)
func enumerate_actions(s: int) -> Array:
	return BATTLE_AI_DECISION.enumerate_actions(self, s)
func note_decision(a: Dictionary) -> void:
	return BATTLE_AI_DECISION.note_decision(self, a)
func plan_action(s: int) -> Dictionary:
	return BATTLE_AI_DECISION.plan_action(self, s)
func _trace_decision(kind: String, s: int, a: Dictionary, idx: int = -1) -> void:
	return BATTLE_AI_DECISION._trace_decision(self, kind, s, a, idx)
func _plan_action_impl(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._plan_action_impl(self, s)
func _bc_debug_cap() -> int:
	return BATTLE_AI_DECISION._bc_debug_cap(self)
func _pimc_league_on() -> bool:
	return BATTLE_AI_DECISION._pimc_league_on(self)
func _bc_pending_hook(_sim: Variant, s: int) -> bool:
	return BATTLE_AI_DECISION._bc_pending_hook(self, _sim, s)
func _bc_mulligan_hook(_sim: Variant, s: int) -> bool:
	return BATTLE_AI_DECISION._bc_mulligan_hook(self, _sim, s)
func _bc_sideboard_hook(_sim: Variant, s: int) -> bool:
	return BATTLE_AI_DECISION._bc_sideboard_hook(self, _sim, s)
func _bc_script() -> GDScript:
	return BATTLE_AI_DECISION._bc_script(self)
func _pimc_script() -> GDScript:
	return BATTLE_AI_DECISION._pimc_script(self)
func _pimc_attack_on() -> bool:
	return BATTLE_AI_DECISION._pimc_attack_on(self)
func _pimc_target_on() -> bool:
	return BATTLE_AI_DECISION._pimc_target_on(self)
func _pimc_attack_candidates(s: int, prior: Dictionary) -> Array:
	return BATTLE_AI_DECISION._pimc_attack_candidates(self, s, prior)
func _pimc_act_sig(a: Dictionary) -> String:
	return BATTLE_AI_DECISION._pimc_act_sig(self, a)
func _ai_is_combat_reaction(cid: String) -> bool:
	return BATTLE_AI_DECISION._ai_is_combat_reaction(self, cid)
func _ai_followup_multi_damage(s: int, exclude_cid: String) -> int:
	return BATTLE_AI_DECISION._ai_followup_multi_damage(self, s, exclude_cid)
func _ai_combo_budget(s: int, exclude_cid: String, target: Dictionary) -> int:
	return BATTLE_AI_DECISION._ai_combo_budget(self, s, exclude_cid, target)
func _ai_echo_pick(s: int) -> int:
	return BATTLE_AI_DECISION._ai_echo_pick(self, s)
func _ai_combo_debuff_bonus(s: int, cid: String) -> float:
	return BATTLE_AI_DECISION._ai_combo_debuff_bonus(self, s, cid)
func _ai_combo_debuff_spell_action(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._ai_combo_debuff_spell_action(self, s)
func _ai_mana_reserve(s: int) -> int:
	return BATTLE_AI_DECISION._ai_mana_reserve(self, s)
func _plan_action_heuristic(s: int) -> Dictionary:
	return BATTLE_AI_DECISION._plan_action_heuristic(self, s)
func apply_action(a: Dictionary) -> String:
	return BATTLE_AI_DECISION.apply_action(self, a)
func _siren_discount_available(s: int, cid: String) -> bool:
	return BATTLE_AI_DECISION._siren_discount_available(self, s, cid)
func _apply_legend_siren(s: int) -> bool:
	return BATTLE_AI_DECISION._apply_legend_siren(self, s)
func _legend_ability_trigger(s: int, energy: int) -> void:
	return BATTLE_AI_DECISION._legend_ability_trigger(self, s, energy)
func _scan_strong_units() -> void:
	return BATTLE_AI_DECISION._scan_strong_units(self)
func _scan_strong_units_if_idle() -> void:
	return BATTLE_AI_DECISION._scan_strong_units_if_idle(self)
func _payment_plans_for(s: int, a: Dictionary) -> Array:
	return BATTLE_AI_DECISION._payment_plans_for(self, s, a)
func _apply_payment_plan(idx: int) -> bool:
	return BATTLE_AI_DECISION._apply_payment_plan(self, idx)
func _apply_action_inner(a: Dictionary) -> String:
	return BATTLE_AI_DECISION._apply_action_inner(self, a)
func run_game(max_turns: int = 60) -> Dictionary:
	return BATTLE_AI_DECISION.run_game(self, max_turns)
func invariants() -> Array:
	return BATTLE_AI_DECISION.invariants(self)
func record_human_action(s: int, a: Dictionary) -> void:
	return BATTLE_RUN.record_human_action(self, s, a)
## 动作比较键：类型 + 关键下标/坐标（手牌下标、单位 uid、目标格、战场列、装备 uid）。
func action_key(a: Dictionary) -> String:
	return BATTLE_RUN.action_key(self, a)
func _append_human_rows(rows: Array) -> void:
	return BATTLE_RUN._append_human_rows(self, rows)
