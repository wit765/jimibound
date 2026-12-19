# BattleSim 拆分规划（2026-12-10）

> 目标：把 `scripts/BattleSim.gd` 从 **34,177 行 / 1,139 函数 / 377 状态变量**
> 压到 **≤ 8,000 行**，其余业务模块 **≤ 3,000 行**，同时保持行为逐字节一致。

## 1. “正常”的标准

| 指标 | 目标 | 当前 |
|---|---|---|
| `BattleSim.gd` | ≤ 8,000 行（状态 + 回合循环 + facade） | 34,177 |
| 其它业务 `.gd` | ≤ 3,000 行 | EffectRuntime 5,894 / EffectTargeting 5,154 |
| 单函数 | ≤ 200 行 | 最大 `_play_card_impl` 596 |
| 模块依赖 | 单向 `BattleSim → 模块` | 已基本遵守 |
| 状态归属 | 留在 sim，模块用 `sim: Variant` 访问 | 已基本遵守 |

已有拆分模块（合计 ~15k 行）：EffectData/EffectOps/EffectTable/EffectRuntime/
EffectTargeting、ActionSpace/AIPlanner、BattleChain/BattleCombat/BattleScore/
BattleSkills、BattleSnapshot、UnitMovement、LegendEffects、ExtraEffects。

## 2. 目标模块表

| 模块 | 迁出 | 目标 | 内容 | 风险 |
|---|---:|---:|---|---|
| `BattlePresentation.gd` | ~0.3k 起 | 2–3k | 结算呈现队列、fx 事件、演出流 | 低 |
| `BattleSetup.gd` | ~1.4k | 1.4k | new_game/init、调度、备牌、开局 | 低 |
| `BattleCleanup.gd` | ~2.6k | 2.6k | 规则 318–323、FEPR 阶段、延后清理 | 中 |
| `BattlePendingUI.gd` | ~1k | 1k | 待决选项构造、选目标/弃牌/支付提示 | 低 |
| `BattlePlay.gd` | ~2.3k | 2.3k | play_card、activate_gear、spell 路径、支付 | 中 |
| `BattleStats.gd` | ~1.5k | 1.5k | might/aura/强化/关键词汇总 | 中 |
| `BattleTriggers.gd` | ~3.7k | 2×1.8k | 383.3 触发式技能入链、触发排序 | 高 |
| `BattleResponse.gd` | ~1.5k | 1.5k | 反制窗口、对决开环/闭环、让过 | 高 |
| `BattleAmbush.gd` | ~1.1k | 1.1k | [待命] 盖下/翻开/预知 | 中 |
| `BattleReplayOps.gd` | ~3.3k | 2×1.6k | [回响] 多费用重复、废牌堆重播、重复执行 | 中 |
| `AIPlanner*.gd` | ~3.8k | 3×1.3k | plan_action/enumerate_actions/估值/走位 | 中 |
| 卡牌效果实现（按 Set） | ~8–10k | 5×1.6–2k | OGN/SFD/UNL/VEN/RAD 的 on_play/op | 机械量大 |

`EffectRuntime` / `EffectTargeting` 再按 op 家族拆到 ≤2k（伤害/移除、增益、
抽弃、移动/部署、触发/链）。

## 3. 迁移顺序

先易后难、先无状态后有状态；每步独立提交。

1. 呈现队列（低风险，先建立节奏）
2. 开局/调度/备牌
3. 清理/FEPR
4. 待决选项构造
5. 出牌/装备/支付
6. AI（搬位置，不改候选集/顺序）
7. 触发/链/响应/待命（高风险，拆 3 个模块）
8. 卡牌效果实现按 Set 逐批搬
9. facade 收尾：`BattleSim` 只留状态、回合循环、公共 API

## 4. 每步固定流程

1. 原样搬函数体到新模块：`static func name(sim: Variant, ...)`；
   裸成员引用改为 `sim.xxx`。
2. `BattleSim` 先保留同名 thin wrapper（`return MOD.name(self, ...)`），
   保证 UI/外部调用不变。
3. 跑固定种子 10 局 `sim_smoke`，与迁移前**逐字节 diff**；
   跑相关 `verify_*`。
4. 绿了再删 wrapper；再跑一次全量 core。
5. 提交信息写明：“拆分模块 X（行为保持）+ 门禁结果”。

## 5. GDScript 约束

- **禁止循环 preload**：模块只接收 `sim: Variant`，不 preload BattleSim；
  需要回调时用 `Callable` 注入。
- **状态不搬**：377 个 var 留在 sim；大子系统可挂 `RefCounted` 状态对象。
- **私有函数**：跨模块使用的 `_xxx` 改为无下划线公共名，避免隐形耦合。
- **信号**：信号仍定义在 sim，模块只 `sim.emit_signal(...)`。
- **训练契约**：`enumerate_actions` / `pending_choice_options` 只搬位置，
  不改顺序/过滤；迁移后跑固定种子 selfplay 逐字节 diff。
- **UI 依赖**：呈现模块只产事件，不引用 BattleScreen。

## 6. 防回涨

- `tools/check_file_sizes.py`：基线 ratchet。已有文件不得增长；
  `BattleSim` 目标 8k，其它目标 3k；`--init` 只允许在基线下降时更新。
- `tools/check_module_deps.py`：扫描 `scripts/*.gd`，禁止模块 preload
  `BattleSim.gd`（白名单：BattleScreen/StartScreen 等入口）。
- 建议接进 `tools/run_tests.sh` 的核心集，或提交前手动跑。

## 7. 工作量

- 每天 2–3 小时：2–3 周压到 8k；专注 1 周可到 12k。
- 不建议重写：现有 118 root + 75 core 回归是资产。

## 8. 夜间拆分结果（2026-12-10 晚）

从 `291d839` 新建分支 `split_v2`，41+ 提交，全部按「搬模块 → 同种子
`sim_smoke` 逐字节一致 → 相关 verify → 提交」推进。

- **BattleSim.gd：34,177 → 7,393 行（-78%）**，达到 ≤8k 目标。
- 模块（行数）：BattleTriggers 3,902、BattleLegend 2,484、BattleSfd 2,221、
  BattleAiDecision 2,051、BattleChainFlow 1,777、BattleCombatFlow 1,508、
  BattleDeath 1,492、BattleDuelChain 1,471、BattleEcho 1,098、BattleTurn 1,096、
  BattleAmbush 1,085、BattleKeywords 939、BattleMechanics 869、BattlePools 829、
  BattleCardEffects 803、BattleEmpower 721、BattlePendingUI 673、BattlePlay 613、
  BattleMoveActions 557、BattleGear 557、BattlePositions 489、BattleScoring 455、
  BattleAiDeploy 449、BattleAiSpellActions 447，以及 BattleAiMoves/Misc/SkillEval/
  SkillValues、BattleRadText、BattleHeuristics、BattleBfTriggers、BattleReplayOps、
  BattleBanishReplay、BattleTargeting、BattleChainStep、BattleApplyAction、
  BattleRun、BattlePresentation、BattleSetup、BattleMovement。
- 拆分器 `tools/split_module.py` 支持：函数块搬移、`sim.` 前缀、参数/局部变量
  保护、const/var/enum 留在原文件、隐式 Object 方法、字符串/注释保护、
  显式 `Variant` 类型、EOF 收尾。

### 剩余工作

- wrapper 仍约 4k 行；再降到 ~4k 需调用点直连模块、逐步删除 thin wrapper。
- `BattleTriggers` 3.9k 仍 >3k，可再拆「触发排序 / 执行」两层。
- `BattleScreen.gd` 20k 是下一条 UI 拆分线，不在本分支。

## 9. 本轮先做的三块

1. `BattlePresentation.gd`：fx 队列 + 呈现事件（第一块，建立 wrapper/门禁模式）。
2. `BattleSetup.gd`：new_game/调度/备牌。
3. `BattleCleanup.gd`：规则 318–323 / FEPR。

完成这三块后 `BattleSim` 预计降到 ~27k，再进入触发/链高风险区。

## 10. 合并后继续拆分（2026-12-11）

`split_v2` 已 fast-forward 合并到主区（`ab71c4f`），随后继续：

| 提交 | 模块 | 内容 |
|---|---|---|
| `0a793b0` | `BattleSteal.gd` | 夺法/重定向（来自 BattleTriggers，614 行） |
| `25f2812` | `BattleChainDuel.gd` | 对决/装备链（来自 BattleTriggers，1,759 行） |
| `27f1231` | `EffectTargetingDo.gd` / `EffectTargetingAuto.gd` | do_target / auto_resolve（各 ~1.7k） |
| `8499e29` | `EffectOnPlay.gd` / `EffectChoice.gd` | on_play / 选择动作（各 ~1.2–1.7k） |

结果：
- `BattleSim.gd` **7,393 行**（≤8k）；
- 所有 `Battle*.gd` / `Effect*.gd` 模块 **≤3k**（最大的 BattleLegend 2,484、
  BattleSfd 2,221、BattleAiDecision 2,051、BattleChainDuel 1,863）；
- `EffectRuntime.gd` 5,894 → **2,947**，`EffectTargeting.gd` 5,154 → **1,803**；
- 新的模块间拆分器 `tools/split_static.py`（静态函数搬移 + 转发 wrapper，
  剩余函数调用走 `sim.` 已存在的 wrapper，避免循环 preload）。

### 剩余

- `BattleScreen.gd` 20,610 行是唯一超标文件，但主区有未提交 UI 改动，
  需与 UI 线协调后在独立 worktree 拆。
- thin wrapper 仍可逐步内联以减少调用层数。

## 11. BattleScreen UI 拆分（2026-12-11）

主区 UI 线已停，接手并先提交 UI 基线（`57e5004`），然后按同一「行为保持」
方式拆 `BattleScreen.gd`：

| 提交 | 模块 | 内容 |
|---|---|---|
| `24f4847` | BattleScreenBackground | 背景/分区带/`_draw` |
| `8bfc403` | BattleScreenHud | 四角 HUD/菜单 |
| `047b0ec` | BattleScreenRails | 积分轨道/牌堆 |
| `5953ff0` | BattleScreenHand | 底部手牌 |
| `0069e25` | BattleScreenOverlay | 浮层 |
| `4c719ec` | BattleScreenFloatText | 战力浮字 |
| `3fe0946` | BattleScreenManualPay | 手动回费 |
| `c70a048` | BattleScreenUndo | 悔步/中娅 |
| `fdcdc4c` | BattleScreenInteraction | 交互刷新/伤害面板 |
| `6b65215` → 重做 | BattleScreenPickFlow | 选牌/多选链（首版因继承成员漏前缀回滚，补 `NODE_MEMBERS` 后重做） |
| render | BattleScreenRender | 渲染 |
| input | BattleScreenInput | 输入 |

结果：**BattleScreen.gd 20,610 → 8,638 行（-58%）**；除
`BattleScreenRender` 3,008 行略超 3k 外，所有拆出模块 ≤3k。

UI 拆分器 `tools/split_screen.py` 新增：Node/Control 继承成员集合
（`position/size/create_tween/...`）、`$Node`/`%Unique` → `screen.get_node`、
跨行字符串与三引号保护。每步跑 `verify_mode_ui` / `verify_chain_ui` /
`verify_legend_tide_ui`。

### 剩余

- BattleScreen 8.6k，可继续拆准备流程/联机/StarFx 等块到 ≤8k。
- BattleScreenRender 3,008，可以再拆出一个小块到 ≤3k。
- 视觉回归缺少逐像素基线，目前靠 UI 测试 + 代码原样搬移保证。

### 收尾（2026-12-11）

- 完整 core **77/77 PASS**；UI 截图抽查通过（`proto/_chain_ui_*`，已归档）。
- 本轮不再继续拆：BattleSim/BattleScreen 都进入可维护区间；
  剩余可选项是 StartScreen（6.5k）与 BattleScreenRender（3,010）微拆，
  以及 thin wrapper 内联。
- 旧 worktree/训练跑已安全移到 `_trash_20261211/`（可恢复），
  拆除 junction 后未影响主区 assets/.venv。
