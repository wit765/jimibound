# 卡牌效果实现规范（op / 原语 / 分层）

最后更新：2026-12-09

本文是 `docs/card_templates.md` 的补充：模板解决「交互形状」，本文解决
「效果逻辑放在哪里、能不能复用、怎样防止技术债继续增长」。

## 1. 结论先行

- 效果**数据层**已经可复用：同文本重印走 `EffectAliases.gd`，纯关键词/数值卡
  只写字段（约 358 / 753 条 `ExtraEffects` 条目），不需要写引擎代码。
- 效果**逻辑层**以前基本没有跨卡复用：361 个 op 里 243 个只出现一次，
  同一个 op 还可能在 `apply_on_play` / `_apply_spell` / `_apply_rad_op` 各写一遍。
- 2026-12-09 起：路径无关的原语统一到 `scripts/EffectOps.gd`，效果表查找抽出到
  `scripts/EffectTable.gd`，并有 `tests/verify_effect_schema.gd` 做静态兜底。
  **新增卡牌必须按本文分层。**

## 2. 三层实现，按优先级选

新卡效果按下面顺序选实现方式，能往上走就不要往下走：

1. **声明字段**（最优先）
   单位/装备的 `on_play / deathknell / ambush / empower_cost / on_empowered /
   unit_t / gear_t / 光环` 等，以及法术的 `ops` 数组。
   例：`"on_play": [{"op": "draw", "n": 1}]`。
2. **交互模板 / 声明式流程**
   目标形状固定、只差参数的卡用 `CardTemplates.gd`（`"template": "..."`）；
   多步选择（选单位 → 再选卡 → 执行）用 `EffectFlows.gd`
   （`{"op": "flow", "flow": "<id>"}`）。新增模板/流程时同步
   `docs/card_templates.md` 与对应回归。
3. **通用原语 op**
   路径无关、可被多种卡复用的动作（draw / spawn_token / destroy_gear / …）
   放在 `scripts/EffectOps.gd`，登记进 `COMMON_OPS`，三个 dispatcher 共用。
4. **卡牌专属 op**（最后手段）
   只有一张卡、且语义确实无法拆成原语组合时才允许。**冻结存量，不再新增。**

## 3. 当前分层

### 3.1 `scripts/EffectOps.gd`（路径无关原语）

已统一到这里的 op（`COMMON_OPS`）：

`draw, predict, gain_xp, ready_all_units, damage_all_units_bf,
opponent_top_play, anvil_banish, spawn_token, spawn_coin, destroy_gear,
channel_rune, burn, ready_runes`

- `apply_on_play` / `_apply_spell` / `_apply_rad_op` 的对应 arm 只保留一行调用。
- 新增原语时：在 `EffectOps.gd` 实现 → 登记 `COMMON_OPS` → 三个 dispatcher
  对应 arm 改为调用 → 跑 `tests/verify_effect_schema.gd` 与
  `tests/verify_card_fixes_20261202.gd`。

### 3.2 `scripts/EffectTable.gd`（效果表查找）

- 从 `BattleSim` 抽出 `spell_of` / `_spell_of_raw` / `all_kw_of` / `eff_of` /
  `_eff_of_raw` 的查表逻辑；`BattleSim` 只保留缓存与公开 API，签名不变。
- 卡池优先级链、RAD 新旧表合并、别名/异画回落、模板展开集中在这里。
- 表常量由 `BattleSim.EFFECT_TABLES` / `EFFECT_TABLE_ORDER` 注入，
  模块不反向依赖规则内核。
- 回归：`tests/sim_smoke.gd` 固定种子逐局对比、`tests/audit_variant_effects.gd`、
  `tests/legacy/verify_card_templates.gd`。

### 3.3 路径相关、**不要**硬并的 op

下面这些 op 在不同路径的行为不同，继续留在各自 dispatcher：

| op | 差异 |
| --- | --- |
| `damage` | on_play 支持 `if_extra_paid`；法术支持 `spell_damage_multi`、`domain`、`base_only`、`then_move_ally` 等前置目标 |
| `peek_pick` | on_play 直接转交 `_apply_spell`；法术走完整看顶选择 |
| `discard_draw` | on_play 默认 `d=0,w=0`；法术默认 `d=1,w=2`，且手牌为空有专门日志 |
| `destroy_gear_optional` | on_play 弹选择；法术分 AI/人类两条路径 |
| `each_player_destroy_unit` | on_play 自动杀最低；法术走 `_begin_cleanup_destroy` 玩家选择 |
| `bounce_friendly_then_enemy` | on_play 要求友方在战场；法术允许任意友方 |
| `flow` | on_play 带 `uid`；法术允许无 id 的 `[流转]` 空放 |
| `draw_per_strong` | on_play 用基础战力；法术用有效战力 |

> 想合并这些之前，先写出「两条路径语义相同」的回归断言；否则不要动。

### 3.4 RAD 旧词表

`RadEffects.gd` 是批量导入的旧数据，op 名带 `rad_` 前缀。已确认**行为一致**、
可直接映射到通用原语的 5 个（`RAD_ALIASES`）：

`rad_draw → draw`、`rad_predict → predict`、`rad_spawn_token → spawn_token`、
`rad_channel_rune → channel_rune`、`rad_ready_runes → ready_runes`
（其中 `rad_channel_rune` 调用时传 `rad_legacy=true`，保留旧休眠范围）

其余 `rad_*` 与通用 op 语义不同（`rad_damage`、`rad_peek_pick`、
`rad_discard_draw`、`rad_burn`、`rad_set_base_might`、`rad_ready_self`、
`rad_ready_legend` 等），保持独立。**新数据不要再写 `rad_` 前缀**，
除非是旧表兼容。

> 路径差异用显式参数保留，不要靠“统一”改掉：
> - `rad_channel_rune` 传 `rad_legacy=true`：旧实现固定休眠场上末尾 n 枚
>   （含符文不足 / 天界双足龙光环额外召出的休眠符文）；通用 `channel_rune`
>   只休眠本次召出的。
> - `spawn_coin` 在 `_apply_spell` 传 `legacy_single=true`：旧法术路径固定只出 1 枚。
> - `destroy_gear` 在 `apply_on_play` 传 `use_prechain=false`：旧 on_play 忽略上链前目标。
> - `ready_runes` 在 `apply_on_play` 传 `default_n=1`：旧 on_play 默认 1，RAD 默认 2。
> - `spawn_token` 是各路径字段的并集（`token_name` / `name` / `kw` / `spell_shield` /
>   `active` / `fleeting`）。已核对当前卡池：不存在“只在旧路径被忽略”的写法，
>   因此当前行为一致；新数据可以放心使用这些字段。

### 3.5 已冻结的卡名 op（不要再新增）

`riven_exhaust_ready`、`azir_swap`、`udyr_mode`、`sand_soldier_pay_ready`、
`charlatan_coins`、`self_double_might`、`gatekeeper_move`、
`swap_with_shadow_clone`、`bomb_recycle_arm`、`hand_teemo`、`wheel`、
`discharge`、`guillotine`、`harpoon`、`sanctify`、`promising_future`、
`dock_replay`、`hire_on`、`barrage`、`skirmish_move_attach`、`arcane_shift` 等。

这些是历史实现的单卡逻辑。新卡如果长得像它们，应拆成
「通用原语 + 参数」或走 flow；旧卡等有回归覆盖时再逐个迁移。

## 4. 校验与回归

| 工具 | 作用 |
| --- | --- |
| `tests/verify_effect_schema.gd` | 源码级静态校验：op 无 handler、同卡跨卡池、template/flow id 不存在、RAD 别名指向未登记原语 → **失败** |
| `tests/verify_effect_ops.gd` | `EffectOps.gd` 通用原语的行为回归（抽牌/召出/摧毁/符文/燃烧/伤害等） |
| `bash tools/run_effect_tests.sh` | 统一效果回归 runner；`--all` 跑全部 `tests/verify_*.gd` |
| `tests/audit_effects_full.gd` | 有卡面文本但完全没有效果入口 |
| `tests/audit_keywords.gd` | 印刷关键词入口 |
| `node tools/audit_effect_ops.js` | 与 schema 测试同源的报告版；`KEY-NO-READ` 里混有快照/运行时状态键，需人工过滤 |

运行时兜底：`BattleSim.unknown_ops` 会记录「数据声明了但引擎没处理」的 op
（`_note_unknown_op`）。它不进快照、不进训练观测；调试时可直接读这个数组。
`tests/sim_smoke.gd` 会在每局结束时断言它为空，把「静默空放」变成回归失败。

### 4.1 本次重构的一致性验证（2026-12-09）

- 固定种子 `tests/sim_smoke.gd` 10 局：GAME 01–10 的胜者/比分/回合/动作数/
  showdown/hold/conquer 等与重构前**逐行一致**。
- 代码级对照 `_trash_20261209/BattleSim.gd.before_effect_refactor`：
  - 唯一真实差异是 `rad_channel_rune` 的休眠标记范围；已用 `rad_legacy=true` 恢复旧口径，
    并由 `tests/verify_effect_ops.gd` 锁定。
  - `spawn_coin`（法术只出 1 枚）、`ready_runes`（on_play 默认 1）、
    `destroy_gear`（on_play 忽略 prechain）都用显式参数恢复旧路径默认值。
  - 其余原语逐句一致；差异仅限日志文案。
- 效果表查找抽到 `EffectTable.gd` 后：固定种子 10 局仍逐行一致；
  `audit_variant_effects` 前后都是 465 组 / 13 处差异（同一批，非本次引入）；
  `verify_card_fixes` / VEN / SFD / UNL / RAD 回归全过。

## 5. 对 AI 训练的影响

- **行为保持的重构**（本次：EffectOps 抽取、5 个 RAD 别名、schema 测试、
  unknown-op 记账、审计脚本修盲区）不改变效果结果、不改变 RNG 消耗顺序、
  不改变 `enumerate_actions` / `pending_choice_options` → **不需要重训或重跑座位锚点**。
- **会改变训练环境的情况**：
  - 修改任何 op 的实际结算结果（伤害/抽牌/召出/目标选择）；
  - 修改 `enumerate_actions` / `pending_choice_options` 的候选集合或顺序；
  - 修改 `DecisionInterface` 的观测维度/编码；
  - 修改 AI 打分、启发式、PIMC/Belief 的行为。
- 上述情况必须按 `docs/AI.md` 与记忆里的训练契约：先跑座位锚点
  （先手/后手分开看），再决定是否重导 BC / 重训 PPO。
- 只改日志文案、注释、测试、文档 → 不影响训练；但如果有测试 grep 日志，
  跑一遍相关 `verify_*` 即可。
- **注意工作区已有改动**：2026-12-09 的效果重构本身不碰训练面，但当前工作区
  还存在其他未提交改动（`DecisionInterface` 观测 1071→1091、`enumerate_actions` /
  `pending_choice_options` 的候选集、PPO 掩码等）。如果“隔壁训练”的锚点早于这些
  改动，锚点本来就需要重跑——这与本次效果重构无关。判断依据应以
  `git diff` 里是否包含观测/候选集改动为准，而不是看本次 EffectOps 抽取。

## 6. 剩余迁移路线（未完成）

1. **P1**：把 `damage` / `peek_pick` / `discard_draw` / `destroy_gear_optional`
   的路径差异写成显式参数或子 op，再考虑合并；每一步都要有跨路径回归。
2. ~~**P2**：把 `BattleSim` 的效果表查找抽成 `EffectTable` 模块~~ —— 2026-12-09 已完成。
3. **P2**：测试基类 `tests/EffectTestBase.gd` + 统一 runner 已完成；
   `tests/verify_*.gd` 77 个中 71 个已迁移（删除重复 check/fails/passc，
   保留测试自己的 mk/add_unit）。台账：`reports/effect_test_migration_20261209.md`。
4. **P3**：21 个 HANDLER-UNUSED 已逐项审计并清理
   （`reports/effect_handler_unused_audit_20261209.md`）：
   5 个内部键 + 3 个旧兼容/测试引用保留；13 个死分支已删除。
   审计工具（已识别动态拼接）剩 3 个 HANDLER-UNUSED：`draw_or_gain`、
   `move_base_units_open_bf`、`peek_draw`，均为旧兼容/测试项。