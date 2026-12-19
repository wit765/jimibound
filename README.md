# jimibound（基米战场）

Godot 4 实现的 **Riftbound（符文战场）非官方对战模拟器 + AI 对战研究**。
包含完整的卡牌规则引擎、构筑/对战/回放界面、启发式与学习型 AI（BC / PPO）、
以及用于训练与评估的离线工具。

> ## ⚠️ 官方素材版权声明（请先阅读）
>
> 本项目是**非官方粉丝项目**，与 Riot Games、闪魂（Shining Soul）无任何关联，
> 也未获得其授权或认可。**仓库内的卡牌卡图、卡背、符能图标、计分环、奖杯、
> 胜利图等 UI 素材，以及卡牌名称 / 卡牌文本 / 规则文本，全部来自 Riot
> 《符文战场 / Riftbound》《英雄联盟》的官方内容，版权归 Riot Games / 闪魂等
> 原权利人所有，不是本项目的原创作品，也不适用 MIT 许可。** 保留它们仅为
> 非商业的学习研究与技术交流；若权利人提出要求，维护者会立即移除相关内容。
> 仓库**不包含任何官方或商业音乐音频**（如 Legends Never Die、RISE、GODS 等）。
> 详见 [`NOTICE.md`](NOTICE.md)。

## 特性

- **完整规则引擎**：1v1、传奇/英雄槽、12 张符文、符能与法力池、结算链与反制、
  战斗/移动/占领/得分（8 分制）、全卡池效果（`scripts/BattleSim.gd` 及拆分模块）。
- **可玩的图形界面**：开始页构筑/卡组编辑、对战桌面、选牌/选目标/手动支付、
  战报回放与复盘分析、设置（主题/音乐/特效开关）——`scenes/Start.tscn`、`scenes/Battle.tscn`。
- **多种 AI 档位**：启发式、行为克隆（BC）与 PPO 策略（纯 GDScript 推理，
  权重随仓库提供），支持座位锚点评估、自对弈与离线训练脚本（见 [`docs/AI.md`](docs/AI.md)）。
  **AI 训练文件随仓库提供**：`tools/` 下训练 / 评估 / 导出脚本（`train_bc.py`、`train_belief.py`、
  `ppo_server.py`、`train_ctl.py` 等）、`data/bc/` 下 BC 检查点 `.pt` / 指标 / 启动脚本 / 对账样本、
  `data/belief/` 下信念头权重与训练脚本。15GB 的对局数据分片（`data/bc/std17_*` 等）因体积
  原因不随 git 仓库分发，可用训练脚本自行生成。
- **联网对战**：大厅与服务器权威同步（见 [`docs/netplay.md`](docs/netplay.md)）。
- **可复现测试**：`tests/` 下 80+ 个无头回归脚本（规则/效果/AI/回放/界面）。
- **程序化音效**：无外部音效文件，全部由 `scripts/AudioDirector.gd` 合成。

## 版权素材说明（重要）

| 内容 | 仓库内状态 | 版权 / 说明 |
|---|---|---|
| 卡牌插画（`assets/cards/images/`） | ✅ 包含 | **Riot / 闪魂官方卡图**，版权归原权利人，非 MIT |
| 卡牌缩略图（`proto/thumbs/`） | ✅ 包含 | 由官方卡图生成，版权归原权利人，非 MIT |
| 安卓随包卡图（`assets/mobile/cards/`） | ✅ 包含 | 由官方卡图生成，版权归原权利人，非 MIT |
| 官方 UI 素材（卡背、符能图标、计分环、奖杯、胜利图等） | ✅ 包含 | **官方素材 / 官方素材衍生**，版权归 Riot / 闪魂，非 MIT |
| 卡牌数据（`data/cards.json` 等：卡名、数值、效果文本） | ✅ 包含 | **官方内容**，版权归原权利人，非 MIT |
| 项目自制界面 / 背景 / 特效（程序或 AI 生成） | ✅ 包含 | 本项目自制，MIT |
| 音乐音频（Legends Never Die / RISE / GODS 等） | ❌ **不包含** | 已全部移除；请自行准备有授权的音乐 |

> 如果权利人认为上述官方素材不宜出现在本仓库，请通过 Issue 联系，维护者会及时移除。

缺图时游戏仍可运行：`scripts/CardDB.gd` 在找不到卡图时会生成带领域配色与卡型徽记的
程序化占位卡面。内置 BGM 目录为空时游戏保持静音，不会报错；可把有授权的音频放到
`assets/audio/music/`（`menu.*` / `battle.*` / `theme.*`），或在游戏设置里导入本地音乐。

## 快速开始

环境：**Godot 4.7.x（GL Compatibility）**。本项目在 Godot 4.7.2 上开发与验证。

```bash
# 1) 首次导入资源（生成 .import 缓存）
godot --headless --import --path .

# 2) 运行游戏（有窗口）
godot --path .

# 3) 运行核心回归（无头；GODOT 指向你的 Godot 可执行文件）
GODOT=/path/to/godot bash tools/run_tests.sh
```

> 界面字体使用系统字体回退（Noto Sans CJK / Microsoft YaHei 等）。
> Linux 桌面若中文显示为方块，请安装 `fonts-noto-cjk`。

## 目录概览

```
scripts/           规则引擎、AI、UI、回放、网络
scenes/            Start.tscn / Battle.tscn / ServerConsole.tscn
data/              卡牌数据、卡池、内置卡组、AI 权重
data/bc/           AI 训练检查点 / 指标 / 启动脚本 / 训练样本
data/belief/       信念头训练权重与脚本
assets/ui/         界面素材（含官方卡背/符能图标等，版权归 Riot）
assets/cards/      官方卡牌插画（版权归 Riot / 闪魂，.gdignore 不导入）
proto/thumbs/      卡牌缩略图（由官方卡图生成）
assets/mobile/     安卓随包卡图（由官方卡图生成）
tests/             无头回归测试（core.txt 为核心集）
tools/             评估 / 训练 / 数据与素材生成脚本
docs/              开发文档（入口：docs/README.md）
addons/godot_ai/   第三方 Godot 编辑器插件（MIT，见其 LICENSE）
```

## 文档

- [`docs/README.md`](docs/README.md) —— 文档索引
- [`docs/AI.md`](docs/AI.md) —— AI 档位、观测契约、训练与评估流程
- [`docs/MOBILE.md`](docs/MOBILE.md) —— 安卓构建与触控
- [`docs/replay.md`](docs/replay.md) —— 战报格式与回放
- [`docs/MUSIC.md`](docs/MUSIC.md) —— 音乐接入与授权
- [`CHANGELOG.md`](CHANGELOG.md) —— 版本更新记录

## 许可

- 本项目原创代码、自制/生成的界面背景与特效：**MIT License**（见 [`LICENSE`](LICENSE)）。
- 第三方组件 `addons/godot_ai`：MIT（见 `addons/godot_ai/LICENSE`）。
- **不包括在 MIT 许可内**：官方卡图、卡背、符能图标等 UI 素材，以及卡牌名称、规则/效果
  文本等官方内容——版权归 Riot Games / 闪魂等原权利人所有，仅用于非商业学习研究；
  详见 [`NOTICE.md`](NOTICE.md)。
