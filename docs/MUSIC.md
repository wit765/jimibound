# 音乐接入与素材来源

> 本文只讲 BGM：怎么放进项目、怎么在游戏内导入、去哪找可商用的曲子。
> 音效仍由 `AudioDirector` 程序化合成，见 `docs/AUDIO_SYSTEM.md`。
> 代码：`scripts/MusicDirector.gd`；设置 UI 在开始页「设置 → 音乐」。

## 1. 内置 BGM

把有授权的文件放到：

```
assets/audio/music/menu.ogg     # 开始页 / 设置 / 卡组
assets/audio/music/battle.ogg   # 对局 / 战报回放
```

也支持 `.mp3` / `.wav`；没有 `menu/battle` 分类时可用单曲 `theme.*` 兜底。
推荐 OGG Vorbis 96–128kbps，Godot 导入面板里把 **Loop 打开**；`MusicDirector`
运行时也会强制循环。没有文件时静音，不会报错。

**曲目切换**：目录里的每一首音频（文件名即曲名，如 `extra.mp3`）都会出现在
开始页「设置 → 音乐」，分**大厅曲目**与**战斗曲目**两行，各自独立保存：

- 「默认」= 大厅放 `menu`、战斗放 `battle`（缺失时 `theme` 兜底）；
- 两行可各选一首（例如大厅 `menu`、战斗 `gods`）；
- 大厅点选立即切换；战斗曲目点「试听」可先听，进入对局自动生效；
- 选择分别存在 `settings.cfg [audio] music_track_menu` / `music_track_battle`，
  文件被删时自动退回该场景默认曲；
- 玩家导入的自定义音乐仍然优先（两场景共用），点内置曲目会自动切回内置。

新曲丢进目录后跑一次导入再打包：`godot --headless --import --path .`
（没导入也能运行，`MusicDirector` 会直接按文件读，但导出包里需要导入产物）。

`assets/` 在 `.gitignore` 里：构建机需要有这些文件，干净克隆不会自动带音乐。

## 2. 游戏内导入玩家音乐

开始页 → 设置 → **音乐 → 导入音乐**：

- 选 `.ogg` / `.mp3` / `.wav`；
- `MusicDirector` 复制到 `user://music/custom.<ext>`；
- 写入 `settings.cfg`（`[audio] music_mode=custom`），之后大厅/战斗都用这首；
  想要两场景不同曲目，请用内置曲目的两行分别选择；
- 「恢复内置」切回 `assets/audio/music/`；
- 开关、音量（0–100%）也在同一块设置里，自动保存。

> 安卓如果文件选择器返回的路径读不到，可把音频放到应用的 `user://music/`
> 目录（或先用文件管理器拷到手机，再用支持 SAF 的文件选择器导入）。

## 3. 去哪找曲子

优先选**明确允许游戏商用/分发**的来源。不要从网易云、QQ音乐、YouTube
直接下载音频；即使站点写“免费”，也要看单曲页的 license。

| 类型 | 平台 | 注意 |
|---|---|---|
| 免费/可商用 | Pixabay Music | 多数免署名，逐首看条款 |
| 免费/可商用 | Uppbeat | 免费档通常要信用码，付费档免署名 |
| 免费/可商用 | YouTube Audio Library | 看每首是否标注“需署名” |
| 免费/可商用 | Incompetech（Kevin MacLeod） | CC BY，必须署名 |
| 免费/可商用 | Bensound | 免费档需署名，商用建议买授权 |
| 免费/可商用 | OpenGameArt | CC0/CC BY 游戏音乐，逐首看 |
| 免费/可商用 | itch.io 游戏音乐包 | 按 asset pack 的 license |
| 免费音效 | freesound.org | CC0/CC BY，环境音/音效 |
| 中文站点 | 淘声网 Tosound / 爱给网 / 耳聆网 | 确认“商用/游戏分发”授权 |
| 付费订阅 | Epidemic Sound / Artlist / Soundstripe | 注意订阅到期后的分发条款 |
| 付费单曲 | AudioJungle / Pond5 / PremiumBeat | 单曲买断，适合只买 1–2 首 |

选曲建议：60–120 秒可无缝循环的 ambient / orchestral / tavern / tension；
避免人声和明显旋律，防止循环听腻。

## 4. 授权检查清单

- [ ] 允许商业使用（游戏内分发，不只是个人视频）
- [ ] 允许修改/剪辑/循环
- [ ] 允许随游戏一起分发，而不是只能在线播放
- [ ] 是否需要署名；需要的话写进 Credits
- [ ] 是否允许 YouTube/Content ID 白名单（预告片用）
- [ ] 授权期限/地区/平台限制

## 5. Credits 模板

```markdown
| 用途 | 曲名 | 作者 | 来源 | License |
|---|---|---|---|---|
| 菜单 | ... | ... | ... | CC BY 4.0 |
| 战斗 | ... | ... | ... | ... |
```

建议把这份表放在 `docs/MUSIC.md` 或游戏内「制作人员」页，随包保留来源链接。

## 6. 构建

- 内置曲：放到 `assets/audio/music/`（先 `godot --headless --import` 生成导入产物）后正常 `bash tools/build_android.sh`；
- 玩家导入：不需要重新构建，文件在 `user://music/`，设置持久化；
- 换曲后建议清一下手机上的 `user://music/` 或在设置里「恢复内置」，避免旧自定义曲优先。

> 开源仓库不附带任何内置音频文件；曲目请自行准备并确认授权，
> Credits 表可按上方模板补充到本文件。
