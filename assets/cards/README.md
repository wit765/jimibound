# 卡牌图片目录（官方素材）

本目录随仓库包含 **Riot Games / 闪魂的官方卡牌插画**（版权归原权利人所有，
不是本项目的 MIT 许可内容，详见仓库根目录 `NOTICE.md`）：

- `assets/cards/images/<card_id>.png` —— 744×1039 竖版大图（含部分 WebP）
- `proto/thumbs/<card_id>.jpg` —— 150×210 缩略图
- `assets/mobile/cards/<card_id>.bin` —— 安卓随包卡图（WebP）

本目录带 `.gdignore`，不会进入 Godot 导入管线，由 `scripts/CardDB.gd` 运行时读取。
若本地删除了卡图，游戏会自动回退到程序化占位卡面（带领域配色与卡型徽记）。
如权利人要求，维护者会移除这些官方素材。
