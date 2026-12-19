# 卡牌交互模板

> 2026-11-19 · 维护者口径：新卡交互**优先套模板**，不要逐张手写选目标 / 上链 / 部署流程。
> 代码入口：`scripts/CardTemplates.gd`
> 回归：`tests/verify_card_templates.gd`
>
> 2026-12-09 补充：效果逻辑本身的分层（字段 / 模板 / 通用原语 / 卡名 op）与
> 禁止新增卡名 op 的规则见 [`effect_op_conventions.md`](effect_op_conventions.md)。

## 1. 统一交互管线

所有「有指向」的卡牌都走同一条管线，模板只负责声明目标形状：

1. **打出/发动** → 先校验合法性。
2. **上链前选目标**（`pending_target`，`prechain`）：玩家在棋盘上点金色描边的单位；
   指向线从该侧手牌区中心（或来源单位）画到鼠标/目标。
3. **确认目标** → 卡牌进入结算链（`spell_chain` / `trigger`），对手获得响应窗口。
4. **链结算** → 直接使用链项里记录的 `target_uid` / `prechain_extra` 执行，
   **绝不二次弹选目标**。
5. **多段目标**（如星落）：上链前一次选满 `shots` 个目标，每选一个提示
   「已选 x/y，请继续」。
   - **星落**：两段是两次独立伤害，**允许两次选同一名单位**（同一实例吃两段）。
   - **星芒凝汇 / 透体圣光 / 风箱炎息**：`exclude_prev`，同一次施放内不能重复选；
     [回响] 重复施放是另一次施放，**可以再次选中第一次已打过的单位**。
   - **透体圣光**：`bf_only` + `bf_only_first`——第一发必须选战场上的单位；
     第二发卡面只写「另一名单位」，基地里的单位也可选。
   - **比港追捕者**（`rad_damage_multi`）：点已选单位 = 取消选择，不会叠成两段。

例外与固定顺序：

- **[部署] 装备**：手牌选中后**直接点战场落点**即完成部署（不再先点基地、也不再二次询问）；
  只有未指定战场（拖到基地 / 旧入口）时才弹战场选择。部署完成后再把 on-play 效果入链。
  例：演出海报部署后支付 [1] 出随从；好东西部署后弃 1 抽 3。
- **[装配] 装备**：打出只进装备区；点击装备支付装配费用后再选宿主。
- **[灵便] 装备**：从手牌打出 = 选一名己方单位或「基地（不贴附）」→ 作为
  「打出」链项上链 → 结算时装备才进场并直接贴附（不支付 [装配] 费）。
  选基地则留在装备区；具有 [反应]，响应窗里也能从手牌打出；被反制则不进场。
- **[待命]**：手牌右键布置到己方控制的战场；对手回合点击卡背翻开（反应打出）。
  丢失战场控制权且结算链为空时，按 468.5.c 自动送入废牌堆。
- **[T] / [绝念]**：都按**技能入链**，不是即时结算：
  - `[T]`：由 `unit_t` 派发，支付费用/横置后经 `_push_skill_chain` 入链；
    交互模式会给对手响应窗；被反制时费用与横置不退（官方口径）。
  - `[绝念]`：由 `deathknell` 在摧毁事件结束后入链（383.3）；同一事件同时死亡
    多个 [绝念] 按 383.3.d / 340.1 排序一起入链；没有实际死亡触发的单位不入链
    （避免空链项 + 无效响应窗）。

## 1.1 [亮出] 交互（2026-11-19 通用化）

效果表加 `showoff`，`apply_on_play` / `_apply_spell` 会先进入亮出选择，
亮出成功后再结算后续 op：

```gdscript
{"showoff": {"kind": "gear"}, "ops": [{"op": "rad_might", "n": 2, "scope": "any"},
    {"op": "rad_ready_runes", "n": 2, "if_showoff": true}]}
```

- `kind`：`unit` / `card` / `gear`；手牌 + 场上友方都进候选，
  刚打出的自己不算「另一张友方」；
- 可选过滤：`tag`（中文标签）、`kw`（卡面关键词）、`min_energy`（法力下限）；
- 亮出时锁定信息：单位战力快照（洪荒咆哮按此造成伤害）；
- 法术同样支持先亮出再结算（战前仪式 / 洪荒咆哮 / 辉映同心）；
- 「不亮出」是合法选择：无条件部分照常结算，只有 `if_showoff` 的奖励跳过；
  泛用 op 可写 `"if_showoff": true`；
- UI：候选卡面网格 + 明确的「不亮出（跳过）」按钮。

回归：`tests/verify_report_fixes_20261119.gd`、`tests/verify_showoff_ui.gd`。

## 1.2 声明式效果流程（2026-11-18 起优先）

「选择一项 / 选单位 / 选卡 / 选装备 / 选标签」这类交互不再逐张手写
`pending_target`，改为在 `scripts/EffectFlows.gd` 里加一条步骤数组：

```gdscript
"my_card_choice": [
    {"type": "select_unit", "scope": "enemy", "required": false,
     "title": "某卡：选择目标", "description": "…",
     "rejectLabel": "不选择", "storeTargetAs": "target",
     "action": {"type": "pay_debuff", "uidRef": "target", "n": 2,
                "cost": {"energy": 1}}},
],
```

卡面效果表只写 `{"op": "flow", "flow": "my_card_choice"}`（法术 `ops` 里同样可用；
引擎会先按流程 id 解析，id 不存在才当 [流转]）。步骤类型见 `EffectFlow.gd` 顶部注释，
回归见 `tests/verify_effect_flows.gd`。

## 2. 模板清单

效果表里只写模板名 + 参数，`BattleSim.eff_of / spell_of / all_kw_of`
出口会自动展开（见 `CardTemplates.expand`）。

### 法术

| 模板 | 参数 | 展开结果 | 代表卡 |
| --- | --- | --- | --- |
| `spell_single_buff` | `n`, `scope`(own/any/enemy) | `buff_s` | 单体增益法术 |
| `spell_draw_single_buff` | `draw`, `n`, `scope` | `draw` + `buff_s` | **训练有素** `ogn-058` |
| `spell_single_damage` | `n`, `bf_only` | `damage`（scope enemy） | 海克斯射线同类 |
| `spell_multi_damage` | `n`, `shots` | `damage`（多段，上链前收齐目标；**不带** `exclude_prev`，允许同一目标吃两段） | **星落** `ogn-029`；需要「另一名单位」的卡自行写 `exclude_prev` |
| `spell_single_stun` | `who`, `bf_only` | `stun` | 眩晕法术 |
| `spell_single_bounce` | `bf_only`, `scope`, `max_might`, `allow_base` | `bounce` | **责退** `ogn-172` / 罡风 `ogn-169` |
| `spell_single_move_base` | — | `move_base` | 战或逃 |

### 装备

| 模板 | 额外字段 | 说明 | 代表卡 |
| --- | --- | --- | --- |
| `deploy_gear` | `on_play`, `hooks` | 先部署战场，再上链 on-play | **演出海报** `rad-116` / **好东西** `rad-106` |
| `equip_gear` | `equip_cost`, `equipped_might_plus`, `flexible` | 进装备区，点击装配 | 轻灵之靴 / 夜之锋刃 |

### 单位

| 模板 | 额外字段 | 说明 |
| --- | --- | --- |
| `ambush_unit` | `on_play`, `hooks` | [待命] 单位 |
| `unit_t_skill` | `skill`（`{"cost":..., "op":...}`） | [T] 主动技 |
| `unit_deathknell` | `ops` | [绝念] 死亡触发 |

## 3. 写法示例

```gdscript
# 单体友方增益（训练有素同款交互：上链前选一个目标 + 指向线）
"ogn-xxx-298": {"template": "spell_single_buff", "n": 2, "scope": "own"}

# 多段伤害（星落）
"ogn-029-298": {"template": "spell_multi_damage", "n": 3, "shots": 2}

# 部署装备（演出海报）
"rad-116-167": {"template": "deploy_gear",
    "on_play": [{"op": "rad_optional_pay_token"}],
    "hooks": {"on_conquer": [{"op": "rad_optional_pay_token"}]}}

# [T] 技能
"xxx": {"template": "unit_t_skill",
    "skill": {"cost": {"energy": 2, "power": 1}, "op": "rad_draw", "n": 1}}
```

## 4. 新增模板的步骤

1. 在 `scripts/CardTemplates.gd` 的 `TEMPLATES` 里加默认字段
   （参数用 `$n` / `$scope` 等占位）。
2. 在本文件「模板清单」补一行。
3. 在 `tests/verify_card_templates.gd` 增加展开断言。
4. 如模板涉及新的结算 op / 时机，同时在 `BattleSim` 里补对应分支，
   并加确定性断言；不要只改卡表。

## 5. 当前已套模板的卡

- 星落、训练有素、责退、罡风、演出海报、好东西（其余卡保留显式写法，
  后续改造时按本表逐步收口）。