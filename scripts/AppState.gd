extends RefCounted
## 开始页 → 对战页的启动参数。
##
## 用静态变量而不是 Autoload：`--headless --script` 的测试入口不一定加载
## project.godot 的 autoload 节点，但 preload 脚本的静态变量一定可用。
## 场景切换不会清空静态变量，正好用来携带「选了哪套卡组」。

static var pool_id: String = "ALL"      # 全系列混用；旧系列的 pool_id 只用于迁移读取
static var format: String = "normal"    # "normal" = 标准禁卡；"wild" = 无限制
static var mode: String = "AI"          # "AI" | "hotseat"
static var use_custom: bool = false     # true = 玩家使用自建卡组
static var deck: Array = []             # 自建主牌（卡 id 数组，39 张）
static var sideboard: Array = []        # 备牌（卡 id 数组，≤10；对局开始前可与主牌互换）
static var opp_deck: Array = []         # AI 对手的卡组（空 = 卡池预构筑）
static var opp_sideboard: Array = []    # AI 对手的备牌（有则按对局自动换备）
static var opp_deck_name: String = ""   # AI 对手卡组名（换备窗「根据对手」提示用）
static var opp_legend: String = ""      # AI 对手卡组的传奇名（对局识别用）
static var opp_legend_id: String = ""   # 同上，卡牌 id（打分器权重用）
static var opp_hero_id: String = ""     # AI 对手卡组的英雄 id（敌方面板显示用）
static var opp_legend_effect: String = "" # 对手传奇的 effect_id（按侧传奇效果用）
static var opp_runes: Array = []        # AI 对手的符文
static var opp_battlefields: Array = [] # AI 对手卡组携带的 3 张战场
static var neeko_legends: Array = []     # 妮蔻：构筑时勾选的最多 3 名传奇（side 0）
static var opp_neeko_legends: Array = [] # 同上（AI 对手卡组记录）
static var runes: Array = []            # 自建符文牌堆（12 个 {domain...} 字典）
static var battlefields: Array = []     # 卡组携带的 3 张战场 id
static var deck_name: String = ""
static var legend_id: String = ""       # 自建卡组选定的传奇；空 = 默认传奇
static var hero_id: String = ""         # 导入卡组 Champion 区选定的英雄；空 = 传奇默认英雄
static var deck_pool_id: String = ""    # 卡组保存所在的默认系列（返回开始页时恢复列表）

## 战前准备（官方 110–118 准备流程）：开始页点「开始对局」后先进选战场 + 定先后手，
## 确认完才真正建 sim。直接用 Battle.tscn 调试 / 截图脚本不走这一步。
static var pregame_pending: bool = false
static var skip_pregame: bool = false

## 战报复盘：非空 = 下次进入 Battle.tscn 直接回放这份 JSON（不再开新局）。
static var pending_replay: Dictionary = {}
## 种子导入：非空 = 下次进入 Battle.tscn 按种子码载荷直接开一局（同卡组/战场/先后手/种子）。
static var pending_seed: Dictionary = {}
## 从首页「分享战报」进入回放时置 true：回放页建好后自动弹导出/分段分享。
static var replay_export_on_boot: bool = false
## 切换 UI 材质皮肤后开始页会重载场景：重载完把设置抽屉重新开在「显示」页，
## 免得玩家换完材质以为没反应。一次性标记，_ready 读到就清。
static var reopen_settings_on_boot: bool = false
## 开始页「继续对局」：把自动存档数据交给 BattleScreen。
static var pending_battle_save: Dictionary = {}

## 战报回放的播放方式（开始页「战报回放」抽屉选定）：true = 步进模式，
## 回放条主按钮每点一次走一步；false = 自动模式，每隔片刻自动下一步（可暂停）。
## 一次性参数，进回放后由 BattleScreen 读取并清空。
static var replay_manual: bool = false

## 玩家偏好：单位牌的打出方式。"click" = 点手牌 → 点金色落点完成打出；
## "drag" = 按住手牌拖到基地/战场松手打出，单击同样进入「点落点」放置模式。
## 独立于卡组存档，存在 user://settings.cfg，开始页与战斗页都可切换。
const SETTINGS_PATH := "user://settings.cfg"
## 首次安装（user://settings.cfg 不存在）时的默认设置：构建机的用户设置快照。
## 只读，不写回 user://；玩家第一次改设置时才由 save_settings 落盘。
const SEED_SETTINGS := "res://data/seed_settings.cfg"
## 玩家导入的背景 / 奥义图存放目录（设置抽屉「导入背景图 / 导入奥义图」）。
const CUSTOM_IMAGE_DIR := "user://custom"
## 内置奥义演出照片；玩家没导入自定义图时回退到它。
## 2026-12-07：只保留初版 v1（默认）；新版 v2 已从仓库删除。
const VICTORY_PHOTO_DEFAULT_ID := "v1"
const VICTORY_PHOTO_DEFAULT := "res://assets/ui/fx/victory_photo_v1.jpg"
## 内置奥义图可选清单（设置「个性化」页「内置奥义图」一行按这里生成按钮）。
## 选了哪张由 victory_photo_id 记住；导入自定义图仍然优先，点内置图会清掉自定义。
const VICTORY_PHOTOS := [
	{"id": "v1", "label": "初版", "path": "res://assets/ui/fx/victory_photo_v1.jpg"},
]
static var victory_photo_id: String = VICTORY_PHOTO_DEFAULT_ID
## 默认奥义图的版本号：v1 存档里没有这个键；2026-11-27 默认由图 v2 改回 v1，
## 读档时把「旧默认 v2」的存档迁到 v1，玩家之后主动选 v2 会写 v2，不再被迁走。
static var victory_photo_default_v: int = 2
## 测试用：覆盖 settings 路径（空 = user://settings.cfg）。
static var settings_path_override: String = ""
## 本进程是否读过 settings.cfg。未读就 save 会把静态默认值写进玩家存档，
## 因此 save_settings() 会直接拒绝；测试/探针务必先 load_settings()。
static var _settings_loaded: bool = false


static func _settings_path() -> String:
	return settings_path_override if settings_path_override != "" else SETTINGS_PATH
## 上次 load/save 时的字段快照：save 只写本进程真正改过的字段，
## 避免一个进程（或测试/探针）把内存里的旧值覆盖到别的进程刚写好的设置上。
static var _loaded_snapshot: Dictionary = {}
## load 时发现非法值并回退成安全值的字段：下次 save 必须回写，不能当「没改过」跳过。
static var _repair_fields: Dictionary = {}
## 显示设置（开始页「设置」抽屉）：窗口模式 "windowed" | "fullscreen"；
## window_size = Vector2i.ZERO 表示自适应（按桌面可用区选最大 16:9 档位）。
static var window_mode: String = "windowed"
static var window_size: Vector2i = Vector2i.ZERO
static var play_mode: String = "click"
## 单位战力角标的显示方式：
##   "always"  = 常驻显示每名单位的当前战力；
##   "changed" = 只在当前战力与卡面印刷战力不同（增益/减益/光环等）时显示。
static var might_display: String = "always"
## 响应窗的时点过滤（官方「保留全部反应时点 / 点击切换为关键」）：
##   "all" = 每个链上时点都停下来等玩家；
##   "key" = 只在「有牌可响应 / 战斗对决 / 可翻待命牌」时停，
##           自己的牌且无事可做时自动让过（仍保留「让过」按钮，随时可手动继续）。
static var reaction_points: String = "all"
## 指向选择方式：true = 点战场/单位后弹窗列出所有合法目标（默认）；
## false = 直接点单位（精确点击）。两端都可用，设置抽屉里切换。
static var target_picker: bool = true
## 符能回费：true = 打出手牌需要回收符文支付符能时，先弹窗让玩家自己挑要回收的符文；
## false = 自动（已横置优先、同色优先，不占法力）。
static var manual_power_pay: bool = true
## 法力横置：true = 即使没有符能费用，需要横置符文产法力时也弹窗让玩家选横置哪几枚；
## false = 纯法力费用自动横置（只有需要回收符能时才弹两段窗）。
static var manual_mana_pay: bool = true

## 背景主题（设置抽屉「背景主题」切换；开始页与战斗页共用）。
## "ink" = 默认墨蓝水墨（程序化渐变，与历史外观完全一致）；
## "bamboo" / "paper" = 生图背景（assets/ui/themes/backgrounds/），配套描线色。
## 独立于卡组存档，存 user://settings.cfg。
static var bg_theme: String = "aurora"

## 胜利奥义演出（设置抽屉「显示」页开关）：玩家获胜结算时播放
## 「忍界宣言」式收尾——全屏做旧滤镜（降饱和/灰黄/颗粒/暗角）+
## 约 1.5s 轻微震屏 + 底部羽化黑垫字幕条；关闭则直接进结算弹窗。
## 存 user://settings.cfg（display/victory_cine）。
static var victory_cine: bool = true

## 胜利特效（设置抽屉「显示」页开关，与奥义演出相互独立）：
## 玩家获胜结算时播放的特效，关闭则只剩奥义演出/弹窗。
## 存 user://settings.cfg（display/victory_fx）。
static var victory_fx: bool = true

## 胜利特效样式（设置抽屉「显示」页切换）：0 = 金涟·收束（从奖杯涌出的金环 + 微尘），
## 1 = 水墨圣光·墨蚀（圣光十字 + 光链 + 墨从上渗下 + 溃散成灰，ClaudeFool 同源技法）。
## 存 user://settings.cfg（display/victory_fx_style）。
const VICTORY_FX_GOLD := 0
const VICTORY_FX_INK := 1
static var victory_fx_style: int = VICTORY_FX_INK

## ---------------- 动画与特效总控（设置「显示」页，2026-12-10） ----------------
## 维护者要求：**所有**动画与特效都能在设置里切换或关闭。
## fx_master 是总闸：关掉后下面所有分项、以及「胜利特效 / 胜利奥义演出」一律不播。
## 口径：关特效只关「动」，不关「信息」——状态变化仍然即时刷新、卡牌照常显形，
## 只是不再有飞行 / 光环 / 飘字 / 震屏。
static var fx_master: bool = true
## 战斗特效：得分流光与脉冲、符文激活、结算链、弃牌 / 放逐、战力飘字、战场高亮。
static var fx_battle: bool = true
## 战场环境动画：战场卡下方的星辉呼吸 + 旋转能量弧。
static var fx_ambient: bool = true
## 卡牌动效：出牌 / 移动 / 反应 / 抽牌 / 符文召出的飞行与落位。
static var fx_card_anim: bool = true
## 界面动效：弹窗进场、手牌悬停、硬币翻转等界面补间。
static var fx_ui_motion: bool = true
## 震屏：奥义演出的震屏（关掉后演出保留滤镜与字幕，只是不抖）。
static var fx_shake: bool = true
## UI 材质皮肤："classic" = 现行墨玉九宫格；"star" = 星辉换色版（同一套九宫格换色）。
## 只换材质配色，不改尺寸 / 圆角 / 海拔层级，切换后两屏立即生效。
const UI_SKIN_CLASSIC := "classic"
const UI_SKIN_STAR := "star"
static var ui_skin: String = UI_SKIN_STAR


static func fx_on() -> bool:
	return fx_master


static func fx_battle_on() -> bool:
	return fx_master and fx_battle


static func fx_ambient_on() -> bool:
	return fx_master and fx_ambient


static func fx_card_anim_on() -> bool:
	return fx_master and fx_card_anim


static func fx_ui_motion_on() -> bool:
	return fx_master and fx_ui_motion


static func fx_shake_on() -> bool:
	return fx_master and fx_shake


## 胜利特效 / 奥义演出也受总闸约束：总闸关 = 获胜后直接进结算弹窗。
static func victory_fx_on() -> bool:
	return fx_master and victory_fx


static func victory_cine_on() -> bool:
	return fx_master and victory_cine


static func ui_skin_label() -> String:
	return "星辉" if ui_skin == UI_SKIN_STAR else "经典"


## 奥义演出字幕文案（设置抽屉「显示」页可自定义，留空回退默认）。
## 存 user://settings.cfg（display/victory_caption）。
const VICTORY_CAPTION_DEFAULT := "浪花淘尽，唯我屹立不倒"
static var victory_caption: String = VICTORY_CAPTION_DEFAULT

## 玩家导入的自定义背景 / 奥义图（user://custom/ 下的副本）。
## 空 = 用内置主题 / 内置照片；路径只接受 user://custom/ 前缀，防止存档指到任意文件。
static var custom_bg_path: String = ""
static var custom_cine_path: String = ""

## 主题表：id → {label, bg(空=程序化墨蓝), accent(描线色), accent_dim(淡描线), rift(裂隙带底色)}。
## accent 用于顶栏金线/裂隙轴/菱形徽记/分区带；accent_dim 用于更淡的分隔线；
## rift 是棋盘中央裂隙带的底色，必须跟主题走，否则暖色主题下会露出一条蓝色补丁。
const BG_THEMES := [
	{"id": "aurora", "label": "星辉 · 极光（默认）",
		"bg": "res://assets/ui/themes/backgrounds/env_battle_bg_aurora_v1.png",
		"accent": Color(0.94, 0.78, 0.40), "accent_dim": Color(0.90, 0.73, 0.32),
		"rift": Color(0.045, 0.085, 0.190), "scrim": 0.16},
	{"id": "ink", "label": "墨蓝 · 远山", "bg": "",
		"accent": Color(0.94, 0.78, 0.40), "accent_dim": Color(0.90, 0.73, 0.32),
		"rift": Color(0.060, 0.105, 0.190)},
	{"id": "bamboo", "label": "竹影 · 月色", "bg": "res://assets/ui/themes/backgrounds/bg_bamboo.png",
		"accent": Color(0.55, 0.86, 0.78), "accent_dim": Color(0.42, 0.72, 0.70),
		"rift": Color(0.035, 0.085, 0.085)},
	{"id": "paper", "label": "暮山 · 赭宣", "bg": "res://assets/ui/themes/backgrounds/bg_paper.png",
		"accent": Color(0.94, 0.72, 0.45), "accent_dim": Color(0.86, 0.60, 0.38),
		"rift": Color(0.105, 0.068, 0.042)},
	{"id": "cat_window", "label": "暖窗 · 橘猫", "bg": "res://assets/ui/themes/backgrounds/bg_cat_window.png",
		"accent": Color(0.96, 0.64, 0.34), "accent_dim": Color(0.86, 0.52, 0.30),
		"rift": Color(0.130, 0.085, 0.055), "scrim": 0.30},
	# ---- 星辉 v1 新美术（2026-12-10）：同一套冷色霓虹 + 金线锚点 ----
	{"id": "bamboo_star", "label": "星辉 · 竹涧",
		"bg": "res://assets/ui/themes/backgrounds/env_battle_bg_bamboo_v1.png",
		"accent": Color(0.55, 0.86, 0.78), "accent_dim": Color(0.42, 0.72, 0.70),
		"rift": Color(0.035, 0.085, 0.085), "scrim": 0.16},
	{"id": "paper_star", "label": "星辉 · 剪纸",
		"bg": "res://assets/ui/themes/backgrounds/env_battle_bg_paper_v1.png",
		"accent": Color(0.94, 0.78, 0.40), "accent_dim": Color(0.90, 0.73, 0.32),
		"rift": Color(0.045, 0.085, 0.190), "scrim": 0.18},
	{"id": "cat_window_star", "label": "星辉 · 夜窗",
		"bg": "res://assets/ui/themes/backgrounds/env_battle_bg_catwindow_v1.png",
		"accent": Color(0.94, 0.78, 0.40), "accent_dim": Color(0.90, 0.73, 0.32),
		"rift": Color(0.045, 0.085, 0.190), "scrim": 0.14},
	# 玩家导入的自定义背景（bg 为空，实际路径由 custom_bg_path 提供）。
	# 没有导入文件时循环切换会跳过这一档。
	{"id": "custom", "label": "自定义 · 本地图片", "bg": "",
		"accent": Color(0.94, 0.78, 0.40), "accent_dim": Color(0.90, 0.73, 0.32),
		"rift": Color(0.060, 0.105, 0.190)},
]

static func theme_cfg() -> Dictionary:
	for t in BG_THEMES:
		if String((t as Dictionary).get("id", "")) == bg_theme:
			return t as Dictionary
	return BG_THEMES[0] as Dictionary

static func theme_accent() -> Color:
	return theme_cfg().get("accent", Color(0.94, 0.78, 0.40))

static func theme_accent_dim() -> Color:
	return theme_cfg().get("accent_dim", Color(0.90, 0.73, 0.32))

static func theme_bg_path() -> String:
	if bg_theme == "custom":
		return custom_bg_path
	return String(theme_cfg().get("bg", ""))


## 生图背景的压暗程度：默认 0.46 保证卡面/面板浮起；暖窗橘猫这类高对比插画用 0.30，
## 既保留画面细节，又不让深色描边抢走前景可读性。
static func theme_scrim() -> float:
	return float(theme_cfg().get("scrim", 0.46))

static var _theme_bg_cache: Dictionary = {}

## 运行时导入的图片（user://）不走 Godot 资源导入管线，必须用 Image 解码成
## ImageTexture；res:// 仍走 load()（已导入、可缓存）。
static func _load_image_texture(path: String) -> Texture2D:
	var tex: Texture2D = null
	if not path.is_empty():
		if path.begins_with("res://"):
			# 导出包里只打导入产物（.import + .ctex），原始 png/jpg 不在包里，
			# FileAccess.file_exists 对它们恒为 false —— 必须用 ResourceLoader.exists。
			# （2026-11-25：这个判断导致 APK 里背景图/奥义图全部加载不出来。）
			if ResourceLoader.exists(path):
				tex = load(path) as Texture2D
		elif FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		_theme_bg_cache[path] = tex
	return tex


## 当前主题的背景纹理；ink 主题返回 null（走程序化渐变，外观与历史一致）。
static func theme_bg_texture() -> Texture2D:
	var p := theme_bg_path()
	if p.is_empty():
		return null
	if not _theme_bg_cache.has(p):
		_load_image_texture(p)
	return _theme_bg_cache[p] as Texture2D


## 当前选中的内置奥义图路径（id 找不到就回退默认那张）。
static func victory_photo_path() -> String:
	for spec in VICTORY_PHOTOS:
		if String((spec as Dictionary).get("id", "")) == victory_photo_id:
			return String((spec as Dictionary).get("path", VICTORY_PHOTO_DEFAULT))
	return VICTORY_PHOTO_DEFAULT


## 奥义演出全屏图：玩家导入的优先，其次按 victory_photo_id 取内置那张。
static func victory_photo_texture() -> Texture2D:
	if not custom_cine_path.is_empty():
		var tex: Texture2D = null
		if _theme_bg_cache.has(custom_cine_path):
			tex = _theme_bg_cache[custom_cine_path] as Texture2D
		else:
			tex = _load_image_texture(custom_cine_path)
		if tex != null:
			return tex
	return _load_image_texture(victory_photo_path())


## 导入自定义背景 / 奥义图（复制到 user://custom/，不直接引用玩家原路径）。
## kind: "bg" = 背景图（同时把主题切到「自定义」），"cine" = 奥义演出照片。
static func import_custom_image(src: String, kind: String) -> int:
	if kind != "bg" and kind != "cine":
		return ERR_INVALID_PARAMETER
	var ext := src.get_extension().to_lower()
	if not (ext in ["png", "jpg", "jpeg", "webp", "bmp"]):
		return ERR_INVALID_PARAMETER
	var data := FileAccess.get_file_as_bytes(src)
	if data.is_empty():
		return ERR_FILE_CANT_READ
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CUSTOM_IMAGE_DIR))
	var stem := "custom_bg" if kind == "bg" else "custom_cine"
	for e in ["png", "jpg", "jpeg", "webp", "bmp"]:
		var old := CUSTOM_IMAGE_DIR + "/" + stem + "." + String(e)
		if FileAccess.file_exists(old):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(old))
	var dst := CUSTOM_IMAGE_DIR + "/" + stem + "." + ext
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return ERR_CANT_CREATE
	f.store_buffer(data)
	f = null
	if kind == "bg":
		custom_bg_path = dst
		bg_theme = "custom"
	else:
		custom_cine_path = dst
	_theme_bg_cache.clear()
	return OK


## 恢复内置背景 / 奥义图：删掉导入的副本并清空设置。
static func clear_custom_image(kind: String) -> void:
	var p := custom_bg_path if kind == "bg" else custom_cine_path
	if p.begins_with(CUSTOM_IMAGE_DIR + "/") and FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	if kind == "bg":
		custom_bg_path = ""
		if bg_theme == "custom":
			bg_theme = "aurora"
	else:
		custom_cine_path = ""
	_theme_bg_cache.clear()

## AI 强度档位（从弱到强）。全部为纯本地推理，不调用任何外部服务：
##   easy   = 简化启发式（不启用卡组策略）
##   guard  = BC 克隆 + 启发式守卫（标准档）：老师动作落在 BC top-2 内就保留老师，
##            否则用 BC。2026-11-20 A/B 实测与启发式统计持平（48.8% ±2.0）。
##   ppo    = PPO 策略（专家档）：2026-11-21 对启发式 64.9%（2400 局 ±2.0），
##            策略头导出为 data/policy_bc/model_ppo.json，GDScript 贪心推理。
## guard 需要 data/policy_bc/model.json，ppo 需要 model_ppo.json；缺权重回落启发式。
## normal = 纯启发式 + 卡组策略（内部档位，不在玩家列表；训练/评估默认）；
## bcg / bc = 旧档位名（守卫 / 纯 BC），保留给无头评估、固定锚点与旧存档迁移。
## 旧的训练型（learned）打分器只保留给无头推演/数据管线，不再出现在玩家难度列表。
## need / latency 是给玩家看的性能口径。
## 2026-11-26 产品分层改名：入门 → 标准（完整启发式）、BC → 强化、PPO → 专家。
## key 保持不变（easy/guard/ppo），旧存档与训练成果归属不受影响。
const AI_TIERS := [
	{"key": "easy", "label": "标准",
		"need": "无需模型文件（完整启发式）", "latency": "10–60ms/步"},
	{"key": "guard", "label": "强化",
		"need": "需该对手卡组已登记 BC 训练成果；缺失不可选", "latency": "20–80ms/步"},
	{"key": "ppo", "label": "专家 · PPO",
		"need": "需该对手卡组已登记 PPO 训练成果；专家为 pre-PIMC 纯 PPO",
		"latency": "20–80ms/步"},
	{"key": "league", "label": "联赛 · PIMC",
		"need": "需该对手卡组已登记 PPO 训练成果；标准格式下关键待决跑 4 世界 PIMC",
		"latency": "约 150ms/步（PIMC）"},
	{"key": "claude", "label": "Claude",
		"need": "需本机启动 tools/llm_bridge.py；LLM 只接管主阶段动作",
		"latency": "约 5s/步（异步）"},
]

static func ai_tier() -> Dictionary:
	for t in AI_TIERS:
		if String((t as Dictionary).get("key", "")) == ai_strength:
			return t as Dictionary
	return AI_TIERS[0] as Dictionary


static func ai_tier_mode() -> String:
	return String(ai_tier().get("mode", "off"))


static var ai_strength: String = "ppo"

## 音乐偏好（settings.cfg [audio]）：内置 BGM / 玩家导入。
## music_mode: "builtin" = assets/audio/music 下的菜单/战斗曲；
##             "custom"  = 玩家导入到 user://music/ 的文件（大厅与战斗共用）。
static var music_enabled: bool = true
## BGM 默认偏轻：35% 线性音量 + MusicDirector 的 -2dB 总线余量，避免盖过音效。
static var music_volume: float = 0.35
static var music_mode: String = "builtin"
static var music_custom_path: String = ""
## 按场景分别选择内置曲目：空 = 用该场景的默认曲
## （大厅 menu / 战斗 battle，缺失时 theme 兜底）；非空 = 固定播这一首。
static var music_track_menu: String = ""
static var music_track_battle: String = ""
## 音效风格（settings.cfg [audio] sfx_profile）：
## "ink" = 纸/木/石/竹的水墨音色（默认）；
## "arcade" = 方波扫频的电玩音色（2026-11-25 由旧值 "esports" 重命名迁移）；
## "crystal" = 非谐波泛音簇 + 微失谐拍频的通透水晶音色（2026-11-27 替换旧 "arena" 电竞档）；
## "lol" = 整数谐波叠音 + 魔法扫频 + 和弦 stinger 的魔幻史诗音色（2026-11-30 新增第四档）。
## AudioDirector 读取后切换合成器；旧存档无该键时回落 ink。
static var sfx_profile: String = "ink"


## 曲目名只接受纯文件名；含路径分隔符/上跳/盘符的一律丢弃。
static func _clean_track_name(v: Variant) -> String:
	var t := String(v)
	if t.contains("/") or t.contains("\\") or t.contains("..") or t.contains(":"):
		return ""
	return t


static func load_settings() -> void:
	_settings_loaded = true
	_repair_fields.clear()
	var cf := ConfigFile.new()
	if cf.load(_settings_path()) != OK:
		# 首次安装：用随包的构建机用户设置作为默认（主题 / AI 档位 / 音乐音量）。
		# 不立即写 user://settings.cfg；玩家第一次改设置时再落盘。
		if cf.load(SEED_SETTINGS) != OK:
			_loaded_snapshot = _snapshot()
			return
	var wm := String(cf.get_value("display", "window_mode", "windowed"))
	window_mode = wm if (wm == "windowed" or wm == "fullscreen") else "windowed"
	if window_mode != wm:
		_repair_fields["window_mode"] = true
	var ws: Variant = cf.get_value("display", "window_size", Vector2i.ZERO)
	if ws is Vector2i:
		window_size = ws
	elif ws is Vector2:
		window_size = Vector2i(ws)
	else:
		window_size = Vector2i.ZERO
		_repair_fields["window_size"] = true
	var m := String(cf.get_value("input", "play_mode", "click"))
	play_mode = m if (m == "click" or m == "drag") else "click"
	if play_mode != m:
		_repair_fields["play_mode"] = true
	var md := String(cf.get_value("display", "might_mode", "always"))
	might_display = md if (md == "always" or md == "changed") else "always"
	if might_display != md:
		_repair_fields["might_display"] = true
	var rp := String(cf.get_value("input", "reaction_points", "all"))
	reaction_points = rp if (rp == "all" or rp == "key") else "all"
	if reaction_points != rp:
		_repair_fields["reaction_points"] = true
	var tp_v: Variant = cf.get_value("input", "target_picker", true)
	if tp_v is bool:
		target_picker = tp_v
	else:
		target_picker = true
		_repair_fields["target_picker"] = true
	var mp_v: Variant = cf.get_value("input", "manual_power_pay", true)
	if mp_v is bool:
		manual_power_pay = mp_v
	else:
		manual_power_pay = true
		_repair_fields["manual_power_pay"] = true
	var mm_v: Variant = cf.get_value("input", "manual_mana_pay", true)
	if mm_v is bool:
		manual_mana_pay = mm_v
	else:
		manual_mana_pay = true
		_repair_fields["manual_mana_pay"] = true
	var bt := String(cf.get_value("display", "bg_theme", "aurora"))
	var ok_bt := false
	for t in BG_THEMES:
		if String((t as Dictionary).get("id", "")) == bt:
			ok_bt = true
			break
	bg_theme = bt if ok_bt else "aurora"
	if bg_theme != bt:
		_repair_fields["bg_theme"] = true
	# 导入的自定义图只接受 user://custom/ 下的副本；文件丢了就回退内置，避免空屏。
	var cbp := String(cf.get_value("display", "custom_bg_path", ""))
	custom_bg_path = cbp if cbp.begins_with(CUSTOM_IMAGE_DIR + "/") else ""
	if custom_bg_path != cbp:
		_repair_fields["custom_bg_path"] = true
	var ccp := String(cf.get_value("display", "custom_cine_path", ""))
	custom_cine_path = ccp if ccp.begins_with(CUSTOM_IMAGE_DIR + "/") else ""
	if custom_cine_path != ccp:
		_repair_fields["custom_cine_path"] = true
	if bg_theme == "custom" and not FileAccess.file_exists(custom_bg_path):
		bg_theme = "aurora"
		_repair_fields["bg_theme"] = true
	if not custom_cine_path.is_empty() and not FileAccess.file_exists(custom_cine_path):
		custom_cine_path = ""
		_repair_fields["custom_cine_path"] = true
	# 内置奥义图：只认清单里有的 id，未知值回退默认那张。
	var vp_id := String(cf.get_value("display", "victory_photo_id", VICTORY_PHOTO_DEFAULT_ID))
	# 旧存档迁移：没有 victory_photo_default_v 键 = 改默认图之前写下的存档。
	# 其中 id=v2 只是「当时的默认值」，不是玩家主动选择 → 迁回最早那张 v1。
	var vp_dv := int(cf.get_value("display", "victory_photo_default_v", 1))
	if vp_dv < victory_photo_default_v:
		if vp_id == "v2":
			vp_id = VICTORY_PHOTO_DEFAULT_ID
			_repair_fields["victory_photo_id"] = true
		_repair_fields["victory_photo_default_v"] = true
	var vp_ok := false
	for spec in VICTORY_PHOTOS:
		if String((spec as Dictionary).get("id", "")) == vp_id:
			vp_ok = true
			break
	victory_photo_id = vp_id if vp_ok else VICTORY_PHOTO_DEFAULT_ID
	if not vp_ok:
		_repair_fields["victory_photo_id"] = true
	var vc_v: Variant = cf.get_value("display", "victory_cine", true)
	if vc_v is bool:
		victory_cine = vc_v
	else:
		victory_cine = true
		_repair_fields["victory_cine"] = true
	var vf_v: Variant = cf.get_value("display", "victory_fx", true)
	if vf_v is bool:
		victory_fx = vf_v
	else:
		victory_fx = true
		_repair_fields["victory_fx"] = true
	var vfs_v: Variant = cf.get_value("display", "victory_fx_style", VICTORY_FX_INK)
	if vfs_v is int or vfs_v is float:
		victory_fx_style = clampi(int(vfs_v), VICTORY_FX_GOLD, VICTORY_FX_INK)
	else:
		victory_fx_style = VICTORY_FX_INK
		_repair_fields["victory_fx_style"] = true
	var vc_raw := String(cf.get_value("display", "victory_caption", VICTORY_CAPTION_DEFAULT)).strip_edges()
	if vc_raw == "":
		vc_raw = VICTORY_CAPTION_DEFAULT
	# 上限 30 字：字幕条宽 1240px、46px 字号下单行最多约 25 个全角字，超出会被压行。
	victory_caption = vc_raw.substr(0, 30)
	# ---- 动画与特效总控 / UI 皮肤（旧存档没有这些键时用默认值 true / star）----
	# 逐项显式读写（不用 set()：静态变量不走实例属性表）。
	var fxm_v: Variant = cf.get_value("display", "fx_master", true)
	if fxm_v is bool:
		fx_master = fxm_v
	else:
		fx_master = true
		_repair_fields["fx_master"] = true
	var fxb_v: Variant = cf.get_value("display", "fx_battle", true)
	if fxb_v is bool:
		fx_battle = fxb_v
	else:
		fx_battle = true
		_repair_fields["fx_battle"] = true
	var fxa_v: Variant = cf.get_value("display", "fx_ambient", true)
	if fxa_v is bool:
		fx_ambient = fxa_v
	else:
		fx_ambient = true
		_repair_fields["fx_ambient"] = true
	var fxc_v: Variant = cf.get_value("display", "fx_card_anim", true)
	if fxc_v is bool:
		fx_card_anim = fxc_v
	else:
		fx_card_anim = true
		_repair_fields["fx_card_anim"] = true
	var fxu_v: Variant = cf.get_value("display", "fx_ui_motion", true)
	if fxu_v is bool:
		fx_ui_motion = fxu_v
	else:
		fx_ui_motion = true
		_repair_fields["fx_ui_motion"] = true
	var fxs_v: Variant = cf.get_value("display", "fx_shake", true)
	if fxs_v is bool:
		fx_shake = fxs_v
	else:
		fx_shake = true
		_repair_fields["fx_shake"] = true
	var skin_raw := String(cf.get_value("display", "ui_skin", UI_SKIN_STAR))
	ui_skin = skin_raw if (skin_raw == UI_SKIN_CLASSIC or skin_raw == UI_SKIN_STAR) else UI_SKIN_STAR
	if ui_skin != skin_raw:
		_repair_fields["ui_skin"] = true
	# 音乐设置（旧存档没有这些键时用默认值）。
	var me_v: Variant = cf.get_value("audio", "music_enabled", true)
	if me_v is bool:
		music_enabled = me_v
	else:
		music_enabled = true
		_repair_fields["music_enabled"] = true
	var mv_v: Variant = cf.get_value("audio", "music_volume", 0.35)
	if mv_v is float or mv_v is int:
		music_volume = clampf(float(mv_v), 0.0, 1.0)
	else:
		music_volume = 0.35
		_repair_fields["music_volume"] = true
	var mm := String(cf.get_value("audio", "music_mode", "builtin"))
	music_mode = "custom" if mm == "custom" else "builtin"
	if music_mode != mm:
		_repair_fields["music_mode"] = true
	var mcp := String(cf.get_value("audio", "music_custom_path", ""))
	music_custom_path = mcp if mcp.begins_with("user://music/") else ""
	if music_custom_path != mcp:
		_repair_fields["music_custom_path"] = true
	# 内置曲目名：只接受纯文件名（防存档被改成路径）；文件不存在时播放端自动跳过。
	# 旧存档只有一个 music_track（大厅/战斗共用），迁移时同时写给两个场景。
	var legacy_track := _clean_track_name(cf.get_value("audio", "music_track", ""))
	var mtm_raw := String(cf.get_value("audio", "music_track_menu", legacy_track))
	var mtb_raw := String(cf.get_value("audio", "music_track_battle", legacy_track))
	music_track_menu = _clean_track_name(mtm_raw)
	music_track_battle = _clean_track_name(mtb_raw)
	if music_track_menu != mtm_raw:
		_repair_fields["music_track_menu"] = true
	if music_track_battle != mtb_raw:
		_repair_fields["music_track_battle"] = true
	# 音效风格：旧存档无该键时用默认水墨；非法值修复后写回。
	# 迁移链：2026-11-25 前 "esports" = 方波扫频音色 → 更名 "arcade"；
	# 2026-11-27 "arena"（电竞·燃）被删除，第三档由 "crystal"（水晶·透）接替。
	# 旧 arena 存档映射到 crystal：保留玩家"选了第三档"的意图，不静音、不误落回水墨。
	var sp_raw := String(cf.get_value("audio", "sfx_profile", "ink"))
	if sp_raw == "esports":
		sp_raw = "arcade"
		_repair_fields["sfx_profile"] = true
	elif sp_raw == "arena":
		sp_raw = "crystal"
		_repair_fields["sfx_profile"] = true
	sfx_profile = sp_raw if (sp_raw == "ink" or sp_raw == "arcade" or sp_raw == "crystal" or sp_raw == "lol") else "ink"
	if sfx_profile != sp_raw:
		_repair_fields["sfx_profile"] = true
	var st := String(cf.get_value("ai", "strength", "ppo"))
	# 旧存档迁移：normal/bcg 是标准守卫的旧名 → guard；bc（纯克隆）→ 专家 PPO。
	if st == "normal" or st == "bcg":
		st = "guard"
	elif st == "bc":
		st = "ppo"
	var ok_st := false
	for t in AI_TIERS:
		if String((t as Dictionary).get("key", "")) == st:
			ok_st = true
			break
	ai_strength = st if ok_st else "ppo"
	if ai_strength != st:
		_repair_fields["ai_strength"] = true
	_loaded_snapshot = _snapshot()


static func _snapshot() -> Dictionary:
	return {
		"play_mode": play_mode,
		"window_mode": window_mode,
		"window_size": window_size,
		"might_display": might_display,
		"reaction_points": reaction_points,
		"target_picker": target_picker,
		"manual_power_pay": manual_power_pay,
		"manual_mana_pay": manual_mana_pay,
		"bg_theme": bg_theme,
		"custom_bg_path": custom_bg_path,
		"custom_cine_path": custom_cine_path,
		"victory_photo_id": victory_photo_id,
		"victory_photo_default_v": victory_photo_default_v,
		"victory_cine": victory_cine,
		"victory_fx": victory_fx,
		"victory_fx_style": victory_fx_style,
		"victory_caption": victory_caption,
		"fx_master": fx_master,
		"fx_battle": fx_battle,
		"fx_ambient": fx_ambient,
		"fx_card_anim": fx_card_anim,
		"fx_ui_motion": fx_ui_motion,
		"fx_shake": fx_shake,
		"ui_skin": ui_skin,
		"ai_strength": ai_strength,
		"music_enabled": music_enabled,
		"music_volume": music_volume,
		"music_mode": music_mode,
		"music_custom_path": music_custom_path,
		"music_track_menu": music_track_menu,
		"music_track_battle": music_track_battle,
		"sfx_profile": sfx_profile,
	}


static func save_settings() -> void:
	if not _settings_loaded:
		push_warning("AppState.save_settings() 在未 load_settings() 的进程里被调用，"
			+ "已跳过以免把默认值覆盖到玩家设置。请先调用 load_settings()。")
		return
	var cf := ConfigFile.new()
	cf.load(_settings_path())  # 文件不存在也无妨：保留将来可能加入的其它节
	var cur := _snapshot()
	var entries := [
		["input", "play_mode", "play_mode"],
		["display", "window_mode", "window_mode"],
		["display", "window_size", "window_size"],
		["display", "might_mode", "might_display"],
		["input", "reaction_points", "reaction_points"],
		["input", "target_picker", "target_picker"],
		["input", "manual_power_pay", "manual_power_pay"],
		["input", "manual_mana_pay", "manual_mana_pay"],
		["display", "bg_theme", "bg_theme"],
		["display", "custom_bg_path", "custom_bg_path"],
		["display", "custom_cine_path", "custom_cine_path"],
		["display", "victory_photo_id", "victory_photo_id"],
		["display", "victory_photo_default_v", "victory_photo_default_v"],
		["display", "victory_cine", "victory_cine"],
		["display", "victory_fx", "victory_fx"],
		["display", "victory_fx_style", "victory_fx_style"],
		["display", "victory_caption", "victory_caption"],
		["display", "fx_master", "fx_master"],
		["display", "fx_battle", "fx_battle"],
		["display", "fx_ambient", "fx_ambient"],
		["display", "fx_card_anim", "fx_card_anim"],
		["display", "fx_ui_motion", "fx_ui_motion"],
		["display", "fx_shake", "fx_shake"],
		["display", "ui_skin", "ui_skin"],
		["ai", "strength", "ai_strength"],
		["audio", "music_enabled", "music_enabled"],
		["audio", "music_volume", "music_volume"],
		["audio", "music_mode", "music_mode"],
		["audio", "music_custom_path", "music_custom_path"],
		["audio", "music_track_menu", "music_track_menu"],
		["audio", "music_track_battle", "music_track_battle"],
		["audio", "sfx_profile", "sfx_profile"],
	]
	for e in entries:
		var section := String(e[0])
		var key := String(e[1])
		var field := String(e[2])
		# 只写「本进程改过」或「文件里还没有」的键；未改动的字段保留磁盘现值，
		# 这样调试探针/另一个实例不会把玩家刚改的设置覆盖回去。
		if not cf.has_section_key(section, key) \
				or not _loaded_snapshot.has(field) \
				or _loaded_snapshot[field] != cur[field] \
				or _repair_fields.has(field):
			cf.set_value(section, key, cur[field])
	var err := cf.save(_settings_path())
	if err != OK:
		push_warning("AppState.save_settings() 写入失败（err=%d）：%s" % [err, _settings_path()])
		return
	_loaded_snapshot = cur
	_repair_fields.clear()


static func play_mode_label() -> String:
	return "拖曳" if play_mode == "drag" else "点击"


static func might_mode_label() -> String:
	return "变化时" if might_display == "changed" else "常驻"


static func clear_custom() -> void:
	use_custom = false
	deck = []
	sideboard = []
	opp_deck = []
	opp_runes = []
	opp_battlefields = []
	opp_sideboard = []
	opp_deck_name = ""
	opp_legend = ""
	opp_legend_id = ""
	opp_hero_id = ""
	opp_legend_effect = ""
	neeko_legends = []
	opp_neeko_legends = []
	runes = []
	battlefields = []
	deck_name = ""
	legend_id = ""
	hero_id = ""
	deck_pool_id = ""
	pregame_pending = false


## 对战页启动时读取一次，生成 BattleSim 的 custom 参数。
## mode 始终带上（从开始页进入时就确定 AI / 热座）；卡组只在自建时带上。
static func battle_setup() -> Dictionary:
	# format 必须带进对局：BattleSim 要据此过滤禁卡战场（否则 AI 会拿被禁的战场）。
	var out := {"mode": mode, "format": format, "ai_strength": ai_strength}
	if use_custom and not deck.is_empty():
		out["deck"] = deck.duplicate()
		if not sideboard.is_empty():
			out["sideboard"] = sideboard.duplicate()
	if not opp_deck.is_empty():
		out["opp_deck"] = opp_deck.duplicate()
		out["opp_runes"] = opp_runes.duplicate(true)
		if not opp_battlefields.is_empty():
			out["opp_battlefields"] = opp_battlefields.duplicate()
		if not opp_sideboard.is_empty():
			out["opp_sideboard"] = opp_sideboard.duplicate()
		if opp_legend != "":
			out["opp_legend"] = opp_legend
		if opp_legend_id != "":
			out["opp_legend_id"] = opp_legend_id
		if opp_hero_id != "":
			out["opp_hero_id"] = opp_hero_id
		if opp_legend_effect != "":
			out["opp_legend_effect"] = opp_legend_effect
	# 这三项不再嵌套在「有对手卡组」分支里：不选对手卡组时同样要带齐
	# （此前 runes/battlefields/legend_id 全被吞掉，传奇与符文落回默认）
	if not neeko_legends.is_empty():
		out["neeko_legends"] = neeko_legends.duplicate()
	if not opp_neeko_legends.is_empty():
		out["opp_neeko_legends"] = opp_neeko_legends.duplicate()
	if not runes.is_empty():
		out["runes"] = runes.duplicate(true)
	if not battlefields.is_empty():
		out["battlefields"] = battlefields.duplicate()
	if legend_id != "":
		out["legend_id"] = legend_id
	return out