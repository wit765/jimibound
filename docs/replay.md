# 战报复盘（Replay）

> 目标：战报不再只是文字。导出时同时生成一份 **结构化复盘 JSON**，
> 之后可以在对战页逐帧回放整局的棋盘、手牌、符文、装备、比分与击杀/回响呈现。

## 1. 怎么导出

对战页右上角 `☰` → **导出战报**；回放页的顶部回放条也有 **导出战报**；
首页「战报回放」抽屉选中一份后，底部 **分享战报** 会直接进入回放并自动弹导出。
同一时间戳下会生成两个文件：

| 文件 | 内容 |
| --- | --- |
| `user://reports/battle_YYYYMMDD_HHMMSS.md` | 人读战报：设置、双方卡表、完整时间线、复盘说明 |
| `user://reports/battle_YYYYMMDD_HHMMSS.json` | 复盘文件：构造参数 + 全量日志 + 逐帧状态 + 视觉事件 |

导出成功后会把 Markdown 战报按约 6000 字符分段复制到剪贴板，
弹窗内用「上一段 / 复制本段 / 下一段」逐段粘贴分享；复盘 JSON 仍在 `user://reports` 内。

**联机战报**：房主点「导出战报」直接生成本地完整战报；客机点「导出战报」会
通过 `NetMatch.request_report()` 向房主请求，房主用权威 sim 生成 JSON + Markdown、
GZIP 压缩后回传，客机解压并保存到自己的 `user://reports`（文件名冲突自动加后缀）。
因此客机拿到的也是**完整**的时间线与卡表，Markdown 里的「你/对手」是房主视角。

## 2.1 种子导入 / 同牌序开局（只复现牌序）

战报 Markdown 的「种子复现」一节、以及复盘 JSON 的 `meta.seed_code`，都会带一段
`SEED1-…` 种子码。它压缩保存了：

- 对局种子
- 卡池 / 赛制 / 传奇 / 英雄（`bundle`）
- 双方卡组、符文、战场、先手（`setup`）
- 大厅展示用的卡组名（`meta.deck_name`）

**两种复现口径要分清：**

| 入口 | 复现内容 | 换备 / 调度 |
| --- | --- | --- |
| 开始页「种子导入」/ 回放抽屉「同牌序开局」 | 种子 + 卡组/战场/先手 + **牌序** | **玩家自选**（不自动套用原局） |
| 开始回放 → **继续战斗** | 战报快照（含换备/调度结果） | **按记录还原，不再询问** |

种子路径的细节：

- 对战页跳过战前准备，直接用码里的卡组、战场和先后手建 sim；牌序与原始对局一致。
- 起手在换备之后发放：如果换备选择与原局不同，起手会不同；换备相同则起手一致。
- 允许把整段战报一起粘进去，解码会自动截取 `SEED1-` 之后的内容。
- 只填纯数字也可以：仅固定种子，卡组/战场沿用当前大厅选择（不保证与战报一致）。
- 回放抽屉的「同牌序开局」对老战报没有 `seed_code` 时，会用
  `decks` / `battlefields_ids`（没有则名称→ID）重建卡组码。
- 复盘 JSON 带 `meta.card_sig`（本局用到的卡表签名）。导入/回放时若当前卡表签名
  不同，会提示「卡表已更新」，说明这次复现可能和原局有差异。
- 种子码只复现**初始条件**；后续走法/AI 决策仍需按原局重现，才会得到同样的展开。
- 复现依赖同一版本/同一卡池与同一套 AI 权重；跨版本更新后牌序或卡组内容可能变化。
- **RiftAtlas 官方回放也能种子复现**：官方 JSON 本身没有本地种子。转换时
  `RiftatlasReplay._extract_opening()` 从官方 `mulligan` 帧还原「洗牌完成、调度之前」
  的整副主牌堆（数组末尾是牌库顶）与符文牌库顺序，写入转换结果的 `opening`。
  `SeedCode.from_replay()` 把它嵌进 `setup.opening`（改为 AI 模式 + 延迟发牌），
  `BattleSim` 开局按 `setup.opening` 建牌库/符文库而不是重洗 → 进入调度窗时双方起手、
  余下牌库顺序、符文库顺序与官方完全一致；后续抽牌用 `replay_id` 派生的确定性种子。
  没有 `mulligan` 帧（半场录像）时退回按同卡组/战场重开（牌序重洗），界面会提示。
- **「种子导入」也能直接粘贴 JSON**：除 `SEED1-…` 种子码与纯数字外，输入框还接受
  RiftAtlas 官方回放 JSON（`riftatlas-replay`）或本机复盘 JSON（`riftbound-replay`），
  以 `{` 开头即按 JSON 转换后按同牌序/同配置开新局。

对战页 `☰` → **载入复盘** → 选 `user://reports/*.json`。

回放是**只读模式**：不跑 AI、不接收出牌/移动/结束回合操作。
顶部出现回放条：

- `⏮ / ◀ / ▶| / ⏭`：首帧、上一帧、下一帧、末帧
- `▶ 播放 / ⏸ 暂停`：自动逐帧播放
- `速度`：0.5x / 1x / 2x 循环
- **`复盘分析`**：打开仿「符文知知」报告页的复盘浮层（`ReplayInsightsPanel`）。首页「战报回放」抽屉底部也有同名按钮，选中战报后可直接打开，无需先进入回放。
  单列居中 1000px 报告：墨色对局头（双方传奇卡图/名称/战场 + 超大比分）→ 视角切换（蓝方 ↔ 红方）→
  胜率逐回合卡片（双方胜率条 + 曲线，橙色选中列 / T 关键回合标记 / 回合+比分横轴）→
  步进台（关键回合导航、焦点卡图、花费：法力+符能 / 手牌 / 胜率变化与主因 / 打法倾向（8 局真人对局查表）/
  双方出牌清单（带卡图）/ 视角方手牌 + 对方手牌点击展开 / 手牌预估 / 右侧大号胜率变化与原因）→
  本局表现 → 战场得分（战场卡图 + 双方征服/据守回合）→ 逐回合轴线列表（100%→0% 胜率轴、阶梯胜率线与色带、
  中轴回合方块、左右分栏行动方浅底、卡图缩略出牌项、关键/选中回合展开胜率变化与打法小横条、全部收起）→
  双方资源差距走势 → 口径说明。从回放页打开时，点曲线/回合表会同步把背后回放定位到该回合末帧
  （`_replay_seek_turn`）；键盘 `← →` 逐回合、`Esc` / 「返回回放」关闭。官方回放与本机战报通用，分析结果按回放缓存。顶栏 **导出 PDF** 把整份报告离屏渲染为 A4 分页 PDF（手写 PDF 1.4，内嵌页面 JPEG，不依赖插件）。
- **`继续战斗`**：从当前帧退出只读回放，恢复成可交互对局。
  点击后先选席位：
  - **我控制 side 0（先手）· 对手 AI 接管**
  - **我控制 side 1（后手）· 对手 AI 接管**
  - **纯自对弈 · 两侧都由你操作**

  续战保留原 `setup` 的卡池/卡组/AI 档位与种子，并恢复该帧的 RNG；
  选 side 1 时视角/手牌/基地切到后手方，AI 在对手回合自动行动。
  当前帧已分胜负或不是 MAIN 阶段时按钮不可用。续战后菜单里仍可随时
  「AI 接管 side 0/1」或收回人类。
- `退出复盘`：返回开始页

自动播放遇到击杀/回响结算窗时会自动确认，不需要手动点。

### AI 接管（任意一侧）

`BattleSim.ai_sides` 决定 AI 模式下哪一侧由 AI 操作：

- 空数组 = 旧口径 `[false, true]`（side 0 人类 / side 1 AI）；
- `[true, false]` = side 0 AI / side 1 人类（战报继续选后手）；
- `[false, false]` = 纯自对弈（配合 `mode="hotseat"`）。

对局菜单新增「side 0 / side 1：AI 接管 / 人类」两项，随时可切；联机客机点它
会发 `set_ai_takeover` 意图，由房主改权威 sim 后回推。客机那侧被 AI 接管后，
客机的操作意图会被房主拒绝，AI 计时器在房主侧推进。

## 3. JSON 结构（version 1）

```json
{
  "format": "riftbound-replay",
  "version": 1,
  "created": "2026-11-17T18:00:00",
  "meta": {
    "seed": 1794048839092,
    "seed_code": "SEED1-...",
    "mode": "AI",
    "format": "wild",
    "ai_strength": "guard",
    "card_sig": "a1b2c3d4e5f60708",
    "first_side": 0,
    "winner": -1,
    "score": [2, 2],
    "turns": 3,
    "deck_name": ""
  },
  "bundle": {
    "pool_id": "ALL", "pool": "ALL", "format": "wild",
    "use_custom": false, "legend_id": "", "hero_id": ""
  },
  "setup": { "mode": "AI", "format": "wild", "defer_deal": true, "...": "BattleSim 构造参数" },
  "battlefields": ["团结圣坛", "攀圣长阶"],
  "battlefields_ids": ["unl-...", "unl-..."],
  "decks": { "side0": ["..."], "side1": ["..."], "side0_runes": ["..."], "side1_runes": ["..."] },
  "log": [{ "t": "T1", "m": "……", "c": "sys" }],
  "snapshots": [
    {
      "seq": 3, "turn": 2, "side": 0, "phase": "MAIN",
      "label": "最近一条战报",
      "log_index": 57,
      "fx_seq": 12,
      "rng_state": 123456789,
      "state": { "units": [], "ps": [], "control": [], "gear": [], "...": "完整引擎状态" },
      "fx": [{ "kind": "unit_play", "cid": "...", "seq": 10 }]
    }
  ]
}
```

- `bundle` + `setup` + `meta.seed`：重建同一份卡池、传奇/英雄、禁卡口径、
  自建卡组/符文/战场与先后手。
- `battlefields` 是显示名，`battlefields_ids` 是实际 id；老战报复现优先用
  `battlefields_ids`，没有时按当前卡池做名称→ID 映射。
- `log`：全量战报（不受侧栏 240 行裁剪）。
- `snapshots[].state`：稳定决策点的**完整引擎状态**（约 130 个字段）：
  回合/阶段/比分/控制权、双方手牌/牌库/废牌堆/符文、单位（位置、休眠、伤害、
  增益、强化、标签）、装备与部署、待命盖牌、放逐区、经验、战场标记等。
  单位/装备上的整张 `card` 数据会替换为 `cid` 引用，还原时从重建卡池补回；
  指示物（`is_token` / 空 cid）的运行时卡面原样保留。
- `snapshots[].fx`：自上一帧以来的视觉事件（击杀、回响、飞卡、炸弹……），
  回放时按快照区间重新灌进 `fx_queue`，由现有动画层播放。
- `rng_state`：该帧的引擎 RNG 状态，预留给后续「从任意帧重新推演」。

## 3.1 RiftAtlas 官方回放导入（`riftatlas-replay` v2）

对局菜单「载入复盘」、开始页「战报回放」抽屉的 **「导入 JSON」** 按钮（可从任意目录
选文件并复制进 `user://reports/`），或直接把文件放进 `user://reports/` 后点「刷新」，
都可以载入 RiftAtlas 官方导出的 `riftatlas-replay-*.json`：

- 官方格式是节点表（`nodes` + `root`，`{"r": idx}` 引用）；Godot 的 JSON
  解析器会把下标连续的对象读成 Array，解码层两种容器都接受。
- `scripts/RiftatlasReplay.gd` 负责解码并转成本机 `riftbound-replay` v1：
  卡号（含异画 `A` 后缀）→ 本地 `cards.json` 卡 id；官方
  `battlefieldA/B/Token` → 本机 `bf0/bf1/bf2`（男爵巢穴）；`board.*` 按卡牌
  type 拆成本机 `units / gear / deployed / ambush`，手牌/牌库/废牌/放逐/
  符文区/符文库/比分/经验写入 `ps[side]`；官方日志（每帧 `state.log`
  新在前、上限 100 条）按帧去重合并成完整时间线。
- 转换时提取 `opening`（官方 `mulligan` 帧的洗牌后/调度前牌序与符文库顺序），
  用于「同牌序开局 / 种子导入」复现官方起手与牌库顺序（见 §2.1）。
- 官方回放没有本地种子（`meta.seed=0`）：转换后的 `meta.seed` 用 `replay_id`
  派生一个确定性值，供本机重建、种子码与导出战报口径统一（不改变官方帧内容）。
- 官方状态不保存伤害/临时战力/战场控制权等瞬态字段：这些不编造，回放中
  保持中性（伤害 0、控制权无）。官方文本日志是英文原文。
- 官方回放只读：`meta.source = "riftatlas-replay"`，回放条禁用「继续战斗」
  （缺瞬态字段与 RNG，续战会失真；要按同开局继续打请用「同牌序开局」）。
  转换后的帧保留 `rt_action / rt_actor / rt_ms` 原始动作元数据，供后续分析脚本使用。
- 导入后可用的本机功能：回放查看（步进 / 自动 / 调速）、**同牌序开局**（`opening`，
  进入调度窗即同起手同牌库顺序）、**种子导入**（直接粘贴官方 JSON）、**导出战报**
  （回放页导出本机 `riftbound-replay` JSON + Markdown，`seed_code` 内嵌 `opening`，
  且本机 JSON 可再导入本项目 / 上传符文知知）。
- 回归：`tests/verify_official_replay.gd`（样例在根目录时验证转换、还原、真实回放入口、
  `opening` 提取与预设牌序、种子码往返、同牌序开局进调度）；`tests/verify_official_import.gd`
  验证开始页导入 JSON、种子导入粘贴官方 JSON、导出战报带种子码。没有样例自动跳过。
- 战报分析：`scripts/ReplayInsights.gd` + `tools/replay_insights.gd` 可对
  导入后的官方回放输出逐回合胜率估算/关键回合/表现检查/手牌预估/中文解说
  （Markdown + JSON）；回放页回放条的 **复盘分析** 按钮用
  `scripts/ReplayInsightsPanel.gd` 把同一份分析渲染成仿符文知知报告浮层。
  详见 `docs/replay_analysis.md`（含符文知知机制拆解）。

## 4. 录制口径与边界

- **稳定点才存帧**：没有选目标/看顶/弃牌/额外费用/[回响]/待决链时录制。
  因此回放展示的是每个决策完成后的棋盘状态；中间的指向线、浮层选择由战报
  文字叙述，不做逐帧浮层回放（`pending_*` 不入快照）。
- **状态是深拷贝**：回放不改动原对局；快照之间可以来回跳。
- **只读**：回放模式的 `_human_turn()` 恒为 false，`_ai_tick` / `_process`
  不推进引擎；快捷键与棋盘点击全部屏蔽。

## 5. 已知边界 / 后续

- 快照只在**稳定决策点**生成：选目标浮层、链窗等待响应等中间态不入帧。
  文字战报会记录这些步骤，回放展示的是每步决策完成后的棋盘结果。
- 快照按整局状态深拷贝，文件会比纯文字战报大（约 8–20 KB/帧，取决于手牌/牌堆/装备数量）；
  一局常见 50–200 帧。
- 每帧附带 rng_state，但回放本身只还原状态、不重跑引擎。
  若以后要做「从任意帧继续对局 / 真重演」，可再补一层动作日志并用该 RNG 状态续跑。
- 回放是只读的：不产生新战报，也不会修改原 JSON；在回放中导出会把原复盘重新写出一份。
- 极老战报若连 `bundle` / `decks` 都没有，无法种子复现；回放本身仍按快照还原。
- `card_sig` 只覆盖本局用到的牌，不覆盖整个卡池；它用于提示版本差异，不阻断导入。

## 6. 代码位置

| 位置 | 作用 |
| --- | --- |
| `BattleSim.capture_snapshot()` / `restore_snapshot()` | 状态快照与还原（含 JSON 数字归一化、card 引用重建） |
| `BattleSim.fx_push()` | 同时写入 `fx_journal`（带单调 seq） |
| `BattleScreen._begin_replay_recording()` | 记录 bundle 选择器与 setup |
| `BattleScreen._record_replay_snapshot()` | 稳定点签名去重 + 快照入列 |
| `BattleScreen._boot_replay()` / `_replay_goto()` | 重建同配置 sim 并逐帧回放 |
| `BattleScreen._export_report()` | 同时导出 Markdown + 复盘 JSON（含种子码）；客机向房主请求 |
| `NetMatch.request_report()` / `send_report()` | 联机战报请求 / GZIP 回传 |
| `BattleScreen._replay_continue_as()` | 继续战斗：选控制 side + AI 接管对手 |
| `BattleScreen._apply_ai_takeover()` | 对局内任意一侧 AI 接管 / 收回 |
| `BattleSim._ai_side_of()` / `ai_sides` | 每侧 AI 判定（默认 side 1，可任意一侧） |
| `tests/verify_ai_takeover.gd` | 接管判定 / side 0 AI 行动 / 视角 / 联机意图 |
| `tests/net_report_host.gd` + `net_report_client.gd` | 客机请求 → 房主压缩回传完整战报 |
| `scripts/SeedCode.gd` | 种子码 encode/decode（ZSTD + base64url）；`from_replay` 对官方回放带 `opening` |
| `StartScreen._build_seed_drawer()` / `_launch_seed_import()` / `_resolve_seed_input()` | 开始页「种子导入」入口（SEED1 码 / 纯数字 / 官方或本机 JSON） |
| `StartScreen._on_replay_import_file()` | 战报回放抽屉「导入 JSON」：校验并复制到 `user://reports` |
| `StartScreen._replay_seed_payload()` | 「同牌序开局」载荷（官方回放同样支持） |
| `BattleScreen._boot_from_seed()` | 按种子码/载荷跳过战前准备直接开局 |
| `BattleSim.preset_opening` / `BattleDuelChain.new_game()` | 按 `setup.opening` 预设牌序建牌库/符文库（不重洗） |
| `RiftatlasReplay._extract_opening()` | 从官方 mulligan 帧提取洗牌后/调度前牌序与符文库 |
| `tests/verify_replay.gd` | 录制 / JSON 往返 / 状态还原 / 真实载入路径回归 |
| `tests/verify_replay_continue.gd` | 继续战斗：选边 / AI 接管 / 保留种子与 RNG 回归 |
| `tests/verify_official_replay.gd` | 官方回放转换 / 还原 / 开局牌序 / 种子码 / 同牌序开局回归 |
| `tests/verify_official_import.gd` | 开始页导入 JSON / 种子导入粘贴官方 JSON / 导出战报回归 |
| `scripts/MatchReport.gd` | 服务器 / 本机战报导出（riftbound-replay JSON + Markdown） |
| `scripts/RiftatlasReplay.gd` | 官方回放 → 本机 riftbound-replay 转换（含 `_extract_opening` 开局牌序） |
| `scripts/ReplayInsights.gd` | 战报复盘分析（官方 + 本机两种日志口径兼容） |
| `scripts/ReplayInsightsPanel.gd` | 回放页复盘分析浮层（仿符文知知报告页；曲线/步进台/表现/战场得分/回合表/视角切换） |
| `tools/replay_insights.gd` | 复盘分析 CLI |
| `tests/verify_replay_insights_ui.gd` | 复盘分析浮层回归（入口 / 面板数据 / 回合同步回放 / 视角切换 / 缓存与关闭） |
| `tools/gen_local_replays.gd` | 本机 AI vs AI 批量造局（试探用） |

## 7. 战报分析兼容性

`ReplayInsights` 同时支持两类 `riftbound-replay`：

- **官方转换件**（`RiftatlasReplay.to_replay` 产出，`meta.source=riftatlas-replay`）：
  英文日志按玩家名归属行动方。
- **本机导出战报**（`MatchReport.build` / 对战页导出，`meta.source` 非 riftatlas）：
  中文日志，每回合双方各行动一段且共用「AI」前缀。分析器用快照的 `log_index → side`
  还原每条日志的行动方，解析中文的征服/据守/抽牌/召符文/打牌/移动句式，
  并用状态内的 `drawn_cards` / `stat_side` / `legend_t_used` 权威计数校准表现指标。

因此本机导出的战报不再只显示静态差分：出牌、抽牌数、法力、征服/据守明细都能正确生成。
命令行批量分析：

```
godot --headless --path . --script res://tools/replay_insights.gd -- \
  --in=<replay.json> [--in=...] --out-dir=reports
```
