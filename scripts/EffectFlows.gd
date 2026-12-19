extends RefCounted
## 声明式效果流程（照官方 APK 的 schema 精简）：
##   · choice：选项 + 每个选项的 action；
##   · select_unit：选单位（scope/bf_only/required），选中后执行 action；
##   · select_card：选卡（pool/filter/required），选中后执行 action；
##   · select_gear：选装备（side/exclude_deployed/required），选中后执行 action；
##   · select_tag：选属性标签（pool/required），选中后执行 action；
##   · action：直接执行一个既有动作（复用它 _resolve_choice_action）。
## 目标/选项变量用 $self / target / card / gear / tag，在 action 里通过
## uidRef / cidRef / gearRef（或直接写 "$变量"）引用。
##
## 卡牌效果表里只要写 {"op": "flow", "flow": "<id>"}，就会走这里。
## 流程也可以由引擎钩子（征服 / 进攻 / 移动）直接 EffectFlow.start，不必是 op。

## 步骤字段（除 type 外全部可选）：
##   title / description       浮层标题与说明（官方 acceptLabel 的对应物）
##   required                  默认 true；false 时追加「不选择」并执行 onUnselectedEffects
##   rejectLabel               required=false 时「跳过」按钮文案
##   storeTargetAs             选中项存到哪个变量（默认 target / card / gear / tag）
##   action                    选中后执行的动作
##   onUnselectedEffects       选择跳过时执行的动作数组
##   emptyEffects              没有合法候选时执行的动作数组
##   pick_kind                 UI 渲染提示：unit / card / gear / tag（默认 text）
const FLOWS := {
	# 芭茹队长：抽 1 张或获得 [增益]
	"baru_draw_or_gain": [
		{"type": "choice", "title": "芭茹队长：选择",
			"description": "选择抽 1 张或获得 [增益]。",
			"options": [
				# AI：没有 [增益] 才选增益；已有增益改抽 1（旧实现口径）
				{"label": "获得 [增益]", "ai_if": "self_no_gain",
					"action": {"type": "gain_unit", "uid": "$self"}},
				{"label": "抽 1 张", "action": {"type": "draw", "n": 1}},
			]},
	],
	# 霜衣幼崽：可支付 [1] → 选一名敌方单位本回合 [S]-2
	"frost_pay_debuff": [
		{"type": "select_unit", "scope": "enemy", "bf_only": false, "required": false,
			"title": "霜衣幼崽：支付 [1] 选择目标",
			"description": "支付 [1] 让一名敌方单位本回合 [S]-2；可以不支付。",
			"storeTargetAs": "target",
			"action": {"type": "pay_debuff", "uidRef": "target", "n": 2,
				"cost": {"energy": 1}}},
	],
	# 坠落猫咪：宣告一个法术名
	"cat_declare_ban": [
		{"type": "select_card", "pool": "both_pools", "filter": "spell", "required": true,
			"title": "坠落猫咪：宣告一个法术名",
			"description": "从双方牌库/手牌中的法术里选择要宣告的名字。",
			"storeTargetAs": "card",
			"action": {"type": "declare_ban", "cidRef": "card"}},
	],
	# 奇亚娜（ogn-155-298）：征服 → 抽 1 或召出 1 枚休眠符文
	"qiyana_conquer": [
		{"type": "choice", "title": "奇亚娜：抽一张牌或召出一枚休眠符文",
			"description": "征服战场后二选一。",
			"options": [
				{"label": "抽一张牌", "action": {"type": "draw", "n": 1}},
				{"label": "召出一枚休眠符文", "action": {"type": "channel", "n": 1}},
			]},
	],
	# 自适应机器人（ogn-056-298）：征服 → 可摧毁一件装备；若如此做获得 [增益]
	"adaptive_destroy_gear_gain": [
		{"type": "select_gear", "side": "any", "exclude_deployed": true,
			"order": "enemy_first", "required": false,
			"title": "自适应机器人：摧毁一件装备并获增益",
			"description": "摧毁一件装备，然后获得 [增益]；也可以不摧毁。",
			"rejectLabel": "不摧毁",
			"storeTargetAs": "gear",
			"action": {"type": "destroy_gear", "uidRef": "gear",
				"gain_uid": "$self"}},
	],
	# 野爪萨满（ogn-147-298）：可选择消耗 1 个 [增益] → 获得 [增益] 并变为活跃
	"shaman_gain_ready": [
		{"type": "choice", "title": "野爪萨满：是否消耗 [增益]",
			"description": "消耗 1 个 [增益]，获得 1 个 [增益] 并变为活跃；也可以不消耗。",
			"options": [
				{"label": "消耗 1 个 [增益]：获得 [增益] 并变为活跃",
					"action": {"type": "consume_gain_ready", "uid": "$self"}},
				{"label": "不消耗", "action": {"type": "skip"}},
			]},
	],
	# 夺命名单（unl-138-219）：宣告一种属性标签（记录在装备 cid 上）
	"kill_list_declare_tag": [
		{"type": "select_tag", "required": true,
			"title": "夺命名单 · 宣告一种属性标签",
			"description": "宣告一种属性标签；[T] 之后只影响具有该标签的单位。",
			"storeTargetAs": "tag",
			"action": {"type": "flow_declare_tag", "tag": "$tag",
				"tag_key": "$cid", "gain": false}},
	],
	# 艾翁（unl-177a-219）：选一个动物标签并让自身获得
	"ivern_declare_animal_tag": [
		{"type": "select_tag", "required": true,
			"pool": ["Bird", "Cat", "Dog", "Poro"],
			"title": "艾翁 · 选择一个动物属性标签",
			"description": "选择一个动物标签；集齐四种标签时征服/据守额外得 1 分。",
			"storeTargetAs": "tag",
			"action": {"type": "flow_declare_tag", "tag": "$tag",
				"uid": "$self", "gain": true}},
	],
	# 取放自如（sfd-011-221）：选一名单位的一件武装 → 贴附或卸除 → 抽 1
	"sfd011_attach_or_detach": [
		{"type": "select_gear", "side": "own", "required": false, "equip_only": true,
			"title": "取放自如 · 选择一件装备",
			"description": "选择你的一件装备：已装配则卸除，未装配则装配到你最强的单位；随后抽 1 张。",
			"rejectLabel": "不选择（仍抽 1 张）",
			"storeTargetAs": "gear",
			"action": {"type": "flow_attach_detach_draw", "uidRef": "gear"},
			"onUnselectedEffects": [{"type": "draw", "n": 1}],
			"emptyEffects": [{"type": "draw", "n": 1}]},
	],
}