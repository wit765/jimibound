# AI 总览与训练手册（唯一入口）

> 最后更新 2026-12-04。**AI 相关只看本文。**
> 本文合并了原来的 `AI_TRAINING.md`、`AI_LESSONS.md`、`AI_TRAINING_SCHEDULE.md`；
> 历史方案已删除，路线摘要见 §15。
>
> 配套文档：`effect_progress.md`（卡牌效果实装）、`card_templates.md`（交互模板）、
> `replay.md`（战报/复盘）、`MOBILE.md`（安卓）。报告在 `reports/`。
>
> **训练数据存放（2026-11-24 起）**：训练产生物统一放 `./work\`。
> `data/bc`、`data/ppo*`、`data/selfplay*`、`data/policy*`、`data/_eval`、`data/cf`
> 与 `%APPDATA%\Godot\app_userdata\jimibound\human_decisions` 都已搬到 F: 并在原位置
> 建 NTFS 目录联接（junction），所以本文所有 `data/...`、`user://human_decisions`
> 命令照旧可用。新建训练输出目录请建在 `./work\` 下，再在 `data\` 建联接，
> 避免再把大文件写到 C:/E:。`%TEMP%` 里的 torch 安装包和 `_bc_test.pt` 已移到
> `./work\temp\`。
>
> **2026-12-02 工作区清理**：旧 BC 数据集（11-20～11-26 的 `run_*` / `x_*` /
> `std_*` / `std13_*` / `wild_*` 等）、旧 checkpoint、smoke 文件和旧 `_trash_*`
> 已整体移到 `.\_trash_20261202\`（可恢复，带 `.gdignore`，不入库）；
> 当前线只保留 `data/bc/std17c_fix_20261130/`、`bc_model_fix17c_20261130.pt`
> 与 `data/policy_bc/` 下四个 live 权重。`build/` 也已清到只剩最新 release/debug
> APK、keystore 和最新构建日志。
>
> **2026-12-07 训练归档**：v13 换装后，旧 PPO `v6`–`v12`、全部 smoke 目录、
> v10 中间 checkpoint，以及旧 BC 数据集 `std_rerun2_20261204` /
> `std_night_20261203` / `std_khazix_20261203` / `wild_*_20261203` 已移到
> `.\_trash_20261207\`（约 15G，可恢复，不入库）。当前保留
> `data/ppo_std/v13_seat_20261205/`、`v10_20261130/long/ppo_std_best.pt`
> （验收基线）、`data/bc/std17c_fix_20261130/` 与所有 live 权重。

## 0. 现在到哪了

| 阶段 | 状态 | 结论 |
|---|---|---|
| Stage 0 训练就绪 | ✅ 完成 | 统一接口 / 隐藏信息遮蔽 / 稳定点克隆 / 约 15 局/秒 |
| Stage 1 BC 冷启动 | ✅ 收口 | Top-1 91.64%，固定锚点 A/B 仅 48.8%；「标准」档接守卫，不覆盖 live 强度 |
| Stage 2 PPO / 联赛 | ✅ v13 → **524B 信念专家档**（2026-12-11） | 524B：A 4h + B 2h 后手专项；5 seed 座位锚点平均 **65.22% / 后手 54.72%**（v13 同契约约 62.1 / 51.5）；v13 全矩阵 60.45% 为旧口径 |
| 观测量测（schema 2） | ✅ 2026-11-25；2026-11-26 追加身份 v2 | 卡面 24→40 维（+16 特征哈希桶）；`global` **1071**（BC 权重）/ **1091**（PPO 524B：末尾 +20 维信念特征）/ `hand` 480 / `board` 3072；卡组池有害碰撞 21%→**0.0%** |
| 标准 17 套 BC | ✅ 2026-12-11 重导（新待决契约） | 21,760 局 / 381 万行；训练 76 万行 / 36 epoch，Top-1 **93.51%**；`bc_model_524_20261211.pt` → `model_bc_std.json`（1091 维，`belief_features=false`）；旧权重备份 `_backup_model_bc_std_20261211.json` |
| 标准 17 套 PPO | ✅ v13 已换装（2026-12-07） | `model_ppo_std.json` = v13 final（w56，后手专项）；seg1 56 波 / 7,775 update / 42.5h；80 局镜像后手 **44.00% → 46.55%**、总 56.22% → 58.79%；全矩阵后手 **44.45% → 48.95%**、总 56.37% → 60.45%；旧 v10 JSON 备份 `_backup_model_ppo_std_20261207.json` |
| P0 待决覆盖 | ✅ 完整版（2026-11-23 / 11-25 扩） | 开局调度 / 响应窗 / 全部选目标 / move_dest / units_multi / predict / 弃多张 / 可选费用 / 看顶 / EffectFlow；11-25 追加：触发排序 / 伤害分配 / 中娅 / 待命费用 / 歌姬 / 手动支付方案 / 待命发动 |
| P1 训练循环卫生 | ✅ 首版（2026-11-23） | 更新线程化；周期固定锚点 + best-checkpoint |
| Stage 3 信念 / PIMC | ✅ 2026-12-11 已实装 | 信念头（20 维手牌后验特征）接入 PPO；联赛档 PIMC 采样 + 攻击/选目标接管；524B 已换装专家档 |
| Stage 4 卡组比例 | ⬜ 未开始 | 依赖稳定策略池与配对评估 |

### 0.1 Claude 档（2026-12-14）

- 难度列表新增「Claude」：`AppState.AI_TIERS` key=`claude`，不依赖卡组训练成果。
- 主阶段动作走异步 HTTP 桥：`BattleScreen._request_claude_action()` 把
  `LlmPilot.build()` 的局面 + 合法动作 POST 到 `127.0.0.1:8765/decide`；
  响应回来后在 `request_completed` 回调里落子；等待期间 `llm_waiting=true`，
  AI 看门狗不重启计时器。
- 启动桥：`tools/start_llm_bridge.bat` 或
  `.venv/Scripts/python.exe tools/llm_bridge.py`；健康检查
  `curl http://127.0.0.1:8765/health`。
- 桥把 prompt 通过 stdin 交给本机 `claude -p`，stdout 原样返回；游戏侧
  `LlmPilot.parse_pick()` 解析编号，所以非法动作仍由 `enumerate_actions` 兜底。
- 第一版只接管主阶段动作；支付/选目标/伤害分配等待决仍走启发式。
  桥没起、超时 90s、解析失败都会自动回落 `_ai_apply_planned()`。
- 注意：`claude -p` 是独立实例，不共享当前 Claude Code 会话上下文；
  每步约 5s（本机实测 4.7–5.2s）。

### 0.2 2026-12-15 联赛试点 + 换装

- 24h 试点：`./work/ppo_std/league_20261214_win`，池子
  live / phase0 / 524B / v13 / BC init 共 5 个 + 启发式 + 镜像；
  6h 一个窗口，`PROMOTE=0`。
- 候选 `phase0_best.pt` 5 seed 座位锚点（12 对位 × 20 局 × 双座位）：
  - 先手 **73.00%** vs live 67.02%（+5.98）
  - 后手 **50.97%** vs live 51.79%（−0.82）
  - 总体 **61.99%** vs live 59.42%（+2.57）
  - 全矩阵 60.1% vs 58.2%（+1.9）；400 局 PPO 对打 54.75% vs 44.75%。
- 已换装 `model_ppo_std.json`；旧权重备份
  `_backup_model_ppo_std_20261215_151635.json`。parity 3 seed PASS、
  对账 mismatch=0、行为探针 PASS（sfd-025 bf=2；hero bf=2）。
- 结论：联赛对**先手/总体**有效，但**后手没修好**；后手仍是下一轮专项目标。
- 过程教训：窗口内 10 局锚点选 best 会被噪声带偏（w1 10 局后手 56.5%
  → 20 局 51.45%）；下一轮窗口锚点改 20 局或 5 seed。
- PIMC 主阶段 v1 离线 A/B 为负（48 局：控制 24/48、默认权重 22/48、
  平衡权重 21/48；改选 42–60% 但未变强）；结论是叶子价值/回放不可用，
  暂停 PIMC v1，保留 `pimc_eval.gd` / `choose_main` / `top_actions` 工具。

> **2026-12-11 524B 信念专家档换装**
>
> - 契约 `524fd47`（`unit_skill` 已入 `enumerate_actions`），v13 起点，
>   `--belief-features=1`（1091 维，服务端算 20 维后验摘要）。
> - **A（4h 契约对齐）**：w2 为 best；3 seed 座位锚点平均 **+2.91 总体 / +2.62 后手**
>   （v13 → A）。
> - **B（2h 后手专项）**：从 A best 续训，`HEUR_SEATS=0`；5 seed 对比 A 胜 4/5，
>   平均 **65.22% / 后手 54.72%**；对 v13 共同 3 seed 全正向，约 **+3.3 / +3.35**。
> - 导出 `model_ppo_std_belief_524B.json`，parity PASS；已覆盖线上
>   `model_ppo_std.json`，旧 ae81 备份 `_backup_model_ppo_std_ae81_20261211.json`。
> - APK 2026-12-11 09:41 从主区重打，含 524B + belief runtime；core 77/77。
> - 全矩阵复验（136 对位 × 10 局 × 双座位）：524B **58.59%** vs v13 **58.49%**，
  后手 +0.3 / 先手 -0.1；整体打平，12 对位优势未泛化。保留 524B，不再定向重训。
- **PPO vs PPO 对打**（2026-12-11）：`ppo_server.py --eval` 现在也加载
  `--pool`；新增 `tools/ppo_duel_eval.sh`（同卡组镜像、先手交替，A 坐策略侧、
  B 坐对手池）。524B vs v13 400 局：**50.50% vs 49.50%**，与全矩阵一致，
  确认当前两条权重在模型对模型口径下打平。
- 报告：`reports/ppo_belief_524_20261211.md`；明细
  `reports/full_matrix_compare_20261211.md`、`reports/ppo_duel.tsv`。
>
> **2026-12-07 v13 后手专项换装**
>
> - 长训 2026-12-05 12:07 → 12-07 06:40（42.5h / 56 波 / 7,775 update）。
>   核心改动：**先手/后手拆成两个座位 actor + 按座位分组优势归一化**，自对弈
>   对手池 55% 强制坐先手。此前训练没有单独处理座位维度，先手样本的高回报
>   会把后手样本压成负优势。
> - 训练侧座位锚点（17 套 × 20 局）：后手 v10 同 seed **42.85%** → 峰值
>   **48.75%**（w40）；w41–56 未再超过 w40，判为 plateau。
> - 验收（80 局镜像 + 全矩阵 20 局，单 seed）：镜像后手 **44.00% → 46.55%**、
>   总 56.22% → 58.79%；全矩阵后手 **44.45% → 48.95%**、总 56.37% → 60.45%；
>   冻结树 + live parity 3 seed 全过。
> - 80 局镜像下 final（w56）score 高于 w40，因此换装用 **final**；已覆盖
>   `model_ppo_std.json`，旧 v10 JSON 备份 `_backup_model_ppo_std_20261207.json`。
> - 报告：`reports/ppo_v13_seat_20261207_0836.md`；训练过程
>   `reports/ppo_v13_seat_20261205_plan.md`。
>
> **2026-12-04 夜训（BC → PPO）**
>
> - **训练口径（2026-12-04 维护者）**：**wild 不参与任何 AI 训练**；BC/PPO
>   只用 `FORMAT=normal` 数据，BC 管线已移除 wild 导出。12-03 夜训 BC 含 wild，
>   属历史产物；新的 std-only BC 重跑为 `rerun2_20261204`。
> - **wild 标注（2026-12-08）**：卡组档案里 4 套 wild（`导入 · 放逐之刃`、
>   `导入 · 刀锋舞者`、`导入 · 诡术妖姬`、`导入 · 无极剑圣`）与 `无限龙杰斯`
>   统一标 `no_train: true`，卡组列表显示「不参与训练」。任何 BC / PPO / 信念 /
>   自对弈导出都必须跳过这些记录；`tools/classify_decks.gd` 按签名复核，
>   `train_belief_set.py` 的 `NORMAL_DECKS` 只保留 18 套 normal。含 wild 的旧信念
>   分片（`data/belief/shards_full_20261208/`）只作废数据保留，禁止再训练。
> - BC（12-03 夜训，含 wild）：标准 17 套 + wild 重导，1,244,764 行 / 36 epochs，val_top1 **94.08%**，
>   `data/bc/bc_model_night_20261203.pt` → `data/policy_bc/model_bc_std_night_20261203.json`。
> - **强化档换装（三套）**：`deck_models.json` 中虚空掠夺者 / 皎月女神 / 山隐之焰
>   的 `bc` 指向夜训权重；其余卡组 BC 与 PPO 不动。
> - PPO：从新 BC 起步 8.6h（10 波 / 1,599 update），12 对位 × 2400 × 3 seed
>   **51.4%**，v10 同协议 55.2%（1 seed）→ **未换装**。训练出现熵塌缩
>   （ent 0.30→0.14），下一轮从 v10 best 续训 20h+ + 弱对位加权。
> - 当日行为修复：奥恩对雷恩加尔换备/末盘不双守；剑圣铺场独守；皎月对剑圣
>   换备与彗 combo；咂魂者落点；资源型传奇 [T] 自动发动；有印先打印；
>   效果移动落点按位置校验。
>
> **2026-11-27 现状（新老师 / 新 BC / 旧 PPO 淘汰）**
>
> - 老师：默认档 `easy` 已含调度曲线、组合/减战/回响、卡兹克伏击、落单补正、
>   传奇回撤、实验室时序等新规则；**规则变动后旧 PPO 一律作废**。
> - 新 BC：`bc_model_mull_20261126.pt`，top1 **92.73%**，锚点 vs 新 easy
>   **46.0%**（1200 局）；旧 BC 对新 easy **46.5%**，两代 BC 基本持平。
> - PPO 等预算对照（vs 新 easy，960 局）：旧 PPO 2h **47.5%**、新 PPO 2h
>   **47.5%**；旧 PPO 8h 终值 **55.3%**。即 2h 处新旧无差异，旧线的 55.3%
>   是 8h 终值；新线尚未跑长训。
> - 必输进攻守卫：`BattleSim.move_is_suicidal` + `BCPolicy.pick` 改选 +
>   `ppo_actor.gd` 动作掩码；训练/游戏内都不再选「我方总战力 < 敌方」的送死 move。
> - 旧 PPO 产物已归档到 `./work\ppo_archive\20261127\`（v5 全线、
>   v6 无守卫 gate、旧 `data/ppo` 快照）；现役 `model_ppo_std.json` 暂留旧线
>   作游戏内专家，等新长训通过锚点后再换。
> - 长训准备：`data/bc/run_ppo_long_20261128.sh`（12h 默认，从 v6 guarded best
>   继续）+ `run_ppo_campaign.sh` 新增 `manifest.json` +
>   `data/bc/finish_ppo_long_20261128.sh`（导出/parity/2400 局锚点，默认不换装）。
>   已于 11-27 晚启动，结果见下。
>
> **2026-11-28 长训结果（v7，已换装）**
>
> - `data/ppo_std/v7_long_20261128/long/`：30 波 / **4192 update** / 34.87M 步；
>   训练健康（`ent≈0.46`、`akl≈0.020`、`skip=0`、无 NaN/看门狗重启）。
> - 锚点每 2 波 1440 局：w2 49.0% → **w20 58.3%（best）** → final 54.9%。
> - best 2400 局终评 **55.8%**（1337:1061，2 平），final 54.1%；已把 best 设为
>   `data/policy_bc/model_ppo_std.json`，旧权重归档
>   `./work\ppo_archive\20261127\model_ppo_std_legacy_v5.json`。
> - 待决守卫（回响 / 单段与多段伤害补刀）此前只挂在游戏内 `BCPolicy`，训练 actor
>   没有 → parity 在 881001 分叉。现抽成 `BCPolicy.guard_pending_index` 由两边共用，
>   actor 改写下标后发 `AMEND`；3 seed parity 全过。
> - 收尾脚本已修：`finish_ppo_long_20261128.sh` 会等 `ppo_std_best.pt` 落盘，
>   默认 `RUN` 指向 `long/`（首次收尾误取了末轮权重）。
> - 详细数据 / 逐对位表见 [`reports/ppo_v7_long_20261128.md`](../reports/ppo_v7_long_20261128.md)。
> - 遗留：p35（荒漠屠夫×傲之追猎者）47.0%、p44（含羞蓓蕾×虚空之女）44.5% 偏低；
>   强度与旧线 8h 55.3% 基本持平，换装主因是规则对齐，不是战力跃升。
>
> **2026-11-29 v8 自主提升（已换装）**
>
> - 7h45 / 9 波 / **1261 update** / 10.48M 步；best = w8（1440 局 58.9%）。
> - **3×2400 局合并 57.9%**（4168:3030；单种子 56.6–58.6），v7 同协议
>   **55.8%**（同种子 55.7–55.8），提升 **+2.1pt（约 2.9σ）**；
>   3 seed parity 全过，已自动换装 `model_ppo_std.json`。
> - 配方：v7 best 续训；**8 actor（2 路 easy）**；对手池 = v7 各波锚点 + v6 best
>   （PFSP-lite 0.35）；**弱对位加权**（荒漠屠夫/傲之追猎者/含羞蓓蕾/虚空之女，
>   156 → 240 对位）；lr 2e-4。
> - 逐对位 8/12 提升（3 种子均值）；加权覆盖的 5 条全部上涨
>   （p44 +9.6、p42 +8.0、p39 +5.0、p35 +4.0、p30 +2.2），
>   回落集中在 p4 −7.0、p77 −6.4（p77 仍有 64.8）。
> - 结论：**数据分布（弱对位 + 直接对 easy + 冻结池）比纯堆时长更有效**；
>   7h45 已超过 v7 跑满 24h 的 best。v7 权重保留在
>   `data/ppo_std/v7_long_20261128/long/ppo_std_best.pt`，可回退。
> - 报告：[`reports/ppo_v8_20261129.md`](../reports/ppo_v8_20261129.md)；
>   计划/判据：[`reports/ppo_v8_plan_20261129.md`](../reports/ppo_v8_plan_20261129.md)。
>
> **2026-11-29 v9 长训（10:31 → 11-30 07:10，20.6h）· 已换装**
>
> - **结果**：12 对位 × 2400 局 × 3 seed 合并 **60.2%**（v8 57.9%，**+2.3pt**，
>   7196 局约 4σ）；全矩阵同种子（996000）**62.4%** vs v8 59.9%（**+2.5pt**）；
>   parity 3 seed 全过。已覆盖 `data/policy_bc/model_ppo_std.json`，
>   v8 归档 `_archive_model_ppo_std_v8_20261129.json`，权重留在
>   `data/ppo_std/v8_focus_20261129/long/ppo_std_best.pt`。
> - 训练：26 波 / **3927 update** / 32.68M 决策；best = **w10**（全矩阵锚点 59.9，
>   final 59.2）；对手池 136k 局、`pool_wr=0.553`；`ent≈0.445 / akl≈0.020 / skip=0`。
> - 报告：[`reports/ppo_v9_20261129.md`](../reports/ppo_v9_20261129.md)。
> - **修复对位轮转 bug（重要）**：`run_ppo_campaign.sh` 旧式
>   `idx=(w+i)%N` 每波只前进 1 条，8 路 actor 跑 9 波实际只覆盖 **16 条对位**
>   （v8 `wave_*.log` 实测；FOCUS 追加项在列表末尾，从未被抽到）。现改为
>   `((w-1)*ACTS+i)%N`，每波前进 `ACTS` 条，一轮约覆盖整个 `PAIRS` 表。
>   今后评估 v8 的「弱对位加权」效果时要知道：v8 实际只训了 16 条对位。
> - v8 全矩阵基线（13 套 × 78 无序对位 × 2 向 × 20 局 × 3 seed = 9360 局）：
>   **59.4%**；最弱 p20（沙漠死神 / 荒漠屠夫）**35.8%**、p70（愁云使者 / 痛苦之拥）
>   40.0%、p61（荒漠屠夫 / 痛苦之拥）40.8%、p38（荒漠屠夫 / 虚空之女）43.3%。
>   12 对位历史协议仍是 57.9%（v8，7200 局）。
> - v9 配方：从 v8 best 续训 20.6h；8 actor（6 自对弈 + 2 对 easy）；204 条对位
>   （156 矩阵 + 24 条最弱对位双向追加）；对手池 = v8 w2/w4/w6/w8 + v7 w20/w30 +
>   v6 best（PFSP-lite 0.35）；lr 2e-4；每 2 波跑全矩阵锚点（78 × 2 向 × 10 局），
>   best 按全矩阵选，不再只盯 12 条固定对位。
> - 自动收尾：导出 → 3 seed parity → 12 对位 2400 局 × 3 seed（v8 同协议）→
>   全矩阵 20 局/向 × 3 seed；parity 通过、两项都不明显回退、至少一项
>   +0.4~0.5pt 才覆盖 `model_ppo_std.json`，否则保留 v8。
> - 产物：`data/ppo_std/v9_20261129/long/`；入口
>   `data/bc/v9_pipeline_20261129.sh`；看门狗 `run/data/.../watchdog/`。
>
> **2026-12-01 v10 长训（11-30 15:59 → 12-01 15:59，24h）· 已换装**
>
> - **结果**：31 波 / **4,660 update** / 24h；best = **w28**（12 对位锚点
>   1440 局 66.7%，final 65.4%）；训练健康（`ent≈0.43`、`akl≈0.020`、
>   `skip=0`、`pool_wr=0.558`）。
> - **全矩阵**：17 套 × 136 无序对位 × 双向 × 20 局 × 3 seed = **16,320 局**，
>   总胜率 **59.79%**（9,729:6,543，48 平）；seed 996000/996001/996002 均为
>   59.8%，方差很小。逐对位见
>   [`reports/ppo_v10_full_matrix_20261201.md`](../reports/ppo_v10_full_matrix_20261201.md)。
>   注意：v9 的 62.4% 是 13 套 / 78 对位口径，v10 扩到 17 套后**不可直接横比**。
> - 配方：从 v9 best 续训；17 套 272 条有向对位；8 actor（6 自对弈 + 2 对 easy）；
>   对手池 = v9 w4/w8/w12/w16/best + v8 w4/w8 + v7 w20/w30 + v6 best
>   （PFSP-lite 0.35）；lr 2e-4；每 4 波 12 对位 × 10 局 × 2 向锚点；24h 时间盒。
> - **守卫层（2026-12-01，随 v10 验收）**：`move_is_suicidal` 与
>   `BCPolicy.guard_pending_index`（回响 / 响应窗 / 选目标 / 多段击杀）抽成
>   游戏内与训练 actor 共用；15 条最弱对位基线 **43.24%**（777:1020）→
>   守卫后 3 seed **55.1 / 54.3 / 55.1%（约 54.8%）**；全矩阵守卫后 59.7%，
>   与无守卫 59.79% 基本持平，属于「补短板不伤整体」。
> - 换装：12-01 16:34 覆盖 `data/policy_bc/model_ppo_std.json`；v9 归档
>   `_archive_model_ppo_std_v9_20261201.json`，权重留在
>   `data/ppo_std/v10_20261130/long/ppo_std_best.pt`。
> - **v11 只准备未启动**：`data/bc/v11_recipe_20261201.sh` 记录 17 套 / 36h /
>   pool-prob 0.5 配方；启动前需先补黑暗之女 / 无双剑姬的身份位并重导 BC，
>   避免破坏 v10 的观测口径。
>
> **2026-11-26 12:10 现场校正（以磁盘产物为准）**
>
> 以下为 **2026-11-26 当时**的校正记录（历史快照；最新状态以上方 v10 为准）：
>
> - 当时 `data/ppo_std/` 已清空，全盘没有 11-25 之后的 PPO `.pt`。没有
>   checkpoint，就没有可复现的“修后强度”；随后 v7~v10 已重新补齐产物。
> - 现役 `model_ppo_std.json`（08:13）能加载；`schema` 字段是导出格式版本，
>   不要再用它判断观测 schema（观测 schema 看 `dims` + `DecisionInterface.SCHEMA`）。
> - 修后唯一数字 w10 **48.3%** 没有留档；BC 的 **52.0%** 也是响应窗修复前口径。
>   **两边都要在本周用同一协议重测，之前的“PPO 不如 BC”不成立。**
> - 新卡组 BC（11:42 导出 → 11:59 训练）以 `rc=139` 崩溃，0 epoch；
>   数据导出本身完成（std=72 / wild=16 个 shard）。
> - 三套新卡组（沙漠皇帝/愁云使者/痛苦之拥）不在 `DECK_COND_NAMES`、也没有
>   `PROFILE_DATA` 档案 → 观测落 unknown、BC 老师退化为通用启发式。
> - 启发式 v2 **已接管默认档**（`normal/guard/ppo`；`easy` 与显式 `heur1` 仍走旧口径），
  见 `reports/heuristic_strength_20261126.md`。BC 老师分布随之变化，**BC 必须按新老师
  重导**（已与 `jimibound-0a` 约定今晚一起做）；旧 PPO 权重/历史锚点不可跨口径比较。

**当前卡点**

1. 对抗稳定性首版已接：1/6 actor 对启发式 + PFSP-lite 对手池（冻结快照、胜率加权、
   自动补池）+ 可选参考 KL；完整 Elo/联赛仍未做。
2. 待决已覆盖到策略侧（2026-11-25）：除原有 11 类外，**触发排序 / 战斗伤害分配 /
   中娅选保 / 迅捷斥候待命费用 / 歌姬减费 / 手动支付选符文 / [待命] 是否发动**
   也都进了动作空间。做法是 `sim.external_pending_sides`：只有策略接管的侧会挂起，
   启发式/人类路径保持原行为。
3. BC 与 PPO 均已到 **17 套 + 1071 维**（2026-12-01）；标准 PPO 现役为
   **v10**（`model_ppo_std.json`），全矩阵 59.79%；v9 及更早权重已归档。
4. 局数不是当前瓶颈：v10 已跑满 24h / 4,660 update，下一步优先补
   黑暗之女 / 无双剑姬身份位与 BC 重导（v11 配方已备，未启动）。

**下一步主线**：标准 17 套 BC（1071 维）与 v10 PPO 已完成并上线 →
补新卡组身份位 → 评估 v11（36h 配方已备）→ 再启动 Stage 3。旧 112 维 v2
checkpoint 早已删除；旧数据集/权重已归档到 `_trash_20261202/`。

**2026-11-24 18:00 起 · v3 十卡组夜间长练**：`FORMAT=normal`，标准 10 套 ×
90 有向对位，从 v2 `u2800` 热启动（该 checkpoint 已于 11-25 删除），
产物 `data/ppo_std/v3_all10_20261124/`，08:30 硬停。卡组身份位已从 10 套扩到 14 套（追加 `renekton/rengar/ornn/lillia`
到 43..46，`42` 仍是 unknown，旧权重 32..42 不变）。当前引擎基线见
[`reports/ppo_v3_baseline_20261124.md`](../reports/ppo_v3_baseline_20261124.md)：
u2800 = **80.6%（2400 局）**，今晚以它为准，不用旧引擎的 83.1%。

**结果（11-25 08:18）**：两段共 **57 波 / 3980 次 update**；legacy 锚点 best =
**81.5%**（+0.9pt vs 基线），后段仍在上行。逐卡组（各 1080 局）：平均
**81.3%**，10 套全部 ≥73%，新 5 套 +2.5~+26.7。权重已 **直接替换现役**
`data/policy_bc/model_ppo_std.json`（743 维，torch/GDScript 对账通过）；
旧 112 维 v2 w30 权重已删除（2026-11-25），不再作数。
逐卡组对比见 [`reports/ppo_v3_all10_20261125.md`](../reports/ppo_v3_all10_20261125.md)。

**2026-11-25 16:40 起 · Phase 1 重训**：定位并修复了游戏内 PPO 的集成 bug
（备牌/调度钩子缺失、selfplay 待决绕过、`_policy_pending` 用错选项集、预游戏签名
回退）。修复后 `tools/check_ppo_parity.sh` 两 seed 通过。16:40 冒烟、18:00 night
正式起跑，`NEW_PENDING=0`（先修正旧待决头），产物
`data/ppo_std/v3_fix_20261125/`。新决策点 Phase 2 再开。

**2026-11-25 21:37–22:15 · #428 NaN 事故与续跑**：wave 6 起 updates 卡在 **428**。
根因是 #427 `pg=21.0` 的梯度尖峰（value/std 极端 → ratio 溢出），#428 直接把 20 个
权重键写成 nan；server 之后每次推理都抛 `probability tensor contains inf/nan`，
6 路 actor 全部被拒连接但仍空跑，wave 9 胜率掉到 **12.9%**（271:1829）。处理：
① 22:2x 停掉整条流水线与空转 actor；② 坏档隔离并已随清理删除（勿再 init 任何
`bad_nan` 文件）；③ 按 §8.4 加数值防护；④ 22:32 从健康档 `ppo_std_u400.pt`
（update 400）冒烟热启动，update #1–#3 正常（`skip=0`、熵 0.40–0.42），
22:33 维护者叫停待全部修复到位后再开，该次残档已于 22:36 清理删除。

**当前可用热启动档（唯一）**：`data/ppo_std/v3_fix_20261125/night/ppo_std_u400.pt`
（另存 `ppo_std_u360.pt` 作回退）。

**2026-11-25 22:46 · 第三次起跑（v3_run_20261125，代码冻结）**：
起跑前全绿回归（含当日 gear_power 装备符能支付重构）：move_triggers 28 /
equip_chain 20 / flexible 17 / weaponmaster 8 / gear_ambush 51 / ai_gear_action 4 /
ornn_head_ai 22 / equip_pay 19。为杜绝「训练中途另一边改代码导致数据分布漂移」，
本次从**代码冻结快照** `./work/train\run_20261125` 运行：
`scripts/`、`tools/`、`tests/` 为真实拷贝（BattleSim 指纹 E99809BC59CB，与源码一致），
`assets`/`scenes`/`data`/`.venv`/`.godot` 用 junction 回填，输出仍落回
`.\data`。

配置：`INIT=u400`、`FORMAT=normal`（10 套合法卡组 / 90 有向对位）、`ACTS=6`、
`GAMES=2500`、`ANCHOR_EVERY=5`、`ANCHOR_GAMES=120`、`ANCHOR_WORKERS=4`、
`NEW_PENDING=0`（parity 仅验证过旧待决集）、`MAX_SECONDS=43200`、`STOP_EPOCH=0`
（不设 08:30 硬停）、`snapshot-every 40`。产物
`data/ppo_std/v3_run_20261125/night/`。

冒烟（200 局）：`#1 skip=0 ent=0.4186 pg=-0.0129`，对启发式 142:58。
开跑后前 15 次 update：`skip=0`、守卫零触发；仅 **#2 一次 `pg=15.17` 尖峰**
（上次 NaN 前为 21.0），#3 起回落至 ±0.02 量级，说明 §8.4 的 ratio/adv 钳制生效。
熵 0.32–0.36（低于 v3_fix 首段 0.43 均值），属从 u400 续训的正常锐化；**若连续低于
0.25 则视为熵塌缩，需提 `--ent-coef` 重启**。实测吞吐约 8.7 局/秒（6 路），
单 wave 约 28 分钟，12 小时约 25 个 wave。

**2026-11-26 00:35 · schema 1 线停训，切 schema 2 重训**：`v3_run_20261125`
（含 `v3_fix_20261125` 血统）是 **schema 1**（卡面 24 维 / `HAND_FLOATS=12*24`），
迁到 schema 2 的 live 游戏**加载不了**它的任何 checkpoint，续跑到 10:46 也只是白烧 GPU，
故 00:35 停止并保留权重作历史留档（`v3_run_20261125/night/ppo_std_u40.pt` 等）。

新线 `v4_s2_20261126`，跑在**新的冻结快照** `./work/train\run_20261126`
（00:32 从 live 真实拷贝 `scripts/`+`tools/`+`tests/`，其余 junction）：

| 项 | 值 |
|---|---|
| init | `data/bc/bc_model_std_s2.pt`（BC-s2，1063 维，Top-1 92.79%） |
| 配置 | `FORMAT=normal`、`ACTS=6`、`GAMES=2500`、`ANCHOR_EVERY=5`、`ANCHOR_GAMES=120`、`snapshot-every 40` |
| 时段 | 00:37:44 起，`STOP_EPOCH` 08:30 硬停（`MAX_SECONDS≈27136`） |
| 产物 | `data/ppo_std/v4_s2_20261126/night/`（`data/` 是 junction，游戏侧直接可读） |

**本次训练侧修复（两处，都已进 live 与冻结树）**：

1. **近似 KL 早停（`--target-kl 0.02`）**：旧口径 `kl=` 只有在 `--kl-coef>0` 建了
   ref 模型时才计算，默认恒为 `0.0000`——等于**没有护栏**。历史 `#67 pg=135427`
   （ratio 对数比钳 ±20 后仍可到 4.8e8）就是这么漏过去的。现在每次 update 先用
   rollout 的旧 `logp` 算 Schulman 近似 KL：单批起始 KL > 4×阈值直接丢批；批内
   逐 minibatch 累计，超阈值提前结束剩余 epoch。日志多两个字段 `akl=` / `early@N`。
   实测新线 akl 稳定在 **0.010–0.022**，偶发 `early@1`（epoch 2 即收手），符合预期。
2. **看门狗解析与熵阈值**：`RE_UPDATE` 兼容新增字段（否则解析不到 update 会误判
   「卡死」）；`ENT_LOW` 改为 `WATCHDOG_ENT_LOW` 环境变量（BC-s2 冷启 ent≈0.12，
   沿用 0.25 会整夜误报「熵塌缩」，本 run 用 0.05）。

```bash
# 启动 / 恢复（务必在冻结树目录内执行，actor 的 --path 取脚本所在项目根）
cd ./work/train/run_20261126
INIT=data/bc/bc_model_std_s2.pt \
OUT=data/ppo_std/v4_s2_20261126/night/ppo_std.pt \
LOG=data/ppo_std/v4_s2_20261126/night/campaign.log \
FORMAT=normal ANCHOR_GAMES=120 ANCHOR_WORKERS=4 \
bash tools/train_slot.sh night > data/ppo_std/v4_s2_20261126/night/run.out 2>&1

# 看门狗（同目录，常驻）
WATCHDOG_ENT_LOW=0.05 .venv/Scripts/python.exe tools/train_watchdog.py --loop --interval 60
```

> 注意：BC-s2 冷启的 ent 起点约 **0.12**（schema 1 那条从 u400 续训是 0.32–0.36），
> 与「熵塌缩」不是同一回事——判断标准是同一条线内的**单调下滑**，不是绝对值。

**2026-11-26 02:05–03:47 · pg 尖峰事故（重要，训练侧第二个结构性漏洞）**

前 5 波（552 update）一切正常，w5 锚点 **64.2%（2400 局）**。02:05 起 `pg` 开始密集尖峰：
`105145.7 / 49946.0 / 44573.0 / 20248.7 / 16391.5 …` 共 **14 次**，看门狗在 03:10:57 按
「pg 连续尖峰」判 CRIT 重启（自动选 `ppo_std_u560.pt`）。

**代价**：熵从 **0.244 被压到 0.10**（策略尖锐化）；回滚实测 `u320`（受污染前）**65.4%**
vs `u560`（受污染后）**64.7%** —— 多跑的 240 次 update 一点强度都没换来，全被尖峰吃掉。

根因有两层，缺一不可：

1. **surrogate 在负优势侧没有上界**。`pg_loss = -min(ratio·adv, clip(ratio)·adv).mean()`，
   当 `adv<0` 且 `ratio` 爆炸时 `min()` 取的就是那一支。复算：`adv=-5 / ratio=1e7` →
   单样本 surrogate = -5e7 → 512 的 minibatch 均值 **-9.8e4**，与实测 105145.7 完全对上。
   `akl` 看不见它：单样本 KL≈16，除以 8192 只剩 0.002，被均值吸收了。
2. **约 1.5% 的训练样本是脏的**。实测 `old_logp` 出现 **-24 / -66 / -204**，
   低于 -20 意味着概率 e^-20，采都采不出来 —— 动作不是这条策略选的。
   来源是**待决决策（`_policy_pending`）没有 amend 通道**：守卫改写动作后 `action` 与
   `logp` 脱钩，主阶段有 `AMEND` 兜着，待决侧没有。

修复（都已进 live 与冻结树）：

| 改动 | 位置 | 效果 |
|---|---|---|
| `--dual-clip 3.0` | `ppo_server.py:_update` | `adv<0` 时 surrogate 下界 `c·adv` → `\|pg_loss\| ≤ c·adv_clip`。实测 ratio=1e7 时 5e7 → **15**，正向优势样本完全不受影响 |
| `--logp-floor -20` | 同上（进梯度前过滤） | 每 update 丢掉约 **120/8192 = 1.5%** 的错位样本，日志 `ldrop=` |
| `rmax` / `rbig` / `[ratio]` 诊断 | 同上 | 均值看不见离群样本，改为单独记最大 ratio，并在超阈值时打印 top3 的 `old/new/adv/nmask/rank` |
| **DROP 帧（typ=6, 16B）** | `ppo_actor.gd` + `ppo_server.py` | actor 在「服务端给非法下标」「守卫动作不在选项集」时通知服务端作废该轨迹；冒烟验证不破连接（`drop=0`，说明这两条路径本身少见，待决侧才是大头） |

**处理**：03:20 从 `u320` 重启（带 dual-clip + logp 下限），ent 恢复到 **0.31→0.35**，
`akl=0.020`、`early@3`、`ldrop≈120/update`，`rmax` 偶到 1e3 但 `pg` 稳定在 ±0.01 量级。
`u560` 起的那段只作对照留档，不再续训。

> 教训：**KL 早停管的是均值漂移，管不了单样本离群**。两个护栏必须是两层：
> 均值层（`--target-kl`）防「整批推太远」，样本层（dual-clip + logp 下限）防「一两个样本劫持梯度」。

**训练数据存放（2026-11-24 起）**：训练产物物理位置在 **`./work\`**，
原路径经 NTFS junction 回填（`data/bc`、`data/ppo`、`data/ppo_std`、`data/policy*`），
命令/代码零改动。

**2026-11-25 22:36 废训练清理**（59G → **11G**，释放 ~48G）：
- 删 v3 之前的 selfplay 原始轨迹 `data/selfplay*`（含 38G 的 selfplay_9h）、
  `data/_eval`、`data/cf`——112 维口径，无法用于 743 维训练；BC 入口是
  `data/bc/std_sb_20261125` 等已导出 shard（保留）。
- 删 `data/ppo` 里 107 个旧世代中间快照（保留各 run 最终主档 11 个）。
- 删 NaN 事故残档（`ppo_std.pt.bad_nan_20261125`、u40–u320 中间快照）、
  刚取消的 `v3_fix2_20261125/`、`./work\temp` 的 torch 安装包残留。
- 保留：`data/bc`（9.5G，最新 std_sb_20261125）、`data/ppo_std`（644M，
  v3_all10 完整锚点序列 + u360/u400 健康档）、`data/policy_bc`（现役 JSON 权重）。
搬运脚本存档：`./work\_move_train_to_f.bat`。

## 1. 当前基线

| 项目 | 状态 |
|---|---|
| 统一决策接口 | `DecisionInterface` **schema 2**；观测/选项/mask；隐藏信息已遮蔽 |
| 观测（2026-12-02） | `global` 32→48→112→743→1063→**1071**（末尾 8 位卡组身份 v2）；卡面 24→**40**（24 语义 + 16 哈希），动作 42→**58**（详见 §6） |
| 卡组档案 | `normal` **17 套**（BC+PPO）；`wild` 9 套（BC+PPO / 部分仅 PPO）：刀锋/卡莎/腕豪/妖姬/遁地兽/剑圣/沙漠死神/锐雯/皎月/掠夺者/荒漠屠夫/傲之追猎者/山隐之焰/含羞蓓蕾/虚空之女/沙漠皇帝/愁云使者/痛苦之拥等 |
| 难度门控 | 按对手卡组的主牌签名查 `deck_models.json`；未登记只有标准档（详见 §10） |
| 确定性克隆 | `snapshot/restore/clone/fork`，仅稳定决策点；回归 22/22 |
| 纯模拟吞吐 | **13.6–15.1 局/秒**（中位约 15）；**2026-11-24 复测 11.3 局/秒**（200 局：enum 1.0ms/决策占 61%、apply 0.46ms、auto 0.13ms；v3 后规则层变慢约 20%，观测编码仅 +15%，详见 §6.6）；**2026-11-25 复测 9.4–9.7 局/秒**（IDE/IM 常驻，同机 HEAD 对照一致，属环境差异） |
| 8 路并发 | **52.43 局/秒**（800 局 15.26s，峰值 2937 MB） |
| 自对弈 | **9.93 局/秒**，平均 72.9 决策/局，平局 0；2026-11-25 P0 扩到支付方案/伤害分配等后，PPO actor 实测 **85.6 决策/局**（+17%，详见 §8.6） |
| BC 聚合（旧） | 540,759 行 / 20 epoch：Top-1 **91.64%**；`bc_model_dg.pt` |
| 标准 BC 5 套（11-23） | 12,000 局 / 923,831 行：Top-1 **92.76%**，备牌 100% |
| **标准 BC 10 套（11-25）** | **46,000 局 / 361.9 万行**（当前引擎重导，90 对位）；抽样 150 万行、50 epoch 计划（best ep34，val loss 回升后停）、384/384/192、**743 维**；Top-1 **95.26%**；覆盖 `bc_model_std_20261125.pt` / `model_bc_std.json` |
| 标准 BC 旧基线（11-24） | 18,000 局 / 1,424,613 行；Top-1 93.48%；已被 11-25 重训替换 |
| 标准 PPO v1（11-23） | w5 72.8% / w10 75.7% / w15 75.6%；18:00 重启后锚点恒 77.0%，是冻结 checkpoint 假信号 |
| **标准 PPO v2（11-23/24）** | 112 维；w30 锚点 **83.1%（2400 局）**，10 对位 ≥72.1%，w35 后回落 81.6%；08:28 断电中断；`model_ppo_std.json` |
| **v2 当前引擎基线（11-24）** | u2800 在同一 2400 局口径 = **80.6%**（旧引擎 83.1%）；见 `reports/ppo_v3_baseline_20261124.md` |
| 引擎内 BC 评估 | `BCPolicy` GDScript 前向 **32–55ms/决策**，与 torch 逐位一致 |
| BC 管线效率 | 8 路导出 15.7–16.0 局/秒；200k 行训练约 13.7k 行/秒（3070）；详见 `reports/bc_efficiency_20261123.md` |
| 正式 BC A/B | 纯 BC / 守卫均 **48.8%**（±2.0），未过 55% 门槛 |
| PPO 长周期（wild） | 2086 更新 / 1710 万决策；锚点 **64.9%**，引擎内 65.8% |
| PPO 4h（wild） | **68.6%**（±2.0），引擎内 70.0%（480 局）；`reports/ppo_20261122_4h.md` |
| PPO 8h 池+KL（wild） | 1476 更新；最终 66.9%，中段 69.8/68.2，不晋级；`reports/ppo_8h_20261122.md` |

**训练量口径**

- 「3–8 万局击败脚本 AI / 50–150 万局稳定中游」是量级估计，不是验证预测。
- 52 局/秒是纯规则模拟；PPO 实测约 **10.8 局/秒**（6 actor）。
  100 万局约 26 小时，150 万约 39 小时。
- 累计名义对局约 65–75 万，胜率 51.4% → 68.6% 后平台化。
- 继续堆局数之前，先补决策覆盖（P0/P1）与 v3 观测重训。

**现役 learned 权重刷新（2026-11-21）**：全对位 CF 重训 7 套，刀锋/卡莎/腕豪/妖姬/
遁地兽换新（focus 锚点 +4~26pt），剑圣/沙漠死神保留；详见
`reports/live_policy_refresh_20261121.md`。

## 2. 玩家档位、权重与卡组归属

| 档位 | 决策方式 | 权重（狂野） | 权重（标准） | 延迟 |
|---|---|---|---|---|
| 标准 | **完整启发式**（v2 + 走位复核 + 反应费保留），启用卡组档案 | 无 | 无 | 10–60ms/步（走位复核时） |
| 标准 | BC 打分 + 启发式守卫（老师动作在 BC top-2 内保留老师） | `model.json` | `model_bc_std.json` | 20–80ms/步 |
| 专家 · PPO | PPO 策略贪心（pre-PIMC，共享动作头） | `model_ppo.json` | `model_ppo_std.json` | 20–80ms/步 |
| 联赛 · PIMC | 专家 PPO + 关键待决 4 世界 PIMC（仅标准格式） | —（wild 不启用） | `model_ppo_std.json`（含 value head） | 约 150ms/步 |

- **产品分层（2026-12-07）**：标准 = 完整启发式（`easy`）；强化 = BC 守卫（`guard`）；
  **专家 = 纯 PPO（`ppo`，默认档）**；**联赛 = PPO + PIMC（`league`，仅标准格式）**。
  启发式不再是「弱化版」，弱的维度交给 learned 档位。
- 「标准」是守卫档（`guard`），不是纯 BC；分歧大时才采用 BC。
- 标准/狂野权重分流：标准产物 `*_std.*`，狂野旧权重保留，互不混用。
- 训练 actor 发牌前由策略选换备计划（老师计划 / 不换 / 单张换入）；
  BC 与 PPO 共用 32 槽动作头。
- `BC_PENDING=1` 时克隆/PPO 档接管响应窗/待决；默认只接管主阶段。
- 权重缺失/加载失败自动回落启发式；旧存档 `normal/bcg → guard`、`bc → ppo`。
- 移动兜底：克隆档选「移动」仍过 `ai_guard_move()`；策略选别处但启发式有
  「稳赢且打穿对手唯一控制战场」时改走该落点。
- qwen 本地四档已于 2026-11-20 下线；`LlmPilot.gd` 只保留离线工具函数。

**权重文件：**

| 策略 | 路径 | 用途 |
|---|---|---|
| 学习型打分器 `learned` | `data/policy/<传奇 id>.json` | 无头推演/数据管线，不在玩家难度列表 |
| BC `guard` / `bc`（狂野） | `data/policy_bc/model.json` | 狂野「标准」 |
| BC（标准） | `data/policy_bc/model_bc_std.json` | 标准「标准」；17 套 / schema 2 · 1071 维；Top-1 94.01% |
| PPO（狂野） | `data/policy_bc/model_ppo.json` | 狂野「专家」 |
| PPO（标准） | `data/policy_bc/model_ppo_std.json` | 标准「专家」/「联赛」；1071 维；v13（座位拆分）；镜像后手 46.55% / 全矩阵 60.45%（见 §0 v13）；联赛 = 专家 + 4 世界 PIMC |

**卡组归属（2026-11-24 起）**：权重按**主牌签名**加载，签名 = 每张牌归一化到
印刷组基卡身份后排序的 SHA-256 前 16 位（异画/异名不换签名）。注册表
`data/policy_bc/deck_models.json`：

- `normal`：**标准 17 套全部 BC+PPO**（2026-12-01 v10 起；旧 5/10 套权重
  已被后续整代权重接替，旧权重不作数）。
- `wild`：卡莎、腕豪、剑圣、妖姬、遁地兽、刀锋 **BC+PPO**；
  沙漠死神、掠夺者 **仅 PPO**。
- 未登记签名 → 该档不可选，只保留标准档；随机对手优先抽有当前档成果的卡组。
- 登记：`tools/register_deck_model.py --signature …` 或 `--deck-file`；详见 §10。

## 3. 原则与门槛

1. **强度只看固定锚点**：普通档、BC 冻结档、PPO 快照；固定种子、双方换边。
2. **数据与训练分离**：BC 一次性导出；在线自对弈 `--no-disk=1`；RL 走批量二进制。
3. **每个候选按传奇过闸门**：不允许平均掩盖单卡组崩坏。
4. **不重复旧路线**：纯 outcome 自对弈会覆盖好权重，只作辅助。
5. **晋级线**：总胜率 ≥55%、无传奇 <45%；未过只留 candidate，不覆盖 live。

## 4. 长期路线

### 4.1 四层架构

| 层 | 现状 | 要点 |
|---|---|---|
| 规则引擎（Godot/GDScript） | ✅ | `observe/options/apply/snapshot/restore/clone/fork`；属性向量；隐藏信息遮蔽 |
| Rollout（CPU） | ✅ | 多开 `Godot --headless`；8 路效率约 44–47% |
| Learner（Python/PyTorch） | ✅ 首版 | BC + PPO 共用动作头（32 槽 logits + mask） |
| 信念/搜索（Python） | ⬜ | 对手手牌辅助头；PIMC 关键决策 4–8 世界 / 深度 2–4 |

长期要点：

- **PPO ≠ NashPG**：必须配对手池 + 参考 KL，否则循环克制/退化。
- **不要逐决策 JSON**：轨迹走 TCP 长连接 + 批量二进制。
- **PIMC 不全局**：单决策约 1.5ms，全局深搜几十–几百 ms。
- **卡组评估用配对种子**：500 局粗筛，定案 ≥2000 局。

### 4.2 Stage 记录

**Stage 0 · 训练就绪**：统一观测/选项/mask、隐藏信息遮蔽、稳定点 clone/fork、无头
≥10 局/秒（当前约 15）、自对弈不落盘且有胜负标签、AI 会打装备。

**Stage 1 · BC 冷启动**：6 对位 ×600 局 + DAgger，540,759 行；Top-1 91.64%；
固定锚点 A/B 48.8%，未过 55%。教训：老师必须确定性；Top-1 ≠ 强度；
BC 只是冷启动，超过老师靠 DAgger/RL，不是加宽网络。

**Stage 2 · PPO / 联赛**：PPO actor/server、定长二进制、固定锚点、策略头导出；
wild 对启发式 51.4→54.8→60.8→64.9→68.6%；standard v2 83.1%。
对手池/参考 KL 首版已接；完整 Elo/联赛未做。

**Stage 3 · 信念 + PIMC**：冻结 PPO → 收集公共信息到真实手牌数据 → 辅助分类头
（先看 top-k/校准）→ 关键决策 PIMC（4–8 世界，深度 2–4）→ 离线配对评估再上线。
风险：确定化约束、搜索延迟；设超时回退。

**Stage 4 · 卡组比例**：固定核心，10–20 张弹性卡位，每次改 1–2 张；配对种子、
≥2000 局；坐标上升/局部搜索，独立脚本，不与 PPO 联训；记录卡表/种子/对手池/CI。

### 4.3 关键设计决策

1. **动作空间**：`DI.options` 唯一来源；32 槽 logits+mask；超 32 报警/扩槽。
2. **隐藏信息**：训练输入不含对手手牌身份；信念只从公共信息学。
3. **确定性**：固定 seed 段、换边、记录模型/卡池版本。
4. **数据分离**：BC 一次性；RL TCP/二进制；自对弈不落盘。
5. **评估锚点**：普通档、BC 冻结、最近 PPO 快照；变强必须打锚点。
6. **卡池轮换**：属性向量 + schema version；新卡先 BC/评估，不直接上 PPO。

### 4.4 硬件与并发

| 项目 | 建议 |
|---|---|
| 现有笔记本 | R9 5900HX + 64GB + 3070M；BC/小 PPO 足够，8 路甜点 |
| 新主机 CPU | 9950X 16C/32T 合理；全大核、单核强 |
| 新主机 GPU | 可不买；3070M 继续训练或核显亮机 |
| 内存 | 64GB 够；16 路 × 约 300MB ≈ 5GB |
| 并发 | 9950X 先测 8/12/16 路，按实测吞吐定 |

### 4.5 主要风险

| 风险 | 影响 | 对策 |
|---|---|---|
| 自对弈退化/循环克制 | 只防不攻 | 对手池 + 参考 KL + 固定锚点 |
| 隐藏信息泄漏 | 评估虚高 | 观测审计；对手手牌只给数量 |
| 动作截断 | 合法动作丢失 | 32 槽监控，必要时扩 64 |
| PIMC 延迟 | 决策超时 | 关键决策、限世界/深度、超时回退 |
| 卡组评估噪声 | 错误改卡 | 配对种子、≥2000 局、CI |
| 卡池轮换 | 旧策略贬值 | 版本化数据/模型；新卡先 BC 再 RL |

## 5. 当前待办

- [x] 参考策略 KL（`--kl-coef`，已接入 8h 长练）。
- [x] 周期固定锚点 + best-checkpoint（`ANCHOR_EVERY` / `<out>_best.pt`）。
- [x] 策略扩到开局调度 + 响应窗 + 全部待决（P0，2026-11-23）。
- [x] 更新与推理解耦（线程化；`--sync-update` 可回退）。
- [x] 标准 10 套 BC 重训（743 维，Top-1 93.48%，10 套全部登记 BC）。
- [x] 标准 PPO 743 维重训（2026-11-25）：标准 10 套 × 90 有向对位，
      57 波 / 3980 update，legacy best 81.5%；已替换现役 `model_ppo_std.json`。
- [x] 近似 KL 早停 + 单批漂移丢弃（`--target-kl`，2026-11-26）。旧 `kl=` 默认恒 0，
      等于没有护栏，这是 `#67 pg=135427` 的直接原因。
- [x] **样本层护栏**（`--dual-clip 3.0` / `--logp-floor -20` / `DROP` 帧，2026-11-26）。
      均值层护栏看不见单样本离群：14 次 pg 尖峰（最高 105145.7）把熵从 0.244 压到 0.10，
      而 `akl` 一路正常。
- [x] **启发式 v2（2026-11-26，已接管默认档）**：真伤战斗交换预测（谁真的会死、
      换掉多少价值）+ 伤害法术「打残→本回合进攻」时机 + AoE 要求至少杀一个 +
      目标按威胁选择 + 反应单位预测 + 部署落点。`heur2` 对旧口径 4000 局
      **53.4%（±1.6）**；`heur3`（+走位搜索）对 `heur2` **52.5%**，约 2 倍耗时。
      默认档 = v2，`heur1` 可复现旧口径，`heur3` 仅评测用、`heur4`（反应费保留）A/B 中性仅作实验档。详见
      `reports/heuristic_strength_20261126.md`。
- [ ] **按新老师重导 BC + 重跑锚点基线**（已与另一会话约定今晚同批做）。
- [ ] **给待决决策补 amend 通道**：`_policy_pending` 侧没有 AMEND/DROP，守卫改写后
      `action` 与 `logp` 脱钩，这是那 1.5% 脏样本的主来源（主阶段已由 AMEND 覆盖）。
- [ ] 标准 PPO **schema 2** 重训（`v4_s2_20261126`，08:30 硬停）。
- [ ] Elo 联赛尺子：固定对手集（启发式 / BC / 历代 PPO / 随机），配对种子 ≥4000 局，
      输出 Elo + CI，让 1pt 的改动可测。
- [ ] 合批修复：`ppo_actor.gd` 单进程并发多局，或 server 侧 `batch_window=2ms`；
      目标吞吐 10.4 → ≥25 局/秒。
      旧 v2 checkpoint 与权重备份已全部删除。
- [x] 断电恢复：`--out` 原子写（`.tmp` + `os.replace`，2026-11-24 已实装）。
- [x] 2026-11-25 训练管线修复：`--pending=0` 回归 / 新待决自动兜底 / AMEND 动作同步 /
      INIT 校验 / `--max-rows 0` 不限行数 / campaign 日志路径。
- [ ] 完整对手池（Elo/联赛）：PFSP-lite 已接，缺普通档/BC 冻结档入池与 Elo。
- [ ] 据守分/击杀差等辅助奖励。
- [ ] Stage 3 / Stage 4 在 Stage 2 稳定基线后启动。

## 6. 观测与决策接口（schema 2，1071 维）

代码：`scripts/DecisionInterface.gd`（纯包装层，不持有对局状态）。

```gdscript
const DI := preload("res://scripts/DecisionInterface.gd")
var obs  = DI.observe(sim, side, history)
var opt  = DI.options(sim, side)
var kind = DI.apply(sim, side, chosen_i)
var snap = DI.snapshot(sim)
DI.restore(sim, snap)
var clone = DI.clone(sim)
var branches = DI.fork(sim, 8)
```

`history` 是调用方维护的最近动作；`observe()` 只编码最后 8 条。

### 6.1 固定形状（schema 2）

| 字段 | 形状 | 说明 |
|---|---|---|
| `global` | **1071** | 32 基础 + 16 卡组身份 + 64 v2 公开信息 + 951 v3 公共知识 + 8 卡组身份 v2（1063..1070） |
| `hand` | 12×40 | 仅己方手牌 |
| `hand_mask` | 12 | 己方手牌槽 |
| `board` | 3×1024 | 战场卡 + 双方单位 + 部署装备 |
| `board_mask` | 3×23 | 战场/单位/装备槽 |
| `history` | 8×58 | 最近动作 |

`BOARD_FEAT_DIM = 48 + 2×8×46 + 6×40 = 1024`（卡面 40 → 单位 46 / 战场 48）。

### 6.1.1 卡面向量：24 语义位 + 16 特征哈希桶（schema 2）

| 位 | 内容 |
|---|---|
| 0..3 | 费用/10、符能/5、战力/15、移速/5 |
| 4..9 | 类型 one-hot（单位/法术/装备/传奇/战场/符文） |
| 10..15 | 领域 one-hot（炽烈/翠意/灵光/摧破/混沌/序理） |
| 16..23 | 语义效果桶（伤害/摧毁/弹回/抽牌/增益/减益/生成/移动） |
| 24..39 | **特征哈希桶**（FNV-1a 取模 16，值 = min(1, 桶内 token 数/3)） |

token 来源（`DecisionInterface._card_tokens`）：

- `kw:` 关键词（`[反应][迅捷][待命][法盾][装配][游走][急速][绝念][壁垒][坚守][伏击]` 等 56 种）；
- `flag:` 效果表的**布尔标志键**（`{"on_attack_damage_self_might": true}`，194 种）——
  schema 1 只读数组写法 `on_play/ops/hooks`，把这类卡整批漏掉了；
- `op:` op 名（254 种）+ `mag:` op 数值参数（区分「造成 1 点」与「造成 4 点」）；
- 兜底：效果表与关键词都没有结构化信息的卡（107 张，规则直接写在 `BattleSim` 代码里），
  用 `id:/name:` 做签名 token，等价于只对这批卡生效的弱 id embedding。

语义桶改用**子串规则**（`_bucket_index`）而不是穷举 op 名：穷举只覆盖 254 种 op 里的
21 种（8%），子串规则自动覆盖新 op。

实测（`tests/verify_card_obs_coverage.gd`，门禁值即实测值）：

| 指标 | schema 1 | schema 2 |
|---|---|---|
| 语义桶非空 | 140/1042（13%） | 449/1042（43%） |
| 卡面 token 非空 | — | 1042/1042（100%） |
| 有害碰撞（全卡池 1042） | 51% | **2.4%** |
| 有害碰撞（实战卡组池 141） | 21% | **0.0%** |

「有害碰撞」= 向量相同但规则不同（模型无法表达偏好差异）；数值与能力完全相同的同名异卡
算「无害碰撞」，不计入。门禁：全卡池 ≤5%、卡组池 ≤2%。

**schema 2 与 schema 1 权重不兼容**：`BCPolicy._schema_mismatch()` 会拒载 hand≠480 的
旧权重并打印原因，回落到启发式——不做「按 in 维截断」的错位前向（那会产出看似正常、
实则垃圾的动作）。重训并重新导出后自动恢复。

**观测 v3 分块（1063，schema 2）：**

- 0..31 基础盘面；32..47 卡组身份；48..111 对手公开资源/弃牌堆（v2）。
  身份块布局（旧权重兼容）：32..41 = 旧 10 套档案，42 = unknown，
  43..46 = 2026-11-24 追加的 `renekton/rengar/ornn/lillia`（标准 10 套补齐），
  47 预留。新增位对旧权重是恒零输入，旧模型行为不变。
- 112..239 双方放逐区（各 64：8 构成 + 24 均值 + 24 最近 + 8 保留）。
- 240..733 已揭示手牌（12×40 卡面 + 12 掩码 + 张数 + 新鲜度）。
  只有该侧实际经历过「展示手牌」（迅捷蟹 / 暗中破坏 / 力量箴言 / 辟心玄龙 /
  透骨尖钉 `foe_card` / 纯展示）才写入 `known_hand`；与当前手牌对账，
  离手已知牌移除，事后抽到的未知牌不泄漏。
- 734..1062 已查看待命（8×40 + 8 掩码 + 本回合可查看标记；迅捷蟹类效果）。

放逐区/弃牌堆块保持 64 维不变（8 构成 + 24 卡面均值 + 24 最近一张 + 8 保留），
只用卡面的**语义 24 位**：哈希桶是身份信号，堆进均值会被稀释，且放不进 64 维布局。

对手手牌身份、牌库顺序、放逐区以外隐藏区仍遮蔽。

### 6.6 吞吐实测（2026-11-24，v3 743 维）

```bash
"$GODOT" --headless --path . --script res://tools/bench_games.gd -- --games=200
"$GODOT" --headless --path . --script res://tools/bench_decision.gd -- --steps=3000 --seed=20261120
```

| 口径 | 结果 |
|---|---|
| `bench_games` 200 局 | **11.30 局/秒**，609 决策/秒（v3 前基线 13.6–15.1） |
| 拆分 | enum（枚举合法动作）1.0ms/决策占 61%；apply 0.46ms；auto 0.13ms |
| `bench_decision` rules（零观测） | 2835 us/决策 |
| `bench_decision` observe（+743 维观测编码） | 3282 us/决策（**仅 +15%**） |
| **2026-11-25 对照** | 当前工作区与 HEAD 交替跑：9.40–9.55 局/s vs 9.29–9.69 局/s；enum 1.23ms/决策，两边一致 |

结论：**v3 的拖累主要在引擎规则层（enum/apply，即 known_hand 记录与效果枚举变重），
不是观测编码**。观测编码 743 维每决策仅 +0.45ms。对 PPO 训练的实际影响：吞吐
10.8 → 约 9 局/秒，可接受；要提速先 profile enum 层，不要动观测编码。

**2026-11-25 复测说明**：同一份代码（当前工作区 vs HEAD worktree）交替实测无明显
差异，说明未提交改动没有吞吐回归。与文档 11.3 局/秒的差距来自机器状态：实测时
VS Code / 微信 / QQPCTray 等后台常驻，CPU 负载约 49%。夜间全性能训练前建议关闭
后台应用；`bench_decision` 已改为「预热 + 3 次取中位」，单次绝对值不再可信。

**卡牌属性向量（24 维，非 ID one-hot）：**

| 下标 | 含义 |
|---|---|
| 0–3 | 费用/10、符能/5、战力/15、移速/5 |
| 4–9 | 类型：单位/法术/装备/传奇/战场/符文 |
| 10–15 | 领域：炽烈/翠意/灵光/摧破/混沌/序理 |
| 16–23 | 效果标签：伤害/摧毁/弹回/抽牌/增益/减益/生成/移动 |

单位 = 卡面 + 横置/伤害/增益/防御/进攻；战场 = 卡面 + 控制/单位数/装备数/巢穴。

### 6.2 选项与动作头

```json
{
  "schema": 1, "count": N,
  "mask": [1,1,...,0],
  "features": [32×58],
  "actions": [原始 action dict]
}
```

动作 = 类型 one-hot(10) + 参数(8) + 关联卡牌向量(40，schema 2) = **58 维**。
schema 1 是 42 维（卡面 24）；动作维随卡面宽度一起变，`tools/ppo_server.py` /
`tools/ppo_actor.gd` / `tools/train_bc.py` 同步。
所有决策共用 32 槽动作头；mask 屏蔽非法项。

### 6.3 待决决策（P0）

开局调度、响应窗、选目标、可选费用、弃牌、看顶等与主阶段共用 743 维观测 /
32 槽动作头。

| 引擎 API | 作用 |
|---|---|
| `pending_actor()` | 当前待决方；-1 = 无 |
| `pending_choice_options(s)` | 合法选项（action dict） |
| `pending_choice_apply(s, idx)` | 按下标执行 |
| `pending_heuristic_index(s)` | 启发式标签/兜底 |
| `mulligan_actor/options/apply/heuristic_index` | 调度换 0/1/2 张（4 张起手 11 选项） |

覆盖：响应窗、有/无 options 的选目标、move_dest、units_multi、predict、弃多张、
EffectFlow、可选费用、看顶、开局调度。

**2026-11-25 追加（策略侧）**：`sim.external_pending_sides` 列出策略接管的侧；
这些侧遇到原「人类专属」决策点也会挂起待决，并进入同一 32 槽动作头：

| 决策点 | 选项 | 老师口径 |
|---|---|---|
| 触发排序 `pending_permutation` | 每张未完触发（带 cid） | 按默认进入顺序（下标 0） |
| 战斗伤害 `pending_damage` | `damage_auto` / 逐个目标 / `damage_confirm` | 自动默认序 |
| 中娅选保 `pending_zhonya_choice` | 每名可保友方（uid） | 保战力最高 |
| 迅捷斥候待命费用 | 支付 [1] / 支付 [C] | 付得起 [1] 且付不起 [C] 才选 [1] |
| 歌姬减费 | 发动 / 不发动 | 付不起或费≥5 才发动 |
| 手动支付选符文 `pending_payment` | 自动 / 保主色 / 保副色 | 自动 |
| [待命] 是否发动 | 响应窗内逐张 `ambush_flip` / `pass` | 按 `_ai_ambush_flip_value` 阈值 |
| [待命] 是否盖下 | 主阶段 `ambush_set`（已存在） | 启发式估值 |

赛前换备/选战场仍由独立入口处理；人类 UI 路径不变（`_human_controls` 优先级更高）。

### 6.4 隐藏信息

- 己方手牌：完整属性。
- 对手手牌：只有数量（`global[9]`），无身份。
- 双方牌库：只有数量，无顺序/牌面。
- 公开区：战场单位/装备、战场卡、废牌/放逐数量、传奇/英雄状态；
  v2/v3 额外包含对手公开资源、弃牌堆构成、放逐区、实际展示过的手牌。
- 合法选项只由引擎生成，天然只含当前可执行动作。

### 6.5 确定性 / 克隆

- `snapshot = capture_snapshot + rng.state`；`restore` 还原状态与 RNG。
- `clone` 用同一 `_bundle` 重建后 restore，关闭日志/视觉。
- 只在稳定决策点（无待决/链/弃牌/响应窗/待续攻击）使用。
- `fork(n)` 供 PIMC；同动作后观测与 RNG 一致。

## 7. BC 数据与训练

### 7.1 导出（文件 / TCP）

```bash
GODOT="godot"
"$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
  --a=虚空之女 --b=腕豪 --games=1 --seed=200000 --out=res://data/bc/shard.jsonl

# P0：同时导出响应窗/待决（启发式老师）
"$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
  --a=虚空之女 --b=腕豪 --games=1 --seed=200000 --pending=1 \
  --out=res://data/bc/shard_pending.jsonl

# 在线 TCP
"$GODOT" --headless --path . --script res://tools/export_bc.gd -- \
  --a=虚空之女 --b=腕豪 --games=1 --seed=200001 --out=tcp://127.0.0.1:5557
```

行结构：`schema/seed/side/turn/actor/obs/opts/chosen/chosen_type/win/final_score`。
`obs` 与 §6 同形状；`opts` 是 32×58 + mask；局末回填 `win`（schema 1 的旧分片是 32×42，
`train_bc.py` 的 `--data` 门会按 `schema` 与 `hand` 宽度拒绝，不会静默混训）。

### 7.2 并行导出 / 训练 / 导出权重

```bash
# 8 路并行（PENDING=1 带调度/待决行）
N=8 GAMES=5000 SEED=500000 OUTDIR=data/bc/run_20261121 PENDING=1 \
  node tools/export_bc_8way.js

# 标准 10 套多对位（PAIRS=9..98；含备牌行）
PAIRS=$(seq -s, 9 98) GAMES_PER_PAIR=200 SHARDS=4 WORKERS=8 FORMAT=normal PENDING=1 \
SEED=20261125 OUTDIR=data/bc/std_sb_20261124 node tools/export_bc_multi.js

# GCPF → JSONL
for i in 0 1 2 3 4 5 6 7; do
  "$GODOT" --headless --path . --script res://tools/bc_ungzip.gd -- \
    --in=res://data/bc/run_20261121/shard_$i.jsonl.gz \
    --out=res://data/bc/run_20261121/plain_$i.jsonl &
done; wait

# 训练（.venv 的 torch 才是 CUDA；uv 的 torch 是 CPU-only）
.venv/Scripts/python.exe tools/train_bc.py \
  --data "data/bc/run_20261121d/*.jsonl.gz,data/bc/run_20261121dg/*.jsonl.gz" \
  --max-rows 600000 --epochs 20 --batch 1024 --lr 1e-3 --lr-sched cos \
  --state-dim 384 --board-dim 384 --score-hidden 192 \
  --device cuda --out data/bc/bc_model_dg.pt

# 导出权重 + 对账
.venv/Scripts/python.exe tools/export_bc_weights.py \
  --ckpt data/bc/bc_model_std.pt --out data/policy_bc/model_bc_std.json
.venv/Scripts/python.exe tools/check_bc_weights.py \
  --ckpt data/bc/bc_model_std.pt --json data/policy_bc/model_bc_std.json \
  --data "data/bc/std_sb_20261124/*.jsonl.gz" --samples 24
BC_POLICY="res://data/policy_bc/model_bc_std.json" "$GODOT" --headless \
  --path . --script res://tests/verify_bcpolicy.gd
```

DAgger（BC 出手、老师打标签）：

```bash
GAMES_PER_PAIR=600 SHARDS=4 WORKERS=8 SEED=20261121 ACT=bc PENDING=1 \
  OUTDIR=data/bc/export_dg_rerun node tools/export_bc_multi.js
```

- `train_bc.py`：PyTorch Dataset + 观测/动作打分头，按 seed 划分验证。
- `export_bc_weights.py`：`.pt` → GDScript JSON；`check_bc_weights.py` 对账。
- 10 套标准 BC（2026-11-25）：46,000 局 / 361.9 万行，抽样 150 万行，
  Top-1 **95.26%**（best ep34）；数据按当前引擎与 743 维身份位重导。详见 §1。
- `train_bc.py` 的 `load_rows` 已改为按 `--max-rows` 预分配（峰值从 2× 降到 1×），
  150 万行约 29GB；**`--max-rows 0` = 不限行数**（从 256k 起步翻倍扩容，旧实现会
  直接返回 0 行）。
- Top-1 只代表复刻老师，不代表强度；定案看固定锚点 A/B。

### 7.3 效率

- 8 路导出约 16 局/秒；PENDING=1 行数 +18.6%、墙钟 +2.4%；
- 200k 行训练约 13.7k 行/秒（3070）；GDScript 推理 51–55ms/决策；
- 详见 `reports/bc_efficiency_20261123.md`。

## 8. PPO 训练

### 8.1 环境

| 项 | 值 |
|---|---|
| 机器 | R9 5900HX / 64GB / RTX 3070 Laptop 8GB |
| Python | `.venv/Scripts/python.exe`，torch 2.5.1+cu124，CUDA 可用 |
| 注意 | `uv run --with torch` 是 CPU-only；不要用它跑 GPU |
| Godot | `godot` |

### 8.2 结构

```
tools/ppo_actor.gd         Godot 无头 actor；主阶段/待决走 TCP
tools/ppo_server.py        Python 训练端；批量推理 + 轨迹 + PPO 更新
tools/eval_ppo.js          固定锚点 A/B（策略 vs 纯启发式）
tools/run_ppo_campaign.sh  长周期编排（多 actor + 快照 + 周期锚点）
tools/ppo_anchor_eval.sh   单 checkpoint 锚点
scripts/BattleSim.gd       external_policy / external_pending_policy /
                           external_sideboard_policy / external_mulligan_policy
```

- Actor 复用 selfplay 对局循环；`--policy-side` 指定策略侧，另一侧启发式。
- Server asyncio 单进程；`--batch-window-ms 0` 只合并「已经排队」的请求。
  CPU 单条推理约 0.8ms，额外等 1–2ms 合批反而更慢；4 路时 `last_batch` 实测常为 1。
- 动作守卫会改写策略选择（`ai_guard_move/end/legion`）：actor 用 **AMEND** 帧把
  实际执行的下标同步回 server，PPO 轨迹里的 action/logp 与执行一致。
- 新增待决（支付方案/伤害分配/中娅选保）在策略钩子拒答时有自动兜底；
  `--pending=0` 不再挂 `external_pending_sides`，保持「只接管主阶段」旧口径。
- 支付方案约占每局 15 个待决；`--pay-plan=0`（`sim.policy_pay_plan=false`）
  可换回吞吐，默认开启以保留覆盖。
- `--init` 路径不存在时 server 默认报错（确需随机初始化加 `--allow-random-init`），
  避免 checkpoint 删改后静默从零开练。
- 接管：主阶段 + 待决（P0）+ 备牌 + 调度；`--pending=0` 回退主阶段旧口径。
- `--format=normal|wild` 贯穿 actor/selfplay/BC/锚点；标准产物走 `data/ppo_std/`。
- 备牌动作：老师计划 / 不换 / 单张换入；最多 32 候选。
- 对手池 PFSP-lite：`--pool` 冻结快照 / glob，按 `(1-wr)^2` 抽样；
  `--snapshot-every` 自动补池；池侧只推理不进梯度。
- 参考 KL：`--kl-coef > 0` 以 `--init` 为参考（持续惩罚项）。
- **近似 KL 早停**：`--target-kl 0.02`（默认开）用 rollout 旧 `logp` 算 Schulman 近似 KL，
  超阈值提前结束本批 epoch；单批起始 KL > 4×阈值整批丢弃。`0` 可关闭，退回旧行为。

### 8.3 线协议（小端定长帧）

16 字节头：`magic u32 = 0x31505053 ("SPP1")`、`type u8`。

| type | 方向 | 长度 | 内容 |
|---|---|---|---|
| 0 HELLO | actor→server | 16 | version |
| 1 DECIDE | actor→server | 27873 | side/game_id/step + obs + opts（schema 2：1063/480/3072/464/58；schema 1 是 18849） |
| 2 REPLY | server→actor | 16 | action u16, logprob, value |
| 3 START | actor→server | 24 | game_id, seed, policy_sides |
| 4 END | actor→server | 24 | game_id, winner, score |
| 5 AMEND | actor→server | 16 | side, 实际动作下标, game_id, step（守卫改写后同步；无回复） |

DECIDE 原始 float32 字节布局：

```
global 743 f32 | hand 288 f32 | hand_mask 12 u8 | board 1968 f32 |
board_mask 69 u8 | history 336 f32 | opt_count u32 | opts 1344 f32 | opt_mask 32 u8
```

### 8.4 奖励与更新

- 单侧视角；终局奖励 ±1 + 0.05×比分差。
- GAE γ=0.99、λ=0.95；优势全局归一化后硬裁 ±5（`--adv-clip`）。
- PPO clip 0.2、value coef 0.5、entropy 0.01、4 epoch、minibatch 512、
  AdamW lr 3e-4、梯度裁剪 0.5。
- 初始权重默认 `data/bc/bc_model_dg.pt`；value 头随机初始化。
- 每次更新原子覆盖 `--out`（同目录 `.tmp` + `os.replace`，防断电半截档）。

**数值防护（2026-11-25 #428 NaN 事故后加）**：

- 观测：`_stack_obs` 对 nan/inf 就地清洗并告警（脏帧不再毒化整批梯度）。
- 更新：丢弃 logp/value 非有限的样本；`exp(clamp(log 差, ±20))` 算 ratio；
  标准化 adv 再裁 ±5（value 崩坏时 std 极小会放大）。
- 提交：minibatch 的 loss/梯度任一非有限 → 跳过该步（`skip=` 计数）；
  整次 update 全部跳过则不递增；提交前校验权重，含 nan/inf 则回滚且不落盘。
- 推理：logits/value 非有限时兜底清洗，避免一次污染打掉所有 actor 连接
  （旧行为：全部连接报 `probability tensor contains inf/nan`，训练空转）。
- 加载/保存：`--init` 遇非有限权重直接拒绝启动；`save()` 拒绝写坏档。

### 8.5 命令

```bash
# 训练端
.venv/Scripts/python.exe -u tools/ppo_server.py \
  --init data/bc/bc_model_std.pt --port 5560 \
  --rollout-decisions 8192 --batch-window-ms 0 --device cpu \
  --out data/ppo_std/ppo_std.pt

# 自对弈 actor（6 路长练 / 4 路甜点）
for i in 0 1 2 3; do
  "$GODOT" --headless --path . --script res://tools/ppo_actor.gd -- \
    --a=虚空之女 --b=腕豪 --games=2000 --seed=$((930000+i*10000)) \
    --policy-side=both --port=5560 &
done; wait

# 对启发式（side 0 走策略）
"$GODOT" --headless --path . --script res://tools/ppo_actor.gd -- \
  --a=虚空之女 --b=腕豪 --games=2000 --seed=950000 --policy-side=0 --port=5560

# 评估 / 导出
.venv/Scripts/python.exe tools/ppo_server.py \
  --init data/ppo_std/ppo_std.pt --eval --device cpu --port=5561
node tools/eval_ppo.js --port=5561 --games=200 --workers=4

# 正式评测：逐方向落盘 + 分卡组/分座位（2026-12-02 起 --report 真正生效）
FORMAT=normal OPP=easy node tools/eval_ppo.js --port=5561 --games=20 --workers=8 \
  --pairs="$(seq -s, 0 135)" --report=reports/ppo_full_$(date +%Y%m%d).json
# 同卡组镜像：策略与启发式坐同一套牌，抵消卡组强度，只看决策质量
FORMAT=normal OPP=easy node tools/eval_ppo.js --port=5561 --games=400 --workers=8 \
  --mirror=1 --report=reports/ppo_mirror_$(date +%Y%m%d).json

.venv/Scripts/python.exe tools/export_bc_weights.py \
  --ckpt data/ppo_std/ppo_std.pt --out data/policy_bc/model_ppo_std.json
.venv/Scripts/python.exe tools/check_bc_weights.py \
  --ckpt data/ppo_std/ppo_std.pt --json data/policy_bc/model_ppo_std.json \
  --data "data/bc/std_sb_20261124/*.jsonl.gz" --samples 24

# 长练（标准）
FORMAT=normal OUT=data/ppo_std/ppo_std.pt bash tools/run_ppo_campaign.sh
FORMAT=normal bash tools/ppo_anchor_eval.sh data/ppo_std/ppo_std.pt 120 882000 8801 std

# 单卡组锚点
node tools/eval_ppo.js --port=5561 --games=60 --focus='导入 · 沙漠死神'

# 集成 parity（服务端策略 vs 游戏内 GDScript，固定种子逐决策 diff）
bash tools/check_ppo_parity.sh
SEEDS="881000 881001 771234" bash tools/check_ppo_parity.sh
```

**配置契约（2026-11-25，11-26 修正）**：训练 actor / 锚点 / 游戏内必须同口径：

- 待决选项：`DI.options(..., allow_pending=true)`（旧实现误用 false，待决头训练错位）；
- 待决钩子**必须**先校验 `pending_actor() == s`。`_ai_cycle_decide` 会在开响应窗
  之前先问一次钩子；不校验时 `DI.options(..., true)` 会回落到主阶段动作，把
  `end/move` 当成响应结算（服务端因此虚高、游戏内则回落启发式）。
- 响应窗：策略侧由 `_ai_cycle_decide` 打开窗口后**立即返回**，由外层待决循环用
  真实选项问策略；不能先用启发式替它决定。
- 换备/调度：`external_sideboard_policy` / `external_mulligan_policy` 必须挂；
- 新决策点：`external_pending_sides` 默认启用（与训练 `NEW_PENDING=1` 一致）；
  训练 actor 用 `--new-pending=0|1`，游戏内用 `BC_NEW_PENDING=0` 关闭；
- 任何 checkpoint/导出前先跑 `tools/check_ppo_parity.sh`，它会用
  `BattleSim._trace_decision`（`AI_TRACE=<file>`）输出整局主阶段 + 全部待决轨迹，
  两边逐行 diff；不一致不许上。

**2026-11-26 响应窗修复与影响**：修复上述钩子/窗口问题后，v4_s2 w10
（曾报 78.5%）在同一 2400 局口径的真实锚点只有 **48.3%**——之前的 78% 主要是
服务端在无待决时多走主阶段动作造成的虚高。游戏内 selfplay 与服务端在修后
逐决策轨迹完全一致（seed 881000/881001/771234 全 PASS，60 局对位同为 24:36）。
v4 权重需在修正后的管线重训。**2026-11-26 12:10 校正**：`v5_fix_20261126/day`
实际没有进程、没有日志、没有产物，视为**未运行**；48.3% 也没有对应的
`anchor_log.tsv` 行。任何“修后强度”结论必须重跑锚点并留档。
另修复自对弈 stall：策略拒答后 `_ai_cycle_decide` 用 `had_window` 回落启发式收口，
不再重复「开窗→返回」；`end_turn` 清理无 showdown/链/窗口的 `duel_active` 泄漏。
500 局复测 0 stall（修复前约 1%）。

### 8.6 吞吐与结果

- 6 actor 约 10.9 局/秒；单次更新 12–18s（CPU），GPU 更新 0.5–0.9s。
- **2026-11-25 复测**（IDE/IM 常驻，本机）：单 actor **1.66 局/s**、**85.6 决策/局**、
  server 往返 0.95ms / 推理 0.79ms；4 路全自对弈 **3.75 局/s**。6 actor 9.5–10 局/s
  是空闲机器口径；后台负载约 50% CPU 时会掉到 4–6 局/s，夜间训练前先关后台。
  决策数从 72.9 涨到 85.6（+17%）来自新增 P0 待决（支付方案等），属覆盖率取舍；
  同一批 8 局实测 `--pay-plan=0` 可从 82.1 降到 65.6 决策/局（−20%）。
- P1：更新默认放线程，事件循环继续推理；`--sync-update` 回退。
- wild 结果：51.4→54.8→60.8→64.9→68.6%；8h 池+KL 66.9%（不晋级）。
- standard v1：72.8/75.7/75.6%；v2 w30 **83.1%**，w35 后回落 81.6%；
  08:28 断电中断，详见 `reports/ppo_std_20261123.md`。
- standard v7→v10（新老师口径，vs `easy`）：v7 55.8% → v8 57.9% → v9 60.2%
  （12 对位协议）→ v10 全矩阵 59.79%（17 套协议，不可与 v9 的 13 套口径直接横比）。
  v10 的弱对位守卫把 15 条最弱对位从 43.24% 提到约 54.8%。

## 9. 训练时段与资源策略

机器：R9 5900HX（8C/16T）+ 64GB + 3070M。
**08:30–18:00 只允许短训练或降档长训练；18:00–08:30 才全性能。**

| 时段 | 档位 | 并发 | 优先级 | 锚点 | 停止 |
|---|---|---|---|---|---|
| 08:30–18:00 | `short` | 6 actor | Normal | 关 | 默认 30 分钟 |
| 08:30–18:00 | `day` | **4 actor** | **BelowNormal** | 每 10 波 / 2 workers | **18:00 硬停** |
| 18:00–08:30 | `night` | 6 actor | Normal | 每 5 波 / 4 workers | **08:30 硬停** |
| 任意 | `auto` | 按时钟选 day/night | — | — | 同上 |

工作时段显式禁止 `night`（除非 `FORCE=1`）。

```bash
FORMAT=normal INIT=data/ppo_std/v3_all10_20261124/cont/ppo_std_v3_cont_best.pt \
  OUT=data/ppo_std/ppo_std_day.pt bash tools/train_slot.sh day
FORMAT=normal INIT=... OUT=... bash tools/train_slot.sh short
FORMAT=normal INIT=... OUT=... bash tools/train_slot.sh night
bash tools/train_slot.sh auto

MAX_SECONDS=900 bash tools/train_slot.sh short
ACTS=2 bash tools/train_slot.sh day          # 开会/演示
ACTS=6 bash tools/train_slot.sh day          # 白天仍要 6 路
FORCE=1 bash tools/train_slot.sh night       # 例外
```

| 档位 | CPU | 内存 |
|---|---|---|
| 6 actor | 约 7/16 线程 | 约 2.3GB |
| **4 actor（白天默认）** | **实测 4.6–5.0/16（约 30%）** | **1.5–1.7GB** |
| 2 actor | 约 3/16 | 约 1.2GB |
| 锚点 | +2~4 Godot | +0.6–1.2GB |

吞吐：v3 后 6 actor 约 **9.5–10 局/秒**（v2 时 10.8）；4 actor 约 6.5–7.5；
夜间 14.5h 约 **48–52 万局**，白天 8.5h 约 18–20 万局，30 分钟短训约 2 万局。
以上是空闲机器口径；后台负载约 50% CPU 时 4 路实测只剩 **3.75 局/s**（§8.6），
开工前先关掉 IDE/IM，或按实测吞吐折算局数。
BC 训练是短 GPU 任务，不受限制。

护栏：`train_slot.sh` 选档/拒绝白天 night/算 `STOP_EPOCH`；
`run_ppo_campaign.sh` 的 `LOW_PRIO=1` 设 BelowNormal、`STOP_EPOCH` 硬停、
`MAX_SECONDS` 到点也会硬停当前 wave（不再等最慢 actor 才结束）、
`ANCHOR_WORKERS` 控锚点并发；`ppo_anchor_eval.sh` 同步降档。

日常：09:00 `day`/`short` → 18:00 自动停、看 `anchor_log.tsv` 再起 `night` →
08:15 夜间收尾。紧急停止：

```powershell
Get-CimInstance Win32_Process | Where-Object {
  $_.CommandLine -match 'ppo_server.py|ppo_actor.gd'
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```

### 9.5 训练监控（低开销）

`tools/train_monitor.py`（纯标准库，无第三方依赖）只做两件事：**增量 tail 日志**
+ 每 10 秒扫一次权重/指标目录。不连 Godot、不查进程列表、不碰训练线程；默认 1 秒
刷新实测 CPU 约 1–2% 单核、内存约 15MB（控制台）；悬浮窗约 75MB。想更省可用
`--interval 3`，代价是时钟/进度按 3 秒跳。首轮最多回看 256KB，13MB 的 server 日志也
不会卡启动。

```bash
bash tools/train_monitor.sh                 # 终端面板（自动找最新 campaign）
bash tools/train_monitor.sh --once          # 打一张快照
bash tools/train_monitor.sh --json          # 单次 JSON（脚本/手机集成）
bash tools/train_monitor.sh --compact --watch --interval 1   # 单行状态条
bash tools/train_monitor.sh --run-dir data/ppo_std/<run>      # 指定一次训练
bash tools/train_monitor.sh --server-log data/ppo_std/manual.log  # 手工起的 server
bash tools/train_monitor.sh --root ./work/ppo_std        # 数据不在 data/ 下
```

面板字段：wave / 更新数 / 累计决策、近段与全程速率、pg·v·ent·kl、pool 胜率、
固定锚点 best 与最近一次、server 延迟/推理/batch/amend、最新权重与 `_best`、
BC epoch / val_top1 / best。`--json` 输出 `status`（`running` / `stalled` /
`stopped` / `ended`）、`updates`、`steps`、`best_wr` 等，可直接接告警脚本。

**悬浮窗（推荐日常用）**：双击 `tools\train_monitor_gui.bat`（用 pythonw，
无控制台窗口）；桌面快捷方式 `AI 训练监控.lnk` 指向同一入口。或
`bash tools/train_monitor_gui.sh`。无边框、总在最前、可拖动；右键菜单可切
「总在最前 / 打开训练目录 / 退出」，Esc 退出；窗口位置自动记住。训练还没启动
时先打开也行，会每 5 秒重试接入；换新训练会自动跟随。`--scale 1.2` 放大、
`--alpha 0.9` 透明度、`--interval 1` 刷新秒数。实测：控制台版约 15MB 内存；
悬浮窗约 75MB 内存，稳态 CPU 约 0.3% 单核。

**进度与 ETA（主视觉）**：顶部大号显示 `PPO 进度 63.4% · 预计还剩 01:23:45` +
进度条；BC 在跑时同时显示 `BC 进度 68.0% · 预计还剩 00:12:30`。PPO 百分比按
`MAX_SECONDS` 时间盒计算；ETA 取「deadline 剩余」与「按已完成 wave 平均时长估算」
两者中较早者。BC 百分比 = `epoch / epochs_planned`，ETA = 最近几个 epoch 的
平均耗时 × 剩余 epoch（数据加载阶段显示 0% / 预计计算中）。主显示优先当前在跑的
PPO，PPO 结束/未跑时自动切到 BC；两者都在跑时 PPO 为主、BC 显示在明细行。
`run_ppo_campaign.sh` 会把 `waves=${WAVES}` 写进 campaign start 行；旧日志没有该
字段时退回纯时间口径。

**wave 口径**：`wave N` 是 campaign 的批次（默认 6 路 actor × GAMES 局），必须等
**全部 actor** 跑完才 +1，慢 matchup 会让整波等它；面板同时显示 `actor 5/6` 和
本波时长。`更新` 是 PPO update，和 wave 不是同一个粒度；`上限 40` 是 WAVES 循环
上限，不是本次时间盒必须跑完的波数。波尾只剩 1 路 actor 时，server 决策吞吐会从
~500/s 掉到 ~80/s，属正常现象（不是卡死）。

**「实时」口径**：PPO 百分比是墙钟时间进度（每 1s 刷新），不是「完成了多少训练」；
能反映是否在跑，但停滞/暂停时百分比仍会走。BC 百分比按已完成 epoch，epoch 内不
变化。质量指标（pg/ent/kl）每次 update 才更新。窗口每 60s 异步查一次训练进程：
没有进程时显示「没有训练在运行 / PPO 已停止 · 最后进度」，不会把历史 run 当实时
进度；暂停显示「已暂停」。要看最后进度请用明细，不要把历史百分比当当前进度。

**训练控制（悬浮窗底部按钮）**：

| 按钮 | 行为 |
|---|---|
| 启动 | `FORMAT=normal`，以当前/最新 `.pt` 为 INIT，输出到 `data/ppo_std/monitor_<时间>/`，后台跑 `train_slot.sh auto`（遵循白天/夜间档）。detached，关窗口不受影响 |
| 暂停 / 继续 | 用 `NtSuspendProcess` 挂起/恢复整棵训练进程树（bash 编排、server、Godot actor、BC python）。注意墙钟 deadline 仍在走，长时间暂停后恢复可能已过停止点 |
| 停止全部 | 列出进程后确认，终止整棵进程树（PPO 和 BC 同时跑时都会停）；未保存 rollout 丢失 |

右键菜单还可启动「狂野 auto / 短训练 / BC（最近数据集 · 20 epoch）」。查看/控制
也可走命令行：`python tools/train_ctl.py status|pause|resume|stop`、
`start --mode auto --format normal`、`start-bc --epochs 20`。
`train_ctl.py` 识别 `run_ppo_campaign.sh / train_slot.sh / ppo_server.py /
ppo_actor.gd / train_bc.py` 等进程；单独跑的 `ppo_server.py --eval` 不算训练。
启动 BC 使用 `data/bc` 下最新的 `*.jsonl.gz` 数据集，输出到
`data/bc/monitor_bc_<时间>/`，暂停/停止同样生效。

配套改动：`ppo_server.py` 的 update 行新增 `total=`（累计决策，旧日志用延迟
计数/估算兜底）；`train_bc.py` 启动即写 `loading` 指标、每 epoch 原子写一次
`*_metrics.json`，监控端能看到 BC 的百分比与 ETA。监控/控制只在点击按钮时
枚举进程，轮询仍只读日志。

## 10. 卡组签名与训练成果归属

**签名** = 每张主牌先归一化到「印刷组基卡身份」（`DeckStore.print_group_key`，
异画/异名不影响），排序后 SHA-256 前 16 位。**异画更新不换签名；换主牌才换。**

注册表 `data/policy_bc/deck_models.json`（version 2，扁平按签名）：

```json
"normal": {
  "<sig>": {"label":"腕豪","legend":"ogn-310-298",
            "bc":"res://...model_bc_std.json", "ppo":"res://...model_ppo_std.json"}
}
```

- 训练 actor 直接读 `user://decks.json` 的记录，登记的是训练记录的签名。
- `BCPolicy.path_for_side` → `DeckModelStore.signature_for_side` →
  `model_path(kind, format, sig)`；未登记 = 无该档，回落启发式。
- 开始页按对手卡组签名门控；随机池至少一套有成果才开放，开赛优先抽有成果的。
- 当前：`normal` 10 套 **全部 BC+PPO**（2026-11-25 v3 十卡组权重上线）。
  新增 5 套（荒漠屠夫/傲之追猎者/山隐之焰/含羞蓓蕾/虚空之女）的 PPO 指向
  同一份 `model_ppo_std.json`；旧 112 维 v2 权重已删除（2026-11-25），
  不再作为现役或晋级对照。
  `wild` 8 套（卡莎/腕豪/剑圣/妖姬/遁地兽/刀锋 BC+PPO；沙漠死神/掠夺者仅 PPO）。
- 2026-12-03 夜训后，`normal` 的 **强化档（BC）** 对「虚空掠夺者 / 皎月女神 /
  山隐之焰」三套改指 `model_bc_std_night_20261203.json`（val_top1 94.08%，含
  当日老师改动）；其余卡组 BC 与专家档 PPO 不变。夜训 PPO 同协议 51.4%
  < v10 55.2%，未替换 `model_ppo_std.json`。新权重已加入 `export_presets.cfg`
  的打包过滤。
- 异画示例：`unl-150-219` 与 `unl-150a-219`、`unl-234-219` 与 `unl-234s-219`
  签名相同；当前皎月异画更新不掉档。
- 登记：

```bash
python tools/register_deck_model.py --format normal --signature 2c9a3a9486a9def5 \
  --kind ppo --path res://data/policy_bc/model_ppo_std.json \
  --legend ogn-310-298 --label 腕豪
# 或 --deck-file deck.json（主牌 id 数组，自动按基卡身份算签名）
```

同一签名可分别登记 bc/ppo；`--dry-run` 只打印。

## 11. AI 打法经验

### 11.1 已落地机制

| 机制 | 内容 |
|---|---|
| 卡牌效果估值 | `DeckAI.effect_bias()` 把 on_play ops/关键词折算成与战力/费用同量纲加分 |
| 局势/分数 | 落点优先「翻控制拿分」；不堆叠已控制战场；只差 1 分时抢分移动优先 |
| 传奇 [T] | 无更好行动时主动发动资源型 [T]（卡莎限法术符能）；回合结束清空 |
| 伤害标记 + 减力 | 伤害 ≥ 当前战力立即摧毁；两种顺序都能杀 |
| 英雄槽 | T2 起主动打出；英雄按侧独立 |
| 规则修复 | 大鸟上链、好东西弃 1 抽 3、荣耀召唤、海兽钓钩、卡莎限法术符能等 |

最大单点提升：**传奇 [T] 真正生效 + AI 主动使用**；其它多为正确性修复。

### 11.2 走位 / 目标口径

- **据守剥夺**：进攻评分计入「打穿对手唯一控制战场 = 剥夺下个开始阶段 1 分」；
  所有档位共用 `ai_guard_move()` 兜底。
- **空场抢分不许 end**：策略选 end 但仍有活跃单位可进未控制空场拿分 →
  `ai_guard_end()` 改抢分；只兜底 end。
- **部署落点必须真能落地**：`_ai_deploy_col` 只把 `open_bf_cells` 允许的战场算落点；
  落不进/打不过按「留基地」估值，避免 `unit_play_landing_bf` 误判。
- **[瞬息] 单位不回基地**：回基地下个开始阶段必死，等于白送移动。
- **[反应]/[伏击] 单位留手**（2026-12-11）：有敌方战场且己方已有单位（或手里还有别的单位）时，
  `sfd-025-221`（橙狮子狗）不先拍基地，留给战斗响应窗打到正在进攻的战场；
  空场照常铺场。回归 `verify_ai_react_unit_hold.gd`。
- **英雄 [伏击] 直接落战场**（2026-12-11）：`unl-120-219` 等反应/伏击英雄在
  `_ai_deploy_col` 选出有敌方单位的战场时以 `row=BF_ROW` 直接跳进去（会立刻开战），
  不再是 `enumerate_actions` 只有基地候选；打不过仍回基地。回归
  `verify_ai_hero_ambush.gd`。
- **多段伤害**：星落可同单位两段；星芒/透体/风箱用 `exclude_prev`；
  [回响] 是另一次施放可再选；比港点同一单位 = 取消。
- **不要纯 outcome 自对弈**：短时结果回报会覆盖 live 权重，只作辅助。

### 11.3 卡组经验

**卡莎（虚空之女）**

- 传奇 [T] 每回合 1 点「仅限法术」符能，**回合结束清空**。
- 2026-12-04 起，支付法术符能前会自动发动传奇 `[T]`（免费且仅法术可用），
  人类不必先手动点；`play_block_reason` 也把这 1 点算进法术可支付性。
- 最佳时机：本回合要打法术前；或对手空场时 [T] + 海克斯射线点杀守军。
- 本回合没有普通法术、手里有 [迅捷]/[反应] 时，留到对手回合付反应。
- 不能付单位/装备，只对法术有效；法术密度越高收益越大。
- 卡牌胜率（8000 局）：苍穹腾蛟 65.7%、千尾 64.4%、约德尔教官/比港/新兵约 61%、
  星落/警觉哨兵/星芒/颂雷者 58–60%、时空裂隙/择日/海克斯 57–58%、风箱 53.8%。
  低胜率多为解牌/防御牌，不是没生效。
- 风箱 1 伤 + 千尾 -3 可杀 4[S]；两张谁先打都成立。

**虚空遁地兽（挖机）**：牌组整体质量高（15 种牌胜率 56–61%）；传奇征服时可
展示顶 2 选 1 放逐并免费打出；`reksai` 档案让雷克塞准时、垓兽时机更贴合。

**诡术妖姬**：海兽钓钩拿 0[S] [瞬息] 映像当祭品，翻顶 5 找 ≤1 战力单位免费打出；
没有映像或顶 5 没合适目标时不发动。

**山隐之焰（奥恩）**：传奇 [T] 是「[获得][A]，仅可用于装备/装配」。三档都会用：
启发式回归 `tests/verify_ornn_head_ai.gd` 25/25；实测 BC 20 局发动 **73 次**、
PPO v10 10 局 **34 次**（`AI_TRACE` 统计，均在奥恩侧）。BC 档该卡组胜率低
不是「不会用传奇」，优先查策略/牌序与卡组强度（2026-12-02）。

**奥恩战术要点（2026-12-02 维护者战报）**：

- 核心 combo：**竞技场勤务小队休眠 → 打出一件装备唤醒它 → 当回合再移动/进攻**。
  装备包括「单位装备」散装机械魄罗（规则 149/152），它打出时同样触发小队。
- 斯特拉克的挑战护手 `[灵便]` 可在**对手回合**响应贴附：贴到小队/关键单位上，
  既 +3[S] 又让小队活跃，等于一张战斗 trick。优先贴正在交战的单位。
  **2026-12-07**：AI 不再提前铺护手——[灵便] 装备默认留手，只有战斗对决窗口里
  +might 能翻盘时才打；残暴之力也只在「有活跃宿主且场上有敌军」时装配
  （+2 只在本回合，提前贴会过期）。回归 `verify_ai_equip_timing` 13/13、
  `verify_ai_flex_gear_combat` 10/10。
- 散装机械魄罗的「其他装备 ≥3」排除自身：先铺到 3 件其他装备再打才抽；它本身
  也计入装备数，可帮后手的装备条件。
- 精灵提灯：2 费打出一名活跃 3[S]「精灵」，`[绝念]` 还能重复；适合抢节奏，
  也可作为唤醒小队的装备触发。
- 魅惑妖术：把敌方单位拉进己方稳赢的战斗（战报 T2 把奎桑提拉进 6[S] 小队）。
- 专注之印 0 费，不必 T1 白铺；留到需要唤醒小队或付符能时再打。
  - **2026-12-04 支付顺序**：手牌有印、且手里有需要符能的单位时，AI **先打印**
    再打单位；付符能时自动横置印（`_ai_use_seal_power`），`available_power`
    把未横置的印也算进可用符能——不再先回收符文去付。
- 每回合优先发动山隐之焰 `[T]` 拿限装备 `[A]`（`_ai_wants_legend_t` 已覆盖）。
  2026-12-04 起，支付**装配/装备技能符能**前会自动发动传奇 `[T]`
  （`_prefer_legend_resource`），人类不用先手动点传奇；`available_power(gear_scope)`
  也会把未发动的这 1 点算进去。

**奥恩战术要点（2026-12-03 维护者战报 · 种子 1796337084390）**：

- 主要赢法不是双守，而是**提灯偷分 + 残暴杀人**：
  - 精灵提灯 → 3[S]「精灵」（[瞬息]）→ 去**未控制、未计分**的空战场偷分。
    精灵下回合开始必死，但那一分是真的；别拿永久单位去占同一路。
  - 残暴之力贴精灵：当回合 +3 → 6[S]，能打穿 4–5 战力守军；精灵死后装备
    回装备区，交换不亏。T4 用两轮「残暴 + 精灵」先换掉牛群、再清掉竞技场新人，
    拿下权能之座（4/8）就是这条线。
- **不要双守**：已经据守一路、且接近终局（≥6/8）时，不要再把永久单位铺/移到
  另一路。该局 T5 把奥莉安娜放到 A 与 B 形成双守，T6 直接被雷恩加尔 11 战力
  打穿，白送一个 4 战力单位。另一路的压力交给精灵；永久单位留在据守路。
  （AI 落点 `_ai_deploy_col` 本来就偏向强路；新增 `DeckAI._ornn_move` 管末盘
  永久单位不往另一空路拆人，见下。）
- **换备 / 调度（对红橙 = 炽烈 + 摧破）**：山隐之焰的蓝绿箴言是克制的真换备牌——
  专注箴言（calm，对炽烈敌方单位 +4；`ven040_target` 限定）与洞察箴言
  （mind，对摧破敌方单位 -5，忽略法盾）。备牌各 2 张；起手保留 1 费箴言。
  **维护者实战换备（2026-12-03 对傲之追猎者）**：上 专注箴言×1 + 洞察箴言×2；
  下 极速反制 / 我流奥义！霞阵 / 指令：攻击——保留魅惑妖术、蔑视的整套，
  不按「同卡型优先换多余副本」去拆核心互动牌。`sideboard_plan` 已按这套写死。
  没有攻略表时，通用换备也改成「领域克制牌优先」，上限 3 → 4。
- 装备优先级：`play_bias` 现在也参与装备选择（仅奥恩），精灵提灯不会因为
  `[瞬息]` 的 effect_bias 负面而一直排在魄罗佳肴之后。

**含羞蓓蕾（莉莉娅）战术要点（2026-12-03 战报）**：

- 3[S] 精灵铺两路：传奇 `[T]` 与精灵提灯各给一名 3[S] 精灵；场上每有一名
  拥有 [瞬息] 的友方单位，传奇 `[T]` 费用减 1，所以先铺瞬息单位再发动。
- 巨神峰之巅：征服后回合结束唤醒 2 枚符文；权能之座：控制其他战场时抽 1；
  这两处是滚资源的关键。
- 拉文布鲁姆学生/精灵先抢空场；远见面具给「独自战斗」单位 +1[S]；
  魅惑妖术把敌方单位拉进己方稳赢的战斗；训练有素/战前仪式补战力。

**沙漠皇帝（阿兹尔）战术要点（2026-12-03 战报）**：

- 起手有**武装**可以直接拍，但要留 `[1]` 给传奇 `[T]` 出 2[S] 黄沙士兵；
  **刚好把法力用光的装备先不打**（`_ai_gear_ok` 已做预留，换更便宜的装备）。
- 黄沙士兵 + [百炼]：打出时免费/减费装配武装；暴风大剑、残暴之力等先铺。
- 战前仪式/训练有素给黄沙士兵加战力；权能之座/希拉娜修道院滚资源。

**无双剑姬（菲奥拉）战术要点（2026-12-03 战报）**：

- 劳伦特心眼刀**前期不交**（T1/T2），没有友方单位时 +[S] 落空也不交；
  留到关键法术/战斗（`_ai_pick_counter` 已有守卫）。
- 起手便宜装备要铺（搜刮来的武器堆/牧人的传家宝），不要空过回合。

**皎月女神（黛安娜）战术要点（2026-12-03 战报，极高难度）**：

- 法术对决引擎：传奇 `[T]`（反应）在法术对决期间给 1 法力；英雄黛安娜在法术对决
  开始时付 `[1]` 进行 [洞察]，展示顶牌，若是法术直接抽。
  - **2026-12-04 交互修复**：支付对应费用前会自动发动资源型传奇 `[T]`
    （`_prefer_legend_resource`）：皎月（对决法力）、山隐之焰（装备/装配符能）、
    卡莎（限法术符能）、荒漠屠夫（限单位法力）。只在本次费用真的要用到该资源时
    发动；黛安娜的对决法力还计入 `available_energy` / 支付预览，对决开始付 `[1]`
    不再出现「传奇扭不到头」，也不会留到回合结束清空。
- 用 [反应]/[迅捷] 在对手战斗里打：驭风而行移动+活跃；择日再战弹回自己单位并召
  休眠符文；敲诈减敌方战力；罡风弹回；月蚀/闪现补时机。
- 彗：移动抽 1 弃 1——弃法术再抽；弃装备（含单位装备）唤醒 2 符文，全活跃则
  改入 2 法力；弃单位 +3[S]。
- 控潮者/薇古丝铺场；月之降临把单位拉进战场；珍宝堆可付 `[1]` 出金币。
- 高难度点：留法力/法术给对手回合、选择在哪个战斗窗口投入、何时弹回/换位；
  低胜率不要直接判弱牌（BC 26.7% vs PPO 64.3%）。
- **2026-12-03 T5 实战线（AI 已学会）**：彗带 `+3[S]` 冲进权能之座（8 vs 15），
  月之降临 `-2 × 4` 后变 8 vs 7，全清四名守军；随后苍穹腾蛟 + [洞察] 收尾。
  - `_ai_moon_fall_bf_value`：按「削减后能否翻盘」估值；已将优势的战场扣分，
    不把 3 费浪费在锦上添花。
  - 挑选链第 1 步选收益最高的战场；第 2 步默认**不拉**敌方（拉入会白送战力），
    只有拉走对手唯一据守点上的单位时才拉。
  - 战斗响应窗同样会为月之降临交 [迅捷]（`_ai_react_value`）。
  - `DeckAI._diana_move`：彗在手里有月之降临且付得起时，允许冲进
    「月fall 后能赢」的多敌战场；薇古丝站到有敌人的战场加分。
  - 回归：`tests/verify_diana_moonfall.gd` 14/0。起手保留薇古丝 / 苍穹腾蛟，
    不再把 8 费终结者一律换掉。
- **2026-12-04 对无极剑圣实战（种子 1796083371084）**：
  - 换备：上 月之降临×1 + 洞察箴言×2，下 遗弃×3（反制对剑圣铺场收益低）。
    `sideboard_plan` 已按这套写死（`mu=yi` + 皎月传奇 id）。
  - 月之降临优先砸「同一路有 ≥2 名守军」的战斗：T2 黛安娜 3 战力 vs 2+3 守军，
    `-2` 后守军合计 1，直接双杀拿分；T6 在 B 路先叠 月之降临（-2×4）+
    洞察箴言（-5 雷恩加尔）+ 敲诈（-1）+ 月蚀（-4），再以 8 战力全清 4 名守军。
  - 彗：每次移动都触发抽 1 弃 1。进攻前弃**单位**换 +3[S]（T4 弃薇古丝 → 8 战力）；
    弃法术换抽牌；弃装备回符文。不要把彗长期留在基地。
  - **2026-12-04 combo（AI 已学会）**：手里有单位可弃时，驭风而行优先选彗
    （移动 + 活跃 → 弃单位 +3，多张可叠）；彗移动触发的弃牌优先弃单位；
    控潮者换位优先与彗换位（皎月档案）。实现：`_ai_comet_combo_pick` /
    `_ai_comet_swap_pick`；回归 `tests/verify_diana_comet_combo_20261204.gd`。
  - **落点交互**：驭风而行 / 效果移动按「位置」校验落点——点基地或隔壁战场的
    任意一格都等价，不再只认高亮的代表格；对面进攻的响应窗里同样可用。
  - 苍穹腾蛟 [亮出] 彗 → [洞察]1 + 抽 2；咂魂者从废牌堆免费打出苍穹腾蛟，
    是本套的滚资源线。
  - **咂魂者 / 强行复活**：从废牌堆「打出」单位按正常打出规则选落点——基地或
    你控制的战场（增援），不再强制回基地。人类选完单位弹「基地 / 战场 A / B」，
    AI 用铺场启发式自动落。

**沙漠死神（狗头）战术要点（2026-12-03 战报）**：

- 7+ 费单位/装备/主动技能触发传奇：休眠传奇 → 唤醒最多 2 枚符文；
  精灵女王 / 千尾监视者 / 美味仙灵（7 费大单位）是主要 payoff，先把它们打出去。
- 巨神峰之巅：征服后回合结束唤醒 2 枚符文；和传奇回费叠加成滚雪球。
- 前期拉文布鲁姆学生 / 迅捷蟹抢两路，哀哀魄罗/精灵补场；中后期 7 费回合
  传奇回费后继续铺/打，魅惑妖术/敲诈/训练有素/风箱炎息/蔑视/决斗架势控场。
- 两路征服 + 双回费是 8 分的节奏；不要因为 7 费高就全换掉起手（`drop_cost=8`，
  主要 payoff 进 keep_cards）。

**莫德凯撒**：打出/进攻的「弃 1 张 → 摧毁单位或装备」可选效果，启发式 AI
直接结算（不依赖 UI 待决）；弃**价值最低**的手牌，目标按单位战力/装备影响力选
（2026-12-03 战报修复；见 `verify_ai_counter_gear_morde.gd`）。

> **卡组强度口径（2026-12-02，维护者）**：奥恩是强卡组；荒漠屠夫（鳄鱼）是当前最弱。
> 全矩阵胜率把卡组强度和 AI 决策混在一起，判断时先看同卡组镜像/自对弈，别把弱卡组算成模型退步。
> 维护者会自己打对局并发战报，用于决策审计；少量人类对局不会直接进 BC/PPO 训练，
> 先定位规则、特征或老师口径的缺口再决定数据用途。
>
> **2026-12-03 追加**：皎月女神是**极高难度**卡组；BC 档 26.7% 是操作/策略难度，
> 不是卡组弱（PPO v10 全矩阵 64.3%）。已复盘皎月、沙漠死神（狗头）；待螳螂
> 战报。复盘时重点看移动/强化/连招与决策分歧，不按低胜率直接判弱牌。

**刀锋舞者（刀妹）**：T1/T2 迅捷蟹进场抽 1，T2 移空场拿首分；天角牧者 T5 前早出，
大鸟等 7 费；末分必须 Hold；领先 ≥2 且团余量 <2 时不亏本交换；英雄/大鸟不送必输团。
识别先看传奇身份，主牌签名只在认不出时兜底（≥4 张）。

**无极剑圣（易）**：被动「独守 +2」；起手全留、前 3 回合低费铺开、不往已控制
且无敌人的战场堆人、离开独守已控制战场 −6；对法术解场卡组关闭摊薄逻辑。
**2026-12-04 对皎月战报补充：铺场也要遵守独守纪律。** 旧实现只有 `_yi_move`
管「移动」，直接打出单位仍走通用 `_ai_deploy_col`（优先堆战力余量最大的已控制路），
结果大副/迅捷蟹/芭芭拉/沙墟啸匪连续铺到同一路，传奇全程没触发。现在
`DeckAI.deploy_bias` 参与铺场：无敌军的战场若已有 1 名友方 → 强罚（优先留基地/
另一路），没有友方 → 加分开新独守点；有敌军的战场允许增援。`_yi_move` 里
「往 1 名友方且无敌军的战场移动」也改为不可选（−200），避免只是为了堆场而
把 +2 弄没。批量约 50.4%，在噪声内「不劣于通用」；`data/policy/ogs-019-024.json`
（49,089 样本，准确率 73.8%）。

**英雄槽**：不占抽牌/主牌，每侧一次；side 0 用 bundle 英雄，AI 对手优先
`custom.opp_hero_id`；自定义对手无英雄 id 时留空。`plan_action` 已把英雄槽排在
普通出牌之前；2026-12-07 回归 `verify_ai_hero` 覆盖艾瑞莉娅变体（sfd-141-221），
“AI 不主动打艾瑞莉娅”是旧结论。[装配] 是装备区主动技能，要开链/选目标；
刀妹传奇的「被选目标支付 [A] 活跃」会插在装配链上，需先接通链再接
（装配链回归见 `verify_equip_chain` / `verify_ai_equip_timing`）。

**11 套 DeckAI 档案**：irelia/kaisa/sett/leblanc/reksai/yi/nasus/riven/diana/khazix/
renekton；共用「末分纪律 / 领先不亏本交换」，档案只声明
`drop_cost / drop_cards / keep_cards / early / late_card / protect`。
识别不出传奇走通用 AI，不误套档案。

### 11.4 通用经验

- [绝念] 卡整体偏低（侦察飞鹰/黑色玫瑰要员/诚实掮客/破败大鲨炮/戈拉斯克调酒师）：
  触发正常，低胜率来自「单位死亡本身是亏」；适合牺牲/连招素材。
- 解牌胜率天然偏低（清理门户/牺牲/海克斯射线），统计低估其价值。
- 专注训练（focus）与通用训练对手分布不同，胜率不可直接比较。
- Move 的 Top-1 天然偏低（Top-3 很高），不要把 Move Top-1 当模型坏了。
- **单位装备**（规则 149/152：散装机械魄罗）：既是单位也是装备。打出时计入
  `gear_played_this_turn`，并触发「你打出装备」类效果（竞技场勤务小队 / 杰斯）；
  月帷祭坛可让它变为活跃；它自己的「其他装备 ≥3」条件按规则排除自身。
- **印装备的符能颜色**：专注/暴怒/力量/洞察/团结/不和之印的 `[T]` 产**自己领域的 [C]**，
  不是任意色 `[A]`。`CardDB.power_domain` 对每张卡都填了领域，不能直接拿来判断；
  用 `BattleSim.power_domain_for_card`（按卡名「印」）。
- **支付优先序**（2026-12-02 维护者）：印 / 符能池 → 金币 `[A]` → 回收符文。
  符文还要产法力、付异色费用，留到最后；金币只补池抵付后的缺口。
- **AI 拆装备**：`_pick_gear_to_destroy` 按当前影响力评分——优先拆挂在活跃 /
  战场单位上的护手等高价值目标；资源印（专注之印）、金币指示物降权；
  有敌方装备时不拆自己的（除非带 `[绝念]` 收益）。
- **起手装备不要空过**：无单位时允许 AI 铺 ≤2 费装备 / [部署] 装备，等后续单位
  再贴；但阿兹尔这类「传奇 [T] 需要本回合打出武装」的卡组必须留够 [T] 费用，
  刚好用光法力的装备先不打。
- **反制时机**：劳伦特心眼刀 T1/T2 不交；没有友方单位（+[S] 会落空）也不交。
- **可选效果**：启发式 AI 的 `rad_optional_discard_destroy` 等直接结算，
  不依赖 UI 收口；弃牌选 `ai_discard_value` 最低，目标选单位战力/装备影响力最高。
- **编队同时移动 + 独战类触发**：远见面具等「独自进攻/防守」必须等全部单位落位后
  再判定；逐单位移动时第一只不能因为第二只还没到场而被误判成独自
  （`_group_move_suppress_duel` 守卫，回归 `verify_far_sight_solo.gd` case 6）。
- **[眩晕] 只封本回合战斗伤害**（rules_extract 167），不阻止下个唤醒阶段：
  Awaken 照常唤醒，`stunned` 在本回合结束时清除（2026-12-03 发明家战报；
  回归 `verify_stun_awaken.gd`）。

## 12. 常用命令

```bash
GODOT="godot"

# 训练时段
bash tools/train_slot.sh short|day|night|auto

# 训练监控 / 控制（轮询只读日志，CPU <0.5%）
tools\train_monitor_gui.bat        # Windows 双击：置顶悬浮窗（桌面快捷方式同）
bash tools/train_monitor_gui.sh    # Git Bash 启动悬浮窗
bash tools/train_monitor.sh        # 终端面板
bash tools/train_monitor.sh --once
bash tools/train_monitor.sh --json

# 不打开窗口时的命令行控制
.venv/Scripts/python.exe tools/train_ctl.py status
.venv/Scripts/python.exe tools/train_ctl.py start --mode auto --format normal
.venv/Scripts/python.exe tools/train_ctl.py start-bc --epochs 20
.venv/Scripts/python.exe tools/train_ctl.py pause|resume|stop

# 纯模拟 / 8 路
"$GODOT" --headless --path . --script res://tools/bench_games.gd -- --games=100
node tools/bench_8way.js

# 自对弈（不落盘）
"$GODOT" --headless --path . --script res://tools/selfplay.gd -- \
  --a=虚空之女 --b=腕豪 --games=200 --seed=950000 --no-disk=1

# 卡牌统计
node tools/run_card_stats.js --games=1000 --workers=8 [--focus=虚空之女]

# 固定锚点 A/B（BC）
node tools/eval_policy.js --cand=bc --base=normal --games=200 --workers=10

# PPO 周期锚点 + best-checkpoint
ANCHOR_EVERY=5 ANCHOR_GAMES=60 MAX_SECONDS=28800 WAVES=80 \
  INIT=data/ppo/ppo_20261122.pt OUT=data/ppo/ppo_p0.pt \
  bash tools/run_ppo_campaign.sh

# 单 checkpoint 锚点
bash tools/ppo_anchor_eval.sh data/ppo/ppo_p0_best.pt 60 882000 8801 p0best
```

BC/PPO 完整命令见 §7 / §8；观测/吞吐基准见 `tools/bench_decision.gd`。

## 13. 回归测试

| 测试 | 覆盖 |
|---|---|
| `verify_decision_interface.gd` | 观测/选项/克隆分叉（22 条） |
| `verify_obs_v3.gd` | v3 放逐区/已揭示手牌/迅捷蟹待命/快照（20 条） |
| `verify_pending_interface.gd` | P0 待决 + BC_PENDING 游戏内接管（93 条当前基线） |
| `verify_policy_decisions.gd` | 策略侧新决策点：排序/伤害/中娅/待命费用/歌姬/支付/待命发动 + 钩子拒答自动兜底 + `policy_pay_plan`（27 条） |
| `verify_bcpolicy.gd` | GDScript 前向 vs torch |
| `verify_ai_tier_learned.gd` | 难度表、learned 推演、权重缺失回落 |
| `verify_deck_model_registry.gd` | 主牌签名/异画归一化/训练成果归属（23 条） |
| `verify_ai_deck_gate.gd` | 开始页按对手卡组签名门控（9 条） |
| `diag_ai_drawer.gd` | 难度抽屉、档位回填 |
| `verify_deck_ai.gd` | 卡组策略、对局识别、换备 |
| `sim_deck_ai_smoke.gd` | 全 AI 自动对局正常结束 |

> 2026-12-03 起测试分层：默认核心集见 `tests/core.txt`（43 项）；未列入的历史回归
> 已归档到 `tests/legacy/`。单个测试用 `tools/run_tests.sh <name>` 自动查找。

```bash
tools/run_tests.sh                 # 核心集
tools/run_tests.sh verify_bcpolicy # 单个
tools/run_tests.sh legacy          # 归档回归
"$GODOT" --headless --path . --script res://tests/legacy/verify_ai_tier_learned.gd
```

## 14. 已知边界与风险

- 动作头定长 32 槽；超过 32 个合法动作会截断，需监控/必要时扩 64。
- `clone/fork` 只支持稳定决策点；带待决/链的中间态不入快照。
- 观测仍不含未展示的对手手牌、牌库顺序（schema 2 只加了卡面身份特征，没加隐藏信息）；
  信念模型（对对手手牌的分布推断）留到 schema 3。
- schema 2 生效后，schema 1 权重（`hand=288`）会被 `BCPolicy` 拒载并回落启发式；
  重训窗口内 BC/PPO 档等于「启发式 + 可用性降级」，属预期。
- BC Top-1 是复刻老师，不是强度；必须过固定锚点 A/B。
- 自对弈裁定局记 `adjudicated`，训练时可降权或单独统计。
- `history` 走 `sim.bc_history`（由 `plan_action()` 写）；人类点击出牌不走，
  人机对局 AI 的 history 会缺人类那几步；无头自对弈/锚点不受影响。
- 策略已接管开局调度、主阶段、响应窗、全部选目标、move_dest、units_multi、
  predict、弃多张、可选费用、看顶、回响/重播、EffectFlow；2026-11-25 起还包括
  触发排序、战斗伤害分配、中娅选保、待命费用、歌姬减费、手动支付方案、待命发动。
  这些只在 `external_pending_sides` 列出的策略侧生效，人类/启发式路径不变。
- `BC_PENDING=1` 才在游戏内接管调度/待决；2026-11-25 起 BC/PPO 档也会接管
  支付方案/触发排序/伤害分配/中娅等新决策点，钩子拒答时自动兜底。标准 PPO
  现役已是 743 维 v3 十卡组。
- `--pending=0` 只接管主阶段：不再设置 `external_pending_sides`，否则支付方案
  等新待决挂起后没人收口，整局会空转到 guard 上限（2026-11-25 修复）。
- PPO actor 的动作经 `ai_guard_*` 改写时会发 AMEND 帧同步实际下标；若守卫改出的
  动作不在原选项集（极少见）则计 `amend_miss` 并保留原记录。
- `ppo_server.py` 的 `--init` 不存在默认报错；确需随机初始化加 `--allow-random-init`。
- 卡组签名只覆盖**主牌**；sideboard/符文/战场/英雄不参与，换这些不会掉档。
- 对手池只有 PFSP-lite，没有完整 Elo/联赛；长周期仍需固定锚点兜底。
- 策略侧响应窗的「是否发动 [待命]」是空选项待决：策略钩子拒答后必须用
  `had_window` 回落到启发式翻牌 / 让过，不能重开窗口；否则 `_ai_tick` 每拍
  「开窗→返回」无限空转，表现为「等待 AI 响应…」卡死（2026-12-02 精灵提灯战报，
  回归 `verify_policy_decisions.gd`）。
- `_ai_tick` 先收 `pending_payment` 再收 `pending_counter`：响应窗里的反应牌也可能
  挂支付方案；两窗同时存在时若先走响应窗，payment 永远没人收，同样会卡在
  「等待 AI 响应…」（2026-12-02）。

## 15. 历史与归档（已删除独立文件）

- 43 维 `PolicyScorer` / `train_policy.js` / CF·DAgger 旧路线已停止；人类样本保留。
- `AI_TRAINING_PLAN_v3_20261118.md`：v3 长周期方案，已停止。
- `AI_SIMULATION_TRAINING_20261116_19.md`：旧打分器/CF·DAgger 实验记录，已并入本文经验。
- `HANDOFF_BC_AI_20261120.md`：BC→PPO 交接，内容已并入本文。
- `archive/ai_docs_20261121/`：合并前旧 AI 文档，已删除；关键结论在本文。
- 训练报告保留在 `reports/`：`ppo_std_20261123.md`、`obs_v3_20261124.md`、
  `bc_efficiency_20261123.md`、`ppo_20261122_4h.md`、`ppo_8h_20261122.md`、
  `live_policy_refresh_20261121.md`、`ppo_v7_long_20261128.md`、`ppo_v8_20261129.md`、
  `ppo_v9_20261129.md`、`ppo_v10_full_matrix_20261201.md`。
- 旧训练数据/checkpoint 已归档到 `.\_trash_20261202\`（2026-12-02），
  保留可恢复；确认不再需要后可整目录删除释放约 24G。

## 16. 人类对局决策采集

- `BattleSim.record_human_action()` 在人类对局中记录「实际动作 + 候选」到
  `user://human_decisions/<传奇id>.jsonl`；只影响数据，不改对局逻辑。
- 旧模仿训练路线已停止；需要并入时按 §6 schema 转换，不与自对弈数据混口径。