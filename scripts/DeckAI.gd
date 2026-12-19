extends RefCounted
## 卡组专用 AI 策略层（按传奇识别）。
##
## 设计口径：不改写 BattleSim 的通用启发式，只提供轻量钩子 ——
##   · 起手调度（auto_mulligan 换哪几张）
##   · 单位出牌性价比偏置（plan_action 的 战力/费用 排序）
##   · 移动评分偏置（_ai_move_actions 的落点打分）
##   · 法术否决（_ai_spell_action 决定某张法术这回合该不该打）
## 对局分支按「对手牌表里的招牌牌」推断；推断不出来就退回通用打法。
##
## 目前有两套：
##   · 虚空遁地兽 / 雷克塞（挖掘机）—— 依据 docs/挖机对局笔记.md；
##   · 刀锋舞者 / 艾瑞莉娅（刀妹）—— 依据 2026-11-17 战报
##     battle_20261117_190336：便宜单位抢首分、天角牧者早出、末分必须据守。

const KIND_REKSAI := "reksai"

# ---- 挖掘机卡组关键牌 ----
const C_CULL := "ogn-209-298"          # 清理门户（笔记里的「跳水」）
const C_STARFALL := "ogn-029-298"      # 星落
const C_HERO := "sfd-029a-221"         # 雷克塞（挖机）
const C_UNDERTITAN := "sfd-175-221"    # 垓兽
const C_CAPTAIN := "rad-129-167"       # 崔法利队长（老奶奶 / 队长）
const C_NEWBIE := "ogn-012-298"        # 诺克萨斯新兵
const C_SHIMMER := "rad-014-167"       # 微光泳者（泳者）
const C_POSTER := "rad-116-167"        # 演出海报（海报）
const C_HARPOON := "ogn-242-298"       # 海兽钓钩（妖姬连招牌）

## 对手套牌里出现这些牌名 → 判定对局标签（笔记里的 vs xxx）。
## 冠军多数是英雄槽、不在主牌里，所以这里只收「会进主牌的招牌单位」；
## 认不出来就是 unknown，走通用打法。
const MATCHUP_KEYWORDS := {
	"rengar": ["雷恩加尔"],
	"irelia": ["艾瑞莉娅"],
	"akali": ["阿卡丽"],
	"kennen": ["凯南"],
	"riven": ["锐雯"],
	"kaisa": ["卡莎"],
	"azir": ["阿兹尔"],
	"lillia": ["莉莉娅"],
	"orianna": ["奥莉安娜"],
	"nasus": ["内瑟斯"],
	"yi": ["易"],
	"evelynn": ["伊芙琳"],
	"diana": ["黛安娜"],
	"leona": ["蕾欧娜"],
	"pyke": ["派克"],
	"ksante": ["奎桑提"],
	"jayce": ["杰斯"],
	"ezreal": ["伊泽瑞尔"],
	"zed": ["劫"],
	"vex": ["薇古丝"],
	"khazix": ["虚空来袭", "先打再问", "诱人仙灵", "鲁莽的发明家"],
}

## 反应型对局：对手留着费用就能用战斗技巧反打 → 开团门槛 +1。
const MATCHUP_REACTIVE := ["rengar", "akali", "irelia", "kennen", "khazix"]

## 解场型对局：对手靠法术清场 → 不要把所有单位堆在同一个战场。
const MATCHUP_CONTROL := ["kennen", "riven", "kaisa", "orianna", "ezreal"]


## 这套牌的特征牌：某一侧的主牌里出现 ≥2 张，才认为那一侧在打这套牌。
## （引擎只有一份传奇身份，但两侧卡组可以不同：玩家挖机 vs 对手刀锋舞者时，
##  策略层只能接管真正在打挖机的那一侧。）
const SIGNATURE := [C_CULL, C_STARFALL, C_UNDERTITAN, C_CAPTAIN, C_HERO,
	C_NEWBIE, C_SHIMMER]

# ---- 刀锋舞者（艾瑞莉娅）关键牌 ----
const I_ANGLE := "sfd-048-221"     # 天角牧者（移动抽牌）
const I_TIDE := "ogn-199-298"      # 控潮者（换位）
const I_BIRD := "ven-044-166"      # 星界灵鹭（大鸟，减费）
const I_TRAIN := "ogn-058-298"     # 训练有素
const I_DANCE := "sfd-196-221"     # 距破之舞
const I_GALE := "ogn-169-298"      # 罡风
const I_REPEL := "ogn-172-298"     # 责退
const I_NASHOR := "unl-238-219"    # 纳什男爵
const I_SPEEDBOOT := "sfd-133-221" # 轻灵之靴（游走鞋）
const I_SCUTTLE := "unl-053-219"   # 迅捷蟹（2 费 0[S]，进场抽 1）
const I_HOURGLASS := "ogn-077-298" # 中娅沙漏（待命装备，保命）
## 刀锋舞者英雄本体（同名英雄独立槽位）；AI 目前不主动从英雄槽打出，
## 但单位一旦在场上，移动评分要把它当核心，不送进打不过的团。
const I_HEROES := ["sfd-225-221", "sfd-225-star-221", "sfd-057-221",
	"sfd-057a-221", "sfd-141-221", "sfd-141a-221", "ven-174-166"]
const I_SIG := [I_ANGLE, I_TIDE, I_BIRD, I_TRAIN, I_DANCE, I_GALE, C_STARFALL]

## 卡组签名只作兜底：预构筑 OGN 自带控潮者+星落（2 张刀锋签名），
## 卡莎预构筑自带星落+诺克萨斯新兵（2 张挖机签名）——阈值必须高于 2，
## 否则普通卡组会被误判成刀锋/挖机。识别优先看传奇身份。
const SIG_MIN := 4

# ---- 皎月女神（黛安娜）关键牌 ----
const D_VEX := "unl-150a-219"      # 薇古丝：对手打出单位 → 眩晕
const D_COMET := "unl-080-219"     # 彗：移动抽 1 弃 1（弃装备回费 / 弃单位 +3[S]）
const D_MOONFALL := "unl-198-219"  # 月之降临：一处我方战场，敌方各 -2
const D_DRAKE := "rad-060-167"     # 苍穹腾蛟：8 费 8[S] 终结者

## 10 套现役卡组的通用档案参数（2026-11-23 扩展）。
## 每套档案只声明「起手怎么换 / 哪些牌早出晚出 / 哪些单位别送」，
## 具体的战力与分数纪律由通用移动评分统一处理，避免每套复制一份逻辑。
##   drop_cost           起手换掉费用 ≥ 此值的牌
##   drop_cards          指定起手换掉的牌
##   keep_cards          指定留手
##   keep_starfall       对局标签命中时保留星落
##   keep_all            完全保留起手（无极剑圣）
##   curve_early         前 3 回合低费牌加分
##   early / late_card   [{cid, until, bias}]：截止回合内的出牌偏置
##   protect             这些单位在必输团里不主动送
const PROFILE_DATA := {
	"irelia": {
		"drop_cost": 7, "drop_cards": [I_REPEL, I_NASHOR],
		"protect": [I_BIRD, "sfd-225-221"],
	},
	"reksai": {
		"drop_cost": 6, "drop_cards": [C_CULL],
		"keep_starfall": ["kaisa", "azir", "riven", "kennen"],
		"early": [{"cid": C_HERO, "until": 3, "bias": 0.6}],
		"late_card": [{"cid": C_UNDERTITAN, "until": 4, "bias": -0.4}],
		"protect": [C_HERO],
	},
	"yi": {
		"keep_all": true, "curve_early": true,
		"protect": ["unl-113-219", "unl-113a-219"],
	},
	"kaisa": {
		"drop_cost": 6, "drop_cards": ["sfd-080-221"],
		"early": [
			{"cid": "ogn-096-298", "until": 3, "bias": 0.20},
			{"cid": "ogn-012-298", "until": 4, "bias": 0.15},
		],
		"late_card": [{"cid": "rad-060-167", "until": 4, "bias": -0.25}],
		"protect": ["ogn-039-298"],
	},
	"sett": {
		"drop_cost": 6,
		"early": [
			{"cid": "ogn-132-298", "until": 4, "bias": 0.20},
			{"cid": "sfd-180-221", "until": 5, "bias": 0.25},
		],
		"protect": ["ogn-240-298", "sfd-180-221"],
	},
	"leblanc": {
		"drop_cost": 6,
		"early": [{"cid": C_HARPOON, "until": 5, "bias": 0.20}],
		"protect": ["unl-172-219", "unl-090-219"],
	},
	"nasus": {
		# 沙漠死神（狗头，2026-12-03 战报）：7+ 费单位/装备触发传奇回 2 符文；
		# 精灵女王/千尾/美味仙灵是主 payoff，巨神峰之巅再滚资源。
		"drop_cost": 8, "curve_early": true,
		"keep_cards": ["ogn-103-298", "unl-053-219", "unl-221-219",
			"unl-084-219", "ogn-116-298", "ogn-075-298",
			"ven-046-166", "ven-046a-166"],
		"early": [
			{"cid": "ogn-103-298", "until": 4, "bias": 0.20},   # 拉文布鲁姆学生
			{"cid": "unl-053-219", "until": 4, "bias": 0.15},   # 迅捷蟹
			{"cid": "unl-221-219", "until": 4, "bias": 0.10},   # 哀哀魄罗
			{"cid": "ogn-046-298", "until": 4, "bias": 0.10},   # 决斗架势
			{"cid": "unl-084-219", "until": 6, "bias": 0.08},   # 精灵女王 7 费
			{"cid": "ogn-116-298", "until": 6, "bias": 0.08},   # 千尾监视者 7 费
			{"cid": "ogn-075-298", "until": 6, "bias": 0.08},   # 美味仙灵 7 费
		],
		"protect": ["ven-046a-166", "ven-046-166",
			"unl-084-219", "ogn-116-298", "ogn-075-298"],
	},
	"riven": {
		"drop_cost": 6,
		"early": [
			{"cid": I_ANGLE, "until": 5, "bias": 0.25},
			{"cid": "rad-150-167", "until": 3, "bias": 0.20},
		],
		"late_card": [{"cid": "rad-150-167", "until": 4, "bias": -0.15}],
		"protect": ["rad-043a-167", "rad-043-167", "ven-044-166"],
	},
	"diana": {
		# 皎月女神（极高难度）：法术对决引擎 + 反应/换位；2026-12-03 战报。
		"drop_cost": 6, "curve_early": true,
		"keep_cards": ["unl-198-219", "unl-080-219", "unl-150a-219",
			"ogn-173-298", "ogn-095-298", "ogn-199-298", "ogn-104-298",
			"unl-055-219", "rad-060-167"],
		"early": [
			{"cid": "unl-198-219", "until": 5, "bias": 0.15},   # 月之降临
			{"cid": "unl-080-219", "until": 5, "bias": 0.15},   # 彗
			{"cid": "unl-150a-219", "until": 5, "bias": 0.15},  # 薇古丝（压制对手出单位）
			{"cid": "ogn-173-298", "until": 4, "bias": 0.10},   # 驭风而行
			{"cid": "ogn-095-298", "until": 4, "bias": 0.10},   # “敲”诈
			{"cid": "ogn-199-298", "until": 4, "bias": 0.10},   # 控潮者
		],
		"protect": ["unl-079a-219", "unl-079-219", "unl-080-219", "ogn-199-298"],
	},
	"renekton": {
		# 荒漠屠夫：炽烈/残暴低费铺场，靠新兵/追捕者抢前期节奏。
		"drop_cost": 6,
		"early": [
			{"cid": "ogn-012-298", "until": 4, "bias": 0.20},   # 诺克萨斯新兵
			{"cid": "rad-003-167", "until": 5, "bias": 0.15},   # 比港追捕者
		],
		"late_card": [{"cid": "rad-020-167", "until": 4, "bias": -0.15}],  # 莫德凯撒
		"protect": ["ven-019-166", "ven-092-166"],
	},
	"annie": {
		# 黑暗之女：卡莎/雷恩加尔/薇古丝/伊芙琳/派克中速铺场；传奇回合末唤醒 2 符文。
		"drop_cost": 6,
		"early": [
			{"cid": "ogn-012-298", "until": 4, "bias": 0.20},   # 诺克萨斯新兵
			{"cid": "unl-143-219", "until": 5, "bias": 0.15},   # 卡兹克
			{"cid": "unl-145-219", "until": 5, "bias": 0.10},   # 派克
		],
		"late_card": [{"cid": "ogn-185-298", "until": 5, "bias": -0.10}],  # 旅行商人
		"protect": ["unl-150-219", "unl-141-219", "unl-145-219"],
	},
	"fiora": {
		# 无双剑姬：把单位养到 5[S] 触发传奇；保护莫德凯撒/崔法利队长。
		# 2026-12-03 战报：起手便宜装备要铺；心眼刀别前期交。
		"drop_cost": 6,
		"keep_cards": ["rad-073-167", "unl-158-219", "sfd-206-221",
			"ogn-234-298"],
		"early": [
			{"cid": "ogn-136-298", "until": 4, "bias": 0.15},   # 竞技场新人
			{"cid": "ogn-132-298", "until": 4, "bias": 0.15},   # 大副
			{"cid": "unl-176-219", "until": 5, "bias": 0.10},   # 蔚
			{"cid": "rad-073-167", "until": 4, "bias": 0.15},   # 搜刮来的武器堆 1 费
			{"cid": "unl-158-219", "until": 4, "bias": 0.10},   # 牧人的传家宝 2 费
		],
		"protect": ["rad-129-167", "rad-137-167", "unl-120-219", "ogn-234-298"],
	},
	"khazix": {
		# 虚空掠夺者：低费单位 + 战斗技巧抢节奏，尽量在前中期拿分。
		"drop_cost": 7, "curve_early": true,
		"early": [
			{"cid": "unl-112-219", "until": 4, "bias": 0.20},   # 诱人仙灵 2/1
			{"cid": "rad-105-167", "until": 4, "bias": 0.15},   # 鲁莽的发明家 3/3
			{"cid": "unl-202-219", "until": 5, "bias": 0.20},   # 虚空来袭
			{"cid": "sfd-097-221", "until": 5, "bias": 0.15},   # 先打再问
			{"cid": "ogn-156-298", "until": 5, "bias": 0.10},   # 暗中破坏
		],
		"late_card": [
			{"cid": "unl-120-219", "until": 5, "bias": -0.15},  # 雷恩加尔 5/6
			{"cid": "ven-112-166", "until": 5, "bias": -0.10},  # 劫 4/4
		],
		"protect": ["unl-143-219", "unl-143a-219", "rad-105-167",
			"sfd-140-221", "unl-150-219"],
	},
	"rengar": {
		# 傲之追猎者：炽烈/混沌低费战斗节奏，2-3 费铺场 + 反应战斗技巧抢分。
		# 「堆叠」：把单位/增益集中到一个活跃单位再进攻（新兵/大副/暴走/先打再问/牛群）。
		"drop_cost": 6, "curve_early": true, "stack_units": true,
		"keep_cards": ["ogn-136-298", "unl-112-219", "ogn-132-298",
			"ogn-012-298", "sfd-097-221"],
		"drop_cards": ["sfd-021-221", "rad-081-167"],
		"early": [
			{"cid": "ogn-136-298", "until": 4, "bias": 0.20},
			{"cid": "unl-112-219", "until": 4, "bias": 0.15},   # 诱人仙灵 2/1
			{"cid": "unl-028-219", "until": 5, "bias": 0.15},   # 派克 3/2 待命
			{"cid": "ogn-012-298", "until": 4, "bias": 0.10},   # 诺克萨斯新兵
		],
		"late_card": [
			{"cid": "sfd-021-221", "until": 5, "bias": -0.15},  # 6 费大单位
			{"cid": "rad-081-167", "until": 5, "bias": -0.15},  # 6 费暗置
		],
		"protect": ["unl-114-219", "ogn-039-298", "unl-097-219"],
	},
	"ornn": {
		# 山隐之焰：装备/锻造体系，低费装备与铁匠滚雪球。
		# 2026-12-02 战报：勤务小队休眠 → 打装备唤醒 → 当回合进攻；单位装备也算装备。
		"drop_cost": 5, "curve_early": true,
		"keep_cards": ["sfd-046-221", "ven-031-166", "ogn-081-298",
			"unl-053-219", "ogn-091-298", "ven-058-166",
			"sfd-056-221", "unl-078-219",
			# 2026-12-03 战报：对炽烈+摧破（红橙）时，蓝绿箴言是起手就该留的
			# 换备牌——专注箴言（对炽烈 +4）与洞察箴言（对摧破 -5）。
			"ven-040-166", "ven-061-166"],
		"early": [
			{"cid": "sfd-046-221", "until": 4, "bias": 0.20},   # 精工技艺 1 费
			{"cid": "ven-031-166", "until": 4, "bias": 0.15},   # 精神锻炉！霞
			{"cid": "unl-053-219", "until": 4, "bias": 0.15},   # 迅捷蟹 2 费抽 1
			{"cid": "ogn-091-298", "until": 5, "bias": 0.15},   # 竞技场勤务小队
			{"cid": "ogn-081-298", "until": 4, "bias": 0.10},   # 专注之印（0 费符能源）
			{"cid": "ven-058-166", "until": 5, "bias": 0.12},   # 散装机械魄罗（单位装备）
			{"cid": "sfd-056-221", "until": 6, "bias": 0.08},   # 斯特拉克的挑战护手
			{"cid": "unl-078-219", "until": 5, "bias": 0.08},   # 精灵提灯
		],
		"protect": ["ogn-091-298", "ven-058-166", "rad-042-167", "unl-053-219"],
	},
	"lillia": {
		# 含羞蓓蕾：低费法术/换位节奏，靠梦游者与法术增益滚雪球。
		# 2026-12-03 战报：3[S] 精灵铺两路 + 精灵提灯/传奇 [T]，巨神峰/权能之座滚资源。
		"drop_cost": 6, "curve_early": true,
		"keep_cards": ["ogn-103-298", "unl-083-219", "ogn-095-298",
			"ogn-093-298", "ogn-058-298", "unl-078-219",
			"rad-032-167", "ogn-043-298"],
		"drop_cards": ["unl-069-219", "ven-037-166"],
		"early": [
			{"cid": "ogn-103-298", "until": 4, "bias": 0.20},   # 拉文布鲁姆学生 2 费
			{"cid": "unl-083-219", "until": 5, "bias": 0.15},   # 梦游者的幻影
			{"cid": "ogn-095-298", "until": 4, "bias": 0.10},   # 1 费减益
			{"cid": "ogn-093-298", "until": 4, "bias": 0.10},   # 2 费反应
			{"cid": "unl-078-219", "until": 5, "bias": 0.15},   # 精灵提灯 2 费 3[S] 精灵
			{"cid": "rad-032-167", "until": 4, "bias": 0.10},   # 战前仪式
			{"cid": "ogn-043-298", "until": 4, "bias": 0.10},   # 魅惑妖术
		],
		"late_card": [
			{"cid": "unl-069-219", "until": 5, "bias": -0.15},  # 5 费
			{"cid": "ven-037-166", "until": 4, "bias": -0.10},  # 4 费
		],
		"protect": ["unl-221-219", "ogn-103-298", "unl-082a-219", "unl-078-219"],
	},
	"azir": {
		# 沙漠皇帝：每回合「一件武装 → 传奇 [T] 召黄沙士兵 + 百炼」的节奏，
		# 不要把手里装备一口气铺光（会抢掉下回合点亮 [T] 的那件）。
		# 前期留 6 费「沙兵现身」作为 payoff；装备只铺到点亮 [T] 所需的 1 件。
		# 单位/法术出牌会为「武装 + [1]」预留法力（BattleSim._ai_azir_combo_reserve）。
		"drop_cost": 6, "curve_early": true,
		"keep_cards": ["sfd-033-221", "sfd-153-221", "unl-039-219",
			"sfd-154-221", "ven-135-166", "sfd-161-221",
			"sfd-042-221", "rad-032-167", "ogn-058-298"],
		"early": [
			{"cid": "sfd-033-221", "until": 4, "bias": 0.20},   # 多兰之盾 1 费
			{"cid": "sfd-153-221", "until": 4, "bias": 0.15},   # 先锋之眼 1 费
			{"cid": "unl-039-219", "until": 4, "bias": 0.15},   # 灵魂之剑 1 费
			{"cid": "sfd-154-221", "until": 5, "bias": 0.15},   # 护驾 3 费待命
			{"cid": "sfd-042-221", "until": 4, "bias": 0.15},   # 残暴之力 2 费
			{"cid": "sfd-161-221", "until": 5, "bias": 0.12},   # 暴风大剑 4 费
			{"cid": "rad-032-167", "until": 4, "bias": 0.10},   # 战前仪式
			{"cid": "ogn-058-298", "until": 4, "bias": 0.10},   # 训练有素
		],
		"late_card": [
			{"cid": "sfd-198-221", "until": 5, "bias": -0.15},  # 沙兵现身 6 费
		],
		"protect": ["sfd-198-221", "unl-176-219", "ven-135-166"],
	},
	"evelynn": {
		# 痛苦之拥：待命/伏击中速，靠暗巷守护者、伊芙琳和低费战斗牌抢节奏。
		"drop_cost": 6, "curve_early": true,
		"keep_cards": ["rad-103-167", "unl-141-219", "sfd-139-221",
			"rad-070-167", "rad-105-167"],
		"early": [
			{"cid": "rad-103-167", "until": 4, "bias": 0.20},   # 暗巷守护者 3 费
			{"cid": "unl-141-219", "until": 5, "bias": 0.20},   # 伊芙琳 2 费
			{"cid": "sfd-139-221", "until": 4, "bias": 0.15},   # 夜之锋刃 3 费
			{"cid": "rad-070-167", "until": 5, "bias": 0.15},   # 先打再跟 3 费
			{"cid": "rad-105-167", "until": 5, "bias": 0.10},   # 鲁莽的发明家 3 费
		],
		"late_card": [
			{"cid": "sfd-105-221", "until": 5, "bias": -0.15},  # 沙墟啸匪 6 费
			{"cid": "unl-120-219", "until": 4, "bias": -0.10},  # 雷恩加尔 5 费
		],
		"drop_cards": ["ogn-156-298"],
		"protect": ["sfd-140-221", "unl-150-219", "unl-141-219"],
	},
	"vex": {
		# 愁云使者：反应/弹回控制，靠迅捷蟹和星界灵鹭过渡，男爵/卡洛克斯收尾。
		"drop_cost": 6, "curve_early": true,
		"keep_cards": ["unl-053-219", "ogn-169-298", "unl-131-219",
			"ogn-058-298", "ven-044-166"],
		"early": [
			{"cid": "unl-053-219", "until": 4, "bias": 0.20},   # 迅捷蟹 2 费抽 1
			{"cid": "ogn-169-298", "until": 4, "bias": 0.15},   # 罡风 1 费
			{"cid": "ogn-058-298", "until": 5, "bias": 0.10},   # 训练有素 2 费
			{"cid": "unl-131-219", "until": 5, "bias": 0.10},   # 遗弃 2 费反制
		],
		"late_card": [
			{"cid": "ven-114-166", "until": 5, "bias": -0.10},  # 卡洛克斯 6 费
			{"cid": "unl-147-219", "until": 6, "bias": -0.10},  # 纳什男爵 10 费
		],
		"protect": ["ven-044-166", "ven-114-166", "unl-147-219"],
	},
}

static func _side_legend_label(sim: Variant, s: int) -> String:
	var nm := ""
	if s == 1 and String(sim.custom_opp_legend) != "":
		nm = String(sim.custom_opp_legend)
	if nm == "" and sim.legend_name_side is Array and s >= 0 \
			and s < (sim.legend_name_side as Array).size():
		nm = String((sim.legend_name_side as Array)[s])
	# 旧脚本 / 测试只设了 sim.legend（两侧共用同一卡池身份）时兜底。
	if nm == "" and sim.legend is Dictionary:
		nm = String((sim.legend as Dictionary).get("name", ""))
	return label_for_name(nm)

static func profile_for(sim: Variant, s: int) -> String:
	# BattleSim 内有整局缓存：profile_for 会扫主牌签名，移动评分对每个候选都调用。
	if sim != null and sim.has_method("deckai_profile"):
		return String(sim.deckai_profile(s))
	return profile_for_uncached(sim, s)


## 该侧是否采用「单位/增益堆叠到一个活跃单位再进攻」的打法（雷恩加尔）。
static func stack_units(sim: Variant, s: int) -> bool:
	var p := profile_for(sim, s)
	if p == "":
		return false
	return bool((PROFILE_DATA.get(p, {}) as Dictionary).get("stack_units", false))


## 不缓存版本：传奇身份 → 主牌签名兜底。
static func profile_for_uncached(sim: Variant, s: int) -> String:
	# 1) 传奇身份最可靠：刀锋舞者 = 刀妹，虚空遁地兽 = 挖机。
	var by_legend := _side_legend_label(sim, s)
	if PROFILE_DATA.has(by_legend):
		return by_legend
	# 传奇身份已识别但没有专属档案（如卡莎/妖姬）→ 走通用 AI。
	# 不能继续落到「主牌签名」兜底：导入卡莎卡组含 ≥4 张挖机签名牌，
	# 会被误判成挖机、套用完全不对的策略。
	if by_legend != "":
		return ""
	# 2) 兜底扫主牌签名：至少 4 张才算，避开预构筑的 1–2 张通用牌重叠。
	var deck: Array = []
	if s == 0:
		deck = sim.custom_player_deck if not sim.custom_player_deck.is_empty() else sim.deck_template
	else:
		deck = sim.custom_opp_deck if not sim.custom_opp_deck.is_empty() else sim.deck_template
	var reksai := 0
	var irelia := 0
	for cid in deck:
		var c := String(cid)
		if (SIGNATURE as Array).has(c):
			reksai += 1
		if (I_SIG as Array).has(c):
			irelia += 1
	if reksai >= SIG_MIN:
		return "reksai"
	if irelia >= SIG_MIN:
		return "irelia"
	return ""


## 本局该用哪套策略；空串 = 走通用 AI。
static func kind_of(sim: Variant) -> String:
	if sim == null:
		return ""
	var lg: Dictionary = sim.legend if sim.legend is Dictionary else {}
	var lid := String(lg.get("id", ""))
	if lid == "sfd-243-221":
		return KIND_REKSAI
	if String(lg.get("name", "")) == "虚空遁地兽":
		return KIND_REKSAI
	if String(sim.legend_effect) == "legend_sfd_243_221":
		return KIND_REKSAI
	return ""


## 某一侧是否真的在打这套牌（用于接管 plan_action / auto_mulligan）。
static func enabled_for(sim: Variant, s: int) -> bool:
	# 2026-11-26：标准档（easy key）= 完整启发式，卡组档案也启用（旧行为是不走档案）。
	return profile_for(sim, s) != ""


## 传奇身份 → 对局标签（英文冠军名优先，其次中文称号）。
const LEGEND_TAGS := {
	"reksai": "reksai", "rek'sai": "reksai", "虚空遁地兽": "reksai",
	"irelia": "irelia", "刀锋舞者": "irelia",
	"sett": "sett", "腕豪": "sett", "瑟提": "sett",
	"kennen": "kennen", "狂暴之心": "kennen",
	"riven": "riven", "放逐之刃": "riven",
	"akali": "akali", "离群之刺": "akali",
	"kaisa": "kaisa", "kai'sa": "kaisa", "虚空之女": "kaisa",
	"azir": "azir", "沙漠皇帝": "azir",
	"annie": "annie", "黑暗之女": "annie",
	"fiora": "fiora", "无双剑姬": "fiora",
	"lillia": "lillia", "含羞蓓蕾": "lillia",
	"orianna": "orianna", "奥莉安娜": "orianna", "发条魔灵": "orianna",
	"rengar": "rengar", "傲之追猎者": "rengar",
	"ornn": "ornn", "山隐之焰": "ornn",
	"nasus": "nasus", "沙漠死神": "nasus",
	"master yi": "yi", "yi": "yi", "无极剑圣": "yi", "无极宗师": "yi",
	"evelynn": "evelynn", "痛苦之拥": "evelynn",
	"diana": "diana", "皎月女神": "diana",
	"leona": "leona", "曙光女神": "leona",
	"pyke": "pyke", "血港鬼影": "pyke",
	"ksante": "ksante", "k'sante": "ksante", "亏桑提": "ksante", "奎桑提": "ksante",
	"纳祖芒荣耀": "ksante",
	"jayce": "jayce", "未来守护者": "jayce",
	"ezreal": "ezreal", "探险家": "ezreal",
	"zed": "zed", "影流之主": "zed",
	"vex": "vex", "愁云使者": "vex",
	"leblanc": "leblanc", "le blanc": "leblanc", "诡术妖姬": "leblanc",
	"khazix": "khazix", "kha'zix": "khazix", "虚空掠夺者": "khazix",
	"卡兹克": "khazix", "kha'zix, voidreaver": "khazix",
	"renekton": "renekton", "荒漠屠夫": "renekton", "雷克顿": "renekton",
	"mordekaiser": "mordekaiser", "铁铠冥魂": "mordekaiser",
	"iron revenant": "mordekaiser",
}


static func label_for_name(nm: String) -> String:
	var k := nm.strip_edges().to_lower()
	if k == "":
		return ""
	if LEGEND_TAGS.has(k):
		return String(LEGEND_TAGS[k])
	return ""


static func label_for_legend(lg: Dictionary) -> String:
	if lg.is_empty():
		return ""
	for t in (lg.get("tags", []) as Array):
		var hit := label_for_name(String(t))
		if hit != "":
			return hit
	return label_for_name(String(lg.get("name", "")))


## 对手（1-s）登记的主牌表：自建/导入的卡组才有，卡池预构筑为空。
static func _opp_deck(sim: Variant, s: int) -> Array:
	if s == 1:
		return sim.custom_player_deck
	return sim.custom_opp_deck


## 按对手牌表推断对局标签；认不出返回 "unknown"。
## 牌表整局不变，按 sim 实例缓存，避免移动候选逐个重扫（评分循环里会调用几百次）。
static var _mu_cache: Dictionary = {}

static func matchup_of(sim: Variant, s: int) -> String:
	var key := "%d_%d" % [sim.get_instance_id(), s]
	if _mu_cache.has(key):
		return String(_mu_cache[key])
	var res := _matchup_scan(sim, s)
	_mu_cache[key] = res
	if _mu_cache.size() > 256:
		_mu_cache.clear()
	return res


static func _matchup_scan(sim: Variant, s: int) -> String:
	# 1) 对手传奇身份：side 0 看 AI 对手卡组记录的传奇名，side 1 看玩家传奇。
	var by_legend := ""
	if s == 0:
		by_legend = label_for_name(String(sim.custom_opp_legend))
	else:
		by_legend = label_for_legend(sim.legend if sim.legend is Dictionary else {})
	if by_legend != "":
		return by_legend

	# 2) 兜底：扫对手主牌里的招牌单位。
	var deck: Array = _opp_deck(sim, s)
	if deck.is_empty():
		return "unknown"
	var seen := {}
	for cid in deck:
		var id := String(cid)
		if seen.has(id):
			continue
		seen[id] = true
		var cd: Dictionary = sim.cards.get(id, {})
		var nm := String(cd.get("name", ""))
		if nm == "":
			continue
		for label in MATCHUP_KEYWORDS:
			if (MATCHUP_KEYWORDS[label] as Array).has(nm):
				return label
	return "unknown"


## 起手调度：返回要放到牌库底的手牌下标（最多 2 张）。
## 10 套档案共用同一套规则，只读 PROFILE_DATA：
##   keep_all / drop_cost / drop_cards / keep_cards / keep_starfall。
static func mulligan_indices(sim: Variant, s: int) -> Array:
	var prof := profile_for(sim, s)
	if prof == "":
		return []
	var pd: Dictionary = PROFILE_DATA.get(prof, {})
	if bool(pd.get("keep_all", false)):
		return []
	var hand: Array = sim.ps[s]["hand"]
	var drop_cost := int(pd.get("drop_cost", 6))
	var drop_cards: Array = pd.get("drop_cards", [])
	var keep_cards: Array = pd.get("keep_cards", [])
	var keep_starfall: Array = pd.get("keep_starfall", [])
	var mu := matchup_of(sim, s)
	# 2026-11-26 曲线调度：先手首回合只有 2 符文 → 找 ≤2；后手有 3 → 找 ≤3。
	# 若英雄本身在首回合就能拍（如皎月/莉莉娅 3 费英雄，后手 T1 有 3 符文），
	# 英雄就是首回合动作，不必硬找低费怪，只丢最贵的一张。
	var on_play := int(sim.get("first_side")) == s
	var target := 2 if on_play else 3
	var hero_ready := false
	if sim.has_method("hero_for_side"):
		var hs: Dictionary = sim.hero_for_side(s)
		var hcid := String(hs.get("id", ""))
		if hcid != "":
			var hcost := int((sim.cards.get(hcid, {}) as Dictionary).get("energy", 99))
			hero_ready = hcost <= target
	var early_n := 0
	var cands: Array = []
	for i in range(hand.size()):
		var cid := String(hand[i])
		if (keep_cards as Array).has(cid):
			continue
		if cid == C_STARFALL and (keep_starfall as Array).has(mu):
			continue
		if cid == C_CULL and (keep_starfall as Array).has(mu):
			continue
		var cost := int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0))
		# drop_cards 是构筑层面的「这局没用/备牌换出位」→ 即使低费也硬丢。
		if (drop_cards as Array).has(cid):
			cands.append({"i": i, "cost": cost, "hard": true})
			continue
		if cost <= target:
			early_n += 1
			continue
		cands.append({"i": i, "cost": cost, "hard": cost >= drop_cost})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["hard"]) != bool(b["hard"]):
			return bool(a["hard"])
		return int(a["cost"]) > int(b["cost"]))
	var hard_n := 0
	for c in cands:
		if bool((c as Dictionary)["hard"]):
			hard_n += 1
	var max_drop := 2
	if hero_ready:
		max_drop = 1
	elif early_n == 0:
		max_drop = 3   # 手里没有首回合动作 → 尽量换到一张
	# 硬丢（drop_cards / 费用 ≥ drop_cost）不受曲线保守上限限制。
	max_drop = maxi(max_drop, hard_n)
	var out: Array = []
	for c in cands:
		if out.size() >= max_drop:
			break
		out.append(int((c as Dictionary)["i"]))
	return out


# ---- 备牌（笔记里的换备表） ----
const SB_ASHE := "unl-169-219"      # 艾希
const SB_MORDE := "rad-137-167"     # 莫德凯撒（铁男）
const SB_RAGE := "ven-015-166"      # 暴怒箴言（红真言）
const SB_BRITTLE := "ven-003-166"   # 极寒脆化（拆装备）
const SB_UNITY := "ven-131-166"     # 团结箴言（黄真言）
const SB_FOCUS := "ven-040-166"     # 专注箴言（对炽烈敌方 +4）
const SB_INSIGHT := "ven-061-166"   # 洞察箴言（对摧破敌方 -5）


## 对局 → 换备（in/out 一一对应，同数量互换）。只在备牌区真有这张牌时才生效。
static func sideboard_plan(sim: Variant, s: int) -> Dictionary:
	var mu := matchup_of(sim, s)
	var my_lid := String((sim.legend as Dictionary).get("id", "")) if s == 0 else String(sim.custom_opp_legend_id)
	# 刀锋舞者 vs 诡术妖姬：备牌全换弹回，砍掉慢牌（用户口径：这是大优对局）。
	if mu == "leblanc" and my_lid in ["sfd-195a-221", "sfd-195-221", "sfd-246-221"]:
		return {"in": ["ogn-169-298", "unl-128-219", "ogn-172-298", "rad-041-167"],
			"out": ["unl-053-219", "unl-053-219", "unl-221-219", "ogn-199-298"]}
	# 山隐之焰 vs 傲之追猎者（2026-12-03 维护者实战换备，种子 1796337084390）：
	# 上 专注箴言×1 + 洞察箴言×2；下 极速反制 / 霞阵 / 指令：攻击。
	# 保留魅惑妖术、蔑视的整套，不拆核心互动牌——比「同卡型优先换多余副本」更准。
	if mu == "rengar" and my_lid == "sfd-189-221":
		return {"in": [SB_FOCUS, SB_INSIGHT, SB_INSIGHT],
			"out": ["sfd-045-221", "ven-031-166", "rad-033-167"]}
	# 皎月 vs 无极剑圣（2026-12-04 维护者战报，种子 1796083371084）：
	# 上 月之降临×1 + 洞察箴言×2；下 遗弃×3（反制对剑圣的铺场收益低）。
	if mu == "yi" and my_lid in ["unl-234-219", "unl-234a-219", "unl-234s-219"]:
		return {"in": ["unl-198-219", SB_INSIGHT, SB_INSIGHT],
			"out": ["unl-131-219", "unl-131-219", "unl-131-219"]}
	var in_ids: Array = []
	var out_ids: Array = []
	match mu:
		"akali":
			# 笔记：「上 2 红真言 2 铁男 1 拆装备」「下 2 星落 2 狮子狗」。
			in_ids = [SB_RAGE, SB_RAGE, SB_MORDE, SB_MORDE, SB_BRITTLE]
			out_ids = [C_STARFALL, C_STARFALL, "sfd-025-221", "sfd-025-221", C_CULL]
		"riven":
			# 笔记：同阿卡丽的 5 张；「下掉所有加攻」——先砍自伤/低收益牌。
			in_ids = [SB_RAGE, SB_RAGE, SB_MORDE, SB_MORDE, SB_BRITTLE]
			out_ids = [C_CULL, C_CULL, "sfd-022-221", "unl-021-219", C_POSTER]
		"kennen":
			# 笔记：「换备别上拆」「有那卡位宁可上艾希」。
			in_ids = [SB_ASHE, SB_ASHE]
			out_ids = [C_CULL, C_CULL]
		"kaisa":
			# 笔记：「g1 起手留牌跳水一定要滚蛋」；备牌局上艾希处理大怪。
			in_ids = [SB_ASHE, SB_ASHE, SB_ASHE]
			out_ids = [C_CULL, C_CULL, C_CULL]
		"irelia":
			# 笔记：「泳者要全下」「上艾希去丢大鸟」。
			in_ids = [SB_ASHE, SB_ASHE]
			out_ids = [C_SHIMMER, C_SHIMMER]
		"nasus":
			# 笔记：「星落其实没用换备要下」「上艾希/箴言/拆装备」。
			in_ids = [SB_ASHE, SB_ASHE, SB_UNITY, SB_UNITY, SB_BRITTLE]
			out_ids = [C_STARFALL, C_STARFALL, C_STARFALL, C_CULL, C_CULL]
		"lillia":
			# 笔记：「下跳水 上艾希和拆」。
			in_ids = [SB_ASHE, SB_ASHE, SB_BRITTLE]
			out_ids = [C_CULL, C_CULL, C_POSTER]
		"evelynn", "diana":
			# 笔记：「就上俩箴言」。
			in_ids = [SB_UNITY, SB_UNITY]
			out_ids = [C_CULL, C_CULL]
		"orianna":
			# 笔记：「备牌可以上黄铁男就炸这个球」。
			in_ids = [SB_MORDE, SB_MORDE]
			out_ids = [C_CULL, C_CULL]
		"rengar":
			# 笔记：有资源场的局「备牌只上铁男」。
			in_ids = [SB_MORDE, SB_MORDE]
			out_ids = [C_CULL, C_CULL]
		_:
			return {}
	return {"in": in_ids, "out": out_ids}


## 通用换备（没有攻略表时）：保守换 2–4 张，主牌张数不变。
## 按备牌顺序取牌，为每张备牌找一张主牌里「同卡型、费用最接近」的可替换牌；
## 优先换出多余副本（同名第 2/3 张），尽量不破坏费用曲线。
static func generic_sideboard_plan(sim: Variant, s: int, deck: Array,
		sideboard: Array) -> Dictionary:
	var in_ids: Array = []
	var out_ids: Array = []
	var used: Dictionary = {}
	var want: int = mini(4, mini(sideboard.size(), deck.size()))
	var opp_domains := _opp_domains(sim, s)
	# 领域克制的备牌先换：箴言这类「只对某领域敌方生效」的牌，命中对手领域时
	# 是该对局的真换备牌（2026-12-03 奥恩 vs 傲之追猎者：专注/洞察箴言）。
	# 旧逻辑按备牌顺序取前 3 张，奥恩备牌前 3 是斩剑浪客/见习工程师，箴言永远轮不到。
	var ordered: Array = []
	for ci in range(sideboard.size()):
		var cin_v := String(sideboard[ci])
		if deck.has(cin_v):
			continue          # 已在主牌，再换入一张没有意义
		# 领域限定牌（箴言等）对手没有对应领域 → 换进来是废牌，跳过。
		if not _side_card_fits_opp(sim, s, cin_v, opp_domains):
			continue
		ordered.append({"cid": cin_v, "i": ci,
			"hate": _enemy_domain_of_card(sim, cin_v) != ""})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["hate"]) != bool(b["hate"]):
			return bool(a["hate"])
		return int(a["i"]) < int(b["i"]))
	for item_v in ordered:
		if in_ids.size() >= want:
			break
		var cin := String((item_v as Dictionary)["cid"])
		var nc: Dictionary = sim.cards.get(cin, {}) as Dictionary
		if nc.is_empty():
			continue
		var ntype := _side_card_type(nc)
		var best_i := -1
		var best_key := -1000000
		for i in range(deck.size()):
			if used.has(i):
				continue
			var cout := String(deck[i])
			var cc: Dictionary = sim.cards.get(cout, {}) as Dictionary
			if cc.is_empty() or _side_card_type(cc) != ntype:
				continue
			var dup := 0
			for j in range(deck.size()):
				if String(deck[j]) == cout:
					dup += 1
			var key: int = dup * 1000 \
				- absi(int(cc.get("energy", 0)) - int(nc.get("energy", 0)))
			if key > best_key:
				best_key = key
				best_i = i
		if best_i < 0:
			continue
		used[best_i] = true
		in_ids.append(cin)
		out_ids.append(String(deck[best_i]))
	return {"in": in_ids, "out": out_ids}


static func _side_card_type(c: Dictionary) -> String:
	var t := String(c.get("card_type", ""))
	if t != "":
		return t
	var ts: Array = c.get("types", []) as Array
	if not ts.is_empty():
		return String(ts[0])
	return ""


# ---- 换备的领域适配（2026-12-02） ----
# 领域限定类法术（箴言等）只对「敌方具有某领域的目标」生效：洞察箴言 ven-061-166
# 需要 body（摧破/橙）敌方单位。对手若是奥恩蓝绿（calm+mind，无 body），换进来就是
# 废牌。旧逻辑按备牌顺序/固定攻略表换入，不看对手领域 → 卡莎备牌前 3 张洞察箴言
# 无脑换上。这里统一在做换备计划时按对手牌表领域过滤，尤其箴言卡牌。

## 该牌作为「敌方领域限定」时需要的领域；空字符串 = 无领域限定。
## 识别 eff_of(cid).ops 里带 domain 且面向敌方的 op：
##   debuff_s / damage（scope=enemy）、destroy_domain、bounce_group、enemy_hand_recycle_calm。
static func _enemy_domain_of_card(sim: Variant, cid: String) -> String:
	var eff: Dictionary = sim.eff_of(cid)
	for op_v in (eff.get("ops", []) as Array):
		if not (op_v is Dictionary):
			continue
		var op: Dictionary = op_v
		var opname := String(op.get("op", ""))
		# 专注箴言：友方 +4，但只在「与炽烈敌方单位战斗 / 被炽烈法术选中」时生效。
		# 卡面用 ven040_target 单独标这个限定；不识别的话换备会把它当无领域牌，
		# 对纯翠意/灵光对手也换进来（2026-12-03 维护者：蓝绿箴言按对手红橙适配）。
		if opname in ["buff_s", "buff_unit_s"] \
				and bool(op.get("ven040_target", false)):
			return "fury"
		var dom := String(op.get("domain", ""))
		if dom == "" or dom == "colorless":
			continue
		var gated := opname in ["debuff_s", "damage"] \
			and String(op.get("scope", "")) == "enemy"
		gated = gated or opname in ["destroy_domain", "bounce_group",
			"enemy_hand_recycle_calm"]
		if gated:
			return dom
	return ""


## 对手（1-s）登记牌表里出现的领域集合。对手自建/导入牌表优先；
## 拿不到时退回传奇卡的 domains（custom_opp_legend_id / 玩家 side 的 legend）。
static func _opp_domains(sim: Variant, s: int) -> Dictionary:
	var doms: Dictionary = {}
	var deck: Array = _opp_deck(sim, s)
	for cid in deck:
		var c: Dictionary = sim.cards.get(String(cid), {}) as Dictionary
		for d in (c.get("domains", []) as Array):
			var k := String(d)
			if k != "" and k != "colorless":
				doms[k] = true
	if doms.is_empty():
		var lid := ""
		if s == 1:
			lid = String(sim.custom_opp_legend_id)
		elif sim.legend is Dictionary:
			lid = String((sim.legend as Dictionary).get("id", ""))
		if lid != "":
			var lc: Dictionary = sim.cards.get(lid, {}) as Dictionary
			for d in (lc.get("domains", []) as Array):
				var k := String(d)
				if k != "" and k != "colorless":
					doms[k] = true
	return doms


## 换入牌是否对手适配：领域限定牌要求对手牌表里有该领域。
static func _side_card_fits_opp(sim: Variant, s: int, cid: String,
		opp_domains: Dictionary) -> bool:
	var dom := _enemy_domain_of_card(sim, cid)
	if dom == "":
		return true
	return bool(opp_domains.get(dom, false))


## 过滤一组 swaps 里领域不适配的换入项（保留 [[in,out],...] 结构）。
static func _domain_filter_swaps(sim: Variant, s: int, swaps: Array,
		opp_domains: Dictionary) -> Array:
	var out: Array = []
	for sw_v in swaps:
		var sw: Array = sw_v as Array
		if sw.is_empty():
			continue
		if _side_card_fits_opp(sim, s, String(sw[0]), opp_domains):
			out.append(sw)
	return out


## 备牌待决的候选计划（训练/推理共用，最多 32 个）：
##   0 = 老师计划（攻略表优先，缺牌/无表走通用规则）
##   1 = 不换备
##   其后 = 每张备牌 × 该备牌的最佳换出位（单张变体）
## 动作带 swaps=[[in,out],...] 与首个换入牌 "in"（供动作特征编码）。
static func sideboard_plan_actions(sim: Variant, s: int, deck: Array,
		pool: Array) -> Array:
	var plans: Array = []
	var seen := {}
	var opp_domains := _opp_domains(sim, s)
	var teacher: Array = _valid_plan_swaps(sideboard_plan(sim, s), deck, pool)
	teacher = _domain_filter_swaps(sim, s, teacher, opp_domains)
	if teacher.is_empty():
		teacher = _valid_plan_swaps(generic_sideboard_plan(sim, s, deck, pool), deck, pool)
		teacher = _domain_filter_swaps(sim, s, teacher, opp_domains)
	if not teacher.is_empty():
		seen[_swap_key(teacher)] = true
		plans.append(teacher)
	seen[""] = true
	plans.append([])
	var pool_seen := {}
	for cin_v in pool:
		var cin := String(cin_v)
		if cin == "" or pool_seen.has(cin):
			continue
		pool_seen[cin] = true
		if deck.has(cin):
			continue
		# 领域限定牌对手没有对应领域 → 不列为候选换入（尤其箴言）。
		if not _side_card_fits_opp(sim, s, cin, opp_domains):
			continue
		var ci := _side_best_cut(sim, deck, cin, {})
		if ci < 0:
			continue
		var single := [[cin, String(deck[ci])]]
		var key := _swap_key(single)
		if seen.has(key):
			continue
		seen[key] = true
		plans.append(single)
		if plans.size() >= 32:
			break
	var out: Array = []
	for i in range(plans.size()):
		var pl: Array = plans[i]
		var act := {"type": "sideboard_plan", "i": i, "swaps": pl}
		if not pl.is_empty():
			act["in"] = String((pl[0] as Array)[0])
		out.append(act)
	return out


static func _swap_key(swaps: Array) -> String:
	var a: Array = []
	var b: Array = []
	for sw_v in swaps:
		var sw: Array = sw_v as Array
		a.append(String(sw[0]))
		b.append(String(sw[1]))
	a.sort()
	b.sort()
	return "|".join(a) + "::" + "|".join(b)


## 校验老师计划的 in/out 是否都能在备牌区/主牌里落地；返回实际可执行的 swaps。
static func _valid_plan_swaps(plan: Dictionary, deck: Array, pool: Array) -> Array:
	var ins: Array = plan.get("in", [])
	var outs: Array = plan.get("out", [])
	var pool_left: Array = pool.duplicate()
	var used_deck := {}
	var swaps: Array = []
	for i in range(mini(ins.size(), outs.size())):
		var cin := String(ins[i])
		var cout := String(outs[i])
		var pi := pool_left.find(cin)
		if pi < 0:
			continue
		var di := -1
		for j in range(deck.size()):
			if used_deck.has(j):
				continue
			if String(deck[j]) == cout:
				di = j
				break
		if di < 0:
			continue
		used_deck[di] = true
		pool_left.remove_at(pi)
		swaps.append([cin, cout])
	return swaps


## 单张备牌的最佳换出位：同卡型、优先换出多余副本、费用最接近。
static func _side_best_cut(sim: Variant, deck: Array, cin: String,
		used: Dictionary) -> int:
	var nc: Dictionary = sim.cards.get(cin, {}) as Dictionary
	if nc.is_empty():
		return -1
	var ntype := _side_card_type(nc)
	var best_i := -1
	var best_key := -1000000
	for i in range(deck.size()):
		if used.has(i):
			continue
		var cout := String(deck[i])
		var cc: Dictionary = sim.cards.get(cout, {}) as Dictionary
		if cc.is_empty() or _side_card_type(cc) != ntype:
			continue
		var dup := 0
		for j in range(deck.size()):
			if String(deck[j]) == cout:
				dup += 1
		var key: int = dup * 1000 \
			- absi(int(cc.get("energy", 0)) - int(nc.get("energy", 0)))
		if key > best_key:
			best_key = key
			best_i = i
	return best_i


## 把换备计划落到主牌列表：逐条一一互换，任何一步不成立就跳过该条。
## 攻略表优先；没有攻略表（或表里的牌不在备牌区）时走通用规则。
static func apply_sideboard(sim: Variant, s: int, deck: Array, sideboard: Array) -> Array:
	var out: Array = deck.duplicate()
	if sideboard.is_empty() or deck.is_empty():
		return out
	var plan := sideboard_plan(sim, s)
	# 攻略表可能命中对局标签、但这套牌的备牌区里没有表上的牌（例如皎月 AI
	# 对上同样的 diana 标签时没有「团结箴言」）→ 视为无表，走通用规则。
	var has_plan_card := false
	for cin in (plan.get("in", []) as Array):
		if sideboard.has(String(cin)):
			has_plan_card = true
			break
	if not has_plan_card:
		plan = generic_sideboard_plan(sim, s, deck, sideboard)
	if plan.is_empty():
		return out
	var ins: Array = plan["in"]
	var outs: Array = plan["out"]
	var opp_domains := _opp_domains(sim, s)
	for i in range(mini(ins.size(), outs.size())):
		var cin := String(ins[i])
		var cout := String(outs[i])
		if not sideboard.has(cin):
			continue
		# 攻略表里的领域限定牌（如 nasus 上团结箴言）遇到无对应领域的对手
		# 同样是废牌 → 跳过，不消耗换出位。
		if not _side_card_fits_opp(sim, s, cin, opp_domains):
			continue
		var k := out.find(cout)
		if k < 0:
			continue
		out.remove_at(k)
		out.append(cin)
	return out


## 单位出牌偏置：加到「战力/费用」比值上。
static func play_bias(sim: Variant, s: int, cid: String) -> float:
	if profile_for(sim, s) == "irelia":
		# 天角早点站场（每回合移动抽牌）；大鸟 7 费回合优先；控潮/待命单位前置。
		# 大鸟减费生效时：优先把减费花出去（任何可打出的牌都抬一点）。
		var disc: Variant = sim.next_card_discount[s] if s < (sim.next_card_discount as Array).size() else {}
		if sim.can_play_for(s, cid) and disc is Dictionary and not (disc as Dictionary).is_empty():
			return 0.5
		var t := int(sim.own_turn_number(s))
		if cid == I_SCUTTLE:
			# 战报：T1 迅捷蟹、T2 立刻移到空战场拿首分。
			# 0[S] 不参与战斗，过了前两回合就只是普通频率。
			return 0.45 if t <= 2 else -0.1
		if cid == I_ANGLE:
			# 天角牧者越早越好：每回合移动抽 1。战报 T6 仍在补第二只。
			return 0.35 if t <= 5 else 0.15
		if cid == I_BIRD:
			return 0.5 if int(sim.ready_runes(s)) >= 7 else -0.3
		if cid == I_TIDE:
			return 0.3
		if cid == I_NASHOR:
			return -0.2
		return 0.0
	var prof := profile_for(sim, s)
	if prof == "yi":
		return _yi_play_bias(sim, s, cid)
	var pd: Dictionary = PROFILE_DATA.get(prof, {})
	var prof_extra := 0.0
	if prof == "ornn":
		prof_extra = _ornn_play_bias(sim, s, cid)
	elif prof == "nasus":
		prof_extra = _nasus_play_bias(sim, s, cid)
	if pd.is_empty():
		return prof_extra
	if bool(pd.get("curve_early", false)):
		var cd0: Dictionary = sim.cards.get(cid, {}) as Dictionary
		if int(cd0.get("energy", 0)) <= 2 and int(sim.own_turn_number(s)) <= 3:
			return 0.12 + prof_extra
	var t := int(sim.own_turn_number(s))
	for rule_v in (pd.get("early", []) as Array):
		var rule: Dictionary = rule_v
		if cid == String(rule.get("cid", "")) and t <= int(rule.get("until", 0)):
			return float(rule.get("bias", 0.0)) + prof_extra
	for rule_v2 in (pd.get("late_card", []) as Array):
		var rule2: Dictionary = rule_v2
		if cid == String(rule2.get("cid", "")) and t <= int(rule2.get("until", 0)):
			return float(rule2.get("bias", 0.0)) + prof_extra
	return prof_extra


## 山隐之焰（奥恩）出牌偏置（2026-12-02 维护者战报）：
## 核心是「勤务小队休眠 → 打装备唤醒 → 当回合进攻」。单位装备（散装机械魄罗）
## 也算装备；护手 [灵便] 可在对手回合响应贴附。
static func _ornn_play_bias(sim: Variant, s: int, cid: String) -> float:
	var c: Dictionary = sim.cards.get(cid, {}) as Dictionary
	if c.is_empty():
		return 0.0
	var ty: Array = c.get("types", [])
	var is_gear := ty.has("Gear") or bool(sim.is_unit_gear(cid))
	var squad_ex := false
	for u_v in (sim.units as Array):
		var u: Dictionary = u_v
		if int(u.get("side", -1)) != s:
			continue
		if bool(u.get("exhausted", false)) \
				and bool(sim.eff_of(String(u["cid"])).get("on_gear_played_ready_self", false)):
			squad_ex = true
			break
	if is_gear and squad_ex:
		# 打装备 = 免费唤醒休眠小队并保留当回合进攻权；护手/提灯额外加分。
		var bonus := 0.28
		if bool(sim.is_unit_gear(cid)):
			bonus += 0.05
		if cid == "sfd-056-221":  # 斯特拉克的挑战护手：[灵便] 贴附 + 唤醒
			bonus += 0.10
		if cid == "unl-078-219":  # 精灵提灯：3[S] 精灵 + 唤醒
			bonus += 0.06
		return bonus
	if cid == "ven-058-166":
		# 散装机械魄罗：3 件其他装备时抽 1；本身也是单位装备。
		return 0.18 if int(sim.gear_count(s)) >= 3 else 0.05
	if cid == "ogn-081-298":
		# 专注之印：0 费符能源；留到唤醒小队/付符能时打，不必 T1 白铺。
		return 0.10
	if cid == "sfd-056-221":
		return 0.10
	if cid == "unl-078-219":
		# 精灵提灯：有「空、未控制、本回合未计分」的战场可偷分时优先落地；
		# 没有偷分目标时只当唤醒小队的装备，压到普通装备后面。
		var n_bf := 3 if bool(sim.pit_active) else 2
		for b in range(n_bf):
			if int(sim.control[b]) != s \
					and not bool(sim.scored.get("%d_%d" % [s, b], false)) \
					and (sim.units_in_bf(1 - s, b) as Array).is_empty():
				return 0.22
		return 0.08
	return 0.0


const ORNN_BRUTAL := "sfd-042-221"   # 残暴之力


## 山隐之焰（奥恩）移动偏置（2026-12-03 维护者战报）：
## 赢法不是拿永久单位双守两路，而是：
##   · 精灵提灯 → 3[S]「精灵」[瞬息]，去未控制的空战场偷分；
##   · 残暴之力贴精灵（当回合共 6[S]）上去杀人；精灵下回合必死，
##     装备会回到装备区，交换不亏。
## 末盘（≥6/8 且不落后）已经据守一路时，不再把永久单位铺去另一路；
## 另一路交给精灵。人类战报 T5：奥莉安娜 双守 A，T6 被雷恩加尔 11 战力打穿。
static func _ornn_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	if int(tb) < 0:
		return v
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var fleeting := bool(u.get("fleeting", false)) \
		or bool((u.get("card", {}) as Dictionary).get("fleeting", false))
	var enemy_n: int = (sim.units_in_bf(1 - s, tb) as Array).size()
	var can_score: bool = int(sim.control[tb]) != s \
		and not bool(sim.scored.get("%d_%d" % [s, tb], false))
	if fleeting:
		if enemy_n == 0 and can_score:
			v += 12.0        # 精灵偷分：空场且未得分，优先派精灵
		elif enemy_n > 0 and _ornn_has_brutal(sim, s, uid):
			var fc: Dictionary = sim._ai_forecast_combat(s, tb, u)
			if bool(fc.get("conquer", false)):
				v += 22.0    # 残暴+精灵：能打穿就上
			elif float(fc.get("trade", 0.0)) >= 0.0:
				v += 10.0
		return v
	var me := int(sim.ps[s]["score"])
	var foe := int(sim.ps[1 - s]["score"])
	var win := int(sim.win_score())
	var from_bf := int(sim.bf_of(int(u["col"]), int(u["row"])))
	var late := me + 1 >= win or (me >= win - 2 and me >= foe)
	# 双守纪律：只在「另一路空场、纯抢分/占位」时生效；有敌军的进攻仍按通用估值。
	if late and int(tb) != from_bf and enemy_n == 0 \
			and int(sim.control[tb]) != s and _ornn_ctrl_n(sim, s) >= 1 \
			and _ornn_token_on_board(sim, s):
		v -= 75.0
	return v


## 奥恩这侧是否还有 [瞬息] 精灵在场上（基地或战场）。
## 有精灵时，末盘的两路压力应该交给它，而不是再派永久单位去双守。
static func _ornn_token_on_board(sim: Variant, s: int) -> bool:
	for u_v in (sim.units as Array):
		var u: Dictionary = u_v
		if int(u.get("side", -1)) != s:
			continue
		if bool(u.get("fleeting", false)) \
				or bool((u.get("card", {}) as Dictionary).get("fleeting", false)):
			return true
	return false


static func _ornn_ctrl_n(sim: Variant, s: int) -> int:
	var n := 0
	for b in range((sim.control as Array).size()):
		if int(sim.control[b]) == s:
			n += 1
	return n


static func _ornn_has_brutal(sim: Variant, s: int, uid: int) -> bool:
	for g_v in (sim.gear[s] as Array):
		var g: Dictionary = g_v
		if int(g.get("host_uid", -1)) == uid \
				and String(g.get("cid", "")) == ORNN_BRUTAL:
			return true
	return false


## 沙漠死神（狗头）出牌偏置（2026-12-03 战报）：
## 打出 7+ 费单位/装备 → 传奇可选休眠并唤醒 2 符文；先把 7+ payoff 打出去，
## 再用回费继续铺。精灵女王/千尾监视者/美味仙灵是主要 payoff。
static func _nasus_play_bias(sim: Variant, s: int, cid: String) -> float:
	var c: Dictionary = sim.cards.get(cid, {}) as Dictionary
	if c.is_empty():
		return 0.0
	var ty: Array = c.get("types", [])
	var is_payoff_kind := ty.has("Unit") or ty.has("Gear")
	if is_payoff_kind and int(c.get("energy", 0)) >= 7 \
			and bool(sim.legend_ready[s]):
		var bonus := 0.12
		if cid == "unl-084-219" or cid == "ogn-116-298" or cid == "ogn-075-298":
			bonus += 0.10
		return bonus
	if cid == "ogn-103-298" or cid == "unl-053-219":
		return 0.10
	return 0.0


## 无极剑圣（易）出牌偏置：
## 被动是「**独守** +2」——最优节奏是把便宜频率铺到各战场各一名，
## 而不是把费用堆成一个大怪。前期优先低费单位/迅捷蟹抢点。
static func _yi_play_bias(sim: Variant, s: int, cid: String) -> float:
	var t := int(sim.own_turn_number(s))
	if cid == I_SCUTTLE:
		# 2 费 0[S]，进场抽 1；T1/T2 立刻铺到空战场当独守点。
		return 0.30 if t <= 2 else -0.05
	var cd: Dictionary = sim.cards.get(cid, {})
	var cost := int(cd.get("energy", 0))
	if cost <= 2 and t <= 3:
		# 前三个回合倾向铺开频率（每个战场一名独守）。
		return 0.12
	return 0.0


## 通用「效果估值」：把卡牌 ops 折算成出牌排序的加分（单位=战力/费用 的同一量纲）。
## 目的：同费同战力时，AI 能优先选效果更强的牌，而不是按手牌顺序。
static func effect_bias(sim: Variant, s: int, cid: String) -> float:
	var eff: Dictionary = sim.eff_of(cid)
	var v := 0.0
	for op_v in (eff.get("on_play", []) as Array):
		v += _op_bias(op_v as Dictionary)
	for op_v2 in (eff.get("on_play_if_paid", []) as Array):
		# 可选额外费用不一定支付 → 半价计入
		v += 0.5 * _op_bias(op_v2 as Dictionary)
	# 千尾监视者：全体敌方 -[S]。敌方身上已有伤害标记时价值更高（1 伤 + -3 致死）。
	for op_db in (eff.get("on_play", []) as Array):
		if String((op_db as Dictionary).get("op", "")) != "debuff_all_enemy":
			continue
		v += 0.15 * float(int((op_db as Dictionary).get("n", 1)))
		for eu in (sim.units as Array):
			if int((eu as Dictionary).get("side", -1)) != s \
					and int((eu as Dictionary).get("damage", 0)) > 0:
				v += 0.25
				break
	v += 0.12 * float(int(eff.get("assault", 0)))
	if bool(eff.get("haste", false)):
		v += 0.15
	if bool(eff.get("bulwark", false)):
		v += 0.08
	if bool(eff.get("ganking", false)) or bool(eff.get("ambush", false)):
		v += 0.10
	if bool(eff.get("fleeting", false)):
		v -= 0.15
	if bool(eff.get("enter_exhausted", false)):
		v -= 0.12
	if bool(eff.get("deploy", false)):
		v -= 0.05
	# 旗标型效果（不走 on_play ops，但有明确收益）
	if bool(eff.get("discount_next_card_on_first", false)):
		v += 0.35
	if int(eff.get("on_hold_draw", 0)) > 0:
		v += 0.15
	if eff.has("deathknell"):
		v += 0.10
	if eff.has("aura"):
		v += 0.10
	return clampf(v, -0.6, 0.8)


static func _op_bias(op: Dictionary) -> float:
	match String(op.get("op", "")):
		"draw":
			return 0.15 * float(int(op.get("n", 1)))
		"discard_draw":
			return 0.15 * float(int(op.get("w", 0)) - int(op.get("d", 1)))
		"damage":
			return 0.10 * float(int(op.get("n", 1)))
		"buff_s", "buff_unit_s":
			return 0.08 * float(int(op.get("n", 1)))
		"stun", "stun_s":
			return 0.30
		"bounce", "move_base", "steal":
			return 0.25
		"destroy", "destroy_enemy_max", "destroy_gear":
			return 0.30
		"banish_replay":
			return 0.20
		"channel":
			return 0.20 * float(int(op.get("n", 1)))
		"token":
			return 0.10 * float(int(op.get("might", 1)))
		"resource", "gain_power":
			return 0.15 * float(int(op.get("energy", 0)) + int(op.get("power", 0)))
		"discard":
			return -0.10 * float(int(op.get("count", 1)))
		"burn":
			return -0.10
		_:
			return 0.0


## 法术否决：返回 false = 这回合不打这张法术。
static func spell_allowed(sim: Variant, s: int, cid: String) -> bool:
	# 刀锋：责退只在「大鸟减费生效」时才开（否则 2 费太贵，前期不开）。
	if cid == I_REPEL:
		var disc: Variant = sim.next_card_discount[s] if s >= 0 and s < (sim.next_card_discount as Array).size() else {}
		return disc is Dictionary and not (disc as Dictionary).is_empty()
	if cid == C_CULL:
		return _cull_worth_it(sim, s)
	return true


## 清理门户（跳水）：双方各自选一个自己的单位摧毁 —— 对面的选择权在他们手里。
## 只有「对手损失的最弱单位明显比我方损失的大」时才值；对手有中娅沙漏时先不打
## （会白送一次替换，等星落把中娅打掉再跳）。
## 笔记原话：「跳水纯垃圾…让自己本不富裕的频率雪上加霜」。
static func _cull_worth_it(sim: Variant, s: int) -> bool:
	if sim._has_zhonya(1 - s):
		return false
	# 只有对手最弱单位已经是关键单位（≥4[S]）才跳；小怪应先由星落清掉。
	# 否则跳水只是拿自己的频率去换对面的小怪，正是笔记里说的「纯垃圾」。
	if int(sim._weakest_enemy_might(s)) < 4:
		return false
	return float(sim._each_player_destroy_gain(s)) >= 2.0


## 弃牌保留偏好（加进 BattleSim.ai_discard_value：正 = 这套牌更该留，负 = 更容易被弃）。
## 与 play_bias 分开实现：弃牌发生在出牌/移动结算中途，不能在这里调 sim.can_play_for
## （它会清掉 play_extra 里的减费状态）。
##   1) 档案里的 protect（核心牌）留、drop_cards（备牌首选换出位）更容易弃；
##   2) 主牌里占比高的类型 = 这套牌的赢法 → 同等条件先留；
##      例如法术卡组更愿意弃单位（用户口径）。
static func discard_bias(sim: Variant, s: int, cid: String) -> float:
	var prof := profile_for(sim, s)
	var pd: Dictionary = PROFILE_DATA.get(prof, {}) if prof != "" else {}
	var v := 0.0
	if not pd.is_empty():
		if (pd.get("protect", []) as Array).has(cid):
			v += 1.5
		elif (pd.get("drop_cards", []) as Array).has(cid):
			v -= 0.6
		elif prof == "reksai" and (SIGNATURE as Array).has(cid):
			v += 0.5
		elif prof == "irelia" and (I_SIG as Array).has(cid):
			v += 0.5
	v += _composition_bias(sim, s, cid)
	return v


## 主牌构成偏置：占比高于平均的类型是赢法（先留），占比低的类型先弃。
static func _composition_bias(sim: Variant, s: int, cid: String) -> float:
	var deck: Array = []
	if s == 0:
		deck = sim.custom_player_deck if not sim.custom_player_deck.is_empty() else sim.deck_template
	else:
		deck = sim.custom_opp_deck if not sim.custom_opp_deck.is_empty() else sim.deck_template
	if deck.is_empty():
		return 0.0
	var cnt := {"Unit": 0, "Spell": 0, "Gear": 0}
	var total := 0
	for d in deck:
		var ty := _side_card_type(sim.cards.get(String(d), {}) as Dictionary)
		if cnt.has(ty):
			cnt[ty] = int(cnt[ty]) + 1
			total += 1
	# 牌表太小（测试/残局）时占比噪声大，不参与。
	if total < 6:
		return 0.0
	var my := _side_card_type(sim.cards.get(cid, {}) as Dictionary)
	if not cnt.has(my):
		return 0.0
	var share := float(int(cnt[my])) / float(total)
	return clampf((share - 0.33) * 1.2, -0.5, 0.7)


## 移动落点评分偏置：v 是通用 AI 已经算好的分，这里只增减。
static func adjust_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	if tb < 0:
		return v
	var prof := profile_for(sim, s)
	if prof == "irelia":
		return _irelia_move(sim, s, uid, tb, v)
	if prof == "yi":
		return _yi_move(sim, s, uid, tb, v)
	# 其余 7 套共用「末分纪律 + 领先不亏本交换」的通用落点评分，
	# 再用档案里的 protect 名单保护各自的核心单位。
	var rv := _reksai_move(sim, s, uid, tb, v)
	if prof == "khazix":
		rv = _khazix_move(sim, s, uid, tb, rv)
	if prof == "fiora":
		rv = _fiora_move(sim, s, uid, tb, rv)
	if prof == "ornn":
		rv = _ornn_move(sim, s, uid, tb, rv)
	if prof == "diana":
		rv = _diana_move(sim, s, uid, tb, rv)
	return rv


## 皎月女神：彗 + 月之降临的「先冲进去、再全体 -2」组合。
## 2026-12-03 战报 T5：彗带着 +3[S] 冲进权能之座（8 vs 15），月之降临后
## 8 vs 7 全清。通用走位只看到 8 < 15 会判亏本，这里把「月fall 后的真实战力」
## 算进去；薇古丝则鼓励站到有敌人的战场（对手再打单位会被她眩晕）。
static func _diana_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var foes: Array = sim.units_in_bf(1 - s, tb)
	if foes.is_empty():
		return v
	var cid := String(u.get("cid", ""))
	if cid == D_VEX:
		return v + 6.0
	if cid != D_COMET:
		return v
	# 彗：手里有月之降临且付得起 → 用削减后的敌方总战力重新判断这脚能不能打。
	if not (sim.ps[s]["hand"] as Array).has(D_MOONFALL):
		return v
	if sim.play_block_reason(s, D_MOONFALL) != "":
		return v
	if foes.size() < 2:
		return v
	var mine := int(sim._eff_might(u))
	for x in sim.units_in_bf(s, tb):
		if int(x["uid"]) != uid:
			mine += int(sim._eff_might(x))
	var foe_after := 0
	var foe := 0
	for f in foes:
		var fm := int(sim._eff_might(f))
		foe += fm
		foe_after += maxi(1, fm - 2)
	if mine >= foe_after:
		# 月fall 后确实能赢：这是一次「稳赢征服」，价值应至少等同于空场征服（140）。
		# 战报 T5 是 8 vs 15（通用评分 -70 左右），月fall 后 8 vs 7。
		# 彗在 protect 名单里还会再吃 -40「别送核心单位」，所以这里要多补一点；
		# 同时不能被「空场征服 140」压过去。
		if mine < foe:
			v = maxf(v + float(foe - mine) * 10.0 + 65.0,
				165.0 + float(mini(30, foe - mine)) * 2.0)
		else:
			v = maxf(v + 20.0, 150.0)
	return v


## 无双剑姬（2026-12-03 08:10 战报）：对手是诡术妖姬时，开局必须先堵「疾风山丘」。
## 该战场给 [游走]，妖姬的映像/换位借游走可以到处穿透；剑姬靠单体高战力守场，
## 一旦让妖姬先占住这里，第二个战场会被无限换血。前期宁可少赚一点也要先落人。
static func _fiora_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	if String(sim.bf_id(tb)) != "ogn-297-298":
		return v
	if matchup_of(sim, s) != "leblanc":
		return v
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var from_bf := int(sim.bf_of(int(u["col"]), int(u["row"])))
	var turn := int(sim.own_turn_number(s))
	var enemy := 0
	for x in sim.units_in_bf(1 - s, tb):
		enemy += int(sim._eff_might(x))
	var um := int(sim._eff_might(u))
	if turn <= 2:
		# 开局抢点：从基地出发额外加分，确保第一只单位先站上疾风山丘。
		v += 30.0
		if from_bf < 0:
			v += 10.0
	else:
		v += 10.0 if from_bf >= 0 else 5.0
	# 已经打不过就别硬送：留给通用风险模型处理。
	if enemy > 0 and um < enemy:
		v -= 20.0
	return v


## 虚空掠夺者（卡兹克/紫螳螂）：伏击/换战力型，不该长期蹲基地。
## 基地里可动、且目标战场空场/能打平/能白吃一个敌人 → 强烈鼓励出击；
## 必输团仍交给 protect / 通用风险模型，不硬送。
static func _khazix_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var cid := String(u.get("cid", ""))
	if cid != "unl-143-219" and cid != "unl-143a-219":
		return v
	var from_bf := int(sim.bf_of(int(u["col"]), int(u["row"])))
	if from_bf >= 0:
		return v   # 已经在战场：走位按通用模型
	var um := int(sim._eff_might(u))
	var enemy := 0
	var mine := 0
	var foe_n := 0
	var can_kill := false
	for x in sim.units_in_bf(1 - s, tb):
		var em := int(sim._eff_might(x))
		enemy += em
		foe_n += 1
		if um >= em:
			can_kill = true
	for x in sim.units_in_bf(s, tb):
		mine += int(sim._eff_might(x))
	if enemy == 0 or can_kill or mine + um >= enemy:
		v += 30.0
	# 敌方落单：卡兹克「进攻/防守敌方落单」+2[S] 且拿 2 经验。
	# 只要 solo 补正后能白吃/打平，就再抬一手，别让基地里的螳螂错过刷经验点。
	if foe_n == 1 and (um + 2 >= enemy or enemy == 0):
		v += 20.0
	return v


static func _irelia_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var cid := String(u.get("cid", ""))
	var enemy := 0
	var mine := 0
	for x in sim.units_in_bf(1 - s, tb):
		enemy += int(sim._eff_might(x))
	for x in sim.units_in_bf(s, tb):
		mine += int(sim._eff_might(x))
	var um := int(sim._eff_might(u))
	var me := int(sim.ps[s]["score"])
	var foe := int(sim.ps[1 - s]["score"])
	var win := int(sim.win_score())
	var ctrl_now := int(sim.control[tb]) == s
	var scored_here := bool(sim.scored.get("%d_%d" % [s, tb], false))
	var can_score: bool = not ctrl_now and not scored_here

	# 1) 末分纪律（战报 T7：第 8 分靠据守拿下）。普通征服拿不到末分 → 重罚，
	#    否则 AI 会把唯一的频率送出去、下回合连据守都守不住。
	if me + 1 >= win and can_score and not _legal_final_score(sim, s, uid, tb):
		v -= 120.0

	# 2) 领先 2 分不做亏本交换：战报里拿到 5 分后没有强行开团，
	#    而是用装备/天角把节奏拖到据守。
	if me - foe >= 2 and enemy > 0 and float(mine + um - enemy) < 2.0:
		v -= 22.0

	# 天角牧者：每回合都该动一次（抽牌）；别送进打不过的团。
	if cid == I_ANGLE:
		var moved := int(u.get("move_count", 0))
		if enemy == 0:
			v += (18.0 if moved == 0 else -5.0)
		elif float(mine + um - enemy) < 0.0:
			v -= 60.0
		else:
			v += 8.0
	# 其余单位：别主动送掉关键单位（大鸟/英雄/绿刀妹以外按通用判定）
	if cid == I_BIRD and enemy > 0 and float(mine + um - enemy) < 2.0:
		v -= 25.0
	if (I_HEROES as Array).has(cid) and enemy > 0 \
			and float(mine + um - enemy) < 0.0:
		v -= 50.0
	# 防守型：敌方回合结束后，鼓励把单位留在战场上而不是全缩基地。
	return v


## 无极剑圣（易）移动评分：
## 被动「只有一名友方单位防守 → 该单位 [S]+2」决定了两条纪律：
##   1. 不要往已有友方的战场堆人（会同时失去双方的 +2）；
##   2. 优先把单位铺到「还没有友方」的战场，形成每个战场一名独守。
static func _yi_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	# 对法术解场型（卡莎/发条/凯南/锐雯/伊泽）：独守单位会被单点解掉，
	# 不能为了 +2 把阵型摊薄，保持通用堆场/抱团评分。
	if (MATCHUP_CONTROL as Array).has(matchup_of(sim, s)):
		return v
	var from_bf := int(sim.bf_of(int(u["col"]), int(u["row"])))
	var friends_tb: int = (sim.units_in_bf(s, tb) as Array).size()
	var enemies_tb: int = (sim.units_in_bf(1 - s, tb) as Array).size()

	# 1) 目标战场已有友方且没有敌人 → 纯堆场会白白破坏「独守」+2。
	#    已有 1 名友方时再上人，传奇直接失效；不拿分也不打架，直接判为不可选
	#    （2026-12-04 战报：AI 把大副/迅捷蟹/芭芭拉/沙墟啸匪连续铺到同一路，
	#     全程没触发无极剑圣的独守 +2）。
	if friends_tb == 1 and enemies_tb == 0:
		v -= 200.0
	elif friends_tb > 1 and enemies_tb == 0:
		v -= 10.0

	# 2) 离开「自己独守的已控制战场」会失去 +2 与据守，温和惩罚。
	if from_bf >= 0 and from_bf != tb:
		var mine_from: int = (sim.units_in_bf(s, from_bf) as Array).size()
		if mine_from == 1 and int(sim.control[from_bf]) == s:
			v -= 6.0
	return v


## 铺场落点偏置（按卡组）。无极剑圣的「独守 +2」不只在移动时要遵守，
## 直接铺到战场同样会破坏它：已有一名友方且无敌军的战场，再叠人就把传奇
## 效果弄没了。旧实现只有 _yi_move 管移动，铺场走通用 _ai_deploy_col，
## 会优先往「战力余量最大」的已控制路堆人 → 全程「联防」。
## 规则：无敌军的战场要么开新独守点（+），要么留基地；有敌军的战场允许增援。
static func deploy_bias(sim: Variant, s: int, bf: int) -> float:
	if profile_for(sim, s) != "yi":
		return 0.0
	var mine_n: int = (sim.units_in_bf(s, bf) as Array).size()
	var enemy_n: int = (sim.units_in_bf(1 - s, bf) as Array).size()
	if enemy_n > 0:
		return 0.0          # 真的在打架，允许增援
	if mine_n == 0:
		return 4.0          # 开一处新的独守点
	if mine_n == 1:
		return -12.0        # 会破坏独守 +2，优先留基地/另一路
	return 0.0              # 已经堆过了，+2 已经不在了


static func _reksai_move(sim: Variant, s: int, uid: int, tb: int, v: float) -> float:
	var u: Dictionary = _unit_by_uid(sim, uid)
	if u.is_empty():
		return v
	var um := int(sim._eff_might(u))
	var enemy := 0
	var mine := 0
	for x in sim.units_in_bf(1 - s, tb):
		enemy += int(sim._eff_might(x))
	for x in sim.units_in_bf(s, tb):
		mine += int(sim._eff_might(x))
	var me := int(sim.ps[s]["score"])
	var foe := int(sim.ps[1 - s]["score"])
	var win := int(sim.win_score())
	var ctrl_now := int(sim.control[tb]) == s
	var scored_here := bool(sim.scored.get("%d_%d" % [s, tb], false))
	var can_score: bool = not ctrl_now and not scored_here
	var cid := String(u.get("cid", ""))
	var pd: Dictionary = PROFILE_DATA.get(profile_for(sim, s), {})
	if (pd.get("protect", []) as Array).has(cid) and enemy > 0 \
			and float(mine + um - enemy) < 0.0:
		v -= 40.0

	# 1) 第 8 分纪律（笔记：「永远不要顶着人家中亚拿第 7 分」）：
	#    引擎要求最后一分必须来自「据守」或「同回合控制全部战场 / 双战场都得分」。
	#    这条移动只是普通征服 → 拿不到分还白送频率，直接重罚。
	if me + 1 >= win and can_score and not _legal_final_score(sim, s, uid, tb):
		v -= 120.0

	# 2) 领先 2 分：不做亏本交换（笔记：4-1 别忘乎所以，用两轮慢拿第六分）。
	if me - foe >= 2 and enemy > 0 and float(mine + um - enemy) < 2.0:
		v -= 22.0

	var mu := matchup_of(sim, s)
	# 3) 反应型对手：开团门槛 +1，别拿差不多够的战力去送。
	if (MATCHUP_REACTIVE as Array).has(mu) and enemy > 0 \
			and float(mine + um - enemy) < 1.5:
		v -= 18.0
	# 4) 解场型对手：别把单位堆在同一个非得分战场，铺开保频率。
	if (MATCHUP_CONTROL as Array).has(mu) and enemy == 0 and not can_score \
			and sim.units_in_bf(s, tb).size() >= 2:
		v -= 12.0

	# 5) 第 7 分：留一个基地里的后备单位，准备最后一回合双征。
	if me >= win - 1 and not _all_ctrl(sim, s) \
			and int(sim.bf_of(int(u["col"]), int(u["row"]))) < 0 \
			and _ready_in_base(sim, s) <= 1:
		v -= 15.0
	return v


## 模拟这条移动之后的战场控制：能否满足「控制全部战场」。
static func _legal_final_score(sim: Variant, s: int, uid: int, tb: int) -> bool:
	var both := bool(sim.scored.get("%d_0" % s, false)) \
		and bool(sim.scored.get("%d_1" % s, false))
	if both:
		return true
	var n := 3 if bool(sim.pit_active) else 2
	for b in range(n):
		var mine := 0
		var foe := 0
		for x in sim.units_in_bf(s, b):
			if int(x["uid"]) != uid:
				mine += 1
		for x in sim.units_in_bf(1 - s, b):
			foe += 1
		if b == tb:
			mine += 1
		if not (mine > 0 and foe == 0):
			return false
	return true


static func _all_ctrl(sim: Variant, s: int) -> bool:
	var n := 3 if bool(sim.pit_active) else 2
	for b in range(n):
		if int(sim.control[b]) != s:
			return false
	return true


static func _ready_in_base(sim: Variant, s: int) -> int:
	var k := 0
	for u in sim.units:
		if int(u["side"]) != s or bool(u.get("exhausted", false)):
			continue
		if int(sim.bf_of(int(u["col"]), int(u["row"]))) < 0:
			k += 1
	return k


static func _unit_by_uid(sim: Variant, uid: int) -> Dictionary:
	for u in sim.units:
		if int(u["uid"]) == uid:
			return u
	return {}