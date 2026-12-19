# NOTICE / 版权与来源声明

## 非官方声明

本项目是一个**非官方、非商业的粉丝研究与学习项目**，与 Riot Games、闪魂
（Shining Soul）及其关联公司没有任何关联，未获其授权、赞助或认可。
《英雄联盟》《符文战场 / Riftbound》及其卡牌名称、卡牌文本、规则、标志、美术等
知识产权归 Riot Games 等原权利人所有。

## 随仓库保留的官方内容（不属于 MIT 许可）

以下内容**全部为 Riot Games / 闪魂的官方内容或其衍生内容**，并非本项目原创，
版权归原权利人所有；保留在此仅为非商业的学习研究与技术交流：

1. **官方卡牌插画**：`assets/cards/images/`（PNG/WebP）、`proto/thumbs/`（缩略图）、
   `assets/mobile/cards/`（安卓随包卡图）。
2. **官方 / 官方衍生 UI 素材**：`assets/ui/cardbacks/`（LoL 卡背）、
   `assets/ui/runes/`（符文/符能图标）、`assets/ui/points_rail/score_ring.png`、
   `assets/ui/icons/trophy_victory.png`、`assets/ui/fx/victory_photo_v1.jpg`、
   `assets/ui/riftatlas/board-lines/` 等。
3. **卡牌数据**：`data/cards.json`、`data/godot_game_data*.json`、`data/card_names.json`
   等文件中的卡名、费用、数值与效果文本整理自公开卡牌图鉴。
4. **AI 权重**（`data/policy_bc/*.json`、`data/belief/*`）由本项目训练脚本自对弈 /
   行为克隆得到，以 MIT 协议提供；其训练过程涉及对官方卡牌数据的使用。

若权利人认为上述内容不宜出现在本仓库，请通过 Issue 联系，维护者会立即移除相关内容。

## 本项目原创内容

- 规则引擎、界面、AI 训练/评估等**代码**以 MIT 协议提供（见 `LICENSE`）。
- 自制的界面背景、材质、图标、特效等（由脚本程序化生成或 AI 生成且非官方衍生的部分）
  以 MIT 协议提供。
- 第三方组件 `addons/godot_ai/` 为 MIT 许可的第三方 Godot 编辑器插件，许可证见
  `addons/godot_ai/LICENSE`。

## 不随仓库分发的内容

- **所有音乐音频**（`assets/audio/music/` 下为空）：原开发环境的商业曲目
  Legends Never Die、RISE、GODS 等已全部移除，请自行准备有合法授权的音乐。
- 官方规则书、FAQ 原文、APK 提取资料、社区战报分析与个人开发笔记。

## 免责

本项目按“现状”提供，不附带任何明示或暗示的担保。使用者应自行确保其对官方素材与
卡牌数据的使用符合当地法律及权利人条款。
