# 卡牌效果实装进度

最后更新：2026-12-09

## 2026-12-09 最终收口：Step 1–6 / FAQ 批次 / 验收

- **Step 1–6 拆分完成**（`0d02bdd` → `9cd52dc`）：法术、on_play、目标选项、
  resolve/auto、`_do_target`、ActionSpace 分文件落地。Step 6 验收：
  `sim_smoke` 与固定种子 selfplay JSONL 均与 `46e92fb` 逐字节一致；
  ActionSpace 未改候选/选项顺序/RNG。
- **FAQ 2A/2B/2C + 补回归**（`718d603`）：费用/重播、反制/法盾/控制权、
  复制/贴附/触发链三批完成。新增待决与动作：`each_location_damage`、
  `steal_retarget`、`aphelios_pick`、`spell_confirm_log`、`comet_discard_*`、
  `sand_soldiers_ready`、`phoenix_play`、`confirm_side`。
  典型修复：FAQ 5 先付法力/符能再摧毁；FAQ 20 阿兹尔离场忽略指示物移动；
  FAQ 25 单目标重选 + 保持；FAQ 31 崩解之沙按本回合已确认法术；
  FAQ 50 世界之壳全局无视法盾；FAQ 105 贾克斯 [灵便] 光环走
  `_gear_is_flexible()`；FAQ 143 回响可选支付。
- **FAQ 批次 3**（`d9a07d8`）：FAQ 21 月之降临、FAQ 32 坠落猫咪（补回归）、
  FAQ 46 黑心商人两步选择。
- **FAQ 44/48**（`054ca10`）：时空裂隙 / 远古巨龙 / 龙栖峰冲突落点由拥有者选择
  （原位置或付 [A][A]）；FAQ 48 单位不能打到非其当前控制者的基地，
  非法落点保持放逐且不付费。
- **FAQ 29**（`57fed70`）：护盾 / 伤害翻倍的替换顺序改由受影响单位控制者选择；
  AI / 无头保持先护盾。
- **FAQ 4A**（`c2f2774`）：FAQ 5 付款顺序收尾、FAQ 50 世界之壳、
  FAQ 44/48 落点冲突补测。
- **FAQ 4B**（`76235a0`）：FAQ 2 妮蔻三传奇持久化（DeckStore/StartScreen/AppState）、
  FAQ 24/25 灵魂折镜 `steal_pay` 手动支付、FAQ 140 恶意收购后先非战斗法术对决再计分。
- **Diana**（`c249179`）：`unl-079` 人类在法术对决开始时选择是否支付 [1] 进行洞察；
  AI 仍自动；传奇 [T] 未改。
- **合并与打包**：FAQ 3/44/29/4A/4B 合入 master（`9023a10`）；UI 改动独立分支
  `ui_pending_20261209`（`bf56a77`）随后合并为 `66ca65f`。
- **验收**：core **70/70 PASS**（507s）；根目录 verify **118/118 PASS**
  （727s，0 fail / 0 missing）；`tests/verify_*.gd` 迁移到 `EffectTestBase`
  后 77/77 PASS（71 个迁移、6 个有意保留）。
- **最终 APK**：从 `9023a10` 构建，release 386MB / debug 387MB；解包核验
  `assets/data/belief/belief_set_runtime.bin` 1,350,532、`.json` 29,530，
  `EffectData.gdc` / `EffectRuntime.gdc` 均在包内；不含 `ui_pending_20261209`。
- **FAQ 45/62 收口**（`faq45_62`）：规则 355.17.b 确认步骤——前来相助 /
  时空裂隙打回 / 龙栖峰 [A][A] 在付款前校验单位自身限制，失败则撤销且牌回原
  区域（verify_dragon_roost_restriction 28/0）；远古巨龙「跳过此位置」可选
  0 名并进入 pending/UI/快照（verify_elder_dragon_flash 31/0）。
- **FAQ 17/25/58 收口（2026-12-10）**：FAQ 17 艾克主动技 + 放逐重打 owner
  携带（verify_faq17_ekko 49/0）；FAQ 25 全量重选（verify_soul_mirror_retarget
  38/0）；FAQ 58 G2/G3 控制权时点（verify_control_cleanup_timing 10/0）。
  FAQ 59 已有 FEPR 阶段与延后清理队列。逐条证据见 `docs/faq_audit.md`。
- **单位 [T] 接入 AI（2026-12-10）**：`enumerate_actions` 新增 `unit_skill`
  候选，AI/BC/PPO 可发动艾克/烈娜塔/锐雯/乌迪尔等技能；动作契约变化，
  训练侧需重跑锚点/重导（verify_ai_unit_skills 24/0，模型维度未变）。
- **训练契约**：动作集新增 `steal_pay` / `each_location_damage` / `aphelios_pick`
  等；FAQ 62 给 `each_location_damage` 追加 `each_location_skip` 选项（目标选项
  下标不变，跳过项在末尾）；座位锚点基线 `40fbc9e`（66.75%）需按新契约重跑，
  旧权重不直接可比。
- 报告：`reports/faq_engine_queue_20261209.md`、
  `reports/card_effect_health_20261209.md`、
  `reports/effect_test_migration_20261209.md`。

## 2026-12-09 战斗/对决待决期间禁止标准移动

- 战报 `battle_20261209_104215`：法术对决窗口开着时，玩家仍能把其他单位从基地移进
  空战场；`move_unit_loc` / `reachable_locs` 没有 pending 门禁，进入事件被塞进半途状态，
  战场控制权不确立、卡莎「当我征服时抽 1」丢失，最后卡在「还有战斗/伤害分配未结算」。
- 修复：`_standard_move_block_reason()` 在 `pending_damage` / `pending_combat_showdown` /
  `pending_attack` / `pending_battles` / `pending_counter` / `spell_chain` 非空时拒绝
  **标准移动**（`force=false`）；
  `reachable_locs` 同步返回空；棋盘移动分支给出「先完成当前法术对决」提示。
  效果移动（`force=true` / `effect_move=true`）不受影响。
- 回归：新增 `tests/verify_move_gating_pending.gd`（17/0：对决/伤害/待发生战斗/开战/
  响应窗/结算链门禁、编队、效果移动放行、正常空场征服 + 卡莎抽牌基线）；`sim_smoke` / `verify_combat_effects` /
  `verify_trigger_chain` / `verify_effects2` 全过。

## 2026-12-09 得分被替换时仍结算征服/据守触发

- **章獭 `ven-053-166`**：前两回合「征服/据守得分改为抽 1」此前在 `try_score`
  里直接 `return`，连带跳过 `_bf_on_conquer` 与单位触发循环 → 卡莎
  「当我征服一处战场时，抽一张牌」、劫的影分身、穿沙角兽据守抽 2 等整段丢失。
  现改为 `score_replaced` 标记：先结算征服/据守触发，只跳过得分与「得分后」钩子。
- **规则 473.1.b.1（第 8 分替换）**：同样改成标记而不是提前 `return`，
  卡莎的末分征服抽牌与劫等单位的征服触发不再被跳过。
- 战报核对：`battle_20261209_102739` 的卡莎征服实际抽了牌（log 341，手牌 3→4；
  地沟弃 1 抽 1 后终局仍含 2 张新牌），不是丢失；问题只在「得分被替换」分支。
- 回归：新增 `tests/verify_conquer_triggers_replaced.gd`（8/0，覆盖章獭征服/据守与
  第 8 分替换）；`verify_conquer_defense` 17/0、`sim_smoke` PASS。

## 2026-12-09 全卡生效审计：异画补齐 + 过海费条件

- **5 组异画/展示版效果丢失已修**（`tests/audit_variant_effects.gd` 从 13 issue → 0）：
  - `rad-090a-167` 伊芙琳：补 `on_ambush_flip_ready_buff: 1`；
  - `rad-091a-167` 嘉文四世：改为基准的 `gear_deploy_quick_aura` +
    `on_conquer_channel_if_deployed_gear`；
  - `rad-178-167` / `rad-086a-167` / `rad-178-star-167` 奎桑提：补
    `on_hold_channel_rune: 1`。
- **`rad-100-167` 过海费**：补「己方回合 + 从正面朝下打出 → 3 枚活跃金币」；
  `EffectOps.spawn_coin` 新增 `if_ambush_on_turn` / `n_ambush`，普通打出仍 1 枚
  休眠金币。回归 `tests/verify_effect_ops.gd` 32/32。
- 审计结论：五池「有文本但未接」0、全卡池 `TOTAL_MISSING=0`、`TEXT-NO-EFFECT=0`、
  `OPS-NO-HANDLER=0`；FAQ「部分/简化」经 2026-12-09 全量复核、2026-12-10
  FAQ 17 收口后为 0 条，不是「没生效」。
  报告：`reports/card_effect_health_20261209.md`。

## 2026-12-08 雷克塞光环：[急速] 改为显式支付

- **雷克塞 `sfd-029` / `sfd-029a`**：此前「从手牌以外位置打出」的友方单位在
  光环下直接以活跃状态进场（`_apply_offhand_entry` 白送 [急速]），不扣费也不询问。
- 现在按官方口径：额外支付 [1] + 1 枚同领域符能才活跃进场，否则休眠进场。
  人类弹确认窗（支付走手动支付页）；AI / 策略付得起且付完后仍留 1 点法力才支付。
- **指示物同样要付**：指示物没有领域 → [急速] 的符能费用任选（[A] 任意色）。
  主动以活跃状态生成的指示物（如烈娜塔）不受影响，也不会重复收费。
- 覆盖：虚空遁地兽传奇展示打出、雷克塞进攻展示打出、废牌堆 / 放逐区 /
  闪耀极光 / 兰博 / 待命翻开 / 魔腾预知打出 / 嚼火者改打出，以及
  `_spawn_token` / `_spawn_token_at` / `_spawn_copy_of` / 影分身等指示物生成路径
  （`pending_offhand_haste` 队列，等其它待决浮层结清后逐个询问）。
- 回归：`tests/verify_offhand_haste.gd`（38/0，含虚空遁地兽征服展示打出的端到端、
  多单位排队、指示物任意色付费）；`tests/verify_card_fixes_20261202.gd` E56 已改口径。

## 2026-12-07 符刃铁砧：取消「近似为洞察 1」，按官方原文收口

- **符刃铁砧 `rad-012-167`**（装备，炽烈）：
  - 旧实现把 [T] 写成 `unit_t`，而该牌运行时卡型是 `Gear`（`card_type_overrides`）→
    装备区永远读不到这条技能。现改为 `gear_t`：支付 [2] + [C]（本牌领域炽烈）、
    横置并摧毁自身。
  - 人类点装备发动时会弹手动支付页（符能段可自选回收哪枚符文），
    与「支付费用要手动选择」的口径一致。
  - 「离场」不再只等于「被摧毁」：返还手牌、【军团军需官】费用返还、
    拉文布鲁姆级长放逐、圣裁之刻洗回牌堆都会触发「放逐牌库顶」。
  - **放逐区不共通**：每条记录带来源铁砧 `anvil_uid`，只有放逐这张牌的
    那张铁砧才能把它打出来；两张铁砧的牌池不混，对手的放逐牌也不可见。
    铁砧离场后，它放逐的牌仍可在许可期内通过快捷入口打出。
  - 放逐许可按官方 FAQ：自己回合（结束阶段前）触发 → 本回合结束阶段关闭；
    对手回合触发 / 自己的结束阶段触发 → 顺延到下一个自己的回合结束阶段；
    许可期内只能在自己的主阶段打出，对手回合与结束阶段都不能抢跑。
  - 交互改为「点铁砧」：点击场上的铁砧弹出「是否打出它放逐的牌？」，
    同一浮层保留「发动 [T]」；铁砧已离场时才显示快捷按钮兜底。
  - 回归：`tests/verify_anvil_20261207.gd`（45/0）。

## 2026-12-02 全卡池效果审计与修复（本轮）

- 审计口径：全池导出 → 入口审计（0 缺失）→ 关键词审计（0 缺失）→
  op 名/顶层字段/op 参数三重「写而不用」扫描 → 卡面动词 vs 效果表启发式。
- 修掉 3 个死 op 参数：`if_extra_paid`、`extra_pay_assault`、
  `extra_pay_destroy_friendly`；后者改为标准的 `extra_cost` + `on_play_if_paid`。
- 修复约 60 张「有数据但没生效 / 近似」的卡，重点：
  - 占位 `gear_t.buff_unit`（太阳圆盘/来路不明的武器/邪鸦魔典/奇妙行囊/竞技场酒吧）；
  - 只看全局不看战场的 AoE（加农炮幕/灼热焦土/致命射线）；
  - 只给「全体」不给「所选目标」的增益（背靠背/公开行动）；
  - 触发字段整批未消费（VEN 移动/攻击/弃置、RAD 绝念增幅、阿卡丽首移收益等）；
  - 之前完全没接的单位/法术（凯南、乌迪尔、兰博、阿兹尔、艾翁、奥恩、莉莉娅、
    锐雯、伊芙琳、不朽凤凰、卡莎 RAD、易、蔚、烬、薇古丝、卢锡安、希维尔等）。
- 收口剩余四项：
  - **无尽秘藏 `ven-022`**：新增底部「废牌堆打出 (N)」按钮 + 引擎
    `trash_playable_cards / open_trash_play_choice / play_card_from_trash`；
    非主牌堆位置进入废牌堆改为放逐（`_trash_add` 接管弃牌、阵亡、法术结算、装备摧毁等主路径）。
  - **海兽钓钩 `ogn-242`**：献祭哪名友方、翻顶 5 张是否打出一张，全部改为真实选择。
  - **羽毛旋风 `unl-044`**：反制窗口二选一（无效化 / 四名战鹰）；战鹰按普通 [反应] 入链结算。
  - **雷克塞 `sfd-029`**：非手牌打出的 [急速] 光环接入指示物、废牌堆、展示、待命翻开、
    影分身、牌库顶预知打出、放逐区打出等路径。
- 详细清单：`reports/card_effect_audit_20261202.md`。
- 回归：`tests/verify_card_fixes_20261202.gd`（143 断言全过）。

## 2026-11-25 需支付符能的弹窗选项接入符能图标

- 选项文案里的 `[C]` / `[A]` 原位替换成对应领域符能图：
  `[C]` = 来源牌自身领域（多色卡把它的每个领域都显示出来，不退化成彩虹）；
  `[A]` / 未指定领域 = 任意色彩虹。没有占位符但明确要付符能的选项，
  图标插在「支付 / 回收」后面。
- 覆盖：通用 `choice`（鲁莽的发明家 `[C]` → 紫符能、便携传送门、迅捷斥候待命费用、
  艾娃待命牌等）、额外费用、废牌堆重播 / 回响重复、法盾、`spell_mode`；
  手动支付页的符能段也显示对应领域图标。
- 法力 `[1]`（横置符文）不挂符能图标——只有「回收符文」才是符能费，
  避免把法力费误读成符能费。
- 回归：新增 `tests/verify_power_icon_options.gd`（22/0）；
  `verify_manual_pay_cardface` 内联替换 PASS；`ui_smoke` / 手机布局 PASS。

## 2026-11-25 防守方打赢战斗并夺下战场 → 计征服分

- 战报 `battle_20261125_124651`：对手回合「诱人仙灵」把玩家「劫」拉进无主的
  沙蚀墓穴；守方打赢、控制权归玩家，但只拿到下一回合开始时的据守 +1，
  缺少战斗结束时的征服 +1。
- 根因：战斗/对决收尾的补记分固定按「攻方」判定；守方胜出导致控制权归守方时
  `control[bf] == atk` 不成立，整段跳过。
- 修复：战斗收尾（法术对决、开战触发重入、伤害预览确认、学院展示、恶意收购）
  统一改为按战斗后的**实际控制方**与战前 control 比较补记征服分；
  伤害预览挂起时把口径 `score_side = -2` 写进 ctx，确认伤害后结算。
  与 FAQ「防守突袭也能征服」一致。
- 回归：新增 `tests/verify_conquer_defense.gd`（17/0：热座、AI 伤害预览、
  原本控制不重复计分、攻方征服）；`diag_conquer_duel`、
  `verify_new_decks_fixes_20261121`（93/0）、`sim_smoke` PASS。

## 2026-11-25 敌方经验读数移到对手 0 分节点上方

- 双方积分轨左右镜像：我方 0 在底、敌方 0 在顶。旧布局把双方经验都放在轨底，
  敌方「经验 N」因此落在 8 分端，容易误读成对手比分或我方信息。
- `_build_one_rail`：敌方经验徽章改贴 0 分节点上方；我方轨保持轨底
  （紧贴自己的 0 分节点）。
- 同时去掉「你的积分 / 对手积分」两行说明文字（维护者 2026-11-25：
  经验附近不要这两行字）。经验徽章保留阵营色描边区分归属。

## 2026-11-25 虚空掠夺者 [T]：人类先弹二选一，不可用项暗置

- 人类按传奇 [T] 一律弹「消耗 1 经验给 [增益] / 消耗 2 经验把休眠友方移回基地」
  二选一，不再按经验值替玩家自动挑一项。
- 经验不足 / 没有合法目标的一项：按钮暗置不可点，按钮文案与 tooltip 写明原因
  （`option_disabled` / `option_hints`，触屏也能看到）。
- 两项都不可用时不弹窗；`legend_t_block_reason` 直接给出「经验不足 / 场上没有单位」，
  传奇按钮置灰。
- 「给予一名单位 [增益]」按卡面字面敌我都能选；只有唯一目标（包括只有敌方单位）
  时人类直接结算，不再落到 AI 的「只挑友方」分支。
- AI 仍按原优先级执行（能移回基地就移回），无交互路径不弹窗。
- 回归：`tests/verify_khazix_t_choice.gd`（52/0）、`verify_legends`（110/0）。

## 2026-11-24 暗中破坏 / 力量箴言：选牌浮层摊开对手整手手牌

- 卡面是「对手展示手牌，再由你指定一张回收」，旧浮层只列筛选后的候选
  （暗中破坏只剩非单位牌），玩家看不到对手其它手牌。
- `enemy_hand_recycle` 待决新增 `reveal`（整手快照）与 `filter`；选牌浮层改成
  网格一次摊开整手：符合条件的可点，单位牌 / 异领域牌灰显并给 tooltip。
  手牌 >4 张自动多行、>8 张缩成 6 列小卡，避免横向滚动在手机上滑不动。
- 没有合法候选时（效果落空）也在战报里列出对手整手牌名。
- 回归：`tests/verify_khazix_deck_fixes.gd` E3 增补「reveal 整手快照」。

## 2026-11-24 四套标准卡组逐卡复核：派克 / 洞察箴言

- **派克 `unl-028-219` / `unl-028a-219`**：效果表只有 `[待命]/[游走]`，
  「可选支付 `[C]` → 活跃 + 本回合 `[S]+2`」整段漏接。已补
  `extra_cost {power_any:1, optional:true}` + `on_play_if_paid [ready_self, buff_self_s 2]`；
  人类玩家弹可选费用确认，AI/无头能付则付。回归 `tests/verify_extra_cost.gd` T24（99/0）。
- **洞察箴言 `ven-061-166`**：卡面「支付此法术的费用时，无视 `[法盾]`」未接。
  已加 `ignore_spell_shield`，`_prechain_choose` 的单目标/多段/AI 法盾判定统一跳过；
  目标带 `[法盾]` 时不再弹「回收符文支付法盾」。回归
  `tests/verify_decree_insight_shield.gd`（7/0）。
- 同批核对：Back Off 的「仅手牌打出抽牌」、Thrill of the Hunt 的放逐即回场、
  Lillia 的起点精灵、Decree of Focus 的目标限制均与卡面/现状一致。
- **沙蚀墓穴 `ven-164-166`**：不再「只要法术能指定友方就减」；改为目标确定后减免。
  反应/预选目标已知时付费当场减 [A]；主动施法先付全费，目标选定后退还 1 符能
  （`_sandswept_refund`）。回归 `tests/verify_sandswept_tomb.gd`（18/0）+
  `verify_bf_ven_cost.gd`（16/0）。

## 2026-11-24 移动触发先于战斗结算（彗 +3 没进战斗预览）

战报 `battle_20261124_113956`：彗 移动进战场 B，触发弃置单位 → 本回合 [S]+3；
但「战斗结算预览」弹出来时攻方是 5（加之前的战力），真正的战斗随后按 8 结算。

- **根因**：移动落点在 `move_unit` 里先走 `_finish_attack_entry` 开 Showdown，
  而「当我移动时」的触发（`_comet_on_move`）挂起的是弃牌选择（`pending_discard`），
  要等玩家选完才结算，于是预览/对决按触发前的战力快照。
- **修复**：`_finish_attack_entry` 在 `_battle_in_progress()` 之外，若还有未处理的
  玩家选择（弃牌 / 选目标 / 看顶 / 换张 / 额外费用，见 `_pending_choice_open()`），
  同样把本场战斗压入 `pending_battles`（「战斗待发生：等当前选择结算」）。
  选择结算后由 `_chain_tick` → `_process_pending_battles` 按新战力开战，
  预览与对决都用 +3 后的数值。AI / 无头路径本来就在 `_comet_on_move` 里同步结算，
  行为不变。
- 回归：新增 `tests/verify_combat_preview_comet.gd`（14）：移动后先排队不开战 →
  弃单位 +3 → 推完对决后 `pending_damage.ctx.ap == 8` 且快照里的彗 `eff_might == 8`。
- 相关套件全过：`verify_combat_confirm` / `verify_damage_assignment` / `verify_comet_ui` /
  `verify_squad_move` / `verify_enemy_bf_deploy` / `verify_noncombat_duel` /
  `verify_damage_order` / `verify_combat_effects` / `verify_combat_end_turn` / UNL 全批。

## 2026-11-24 领域数据一致性（「鳄鱼卡组要回灵光符文」复核）

昨天把 RAD 的 36 张卡按卡图修正了 `domains`，但**派生字段**（`power_domain` /
`domain_labels` / `domain_colors`）与**预组卡池**没跟上。今天全量复核后修复三类：

- **派生字段**：`data/godot_game_data*.json` 全部卡牌 `power_domain ∈ domains`、
  `domain_labels / domain_colors` 与 `domains` 一致。复核时只剩一处真问题：
  **恶意收购 `sfd-202-221`** 卡面是灵光 + 序理双色（右下角两个领域图标、
  费用胶囊蓝金双色），`domains` 却只有 mind。已同步 `godot_game_data_sfd.json` /
  `cards.json` / `cards.csv` 为 `mind + order`（卡面的灵光符能费用不变）。
- **RAD 预组（基础池 + 9 传奇变体）**：`legal` 标记与 `deck` 是旧领域快照生成的，
  共 62 张越界卡留在主牌里（如 发条魔灵 卡组带炽烈的能量聚合体）——这些卡要回收的
  颜色在符文牌堆里根本不存在。现按 `build_rad_data.py` 的口径原地修复：
  重算 `legal`（同步 Unit 的 impl 文案）、越界牌换成同池合法的同卡型/费用最接近者
  （允许同名 ≤3 副本）、符文牌堆按主牌符能需求重算配比。工具：
  `node tools/repair_rad_pools.js [--check]`。
- **回归**：新增 `tests/verify_domain_data.gd`（派生字段 / 13 个预组卡池 / 11 套导入
  卡组的身份·符文覆盖·同名上限 + 两处定点数据），9000+ 断言全过；
  `verify_rad_pools`（合法卡口径改为「同名≤3 副本」）、`verify_rad` T8（[获得] 进池
  后不再看 ready_runes）、`verify_seed_package_data`（11 套 / 20261123b 标记）、
  `verify_new_decks_fixes_20261121`（暴怒箴言已不可被无效化，反制靶子改成星落）同步更新。

- **多色卡的符能费用（2026-11-24 补齐）**：规则 135.2.e.6.c——双色卡的 [c] 可以用其
  **任一**领域的符能支付（距破之舞 [1][c] → [g] 或 [p] 均可；恶意收购 2 点 → 2 灵光 /
  2 序理 / 1+1）。实现：新增 `domain_key_of()`（卡有多色领域时返回 `"a|b"` 键），
  校验 / 支付 / 池扣减 / 手动回费 / 提示文案全部按「两种颜色任选」处理
  （`field_runes_of` / `available_power` / `power_pool_for` / `_consume_power_pool` /
  `spend_runes` / `_pay_single` / `_cost_affordable`）；`[急速]` 的额外符能同理
  （805.1.b.1），无特性单位按 [a] 任意色付（805.1.b.2）。数据里的 `power_domain`
  仍是单色原值（工具/测试取「主色」用），卡牌的「[C] 口径」费用在构建时就地折算成键。
  卡组符文配比 `DeckStore.power_need_of()` 把多色卡的需求在两色间等分。
  回归 `tests/verify_dual_power_cost.gd`（15）。

## 2026-11-23 法力池 / 符能池（资源产出与支付口径）

按 Core Rules 164.2 / 166 / 204.4.b.1，符文产出先进「池」、不绑定在符文上：

- **新增状态**：`mana_pool` / `power_pool`（domain → 点数，`any` = [C]/[A]）/
  `duel_mana_pool`（皎月对决专用）。回合交界处双方清零，不跨回合保存；
  对决结束时额外清空 `duel_mana_pool`。
- **产出**：横置符文 → 法力 +1；回收符文 → 符能 +1（按领域）；
  回收「活跃」符文 → 符能 +1 且法力 +1（等价于先横置再回收）。
  [获得]（`add_resource`）改为直接进池，不再从符文牌库召出符文——
  修复皎月 [T] 凭空飞出一枚活跃符文、且符文牌库空时技能发不出的问题。
- **支付**：`spend_runes` / `_pay_single` 先扣池，池不足才横置/回收符文；
  可打出校验（`play_block_reason` / `_cost_affordable` / `can_pay_haste` /
  传奇与装备费用检查）同步把池计入可用资源。
- **UI**：战斗页符文区新增「池 法力 N · 符能 N」读数（对决专用单独标注），
  对手符文栏同步显示池；tooltip 说明产出与清零规则。
- 回归：`tests/verify_resource_pools.gd`（22）；更新
  `verify_new_decks_fixes_20261121`（皎月段）、`verify_ven` T5、
  `verify_card_fixes_20261123`（荒漠屠夫段）。

## 2026-11-23 卡兹克卡组效果补完

审计「导入 · 虚空掠夺者」39 主牌 / 10 备牌后修正 4 处：

- **卡兹克 `unl-143-219`（卡组英雄）**：原误挂「打出时获得 2 经验」，改为与异画
  `unl-143a-219` 一致——进攻或防守时此处敌方落单 → 本回合 [S]+2 并获得 2 经验
  （`on_attack_defend_solo_enemy`）。
- **派克 `unl-145-219`**：补上异画已有、主卡缺失的「每回合一次，在战场上时敌方
  单位被摧毁 → 打出一个休眠「金币」」（`on_enemy_destroyed_gold_once`）。
- **暗中破坏 `ogn-156-298`**：由「对手弃 1 张」改为卡面口径——对手展示手牌，
  你指定一张非单位牌，对手将其回收。复用 `enemy_hand_recycle_calm`，新增
  `filter: "non_unit"` 筛选（`BattleSim._apply_spell`）。
- **雷恩加尔 `unl-120-219`**：移除卡面没有的 `hunt: 2` 与 `assault_if_enemy_alone: 2`
  （同名 `ven-179-166` 与官方卡面均只有 [伏击] 两条）；`verify_unl` T18 改为校验
  「无敌方落单加成」。
- 回归：`tests/verify_khazix_deck_fixes.gd`（13）。

## 2026-11-22 全局备牌（BO1 赛前换备）

- 人类侧：AI / 热座都会弹「备牌调整」。热座双方各换一次（先手方先换，
  锁/跳过后把窗口交给后手方），换备窗显示对手卡组名 + 传奇。
- AI 侧：有对局攻略表按表；没有表、或表上的牌不在备牌区时走通用规则——
  换入 2–3 张备牌，换出「同卡型、费用最接近」的多余主牌，主牌张数与曲线不变。
- UI 路径（`defer_deal`）引擎不替人类换备，「跳过」就是不动牌；
  无头推演（未 defer_deal）两侧都自动换备。
- `BattleSim.set_side_deck(s, ids)` 支持改任意一侧；`set_player_deck` 保留为 side 0 别名。
- 回归：`tests/verify_sideboard_global.gd`（23）、`tests/verify_sideboard_ui.gd`（13）。

## 全卡池效果缺口审计（2026-11-17）

旧 `audit_effects_full.gd` 只遍历默认 39 张构筑（`CardDB.bundle()`），`play=false`
的 OGN 卡会被跳过，导致「全池缺口清零」的结论不成立。新增
`tests/audit_universe_missing.gd`，用 `DeckStore.legend_bundle(..., "wild")`
的运行时全卡池逐张检查。

- 初次结果：**98 张可打出且有文本的卡效果表为空**（其中 7 张是纯关键词卡）。
- 本轮已补：
  - 14 条同文本重印别名（凯特琳 / 卡尔玛 / 娑娜 / 德莱厄斯 / 提莫 / 沃里克 /
    维克托 / 阿狸 / 黑默丁格）；
  - 7 张纯关键词卡（宝石巨像 / 帕卡幼崽 / 强强魄罗 / 慎 / 日耀卫队 /
    莽莽魄罗 / 躁烈的副官）；
  - 千尾监视者、约德尔教官、警觉的哨兵、侦察飞鹰、机械戏法师、美味仙灵。
- 2026-11-17 收尾：**72 张全部补上**，全卡池审计当前为 **0 缺口**（纯关键词 0）。
  明细/重跑：
  `reports/effect_audit_universe.txt` /
  `godot --headless --path . --script res://tests/audit_universe_missing.gd`。
- 本批新增的引擎钩子：光环（增益盟友 +N / 据守加分 / 独自战斗 / 被眩晕敌方 -N /
  指定标签费用减免 / 法术费用减免 / 壁垒光环）、进攻触发（等同战力伤害 / 此处伤害 /
  此处 AoE / 活跃敌方加成 / 免费打出待命牌）、移动触发（首次移动唤醒其他物体 /
  到战场生成随从）、施法/装备/眩晕/首个友方死亡/对手移动/友方打出等触发。
- 需要选择的地方已改为真实浮层（2026-11-17「去掉近似，该选择的时候选择」）：
  卡莎（废牌堆法术）、奇亚娜（抽牌/符文）、厄运小姐（唤醒单位/传奇/符文）、
  自适应机器人（摧毁哪件装备）、玛尔扎哈（摧毁哪个友方单位/装备）、
  均衡僧侣（两名友方）、竞技场新人（另一名友方）、大副（哪名单位）、
  龙骑兵（哪个敌方）、食肉蛇藤（哪个敌方）、烈阳盾卫/首领（眩晕/摧毁哪个）、
  布里茨（拉哪个敌方，可取消）、阿不思/野爪（消耗几个增益）。
- 「任意数量」也已改为真实选择：
  - **艾娃**：进攻触发时挂起 showdown，浮层列出所有 [待命] 手牌；选一张支付 [A]
    正面打出到当前战场，或选「不打出」，选择完才继续战斗结算。
  - **海妖猎手**：打出前浮层列出「消耗 0..N 个 [增益]（费用 -N）」，按所选数量
    真实扣费并消耗。
  - **莱卓斯指挥官**：打出前逐次选择要摧毁的友方单位/装备（可连续选多个），
    「完成选择」后按摧毁数量减费并进入正常支付；也可取消打出。
  - **天顶之刃**：眩晕目标与「是否移动一名友方过去」两步都由玩家决定。
  - **前来相助**：先选要从手牌减费打出的单位（可跳过），再选己方战场落点。
  - **追猎雪狼**：打出前选择要摧毁的指定属性友方单位（可取消打出）。
  - **巴德**：勾选任意数量基地单位 → 选一处开放战场移动。
  - **便携传送门**：部署后可选「支付 [C] → 让此处一名单位变为活跃」。
- 卡片级补完：
  - **符刃铁砧** `rad-012-167`：打出/被摧毁时放逐牌库顶，进入 `anvil_pocket`；
    在「你的下个结束阶段」前，快捷操作区出现「打出放逐牌 (N)」按钮，
    打开浮层选择打出（支付费用）或保留；`[2]+[C] [T]` 摧毁自身。
  - **梅尔** `ven-069/069a`：`[强化3]`、`[已强化]` 法术/技能不可被无效化、
    减益额外 `-1` 均已接入。

## 2026-11-19 战报现场修复

| 项 | 问题 | 处理 |
| --- | --- | --- |
| `[灵便]` 装备（长剑 / 布甲 / 挑战护手 / 旋转飞斧 / 守护者之盾） | 打出时走 `[装配]` 流程并收 `[C]`，付不起就留在装备区 | 手牌打出 = 选目标/基地 → 作为「打出」链项上链 → 结算时进场并直接贴附；不支付 `[装配]` 费；`[反应]` 可在响应窗打出；被反制则不进场（`verify_nimble_attach` 39） |
| `[伏击]` 单位（伊焚娜 / 蔚 / 波比 / 雷恩加尔等） | 战报 T4 进攻开战时响应窗显示「0 张可用」，手牌里的 [伏击] 单位点不出来：响应窗只列法术/灵便装备，`cycle_react` 也拒绝单位；且 `duel_active` 的「只有 [迅捷]/[反应] 可打出」门禁把伏击单位拦下 | 响应窗把 `vanguard` 单位列为可打出，并作为 [反应] 牌真实走 `play_card` 管线打到「有己方单位的战场」；多落点先选战场（`ambush_bf`），打出后再问防守方/进入战斗结算。同时修正 `_timing_flags` 把伏击说明括号里的「作为[反应]牌」误当成独立 [反应] 标记（`verify_vanguard_react` 21） |
| 多段伤害目标口径 | 星落被误当成「必须不同目标」；星芒 / 透体 / 风箱口径混用 | 星落允许同目标两段；星芒凝汇 / 透体圣光 / 风箱炎息用 `exclude_prev`（单次施放内不可重复）；`[回响]` 第二次施放可再次选中已打过的单位；比港点同单位 = 取消（`verify_multi_same_target` 21 / `verify_echo_multi_target` 25） |
| 破败修道院 | 选发确认后弃牌浮层与 `pick_panel` 叠层 | 打开弃牌浮层时同步收起 `pick_panel`（`diag_bf_optional` 21） |
| 挖机传奇展示 | AI 侧展示 / 选择瞬间结算，玩家看不到两张牌；付不起的另一张被直接过滤，表现为「只有一张可选」 | 增加只读展示窗：亮牌 1.25s → 亮出选择 1s → 结算；待决携带完整 `cards`。玩家侧两张都显示：付得起的可点，付不起的灰显禁用，tooltip/战报写明「费用不足（需要 X 法力…）」（`verify_reksai_ui` 37） |
| 妖姬映像 | AI 把 0[S] 映像移回基地；战报显示「」 | `[瞬息]` 单位跳过基地落点；`unit_name()` 回落复制体卡名（`verify_ai_mirror_and_basebox` 4） |
| 基地选定框 | 对手基地装备也占用我方框的装备预留宽度 | 只按本侧基地装备计算（同上测试） |
| 无极剑圣「入门」导入 | 官方英文名省略 ` - Starter` / 中文「名+副标题」连写解析失败 | `resolve_legend_name` 增加别名兜底；传奇未解析时不再逐张报默认传奇颜色错误（`verify_deck_import` 63） |
| 魅惑妖术 `ogn-043-298` | 移动敌方战场单位只改 `col/row` 没写 `loc` → 看起来「没有效果」；且强制回基地 | 选敌方单位 → **选位置（基地或另一处战场）→ 强制移动并横置**，不再必须回基地；`move_base` / `steal` 统一走 `_move_unit_to_base()`（同步 loc）（`verify_poster_charm` 22） |
| 演出海报 `rad-116-167` | 已部署装备不在 `gear[s]`，征服此处不触发召随从；[1] 费用被静默免掉；部署卡压战场中央 | `_rad_hook` 纳入同侧同战场的 `deployed` 装备；`spend_runes` 只有带 id 的真实卡牌走动态费用；部署装备渲染我方贴左 / 对手贴右（`verify_poster_charm` 19） |
| AI 据守剥夺 | 空场征服永远压过稳赢进攻，放任对手据守 | 所有档位移动评分 +55；训练型 / LLM 用 `ai_guard_move()` 兜底（`verify_ai_tempo` 12） |
| 挖机挖出的 [部署] 装备 | 「展示牌免费打出」手搓装备对象塞进装备区，绕过 `_enter_gear` → 演出海报停在基地、没有战场落点 | `_play_revealed_free` / `_play_revealed_paid` 的装备分支改走 `_enter_gear`：`[部署]` 照常弹战场选择（`verify_revealed_gear_deploy` 3） |

## 2026-11-21 战报现场修复

| 项 | 问题 | 处理 |
| --- | --- | --- |
| 决斗架势 `ogn-046-298` | 卡面「如果它是你在该处唯一控制的单位，额外 +[S]1」没实现，目标也没限定友方；与拉文布鲁姆学生联动时少 1（应 5 实际 4） | `buff_s` op 增加 `solo_extra` 与 `scope=own`：目标为该位置唯一友方时再 +1；学生触发后 2（基础）+2（架势）+1（学生）= 5（`verify_en_garde_solo` 14） |
| 专家 · PPO 直接结束回合 | 战报 T2：AI 基地有一名活跃 2[S] 单位、两处战场皆空且未计分，PPO 却选 end，白送一个征服分 | 学习型档位（PPO / BC / 打分器 / 外部策略）共用 `ai_guard_end()`：存在「空场白拿分」的走位时禁止 end，改走该走位（`verify_en_garde_solo` 4–6） |
| 交互伤害分配漏征服分 | 人类确认战斗伤害的新流程把 showdown 推迟到 `confirm_damage_assign`；调用方在 `showdown()` 返回后立刻按控制权计分 → 控制权还没翻，征服分与卡莎的征服抽牌一起丢失（`verify_effects` T6） | 需要补记的路径把 `score_before` / `score_side` 写进 `pending_damage.ctx`，由 `_finish_showdown` 在控制权重算后补 `try_score`；覆盖对决收尾与开战触发重入两条路径（`verify_effects` 10/10、`verify_damage_assignment` 24/0） |
| 烟幕弹/减益浪费 | 进攻方已经打得过（3 vs 2）仍交烟幕弹；`_debuff_fight_value` 只看活跃单位，把刚移动后横置的进攻方算成 0，战斗中的估值整体失真 | 战斗中（`pending_combat_showdown` 指向该战场）把攻击/防守单位全部计入；「保单位」分支只在本来打不过/平手（`my_might <= foe_might`）时才计收益，已经打赢不再为空放买单（`verify_ai_smoke_tempo` A–D/A2） |
| 剑圣先手有 2 不上战场 | 学习型策略在「基地有活跃单位、两处空场未计分」时仍可能选 `end`；旧 `ai_guard_end` 在策略选完后覆盖，训练轨迹与实际动作不一致 | `enumerate_actions` 在存在空场抢分走位时不再把 `end` 列为合法动作；`ai_guard_end` 保留给外部策略/LLM 兜底（`verify_ai_smoke_tempo` E–F、`verify_decision_interface` 20/0） |

## 2026-11-21 新导入卡组效果修复（放逐之刃 / 皎月女神）

| 卡 | 问题 | 处理 |
| --- | --- | --- |
| 祸心陌客 `rad-107-167` | `bounce_if_bf_four` 只在效果表里定义，引擎从不读取；打出后只有 [待命]，没有「≥4 单位处弹回敌方」 | 改为 `on_play` op，实现真实浮层：仅列出「该处总数 ≥4」的战场上的敌方单位；可跳过，选后返回其手牌 |
| 劫·落影无声 `ven-112/112a` | 只挂 `quick` + `assault:4`：缺「征服召影分身」与「[迅捷][1][C] 与影分身互换」，且 `assault:4` 会误让劫本人获得 [强攻4] | 移除自身 assault；新增 `on_conquer_spawn_shadow_clone`（基地 0[S] 影分身，带进攻放逐废牌堆→[强攻4]）与 `unit_t` 互换；`unit_t` 允许 [迅捷] 在法术对决中使用 |
| 缄默术 `rad-041-167` | 只有 `reaction: true`，不在 `COUNTER_SPELLS`，打出后什么都不做 | 加入 `COUNTER_SPELLS` 并新增 `min_power` 过滤：只能反制符能费用 ≥2 的法术 |
| 纳什男爵 `unl-147-219` | 只接了 `baron_pit`，缺「无法被敌方法术/技能指定」与「其他友方 +2[S]」 | 与 `unl-238` / `unl-147a` 对齐，补齐 `untargetable_by_enemy` + `aura_might_plus: 2` |
| 锐雯·断剑之誓 `rad-043/043a` | 三选一只实现了「获得 [增益]」 | 新增 `exhaust_modes`：获得增益 / 消耗增益眩晕敌方 / 消耗增益变为活跃；每回合每个模式只能用一次，人类走浮层、AI 自动 |
| 闪现 `ogs-011-024` | `move_base` 只处理单目标且未传 `scope`，可移敌方、只能移 1 名 | 新增「最多 N 名友方」多步选择：仅列己方战场单位，可少选，选满/点完成收尾；单目标 `move_base` 也补传 `scope` |
| 劫·禁忌之影 `ven-023/023a` | 只挂 `assault:4`（实际属于影分身） | 与 `ven-169` 对齐为「弃 1 张手牌 → 打出 0[S] 影分身」；`optional_discard_spawn_token` 改用真正的「影分身」指示物 |
| 极速反制 `sfd-045-221` | 反制目标检查只认友方战场单位，不认友方装备 | 法术指向装备时上链前真实选择目标，链项记录 `target_gear_uid`；仅当真实目标是响应者装备时才可反制；AI/无交互路径也自动选定并记录 |
| 换换乐 `sfd-145-221` | 自动挑一对「一友一敌」，玩家不能选，也不能两友/两敌 | 人类改为两步 `pick_chain`：任意两名单位，第二步只列与第一名同战场者；AI 仍自动取收益最大的一对（`swap_might_pair`） |
| 鲁莽的发明家 `rad-105-167` | 变为休眠时二选一被自动决定 | 改为 `exhaust_choices` 真实浮层：金币 / 支付 [C] 抽 1；付不起 [C] 时只列金币；AI 保持「付得起就抽」 |
| 菲兹 `sfd-140-221` | 从废牌堆自动挑一张打出，玩家无法跳过/选择 | 人类弹出废牌堆法术列表 + 「不打出」；AI 按可支付法术的法力费用从高到低估值选择 |
| 放逐之锋 `rad-150-167` | [装配] 只支持付 [A]，没做「或让一名友方单位休眠」 | 人类先选「支付 [A] / 让友方休眠」；选休眠后再独立选择一名未休眠友方单位休眠作为费用（不必是宿主）；AI 付得起就付，否则自动休眠战力最低的未休眠友方 |
| 放逐之锋 `rad-150-167` | 贴附期间只加了 [S]+3，漏了官方原文的 [游走]（Ganking），宿主无法跨战场 | 效果表补 `equipped_wander: true`；`unit_wander_ok` 既有装备分支直接生效，移动/AI/提示同口径 |
| 专注箴言 `ven-040-166` | 目标限制未实现，可给任意友方 +4 | 新增 `ven040_target`：目标须正在当前战斗对决中且该处有敌方炽烈单位，或本回合被敌方炽烈法术指定过；预选/UI/AI/`_do_target` 四处同口径过滤 |
| 皎月女神 `unl-234-219` | `showdown_only` 只写日志，+1 法力实际不受限制；后改为召出 duel_only 符文，但符文牌库空时技能发不出、且会凭空飞出一枚活跃符文 | [T] 仅可在法术对决中发动；[获得][1] 进入 `duel_mana_pool`（2026-11-23 池规则），不再依赖符文牌库，对决结束（`_end_duel`）时清空 |
| 黛安娜·皎月化身 `unl-079a-219` | 「此处」按「她位于任一战场」近似，即使对决发生在别处也会触发 | 必须有明确的对决战场（战斗 / 非战斗争夺），且黛安娜位于该战场；无战场上下文的全局法术对决不触发 |

## 2026-11-21 装备贴附关键词复检（放逐之锋同类）

以官方 CMS 数据 `data/_raw_cards_live.json` 的 `effect` / `mightBonus` 为基准，对全部 43 张可装配装备逐张比对后补齐：

| 卡 | 官方贴附效果 | 处理 |
| --- | --- | --- |
| 海克斯饮魔刀 `sfd-102` | [法盾] | 新增 `equipped_spell_shield`，`spell_shield_cost` 计入宿主 |
| 锯齿短匕 `sfd-009` | [强攻2] | 新增 `equipped_assault`，战斗进攻方加成计入 |
| 纳祖芒陀斧 `rad-071` / 布甲 `sfd-064` | [坚守2] | 新增 `equipped_defender`，防守时计入 `_eff_might` |
| 多兰之盾 `sfd-033` / 守护者之盾 `rad-123` | [壁垒] | 新增 `equipped_bulwark`，`_is_bulwark_unit` 统一判定 |
| 舒瑞娅的安魂曲 `sfd-192` | 你在此处的单位获得 [游走] | 新增 `equipped_aura_wander_here`，`unit_wander_ok` 按宿主所在战场给同方单位 |
| 破败王者之刃 `sfd-178` | +4[S] | 补 `equipped_might_plus: 4` |
| 灭世者的死亡之冠 `sfd-191` | +3[S] | 补 `equipped_might_plus: 3` |
| 枯萎战斧 `unl-019` | +4[S] | 补 `equipped_might_plus: 4` |
| 灵魂之剑 `unl-039` | +1[S]；[等级3] 再 +1 | 补基础 +1 与 `equipped_might_if_level` |
| 牧人的传家宝 `unl-158` | +2[S] | 补 `equipped_might_plus: 2` |
| 海克斯科技护手 `unl-188` | +3[S] | 由 +2 修正为 +3 |

回归：`tests/verify_equip_keywords_20261121.gd`（18 / 0）。

仍待办的「贴附后触发式」装备（当前效果表只有数值，触发未接）：
反曲之弓 `sfd-016`、阿瑞昂的陨落 `sfd-030`、残暴之力 `sfd-042`、守护天使 `sfd-051`、
海克斯注力刚壁 `sfd-073`、云游图鉴 `sfd-086`、Z型驱动 `sfd-090`、狂徒铠甲 `sfd-108`、
三相之力 `sfd-115`、碎骨棒 `sfd-118`、多兰之戒 `sfd-124`、萃取 `sfd-134`、
临终仪式 `sfd-150`（装配费用也应为「回收两张」）、先锋之眼 `sfd-153`、神圣剪刀 `sfd-172`、
炉火斗篷 `sfd-190`、枯萎战斧 `unl-019`（回合末反噬）、海克斯科技护手 `unl-188`（征服抽牌）、
悬摆之刃 `ven-011`、杠锤 `ven-027`、锯齿弯刀 `ven-073`。

## 2026-11-21 全池复检：关键词 / 效果缺口收口

`tests/audit_effect_gaps.gd`（只读）复检 1176 张卡：效果表覆盖 0 缺口，但发现
关键词与文本不一致共 12 处，本轮全部修复（回归 `tests/verify_effect_gaps_20261121.gd` 41）。

| 卡 | 问题 | 处理 |
| --- | --- | --- |
| 借鉴历史 `ogn-083` / 格挡 `ogn-057` / 秘奥义 `ogn-053` / 暗刃 `ogn-213` / 战或逃 `ogn-168` / 莲花陷阱 `unl-013` | 卡面 [待命]，效果表没有 `ambush` → 不能背面朝下布置 | 补 `ambush: true`；同时让 `eff_of` 在单位表查空时回落到法术表（SPELLS/UNL_SPELLS 里的时机标记也能被待命入口读到） |
| 蕾欧娜 `ogn-238/238a` | 卡面 [坚守]（防守 +1[S]）缺失 | 补 `defender: 1` |
| 雷爪氏族熊人 `ogn-137` | 卡面 [壁垒] 缺失 | 补 `bulwark: true` |
| 菲奥娜 `ogn-232` | 「强力时获得 [法盾]、[游走] 和 [坚守]」只接了 [游走] | 新增 `spell_shield_if_mighty` / `defender_if_mighty`（`_unit_is_mighty` 带重入保护，战力 ≥5 时生效） |
| 暗刃 `ogn-213` | 只有「抽 2」，缺「摧毁战场一名单位」 | 新增 op `destroy_unit_draw_owner`：选目标摧毁 → 其控制者抽 N；复用 `destroy_unit` 目标管线（含预选） |
| 强手裂颅 `ogn-220` | 只眩晕一名敌方，缺「同一战场的一名友方」 | 改为 `pick_chain` 两步（友方 → 同战场敌方），`then: "stun_pair"` 双眩晕 |
| 游击战 `ogn-264` | 实现成「抽 2 张」，与卡面完全不符 | 新增 `trash_standby_to_hand`（回收最多两张 [待命] 牌）+ `ambush_free_turn`（本回合待命布置免费用，撤回不返还） |
| 废物利用 `ogn-224` | 只有「抽 1」，缺「可选择摧毁一件装备」 | 新增 `destroy_gear_optional`：人类弹「摧毁哪件 / 不摧毁」浮层，AI 自动拆敌方装备 |
| 秘奥义！慈悲度魂落 `ogn-053` | 只给临时 +1[S]，缺「本回合所有增益额外 +1[S]」 | 改为 `gain_friendly`（获得 [增益]）+ `gain_bonus_turn`（本回合该方每点增益额外 +1[S]，计入战力缓存 key） |
| 帝国谕令 `ogn-221` | 实现成「所有战场单位各受 1 伤」，卡面是「本回合每当任意单位受伤直接摧毁」 | 新增 `damage_destroys_turn`：所有伤害路径经 `_lethal_or_replacement` 接入。2026-12-08 修正：非致命伤害改为把「摧毁该单位」作为触发式技能入链（`decree_destroy`，对手可响应）；战斗结果等链清空后再判定（规则 468.2）。伤害分配选择按「1 点即可摧毁」计算，1 点伤害也能自由选目标 |

「本回合」类临时规则（秘奥义 / 帝国谕令 / 游击战）在 `end_turn` 时统一失效——
`turn` 只在每轮推进，不能靠它自然过期。

## 2026-11-21 维护者现场反馈（金币 / 男爵 / 待命计入打出）

| 项 | 问题 | 处理 |
| --- | --- | --- |
| 「金币」指示物 | 只有生成逻辑，没有主动技能——活跃金币点了没反应，也不能抵符能 | `activate_gear` 新增金币分支：**[反应] — 摧毁此牌，[T]：[获得][A]**（官方规则 187.5；[T] 是横置，**不另收法力**——早先误把符号 [e] 读成 energy 多收 [1]，2026-11-25 修正；[A] 入库 `coin_power`，可在 `play_block_reason` / `spend_runes` 抵付**任意卡牌 1 点任意色符能**，回合结束清空）。支持 [反应] 时机（对手回合/响应窗可发动）。人类支付时金币 [A] 的用法由「手动回费」开关决定：**手动模式**下符能弹窗单独列出金币筹码，由玩家决定用几枚（不点不动用；非弹窗路径如响应窗仅在符文不够时兜底）；**自动模式**优先用金币 [A]（因本回合不用会过期） |
| 纳什男爵 + 放逐之刃 | 男爵从基地经自身技能进场到「男爵巢穴」（受控战场）后仍是休眠 | `baron_pit` 在巢穴进场并确立控制后，若拥有「放逐之刃」且该战场受控 → 改为活跃进场（「打出到你所控制的战场」口径） |
| 翻开 [待命] 不计入「打出」 | 星界灵鹭等「你打出每回合首张卡牌」类效果不触发；[鼓舞]/连击条件也不认 | 法术/装备/单位三条翻开路径统一补 `_note_card_played` + 出牌计数 + `_trigger_second_card_play`；交互模式下星界灵鹭按触发式技能入链，对手可响应 |

回归：`tests/verify_coin_baron_ambush_play.gd`（18 项）。

回归：`tests/verify_new_decks_fixes_20261121.gd`（87 项，含交互模式上链后弹选择、缄默术响应窗入口、劫多影分身选择、换换乐两步选、装备双费用、专注箴言目标过滤、皎月临时符文、黛安娜此处判定、极速反制真实装备目标与人类预选）；相关旧回归 `verify_rad_all` 43 / `verify_extra_ven1` 79 / `verify_extra_ven4` 139 / `verify_extra_ven5` 141 / `verify_deck_import` 63 / `verify_alt_variants` 43 / `verify_batch12` 108 / `verify_batch13` 73 / `verify_batch15` 63 / `verify_effects` 10 / `verify_effects2` 10 / `verify_legends` 110 / `verify_combat_effects` / `verify_extra_sfd1` 208 / `verify_extra_sfd2` 152 / `verify_extra_sfd3` 116 / `verify_extra_sfd8` 64 / `verify_extra_sfd9` 28 / `verify_faq` 31 / `verify_missing_errata_cards` 17 / `verify_trigger_chain` 7 全通过。

## 运行时效果修复（2026-11-17 · 维护者反馈「技能没生效」）

| 卡 | 问题 | 处理 |
| --- | --- | --- |
| 星籁歌姬 `rad-174-167` | 可选减费「休眠我 + 3 名友方单位 → 本法术费用 -2」只改了 `spell_c["energy"]`，被 `spend_runes` 按卡面重算覆盖 → 照样付满费；且 `play_block_reason` 不认这笔减费，短法力时根本点不动 | 减 2 改走 `spend_runes(..., discount=...)` 真少付；可打出性按「会付减费」算（`_siren_discount_available`，与浮层同一口径）；放弃减费时 `_play_spell` 补一次真实费用校验，付不起就取消打出（2026-11-24） |
| 好东西 `rad-106-167` | `RadEffects` 声明了 `rad_discard_draw`（弃 1 抽 3），但 `_apply_rad_op` 没有对应分支，只会打一行「尚未实装」→ **技能完全没生效** | 新增分支：手牌为空直接抽 3；否则 `_queue_discard(d=1, then_draw=3)`；装备 on-play 也改为入链（见下） |
| 部署装备（演出海报 / 好东西等） | 部署目标与 on-play 效果同时挂起，效果先于战场选择结算，且可能覆盖部署浮层 | 改为「先选战场完成部署 → 再把 on-play 效果入链」；`演出海报` 部署后弹出支付 [1] 出随从，`好东西` 部署后弃 1 抽 3 |
| 指向法术（星落 / 训练有素及同类） | 预选目标阶段链窗尚未打开，指向线没有起点 → 玩家看不到线、也不知道该确认谁 | 线起点退回该侧手牌区中心；多段目标每选一个提示「已选 x/y，请继续」；补齐 `stun / move_base / destroy / steal / banish / damage_marked / assault / damage_double / banish_replay / ready_unit` 的上链前选目标 |
| 星界灵鹭（大鸟）`ven-044-166` | 触发直接改折扣、没有上链，对手无法响应（维护者口径：必须上链） | 改为触发式技能入链（`trigger_kind=bird_discount`），链结算后才挂 -[2] / -[A][A]；无交互路径仍立即生效 |
| 荣耀召唤 `ogn-207-298` | 卡面 +3，效果表写成 +1；可选费用「消耗一个增益 → 无视费用」未实现 | 改为 +3；新增通用可选费用 `consume_gain` + `ignore_cost`：0 符文也能打，支付时消耗 1 个增益；放弃支付则按正常费用校验（付不起不打出）。2026-11-24 修：① 玩家在浮层选「支付」后原先先扣增益再重进 `play_card` 校验 → 判「法力不足」，增益白吃且牌没打出（改为通过费用校验后才扣）；② `spend_runes` 对法术按卡面重算费用，`ignore_cost` 从未真正生效（有法力时照样扣满），改为显式跳过支付；③ `[反应]` 响应窗（`cycle_react`）补齐同一套浮层与付款（`via="react"`），放弃且付不起时当场撤销响应 |
| 海兽钓钩 `ogn-242-298` | 效果表是 `damage 1` 占位，与卡面完全不符 | 实现 `harpoon`：摧毁战力最低的友方 → 翻顶 5 → 免费打出战力 ≤ 被摧毁+1 的单位 → 其余回收（自动挑选近似） |
| 卡莎传奇 [T] `ogn-247-298` | ① `spell_only` 只写日志不限制；② 走 `add_resource` 只是把场上一枚符文回收重召，符文全活跃时**等于没效果**；③ `[反应]` 被「只能在自己主阶段」卡住 | 新增 `spell_power` 限法术符能池：`[T]` 直接 +1 限法术符能（不依赖场上符文）；只可抵付法术的符能费用；`t.reaction=true` 允许对手回合发动；获得资源本身不入链（卡面明确不能被反制） |
| 风箱炎息 + 千尾监视者 | 先打 1 伤、再 -3[S] 时，4[S] 单位变 1[S] 但**不会立即死**（要等下一次 cleanup） | 减力结算后调用 `_kill_lethal_damaged()`：伤害标记 ≥ 当前战力立即摧毁；两种顺序（先风箱后千尾 / 先千尾后风箱）均验证通过 |
| 妖姬「映像」卡面 | 未复制时卡图空白/不可辨认；复制后仍显示原映像 | 未复制显示 `unl-t06`（映像）并套灰度 shader（`assets/ui/themes/grayscale.gdshader`）；复制成功后改用 `copied_from` 的卡图并取消灰度；两种状态都保留 [瞬息] 角标（`tests/verify_mirror_ui.gd`） |
| 虚空遁地兽传奇（挖机） | 原实现 `peek_draw n=1`（约等于抽 1），与「展示顶 2、放逐一张打出、其余回收」不符 | 新增 `peek2_banish_play`：展示顶 2 → 选一张放逐并支付费用打出 → 其余回收；可不打出（传奇保持活跃）；AI 自动选估值最高 |
| 以战养战 | 费用减免把「任意单位被摧毁」也算进去 | 新增按侧 `enemy_units_destroyed_turn`，只统计敌方单位被摧毁 |
| 幽灵主母 | 用了「无视法力、仍需支付符能」的路径，且没有 ≤3/≤[A] 限制 | 改为 `trash_play_unit_free`（免费打出，过滤法力 ≤3、符能 ≤1） |
| 倒转神通 ogn-080 | 近似为「无效化该法术」 | 获得原法术控制权并自动为新控制者重指目标（敌方最强 / 友方最弱），法术继续结算 |
| 翠神 unl-195 | 近似为一次性给相关单位发增益 | 真实替换战场为「草丛」（`bf_id/bf_label` + Bird/Cat/Dog/Poro/Ivern 持续 +1[S]），得分后自动换回 |
| 阿卡丽 ven-021 | 固定打终点最强敌方 | 移动时可在起点/终点任选一名单位造成 1/2 伤；人类走选择浮层，AI 自动选敌方最高 |
| 人类 UI 浮层 | 芭茹队长（抽牌/增益）、霜衣幼崽与冰谷弓箭手（支付 [1] 选目标）、坠落猫咪（宣告法术名）由代码自动代选 | 人类侧改为 `pending_target` 选项浮层（AI 仍自动），引擎侧 `gain_unit / pay_debuff / declare_ban` 动作已接通 |
| 玩家选目标被 AI 吞 | AI 回合中玩家用 [反应] 法术选目标时，`_ai_tick` 仍继续 `plan_action`，`apply_action` 内的 `_auto_resolve_pending` 把玩家的选目标一起结算 | `_ai_tick` 增加「任何玩家侧待决（目标/弃牌/看顶/额外费用/待命/重播/刀锋）→ 停手等玩家」守卫；新增 `tests/verify_ai_waits_for_player_target.gd` |

### 结算链口径（维护者 2026-11-17）

**技能或法术默认都要上链，给对手响应机会**：

- 法术：`spell_chain` 项目；
- 单位 on-play / 触发式技能：`_collect_play_triggers` → `_place_trigger_items`；
- 单位 [T] 技能：`_push_skill_chain`；
- **装备 on-play**：入链（不需要先选目标的装备）；
- **传奇 [T]**：通用表驱动 ops（`_push_legend_ops_chain`）、虚空掠夺者、魄罗熔炉、
  铁铠冥魂 / 纳祖芒荣耀 / 发条魔灵（选牌后经 `rad_op` 入链）、时间刺客、星籁歌姬 已入链；
- **触发式传奇被动技能**（`legend_trigger`）：除阶段边界事件外全部入链
  （维护者口径：基本都能被反制，反制牌按自身条件判定）；
- 无交互路径（`ui_reactions=false` 的回归/推演）保持同步结算。

仍待迁移：

- 阶段边界事件（`beginning` / `end_turn` / `hold` / `recycle_rune`）：执行点嵌在开始/结束阶段
  固定流程里，强行开链会挂起阶段流程，需先给开始/结束阶段加链式续跑；
- 爆破鬼才 [T]（先选部署战场再生成炸弹，目标选择与链的衔接需单独处理）；
- `[强化]` 状态标记（目前即时生效）；
- 需要先选目标的装备 on-play。

回归：

- 新增 `tests/verify_goodstuff_bird.gd`：19 条断言全过（大鸟上链/结算后折扣、好东西弃抽/部署/据守、传奇 [T] 上链）；
- `tests/verify_rule_behavior.gd` PART A 43/43 通过；
- `verify_effects` 10/10、`verify_effects2` 10/10、`verify_effect_gaps` 16/16、`verify_deathknell_chain` 6/6；
- `tests/verify_suspect_cards.gd` 27 条断言：风箱炎息 3 伤、荣耀召唤 +3 与「消耗增益免费用」（0 符文可打）、
  卡尔萨斯双绝念、时空裂隙打回原位、龙骑兵摧毁敌方、侦察飞鹰召符文、海兽钓钩 harpoon、
  卡莎传奇 [T] 生成限法术符能（0 符文可打法术 / 对手回合可发动）；
- 三个「既有失败」实测是**装备 on-play 上链后测试没等链结算**：`verify_batch12`（107/0）、
  `verify_batch13`（73/0）、`verify_batch15`（63/0）加了 `flush_chain()` 后全部转绿；
- `verify_extra_sfd1/2/3`、`verify_extra_ven2`、`verify_delayed_state`、`verify_ai_tempo`、
  `verify_combat_effects`、`verify_damage_order` 全过。
- 静态审计工具补了一类盲区：`rad_*` op 原来被 `begins_with("rad_")` 前缀整体放过，
  现在按「是否有同名 match 分支」逐个检查（`[1b] RAD-OPS-NO-HANDLER`），当前为 0。

## 核心机制补齐（2026-11-13 · 对照测试驱动的修复）

对照 letstcg 成就系统的规则行为断言（历史报告见 `docs/archive/rule_behavior_contrast.md`）暴露的问题逐项收口：

| 项 | 状态 | 依据 | 实现 |
| --- | --- | --- | --- |
| AI 每回合出牌上限 2 张 | ✅ 解除 | 316.5.a（主阶段任意数量自决行动） | `AI_PLAYS_FUSE = 200` 仅作熔断，资源由 `play_block_reason` 把关 |
| 燃尽 Burn Out | ✅ 实装 | 432（432.1.a/b/c、432.2、432.3.b、432.3.c.1） | `_burn_out()`：废牌堆洗回 + 对手 +1 分 + 继续抽；连锁燃尽至胜利分立即获胜 |
| 额外回合 Extra Turn | ✅ 实装 | 734–738 | `extra_turns` 队列 + `end_turn` 出队判断 + op `extra_turn`；时间扭曲 `ogn-122-298` 接入 |
| 「放逐此牌」 | ✅ 实装 | — | 法术表 `banish_on_resolve`，结算后不进废牌堆 |
| 替换摧毁（369.1） | ✅ 补齐 | 369.1 | 中娅沙漏 `ogn-077-298` 新增 `_zhonya_replace`（摧毁此牌 → 清伤害/休眠/召回） |
| 指示物标记双字段 | ✅ 统一 | — | `_spawn_token` / 炸弹 / 金币 三处同时写 `is_token` + `token` |

回归：`tests/verify_rule_behavior.gd` PART A 17 → **43 条确定性断言全过**；
全套 63 个测试套件 0 失败；20 局 AI 对局 100% 分出胜负（153 ms/局）。

## 卡组导入（2026-11-13）

- 支持构筑站导出格式：`Legend` / `Champion` / `MainDeck` / `Battlefields` /
  `Rune Pool` / `Sideboard`，英文或中文卡名、`N 卡名`、`Nx 卡名`、`卡名 [SFD-195A]`
  卡号后缀、`Sideboard (15)` 这类带数量标题均可。
- 卡号精确匹配印刷；异画后缀 `A` 先找同名 showcase（`SFD-195A` → `sfd-246-221`），
  数据里带 `a` 的异画（`UNL-150A` → `unl-150a-219`）直接精确命中。
- 英文名映射补了「英雄名, 传奇副标题」组合别名（`Irelia, Blade Dancer`、
  `Vex, Gloomist`、`Riven, The Exile` 等）；全表 1160 个英文键、1029 个中文键、
  58 个传奇，所有卡均有至少一个名字可反查，无悬空 id。
- 全量异画审计（`tests/verify_alt_art.gd`）：290 张 showcase / a / star / SP 异画、
  201 个多印刷组、33 张独立 showcase；公开卡号精确解析 0 失败、基础号 + A 落组 0 失败、
  英文覆盖 0 失败、缩略图 290/290 存在（478 条断言全过）。
- 顺带修复 14 张异画的中文名：12 张 `SFD-***` 星标异画、`SFD-143`（希维尔）、
  `OGN-066a`（阿狸）原先只有英文名/空名；用 `tools/fix_alt_art_names.js` 从同编号
  中文孪生卡复制 name + subtitle，并同步到全部 `godot_game_data*.json` 与名字表。
- `Champion` 区现在会解析到具体英雄卡并进入英雄槽（同一英雄的异画按卡表顺序取第一张），
  存档与开始页 → 对战页都会保留；空 / 无法匹配时回落到传奇默认英雄。
- 构筑卡的 `play` 标志按“该卡池默认传奇”预计算；跨传奇导入时改用完整卡表并
  按当前传奇身份重算，修复「OGN 翠意卡在 Riven 卡组里被误判为不可用」
  （如 `Blitzcrank, Impassive`）。
- 同时按 `card_type_overrides.json` 修正运行时卡型（RAD 36 张本地误标卡，
  如「无法拒绝的提议」应为法术而非装备），避免导入后按错误类型结算。
- `Battlefields` 与 `Sideboard` 仍只校验、不参与对局（原型战场固定、无备牌），
  导入结果会给出提示。
- 名字/卡号能对上但颜色不在传奇身份内时，错误提示改为「不在传奇身份内（领域）」，
  不再笼统写成「未找到可入构筑的卡」。
- 系列选择取消，改为**正常模式 / 狂野模式**：正常模式加载标准禁卡表（2026-11-23，25 条），
  禁卡灰显、不能加入构筑；含禁卡卡组（主牌/战场）归入狂野模式——正常模式的
  「选择卡组 / 对手卡组（含随机池）」都隐藏它们，切到狂野模式才出现可选；
  狂野模式完全无限制。禁卡表由 `tools/fetch_banlist.js` 生成到 `data/banlist.json`。
- 回归：`tests/verify_deck_import.gd`（52/52，覆盖 Vex / Riven / 带卡号 Irelia 三套样例、
  39 主牌 / 12 符文、Champion 英雄槽、异画卡号、英文组合名、存档往返、跨卡池导入、
  全局 play / 卡型扫描）。

## 对战界面布局（2026-11-13）

- 画布改为 1920×1080（`project.godot` / `BattleScreen.DESIGN_W` / `StartScreen.DESIGN_W`）。
- 参考 RiftAtlas 对战页重排：左右两条 0–8 积分轨（圆节点 + 细线，玩家蓝/对手红）、
  右侧整高战报栏、顶部对手手牌扇形、底部玩家手牌扇形、两块大战场面板。
- 战场不再显示 7×7 格子；保留 `loc = base/bf0/bf1` 位置模型与 `_on_cell` 兼容层。
- 卡牌悬停 tooltip 统一按 58 个半角宽度预换行（`scripts/UiText.gd`），
  长描述不会再出现个别特别宽的浮层；回归 `tests/verify_tooltip_width.gd`（6/0）。
- 详细拆解与后续项：`docs/UI_LAYOUT_REFERENCE.md`。

## 勘误 / FAQ 修订（2026-11-13）

- 数据源：`https://riftref.org/zh/errata/` 与 `/zh/faq/` 的官方中文汇总；
  原始条目落在 `data/errata.json`，用 `node tools/apply_errata.js` 覆盖到
  `data/cards.json` 与全部 `data/godot_game_data*.json`（可重复执行）。
- 本次覆盖 97 条勘误中的卡面文本；文本符号按项目口径归一化：
  `战力+N` → `[S]+N`、`横置` → `[T]`。
- 2026-11-15 复核：同一张卡在多个系列勘误中重复时，按**最新系列**取条目
  （OGN < SFD < UNL < VEN < RAD < core，依据各系列勘误更新时间）；
  `tools/apply_errata.js --check` 为 0，`cards.json` 与全部运行时卡池文本一致。
  回归 `tests/verify_errata_coverage.gd`（5/0，99 条勘误 / 87 条运行时记录）。
- 2026-11-15 补接此前缺失的 3 张勘误卡效果：
  - `sfd-020` 德莱文 · 血斧飞旋：赢得战斗 → 休眠「金币」；进攻/防守可付 `[C]` → `[S]+2`。
  - `sfd-207` 帝王神坛：征服此处 → 付 `[1]` 让此处一名友方回手，在此处打出 2[S]「黄沙士兵」。
  - `unl-079` 黛安娜 · 皎月化身：法术对决开始 → 付 `[1]` 进行 [洞察]，展示顶牌，若为法术则抽取。
  - 回归 `tests/verify_missing_errata_cards.gd`（16/0）。简化口径见「已知设计近似」。
- 同步修正的实现：
  - `rad-081-167` 厄努克牛群：改为「给予一名友方单位」，可选择自身
    （旧实现给所有其他友方）。
  - `ven-079-166` 夺魂钩 妲姆：删除「战力大于我」限制；即使此处没有更高单位也 +1。
  - `ogn-121-298` 提莫 军事家：删除「从正面朝下打出」触发，仅保留「当我防守时」。
- 回归：`tests/verify_errata.gd`（10/10）。

## FAQ / 勘误修订（第二批，2026-11-13）

- 数据同步：`tools/apply_errata.js` 现在按「卡名 + 副标题」把同一张卡的所有
  印刷编号归组（无副标题时退回「系列 + 卡名」），勘误会同步到运行时采用的其他
  编号与跨系列重印（如 SFD-116 → SFD-233 永恩、VEN-086 → VEN-181 普朗克、
  SFD-149 → SFD-149a 伊泽瑞尔、UNL-120 → UNL-120a 雷恩加尔、
  UNL-087 → UNL-087a 苍蓝雕纹魔像、OGN-121 → SFD-230 提莫）。
- 规则修正（依据 `https://riftref.org/zh/faq/` 官方中文 FAQ）：
  - 战力 ≤0：战斗中按 0 战力计，不产生负伤害；0 战力单位不会自动被摧毁，
    必须实际受到至少 1 点伤害才会被摧毁（VEN FAQ 68-69）。
  - 减战力下限：只有卡面写明「不得低于1[S]」的减力才把战力夹在 1（OGN 的
    敲诈 / 烟幕弹 / 懊悔法球 / 千尾监视者 / 九尾妖狐等）；其余系列（UNL/SFD/VEN）
    的减力可把战力降到 0 甚至负数。月之降临（UNL-198）可以把 2[S] 单位减到 0。
    加战力从负值起算（-3 + 2 = -1），负战力在战斗中仍按 0 结算。
    实现：`_power_floor_of(cid)` 按卡面文本决定 floor；泛用 `debuff_s` 默认 floor=0，
    OGN 条目显式 `floor:1`（2026-11-25 维护者确认）。
  - 伊泽瑞尔：可选额外费用（[回响]/[急速]）减少 [1] 或 [A]，不减免装配费用
    与 [法盾]（VEN FAQ 70-72；此前只对 [急速] 生效且读取的是被打出卡自身）。
  - 重力场：对手把单位移动到该战场时须支付 [1] 和 [A]，付不起则移动取消
    （RAD FAQ 13-15）。
  - 提灯亚龙：由被指定的对手选择并执行移动，只能选择能够移动到该战场的单位；
    没有合法单位则撤销指示（RAD FAQ 15-16）。
  - 缇亚娜：只阻止「获得分数」，不阻止征服/据守动作及其触发效果；额外得分来源
    （含 `_grant_bonus_score`）同样被阻止（VEN FAQ 43-45）。
  - 已贴附武装通过效果获得 [瞬息] 时仍会触发；卡面印刷的 [瞬息] 在贴附期间
    仍处于未激活状态（UNL FAQ 4-5）。
  - [法盾] 按「每次选择目标」支付：同一单位在一张多段法术中被选两次，需支付两次
    [A]（VEN FAQ 17-19）。
  - 多段伤害法术（星落 / 透体圣光）：在打出时一次选好全部目标，收齐后才统一结算
    （VEN FAQ 77-84）。
  - 星落（`ogn-029-298`）是两段独立伤害（两个「对一名单位造成 3 伤」句子），
    **可以选同一个单位实例吃两段**；星芒凝汇（`ogn-105-298`）是「对最多两名单位
    各 6 伤」→ 必须是两名不同单位实例，同一个目标不能选两次（同名的另一张可以）。
    透体圣光 / 风箱炎息 卡面写「另一名 / 同一位置的不同单位」→ 同样 `exclude_prev`：
    同一次施放内不能重复选；[回响] 重复施放是另一次施放，可以再次选中已打过的单位。
    透体圣光第一发限定「战场上的一名单位」，第二发卡面只写「另一名单位」→
    `bf_only_first`：第二发可以打基地里的单位（2026-11-24 反馈修正）。
  - 驭风而行：效果移动可以移动已横置的单位，并在移动后令其变为活跃
    （VEN FAQ 52）。
  - 断魂一扼：先选要摧毁的友方单位，再选另一名接收其战力；两者都选完后才在
    结算时摧毁，未实际摧毁则不给予战力、但仍抽 1 张（VEN FAQ 98-99）。
  - 普朗克：换换乐中承受的 -[S] 替换为 +3；已眩晕时再被眩晕、1[M] 单位被减到
    下限时不产生替换事件（VEN FAQ 38-40）。
  - 异画 / 重印效果一致性：异画卡面只印词条、常省略完整效果文字，但实际效果与
    原画完全相同。同一张卡的所有印刷（含星标、showcase、`a/s/p/BP` 后缀）必须
    共享同一套效果。`EffectAliases.VARIANT_BASES` 让「只实现了一部分」的异画从
    基准印刷补齐缺失键（不覆盖已有键，避免叠加两份实现）；`tests/audit_variant_
    effects.gd` 按 `name_full` 括号内的英文卡名分组（异画的中文副标题可能改成
    「阿狸，天真绮梦」，英文仍是 Ahri, Inquisitive），覆盖全部卡型：
    单位/法术/装备逐键比效果表，传奇比 `legend_def_for` 解析结果，战场比
    `bf_id` 归一，符文比领域。当前 457 个 showcase（单位 234 / 装备 8 /
    传奇 151 / 符文 60 / 战场 4）、465 组异画比对 0 差异；6 张 KDA/SGN
    独立传奇异画经 `LEGEND_NAME_ALIAS` 命中正主。薇古丝 UNL-150a 漏触发、
    莉莉娅同类问题、荣耀行刑官 SFD-242 异画丢传奇效果均已由此兜底。
  - [流转] 法术被无效化 / 遗弃等非自身原因离开结算链时改为放逐（VEN FAQ 19）。
- 雷恩加尔 UNL-120a 补上遗漏的 [伏击] 标记（卡面确实印有 [伏击]）。
- 建立 `docs/faq_audit.md`：把 145 条 FAQ 逐条分为「本轮修正 / 基础实现 /
  部分简化 / 卡池缺失 / 规则说明」，明确剩余未建模的细则，不再笼统宣称全部完成。
- 卡池补全：把 FAQ 涉及但此前不在运行时战场池的卡补入对应数据文件：
  OGN「攀圣长阶」、SFD「遗忘丰碑 / 沉没神庙」、UNL「草丛」
  （`tools/add_missing_battlefields.js`）。棋盘只有 2 个战场位，`BattleSim`
  现在按种子在卡池战场中轮换一对，使补入的战场能实际出现。
  VEN 的「世界之壳 亥宿」原本已在战场池。已实装「遗忘丰碑」的第三回合前封锁与「沉没神庙」的强力单位征服抽牌；
  **后续更新（2026-11-17）**：「攀圣长阶」的胜利分数 +1 已实装（`win_score()`）；
  「草丛」按传奇换场近似；符刃铁砧的 3 条许可窗口也已实装。
  审计表当时为 **0 条卡池缺失、0 条未实现**；剩余为「部分/简化」（2026-12-09
  全量复核后只剩 4 条，见顶部最终收口段）。
- 回归：`tests/verify_faq.gd`（29/29）；全量 54 个 `tests/verify_*.gd` 退出码 0
  （含 `verify_spells` 恢复 PASS、`verify_sfd` 82/82）。
- 顺带修正因棋盘行号/卡表合并而失效的旧断言：
  `verify_extra_sfd7` J5（提莫勘误后不再从正面朝下触发）、
  `verify_extra_sfd8` K3（基地行号）、`verify_extra_ven2/3` E19（战场行号与
  两次合法移动）、`verify_deck` D14（改用 UNL 原始卡池判断跨系列卡）。

## 总览（`tests/audit_cards.gd`）

| 卡池 | 主牌 39 张未接 | 全池可打出卡未接 |
| --- | --- | --- |
| OGN | 0 | 0 |
| VEN | 0 | 0 |
| RAD | 0 | 0 |
| SFD | 0 | 0 |
| UNL | 0 | 0 |

> 2026-11-12 全量审计（`tests/audit_cards.gd`）：五个卡池「有文本但未接」全部为 0；
> OGN 主牌里 1 张「无效果文本」是纯数值牌，不是缺口。
> 当前剩余工作：`[近似]` 已全部清零（第 17 批收口）、真实窗口验收已完成
> （第 19 批）；后续为新内容。唯一未入库卡池是 OGS「试炼之地」24 张：
> 数据源缺卡类型 / 效果文本 / 卡面，暂不具备入库条件。

- 第 18 批（收尾清单）：
  - **存档加固**（`scripts/DeckStore.gd`）：schema 归一化（坏记录丢弃 / 坏字段过滤，
    每条写入 `v:1` 版本号）、原子写（`.tmp` → rename）、写前旧档转 `.bak`、
    主档缺失/损坏自动回退备份；新增测试 `tests/verify_deckstore.gd`（20/20）。
    顺带清理了真实存档里旧测试留下的空池（`TEST_POOL`/`UNL`，清理前已备份）。
  - **性能基准**（`tests/bench_perf.gd`，满盘 12 单位）：引擎热点全部在 0.1ms 级
    （`_eff_might` ≈0.08ms、`reachable` ≈0.10ms、`play_block_reason` ≈0.07ms、
    `recompute_control` ≈0.024ms），不构成瓶颈；**UI `render()` 单次 ≈18ms** 是唯一
    大头，分段为 `_render_board` 7.5ms / `_render_hand` 3.5ms / `_render_runes`
    2.7ms / `_render_hud` 2.5ms。每次操作全量重建一帧可感知但非每帧，原型可接受；
    如需优化首选「棋盘格子静态化 + 只更新状态」。

- VEN 全部主牌与全池可打出卡已实装（第 1~5 批，共 135+138 条回归）。
- SFD 第 1 批（56 张）已实装：基础装备（含既有装备缺失的 `equipped_might_plus` 修正）、
  [灵便]/[唯我]/[瞬息]、金币指示物、移动触发、[鼓舞]、瑟提/艾瑞莉娅/阿狸等签名卡；
  回归 `tests/verify_extra_sfd1.gd`（208 通过）。
- SFD 第 2 批（23 张法术）已实装：`buff_s_group` / `buff_tag_s` / `ready_all_units` /
  `draw_per_strong` / `sand_soldiers_per_gear` / `bounce_all_units_gear` /
  `retreat_all_bf` / `buff_and_debuff` / `swap_might` 新原语，
  伤害 op 增加 `base_only` / `n_if_attacker`，摧毁 op 增加 `coin_if_enemy/own`，
  [重复]（Repeat）按 [回响] 同义处理；回归 `tests/verify_extra_sfd2.gd`（143 通过）。
- SFD 第 3 批（14 张法术）已实装：`sand_soldier_pay_ready` / `pull_enemy_to_allies` /
  `mass_gain_play` / `prevent_next_damage` / `sacrifice_buff` / `dig2_play_discount` /
  `arcane_shift` / `equipped_strike` / `recruit_discount` / `skirmish_move_attach` /
  `hire_on` 新原语，新增「抵挡下一次伤害」（`prevent_next_d`，覆盖法术伤害/战斗分配/
  `_rad_hit`）与「回合结束归还控制权并召回基地」（`temp_stolen`）；
  3 张 [反应] 反制（极速反制 / 强买强卖 / 劳伦特心眼刀）接入 `COUNTER_SPELLS`，
  支持 `avoid_cost`（控制者付 2 免除反制）与 `buff_responder_unit_by_energy`；
  回归 `tests/verify_extra_sfd3.gd`（109 通过）。
- SFD 第 4 批（23 张单位/装备）已实装：`gear_double_might` / `aura_might_tag` /
  `aura_tag_keywords` / `aura_friendly_spell_shield` / `active_if_base_units` /
  `active_if_other_tag` / `block_enemy_score_here` / `on_move_to_bf_buff_other` /
  `on_move_to_bf_spawn_tokens` / `on_attack_tokens_move_here` / `on_hold_robot` /
  `deathknell_if_solo_draw` / `deathknell_if_powerful_draw` / `on_conquer_ready_once` /
  `on_conquer_damage_base` / `reveal_gain`，以及 on_play 原语
  `spawn_token_here` / `ready_tag_ally` / `destroy_enemy_max` / `destroy_gear` /
  `destroy_gear_low_then_coin` / `grant_wander` / `buff_other_units_s`；
  `_spawn_token_at` 支持指示物名称；回归 `tests/verify_extra_sfd4.gd`（110 通过）。
- SFD 第 5 批（20 张单位/装备）已实装：`active_if_gear_count` / `might_per_gear` /
  `cost_reduce_per_powerful` / `on_move_to_bf_gift_self`（关键词赠予，经 `kw_of` 叠加）/
  `tokens_active` / `aura_tag_on_play_predict` / `on_hold_recall_trash` /
  `equip_pay_draw` / `on_gear_activate_buff_s`，on_play 原语
  `toggle_legend` / `gear_from_trash` / `charlatan_coins` / `pay_energy_gain` /
  `draw_or_gain` / `pay_energy_debuff` / `pay_energy_power_damage` / `pay_destroy_gear`，
  以及装备 `[T]` 新分支 `power_to_energy` / `energy_to_power`；
  `_spawn_token_at` 支持指示物名称；回归 `tests/verify_extra_sfd5.gd`（98 通过）。
- SFD 第 6 批（8 张单位/装备）已实装：`on_power_card_draw` / `target_ally_pay_draw` /
  `on_facedown_play_coin` / `equip_cost_destroy_unit` / `cost_reduce_per_hold_power`，
  on_play 原语 `bounce_weak_unit`、[绝念] 原语 `play_trash_unit_cheap`，
  以及杰斯的「摧毁友方装备 → 本回合无视法力出装」（`free_gear_limit`，
  仍需支付符能费用，玩家自行选择要打出的装备）；
  回归 `tests/verify_extra_sfd6.gd`（59 通过），并同步修正 `verify_extra_ven4.gd` 的杰斯断言。
- SFD 第 7 批（10 张单位/装备）已实装：`aphelios_attach` / `cost_exhaust_legend` /
  `recycle_gain_ally` / `defend_reveal_ambush_damage` / `cost_return_gear`，
  on_play 原语 `return_friendly_gear_cost` / `move_base_units_open_bf`；
  [待命] 可从正面朝下直接打出装备（`ambush_flip` 装备分支）；
  回归 `tests/verify_extra_sfd7.gd`（47 通过）。
- SFD 第 8 批（10 张单位/装备）已实装：`soraka_redirect` / `on_spell_opp_turn_coin` /
  `on_defend_destroy_self_bounce_attacker` / `fiona_powerful_ready` /
  `on_friendly_destroyed_draw_cycle` / `target_ally_pay_draw`，
  on_play 原语 `play_trash_spell_cheap` / `heal_units_move_enemy_base` /
  `steal_enemy_gear_cost`，装备 `[T]` 新分支 `next_spell_echo` /
  `recycle_trash_unit_robot`，以及「本回合无视法力出装」的 `free_gear_limit`
  （杰斯与巴德共用）；回归 `tests/verify_extra_sfd8.gd`（64 通过）。
- SFD 收尾批（3 张）已实装：`copy_host_abilities`（斯弗尔尚歌，贴附后把宿主技能
  复制进装备效果表，经 `gear_eff_of` / `gear_kw` 生效）、`reveal_precheck_recycle`
  （虚空兽苗，展示前查看顶牌并按能否打出决定回收）、`on_attack_reveal2_play`
  （雷克塞，进攻展示顶 2 张、打出 1 张、其余回收）；回归
  `tests/verify_extra_sfd9.gd`（28 通过）。**SFD 池已全部实装（0 张未接）**。
- UNL 第 1 批（17 张关键词 / 触发类）已实装：魄罗全家（[预知]/[法盾]/[绝念]/[百炼]/
  [强攻]/征服金币）、加里奥（`aura.no_combat_damage`）、凶残颚鱼 / 幽魂半人马 /
  严厉军士（`gain_xp_per_ally`）、暖春之使 / 无极学徒（`draw_if_level`）、
  黑色玫瑰要员 / 腐泥疏浚工 / 忠忠魄罗 / 乐芙兰（[绝念] 变体）；
  新增 `deathknell_if_not_solo_draw` / `deathknell_draw_start_phase` /
  `on_other_friendly_destroyed_gain_xp` / `on_other_friendly_destroyed_buff_s`；
  回归 `tests/verify_extra_unl1.gd`（63 通过）。
- UNL 第 2 批（10 张法术）已实装：化为灰烬（`gear_fleeting`）、占山为王
  （`draw_per_control`）、处置命令（`choose_mode` + `opp_trash_recycle_or_draw`）、
  实战经验（`buff_s` 的 `[等级6]` 加值）、月光之殇 / 月蚀（`debuff_s`，
  后者新增 `then_predict` 后续[洞察]）、月神恩赐（法术 `discard_draw`）、
  狩魂（`destroy` 的 `bf_only` + `max_might`）、英勇冲锋
  （`buff_s_stun_here` 组合目标）、走开（`stun` 任意目标 +
  `draw_if_not_ambush`，[待命] 翻开时在 `pending_spell` 标记 `from_ambush`）；
  回归 `tests/verify_extra_unl2.gd`（56 通过）。
- UNL 第 3 批（单位 / 装备 14 张）已实装：天声玄龙（`on_conquer_buff_ally`）、
  班德尔士兵（`level` + `level_active_entry`）、猩红飞鸽
  （`might_if_attacking_with_ally`）、悠米（`on_attack_defend_buff_ally_here` +
  临时 [壁垒] `bulwark_turn`）、热情的播报员（`on_hold_gain_all_here`）、
  惊艳守护者 / 竞技场人气王（`unit_t` 经验费 + `gain_self`）、牧魂人
  （`token_aura_might`）、晋升信徒（`might_if_spell_energy_spent` +
  `spell_energy_spent_turn` 追踪）、冰谷弓箭手（`on_attack_pay_debuff_here`）、
  悚悚魄罗（`on_attack_pay_move_enemy_base`）、三件基础装备
  （枯萎战斧 / 灵魂之剑 / 牧人的传家宝，费用支付新增 `xp` 口径）；
  回归 `tests/verify_extra_unl3.gd`（67 通过）。
- UNL 第 4 批（法术 12 张）已实装：动物之友（`buff_s_per_tags`）、台前作秀
  （`[回响2]` 抽 1）、巨人之战（`duel_any` 两段目标互拼）、怒吼清算
  （回响费用支持 `discard`：弃一张手牌后重复）、持卫的裁决
  （`to_deck` → `to_deck_choice` 顶/底两段选择）、暗影的召唤
  （`give_fleeting_draw`）、破败之咒（`destroy_all_units`）、精灵迸发
  （`spawn_token` 新增 `active` / `fleeting` 参数）、聚心凝神
  （`cost_level_reduce` 等级减费）、致命华彩（伤害 op 新增 `coin_on_kill`，
  经 `coin_death_side` 在 `kill_unit` 结算）、造化弄人
  （法术复用 `bounce_friendly_then_enemy` 两段弹回）、隔绝
  （`move_enemy_base_draw_solo`）；回归 `tests/verify_extra_unl4.gd`（82 通过）。
- UNL 第 5 批（单位 / 装备 14 张）已实装：冰封宝石（`on_second_draw_buff_s`）、
  永黯潜伏者（`discard_draw`）、破败大鲨炮（[绝念] 新增 `damage` op）、
  调皮猎手（`spawn_token_here` 带 [法盾]）、移动栖木（`spawn_token_opponent`）、
  踏苔蜥 / 风行狐（`level_might_plus` + `level_spell_shield` / `level_wander`，
  后者需在效果表覆盖数据层的常驻 `wander`）、黛安娜（新增
  `_on_spell_cast_triggers` 的 `on_spell_cast_buff_s` 结算，同时补全 VEN
  皎月教派信徒的同类默认缺口）、蔚（复用 `on_attack_stun_enemy`）、
  野爪兽王（`_untargetable_by_enemy` 新增 `untargetable_weaker_here`）、
  花瓣仙子（`_eff_might` 新增 `might_per_fleeting_here`）、诱人仙灵
  （`move_unit` 新增 `on_move_to_bf_pull_enemy`）、魅惑之灵（`opp_discard`）、
  薇古丝（新增全局触发 `_on_unit_played_opp_triggers`，用
  `move_locked_turn` 在 `reachable` 中封锁移动）；
  回归 `tests/verify_extra_unl5.gd`（84 通过）。
- UNL 第 6 批（单位 14 张）已实装：提灯海煞（`bounce_all_weak`）、
  星獒（`trash_tag_unit_to_hand`）、精灵女王（`on_play` 基础 `spawn_token` +
  `start_phase_spawn_token`）、特雷弗·达顿尔（`on_hold_spawn_token`）、
  戏精远见家（[绝念] 新增 `predict` op）、树根先生（`on_move_to_bf_gain_xp`）、
  影卫（`active_if_start_phase_destroyed`）、艾蕾（`aura_here_spell_shield`）、
  啃啃（`cost_reduce_if_opp_stunned` / `active_if_opp_stunned`）、
  卡兹克（`on_attack_defend_solo_enemy`）、卑鄙之喉（`no_combat_damage_below_me`
  + `_combat_damage_suppressed`，以及 `on_hold_draw`）、绵绵魄罗
  （`unit_t` 新增 `spawn_token` op）、黑影（`active_if_played_to_bf` +
  `unit_t` 眩晕的 `require_bf`）、新月禁卫（`active_if_spell_turn_pay_power`）；
  `_spawn_token_at` 增加 `fleeting` 参数，[绝念] 新增 `damage` op；
  回归 `tests/verify_extra_unl6.gd`（91 通过）。
- UNL 第 7 批（单位 14 张）已实装：Daisy!（`active_entry` +
  `cost_reduce_per_tag_count` + `on_attack_stun_if_all_tags`）、厄塔汗
  （可选摧毁友方作为额外费用 `optional_destroy_friendly_cost`，按被摧毁单位的
  法力/符能减费；`on_attack_defender_sacrifice`）、娜美（`optional_pay_power` +
  `on_play_if_paid` + `on_hold_next_unit_ready_gain`）、安全检查员
  （`optional_pay_xp` + `each_player_destroy_unit`）、环刃舞者
  （`defender_allies_here`，`defender_s` 在回合结束清零）、莉莉娅
  （`on_move_spawn_token_origin`）、巨牙海兽（`unit_t` 经验费 +
  `wander_allies_here`）、远古巨龙（`any_damage_lethal` 覆盖 `_rad_hit` 与
  战斗分配 + `damage_one_each_location`）、迅捷蟹（[绝念]
  `reveal_hand_gain_xp`）、派克（`backline` 并入战斗承伤排序 +
  `on_enemy_destroyed_gold_once`）、追猎雪狼（`extra_destroy_friendly_tags`
  额外费用及其战场落点）、波比（`optional_pay_xp_reduce_cost`）、娅希拉 /
  苍蓝雕纹魔像（`on_hold_next_main` + `next_main_queue`，
  魔像另有 `double_hold_trigger`）；回归 `tests/verify_extra_unl7.gd`（94 通过）。
- 传奇效果：58 位全部实装（`BattleSim.gd` 的 `legend_effect` / 传奇补充表）。
- UNL 第 8~12 批（法术时机链、FX 弹窗、额外费用、多步真实挑选、延迟状态、
  动态减费、[待命]、完美谢幕重复费用、宣告标签、路标/护手）已把全池缺口清零：
  `verify_extra_unl8/9`、`verify_extra_cost`、`verify_pick_chain`、
  `verify_delayed_state`、`verify_batch12`、`verify_fx` 全部零失败。
- **UNL 第 13 批（2026-11-12）**：22 条 `[近似]` → 15 条，回归
  `tests/verify_batch13.gd`（73 通过，含真实 `Battle.tscn` 放逐区挑选浮层渲染）。
  - 放逐区真实建模：`exile_pockets`（具名 pocket + 全局 `banished`），
    `banish_all_trash_units` on_play、`play_exiled_unit` 装备 [T]（玩家挑选 +
    支付卡面全额费用，打出后两区同步移除）；狩猎律动放逐后立即由拥有者重新打出。
  - 复制体属性继承：`_spawn_copy_of` 支持指定战场落点、继承战力/费用/标签/
    技能关键词/赠予关键词/[瞬息]；赐面守侍两名「映像」走 `copy_of:"self"`；
    基兰改为挂所有指示物生成入口的「每回合限一次」复制（`token_copy_once`）。
  - 关键词精确化：伊芙琳 [后排] 接入 `assign_damage` 承伤排序；倾颓宫殿
    战鹰带 [法盾]（`kw`）+ 开始阶段「4 手牌 + 4 战场单位」立即获胜；
    蜜糖果实基础 [获得][A] 给符能、[等级6] 给 [1]和[A]（法力 + 符能）。
- **UNL 第 14 批（2026-11-13）**：废牌堆重播链 2 条 `[近似]` → `[精确]`，
  `15 条` → `12 条`；回归 `tests/verify_batch14.gd`（67 通过 / 0 失败，含真实
  `Battle.tscn` 重播/重复执行确认浮层与两个效果呈现弹窗渲染断言）。全量
  54 个 `verify_*.gd` 全绿、`audit_cards.gd` 五池「有文本但未接」仍全为 0。
  - 官方口径复核（Riftbound Core Rules）：`[鼓舞]` = Legion 812.1.c（本回合
    Finalize 过**不同于该卡**的牌即生效，条件满足后本回合持续）；`[>]` 是
    Dependent Ability 分隔符而非死亡标记；Bonus Damage 712-715 作用于一次 Deal
    action 分配的**总伤害**；Repeat 与 [回响] 不同——官方 FAQ 明确「再次打出」
    走 Core Rules 820.3.a 的重复执行，整张牌只算施放一次。
  - 引擎新增通用原语（`BattleSim.gd`）：`play_from_trash_generic()`（自定义费用
    [A] / [3]+[C]、法术重播与单位重进战场）、`request_trash_replay()` /
    `resolve_trash_replay()` / `auto_resolve_trash_replay()`、
    `request_repeat_exec()` / `resolve_repeat_exec()` / `auto_resolve_repeat_exec()`、
    `trash_self_replay_candidates()` / `_offer_trash_self_replays()` /
    `legion_active()`；新增状态 `pending_trash_replay` / `pending_replay_req` /
    `pending_repeat_exec` / `spell_damage_hits` / `played_cids_this_turn` /
    `trash_replay_queue` / `trash_replay_declined` / `trash_replay_depth`（链深上限 8）。
  - 三张卡精确化：
    - **涌泉之恨** `unl-186-219`：摧毁战场上任意阵营单位 → 该单位 ≤3[S] 则
      「进行一次：支付 [A] 从自己废牌堆打出此牌」（2026-04-03 勘误「do this」= 只做一次）。
      `destroy` op 新增 `trash_replay_if_might_le` / `trash_replay_cost`。
    - **不死军团** `unl-025-219`：`[鼓舞]`（Legion）成立时可选支付 `[3]`+`[C]`
      从自己废牌堆**打出自己**重进战场；`trash_self_replay` 表项 + `played_cids_this_turn`
      精确判定「其他卡牌」。旧 `[近似]`（回收 1 张到手牌）已废弃。
    - **曼舞手雷** `unl-020-219`：造成 2 伤害后由**被伤害单位的控制者**（可能是对手）
      决定是否付 `[A]` 重复执行；每次伤害 = `2 + 本回合该法术已造成伤害次数`，
      目标由支付方重选；`spell_played_this_turn` 不重复累加。
  - 结算接缝：法术收尾 `_finish_spell_owner()` 统一按法术控制者归堆（重复执行时
    决定方可能是对手）；`_do_target` 的 `spell_damage` / `destroy_unit` 分支记录
    实际造成伤害次数与重播请求；`resolve_target()` 末尾与 `_apply_spell()` 尾部
    均接入重复执行闸门；`_auto_resolve_pending()` 登记两个新待决，AI 侧自动决策防死锁。
  - UI：`BattleScreen.gd` 新增 `pick_is_trash_replay` / `pick_is_repeat_exec` 两套
    确认浮层（官方原文提示 + 费用 + 二选一按钮）、`_pending_chain_block()` 统一
    冻结守卫（结束回合 / AI tick / 点选目标）、取消待决按钮、`_fx_reset()` 清理；
    `fx_push` 新增 `trash_replay` / `repeat_exec` 两个事件并渲染确认弹窗。
- **UNL 第 15 批（2026-11-13）**：4 条 `[近似]` → `[精确]`（含 1 条**口径纠偏**），
  `12 条` → `8 条`；回归 `tests/verify_batch15.gd`（63 通过 / 0 失败，含真实
  `Battle.tscn` 装备按钮、喷射球果三段浮层、战斗号令第 3 步浮层渲染断言）。
  全量 55 个 `verify_*.gd` 全绿、`audit_cards.gd` 五池「有文本但未接」仍全为 0。
  - 官方口径复核（Riftbound Core Rules）：
    - **806.1.d `Action→`**：`[迅捷]` 写在**启动式能力**上即为该能力带 Action 时机 →
      `[迅捷][>]` 可在对手回合 / 法术对决启动；**309.1.a** 只有 `[反应]` 能插队，
      故 `[迅捷]` 能力必须占链头。
    - **164.2 / 166 / 204.4.b.1**：符文产出进「符文池」而非挂在符文上 → **同一枚符文
      可先横置产 1 能量、再回收产 1 [A]（floating）**。
  - **口径纠偏**：第 9 批给「完美谢幕」标的 `[近似]`「未强制两笔费用取自不同符文」
    **本身写反了**——官方允许同一枚符文支付 `[1]`+`[A]`。该条已转 `[精确]`，
    引擎无需改动（旧注释已清理，避免后续按错口径返工）。
  - 四张卡精确化：
    - **占卜贝壳** `unl-161-219`：`gear_t.action_timing` 新字段 + `activate_gear()`
      放宽回合限制（保留 `chain_is_head()` 约束），新增 `gear_action_timing()` /
      `gear_activatable()` 供 UI 判定；UI 侧 `_activate_gear()` 增加「对手回合可点」
      分支与 AI 唤醒标记 `gear_quick_pending_ai`（玩家在 AI 回合启动后，决策做完
      再把 AI 唤回来，否则 AI 停在那一步）。
    - **喷射球果** `unl-133-219`：旧 `on_play_move_base` + `gear_t.stun_enemy`
      两个近似全部废弃，改单一 `spray_fruit` 三段真实决策链——
      「可选移动敌方单位 → `reachable()` 真实落点 → 可选休眠本牌眩晕**该**单位」，
      `_fruit_advance()` 统一推进，UI 有 `fruit_*` 专用浮层文案与按钮。
      覆盖边界：该触发只在「本牌自己移动敌方」时结算，其他卡驱动的敌方移动
      未挂此钩子（140 处坐标写入逐处挂钩风险大于收益），战报不静默吞文本。
    - **战斗号令** `unl-101-219`：`pick_chain` 的 step 新增 `decider` 字段，第 3 步
      `decider="opponent"` → 由对手自己选单位（官方原文「该对手将自己控制的一名
      单位移动到该战场」）。候选范围仍按链发起者视角过滤；`pick_chain["owner"]`
      保证结算归属、法术进堆、经验归因不跑到对手身上；AI 局该步自动决策防挂死。
    - **完美谢幕** `unl-182-219`：仅锁死「单符文可付 `[1]和[A]`」的回归断言，
      表项与引擎零改动。
- **UNL 第 16 批（2026-11-13）**：2 条 `[近似]` → `[精确]`，`8 条` → `6 条`；
  回归 `tests/verify_batch16.gd`（43 通过 / 0 失败，含真实 `Battle.tscn`
  马杜里 [T] 选落点浮层渲染断言）。全量 `verify_*.gd` 全绿、
  `audit_cards.gd` 五池「有文本但未接」仍全为 0。
  - **守门者马杜里** `unl-144-219`：官方原文「我无法变为活跃状态。支付[K]（混沌
    符能）：如果我的战力大于一处敌方控制的战场上所有敌方单位的战力总和，则将我
    移动到该处。」
    - `never_active` 新字段：`start_turn()` 唤醒阶段跳过唤醒（伤害照常清除），
      替换旧 `enter_exhausted`（只保证进场休眠，不代表永久无法活跃）。
    - `[T]` 改 `gatekeeper_move`（旧 `force_enemy_move` 是提灯亚龙「强制对手移到
      我所在战场」，方向完全做反）：`_gatekeeper_targets()` 枚举敌方控制战场并
      校验战力压制（`_eff_might` 逐名求和）；`no_tap: true` 解决「永久横置单位
      无法通过 [T] 横置校验」的死锁（`t_used` 每回合限一次保持）。
    - 结算为真实移动：落目标战场空格（无空格叠放首格），效果移动不改变休眠
      状态，`recompute_control()` 随结算触发；AI 侧 `auto_resolve_target`
      自动选第一候选防挂死；UI 有 `gatekeeper_bf` 专用浮层（战场名+敌方总和）。
  - **搜魔人巡管** `unl-163-219`：官方原文「对手若要将多名单位同时移动到我所在
    的战场，则必须为除第一名单位外的每名其他单位各额外支付[A]。」
    - 新增 `group_move_tax_due(mover, bf, ordinal)` 通用钩子：对手批量移动的第
      N 名（N≥2）须各付 `N-1` 枚 [A]，付不起则该名不移动；第 1 名免税。
    - 挂入现有批量移动收口 `_move_ally_paid()`（大力仙灵
      `on_move_to_bf_pay_move_ally` 第二段等）；废弃旧 `pay_power_stun_enemy`
      借用（该 op 本属雷霆之怒玛萨，保留其自身实现）。
    - 覆盖边界（与喷射球果同口径）：仅对显式走批量移动收口的效果生效，新增
      批量移动效果须调用该钩子。
  - **纳什男爵** `unl-238-219` 挪至高风险批：官方口径是添置「男爵巢穴」**战场
    指示物**（第三个战场）——本引擎战场是固定双战场网格（`bf_of` 只认 RIFT
    左右两侧），真添置需重构网格 + UI + 控制判定 + 对决逻辑，与辛德拉法术
    对决阶段、烬 ≥4 费条件同属横切面改动，单开一批处理。
- **UNL 第 17 批（2026-11-13）**：6 条横切面 `[近似]` → `[精确]`，**`[近似]`
  清零**；回归 `tests/verify_batch17.gd`（41 通过 / 0 失败，含真实
  `Battle.tscn` 男爵巢穴渲染断言）。
  - **彗** `unl-080-219`：旧 `on_play discard_draw` 废弃，改 `on_move_comet`
    挂 `move_unit()` 收口——任意移动（含同战场换格）抽 1 弃 1，`pending_discard`
    带 `comet_uid`，`resolve_discard` 按被弃卡牌类型三分支：法术→再抽 1、
    装备→唤醒至多 2 枚休眠符文、单位→彗本回合 [S]+3（`_comet_resolve_discard`）。
  - **峡谷先锋** `unl-179a-219`：`on_move_predict3` 挂 `move_unit()` 收口
    （跨战场判定：同战场内换格不算「移动至一处战场」），复用 `peek_pick`
    的 `only_unit` 过滤——看顶 3 张、展示 1 名单位抽取、其余回收牌库底。
    [绝念] 改真实现：死亡时**强制**从手牌打出一名单位到基地、无视法力费用
    （`dk_hand_unit` 待决 + AI 自动第一张；打出走 `apply_on_play` 全链）。
  - **烬** `unl-089a-219`：`max_spell_cost_turn` 记录本回合单次施放最高法力
    （`_on_spell_cast_triggers`）；`alt_cost_if_spell4` 替代费用在
    `play_block_reason` / `spend_runes` / `unit_energy_cost` 三端同口径生效
    （e=0、pw=1、domain=mind）。旧 `might_if_power_spent` 近似废弃（官方无此效果）。
  - **辛德拉** `unl-146-219`：`syndra_echo` 在场常驻（`_syndra_on_field`，离场
    失效）；`_echo_cost_of(cid, s)` 注入 `[回响][2]+[K]`（法术自带 [回响] 优先；
    收费授权——`_pay_spell_echo` 实扣，非免费）。官方「处于法术对决中」按引擎
    口径覆盖：法术结算窗口即对决窗口。
  - **纳什男爵** `unl-238-219`：**真实第三战场**。`pit_active` / `pit_ctrl`
    状态；`bf_of(RIFT, BF_ROW)` 添置后返回 2、`zone_key` 返回 bf（否则仍是
    rift）；`control` 扩 3 元素、`recompute_control` / 据守计分覆盖 pit；
    `open_bf_cells` / `_owns_bf_with_two_units` 按 `pit_active` 扩展；
    `bf_label(2)` = 男爵巢穴；`baron_pit` on_play 添置 + 男爵本人于巢穴进场；
    UI `_zone_of` / `_zone_cols` / 可达高亮支持 bf 2。
    **顺手修既有 bug**：`aura_might_plus` 此前只在装备光环消费——单位表上的
    该字段从未生效；`_eff_might` 新增「场上友方单位的 aura_might_plus」
    （来源自身不吃，离场失效）。
  - **阿尔法突袭** `unl-192-219`：总伤害严格 = 来源战力（`ak_pool` 封顶）已有
    实现；「每名按击杀所需自动填充」升级为 [精确] 并注明分配策略——自动填充
    支配任何手动分配的击杀数（溢出无收益），保留引擎自动分配口径。
  - 覆盖边界：彗 / 先锋的移动触发仅挂 `move_unit()` 常规移动收口（效果移动
    须另行调用同钩子，与喷射球果 / 搜魔人巡管同口径）。
- **UNL 第 19 批（2026-11-13）· 真实窗口验收**：
  - 新增 `tests/acceptance_ui.gd`（**真实窗口**，非 headless）：开始页 / 传奇选择 /
    卡组编辑器 / 开局调度 / 对局棋盘 / 男爵巢穴 / 守门者马杜里 [T] 浮层共七张截图，
    产物 `proto/_accept_*.png`。`_snap()` 在窗口非前台时先
    `RenderingServer.force_draw()` + `await frame_post_draw` 强制同步一帧，
    避免截到上一帧（验收时实际踩到过：界面已进主阶段，截图仍是调度浮层）。
  - **补齐男爵巢穴 UI**（第 17 批只接了规则与格归属，视觉上完全不可见）：
    - `_build_board` 创建第三战场的整块高亮层与单位叠放层，按 `pit_active` 显隐；
    - `_draw` 绘制巢穴底板（按控制方着色）与顶部「男爵巢穴」名条；巢穴激活时
      A/B 名条外移到各自战场外缘，避免与中缝第三战场重叠；
    - `_place_bf_row` 支持 1 格宽区域与顶部 `top_pad`（给名条留空间）；
    - `_render_board` / `_render_hud` 三处 `range(2)` 改为按 `pit_active` 扩到 3；
      顶部 HUD 显示「巢 男爵巢穴(控方)」，右栏「战场控制」追加巢穴一行；
    - `BattleSim.zone_label` 中缝格在激活时返回「男爵巢穴」；
      `_render_bf_deployed` 对 2 号战场做越界保护（`deployed` 只有 A/B 两槽）。
    - `tests/verify_batch17.gd` 追加 4 条真实场景断言：叠放层/高亮层存在、
      巢穴层可见、巢穴内单位已渲染、顶部 HUD 含「男爵巢穴」。
  - **修复 6 条过期回归断言**（引擎在第 15/17 批已 [精确] 化，测试未同步，
    全量回归时才暴露）：
    - `verify_extra_unl9` F12：喷射球果由旧 `gear_t.stun_enemy` 改为真实打出 →
      三段决策链（移动 → 落点 → 休眠本牌眩晕）；F13：辛德拉由一次性
      `next_spell_echo` 改为「在场常驻 [回响] 授权、离场失效」，并断言
      `[回响][2]+[K]` 仍为收费授权。
    - `verify_pick_chain` T3：战斗号令第 3 步 `decider="opponent"`，
      改用对手身份推进（`resolve_target_index(1, idx)`），不再要求链发起者代选。
  - 全量回归：58 个 `tests/verify_*.gd` + `sim_smoke.gd` + `ui_smoke.gd`
    共 60 个脚本全部 rc=0（含 unl9 141、pick_chain 90、batch17 45）；
    `audit_cards.gd` 五池「有文本但未接」仍全为 0。
- **UI 第 20 批（2026-11-13）· 地图放大 + UI 优化**：
  - 设计画布 1280×1080 → **1600×1080**（`project.godot` + `BattleScreen` /
    `StartScreen` 的 `DESIGN_W`）。小屏由 `StartScreen._fit_window()` 按系统可用
    区域等比缩放并居中，避免窗口超出屏幕。
  - 棋盘：格子 128×105 → **164×112**，战场高度 270 → **300**，战场卡 156×112 →
    184×132，单位卡 76×100 → 84×108；棋盘可视面积约 +31%（1148×820）。
  - 左右栏：左栏 164 → 180，右栏 168 → 218；顶栏与正文/标题字号 +1~2px；
    手牌 96×132 → 100×136；操作按钮与快速操作按钮同步加宽加高。
  - 全部浮层（规则 / 调度 / 弃牌 / 看顶 / 选择 / 抢先 / 呈现）改为按
    `DESIGN_W` 居中，去掉写死的 1280 坐标。
  - 开始页：内容宽 1120 → 1440；卡组面板、传奇列表（1160 → 1480）、卡组编辑器
    （左 930 + 右 558）同步加宽。
  - `tests/ui_smoke.gd` 改为从 `BattleScreen` 常量读取格子宽高 / 行高 / 手牌尺寸，
    不再硬编码 128 / 105 / 270 / 96 / 132。
  - 真实窗口验收截图重拍为 1600×1080（`tests/acceptance_ui.gd`，含调度浮层共 7 张）。
  - 全量 60 个脚本（58 `verify` + `sim_smoke` + `ui_smoke`）rc=0 全绿。
- **UI 第 21 批（2026-11-13）· 排版与样式全面重构**：
  - 对战页从「左栏 + 棋盘 + 右栏」改为 **顶部看板 + 全宽战场 + 底部仪表盘**：
    - 顶部看板三段式：我方身份（比分/传奇/英雄/领域）｜回合 / 资源 / 战场控制｜
      敌方身份 + 敌方手牌；比分刻度与身份卡都收进同一条玻璃带。
    - 棋盘接近全宽：1330×764，格 190×110，战场高 272；中央裂隙改为金色虚线轴 +
      菱形徽记，底板加圆角投影，四角加短括号，战场中心加淡色圆环。
    - 底部仪表盘：左侧 **符文卡图托盘**（6×2，真实符文武器缩略图；准备/横置用
      描边与压暗区分，空槽为幽灵牌）｜中央手牌（上方装备条，仅在有装备时出现）｜
      右侧指令区（结束回合 / 代走 / 模式 / 规则 / 战报 / 新局 / 系列 / 菜单 / 即时操作）。
    - 常驻战报与牌堆面板移除：战报改为「战报」浮层；牌堆/符能摘要留在符文托盘下方；
      A/B/巢的控制方与单位数并入顶部战场控制行。
  - 卡牌表现重做：单位卡改为左上战力圆标 + 底部中文名条 + 右上承伤红标，
    选中时金色外发光；手牌放大到 112×152，悬停上浮，可打出的牌加暖金细边。
  - 字体：对战页与开始页优先加载 Windows 雅黑（`msyh.ttc`），中文小字号更清晰。
  - 开始页改为 **左：品牌/系列/模式/开始/规则速览，右：卡组列表** 的双栏布局，
    不再是上下堆叠；按钮与面板统一玻璃质感、圆角与投影。
  - 卡组编辑器可用卡牌列表改为 **2 列栅格**（原来单列宽行），一屏可见卡牌翻倍；
    符文分配行改用符文卡图缩略图，与对战页托盘同源。
  - 传奇选择改为 **2 列栅格**，一屏可见 14+ 位传奇，描述可读、完整说明进 tooltip。
  - 修复选择浮层被 autowrap 撑满全屏的问题（`pick_hint` 给确定宽度）。
  - `verify_rune_tray` 的文案断言同步到新的紧凑文案（`法力 N` / `符文 X/12 · 库 N`）。
  - UI 验收：`ui_smoke` / `verify_rune_tray` / `verify_batch16` / `verify_pick_chain` /
    `verify_fx` 通过，`tests/acceptance_ui.gd` 重拍 7 张真实窗口截图。
    **本批只改 UI（`BattleScreen` / `StartScreen`）与 UI 测试，不动规则代码**；
    规则逻辑回归由并行中的规则重构负责。
- **剩余 `[近似]` 条目：0**——全部卡池「有文本但未接」与 `[近似]` 均已清零；
  第 19 批后真实窗口验收完成。

## 工作方法

1. 用 `node` 从 `data/godot_game_data_<POOL>.json` 枚举 id，配合
   `sim.cards[cid].desc` 读取原文。
2. 在 `scripts/ExtraEffects.gd` 的 `EXTRA.ALL` 追加表项（单位/装备/法术统一放这里，
   法术需要 `ops` 字段才会被 `spell_of` 命中）。
3. 需要的引擎原语加在 `scripts/BattleSim.gd`：`_eff_might` / `showdown` /
   `_do_target` / `_apply_spell` / `apply_on_play` / `try_score` / `start_turn` /
   `activate_unit` / `auto_resolve_target` 等。
4. 每批写 `tests/verify_extra_<pool><n>.gd`，跑全部 `tests/verify_*.gd` 与
   `tests/audit_cards.gd`，确认未接数下降且无回归。
5. 新 `pending_target.kind` 必须同时补：
   - `BattleScreen._target_ok`（人类可点选）
   - `BattleSim.auto_resolve_target`（AI/无头不卡死）

## 回归测试

```
"godot" \
  --headless --path . --script res://tests/verify_extra_ven5.gd
```

真实窗口验收（会打开窗口，自动截六张图到 `proto/_accept_*.png` 后退出）：

```
"godot" \
  --path . --script res://tests/acceptance_ui.gd
```

## 已知设计近似（原型简化）

- 「选择任意数量」默认仍按最大收益/最强目标自动结算；巴德（基地单位 → 开放战场）
  与绝望触手类多选已接真实勾选浮层。
- [伏击] 落点按 `open_bf_cells` 结算：有己方单位 / 有敌方单位（雷恩加尔）/ 正在进攻的战场（SFD 雷恩加尔）都可选；无战场落点的 [反应] 单位落基地。
- 「你可以选择」类额外费用：能付则付（玛萨、遗落圣物等）。
- 斯弗尔尚歌的复制按「装备效果表」结算：宿主技能字段会进入装备（`gear_eff_of` /
  `gear_kw`），宿主专属的单位内联触发与光环不重复结算。
- 虚空兽苗的顶牌取舍：顶牌本回合无法打出 → 自动回收（放回牌库底），否则保留。
- 雷克塞按展示顺序打出第一张负担得起的牌；单位固定打到进攻战场。
- 处置命令默认选择「回收对手废牌堆」；对手废牌堆为空时退化为抽 1 张。
- 英勇冲锋优先眩晕所选友方所在位置的敌方单位；该处没有敌人时顺延为任意敌方单位。
- 狩魂的「任意单位」在自动选择时优先敌方，再按战力从高到低。
- 走开的抽牌只在实际从手牌结算时发生；[待命] 翻开的结算路径不抽牌。
- 冰谷弓箭手的「此处的任意一名单位」在原型中取此处战力最高的敌方单位。
- 悚悚魄罗的「此处一名敌方单位」在原型中取第一处符合条件的敌方单位。
- 动物之友按「你的单位拥有的指定标签种类数」一次性结算（同一标签多名单位只计 1 次）。
- 巨人之战的目标顺序由施法者选择；AI 先选自方最强、再选敌方最强。
- 持卫的裁决「拥有者选择顶部或底部」：AI 视为拥有者会选择牌库顶（尽快拿回）。
- 致命华彩的「本回合被摧毁」通过单位标记 + 回合号判定，回合结束后标记失效。
- 隔绝的「落单」判定为该战场剩余敌方单位恰好 1 名。
- 移动栖木的「选择一名对手」：双人对局中即对手本人。
- 魅惑之灵的「选择一名玩家」：原型固定选择对手弃牌。
- 冷面摆渡人 / 狩猎掩体的「你可以选择」：人类玩家弹真实二选一浮层；AI 与无头路径自动取最强目标。
- 诱人仙灵 / 娅希拉的「你可以选择」：人类玩家挂真实选目标待决（`pull_enemy_to_bf`），目标弹窗列出全部合法敌方供点选；取消待决 = 不拉。AI 与无头路径自动取最强目标。
- 诱人仙灵 / 娅希拉的「一名敌方单位」不限来源：基地里的敌方单位同样可拉（2026-11-24 维护者纠正）；只有已在该目标战场的单位被排除（无需移动）。
- 「弹窗选择」设置（`AppState.target_picker`）下，任何新出现的我方「点单位」待决（单位 on_play / 链结算 / 延迟触发，如竞技场新人、暴走两段）都自动弹目标窗，不再要求先点战场或基地唤醒（2026-11-24 维护者反馈）。同一待决点「收起」后不重弹。
- `options` 就是单位 uid 的挑选（装配宿主 / 灵便 / 清理门户 / 指定移动 / ambush_pull / 破厄新生 / 看顶选单位 / 减益标签）也接入了目标弹窗；带 `-1` 哨兵的会额外给「不移动 / 停止 / 不贴附基地」按钮。其它 options（战场下标 / 卡牌 id / 文字）仍走选牌浮层或链窗。
- 花瓣仙子按「我所在战场上拥有 [瞬息] 的单位数」计数，包含双方单位与自身。
- 破败大鲨炮的 [绝念] 伤害在原型中取敌方战力最高的单位。
- 薇古丝的「本回合无法移动」用单位标记 + 回合号实现，回合结束后自动失效。
- 星獒的「废牌堆中一名指定标签的单位」自动取废牌堆中最靠后（最近进入）的一张。
- 卡兹克的「落单的敌方单位」判定为该战场恰好只有一名敌方单位。
- 黑影的「进攻此处的敌方单位」简化为此处任意敌方单位（引擎的进攻标记只存在于
  单次战斗结算内）。
- 卑鄙之喉的「战力低于我」按战斗开始时的有效战力比较，多个卑鄙之喉同时存在时
  只要任一敌方的战力低于其中一个来源即被压制。
- 精灵女王 / 特雷弗生成的 [瞬息]「精灵」沿用现有清算顺序：在下一个开始阶段
  先结算 [瞬息] 再计算得分。
- 艾蕾的头号拥趸光环按原文限定为「同一战场上的其他友方单位」。
- 厄塔汗的「摧毁友方单位」额外费用自动取费用（战力）最低的合法候选；
  追猎雪狼改为玩家自己选要摧毁的指定属性友方单位（也可取消打出）。
- 安全检查员、娜美、波比等「可选额外费用」沿用「能付则付」，支付后自动结算对应收益。
- 远古巨龙的「任意数量伤害都足以摧毁」对法术伤害（`_rad_hit`）与战斗分配同时生效；
  战斗分配时每名目标仅消耗 1 点伤害即可摧毁。
- 派克的 [后排] 并入战斗承伤排序的「最后承担伤害」，与索拉卡的排序口径一致。
- 苍蓝雕纹魔像的「据守效果额外触发一次」只对同一战场的其他单位生效（自身不重复）。
- 娅希拉 / 苍蓝雕纹魔像的「下一个主阶段开始时」在该方下一个回合的开始阶段结束时结算。
- Daisy! 的标签统计以你控制（战场上）的单位为准，手牌与牌库不计入。
- 莉莉娅的起点「精灵」：起点在基地则打到基地，起点在战场则打到该战场。
- 受诅咒的石棺 [T] 的落点固定为基地；官方允许按该牌正常打出规则选择位置，
  原型按现有「从非手牌区域打出」统一落基地的口径处理。
- 基兰复制体与源指示物打出到「同一位置」= 同一区域（基地 / 同一战场），
  具体小格由引擎 `_first_deploy_col` / `_first_bf_col` 的空格分配，不重叠占格。
- 德莱文 · 血斧飞旋（`sfd-020`）的「支付[C]」在攻防触发时按能付则付自动结算。
- 帝王神坛（`sfd-207`）的「让此处一名单位返回手牌」自动取此处战力最低的友方单位；
  支付 [1] 也按能付则付自动结算。
- 黛安娜 · 皎月化身（`unl-079`）的「此处」在原型中按「她位于任一战场」近似；
  法术对决开始只触发施法者一侧的黛安娜，支付 [1] 按能付则付自动结算。
- 倾颓宫殿的瞬间胜利在 `start_turn` 的开始阶段判定（抽牌与 [瞬息] 清算之前），
  「各处战场上有且仅有四名单位」按 `bf_of(col,row) >= 0` 计数。
- 狩猎律动的放逐是「瞬时离场」：进入放逐区并触发放逐事件后，因官方紧接着
  要求由拥有者打出，该牌随即离开区域回到场上（不留在放逐区）。
## 待命与战场效果（2026-11-15）

- **[待命] 费用**：从「横置 1 枚符文」改为官方 [A] 口径——**回收 1 枚符文**
  （`power_any`）；翻出仍支付 [0]。
- **[待命] 位置与表现**：`ambush_loc` 记录面朝下牌所在战场；UI 在对应战场
  左上角绘制**卡背**。翻出时单位进入该战场（不再固定进部署带），装备贴附到
  该战场上的友方单位。2026-11-17：己方卡背可直接点击翻开（响应窗内也允许，
  这正是反应打出的时机）；`recompute_control` / 结算链清空后会执行规则
  468.5.c——控制者已不是该战场控制者（含无主）时，把该处待命牌送入废牌堆。
- **[待命] 入口与控制限制**：手牌中带 [待命] 的牌**右键**进入布置态（再右键 /
  `Esc` 取消），点金色高亮的战场完成支付与放置；**只能布置到你控制的战场**，
  没有控制战场时 `ambush_card_ok()` 直接返回 false，`ambush_set()` 也校验控制权。
  结束回合旁的「待命布防」按钮已移除。
- **[待命] 区域容量（2026-11-24 战报修复）**：规则 107.3.b 每处战场的待命区域容量
  上限 **1 张**，811.1.b 要求布置时该战场当前没有正面朝下的牌（双方共用同一区域）。
  新增 `ambush_zone_used/ambush_zone_free`；`ambush_card_ok()` 要求至少一处
  「我方控制且待命区为空」的战场，`ambush_set()` 显式指定已占用战场会拒绝、
  自动落位会跳过已占用战场；UI 不再显示已占用战场的待命热区；AI/BC 动作列表
  也不再给出非法布置。回归 `tests/verify_ambush_capacity.gd`（23 项）。
- **巨神峰之巅** `ogn-289-298`：征服时记录 2 枚待唤醒符文，`end_turn` 时唤醒。
- **对手战场**：`AppState.opp_battlefields` 跟随对手卡组进入 `BattleSim`，
  AI 优先使用对手所选第 1 张，避免固定拿错战场。
- **战场效果审计**：`docs/battlefield_effects_audit.md` 已覆盖全卡池 **80 张**
  战场，全部接入引擎效果（征服/据守/开始/防守/静态/费用/待命布置等）。
  其中神秘星旋是法术对决时机的近似口径；沙蚀墓穴已改为「目标确定后减免」
  （主动施法先付全费、选目标后退还 1 符能，2026-11-24）。
  费用按 [A]（回收任意符文）真实支付，回归 `tests/verify_bf_ven_cost.gd`（15/0）。
- 巨神峰之巅、力量方尖碑、团结圣坛、崔法利兵营、遗忘丰碑、沉没神庙、
  传奇殿堂、业余排练厅、偶像谷、升格圣坛、星界绝景等默认战场均已实装。

## 2026-11-19 目标限定 / 亮出 / 传奇收口

- **「一名单位」目标限定**：`debuff_s` 支持 `scope`（默认 `enemy`）。
  - 敲诈 `ogn-095`、烟幕弹 `ogn-093`、封冻 `sfd-066`、月蚀 `unl-063`、
    月光之殇 `unl-066`、完美谢幕 `unl-182` 的 -4[S] 模式 → `scope: any`，可对友方；
  - 训练有素 `ogn-058` 一直是 `scope: any`，可给敌方（已补回归锁定）；
  - AI 自动选择：any 减益仍优先敌方，any 增益仍优先友方。
- **完整卡表符能费用**：`CardDB.enriched_cards` 的 `int(power) or 0` 在 GDScript
  中返回 bool，任意非零符能都变成 1（时间扭曲 4 → 1）。已改为显式取值，
  苍穹腾蛟按亮出牌符能洞察恢复正确。
- **[亮出] 通用化**：
  - 候选 = 手牌 + 场上友方（`kind: unit/card/gear`，支持 `tag`/`kw`/`min_energy`）；
  - 刚打出的自己不能作为「另一张友方」；
  - 亮出时锁定单位战力快照（洪荒咆哮按此造成伤害）；
  - 战前仪式（装备）、洪荒咆哮（单位→伤害）、辉映同心（法力≥7→2/4 随从）
    全部接入；法术也可以先亮出再结算，支持「不亮出」，不亮出仍结算无条件部分。
- **牺牲 `unl-173`**：`play_spell` 之前只校验强制额外费用、没有真正支付。
  现在施放前真正摧毁一名友方 5[S]+ 单位（自动优先最弱）；抽 2 + 召 1 休眠符文不变。
- **腕豪传奇 `ogn-269`**：按单位所属方传奇判断（对手侧也生效）；费用改为
  **彩虹符文**（回收任意 1 枚），不再错误要求 chaos，摧破+序理卡组可正常支付。
- **英雄易 `unl-113`**：[法盾]/[游走] 恢复 `[等级6]` 门控，不再开局常驻。
- **颂雷者 `ogn-026`**：`play_block_reason` 检查 `play_ban`，反应/反制也受限；
  禁令在触发式技能结算时置位，结算前的响应窗仍可打反应。
- **[部署] 装备落点**：手牌选中后直接点战场即完成部署（`play_card` 把点击的
  战场传给 `_enter_gear`），不再先点基地、也不再二次弹「选择战场」；
  基地不再被点亮。未指定战场时才回退到 `deploy_bf` 选择。
- **[部署] 摧毁时机（2026-11-20 修正）**：只在**对手据守**该战场时摧毁；
  单纯征服 / 控制权易手不再摧毁（旧实现把征服当据守，战报里误报成「对手据守」）。
  摧毁落在 `try_score(hold)` 的据守行动上，得分被替换/阻止不影响该触发。
- **战场双方单位并存即开战（323.8）**：不止「进入时」——任何结算/清理后只要某战场
  同时存在双方单位、且该战场没有正在进行的战斗，就标记战斗待发生（当前战斗/链未收尾时
  排队）。出牌、移动、链效果（天顶之刃/狩猎律动等）、诱人仙灵/娅希拉拉人全部接入；
  进攻方按「最后进入该战场的单位所属方」推断。[伏击] 加入正在进行的同一场战斗时不另开。
- **战斗后守方存活 → 召回进攻方（468.1.a.2 / 战斗清理 3d）**：一场战斗结算后若守方
  仍有单位存活，把该战场所有进攻方单位召回其基地（召回不是移动，保留伤害与状态，
  也不触发移动效果），不再“双方留在战场继续争夺”。
- **禁军之墙 `sfd-043`**：按「一处战场」实现：先选一处有友方的战场，再撤回该处
  全部友方；不再把所有战场的友方一起撤回。
- **战斗待发生（454–467）**：新增 `pending_battles` FIFO 队列；当前战斗/对决/链
  未收尾时，进入有敌军的另一处战场只排队，收尾后再以进入方为进攻方开战。
  效果移动（驭风而行）支持非当前行动方施放。
- **战斗伤害交互分配（2026-11-20）**：人类侧伤害不足以杀光全部目标时暂停，
  弹出伤害对比 + 目标网格；人类决定先打谁/杀谁，[壁垒]必须先承担、[后排]最后承担；
  AI 侧自动分配；确认后两侧伤害同时结算。回归 `verify_damage_assignment` 24/0、
  `verify_report_fixes_ui` 66/0。
- **AI 默认伤害分配序（2026-11-20）**：同档内由「高战力优先」改为击杀价值序
  `_damage_kill_value`（战力 + 持续收益效果 + 进攻词条 + 费用），引擎单位先死、
  白板大块头后死；[壁垒]/[后排] 硬约束不变；训练/自对弈仍走该默认序。
- **AI 打装备（2026-11-20 修）**：`apply_action` 缺少 `"gear"` 分支，AI 每次
  想打装备都会结束回合（从未打过装备）。已补分支走 `play_card`；自对弈决策数
  随之 52.6 → 68.8，吞吐基准见 `AI.md` §8.6。
- **回归**：`verify_report_fixes_20261119` 61/0、`verify_legends` 103/0、
  `verify_masteryi_deck` 36/0、`verify_extra_sfd2` 152/0。
