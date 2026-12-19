# 安卓适配与构建

> 应用名：**基米战场**；包名：`com.jimi.battlefield`。
> 目标：横屏、ARM64、Android 7.0+（minSdk 24），中高端机稳 60fps。
> 相关代码：`scripts/DisplayFit.gd`、`scripts/PlatformMobile.gd`、
> `scripts/BattleSave.gd`、`tools/gen_mobile_art.gd`、`tools/build_android.sh`。

## 1. 环境

| 项 | 值 |
|---|---|
| Godot | `godot/..._console.exe` |
| Android SDK | `$ANDROID_HOME`（android-34/36、build-tools 34/36） |
| JDK | `C:/Program Files/Java/jdk-17` |
| 模板 | `%APPDATA%/Godot/export_templates/4.7.2.stable/` |
| 签名 | 调试用 Godot 自带 debug.keystore；Release 需自签名 keystore |

不需要 NDK：导出预设使用预编译 Android 模板（`use_gradle_build=false`）。

## 1.1 应用图标

源图：`assets/_sources/icon_source.png`（2048×2048 圆形猫；`assets/` 不入库，仅本机保留）。
重新生成：

```bash
godot --headless --path . --script res://tools/gen_app_icon.gd
```

产物（`icons/` 目录、随仓库提交）：

| 文件 | 用途 |
|---|---|
| `icons/icon.png` | 项目/窗口图标、Windows 导出图标、商店 512 图 |
| `icons/icon_192.png` | Android 传统 launcher 图标（Android 7） |
| `icons/icon_foreground_432.png` | Android 自适应前景（圆形内容缩进 66% 安全区，四角透明） |
| `icons/icon_background_432.png` | Android 自适应背景（取圆形奶油底色） |

`export_presets.cfg` 的 Android 预设已配置 `main_192x192` / `adaptive_foreground_432x432` /
`adaptive_background_432x432`；`project.godot` 的 `config/icon` 指向 `res://icons/icon.png`。
回归：`tests/verify_app_icon.gd`。

## 1.2 背景主题

生图背景放在 `assets/ui/themes/backgrounds/`（`assets/` 不入库，本机保留）：
`bg_bamboo.png`、`bg_paper.png`、`bg_cat_window.png`。
主题表在 `scripts/AppState.gd` 的 `BG_THEMES`，开始页与战斗页共用；
每个生图主题可用 `scrim` 单独设置压暗强度（默认 0.46，「暖窗 · 橘猫」为 0.30）。

玩家也可以在设置抽屉「个性化」页自行导入背景图与奥义演出照片：文件会复制到
`user://custom/`（`custom_bg.*` / `custom_cine.*`），路径存 `settings.cfg`
（`display/custom_bg_path` / `display/custom_cine_path`）。运行时图片不走 Godot
导入管线，用 `Image.load_from_file` 解码；「恢复默认」会删掉副本并回退内置。
奥义图旁的「试播」在设置页按正式演出的时序预览一遍（做旧滤镜 + 字幕），
不进入对局，点击任意处或约 2.2 秒后关闭。回归：`tests/verify_custom_images.gd`。

## 2. 构建

```bash
# Debug APK（最快；构建脚本会自动补生成移动端高清图）
bash tools/build_android.sh

# 产物
build/jimi-battlefield-debug.apk
```

Release（自签名）：

```bash
# 一次性生成 keystore（密码自己定；不要提交到仓库）
keytool -genkeypair -v -keystore build/jimi-release.keystore \
  -alias jimi -keyalg RSA -keysize 2048 -validity 10000 \
  -storepass <PASSWORD> -keypass <PASSWORD> \
  -dname "CN=Jimi Battlefield, O=Jimi"

JIMI_KEYSTORE="build/jimi-release.keystore" \
JIMI_KEYSTORE_USER="jimi" \
JIMI_KEYSTORE_PASSWORD="<PASSWORD>" \
bash tools/build_android.sh
```

构建脚本会在 Release 构建期间临时把 keystore 写进 `export_presets.cfg`，
结束自动还原；`build/`、`*.keystore` 已在 `.gitignore`。

> **远程更新必须用同一把 keystore**，且 `version/code` 每次递增；详见
> [UPDATE.md](UPDATE.md)。构建脚本会把 `version/code` 同步进
> `scripts/AppVersion.gd`，供游戏内更新检查器比较。

安装到手机：

```bash
adb install -r build/jimi-battlefield-debug.apk
```

## 3. 移动端高清图

`assets/cards/images` 有 1.6GB 原图，但带 `.gdignore`，**不进 Godot 导入/导出**。
安卓包内只靠 `proto/thumbs` 的 150×210 缩略图会糊，所以构建前生成一套 WebP：

```bash
godot --headless --path . --script res://tools/gen_mobile_art.gd
# 可选：--limit=20 先试生成
```

- 输出：`assets/mobile/cards/<id>.bin`（内容是 WebP 字节，`.bin` 不被 Godot 导入）。
- 源图支持 png / webp / jpg；RiftAtlas 补的异画/签名版是 webp，也会正常生成。
- 卡图最长边 512；横向战场图宽 1024；质量 0.82。
- 运行时 `CardDB.mobile_art()` / `BattleScreen._bf_tex()` 优先读磁盘原图，
  读不到时回退到随包 `.bin`（`Image.load_webp_from_buffer`）。
- Android 导出预设显式包含：`assets/mobile/cards/*.bin`、`assets/audio/music/*`
  （全部 BGM）、`data/seed_decks.json`、`data/seed_settings.cfg`、
  `data/policy/*.json`、`data/policy_bc/model.json`、`data/policy_bc/model_ppo.json`；
  `tests/tools/docs/reports/data/bc/data/ppo/_raw/_backup` 与未使用的模型变体在
  `exclude_filter` 里。
- 全量约 60–100MB；生成一次即可，已存在的文件会跳过。

> 干净克隆没有 `assets/` 原图时，需要先同步素材再生成；否则安卓端只能看缩略图。

## 4. 内置卡组与 AI 权重

- **卡组**：`data/seed_decks.json` 是构建机 `user://decks.json` 的快照
  （当前 14 套卡组：10 套导入 + 4 套标准）。首次启动会复制到 `user://decks.json`；
  已有存档的升级安装会做**一次性合并**：同名卡组保留用户版本，只补缺失的内置卡组。
  标记文件：`user://decks_seed_20261124.done`（删除它可在下次启动重新合并）。
- **用户设置**：`data/seed_settings.cfg` 是构建机 `user://settings.cfg` 的快照；
  首次安装（没有 `user://settings.cfg`）时作为默认主题 / AI 档位 / 音乐偏好的来源，
  玩家第一次改设置后才写入 `user://settings.cfg`。
- **AI 权重**：标准档 `model_bc_std.json` / `model_ppo_std.json`（专家 v13），
  狂野档 `model.json` / `model_ppo.json`，强化档夜训
  `model_bc_std_night_20261203.json`（三套）随包内置；玩家档位直接加载这些文件。
  `data/policy/*.json`（学习型离线基线）也随包，但不在玩家难度列表。
  训练 checkpoint（`data/ppo_std/`）、重复/备份权重和 `_trash_*` 不进包。
- 重新训练后要更新 APK：把新权重覆盖到对应路径，再跑 `bash tools/build_android.sh`。
  卡组/设置更新同理：重新复制 `user://decks.json` / `user://settings.cfg` 到
  `data/seed_decks.json` / `data/seed_settings.cfg`；卡组还要提高 `SEED_MARKER` 版本，
  否则已装旧包的用户不会合并新增卡组。

## 5. 安卓行为

- 横屏锁定：`project.godot` `display/window/handheld/orientation=4`（sensor landscape）。
- 沉浸全屏：导出预设 `screen/immersive_mode=true`；开始页手机端强制 `WINDOW_MODE_FULLSCREEN`。
- 安全区：`DisplayFit.safe_rect_canvas()` 用 `DisplayServer.get_display_safe_area()`
  把 1920×1080 舞台居中到安全区；背景仍铺满整窗。
- 字体：`UISkin.load_ui_fonts()` 用 `SystemFont`（Noto Sans CJK / 雅黑 / sans-serif），
  不再依赖 `C:/Windows/Fonts`；有内置 `assets/ui/fonts/NotoSansSC-*.ttf` 时优先。
- 触摸：Godot 默认 `emulate_mouse_from_touch`；拖拽阈值手机提高到 20px。
- 返回键：对局中弹「确定放弃本局？」；确认后保留存档回主界面；主界面退出应用。
- 战斗结算：人类参与且本次会摧毁单位时，先显示「战斗结算预览」（双方战力/伤害/
  受影响单位），点「确认结算」后才分配伤害；触摸端不会在没看清前直接掉单位。
- 战报导出/分享：所有平台都不再复制文件路径，而是复制**内容**。Markdown 按约
  6000 字符分段，导出后自动复制第 1 段并弹出「上一段 / 复制本段 / 下一段」，
  逐段粘贴到微信 / 备忘录即可；复盘 JSON 仍留在应用内「载入复盘」。
  对局页和**战报回放页**都有「导出战报」，行为一致（回放页导出的是原始复盘）；
  首页「战报回放」抽屉选中一份后，底部「分享战报」会直接进回放并自动弹出分段分享。
  回归：`tests/verify_report_segments.gd` 6/0、`tests/verify_replay_export.gd` 9/0。
- 切后台/失焦：暂停音频、自动存档；恢复后继续。
- 常亮：对局中 `screen_set_keep_on(true)`。
- 震动：出牌成功 20ms（需 `VIBRATE` 权限）。
- 编队移动（PC / 手机通用）：选中己方单位后，右栏出现「编队」；进入后点己方单位增减
  （顶部中央「＋」圈 → 金色序号），「全选同处」一次选上同位置其它未行动单位，
  点高亮的共同落点一起移动。桌面仍保留 Shift/Ctrl+点击的旧入口。
  相关回归：`tests/verify_squad_move.gd`。

## 6. 自动存档

- 路径：`user://save/current.json`；原子写 `.tmp → rename`。
- 内容：复盘快照（`capture_snapshot`）+ bundle/setup/seed/rng_state。
- 时机：每回合开始、切后台、返回键确认前。
- 恢复：开始页出现「继续对局」；`BattleScreen._boot_from_save()` 重建对局。
- 对局结束/开新局会删除存档；版本不匹配时丢弃。

## 7. 待命区（PC 与手机统一）

- 两块战场外侧各一条 48px 的「待命区」，拖动/选中带 `[待命]` 的牌时高亮。
- 拖拽：拖到待命区松手 → 支付 [A] 面朝下布置；拖非待命牌 → 提示并回手。
- 点击：第一次点选，第二次点非待命区正常打出，点待命区则待命。
- 长按自己的待命牌：查看牌面；本回合盖下的牌显示「撤回」，返还费用并回手；
  上回合盖下的牌不能撤回。
- 右键待命已完全移除。

## 8. 已知限制

- 手机字号/按钮已放大；卡面尺寸暂未整体放大，极小屏上卡面文字仍偏小，
  长按卡牌可看 512px 大图。
- 编队移动已支持触屏（「编队」按钮 + 点选增减 + 全选同处），不再依赖 Shift/Ctrl。
- 非卡牌控件的 hover tooltip 在触屏上不可达；卡牌/单位用长按预览替代。
- `assets/cards/images` 与 `assets/mobile/cards` 都在 `.gitignore` 的 `assets/` 下，
  需要本地生成；发布构建机要准备原图。
- Release keystore 未入库；换机器构建需重新配置。
- APK 体积：全量高清图 + 模板 + 缩略图当前约 **377MB（Release）/ 378MB（Debug）**
  （2026-12-07，v1.0，v13 权重；已删除 4.1MB 的新版奥义图 v2）。更早的 0.9 包
  约 398MB，主因是 `_trash_20261203` 漏了 `.gdignore` 被一起打进包；现在
  `_trash_*` 已在导出过滤里排除。侧载可用；上架商店需再做分包/压缩。
- 本地测试用的 release keystore 只用于侧载验证，正式分发前请换成自己的密钥并妥善保管。
- 未在真机上验证：返回键/切后台/被杀恢复/60fps/刘海避让需要 ARM64 手机实测；
  桌面 `-- --force-mobile` 只能模拟字号与安全区，不能替代真机。