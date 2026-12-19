# 游戏音频系统设计 · jimibound

> 状态：设计稿 v1（2026-11-15）。**实现已落地（2026-11-17）**：
> `scripts/AudioDirector.gd`（AutoLoad，14 个 cue，程序化合成，headless 自动禁用）
> + 根目录 `default_bus_layout.tres`；`BattleSim.cue_fired` 是唯一音效语义入口。
> 下方第 0 节是**实装前**的代码勘察，仅保留作设计依据，数据已过期。

---

## 0. 实装前勘察（历史，已过期）

> 下列“0 个音频资产 / 0 行播放代码 / 无总线”是设计前的状态。当前实现见文件头。

| 项目 | 实装前实测结果 | 证据 |
|---|---|---|
| 音频资产 | **0 个**（当时全项目无 wav/ogg/mp3） | `find` 全库扫描 |
| 音频播放代码 | **0 行**（当时游戏脚本无 AudioStreamPlayer） | `grep` 仅命中 `addons/godot_ai` 编辑器插件 |
| 总线布局 | **无** `default_bus_layout.tres`，仅默认 Master | 根目录当时不存在该文件 |
| AutoLoad | 仅 `_mcp_game_helper` 一个 | `project.godot` 当时状态 |
| 逻辑层 | `BattleSim.gd` 19552 行，**零 UI 依赖**（get_node/Sprite/Texture 命中 0） | — |
| 表现层 | `BattleScreen.gd` 5146 行，`render()` 全量重绘，**52 处调用**，仅 5 处 Tween | `BattleScreen.gd:3622` |
| 无头测试 | **108 个** `.gd` 直接驱动 BattleSim | `tests/` |

### 结论：真正的难题不是"没有声音"，是"音效无处可挂"

现有两条事件通路都不足以承载音效：

**通路 A — `changed` 信号**：169 处 `changed.emit()`，但**零 payload**。
它只说"有东西变了"，不说"变了什么"。接这里只能靠状态 diff 反推，改一处逻辑就可能误判，是高脆弱度方案。

**通路 B — `log_line(msg, kind)`**：1216 处调用，是唯一的语义出口，`kind` 三值分布：

| kind | 次数 | 含义 |
|---|---|---|
| `sys` | 623 | 系统提示 |
| `good` | 410 | 对己方有利 |
| `bad` | 86 | 对己方不利 |

**致命点：`kind` 编码的是"情感倾向"，不是"动作类型"。**
抽牌、回血、得分、强化——全部是 `good`。拿它做音效，结果是"所有好事同一个声、所有坏事同一个声"。不可接受。

**因此：必须新增一条带语义类型的 cue 通道，而不是改造现有信号。**

---

## 1. 声学定位

三个形容词定调，全部素材选型以此为准绳：

> **干燥（Dry）· 木质（Wooden）· 克制（Restrained）**

- **干燥**：这是桌面/棋盘的俯视场景，不是洞穴也不是战场。混响近乎为零，**禁止长尾**。
- **木质**：核心材质是**纸、木、石、竹**。这是本作的听觉签名。
- **克制**：一次玩家操作最多 2 声。

### 明确禁用清单（"花哨"的具体定义）

| 禁用 | 原因 |
|---|---|
| Sub-bass 低频冲击（<60Hz 轰鸣） | 动作/射击游戏语言，与卡牌静态构图冲突 |
| 多层叠加"史诗起手音" | 一回合 10–20 次操作，第 3 次就令人烦躁 |
| 长混响尾巴（>1.5s） | 回合制节奏会被拖糊 |
| 金属撞击 / 电子 whoosh | 与水墨国风视觉不符 |
| 音高随机 >±3% | 会产生卡通感，破坏沉静基调 |
| 语音播报 / 数值朗读 | 信息已由 UI 文本承载，重复 |

---

## 2. 架构设计

### 2.1 核心纪律：BattleSim 永不持有音频引用

这是本设计最重要的一条工程约束：

```
BattleSim（纯逻辑，无头可跑）
    │  cue_fired(cue: String, data: Dictionary)
    │   —— 只发字符串和字典，不 import 任何音频类
    ▼
AudioDirector（AutoLoad 单例）
    │  查表 → 选变体 → 走 bus → 播
    ▼
AudioStreamPlayer 池
```

**为什么这样切：**
- 108 个无头测试直接驱动 `BattleSim`，**若在其中 `new AudioStreamPlayer`，测试环境无声卡/音频服务器时序，会引入 flaky**。
- 信号发出后**无人监听则零副作用**。headless 测试里没有 AudioDirector 实例，`cue_fired` 空转，测试行为完全不变。
- 逻辑层保持可移植（未来导出模拟器、平衡性跑批都不受影响）。

### 2.2 BattleSim 侧唯一改动

```gdscript
# scripts/BattleSim.gd  — 与现有 3 个 signal 并列
signal cue_fired(cue: String, data: Dictionary)
```

**不新增任何函数**，在既有动作点插入一行 emit。挂点见 §3。

### 2.3 AudioDirector（AutoLoad）

```gdscript
extends Node

const MAX_VOICES := 16
var _pool: Array[AudioStreamPlayer] = []
var _last_play: Dictionary = {}      # cue -> msec，冷却门控
var _global_gate_ms := 0             # 全局 24ms 门控

func _ready() -> void:
    for i in MAX_VOICES:
        var p := AudioStreamPlayer.new()
        p.bus = "SFX"
        add_child(p)
        _pool.append(p)

func on_cue(cue: String, _data: Dictionary) -> void:
    var now := Time.get_ticks_msec()
    # 门控 1：同 cue 60ms 冷却，防连锁叠爆
    if now - int(_last_play.get(cue, -999)) < 60:
        return
    # 门控 2：全局 24ms 内最多 2 声
    if now - _global_gate_ms < 24:
        if _voices_this_gate >= 2: return
    ...
```

> 注：`_voices_this_gate` 等计数为示例骨架，实现时补齐。

### 2.4 总线布局（新建 `default_bus_layout.tres`）

```
Master  (-0 dBFS)
├── Music      → -22 dBFS 恒定，Ogg 流式
├── SFX        → -12 dBFS 峰值
│   ├── Card     纸牌类（本作主音色）
│   └── Impact   伤害/摧毁
├── UI         → -10 dBFS，PCM，优先级最高永不被偷
└── Ambience   → -26 dBFS（可选，地图/构筑界面）
```

**为什么 BGM 压到 -22**：卡牌游戏的听觉主角是"操作反馈"，不是配乐。BGM 高于 -20 会与卡牌音争夺注意力。这一条是"不花哨"的混音层保障。

---

## 3. 事件清单（严格克制：14 类，已实现）

原则：**只给"玩家决策的结果"发声，不给"系统内部计算"发声。**
1216 处 `log_line` 里，真正需要声音的只有 14 个动作点。

| # | cue | 实际挂点 | 材质 | 变体 | 优先级 |
|---|---|---|---|---|---|
| 1 | `card_play` | `BattleScreen._complete_play()` 中 `sim.play_card()` 返回 true 后 | 纸牌 | 4 | 1 |
| 2 | `card_draw` | `BattleSim.draw_cards()` 入口（`n > 0` 时，多张只发 1 声） | 纸牌 | 3 | 1 |
| 3 | `card_discard` | `resolve_discard()` 与 `_auto_discard()` 各一处 | 纸牌 | 3 | 3 |
| 4 | `damage_hit` | `assign_damage()` 入口（`dmg > 0` 且有目标） | 木击 | 4 | 2 |
| 5 | `unit_destroyed` | `kill_unit()` 的 `units.remove_at()` **之后** | 石裂 | 3 | 2 |
| 6 | `score_up` | `_grant_bonus_score()` + 燃尽加分两处 | 竹梆 | 2 | 0 |
| 7 | `turn_start` | `start_turn()` 入口 | 木击 | 1 | 1 |
| 8 | `turn_end` | `end_turn()` 的 `winner != -1` 守卫之后 | 木击 | 1 | 3 |
| 9 | `buff_apply` | `do_empower()` 成功返回前 | 竹梆 | 3 | 3 |
| 10 | `chain_trigger` | `chain_push()`（"后打出"压链；起始压入已由 card_play 覆盖） | 竹梆 | 2 | 2 |
| 11 | `legendary` | `legend_trigger()` 中 `did == true` | 竹梆 | 1 | 0 |
| 12 | `victory` | `BattleScreen._on_finished()` 且 `who == 0` | 竹梆 | 1 | 0 |
| 13 | `defeat` | `BattleScreen._on_finished()` 且 `who != 0` | 石裂 | 1 | 0 |
| 14 | `ui_click` | `BattleScreen` 用 `node_added` 拦截所有 `BaseButton.pressed` | 木键 | 1 | 0（永不被偷） |

### 两处与初版设计不同的实测调整

**① `heal` 被删除（15 → 14）**
设计阶段假设有通用治疗机制。实测 `BattleSim.gd` 里 `heal` 仅出现 4 次，全部属于单卡效果
`heal_units_move_enemy_base`（移除伤害），**不存在通用治疗流程**。按"不为不存在的机制占位"
原则移除，避免留下永远不会响的 cue。

**② `unit_destroyed` 挂在 `units.remove_at()` 之后，而不是 `kill_unit()` 入口**
`kill_unit()` 前面有一连串替换效果会提前 `return` 且**不摧毁单位**：`save_next_death`
（战术撤退）、`_zhonya_replace`（中娅沙漏）、`_legend_wrist_replace`（腕豪）、索拉卡重定向。
挂入口会在这些"单位没死"的情况下误响。挂在真正移除之后才准确。

**③ `ui_click` 用 `node_added` 全局拦截，不逐个改按钮**
`BattleScreen` 的按钮多为 `render()` 时动态重建，逐个 `connect` 会随重建丢失。改为监听
`SceneTree.node_added`，任何 `BaseButton` 进树即自动接线，一处覆盖全部按钮。

### 变体数量的作用

变体 ≥3 不是奢侈，是**抗疲劳**：同一 cue 连续 24 次触发不得出现可辨识重复。无变体 = 第 5 次操作就烦。

### 明确不做的

- ❌ 每个单位独立脚步/呼吸
- ❌ 棋盘格子 hover 音（14 个 `Button.new()` 已有视觉反馈，不必叠声）
- ❌ 战报滚动的逐行音
- ❌ 抽牌每张独立音（手牌抽 5 张 = 5 声连击，糊成噪音；改为**一次抽牌只发 1 声**，`data.count` 传数量供换音高）

---

## 4. 自适应音乐

### 只做横向段落切换，不做纵向强度分层

| 状态 | 曲目 | 切换 |
|---|---|---|
| 探索 / 构筑 | `bgm_explore` | — |
| 对局 | `bgm_battle` | 2.0s 交叉淡化 |
| 决胜（接近 8 分） | `bgm_final` | 2.0s 交叉淡化 |

**为什么不给 `CombatIntensity` 0–1 连续参数**：
那是 FPS/动作游戏的模型——音乐强度跟随实时战况连续插值。本作是**回合制**，节奏由玩家思考速度决定。玩家长考时若音乐持续"抽搐"，恰恰是最大的花哨感来源。段落切换只发生在明确的系统节点（进入对局 / 接近胜利），玩家对此无感知，**这正是好设计——如果玩家注意到音频切换，它就失败了**。

### 决胜阈值

复用现有常量 `WIN_SCORE`（8 分）。某方 ≥6 分（即差 2 分）切入 `bgm_final`。不新增可调参数，沿用既有规则常量，避免数值双源。

---

## 5. 预算

| 平台 | Max Voices | 说明 |
|---|---|---|
| PC (Windows) | 32 | 本项目主目标 |
| 移动端 | 16 | GL Compatibility 已开，按低端对齐 |

| 类别 | 预算 | 格式 | 策略 |
|---|---|---|---|
| SFX 池 | 8 MB | ADPCM | <2s 全解压进内存 |
| Music | 6 MB | Ogg Vorbis | 流式 |
| UI | 512 KB | PCM | 零延迟，不可压缩 |
| Ambience | 4 MB | Ogg Vorbis | 流式 |

**CPU**：Godot 内置混音，无 FMOD DSP 开销。目标 <0.5ms/帧（桌面）。

---

## 6. 关键技术决策：不引入 FMOD / Wwise

通用音频工程规范倾向"所有游戏音频走中间件事件系统"。**本项目明确不采用**，理由全部基于实测：

| 论点 | 依据 |
|---|---|
| 事件量小 | 15 类 cue、约 35 个音频文件。中间件的核心价值是管理上千事件，这里用不上 |
| 无 3D 空间音频需求 | 2D 棋盘俯视，无遮挡、无距离衰减、无 HRTF。中间件最强的一块能力直接为空 |
| 目标设备低 | GL Compatibility 渲染，引入 FMOD 等于多一条 200MB 级 bank 与不可见构建断点 |
| 团队规模 | 无专职音频实现岗，多一层工具链 = 多一处长期腐化点 |
| 无头测试 | 108 个测试纯 headless。中间件初始化在无音频设备环境是已知风险源 |

**结论：Godot 原生 `AudioStreamPlayer` + `AudioStreamPlayer2D`（若未来需要）+ 自建 bus 布局，完全覆盖需求。** 这是基于项目实况的取舍，不是偷懒——过早引入中间件属于过度工程，且**没有任何可见产出**。

若未来出现「同一 cue 需要 12 种实时参数联动」这类需求，再评估迁移；当前 15 类静态 cue 不具备该特征。

---

## 7. 实施路线

| 阶段 | 交付 | 验收 |
|---|---|---|
| **P1 骨架**（无需音频素材） | `default_bus_layout.tres` + `AudioDirector` AutoLoad + `cue_fired` 信号通道 | 用 1 个临时正弦波走通 card_play → bus → 出声；108 测试全绿 |
| **P2 核心 6 音** | `card_play` / `card_draw` / `damage_hit` / `unit_destroyed` / `score_up` / `ui_click` | 打一局完整对战，无重复疲劳感、无叠爆 |
| **P3 补全 15 类** | 其余 9 类 cue + 全局门控调参 | 一回合 20 次操作压测，voice 不超预算 |
| **P4 音乐** | 3 段 BGM + 交叉淡化 | 对局/决胜切换无感知 |
| **P5 混音** | 总线电平校准、变体扩充 | 桌面 + 耳机双听感校验 |

**P1 必须在无素材状态下可验收**——这样音频链路的风险与美术排期解耦，不会因为等素材卡住架构。

---

## 8. 成功标准

- 无一次音频导致的帧率抖动（桌面 GL Compatibility 实测）
- 14 类 cue 全部配置变体与优先级，**无一个以默认值上线**
- 一回合 20 次操作压测下，同时发声 ≤2，无糊音
- 音乐切换在 3 个状态节点均无感知
- 所有世界内音效（卡牌、单位）走 SFX bus，UI 独立且永不被偷

---

## 9. 实施记录（P1 已完成）

### 9.1 已落地文件

| 文件 | 说明 |
|---|---|
| `default_bus_layout.tres` | 4 条总线，电平已按 §2.4 写入 |
| `scripts/AudioDirector.gd` | AutoLoad 单例：16 voices 池、14 类 cue、双重门控、优先级抢占、程序化合成 |
| `project.godot` | `[audio]` 指向布局 + `[autoload]` 注册 AudioDirector |
| `scripts/BattleSim.gd` | **+12 行**（纯 insertions，0 deletions）：1 个 `cue_fired` 信号 + 7 处 emit |
| `scripts/BattleScreen.gd` | `_attach_audio()` / `_cue()` / `node_added` 拦截；打牌、胜负、UI 三处触发 |
| `tests/verify_audio_cues.gd` | 87 项断言 |
| `tests/verify_audio_syntax.gd` | 8 项语法闸门 |
| `tests/export_audio_preview.gd` | 导出 14 个 wav 供试听 |

### 9.2 验证结果

**`verify_audio_cues.gd` — CHECKS=86 FAILS=0**
- 4 条总线名称/电平/汇入 Master 正确，且 `AudioServer.get_bus_index()` 确认引擎真的加载
- 14 类 cue 齐全，优先级/时长/变体数合法
- 真实跑一局 AI 对战捕获 **6 种 cue、61 次**：
  `turn_start` 16 / `card_draw` 21 / `turn_end` 15 / `unit_destroyed` 5 / `card_discard` 2 / `damage_hit` 2
- **零未登记 cue**（防拼写错误的回归网）
- headless 下 `should_disable()` 为 true、未建播放器、`play()` 空转

**`verify_audio_syntax.gd` — 8 项 PASS**
`BattleSim.gd`（19552 行）与 `BattleScreen.gd`（5146 行）均可被引擎完整解析。

**战斗逻辑零影响（强证据）**
改动前后各跑一次 `sim_smoke.gd`，统计量**逐项完全一致**：
`wins 4/6 · hold=119 · conquer=27 · legend=30 · power=174 · recycle=174 · bad=66`。
随机数消耗与战斗结果都没变，证明音频层与逻辑层彻底解耦。

> 附带发现（**与音频无关，属既有基线**）：`sim_smoke` 报 `bad=66 ["home","home","home"]`，
> 来自 `invariants()` 对"单位出现在基地行"的判定（`BattleSim.gd:19540`）。
> 该测试在接入音频前就是 FAIL 状态（历史记录为 bad=29），当前工作区另有大量未提交的
> `data/godot_game_data*.json` 改动。**音频改动零删除、零逻辑变更，不可能导致此项**，
> 建议另立任务排查。

### 9.3 程序化合成（P1 音色）

不依赖任何素材文件，用噪声 + 一阶滤波 + 指数包络合成四种材质：

| 材质 | 合成方式 | 用于 |
|---|---|---|
| `paper` 纸牌 | 高通白噪声（急促"沙"）+ 190Hz 木质支撑 | card_play / draw / discard |
| `wood` 木击 | 低频正弦 + 低通噪声木屑 + 二次谐波硬音头 | damage_hit / turn_start / turn_end |
| `stone` 石裂 | 低通噪声碎裂 + 极低频闷响 + 高频颗粒 | unit_destroyed / defeat |
| `bamboo` 竹梆 | 短促音高 + 二次谐波，衰减快 | score_up / buff / chain / legendary / victory |
| `click` 界面 | 极短音高脉冲 | ui_click |

### 9.4 电平校准（踩过一个坑，记录下来）

**初版缺陷：双重衰减。** 把总线电平（UI -10）和每个 cue 的 `dg` 都当成绝对调整，
导致 `ui_click` 最终只有约 **-21.7 dBFS，几乎听不见**；竹梆类峰值仅 26%，明显弱于木击的 42%。

**修正：源电平自动归一化到 -5 dBFS，`dg` 只做 cue 间的相对微调（±5 dB 内）。**
实测 14 个 wav 峰值**全部精确 -5.0 dBFS，零削波**。

最终输出（源 -5 + dg + 总线）：

| cue | dg | 总线 | 最终峰值 |
|---|---|---|---|
| `unit_destroyed` | +2 | SFX -12 | **-15 dBFS** |
| `damage_hit` | +1 | SFX -12 | -16 dBFS |
| `card_play` | -1 | SFX -12 | -18 dBFS |
| `turn_end` | -3 | SFX -12 | -20 dBFS |
| `victory` | +3 | SFX -12 | **-14 dBFS** |
| `ui_click` | -5 | UI -10 | **-20 dBFS** |

### 9.5 试听

```
reports/audio_preview/_all_cues.wav   # 14 个音效按对战流程连播，5.54 秒
reports/audio_preview/<cue>.wav        # 单个音效
```

重新生成：`godot --headless --path . --script res://tests/export_audio_preview.gd`

> **这些是占位音色，不是最终素材。** 程序化合成的价值在于：链路已在无素材状态下完整闭环，
> 且能用真实手感（纸/木/石/竹）判断"花哨程度"是否达标。正式录音到位后，
> 只需替换 `AudioDirector._stream_for()` 的取材逻辑，其余架构不动。

---

## 10. 四音色方案（2026-11-25 新增，2026-11-30 扩为四档）

玩家可在开始页「设置 → 音乐 → 音效风格」四档自选，偏好存 `settings.cfg [audio] sfx_profile`；

| 方案 | id | 声学定位 | 合成机理 |
|---|---|---|---|
| 水墨 · 静 | `ink` | 默认。干燥 / 木质 / 克制（§1 原定位） | 纸木石竹：噪声 + 一阶滤波 + 指数包络 |
| 电玩 · 锐 | `arcade` | 锐利 / 电子 / 芯片感（街机掌机的方波语言） | 扫频方波锯齿 + tanh 软削波 + 分层瞬态 |
| 水晶 · 透 | `crystal` | 清脆 / 通透 / 晶莹（玻璃水晶敲击语言） | 非谐波泛音簇 + 微失谐拍频 + 高频闪烁瞬态，无饱和 |
| 联盟 · 燃 | `lol` | 魔幻 / 锐击 / 史诗（MOBA 竞技场的号角语言，纯程序化合成、非采样） | 整数谐波叠音 + 魔法扫频 chirp + 打击瞬态 + 和弦 stinger + 短双回声 |

> **id 迁移链**：2026-11-25 初版把方波扫频叫 `esports`，维护者听后指出那是"电玩"不是"电竞"，
> 旧值 `esports` 迁到 `arcade`（音色原样保留）；其后硬核电竞档 `arena` 于 2026-11-27 被删除，
> 第三档由全新 id `crystal`（水晶·透）接替。旧存档里的 `arena` 在 `AppState.load_settings` 映射到
> `crystal`——保留玩家"选了第三档"的意图，不静音、不误落回水墨；`crystal` 用全新 id 与旧值彻底隔离。
> 2026-11-30 新增第四档 `lol`（联盟·燃）：与旧 `arena`（电竞·燃）**音色无关**，用全新 id 避免老存档混淆；
> 该档是全新魔幻史诗音色，不复用任何被删除档位的波形或参数。

### 电玩 / 水晶 / 联盟分材质设计

| kind | 电玩 `arcade` | 水晶 `crystal` | 联盟 `lol` |
|---|---|---|---|
| `paper` | Digital Swipe：锯齿 2600→700Hz 下滑 + 高通噪声 | Glass Flick：1180Hz 起非谐波泛音簇 + 极短高通闪烁，"叮"一声脆响 | Arcane Cast：380→1430Hz 上扬 chirp + 谐波尾 + 施法气流，"嗖"一声甩出法术牌 |
| `wood` | Punch：kick pitch drop + 方波硬芯 + 软削波（tanh×1.7） | Crystal Strike：泛音簇主体 + 1.006 微失谐拍频 + 4200Hz 明亮音头 | Blade Strike：6 次整数谐波 body + 宽带瞬态 + 4 倍频金属边，剑刃命中的"啪" |
| `stone` | Impact Crash：sub drop + 失真噪声爆裂 | Glass Shatter：高频泛音簇 + 碎屑噪声 + 后段二次微裂 | Arcane Burst：下坠 sub 冲击 + 谐波爆裂 + 碎裂颗粒，法术炸开 |
| `bamboo` | Synth Chime：上扬 bend + 方波 + 五度叠音 | Crystal Chime：纯泛音簇 + 1.004 拍频荡漾，透亮不刺耳 | Epic Fanfare：根音 + 大三度 + 纯五度 + 八度，三音依次进入的上行号角 + 铃铛点缀 |
| `click` | Mech Click：方波瞬态 + 高频 tick，2ms | Glass Tick：1600Hz 起极短正弦 + 高通噪声，干净利落 | Arcane Tick：6 次整数谐波 + 高通闪烁，3ms 干净魔法轻点 |

**水晶泛音比例**取 `1 : 2.31 : 3.87 : 6.11`——玻璃棒/晶体的非谐波分音，整数倍会变风琴失去玻璃感；
刻意区别于旧电竞的 Rayleigh 钟比 `1 : 2.76 : 5.40 : 8.93`。**全程不做 tanh 饱和**，饱和会让水晶变"脏"，
保留纯正弦叠加才有透明质感。拍频（相邻分音 ±0.4%~0.6% detune）模拟水晶共振的缓慢振幅起伏。

**联盟谐波叠音**取整数比 `1 : 2 : 3 : 4 : 5 : 6`、振幅 `1/k` 递减——整数倍才有"有音高的乐音感"（管弦/铜管），
刻意与水晶的非谐波相对；5.5Hz 轻微 vibrato（±0.4%）让叠音像活奏而非电子琴。魔法空间感用 **11ms / 23ms 两个离散回声**
（增益 0.16 / 0.09）实现，混在 dry 副本上避免链式反馈；不用长混响——回合制高频触发下长尾会拖糊节奏。
得分/传奇的号角为根音 + 大三度(1.26) + 纯五度(1.50) + 八度(2.0)，后两音延迟 6% / 12% dur 依次进入，形成吹响推进感。

### 不变的纪律

- 14 个 cue、优先级、双重门控、总线电平全部不动；四档源电平都归一化到 **-5 dBFS**，`dg` 仍然只做相对微调。
- 音高抖动：水墨 ±2%、电玩 ±4%（数字音的能量感）、水晶 ±2.5%（轻微浮动模拟每次敲击的细微差异，不过头破坏通透质感）、联盟 ±3%（技能/号角的自然演奏浮动，不像电玩那样电子化）。
- 依旧**干燥无长混响**：回合制下 14 类 cue 高频触发，长尾会拖糊节奏。
- 不引入素材文件与中间件；切换只换合成函数 + 缓存键（`cue|profile`），运行时即时生效。

### 取向实测（自相关乐音性 + 差分亮度，客观核对四档区分）

| 类别 | 指标 | 水墨 | 电玩 | 水晶 | 联盟 | 解释 |
|---|---|---|---|---|---|---|
| 出牌 card_play | 自相关周期性 | 0.124 | 0.172 | **0.906** | 0.157 | 水晶纯泛音"叮" vs 联盟魔法扫频"嗖"——刻意相反，乐音性拉开 5.8× |
| 受击 damage_hit | 自相关周期性 | 0.918 | 0.520 | 0.822 | **0.973** | 联盟整数谐波剑击乐音性四档最高，是电玩方波的 1.9× |
| 得分 score_up | 差分亮度 | 0.0047 | 0.0102 | 0.0118 | **0.0122** | 水晶/联盟都亮于水墨约 2.5×，但机理不同（泛音簇 vs 号角） |
| 单位毁灭 unit_destroyed | 差分亮度 | 0.0088 | 0.0094 | **0.0191** | 0.0079 | 玻璃碎裂高频碎屑最亮；联盟法术爆裂偏低频 body |
| 传奇 legendary | 差分亮度 | 0.0036 | 0.0131 | 0.0148 | **0.0148** | 联盟大三和弦号角与水晶风铃并列最亮，是水墨的 4× |

> 注意：出牌类**不能用差分亮度判**——水墨纸牌的高通噪声差分天然偏高（0.053 > 水晶 0.019），
> 但那不代表更"亮"，而是更"噪"。故改用自相关乐音性区分"泛音 vs 噪声"。
> 四档不是同一条亮度的滑块，而是四种不同的声学语言。

### 试听与验证

```
reports/audio_preview/ink/_all_cues.wav     # 水墨连播，5.54 秒
reports/audio_preview/arcade/_all_cues.wav  # 电玩连播，5.54 秒
reports/audio_preview/crystal/_all_cues.wav # 水晶连播，5.54 秒
reports/audio_preview/lol/_all_cues.wav     # 联盟连播，5.54 秒
reports/audio_preview/<方案>/<cue>.wav      # 单音
```
重新导出：`godot --headless --path . --script res://tests/export_audio_preview.gd`
方案验证：`godot --headless --path . --script res://tests/verify_audio_profiles.gd`（156 项断言）
