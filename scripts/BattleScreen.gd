extends Control
## 回合制战棋原型的可交互界面（纯代码建 UI）。
## 布局语言参考官方客户端：大留白画布 / 极淡分区带 / 四角 HUD / 底部手牌 / 小传奇卡。
## 规则全部委托 scripts/BattleSim.gd；本文件只负责渲染、输入与 AI 节拍。

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const SCREEN_INPUT := preload("res://scripts/BattleScreenInput.gd")
const SCREEN_RENDER := preload("res://scripts/BattleScreenRender.gd")
const SCREEN_PICK_FLOW := preload("res://scripts/BattleScreenPickFlow.gd")
const SCREEN_INTERACTION := preload("res://scripts/BattleScreenInteraction.gd")
const SCREEN_UNDO := preload("res://scripts/BattleScreenUndo.gd")
const SCREEN_MANUAL_PAY := preload("res://scripts/BattleScreenManualPay.gd")
const SCREEN_FLOAT := preload("res://scripts/BattleScreenFloatText.gd")
const SCREEN_OVERLAY := preload("res://scripts/BattleScreenOverlay.gd")
const SCREEN_HAND := preload("res://scripts/BattleScreenHand.gd")
const SCREEN_RAILS := preload("res://scripts/BattleScreenRails.gd")
const SCREEN_HUD := preload("res://scripts/BattleScreenHud.gd")
const SCREEN_BG := preload("res://scripts/BattleScreenBackground.gd")
const UiText := preload("res://scripts/UiText.gd")
const LlmPilot := preload("res://scripts/LlmPilot.gd")
## 交互策略集中层：能不能拖 / 点 / 右键待命，统一问这里（官方 getHandCardGesturePolicy）
const InteractionPolicy := preload("res://scripts/InteractionPolicy.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")
const StarFx := preload("res://scripts/StarFx.gd")
const BattleSave := preload("res://scripts/BattleSave.gd")
const SeedCode := preload("res://scripts/SeedCode.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")
const ReplayInsights := preload("res://scripts/ReplayInsights.gd")
const ReplayInsightsPanel := preload("res://scripts/ReplayInsightsPanel.gd")

const DESIGN_W := 1920.0
const DESIGN_H := 1080.0
const W := 7
const H := 7
const BF_ROW := 3
const RIFT := 3
const DEPLOY := [5, 1]
# 第 21 批：彻底重排为「顶部看板 + 全宽战场 + 底部仪表盘」。
#   顶部：我方身份 | 回合/资源/战场控制 | 敌方身份 + 敌方手牌
#   中部：棋盘接近全宽（1330×764）
#   底部：左侧符文卡图托盘 | 中央手牌（上方装备条）| 右侧指令区
const LEFT_X := 10.0
const LEFT_W := 190.0
# 190→208：左缘缩进，避开敌方案落组（英雄/弃牌堆最右到 x200，留 8px 缝）——
# 维护者 2026-11-16：不要和敌方传奇区域重叠。
const BOARD_X := 208.0
const BOARD_Y := 100.0
# 171→188→185.4：棋盘右扩吃掉与右栏的大空隙（右缘 1387→1506），
# 左缘又缩进避让敌方案落组（208 起）——格宽随之微收保住右缘 ~1506。
const CELL_W := 185.4
const CELL_H := 110.0
# 大本营行永远不放单位（可达行只有部署/推进/战场），压扁它给战场腾出 Y 轴空间。
const BASE_H := 24.0
# 战场高度：两排标准卡（128×176）上下贴边（敌上我下），366→356 维护者要求整体压一点。
const BF_H := 356.0
# 部署/推进行压扁（单位都在基地带里渲染，这两行只是位置数学用的「距离」行）
const ROW_STEP_H := 84.0
const ROW_ADV_H := 56.0
# 统一中间尺寸：装备 / 符文共用同一张卡（106×146）。
const CARD_MID_W := 106.0
const CARD_MID_H := 146.0
# 标准单位卡尺寸：维护者 2026-11-19「战场中央卡图偏小、留白过多」→
# 单位从中间尺寸 106×146 放大到 120×165（与手牌 128×176 同 0.727 比例，
# 仍略小于手牌保持层级）。装备/符文维持中间尺寸，重新拉开主次。
const UNIT_W := 120.0
const UNIT_H := 165.0
# [部署] 装备缩略牌：贴战场内缘竖排，比手牌小一号
# （2026-11-24 维护者：「统一改在战场外侧，且稍微缩小一点」；
#  2026-11-30 与待命区对调，改贴内缘——外侧留给待命卡，避免被链窗盖住）。
const DEPLOYED_GEAR_SCALE := 0.70
# 战场卡（横版）标准尺寸：与战场原图 1040×744 等比，_build_bf_art 使用
const BF_CARD_W := 184.0
const BF_CARD_H := 132.0
# 右栏收窄右移（维护者 2026-11-15：缩小战报宽度，给游戏区域让位置）：
# 右缘保持 1908，左缘 1580→1620，棋盘与右栏之间的空档变宽
const RIGHT_X := 1620.0
const RIGHT_W := 288.0
const HAND_X := 210.0
const HAND_Y := 844.0
const HAND_W := 1178.0
# 与左右侧栏同底（694 + 380 = 1074），三块面板齐平
const HAND_H := 230.0
const HAND_CARD_W := 128.0
const HAND_CARD_H := 176.0
# 扇形手牌：两侧卡片沿弧线下沉的最大距离（手牌容器要高这么多才能不顶出面板）
const HAND_FAN_DROP := 20.0
# 扇形最大半张角（度）与单张之间的角度步长（度）：牌少时按步长，牌多时压到封顶角
const HAND_FAN_STEP := 3.6
const HAND_FAN_MAX_SPAN := 26.0
# 左右两条侧栏：右栏从 694 上移到 628（顶上让出的空间来自缩高的战报），
#   内部竖排「结束回合 → 传奇/英雄 → 抽牌/弃牌堆」成一组（LoR 参考图排法）
const SIDE_Y := 628.0
const SIDE_H := 446.0
# 符文托盘：4 列 × 3 行（12 格），格 52×72 接近卡面比例，比旧的 30×41 大 3 倍面积。
const RUNE_COLS := 3
const RUNE_ROWS := 4
const RUNE_SLOT_W := 76.0
const RUNE_SLOT_H := 106.0
# 纵向堆叠的最大展开高度（12 张时自动收拢步进，少时松开）
const RUNE_COL_MAX_H := 480.0
# 参考客户端底部条：已召出的符文横排成网格，落在左侧「符文资源区」内，
# 不再沿棋盘左缘竖着堆一长列（那样会盖住左侧积分轨）。
# 符文栏：参考客户端的符文是「贴着基地带横排的大卡」，不是塞在左栏的小格子里。
# 我方放在棋盘左下空地，对手放在右上（绕棋盘中心 180° 对称），双方一眼可比。
# 跟棋盘左缘走（BOARD_X+10）：棋盘左缘 190→208 后同步右移
const RUNE_ZONE_X := 218.0
# 578→566：棋盘压扁后基地带（_row_y(4)..板底）整体上移，符文卡贴着新基地带上沿摆
const RUNE_ZONE_Y := 566.0
# 2026-12-02 维护者：缩小符文区、让单位区更宽。640→470 让出 170px 给基地单位带；
# 符文改靠更紧的叠放（见 RUNE_RACK_STEP_X/MIN_STEP）保证 12 枚仍可一眼数清。
const RUNE_ZONE_W := 470.0
const RUNE_ZONE_H := 252.0
# 符文栏：参考客户端的符文是「贴着基地带横排的大卡」，不是塞在左栏的小格子里。
# 我方放在棋盘左下空地，对手放在右上（绕棋盘中心 180° 对称），双方一眼可比。
# 小卡统一规格：传奇 / 英雄 / 牌堆共用同一张「标准小卡」84×116。
# （符文与基地装备已改用 CARD_MID 中间尺寸，见文件上方常量。）
const CARD_SMALL_W := 84.0
const CARD_SMALL_H := 116.0
# 选目标指向线的吸附半径：略大于单位卡半对角线（√(120²+165²)/2 ≈ 102），
# 保证鼠标压在卡面任意位置时都能吸到卡中心，鼠标停在卡边空地也能磁性咬住。
const TARGET_SNAP_R := 104.0
# 模态弹窗操作按钮统一高度（维护者 2026-11-25：全部弹窗按钮大小一致、尤其让过加高）。
# 旧代码 30/34/38/42/44 混杂，观感零碎且触控偏小；统一到 52 后桌面=手机=52，
# _btn 的字号按 bh*0.40 自动升到 19px，不再出现「按钮大字小」。
# 注意：主界面常驻按钮（结束回合/菜单/replay 条）不在此列，它们另有尺寸口径。
const DIALOG_BTN_H := 52.0

## 点击命中调试：排查「单位卡点不到」时置 true —— 每次命中单位卡会打印
## uid / 位置 / 卡片 global_rect / 事件坐标，便于对照视觉与可点矩形。默认关闭。
const CLICK_DEBUG := false
# 符文卡槽 = 中间尺寸卡，单排铺开（维护者拍板：数量多时加强堆叠，不许排两排）。
# RUNE_RACK_STEP_X 是「宽松步进」（≤6 枚时基本不叠压）；超过 6 枚按区宽自动收拢，
# 12 枚全出场时步进压到 ~47px，每枚只露左侧窄条 —— 牌越厚叠得越紧。
const RUNE_RACK_SLOT_W := CARD_MID_W
const RUNE_RACK_SLOT_H := CARD_MID_H
# 2026-12-02 维护者：符文叠放程度增加。宽松步进 53→38（每枚叠露约 1/3 卡宽），
# 下限 24→14（区宽缩到 470 后 12 枚仍能全排下，每枚露窄条但颜色可辨）。
const RUNE_RACK_STEP_X := 38.0
const RUNE_RACK_MIN_STEP := 14.0
# 右侧统计列（符文区标题 / 法力 / 符能）宽度
const RUNE_STAT_W := 190.0
# 对手符文栏：与 RUNE_ZONE_* 同尺寸，落在敌方基地带（绕棋盘中心 180° 对称）
# 98→46：敌方基地带压扁后上移，符文卡（区相对 y60 起）贴着新带上沿；仍低于敌方手牌下缘(~96)
# 右对齐到棋盘右缘（1506-470-8=1028），不再居中；右侧记录栏从 1620 起，
# 中间留 112px 呼吸位，既不压敌方符文堆（x1520），也不压战报栏。
const FOE_RUNE_X := 1028.0
const FOE_RUNE_Y := 46.0
# 底部资源条分区线：把「符文区 / 手牌 / 牌堆 / 指令」在棋盘下沿切开
const ZONE_LINE_Y := 868.0
# 右下角英雄/传奇卡图：与牌堆同用标准小卡（84×116）。
const HERO_SLOT_W := CARD_SMALL_W
# 装备区（基地带右段）：卡图中间尺寸起排，牌多时等比收窄；这段宽度基地单位要腾出来
const GEAR_ZONE_RESERVE := 380.0
## 敌方装备区：贴敌方基地最左，让开右上符文区与左上传奇/英雄组。
const FOE_GEAR_W := 210.0
const HERO_SLOT_H := CARD_SMALL_H
# 指示物内部 id → 官方 token 卡图 id（金币在官方卡表里有正式卡面）。
const TOKEN_ART := {
	"coin_token": "unl-t05",
}
# 单位指示物按卡名映射到官方 token 卡图（指示物本身 cid 为空）。
# 唯一数据源在规则层：结算呈现事件也要用它，UI 不再单独维护一份。
const TOKEN_UNIT_ART := BattleSim.TOKEN_UNIT_ART

# ---- 墨玉（Ink Jade）色板 ----
# 原则：UI 底色一律低饱和，画面里唯一的彩色主角必须是卡牌。
# 旧版"深海军蓝 + 鲜蓝强调"与卡牌的高饱和彩色互相抢，越看越闷，故整体改为青墨。
const C_GOLD := Color(0.90, 0.76, 0.42)        # 老金：只用于徽记、关键数值与主按钮
const C_GOLD_HI := Color(1.0, 0.95, 0.80)
const C_JADE := Color(0.46, 0.74, 0.72)        # 青玉：符能 / 加成
const C_VERMILION := Color(0.90, 0.44, 0.42)   # 朱砂：对手 / 危险
const C_P0 := Color(0.44, 0.70, 0.99)          # 我方 = 去饱和蓝
const C_P1 := Color(0.90, 0.44, 0.42)          # 对手 = 朱砂
const C_TEXT := Color(0.93, 0.95, 0.98)
const C_MUTED := Color(0.68, 0.77, 0.90)
const C_DIM := Color(0.46, 0.55, 0.68)
const C_PANEL := Color(0.098, 0.146, 0.242, 0.90)
const C_EDGE := Color(0.66, 0.80, 1.0, 0.16)   # 极淡描边：靠光分层，不靠框

# ---------------- 卡套 / 积分轨道 美术（RiftAtlas 默认样式，5:7 卡背 + 墨迹轨道） ----------------
const TEX_CARDBACK_DECK := preload("res://assets/ui/cardbacks/cardback_blue.png")   # 卡牌牌堆
const TEX_CARDBACK_RUNE := preload("res://assets/ui/cardbacks/cardback_white.png")  # 符文牌堆
const TEX_CARDBACK_BF := preload("res://assets/ui/cardbacks/cardback_black.png")    # 战场牌堆（暂未启用）
const TEX_RAIL_DISK := preload("res://assets/ui/points_rail/rail_disk.png")   # 节点亮度蒙版
const TEX_RAIL_GLOW := preload("res://assets/ui/points_rail/rail_glow.png")   # 节点光环
const TEX_SCORE_RING := preload("res://assets/ui/points_rail/score_ring.png") # 计分节点玻璃金环外框
## 符能图标（选项按钮 / 支付弹窗内联）：按领域取官方符能图。
## "rainbow" = 任意色（[A] / 金币 / 未指定领域的符能费）。
const RUNE_ICON_TEX := {
	"fury": preload("res://assets/ui/runes/rune_fury.png"),
	"calm": preload("res://assets/ui/runes/rune_calm.png"),
	"mind": preload("res://assets/ui/runes/rune_mind.png"),
	"body": preload("res://assets/ui/runes/rune_body.png"),
	"chaos": preload("res://assets/ui/runes/rune_chaos.png"),
	"order": preload("res://assets/ui/runes/rune_order.png"),
	"rainbow": preload("res://assets/ui/runes/rune_rainbow.png"),
}

## 积分轨道几何：9 个节点（0 分在底、8 分在顶）左右交错串成一条上行路径。
## 摆幅 24 = 恰好让相邻圆片在纵向上叠一点点，读起来才像"一路台阶"而不是"一串珠子"。
## 整体从 500 高缩到 360 高：轨道是信息刻度不是主角，不应占掉半屏（维护者反馈）。
const RAIL_GOAL := 8
const RAIL_R := 22.0
const RAIL_AMP := 24.0
const RAIL_PAD := 26.0
const RAIL_LEFT_X := 8.0
# 1408→1512：棋盘加宽后右轨贴住右栏左缘（节点 1524..1616，右栏 1620），中间不留大空档
const RAIL_X := 1512.0
# 2026-11-16：230→400 —— 左上角让给敌方传奇/牌堆竖排组（y4..262），轨道整体下移
# 2026-11-20：400→360 —— 双方轨道整体上移一点；轨底腾出的空间给「经验」计数器
const RAIL_Y := 360.0
const RAIL_W := 116.0
const RAIL_H := 360.0
const PILE_X := 1632.0
# 牌堆与英雄/传奇统一用标准小卡 84×116（2026-11-16：全部对齐基地装备大小）。
# 排法按参考客户端（维护者 2026-11-15 拍板）：传奇/英雄在上、抽牌堆与弃牌堆
# 在正下方同列 —— 抽牌堆对齐传奇、弃牌堆对齐英雄（x0 = PILE_X）。
# 2026-11-21：整组回到右侧面板框内（PILE_X 1564→1632，不再向棋盘侧悬出；
# PILE_Y 920 靠向屏底。右轨 1512..1628，1632 起步留 4px 不碰）。
const PILE_W := CARD_SMALL_W
const PILE_H := CARD_SMALL_H
const PILE_Y := 920.0

const RULES_TEXT := """【目标】先到 8 分。两个战场：A 力量方尖碑 / B 团结圣坛。

【开局（官方口径）】
双方各 4 张起手牌；每局一次调度，最多把 2 张放回主牌堆底部并抽等量新牌。
后手首回合额外召出 1 枚符文。

【回合流程（官方 ABCD）】
A 唤醒     本单位全部唤醒，本回合承伤清零
B 开始     先结算回合开始效果（传奇），再为每个控制的战场据守 +1 分
C 召出     2 枚分色符文进场（场上 + 牌库恒为 12），横置即可支付法力
D 抽牌     抽 1 张主牌
行动阶段   任意顺序出牌 / 横置单位按移速移动 / 进入敌控战场触发对决
结束       全体单位恢复（无 HP、无持续战损）

【严格回合制 · 战棋手感】
每个单位每回合一次移动命令：点棋子 → 点亮起的位置（基地 / 战场）→ 下令移动。
格子只决定「何时到达战场」，不决定「谁能打到谁」。
格子不限单位数量：任意格都可叠放友方/敌方单位；进入有敌军的格子即触发该战场对决。
战场带按「一整块大格」处理：不再分三小格，单位在区域内横向压叠，点区域任意处即可选中/进入。
战场区域底层显示对应战场卡（A 力量方尖碑 / B 团结圣坛）的卡图。
不是实时、不是圣水自动回复、不是自动寻路。

【出牌落点】
单位默认打到我方基地；也可以直接增援「你已控制的战场」（任何单位均可），
不触发对决、不重复计算征服分。带「打开放战场」能力的牌 / 光环额外允许打到无主战场。
点金色高亮的位置出牌；落到己方控制战场时单位同样休眠进场，下回合唤醒。

【移动】
基础 1 格/回合；带 [急速]/[游走] 的单位 2 格，[游走] 可跨战场。
基地→战场 D=2 格。进场休眠，横置即消耗行动。
敌方战场格在选中我方单位时会红色高亮 = 进入即开战。

【战斗】
双方按战场汇总 Might → 同时分配伤害 → 高战力优先承受 → damage ≥ might 摧毁 → 回合末清零。
无 HP、无血条。棋子只显示「战力 / 本回合承伤」。

【计分与末分】
征服 +1 / 据守 +1，每战场每回合最多 1 分。
第 8 分必须来自据守，或同回合控制/得分于全部战场；否则该分改为抽 1 张牌。

【领域与色组（官方 Domain Identity）】
六色：炽烈 Fury(红) / 翠意 Calm(绿) / 灵光 Mind(蓝) / 摧破 Body(橙) / 混沌 Chaos(紫) / 序理 Order(黄)。
传奇决定卡组的领域身份：暴走萝莉 = 炽烈 + 混沌，只能带这两色的卡。
主牌堆与 12 张符文牌堆里，每张卡的所有领域都必须落在身份内；
双色卡两色都要匹配，无色卡（战场/指示物）任意；同名最多 3 张。
本原型 OGN 可打出单位 162 张，其中 56 张领域合法；39 张主牌全部合法，106 张越界卡被挡在卡组外。
符文牌堆 12 张：炽烈 6 / 混沌 6，按主牌符能需求加权配比。

【两条费用：法力 / 符能】
法力 Energy：横置 N 枚已准备符文支付，颜色无关；每回合 Awaken 重置自己的符文。
符能 Power：把 N 枚指定颜色的符文回收，放回符文牌库底部；可回收已横置的符文。
手牌左上圆标 = 法力费用；符能需求见卡牌 tooltip（不再画右下角标）。
符文总数恒为 12（场上 + 牌库守恒），每回合召出 2 枚，后手首回合 3 枚。

【卡组（本次拍板）】
1 张传奇 + 1 张同名英雄 + 39 张主牌 + 12 张符文牌堆。
传奇与英雄各自独立槽位，不进抽牌堆；英雄默认取与传奇共享标签的 Champion 单位（暴走萝莉 → 金克丝）。
传奇「暴走萝莉」官方原文生效：回合开始手牌不足 2 张则抽 1 张。

【关键词机制（全部按官方原文落地）】
[急速]   打出带急速的单位时弹窗确认：额外付 1 法力 → 以活跃状态进场；不付 → 正常休眠进场。
[待命]   手牌右键带[待命]的牌 → 点「你控制的战场」付[A] 面朝下搁置 → 对手回合点「待命反打」付[0] 翻开打出（不计出牌上限）；
         诺克萨斯破坏者压制「同战场半区」的对手翻开（另一半区不受影响）；
         控潮者翻开时可选一名友方与自己换位。
[预知]   叨叨魄罗：打出时看主牌堆顶 1 张，可回收到底。任意看顶见到魔腾可付[A] 直接打出。
[游走]   可跨战场移动；数据层按描述文本标注，条件型（肆虐狂魂）已改为「弃过手牌才获得」。
[强攻N]  作为进攻方对决时 +N 战力；法荣队长给「此处的其他友方」[强攻]，本体不吃、不叠加。
[壁垒]   疯狂海寇对决中首先承担伤害。
[法盾]   呸呸魄罗被指定为技能目标时，对手须付[A]；付不起则改选其他目标。
[绝念]   克格莫死亡时对「该战场所有单位」（含友方）各 4 伤；卧底特工死亡弃 2 抽 2。
[鼓舞]   危险二人组：本回合已出过其他牌 → 指定「一名」单位本回合 [S]+2；
         垃圾场小霸王：弃 2 抽 2；诺克萨斯新兵：费用 -2。

【定向效果：全部要你自己选目标 / 选牌（不自动挑）】
· 换位（控潮者）/ 移回基地（疯狂海寇）/ 弹回手牌（祖安保镖，可弹敌方）/
  单体加战力（危险二人组）/ 崔斯特 [R][Y]：点棋盘上金色描边的单位。
· 废牌堆取回（牧灵犬）/ 废牌堆回收（蔚，回收=放回主牌堆底部）/ 指定对手手牌弃置（辟心玄龙）：
  弹浮层由你点选，可「放弃选择」。
· 无法结算时点右栏「取消待决」；放弃崔斯特分支会照常补完这次对决。

【其它已实装效果】
卡莎征服抽 1；泰达米尔过量伤害≥5 征服额外 +1 分；邪焰巨龙按强力单位数抽牌；
德莱文把分数加到战力；熔浆巨龙让友方以活跃状态进场；崔斯特展示符文 [R]/[B]/[Y]；
鬼祟的水手/厄运小姐可打到无主战场（开放战场）；隐秘追踪者跟随友方移动；
嚼火者被弃置可付[C] 改为打出；狂暴龙怪使下一个法术 -5（OGN 无卡池，暂惰性）。

【原型边界】
energy / might / power / domains 直接取官方 cards.json，未改动。
移速两档与 D=2 为 [PLACEHOLDER]，待 Playtest 定稿。
法术 / 装备 / 战场卡效果未实装（OGN 卡池暂无对应卡进入卡组）；
诺克萨斯破坏者的「此处」按战场半区判定：同半区的部署带无法被对手 [待命] 翻开，
另一处战场的半区不受影响（不再近似为全场压制）。
符能费用的领域颜色由官方图鉴的 domains 推导（图鉴只给数量不给颜色），双色卡取首要领域。"""


# ---------- 手机端布局口径 ----------
## 这些 helper 只在手机分支改尺寸；桌面/headless 保持旧常量，回归基线不动。
## 触控高度按渲染缩放反推：2376×1080 横屏手机上 44 设计像素 ≈ 44 物理像素，
## 手指点边缘容易落空，统一抬到 ≥52。
func _touch_h(base: float) -> float:
	return DisplayFit.touch_target(base, 52.0)


func _hand_band_w() -> float:
	return 1400.0 if DisplayFit.is_mobile() else HAND_W


func _hand_card_size() -> Vector2:
	return Vector2(136.0, 187.0) if DisplayFit.is_mobile() \
		else Vector2(HAND_CARD_W, HAND_CARD_H)


## 节点半径：手机端 26→22。右轨最右节点 = RAIL_X(1512)+RAIL_W/2(58)+AMP(24)+r，
## r=26 时恰好 1620 贴住战报栏左缘 x1620（维护者反馈"缺少空隙"）；r=22 让出 4px。
## 22 仍是桌面 RAIL_R 口径，触控直径 44px 达标。
func _rail_r() -> float:
	return RAIL_R


func _rail_h() -> float:
	return 430.0 if DisplayFit.is_mobile() else RAIL_H


func _rail_y() -> float:
	return 290.0 if DisplayFit.is_mobile() else RAIL_Y


## 单位横排的叠压比例：手机从 42% 收到 22%，卡面文字不再被压成窄条。
func _unit_overlap_ratio() -> float:
	return 0.22 if DisplayFit.is_mobile() else 0.42


var sim
var bundle: Dictionary = {}
var seed_value: int = 0
var tex_cache: Dictionary = {}
var bf_tex_cache: Dictionary = {}
## 全屏遮罩：窗口比例变化时跟着铺满整窗（非 16:9 时也不留未压暗的边）。
var full_bgs: Array = []

# ---- 战报复盘：快照录制 / 回放 ----
## 生成这局 sim 的完整 setup 与 bundle 选择器：复盘时据此重建同一份卡池与开局。
var replay_setup: Dictionary = {}
var replay_selector: Dictionary = {}
var replay_recording: bool = true
var replay_snapshots: Array = []     # [{seq, turn, side, phase, label, log_index, fx_seq, rng_state, state}]
var _snap_sig: String = ""
var _last_fx_seq: int = 0
var _last_log_index: int = 0
var _replay_forward: bool = true
# 回放模式（只读）：不跑 AI、不接收操作，按快照逐步还原棋盘。
var replay_mode: bool = false
var replay_data: Dictionary = {}
var replay_index: int = 0
var replay_playing: bool = false
var replay_speed: float = 1.0
var replay_timer: Timer
var replay_bar: PanelContainer
var replay_label: Label
var replay_play_btn: Button
var replay_speed_btn: Button
var replay_mode_btn: Button
var replay_continue_btn: Button
var replay_continue_panel: Control
var replay_insights_btn: Button
var replay_insights_panel: Control = null
var _replay_insights_cache: Dictionary = {}
## 最近一次生成的战报文本（房主响应客机导出请求时复用）。
var _last_report_base := ""
var _last_report_json := ""
var _last_report_md := ""
var replay_manual: bool = false     # 步进模式：主按钮每点一次走一步（结算窗由人逐个确认）
var replay_file_dialog: FileDialog

var cells: Array = []
var bf_boxes: Array = []   # 两处战场各一个「整块大格」的叠加层
var bf_hl: Array = []      # 两处战场的整块高亮面板（不再按三小格描边）
var base_boxes: Array = [] # 两个基地各一个叠放层（0=我方，1=敌方）
var base_hl: Array = []    # 两个基地的整块高亮面板（与战场同款金框）
var reach: Dictionary = {}
var reach_attack: Dictionary = {}
var selected_uid: int = -1
# 多选编队：Shift/Ctrl + 点击己方单位加入/移出；点高亮目标一次性同时移动。
# 手机没有修饰键 → 用「编队」按钮进入 squad_mode，点单位即可增减（PC 同样可用）。
var selected_uids: Array = []
var squad_mode: bool = false
var selected_hand: int = -1
var armed_bf: int = -1   # 预设落点：点击战场区域后，下一张单位/装备卡直接打到该战场
var chain_win: PanelContainer   # 法术链弹窗：链栈可视化 + 响应区（链彻底结算才关闭）
var chain_stack_box: HBoxContainer
var chain_status: Label
var chain_resp_box: VBoxContainer
## 响应窗「全部时点 / 关键时点」切换（官方 reactionWindow 的同类功能）
var chain_filter_btn: Button
## 链窗连接线层（官方式 REACTION STACK）：节点列表按「先结算 → 后结算」排列。
var chain_arc_layer: Control
var chain_tiles: Array = []
## 反制指向交互：当前可点选的链项 seq（pending_target.kind == counter_target）。
var _chain_ct_seqs: Array = []
var key_pass_timer: Timer
var _key_pass_actor: int = -1
var rune_zone_board: Control  # 我方符文栏（棋盘左下空地）
var foe_rune_zone: Control    # 对手符文栏（棋盘右上，与我对 180° 对称）
var foe_rune_field: Control
var foe_rune_total_label: Label   # 对手符文区读数：总数 / 当前活跃
var foe_rune_title: Label
var foe_rune_info: Label
var foe_rune_deck_label: Label
# 对手符文库（动画起点）：与我的符文堆同一套「卡背 + 衬底层 + 轻弹」表现
var foe_rune_pile_root: Control
var foe_rune_pile_layers: Array = []
var foe_rune_pile_img: TextureRect
var foe_rune_pile_size: Vector2 = Vector2(CARD_SMALL_W, CARD_SMALL_H)
var foe_rune_pile_pos: Vector2 = Vector2(1520.0, 8.0)  # 右上、敌方积分轨道正上方（标准小卡）；棋盘加宽后从 1464 右移避让
var foe_rune_fx_layer: Control    # 对手符文动画层（飞牌 / 落位光环）
var _prev_foe_rune_count: int = -1
var _prev_foe_rune_side: int = -1
var foe_rune_channel_fx_count: int = 0
# 符文堆「物理堆叠」：3 层衬底卡背 + 顶卡，厚度随剩余张数变化（剩余越多越厚）。
var rune_pile_root: Control
var rune_pile_layers: Array = []   # 由近到深：layers[0] 最薄一层，layers[2] 最深一层
var rune_pile_size: Vector2 = Vector2(CARD_SMALL_W, CARD_SMALL_H)
var rune_pile_pos: Vector2 = Vector2(16.0, PILE_Y)
var rune_fx_layer: Control         # 符文动画层（飞牌 / 光环 / 浮字，不参与布局）
# 召出动画的状态：记录上一帧看到的符文数，用于判断「新召出」的尾部 N 枚。
var _prev_rune_count: int = -1
var _prev_rune_side: int = -1
var rune_channel_fx_count: int = 0  # 本次对局播放过的召出动画次数（测试断言用）
# 正在飞行的符文（按字典身份记录）。飞行途中任何一次重绘都会重建格位节点，
# 靠这张表让「新格位继续隐形」并把落位认到新节点上，否则会出现幻影卡 + 实体卡重影。
var _fx_flying_runes: Array = []
# 正在飞行的移动单位（按 uid 记录）：重绘时落点单位继续隐形，等飞卡落地再显形，
# 否则会「落点已经站着一张卡 + 又飞过来一张」重影。
var _fx_moving_uids: Array = []
# 每次重绘前记下的单位卡屏幕中心（uid → Vector2）：移动动画的起飞点用它，
# 因为 _loc_anchor 只能给「区域中心」，基地带并排多张时会偏出好几百像素。
var _unit_prev_pos: Dictionary = {}
# 飞卡落点诊断（环形，最多 ANIM_LAND_PROBE_MAX 条）：每次落地记一条
# {kind, pre, final, drift, miss}。drift = 起飞采样与落地采样的距离（落点漂了多少），
# miss = 落地吸附前飞卡中心与真实落点的残差。tools/_verify_play_land.gd 读它做回归断言。
var _anim_land_probe: Array = []
const ANIM_LAND_PROBE_MAX := 32
# 战力变化浮字：上次 render 时的展示战力（uid → int）。
# 每次 render 用「当前 − 上次」判断涨跌，只对同 uid 的存活单位提示；
# 初始渲染/新单位不入表（避免开场满屏飘字）。见 _sync_might_change_fx。
var _might_prev: Dictionary = {}
var _might_sim_ref: Variant = null  # 上次绑定的 sim 实例；换对局/重开时自动重建基线
var _might_fx_layer: Control       # 浮字专用全屏层，z=42（高于移动动画层 40）
var base_gear_zone: Control   # 我方基地内的装备容器
var foe_gear_zone: Control    # 敌方基地内的装备容器
var foe_gear_box: Control
# 英雄槽选中态：点左下角的同名英雄 → 高亮部署格 → 点格打出
var selected_hero: bool = false
var win_shown: bool = false
var mulligan_picked: Dictionary = {}
## 自对弈（hotseat）：当前正在调度的一方。两人各调一次，换边时窗口/手牌跟着切。
var mulligan_side: int = 0

# 胜利特效层（金涟·收束）：一次播放的柔光涟漪 + 微尘，播完自毁。
# 层级 z=95：在 scrim(90) 之上、胜负弹窗(100) 之下 → 光晕在弹窗背后，文字永不被盖。
var victory_fx_layer: Node2D

# 胜利奥义演出层（「忍界宣言」式收尾，维护者 2026-11-24 拍板）：
# 全屏做旧滤镜（z=103，盖住弹窗整体做旧）+ 约 1.5s 轻微震屏 +
# 底部羽化黑垫字幕条（z=106，文字保持清晰不参与做旧）。
# 设置项 AppState.victory_cine 可关；关闭/落败/无头模式整段跳过。
var cine_layer: Control
var cine_grade: ColorRect
var cine_capt: Control

# 做旧滤镜 shader：降饱和 + 灰黄偏色 + 动态噪点颗粒 + 暗角。
# 采样背屏（hint_screen_texture），strength 由 0→1 渐入，参数与
# tools/gen_ultimate_card.py / skill fade-caption-poster 的口径对齐。
const CINE_GRADE_SHADER := "
shader_type canvas_item;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
void fragment() {
	vec4 col = texture(screen_tex, SCREEN_UV);
	float g = dot(col.rgb, vec3(0.299, 0.587, 0.114));
	vec3 aged = mix(col.rgb, vec3(g), 0.45);
	aged *= vec3(1.07, 1.01, 0.86);
	aged = mix(col.rgb, aged, strength);
	float n = fract(sin(dot(SCREEN_UV * vec2(1613.0, 1913.0) + TIME * 9.0, vec2(12.9898, 78.233))) * 43758.5453);
	aged += (n - 0.5) * 0.085 * strength;
	float d = distance(SCREEN_UV, vec2(0.5));
	aged *= 1.0 - smoothstep(0.55, 0.95, d) * 0.35 * strength;
	COLOR = vec4(aged, col.a);
}"

# 金涟涟漪环 shader：SDF 程序化圆环（替代贴图环——贴图放大 5 倍会糊，
# 维护者 2026-11-24 反馈清晰度过低）。锐利主环 + 宽柔光晕，blend_add 加色，
# 半径/强度由 tween 驱动，任意尺寸都锐利。
const CINE_RING_SHADER := "
shader_type canvas_item;
render_mode blend_add;
uniform vec2 ring_center = vec2(960.0, 400.0);
uniform float ring_radius = 100.0;
uniform float ring_intensity = 0.0;
void fragment() {
	vec2 px = UV * vec2(1920.0, 1080.0);
	float d = distance(px, ring_center);
	float x = abs(d - ring_radius);
	float aa = 2.0;
	float core = 1.0 - smoothstep(7.0, 7.0 + aa, x);
	float glow = pow(max(0.0, 1.0 - x / 110.0), 2.4);
	vec3 gold = vec3(1.0, 0.84, 0.45);
	COLOR = vec4(gold * (core * 0.85 + glow * 0.45) * ring_intensity, 1.0);
}"


var turn_label: Label
var res_label: Label
var rune_label: Label
var domain_label: Label
var bf_label: Label
## 战场上的实时总战力角标：[{mine:Label, foe:Label}, ...]（含男爵巢穴）。
var bf_might_labels: Array = []
var recent_log: RichTextLabel
var pile_label: Label
var score_big: Label
var score_foe: Label
# 经验计数器（双方各一枚，挂在积分轨底说明下方）
var xp_mine: Label
var xp_foe: Label
var identity_box: HBoxContainer
var hint_label: Label
# 手牌容器：普通 Control（不是 HBoxContainer）——扇形要自己算每张牌的角度与弧线位置，
# 容器布局会把 position 覆盖掉，摆不出扇面。
var hand_box: Control
# 抽卡动画：上一帧手牌快照（按观看方缓存），新增的牌从牌库飞入手牌
var _prev_hand_ids: Array = []
var _prev_hand_view: int = -1
var rail_s0: int = 0
var rail_s1: int = 0
# 得分脉冲：新点亮的节点光环外扩后回落（0~1），由 _render_points_rail 触发
var rail_p0: float = 0.0
var rail_p1: float = 0.0
var _rail_tw0: Tween = null
var _rail_tw1: Tween = null
var pile_deck_img: TextureRect
var pile_rune_img: TextureRect
var pile_deck_cnt: Label
var pile_rune_cnt: Label
var pile_trash_img: TextureRect
var pile_trash_cnt: Label
var pile_trash_frame: Control     # 弃牌堆空位虚框（没牌时替掉卡背）
# 敌方牌堆（顶栏右上）：只显示卡背 + 张数角标，不露牌面信息
var foe_pile_deck_img: TextureRect
var foe_pile_deck_cnt: Label
var foe_pile_trash_img: TextureRect
var foe_pile_trash_cnt: Label
var foe_pile_trash_frame: Control   # 敌方弃牌堆空位虚框（0 张时替掉卡背）
var legend_img: TextureRect
var legend_name: Label
var legend_hl: Panel      # 传奇卡图外框：可用时亮金边，休眠/不可用时无边框
var unit_t_btn: Button
var hero_img: TextureRect
var hero_name: Label
var foe_side_panel: PanelContainer   # 敌方左上「传奇/英雄/牌堆」整组底板
var foe_legend_img: TextureRect
var foe_legend_name: Label
var foe_hero_img: TextureRect
var foe_hero_name: Label
var foe_rune_label: Label
var foe_hand_box: Control
var foe_hand_count: Label
var foe_hand_n: int = 0                 # 敌方手牌张数：合并进符文区标签显示
var log_rt: RichTextLabel
var sidebar_turn: Label
var sidebar_log: RichTextLabel
var ai_timer: Timer
## Claude 异步桥：主阶段把局面 POST 给本机 tools/llm_bridge.py，响应回来再落子。
## 等待期间 llm_waiting=true，AI 看门狗不得重启 ai_timer（否则会重复发请求）。
const LLM_BRIDGE_DEFAULT := "http://127.0.0.1:8765/decide"
var llm_http: HTTPRequest
var llm_waiting := false
var llm_req_id := 0
var llm_side := -1
var llm_actions: Array = []
var llm_sig := ""
## 提示浮层延迟（官方：提示等「最近一次拖拽/点牌松手」之后再弹，避免手指未松界面跳变）
const PROMPT_DELAY_MS := 260
var _last_card_release_ms: int = 0
var prompt_timer: Timer
## 本地小模型牌手（AI 强度 = 困难/专家时启用）
var _ai_pending_key: String = ""
var _chain_sig: String = ""
var _chain_stall_tick: int = 0
var _ai_pending_until: int = 0
var info_overlay: PanelContainer
var info_title: Label
var info_body: RichTextLabel
var info_again: Button
var info_export: Button
## 最近一次导出的 Markdown 全文：手机端直接复制到剪贴板分享（不让人去翻文件）。
var info_copy: Button
var info_seg_prev: Button
var info_seg_next: Button

# 专用胜负弹窗（维护者 2026-11-21：原复用 info_overlay 标题18/正文13 太小）。
# 大字比分 + 统计卡片；胜利时背后叠金涟特效。
var win_overlay: PanelContainer
var win_trophy: TextureRect
var win_badge: Label
var win_score: Label
var win_stat_grid: GridContainer
var win_again_btn: Button

var last_report_md: String = ""
## 长战报分段复制：手机剪贴板对超长文本不友好，按段复制并翻页。
var report_segments: PackedStringArray = PackedStringArray()
var report_seg_idx: int = 0
var mulligan_panel: PanelContainer
var mulligan_box: HBoxContainer
var mulligan_hint: Label
var mulligan_meta: Label
var sb_meta: Label

# 弃牌浮层（金克丝等 on-play 弃牌效果的人类交互）
var discard_panel: PanelContainer
var discard_box: HBoxContainer
var discard_hint: Label
var discard_picked: Dictionary = {}
var discard_count: int = 0
var discard_side: int = 0
var discard_pending: bool = false

# 符文 / 能量 托盘（参考客户端把 mana 做成可见宝石横排）
var rune_field_box: Control
var rune_total_label: Label   # 我方符文区读数：总数 / 当前活跃
var rune_pool_label: Label    # 法力池 / 符能池说明热区（tooltip 载体）
var pool_mana_ring: TextureRect       # 法力圈 SVG（圈 + 中心数字，无需符能图）
var pool_mana_label: Label            # 法力圈中心数字
var pool_mana_wrap: Control           # 法力圈容器（法力为 0 时整块隐藏）
var pool_power_icons: HBoxContainer   # 符能池：按领域显示对应符能图 + 数量
var rune_count_label: Label
var rune_energy_label: Label
var rune_power_box: VBoxContainer

# 本轮新机制交互（急速弹窗 / 待命 / 看顶 / 选目标 / 弃置改打出）
var echo_selected: bool = false
var ambush_pick: Dictionary = {}      # 反应窗选格中：{side, idx} → 点部署带空格翻开
## [待命] 选中态：{idx, cid}。点击模式先选中，再点待命区落位；
## 拖拽模式由 drag_standby 标记，不依赖此字段。
var ambush_place: Dictionary = {}
## 两块战场外侧的待命区按钮（bf0/bf1），拖动/选中可待命牌时才显示。
var standby_zones: Array = []
## 本次拖拽的牌是否可待命（决定 _drop_target 是否优先命中待命区）。
var drag_standby: bool = false
## 长按预览：手牌 / 自己的待命卡背共用。
var long_press_timer: Timer
var long_press_ctx: Dictionary = {}
var long_press_fired: bool = false
## 选目标兜底在按下时已消费本次点击（_try_target_click）：
## 单位卡的点击改到松手触发后，必须把配对的松手也吞掉，避免同一击选两次目标。
var unit_press_consumed: bool = false
## 卡牌长按预览浮层（含待命撤回按钮）。
var card_preview_scrim: ColorRect
var card_preview_panel: Control
## 自动存档：记录上次写盘的回合，避免每帧写盘。
var _last_saved_turn: int = -1
## 返回键确认浮层。
var leave_scrim: ColorRect
var leave_panel: PanelContainer
var peek_play_pick: bool = false      # 看顶「打出」确认后 → 点部署带空格落子
## UNL 第 15 批：[迅捷→] 装备在对手回合被玩家启动后，需要在该次决策做完时唤醒 AI。
var gear_quick_pending_ai: bool = false
# 急速确认弹窗：打出带[急速]的单位时挂起 {hi, col, cid, extra}，玩家确认后再真正打出。
var haste_pending: Dictionary = {}
## 急速确认窗的按钮短暂禁用代号：挡住「打开面板的同一手势/连点」把支付按钮也按掉。
var _haste_arm_gen: int = 0
var haste_panel: PanelContainer
var haste_title: Label
var haste_hint: Label
var haste_pay_btn: Button
var haste_skip_btn: Button
# [回响] 选择：施放带 [回响] 的法术前，在屏幕中心询问「支付回响 / 普通施放」。
var echo_choice_panel: PanelContainer
var echo_choice_hint: Label
var echo_choice_pay_btn: Button
var echo_pending: Dictionary = {}
# 多目标「只打已选」：在屏幕中心给完成选择 / 取消，而不是塞在右栏快捷区。
var multi_pick_panel: PanelContainer
var multi_pick_label: Label
var multi_pick_finish_btn: Button
var multi_pick_cancel_btn: Button
# 刀锋舞者可选费用浮层：把友方单位选为目标时，「支付 [A] + 休眠传奇 → 该单位活跃」由你决定。
# 显示状态直接跟 sim.pending_blade_ready（模拟层挂待决，UI 只做询问与回写）。
var blade_panel: PanelContainer
var blade_hint: Label
# 腕豪可选替换浮层：拥有 [增益] 的单位将被摧毁时，是否用传奇召回。
# 显示状态跟 sim.pending_wrist_choice 走（模拟层先把单位移入待决区，再等这里确认）。
var wrist_panel: PanelContainer
var wrist_hint: Label
# 红铁男可选替死浮层：显示状态跟 sim.pending_morde_choice 走。
var morde_panel: PanelContainer
var morde_hint: Label
# 反制反应窗：对手打出法术后，若你手牌有可用 [反应] 反制牌，弹出选择。
var counter_panel: PanelContainer
var counter_title: Label
var counter_hint: Label
var counter_box: VBoxContainer
var echo_btn: Button
var react_btn: Button
var anvil_btn: Button
var trash_btn: Button
var cancel_btn: Button
var finish_pick_btn: Button
var squad_btn: Button
var squad_all_btn: Button
var market_btn: Button
var quick_box: VBoxContainer
# AI 展示窗（虚空遁地兽传奇）：先把牌库顶 2 张亮给玩家看，再亮出 AI 的选择，
# 最后才真正结算。否则 AI 的展示/选择只出现在战报文字里，玩家什么都看不到。
const AI_REVEAL_SHOW_SEC := 1.25
const AI_REVEAL_PICK_SEC := 1.0
var ai_reveal_panel: PanelContainer
var ai_reveal_box: HBoxContainer
var ai_reveal_title: Label
var ai_reveal_hint: Label
var ai_reveal_timer: Timer
var ai_reveal_stage: int = 0          # 0=不展示 1=亮牌 2=亮出选择
var ai_reveal_cards: Array = []
var ai_reveal_pick_cid: String = ""
var ai_reveal_pick_text: String = ""
var quick_hint: Label   # [已移除] 「即时操作」小标题：按钮自解释，留着只是多一行字
# 顶栏极轻菜单：原先散在右下角的 9 颗工具按钮全部收进这里，右下只留主操作。
var menu_btn: Button
var menu_dismiss: ColorRect
var menu_pop: PanelContainer
var menu_play_btn: Button
var menu_might_btn: Button
var menu_mode_btn: Button
var menu_ai0_btn: Button
var menu_ai1_btn: Button
var end_turn_btn: Button
## 悔步：右下角快捷按钮 + 顶栏菜单项（Ctrl+Z 同入口）。
var undo_btn: Button
var menu_undo_btn: Button

# ---------- 拖曳打出（AppState.play_mode == "drag"） ----------
## pending = 左键已按下但还没越过阈值；active = 已进入拖曳态（卡影跟随鼠标）。
var drag_pending: Dictionary = {}
var drag_active: bool = false
var drag_idx: int = -1
var drag_cid: String = ""
var drag_start: Vector2 = Vector2.ZERO
var drag_ghost: TextureRect
var drop_marker: Panel
var drag_source: Control                # 被拖起的手牌按钮（拖曳期间半透明）
var drag_just_finished: bool = false   # 抑制拖曳松手那一刻残留的 Button.pressed
const DRAG_THRESHOLD := 14.0
## 触摸下适当提高拖拽阈值，减少手指抖动误拖。
const DRAG_THRESHOLD_TOUCH := 20.0
## 长按查看卡牌的判定时长。
const LONG_PRESS_SEC := 0.5
## 触屏长按阈值放宽一点：手机上「想点一下」的按压常超过 0.5s，
## 太短会把普通点击吃成长按看大图（点了没选中的常见来源）。
const LONG_PRESS_SEC_TOUCH := 0.62
## 两块战场外侧待命区的宽度（设计像素）。
const STANDBY_STRIP_W := 72.0
var right_panel: PanelContainer
var right_box: VBoxContainer
var log_panel: PanelContainer
var bf_box: VBoxContainer
var gear_box: Control
var gear_row: Control
var sub_label: Label
var peek_panel: PanelContainer
var peek_title: Label
var peek_img: TextureRect
var peek_name: Label
var peek_hint: Label
var peek_ph: HBoxContainer     # 「来源牌卡面」行；[洞察N] 时隐藏，改显示预知到的牌
var peek_recycle_btn: Button
var peek_keep_btn: Button
var peek_up_btn: Button
var peek_down_btn: Button
var peek_play_btn: Button
var peek_abandon_btn: Button   # 只在「看顶见到魔腾 → 是否支付[A]打出」时有意义
# [洞察N]：牌堆顶 N 张的多选回收（遗弃的反制后效果）
var peek_pred_box: HBoxContainer
var predict_recycle: Dictionary = {}   # 选项下标 -> true 表示回收
var predict_order: Array = []          # [洞察] 放回顺序（opts 下标，top→bottom）
var predict_selected: int = -1         # 当前用 ↑/↓ 调整顺序的卡
var predict_sig: String = ""           # 当前 [洞察] 的卡牌组合标识，变化时清空选择

# 选牌浮层（牧灵犬=废牌堆取回 / 蔚=废牌堆回收 / 辟心玄龙=指定对手手牌）
var pick_panel: PanelContainer
# 手动回费浮层（设置项）：打牌前自己点选要回收的符文支付符能。
var manual_pay_panel: PanelContainer
var manual_pay_scrim: ColorRect
var manual_pay_title: Label
var manual_pay_hint: Label
var manual_pay_mana_label: Label
var manual_pay_mana_grid: GridContainer
var manual_pay_power_row: HBoxContainer
var manual_pay_power_icons: HBoxContainer
var manual_pay_power_icon: TextureRect
var manual_pay_power_label: Label
var manual_pay_grid: GridContainer
var manual_pay_confirm_btn: Button
var manual_pay_pending: Dictionary = {}   # 待确认的打出参数（kind/args/cid…）
var manual_pay_selected: Array = []       # 已点选 / 预选的符能回收下标
var manual_pay_mana_selected: Array = []  # 已点选 / 预选的法力横置下标
var manual_pay_coin_selected: Array = []  # 已点选 / 预选的金币 [A] 序号（0..coin_power-1）
# 战斗伤害交互分配（人类侧）：官方「COMBAT · 分配伤害」浮层。
var damage_panel: PanelContainer
var damage_title: Label
var damage_hint: Label
var damage_bar_atk: ColorRect
var damage_bar_def: ColorRect
var damage_bar_lbl: Label
var damage_box: GridContainer
var damage_order_lbl: Label
var damage_auto_btn: Button
var damage_confirm_btn: Button
var pick_title: Label
var pick_hint: Label
## 选项容器：**流式换行**（HFlowContainer）。一行放不下就折到下一行，
## 面板宽度恒为 680，不再为了塞三件武装把浮层拉成 1480 宽。
var pick_box: HFlowContainer
## 换行后内容可能比屏幕高：套一层纵向 ScrollContainer（横向永远不滚）。
var pick_scroll: ScrollContainer
## pick_box 外面那层「定尺容器」：FlowContainer 的最小尺寸按**单行**上报，
## 直接放进 ScrollContainer 会被撑回单行、换行失效。用普通 Control 定死可用宽度。
var pick_holder: Control
## 当前分支假设的单行内容高度（各分支自己设的 custom_minimum_size.y）。
## 面板总高 = chrome + 实测内容高，chrome 由「ph − 该值」反推。
var _pick_base_h: float = 150.0
var pick_side: int = 0
## 当前选牌浮层是否在等玩家确认「额外费用」（决定回调走 resolve_extra_cost）
var pick_is_extra_cost: bool = false
var pick_is_echo_repeat: bool = false
## UNL 第 14 批：浮层类型——「从废牌堆再次打出」确认 / 「重复执行此法术」确认
var pick_is_trash_replay: bool = false
var pick_is_repeat_exec: bool = false
# 浮层遮罩：任一浮层打开时压暗背景，避免棋盘/手牌与浮层抢视觉
var scrim: ColorRect

# 结算呈现浮层（战斗击杀 / 炸弹击杀 / 回响）：把「已经算完但玩家没看见」的
# 结算事实摊到脸上，点确认才继续。引擎同步结算，这里做的是事后回放，
# 队列由 BattleSim.fx_queue 提供，一次一条。
var fx_panel: PanelContainer
var fx_title: Label
var fx_body: RichTextLabel
var fx_box: HBoxContainer
var fx_glow: Panel
var fx_glow_tween: Tween
# 指向选择弹窗（默认开）：点战场/单位后列出所有合法目标，避免手指精确点卡。
var target_picker_scrim: ColorRect
var target_picker_panel: PanelContainer
var target_picker_title: Label
var target_picker_hint: Label
var target_picker_list: VBoxContainer
var target_picker_scroll: ScrollContainer
## 弹窗顶部法术卡图（正在施放/触发的那张牌）。
var target_picker_spell_img: TextureRect
## 多段伤害：已选 ≥1 时可直接收手（星芒凝汇「最多两名」）。
var target_picker_finish_btn: Button
## 取消释放/取消待决：与右栏按钮同一入口，避免弹窗内没有出口。
var target_picker_cancel_btn: Button
## 自动弹窗指纹：同一待决只自动弹一次（玩家点「收起」后不再被 render 反复顶开）。
var _picker_auto_sig: String = ""
var fx_open: bool = false
## 展示大窗无人确认的兜底计时器：AI 回合里信息窗不能把对局永久卡住。
var fx_auto_timer: Timer


## 开始页参数 → 运行时卡池。自建卡组选了非默认传奇时，整包（传奇/英雄/
## 领域身份/AI 预构筑与符文）都换成该传奇的版本。
func _bundle_for_state() -> Dictionary:
	var base: Dictionary
	if AppState.pool_id == DeckStore.ALL_POOL or AppState.pool_id == "":
		base = CardDB.bundle_of(DeckStore.ALL_POOL)
	elif CardDB.available_pools().has(AppState.pool_id):
		base = CardDB.bundle_of(AppState.pool_id)
	else:
		base = CardDB.bundle()
	# 正常模式下卡组含禁卡：不修改卡组，自动切到狂野模式。
	if AppState.format == "normal":
		var has_ban := false
		if AppState.use_custom and not AppState.deck.is_empty():
			has_ban = DeckStore.deck_has_banned(base, AppState.deck, "normal")
		elif not AppState.use_custom:
			has_ban = DeckStore.deck_has_banned(
				base, (base.get("game", {}) as Dictionary).get("deck", []), "normal")
		if has_ban:
			AppState.format = "wild"
	if AppState.use_custom:
		# 全卡池混用：始终并入全系列卡，再按所选传奇（缺省用默认传奇）替换身份
		var lid := AppState.legend_id
		if lid == "":
			lid = DeckStore.default_legend_id(base)
		return DeckStore.legend_bundle(base, lid, AppState.hero_id, AppState.format)
	return DeckStore.format_bundle(base, AppState.format)


## 把仪表盘里的符文控件收编到左下资源区（统一层级与坐标）。
func _move_into_rune_zone(n: Control, x: float, y: float, w: float, h: float) -> void:
	if n == null or rune_zone_board == null:
		return
	n.reparent(rune_zone_board)
	n.position = Vector2(x, y)
	n.custom_minimum_size = Vector2(w, h)
	n.size = Vector2(w, h)


func _ready() -> void:
	randomize()
	# 分辨率适配：设计舞台居中，余量由背景铺满（与开始页同一套规则）。
	DisplayFit.apply_stage(self)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	# 先读设置再套 UI 主题：材质皮肤（UISkin）是全局缓存，读晚一步会按默认皮建好
	# Theme，之后再换皮已经来不及（已创建的 StyleBox 不会跟着变）。
	AppState.load_settings()
	UISkin.set_skin(AppState.ui_skin)
	_apply_ui_theme()
	set_process_input(true)  # 全局跟踪拖曳（手牌 Button 只负责「按下」，移动/松手在 _input 里）
	_ensure_long_press_timer()
	# UI 音效：统一拦截所有按钮点击，避免逐个按钮改造（按钮多为 render 时动态重建）
	if not get_tree().node_added.is_connected(_on_node_added_audio):
		get_tree().node_added.connect(_on_node_added_audio)
	# 联机客机：不跑任何本地开局流程（不建 sim、不存档、不跑 pregame），
	# 先挂网络回调并显示等待遮罩，等房主推来 bundle/setup 再建「显示壳」。
	if _net_client():
		_net_auto_ready = DisplayFit.is_headless()
		_net_setup_client()
		# 专用服务器：先在大厅里显式「准备」，双方都准备后才开局。
		# 局域网客机仍由房主直接推开局数据，保留原来的等待提示。
		if _net_is_dedicated():
			_net_build_lobby_layer()
			# 无头探针（以及自动化测试）没有手指点准备，直接自动准备。
			if _net_auto_ready:
				_net_send_ready_intent(true)
		else:
			_net_show_wait_layer("正在等待房主同步对局…\n（房主完成开局准备后自动进入）")
		return
	# 自动存档恢复优先于新开局/战前准备。
	if not AppState.pending_battle_save.is_empty():
		var sd: Dictionary = AppState.pending_battle_save
		AppState.pending_battle_save = {}
		_boot_from_save(sd)
		return
	# 战报复盘：整局只读回放，不重新开局、不跑 AI。
	if not AppState.pending_replay.is_empty():
		var rd: Dictionary = AppState.pending_replay
		AppState.pending_replay = {}
		_boot_replay(rd)
		return
	# 种子导入：跳过战前准备，直接按种子码里的卡组/战场/先后手开局。
	if not AppState.pending_seed.is_empty():
		var sd_seed: Dictionary = AppState.pending_seed
		AppState.pending_seed = {}
		_boot_from_seed(sd_seed)
		return
	# 开始页选好的卡池 / 模式 / 自建卡组；直接运行 Battle.tscn 时回落到默认 OGN + AI。
	bundle = _bundle_for_state()
	seed_value = _new_seed()
	# 官方 110–118 准备流程：先选战场 + 定先后手，确认后才真正建 sim。
	if AppState.pregame_pending and not AppState.skip_pregame:
		_build_pregame()
		return
	_boot_battle()


## 真正的开局：建 sim → 建全部 UI → 进入调度。
## 与 _ready 拆开，是因为战前准备（选战场 / 掷硬币）必须先于 sim 构造，
## 而 sim 的战场是对局一开始就固定的（官方 170.2.b）。
func _play_battle_music() -> void:
	var md := get_node_or_null("/root/MusicDirector")
	if md != null:
		md.play_battle()


func _boot_battle() -> void:
	if pregame_layer != null:
		pregame_layer.queue_free()
		pregame_layer = null
	var setup := _pregame_setup(AppState.battle_setup())
	sim = BattleSim.new(bundle, seed_value, setup)
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	sim.finished.connect(_on_finished)
	_attach_audio(sim)
	_build_battle_ui()
	if DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(true)
	_begin_replay_recording(setup)
	_record_replay_snapshot("开局")
	render()
	_maybe_sideboard_then_mulligan()
	_play_battle_music()
	_net_setup_host()
	queue_redraw()


## 自动存档：只取稳定决策点的一份完整快照 + 重建对局所需的构造参数。
func build_save_data() -> Dictionary:
	if sim == null or replay_mode or int(sim.winner) != -1 \
			or String(sim.phase) != "MAIN" or not _sim_stable():
		return {}
	return {
		"format": "jimi-save",
		"version": 1,
		"created": Time.get_datetime_string_from_system(),
		"meta": {
			"seed": int(seed_value),
			"mode": String(sim.mode),
			"first_side": int(sim.first_side),
			"deck_name": String(AppState.deck_name),
		},
		"bundle": replay_selector.duplicate(true),
		"setup": replay_setup.duplicate(true),
		"snapshot": sim.capture_snapshot(),
		"rng_state": int(sim.rng.state),
		"turn": int(sim.turn),
		"side": int(sim.side),
		"phase": String(sim.phase),
	}


## 从自动存档恢复：重建同一卡池/卡组/战场，套回快照，然后进入可交互对局。
func _boot_from_save(data: Dictionary) -> void:
	replay_mode = false
	var meta: Dictionary = data.get("meta", {})
	seed_value = int(meta.get("seed", 0))
	replay_selector = (data.get("bundle", {}) as Dictionary).duplicate(true)
	replay_setup = (data.get("setup", {}) as Dictionary).duplicate(true)
	bundle = _bundle_from_selector(replay_selector)
	var setup_used: Dictionary = replay_setup.duplicate(true)
	if setup_used.is_empty():
		setup_used = AppState.battle_setup()
	sim = BattleSim.new(bundle, seed_value, setup_used)
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	sim.finished.connect(_on_finished)
	_attach_audio(sim)
	var snap: Dictionary = data.get("snapshot", {})
	if not snap.is_empty():
		sim.restore_snapshot(snap)
		sim.rng.state = int(data.get("rng_state", sim.rng.state))
	_build_battle_ui()
	_begin_replay_recording(setup_used)
	replay_selector = (data.get("bundle", replay_selector) as Dictionary).duplicate(true)
	replay_setup = (data.get("setup", replay_setup) as Dictionary).duplicate(true)
	_last_saved_turn = int(sim.turn)
	if DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(true)
	render()
	_play_battle_music()
	hint("已继续上次对局")


## 种子导入：按种子码里的卡池/卡组/战场/先后手 + 种子直接开新局。
## 不弹战前准备（战场与先后手已在码里），其余流程与正常开局一致。
func _boot_from_seed(data: Dictionary) -> void:
	replay_mode = false
	AppState.pregame_pending = false
	var sel: Dictionary = data.get("bundle", {}) as Dictionary
	var setup_used: Dictionary = (data.get("setup", {}) as Dictionary).duplicate(true)
	if sel.is_empty() or setup_used.is_empty():
		hint("种子码缺少卡池/构造参数")
		get_tree().change_scene_to_file("res://scenes/Start.tscn")
		return
	seed_value = int(data.get("seed", 0))
	replay_selector = sel.duplicate(true)
	replay_setup = setup_used.duplicate(true)
	# 同步大厅静态参数：换备、存档、导出都按这局的口径走。
	AppState.format = String(sel.get("format", setup_used.get("format", "wild")))
	AppState.pool_id = String(sel.get("pool_id", DeckStore.ALL_POOL))
	AppState.deck_pool_id = AppState.pool_id
	AppState.use_custom = bool(sel.get("use_custom", false))
	AppState.legend_id = String(sel.get("legend_id", ""))
	AppState.hero_id = String(sel.get("hero_id", ""))
	AppState.mode = String(setup_used.get("mode", "AI"))
	AppState.ai_strength = String(setup_used.get("ai_strength", AppState.ai_strength))
	AppState.deck = (setup_used.get("deck", []) as Array).duplicate()
	AppState.sideboard = (setup_used.get("sideboard", []) as Array).duplicate()
	AppState.runes = (setup_used.get("runes", []) as Array).duplicate(true)
	AppState.battlefields = (setup_used.get("battlefields", []) as Array).duplicate()
	AppState.opp_deck = (setup_used.get("opp_deck", []) as Array).duplicate()
	AppState.opp_sideboard = (setup_used.get("opp_sideboard", []) as Array).duplicate()
	AppState.neeko_legends = (setup_used.get("neeko_legends", []) as Array).duplicate()
	AppState.opp_neeko_legends = (setup_used.get("opp_neeko_legends", []) as Array).duplicate()
	AppState.opp_runes = (setup_used.get("opp_runes", []) as Array).duplicate(true)
	AppState.opp_battlefields = (setup_used.get("opp_battlefields", []) as Array).duplicate()
	AppState.opp_legend = String(setup_used.get("opp_legend", ""))
	AppState.opp_legend_id = String(setup_used.get("opp_legend_id", ""))
	AppState.opp_hero_id = String(setup_used.get("opp_hero_id", ""))
	AppState.opp_legend_effect = String(setup_used.get("opp_legend_effect", ""))
	var meta: Dictionary = data.get("meta", {}) as Dictionary
	if String(meta.get("deck_name", "")) != "":
		AppState.deck_name = String(meta["deck_name"])
	bundle = _bundle_from_selector(replay_selector)
	sim = BattleSim.new(bundle, seed_value, setup_used)
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	sim.finished.connect(_on_finished)
	_attach_audio(sim)
	_build_battle_ui()
	_begin_replay_recording(setup_used)
	replay_selector = sel.duplicate(true)
	replay_setup = setup_used.duplicate(true)
	if DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(true)
	render()
	_maybe_sideboard_then_mulligan()
	_play_battle_music()
	var meta_sig := String(meta.get("card_sig", ""))
	var sig_warn: bool = meta_sig != "" \
		and SeedCode.card_sig(setup_used, sim.cards, sim.bf_cards) != meta_sig
	if sig_warn:
		hint("卡表已更新：开局可能与战报不完全一致")
	else:
		hint("已按种子 %d 开局" % seed_value)


## 建对战页的全部控件（开局与复盘共用）。
func _build_battle_ui() -> void:
	_build_bf_art()
	_build_board()
	_build_hud()
	_build_points_rail()
	_build_piles()
	_build_zone_dividers()
	_build_sidebar()
	_build_hand_bar()
	_build_overlays()
	_build_target_line()
	_build_chain_window()
	_build_menu()   # 顶栏菜单最后建，靠 z_index 压在手牌与浮层之上
	# 符文栏 = 棋盘左下空地单排横铺（参考客户端口径）；左栏只留身份盒 + 符文库堆。
	if rune_zone_board != null:
		_move_into_rune_zone(rune_field_box, 0.0, 0.0, RUNE_ZONE_W, RUNE_ZONE_H)
		# 符文区右侧不再摆任何文字（符文区标题/法力/符能读数统一进战报面板），
		# rune_count_label / rune_energy_label / rune_power_box 留在隐藏容器里不再入树
	# 左栏身份/牌库统计整块撤掉（维护者 2026-11-15：截图圈的那块全去掉）。
	# 我的比分看左缘积分轨即可（LoR 同款）；牌库/符文库张数看各自牌堆角标。
	if base_gear_zone != null and gear_box != null:
		gear_box.reparent(base_gear_zone)
		gear_box.position = Vector2.ZERO
		gear_box.size = base_gear_zone.size
	if foe_gear_zone != null and foe_gear_box != null:
		# foe_gear_box 还没有父节点，reparent() 会报错；直接 add_child
		if foe_gear_box.get_parent() != null:
			foe_gear_box.reparent(foe_gear_zone)
		else:
			foe_gear_zone.add_child(foe_gear_box)
		foe_gear_box.position = Vector2.ZERO
		foe_gear_box.size = foe_gear_zone.size
	_build_sideboard_dialog()
	ai_timer = Timer.new()
	ai_timer.wait_time = 0.30
	ai_timer.one_shot = true
	ai_timer.timeout.connect(_ai_tick)
	add_child(ai_timer)
	# Claude 档：HTTP 请求在工作线程里跑，主线程继续渲染；回调在主线程落子。
	llm_http = HTTPRequest.new()
	llm_http.timeout = 120.0
	llm_http.request_completed.connect(_on_llm_request_completed)
	add_child(llm_http)
	# AI 回合里的「对手打出」信息窗：若没人点确认，10 秒后自动继续，
	# 避免信息窗把 AI 永久冻结（战报 2026-11-19：击杀后停在展示窗）。
	fx_auto_timer = Timer.new()
	fx_auto_timer.one_shot = true
	fx_auto_timer.wait_time = 10.0
	fx_auto_timer.timeout.connect(_on_fx_auto_timeout)
	add_child(fx_auto_timer)
	prompt_timer = Timer.new()
	prompt_timer.one_shot = true
	prompt_timer.timeout.connect(_on_prompt_delay_done)
	add_child(prompt_timer)
	key_pass_timer = Timer.new()
	key_pass_timer.one_shot = true
	key_pass_timer.wait_time = 0.45
	key_pass_timer.timeout.connect(_on_key_pass_timeout)
	add_child(key_pass_timer)


# ---------- 战报复盘：录制 ----------
## 记录这局 sim 的构造参数：复盘时用同一份卡池/卡组/种子重建。
func _begin_replay_recording(setup: Dictionary) -> void:
	replay_setup = setup.duplicate(true)
	replay_selector = {
		"pool_id": AppState.pool_id,
		"format": AppState.format,
		"use_custom": AppState.use_custom,
		"legend_id": AppState.legend_id,
		"hero_id": AppState.hero_id,
		"pool": String(bundle.get("pool", "")),
	}
	replay_snapshots = []
	_snap_sig = ""
	_last_fx_seq = 0
	_last_log_index = 0
	replay_recording = true


## 只有「没有任何待决/链」的稳定时刻才存快照：回放端不需要还原浮层。
func _sim_stable() -> bool:
	if sim == null:
		return false
	if not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty():
		return false
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty():
		return false
	if not sim.pending_discard.is_empty() or not sim.pending_alt_play.is_empty():
		return false
	if not sim.pending_extra_cost.is_empty() or not sim.pending_blade_ready.is_empty():
		return false
	if not sim.pending_wrist_choice.is_empty():
		return false
	if not sim.pending_echo_repeat.is_empty() or not sim.pending_trash_replay.is_empty():
		return false
	if not sim.pending_repeat_exec.is_empty() or not sim.pending_attack.is_empty():
		return false
	if not sim.pending_combat_showdown.is_empty() or not sim.pending_zhonya_choice.is_empty():
		return false
	return not discard_pending


## 存一帧完整状态（含自上一帧以来的视觉事件）。
func _record_replay_snapshot(label: String = "") -> void:
	if sim == null or replay_mode or not replay_recording:
		return
	if not _sim_stable():
		return
	var sig: String = sim.snapshot_signature()
	if sig == _snap_sig:
		return
	_snap_sig = sig
	var log_index: int = (sim.battle_log as Array).size()
	# 自动标签 = 自上一帧以来最后一条战报（动作结束后一眼能看懂这一步做了什么）。
	if label == "" and log_index > _last_log_index:
		var last: Dictionary = sim.battle_log[log_index - 1]
		label = String(last.get("m", ""))
	_last_log_index = log_index
	var fx: Array = []
	for e in (sim.fx_journal as Array):
		if int((e as Dictionary).get("seq", 0)) > _last_fx_seq:
			fx.append((e as Dictionary).duplicate(true))
	if not fx.is_empty():
		_last_fx_seq = int((fx.back() as Dictionary).get("seq", _last_fx_seq))
	replay_snapshots.append({
		"seq": replay_snapshots.size(),
		"turn": int(sim.turn),
		"side": int(sim.side),
		"phase": String(sim.phase),
		"label": label,
		"log_index": log_index,
		"fx_seq": _last_fx_seq,
		"rng_state": int(sim.rng.state),
		"state": sim.capture_snapshot(),
		"fx": fx,
	})
	# 本帧刚入历史：立刻刷新悔步按钮，否则 render 里「先刷按钮、后录快照」的顺序
	# 会让刚打出单位后的按钮停留在上一帧的禁用状态（要点一下/下一次渲染才亮）。
	_refresh_undo_btns()


## 复盘文件里的 bundle 选择器 → 重建同一份卡池/传奇/英雄/禁卡口径。
func _bundle_from_selector(sel: Dictionary) -> Dictionary:
	if sel.is_empty():
		return _bundle_for_state()
	var pool := String(sel.get("pool_id", DeckStore.ALL_POOL))
	var base: Dictionary
	if pool == DeckStore.ALL_POOL or pool == "":
		base = CardDB.bundle_of(DeckStore.ALL_POOL)
	elif CardDB.available_pools().has(pool):
		base = CardDB.bundle_of(pool)
	else:
		base = CardDB.bundle()
	var fmt := String(sel.get("format", "wild"))
	if bool(sel.get("use_custom", false)):
		var lid := String(sel.get("legend_id", ""))
		if lid == "":
			lid = DeckStore.default_legend_id(base)
		return DeckStore.legend_bundle(base, lid, String(sel.get("hero_id", "")), fmt)
	return DeckStore.format_bundle(base, fmt)


## 旧战报的击杀事件只记了 cid/name；指示物（影分身等）cid 为空、旧版 name 也空，
## 回放结算窗就会黑卡。从各帧快照的单位表（token 的 card 仍保留）补回 uid → 卡名。
func _backfill_replay_token_names(data: Dictionary) -> void:
	var names := {}
	for snap_v in (data.get("snapshots", []) as Array):
		var st: Dictionary = (snap_v as Dictionary).get("state", {})
		for u_v in (st.get("units", []) as Array):
			var u: Dictionary = u_v
			if String(u.get("cid", "")) != "":
				continue
			var nm := String((u.get("card", {}) as Dictionary).get("name", ""))
			if nm != "":
				names[int(u.get("uid", -1))] = nm
	if names.is_empty():
		return
	for snap_v2 in (data.get("snapshots", []) as Array):
		for ev_v in ((snap_v2 as Dictionary).get("fx", []) as Array):
			var ev: Dictionary = ev_v
			if String(ev.get("kind", "")) != "combat_kill":
				continue
			for k_v in (ev.get("kills", []) as Array):
				var k: Dictionary = k_v
				if String(k.get("cid", "")) == "" and String(k.get("name", "")) == "" \
						and names.has(int(k.get("uid", -1))):
					k["name"] = names[int(k.get("uid", -1))]


# ---------- 战报复盘：回放 ----------

## 从复盘 JSON 进入只读回放：重建同配置 sim + 控件，然后跳到第 0 帧。
## 播放方式由开始页「战报回放」指定（步进 / 自动），读一次即清空；
## 对局菜单「载入复盘」进入时走默认自动模式。
func _boot_replay(data: Dictionary) -> void:
	_close_replay_insights()
	replay_data = data
	_replay_insights_cache = {}
	# 旧战报的击杀事件只记了 cid，指示物（影分身等）cid 为空 → 回放结算窗黑卡。
	# 从各帧快照的单位表补回 uid → 卡名，_show_fx 就能按名字映射 token 卡图。
	_backfill_replay_token_names(data)
	replay_mode = true
	replay_recording = false
	# 回放是本地只读模式：若从联机对局里切入，先关掉联机会话，避免 _view_side /
	# AI 接管仍按 NetMatch 的角色走。
	if _net_active():
		var nm_rep := _netm_ref()
		if nm_rep != null:
			nm_rep.shutdown()
		_net_owned = false
	replay_manual = AppState.replay_manual
	AppState.replay_manual = false
	var meta: Dictionary = data.get("meta", {})
	seed_value = int(meta.get("seed", 0))
	replay_selector = (data.get("bundle", {}) as Dictionary).duplicate(true)
	replay_setup = (data.get("setup", {}) as Dictionary).duplicate(true)
	bundle = _bundle_from_selector(replay_selector)
	var setup_used: Dictionary = replay_setup.duplicate(true)
	if setup_used.is_empty():
		setup_used = AppState.battle_setup()
	# 战报顶层的 decks / runes 是回放所需的自选卡组；旧版 setup 里没有这些字段，
	# 或新战报 seed_code 只带选择器时，回放仍要把它们还原出来。
	var rep_decks: Dictionary = data.get("decks", {}) as Dictionary
	for pair_v in [["deck", "side0"], ["opp_deck", "side1"],
			["runes", "side0_runes"], ["opp_runes", "side1_runes"]]:
		var pair: Array = pair_v
		if not (setup_used.get(String(pair[0]), []) as Array).is_empty():
			continue
		var dv: Array = (rep_decks.get(String(pair[1]), []) as Array)
		if not dv.is_empty():
			setup_used[String(pair[0])] = dv.duplicate(true)
	# 回放 UI 的口径跟着这份复盘走，避免顶栏显示成当前大厅的赛制/卡组名。
	AppState.format = String(replay_selector.get("format", meta.get("format", AppState.format)))
	AppState.pool_id = String(replay_selector.get("pool_id", AppState.pool_id))
	AppState.deck_pool_id = AppState.pool_id
	AppState.use_custom = bool(replay_selector.get("use_custom", AppState.use_custom))
	AppState.legend_id = String(replay_selector.get("legend_id", AppState.legend_id))
	AppState.hero_id = String(replay_selector.get("hero_id", AppState.hero_id))
	AppState.mode = String(setup_used.get("mode", meta.get("mode", AppState.mode)))
	AppState.ai_strength = String(setup_used.get("ai_strength", AppState.ai_strength))
	if String(meta.get("deck_name", "")) != "":
		AppState.deck_name = String(meta["deck_name"])
	sim = BattleSim.new(bundle, seed_value, setup_used)
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	# 回放是只读的：不弹交互式伤害分配（热座口径会挂 pending_damage 等真人确认）。
	sim.damage_assign_ui = false
	sim.finished.connect(_on_finished)
	_attach_audio(sim)
	_build_battle_ui()
	_build_replay_bar()
	_replay_goto(0)
	_play_battle_music()
	queue_redraw()
	# 卡表签名不一致 → 提示快照里的牌面可能已随版本变化。
	var replay_sig := String(meta.get("card_sig", ""))
	if replay_sig != "":
		var cur_sig := SeedCode.card_sig(setup_used, sim.cards, sim.bf_cards)
		if cur_sig != replay_sig:
			hint("卡表已更新：回放按快照还原，可能与原局有差异")
	# 首页「分享战报」：回放页显示后直接弹导出/分段分享，不用再找菜单。
	if AppState.replay_export_on_boot:
		AppState.replay_export_on_boot = false
		call_deferred("_export_report")


func _build_replay_bar() -> void:
	# 宽度给足：回放条含导航/播放/速度/模式/帧号/导出/复盘分析/继续战斗/退出复盘
	replay_bar = _panel(415.0, 6.0, 1090.0, 58.0, C_GOLD, true)
	replay_bar.z_index = 200
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.position = Vector2(14.0, 9.0)
	h.size = Vector2(1062.0, 40.0)
	replay_bar.add_child(h)
	h.add_child(_btn("⏮", Callable(self, "_replay_first"), 42, 34))
	h.add_child(_btn("◀", Callable(self, "_replay_prev"), 42, 34))
	replay_play_btn = _btn("▶ 播放", Callable(self, "_replay_toggle"), 88, 34)
	h.add_child(replay_play_btn)
	h.add_child(_btn("▶|", Callable(self, "_replay_next"), 42, 34))
	h.add_child(_btn("⏭", Callable(self, "_replay_last"), 42, 34))
	replay_speed_btn = _btn("速度 1x", Callable(self, "_replay_cycle_speed"), 84, 34)
	h.add_child(replay_speed_btn)
	replay_mode_btn = _btn("模式：自动", Callable(self, "_replay_cycle_mode"), 92, 34)
	h.add_child(replay_mode_btn)
	replay_label = _label("", 13, C_TEXT)
	replay_label.custom_minimum_size = Vector2(180, 34)
	replay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(replay_label)
	h.add_child(_btn("导出战报", Callable(self, "_export_report"), 90, 34))
	replay_insights_btn = _btn("复盘分析", Callable(self, "_open_replay_insights"), 90, 34, true)
	h.add_child(replay_insights_btn)
	replay_continue_btn = _btn("继续战斗", Callable(self, "_open_replay_continue_choice"), 96, 34, true)
	h.add_child(replay_continue_btn)
	h.add_child(_btn("退出复盘", Callable(self, "_replay_exit"), 96, 34))
	replay_timer = Timer.new()
	replay_timer.wait_time = 0.9
	replay_timer.one_shot = false
	replay_timer.timeout.connect(_replay_tick)
	add_child(replay_timer)


## 回放页「复盘分析」：按 ReplayInsights.analyze 的逐回合结果打开仿符文知知报告浮层。
## 分析结果按这份 replay_data 缓存，反复开关不重复计算。
func _open_replay_insights() -> void:
	if not replay_mode or replay_data.is_empty():
		return
	if replay_insights_panel != null and is_instance_valid(replay_insights_panel):
		return
	_replay_pause()
	var ins: Dictionary = _replay_insights_cache.get("ins", {}) as Dictionary
	if ins.is_empty():
		ins = ReplayInsights.analyze(replay_data)
		if ins.is_empty():
			hint("这份战报缺少可分析的快照，无法生成复盘分析")
			return
		_replay_insights_cache["ins"] = ins
	var snaps: Array = replay_data.get("snapshots", [])
	var start_turn := 1
	if replay_index >= 0 and replay_index < snaps.size():
		start_turn = int((snaps[replay_index] as Dictionary).get("turn", 1))
	replay_insights_panel = ReplayInsightsPanel.new()
	replay_insights_panel.name = "ReplayInsightsPanel"
	replay_insights_panel.configure(ins, replay_data, self, start_turn)
	replay_insights_panel.closed.connect(_on_replay_insights_closed)
	add_child(replay_insights_panel)


func _on_replay_insights_closed() -> void:
	replay_insights_panel = null


func _close_replay_insights() -> void:
	if replay_insights_panel != null and is_instance_valid(replay_insights_panel):
		replay_insights_panel.close()
	replay_insights_panel = null


## 把回放定位到指定回合的末帧（优先本回合行动方的最后一帧），供分析面板切换回合时同步。
func _replay_seek_turn(turn: int, actor: int = -1) -> void:
	if not replay_mode or replay_data.is_empty():
		return
	var snaps: Array = replay_data.get("snapshots", [])
	var best := -1
	var best_actor := -1
	for i in range(snaps.size()):
		if typeof(snaps[i]) != TYPE_DICTIONARY:
			continue
		var sp: Dictionary = snaps[i]
		if int(sp.get("turn", -1)) != turn:
			continue
		best = i
		if actor >= 0 and int(sp.get("side", -1)) == actor:
			best_actor = i
	if best_actor >= 0:
		best = best_actor
	if best >= 0:
		_replay_pause()
		_replay_goto(best)


func _replay_count() -> int:
	return (replay_data.get("snapshots", []) as Array).size()


## 外部导入回放（RiftAtlas 官方）：状态只还原棋盘可读信息，不能当作本机对局续打。
func _replay_is_external() -> bool:
	return String((replay_data.get("meta", {}) as Dictionary).get("source", "")) == "riftatlas-replay"


func _replay_goto(i: int) -> void:
	# 向前推进时才播该帧的视觉事件；倒带/跳帧只还原静态棋盘。
	var forward: bool = i >= replay_index
	_replay_forward = forward
	var snaps: Array = replay_data.get("snapshots", [])
	if snaps.is_empty():
		return
	replay_index = clampi(i, 0, snaps.size() - 1)
	var snap: Dictionary = snaps[replay_index]
	sim.restore_snapshot(snap.get("state", {}))
	# RNG 不在快照里：从该帧记录恢复，保证「从当前帧继续战斗」后
	# 抽牌/洗牌与原始对局同种子一致。
	sim.rng.state = int(snap.get("rng_state", sim.rng.state))
	# 快照还原会清空日志：按该帧的 log_index 重新截取整份战报。
	var full_log: Array = replay_data.get("log", [])
	var upto: int = clampi(int(snap.get("log_index", 0)), 0, full_log.size())
	sim.battle_log = full_log.slice(0, upto).duplicate(true)
	sim.lines = sim.battle_log.slice(maxi(0, sim.battle_log.size() - 240))
	sim.fx_queue = []
	if forward:
		for e in (snap.get("fx", []) as Array):
			var ev: Dictionary = (e as Dictionary).duplicate(true)
			ev.erase("seq")
			sim.fx_queue.append(ev)
	_update_replay_bar()
	render()


func _replay_goto_relative(d: int) -> void:
	_replay_goto(replay_index + d)


func _replay_first() -> void:
	_replay_pause()
	_replay_goto(0)


func _replay_last() -> void:
	_replay_pause()
	_replay_goto(_replay_count() - 1)


func _replay_prev() -> void:
	_replay_pause()
	_replay_goto(replay_index - 1)


func _replay_next() -> void:
	_replay_pause()
	_replay_goto(replay_index + 1)


func _replay_toggle() -> void:
	# 步进模式：主按钮 = 单步。每点一次走一步；击杀/回响结算窗先由人点确认（同真人对局）。
	if replay_manual:
		if fx_open:
			_fx_confirm()
			return
		if replay_index >= _replay_count() - 1:
			_replay_goto(0)
			return
		_replay_goto(replay_index + 1)
		return
	if replay_playing:
		_replay_pause()
		return
	if replay_index >= _replay_count() - 1:
		_replay_goto(0)
	replay_playing = true
	replay_play_btn.text = "⏸ 暂停"
	replay_timer.wait_time = 0.9 / maxf(0.25, replay_speed)
	replay_timer.start()


## 步进 / 自动 互切：切到自动立即开始播，切到步进先停住。
func _replay_cycle_mode() -> void:
	replay_manual = not replay_manual
	if replay_manual:
		_replay_pause()
	else:
		if replay_index >= _replay_count() - 1:
			_replay_goto(0)
		replay_playing = true
		replay_timer.wait_time = 0.9 / maxf(0.25, replay_speed)
		replay_timer.start()
	_update_replay_bar()


func _replay_pause() -> void:
	replay_playing = false
	if replay_timer != null:
		replay_timer.stop()
	if replay_play_btn != null:
		replay_play_btn.text = "▶ 下一步" if replay_manual else "▶ 播放"


func _replay_tick() -> void:
	if not replay_mode or not replay_playing:
		return
	# 击杀/回响结算窗：回放自动确认，不等人点。
	if fx_open:
		_fx_confirm()
		return
	if replay_index >= _replay_count() - 1:
		_replay_pause()
		return
	_replay_goto(replay_index + 1)


func _replay_cycle_speed() -> void:
	replay_speed = 2.0 if is_equal_approx(replay_speed, 1.0) else (
		0.5 if is_equal_approx(replay_speed, 2.0) else 1.0)
	if replay_speed_btn != null:
		replay_speed_btn.text = "速度 %s" % ("0.5x" if is_equal_approx(replay_speed, 0.5) else (
			"2x" if is_equal_approx(replay_speed, 2.0) else "1x"))
	if replay_timer != null and replay_playing:
		replay_timer.wait_time = 0.9 / maxf(0.25, replay_speed)


func _update_replay_bar() -> void:
	# 主按钮文案随模式走：步进 = 每点一次走一步；自动 = 播放/暂停切换。
	if replay_mode_btn != null:
		replay_mode_btn.text = "模式：步进" if replay_manual else "模式：自动"
	if replay_play_btn != null:
		replay_play_btn.text = ("▶ 下一步" if replay_manual
			else ("⏸ 暂停" if replay_playing else "▶ 播放"))
	var can_continue: bool = sim != null and int(sim.winner) == -1 \
		and String(sim.phase) == "MAIN" and not _replay_is_external()
	if replay_continue_btn != null:
		replay_continue_btn.disabled = not can_continue
		replay_continue_btn.tooltip_text = ("从当前帧继续战斗（同种子 / 同 AI）" \
			if can_continue else ("外部导入回放仅支持只读查看" if _replay_is_external() \
			else "该帧不可继续（已结束或非行动阶段）"))
	if replay_label == null:
		return
	var snaps: Array = replay_data.get("snapshots", [])
	if snaps.is_empty():
		replay_label.text = "复盘文件没有快照"
		if replay_continue_btn != null:
			replay_continue_btn.disabled = true
		return
	var snap: Dictionary = snaps[replay_index]
	var lab := String(snap.get("label", ""))
	if lab.length() > 42:
		lab = lab.substr(0, 42) + "…"
	replay_label.text = "%d/%d · T%d · %s · %s" % [
		replay_index + 1, snaps.size(), int(snap.get("turn", 1)),
		sim.side_name(int(snap.get("side", 0))), lab]


func _replay_exit() -> void:
	_replay_pause()
	_close_replay_insights()
	replay_mode = false
	replay_data = {}
	AppState.pending_replay = {}
	get_tree().change_scene_to_file("res://scenes/Start.tscn")


## 默认入口（测试/旧调用）：沿用原模式，人类 side 0。
func _replay_continue() -> void:
	var orig_mode := String(replay_setup.get("mode", sim.mode if sim != null else "AI"))
	_replay_continue_as(0, orig_mode == "AI")


## 打开「继续战斗」选边面板：我控制 side 0 / side 1 + 对手 AI 接管 / 纯自对弈。
func _open_replay_continue_choice() -> void:
	if not replay_mode or sim == null:
		return
	if _replay_is_external():
		hint("RiftAtlas 官方回放仅支持只读查看，不能继续战斗")
		return
	if int(sim.winner) != -1 or String(sim.phase) != "MAIN":
		hint("该帧不可继续（已结束或非行动阶段）")
		return
	if replay_continue_panel != null and is_instance_valid(replay_continue_panel):
		replay_continue_panel.queue_free()
	replay_continue_panel = Control.new()
	replay_continue_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	replay_continue_panel.z_index = 300
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	replay_continue_panel.add_child(bg)
	var pw := 720.0
	var ph := 400.0
	var panel := _panel((DESIGN_W - pw) * 0.5, (DESIGN_H - ph) * 0.5, pw, ph,
		C_GOLD, true)
	# _panel() 内部会先 add_child 到对战页根节点；选边面板要挂到自己的遮罩层里
	# （否则关闭遮罩时面板不会被释放，残留在页面上）。
	if panel.get_parent() != null:
		panel.get_parent().remove_child(panel)
	replay_continue_panel.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(_label("继续战斗 · 选择你的席位", 24, C_GOLD))
	v.add_child(_label(
		"从当前战报帧继续：选择你控制哪一侧，对手交给 AI，或纯自对弈（两侧都由你操作）。\n"
		+ "选 side 1 = 从后手方接手；AI 接管对手侧后会按当前 AI 档位自动行动。",
		14, C_MUTED))
	v.add_child(_btn("我控制 side 0（先手）· 对手 AI 接管",
		Callable(self, "_replay_continue_as").bind(0, true), 0, 48, true))
	v.add_child(_btn("我控制 side 1（后手）· 对手 AI 接管",
		Callable(self, "_replay_continue_as").bind(1, true), 0, 48, true))
	v.add_child(_btn("纯自对弈 · 两侧都由你操作",
		Callable(self, "_replay_continue_as").bind(0, false), 0, 48))
	v.add_child(_btn("取消", Callable(self, "_close_replay_continue_choice"), 0, 44))
	add_child(replay_continue_panel)


func _close_replay_continue_choice() -> void:
	if replay_continue_panel != null:
		replay_continue_panel.queue_free()
		replay_continue_panel = null


## 从当前回放帧继续战斗：选择控制侧与 AI 接管对手侧。
## 当前帧已经是稳定快照，直接关掉只读模式、移除回放条即可恢复交互。
func _replay_continue_as(player_side: int, opp_ai: bool) -> void:
	_close_replay_continue_choice()
	_close_replay_insights()
	if not replay_mode or sim == null:
		return
	if _replay_is_external():
		hint("RiftAtlas 官方回放仅支持只读查看，不能继续战斗")
		return
	if int(sim.winner) != -1:
		hint("战报已经结束，无法继续战斗")
		return
	if String(sim.phase) != "MAIN":
		hint("该帧不是行动阶段，无法继续战斗")
		return
	player_side = clampi(player_side, 0, 1)
	var frame_no := replay_index + 1
	var frame_count := _replay_count()
	var ai_txt := String(sim.ai_strength)
	if ai_txt == "league":
		ai_txt = "联赛 · PIMC"
	elif ai_txt == "ppo":
		ai_txt = "专家 · PPO"
	elif ai_txt == "claude":
		ai_txt = "Claude"
	var sel: Dictionary = replay_selector.duplicate(true)
	var setup: Dictionary = replay_setup.duplicate(true)
	# 应用席位：玩家侧人类；opp_ai 时另一侧交给 AI，否则纯自对弈。
	sim.mode = "AI" if opp_ai else "hotseat"
	sim.ai_both_sides = false
	sim.ai_sides = [player_side == 1, player_side == 0] if opp_ai else [false, false]
	# 续战是活对局：打开交互式伤害分配（回放只读时是关的）。
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	setup["mode"] = sim.mode
	setup["ai_sides"] = (sim.ai_sides as Array).duplicate()
	_replay_pause()
	replay_mode = false
	if replay_timer != null:
		replay_timer.stop()
		replay_timer.queue_free()
		replay_timer = null
	if replay_bar != null and is_instance_valid(replay_bar):
		replay_bar.queue_free()
	replay_bar = null
	replay_label = null
	replay_play_btn = null
	replay_speed_btn = null
	replay_mode_btn = null
	replay_continue_btn = null
	replay_data = {}
	AppState.pending_replay = {}
	# 保留原始卡池/卡组/AI 档位，从当前帧开始新一段录制。
	_begin_replay_recording(setup)
	replay_selector = sel
	replay_setup = setup
	_last_saved_turn = -1
	var ai_part := " · AI %s" % ai_txt if ai_txt != "" else ""
	hint("已从战报第 %d/%d 帧继续战斗：你控制 side %d%s（同种子%s）" % [
		frame_no, frame_count, player_side, " · 对手 AI" if opp_ai else " · 纯自对弈", ai_part])
	render()
	_after_turn()


## 菜单入口：选一份 user://reports 下的复盘 JSON → 重启对战场景进入回放。
func _open_replay_dialog() -> void:
	_toggle_menu(false)
	if replay_file_dialog == null:
		replay_file_dialog = FileDialog.new()
		replay_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		replay_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		replay_file_dialog.filters = PackedStringArray(["*.json ; 战报复盘"])
		replay_file_dialog.title = "载入战报复盘"
		replay_file_dialog.size = Vector2i(900, 620)
		replay_file_dialog.file_selected.connect(_on_replay_file_selected)
		add_child(replay_file_dialog)
	var dir := ProjectSettings.globalize_path("user://reports")
	DirAccess.make_dir_recursive_absolute(dir)
	replay_file_dialog.current_dir = dir
	replay_file_dialog.popup_centered()


func _on_replay_file_selected(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		hint("无法读取复盘文件：%s" % path)
		return
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		hint("不是有效的战报复盘文件（缺少 riftbound-replay 标记）")
		return
	var data: Dictionary = parsed
	if RiftatlasReplay.is_official(data):
		var conv := RiftatlasReplay.to_replay(data)
		if conv.is_empty():
			hint("RiftAtlas 官方回放解析失败：没有可用的对局帧")
			return
		data = conv
	elif String(data.get("format", "")) != "riftbound-replay":
		hint("不是有效的战报复盘文件（缺少 riftbound-replay 标记）")
		return
	AppState.pending_replay = data
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


# ---------- 战前准备（官方 110–118）：选战场 + 定先后手 ----------
# 官方 1v1 决斗：每人带 3 张战场，本局只用其中 1 张（487.4.a / 487.5），
# 回合顺序用「所有玩家一致同意的公平随机方式」决定（115），后手首召出阶段 +1 符文（487.7）。
# 这里把两步做成开局前的独立环节：确认之前不建 sim —— 战场是全程序都读的固定量。

const PREGAME_X := 370.0
const PREGAME_Y := 104.0
const PREGAME_W := 1180.0
const PREGAME_H := 800.0
const PREGAME_CARD_W := 330.0
const PREGAME_CARD_H := 236.0
const PREGAME_NAME_H := 30.0

var pregame_layer: Control
var pregame_page: Control
var pregame_candidates: Array = []       # 我方 3 张候选战场（{id,name,description}）
var pregame_opp_candidates: Array = []
var pregame_pick: String = ""
var pregame_opp_pick: String = ""
var pregame_first_side: int = -1         # -1 = 还没掷硬币
var pregame_card_nodes: Array = []
var pregame_confirm_btn: Button
var pregame_step2: bool = false
var pregame_busy: bool = false
var coin_disc: Panel
var coin_face: Label
var coin_result: Label
var coin_comp: Label
var coin_flip_btn: Button
var coin_start_btn: Button


## 候选战场：卡组携带的 3 张优先，不足按卡池默认补齐；标准模式下剔除禁卡战场。
func _pregame_candidates_for(src: Array) -> Array:
	var out: Array = []
	var seen := {}
	for x in src:
		var bid := String(x)
		if bid == "" or seen.has(bid):
			continue
		if AppState.format == "normal" \
				and DeckStore.is_banned_battlefield(bundle, bid, AppState.format):
			continue
		var info := DeckStore.battlefield_by_id(bundle, bid)
		if info.is_empty():
			continue
		seen[bid] = true
		out.append(info)
	if out.size() < 3:
		for cand in DeckStore.default_battlefields(bundle, 3, AppState.format):
			var bid2 := String(cand)
			if bid2 == "" or seen.has(bid2):
				continue
			var i2 := DeckStore.battlefield_by_id(bundle, bid2)
			if i2.is_empty():
				continue
			seen[bid2] = true
			out.append(i2)
			if out.size() >= 3:
				break
	return out


## 把战前准备的结果注进 BattleSim 的 custom 参数：
## battlefields[0] = 本局我方战场（引擎口径），opp_battlefields[0] = 对手战场。
func _pregame_setup(base: Dictionary) -> Dictionary:
	var out := base.duplicate(true)
	if pregame_pick != "":
		var ids: Array = [pregame_pick]
		for c in pregame_candidates:
			var bid := String((c as Dictionary).get("id", ""))
			if bid != "" and bid != pregame_pick:
				ids.append(bid)
		out["battlefields"] = ids
	if pregame_opp_pick != "":
		out["opp_battlefields"] = [pregame_opp_pick]
	if pregame_first_side >= 0:
		out["first_side"] = pregame_first_side
	# 备牌调整必须先于发牌：否则起手会从换备前的牌库里抽出来，
	# 玩家能一边把某张换出主牌、一边把它留在手里（见 BattleSim.defer_deal）。
	out["defer_deal"] = true
	return out


func _pregame_put(n: Control, x: float, y: float, w: float, h: float) -> Control:
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	pregame_page.add_child(n)
	return n


func _build_pregame() -> void:
	pregame_candidates = _pregame_candidates_for(AppState.battlefields)
	pregame_opp_candidates = _pregame_candidates_for(AppState.opp_battlefields)
	# 双方都没有可用战场（极端存档）→ 直接开局，不拿空弹窗堵住玩家
	if pregame_candidates.is_empty():
		AppState.pregame_pending = false
		_boot_battle()
		return
	pregame_pick = ""
	pregame_step2 = false
	pregame_busy = false
	pregame_first_side = -1
	# 对手的战场由 AI 随机锁定（官方 487.5：随机选出一个），确认后才在第二步揭晓
	_pregame_pick_opp(pregame_pick)

	pregame_layer = Control.new()
	pregame_layer.position = Vector2.ZERO
	pregame_layer.size = Vector2(DESIGN_W, DESIGN_H)
	pregame_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	pregame_layer.z_index = 120
	add_child(pregame_layer)

	# 压暗底：与其它模态同一套径向遮罩，保证「弹窗浮在战场上」而不是「换了一页」
	var bg := ColorRect.new()
	bg.color = Color(1.0, 1.0, 1.0, 1.0)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://assets/ui/themes/ui_scrim.gdshader")
	bg.material = sm
	bg.position = Vector2.ZERO
	bg.size = Vector2(DESIGN_W, DESIGN_H)
	pregame_layer.add_child(bg)
	_register_full_bg(bg)

	var p := _panel(PREGAME_X, PREGAME_Y, PREGAME_W, PREGAME_H, C_GOLD, true)
	p.reparent(pregame_layer)
	pregame_page = Control.new()
	pregame_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	pregame_page.mouse_filter = Control.MOUSE_FILTER_PASS
	p.add_child(pregame_page)
	_build_pregame_step1()
	queue_redraw()


func _pregame_clear_page() -> void:
	if pregame_page == null:
		return
	for ch in pregame_page.get_children():
		pregame_page.remove_child(ch)
		ch.queue_free()
	pregame_card_nodes = []
	pregame_confirm_btn = null
	coin_disc = null
	coin_face = null
	coin_result = null
	coin_comp = null
	coin_flip_btn = null
	coin_start_btn = null


func _pregame_header(title: String, step: int) -> void:
	_pregame_put(_label(title, 30, C_GOLD), 4, 0, 520, 40)
	# 步骤条：走过的步骤暗金，当前步骤亮金
	var chips := ["① 选择战场", "② 决定先后手"]
	var cx := 720.0
	for i in range(chips.size()):
		var on: bool = (i + 1) == step
		var cl := _label(chips[i], 14, C_GOLD_HI if on else C_DIM)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if on:
			cl.add_theme_stylebox_override("normal",
				_sb(Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.14),
					Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.55), 1, 10))
		_pregame_put(cl, cx, 6.0, 180.0, 28.0)
		cx += 194.0
	var sep := ColorRect.new()
	sep.color = _accdim(0.18)
	_pregame_put(sep, 4, 46, 1120, 1)


func _build_pregame_step1() -> void:
	_pregame_clear_page()
	pregame_step2 = false
	_pregame_header("战前准备 · 选择战场", 1)
	var hint := _label("官方 110–118：双方各从携带的 3 张战场中定下 1 张，1v1 只用到 2 处战场；对手的战场由对手随机锁定。", 14, C_MUTED)
	_pregame_put(hint, 4, 58, 1120, 20)

	_pregame_put(_label("你的战场 · 3 选 1", 15, C_JADE), 4, 86, 460, 22)
	var x0 := 4.0
	for i in range(pregame_candidates.size()):
		var info: Dictionary = pregame_candidates[i]
		pregame_card_nodes.append(_pregame_card(info, x0 + float(i) * (PREGAME_CARD_W + 40.0),
			114.0, true))
	_pregame_put(_label("对手的战场 · 随机锁定（确认后揭晓）", 15, C_VERMILION), 4, 412, 700, 22)
	for i in range(pregame_opp_candidates.size()):
		var info2: Dictionary = pregame_opp_candidates[i]
		_pregame_card(info2, x0 + float(i) * (PREGAME_CARD_W + 40.0), 440.0, false)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	pregame_page.add_child(row)
	row.position = Vector2(4, 722)
	row.size = Vector2(1120, 52)
	row.add_child(_btn("🎲 随机定一张", Callable(self, "_pregame_random"), 200, 52))
	pregame_confirm_btn = _btn("确定战场", Callable(self, "_pregame_confirm"), 240, 52, true)
	pregame_confirm_btn.disabled = true
	row.add_child(pregame_confirm_btn)


## 一张战场候选卡：完整横版卡面（1040×744）+ 下方名牌。对手侧用卡背。
func _pregame_card(info: Dictionary, x: float, y: float, mine: bool) -> Dictionary:
	var w := PREGAME_CARD_W
	var h := PREGAME_CARD_H
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_STOP if mine else Control.MOUSE_FILTER_IGNORE
	_pregame_put(holder, x, y, w, h + PREGAME_NAME_H)

	var frame := Panel.new()
	frame.position = Vector2.ZERO
	frame.size = Vector2(w, h)
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel",
		_sb(Color(0.03, 0.05, 0.09, 0.96), Color(0.66, 0.80, 1.0, 0.20), 1, 8))
	holder.add_child(frame)

	var pic := TextureRect.new()
	pic.position = Vector2(1.0, 1.0)
	pic.size = Vector2(w - 2.0, h - 2.0)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex: Texture2D = null
	if mine:
		var bid := String(info.get("id", ""))
		tex = _bf_tex(bid)
		if tex == null:
			tex = _tex(bid)
	pic.texture = tex if tex != null else TEX_CARDBACK_BF
	frame.add_child(pic)
	if not mine:
		# 战场卡是横版（1040×744），卡背也必须「横置」：直接把竖版卡背拉进横框
		# 会把图案裁成半张。这里把卡背旋转 90° 再摆正，卡形与正面卡一致。
		pic.size = Vector2(h - 2.0, w - 2.0)
		pic.pivot_offset = pic.size * 0.5
		pic.position = Vector2(w * 0.5, h * 0.5) - pic.size * 0.5
		pic.rotation = PI * 0.5
		# 对手侧是「未知」：压暗卡背，中央一个问号，避免亮白卡背成为画面最亮的元素
		pic.modulate = Color(0.42, 0.46, 0.56, 0.85)
		var q := _label("?", 46, Color(0.72, 0.78, 0.88, 0.55))
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		q.set_anchors_preset(Control.PRESET_FULL_RECT)
		q.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(q)

	var badge := _label("✓ 选用", 12, Color(0.05, 0.08, 0.14))
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_stylebox_override("normal", _sb(C_GOLD, Color(0.04, 0.06, 0.10, 0.9), 1, 8))
	_pregame_put(badge, x + w - 70.0, y + 8.0, 62.0, 22.0)
	badge.visible = false
	badge.z_index = 3

	var bar := Panel.new()
	bar.position = Vector2(0.0, h)
	bar.size = Vector2(w, PREGAME_NAME_H)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("panel",
		_sb(Color(0.05, 0.08, 0.14, 0.96), Color(0.66, 0.80, 1.0, 0.14), 1, 6))
	holder.add_child(bar)
	var nm := _label(String(info.get("name", "?")), 15, C_TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.position = Vector2(6.0, 2.0)
	nm.size = Vector2(w - 12.0, PREGAME_NAME_H - 4.0)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(nm)

	var rec := {"id": String(info.get("id", "")), "holder": holder,
		"frame": frame, "name": nm, "badge": badge}
	if mine:
		holder.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed \
					and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_pregame_choose(String(rec["id"])))
		holder.mouse_entered.connect(func() -> void:
			if pregame_pick != String(rec["id"]):
				holder.modulate = Color(1.0, 1.0, 1.0, 1.0))
		holder.mouse_exited.connect(func() -> void: _pregame_style_cards())
		holder.modulate = Color(1.0, 1.0, 1.0, 0.82)
	return rec


func _pregame_choose(bid: String) -> void:
	pregame_pick = bid
	_pregame_style_cards()
	if pregame_confirm_btn != null:
		pregame_confirm_btn.disabled = false


func _pregame_style_cards() -> void:
	for i in range(pregame_card_nodes.size()):
		var rec: Dictionary = pregame_card_nodes[i]
		var on: bool = String(rec["id"]) == pregame_pick
		var holder := rec["holder"] as Control
		var frame := rec["frame"] as Panel
		var nm := rec["name"] as Label
		var badge := rec["badge"] as Label
		if holder == null or frame == null or nm == null or badge == null:
			continue
		frame.add_theme_stylebox_override("panel", _sb(
			Color(0.03, 0.05, 0.09, 0.96),
			C_GOLD if on else Color(0.66, 0.80, 1.0, 0.20), 3 if on else 1, 8))
		nm.add_theme_color_override("font_color", C_GOLD_HI if on else C_TEXT)
		badge.visible = on
		holder.modulate = Color(1.0, 1.0, 1.0, 1.0 if on else 0.82)
		holder.scale = Vector2(1.0, 1.0)


func _pregame_random() -> void:
	if pregame_candidates.is_empty():
		return
	var i := randi() % pregame_candidates.size()
	_pregame_choose(String((pregame_candidates[i] as Dictionary).get("id", "")))


func _pregame_confirm() -> void:
	if pregame_pick == "":
		return
	# 对手重新锁一次并避开我方已选的那张：1v1 桌面只有 2 处战场，
	# 双方撞同一张会让棋盘上出现两处同名战场（实体牌也凑不出来）
	_pregame_pick_opp(pregame_pick)
	_build_pregame_step2()


## 对手随机锁定一张战场；exclude 非空时避开该 id（除非没有别的可选）。
func _pregame_pick_opp(exclude: String) -> void:
	var pool: Array = []
	var all_ids: Array = []
	for c in pregame_opp_candidates:
		var bid := String((c as Dictionary).get("id", ""))
		if bid == "":
			continue
		all_ids.append(bid)
		if bid != exclude:
			pool.append(bid)
	if pool.is_empty():
		pool = all_ids
	pregame_opp_pick = String(pool[randi() % pool.size()]) if not pool.is_empty() else ""


func _pregame_mini_card(info: Dictionary, x: float, y: float, tag: String, tag_color: Color) -> void:
	var w := 250.0
	var h := 179.0
	var holder := Control.new()
	_pregame_put(holder, x, y, w, h + 62.0)
	var frame := Panel.new()
	frame.size = Vector2(w, h)
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.05, 0.09, 0.96), tag_color, 2, 8))
	holder.add_child(frame)
	var tex: Texture2D = _bf_tex(String(info.get("id", "")))
	if tex == null:
		tex = _tex(String(info.get("id", "")))
	if tex != null:
		var pic := TextureRect.new()
		pic.position = Vector2(1, 1)
		pic.size = Vector2(w - 2.0, h - 2.0)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.texture = tex
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(pic)
	var t := _label(tag, 13, tag_color)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pregame_put(t, x, y + h + 4.0, w, 18.0)
	var nm := _label(String(info.get("name", "?")), 15, C_TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.clip_text = true
	_pregame_put(nm, x, y + h + 24.0, w, 20)
	var desc := _label(String(info.get("description", "")).strip_edges(), 11, C_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.clip_text = true
	_pregame_put(desc, x, y + h + 44.0, w, 18)


func _build_pregame_step2() -> void:
	_pregame_clear_page()
	pregame_step2 = true
	_pregame_header("战前准备 · 决定先后手", 2)
	_pregame_put(_label("战场已定 —— 双方各 1 处，本局不再更换。", 14, C_MUTED), 4, 58, 900, 20)

	var mine: Dictionary = {}
	for c in pregame_candidates:
		if String((c as Dictionary).get("id", "")) == pregame_pick:
			mine = c
			break
	var theirs: Dictionary = {}
	for c in pregame_opp_candidates:
		if String((c as Dictionary).get("id", "")) == pregame_opp_pick:
			theirs = c
			break
	var row_w := 250.0 * 2.0 + 60.0
	var x0 := (1120.0 - row_w) * 0.5
	_pregame_mini_card(mine, x0, 92.0, "你", C_P0)
	_pregame_mini_card(theirs, x0 + 310.0, 92.0, "对手", C_P1)

	coin_disc = Panel.new()
	coin_disc.position = Vector2(1120.0 * 0.5 - 76.0, 352.0)
	coin_disc.size = Vector2(152.0, 152.0)
	coin_disc.pivot_offset = Vector2(76.0, 76.0)
	coin_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.17, 0.14, 0.08, 1.0)
	sb.border_color = C_GOLD
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(76)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 8)
	coin_disc.add_theme_stylebox_override("panel", sb)
	pregame_page.add_child(coin_disc)
	var ring := Panel.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.offset_left = 12.0
	ring.offset_top = 12.0
	ring.offset_right = -12.0
	ring.offset_bottom = -12.0
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0, 0, 0, 0)
	rsb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.45)
	rsb.set_border_width_all(1)
	rsb.set_corner_radius_all(64)
	ring.add_theme_stylebox_override("panel", rsb)
	coin_disc.add_child(ring)
	# 占位符必须用**半角** ?：全角「？」的 advance 是 1em（52px），
	# 但墨迹只落在左边 3~24px、右侧全是空白，而 Label 的居中对齐是按 advance 算的
	# —— 于是问号看起来比圆心偏左 12px（实测 63.5 vs 75.5）。
	# 半角 ? 的 advance（25px）与墨迹几乎同宽，居中即视觉居中。
	coin_face = _label("?", 52, C_DIM)
	coin_face.set_anchors_preset(Control.PRESET_FULL_RECT)
	coin_face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coin_face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	coin_disc.add_child(coin_face)

	coin_result = _label("掷硬币，决定谁先开启第一回合（官方 115：公平随机）", 20, C_MUTED)
	coin_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pregame_put(coin_result, 4, 520, 1120, 30)
	coin_comp = _label("后手补偿：后手方在自己游戏的第一个召出阶段额外召出 1 张符文（487.7）。", 13, C_DIM)
	coin_comp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pregame_put(coin_comp, 4, 554, 1120, 20)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	pregame_page.add_child(row)
	row.position = Vector2(4, 600)
	row.size = Vector2(1120, 54)
	coin_flip_btn = _btn("🎲 掷硬币", Callable(self, "_pregame_flip"), 220, 54)
	row.add_child(coin_flip_btn)
	coin_start_btn = _btn("开始对局", Callable(self, "_pregame_start"), 240, 54, true)
	coin_start_btn.visible = false
	row.add_child(coin_start_btn)


## 硬币正面的字：占位符「?」靠半角字形居中（见上方注释）；
## 结果字按字数收字号 —— "对手" 两个字按 52px 排会占掉 104px，
## 内圈装饰环直径只剩 127，字几乎贴到环上；收到 40px 留出呼吸。
func _set_coin_face(txt: String, col: Color) -> void:
	if coin_face == null or not is_instance_valid(coin_face):
		return
	coin_face.text = txt
	coin_face.add_theme_color_override("font_color", col)
	var n := txt.length()
	var fs := 52
	if n >= 3:
		fs = 30
	elif n == 2:
		fs = 40
	coin_face.add_theme_font_size_override("font_size", fs)


func _pregame_flip() -> void:
	if pregame_busy or coin_disc == null:
		return
	pregame_busy = true
	coin_flip_btn.disabled = true
	coin_result.text = "硬币翻转中……"
	coin_result.add_theme_color_override("font_color", C_MUTED)
	coin_comp.text = ""
	var out := 0 if (randi() % 2 == 0) else 1
	# 设置「界面动效」关闭：不播翻面过程，直接出结果（结果与文案口径完全一致）。
	var animate := AppState.fx_ui_motion_on()
	for i in range(6 if animate else 0):
		if coin_disc == null or not is_instance_valid(coin_disc):
			return
		_set_coin_face("你" if i % 2 == 0 else "对手",
			C_GOLD_HI if i % 2 == 0 else C_VERMILION)
		var t1 := create_tween()
		t1.tween_property(coin_disc, "scale:x", 0.05, 0.075)
		await t1.finished
		if coin_disc == null or not is_instance_valid(coin_disc):
			return
		var t2 := create_tween()
		t2.tween_property(coin_disc, "scale:x", 1.0, 0.075)
		await t2.finished
	if coin_disc == null or not is_instance_valid(coin_disc):
		return
	pregame_first_side = out
	_set_coin_face("你" if out == 0 else "对手", C_P0 if out == 0 else C_P1)
	if animate:
		var back := create_tween()
		coin_disc.scale = Vector2(0.05, 1.0)
		back.tween_property(coin_disc, "scale", Vector2.ONE, 0.18) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		coin_disc.scale = Vector2.ONE
	coin_result.text = "你先手 —— 你开启第一回合" if out == 0 else "对手先手 —— 对手开启第一回合"
	coin_result.add_theme_color_override("font_color", C_GOLD_HI)
	coin_comp.text = ("后手补偿：你的第一个召出阶段额外召出 1 张符文（487.7）。" if out == 1
		else "后手补偿：对手的第一个召出阶段额外召出 1 张符文（487.7）。")
	pregame_busy = false
	coin_flip_btn.disabled = false
	coin_flip_btn.text = "重掷"
	coin_start_btn.visible = true


func _pregame_start() -> void:
	AppState.pregame_pending = false
	_boot_battle()


# ---------- 背景与分区带（极淡，不画格子文字） ----------

func _on_viewport_size_changed() -> void:
	return SCREEN_BG._on_viewport_size_changed(self)
func _register_full_bg(c: Control) -> void:
	return SCREEN_BG._register_full_bg(self, c)
func _fit_full_bgs() -> void:
	return SCREEN_BG._fit_full_bgs(self)
func _fit_full_bg(c: Control) -> void:
	return SCREEN_BG._fit_full_bg(self, c)
func _bg_color(t: float) -> Color:
	return SCREEN_BG._bg_color(self, t)
func _acc(a: float) -> Color:
	return SCREEN_BG._acc(self, a)
func _accdim(a: float) -> Color:
	return SCREEN_BG._accdim(self, a)
func _draw() -> void:
	return SCREEN_BG._draw(self)
func _draw_vtext(pos: Vector2, txt: String, size: int, col: Color) -> void:
	return SCREEN_BG._draw_vtext(self, pos, txt, size, col)
func _sb(bg: Color, border: Color, width: int = 1, radius: int = 5) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	return s


## 滚动条收窄压暗：与首页「选择卡组」同一口径，别让系统灰条贴在面板上。
func _slim_scrollbar(sc: ScrollContainer, w: int = 5) -> void:
	# 触屏：给滚动容器留 12px 死区。手机手指按下/抬起几乎都会抖几像素，
	# 死区为 0 时 ScrollContainer 会把手势判成拖动，里面的卡片/瓦片就永远等不到
	# Button.pressed——看起来就是「点很多下没反应」。
	sc.scroll_deadzone = 12 if DisplayFit.is_mobile() else 0
	var vb := sc.get_v_scroll_bar()
	vb.custom_minimum_size = Vector2(w, 0)
	vb.add_theme_stylebox_override("scroll", _sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 3))
	vb.add_theme_stylebox_override("grabber",
		_sb(Color(1.0, 1.0, 1.0, 0.08), Color(0, 0, 0, 0), 0, 3))
	var hot := _sb(Color(0.90, 0.76, 0.42, 0.34), Color(0, 0, 0, 0), 0, 3)
	vb.add_theme_stylebox_override("grabber_highlight", hot)
	vb.add_theme_stylebox_override("grabber_pressed", hot)


## 触屏/滚轮滚动：行内控件默认 STOP 会把事件截在最内层，手指或滚轮落在
## 面板行、按钮、行间空白都滚不动。统一改 PASS（点击照常生效），与首页「选择卡组」一致。
func _allow_touch_scroll(n: Node) -> void:
	for ch in n.get_children():
		if ch is Control:
			var c := ch as Control
			if c.mouse_filter == Control.MOUSE_FILTER_STOP:
				c.mouse_filter = Control.MOUSE_FILTER_PASS
			_allow_touch_scroll(c)


## 统一标记徽章：把项目既定的"压制徽章"语言（近黑发丝边 + 微投影）下放到角标层。
## 之前每类角标各画各的纯色矩形（圆角 4/5/8/10/11、字号 8/9/11/13），像从不同游戏拼来的。
## 这里统一「形」与「海拔」，语义色由调用方传 fill —— 只改观感，不动布局。
## fill: 徽章底色（含 alpha）；radius: 圆角（圆形筹码传 int(bs/2)）；shadow: 投影强度（0=平贴）
## edge: 描边色，默认近黑发丝边；符能角标等靠边框传语义时传入领域色覆盖。
func _badge(fill: Color, radius: int = 7, shadow: int = 3,
		edge: Color = Color(0.02, 0.03, 0.06, 0.55)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.anti_aliasing = true
	s.set_border_width_all(1)
	s.set_border_width(SIDE_BOTTOM, 2)   # 底缘压重 1px → 上亮下暗的顶光错觉
	s.border_color = edge   # 默认近黑发丝边，勾轮廓不抢戏
	s.set_corner_radius_all(radius)
	if shadow > 0:
		s.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 1)
	return s


## 圆形/近方形徽章的内缘受光：上弧打亮、下弧压暗，把纯色 fill 变成"凸起筹码"。
## 只铺在徽章内缘，不碰中心数字；矩形角标（承伤/瞬息等）不用，避免弧线只覆盖左半边。
func _add_gloss(host: Control, inset: float = 2.0, strength: float = 0.45) -> void:
	var g := Control.new()
	g.name = "badge_gloss"
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(g)
	g.draw.connect(func() -> void:
		var sz: Vector2 = g.size
		if sz.x <= 6.0 or sz.y <= 6.0:
			return
		var r: float = minf(sz.x, sz.y) * 0.5 - inset
		if r <= 1.0:
			return
		var c: Vector2 = sz * 0.5
		# 左上主光源：一枚柔和高光斑，让平面圆立刻鼓成球面
		g.draw_circle(c + Vector2(-r * 0.20, -r * 0.24), r * 0.46,
			Color(1, 1, 1, strength * 0.55))
		# 上缘亮弧 / 下缘暗弧：强化"顶光照射的凸起筹码"体积感
		g.draw_arc(c, r, PI * 1.02, PI * 1.98, 20,
			Color(1, 1, 1, strength * 1.3), 3.0, true)
		g.draw_arc(c, r, PI * 0.02, PI * 0.98, 20,
			Color(0, 0, 0, strength * 0.75), 2.5, true)
	)


## 玻璃面板：材质九宫格 + 柔和投影（材质纹理见 assets/ui/themes，由 tools/gen_ui_material.py 生成）。
## 调用方传进来的 bg 不再直接当底色，而是换算成「相对中性深蓝的色调乘子」——
## 这样既保留每处面板的微妙差异（领域色槽、浮层更亮），又不丢掉材质颗粒与受光方向。
func _glass(bg: Color, border: Color, shadow: int = 8, radius: int = 14) -> StyleBox:
	var tint := Color(
		clampf(bg.r / 0.098, 0.30, 2.2),
		clampf(bg.g / 0.146, 0.30, 2.2),
		clampf(bg.b / 0.242, 0.30, 2.2),
		1.0)
	return UISkin.sb_panel(shadow, tint, 0)


## 无框平色面板：_panel/_glass 最终都走 panel_e1 九宫格贴图，自带一圈烘焙描边，
## 传多淡的 border 色都没用（维护者反馈"无意义的框"）。这里给真正无边框的版本：
## 只剩一块半透明底色把内容从背景里托出来，不画任何线。
func _flat_panel(x: float, y: float, w: float, h: float,
		bg: Color = Color(0.098, 0.146, 0.242, 0.60), radius: int = 14) -> PanelContainer:
	var p := PanelContainer.new()
	_place(p, x, y, w, h)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	p.add_theme_stylebox_override("panel", sb)
	return p


## 跨平台字体：Android/桌面统一走 UISkin.load_ui_fonts()（SystemFont 多候选），
## 不再依赖 C:/Windows/Fonts。粗体用于 18px 以上标题，避免中文字重发平。
static var _font_bold: Font = null
static var _font_reg: Font = null

func _apply_ui_theme() -> void:
	var fonts: Array = UISkin.load_ui_fonts()
	if fonts.size() >= 2:
		_font_reg = fonts[0] as Font
		_font_bold = fonts[1] as Font
	# 与开始页同一套控件主题：tooltip / LineEdit / TextEdit 不再用系统默认灰底，
	# 改用 ui_skin 的九宫格输入框 + 金边 tooltip + 统一 13px 字号。
	UISkin.apply_control_theme(self, _font_reg)


func _domain_color(d: String) -> Color:
	var rgb: Array = sim.domain_rgb(d)
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))


func _label(txt: String, size: int = 12, color: Color = C_TEXT) -> Label:
	var l := Label.new()
	l.text = txt
	# 统一入口：所有散落标签按渲染缩放补偿，720p 下小字不再糊成一团。
	# 卡面内标签不走这里（直接 Label.new），排版比例不受影响。
	l.add_theme_font_size_override("font_size", DisplayFit.ui_font(size))
	l.add_theme_color_override("font_color", color)
	# 统一垂直居中：标签常被放进固定高度的容器/徽章里，默认 TOP 会贴顶，
	# 实机上表现为"文字偏上、上下不居中"。调用方仍可再改写此属性。
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if size >= 18 and _font_bold != null:
		l.add_theme_font_override("font", _font_bold)
	return l


func _place(n: Control, x: float, y: float, w: float, h: float) -> Control:
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	add_child(n)
	return n


## 浮层内容整体垂直居中：内容高度小于面板时不再贴着框顶、底部留一大块空。
## 只处理直接子 VBox；带 RichTextLabel/Grid 的滚动型浮层由子节点 EXPAND_FILL 撑满，保持原样。
func _center_panel_content(p: Control) -> void:
	if p == null:
		return
	for c in p.get_children():
		if c is VBoxContainer:
			(c as VBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
			return


## 按「游戏区」（棋盘 208..~1506）水平居中取 x：对局内弹窗 / 敌方手牌扇形
## 都对齐游戏区中心（~857），不再按全屏 1920 的 960 居中——棋盘右扩后
## 弹窗明显偏右、敌方手牌偏左，维护者 2026-11-16 要求统一修正。
func _gcx(w: float) -> float:
	return BOARD_X + (float(W) * CELL_W - w) * 0.5


## solid=true 用于浮层：默认面板底色 alpha 0.72 会让棋盘卡面透上来，浮层文字读不清。
## 海拔规则：金边浮层 → E2 弹窗（最强投影 + 四层金边）；冷蓝边常驻栏 → E1 面板。
func _panel(x: float, y: float, w: float, h: float, border: Color = C_EDGE,
		solid: bool = false) -> PanelContainer:
	# 金边 = 浮层（弹窗）：色相判定沿用现有调用约定，不新增参数，避免改 14 处调用点
	var gold_edge := border.r > 0.80 and border.g > 0.66 and border.b < 0.55
	var p := PanelContainer.new()
	_place(p, x, y, w, h)
	if solid and gold_edge:
		p.add_theme_stylebox_override("panel", UISkin.sb_modal())
		# 与开始页 modal 同一套进场动效（缩放 0.975→1 + 淡入 160ms），
		# 让弹窗"浮"在 scrim 上而不是硬切出现。
		UISkin.enable_modal_motion(p)
	elif solid:
		p.add_theme_stylebox_override("panel", UISkin.sb_panel(20, Color.WHITE, 0))
	else:
		p.add_theme_stylebox_override("panel", _glass(
			Color(0.098, 0.146, 0.242, 0.90), border, 8))
	# 投影垫层：StyleBoxTexture 不能自带 shadow，垫一个 full-rect 的 Panel 画在父节点自绘之下，
	# 这样面板被内容撑大时阴影会一起跟随（比外部兄弟节点更稳）。
	var under := Panel.new()
	under.set_anchors_preset(Control.PRESET_FULL_RECT)
	under.show_behind_parent = true
	under.mouse_filter = Control.MOUSE_FILTER_IGNORE
	under.add_theme_stylebox_override("panel",
		UISkin.shadow_sb(20 if solid else 14, 38 if (solid and gold_edge) else
			(24 if solid else 12), 0.80 if solid else 0.42))
	p.add_child(under)
	return p


func _btn(txt: String, cb: Callable, w: float = 0.0, h: float = 30.0, gold: bool = false,
		variant: String = "") -> Button:
	var b := Button.new()
	b.text = txt
	# 键盘可达：Tab 能聚焦到主按钮并显示金色焦点环（ui_skin.style_button 已配 focus 样式）。
	# 旧版一律 FOCUS_NONE 是为了藏焦点环，但那样键盘完全无法操作。
	b.focus_mode = Control.FOCUS_ALL
	# 手机触控目标按渲染缩放反推（≥52 物理像素），避免 28/30px 的情境按钮点不中；
	# 桌面保持原高度与最小宽度，回归基线不变。
	var bh := _touch_h(h)
	var bw := w
	if DisplayFit.is_mobile() and bw > 0.0:
		bw = maxf(bw, DisplayFit.touch_target(64.0))
	if bw > 0.0:
		b.custom_minimum_size = Vector2(bw, bh)
	else:
		# w=0 表示"跟容器一样宽"：只把最小宽设成 0 并不会撑开，
		# Button 不主动占满父容器，必须显式 EXPAND_FILL。
		b.custom_minimum_size = Vector2(0, bh)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 字号压一档：按钮的"重"有一半来自字太满，不是来自底色
	b.add_theme_font_size_override("font_size",
		DisplayFit.ui_font(int(clampf(bh * 0.40, 12.0, 19.0))))
	# 06 暗玻璃按钮：默认按 gold 映射 normal/cta；显式 variant 可切 selected/danger。
	if variant != "":
		UISkin.style_button_variant(b, variant, C_TEXT)
	else:
		UISkin.style_button(b, gold, C_TEXT)
	b.pressed.connect(cb)
	return b


func _tex(id: String) -> Texture2D:
	if not tex_cache.has(id):
		tex_cache[id] = CardDB.thumb(id)
	return tex_cache[id] as Texture2D


## 单位/指示物统一取图 id：普通单位用 cid；cid 为空的指示物按 card.name 映射
## TOKEN_UNIT_ART（黄沙士兵/触手/影分身等）；妖姬「映像」优先用被复制单位的卡图。
## 棋盘、目标弹窗、伤害分配、飞卡/移动动画都必须走这里，否则指示物会变成黑卡。
## 解析逻辑下沉到 BattleSim.unit_art_id：结算呈现事件与 UI 共用同一口径。
func _unit_art_id(u: Dictionary) -> String:
	if sim != null:
		return sim.unit_art_id(u)
	if bool(u.get("legend_mirror", false)):
		var copied := String(u.get("copied_from", ""))
		return copied if copied != "" else "unl-t06"
	var cid := String(u.get("cid", ""))
	if cid == "":
		cid = String(TOKEN_UNIT_ART.get(
			String((u.get("card", {}) as Dictionary).get("name", "")), ""))
	return cid


func _unit_tex(u: Dictionary) -> Texture2D:
	return _tex(_unit_art_id(u))


## 大尺寸卡面（调度/大图）：用原图，避免缩略图放大后发虚。
func _tex_big(id: String) -> Texture2D:
	var key := "big_" + id
	if not tex_cache.has(key):
		var hi: Texture2D = CardDB.image_hi(id)
		tex_cache[key] = hi if hi != null else CardDB.thumb(id)
	return tex_cache[key] as Texture2D


## 符文卡图：场上符文带 id/thumb；测试里手工构造的符文只有 domain，按领域回退。
func _rune_tex(r: Dictionary) -> Texture2D:
	var rid := String(r.get("id", ""))
	if rid != "":
		var t1 := _tex(rid)
		if t1 != null:
			return t1
	var th := String(r.get("thumb", ""))
	if th != "":
		if not tex_cache.has(th):
			tex_cache[th] = load(th)
		if tex_cache[th] != null:
			return tex_cache[th] as Texture2D
	# 按领域兜底时同样走 DeckStore 的全量卡表，不能只查卡池自带的
	# rune_deck（那里只有默认传奇身份两色，其它身份会取不到图）。
	return DeckStore.rune_thumb_for(bundle, String(r.get("domain", "")), "")


## 新对局种子：时间 + 全局随机数。旧实现固定 20261110，导致每次启动
## 起手与抽牌顺序完全一致（同一局内「新局」也只是 +7919 的固定序列）。
func _new_seed() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) ^ randi()


# ---------- 棋盘：格子透明、无文字，卡面是唯一焦点 ----------

## 行高：首尾大本营带压扁，战场带加高到两排标准卡，其余行压缩让位。
func _row_h(r: int) -> float:
	if r == 0 or r == H - 1:
		return BASE_H
	if r == BF_ROW:
		return BF_H
	if r == DEPLOY[0] or r == DEPLOY[1]:
		return ROW_STEP_H
	return ROW_ADV_H


## 某一行在屏幕上的顶部 Y。
func _row_y(r: int) -> float:
	var y := BOARD_Y
	for i in range(r):
		y += _row_h(i)
	return y


func _board_h() -> float:
	var h := 0.0
	for i in range(H):
		h += _row_h(i)
	return h


func _make_cell(c: int, r: int) -> Button:
	var ch := _row_h(r)
	var b := Button.new()
	b.position = Vector2(BOARD_X + c * CELL_W, _row_y(r))
	b.size = Vector2(CELL_W, ch)
	b.focus_mode = Control.FOCUS_NONE
	b.clip_contents = false
	b.pressed.connect(_on_cell.bind(c, r))
	add_child(b)

	# 一个格子可落多枚单位（敌方战场同区域并排显示），用 HBox 承载
	var box := HBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	# PRESET_CENTER 只把锚点放到中心、offsets 归零，尺寸靠 min_size 会长到右下 →
	# 必须显式给出四边 offset，否则卡片在格子里整体偏右下。
	box.offset_left = -(CELL_W - 8.0) * 0.5
	box.offset_top = -(ch - 8.0) * 0.5
	box.offset_right = (CELL_W - 8.0) * 0.5
	box.offset_bottom = (ch - 8.0) * 0.5
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(box)
	b.set_meta("box", box)
	return b


## 装备当前在 UI 上的主动作：优先 [强化]，其次 [T]；返回 "" 表示没有可点动作。
## 基地装备区与「已装配到单位」的小卡共用同一套口径。
func _gear_ui_action(g: Dictionary, gside: int) -> String:
	var cid0 := String(g.get("cid", ""))
	var mine_view: int = _view_side()
	# 金币：[反应] 摧毁自己换 [A]，休眠中也能点（与 sim.activate_gear 同口径）。
	if cid0 == "coin_token":
		return "tap" if gside == mine_view and not bool(g.get("exhausted", false)) else ""
	var geff: Dictionary = sim.eff_of(cid0)
	var gact: Dictionary = geff.get("add_active", {})
	var gxt: Dictionary = geff.get("gear_t", {})
	var gemp: Dictionary = geff.get("empower_cost", {})
	if not gemp.is_empty() \
			and int(g.get("empowered", 0)) < int(geff.get("empower_max", 1)) \
			and gside == mine_view and sim.side == gside and sim.phase == "MAIN":
		return "empower"
	if (not gact.is_empty() or not gxt.is_empty()) \
			and gside == mine_view and not bool(g.get("exhausted", false)):
		return "tap"
	return ""


## 单枚单位：卡面 + 左上战力角标 + 底部状态条（承伤/横置时才显示）。
func _make_unit_card(u: Dictionary, scale: float = 1.0, on_click: Callable = Callable(),
		targetable: bool = false) -> Control:
	var col: Color = C_P0 if int(u["side"]) == 0 else C_P1
	var uid_sel := int(u["uid"])
	if uid_sel == selected_uid or selected_uids.has(uid_sel) or targetable:
		col = C_GOLD
	var held := bool(u["exhausted"])
	var kw := UNIT_W * scale
	var kh := UNIT_H * scale
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(kw, kh)
	var cstyle := _sb(Color(0.06, 0.105, 0.175, 0.97), col, 2, 7)
	var is_selected := uid_sel == selected_uid or selected_uids.has(uid_sel)
	cstyle.shadow_color = Color(col.r, col.g, col.b, 0.30 if is_selected else 0.18)
	cstyle.shadow_size = 8 if is_selected else 4
	cstyle.shadow_offset = Vector2(0, 2)
	card.add_theme_stylebox_override("panel", cstyle)
	card.set_meta("unit_uid", int(u["uid"]))  # 供移动动画定位单位节点
	# 装配中的装备：卡面从单位右下角露出一截，跟随宿主（宿主被摧毁时随装备一起消失）。
	var host_gear: Array = []
	for g_peek in (sim.gear[int(u["side"])] as Array):
		if int((g_peek as Dictionary).get("host_uid", -1)) == int(u["uid"]):
			host_gear.append(g_peek)
	# 移动中的单位：落点节点先隐形，等飞卡落地再恢复（避免重影）
	if _fx_moving_uids.has(int(u["uid"])):
		card.modulate.a = 0.0
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 0)
	iv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(iv)
	var img := TextureRect.new()
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# VBoxContainer 只按最小尺寸排布子节点；EXPAND_IGNORE_SIZE 的最小高度为 0，
	# 不给 EXPAND_FILL 就会被压成 0 高 → 卡面不显示。
	img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.custom_minimum_size = Vector2(0, kh - 6.0)
	# 单位/指示物统一取图（映像 / 黄沙士兵 / 触手等走同一套回退）。
	var show_cid := _unit_art_id(u)
	img.texture = _tex(show_cid)
	# 维护者 2026-11-17：映像保留原卡面颜色，不再套灰度 shader。
	# 休眠=真实横置（卡片旋转 90°），不再靠压暗表达
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	iv.add_child(img)
	# 叠层：左上战力圆标 + 底部卡名条 + 右上承伤（只在实际受伤时出现）。
	# 用普通 Control 作自由定位层，避免 PanelContainer 把徽标拉满整张卡。
	var ov := Control.new()
	ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(ov)
	# 已装配装备：在单位卡右下角叠小卡、露出大半张（随宿主移动 / 重建）。
	# 必须放进 ov 这层自由定位 Control：直接挂 PanelContainer 会被容器拉满整张卡、
	# 又被卡面盖住 → 看起来就是「已装配的装备没有跟随单位」（维护者 2026-11-16 反馈）。
	# 多个装备向左上错开叠放；有 [强化]/[T] 主动作的小卡可点（口径同基地装备区）。
	if not host_gear.is_empty():
		var ge_n: int = mini(host_gear.size(), 4)
		var gw2 := kw * (0.46 if ge_n == 1 else 0.38)
		var gh2 := kh * (0.46 if ge_n == 1 else 0.38)
		var gstep := 16.0 if ge_n == 1 else 12.0
		# 从后往前加，第一件装备最后加 → 画在最上层、落在最外的右下角
		for gi in range(ge_n - 1, -1, -1):
			var gg: Dictionary = host_gear[gi] as Dictionary
			var gimg := TextureRect.new()
			gimg.texture = _tex(String(gg["cid"]))
			gimg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			gimg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			gimg.size = Vector2(gw2, gh2)
			# 一半压住右下角、一半探出卡外：像一张被宿主卡压住角的装备卡
			gimg.position = Vector2(kw - gw2 * 0.5 - gstep * float(gi),
				kh - gh2 * 0.5 - gstep * float(gi))
			var gsid := int(gg.get("side", u["side"]))
			var gact2 := _gear_ui_action(gg, gsid)
			var gtip := "%s：%s" % [
				"你的装备" if gsid == _view_side() else "敌方装备",
				sim.card_name(String(gg["cid"]))]
			if int(gg.get("empowered", 0)) > 0:
				gtip += "（已强化）"
			match gact2:
				"empower":
					gtip += "\n点击小卡：支付强化费用，使此装备变为 [已强化]"
				"tap":
					if String(gg["cid"]) == "coin_token":
						gtip += "\n点击小卡：横置并摧毁此牌 → [获得][A]（[反应] 时机）"
					elif (sim.eff_of(String(gg["cid"])).get("gear_t", {}) as Dictionary) \
							.is_empty():
						gtip += "\n点击小卡：横置此装备，[获得] 法力/符能"
					else:
						gtip += "\n点击小卡：横置此装备，发动主动技"
				_:
					gtip += "\n已装配在此单位上（无主动作）"
			gimg.tooltip_text = UiText.wrap_tip(gtip)
			if gact2 != "" and sim.pending_target.is_empty():
				# 点小卡 = 用装备主动作，不触发宿主单位的选中/移动
				gimg.mouse_filter = Control.MOUSE_FILTER_STOP
				gimg.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				var guid := int(gg["uid"])
				gimg.gui_input.connect(func(ev: InputEvent) -> void:
					if not (ev is InputEventMouseButton):
						return
					var mb := ev as InputEventMouseButton
					if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
						return
					gimg.accept_event()
					if gact2 == "empower":
						_empower_gear(guid, gsid)
					else:
						_activate_gear(guid))
			else:
				# 无可点动作（或正在选目标）：只显示卡面与 tooltip，点击交还宿主单位
				gimg.mouse_filter = Control.MOUSE_FILTER_PASS
			ov.add_child(gimg)
	# 战力角标：设置可决定「常驻」或「战力有变化才显示」（增益/减益/光环）。
	# 变动时角标改用绿（提升）/红（降低），一眼看出不是原始战力。
	# 2026-11-27 维护者：战力是每张单位卡最该读到的数字 —— 角标放大、粗体、
	# 加一圈深色外缘，卡面再花也一眼能看清。
	var cur_might := int(sim.eff_might_display(u))
	var printed_might := int((u.get("card", {}) as Dictionary).get("might", cur_might))
	var might_changed := cur_might != printed_might
	var show_might: bool = AppState.might_display != "changed" or might_changed
	if show_might:
		var bs: float = maxf(27.0, 31.0 * scale)
		var bcol: Color = col
		if might_changed:
			bcol = Color(0.40, 0.86, 0.52) if cur_might > printed_might \
				else Color(0.96, 0.44, 0.38)
		var badge := PanelContainer.new()
		badge.name = "might"
		badge.position = Vector2(3, 3)
		badge.size = Vector2(bs, bs)
		badge.custom_minimum_size = Vector2(bs, bs)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 底色比阵营色更亮一档，外缘用近黑细环把角标从卡面上「抠」出来。
		badge.add_theme_stylebox_override("panel", _badge(
			Color(bcol.r * 0.96, bcol.g * 0.96, bcol.b * 0.96, 0.99),
			int(round(bs * 0.5)), 5, Color(0.02, 0.03, 0.06, 0.92)))
		ov.add_child(badge)
		var bl := Label.new()
		bl.text = str(cur_might)
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		bl.add_theme_font_size_override("font_size", maxi(14, int(round(17.0 * scale))))
		if _font_bold != null:
			bl.add_theme_font_override("font", _font_bold)
		# 深色字 + 极淡亮边：亮色底上对比最强，缩小后也不会糊成一块。
		bl.add_theme_color_override("font_color", Color(0.02, 0.04, 0.08, 0.98))
		bl.add_theme_constant_override("outline_size", 2)
		bl.add_theme_color_override("font_outline_color", Color(1.0, 1.0, 1.0, 0.34))
		bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(bl)
		_add_gloss(badge, 3.0, 0.34)
	# 多目标预选（比港追捕者等）：已选中的单位顶部标 1/2，点它可取消选择。
	var pick_list: Array = (sim.pending_target.get("chosen", []) as Array) \
		if not sim.pending_target.is_empty() else []
	var pick_i := pick_list.find(int(u["uid"]))
	if pick_i >= 0:
		var sel := Label.new()
		sel.name = "pick_index"
		sel.text = str(pick_i + 1)
		sel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		sel.offset_left = -11.0
		sel.offset_right = 11.0
		sel.offset_top = 2.0
		sel.offset_bottom = 24.0
		sel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sel.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sel.add_theme_font_size_override("font_size", maxi(10, int(round(13.0 * scale))))
		sel.add_theme_color_override("font_color", Color(0.06, 0.04, 0.01, 0.96))
		sel.add_theme_stylebox_override("normal",
			_badge(Color(0.96, 0.81, 0.38, 0.99), 11, 3))
		sel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(sel)
		_add_gloss(sel, 2.0, 0.45)
	# 编队模式：己方未行动单位顶部中央显示「＋」编队圈；已选中的显示金色序号。
	# 放在顶部中央，避开左上战力角标与右上承伤角标。
	if squad_mode and int(u["side"]) == _view_side():
		var squad_i := selected_uids.find(int(u["uid"]))
		var sq := Label.new()
		sq.name = "squad_index" if squad_i >= 0 else "squad_dot"
		sq.text = str(squad_i + 1) if squad_i >= 0 else "＋"
		sq.set_anchors_preset(Control.PRESET_CENTER_TOP)
		sq.offset_left = -11.0
		sq.offset_right = 11.0
		sq.offset_top = 2.0
		sq.offset_bottom = 24.0
		sq.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sq.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sq.add_theme_font_size_override("font_size", maxi(10, int(round(13.0 * scale))))
		if squad_i >= 0:
			sq.add_theme_color_override("font_color", Color(0.06, 0.04, 0.01, 0.96))
			sq.add_theme_stylebox_override("normal",
				_badge(Color(0.96, 0.81, 0.38, 0.99), 11, 3))
		elif not bool(u["exhausted"]):
			sq.add_theme_color_override("font_color", Color(0.96, 0.81, 0.38, 0.96))
			sq.add_theme_stylebox_override("normal",
				_badge(Color(0.055, 0.09, 0.15, 0.94), 11, 2, C_GOLD))
		else:
			# 本回合已行动：只留一个暗色圈，明确「不可编队」。
			sq.add_theme_color_override("font_color", Color(0.55, 0.60, 0.68, 0.75))
			sq.add_theme_stylebox_override("normal",
				_badge(Color(0.05, 0.07, 0.11, 0.80), 11, 1, Color(0.30, 0.36, 0.44, 0.7)))
		sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(sq)
		if squad_i >= 0:
			_add_gloss(sq, 2.0, 0.45)
	var nm := Label.new()
	# 指示物的卡面用映射图，但名字必须用指示物自己的名字（机器人 / 随从…），
	# 不能被映射到的卡图 id 改写成「自适应机器人」。
	var own_name := String((u.get("card", {}) as Dictionary).get("name", ""))
	nm.text = own_name if own_name != "" else sim.card_name(show_cid)
	nm.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_left = 3.0
	nm.offset_right = -3.0
	nm.offset_top = -15.0 * scale
	nm.offset_bottom = -2.0
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", maxi(8, int(round(9.0 * scale))))
	nm.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 0.96))
	nm.add_theme_stylebox_override("normal",
		_sb(Color(0.045, 0.08, 0.14, 0.92), Color(0, 0, 0, 0), 0, 4))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(nm)
	var dmg := int(u["damage"])
	if dmg > 0:
		# 承伤角标同样放大：单位能不能被打死，看的是「战力」和「承伤」两个数。
		var stat := Label.new()
		stat.name = "stat"
		stat.text = "-%d" % dmg
		stat.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		stat.offset_left = -30.0
		stat.offset_top = 3.0
		stat.offset_right = -3.0
		stat.offset_bottom = 22.0
		stat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stat.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		stat.add_theme_font_size_override("font_size", maxi(11, int(round(12.0 * scale))))
		if _font_bold != null:
			stat.add_theme_font_override("font", _font_bold)
		stat.add_theme_color_override("font_color", Color(1.0, 0.90, 0.86))
		stat.add_theme_constant_override("outline_size", 2)
		stat.add_theme_color_override("font_outline_color", Color(0.10, 0.01, 0.01, 0.85))
		stat.add_theme_stylebox_override("normal",
			_badge(Color(0.66, 0.13, 0.12, 0.98), 7, 4, Color(0.10, 0.01, 0.01, 0.90)))
		stat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(stat)
	# [瞬息] 标记：下个开始阶段会消失的单位/装备 → 右上角青色「瞬」角标（承伤标记下方）。
	# 注：曾经的紫色「法」角标已移除——它只是"本回合被法术打伤过"的纯装饰，
	# 没有任何结算逻辑读取 spell_damaged（莫甘娜读的是 damage 承伤数值），
	# 伤害来源已由红色承伤 -N 表达，再叠一枚既冗余又费解。
	if bool(u.get("fleeting", false)):
		var fmark := Label.new()
		fmark.name = "fleeting_mark"
		fmark.text = "瞬"
		fmark.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		var ftop := 24.0 if dmg > 0 else 2.0
		fmark.offset_left = -22.0
		fmark.offset_top = ftop
		fmark.offset_right = -2.0
		fmark.offset_bottom = ftop + 14.0
		fmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fmark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fmark.add_theme_font_size_override("font_size", 9)
		fmark.add_theme_color_override("font_color", Color(0.90, 1.0, 1.0))
		fmark.add_theme_constant_override("outline_size", 2)
		fmark.add_theme_color_override("font_outline_color", Color(0.01, 0.10, 0.12, 0.85))
		fmark.add_theme_stylebox_override("normal",
			_badge(Color(0.10, 0.47, 0.54, 0.97), 6, 3))
		fmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(fmark)
	# [眩晕] 标记：本回合无法造成战斗伤害。只写在战报/tooltip 里玩家看不见，
	# 必须在卡面常驻一枚橙「晕」角标（2026-12-07 维护者反馈）。
	if bool(u.get("stunned", false)):
		var smark := Label.new()
		smark.name = "stun_mark"
		smark.text = "晕"
		smark.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		var stop := 2.0
		if dmg > 0:
			stop += 21.0
		if bool(u.get("fleeting", false)):
			stop += 21.0
		smark.offset_left = -22.0
		smark.offset_top = stop
		smark.offset_right = -2.0
		smark.offset_bottom = stop + 14.0
		smark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		smark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		smark.add_theme_font_size_override("font_size", 9)
		smark.add_theme_color_override("font_color", Color(0.16, 0.08, 0.01))
		smark.add_theme_stylebox_override("normal",
			_badge(Color(0.97, 0.63, 0.20, 0.99), 6, 3))
		smark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(smark)
	# 单位 [强化]：
	#   · 只有选中该单位时，才在卡牌**上方**浮出「强化」按钮；
	#   · 点击按钮支付费用并强化；
	#   · 强化后在卡牌右上角常驻「已强化」标记（不可点）。
	if not replay_mode and int(u["side"]) == _view_side():
		var ekw2: Dictionary = sim.kw_of(u)
		var ecost2: Dictionary = ekw2.get("empower_cost", {})
		if not ecost2.is_empty():
			var ecount2 := int(u.get("empowered", 0))
			var emax2 := int(ekw2.get("empower_max", 1))
			if is_selected:
				var ereason2: String = sim.empower_block_reason(_view_side(), u)
				var e_clickable: bool = ereason2 == "" and _human_turn() \
					and sim.pending_target.is_empty()
				var bw := maxf(64.0, 72.0 * scale)
				var bh := maxf(20.0, 22.0 * scale)
				if DisplayFit.is_mobile():
					# 强化按钮是浮在卡面上方的小控件：手机适度加高加宽，
					# 但不做到 52px，否则会顶到上一排卡/顶栏。
					bw = maxf(88.0, DisplayFit.touch_target(64.0))
					bh = DisplayFit.touch_target(20.0, 40.0)
				var eb := Button.new()
				eb.name = "empower_btn"
				eb.text = ("强化 %d/%d" % [ecount2 + 1, emax2]) if emax2 > 1 else "强化"
				eb.position = Vector2(kw * 0.5 - bw * 0.5, -bh - 5.0)
				eb.size = Vector2(bw, bh)
				eb.custom_minimum_size = Vector2(bw, bh)
				eb.add_theme_font_size_override("font_size",
					DisplayFit.ui_font(maxi(9, int(round(10.0 * scale))), 11.0))
				eb.add_theme_stylebox_override("normal", _badge(
					Color(0.96, 0.81, 0.38, 0.98), 6, 2))
				eb.add_theme_stylebox_override("hover", _badge(
					Color(1.0, 0.89, 0.52, 1.0), 6, 2))
				eb.add_theme_stylebox_override("pressed", _badge(
					Color(0.80, 0.64, 0.24, 1.0), 6, 2))
				eb.add_theme_stylebox_override("disabled", _badge(
					Color(0.30, 0.33, 0.40, 0.96), 6, 2))
				eb.add_theme_color_override("font_color", Color(0.10, 0.07, 0.01))
				eb.add_theme_color_override("font_hover_color", Color(0.06, 0.04, 0.0))
				eb.add_theme_color_override("font_disabled_color", Color(0.78, 0.80, 0.86))
				eb.disabled = not e_clickable
				var etip2 := "「%s」[强化] %d/%d" % [
					String((u.get("card", {}) as Dictionary).get("name", "?")), ecount2, emax2]
				if ereason2 != "":
					etip2 += "\n不可强化：%s" % ereason2
				elif not _human_turn():
					etip2 += "\n现在不是你的回合"
				else:
					etip2 += "\n点击支付 %s：强化此单位" % sim._cost_desc(
						[sim.empower_cost_of(ekw2, _view_side(), u)])
				eb.tooltip_text = UiText.wrap_tip(etip2)
				if e_clickable:
					var euid := int(u["uid"])
					eb.pressed.connect(func() -> void: _activate_unit_empower(euid))
				ov.add_child(eb)
			if ecount2 > 0:
				var em := Label.new()
				em.name = "empowered_mark"
				em.text = "已强化" if emax2 <= 1 else "已强化 %d" % ecount2
				em.set_anchors_preset(Control.PRESET_TOP_RIGHT)
				var etop2 := 2.0
				if dmg > 0:
					etop2 += 21.0
				if bool(u.get("fleeting", false)):
					etop2 += 21.0
				var emw := maxf(34.0, 38.0 * scale)
				em.offset_left = -emw - 2.0
				em.offset_right = -2.0
				em.offset_top = etop2
				em.offset_bottom = etop2 + maxf(12.0, 14.0 * scale)
				em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				em.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				em.add_theme_font_size_override("font_size",
					maxi(8, int(round(8.0 * scale))))
				em.add_theme_color_override("font_color", Color(0.08, 0.06, 0.01))
				em.add_theme_stylebox_override("normal",
					_badge(Color(0.96, 0.81, 0.38, 0.97), 6, 2))
				em.mouse_filter = Control.MOUSE_FILTER_IGNORE
				ov.add_child(em)
	# [增益]：显眼的金色角标（多个增益仍只显示一枚；数值本身已在战力角标体现）。
	if int(u.get("gain", 0)) > 0:
		var gmark := Label.new()
		gmark.name = "gain_mark"
		gmark.text = "增益"
		gmark.set_anchors_preset(Control.PRESET_TOP_LEFT)
		gmark.offset_left = 3.0 + maxf(27.0, 31.0 * scale) + 3.0
		gmark.offset_right = gmark.offset_left + 34.0 * scale
		gmark.offset_top = 2.0
		gmark.offset_bottom = 2.0 + 14.0 * scale
		gmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gmark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		gmark.add_theme_font_size_override("font_size",
			maxi(8, int(round(9.0 * scale))))
		gmark.add_theme_color_override("font_color", Color(0.15, 0.09, 0.01))
		gmark.add_theme_stylebox_override("normal",
			_badge(Color(0.98, 0.83, 0.36, 0.99), 7, 3))
		gmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(gmark)
	# 悬停显示具体信息：卡名、当前战力、完整效果文本、状态（增益/瞬息/强化/休眠）。
	var tip_name := String((u.get("card", {}) as Dictionary).get("name", ""))
	if tip_name == "":
		tip_name = sim.card_name(show_cid)
	var tip_card: Dictionary = sim.cards.get(show_cid, {}) as Dictionary
	var tip_desc := String(tip_card.get("desc",
		tip_card.get("description", ""))).strip_edges()
	if tip_desc == "":
		tip_desc = String((u.get("card", {}) as Dictionary).get("desc", "")).strip_edges()
	var utip := "%s · 战力 %d" % [tip_name, cur_might]
	if printed_might != cur_might:
		utip += "（基础 %d）" % printed_might
	var status: Array = []
	if int(u.get("gain", 0)) > 0:
		status.append("[增益] ×%d" % int(u.get("gain", 0)))
	if bool(u.get("empowered", false)) or int(u.get("empowered", 0)) > 0:
		status.append("[已强化]")
	if bool(u.get("fleeting", false)):
		status.append("[瞬息]：下个开始阶段摧毁")
	if bool(u.get("exhausted", false)):
		status.append("休眠")
	if bool(u.get("stunned", false)):
		status.append("[眩晕]：本回合不造成战斗伤害")
	if int(u.get("damage", 0)) > 0:
		status.append("承伤 %d" % int(u.get("damage", 0)))
	if not status.is_empty():
		utip += "\n" + " · ".join(status)
	if tip_desc != "":
		utip += "\n\n" + tip_desc
	card.tooltip_text = UiText.wrap_tip(utip)
	if held:
		# 横置：把整张卡绕中心转 90°，外包一个 Control 让布局占「横卡」尺寸
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(kh, kw)
		card.size = Vector2(kw, kh)
		card.position = Vector2((kh - kw) * 0.5, (kw - kh) * 0.5)
		card.pivot_offset = Vector2(kw, kh) * 0.5
		card.rotation = PI * 0.5
		# 点击/长按交给 holder（卡本身转了，不再单独吃事件）。
		# 内层 PanelContainer 默认 STOP 会吞掉按压 → 横置单位点不中、长按也不出大图。
		holder.tooltip_text = card.tooltip_text
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(card)
		_bind_card_hold_preview(holder, show_cid, on_click, u)
		return holder
	_bind_card_hold_preview(card, show_cid, on_click, u)
	return card


## 卡面「长按看大图 + 松手点击」：单位 / 装备共用。
## 有主动作时 STOP（松手才触发，避免长按预览同时选中单位）；
## 没有主动作时 PASS，点击仍可穿透到背后的格子。
func _bind_card_hold_preview(control: Control, cid: String, on_click: Callable,
		u: Dictionary = {}) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_STOP if on_click.is_valid() \
		else Control.MOUSE_FILTER_PASS
	control.gui_input.connect(func(ev: InputEvent) -> void:
		if not (ev is InputEventMouseButton):
			return
		var mb := ev as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_start_long_press({"kind": "card", "cid": cid})
			return
		var lp_fired := long_press_fired
		_cancel_long_press()
		if unit_press_consumed:
			# 按下时 _try_target_click 已结算过目标 → 配对的松手不再触发卡面点击。
			unit_press_consumed = false
			return
		if lp_fired:
			return
		if on_click.is_valid():
			if not u.is_empty():
				_log_click_hit(u, control, ev)
			on_click.call())


## CLICK_DEBUG 命中日志：把「实际接到点击的节点矩形」与「鼠标点」一起打出来。
func _log_click_hit(u: Dictionary, node: Control, ev: InputEvent) -> void:
	if not CLICK_DEBUG:
		return
	var mb := ev as InputEventMouseButton
	var pos: Vector2 = node.get_global_rect().get_center() if mb == null else mb.global_position
	var r := node.get_global_rect()
	print("[click-hit] uid=%d cid=%s side=%d loc=%s rect=%s point=%s inside=%s" % [
		int(u.get("uid", -1)), String(u.get("cid", "")), int(u.get("side", -1)),
		sim.loc_of(u) if sim != null else "?", str(r), str(pos),
		str(r.has_point(pos))])


## 装备区卡：卡面本身就是按钮；尺寸由调用方按 106×146（中间尺寸）等比给出。
## 与单位卡同一套视觉语言：卡图 + 名称条 + 状态角标；当前有主动作时用金边提示。
## 点击卡面 = 该装备的主动作（[装配] / [T] / [强化]，由调用方决定），不再摆文字按钮。
func _make_gear_card(g: Dictionary, gside: int, act: String, tip: String,
		w: float, h: float) -> Control:
	var cid := String(g["cid"])
	# 卡面与大图预览都用映射后的官方 token id：金币内部 id 是 coin_token，
	# 直接拿它去 CardDB.thumb / image_hi 会取不到图（长按预览变全黑）。
	var art_cid := String(TOKEN_ART.get(cid, cid))
	var col: Color = C_P0 if gside == 0 else C_P1
	if act != "":
		col = C_GOLD
	var p := PanelContainer.new()
	p.set_meta("gear_uid", int(g["uid"]))
	p.custom_minimum_size = Vector2(w, h)
	# 容器比卡高几像素时垂直居中，别把卡图拉长
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.clip_contents = true
	var st := _sb(Color(0.06, 0.105, 0.175, 0.97), col, 2 if act != "" else 1, 6)
	st.shadow_color = Color(col.r, col.g, col.b, 0.28 if act != "" else 0.14)
	st.shadow_size = 4
	st.shadow_offset = Vector2(0, 2)
	p.add_theme_stylebox_override("panel", st)
	p.tooltip_text = UiText.wrap_tip(tip)
	var img := TextureRect.new()
	# 指示物（金币等）内部 id 映射到官方 token 卡图（coin_token → unl-t05）。
	img.texture = _tex(art_cid)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(img)
	var ov := Control.new()
	ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(ov)
	# 状态角标：只取最需要一眼看见的那个，完整信息（强化 / 宿主）在 tooltip 里。
	# 休眠（含「金币」指示物）不再写「横置」两个字——整卡横置 90° 已经说明一切。
	var state := ""
	if bool(g.get("deployed", false)):
		state = "已部署"
	elif int(g.get("host_uid", -1)) >= 0:
		state = "已装配"
	elif int(g.get("empowered", 0)) > 0:
		state = "已强化"
	if state != "":
		var sb := Label.new()
		sb.text = state
		sb.position = Vector2(2, 2)
		sb.size = Vector2(w - 4, 12)
		sb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sb.add_theme_font_size_override("font_size", 7)
		sb.add_theme_color_override("font_color", C_TEXT)
		sb.add_theme_stylebox_override("normal",
			_badge(Color(0.04, 0.07, 0.12, 0.90), 5, 2))
		sb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ov.add_child(sb)
	var nm := Label.new()
	nm.text = sim.card_name(cid)
	nm.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_left = 1.0
	nm.offset_right = -1.0
	nm.offset_top = -13.0
	nm.offset_bottom = -1.0
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", 7)
	nm.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 0.96))
	nm.add_theme_stylebox_override("normal",
		_sb(Color(0.045, 0.08, 0.14, 0.92), Color(0, 0, 0, 0), 0, 3))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(nm)
	var action := Callable()
	if act != "":
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var guid := int(g["uid"])
		var gsd := gside
		action = func() -> void:
			if act == "equip":
				_begin_equip_gear(guid)
			elif act == "tap":
				_activate_gear(guid)
			elif act == "empower":
				_empower_gear(guid, gsd)
	# 休眠（金币指示物 / 横置装备）= 真实横置：整卡绕中心转 90°，与单位 / 符文同一套语言。
	# 注意：容器会重置直接子节点的 rotation，所以必须外包一层 holder——
	# holder 仍占原卡位（不把整排卡顶宽），转的是里面的卡。
	if bool(g.get("exhausted", false)):
		var holder := Control.new()
		holder.set_meta("gear_uid", int(g["uid"]))
		holder.custom_minimum_size = Vector2(w, h)
		holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		holder.tooltip_text = p.tooltip_text
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		p.size = Vector2(w, h)
		p.position = Vector2.ZERO
		p.pivot_offset = Vector2(w, h) * 0.5
		p.rotation = PI * 0.5
		# 点击/长按交给 holder（卡本身转了，不再单独吃事件）。
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.mouse_default_cursor_shape = p.mouse_default_cursor_shape
		holder.add_child(p)
		_bind_card_hold_preview(holder, art_cid, action)
		return holder
	_bind_card_hold_preview(p, art_cid, action)
	return p


## 战场卡：横版标准卡 184×132（与战场原图 1040×744 等比），放在战场大格几何中心。
## 维护者 2026-11-15 拍板：战场卡是横版——「标准大小」指 184×132 横版卡，
## 不是单位/手牌的 128×176 竖版；原图整幅入框，不裁切。
func _bf_tex(id: String) -> Texture2D:
	if bf_tex_cache.has(id):
		return bf_tex_cache[id] as Texture2D
	var p := "res://assets/cards/images/%s.png" % id
	var disk := ProjectSettings.globalize_path(p)
	var tex: Texture2D = null
	if FileAccess.file_exists(disk):
		var img := Image.load_from_file(disk)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		# Android：磁盘大图不在包里 → 用随包 WebP。
		tex = CardDB.mobile_art(id)
	bf_tex_cache[id] = tex
	return tex


func _build_bf_art() -> void:
	if sim == null:
		return
	for b in range(2):
		if b >= sim.bf_cards.size():
			continue
		var info: Dictionary = sim.bf_cards[b]
		var id := String(info.get("id", ""))
		if id == "":
			var th := String(info.get("thumb", ""))
			id = th.get_file().get_basename()
		if id == "":
			continue
		var tex: Texture2D = _bf_tex(id)
		if tex == null:
			tex = _tex(id)
		if tex == null:
			continue
		var r_bf := _bf_zone_rect(b)
		var bw_bf := BF_CARD_W
		var bh_bf := BF_CARD_H
		var card := Panel.new()
		card.position = r_bf.position + (r_bf.size - Vector2(bw_bf, bh_bf)) * 0.5
		card.size = Vector2(bw_bf, bh_bf)
		card.custom_minimum_size = Vector2(bw_bf, bh_bf)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 战场卡不能再用金边：选目标时的「金色描边」只属于可点单位，否则玩家会
		# 一直点这张不吃点击的战场卡（维护者 2026-11-18 实测：「金色描边的都吸附上了却点不中」）。
		card.add_theme_stylebox_override("panel",
			_sb(Color(0.03, 0.05, 0.09, 0.92), Color(0.55, 0.72, 1.0, 0.26), 1, 6))
		var pic := TextureRect.new()
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 3.0
		pic.offset_top = 3.0
		pic.offset_right = -3.0
		pic.offset_bottom = -3.0
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.texture = tex
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(pic)
		var nm := String(info.get("name", "?"))
		var desc := String(info.get("description", "")).strip_edges()
		card.tooltip_text = UiText.wrap_tip(nm + ("\n" + desc if desc != "" else ""))
		# 环境循环必须在战场卡**之前**入树：同 z_index 下树序决定绘制先后，
		# 这样它压在战场卡之下、又仍在根节点 _draw() 的背景之上。
		# （不能用 z_index=-1 —— 背景是根节点自绘，负层级会掉到背景后面直接看不见。）
		_build_bf_ambient(id, card)
		add_child(card)


## 战场环境循环：AI 静帧（黑底，加法混合）+ 程序化呼吸与旋转能量弧。
## 只在 _build_battle_ui 里随战场卡建一次（长驻节点，不随 render 重建）。
## 战场 id → 静帧的对应是硬编码的三张官方战场（力量方尖碑 / 团结圣坛 / 攀圣长阶），
## 其它战场没有静帧就不挂特效，不影响卡面本身。
func _build_bf_ambient(bf_id: String, card: Control) -> void:
	var key := ""
	if bf_id.begins_with("ogn-284"):
		key = "ogn284"
	elif bf_id.begins_with("ogn-275"):
		key = "ogn275"
	elif bf_id.begins_with("ogn-276"):
		key = "ogn276"
	if key == "":
		return
	var path := "res://assets/ui/anim/bf_ambient_%s_v1.png" % key
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	if tex == null:
		return
	# 画布比战场卡大一圈，让能量弧落在卡外沿而不是压住卡面插画。
	var px := maxf(BF_CARD_W, BF_CARD_H) * 1.42
	var at := card.position + card.size * 0.5
	# z_index 保持 0（与战场卡同级）：压在战场卡之下靠**入树顺序**（本节点先于卡入树），
	# 不能用负层级 —— 背景是根节点 _draw() 自绘，负层级会掉到背景后面直接看不见。
	var fx := _mount_star_fx(StarFx.Kind.AMBIENT, at, px, StarFx.GOLD, StarFx.CYAN,
		tex, 0.72, 0)
	# **卡牌区保守原则**：战场卡是要读的卡（规则文字 + 插画），环境循环只做氛围。
	# 压在卡之下 + 亮度压到 0.55 + 呼吸幅度收小，卡面必须始终清晰可读。
	if fx != null:
		fx.gain = 0.55
		fx.breathe = 0.02


## 两块大战场面板：参考图是两块等宽圆角面板，中间窄缝；男爵巢穴叠在中间。
## 宽度随棋盘自适应（CELL_W 变了不用再手调 570/618 这组魔法数）。
func _bf_zone_rect(bf: int) -> Rect2:
	var y := _row_y(BF_ROW) + 3.0
	var h := BF_H - 6.0
	# 两块面板等宽：棋盘宽 - 左右各 8 边距 - 中缝 40
	var zw := (float(W) * CELL_W - 16.0 - 40.0) * 0.5
	if bf == 0:
		return Rect2(BOARD_X + 8.0, y, zw, h)
	if bf == 1:
		return Rect2(BOARD_X + 8.0 + zw + 40.0, y, zw, h)
	return Rect2(BOARD_X + (float(W) * CELL_W - CELL_W) * 0.5, y, CELL_W, h)


## 两块战场外侧的待命区：bf0 取左外缘、bf1 取右外缘，宽度 STANDBY_STRIP_W。
## 2026-11-30 维护者：待命区和部署装备列对调——待命在内侧会被链窗盖住看不到，
## 现在待命走外侧、[部署] 装备列走内侧。
## 拖拽/点击可待命牌时显示；普通出牌仍落到整块战场，不经过这里。
func _standby_strip_rect(bf: int) -> Rect2:
	var r := _bf_zone_rect(bf)
	if bf == 0:
		return Rect2(r.position.x, r.position.y, STANDBY_STRIP_W, r.size.y)
	if bf == 1:
		return Rect2(r.position.x + r.size.x - STANDBY_STRIP_W, r.position.y,
			STANDBY_STRIP_W, r.size.y)
	return Rect2()


func _build_board() -> void:
	cells = []
	for r in range(H):
		var row: Array = []
		for c in range(W):
			# 基地去格子化：只有战场行保留格子按钮；基地是「一整块位置」
			row.append(_make_cell(c, r) if r == BF_ROW else null)
		cells.append(row)
	# 符文栏：底部条最左侧一整块（积分轨下方），牌堆 + 场上符文网格同区。
	# z_index 抬高：本节点先于左下仪表盘面板创建，否则会被面板盖住。
	rune_zone_board = Control.new()
	rune_zone_board.position = Vector2(RUNE_ZONE_X, RUNE_ZONE_Y)
	rune_zone_board.size = Vector2(RUNE_ZONE_W, RUNE_ZONE_H)
	# 容器本身不接点击：真正需要吞点击的是每枚符文卡（slot 自带 STOP）。
	# 整块 STOP 会把战场下沿 / 基地左半边的空白也吃掉 → 「点基地回基地」点不中。
	rune_zone_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rune_zone_board.z_index = 7
	add_child(rune_zone_board)
	# 不再给符文栏加底板/描边：符文本身是标准卡尺寸，卡面自己就能撑起区块，
	# 再套一层玻璃框只会多出一道分界线（参考客户端也是裸卡横排）。
	# 符文动画层：飞牌 / 落位光环 / 浮字都放这里，永远压在符文网格之上，
	# 且不参与任何布局（位置全用 rune_zone_board 局部坐标算）。
	rune_fx_layer = Control.new()
	rune_fx_layer.size = rune_zone_board.size
	rune_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rune_fx_layer.z_index = 24
	rune_zone_board.add_child(rune_fx_layer)
	# 符文区读数（总数 / 当前活跃）：挂在符文格上方，不参与格位排布。
	rune_total_label = _rune_zone_counter(C_GOLD)
	rune_total_label.position = Vector2(8.0, 56.0)
	rune_zone_board.add_child(rune_total_label)
	# 法力池 / 符能池：本回合 [获得] 或回收活跃符文产出的浮空资源（不跨回合）。
	# 视觉口径（维护者 2026-11-24）：法力 = 圈 + 数字 SVG；符能池 = 各领域对应符能图 + 数量。
	# 一整条 HBox 挂在原标签位置，池为空时法力圈仍常驻，符能图按入池领域动态生成。
	var pool_bar := HBoxContainer.new()
	pool_bar.alignment = BoxContainer.ALIGNMENT_BEGIN
	pool_bar.add_theme_constant_override("separation", 8)
	# 与左侧「符文 N/12 · 活跃 N」读数水平对齐：那个标签中心 y=56+24/2=68，
	# 池条内容（图标+角标）高 44，故整条下移到中心同为 68 → y=68-44/2=46。
	pool_bar.position = Vector2(222.0, 46.0)
	pool_bar.custom_minimum_size = Vector2(400.0, 44.0)
	pool_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rune_zone_board.add_child(pool_bar)

	# 法力圈：SVG 圆环贴 44×44，中心叠数字 Label
	var mana_wrap := Control.new()
	pool_mana_wrap = mana_wrap
	mana_wrap.custom_minimum_size = Vector2(44.0, 44.0)
	mana_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pool_bar.add_child(mana_wrap)
	pool_mana_ring = TextureRect.new()
	pool_mana_ring.texture = load("res://assets/ui/icons/mana_ring.svg")
	pool_mana_ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pool_mana_ring.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pool_mana_ring.position = Vector2(0.0, 2.0)
	pool_mana_ring.size = Vector2(40.0, 40.0)
	pool_mana_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mana_wrap.add_child(pool_mana_ring)
	pool_mana_label = _label("0", 20, Color(0.82, 0.93, 1.0))
	pool_mana_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pool_mana_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pool_mana_label.position = Vector2(0.0, 2.0)
	pool_mana_label.size = Vector2(40.0, 40.0)
	pool_mana_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mana_wrap.add_child(pool_mana_label)

	# 符能图标条：每个入池领域一格（符能图 + 右下角数量）
	pool_power_icons = HBoxContainer.new()
	pool_power_icons.alignment = BoxContainer.ALIGNMENT_BEGIN
	pool_power_icons.add_theme_constant_override("separation", 6)
	pool_power_icons.custom_minimum_size = Vector2(0.0, 44.0)
	pool_power_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pool_bar.add_child(pool_power_icons)

	# 说明热区：透明 Label 只承载 tooltip（保留原规则说明，不占可见排版）
	rune_pool_label = _label("", 1, C_TEXT)
	rune_pool_label.mouse_filter = Control.MOUSE_FILTER_STOP
	rune_pool_label.position = Vector2(222.0, 56.0)
	rune_pool_label.size = Vector2(400.0, 24.0)
	rune_pool_label.tooltip_text = UiText.wrap_tip(
		"法力池 / 符能池：符文产出的资源先进入池，付款时优先扣池。\n" +
		"· 横置一枚符文 → 法力 +1（蓝色圈内数字）\n" +
		"· 回收一枚符文 → 符能 +1（对应领域符能图 + 数量）\n" +
		"· 回收一枚活跃符文 → 符能 +1 且法力 +1\n" +
		"池在回合结束时清空，不能跨回合保存。")
	rune_zone_board.add_child(rune_pool_label)
	# 战场下方条带整体作为基地（单位 + 装备直接摆进来）
	var band_h: float = _row_y(6) + _row_h(6) - _row_y(4)
	var base_x: float = BOARD_X
	var base_w: float = float(W) * CELL_W
	var base_zone := Button.new()
	base_zone.position = Vector2(base_x, _row_y(4))
	base_zone.size = Vector2(base_w, band_h)
	base_zone.focus_mode = Control.FOCUS_NONE
	base_zone.flat = true
	# 悬停/按下也不画任何底色，否则会盖住下面的基地落点金框。
	for bs in ["normal", "hover", "pressed", "focus", "disabled"]:
		base_zone.add_theme_stylebox_override(bs, StyleBoxEmpty.new())
	base_zone.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	base_zone.pressed.connect(_on_base_zone)
	add_child(base_zone)
	# 装备区容器（基地右段、单位排下方）。左端让开 490px 给符文栏，否则装备卡会被压在符文下面
	base_gear_zone = Control.new()
	# 装备区：基地带右段，高度按中间尺寸卡（106×146）等高，单位在左侧让开的区域
	# 我方装备：贴基地带最右，和左侧符文区完全分开。
	base_gear_zone.position = Vector2(base_x + base_w - GEAR_ZONE_RESERVE,
		_row_y(4) + band_h - CARD_MID_H)
	base_gear_zone.size = Vector2(GEAR_ZONE_RESERVE, CARD_MID_H)
	base_gear_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base_gear_zone)
	# 敌方装备同样放在「敌方基地带」，不能塞进我方基地带
	var foe_band_h: float = _row_y(2) + _row_h(2) - _row_y(0)
	foe_gear_zone = Control.new()
	# 敌方装备：贴敌方基地带最左，避开右上符文区（原位置直接压在符文上）。
	foe_gear_zone.position = Vector2(base_x, _row_y(0) + foe_band_h - CARD_MID_H)
	foe_gear_zone.size = Vector2(FOE_GEAR_W, CARD_MID_H)
	foe_gear_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foe_gear_zone)
	# 战场是「一个大格」：两处战场 + 男爵巢穴各用一个叠放层，跨列统一排布单位。
	# 巢穴在添置前不可见（渲染时按 sim.pit_active 显隐）。
	bf_boxes = []
	bf_hl = []
	for bf in range(3):
		var r_bf := _bf_zone_rect(bf)
		# 先加整块高亮面板，再加单位叠放层 → 单位压在高亮之上
		var p := Panel.new()
		p.position = r_bf.position + Vector2(3, 3)
		p.size = r_bf.size - Vector2(6, 6)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		p.visible = bf < 2
		add_child(p)
		bf_hl.append(p)
		var z := Control.new()
		z.position = r_bf.position
		z.size = r_bf.size
		z.mouse_filter = Control.MOUSE_FILTER_IGNORE
		z.visible = bf < 2
		add_child(z)
		bf_boxes.append(z)
	# 战场总战力角标：直接挂在根节点，避开 _render_bf_zone 每次清空子节点。
	# 两个小标签分别显示「我 / 敌」当前在该战场的总战力（含增益，不含伤害）。
	bf_might_labels = []
	for bf in range(3):
		var rr_bf := _bf_zone_rect(bf)
		var badge_w := 74.0
		var badge_h := 24.0
		# 战场内侧上下沿：A 放左外沿、B 放右外沿、巢穴居中；
		# 敌上我下但都收在战场框内，避免压到外框 / 下方符文条（出界反馈）。
		var bx := rr_bf.position.x + 4.0
		if bf == 1:
			bx = rr_bf.end.x - badge_w - 4.0
		elif bf >= 2:
			bx = rr_bf.position.x + (rr_bf.size.x - badge_w) * 0.5
		var foe_badge := _make_bf_might_badge("敌", C_VERMILION)
		var foe_panel: PanelContainer = foe_badge["panel"]
		foe_panel.position = Vector2(bx, rr_bf.position.y + 2.0)
		add_child(foe_panel)
		var mine_badge := _make_bf_might_badge("我", C_JADE)
		var mine_panel: PanelContainer = mine_badge["panel"]
		mine_panel.position = Vector2(bx, rr_bf.end.y - badge_h - 2.0)
		add_child(mine_panel)
		bf_might_labels.append({
			"mine": mine_badge["label"], "foe": foe_badge["label"],
			"mine_panel": mine_panel, "foe_panel": foe_panel})
	# 待命区：两块战场外侧各一条。默认隐藏；拖动/选中可待命牌时由
	# _render_standby_zones() 显隐。z_index 高于单位卡（25），低于拖拽 ghost（120）。
	standby_zones = []
	for bf in range(2):
		var sr := _standby_strip_rect(bf)
		var zb := Button.new()
		zb.position = sr.position
		zb.size = sr.size
		zb.text = "待命"
		zb.focus_mode = Control.FOCUS_NONE
		zb.visible = false
		zb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		zb.z_index = 26
		zb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		zb.clip_text = true
		zb.add_theme_font_size_override("font_size", DisplayFit.ui_font(12))
		zb.add_theme_color_override("font_color", Color(0.98, 0.90, 0.62, 1.0))
		zb.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
		zb.add_theme_stylebox_override("normal",
			_sb(Color(0.90, 0.73, 0.32, 0.10), Color(0.95, 0.80, 0.36, 0.82), 2, 8))
		zb.add_theme_stylebox_override("hover",
			_sb(Color(0.90, 0.73, 0.32, 0.18), Color(1.0, 0.86, 0.42, 1.0), 2, 8))
		zb.add_theme_stylebox_override("pressed",
			_sb(Color(0.90, 0.73, 0.32, 0.24), Color(1.0, 0.86, 0.42, 1.0), 3, 8))
		zb.pressed.connect(_on_standby_zone_pressed.bind(bf))
		add_child(zb)
		standby_zones.append(zb)
	# 基地区域叠放层（官方位置模型：基地也是「一整块位置」，单位在基地内无坐标）。
	# 0 = 我方基地（下方），1 = 敌方基地（上方）。
	# 高亮面板先入树 → 压在单位下方；与战场同样的金框表示「可打出/可移动到这里」。
	base_hl = []
	base_boxes = []
	for sd in range(2):
		var rows_s: Array = [4, 6] if sd == 0 else [0, 2]
		var y0 := _row_y(int(rows_s[0]))
		var hz: float = _row_y(int(rows_s[1])) + _row_h(int(rows_s[1])) - y0
		var hl := Panel.new()
		hl.position = Vector2(BOARD_X + 3.0, y0 + 3.0)
		hl.size = Vector2(float(W) * CELL_W - 6.0, hz - 6.0)
		hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 与基地内容同层、在单位叠放层之前入树：单位仍压在框上，框不会被基地底色/装备区盖掉。
		# （之前用 z=-1 想压在装备下面，但在部分窗口/缩放下框会被整块基地底吃掉。）
		hl.z_index = 0
		hl.visible = false
		hl.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		add_child(hl)
		base_hl.append(hl)
		var bz := Control.new()
		bz.position = Vector2(BOARD_X, y0)
		bz.size = Vector2(float(W) * CELL_W, hz)
		bz.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bz)
		base_boxes.append(bz)


	# 对手符文栏：与「我方」绕棋盘中心 180° 对称（我方左下 → 对手右上）。
	# 符文是公开信息（规则 107.2.c），对手召出了几枚、准备了几枚都该一眼看见。
	foe_rune_zone = Control.new()
	foe_rune_zone.position = Vector2(FOE_RUNE_X, FOE_RUNE_Y)
	foe_rune_zone.size = Vector2(RUNE_ZONE_W, RUNE_ZONE_H)
	foe_rune_zone.mouse_filter = Control.MOUSE_FILTER_STOP
	foe_rune_zone.z_index = 7
	add_child(foe_rune_zone)
	# 水平镜像：网格从右向左铺（单排，格位坐标在 _render_foe_runes 里动态收拢）。
	# 对手符文标题/读数/chips 已删（维护者 2026-11-16：对方统计文字去掉），
	# 召出几枚、准备几张直接看符文卡本身。
	foe_rune_field = Control.new()
	foe_rune_field.position = Vector2.ZERO
	foe_rune_field.size = Vector2(RUNE_ZONE_W, RUNE_ZONE_H)
	foe_rune_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foe_rune_zone.add_child(foe_rune_field)
	# 符文区读数（总数 / 当前活跃）：右对齐，贴符文格上方。
	foe_rune_total_label = _rune_zone_counter(C_P1)
	# 加宽以容纳「符文 N/12 · 活跃 N · 手牌 N」；x 左移 38 保持右缘仍贴符文区右缘
	foe_rune_total_label.size = Vector2(244.0, 24.0)
	foe_rune_total_label.position = Vector2(RUNE_ZONE_W - 252.0, 56.0)
	foe_rune_total_label.tooltip_text = UiText.wrap_tip(
		"对手符文区读数：总数 = 已召出到场上的符文枚数；活跃 = 当前可支付 1 点法力的符文。\n" +
		"手牌 = 对手当前剩余手牌张数（顶部扇形卡背同为公开信息）。")
	foe_rune_zone.add_child(foe_rune_total_label)
	# 对手符文库：卡背 + 衬底厚度 + 剩余张数（统计列的下半段）。
	# 对手召出符文时这套卡背要和我的堆一样「轻弹一下」，所以做成独立根节点。
	foe_rune_pile_root = Control.new()
	foe_rune_pile_root.position = foe_rune_pile_pos
	foe_rune_pile_root.size = foe_rune_pile_size
	foe_rune_pile_root.pivot_offset = foe_rune_pile_size * 0.5
	foe_rune_pile_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 符文堆独立于符文区：右上角、敌方比分旁边（与我方左下符文堆对角镜像）
	foe_rune_pile_root.z_index = 7
	add_child(foe_rune_pile_root)
	var fp_shadow := Panel.new()
	fp_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fp_sh_sb := StyleBoxFlat.new()
	fp_sh_sb.bg_color = Color(0.02, 0.04, 0.07, 0.40)
	fp_sh_sb.set_corner_radius_all(6)
	fp_shadow.add_theme_stylebox_override("panel", fp_sh_sb)
	fp_shadow.position = Vector2(3.0, 4.0)
	fp_shadow.size = foe_rune_pile_size
	foe_rune_pile_root.add_child(fp_shadow)
	foe_rune_pile_layers = []
	for d in range(1, -1, -1):
		var flayer := TextureRect.new()
		flayer.texture = TEX_CARDBACK_RUNE
		flayer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		flayer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		flayer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flayer.position = Vector2(2.0, 3.0) * float(d + 1)
		flayer.size = foe_rune_pile_size
		flayer.modulate = Color(0.72, 0.78, 0.92, 0.92 - 0.18 * float(d))
		flayer.visible = false
		foe_rune_pile_root.add_child(flayer)
		foe_rune_pile_layers.insert(0, flayer)
	foe_rune_pile_img = TextureRect.new()
	foe_rune_pile_img.texture = TEX_CARDBACK_RUNE
	foe_rune_pile_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	foe_rune_pile_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	foe_rune_pile_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foe_rune_pile_img.size = foe_rune_pile_size
	foe_rune_pile_img.modulate = Color(0.92, 0.95, 1.0, 0.95)
	foe_rune_pile_root.add_child(foe_rune_pile_img)
	# 符文库张数：与左下我方符文堆同款金色角标 —— 同字号、同尺寸、压在卡背右上角。
	# 不再在角标里写「符文库」三个字（会撑成一条长金条，和我们那枚圆点数字对不上）。
	foe_rune_deck_label = _label("", 11, C_TEXT)
	foe_rune_deck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(foe_rune_deck_label, foe_rune_pile_pos.x + CARD_SMALL_W - 24.0,
		foe_rune_pile_pos.y - 6.0, 26.0, 16.0)
	_pile_badge(foe_rune_deck_label)
	# 对手符文动画层：全屏坐标系（堆在右上角、格位在棋盘里，飞牌跨两个区域）
	foe_rune_fx_layer = Control.new()
	foe_rune_fx_layer.size = Vector2(DESIGN_W, DESIGN_H)
	foe_rune_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foe_rune_fx_layer.z_index = 24
	add_child(foe_rune_fx_layer)


## 往指定父节点里按绝对坐标摆一个控件（_place 固定挂到 self，这里需要换父节点）。
func _place_in(parent: Control, n: Control, x: float, y: float, w: float, h: float) -> Control:
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	parent.add_child(n)
	return n


## 基地区域按钮：点击等价于点部署行代表格（保留全部既有流程）。
func _on_base_zone() -> void:
	if replay_mode:
		return
	_on_cell(int(sim._first_deploy_col(_view_side())), int(sim.DEPLOY[_view_side()]))


# ---------- 四角 HUD ----------

func _build_hud() -> void:
	return SCREEN_HUD._build_hud(self)
func _build_menu() -> void:
	return SCREEN_HUD._build_menu(self)
func _toggle_menu(open: bool) -> void:
	return SCREEN_HUD._toggle_menu(self, open)
func _menu_pick(what: String) -> void:
	return SCREEN_HUD._menu_pick(self, what)
func _sync_menu_labels() -> void:
	return SCREEN_HUD._sync_menu_labels(self)
func _build_side_hero_slots() -> void:
	return SCREEN_HUD._build_side_hero_slots(self)
func _cardback_panel(w: float, h: float, tex: Texture2D) -> Panel:
	return SCREEN_RAILS._cardback_panel(self, w, h, tex)
func _build_one_rail(x: float, is_left: bool) -> void:
	return SCREEN_RAILS._build_one_rail(self, x, is_left)
func _build_points_rail() -> void:
	return SCREEN_RAILS._build_points_rail(self)
func _build_piles() -> void:
	return SCREEN_RAILS._build_piles(self)
func _pile_badge(l: Label) -> void:
	return SCREEN_RAILS._pile_badge(self, l)
func _dashed_frame(w: float, h: float, col: Color, thick: float = 1.5,
		dash: float = 7.0, gap: float = 5.0) -> Control:
	return SCREEN_RAILS._dashed_frame(self, w, h, col, thick, dash, gap)
func _sync_rune_pile_depth(n: int) -> void:
	return SCREEN_RAILS._sync_rune_pile_depth(self, n)
func _sync_trash_pile() -> void:
	return SCREEN_RAILS._sync_trash_pile(self)
func _sync_foe_trash_pile() -> void:
	return SCREEN_RAILS._sync_foe_trash_pile(self)
func _sync_foe_rune_pile_depth(n: int) -> void:
	return SCREEN_RAILS._sync_foe_rune_pile_depth(self, n)
func _rune_pile_center(foe: bool = false) -> Vector2:
	return SCREEN_RAILS._rune_pile_center(self, foe)
func _build_zone_dividers() -> void:
	return SCREEN_RAILS._build_zone_dividers(self)
func _build_sidebar() -> void:
	return SCREEN_RAILS._build_sidebar(self)
func _render_sidebar() -> void:
	return SCREEN_RAILS._render_sidebar(self)
func _log_color(kind: String) -> String:
	return SCREEN_RAILS._log_color(self, kind)
func _render_points_rail(s0: int, s1: int) -> void:
	return SCREEN_RAILS._render_points_rail(self, s0, s1)
func _rail_flash(side: int) -> void:
	return SCREEN_RAILS._rail_flash(self, side)
func _set_rail_p0(v: float) -> void:
	return SCREEN_RAILS._set_rail_p0(self, v)
func _set_rail_p1(v: float) -> void:
	return SCREEN_RAILS._set_rail_p1(self, v)
func _rail_metrics() -> Vector2:
	return SCREEN_RAILS._rail_metrics(self)
func _rail_pt(x: float, i: int, flip: bool = false) -> Vector2:
	return SCREEN_RAILS._rail_pt(self, x, i, flip)
func _draw_score_rail(x: float, score: int, col: Color, pulse: float = 0.0,
		flip: bool = false) -> void:
	return SCREEN_RAILS._draw_score_rail(self, x, score, col, pulse, flip)
func _rail_link(a: Vector2, b: Vector2, col: Color) -> void:
	return SCREEN_RAILS._rail_link(self, a, b, col)
func _rail_dash(a: Vector2, b: Vector2) -> void:
	return SCREEN_RAILS._rail_dash(self, a, b)
func _rail_dot(p: Vector2, i: int, score: int, col: Color, pulse: float) -> void:
	return SCREEN_RAILS._rail_dot(self, p, i, score, col, pulse)
func _build_hand_bar() -> void:
	return SCREEN_HAND._build_hand_bar(self)
func _make_hand_card(cid: String, idx: int, interactive: bool, cb: Callable = Callable(),
		big: bool = false) -> Button:
	return SCREEN_HAND._make_hand_card(self, cid, idx, interactive, cb, big)
func _build_overlays() -> void:
	return SCREEN_OVERLAY._build_overlays(self)
func _build_target_picker() -> void:
	target_picker_scrim = ColorRect.new()
	target_picker_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	target_picker_scrim.color = Color(0.02, 0.03, 0.06, 0.58)
	target_picker_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	target_picker_scrim.visible = false
	target_picker_scrim.z_index = 96
	target_picker_scrim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
				and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_close_target_picker())
	add_child(target_picker_scrim)
	target_picker_panel = _panel(_gcx(820.0), (DESIGN_H - 560.0) * 0.5,
		820, 560, C_GOLD, true)
	target_picker_panel.visible = false
	target_picker_panel.z_index = 98
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	target_picker_panel.add_child(v)
	# 顶部：正在施放的法术卡图 + 标题/说明（一眼知道「这张牌在选目标」）。
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	target_picker_spell_img = TextureRect.new()
	target_picker_spell_img.custom_minimum_size = Vector2(68, 95)
	target_picker_spell_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	target_picker_spell_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	target_picker_spell_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_picker_spell_img.visible = false
	head.add_child(target_picker_spell_img)
	var head_v := VBoxContainer.new()
	head_v.add_theme_constant_override("separation", 6)
	head_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_v)
	target_picker_title = _label("选择目标", 24, C_GOLD)
	head_v.add_child(target_picker_title)
	target_picker_hint = _label("", 13, C_MUTED)
	# 不用自动换行：Autowrap 标签在 PanelContainer 里按最小宽度测量会把弹窗
	# 撑到 1500+ 像素高（2026-11-21 截图实测）。单行 + 省略号，提示写短。
	target_picker_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	target_picker_hint.clip_text = true
	target_picker_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	target_picker_hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
	head_v.add_child(target_picker_hint)
	# 目标列表：卡图瓦片，多目标时纵向滚动。
	target_picker_scroll = ScrollContainer.new()
	target_picker_scroll.custom_minimum_size = Vector2(0, 330)
	target_picker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	target_picker_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(target_picker_scroll)
	# 目标按「敌我 + 基地/战场」分组：每组一个标题 + 三列紧凑瓦片。
	target_picker_list = VBoxContainer.new()
	target_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target_picker_list.add_theme_constant_override("separation", 10)
	target_picker_scroll.add_child(target_picker_list)
	_slim_scrollbar(target_picker_scroll)
	_allow_touch_scroll(target_picker_list)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 14)
	v.add_child(btns)
	target_picker_finish_btn = _btn("完成选择", Callable(self, "_finish_pick_pressed"), 190, DIALOG_BTN_H, true)
	target_picker_finish_btn.visible = false
	btns.add_child(target_picker_finish_btn)
	target_picker_cancel_btn = _btn("取消待决", Callable(self, "_cancel_pending_pressed"), 160, DIALOG_BTN_H)
	btns.add_child(target_picker_cancel_btn)
	btns.add_child(_btn("收起", Callable(self, "_close_target_picker"), 100, DIALOG_BTN_H))


func _close_target_picker() -> void:
	if target_picker_scrim != null:
		target_picker_scrim.visible = false
	if target_picker_panel != null:
		target_picker_panel.visible = false
	# 玩家「收起」/点空白关闭 = 对当前这一待决的明确选择：记下指纹，
	# 后续 render 不再自动弹回来（待决变化时会生成新指纹）。
	if sim != null and not sim.pending_target.is_empty():
		_picker_auto_sig = _pending_picker_sig()


## 当前待决是否能套用「指向选择弹窗」。
func _target_picker_applicable() -> bool:
	var pt0: Dictionary = sim.pending_target if sim != null else {}
	# 装备宿主选择（[灵便] 挑战护手 / [装配] 护手等）必须弹宿主窗：
	# 除了点单位，[灵便] 还要有「不贴附（留在装备区）」这个哨兵选项。
	# 只靠板上点单位时这个选项没有入口，玩家会以为只能强制贴附（2026-12-03 护手反馈）。
	if not pt0.is_empty() and _pending_mine(pt0) \
			and String(pt0.get("kind", "")) in ["flexible_target", "equip"]:
		return true
	if not AppState.target_picker:
		return false
	var pt: Dictionary = sim.pending_target if sim != null else {}
	if pt.is_empty() or not _pending_mine(pt):
		return false
	var k := String(pt.get("kind", ""))
	if k in ["move_dest", "counter_target", "fizz_pay", "exhaust_pay", "choice_pay",
			"equip_pay", "equip_dynamic_pay"]:
		return false
	# 带 options 的待决：只有「options 就是单位 uid」的挑选能套目标弹窗
	# （装配宿主 / 灵便 / 比港追捕者 / ambush_pull 等）；其它 options 是
	# 战场下标 / 卡牌 id / 文字，走 pick_panel 或链窗。
	if pt.has("options") and not _options_unit_uids(pt):
		return false
	return true


## 当前待决的自动弹窗指纹：待决类型 / 来源 / 已选数一变，就算「新的一次选择」。
func _pending_picker_sig() -> String:
	if sim == null:
		return ""
	var pt: Dictionary = sim.pending_target
	if pt.is_empty() or not _pending_mine(pt):
		return ""
	return "%d|%s|%d|%d|%d" % [int(pt.get("side", -1)), String(pt.get("kind", "")),
		int(pt.get("src_uid", -1)), (pt.get("chosen", []) as Array).size(),
		(pt.get("skipped", []) as Array).size()]


## 「弹窗选择」开着时，新出现的我方选目标待决自动弹窗（与指向法术同口径）。
## 不只是法术：单位打出时的 on_play 选目标（竞技场新人、均衡僧侣等）也走这里，
## 否则玩家开了设置仍只会看到棋盘金边 + 鼠标指向线。
## 同一待决只自动弹一次：点「收起」后不会在后续 render 里被反复顶开。
func _auto_open_target_picker() -> void:
	var sig := _pending_picker_sig()
	if sig == "":
		_picker_auto_sig = ""
		return
	if sig == _picker_auto_sig or replay_mode or sim == null or sim.winner != -1:
		return
	if not _target_picker_applicable():
		return
	if target_picker_panel != null and target_picker_panel.visible:
		return
	# 弃牌/选牌/结算窗等模态浮层优先；等它们关掉后的那次 render 再弹。
	if _modal_blocking():
		return
	_picker_auto_sig = sig
	_open_target_picker(true)


## 多目标待决（星落 / 星芒凝汇 / 比港追捕者 / 远古巨龙「每个位置最多一名」）。
func _multi_pick_pending(pt: Dictionary) -> bool:
	return String(pt.get("kind", "")) in ["spell_damage_multi",
		"rad_damage_multi", "each_location_damage"]


## 指向弹窗里的单个目标瓦片：左侧卡图 + 右侧名称/归属/战力/已选次数。
func _target_picker_tile(u: Dictionary, pt: Dictionary) -> Button:
	# 指示物与妖姬「映像」的 cid 为空：走与棋盘同一套取图，避免黑卡。
	var is_mirror := bool(u.get("legend_mirror", false))
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 104)
	b.clip_contents = true
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hs := _sb(Color(0.07, 0.12, 0.20, 0.94), Color(0.64, 0.78, 0.95, 0.35), 1, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover", _sb(Color(0.10, 0.18, 0.30, 0.96), C_GOLD, 2, 8))
	b.add_theme_stylebox_override("pressed", _sb(Color(0.16, 0.24, 0.36, 1.0), C_GOLD_HI, 2, 8))
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 6.0
	h.offset_top = 5.0
	h.offset_right = -8.0
	h.offset_bottom = -5.0
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	b.add_child(h)
	var img := TextureRect.new()
	img.texture = _unit_tex(u)
	img.custom_minimum_size = Vector2(64, 88)
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(img)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 3)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(info)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(name_row)
	var name_l := _label(sim.unit_name(u), 14, C_TEXT)
	# 单行 + 省略号：Autowrap 在容器里会把最小高度算成 1px，名字直接看不见。
	name_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_l.clip_text = true
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(name_l)
	if is_mirror:
		name_row.add_child(_mirror_badge())
	var picked := 0
	for cu in (pt.get("chosen", []) as Array):
		if int(cu) == int(u["uid"]):
			picked += 1
	var side_txt := "我方" if int(u["side"]) == _view_side() else "敌方"
	var status := "%s · %d[S]" % [side_txt, sim.eff_might_display(u)]
	if picked > 0:
		status += " · 已选×%d" % picked
	var sub := _label(status, 11, C_GOLD_HI if picked > 0 else C_MUTED)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(sub)
	b.pressed.connect(Callable(self, "_pick_target_uid").bind(int(u["uid"])))
	return b


## 「镜像」标志：诡术妖姬的映像单位与普通单位外观相同，选目标时要说明身份。
func _mirror_badge() -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel",
		_sb(Color(0.16, 0.30, 0.32, 0.85), C_JADE, 1, 5))
	var l := _label("镜像", 11, Color(0.72, 0.94, 0.92))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


## 选目标弹窗的阵营偏好：增益类先我方，伤害/减益类先敌方。
## scope=own/enemy 直接决定；scope=any（星落、训练有素这类）按效果类型推断。
## 只影响分组顺序，不影响合法性。
func _target_picker_side_pref(pt: Dictionary) -> int:
	var caster := int(pt.get("side", _view_side()))
	var scope := String(pt.get("scope", "any"))
	if scope == "own":
		return caster
	if scope == "enemy":
		return 1 - caster
	var kind := String(pt.get("kind", ""))
	if kind in ["buff_s", "buff_s_untargetable", "buff_unit_s",
			"assault_s", "buff_s_stun_here"]:
		return caster
	return 1 - caster


## 当前正在交战 / 即将交战的战场（选目标时该战场的单位优先）。
func _combat_bf() -> int:
	if sim == null:
		return -1
	if not sim.pending_combat_showdown.is_empty():
		# noncombat = 进攻触发/空场结算，不算真正的交战。
		if bool(sim.pending_combat_showdown.get("noncombat", false)):
			return -1
		return int(sim.pending_combat_showdown.get("bf", -1))
	if not sim.pending_attack.is_empty():
		return int(sim.pending_attack.get("bf", -1))
	return -1


## 同一「敌我 + 位置」的目标收成一组：标题（我方/敌方 · 基地/战场名）+ 三列紧凑瓦片。
func _target_picker_group(bf: int, side: int, arr: Array, pt: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	var who := "我方" if side == _view_side() else "敌方"
	var loc := "基地" if bf < 0 else "战场「%s」" % String(sim.bf_label(bf))
	var title := "%s · %s" % [who, loc]
	# 交战中 / 即将交战的战场提到最前，并在标题上醒目标出。
	if bf >= 0 and bf == _combat_bf():
		title = "⚔ 交战中 · " + title
	head.add_child(_label(title, 14, C_GOLD))
	head.add_child(_label("%d 名" % arr.size(), 11, C_MUTED))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for u in arr:
		grid.add_child(_target_picker_tile(u, pt))
	return box


## 打开指向弹窗；返回 true = 这次点击已被弹窗/直接结算消费。
## force_show=true：即使只有 1 个合法目标也弹窗（法术打出后直接弹，不再空点战场）。
func _open_target_picker(force_show: bool = false) -> bool:
	if not _target_picker_applicable():
		return false
	var pt: Dictionary = sim.pending_target
	var cands: Array = []
	if String(pt.get("kind", "")) in ["morde_replace_pick", "each_location_damage"]:
		# 红铁男替死候选由模拟层给出：同批阵亡的友方已离开 units，
		# 但仍可选择（用死人替死），不能再按场上单位过滤。
		# 远古巨龙：已选 / 已跳过的位置不再列出（每位置最多一名，允许 0 名）。
		cands = sim.pending_target_candidates(int(pt.get("side", -1)))
	else:
		for u in sim.units:
			if _target_ok(u):
				cands.append(u)
	# options = 单位 uid 的挑选可能带「哨兵」负下标（跳过 / 停止 / 不贴附基地）。
	# 弹窗里除了单位瓦片，还要给这些哨兵一个按钮，否则玩家只剩「取消待决」。
	var sentinels: Array = []
	var opts_pick: Array = pt.get("options", [])
	if pt.has("options") and _options_unit_uids(pt):
		for si in range(opts_pick.size()):
			if typeof(opts_pick[si]) == TYPE_INT and int(opts_pick[si]) < 0:
				sentinels.append(si)
	var block_notes := _target_block_notes(pt)
	if cands.is_empty() and sentinels.is_empty():
		# 不能只说「没有合法目标」：把被 [法盾]/战力上限/基地限制挡下的单位写出来，
		# 玩家才知道为什么点不到「绿刀妹」（2026-11-21 责退反馈）。
		var no_tgt := "当前没有合法目标" \
			+ ("：" + "；".join(block_notes) if not block_notes.is_empty() else "")
		hint(no_tgt)
		# 自动弹窗（force_show）时仍然弹一张「空列表」窗：
		# 否则玩家只看到鼠标指向线、没有任何可点单位，也不知道要用「取消待决」退出。
		if not force_show:
			return true
	var multi_kind := _multi_pick_pending(pt)
	# 单发单目标：点战场时直接结算，不再多一步弹窗（自动弹窗路径不跳过）。
	if cands.size() == 1 and not force_show and not multi_kind:
		_net_or_resolve_target(int(pt.get("side", -1)), int(cands[0]["uid"]))
		_after_target_hint(sim.card_name(String(cands[0]["cid"])))
		render()
		return true
	# 分组键 = 敌我 + 位置（战场 0/1/2、基地 -1）：先区分我方/敌方与基地/战场，
	# 再把正在交战的战场提到最前（其单位是这一手最相关的目标）。
	var groups := {}
	for u in cands:
		var bf: int = int(sim.bf_of(int(u.get("col", 0)), int(u.get("row", 0))))
		if bf != 0 and bf != 1 and bf != 2:
			bf = -1
		var side := int(u["side"])
		var key := "%d:%d" % [side, bf]
		if not groups.has(key):
			groups[key] = {"side": side, "bf": bf, "units": []}
		(groups[key]["units"] as Array).append(u)
	var combat_bf := _combat_bf()
	var side_pref := _target_picker_side_pref(pt)
	var rank := {}
	for key in groups.keys():
		var g: Dictionary = groups[key]
		var gbf := int(g["bf"])
		var loc := 10
		if gbf >= 0:
			loc = 0 if gbf == combat_bf else 1 + gbf
		# 优先级：交战战场 > 法术偏好阵营 > 其它阵营；同档内再按战场顺序、基地最后。
		# 偏好阵营由法术决定：增益类先我方，伤害/减益类先敌方。
		var in_combat := 0 if (gbf >= 0 and gbf == combat_bf) else 1
		var side_rank := 0 if int(g["side"]) == side_pref else 1
		rank[key] = in_combat * 100 + side_rank * 10 + loc
	var order: Array = groups.keys()
	order.sort_custom(func(a, b): return int(rank[a]) < int(rank[b]))
	for ch in target_picker_list.get_children():
		target_picker_list.remove_child(ch)
		ch.queue_free()
	for key in order:
		var g: Dictionary = groups[key]
		target_picker_list.add_child(_target_picker_group(
			int(g["bf"]), int(g["side"]), g["units"], pt))
	# 哨兵选项（不移动 / 停止 / 不贴附基地）：单位瓦片之后单独一行。
	if not sentinels.is_empty():
		var sent_row := HBoxContainer.new()
		sent_row.alignment = BoxContainer.ALIGNMENT_CENTER
		sent_row.add_theme_constant_override("separation", 10)
		for sidx in sentinels:
			var sb := Button.new()
			_pick_button_style(sb)
			sb.text = _picker_sentinel_label(pt, sidx)
			sb.add_theme_color_override("font_color", C_GOLD)
			sb.pressed.connect(Callable(self, "_pick_target_option_index").bind(sidx))
			sent_row.add_child(sb)
		target_picker_list.add_child(sent_row)
	# FAQ 62：卡面允许某位置选 0 名 → 给每个未处理位置一颗「跳过此位置」。
	# 选项下标与 pending_choice_options / resolve_target_index 完全一致。
	if String(pt.get("kind", "")) == "each_location_damage":
		var el_opts: Array = sim.pending_choice_options(int(pt.get("side", -1)))
		var skip_row := HBoxContainer.new()
		skip_row.alignment = BoxContainer.ALIGNMENT_CENTER
		skip_row.add_theme_constant_override("separation", 10)
		var skip_added := false
		for oi in range(el_opts.size()):
			var o: Dictionary = el_opts[oi]
			if String(o.get("type", "")) != "each_location_skip":
				continue
			var sb := Button.new()
			_pick_button_style(sb)
			sb.text = String(o.get("label", "跳过此位置"))
			sb.add_theme_color_override("font_color", C_GOLD)
			sb.pressed.connect(Callable(self, "_pick_target_option_index").bind(oi))
			skip_row.add_child(sb)
			skip_added = true
		if skip_added:
			target_picker_list.add_child(skip_row)
	# 瓦片是每次重弹动态重建的：触摸滚动要 PASS，否则手指停在卡图上滚不动（手机长列表口径）。
	_allow_touch_scroll(target_picker_list)
	# 顶部法术卡图：优先用待决记录的法术 id，其次链上未结算的法术。
	var cid := String(pt.get("cid", ""))
	if cid == "" and not sim.pending_spell.is_empty():
		cid = String(sim.pending_spell.get("cid", ""))
	var spell_name: String = sim.card_name(cid) if cid != "" else ""
	target_picker_spell_img.texture = _tex(cid) if cid != "" else null
	target_picker_spell_img.visible = target_picker_spell_img.texture != null
	var chosen_n := (pt.get("chosen", []) as Array).size()
	var shots_n := int(pt.get("shots", 2))
	if multi_kind:
		if String(pt.get("kind", "")) == "each_location_damage":
			# FAQ 62：每个位置最多一名，允许 0 名。
			var el_skip_n := (pt.get("skipped", []) as Array).size()
			target_picker_title.text = ("「%s」：每个位置选择最多一名敌方单位" % spell_name) \
				if spell_name != "" else "每个位置选择最多一名敌方单位"
			target_picker_hint.text = ("点卡图选择目标（已选 %d 个位置、跳过 %d 个位置）。"
				+ "点「跳过此位置」= 该位置选 0 名；点「完成选择」只打已选位置。") % [
					chosen_n, el_skip_n]
		elif String(pt.get("kind", "")) == "rad_damage_multi":
			target_picker_title.text = ("「%s」选择目标 %d/%d" % [
				spell_name, chosen_n, shots_n]) if spell_name != "" \
				else "选择目标 %d/%d" % [chosen_n, shots_n]
		else:
			target_picker_title.text = ("「%s」选择目标 %d/%d" % [
				spell_name, chosen_n, shots_n]) if spell_name != "" \
				else "选择目标 %d/%d" % [chosen_n, shots_n]
		var rule := ""
		if String(pt.get("kind", "")) == "each_location_damage":
			rule = "每个位置最多一名（也可 0 名）。"
		elif String(pt.get("kind", "")) == "rad_damage_multi":
			rule = "最多选 %d 个；再点已选单位可取消。" % shots_n
		elif bool(pt.get("exclude_prev", false)):
			rule = "共 %d 段，须选不同的单位。" % shots_n
		else:
			rule = "共 %d 段，同一单位可以连续选两次。" % shots_n
		if String(pt.get("kind", "")) != "each_location_damage":
			target_picker_hint.text = "点卡图选目标（已选 %d/%d）。%s" % [
				chosen_n, shots_n, rule]
	else:
		if String(pt.get("kind", "")) == "ambush_pull":
			# 伊芙琳：从正面朝下打出后，选一名敌方单位拉到她的战场。
			target_picker_title.text = ("「%s」拉人：选择敌方单位" % spell_name) \
				if spell_name != "" else "选择要拉过来的敌方单位"
			target_picker_hint.text = "点敌方单位卡 → 拉到「%s」；或点「不移动敌方单位」。" % [
				sim.bf_label(int(pt.get("to_bf", -1)))]
		elif String(pt.get("kind", "")) == "flexible_target":
			# [灵便] 装备不是「选一个敌方目标」：只选己方宿主或留在装备区，
			# 弹窗收窄、标题写清楚，去掉容易误解的「取消待决」。
			target_picker_title.text = ("「%s」· [灵便] 选择贴附目标" % spell_name) \
				if spell_name != "" else "[灵便] 选择贴附目标"
			target_picker_hint.text = "点己方单位直接贴附；点「不贴附」则结算后留在装备区。"
		else:
			target_picker_title.text = ("「%s」选择目标" % spell_name) if spell_name != "" \
				else "选择目标"
			if cands.is_empty():
				target_picker_hint.text = "当前没有合法目标。点「取消待决」跳过这次选择。"
			else:
				target_picker_hint.text = "点卡图选一个合法目标（共 %d 个）。点空白处可暂时收起。" % cands.size()
	if not block_notes.is_empty():
		# 放在顶部提示里，玩家不用滚到列表底部才看到「为什么对面绿刀妹点不了」。
		target_picker_hint.text += "\n不可选：" + "；".join(block_notes.slice(0, 3))
	# [灵便] 只有「不贴附」一个合法跳过项，不再显示语义含糊的「取消待决」，
	# 弹窗也收窄，避免两三个单位时一大片空白。
	if String(pt.get("kind", "")) == "flexible_target":
		target_picker_cancel_btn.visible = false
		target_picker_scroll.custom_minimum_size = Vector2(0, 240)
		target_picker_panel.size = Vector2(820, 470)
		target_picker_panel.position = Vector2(_gcx(820.0), (DESIGN_H - 470.0) * 0.5)
	else:
		target_picker_cancel_btn.visible = true
		target_picker_scroll.custom_minimum_size = Vector2(0, 330)
		target_picker_panel.size = Vector2(820, 560)
		target_picker_panel.position = Vector2(_gcx(820.0), (DESIGN_H - 560.0) * 0.5)
	# 「完成选择」：多段伤害已选 ≥1 时可提前收手（星芒凝汇「最多两名」）。
	var show_finish := multi_kind and chosen_n > 0
	target_picker_finish_btn.visible = show_finish
	if show_finish:
		if String(pt.get("kind", "")) == "each_location_damage":
			target_picker_finish_btn.text = "完成选择 · 只打 %d 个位置" % chosen_n
		else:
			target_picker_finish_btn.text = "完成选择 · 只打 %d 名" % chosen_n
	target_picker_cancel_btn.text = "取消释放" \
		if not sim._pending_spell_cast.is_empty() else "取消待决"
	# 拉人（诱人仙灵 / 娅希拉）：「取消待决」= 不拉，文案写清楚。
	if String(pt.get("kind", "")) == "pull_enemy_to_bf":
		target_picker_cancel_btn.text = "不拉（取消待决）"
	target_picker_scrim.visible = true
	# 快速重弹（选完一段立刻重开）时上一次淡入可能还没结束；先把透明度归位，
	# 否则弹窗会以「当前 alpha」为目标，淡入后永久半透明/全透明。
	target_picker_panel.modulate.a = 1.0
	target_picker_panel.visible = true
	# 弹窗已自带「完成选择 / 取消释放」，屏心的小结算条不能再盖在目标瓦片上。
	if multi_pick_panel != null:
		multi_pick_panel.visible = false
	return true


func _pick_target_uid(uid: int) -> void:
	if sim == null or sim.pending_target.is_empty():
		_close_target_picker()
		return
	var pt: Dictionary = sim.pending_target
	if not _pending_mine(pt):
		_close_target_picker()
		return
	# options = 单位 uid 的挑选（装配宿主 / 灵便 / 比港追捕者等）按候选下标结算，
	# 与点场上金边单位同一路径；其余按 uid 走 resolve_target。
	var ok := false
	if pt.has("options") and _options_unit_uids(pt):
		var oi := (pt.get("options", []) as Array).find(uid)
		if oi >= 0:
			ok = _net_or_resolve_target_index(int(pt.get("side", -1)), oi)
	else:
		ok = _net_or_resolve_target(int(pt.get("side", -1)), uid)
	# 成功才收弹窗；失败保留列表并给提示，避免「点了一下，弹窗关了但什么都没发生」。
	if not ok:
		hint("目标未生效（待决已变化），请重新选择")
		render()
		return
	_close_target_picker()
	var pu: Dictionary = sim.unit_by_id(uid)
	_after_target_hint(sim.card_name(String(pu.get("cid", ""))) if not pu.is_empty() else "")
	render()
	# 星落等多段：选完一段后立即重新弹窗，玩家不用再点战场找第二段。
	if _target_picker_applicable():
		_open_target_picker(true)


## 弹窗里的「哨兵」选项（不移动 / 停止 / 不贴附基地）：按候选项下标结算。
func _pick_target_option_index(idx: int) -> void:
	if sim == null or sim.pending_target.is_empty():
		_close_target_picker()
		return
	var pt: Dictionary = sim.pending_target
	if not _pending_mine(pt):
		_close_target_picker()
		return
	if not _net_or_resolve_target_index(int(pt.get("side", -1)), idx):
		hint("目标未生效（待决已变化），请重新选择")
		render()
		return
	_close_target_picker()
	render()
	if _target_picker_applicable():
		_open_target_picker(true)


## 哨兵按钮文案：按待决类型给出「跳过」的准确含义。
func _picker_sentinel_label(pt: Dictionary, idx: int) -> String:
	match String(pt.get("kind", "")):
		"rad_pick":
			return "■ 停止（不再选择）"
		"ambush_pull":
			return "不移动敌方单位"
		"flexible_target":
			return "不贴附（装备留在装备区）"
		_:
			return "跳过（保持现状）"


## 链窗内的长文本行：限宽自动换行，避免 Label 按整行算最小宽度把面板撑出屏幕。
## 外层 chain_resp_box 是 VBox + EXPAND_FILL，这里只需关掉自身 min width 并开启折行。
func _chain_line(txt: String, size: int = 13, color: Color = C_TEXT) -> Label:
	var l := _label(txt, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(0, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _build_chain_window() -> void:
	# 上链窗口固定在屏幕正中心（160→196→216：让过按钮通栏加高到 52 后需要多留
	# 20px，否则响应区文字 + 让过会被挤出去；维护者 2026-11-25 弹窗排版统一）。
	var win_h := 216.0
	chain_win = _panel(_gcx(660.0), (DESIGN_H - win_h) * 0.5,
		660, win_h, C_GOLD, true)
	# 链窗单独加一点透明度：sb_modal() 返回的是缓存单例，必须 duplicate 后再降 alpha，
	# 否则会把 StartScreen / 结算确认等所有 modal 弹窗一起改透。
	var chain_sb := UISkin.sb_modal().duplicate() as StyleBoxTexture
	chain_sb.modulate_color = Color(1.0, 1.0, 1.0, 0.90)
	chain_win.add_theme_stylebox_override("panel", chain_sb)
	chain_win.visible = false
	chain_win.z_index = 95
	# 链窗压在战场中段，会盖住内侧的 [部署] 装备列（待命卡 2026-11-30 已改放外侧）。
	# 面板与容器全部点击穿透，只有真正的按钮吃点击——被盖住的牌照样能点。
	chain_win.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chain_win.add_child(v)
	var head := HBoxContainer.new()
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	# 标题限宽换行：不再用 20+ 字长句（会挤占 filter/status 行宽、折成两行），
	# 精简为「反应窗口 · 结算链」+ 状态字，LIFO 说明交给 tooltip，头部稳定单行。
	var head_title := _chain_line("反应窗口 · 结算链", 14, C_GOLD)
	head_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_title.tooltip_text = "LIFO 后进先出：最左侧 TOP 项下一个结算"
	head.add_child(head_title)
	# 官方「保留全部反应时点 / 点击切换为关键」：关键模式自己的牌且无事可做时自动让过。
	chain_filter_btn = _btn("时点：全部", Callable(self, "_toggle_reaction_points"), 118, 26)
	chain_filter_btn.tooltip_text = "全部 = 每个链上时点都停下来；关键 = 只在有牌可响应 / 战斗对决 / 可翻待命牌时停下"
	head.add_child(chain_filter_btn)
	_sync_chain_filter_btn()
	chain_status = _chain_line("", 13, Color(1.0, 0.86, 0.4))
	chain_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(chain_status)
	chain_stack_box = HBoxContainer.new()
	chain_stack_box.add_theme_constant_override("separation", 8)
	chain_stack_box.custom_minimum_size = Vector2(0, 78)
	chain_stack_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 吃掉面板加高后的多余空间，让卡图标垂直居中而非全挤在顶边
	chain_stack_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(chain_stack_box)
	# 2026-11-25：响应区原是 HBox，几段长中文 Label 横排（"对手的法术「X」在链上…"
	# + "（从手牌点击 [反应]/反制…）" + "「蔑视」不可用：…"）在 PanelContainer 里按整行
	# 累加最小宽度，把 660 面板顶到接近整屏、文字溢出被裁（维护者截图"超界"）。
	# 改为 VBox 竖排 + 每行限宽自动换行，按钮另起居中行；面板不再被撑破。
	chain_resp_box = VBoxContainer.new()
	chain_resp_box.add_theme_constant_override("separation", 4)
	chain_resp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chain_resp_box.alignment = BoxContainer.ALIGNMENT_CENTER
	chain_resp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(chain_resp_box)
	# 链上连接线层（照官方客户端的 REACTION STACK 样式）：卡顶白色锚点 +
	# 虚线弧连接相邻链项 + 反制项的红色指向弧 / ✕。画在卡片之上，不吃点击。
	chain_arc_layer = Control.new()
	chain_arc_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chain_arc_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chain_arc_layer.z_index = 30
	chain_win.add_child(chain_arc_layer)
	chain_arc_layer.draw.connect(_draw_chain_arcs)


func _update_chain_window() -> void:
	if chain_win == null or sim == null:
		return
	# 对局已经结束：链窗必须收起，不能压在胜负弹窗上。
	if int(sim.winner) != -1:
		chain_win.visible = false
		return
	var active: bool = not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty()
	if not active:
		chain_win.visible = false
		return
	chain_win.visible = true
	for ch in chain_stack_box.get_children():
		chain_stack_box.remove_child(ch)
		ch.queue_free()
	# 已经结算、只等出栈的父链项（例如崔法利队长的 on-play 技能在挑选后
	# 让位给「拿走所选牌」的子链项）不再作为可响应的链上卡展示。
	var order: Array = []
	for it_o in (sim.chain_resolve_order() as Array):
		if bool((it_o as Dictionary).get("resolving", false)):
			continue
		order.append(it_o)
	chain_tiles.clear()
	_chain_ct_seqs.clear()
	# 蔑视等反制牌：不再弹文字选牌浮层，直接点链窗里的卡作为反制目标。
	var ct_pt: Dictionary = sim.pending_target
	var ct_mode: bool = _pending_mine(ct_pt) \
		and String(ct_pt.get("kind", "")) == "counter_target"
	if ct_mode:
		_chain_ct_seqs = (ct_pt.get("option_seqs", []) as Array).duplicate()
	for i in range(order.size()):
		var item: Dictionary = order[i]
		var cid := String(item.get("cid", ""))
		# 崔法利队长等：链上展示「被拿走的牌」，而不是只显示队长本人。
		var disp_cid := String(item.get("display_cid", ""))
		if disp_cid != "":
			cid = disp_cid
		var tile := VBoxContainer.new()
		tile.add_theme_constant_override("separation", 2)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 卡图标+序号整体在 stack 行内垂直居中（配合 panel 加高）
		tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tile.alignment = BoxContainer.ALIGNMENT_CENTER
		var img := TextureRect.new()
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		img.texture = _tex(cid)
		img.custom_minimum_size = Vector2(58, 64)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# 指向线用：把链窗这张卡和它对应的链项身份挂上，画弧时从这里起飞。
		img.set_meta("chain_cid", cid)
		var chain_tgt_uid := int(item.get("target_uid", -1))
		img.set_meta("chain_target_uid", chain_tgt_uid)
		tile.add_child(img)
		# 链上分叉：法术已选目标时，把目标卡面直接挂在源卡右下角，
		# 而不是等双方让过后再弹一次「选择目标」。
		if chain_tgt_uid >= 0:
			var tgt_u: Dictionary = sim.unit_by_id(chain_tgt_uid)
			var tgt_name := ""
			var tcid := ""
			if not tgt_u.is_empty():
				tcid = _unit_art_id(tgt_u)
				tgt_name = sim.unit_name(tgt_u)
			else:
				var tgt_g: Dictionary = sim.gear_by_uid(chain_tgt_uid)
				if not tgt_g.is_empty():
					tcid = String(tgt_g.get("cid", ""))
					tgt_name = sim.card_name(tcid)
			if tcid != "":
				var tpanel := Panel.new()
				# 挂在源卡右下角、略上移：旧实现把 tpanel 加进 VBox（tile），
				# 会被容器排到卡图正下方靠左，压住卡名 / TOP 角标（2026-12-08 截图）。
				# 改为 img 的子节点，position 才不会被 VBox 布局覆盖。
				tpanel.position = Vector2(30.0, 20.0)
				tpanel.size = Vector2(34.0, 38.0)
				tpanel.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tpanel.z_index = 4
				# 背景透明：只留金色描边，避免卡面与边框之间露出一圈黑底。
				tpanel.add_theme_stylebox_override("panel",
					_sb(Color(0.0, 0.0, 0.0, 0.0), C_GOLD, 1, 4))
				img.add_child(tpanel)
				var timg := TextureRect.new()
				# 保留卡面自带的黑色外框，只去掉缩略框多出来的黑边：
				# 卡面是 744×1039（0.716），缩略框是 32×36（0.889）；CENTERED 会在
				# 左右留下黑条，COVERED 铺满后只裁掉上下少量卡框，黑框本身保留。
				timg.texture = _tex(tcid)
				timg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				timg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				timg.position = Vector2(1, 1)
				timg.size = Vector2(32.0, 36.0)
				timg.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tpanel.add_child(timg)
				var branch := Line2D.new()
				branch.points = PackedVector2Array([
					Vector2(50.0, 18.0), Vector2(30.0, 20.0)])
				branch.width = 1.5
				branch.default_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.88)
				branch.z_index = 3
				img.add_child(branch)
				tile.tooltip_text = "%s → %s" % [sim.card_name(cid), tgt_name]
		var tseq := int(item.get("seq", -1))
		tile.set_meta("chain_seq", tseq)
		tile.set_meta("chain_cid", cid)
		tile.set_meta("chain_counter_target_seq",
			int(item.get("counter_target_seq", -1)) if bool(item.get("counter", false)) else -1)
		# LIFO 角标：TOP = 下一个结算；NEXT = 再下一个。
		var num_txt: String = "#%d" % (order.size() - i)
		var num_color: Color = C_MUTED
		if i == 0:
			num_txt = "#%d TOP" % order.size()
			num_color = Color(1.0, 0.88, 0.5)
		elif i == 1:
			num_txt = "NEXT"
			num_color = Color(1.0, 0.55, 0.45)
		var owner_l := _label(num_txt, 11, num_color)
		owner_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if i == 0:
			# 官方样式：TOP 用红底白字的角标，一眼看到「下一张结算的是谁」。
			owner_l.add_theme_stylebox_override("normal",
				_sb(Color(0.82, 0.16, 0.14, 0.96), Color(0, 0, 0, 0), 0, 3))
			owner_l.add_theme_color_override("font_color", Color(1, 1, 1, 0.98))
		tile.add_child(owner_l)
		# 反制选目标：只有列在 option_seqs 里的链项可点。
		if ct_mode and _chain_ct_seqs.has(tseq):
			tile.mouse_filter = Control.MOUSE_FILTER_STOP
			tile.tooltip_text = "点选这张卡作为反制目标：%s" % sim.card_name(cid)
			tile.gui_input.connect(func(ev: InputEvent) -> void:
				_on_chain_tile_click(ev, tseq))
		chain_stack_box.add_child(tile)
		chain_tiles.append(tile)
	if order.is_empty():
		chain_stack_box.add_child(_label("（结算中…）", 13, C_MUTED))
	if chain_arc_layer != null:
		chain_arc_layer.queue_redraw()
	for ch in chain_resp_box.get_children():
		chain_resp_box.remove_child(ch)
		ch.queue_free()
	var view: int = _view_side()
	if not sim.pending_counter.is_empty():
		var pc: Dictionary = sim.pending_counter
		var actor := int(pc.get("actor", 0))
		var phase := String(pc.get("phase", "closed"))
		# 热座：同一块屏由两名真人共用，优先权轮到谁都要能看到「让过/响应」，
		# 否则轮到非当前 action side 时窗口只剩「等待…」，谁也点不了（卡死）。
		if actor == view or sim.mode != "AI":
			chain_status.text = "轮到你响应" if actor == view else "轮到 %s 响应" % _side_label(actor)
			chain_status.add_theme_color_override("font_color", Color(1.0, 0.86, 0.4))
			# 蔑视等反制牌：点链窗里的卡选目标（官方 REACTION STACK 的指向交互）。
			if _pending_mine(sim.pending_target) \
					and String(sim.pending_target.get("kind", "")) == "counter_target":
				# 反制指向要足够明显：玩家曾以为「蔑视康蔑视」卡死（2026-11-21 战报）。
				chain_status.text = "请选择要反制的法术"
				chain_status.add_theme_color_override("font_color", C_GOLD)
				chain_resp_box.add_child(_chain_line(
					"反制目标选择中：点下方金色描边的链上卡牌；弹窗模式下也可在上方浮层选择。",
					15, C_TEXT))
				chain_resp_box.add_child(_btn("放弃反制",
					Callable(self, "_cancel_pending_pressed"), 140, DIALOG_BTN_H, false, "danger"))
				return
			# 正在选目标：链要等目标选定才能继续，此时「让过」按钮无效，
			# 还会盖住战场单位（距破之舞第二段点不到对手的同类问题）→ 只给提示。
			if _pending_mine(sim.pending_target) and not sim.pending_target.has("options"):
				chain_status.text = "等待你选择目标"
				chain_resp_box.add_child(_chain_line(
					"先完成目标选择：点金色描边的单位（或点「取消待决」）", 13, C_TEXT))
				return
			# 「关键时点」模式：无可响应的时点不打断，短暂提示后自动让过。
			var key_point: bool = phase == "duel_open" \
				or sim.counter_options(actor).size() + sim.duel_react_options(actor).size() > 0 \
				or sim.has_flippable_ambush(view, true)
			if AppState.reaction_points == "key" and not key_point and actor == view:
				chain_resp_box.add_child(_chain_line(
					"非关键时点：没有可用的响应 → 自动让过…", 12, C_MUTED))
				_schedule_key_auto_pass(actor)
			if phase == "duel_open":
				# 只有「战斗法术对决」让过后才进入战斗；非战斗对决让过 = 结束对决并确立控制。
				var combat_duel: bool = not sim.pending_combat_showdown.is_empty() \
					and not bool(sim.pending_combat_showdown.get("noncombat", false))
				chain_resp_box.add_child(_chain_line("是否打出 [迅捷]/[反应] 牌 / [伏击] 单位 / [灵便] 装备？（手牌点击；[伏击] 英雄点左下英雄槽）或让过%s：" % [
					"继续战斗" if combat_duel else "结束对决"], 13, C_TEXT))
				chain_resp_box.add_child(_btn("让过 · %s" % [
					"继续" if combat_duel else "结束对决"],
					Callable(self, "_counter_decline"), 0, DIALOG_BTN_H))
			else:
				var n_opts: int = sim.counter_options(actor).size() \
					+ sim.duel_react_options(actor).size()
				# 链为空但窗口还在（结算残留）：不能再取 back()，否则整段断言中断、
				# 响应行留空、窗口没有「让过」按钮——看起来就是窗口卡死（维护者截图）。
				if sim.spell_chain.is_empty():
					chain_resp_box.add_child(_chain_line("结算链已空——点「让过」继续。", 13, C_TEXT))
					chain_resp_box.add_child(_btn("让过", Callable(self, "_counter_decline"), 0, DIALOG_BTN_H))
					return
				var tail_v: Dictionary = sim.spell_chain.back() as Dictionary
				var is_trig := bool(tail_v.get("trigger", false))
				var mine_v := int(tail_v.get("side", -1)) == actor
				var noun_v := "触发技能" if is_trig else (
					"技能" if String(tail_v.get("via", "")) in ["unit_skill", "equip_ability"] else "法术")
				var cname_v = sim.card_name(String(tail_v.get("cid", "")))
				if mine_v:
					# 自己刚打出的牌/技能也在链上：说清楚「已进废牌堆但还没结算」，
					# 避免玩家以为法术直接没了（维护者反馈「怎么直接进弃牌堆了」）。
					chain_resp_box.add_child(_chain_line(
						"你的%s「%s」已上链——点「让过」继续结算：" % [noun_v, cname_v],
						13, C_TEXT))
				elif n_opts > 0:
					chain_resp_box.add_child(_chain_line("对手的%s「%s」在链上——可打出 [反应] 牌 / [伏击] 单位或反制，或让过：" % [
						noun_v, cname_v], 13, C_TEXT))
				else:
					chain_resp_box.add_child(_chain_line("对手的%s「%s」在链上——手上没有能响应的牌，可让过：" % [
						noun_v, cname_v], 13, C_TEXT))
				# 响应牌不再用选项按钮：直接从手牌点对应卡牌打出（反制/续招都走 cycle_react）。
				# 英雄槽里的 [伏击] 英雄同样可响（点左下英雄卡）。
				chain_resp_box.add_child(_chain_line("（从手牌点击 [反应]/反制牌打出；[伏击] 英雄点左下英雄槽）", 12, C_MUTED))
				# 手里有反制牌但不满足条件时，直接写出原因：
				# 「蔑视」对星落会因符能 2 > 1 不可用，「缄默术」则可用——避免康不了却不知道为什么。
				for bo in sim.counter_blocked_options(actor):
					var bo_d: Dictionary = bo
					chain_resp_box.add_child(_chain_line("「%s」不可用：%s" % [
						String(bo_d.get("name", "?")), String(bo_d.get("reason", ""))],
						11, C_MUTED))
				# 响应窗里直接给「翻开 [待命] 牌」入口：待命牌背可能被链窗盖住
				# （战场 B 下沿整个在窗内），侧栏的小「待命反打」也不显眼——
				# 就在这一行点上直接翻开（2026-11-18 维护者星落现场反馈）。
				if not replay_mode and sim.has_flippable_ambush(view, true):
					chain_resp_box.add_child(_btn("翻开 [待命] 牌",
						Callable(self, "_chain_ambush_flip"), 0, DIALOG_BTN_H, true))
				# 让过按钮通栏独占一行（w=0 → _btn 内 SIZE_EXPAND_FILL），高度 52，
				# 是这条响应链里最显眼的落点；维护者 2026-11-25 要求「通栏加高」。
				chain_resp_box.add_child(_btn("让过", Callable(self, "_counter_decline"), 0, DIALOG_BTN_H))
		else:
			chain_status.text = "等待 %s 响应…" % _side_label(actor)
			chain_status.add_theme_color_override("font_color", C_MUTED)
	else:
		var top: Dictionary = sim.spell_chain.back() as Dictionary
		if bool(top.get("resolving", false)):
			chain_status.text = "结算中：「%s」" % sim.card_name(String(top.get("cid", "")))
		else:
			chain_status.text = "链上 %d 项待结算" % sim.spell_chain.size()
		chain_status.add_theme_color_override("font_color", C_MUTED)

## 链窗卡片点击（反制指向交互）：seq → option_seqs 下标 → 结算。
func _on_chain_tile_click(ev: InputEvent, seq: int) -> void:
	if not (ev is InputEventMouseButton):
		return
	var mb := ev as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if not _pending_mine(sim.pending_target) \
			or String(sim.pending_target.get("kind", "")) != "counter_target":
		return
	var seqs: Array = sim.pending_target.get("option_seqs", [])
	var idx := seqs.find(seq)
	if idx < 0:
		hint("这张卡不在可反制范围内（只能点金色框的链项）")
		return
	var ok: bool = _net_or_resolve_target_index(int(sim.pending_target.get("side", 0)), idx)
	if not ok:
		hint("反制目标已失效（结算链已变化）")
	render()


func _chain_tile_index_of_seq(seq: int) -> int:
	for i in range(chain_tiles.size()):
		var t := chain_tiles[i] as Control
		if t != null and is_instance_valid(t) and int(t.get_meta("chain_seq", -1)) == seq:
			return i
	return -1


## 链窗连接线（官方 REACTION STACK 样式）：
##   · 每张卡顶一个白色锚点；
##   · 相邻链项用蓝色虚线弧连接（LIFO 顺序，左 → 右结算）；
##   · 反制项额外画一条红色指向弧到它要反制的卡，并在目标锚点上打 ✕；
##   · 可反制的链项画金色外框（蔑视指向交互）。
func _draw_chain_arcs() -> void:
	var layer: Control = chain_arc_layer
	if layer == null or chain_tiles.is_empty():
		return
	var inv := layer.get_global_transform().affine_inverse()
	var pts: Array = []
	var rects: Array = []
	for t_v in chain_tiles:
		var t := t_v as Control
		if t == null or not is_instance_valid(t) or t.is_queued_for_deletion():
			continue
		# 用卡图节点（tile 的第一个子节点）的矩形：外框只包卡面，不把下方文字一起框住。
		var card_node := t.get_child(0) as Control if t.get_child_count() > 0 else null
		var g: Rect2 = card_node.get_global_rect() if card_node != null else t.get_global_rect()
		var rp: Vector2 = inv * g.position
		var rs: Vector2 = g.size
		rects.append(Rect2(rp, rs))
		pts.append(rp + Vector2(rs.x * 0.5, 2.0))
	if pts.is_empty():
		return
	var blue := Color(0.40, 0.72, 1.0, 0.95)
	var red := Color(1.0, 0.32, 0.28, 0.95)
	var gold := Color(1.0, 0.82, 0.35, 0.95)
	# 可反制的链项：金色外框（点击目标一目了然）
	for i in range(chain_tiles.size()):
		var tseq := int((chain_tiles[i] as Control).get_meta("chain_seq", -1))
		if _chain_ct_seqs.has(tseq):
			var rr: Rect2 = rects[i]
			layer.draw_rect(Rect2(rr.position - Vector2(3, 3),
				rr.size + Vector2(6, 6)), gold, false, 2.5)
	# 链内指向只属于「反制牌」：蔑视等反制在链上选目标并指向它反制的那张链项。
	# 普通法术（距破之舞 / 伤害法术）不画链内弧——它们的指向由
	# _draw_target_line 从链窗那张卡画到【场上的单位】。
	# 反制目标可以跨过中间的反应牌指向更早的原始法术（红色弧 + 箭头）。
	var marks: Array = []
	for i in range(chain_tiles.size()):
		var ti := chain_tiles[i] as Control
		if ti == null or not is_instance_valid(ti):
			continue
		var tgt_seq := int(ti.get_meta("chain_counter_target_seq", -1))
		if tgt_seq < 0:
			continue
		var j := _chain_tile_index_of_seq(tgt_seq)
		if j < 0:
			continue   # 目标已结算/离链 → 不再画
		# 跨过中间卡时不能拱太高（会压住链窗标题）→ 与普通弧同一高度带。
		_draw_chain_dash(layer, pts[i], pts[j], red, 30.0)
		marks.append(j)
	# 锚点
	for p in pts:
		layer.draw_circle(p, 8.0, Color(0.97, 0.98, 1.0, 0.96))
		layer.draw_arc(p, 8.0, 0.0, TAU, 20, blue, 2.0, true)
	# 反制目标：红 ✕（表示这张被指向/无效化）
	for j in marks:
		if j < 0 or j >= pts.size():
			continue
		var tp: Vector2 = pts[j]
		layer.draw_circle(tp, 9.0, red)
		layer.draw_line(tp + Vector2(-4.0, -4.0), tp + Vector2(4.0, 4.0),
			Color(1, 1, 1, 0.98), 2.4, true)
		layer.draw_line(tp + Vector2(-4.0, 4.0), tp + Vector2(4.0, -4.0),
			Color(1, 1, 1, 0.98), 2.4, true)


## 二次贝塞尔虚线弧（每两段画一段）+ 弧中箭头。
func _draw_chain_dash(layer: Control, a: Vector2, b: Vector2, col: Color,
		arch: float) -> void:
	if a.distance_to(b) < 2.0:
		return
	var ctrl := (a + b) * 0.5 - Vector2(0.0, arch)
	var segs := 20
	var prev := a
	var arrow_p := a
	var arrow_t := 0.86
	for k in range(1, segs + 1):
		var t := float(k) / float(segs)
		var p: Vector2 = a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t)
		if k % 2 == 0:
			layer.draw_line(prev, p, col, 2.0, true)
		if t <= arrow_t:
			arrow_p = p
		prev = p
	# 箭头：靠近目标端，沿曲线切线方向指向 b
	var p2: Vector2 = a.lerp(ctrl, mini(1.0, arrow_t + 0.10)) \
		.lerp(ctrl.lerp(b, mini(1.0, arrow_t + 0.10)), mini(1.0, arrow_t + 0.10))
	var dir := (b - arrow_p).normalized()
	if dir == Vector2.ZERO:
		return
	var n := Vector2(-dir.y, dir.x)
	_layer_arrow(layer, p2, dir, n, col)


func _layer_arrow(layer: Control, tip: Vector2, dir: Vector2, n: Vector2,
		col: Color) -> void:
	layer.draw_colored_polygon(PackedVector2Array([
		tip + dir * 7.0, tip - dir * 3.0 + n * 4.5, tip - dir * 3.0 - n * 4.5]), col)


## ---------- 响应窗时点过滤（官方「保留全部反应时点 / 点击切换为关键」） ----------
func _sync_chain_filter_btn() -> void:
	if chain_filter_btn == null:
		return
	chain_filter_btn.text = "时点：关键" if AppState.reaction_points == "key" else "时点：全部"


func _toggle_reaction_points() -> void:
	AppState.reaction_points = "key" if AppState.reaction_points == "all" else "all"
	AppState.save_settings()
	_sync_chain_filter_btn()
	hint("反应时点：%s" % ("只在该响应时停下（自己的牌无事可做时自动让过）"
		if AppState.reaction_points == "key" else "每个时点都停下"))
	render()


## 关键时点的自动让过：只处理「自己上链 + 确实没有可用响应」的情况，
## 对手的牌永远留时间给玩家看。
func _schedule_key_auto_pass(actor: int) -> void:
	if key_pass_timer == null or not key_pass_timer.is_stopped():
		return
	_key_pass_actor = actor
	key_pass_timer.start()


func _on_key_pass_timeout() -> void:
	_key_pass_actor = -1
	if sim == null or replay_mode or AppState.reaction_points != "key":
		return
	var pc: Dictionary = sim.pending_counter
	if pc.is_empty():
		return
	var actor := int(pc.get("actor", -1))
	if actor != _view_side():
		return
	if String(pc.get("phase", "")) == "duel_open":
		return
	if not sim.counter_options(actor).is_empty() \
			or not sim.duel_react_options(actor).is_empty():
		return
	if sim.has_flippable_ambush(actor, true):
		return
	if sim.spell_chain.is_empty():
		return
	var tail: Dictionary = sim.spell_chain.back()
	if int(tail.get("side", -1)) != actor:
		return
	_counter_decline()
	hint("关键时点：自己的牌没有可用的响应，已自动让过")


func _sync_scrim() -> void:
	if scrim == null:
		return
	scrim.visible = info_overlay.visible or mulligan_panel.visible \
		or (win_overlay != null and win_overlay.visible) \
		or (sb_panel != null and sb_panel.visible) \
		or discard_panel.visible or peek_panel.visible or pick_panel.visible \
		or (damage_panel != null and damage_panel.visible) \
		or haste_panel.visible or (counter_panel != null and counter_panel.visible) \
		or (echo_choice_panel != null and echo_choice_panel.visible) \
		or (blade_panel != null and blade_panel.visible) \
		or (wrist_panel != null and wrist_panel.visible) \
		or (morde_panel != null and morde_panel.visible) \
		or (zhonya_panel != null and zhonya_panel.visible) \
		or (manual_pay_panel != null and manual_pay_panel.visible) \
		or (fx_panel != null and fx_panel.visible)


## ---------- 结算呈现：战斗击杀 / 炸弹击杀 / 回响 ----------

## 从引擎队列取一条结算事件弹出；已有一条在显示时不叠第二层，等玩家确认。
func _drain_fx() -> void:
	# 终局不再弹结算呈现（击杀/回响展示窗 z=200 会盖住胜负弹窗）。
	if sim == null or int(sim.winner) != -1:
		return
	# 非阻塞动画事件必须**先且随时**消费：它们描述「刚刚发生的动作」，
	# 一旦被结算窗/法术链挡住攒到确认之后，事件已经过期——
	# 屏幕上就成了「结算完，单位凭空从基地飞到战场」（维护者 2026-11-16 反馈）。
	_consume_anim_fx()
	if fx_panel == null or fx_open:
		return
	# 手牌展示不再静默吞掉：即使是 AI 的迅捷蟹让「你」展示手牌，
	# 也要弹窗让玩家确认「AI 看了你的手牌」这件事发生过（2026-11-21 反馈）。
	var ev: Dictionary = sim.fx_peek()
	if ev.is_empty():
		return
	# 人类正在操作的浮层（选牌/弃牌/看顶/额外费用）优先级最高，展示窗不能盖上去。
	var human_panel: bool = not sim.pending_target.is_empty() \
		or not sim.pending_discard.is_empty() or not sim.pending_peek.is_empty() \
		or not sim.pending_extra_cost.is_empty()
	if human_panel:
		return
	# 链/响应窗没走完时**不抢焦点**：先把链窗的「让过 / 响应 / 点链上卡」交给玩家，
	# 玩家让过后、链即将结算/已结算时再弹这张牌的大窗（含效果描述）。
	# 旧实现特批「对手打牌展示」可越过链窗立刻弹，结果 AI 打出「好东西」时
	# 大窗先盖住链窗并吃掉点击——必须点完大窗才能点链，顺序反了（维护者 2026-11-19）。
	if not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty():
		return
	sim.fx_take()
	_show_fx(ev)


## 立刻消费队首的「单位打出 / 移动 / 非致命爆炸」事件（非阻塞动画类）。
## 遇到弹窗类事件就停手（保持事件顺序），把剩下的交给 _drain_fx。
func _consume_anim_fx() -> void:
	if sim == null:
		return
	while sim.fx_pending() > 0:
		var head: Dictionary = sim.fx_peek()
		var kind := String(head.get("kind", ""))
		if kind == "unit_play" or kind == "foe_unit_play":
			sim.fx_take()
			_play_unit_play_anim(head)
		elif kind == "spell_play":
			sim.fx_take()
			_play_spell_play_anim(head)
		elif kind == "unit_move":
			sim.fx_take()
			_play_unit_move_anim(head)
		elif kind == "chain_react":
			sim.fx_take()
			_play_chain_react_anim(head)
		elif kind == "bomb_kill" and not bool(head.get("killed", false)):
			sim.fx_take()   # 非致命爆炸：只写战报，不弹窗
		else:
			break


## 兜底：隐形标记还在、但飞卡层已经没了（动画被打断 / 层被释放）→ 把卡显形。
## 没有这层保护时，一次被打断的动画会让那张卡永久 alpha=0——看起来就是
## 「这张卡虚掉了，之后再也不出现」（维护者反馈过的虚化残留）。
func _heal_stuck_fx_moving() -> void:
	if _fx_moving_uids.is_empty():
		return
	for ch in get_children():
		var c := ch as Control
		if c != null and (c.z_index == 15 or c.z_index == 40) and c.get_child_count() > 0:
			return   # 还有活跃的飞卡层，别动
	for uid in _fx_moving_uids:
		var n: Control = _find_unit_node(int(uid))
		if n != null:
			n.modulate.a = 1.0
	_fx_moving_uids.clear()


## 通用飞卡动画：卡面沿抛物线从 from 飞到 to，起飞缩小+倾斜、途中放大、落地转正。
## 之前是直线平飞（像贴着桌子滑），抽牌动画反而有缩放/旋转——这里把飞卡统一到同一品质。
## on_land 只负责「落点实体卡显形」（隐形由调用方在起飞前做），柔光由本函数统一加。
##
## 【落点检测】to 只是「起飞时的预估值」，不是最终落点。飞行途中每帧都会重新问一次
## target_provider「这张卡现在真实中心在哪」，落地时再吸附到最后一次采样上。
## 一次性采样必然不准，有两个硬原因：
##   ① render() 里刚建出来的卡还在 HBoxContainer 的 queue_sort 队列里，此刻读到的
##      position 是**排布前**的旧值 → 采样直接偏，飞行途中才被容器纠正。
##   ② 飞行 0.2~0.46s 之间，同一行单位增减会把整排重新居中，落点是**真的会动**的。
## target_provider 返回屏幕全局坐标（与 _card_visual_center 同口径）；
## 返回 Vector2.INF 表示「这一帧还没有可信落点」，沿用上一次有效采样。
func _fly_card(from: Vector2, to: Vector2, cid: String, size: Vector2,
		z: int, on_land: Callable, glow: bool = true,
		target_provider: Callable = Callable()) -> void:
	# 设置「卡牌动效」关闭：不飞，直接让落点实体卡显形。
	# on_land 必须照常调用 —— 起飞前调用方已经把落点那张真实卡设为隐形，
	# 不回调就会永久看不见（与 _heal_stuck_fx_moving 兜的是同一类事故）。
	if not AppState.fx_card_anim_on():
		if on_land.is_valid():
			on_land.call()
		return
	# from / to 入参是舞台设计坐标（飞卡层是 self 的子节点）；provider 给全局坐标，
	# 这里统一换成设计坐标再算，避免 root 被 DisplayFit 居中时整体错位。
	var has_provider := target_provider.is_valid()
	var land := to
	if has_provider:
		var first: Vector2 = target_provider.call()
		if first != Vector2.INF:
			land = _stage_local(first)
	var land_pre := land
	# GDScript 的 lambda 捕获是**值语义**：`land` 在飞行 lambda 里改了，
	# 落地 lambda 拿到的还是创建时的副本。所以可变落点必须放进单元素 Array。
	var land_box: Array = [land]
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = z
	add_child(layer)
	var card := TextureRect.new()
	card.texture = _tex(cid)
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.size = size
	card.position = from - size * 0.5
	# 中心轴：缩放与倾斜都绕卡面中心，落点诊断（position + size/2）才不会偏。
	card.pivot_offset = size * 0.5
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.modulate = Color(1, 1, 1, 1)   # 全程不透明（淡入＝维护者不要的「虚化」）
	layer.add_child(card)

	var dist := from.distance_to(land)
	var dur := clampf(0.16 + dist / 1600.0, 0.20, 0.46)
	# 起飞倾斜：往右飞就顺时针、往左飞就逆时针，落地回正。
	var tilt := clampf((land.x - from.x) * 0.035, -14.0, 14.0)
	card.rotation = deg_to_rad(tilt)
	card.scale = Vector2(0.88, 0.88)   # 起飞略小，飞近时放大到 1.0
	var p0 := from - size * 0.5
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		# 落点检测：每帧重新采样。前几帧采样到的是排版前的旧坐标也无所谓——
		# 缓动是 EASE_OUT，t 很小时「终点」对位置的权重只有 t²，肉眼看不到跳变。
		if has_provider:
			var p: Vector2 = target_provider.call()
			if p != Vector2.INF:
				land_box[0] = _stage_local(p)
		var to_now: Vector2 = land_box[0]
		var u := 1.0 - t
		var arc2 := clampf(from.distance_to(to_now) * 0.20, 16.0, 110.0)
		var c2 := Vector2(lerpf(from.x, to_now.x, 0.5),
			lerpf(from.y, to_now.y, 0.5) - arc2) - size * 0.5
		card.position = u * u * p0 + 2.0 * u * t * c2 + t * t * (to_now - size * 0.5),
		0.0, 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "rotation", 0.0, dur * 0.9) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "scale", Vector2.ONE, dur * 0.75) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# 到落点：先做最后一次采样 + 吸附，再让实体卡显形 + 落点柔光，飞卡随后 0.12s 淡出。
	tw.tween_callback(func() -> void:
		var miss := 0.0
		if has_provider:
			var last: Vector2 = target_provider.call()
			if last != Vector2.INF:
				# 吸附前量一次残差：这就是「不检测落点」时肉眼看到的错位像素数。
				var target := _stage_local(last)
				miss = (card.position + size * 0.5).distance_to(target)
				land_box[0] = target
		# 吸附：把飞卡按死在真实落点上，消掉飞行期间重排留下的残差。
		var fin: Vector2 = land_box[0]
		card.position = fin - size * 0.5
		card.rotation = 0.0
		card.scale = Vector2.ONE
		_note_land_probe(String(cid), land_pre, fin, miss)
		if glow:
			_rune_land_ring(fin, layer)
		on_land.call())
	tw.tween_property(card, "modulate:a", 0.0, 0.12)
	tw.tween_callback(layer.queue_free)


## 记录一次飞卡落点诊断（供无头回归脚本断言 / 排查「落地错位」）。
func _note_land_probe(kind: String, pre: Vector2, fin: Vector2, miss: float) -> void:
	_anim_land_probe.append({"kind": kind, "pre": pre, "final": fin,
		"drift": pre.distance_to(fin), "miss": miss})
	while _anim_land_probe.size() > ANIM_LAND_PROBE_MAX:
		_anim_land_probe.pop_front()


## 舞台设计坐标 → 屏幕全局坐标。
func _stage_global(p: Vector2) -> Vector2:
	return get_global_transform() * p


## 屏幕全局坐标 → 舞台设计坐标（飞卡 / 连线层都是 self 的子节点，用这套坐标）。
## root 被 DisplayFit 居中时两者差一个 root.position，混用会让落点整体偏移。
func _stage_local(p: Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * p


## 单位落点取样器：每帧按 uid 找「这张卡现在真实在哪」，给 _fly_card 做落点检测。
## 重绘会重建单位节点（旧节点 queue_free），所以缓存失效要重新按 uid 找。
## 注意 GDScript 的 lambda 捕获是值语义，缓存槽必须用单元素 Array 才可写。
func _unit_center_provider(uid: int) -> Callable:
	if uid < 0:
		return Callable()
	var slot: Array = [_find_unit_node(uid)]
	var last_scan: Array = [-100]   # 上次重扫的帧号（重扫限流用）
	return func() -> Vector2:
		var n: Control = null
		var cur: Variant = slot[0]
		if cur != null and is_instance_valid(cur) and not (cur as Node).is_queued_for_deletion():
			n = cur as Control
		if n == null:
			# 只在缺失时重扫，且每 3 帧最多一次：find_children 要遍历整棵 UI 树，
			# 万一这张卡真的没了（飞行途中被打死），不至于每帧扫 60 次。
			var f := Engine.get_process_frames()
			if f - int(last_scan[0]) < 3:
				return Vector2.INF
			last_scan[0] = f
			n = _find_unit_node(uid)
			slot[0] = n
		# size 还是 0 = 容器还没排版（queue_sort 在 idle 才跑），这一帧不可信。
		if n == null or n.size.x < 1.0 or n.size.y < 1.0:
			return Vector2.INF
		return _card_visual_center(n)


## 单位打出展示：卡面从该侧手牌区飞向战场落点，落点闪一圈柔光。
## 非阻塞（不冻结 AI、无确认按钮）——纯视觉，落点由 sim 事件的 col/row 给出。
## 敌我共用一套（维护者 2026-11-16：我方打出也要这效果），只是起飞点上下相反。
##
## 【落点检测】land 只是记账用的预估值，真正的落点由 _unit_center_provider(uid)
## 每帧重新采集：刚 render 完的卡还没被 HBox 排布（size 为 0 / position 是旧值），
## 飞行途中同行单位增减又会把整排重新居中——只在起飞时采一次必然错位。
func _play_unit_play_anim(ev: Dictionary) -> void:
	var cid := String(ev.get("cid", ""))
	var side := int(ev.get("side", 1))
	# 落点取「该单位实际卡面中心」：战场单位是按横幅平铺排的，用「列中心 + 行中心」
	# 会偏出近一张卡宽（维护者反馈的「打出动画位置不对」）。
	var uid := _newest_unit_uid(side, cid)
	var node: Control = _find_unit_node(uid) if uid >= 0 else null
	# 兜底落点：格子中心。uid 找不到 / 还没排版时用它起手，取样器一有值就会覆盖。
	var col := int(ev.get("col", 3))
	var row := int(ev.get("row", BF_ROW))
	var land := Vector2(BOARD_X + (float(col) + 0.5) * CELL_W,
		_row_y(row) + _row_h(row) * 0.5)
	if node != null and node.size.x >= 1.0 and node.size.y >= 1.0:
		land = _stage_local(_card_visual_center(node))
	# 落点实体卡飞行期间隐形（与移动动画同一套 _fx_moving_uids）：
	# 否则同一张卡会「先在落点出现、再被飞卡撞一次」，看着就是残影。
	var hidden_uid := -1
	if uid >= 0 and node != null:
		hidden_uid = uid
		if not _fx_moving_uids.has(uid):
			_fx_moving_uids.append(uid)
		node.modulate.a = 0.0
	# 起飞点：屏幕上方（对手）从顶部手牌扇形中轴，屏幕下方（视角方）从底部手牌面板中心。
	var from: Vector2
	if _scr_side(side) == 1:
		from = Vector2(_gcx(480.0) + 240.0, -60.0)
	else:
		from = Vector2(HAND_X + _hand_band_w() * 0.5, HAND_Y + 66.0)
	# 打出的是指示物时事件 cid 为空：按 uid 找实际单位，换成 token 卡图 id。
	var play_u: Dictionary = sim.unit_by_id(uid) if (sim != null and uid >= 0) else {}
	var fly_cid := cid
	if not play_u.is_empty():
		fly_cid = _unit_art_id(play_u)
	var on_land := func() -> void:
		# 无条件恢复（同移动动画）：残留标记也在这里清掉，避免卡永久隐形
		if hidden_uid >= 0:
			_fx_moving_uids.erase(hidden_uid)
			var landed := _find_unit_node(hidden_uid)
			if landed != null:
				landed.modulate.a = 1.0
	_fly_card(from, land, fly_cid, Vector2(UNIT_W, UNIT_H), 15, on_land,
		true, _unit_center_provider(uid))


## 法术打出展示：卡面从该侧手牌区飞向链窗（与单位打出的飞卡同品质）。
## 非阻塞纯视觉——链窗在飞卡到达前就已打开，落点固定在链窗卡图标行中心。
## 对面施法不再只有链窗图标 + 战报文字（维护者 2026-11-18：法术也要出牌特效）。
func _play_spell_play_anim(ev: Dictionary) -> void:
	var cid := String(ev.get("cid", ""))
	var side := int(ev.get("side", 1))
	var from: Vector2
	if _scr_side(side) == 1:
		from = Vector2(_gcx(480.0) + 240.0, -60.0)
	else:
		from = Vector2(HAND_X + _hand_band_w() * 0.5, HAND_Y + 66.0)
	var to := Vector2(_gcx(660.0) + 330.0, (DESIGN_H - 196.0) * 0.5 + 58.0)
	_fly_card(from, to, cid, Vector2(72, 100), 97, func() -> void: pass)


## 某侧最新进场的同名牌单位 uid（打出动画用：事件里没带 uid，落场后按最新匹配）。
## cid 为空 = 打出的是指示物（事件不带 cid），退化为「该侧最新进场的单位」。
## 没有这个退化分支时，指示物只能靠 col/row 的格子中心兜底 → 落点偏出近一张卡宽。
func _newest_unit_uid(side: int, cid: String) -> int:
	if sim == null:
		return -1
	var best := -1
	var best_any := -1
	for u in sim.units:
		if int(u.get("side", -1)) != side:
			continue
		var u_uid := int(u.get("uid", -1))
		best_any = maxi(best_any, u_uid)
		if cid != "" and String(u.get("cid", "")) != cid:
			continue
		best = maxi(best, u_uid)
	if best >= 0:
		return best
	return best_any if cid == "" else -1


## 位置 → 屏幕锚点：战场按阵营贴上/下排中心，基地带取整带中心。
func _loc_anchor(side: int, loc: String) -> Vector2:
	# 屏幕位置按「坐次」算：纯自对弈时视角方永远在下。
	var ss := _scr_side(side)
	if loc.begins_with("bf"):
		var r := _bf_zone_rect(sim.loc_bf(loc))
		var yy := r.position.y + (4.0 + UNIT_H * 0.5) if ss == 1 \
			else r.position.y + BF_H - 4.0 - UNIT_H * 0.5
		return Vector2(r.position.x + r.size.x * 0.5, yy)
	var sd := 1 if ss == 1 else 0
	if sd < base_boxes.size() and base_boxes[sd] != null:
		var b: Control = base_boxes[sd]
		return Vector2(b.position.x + b.size.x * 0.5,
			b.position.y + b.size.y * 0.5)
	return Vector2(BOARD_X + 3.0 * CELL_W, BOARD_Y + 3.0 * CELL_H)


## 单位移动动画：卡面从原位置中心滑到新位置中心，落点闪光环（非阻塞）。
## 飞行期间落点上的实体卡隐形（见 _fx_moving_uids），落地才显形——否则同一张卡
## 会在落点先出现，再被飞卡「撞」一次，看起来像两张。
func _play_unit_move_anim(ev: Dictionary) -> void:
	var cid := String(ev.get("cid", ""))
	var side := int(ev.get("side", 0))
	var uid := int(ev.get("uid", -1))
	# 设置「卡牌动效」关闭：单位直接出现在新位置（不飞、不隐形）。
	# 起飞点缓存照样清掉，避免下次移动误用陈旧坐标。
	if not AppState.fx_card_anim_on():
		if uid >= 0:
			_unit_prev_pos.erase(uid)
		return
	# 事件本身「起落点相同」= 没有位移，不能播动画（旧坐标缓存可能把它误判成远距离）。
	var ev_from := String(ev.get("from", ""))
	var ev_to := String(ev.get("to", ""))
	if ev_from != "" and ev_from == ev_to:
		if uid >= 0:
			_unit_prev_pos.erase(uid)
		return
	# 起飞点优先用「这次重绘之前那张卡的真实位置」：_loc_anchor 只给区域中心，
	# 基地带里 5 张卡并排时中心能偏出 300+px，卡会像凭空从半空飞出来。
	var from: Vector2
	if uid >= 0 and _unit_prev_pos.has(uid):
		# _unit_prev_pos 存的是屏幕全局坐标（_card_visual_center 口径），换回设计坐标。
		from = _stage_local(_unit_prev_pos[uid])
	else:
		from = _loc_anchor(side, String(ev.get("from", "")))
	var to := _loc_anchor(side, String(ev.get("to", "")))
	if from.distance_to(to) < 4.0:
		return
	if uid >= 0 and not _fx_moving_uids.has(uid):
		_fx_moving_uids.append(uid)
		# 本次重绘早于本动画创建，落点那张实体卡已经画出来了，先就地隐形。
		var landed := _find_unit_node(uid)
		if landed != null:
			landed.modulate.a = 0.0
	if uid >= 0:
		_unit_prev_pos.erase(uid)   # 起飞点用过即弃，避免下次移动误用陈旧坐标
	# 移动距离一般较短，抛物线弧度略收，短途不抛太高。
	var dist := from.distance_to(to)
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 40
	add_child(layer)
	# 移动的也可能是指示物（沙兵 / 触手等）：事件 cid 为空，按 uid 取 token 卡图。
	var move_u: Dictionary = sim.unit_by_id(uid) if (sim != null and uid >= 0) else {}
	var move_cid := cid
	if not move_u.is_empty():
		move_cid = _unit_art_id(move_u)
	var card := TextureRect.new()
	card.texture = _tex(move_cid)
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.size = Vector2(UNIT_W, UNIT_H)
	card.position = from - card.size * 0.5
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 全程不透明：淡入读起来是「卡牌虚化」，维护者明确不要那段虚影（2026-11-16）
	card.modulate = Color(1.0, 1.0, 1.0, 1.0)
	layer.add_child(card)
	# 时长按飞行距离自适应：同区短途（基地↔近处战场）不能也拖 0.34s，
	# 否则落点卡隐形的那段时间太长，看着就是「卡虚了一下」。
	var dur := clampf(0.16 + dist / 1600.0, 0.20, 0.42)
	var half := card.size * 0.5
	var p0 := from - half
	# 落点检测：和打出动画同一套。_loc_anchor 只给「区域中心」，基地带里多张卡并排
	# 时能偏出 300+px；这里改成每帧按 uid 取真实卡面中心，落地再吸附一次。
	var provider := _unit_center_provider(uid)
	var has_provider := provider.is_valid()
	var land_pre := to
	var land_box: Array = [to]
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		if has_provider:
			var p: Vector2 = provider.call()
			if p != Vector2.INF:
				land_box[0] = _stage_local(p)
		var to_now: Vector2 = land_box[0]
		var u := 1.0 - t
		var arc2 := clampf(from.distance_to(to_now) * 0.14, 10.0, 72.0)
		var c2 := Vector2(lerpf(from.x, to_now.x, 0.5),
			lerpf(from.y, to_now.y, 0.5) - arc2) - half
		card.position = u * u * p0 + 2.0 * u * t * c2 + t * t * (to_now - half),
		0.0, 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# 到落点：实体卡立刻显形，飞卡随后淡出（落地叠影只有 0.12s，比「空一段」自然）
	tw.tween_callback(func() -> void:
		var miss := 0.0
		if has_provider:
			var last: Vector2 = provider.call()
			if last != Vector2.INF:
				var target := _stage_local(last)
				miss = (card.position + half).distance_to(target)
				land_box[0] = target
		var fin: Vector2 = land_box[0]
		card.position = fin - half
		_note_land_probe(String(move_cid), land_pre, fin, miss)
		_rune_land_ring(fin, layer)
		# 无条件清标记+恢复：即使这次进来前列表里已有残留（上一条动画被打断），
		# 也要在这里把卡显形，否则会永久隐形（维护者反馈过「卡虚掉不再出现」）。
		if uid >= 0:
			_fx_moving_uids.erase(uid)
			var landed2 := _find_unit_node(uid)
			if landed2 != null:
				landed2.modulate.a = 1.0)
	tw.tween_property(card, "modulate:a", 0.0, 0.12)
	tw.tween_callback(layer.queue_free)


## 反应牌上链动画：卡面从该侧手牌区飞到结算链窗里新加入的那一张。
## 非阻塞、双方共用（AI 响应时 side=1，起飞点换到对手手牌扇区）。
func _play_chain_react_anim(ev: Dictionary) -> void:
	var cid := String(ev.get("cid", ""))
	if cid == "":
		return
	# 设置「卡牌动效」关闭：反应牌直接出现在链窗里，不飞。
	if not AppState.fx_card_anim_on():
		return
	var side := int(ev.get("side", 0))
	var from := _hand_fan_center(side)
	var to := _chain_slot_anchor()
	if from.distance_to(to) < 8.0:
		return
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 15   # 与打出动画同层；链窗(95)仍在飞卡之上
	add_child(layer)
	var card := TextureRect.new()
	card.texture = _tex(cid)
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# 收到链上小卡尺寸（链窗 tile 约 44×46），飞行途中不缩放——缩放读起来像变形
	card.size = Vector2(58.0, 64.0)
	card.position = from - card.size * 0.5
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(card)
	var dur := clampf(0.14 + from.distance_to(to) / 1800.0, 0.16, 0.32)
	var tw := create_tween()
	tw.tween_property(card, "position", to - card.size * 0.5, dur) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 0.0, 0.10)
	tw.tween_callback(layer.queue_free)


## 反应牌起飞点：底部手牌面板中心；AI 模式 side 1 = 对手手牌扇区中心。
func _hand_fan_center(side: int) -> Vector2:
	if side == 1 and sim != null and sim.mode == "AI" and sim._ai_side_of(1):
		if foe_hand_box != null and is_instance_valid(foe_hand_box):
			return foe_hand_box.get_global_rect().get_center()
		return Vector2(_gcx(480.0) + 240.0, 20.0)
	if hand_box != null and is_instance_valid(hand_box):
		return hand_box.get_global_rect().get_center()
	return Vector2(HAND_X + _hand_band_w() * 0.5, HAND_Y + 66.0)


## 反应牌落点：链窗 stack 行最右端（新 tile 追加在末尾）；还没排版时用窗中心兜底。
func _chain_slot_anchor() -> Vector2:
	var cw: Rect2 = chain_win.get_global_rect() if chain_win != null \
		and is_instance_valid(chain_win) else Rect2()
	if chain_stack_box != null and is_instance_valid(chain_stack_box):
		var sb: Rect2 = chain_stack_box.get_global_rect()
		if sb.size.x > 1.0 and sb.size.y > 1.0:
			return Vector2(sb.end.x - 22.0, sb.get_center().y)
	if cw.size.x > 1.0:
		return cw.get_center()
	if sim != null:
		return Vector2(_gcx(660.0) + 330.0, (DESIGN_H - 160.0) * 0.5 + 80.0)
	return Vector2(DESIGN_W * 0.5, DESIGN_H * 0.5)


## 选目标时的连线层：从来源单位拉到鼠标（悬停合法单位时吸附到其卡面中心）。
var target_line_layer: Control


func _build_target_line() -> void:
	target_line_layer = Control.new()
	target_line_layer.name = "TargetLine"
	target_line_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 要在链窗(z=95)之上——指向线从链窗里的卡图标起飞，低于面板会被盖住起点。
	target_line_layer.z_index = 96
	target_line_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	target_line_layer.draw.connect(_draw_target_line)
	add_child(target_line_layer)


## 包装：用当前鼠标的 global 坐标做吸附（无头测试请直接调 _nearest_target_uid）。
func _target_uid_under_mouse() -> int:
	return _nearest_target_uid(get_global_mouse_position())


## 选目标点击兜底：鼠标压在某张单位卡「卡面矩形」内（旋转卡按变换后的真实形状）
## 且该卡是当前待决的合法目标 → 直接结算并吃掉这次点击。
## 走 _input（早于 GUI 命中），因此不受任何浮层/容器 mouse_filter 误吞的影响。
func _try_target_click(pos: Vector2) -> bool:
	if replay_mode or sim == null or sim.winner != -1:
		return false
	if sim.pending_target.is_empty() or not _pending_mine(sim.pending_target):
		return false
	var pk_kind := String(sim.pending_target.get("kind", ""))
	# move_dest 是选落点；counter_target 只能在链窗/浮层里点链项结算——交给
	# resolve_target 会走 _do_target 的兜底分支「清空待决但什么都不做」，
	# 看起来就是「反制目标点了却没生效」。两种都不许按屏幕坐标猜。
	if pk_kind in ["move_dest", "counter_target"]:
		return false
	# 指向选择弹窗打开时，弹窗才是唯一输入面：点空白由 scrim 收起、点瓦片由
	# Button.pressed 结算。触屏没有 hover，下面「悬停在按钮上」的兜底在手机上靠不住，
	# 否则瓦片背后的战场单位会先被这条兜底结算（手指点在瓦片上却像点空了）。
	if target_picker_panel != null and target_picker_panel.visible:
		return false
	if target_picker_scrim != null and target_picker_scrim.visible:
		return false
	# 有真正的模态浮层时不抢点击（那些界面自己负责选）
	if _modal_blocking():
		return false
	# 鼠标正压在一个按钮上（链窗「让过」等浮在战场上的小按钮）→ 交还按钮
	var hov: Control = get_viewport().gui_get_hovered_control() if get_viewport() != null else null
	var hn: Node = hov
	while hn != null:
		if hn is BaseButton:
			return false
		hn = hn.get_parent()
	var uid := _unit_uid_at(pos)
	if uid < 0:
		return false
	var u: Dictionary = sim.unit_by_id(uid)
	if u.is_empty():
		return false
	if not _try_resolve_pending_pick(u):
		return false
	render()
	return true


## 某个屏幕坐标命中的单位 uid：取卡面矩形内「离卡心最近」的那张（叠放时选视觉最上层的那张）。
## 用卡的 global 变换做逆变换，横置卡旋转 90° 后仍是真实形状。
func _unit_uid_at(pos: Vector2) -> int:
	var best_uid := -1
	var best_d := INF
	for n in find_children("*", "Control", true, false):
		var c := n as Control
		if c == null or c.is_queued_for_deletion() or not c.has_meta("unit_uid"):
			continue
		if not c.is_visible_in_tree():
			continue
		var local: Vector2 = c.get_global_transform().affine_inverse() * pos
		if not Rect2(Vector2.ZERO, c.size).grow(4.0).has_point(local):
			continue
		var d := pos.distance_to(_card_visual_center(c))
		if d < best_d:
			best_d = d
			best_uid = int(c.get_meta("unit_uid"))
	return best_uid


## 是否有模态浮层正在占用点击（选牌 / 弃牌 / 调度 / 战报 / 菜单 / 结算窗）。
func _modal_blocking() -> bool:
	if scrim != null and scrim.visible:
		return true
	if menu_dismiss != null and menu_dismiss.visible:
		return true
	if pregame_layer != null and is_instance_valid(pregame_layer) \
			and (pregame_layer as Control).is_visible_in_tree():
		return true
	for p in [pick_panel, mulligan_panel, info_overlay, discard_panel, haste_panel,
			echo_choice_panel, blade_panel, wrist_panel, morde_panel, peek_panel, fx_panel, sb_panel,
			counter_panel, replay_bar]:
		if p != null and (p as Control).visible:
			return true
	if fx_open:
		return true
	return false


## 选目标吸附：距卡心 TARGET_SNAP_R 内取最近合法单位（卡面任意点都在半径内）。
## 全用 global 坐标（与 get_global_rect 同系），杜绝非等比缩放下 global/local 分叉。
func _nearest_target_uid(mp: Vector2) -> int:
	var best_uid := -1
	var best_d := INF
	for n in find_children("*", "Control", true, false):
		var c := n as Control
		if c == null or c.is_queued_for_deletion() or not c.has_meta("unit_uid"):
			continue
		var ctr := _card_visual_center(c)
		var d := mp.distance_to(ctr)
		if d > TARGET_SNAP_R:
			continue
		var uid := int(c.get_meta("unit_uid"))
		if not _target_ok(sim.unit_by_id(uid)):
			continue
		if d < best_d:
			best_d = d
			best_uid = uid
	return best_uid


## 细抛物线指向线（维护者：「做好指向的线条，要有抛物线，不要太粗」）。
## 从 from 微拱到 to，越靠近目标越亮；取消原来的 5px 粗黑底——细金线自带一点柔光即可。
func _aim_arc(item: CanvasItem, from: Vector2, to: Vector2, col: Color) -> void:
	var d := from.distance_to(to)
	if d < 1.0:
		return
	var lift := clampf(d * 0.16, 10.0, 76.0)   # 往上拱（屏幕 y 向下）
	var ctrl := Vector2(lerpf(from.x, to.x, 0.5), lerpf(from.y, to.y, 0.5) - lift)
	var steps := 24
	var pts := PackedVector2Array()
	var core := PackedColorArray()
	var halo := PackedColorArray()
	for k in range(steps + 1):
		var s := float(k) / float(steps)
		var u := 1.0 - s
		pts.append(u * u * from + 2.0 * u * s * ctrl + s * s * to)
		var fade := 0.22 + 0.78 * s
		var a := col.a * fade
		core.append(Color(col.r, col.g, col.b, a))
		halo.append(Color(col.r, col.g, col.b, a * 0.20))
	item.draw_polyline_colors(pts, halo, 3.2, true)
	item.draw_polyline_colors(pts, core, 1.7, true)


## 链窗里某张法术卡的图标中心（转成本地层坐标）；找不到返回 Vector2(-1,-1)。
## 指向线从「窗口里这张卡」起飞——维护者要的就是链窗内的卡指目标。
func _chain_card_center(cid: String, inv: Transform2D) -> Vector2:
	if chain_stack_box == null or not is_instance_valid(chain_stack_box):
		return Vector2(-1, -1)
	for tile in chain_stack_box.get_children():
		var t := tile as Control
		if t == null:
			continue
		for ch in t.get_children():
			var c := ch as Control
			if c != null and c.has_meta("chain_cid") \
					and String(c.get_meta("chain_cid")) == cid:
				return inv * c.get_global_rect().get_center()
	return Vector2(-1, -1)


func _draw_target_line() -> void:
	if sim == null or target_line_layer == null:
		return
	var inv := target_line_layer.get_global_transform().affine_inverse()
	var gold := Color(0.96, 0.82, 0.38, 0.86)

	# ① 链上已记录目标的项：画弧到目标，保持到结算/让过。
	#    - 单位技能（控潮者这类，aim_src_uid>=0）：从施法单位真实卡面起飞 → 目标单位，
	#      两端都落在单位上，才「连得到自己、也连得到别的单位」（维护者 2026-11-16）。
	#    - 法术（无施法单位）：仍从链窗里那张 cid 卡起飞 → 目标。
	#    - 多段目标（星落 1/2、2/2）：target_uid 只记最后一发，prechain_extra.chosen
	#      才是完整名单 —— 每个已选目标都画一条弧（2026-11-18：看不出选了谁）。
	for it_line in (sim.spell_chain as Array):
		var d: Dictionary = it_line as Dictionary
		var tuids: Array = []
		var pcx: Dictionary = (d.get("prechain_extra", {}) as Dictionary)
		if pcx.has("chosen"):
			for cv in (pcx["chosen"] as Array):
				var cu := int(cv)
				if cu >= 0 and not tuids.has(cu):
					tuids.append(cu)
		# 触发式技能用 aim_*（显示专用字段）；法术仍用顶层 target_uid。
		var tgt_line := int(d.get("aim_tgt_uid", -1))
		if tgt_line < 0:
			tgt_line = int(d.get("target_uid", -1))
		if tgt_line >= 0 and not tuids.has(tgt_line):
			tuids.append(tgt_line)
		if tuids.is_empty():
			continue
		var src_line := int(d.get("aim_src_uid", -1))
		if src_line < 0:
			src_line = int(d.get("src_uid", -1))
		var spt := Vector2(-1, -1)
		var snode := _find_unit_node(src_line)
		if snode != null:
			# 单位技能：起点=施法单位自己（连到自身）
			spt = inv * _card_visual_center(snode)
		else:
			# 法术：起点=链窗里这张卡的图标；链窗没排出来才退回基地锚点
			spt = _chain_card_center(String(d.get("cid", "")), inv)
			if spt.x < 0:
				spt = _loc_anchor(int(d.get("side", 0)), "base")
		if spt.x < 0:
			continue
		# 敌方法术的指向线用红色，让玩家一眼看到「对手在对谁施法」。
		var line_col := gold
		if int(d.get("side", -1)) != _view_side():
			line_col = Color(0.98, 0.50, 0.38, 0.95)
		for tuid_l in tuids:
			var tnode := _find_unit_node(int(tuid_l))
			if tnode == null:
				continue
			var ept: Vector2 = inv * _card_visual_center(tnode)
			_aim_arc(target_line_layer, spt, ept, line_col)
			target_line_layer.draw_circle(ept, 4.5, line_col)
		target_line_layer.draw_circle(spt, 3.5, line_col)

	# ② 正在选目标。两种起点：
	#    - 单位技能（src_uid>=0，我方操作）：从来源单位画，只画我方的。
	#    - 法术（src_uid<0，星落/训练有素）：从链窗里那张 cid 卡画；无论敌我，
	#      只要链窗里有这张卡就画——维护者要看到「对面星落」也指目标（2026-11-16）。
	if sim.pending_target.is_empty():
		return
	var pt: Dictionary = sim.pending_target
	# 选项浮层（是否发动传奇 / 展示两张选一张 / 弃牌等）不是「点场上单位」的选目标，
	# 不能画鼠标指向线——线会从链窗/手牌一路拉到鼠标，看起来像能点手牌（维护者截图）。
	if pt.has("options"):
		return
	var src := int(pt.get("src_uid", -1))
	var is_mine := _pending_mine(pt)
	var start := Vector2(-1, -1)
	# 法术（含距破之舞第二段，src_uid 存的是「上一段目标」而不是来源）：
	# 一律从链窗里的那张法术卡指向【场上的单位】，不能从单位画到单位。
	var is_spell_pt := bool(pt.get("spell", false)) or String(pt.get("kind", "")) \
		in ["buff_debuff_plus", "buff_debuff_minus", "counter_target"]
	if src >= 0 and not is_spell_pt:
		# 单位技能：只画我方，起点=来源单位
		if not is_mine:
			return
		var node := _find_unit_node(src)
		if node != null:
			start = inv * _card_visual_center(node)
	else:
		# 法术：上链前预选目标时链窗还没开 → 退回该侧手牌区中心，
		# 保证训练有素/星落等所有指向法术都有可见的指向线。
		start = _chain_card_center(String(pt.get("cid", "")), inv)
		if start.x < 0:
			start = _hand_fan_center(int(pt.get("side", _view_side())))
	if start.x < 0:
		return
	# AI 侧选目标：绝不能跟随玩家鼠标（那会像在要求玩家替对手指目标）。
	# 有高亮目标（options 型待决）就画一条红色弧到它；否则等对手选完入链后由 ① 画。
	if not is_mine:
		var ai_pick := selected_uid
		if ai_pick < 0:
			return
		var ai_node := _find_unit_node(ai_pick)
		if ai_node == null:
			return
		_aim_arc(target_line_layer, start, inv * _card_visual_center(ai_node),
			Color(0.98, 0.55, 0.42, 0.86))
		return
	# 统一用 global 鼠标坐标（与 get_global_rect / 吸附判定同系），
	# 再经 inv 转成本地层；非等比缩放下不再出现「吸附判定成功但线画偏」。
	var mp_global := get_global_mouse_position()
	var end: Vector2 = inv * mp_global
	var hover := _target_uid_under_mouse()
	if hover >= 0:
		var hn := _find_unit_node(hover)
		if hn != null:
			end = inv * _card_visual_center(hn)
	var tint := Color(0.96, 0.82, 0.38, 0.92)
	if not is_mine:
		tint = Color(0.98, 0.55, 0.42, 0.86)   # 敌方法术偏红，区分「对面的星落」
	# 多段目标已确认的发数：先画暗一些的确认弧，玩家随时看到「已选了谁」
	var chosen_now: Array = (pt.get("chosen", []) as Array)
	for cv2 in chosen_now:
		var cn := _find_unit_node(int(cv2))
		if cn == null:
			continue
		var cept: Vector2 = inv * _card_visual_center(cn)
		_aim_arc(target_line_layer, start, cept, Color(tint.r, tint.g, tint.b, 0.42))
		target_line_layer.draw_circle(cept, 3.5, Color(tint.r, tint.g, tint.b, 0.6))
	_aim_arc(target_line_layer, start, end, tint)
	target_line_layer.draw_circle(start, 4.0, gold)
	target_line_layer.draw_circle(end, 5.0, gold)
	target_line_layer.draw_circle(end, 2.5, Color(0.08, 0.10, 0.16, 0.9))


## 在棋盘上找到某单位的卡面节点（移动动画用它把落点卡临时隐形 / 恢复）。
func _find_unit_node(uid: int) -> Control:
	if uid < 0:
		return null
	for n in find_children("*", "Control", true, false):
		var c := n as Control
		if c == null or c.is_queued_for_deletion() or not c.has_meta("unit_uid"):
			continue
		if int(c.get_meta("unit_uid")) == uid:
			return c
	return null


## 单位卡的「视觉中心」：休眠（横置）的卡 rotation=90°，
## get_global_rect() 是未含旋转的矩形 → 中心落在卡角上（连线/动画端点偏移的根源）。
## 用全局变换把「本地卡心」映射到全局，旋转 / 缩放 / pivot 都正确。
func _card_visual_center(c: Control) -> Vector2:
	return c.get_global_transform() * (c.size * 0.5)


## 重绘前快照：把每个单位卡节点此刻的屏幕中心记进 _unit_prev_pos。
## 移动动画的起飞点用它——精确到「那张卡」，而不是 _loc_anchor 的区域中心。
func _capture_unit_prev_pos() -> void:
	_unit_prev_pos.clear()
	for n in find_children("*", "Control", true, false):
		var c := n as Control
		if c == null or c.is_queued_for_deletion() or not c.has_meta("unit_uid"):
			continue
		_unit_prev_pos[int(c.get_meta("unit_uid"))] = _card_visual_center(c)


# ---------- 战力变化浮字 ----------
# 展示战力（含增益/减益/光环）每次 render 都会重算。这里在重绘前后按 uid 比较，
# 只在「同一单位、上次见过、战力真的变了」时飘一个 +N/-N，给增减一个明确反馈。
# 角标本身已有绿升/红降的静态变色，浮字补的是「什么时候变、变了多少」的动态提示。

## 从快照槽取战力：兼容旧 int 快照与新 Dictionary 快照（{"might", "damage"}）。
static func _snapshot_might(v: Variant) -> int:
	if v is Dictionary:
		return int((v as Dictionary).get("might", 0))
	return int(v)


## 从快照槽取累计伤害：旧 int 快照没有该字段，返回 0。
static func _snapshot_damage(v: Variant) -> int:
	if v is Dictionary:
		return int((v as Dictionary).get("damage", 0))
	return 0


## 纯函数：给定上次战力表与当前战力表，返回发生变化的 uid → delta（含符号）。
## 规则：新单位（上次不存在）不算变化，避免开场/召唤时满屏飘字；删除的单位不处理。
## 抽成静态便于 headless 断言，不依赖 UI 节点。
static func might_deltas(prev: Dictionary, cur: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for uid in cur:
		if not prev.has(uid):
			continue
		var d := _snapshot_might(cur[uid]) - _snapshot_might(prev[uid])
		if d != 0:
			out[uid] = d
	return out


## 纯函数：三分类事件表 uid → {"delta": int, "kind": "gain"/"loss"/"spell"}。
## 战力角标只反映 eff_might_display（不含 damage，BattleSim.gd:25238），
## 所以法术伤害必须从单位 damage 字段的增量单独取，否则永远捕捉不到。
## 优先级：damage 增加 → spell（法术伤害常与减益同帧，伤害优先）；否则战力升/降 → gain/loss。
## damage 减少（回合清零）不报，避免清零时满屏飘字。
static func might_events(prev: Dictionary, cur: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for uid in cur:
		if not prev.has(uid):
			continue
		var dmg_delta: int = _snapshot_damage(cur[uid]) - _snapshot_damage(prev[uid])
		var might_delta: int = _snapshot_might(cur[uid]) - _snapshot_might(prev[uid])
		if dmg_delta > 0:
			out[uid] = {"delta": dmg_delta, "kind": "spell"}
		elif might_delta > 0:
			out[uid] = {"delta": might_delta, "kind": "gain"}
		elif might_delta < 0:
			out[uid] = {"delta": might_delta, "kind": "loss"}
	return out


## 字号公式（确定性纯函数）：40 + 30×log10(|N|)，120px 封顶。
## |N|=1→40，3→54，10→70，100→100，≥630→120。抽静态便于直接断言公式。
static func might_font_size(amount: int) -> int:
	return int(clampf(40.0 + 30.0 * log(float(maxi(absi(amount), 1))) / log(10.0), 40.0, 120.0))


## 当前战力快照（供 might_deltas / might_events 用）。
## sim.units 是扁平 Dictionary 数组（两侧混排靠 u["side"] 区分），不是按 side 分组的两层数组。
func _current_might_map() -> Dictionary:
	return SCREEN_FLOAT._current_might_map(self)
func _sync_might_change_fx() -> void:
	return SCREEN_FLOAT._sync_might_change_fx(self)
func _spawn_might_float(uid: int, delta: int, kind: String = "") -> void:
	return SCREEN_FLOAT._spawn_might_float(self, uid, delta, kind)
func _show_fx(ev: Dictionary) -> void:
	return SCREEN_FLOAT._show_fx(self, ev)
func _fx_add_card(cid: String, might: int, killed: bool, tag: String) -> void:
	return SCREEN_FLOAT._fx_add_card(self, cid, might, killed, tag)
func _fx_glow_at(bf: int) -> void:
	return SCREEN_FLOAT._fx_glow_at(self, bf)
func _hide_fx_glow() -> void:
	return SCREEN_FLOAT._hide_fx_glow(self)
func _on_fx_auto_timeout() -> void:
	return SCREEN_FLOAT._on_fx_auto_timeout(self)
func _fx_confirm() -> void:
	return SCREEN_FLOAT._fx_confirm(self)
func _fx_reset() -> void:
	return SCREEN_FLOAT._fx_reset(self)
func _refresh_counter_panel() -> void:
	return SCREEN_FLOAT._refresh_counter_panel(self)
func _counter_cast(hi: int) -> void:
	return SCREEN_FLOAT._counter_cast(self, hi)
func _counter_decline() -> void:
	return SCREEN_FLOAT._counter_decline(self)
func _after_counter(ok: bool, msg: String) -> void:
	return SCREEN_FLOAT._after_counter(self, ok, msg)
func _chain_ambush_flip() -> void:
	return SCREEN_FLOAT._chain_ambush_flip(self)
var sb_panel: PanelContainer
var sb_title: Label
var sb_main_box: VBoxContainer
var sb_side_box: VBoxContainer
var sb_main_label: Label
var sb_side_label: Label
var sb_lock_btn: Button
var sb_main: Array = []
var sb_side: Array = []
var sb_side_idx: int = 0      # 当前正在换备的玩家侧（热座双方各换一次）
var sb_order: Array = [0, 1]  # 换备顺序：热座按先手方优先
# 换备期的英雄槽：换传奇旁的同名英雄（如黄铁男 rad-020 ↔ 红铁男 rad-020a）。
var sb_hero_img: TextureRect          # 传奇旁英雄卡图（点击弹候选）
var sb_hero_name: Label
var sb_hero_pick: PanelContainer      # 英雄候选浮层
var sb_hero_pick_box: GridContainer
var sb_hero_cands: Array = []         # 当前传奇的同名英雄候选


func _build_sideboard_dialog() -> void:
	# 手机：备牌窗几乎铺满设计舞台，行更高、卡图/名字更大（原 1060×700 + 26×36 缩略图
	# 在手机上字和图都糊成一条线）。桌面保持原尺寸，不破坏回归基线。
	var mobile := DisplayFit.is_mobile()
	var pw := 1700.0 if mobile else 1060.0
	var ph := 980.0 if mobile else 700.0
	var py := 45.0 if mobile else 150.0
	var px := (DESIGN_W - pw) * 0.5 if mobile else _gcx(pw)
	sb_panel = _panel(px, py, pw, ph, C_GOLD, true)
	sb_panel.visible = false
	sb_panel.z_index = 105
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14 if mobile else 10)
	sb_panel.add_child(v)
	sb_title = _label("备牌调整", 30 if mobile else 26, C_GOLD)
	sb_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sb_title)
	v.add_child(_label("主牌与备牌自由互换（顺序不限）；「锁定」时主牌须为 39 张、备牌不超过 10 张。锁定后才发牌，互换会直接改变你的起手与牌库。", 16 if mobile else 13, C_MUTED))
	sb_meta = _label("", 18 if mobile else 14, C_GOLD)
	sb_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sb_meta)
	# 传奇旁的英雄槽：换备期可换同名英雄印刷（黄铁男 ↔ 红铁男等）。
	# 与开始页英雄区同一口径：只列 DeckStore.hero_candidates 里的同名英雄。
	var hero_row := HBoxContainer.new()
	hero_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hero_row.add_theme_constant_override("separation", 18 if mobile else 12)
	v.add_child(hero_row)
	hero_row.add_child(_label("英雄区", 18 if mobile else 14, C_GOLD))
	sb_hero_img = TextureRect.new()
	sb_hero_img.custom_minimum_size = Vector2(84, 116)
	sb_hero_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sb_hero_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sb_hero_img.mouse_filter = Control.MOUSE_FILTER_STOP
	sb_hero_img.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	sb_hero_img.tooltip_text = "点击更换英雄（传奇的同名英雄印刷）"
	sb_hero_img.gui_input.connect(_on_sb_hero_input)
	hero_row.add_child(sb_hero_img)
	sb_hero_name = _label("", 16 if mobile else 13, C_TEXT)
	hero_row.add_child(sb_hero_name)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 22 if mobile else 16)
	v.add_child(cols)
	var lv := VBoxContainer.new()
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(lv)
	sb_main_label = _label("", 20 if mobile else 16, C_TEXT)
	lv.add_child(sb_main_label)
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 手机：面板高 980，标题/提示/英雄槽/按钮约占 400，列表最小高只留 320。
	# 之前写死 700 会把整个面板撑到 ~1100 高（底部按钮被挤出 1080 舞台）。
	lscroll.custom_minimum_size = Vector2(720, 320) if mobile else Vector2(480, 440)
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(lscroll)
	sb_main_box = VBoxContainer.new()
	sb_main_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_main_box.add_theme_constant_override("separation", 10 if mobile else 6)
	lscroll.add_child(sb_main_box)
	var rv2 := VBoxContainer.new()
	rv2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(rv2)
	sb_side_label = _label("", 20 if mobile else 16, C_TEXT)
	rv2.add_child(sb_side_label)
	var rscroll := ScrollContainer.new()
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 同主牌列表：手机最小高 320，剩余高度由 EXPAND_FILL 分配，面板不再被撑破。
	rscroll.custom_minimum_size = Vector2(660, 320) if mobile else Vector2(440, 440)
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv2.add_child(rscroll)
	sb_side_box = VBoxContainer.new()
	sb_side_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_side_box.add_theme_constant_override("separation", 10 if mobile else 6)
	rscroll.add_child(sb_side_box)
	# 主牌/备牌两个长列表按「选择卡组」的滚法：细滚动条 + 行内事件放行。
	_slim_scrollbar(lscroll)
	_slim_scrollbar(rscroll)
	_allow_touch_scroll(sb_main_box)
	_allow_touch_scroll(sb_side_box)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 20 if mobile else 16)
	v.add_child(btns)
	btns.add_child(_btn("跳过备牌调整", Callable(self, "_sb_skip"), 320 if mobile else 220,
		52 if mobile else 48))
	sb_lock_btn = _btn("锁定并继续", Callable(self, "_sb_lock"), 340 if mobile else 240,
		52 if mobile else 48, true)
	btns.add_child(sb_lock_btn)
	_build_sb_hero_picker()


## 换备期英雄候选浮层：列出当前传奇的全部同名英雄（不同印刷 / 异画）。
func _build_sb_hero_picker() -> void:
	var mobile := DisplayFit.is_mobile()
	var pw := 1200.0 if mobile else 900.0
	var ph := 760.0 if mobile else 560.0
	sb_hero_pick = _panel((DESIGN_W - pw) * 0.5, (DESIGN_H - ph) * 0.5,
		pw, ph, C_GOLD, true)
	sb_hero_pick.visible = false
	sb_hero_pick.z_index = 110
	# _panel() 内部已经 add_child 到本节点，不能再加一次（否则报 already has a parent）。
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	sb_hero_pick.add_child(v)
	var ttl := _label("更换英雄 · 传奇的同名英雄", 26 if mobile else 20, C_GOLD)
	ttl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(ttl)
	var sub := _label("英雄区是独立 1 张专用位，只能更换卡组内和备牌内的同名英雄；不占 39 张主牌。点卡图即换。", 16 if mobile else 13, C_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(pw - 60, ph - 180)
	v.add_child(sc)
	sb_hero_pick_box = GridContainer.new()
	sb_hero_pick_box.columns = 4 if mobile else 3
	sb_hero_pick_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_hero_pick_box.add_theme_constant_override("h_separation", 14)
	sb_hero_pick_box.add_theme_constant_override("v_separation", 14)
	sc.add_child(sb_hero_pick_box)
	_slim_scrollbar(sc)
	_allow_touch_scroll(sb_hero_pick_box)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(btns)
	btns.add_child(_btn("返回换备", Callable(self, "_close_sb_hero_picker"),
		200 if mobile else 150, 48 if mobile else 40))


func _on_sb_hero_input(ev: InputEvent) -> void:
	# 手机：触屏按下直接响应（emulate_mouse_from_touch 下再来的模拟鼠标事件由
	# DEVICE_ID_EMULATION 过滤，避免一次点击开两次浮层）。桌面走鼠标左键。
	if ev is InputEventScreenTouch:
		var t := ev as InputEventScreenTouch
		if t.pressed:
			_open_sb_hero_picker()
			accept_event()
		return
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and (ev as InputEventMouseButton).get_device() != InputEvent.DEVICE_ID_EMULATION:
		_open_sb_hero_picker()
		accept_event()


func _open_sb_hero_picker() -> void:
	if sim == null or sb_hero_pick == null:
		return
	var lid := String(AppState.legend_id)
	# 只列「卡组 + 备牌里实际存在」的同名英雄（当前英雄区那张永远保留），
	# 不再把卡池里所有同名印刷都当成可换对象。
	var all_cands := DeckStore.hero_candidates(bundle, lid)
	var legal := {}
	for cid_v in sb_main:
		legal[String(cid_v)] = true
	for cid_v in sb_side:
		legal[String(cid_v)] = true
	var cur_hid := String(sim.hero_for_side(0).get("id", ""))
	if cur_hid != "":
		legal[cur_hid] = true
	sb_hero_cands = []
	for cd_v in all_cands:
		var cd0: Dictionary = cd_v
		if legal.has(String(cd0.get("id", ""))):
			sb_hero_cands.append(cd0)
	for ch in sb_hero_pick_box.get_children():
		sb_hero_pick_box.remove_child(ch)
		ch.queue_free()
	if all_cands.is_empty():
		sb_hero_pick_box.add_child(_label("该传奇没有同名英雄候选。", 16, C_VERMILION))
	elif sb_hero_cands.is_empty():
		sb_hero_pick_box.add_child(_label("卡组与备牌里没有可更换的同名英雄。", 16, C_VERMILION))
	else:
		for ci in range(sb_hero_cands.size()):
			var cd: Dictionary = sb_hero_cands[ci]
			sb_hero_pick_box.add_child(_make_sb_hero_card(cd, ci))
	sb_hero_pick.visible = true
	sb_panel.visible = false
	_sync_scrim()


func _make_sb_hero_card(cd: Dictionary, idx: int) -> Control:
	var cid := String(cd.get("id", ""))
	var cur := cid == String(AppState.hero_id)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var b := _btn("选用", Callable(self, "_pick_sb_hero").bind(idx),
		110, 44, cur)
	b.disabled = cur
	box.add_child(b)
	var img := TextureRect.new()
	img.texture = _tex(cid)
	img.custom_minimum_size = Vector2(120, 168)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(img)
	var nm := _label(String(cd.get("name_full", cd.get("name", cid))),
		15, C_GOLD if cur else C_TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(nm)
	var setnm := String(cd.get("set_name", cd.get("set", "")))
	if setnm != "":
		var sl := _label(setnm, 12, C_MUTED)
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(sl)
	return box


func _pick_sb_hero(idx: int) -> void:
	if idx < 0 or idx >= sb_hero_cands.size():
		return
	var cd: Dictionary = sb_hero_cands[idx]
	var cid := String(cd.get("id", ""))
	if cid == "":
		return
	# 同步三处：AppState（开始页/存档口径）、sim 的英雄槽（本局实战）、
	# replay_selector（复盘重建同一英雄）。英雄卡数据用 full_card 口径。
	AppState.hero_id = cid
	replay_selector["hero_id"] = cid
	if sim != null:
		var hcard := DeckStore.full_card_by_id(bundle, cid)
		if hcard.is_empty():
			hcard = cd.duplicate(true)
		sim.hero_side[0] = hcard
		if not sim.cards.has(cid):
			sim.cards[cid] = hcard
	hint("英雄已换成「%s」（%s）" % [String(cd.get("name", cid)), cid])
	_close_sb_hero_picker()
	_refresh_sb_hero_slot()


func _close_sb_hero_picker() -> void:
	if sb_hero_pick != null:
		sb_hero_pick.visible = false
	if sb_panel != null:
		sb_panel.visible = true
	_sync_scrim()


func _refresh_sb_hero_slot() -> void:
	if sb_hero_img == null or sim == null:
		return
	var hs: Dictionary = sim.hero_for_side(0)
	var hid := String(hs.get("id", ""))
	if hid != "" and sim.cards.has(hid):
		sb_hero_img.texture = _tex(hid)
		sb_hero_name.text = String(hs.get("name", hid))
	else:
		sb_hero_img.texture = null
		sb_hero_name.text = "无英雄"


## 备牌/调度窗口的公共提示：先后手 + 对手卡组/传奇。
## swap_side = 当前正在换备的玩家侧；热座换后手方时以玩家 2 的视角显示先后手。
func _turn_meta_text(swap_side: int = -1) -> String:
	var fs_side := int(sim.first_side) if sim != null else 0
	var me_side := 0 if swap_side < 0 else swap_side
	var me_first := fs_side == me_side
	var opp_leg := ""
	var opp_name := ""
	if me_side == 1:
		opp_leg = String((sim.legend as Dictionary).get("name", "")) if sim != null else ""
		opp_name = String(AppState.deck_name)
	else:
		opp_leg = String(AppState.opp_legend)
		opp_name = String(AppState.opp_deck_name)
	if opp_leg == "":
		opp_leg = "（卡池预构筑）"
	var opp_txt := opp_leg
	if opp_name != "":
		opp_txt = "「%s」（%s）" % [opp_name, opp_leg]
	return "先手：%s    ·    对手：%s" % ["你" if me_first else "对手", opp_txt]


func _maybe_sideboard_then_mulligan() -> void:
	armed_bf = -1
	sb_side_idx = 0
	# 已经发过牌 = 备牌期早已过去（重连 / 中途续局），绝不能再弹换备窗。
	if sim != null and bool(sim.hand_dealt):
		if _net_active():
			sb_panel.visible = false
			_net_sync_modal_from_state()
		return
	# 全局备牌：AI 模式先由你换备（AI 侧在引擎构造时自动换）；
	# 热座则双方各换一次，先手方先换，换完再换后手方。
	var first_side := int(sim.first_side) if sim != null else 0
	# 联机：双方各换自己那一侧（房主 0 / 客机 1），都锁定后由房主发牌进调度。
	# 客机侧改的是房主手里的真状态，所以锁定后要把主牌列表作为意图发过去。
	if _net_active():
		var my := _net_local_side()
		_net_sb_done = [false, false]
		sb_order = [my]
		if _show_sideboard_for(my):
			return
		# 本侧没有备牌 → 直接算完成（客机还要通知房主一声，否则房主一直等）。
		_net_sb_submit(my, [], true)
		return
	elif sim != null and sim.mode == "hotseat":
		sb_order = [first_side, 1 - first_side]
	else:
		sb_order = [0, 1]
	for s in sb_order:
		if _show_sideboard_for(int(s)):
			return
	_show_mulligan()


## 当前侧处理完后，按下一位换备；没有下一位时返回 false 进入调度。
func _sb_advance_from(s: int) -> bool:
	var i := sb_order.find(s)
	if i >= 0 and i + 1 < sb_order.size():
		return _show_sideboard_for(int(sb_order[i + 1]))
	return false


## 为某一侧弹出换备窗；该侧没有备牌 / 不是人类侧时返回 false。
func _show_sideboard_for(s: int) -> bool:
	if sim == null:
		return false
	var deck: Array = []
	var side: Array = []
	if s == 0:
		deck = AppState.deck.duplicate()
		side = AppState.sideboard.duplicate()
		if deck.is_empty():
			deck = sim.custom_player_deck.duplicate()
		if side.is_empty():
			side = sim.custom_player_sideboard.duplicate()
	elif sim.mode == "hotseat":
		# 热座第二名玩家：只有开始页为他选了带备牌的卡组才弹。
		deck = sim.custom_opp_deck.duplicate()
		side = sim.custom_opp_sideboard.duplicate()
	if deck.is_empty():
		return false
	# 自对弈：两边都要过一遍换备窗（没有备牌也弹，可看主牌、直接跳过）；
	# AI 模式没有对手备牌时仍按原逻辑跳过。
	if side.is_empty() and sim.mode != "hotseat":
		return false
	sb_side_idx = s
	sb_main = deck
	sb_side = side
	if sb_title != null:
		sb_title.text = "备牌调整" if sim.mode != "hotseat" \
			else ("备牌调整 · 玩家 %d" % (s + 1))
	if sb_meta != null:
		sb_meta.text = _turn_meta_text(s)
	_sb_refresh()
	_refresh_sb_hero_slot()
	mulligan_panel.visible = false
	sb_panel.visible = true
	_sync_scrim()
	if sb_side.is_empty() and sim.mode == "hotseat":
		hint("玩家 %d 没有备牌（0/10）：可直接「跳过备牌调整」，或先看主牌再锁定。" % (s + 1))
	else:
		hint("备牌调整：主牌与备牌自由互换，锁定后按互换后的牌库发牌")
	return true


func _sb_agg(arr: Array) -> Array:
	var counts := {}
	var order: Array = []
	for cid in arr:
		var id := String(cid)
		if not counts.has(id):
			counts[id] = 0
			order.append(id)
		counts[id] = int(counts[id]) + 1
	var out: Array = []
	for id in order:
		out.append({"id": id, "n": int(counts[id])})
	return out


func _sb_row(e: Dictionary, is_main: bool) -> Control:
	var cid := String(e["id"])
	var mobile := DisplayFit.is_mobile()
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _sb(Color(0.06, 0.10, 0.17, 0.85), C_EDGE, 1, 8))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16 if mobile else 10)
	row.add_child(h)
	var cnt := _label("x%d" % int(e["n"]), 22 if mobile else 15, C_GOLD)
	cnt.custom_minimum_size = Vector2(70 if mobile else 44, 0)
	h.add_child(cnt)
	var img := TextureRect.new()
	img.texture = _tex(cid)
	# 手机行更「疏」：缩略图放到 84×118，名字 24px（经 ui_font 后约 29）。
	img.custom_minimum_size = Vector2(84, 118) if mobile else Vector2(26, 36)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(img)
	var nm := _label(sim.card_name(cid), 24 if mobile else 15, C_TEXT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(nm)
	if is_main:
		h.add_child(_btn("→", Callable(self, "_sb_move_main").bind(cid),
			68 if mobile else 44, 64 if mobile else 40))
	else:
		h.add_child(_btn("←", Callable(self, "_sb_move_side").bind(cid),
			68 if mobile else 44, 64 if mobile else 40))
	return row


func _sb_refresh() -> void:
	sb_main_label.text = "主牌 %d/39" % sb_main.size()
	sb_main_label.add_theme_color_override("font_color",
		C_TEXT if sb_main.size() == 39 else C_VERMILION)
	sb_side_label.text = "备牌 %d/10" % sb_side.size()
	sb_side_label.add_theme_color_override("font_color",
		C_TEXT if sb_side.size() <= 10 else C_VERMILION)
	# 互换过程中主牌/备牌都可能暂时越界（先主→备再备→主），只禁用锁定，不拦操作。
	sb_lock_btn.disabled = sb_main.size() != 39 or sb_side.size() > 10
	for ch in sb_main_box.get_children():
		sb_main_box.remove_child(ch)
		ch.queue_free()
	for e in _sb_agg(sb_main):
		sb_main_box.add_child(_sb_row(e, true))
	for ch in sb_side_box.get_children():
		sb_side_box.remove_child(ch)
		ch.queue_free()
	for e in _sb_agg(sb_side):
		sb_side_box.add_child(_sb_row(e, false))
	# 行是重建出来的（新控件默认 STOP），每次刷新都要重新放行触摸/滚轮。
	_allow_touch_scroll(sb_main_box)
	_allow_touch_scroll(sb_side_box)


func _sb_move_main(cid: String) -> void:
	# 不拦「主→备」的中间态：备牌满了也能先换出，再「备→主」换回一张，
	# 否则必须反着操作（先备→主把主牌挤到 40）才能完成一次互换。
	var idx := sb_main.find(cid)
	if idx < 0:
		return
	sb_main.remove_at(idx)
	sb_side.append(cid)
	_sb_refresh()


func _sb_move_side(cid: String) -> void:
	var idx := sb_side.find(cid)
	if idx < 0:
		return
	sb_side.remove_at(idx)
	sb_main.append(cid)
	_sb_refresh()


func _sb_skip() -> void:
	sb_panel.visible = false
	# 联机：跳过 = 不改牌，但仍要通知房主「我这侧备牌处理完了」。
	if _net_active():
		hint("已跳过备牌调整。")
		_net_sb_submit(sb_side_idx, sb_main, true)
		return
	# 自对弈：一方跳过 → 直接把窗口交给另一方；AI 模式直接进入调度。
	var s := sb_side_idx
	if _sb_advance_from(s):
		hint("玩家 %d 已跳过，请玩家 %d 调整备牌。" % [s + 1, int(sb_side_idx) + 1])
		return
	_show_mulligan()


func _sb_lock() -> void:
	if sb_main.size() != 39:
		hint("主牌必须为 39 张才能锁定（当前 %d）" % sb_main.size())
		return
	if sb_side.size() > 10:
		hint("备牌最多 10 张才能锁定（当前 %d），请先把多出的牌换回主牌" % sb_side.size())
		return
	# 同名卡主牌内 ≤3 张
	var counts := {}
	for cid in sb_main:
		counts[String(cid)] = int(counts.get(String(cid), 0)) + 1
	for k in counts:
		if int(counts[k]) > 3:
			hint("「%s」在主牌中有 %d 张（上限 3）" % [sim.card_name(String(k)), int(counts[k])])
			return
	# 已经发过牌（异常路径）就把起手那几张从抽牌堆里扣掉，再整堆重洗；
	# 正常路径此时还没发牌，直接整堆重建即可。
	var s := sb_side_idx
	var hand_ids := {}
	for c in (sim.ps[s]["hand"] as Array):
		hand_ids[String(c)] = true
	var pile: Array = []
	for cid in sb_main:
		var id := String(cid)
		if hand_ids.has(id):
			hand_ids.erase(id)
			continue
		pile.append(id)
	sim.set_side_deck(s, pile)
	sb_panel.visible = false
	hint("备牌调整已锁定（主牌 39 张），起手从互换后的牌库抽取。")
	# 联机：客机改的是本地显示壳，真状态在房主手里 → 把最终主牌列表发过去。
	if _net_active():
		_net_sb_submit(s, sb_main, false)
		return
	if _sb_advance_from(s):
		hint("玩家 %d 已锁定，请玩家 %d 调整备牌。" % [s + 1, 1 - s + 1])
		return
	_show_mulligan()


## side < 0 = 自动决定：自对弈按「先手方 → 后手方」各调一次，AI 模式恒为玩家侧。
func _show_mulligan(side: int = -1) -> void:
	if sim.phase != "MULLIGAN":
		mulligan_panel.visible = false
		return
	var my := side
	if my < 0:
		if _net_active():
			# 联机：每端只管自己那一侧，房主绝不替客机调度（客机等快照自己弹）。
			my = _net_local_side()
		elif sim.mode == "hotseat":
			var fs := int(sim.first_side)
			my = fs if not bool(sim.mulligan_done[fs]) else 1 - fs
		else:
			my = _view_side()
	mulligan_side = my
	# 发牌的唯一出口：任何入口（跳过备牌 / 锁定备牌 / 重开 / 测试脚本）
	# 走到调度这一步时，起手必然是从当前抽牌堆抽出的。
	if mulligan_meta != null:
		mulligan_meta.text = _turn_meta_text(my) if sim.mode == "hotseat" \
			else _turn_meta_text()
	var fresh: bool = not bool(sim.hand_dealt)
	sim.deal_opening()
	if fresh:
		render()      # 手牌区跟着起手一起长出来，别让玩家在调度时看见空手牌栏
	mulligan_picked.clear()
	for ch in mulligan_box.get_children():
		mulligan_box.remove_child(ch)
		ch.queue_free()
	var hand: Array = sim.ps[my]["hand"]
	for i in range(hand.size()):
		mulligan_box.add_child(_make_hand_card(String(hand[i]), i, false, Callable(), true))
	if mulligan_hint != null:
		mulligan_hint.text = ("玩家 %d 调度：点选不想留的牌（最多 2 张），放回主牌堆底部后抽等量新牌。每局只调度一次。" % (my + 1)) if sim.mode == "hotseat" \
			else "点选不想留的牌（最多 2 张），放回主牌堆底部后抽等量新牌。每局只调度一次。"
	_refresh_mulligan_style()
	mulligan_panel.visible = true
	_sync_scrim()
	if sim.mode == "hotseat":
		hint("玩家 %d 调度：点选最多 2 张换掉，或直接开局" % (my + 1))
	else:
		hint("开局调度：点选最多 2 张换掉，或直接开局")


func _refresh_mulligan_style() -> void:
	var i := 0
	for ch in mulligan_box.get_children():
		var b: Button = ch
		var on: bool = mulligan_picked.has(i)
		b.add_theme_stylebox_override("normal",
			_sb(Color(0.24, 0.20, 0.08, 0.9), C_GOLD, 2) if on else _sb(Color(0, 0, 0, 0), C_EDGE, 1))
		b.modulate = Color(1.0, 0.92, 0.62) if on else Color.WHITE
		i += 1
	mulligan_hint.text = "已选 %d / 2 张。点选不想留的牌，放回主牌堆底部后抽等量新牌。" % mulligan_picked.size()


func _on_mulligan_card(idx: int) -> void:
	if mulligan_picked.has(idx):
		mulligan_picked.erase(idx)
	elif mulligan_picked.size() < 2:
		mulligan_picked[idx] = true
	_refresh_mulligan_style()


func _finish_mulligan(swap: bool) -> void:
	sim.deal_opening()      # 兜底：直接调本函数（测试/脚本）时也不能带着空手牌开局
	var idx: Array = []
	if swap:
		for k in mulligan_picked.keys():
			idx.append(int(k))
	# 联机：双方各自调度，谁都不能替对方决定，也不能替对方收口；
	# 两侧都确认后由房主调 finish_mulligan 推进阶段。
	if _net_active():
		var my := _net_local_side()
		mulligan_panel.visible = false
		_sync_scrim()
		if _net_intent("mulligan", [my, idx]):
			# 客机：确认后由房主收口。盖一层明显的「等待房主」，别让人以为卡住了。
			_net_show_wait_layer("调度已确认 ✓\n等待房主推进对局…")
			hint("调度已确认 · 等待房主推进对局")
			return
		# 房主：先落本侧调度，再立刻回推——否则客机一直收不到「房主已完成」，
		# 调度窗永远不弹，双方互相等死。
		sim.mulligan(my, idx)
		render()
		_after_turn()
		if _net_finish_mulligan_if_ready():
			_net_clear_wait_layer()
			hint("对局开始")
		else:
			hint("调度已确认 · 等待对方调度…")
			_net_push_now()
		return
	# 自对弈：两人各调一次——当前玩家确认后，直接把调度窗交给另一方；
	# 两边都确认后才真正开局（与备战牌「一人换完直接切到另一人」同一套流程）。
	if sim.mode == "hotseat":
		var my := mulligan_side
		sim.mulligan(my, idx)
		mulligan_panel.visible = false
		_sync_scrim()
		var other := 1 - my
		if not bool(sim.mulligan_done[other]):
			_show_mulligan(other)
			return
		sim.finish_mulligan()
		render()
		_after_turn()
		return
	sim.mulligan(0, idx)
	sim.auto_mulligan(1)
	sim.finish_mulligan()
	mulligan_panel.visible = false
	render()
	_sync_scrim()
	_after_turn()


## 房主：两侧调度都确认后收口（推进到 MAIN）。返回 true = 已收口。
func _net_finish_mulligan_if_ready() -> bool:
	if not _net_host() or sim == null:
		return false
	if String(sim.phase) != "MULLIGAN":
		return false
	if not (bool(sim.mulligan_done[0]) and bool(sim.mulligan_done[1])):
		return false
	sim.finish_mulligan()
	render()
	_after_turn()
	_net_push_now()
	return true


func _confirm_mulligan() -> void:
	_finish_mulligan(true)


func _skip_mulligan() -> void:
	_finish_mulligan(false)


# ---------- 弃牌浮层（on-play 弃牌效果） ----------

func _show_discard(side: int, count: int) -> void:
	discard_picked.clear()
	discard_side = side
	discard_count = count
	discard_pending = true
	for ch in discard_box.get_children():
		discard_box.remove_child(ch)
		ch.queue_free()
	var hand: Array = sim.ps[side]["hand"]
	# 手牌多时按面板可用宽度等比缩小：固定 176 宽会在 6+ 张时溢出面板/屏幕，
	# 被裁掉的牌点不到，玩家只能点「确认」→ 从手牌头部自动补齐，弃错牌。
	var n := hand.size()
	var cw := 176.0
	var chh := 242.0
	if n > 1:
		cw = minf(176.0, (1012.0 - 14.0 * float(n - 1)) / float(n))
		chh = 242.0 * (cw / 176.0)
	for i in range(n):
		# cb 必须 bind(i)：pressed 信号不带参数，而 _on_discard_card(idx) 收 1 个参数，
		# 不 bind 会在点击时报 "Method expected 1 argument(s), but called with 0"。
		var b := _make_hand_card(String(hand[i]), i, false,
			Callable(self, "_on_discard_card").bind(i), true)
		b.custom_minimum_size = Vector2(cw, chh)
		discard_box.add_child(b)
	discard_hint.text = "需弃置 %d 张手牌。点选要弃的牌（最多 %d 张）；选不足时剩余部分自动从手牌头部补齐。" % [count, count]
	_discard_style()
	discard_panel.visible = true
	_sync_scrim()
	hint("弃牌：选择 %d 张手牌弃置" % count)


func _on_discard_card(idx: int) -> void:
	if not discard_pending:
		return
	if discard_picked.has(idx):
		discard_picked.erase(idx)
	elif discard_picked.size() < discard_count:
		discard_picked[idx] = true
	_discard_style()


func _discard_style() -> void:
	var i := 0
	for ch in discard_box.get_children():
		var b: Button = ch
		var on: bool = discard_picked.has(i)
		b.add_theme_stylebox_override("normal",
			_sb(Color(0.24, 0.20, 0.08, 0.9), C_GOLD, 2) if on else _sb(Color(0, 0, 0, 0), C_EDGE, 1))
		b.modulate = Color(1.0, 0.92, 0.62) if on else Color.WHITE
		i += 1
	discard_hint.text = "已选 %d / %d 张。" % [discard_picked.size(), discard_count]


func _confirm_discard() -> void:
	if not discard_pending:
		return
	var idx: Array = []
	for k in discard_picked.keys():
		idx.append(int(k))
	if _net_intent("resolve_discard", [discard_side, idx]):
		_discard_done()
		render()
		return
	sim.resolve_discard(discard_side, idx)
	_discard_done()


func _cancel_discard() -> void:
	if not discard_pending:
		return
	if _net_intent("resolve_discard", [discard_side, []]):
		_discard_done()
		render()
		return
	sim.resolve_discard(discard_side, [])
	_discard_done()


func _discard_done() -> void:
	discard_panel.visible = false
	discard_pending = false
	_sync_scrim()
	# 嚼火者被弃到 → 改打出选择：高亮部署带
	if _pending_mine(sim.pending_alt_play):
		var s := int(sim.pending_alt_play["side"])
		reach.clear()
		reach_attack.clear()
		var drow: int = sim.DEPLOY[s]
		for c in range(sim.W):
			if c != sim.RIFT:
				reach["%d_%d" % [c, drow]] = true
		hint("「%s」被弃置：点我方基地或可增援战场 → 支付 [C] 改为打出；或点「取消待决」放弃" % sim.card_name(String(sim.pending_alt_play["cid"])))
	render()
	_after_turn()


# ---------- 联机（房主权威 + 意图转发 + 快照回推） ----------
#
# 房主侧：跑唯一一份真实 BattleSim（mode=hotseat，双方 side 都可被操作）。
#         客机发来的意图在本地执行，然后由 sim.changed 触发快照回推。
# 客机侧：sim 只是「显示壳」，本地不结算；每次点击发意图，等快照回来再渲染。
# 这样两端永远不分叉（不依赖 RNG 同步/确定性重放），也天然支持断线重连（补一份快照即可）。

## 规则表在 NetRules.gd，房主与专用服务器共用同一份。
const NetRules := preload("res://scripts/NetRules.gd")
const NET_INTENT_WHITELIST := NetRules.INTENT_WHITELIST
const NET_SIDE_ARG := NetRules.SIDE_ARG

var _net_linked := false          ## 是否已挂上网络回调（只挂一次）
var _net_owned := false           ## 本 BattleScreen 是否是这场联机会话的持有者
var _net_booted := false          ## 客机的显示壳是否已建好
var _net_dirty := false           ## 房主：状态已变、待回推
var _net_push_queued := false     ## 房主：本帧已排过一次回推，去抖用
var _net_last_push_ms := 0
var _net_winner_shown := false
var _net_wait_layer: Control = null
var _net_lobby_layer: Control = null   ## 专用服务器：开打前的准备大厅
var _net_lobby_title: Label = null
var _net_lobby_status: Label = null
var _net_lobby_ready_btn: Button = null
var _net_lobby_room: Dictionary = {}
var _net_ready_sent := false
var _net_auto_ready := false          ## 无头探针：进场景即自动准备
var _net_rematch_asked := false
var _net_sb_done := [false, false]   ## 联机备牌：两侧是否都已处理完
var _net_retry_bar: Control = null   ## 客机断线后的重连条
var _net_retry_label: Label = null
var _net_retry_btn: Button = null
var _net_retry_at_ms := 0            ## 下一次自动重连的时间点
var _net_server_full := false        ## 服务器满员：停止自动重连，直接回开始页
var _net_retry_count := 0
var _net_was_connected := false

## 联机单例引用：不用全局 autoload 标识符，而是运行时按 /root 路径取。
## 原因：`godot --script` 模式下 autoload 的全局名不会注册进 GDScript 编译期作用域，
## 直接用 `NetMatch.xxx` 会让本脚本在测试脚本里编译失败。运行时取节点两种模式都安全。
var _netm: Node = null

func _netm_ref() -> Node:
	if _netm != null and is_instance_valid(_netm):
		return _netm
	_netm = get_node_or_null("/root/NetMatch")
	return _netm


func _net_active() -> bool:
	var m := _netm_ref()
	return m != null and bool(m.is_active())


func _net_client() -> bool:
	var m := _netm_ref()
	return m != null and bool(m.is_client())


func _net_host() -> bool:
	var m := _netm_ref()
	return m != null and bool(m.is_host())


func _net_is_dedicated() -> bool:
	var m := _netm_ref()
	return m != null and bool(m.dedicated)


func _net_local_side() -> int:
	var m := _netm_ref()
	return int(m.my_side) if m != null else 0


func _net_connected() -> bool:
	var m := _netm_ref()
	return m != null and bool(m.connected)


## 客机：选目标 / 选候选一律转发给房主（本地不结算）。
## 返回 true 表示「已处理」——客机不预判成败，等快照回来自然纠正。
func _net_or_resolve_target(side: int, uid: int) -> bool:
	if _net_client():
		_net_intent("resolve_target", [side, uid])
		return true
	return bool(sim.call("resolve_target", side, uid))


func _net_or_resolve_target_index(side: int, idx: int) -> bool:
	if _net_client():
		_net_intent("resolve_target_index", [side, idx])
		return true
	return bool(sim.call("resolve_target_index", side, idx))


## 客机侧：把一次改状态的操作转成意图发给房主。
## 返回 true = 已被拦下，调用方必须立刻 return、不要本地执行 sim。
func _net_intent(method: String, args: Array) -> bool:
	if not _net_client():
		return false
	if not _net_connected():
		hint("还没连上房主，操作无效")
		return true
	if not NET_INTENT_WHITELIST.has(method) and method != "__move":
		push_warning("联机意图不在白名单：%s" % method)
		return true
	var m := _netm_ref()
	if m == null:
		return true
	m.send_intent(method, args)
	# 不做乐观更新：直接等房主回推快照（局域网延迟通常是个位数毫秒）。
	return true


## 客机发意图；非客机（或已发出意图）直接本地执行。支付回调 / 多步待决复用。
## 与 _net_intent 的返回值口径一致：true = 已按意图处理，调用方不要再碰 sim。
func _net_or_call(method: String, args: Array) -> void:
	if _net_intent(method, args):
		return
	sim.callv(method, args)


## 房主/客机共用：挂网络回调。
func _net_setup_host() -> void:
	if _net_linked or not _net_host():
		return
	var m := _netm_ref()
	if m == null:
		return
	_net_linked = true
	_net_owned = true
	m.peer_joined.connect(_net_on_peer_joined)
	m.peer_left.connect(_net_on_peer_left)
	m.intent_received.connect(_net_on_intent)
	if not m.report_requested.is_connected(_net_on_report_requested):
		m.report_requested.connect(_net_on_report_requested)
	if sim != null and not sim.changed.is_connected(_net_mark_dirty):
		sim.changed.connect(_net_mark_dirty)
	hint("联机房间：对方未连接时先等你本地操作，连上后自动同步")
	if _net_connected():
		_net_on_peer_joined()


func _net_setup_client() -> void:
	if _net_linked:
		return
	var m := _netm_ref()
	if m == null:
		return
	_net_linked = true
	_net_owned = true
	m.state_received.connect(_net_on_state)
	m.match_start_received.connect(_net_on_match_start)
	m.peer_left.connect(_net_on_peer_left)
	if not m.report_received.is_connected(_net_on_report_received):
		m.report_received.connect(_net_on_report_received)
	if not m.side_assigned.is_connected(_net_on_side_assigned):
		m.side_assigned.connect(_net_on_side_assigned)
	if not m.room_state_received.is_connected(_net_on_room_state):
		m.room_state_received.connect(_net_on_room_state)
	if not m.rematch_starting.is_connected(_net_on_rematch_starting):
		m.rematch_starting.connect(_net_on_rematch_starting)
	if not m.table_reset_received.is_connected(_net_on_table_closed):
		m.table_reset_received.connect(_net_on_table_closed)
	if not m.server_full_received.is_connected(_net_on_server_full):
		m.server_full_received.connect(_net_on_server_full)
	m.net_error.connect(func(msg: String) -> void: hint(msg))
	# peer_joined 在客机侧 = 「已连上房主」（含断线重连），必须回一次 ready，
	# 房主收到 ready 才会补发开局数据 + 最新快照。
	_net_link_client_signals()
	_net_retry_at_ms = Time.get_ticks_msec() + 5000
	# 专用服务器：先交自己这侧的卡组，再报 ready；局域网房主模式不会发。
	_net_send_join_config()
	m.send_ready()


## 专用服务器：把大厅里选好的卡组 / 符文 / 传奇 / 战场提交给服务器。
## 只有收到 assign_side（dedicated=true）才发；局域网客机不提交。
func _net_send_join_config() -> void:
	var m := _netm_ref()
	if m == null or not _net_client() or not bool(m.dedicated):
		return
	m.send_join_config({
		"use_custom": bool(AppState.use_custom) and not (AppState.deck as Array).is_empty(),
		"deck": (AppState.deck as Array).duplicate(),
		"sideboard": (AppState.sideboard as Array).duplicate(),
		"runes": (AppState.runes as Array).duplicate(true),
		"legend_id": String(AppState.legend_id),
		"hero_id": String(AppState.hero_id),
		"deck_name": String(AppState.deck_name),
		"pool_id": String(AppState.pool_id),
		"format": String(AppState.format),
		"battlefields": (AppState.battlefields as Array).duplicate(),
	})


## 服务器刚分配完坐次：补交卡组 + ready（场景可能比连接晚到，这里兜住另一种时序）。
func _net_on_side_assigned(_side: int) -> void:
	if not _net_client():
		return
	# 场景可能比 assign_side 先建：到这时才知道自己是专用服务器客户端。
	if _net_is_dedicated() and not _net_booted:
		_net_clear_wait_layer()
		_net_build_lobby_layer()
		if _net_auto_ready:
			_net_send_ready_intent(true)
	_net_send_join_config()
	var m := _netm_ref()
	if m != null and not _net_booted:
		m.send_ready()
		# 重连时把「我准备好」也补回去：服务器在断线时已经清掉了准备标记。
		if _net_ready_sent and _net_is_dedicated():
			_net_send_ready_intent(true)


## 专用服务器大厅：向服务器表明「我已准备 / 取消准备」。
func _net_send_ready_intent(value: bool) -> void:
	var m := _netm_ref()
	if m == null or not _net_is_dedicated():
		return
	_net_ready_sent = value
	m.send_intent("__ready", [value])
	# 立即给出本地反馈；服务器的 room_state 回来后会把对手状态和最终态补齐。
	if _net_lobby_ready_btn != null:
		_net_lobby_ready_btn.text = "取消准备" if value else "我已准备"


func _net_mark_dirty() -> void:
	if not _net_host():
		return
	_net_dirty = true
	if _net_push_queued:
		return
	_net_push_queued = true
	call_deferred("_net_flush_state")


func _net_flush_state() -> void:
	_net_push_queued = false
	if not _net_dirty or not _net_host() or sim == null:
		return
	_net_dirty = false
	if not _net_connected():
		return
	var m := _netm_ref()
	if m == null:
		return
	m.send_state(sim.capture_snapshot(true), {
		"turn": int(sim.turn), "side": int(sim.side), "phase": String(sim.phase),
		"winner": int(sim.winner),
	})
	_net_last_push_ms = Time.get_ticks_msec()


## 房主：强制立刻回推一次（意图执行完的兜底，防止某些变化没 emit changed）。
func _net_push_now() -> void:
	if not _net_host() or sim == null or not _net_connected():
		return
	_net_dirty = true
	_net_flush_state()


func _net_on_peer_joined() -> void:
	if not _net_host():
		return
	if sim == null:
		return
	# 对方已连上：先发开局数据（卡池/构造/种子），再补一份当前快照。
	var m := _netm_ref()
	if m == null:
		return
	m.send_match_start(bundle, replay_setup, int(seed_value))
	_net_push_now()
	hint("对方已连接 · 已同步开局数据")


func _net_on_peer_left() -> void:
	if _net_host():
		hint("对方已离开房间 · 对局保留，可继续本地操作")
	else:
		# 客机：挂上重连条，3 秒后自动重试（房里那本账还在房主手里，重连就能续上）。
		_net_retry_at_ms = Time.get_ticks_msec() + 3000
		_net_retry_count = 0
		hint("与房主断开 · 正在自动重连（也可点顶部「立即重连」）")


## 房主：收到客机意图 → 本地执行 → 回推。
func _net_on_intent(method: String, args: Array) -> void:
	if not _net_host() or sim == null:
		return
	if method == "__move":
		# 移动是 UI 语义（先按位置块试、再按格子试），交给本地同一套 fallback。
		# 但必须校验：只能动自己的单位、只能在自己回合动，不能借联机越权。
		if args.size() < 4 or int(sim.side) != 1:
			push_warning("拒绝越权移动（side=%d）" % int(sim.side))
			_net_push_now()
			return
		var mu: Dictionary = sim.unit_by_id(int(args[0]))
		if mu.is_empty() or int(mu.get("side", -1)) != 1:
			push_warning("拒绝移动非客机单位 uid=%d" % int(args[0]))
			_net_push_now()
			return
		_net_do_move(int(args[0]), int(args[1]), int(args[2]), String(args[3]))
		_net_after_intent()
		return
	if method == "__sb_skip":
		# 客机「跳过备牌」：不改牌，只告诉房主它这侧处理完了。
		_net_sb_done[1] = true
		_net_sb_maybe_deal()
		return
	if method == "set_side_deck":
		# 客机锁定备牌后把最终主牌列表发过来 → 直接替换房主手里 side 1 的牌库。
		if not _net_intent_side_ok(method, args):
			_net_push_now()
			return
		sim.callv(method, args)
		_net_sb_done[1] = true
		_net_sb_maybe_deal()
		return
	if method == "set_manual_pay":
		# 客机在支付页点选的符文 / 法力 / 金币：先落到房主的 sim 上，
		# 紧随其后的动作意图就会按这份偏好结算（RPC 同通道保序）。
		if not _net_intent_side_ok(method, args) or args.size() < 6 \
				or typeof(args[1]) != TYPE_ARRAY or typeof(args[2]) != TYPE_ARRAY:
			_net_push_now()
			return
		if bool(args[5]):
			sim.set_manual_recycle(1, args[1] as Array, String(args[4]))
			sim.set_manual_tap(1, args[2] as Array, String(args[4]))
			sim.set_manual_coin(1, int(args[3]), String(args[4]))
		else:
			sim.clear_manual_recycle(1)
		return
	if method == "set_ai_takeover":
		# 客机请求把某一侧交给 AI / 收回人类：由房主改真 sim，再回推。
		if args.size() < 2:
			_net_push_now()
			return
		_apply_ai_takeover(int(args[0]), bool(args[1]))
		_net_push_now()
		return
	if method == "empower_unit" or method == "empower_gear":
		# 强化参数是整只 unit/gear 字典；联机只传 uid，房主按自己的真状态取对象。
		if not _net_intent_side_ok(method, args) or int(sim.side) != 1 \
				or args.is_empty():
			_net_push_now()
			return
		var euid := int(args[0])
		if method == "empower_unit":
			var eu: Dictionary = sim.unit_by_id(euid)
			if eu.is_empty() or int(eu.get("side", -1)) != 1:
				_net_push_now()
				return
			sim.do_empower(1, eu)
		else:
			var eg: Dictionary = {}
			for gg in (sim.gear[1] as Array):
				if int((gg as Dictionary).get("uid", -1)) == euid:
					eg = gg
					break
			if eg.is_empty():
				_net_push_now()
				return
			sim.do_empower(1, eg)
		_net_after_intent()
		return
	if not NET_INTENT_WHITELIST.has(method):
		push_warning("拒绝未知意图：%s" % method)
		return
	# 客机那侧已经被房主交给 AI：拒绝客机的操作意图（AI 会自动推进）。
	if sim._ai_side_of(1):
		push_warning("拒绝客机意图（side 1 已由 AI 接管）：%s" % method)
		_net_push_now()
		return
	# end_turn 无参数，只能靠回合归属校验：客机只在自己回合能过。
	if method == "end_turn" and int(sim.side) != 1:
		push_warning("拒绝越权 end_turn（当前行动方 %d）" % int(sim.side))
		_net_push_now()
		return
	# 客机只允许操作 side 1，避免它越权动房主的牌。
	if not _net_intent_side_ok(method, args):
		push_warning("越权意图被拒：%s" % method)
		_net_push_now()
		return
	var ok: Variant = sim.callv(method, args)
	sim.log_line("[联机] 对方执行 %s → %s" % [method, str(ok)], "muted")
	_net_after_intent()


## 房主执行完一条客机意图后的统一收尾（清选择态 / 渲染 / 换手 / 回推）。
func _net_after_intent() -> void:
	_after_remote_ok()
	render()
	_after_turn()
	_net_finish_mulligan_if_ready()
	_net_push_now()


## 房主代客机执行「移动到 (c,r)」：与玩家本地点击完全同一条路径。
func _net_do_move(uid: int, c: int, r: int, loc: String) -> void:
	var moved: bool = sim.move_unit_loc(uid, loc)
	if not moved:
		var rep_m: Array = _loc_rep_cell(c, r)
		moved = sim.move_unit(uid, int(rep_m[0]), int(rep_m[1]))
	if moved:
		sim.log_line("[联机] 对方移动单位 %d → (%d,%d)" % [uid, c, r], "muted")


## 客机意图的归属校验：能确定 side 的只放行 side 1。
func _net_intent_side_ok(method: String, args: Array) -> bool:
	var ai: int = int(NET_SIDE_ARG.get(method, -1))
	if ai >= 0 and ai < args.size() and typeof(args[ai]) == TYPE_INT:
		if int(args[ai]) != 1:
			return false
	# 反制窗 / 腕豪：没有 side 参数，按当前待决的归属校验。
	if method == "cast_counter" and int(sim.pending_counter.get("actor", -1)) != 1:
		return false
	# 编队移动：每个 uid 都必须是客机自己的单位。
	if method == "move_group":
		if int(sim.side) != 1 or args.is_empty() or typeof(args[0]) != TYPE_ARRAY:
			return false
		for gu in (args[0] as Array):
			var gu_obj: Dictionary = sim.unit_by_id(int(gu))
			if gu_obj.is_empty() or int(gu_obj.get("side", -1)) != 1:
				return false
	# 装备 / 单位操作：uid 必须属于客机自己的那一侧。
	if method in ["activate_gear", "begin_equip", "empower_gear"] and not args.is_empty():
		var gear_ok := false
		for gg in (sim.gear[1] as Array):
			if int((gg as Dictionary).get("uid", -1)) == int(args[0]):
				gear_ok = true
				break
		if not gear_ok:
			return false
	if method in ["activate_unit", "empower_unit"] and not args.is_empty():
		var au_obj: Dictionary = sim.unit_by_id(int(args[0]))
		if au_obj.is_empty() or int(au_obj.get("side", -1)) != 1:
			return false
	# 没有 side 参数、又直接按 sim.side 结算的主阶段动作：只能在自己回合做。
	if method in ["play_card", "play_hero", "move_unit", "move_unit_loc"] \
			and int(sim.side) != 1:
		return false
	# 法术：自己回合，或响应窗里客机持有优先行动权时。
	if method == "play_spell" and int(sim.side) != 1:
		var react_ok: bool = not bool(sim.pending_counter.is_empty()) \
			and int(sim.pending_counter.get("actor", -1)) == 1
		if not react_ok:
			return false
	# apply_action 的动作字典里带 side 时同理。
	if method == "apply_action" and not args.is_empty() and typeof(args[0]) == TYPE_DICTIONARY:
		var a: Dictionary = args[0]
		if a.has("side"):
			return int(a["side"]) == 1
	# 其余（响应窗 / 待决选择）由引擎自身的回合/优先级门禁兜底。
	return true


## 房主代客机执行完一步后，把本地 UI 侧的临时选择态清干净。
func _after_remote_ok() -> void:
	selected_hand = -1
	selected_uid = -1
	selected_hero = false
	reach.clear()
	reach_attack.clear()


# ---- 客机：收开局数据 / 收快照 ----

func _net_on_match_start(payload: Dictionary) -> void:
	if not _net_client():
		return
	if _net_booted:
		# 重赛 / 断线错过 rematch_starting：旧对局已经结束，直接重开场景。
		# 场景重建后会重新发 ready + join_config，服务器再把新开局补发一次。
		if sim == null or int(sim.winner) != -1:
			call_deferred("_net_reload_for_rematch")
		return
	_net_build_shell(payload.get("bundle", {}), payload.get("setup", {}),
		int(payload.get("seed", 0)))


func _net_reload_for_rematch() -> void:
	if not is_inside_tree():
		return
	_net_clear_lobby_layer()
	_net_clear_wait_layer()
	get_tree().reload_current_scene()


## 客机用房主那份 bundle/setup 建一个「显示壳」。状态随后立刻被快照覆盖。
func _net_build_shell(b: Dictionary, st: Dictionary, seed_v: int) -> void:
	_net_booted = true
	_net_clear_wait_layer()
	_net_clear_lobby_layer()
	bundle = (b as Dictionary).duplicate(true)
	seed_value = seed_v
	replay_setup = (st as Dictionary).duplicate(true)
	AppState.mode = "hotseat"
	sim = BattleSim.new(bundle, seed_value, replay_setup)
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	sim.finished.connect(_on_finished)
	if sim.changed.is_connected(_net_mark_dirty):
		sim.changed.disconnect(_net_mark_dirty)
	_attach_audio(sim)
	_build_battle_ui()
	if DisplayFit.is_mobile():
		DisplayServer.screen_set_keep_on(true)
	render()
	# 客机同样要过一遍备牌调整（换的是自己那侧），锁定后房主才发牌。
	# 重连时 _net_booted 已为 true，不会重跑这里；即便跑了，_maybe_sideboard_then_mulligan()
	# 也会因为已发牌（hand_dealt）而什么都不弹。
	_maybe_sideboard_then_mulligan()
	_play_battle_music()
	hint("已加入对局 · 等待房主同步状态")


func _net_on_state(payload: Dictionary) -> void:
	if not _net_client():
		return
	if sim == null or not _net_booted:
		return
	var snap: Dictionary = payload.get("snapshot", {})
	if snap.is_empty():
		return
	var prev_turn := int(sim.turn)
	var prev_side := int(sim.side)
	sim.restore_snapshot(snap, true)
	# 备牌期重连：房主还没发牌，而客机之前的换备面板可能已经丢了 → 重新走一遍。
	# （若客机这侧早就提交过，_net_sb_done 为 true，这里什么都不做。）
	if not bool(sim.hand_dealt) and String(sim.phase) == "MULLIGAN" \
			and not bool(_net_sb_done[_net_local_side()]):
		if sb_panel == null or not sb_panel.visible:
			_maybe_sideboard_then_mulligan()
			return
	# 快照里带 pending_*，render 会据此自然弹出选目标/弃牌/调度等界面。
	_net_sync_modal_from_state()
	render()
	if int(sim.winner) != -1 and not _net_winner_shown:
		_net_winner_shown = true
		_on_finished(int(sim.winner))
		return
	if int(sim.turn) != prev_turn or int(sim.side) != prev_side:
		_after_turn()


## 客机：按快照里的待决状态对齐浮层（调度 / 弃牌 / 额外费用）。
func _net_sync_modal_from_state() -> void:
	var my := _net_local_side()
	# 未发牌 = 还在备牌期，此时不能拉调度窗（手牌是空的，会让人以为「起手没牌」）。
	if bool(sim.hand_dealt) and String(sim.phase) == "MULLIGAN":
		# 只看自己这侧有没有确认，不跟 mulligan_actor 的「先 0 后 1」排队：
		# 客机是 side 1，按 actor 走会一直等房主先调度，房主又不知道客机没弹窗。
		if not bool(sim.mulligan_done[my]):
			_net_clear_wait_layer()
			if mulligan_panel == null or not mulligan_panel.visible:
				_show_mulligan(my)
			return
		# 本侧已确认、房主还没收口：保留/重挂显眼的等待提示。
		_net_show_wait_layer("调度已确认 ✓\n等待房主推进对局…")
		return
	_net_clear_wait_layer()
	if discard_pending:
		return
	# 弃牌/选目标等浮层由 render() 的既有逻辑拉起，这里只处理调度（它不在 render 里）。


# ---- 客机：等待房主期间的遮罩 ----

func _net_show_wait_layer(msg: String) -> void:
	if _net_wait_layer != null:
		var ml := _net_wait_layer.get_node_or_null("Msg")
		if ml != null:
			(ml as Label).text = msg
		return
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	# z 压过棋盘 / 手牌 / 结算窗：等待提示必须真的盖在最上层，否则等于没写。
	layer.z_index = 300
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08, 0.92)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var lb := Label.new()
	lb.name = "Msg"
	lb.text = msg
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.set_anchors_preset(Control.PRESET_FULL_RECT)
	lb.add_theme_font_size_override("font_size", 34)
	lb.add_theme_color_override("font_color", Color(0.93, 0.86, 0.66))
	lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(lb)
	add_child(layer)
	_net_wait_layer = layer


func _net_clear_wait_layer() -> void:
	if _net_wait_layer != null:
		_net_wait_layer.queue_free()
		_net_wait_layer = null


# ---- 专用服务器：开打前的准备大厅 ----

func _net_build_lobby_layer() -> void:
	if _net_lobby_layer != null:
		return
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.z_index = 310
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.05, 0.075, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 430)
	panel.add_theme_stylebox_override("panel", UISkin.sb_modal())
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	_net_lobby_title = _label("联机大厅 · 等待开局", 32, C_GOLD)
	v.add_child(_net_lobby_title)
	_net_lobby_status = _label("", 19, C_TEXT)
	_net_lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_net_lobby_status.custom_minimum_size = Vector2(600, 150)
	_net_lobby_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.add_child(_net_lobby_status)
	var hint_lb := _label("双方都点「我已准备」后，服务器自动开局。", 14, C_MUTED)
	hint_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint_lb)
	_net_lobby_ready_btn = _btn("我已准备", Callable(self, "_net_toggle_ready"), 300, 56, true)
	_net_lobby_ready_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_net_lobby_ready_btn)
	var exit_btn := _btn("退出到开始页", Callable(self, "_net_quit_to_menu"), 200, 42)
	exit_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(exit_btn)
	add_child(layer)
	_net_lobby_layer = layer
	_net_refresh_lobby_layer()


func _net_clear_lobby_layer() -> void:
	if _net_lobby_layer != null:
		_net_lobby_layer.queue_free()
		_net_lobby_layer = null
		_net_lobby_title = null
		_net_lobby_status = null
		_net_lobby_ready_btn = null


func _net_refresh_lobby_layer() -> void:
	if _net_lobby_layer == null or _net_lobby_status == null:
		return
	var m := _netm_ref()
	var connected: bool = m != null and bool(m.connected)
	var my := _net_local_side()
	var sides: Array = _net_lobby_room.get("sides", [])
	var my_d: Dictionary = sides[my] if my >= 0 and my < sides.size() else {}
	var op_d: Dictionary = sides[1 - my] if my >= 0 and my < sides.size() else {}
	if _net_lobby_title != null:
		var tid := String(_net_lobby_room.get("table_id", ""))
		_net_lobby_title.text = ("桌 %s · 联机大厅" % tid) if tid != "" else "联机大厅 · 等待开局"
	var lines: Array[String] = []
	lines.append("你　　：玩家 %d%s" % [my + 1, _net_lobby_deck_line(my_d)])
	lines.append("对手　：" + _net_lobby_opp_line(op_d, connected))
	var my_ready := _net_ready_sent or bool(my_d.get("ready", false))
	if not connected:
		lines.append("\n与服务器断开，正在自动重连…")
	elif my_ready and bool(op_d.get("ready", false)):
		lines.append("\n双方已准备 · 正在开局…")
	elif my_ready:
		lines.append("\n已准备 ✓　等待对手点「准备」")
	elif bool(op_d.get("ready", false)):
		lines.append("\n对手已准备 · 轮到你点「准备」")
	else:
		lines.append("\n等待双方准备")
	_net_lobby_status.text = "\n".join(lines)
	if _net_lobby_ready_btn != null:
		_net_lobby_ready_btn.text = "取消准备" if my_ready else "我已准备"
		_net_lobby_ready_btn.disabled = not connected


func _net_lobby_deck_line(d: Dictionary) -> String:
	if d.is_empty():
		return " · 正在提交卡组…"
	var nm := String(d.get("deck_name", ""))
	if nm == "":
		nm = "卡池预构筑"
	var fmt := String(d.get("format", "wild"))
	return " · %s（%d 张 · %s）" % [nm, int(d.get("deck_size", 0)),
		"标准" if fmt == "normal" else "狂野"]


func _net_lobby_opp_line(d: Dictionary, connected: bool) -> String:
	if not connected or d.is_empty() or not bool(d.get("present", false)):
		return "未连接 · 等待加入"
	var nm := String(d.get("deck_name", ""))
	if nm == "":
		nm = "卡池预构筑"
	var st := "已准备 ✓" if bool(d.get("ready", false)) else "已进入 · 未准备"
	return "%s · %s" % [nm, st]


func _net_toggle_ready() -> void:
	_net_send_ready_intent(not _net_ready_sent)


func _net_quit_to_menu() -> void:
	var m := _netm_ref()
	if m != null:
		m.shutdown()
	get_tree().change_scene_to_file("res://scenes/Start.tscn")


func _net_on_room_state(payload: Dictionary) -> void:
	_net_lobby_room = payload
	if not _net_booted:
		_net_refresh_lobby_layer()
	else:
		_net_refresh_rematch_ui()


## 对局内收到房间状态：更新重赛按钮 / 提示；对手也请求重赛时告诉玩家。
func _net_refresh_rematch_ui() -> void:
	if not _net_rematch_asked:
		return
	var sides: Array = _net_lobby_room.get("sides", [])
	var my := _net_local_side()
	var op_voted := false
	if my >= 0 and my < sides.size():
		var op := 1 - my
		if op >= 0 and op < sides.size():
			op_voted = bool((sides[op] as Dictionary).get("rematch_vote", false))
	var txt := "等待对手同意…" if not op_voted else "对手已同意 · 等待重赛…"
	if info_again != null and is_instance_valid(info_again):
		info_again.text = txt
	if win_again_btn != null and is_instance_valid(win_again_btn):
		win_again_btn.text = txt


func _net_on_rematch_starting(_payload: Dictionary) -> void:
	if not _net_client():
		return
	_net_show_wait_layer("重赛已开始 · 正在重开对局…")
	await get_tree().create_timer(0.5).timeout
	if is_inside_tree():
		_net_reload_for_rematch()


## 控制台清空了本桌：退出联机回开始页，不要继续自动重连。
func _net_on_table_closed() -> void:
	hint("服务器已关闭本桌 · 返回开始页")
	var m := _netm_ref()
	if m != null:
		m.shutdown()
	get_tree().change_scene_to_file("res://scenes/Start.tscn")


## 所有桌位都满：不要无限重连，明确告诉玩家并回开始页。
func _net_on_server_full(msg: String) -> void:
	_net_server_full = true
	_net_retry_at_ms = 0
	_net_show_wait_layer(msg + "\n\n即将返回开始页…")
	var m := _netm_ref()
	if m != null:
		m.shutdown()
	await get_tree().create_timer(2.2).timeout
	if not is_inside_tree():
		return
	get_tree().change_scene_to_file("res://scenes/Start.tscn")


## 对局菜单 / 结算页的「再来一局」：专用服务器走双方投票，不再本地重开。
func _net_request_rematch() -> void:
	var m := _netm_ref()
	if m == null or not _net_is_dedicated() or sim == null or int(sim.winner) == -1:
		return
	if _net_rematch_asked:
		return
	_net_rematch_asked = true
	m.request_rematch()
	hint("已请求重赛 · 等待对手同意（双方同意后自动重开）")
	_net_refresh_rematch_ui()


# ---- 联机：备牌调整（双方各换自己那侧，都锁定后由房主发牌） ----

## 提交本侧备牌结果。
## 房主：本地已经调过 set_side_deck（真状态），这里只做收口。
## 客机：把最终主牌列表发给房主；跳过则只通知、不动牌。
func _net_sb_submit(s: int, deck: Array, skipped: bool) -> void:
	if s < 0 or s > 1:
		s = _net_local_side()
	if _net_client():
		var m := _netm_ref()
		if m != null and _net_connected():
			if skipped:
				m.send_intent("__sb_skip", [])
			else:
				m.send_intent("set_side_deck", [s, (deck as Array).duplicate()])
		elif not _net_connected():
			hint("还没连上房主 · 备牌结果会在重连后重新提交")
			return
	_net_sb_finish(s)


func _net_sb_finish(s: int) -> void:
	if s >= 0 and s < 2:
		_net_sb_done[s] = true
	if not _net_host():
		_net_show_wait_layer("备牌已确认 ✓\n等待房主发牌开局…")
		hint("备牌已确认 · 等待房主发牌")
		return
	_net_sb_maybe_deal()


## 房主：两侧备牌都处理完 → 才发牌进调度。
func _net_sb_maybe_deal() -> void:
	if not _net_host() or sim == null:
		return
	if not (bool(_net_sb_done[0]) and bool(_net_sb_done[1])):
		hint("备牌已锁定 · 等待对方调整（对方锁定后自动发牌）")
		return
	_show_mulligan()
	_net_push_now()


# ---- 联机：客机断线重连（自动 + 手动） ----

func _net_build_retry_bar() -> void:
	if _net_retry_bar != null:
		return
	var bar := PanelContainer.new()
	bar.z_index = 400
	bar.custom_minimum_size = Vector2(620, 0)
	bar.add_theme_stylebox_override("panel",
		_sb(Color(0.12, 0.06, 0.06, 0.96), Color(0.86, 0.42, 0.34), 2, 12))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	bar.add_child(h)
	_net_retry_label = _label("", 15, C_TEXT)
	_net_retry_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_retry_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(_net_retry_label)
	_net_retry_btn = _btn("立即重连", Callable(self, "_net_do_retry"), 150, 44, true)
	h.add_child(_net_retry_btn)
	bar.visible = false
	add_child(bar)
	_net_retry_bar = bar


## 每帧刷新重连条：客机断线时出现，到点自动重试一次。
func _net_update_retry_ui() -> void:
	if _net_server_full:
		return
	if not _net_client():
		if _net_retry_bar != null and _net_retry_bar.visible:
			_net_retry_bar.visible = false
		return
	var now_ok := _net_connected()
	if now_ok:
		_net_was_connected = true
		if _net_retry_bar != null and _net_retry_bar.visible:
			_net_retry_bar.visible = false
		_net_retry_count = 0
		return
	# 还没连上过（首次连接 / 进战斗时的等待）也允许重试，避免一直干等。
	_net_build_retry_bar()
	if _net_retry_bar == null:
		return
	_net_retry_bar.visible = true
	var m := _netm_ref()
	var ip := String(m.peer_ip) if m != null else ""
	var prt := int(m.port) if m != null else 0
	var left := int(ceil(float(_net_retry_at_ms - Time.get_ticks_msec()) / 1000.0))
	if _net_was_connected:
		_net_retry_label.text = "连接已断开（%s:%d）· %d 秒后自动重连（第 %d 次）" % [
			ip, prt, maxi(0, left), _net_retry_count + 1]
	else:
		_net_retry_label.text = "正在连接房主（%s:%d）· %d 秒后重试（第 %d 次）" % [
			ip, prt, maxi(0, left), _net_retry_count + 1]
	if _net_retry_at_ms <= 0:
		_net_retry_at_ms = Time.get_ticks_msec() + 3000
	elif Time.get_ticks_msec() >= _net_retry_at_ms:
		_net_do_retry()
	# 首次显示时把条放在顶部居中。
	var vp := size
	_net_retry_bar.position = Vector2((vp.x - _net_retry_bar.size.x) * 0.5, 24.0)
	_net_retry_bar.size = Vector2(minf(620.0, vp.x - 40.0), _net_retry_bar.size.y)


func _net_do_retry() -> void:
	if _net_server_full:
		return
	var m := _netm_ref()
	if m == null:
		return
	_net_retry_count += 1
	_net_retry_at_ms = Time.get_ticks_msec() + 3000
	var ip := String(m.peer_ip)
	var prt := int(m.port)
	if ip == "":
		hint("没有记录房主 IP，无法重连")
		return
	var pref := String(m.my_table)
	if not m.start_client(ip, prt, String(m.transport), pref):
		hint("重连失败：%s:%d" % [ip, prt])
		return
	# 重新挂回调（start_client 会重建 peer，信号连接本身还在，但保险起见再走一遍）。
	_net_link_client_signals()
	hint("正在重连房主 %s:%d …" % [ip, prt])


## 客机：把收到的信号接上（首次 & 重连都要走一遍）。
func _net_link_client_signals() -> void:
	var m := _netm_ref()
	if m == null:
		return
	if not m.peer_joined.is_connected(_net_on_client_connected):
		m.peer_joined.connect(_net_on_client_connected)


## 客机重连成功：告诉房主「我回来了」，房主会补发开局数据 + 最新快照。
func _net_on_client_connected() -> void:
	if not _net_client():
		return
	var m := _netm_ref()
	if m == null:
		return
	_net_was_connected = true
	_net_retry_at_ms = 0
	_net_retry_count = 0
	if _net_retry_bar != null:
		_net_retry_bar.visible = false
	# 专用服务器重连：服务器已开局时会忽略重复卡组，但首次未开局的重连仍需要它。
	_net_send_join_config()
	m.send_ready()
	if _net_ready_sent and _net_is_dedicated() and not _net_booted:
		_net_send_ready_intent(true)
	hint("已重新连上房主 · 正在同步最新状态")


# ---------- 新机制交互（急速 / 待命 / 看顶 / 选目标 / 弃置改打出） ----------

func _view_side() -> int:
	return SCREEN_INTERACTION._view_side(self)
func _scr_side(sd: int) -> int:
	return SCREEN_INTERACTION._scr_side(self, sd)
func _band_side(sd: int) -> int:
	return SCREEN_INTERACTION._band_side(self, sd)
func _side_label(side: int) -> String:
	return SCREEN_INTERACTION._side_label(self, side)
func _pending_mine(d: Dictionary) -> bool:
	return SCREEN_INTERACTION._pending_mine(self, d)
func _pending_chain_block() -> bool:
	return SCREEN_INTERACTION._pending_chain_block(self)
func _refresh_interaction() -> void:
	return SCREEN_INTERACTION._refresh_interaction(self)
func _refresh_damage_panel() -> void:
	return SCREEN_INTERACTION._refresh_damage_panel(self)
func _combat_side_desc(units: Array) -> String:
	return SCREEN_INTERACTION._combat_side_desc(self, units)
func _combat_total_might(units: Array) -> int:
	return SCREEN_INTERACTION._combat_total_might(self, units)
func _make_bf_might_badge(prefix: String, col: Color) -> Dictionary:
	return SCREEN_INTERACTION._make_bf_might_badge(self, prefix, col)
func _update_bf_might_labels() -> void:
	return SCREEN_INTERACTION._update_bf_might_labels(self)
func _damage_pick(uid: int) -> void:
	return SCREEN_INTERACTION._damage_pick(self, uid)
func _damage_auto_pressed() -> void:
	return SCREEN_INTERACTION._damage_auto_pressed(self)
func _damage_confirm_pressed() -> void:
	return SCREEN_INTERACTION._damage_confirm_pressed(self)
func _refresh_pick() -> void:
	return SCREEN_PICK_FLOW._refresh_pick(self)
const PICK_PANEL_W := 680.0
## 内容区上限（1080 设计高留出上下边距），超过就交给纵向滚动条。
const PICK_MAX_H := 940.0


func _fit_pick_panel(ph: float) -> void:
	return SCREEN_PICK_FLOW._fit_pick_panel(self, ph)
func _pick_flow_height(inner_w: float) -> float:
	return SCREEN_PICK_FLOW._pick_flow_height(self, inner_w)
func _on_prompt_delay_done() -> void:
	return SCREEN_PICK_FLOW._on_prompt_delay_done(self)
func _pay_cost_then(side: int, cost: Dictionary, resume: Callable) -> bool:
	return SCREEN_PICK_FLOW._pay_cost_then(self, side, cost, resume)
func _on_hand_reveal_done() -> void:
	return SCREEN_PICK_FLOW._on_hand_reveal_done(self)
func _on_pick_card(idx: int) -> void:
	return SCREEN_PICK_FLOW._on_pick_card(self, idx)
func _make_chain_unit_button(uid: int, idx: int, multi: bool, selected: bool) -> Button:
	return SCREEN_PICK_FLOW._make_chain_unit_button(self, uid, idx, multi, selected)
func _on_chain_multi_toggle(idx: int) -> void:
	return SCREEN_PICK_FLOW._on_chain_multi_toggle(self, idx)
func _on_chain_multi_done() -> void:
	return SCREEN_PICK_FLOW._on_chain_multi_done(self)
func _make_bf_pick_button(bf: int, idx: int) -> Button:
	return SCREEN_PICK_FLOW._make_bf_pick_button(self, bf, idx)
func _make_showoff_button(opt: Variant, idx: int) -> Button:
	return SCREEN_PICK_FLOW._make_showoff_button(self, opt, idx)
func _pick_button_style(b: Button) -> void:
	return SCREEN_PICK_FLOW._pick_button_style(self, b)
func _make_unit_pick_button(uid: int, idx: int) -> Button:
	return SCREEN_PICK_FLOW._make_unit_pick_button(self, uid, idx)
func _make_gear_pick_button(uid: int, idx: int, caption: String = "") -> Button:
	return SCREEN_PICK_FLOW._make_gear_pick_button(self, uid, idx, caption)
func _rune_icon_texture(domain_key: String) -> Texture2D:
	return SCREEN_PICK_FLOW._rune_icon_texture(self, domain_key)
func _rune_icon_domains(domain_key: String) -> Array:
	return SCREEN_PICK_FLOW._rune_icon_domains(self, domain_key)
func _add_rtl_power_icons(rtl: RichTextLabel, domain_key: String, icon_px: int) -> void:
	return SCREEN_PICK_FLOW._add_rtl_power_icons(self, rtl, domain_key, icon_px)
func _make_power_icon_rect(domain_key: String, px: float = 24.0) -> TextureRect:
	return SCREEN_PICK_FLOW._make_power_icon_rect(self, domain_key, px)
func _apply_power_icon_to_button(b: Button, domain_key: String,
		_strip_markers: bool = true) -> void:
	return SCREEN_PICK_FLOW._apply_power_icon_to_button(self, b, domain_key, _strip_markers)
func _clear_button_inline(b: Button) -> void:
	return SCREEN_PICK_FLOW._clear_button_inline(self, b)
func _option_power_domain(pt: Dictionary, txt: String, i: int) -> String:
	return SCREEN_PICK_FLOW._option_power_domain(self, pt, txt, i)
func _spec_power_domain(spec: Dictionary, cid: String = "") -> String:
	return SCREEN_PICK_FLOW._spec_power_domain(self, spec, cid)
func _make_text_pick_button(txt: String, idx: int, disabled: bool = false,
		power_domain: String = "") -> Button:
	return SCREEN_PICK_FLOW._make_text_pick_button(self, txt, idx, disabled, power_domain)
func _connect_pick_button(b: Button, idx: int, disabled: bool) -> void:
	return SCREEN_PICK_FLOW._connect_pick_button(self, b, idx, disabled)
func _fill_option_rtl(rtl: RichTextLabel, txt: String, domain_key: String,
		icon_px: int = 22) -> void:
	return SCREEN_PICK_FLOW._fill_option_rtl(self, rtl, txt, domain_key, icon_px)
func _make_card_pick_button(cid: String, idx: int, caption: String, desc: String,
		disabled: bool = false) -> Button:
	return SCREEN_PICK_FLOW._make_card_pick_button(self, cid, idx, caption, desc, disabled)
func _make_card_option_button(cid: String, idx: int, label: String,
		disabled: bool = false) -> Button:
	return SCREEN_PICK_FLOW._make_card_option_button(self, cid, idx, label, disabled)
func _choice_option_cids(pt: Dictionary, opts: Array) -> Array:
	return SCREEN_PICK_FLOW._choice_option_cids(self, pt, opts)
func _choice_action_cid(act: Dictionary) -> String:
	return SCREEN_PICK_FLOW._choice_action_cid(self, act)
func _refresh_peek() -> void:
	return SCREEN_PICK_FLOW._refresh_peek(self)
func _refresh_predict_panel(pk: Dictionary) -> void:
	return SCREEN_PICK_FLOW._refresh_predict_panel(self, pk)
func _on_predict_face_input(ev: InputEvent, idx: int) -> void:
	return SCREEN_PICK_FLOW._on_predict_face_input(self, ev, idx)
func _toggle_predict_card(idx: int) -> void:
	return SCREEN_PICK_FLOW._toggle_predict_card(self, idx)
func _predict_move(delta: int) -> void:
	return SCREEN_PICK_FLOW._predict_move(self, delta)
func _peek_predict_confirm() -> void:
	return SCREEN_PICK_FLOW._peek_predict_confirm(self)
func _empower_gear(gu: int, gs: int) -> void:
	return SCREEN_PICK_FLOW._empower_gear(self, gu, gs)
func _begin_equip_gear(gu: int) -> void:
	return SCREEN_PICK_FLOW._begin_equip_gear(self, gu)
func _begin_equip_gear_do(gu: int) -> void:
	return SCREEN_PICK_FLOW._begin_equip_gear_do(self, gu)
func _activate_gear(gu: int) -> void:
	return SCREEN_PICK_FLOW._activate_gear(self, gu)
func _activate_gear_do(gu: int, quick_gear: bool, is_coin: bool) -> void:
	return SCREEN_PICK_FLOW._activate_gear_do(self, gu, quick_gear, is_coin)
func _on_legend_slot_input(ev: InputEvent) -> void:
	return SCREEN_PICK_FLOW._on_legend_slot_input(self, ev)
func _activate_legend() -> void:
	return SCREEN_PICK_FLOW._activate_legend(self)
func _activate_legend_do(vs: int) -> void:
	return SCREEN_PICK_FLOW._activate_legend_do(self, vs)
func _activate_unit_t() -> void:
	return SCREEN_PICK_FLOW._activate_unit_t(self)
func _activate_unit_t_do(uid: int, ut: Dictionary = {}) -> void:
	return SCREEN_PICK_FLOW._activate_unit_t_do(self, uid, ut)
func _activate_unit_empower(uid: int = -1) -> void:
	return SCREEN_PICK_FLOW._activate_unit_empower(self, uid)
func _activate_unit_empower_do(puid: int) -> void:
	return SCREEN_PICK_FLOW._activate_unit_empower_do(self, puid)
func _toggle_echo() -> void:
	return SCREEN_PICK_FLOW._toggle_echo(self)
func _try_open_haste_dialog(hi: int, col: int, row: int = -1) -> bool:
	return SCREEN_PICK_FLOW._try_open_haste_dialog(self, hi, col, row)
func _try_open_hero_haste_dialog(col: int, row: int) -> bool:
	return SCREEN_PICK_FLOW._try_open_hero_haste_dialog(self, col, row)
func _lock_haste_buttons_briefly() -> void:
	return SCREEN_PICK_FLOW._lock_haste_buttons_briefly(self)
func _arm_haste_buttons(gen: int) -> void:
	return SCREEN_PICK_FLOW._arm_haste_buttons(self, gen)
func _haste_choice(pay: bool) -> void:
	return SCREEN_PICK_FLOW._haste_choice(self, pay)
func _complete_play_hero(col: int, row: int, haste_pay: bool) -> void:
	return SCREEN_PICK_FLOW._complete_play_hero(self, col, row, haste_pay)
func _complete_play_hero_now(col: int, row: int, haste_pay: bool) -> void:
	return SCREEN_PICK_FLOW._complete_play_hero_now(self, col, row, haste_pay)
func _cancel_haste() -> void:
	return SCREEN_PICK_FLOW._cancel_haste(self)
func _reset_haste_dialog() -> void:
	return SCREEN_PICK_FLOW._reset_haste_dialog(self)
func _update_blade_dialog() -> void:
	return SCREEN_PICK_FLOW._update_blade_dialog(self)
func _blade_choice(accept: bool) -> void:
	return SCREEN_PICK_FLOW._blade_choice(self, accept)
func _blade_choice_do(accept: bool) -> void:
	return SCREEN_PICK_FLOW._blade_choice_do(self, accept)
func _update_wrist_dialog() -> void:
	return SCREEN_PICK_FLOW._update_wrist_dialog(self)
func _wrist_choice(accept: bool) -> void:
	return SCREEN_PICK_FLOW._wrist_choice(self, accept)
func _wrist_choice_do(accept: bool) -> void:
	return SCREEN_PICK_FLOW._wrist_choice_do(self, accept)
func _update_morde_dialog() -> void:
	return SCREEN_PICK_FLOW._update_morde_dialog(self)
func _morde_choice(accept: bool) -> void:
	return SCREEN_PICK_FLOW._morde_choice(self, accept)
func _click_loc(c: int, r: int) -> String:
	return SCREEN_PICK_FLOW._click_loc(self, c, r)
func _loc_rep_cell(c: int, r: int) -> Array:
	return SCREEN_PICK_FLOW._loc_rep_cell(self, c, r)
func _attach_audio(s: Variant) -> void:
	var ad := get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.attach_sim(s)
	# 弃牌视觉特效挂在 sim 的 cue_fired 上（与音频同源）：手动弃/自动弃/效果弃
	# 全部走 card_discard 这一个出口，接一次覆盖所有路径。headless 不播，避免
	# 截图/回归脚本里堆积 Tween 节点。
	if not DisplayFit.is_headless() and s != null \
			and s.has_signal("cue_fired") and not s.cue_fired.is_connected(_on_sim_cue):
		s.cue_fired.connect(_on_sim_cue)


## sim 语义 cue 的视觉分支：弃牌 + 加分（音效仍由 AudioDirector 独立接管）。
func _on_sim_cue(cue: String, data: Dictionary) -> void:
	if cue == "card_discard":
		_play_discard_fx(int(data.get("side", 0)), int(data.get("count", 1)))
	elif cue == "card_banish":
		_play_banish_from_deck_fx(int(data.get("side", 0)),
			String(data.get("cid", "")), int(data.get("anvil_uid", -1)))
	elif cue == "score_up":
		_play_score_up_fx(int(data.get("side", 0)), int(data.get("score", 0)))
		_play_star_fx_score(int(data.get("side", 0)), int(data.get("score", 0)))
	elif cue == "chain_trigger":
		_play_star_fx_chain(int(data.get("side", 0)), int(data.get("depth", 1)))
	elif cue == "unit_destroyed":
		_play_star_fx_destroyed(int(data.get("side", 0)))


## ---------------- 星辉程序化特效（StarFx）接线 ----------------
## 全部由 SDF 着色器 + _process 驱动，不预烘焙序列帧：
##   ① 任意半径都锐利，缩放不糊；② 颜色是 uniform，可按领域色实时染；
##   ③ 零纹理预算（环境循环只用 1 张 256 静帧，24 帧精灵表要 1034×1550）。
## headless 一律不播：截图/回归脚本里堆积节点会拖慢并污染画面。

## 通用挂载：中心点 at（**parent 的局部坐标**）、画布边长 px。
## parent 缺省 = 屏幕根（坐标按 DESIGN_W/H 设计分辨率）；传特效层则用该层局部坐标，
## 免去「层内坐标 → 全局 → 根局部」的来回换算（符文落位就是层内坐标）。
func _mount_star_fx(kind: int, at: Vector2, px: float, col: Color = StarFx.GOLD,
		acc: Color = StarFx.CYAN, glyph: Texture2D = null,
		ratio: float = 0.5, z: int = 18, parent: Node = null) -> StarFx:
	if DisplayFit.is_headless() or not is_inside_tree():
		return null
	# 设置门禁：环境循环走「战场环境动画」，其余一律走「战斗特效」。
	# 总闸关掉时两者都不播（返回 null，调用方都按 null 兜底，不会报错）。
	if kind == StarFx.Kind.AMBIENT:
		if not AppState.fx_ambient_on():
			return null
	elif not AppState.fx_battle_on():
		return null
	var fx := StarFx.new()
	fx.kind = kind
	fx.size = Vector2(px, px)
	fx.color = col
	fx.accent = acc
	fx.glyph = glyph
	fx.glyph_ratio = ratio
	fx.position = at
	fx.z_index = z
	var host: Node = parent if parent != null else self
	host.add_child(fx)
	return fx


## 得分脉冲：积分轨节点上的金环外扩。8 分制是核心胜负反馈，
## 复用 _play_score_up_fx 已算好的同一落点，叠在它上面（层级更高）。
## **卡牌区保守原则**：环最大半径 = 画布 × 0.46。我方轨在 x=8（棋盘左缘 208）不越界；
## 对手轨在 x=1512（棋盘右缘 1505.8），画布 114 时会侵入棋盘约 46px，
## 故收到 96（半径 44，侵入降到 ~14px，且落在棋盘最右一列的边距上）。
func _play_star_fx_score(side: int, new_score: int) -> void:
	var to_i := clampi(new_score, 0, RAIL_GOAL)
	var rail_x := RAIL_LEFT_X if side == 0 else RAIL_X
	var to := _rail_pt(rail_x, to_i, side == 1)
	# 我方蓝 / 对手朱砂，与既有得分流光同色系，避免两种颜色语义打架
	var col := Color(1.0, 0.88, 0.58).lerp(C_P0 if side == 0 else C_P1, 0.26)
	var fx := _mount_star_fx(StarFx.Kind.SCORE_PULSE, to, 96.0, col, StarFx.CYAN)
	if fx != null:
		fx.gain = 0.80


## 符文激活：符能线条图形弹出 + 细金环。
## **卡牌区保守原则**：符文卡 106×146（半宽 53），特效不得盖住卡面与角标。
##   · 画布收到 104（环半径 ~48，贴卡外沿而非压卡面）
##   · 字形只占 36%（约 37px），半透明叠在卡面上，不遮挡卡图辨识
##   · 亮度按**并发数**衰减：一次召出多枚时加法混合会叠加过曝成一片白，
##     实测 5 枚同落位时 0.72 亮度直接糊掉卡面 → 改为 0.62 / √并发数
## at 是**特效层局部坐标**（与 _rune_land_ring 同源），所以直接挂进同一层。
func _play_star_fx_rune(domain: String, at: Vector2, layer: Node = null) -> void:
	var tex := _rune_icon_texture(domain)
	var col := _domain_color(domain)
	# 并发数：同一时刻还在播的符文特效（自毁后自动从组里移除）
	var alive := 0
	for n in get_tree().get_nodes_in_group("starfx_rune"):
		if is_instance_valid(n):
			alive += 1
	var fx := _mount_star_fx(StarFx.Kind.RUNE_ACTIVATE, at, 104.0, col, StarFx.GOLD,
		tex, 0.36, 8, layer)
	if fx != null:
		fx.gain = 0.62 / sqrt(float(alive + 1))
		fx.glyph_line_px = 1.2
		fx.glyph_fill = 0.06
		fx.add_to_group("starfx_rune")


## 结算链：法术对决链压入时的能量线。
## **卡牌区保守原则**：原先 1190px 居中横跨整个棋盘，会盖住全部单位卡 —— 不可接受。
## 改为贴着顶部状态栏下方的一小段（宽 420），不进入棋盘（棋盘 Y 自 100 起）。
func _play_star_fx_chain(side: int, _depth: int) -> void:
	var col := C_P0 if side == 0 else C_P1
	var at := Vector2(DESIGN_W * 0.5, 74.0)
	var fx := _mount_star_fx(StarFx.Kind.CHAIN_LINK, at, 420.0,
		Color(1.0, 0.88, 0.58).lerp(col, 0.30), StarFx.CYAN, null, 0.5, 19)
	if fx != null:
		fx.gain = 0.62


## 阵亡：单位被摧毁时的冲击环。
## **卡牌区保守原则**：原先 300px 居中会盖住棋盘中心一整片单位。
## sim 的 unit_destroyed cue 只带 side、不带格位坐标，无法精确定位到阵亡单位，
## 盲目居中必然压卡 —— 因此**默认不播**，留到 cue 补上坐标后再接。
## （阵亡本身已有既有的卡面消失表现，不播特效不影响可读性。）
func _play_star_fx_destroyed(_side: int) -> void:
	pass


func _cue(cue: String, data: Dictionary = {}) -> void:
	var ad := get_node_or_null("/root/AudioDirector")
	if ad != null:
		ad.play(cue, data)


## 任何 BaseButton 进入场景树时自动接一次点击音 —— 覆盖动态重建的按钮。
func _on_node_added_audio(n: Node) -> void:
	if n is BaseButton:
		var b := n as BaseButton
		if not b.pressed.is_connected(_on_any_button_pressed):
			b.pressed.connect(_on_any_button_pressed)


func _on_any_button_pressed() -> void:
	_cue("ui_click")


func _complete_play(hi: int, col: int, haste_pay: bool, row: int = -1) -> void:
	# 手动回费：需要回收符文支付符能时先弹窗，玩家确认后再真正打出。
	if _manual_pay_gate("card", hi, {"col": col, "haste": haste_pay, "row": row}):
		return
	_complete_play_now(hi, col, haste_pay, row)


## 打出的实际执行段（手动回费确认后也回到这里，只执行一次）。
func _complete_play_now(hi: int, col: int, haste_pay: bool, row: int = -1) -> void:
	if _net_intent("play_card", [hi, col, haste_pay, row]):
		return
	# 人类决策采集（离线模仿学习）：按「人类实际打法」记录候选 + 正例
	if hi >= 0 and hi < (sim.ps[_view_side()]["hand"] as Array).size():
		var rec_cid := String((sim.ps[_view_side()]["hand"] as Array)[hi])
		if sim.primary_type(sim.cards.get(rec_cid, {})) == sim.CT_GEAR:
			sim.record_human_action(_view_side(), {"type": "gear", "hi": hi})
		else:
			sim.record_human_action(_view_side(),
				{"type": "play", "hi": hi, "col": col})
	var ok: bool = sim.play_card(hi, col, haste_pay, row)
	if not ok:
		# 打出失败：清掉还没被支付流程消费的手动回费选择，避免串到下一张牌。
		sim.clear_manual_recycle(sim.side)
	if ok:
		_cue("card_play", {"col": col, "row": row})
		if DisplayFit.is_mobile():
			Input.vibrate_handheld(20)
		if haste_pay:
			hint("打出成功 · 已支付急速费用，单位以活跃状态进场（本回合可立即行动）")
		elif row == BF_ROW:
			hint("打出成功 · 单位进入战场（本回合休眠，下回合唤醒后可继续争夺）")
		else:
			hint("打出成功 · 单位进场休眠，下回合唤醒后才能移动")
	else:
		hint("只能打在金色高亮的位置上（己方基地，或己方控制 / 开放的战场）")
	ambush_place = {}
	selected_hand = -1
	reach.clear()
	reach_attack.clear()
	if not sim.pending_discard.is_empty() and int(sim.pending_discard.get("side", -1)) == sim.side:
		_show_discard(int(sim.pending_discard["side"]), int(sim.pending_discard["count"]))
		return
	render()


## 菲兹从废牌堆打出的法术需要支付符能时，sim 会挂 `pending_target.kind=fizz_pay`。
## 人类且「符能回费=手动」→ 打开手动支付弹窗；否则自动支付继续。
func _maybe_open_fizz_pay() -> void:
	if sim == null or not manual_pay_pending.is_empty():
		return
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "fizz_pay":
		return
	if not _pending_mine(sim.pending_target):
		return
	var side := int(sim.pending_target.get("side", sim.side))
	var cid := String(sim.pending_target.get("cid", ""))
	var pw := int(sim.pending_target.get("pw", 0))
	var pd := String(sim.pending_target.get("pd", ""))
	# 自动模式：金币由 sim 自动优先使用 → 直接继续支付，不弹窗。
	if not AppState.manual_power_pay:
		if not _net_intent("resolve_fizz_pay", [side]):
			sim.resolve_fizz_pay(side)
		return
	if not _open_manual_pay("fizz", side, pw, pd, cid, -1, {}):
		if not _net_intent("resolve_fizz_pay", [side]):
			sim.resolve_fizz_pay(side)


## 鲁莽的发明家等「变为休眠 → 支付 [C]」效果：sim 会挂 `pending_target.kind=exhaust_pay`。
## 人类且「符能回费=手动」→ 打开手动支付弹窗；否则自动支付继续。
func _maybe_open_exhaust_pay() -> void:
	if sim == null or not manual_pay_pending.is_empty():
		return
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "exhaust_pay":
		return
	if not _pending_mine(sim.pending_target):
		return
	var side := int(sim.pending_target.get("side", sim.side))
	if not AppState.manual_power_pay:
		if not _net_intent("resolve_exhaust_pay", [side]):
			sim.resolve_exhaust_pay(side)
		return
	var pw := int(sim.pending_target.get("pw", 0))
	var pd := String(sim.pending_target.get("pd", ""))
	var cid := String(sim.pending_target.get("cid", ""))
	if not _open_manual_pay("exhaust", side, pw, pd, cid, -1, {}):
		if not _net_intent("resolve_exhaust_pay", [side]):
			sim.resolve_exhaust_pay(side)


## 可选效果要付符能（pay_debuff / 便携传送门 / 从废牌堆打出等）：
## sim 会挂 `pending_target.kind=choice_pay`；确认支付后再执行被挂起的选项。
func _maybe_open_choice_pay() -> void:
	if sim == null or not manual_pay_pending.is_empty():
		return
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "choice_pay":
		return
	if not _pending_mine(sim.pending_target):
		return
	var side := int(sim.pending_target.get("side", sim.side))
	var pw := int(sim.pending_target.get("pw", 0))
	var pd := String(sim.pending_target.get("pd", ""))
	var en := int(sim.pending_target.get("energy", 0))
	# 法力池自动抵扣：弹窗只要求补「池抵付后还缺」的法力。
	var en_net: int = sim.energy_tap_gap(side, en)
	# 符能 / 法力任一「手动」开关命中才弹窗；都不是手动 → 直接执行选项。
	var need_ui := (pw > 0 and AppState.manual_power_pay) \
		or (en_net > 0 and AppState.manual_mana_pay)
	if not need_ui:
		_net_or_call("resolve_choice_pay", [side])
		return
	var act: Dictionary = sim.pending_target.get("act", {}) as Dictionary
	var cid := String(act.get("cid", act.get("src", "")))
	var args := {
		"resume": Callable(self, "_net_or_call").bind("resolve_choice_pay", [side]),
		"cancel": Callable(self, "_net_or_call").bind("cancel_choice_pay", [side]),
	}
	# peek2_play 在 sim 里走 spend_runes(card_id)，回收偏好也要按卡牌 id 登记。
	if String(act.get("type", "")) == "peek2_play":
		args["recycle_key"] = cid
	var pw_ui: int = pw if AppState.manual_power_pay else 0
	if not _open_manual_pay("ability", side, pw_ui, pd, cid, -1, args, en_net, en):
		_net_or_call("resolve_choice_pay", [side])


## 英雄槽打出的手动支付闸门（英雄不在手牌里，不能走 _manual_pay_gate）。
func _hero_pay_gate(col: int, row: int, haste_pay: bool) -> bool:
	if sim == null or sim.winner != -1:
		return false
	if not AppState.manual_power_pay and not AppState.manual_mana_pay:
		return false
	if not manual_pay_pending.is_empty():
		return true
	var side := int(sim.side)
	if not sim._human_controls(side):
		return false
	if not sim.pending_target.is_empty() or not sim.pending_counter.is_empty():
		return false
	var hs: Dictionary = sim.hero_for_side(side)
	if hs.is_empty():
		return false
	var cid := String(hs.get("id", ""))
	var c: Dictionary = sim.cards.get(cid, {})
	var pw := int(c.get("power", 0))
	var pd := String(c.get("power_domain", ""))
	var extra_energy := 0
	if haste_pay and sim.can_pay_haste(side, cid):
		var hc: Dictionary = sim.haste_extra_cost(side, cid)
		extra_energy += int(hc.get("energy", 0))
		var hp := int(hc.get("power", 0))
		if hp > 0:
			if pw == 0:
				pd = String(hc.get("power_domain", ""))
			pw += hp
	var energy_need: int = sim.energy_tap_preview(side, c, extra_energy)
	var energy_total: int = sim.energy_cost_total(side, c, extra_energy)
	if pw <= 0 and (not AppState.manual_mana_pay or energy_need <= 0):
		return false
	return _open_manual_pay("hero", side, pw, pd, cid, -1,
		{"col": col, "row": row, "haste": haste_pay}, energy_need, energy_total)


## 响应窗手牌支付的手动回费闸门（[反应]/反制法术、[伏击]/[反应] 单位、[灵便] 装备）。
## 与普通打出共用同一个支付弹窗；确认后才真正 cycle_react（付款时消费登记的选择）。
## 只在意「手动回费」模式；自动模式下 sim 会在付款时自动优先用金币 [A]。
func _react_pay_gate(vside: int, idx: int, resume: Callable) -> bool:
	if sim == null or sim.winner != -1 or not AppState.manual_power_pay:
		return false
	if not manual_pay_pending.is_empty():
		return true
	if not sim._human_controls(vside) or sim.pending_counter.is_empty():
		return false
	var hand: Array = sim.ps[vside]["hand"]
	if idx < 0 or idx >= hand.size():
		return false
	# 只对本次响应窗里真正可用的牌弹窗（与 UI 可点集合同口径；
	# respond_block_reason 只认法术，[伏击] 单位 / 灵便装备会被误拒）。
	var phase_r := String(sim.pending_counter.get("phase", "closed"))
	var opts_r: Array = []
	if phase_r == "duel_open":
		opts_r = sim._duel_open_options(vside)
	else:
		opts_r = sim.duel_react_options(vside).duplicate()
		opts_r.append_array(sim.counter_options(vside))
	var legal_r := false
	for o_r in opts_r:
		if int((o_r as Dictionary).get("hi", -1)) == idx:
			legal_r = true
			break
	if not legal_r:
		return false
	var cid := String(hand[idx])
	var c: Dictionary = sim.cards.get(cid, {})
	var pw := int(c.get("power", 0))
	var pd := String(c.get("power_domain", ""))
	# 沙蚀墓穴等「反应牌目标已确定」的减免：弹窗预览与 cycle_react 同口径先减。
	if sim.is_spell(cid):
		pw = maxi(0, pw - int(sim._bf_spell_cost_mod(vside, cid).get("power_reduce", 0)))
	var energy_need: int = sim.energy_tap_preview(vside, c)
	var energy_total: int = sim.energy_cost_total(vside, c)
	if pw <= 0 and (not AppState.manual_mana_pay or energy_need <= 0):
		return false
	return _open_manual_pay("react", vside, pw, pd, cid, -1,
		{"resume": resume}, energy_need, energy_total)


## 英雄槽在响应窗打出 [伏击]/[反应] 英雄时的手动支付闸门。
## 英雄不在手牌里，门禁沿用 cycle_react_hero / hero_block_reason 的判定；
## 支付偏好按英雄卡 id 登记，play_hero → spend_runes 付款时消费。
func _react_hero_pay_gate(vside: int, resume: Callable) -> bool:
	if sim == null or sim.winner != -1 or not AppState.manual_power_pay:
		return false
	if not manual_pay_pending.is_empty():
		return true
	if not sim._human_controls(vside) or sim.pending_counter.is_empty():
		return false
	var hs: Dictionary = sim.hero_for_side(vside)
	if hs.is_empty():
		return false
	var cid := String(hs.get("id", ""))
	if not sim._is_react_unit_card(cid):
		return false
	if sim.hero_block_reason(vside) != "" or sim.timing_block_reason(vside, cid) != "":
		return false
	# 纯 [伏击] 英雄必须有「有己方单位」的战场；[反应] 英雄可落基地。
	if sim._ambush_react_bfs(vside, cid).is_empty() \
			and not bool(sim._timing_flags(cid).get("reaction", false)):
		return false
	var c: Dictionary = sim.cards.get(cid, {})
	var pw := int(c.get("power", 0))
	var pd := String(c.get("power_domain", ""))
	var energy_need: int = sim.energy_tap_preview(vside, c)
	var energy_total: int = sim.energy_cost_total(vside, c)
	if pw <= 0 and (not AppState.manual_mana_pay or energy_need <= 0):
		return false
	return _open_manual_pay("hero_react", vside, pw, pd, cid, -1,
		{"resume": resume}, energy_need, energy_total)


## 真正把英雄作为 [反应] 牌打出；失败时清掉未消费的支付偏好。
func _do_cycle_react_hero(vside: int) -> void:
	if _net_intent("cycle_react_hero", [vside]):
		return
	if sim.cycle_react_hero(vside):
		render()
		hint("英雄 [伏击]：请选择落点战场" if not sim.pending_target.is_empty() \
			else "英雄已作为 [反应] 牌打出")
		return
	sim.clear_manual_recycle(vside)
	hint("英雄无法在当前响应窗打出（需 [伏击]/[反应] 时机、有己方单位的战场与足够费用）")


## 真正执行一次响应窗出牌；失败时清掉未消费的支付偏好，避免串到下一张同名片。
func _do_cycle_react(vside: int, idx: int) -> void:
	if _net_intent("cycle_react", [vside, idx]):
		return
	if sim.cycle_react(vside, idx):
		render()
		# 响应法术需要目标时同样直接弹窗（与手牌主动施法一致）。
		if _target_picker_applicable():
			_open_target_picker(true)
		return
	sim.clear_manual_recycle(vside)
	var why_r: String = sim.respond_block_reason(vside, idx)
	hint(why_r if why_r != "" else "这张牌不能在当前响应窗打出（时机/费用不符）")


## [装配] 特殊费用（放逐之锋选「支付」）→ 打开手动支付弹窗。
func _maybe_open_equip_pay() -> void:
	if sim == null or not manual_pay_pending.is_empty():
		return
	if sim.pending_target.is_empty():
		return
	var kind := String(sim.pending_target.get("kind", ""))
	var is_dyn := kind == "equip_dynamic_pay"
	if kind != "equip_pay" and not is_dyn:
		return
	if not _pending_mine(sim.pending_target):
		return
	var side := int(sim.pending_target.get("side", sim.side))
	var pw := 0 if is_dyn else int(sim.pending_target.get("pw", 0))
	var pd := "" if is_dyn else String(sim.pending_target.get("pd", ""))
	var en := int(sim.pending_target.get("gap", 0)) if is_dyn \
		else int(sim.pending_target.get("en", 0))
	if is_dyn:
		if not AppState.manual_mana_pay:
			if not _net_intent("resolve_equip_dynamic_pay", [side]):
				sim.resolve_equip_dynamic_pay(side)
			return
	elif not AppState.manual_power_pay and not AppState.manual_mana_pay:
		if not _net_intent("resolve_equip_pay", [side]):
			sim.resolve_equip_pay(side)
		return
	# 法力池自动抵扣；未开启「法力横置 = 手动」时不把法力段塞进弹窗。
	var en_net: int = sim.energy_tap_gap(side, en)
	var en_ui: int = en_net if AppState.manual_mana_pay else 0
	var en_total: int = en if AppState.manual_mana_pay else 0
	var pw_ui: int = pw if (AppState.manual_power_pay or is_dyn) else 0
	if not _open_manual_pay("equip_dyn" if is_dyn else "equip",
			side, pw_ui, pd, "", -1, {}, en_ui, en_total):
		if is_dyn:
			if not _net_intent("resolve_equip_dynamic_pay", [side]):
				sim.resolve_equip_dynamic_pay(side)
		else:
			if not _net_intent("resolve_equip_pay", [side]):
				sim.resolve_equip_pay(side)


## ---------- 手动回费（设置项「符能回费 = 手动弹窗」） ----------
## 人类打出手牌需要回收符文支付符能时，先把可选符文亮出来让玩家自己挑；
## 确认后才真正进入打出流程。AI / 无头 / 设置关闭时整段跳过（保持原自动口径）。
func _manual_pay_gate(kind: String, hi: int, args: Dictionary) -> bool:
	return SCREEN_MANUAL_PAY._manual_pay_gate(self, kind, hi, args)
func _ability_pay_gate(side: int, pw: int, pd: String, resume: Callable,
		energy_need: int = 0) -> bool:
	return SCREEN_MANUAL_PAY._ability_pay_gate(self, side, pw, pd, resume, energy_need)
func _open_manual_pay(kind: String, side: int, pw: int, pd: String,
		cid: String, hi: int, args: Dictionary, energy_need: int = 0,
		energy_total: int = 0) -> bool:
	return SCREEN_MANUAL_PAY._open_manual_pay(self, kind, side, pw, pd, cid, hi, args, energy_need, energy_total)
func _manual_energy_need(p: Dictionary) -> int:
	return SCREEN_MANUAL_PAY._manual_energy_need(self, p)
func _refresh_manual_pay() -> void:
	return SCREEN_MANUAL_PAY._refresh_manual_pay(self)
func _manual_rune_step(n: int) -> int:
	return SCREEN_MANUAL_PAY._manual_rune_step(self, n)
func _manual_pay_rune_button(side: int, i: int, for_mana: bool = false) -> Button:
	return SCREEN_MANUAL_PAY._manual_pay_rune_button(self, side, i, for_mana)
func _manual_pay_coin_button(side: int, idx: int) -> Button:
	return SCREEN_MANUAL_PAY._manual_pay_coin_button(self, side, idx)
func _manual_pay_toggle_coin(idx: int) -> void:
	return SCREEN_MANUAL_PAY._manual_pay_toggle_coin(self, idx)
func _manual_pay_toggle(i: int) -> void:
	return SCREEN_MANUAL_PAY._manual_pay_toggle(self, i)
func _manual_pay_toggle_mana(i: int) -> void:
	return SCREEN_MANUAL_PAY._manual_pay_toggle_mana(self, i)
func _manual_pay_confirm() -> void:
	return SCREEN_MANUAL_PAY._manual_pay_confirm(self)
func _manual_pay_auto() -> void:
	return SCREEN_MANUAL_PAY._manual_pay_auto(self)
func _manual_pay_cancel() -> void:
	return SCREEN_MANUAL_PAY._manual_pay_cancel(self)
func _manual_pay_finish(use_pref: bool) -> void:
	return SCREEN_MANUAL_PAY._manual_pay_finish(self, use_pref)
func _black_market_pressed() -> void:
	return SCREEN_MANUAL_PAY._black_market_pressed(self)
func _black_market_do(vs: int) -> void:
	return SCREEN_MANUAL_PAY._black_market_do(self, vs)
func _trash_play_pressed() -> void:
	return SCREEN_MANUAL_PAY._trash_play_pressed(self)
func _anvil_pressed() -> void:
	return SCREEN_MANUAL_PAY._anvil_pressed(self)
func _ambush_react_pressed() -> void:
	return SCREEN_MANUAL_PAY._ambush_react_pressed(self)
func _cancel_pending_pressed() -> void:
	return SCREEN_MANUAL_PAY._cancel_pending_pressed(self)
func _peek_recycle() -> void:
	return SCREEN_MANUAL_PAY._peek_recycle(self)
func _peek_keep() -> void:
	return SCREEN_MANUAL_PAY._peek_keep(self)
func _peek_play_pressed() -> void:
	return SCREEN_MANUAL_PAY._peek_play_pressed(self)
func _peek_abandon() -> void:
	return SCREEN_MANUAL_PAY._peek_abandon(self)
func render() -> void:
	return SCREEN_RENDER.render(self)
func _render_standby_zones() -> void:
	return SCREEN_RENDER._render_standby_zones(self)
func _on_standby_zone_pressed(bf: int) -> void:
	return SCREEN_RENDER._on_standby_zone_pressed(self, bf)
func _try_place_ambush_at(bf: int, idx_override: int = -1,
		cid_override: String = "") -> bool:
	return SCREEN_RENDER._try_place_ambush_at(self, bf, idx_override, cid_override)
func _place_ambush_do(vs: int, idx: int, cid: String, loc: String) -> bool:
	return SCREEN_RENDER._place_ambush_do(self, vs, idx, cid, loc)
func _rune_box_style(dc: Color, border_a: float = 0.95) -> StyleBoxFlat:
	return SCREEN_RENDER._rune_box_style(self, dc, border_a)
func _rune_zone_counter(edge: Color) -> Label:
	return SCREEN_RENDER._rune_zone_counter(self, edge)
func _make_rune_slot(r: Dictionary, w: float, h: float) -> PanelContainer:
	return SCREEN_RENDER._make_rune_slot(self, r, w, h)
func _play_rune_channel_fx(pending: Array, foe: bool = false) -> void:
	return SCREEN_RENDER._play_rune_channel_fx(self, pending, foe)
func _restore_all_rune_slots() -> void:
	return SCREEN_RENDER._restore_all_rune_slots(self)
func _fly_rune_card(r: Dictionary, from_c: Vector2, to_c: Vector2, delay: float,
		layer: Control = null, end_rot: float = 0.0,
		end_scale: Vector2 = Vector2.ONE, lift_px: float = 30.0) -> void:
	return SCREEN_RENDER._fly_rune_card(self, r, from_c, to_c, delay, layer, end_rot, end_scale, lift_px)
func _rune_card_landed(ghost_id: int, r: Dictionary, at: Vector2,
		layer: Control = null) -> void:
	return SCREEN_RENDER._rune_card_landed(self, ghost_id, r, at, layer)
func _fx_is_flying(r: Dictionary) -> bool:
	return SCREEN_RENDER._fx_is_flying(self, r)
func _fx_unmark_flying(r: Dictionary) -> void:
	return SCREEN_RENDER._fx_unmark_flying(self, r)
func _find_rune_slot(r: Dictionary) -> Control:
	return SCREEN_RENDER._find_rune_slot(self, r)
func _rune_land_ring(at: Vector2, layer: Control = null) -> void:
	return SCREEN_RENDER._rune_land_ring(self, at, layer)
func _flash_rune_pile(foe: bool = false) -> void:
	return SCREEN_RENDER._flash_rune_pile(self, foe)
func _render_runes() -> void:
	return SCREEN_RENDER._render_runes(self)
func _render_pool_label(s: int) -> void:
	return SCREEN_RENDER._render_pool_label(self, s)
func _make_coin_chip(n: int) -> Control:
	return SCREEN_RENDER._make_coin_chip(self, n)
func _make_gear_power_chip(n: int) -> Control:
	return SCREEN_RENDER._make_gear_power_chip(self, n)
func _make_pool_power_chip(domain: String, n: int) -> Control:
	return SCREEN_RENDER._make_pool_power_chip(self, domain, n)
func _render_foe_runes() -> void:
	return SCREEN_RENDER._render_foe_runes(self)
func _base_gear(s: int) -> Array:
	return SCREEN_RENDER._base_gear(self, s)
func _gear_card_w(cnt: int, zone_w: float) -> float:
	return SCREEN_RENDER._gear_card_w(self, cnt, zone_w)
func _gear_step(cnt: int, zone_w: float) -> float:
	return SCREEN_RENDER._gear_step(self, cnt, zone_w)
func _gear_occupied_w(cnt: int, zone_w: float) -> float:
	return SCREEN_RENDER._gear_occupied_w(self, cnt, zone_w)
func _base_gear_reserve(sd: int) -> float:
	return SCREEN_RENDER._base_gear_reserve(self, sd)
func _render_hud() -> void:
	return SCREEN_RENDER._render_hud(self)
func _after_target_hint(name: String) -> void:
	return SCREEN_RENDER._after_target_hint(self, name)
func _targeting_pending() -> bool:
	return SCREEN_RENDER._targeting_pending(self)
func _options_unit_uids(pt: Dictionary) -> bool:
	return SCREEN_RENDER._options_unit_uids(self, pt)
func _try_resolve_pending_pick(u: Dictionary) -> bool:
	return SCREEN_RENDER._try_resolve_pending_pick(self, u)
func _target_ok(u: Dictionary) -> bool:
	return SCREEN_RENDER._target_ok(self, u)
func _target_block_notes(pt: Dictionary) -> Array:
	return SCREEN_RENDER._target_block_notes(self, pt)
func _zone_of(r: int, c: int) -> int:
	return SCREEN_RENDER._zone_of(self, r, c)
func _zone_cols(bf: int) -> Array:
	return SCREEN_RENDER._zone_cols(self, bf)
func _unit_side_snapshot() -> Dictionary:
	return SCREEN_RENDER._unit_side_snapshot(self)
func _zone_units(bf: int) -> Array:
	return SCREEN_RENDER._zone_units(self, bf)
func _bf_effect_tip(bf: int) -> String:
	return SCREEN_RENDER._bf_effect_tip(self, bf)
func _render_bf_zone(bf: int) -> void:
	return SCREEN_RENDER._render_bf_zone(self, bf)
func _render_bf_ambush(bf: int, z: Control) -> void:
	return SCREEN_RENDER._render_bf_ambush(self, bf, z)
func _on_bf_ambush_clicked(ev: InputEvent, side: int, idx: int) -> void:
	return SCREEN_RENDER._on_bf_ambush_clicked(self, ev, side, idx)
func _show_card_preview(cid: String, withdraw_side: int = -1,
		withdraw_idx: int = -1) -> void:
	return SCREEN_RENDER._show_card_preview(self, cid, withdraw_side, withdraw_idx)
func _on_preview_scrim_input(ev: InputEvent) -> void:
	return SCREEN_RENDER._on_preview_scrim_input(self, ev)
func _close_card_preview() -> void:
	return SCREEN_RENDER._close_card_preview(self)
func _show_standby_preview(side: int, idx: int) -> void:
	return SCREEN_RENDER._show_standby_preview(self, side, idx)
func _withdraw_ambush(side: int, idx: int) -> void:
	return SCREEN_RENDER._withdraw_ambush(self, side, idx)
func loc_b_f(loc: String) -> int:
	return SCREEN_RENDER.loc_b_f(self, loc)
func _render_bf_deployed(bf: int, z: Control) -> void:
	return SCREEN_RENDER._render_bf_deployed(self, bf, z)
func _place_deploy_column(z: Control, group: Array, bf: int, x: float,
		w: float, h: float, pad: float, step: float, from_top: bool,
		zone_h: float = 0.0) -> void:
	return SCREEN_RENDER._place_deploy_column(self, z, group, bf, x, w, h, pad, step, from_top, zone_h)
func _make_deployed_card(gd: Dictionary, bf: int, pos: Vector2,
		w: float, h: float, zidx: int) -> Panel:
	return SCREEN_RENDER._make_deployed_card(self, gd, bf, pos, w, h, zidx)
func _place_bf_row(z: Control, zu: Array, side: int,
		area_w: float = 3.0 * CELL_W, top_pad: float = 0.0) -> void:
	return SCREEN_RENDER._place_bf_row(self, z, zu, side, area_w, top_pad)
func _base_hl_rect(sd: int) -> Rect2:
	return SCREEN_RENDER._base_hl_rect(self, sd)
func _render_base_zone(sd: int) -> void:
	return SCREEN_RENDER._render_base_zone(self, sd)
func _place_bf_row_area(z: Control, zu: Array, area_w: float,
		top_pad: float, area_h: float, left_pad: float = 0.0,
		right_pad: float = 0.0) -> void:
	return SCREEN_RENDER._place_bf_row_area(self, z, zu, area_w, top_pad, area_h, left_pad, right_pad)
func _render_board() -> void:
	return SCREEN_RENDER._render_board(self)
func _layout_hand_fan() -> void:
	return SCREEN_RENDER._layout_hand_fan(self)
func _render_hand() -> void:
	return SCREEN_RENDER._render_hand(self)
func _spawn_draw_fx(cid: String, target: Control, from: Vector2) -> void:
	return SCREEN_RENDER._spawn_draw_fx(self, cid, target, from)
func _render_log_overlay() -> void:
	return SCREEN_RENDER._render_log_overlay(self)
func hint(msg: String) -> void:
	return SCREEN_RENDER.hint(self, msg)
func _enter_placement(idx: int, note: String = "") -> void:
	return SCREEN_RENDER._enter_placement(self, idx, note)
func _cancel_placement() -> void:
	return SCREEN_RENDER._cancel_placement(self)
func _drag_allowed() -> bool:
	return SCREEN_RENDER._drag_allowed(self)
func _on_hand_card_input(ev: InputEvent, idx: int, cid: String) -> void:
	return SCREEN_RENDER._on_hand_card_input(self, ev, idx, cid)
func _event_pos(ev: InputEventMouse) -> Vector2:
	return SCREEN_RENDER._event_pos(self, ev)
func _drop_target(pos: Vector2) -> Dictionary:
	return SCREEN_RENDER._drop_target(self, pos)
func _begin_drag(pos: Vector2) -> void:
	return SCREEN_RENDER._begin_drag(self, pos)
func _update_drag(pos: Vector2) -> void:
	return SCREEN_RENDER._update_drag(self, pos)
func _clear_drag_visuals() -> void:
	return SCREEN_RENDER._clear_drag_visuals(self)
func _cancel_drag() -> void:
	return SCREEN_RENDER._cancel_drag(self)
func _drop_drag(pos: Vector2) -> void:
	return SCREEN_RENDER._drop_drag(self, pos)
func _ensure_long_press_timer() -> void:
	return SCREEN_RENDER._ensure_long_press_timer(self)
func _drag_threshold() -> float:
	return SCREEN_RENDER._drag_threshold(self)
func _start_long_press(ctx: Dictionary) -> void:
	return SCREEN_RENDER._start_long_press(self, ctx)
func _cancel_long_press() -> void:
	return SCREEN_RENDER._cancel_long_press(self)
func _on_long_press_timeout() -> void:
	return SCREEN_RENDER._on_long_press_timeout(self)
func _input(event: InputEvent) -> void:
	return SCREEN_INPUT._input(self, event)
func _toggle_play_mode() -> void:
	return SCREEN_INPUT._toggle_play_mode(self)
func _sync_play_mode_btn() -> void:
	return SCREEN_INPUT._sync_play_mode_btn(self)
func _toggle_might_display() -> void:
	return SCREEN_INPUT._toggle_might_display(self)
func _human_turn() -> bool:
	return SCREEN_INPUT._human_turn(self)
func _on_hero_slot_input(ev: InputEvent) -> void:
	return SCREEN_INPUT._on_hero_slot_input(self, ev)
func _on_hero_slot() -> void:
	return SCREEN_INPUT._on_hero_slot(self)
func _on_hand(idx: int) -> void:
	return SCREEN_INPUT._on_hand(self, idx)
func _should_offer_echo(side: int, cid: String) -> bool:
	return SCREEN_INPUT._should_offer_echo(self, side, cid)
func _open_echo_choice(side: int, hi: int, cid: String) -> void:
	return SCREEN_INPUT._open_echo_choice(self, side, hi, cid)
func _cancel_echo_choice() -> void:
	return SCREEN_INPUT._cancel_echo_choice(self)
func _echo_choice(pay_echo: bool) -> void:
	return SCREEN_INPUT._echo_choice(self, pay_echo)
func _cast_spell_from_hand(view_side: int, idx: int, pay_echo: bool) -> void:
	return SCREEN_INPUT._cast_spell_from_hand(self, view_side, idx, pay_echo)
func _cast_spell_now(view_side: int, idx: int, pay_echo: bool) -> void:
	return SCREEN_INPUT._cast_spell_now(self, view_side, idx, pay_echo)
func _finish_pick_pressed() -> void:
	return SCREEN_INPUT._finish_pick_pressed(self)
func _resolve_pending_cell(c: int, r: int) -> bool:
	return SCREEN_INPUT._resolve_pending_cell(self, c, r)
func _on_cell(c: int, r: int) -> void:
	return SCREEN_INPUT._on_cell(self, c, r)
func _on_bf_unit_click(u: Dictionary) -> void:
	return SCREEN_INPUT._on_bf_unit_click(self, u)
func _on_base_unit_click(u: Dictionary) -> void:
	return SCREEN_INPUT._on_base_unit_click(self, u)
func _multi_modifier() -> bool:
	return SCREEN_INPUT._multi_modifier(self)
func _squad_mod_hint() -> String:
	return SCREEN_INPUT._squad_mod_hint(self)
func _toggle_multi_unit(u: Dictionary) -> void:
	return SCREEN_INPUT._toggle_multi_unit(self, u)
func _refresh_squad_reach() -> bool:
	return SCREEN_INPUT._refresh_squad_reach(self)
func _squad_toggle_pressed() -> void:
	return SCREEN_INPUT._squad_toggle_pressed(self)
func _squad_enter() -> void:
	return SCREEN_INPUT._squad_enter(self)
func _squad_exit() -> void:
	return SCREEN_INPUT._squad_exit(self)
func _squad_select_same_loc() -> void:
	return SCREEN_INPUT._squad_select_same_loc(self)
func _select_unit(u: Dictionary, from_row: int = -1) -> void:
	return SCREEN_INPUT._select_unit(self, u, from_row)
func _process(_delta: float) -> void:
	return SCREEN_INPUT._process(self, _delta)
func _ai_side_pending() -> bool:
	return SCREEN_INPUT._ai_side_pending(self)
func _undo_target_index() -> int:
	return SCREEN_UNDO._undo_target_index(self)
func _undo_available() -> bool:
	return SCREEN_UNDO._undo_available(self)
func _refresh_undo_btns() -> void:
	return SCREEN_UNDO._refresh_undo_btns(self)
func _undo_last_action() -> void:
	return SCREEN_UNDO._undo_last_action(self)
func _apply_undo_snapshot(idx: int, snap: Dictionary) -> void:
	return SCREEN_UNDO._apply_undo_snapshot(self, idx, snap)
func _end_turn_pressed() -> void:
	return SCREEN_UNDO._end_turn_pressed(self)
func _auto_step() -> void:
	return SCREEN_UNDO._auto_step(self)
func _toggle_mode() -> void:
	return SCREEN_UNDO._toggle_mode(self)
func _toggle_ai_takeover(side: int) -> void:
	return SCREEN_UNDO._toggle_ai_takeover(self, side)
func _ensure_ai_sides() -> void:
	return SCREEN_UNDO._ensure_ai_sides(self)
func _apply_ai_takeover(side: int, on: bool) -> void:
	return SCREEN_UNDO._apply_ai_takeover(self, side, on)
func _toggle_pool() -> void:
	return SCREEN_UNDO._toggle_pool(self)
func _back_to_menu() -> void:
	return SCREEN_UNDO._back_to_menu(self)
func _new_game_pressed() -> void:
	return SCREEN_UNDO._new_game_pressed(self)
func _after_turn() -> void:
	return SCREEN_UNDO._after_turn(self)
func _ai_tick() -> void:
	return SCREEN_UNDO._ai_tick(self)


## 启发式/BC/PPO 的同步落子路径（原 _ai_tick 尾部逻辑抽出来，Claude 回落也用它）。
func _ai_apply_planned(side: int) -> void:
	if sim == null or int(sim.winner) != -1:
		return
	var a: Dictionary = sim.plan_action(side)
	if a.is_empty():
		ai_timer.start()
		return
	sim.log_line("AI 决策：%s" % LlmPilot.describe(sim, side, a), "ai")
	var kind: String = sim.apply_action(a)
	render()
	if kind == "end":
		_after_turn()
	else:
		ai_timer.start()


## Claude 档入口：构造局面 → 异步 POST → 立刻返回主线程。
## 请求失败/桥没起时同步回落 _ai_apply_planned，保证对局永远能继续。
func _request_claude_action(side: int) -> void:
	if llm_waiting or sim == null or int(sim.winner) != -1:
		return
	if llm_http == null:
		_ai_apply_planned(side)
		return
	# enumerate_actions 的走位估值会掷 RNG 做同分抖动；采集完必须还原，
	# 否则 Claude 档会改掉本局抽牌/洗牌（与 record_human_action 同口径）。
	var rng_state: int = sim.rng.state
	var acts: Array = sim.enumerate_actions(side)
	sim.rng.state = rng_state
	if acts.is_empty():
		_ai_apply_planned(side)
		return
	var prompt: Dictionary = LlmPilot.build(sim, side, acts)
	var n: int = int(prompt.get("count", 0))
	if n <= 0:
		_ai_apply_planned(side)
		return
	llm_actions = acts.slice(0, n)
	llm_side = side
	llm_req_id += 1
	sim.log_line("Claude 思考中…", "ai")
	llm_waiting = true
	var body := JSON.stringify({
		"req_id": llm_req_id,
		"system": String(prompt.get("system", "")),
		"user": String(prompt.get("user", "")),
		"timeout": 90,
	})
	var err := llm_http.request(_llm_bridge_url(),
		["Content-Type: application/json"], HTTPClient.METHOD_POST, body)
	if err != OK:
		llm_waiting = false
		sim.log_line("Claude 桥不可用（%s），回落启发式" % error_string(err), "ai")
		_ai_apply_planned(side)
		return
	render()
	# 签名在 log_line/render 之后取：battle_log.size() 也是签名的一部分，
	# 否则我们自己的「思考中」日志会把响应误判成过期。
	llm_sig = sim.snapshot_signature()


func _llm_bridge_url() -> String:
	var u := OS.get_environment("LLM_BRIDGE_URL")
	return u if u != "" else LLM_BRIDGE_DEFAULT


func _on_llm_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	if not llm_waiting:
		return
	var req_id := llm_req_id
	var side := llm_side
	llm_waiting = false
	if sim == null or int(sim.winner) != -1 or int(sim.side) != side \
			or String(sim.phase) != "MAIN":
		if sim != null and int(sim.winner) == -1:
			ai_timer.start()
		return
	# 等待期间玩家悔步/局面被改：签名对不上就丢弃这份答案，重新问。
	if sim.snapshot_signature() != llm_sig:
		sim.log_line("Claude 响应已过期，重新决策", "ai")
		ai_timer.start()
		return
	var text := ""
	var thinking := ""
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) == TYPE_DICTIONARY:
			var d: Dictionary = parsed
			if int(d.get("req_id", -1)) == req_id:
				text = String(d.get("text", ""))
				thinking = String(d.get("thinking", ""))
	if text == "":
		sim.log_line("Claude 无响应（result=%d http=%d），回落启发式" % [result, response_code], "ai")
		_ai_apply_planned(side)
		return
	var pick := LlmPilot.parse_pick(text, llm_actions.size())
	if pick < 1:
		sim.log_line("Claude 回复无法解析，回落启发式", "ai")
		_ai_apply_planned(side)
		return
	var a: Dictionary = (llm_actions[pick - 1] as Dictionary).duplicate(true)
	# 与 external_policy 同口径：模型只能改动作选择，走位/结束兜底仍由守卫收口。
	a = sim.ai_guard_legion(side, a)
	a = sim.ai_guard_move(side, a)
	a = sim.ai_guard_end(side, a)
	sim.note_decision(a)
	sim._trace_decision("M", side, a)
	var why := LlmPilot.parse_why(text)
	sim.log_line("Claude 决策：%s%s" % [
		LlmPilot.describe(sim, side, a),
		("（%s）" % why) if why != "" else ""], "ai")
	_log_claude_thinking(side, a, thinking)
	var kind: String = sim.apply_action(a)
	render()
	if kind == "end":
		_after_turn()
	else:
		ai_timer.start()


## 把模型的 thinking 块落盘（战报里只放一行摘要，完整内容进 JSONL）。
## 这不是隐藏思维链，是 CLI stream-json 暴露出来的 thinking 内容。
func _log_claude_thinking(side: int, a: Dictionary, thinking: String) -> void:
	var trimmed := thinking.strip_edges()
	if trimmed == "":
		return
	var one := trimmed.replace("\n", " ")
	if one.length() > 160:
		one = one.substr(0, 160) + "…"
	sim.log_line("Claude 思考：%s" % one, "ai")
	if OS.has_feature("mobile"):
		return
	var path := OS.get_environment("LLM_THINKING_LOG")
	if path == "":
		path = "user://llm_thinking.jsonl"
	var full := path
	if path.begins_with("user://") or path.begins_with("res://"):
		full = ProjectSettings.globalize_path(path)
	var dir := full.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var f: FileAccess = FileAccess.open(full, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(full, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(JSON.stringify({
		"ts": Time.get_datetime_string_from_system(),
		"turn": int(sim.turn),
		"side": side,
		"req_id": llm_req_id,
		"action": a,
		"thinking": thinking,
	}))
	f.close()


func _present_ai_peek2() -> bool:
	return SCREEN_UNDO._present_ai_peek2(self)
func _fill_ai_reveal_cards(chosen: bool) -> void:
	return SCREEN_UNDO._fill_ai_reveal_cards(self, chosen)
func _on_ai_reveal_timeout() -> void:
	return SCREEN_UNDO._on_ai_reveal_timeout(self)
func _on_finished(who: int) -> void:
	return SCREEN_UNDO._on_finished(self, who)
func _victory_clear_board_ui() -> void:
	return SCREEN_UNDO._victory_clear_board_ui(self)
func _victory_clear_sim_transients() -> void:
	return SCREEN_UNDO._victory_clear_sim_transients(self)
func _show_win(who: int) -> void:
	return SCREEN_UNDO._show_win(self, who)
func _hide_win() -> void:
	return SCREEN_UNDO._hide_win(self)
func _win_view_report() -> void:
	return SCREEN_UNDO._win_view_report(self)
func _win_fx_center() -> Vector2:
	return SCREEN_UNDO._win_fx_center(self)
func _play_victory_fx() -> void:
	return SCREEN_UNDO._play_victory_fx(self)
func _play_victory_cine() -> void:
	return SCREEN_UNDO._play_victory_cine(self)
func _cine_shake_step(t: float, origin: Vector2) -> void:
	return SCREEN_UNDO._cine_shake_step(self, t, origin)
func _end_victory_cine(instant: bool = false) -> void:
	return SCREEN_UNDO._end_victory_cine(self, instant)
func _deck_center(side: int) -> Vector2:
	return SCREEN_UNDO._deck_center(self, side)
func _find_gear_visual(n: Node, uid: int) -> Control:
	return SCREEN_UNDO._find_gear_visual(self, n, uid)
func _gear_visual_center(uid: int) -> Vector2:
	return SCREEN_UNDO._gear_visual_center(self, uid)
func _play_banish_from_deck_fx(side: int, cid: String, anvil_uid: int = -1) -> void:
	return SCREEN_UNDO._play_banish_from_deck_fx(self, side, cid, anvil_uid)
func _play_discard_fx(side: int, count: int) -> void:
	return SCREEN_UNDO._play_discard_fx(self, side, count)
func _discard_land_dust(at: Vector2, layer: Control, tex: Texture2D,
		rng: RandomNumberGenerator) -> void:
	return SCREEN_UNDO._discard_land_dust(self, at, layer, tex, rng)
func _trash_center(side: int) -> Vector2:
	return SCREEN_UNDO._trash_center(self, side)
func _play_score_up_fx(side: int, new_score: int) -> void:
	return SCREEN_UNDO._play_score_up_fx(self, side, new_score)
func _score_land_burst(at: Vector2, layer: Control, tex: Texture2D,
		tint: Color, rng: RandomNumberGenerator) -> void:
	return SCREEN_UNDO._score_land_burst(self, at, layer, tex, tint, rng)
func request_back() -> void:
	return SCREEN_UNDO.request_back(self)
func _confirm_leave_battle() -> void:
	return SCREEN_UNDO._confirm_leave_battle(self)
func _close_leave_dialog() -> void:
	return SCREEN_UNDO._close_leave_dialog(self)
func _leave_to_start() -> void:
	return SCREEN_UNDO._leave_to_start(self)
func _exit_tree() -> void:
	return SCREEN_UNDO._exit_tree(self)
func _show_rules() -> void:
	return SCREEN_UNDO._show_rules(self)
func _on_trash_pile_input(ev: InputEvent) -> void:
	return SCREEN_UNDO._on_trash_pile_input(self, ev)
func _on_foe_trash_pile_input(ev: InputEvent) -> void:
	return SCREEN_UNDO._on_foe_trash_pile_input(self, ev)
func _show_trash(side: int = 0) -> void:
	return SCREEN_UNDO._show_trash(self, side)
func _show_log() -> void:
	return SCREEN_UNDO._show_log(self)
func _show_info(title: String, body: String, again: bool) -> void:
	return SCREEN_UNDO._show_info(self, title, body, again)
func _split_report_segments(md: String, limit: int = 6000) -> PackedStringArray:
	return SCREEN_UNDO._split_report_segments(self, md, limit)
func _copy_last_report() -> void:
	return SCREEN_UNDO._copy_last_report(self)
func _show_report_segment(i: int) -> void:
	return SCREEN_UNDO._show_report_segment(self, i)
func _report_seg_prev() -> void:
	return SCREEN_UNDO._report_seg_prev(self)
func _report_seg_next() -> void:
	return SCREEN_UNDO._report_seg_next(self)
func _hide_overlay() -> void:
	return SCREEN_UNDO._hide_overlay(self)
func _export_report(silent: bool = false) -> void:
	return SCREEN_UNDO._export_report(self, silent)
func _unique_report_base(base: String) -> String:
	return SCREEN_UNDO._unique_report_base(self, base)
func _net_on_report_requested() -> void:
	return SCREEN_UNDO._net_on_report_requested(self)
func _net_on_report_received(payload: Dictionary) -> void:
	return SCREEN_UNDO._net_on_report_received(self, payload)
func _build_replay_data() -> Dictionary:
	return SCREEN_UNDO._build_replay_data(self)
func _initial_deck(side: int) -> Array:
	return SCREEN_UNDO._initial_deck(self, side)
func _deck_list_lines(deck: Array) -> Array:
	return SCREEN_UNDO._deck_list_lines(self, deck)
var zhonya_panel: PanelContainer
var zhonya_list: HFlowContainer


func _sync_zhonya_choice() -> void:
	var pc: Dictionary = sim.pending_zhonya_choice if sim != null else {}
	if pc.is_empty():
		if zhonya_panel != null:
			zhonya_panel.visible = false
			_sync_scrim()
		return
	if zhonya_panel == null:
		_build_zhonya_panel()
	for ch in zhonya_list.get_children():
		zhonya_list.remove_child(ch)
		ch.queue_free()
	# 候选是单位 → 必须画单位卡面（镜像走 _unit_tex 的 copied_from 回退）。
	# 纯文字按钮分不清同名单位/镜像复制体，也没法和其它「选单位」窗口对齐。
	for id in (pc.get("uids", []) as Array):
		var u: Dictionary = sim.unit_by_id(int(id))
		if u.is_empty():
			continue
		zhonya_list.add_child(_make_zhonya_pick_button(u))
	zhonya_panel.visible = true
	_sync_scrim()


## 中娅候选：竖版单位卡面 + 名称/战力条，点击即保这名单位。
func _make_zhonya_pick_button(u: Dictionary) -> Button:
	var uid := int(u.get("uid", -1))
	var b := Button.new()
	b.custom_minimum_size = Vector2(114, 156)
	b.focus_mode = Control.FOCUS_ALL
	b.clip_contents = true
	var img := TextureRect.new()
	img.texture = _unit_tex(u)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(img)
	var hs := _sb(Color(0.07, 0.12, 0.20, 0.72), C_GOLD, 2, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover",
		_sb(Color(0.10, 0.18, 0.30, 0.72), C_GOLD_HI, 3, 8))
	b.add_theme_stylebox_override("pressed",
		_sb(Color(0.16, 0.24, 0.36, 0.96), C_GOLD_HI, 3, 8))
	var cap := Label.new()
	cap.text = "%s · %d" % [sim.unit_name(u), sim._eff_might(u)]
	cap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cap.offset_top = -24.0
	cap.offset_bottom = -2.0
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.clip_text = true
	cap.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cap.add_theme_font_size_override("font_size", DisplayFit.ui_font(11))
	cap.add_theme_color_override("font_color", C_TEXT)
	cap.add_theme_stylebox_override("normal",
		_sb(Color(0.03, 0.05, 0.09, 0.90), Color(0, 0, 0, 0), 0, 4))
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cap)
	if bool(u.get("legend_mirror", false)):
		var mb := _mirror_badge()
		b.add_child(mb)
		mb.position = Vector2(2, 2)
		mb.reset_size()
	b.tooltip_text = "%s（当前战力 %d）\n点击 → 保住这名单位；其余同时被摧毁的友方单位照常摧毁。" % [
		sim.unit_name(u), sim._eff_might(u)]
	b.pressed.connect(Callable(self, "_zhonya_pick").bind(uid))
	return b


func _build_zhonya_panel() -> void:
	# 候选按单位卡面铺开：5 名以内单排，更多自动折行；面板留足两排高度。
	zhonya_panel = _panel(_gcx(760.0), (DESIGN_H - 480.0) * 0.5,
		760, 480, C_GOLD, true)
	zhonya_panel.z_index = 110
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	zhonya_panel.add_child(v)
	v.add_child(_label("中娅沙漏 · 选择要保住的单位", 18, C_GOLD))
	var hint := _label("点击一名单位 → 该单位免于摧毁；其余同时被摧毁的友方单位照常结算。", 12, C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(660, 20)
	v.add_child(hint)
	zhonya_list = HFlowContainer.new()
	zhonya_list.alignment = FlowContainer.ALIGNMENT_CENTER
	zhonya_list.add_theme_constant_override("h_separation", 10)
	zhonya_list.add_theme_constant_override("v_separation", 10)
	zhonya_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(zhonya_list)
	# 引擎的默认口径是「保战力最高」，不是「全部放弃」——按钮文案不能写成「全部摧毁」。
	v.add_child(_btn("不选 · 默认保战力最高",
		Callable(self, "_zhonya_pick").bind(-1), 0, 44))
	_center_panel_content(zhonya_panel)


func _zhonya_pick(uid: int) -> void:
	if sim == null or sim.pending_zhonya_choice.is_empty():
		return
	if uid < 0:
		# 不保：按默认（战力最高）继续，模拟直接放弃选择
		var pc: Dictionary = sim.pending_zhonya_choice
		var best := -1
		var bm := -1
		for id in (pc.get("uids", []) as Array):
			var u: Dictionary = sim.unit_by_id(int(id))
			if u.is_empty():
				continue
			if sim._eff_might(u) > bm:
				bm = sim._eff_might(u)
				best = int(id)
		uid = best
	_net_or_call("resolve_zhonya_choice", [uid])
	zhonya_panel.visible = false
	render()
