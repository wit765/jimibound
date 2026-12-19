# APK 远程更新

> 结论：**可以通知并引导更新，但不能静默自更新**。Android 侧载（non-Play）应用
> 必须由用户在系统安装器里确认；应用能做的是检查新版本、打开下载页、提示覆盖安装。
> 想要完全自动更新，只能走 Google Play / 设备管理员（MDM）/ root，普通发 APK 做不到。

## 现在游戏里有什么

`scripts/UpdateChecker.gd`（autoload）在启动约 2.5 秒后：

1. 读取 `project.godot` 的 `application/config/update_manifest_url`；
2. GET 一个 `update.json`；
3. 比较 `version_code` 与本机 `scripts/AppVersion.gd` 的 `CODE`；
4. 有新版本时弹出「发现新版本」：
   - **立即下载**：用系统浏览器打开 `apk_url`；
   - **稍后**：本次启动不再提示；
   - 强制更新（`force=true` 或 `min_version_code` 高于本机）时没有「稍后」。

用户下载 APK 后点安装包覆盖安装。APK 必须满足：

- 用**同一把** release keystore 签名（本项目：`build/jimi-release.keystore`）；
- 新包的 `version/code` **严格大于**旧包；
- 包名不变（`com.jimi.battlefield`）。

否则 Android 会报「应用未安装 / 签名不一致 / 版本降级」。

## 一次性配置

1. 准备一个 HTTPS 静态地址，能放两个文件：
   - `jimi-battlefield.apk`
   - `update.json`
2. 在 `project.godot` 里填清单地址：
   ```ini
   [application]
   config/update_manifest_url="https://你的域名/jimi/update.json"
   ```
   留空 = 关闭更新检查。测试时也可以：
   ```bash
   Godot --path . -- --update-url=http://127.0.0.1:28999/update.json
   ```
   或把地址写进 `user://update_manifest_url.txt`。
3. **重新打包并手动分发一次**这个带更新检查的 APK。旧版本（没有 UpdateChecker）
   无法自己收到更新，必须先手动装一次。第一次带检查器的包建议直接把
   `version/code` 提到 9（或更高），否则可能和已装的 8 版本发生覆盖/降级问题。

## 发版流程

1. 改版本号（`export_presets.cfg`）：
   ```ini
   version/code=9
   version/name="0.9"
   ```
   `tools/build_android.sh` 会在导出前把这两个值写进 `scripts/AppVersion.gd`，
   导出后还原，所以 APK 里的检查器读到的就是 9 / 0.9。
2. 构建 Release APK：
   ```bash
   tools/build_android.sh
   # 需要 build/jimi-release.keystore 与 build/.keystore_pass，或环境变量
   ```
3. 生成清单：
   ```bash
   APK_URL="https://你的域名/jimi/jimi-battlefield.apk" \
   UPDATE_NOTES="新增：多桌服务器；修复：联机重连。" \
   tools/make_update_manifest.sh
   ```
   输出 `build/update.json`，含 `version_code`、`apk_url`、`sha256`、`notes`。
4. 把 APK 与 `update.json` 上传到同一个 HTTPS 地址，覆盖旧文件。
   客户端下次启动就会提示更新。

### update.json 示例

```json
{
  "version_code": 9,
  "version_name": "0.9",
  "min_version_code": 8,
  "apk_url": "https://你的域名/jimi/jimi-battlefield.apk",
  "sha256": "...",
  "size": 394000000,
  "notes": "新增：多桌服务器；修复：联机重连。",
  "force": false
}
```

- `version_code`：必须大于旧包（Android 用它判断升级）。
- `min_version_code`：低于它的客户端强制更新（没有「稍后」）。
- `force`：`true` = 强制；适合协议不兼容的大版本。
- `sha256`：目前只作校验参考；真正的安装门禁是 Android 的签名校验。

## 托管选择

| 方式 | 优点 | 注意 |
|---|---|---|
| GitHub Releases | 免费、HTTPS、稳定；`releases/latest/download/...` 固定链接 | 国内访问可能慢；仓库需公开（或使用 token 直链） |
| Gitee 发行版 / 对象存储 | 国内速度好 | 大文件可能有容量/费用；直链要确认是 HTTPS |
| 阿里云 OSS / 腾讯 COS / Cloudflare R2 | 稳定、可加 CDN、HTTPS | 需要对象存储配置；APK 约 400MB |
| 自己的服务器 + Caddy/nginx | 完全可控 | 需要域名 + 证书；Android 9+ 默认禁止明文 HTTP，建议 HTTPS |

GitHub Releases 示例（公开仓库）：

1. 新建 Release，tag 例如 `v0.9`；
2. 上传 `jimi-battlefield.apk` 和 `update.json` 两个资产；
3. 清单填：
   ```json
   "apk_url": "https://github.com/<用户>/<仓库>/releases/latest/download/jimi-battlefield.apk"
   ```
4. `project.godot` 填：
   ```ini
   config/update_manifest_url="https://github.com/<用户>/<仓库>/releases/latest/download/update.json"
   ```
   `latest/download` 会随最新 Release 自动变，不需要每次改游戏配置。

不建议用网盘分享页做 `apk_url`：多数需要登录/验证码，`OS.shell_open` 打开后
不一定能直接下载到 APK。

## 服务端强制版本（可选，尚未实装）

如果客户端/服务端协议会变，建议在 `NetMatch` 的 hello 里带上 `version_code`，
服务器低于最低版本直接拒绝并提示更新。当前 `UpdateChecker` 只做客户端提示；
对局协议变更前，仍需在服务器侧加版本门禁。

## 常见问题

- **点了立即下载没反应**：地址不是 http(s)，或系统没有浏览器；用「复制下载链接」。
- **下载后安装失败**：
  - 新旧签名不一致 → 用同一把 keystore 重新打；
  - 版本号没升 → 改 `version/code`；
  - 浏览器没有「安装未知应用」权限 → 在系统设置里给浏览器放行。
- **能不能只更新游戏资源/脚本，不重装 APK？**
  可以走 Godot 的外部 PCK，但 Android 上仍要处理加载时机、签名与完整性，
  且不能改 Android 清单/权限。对完整游戏更新，重新发 APK 更稳。
- **有没有真正静默更新？**
  普通侧载 APK 没有。Google Play 分发的应用由 Play 自动更新；企业设备可用
  Device Owner / MDM 静默安装；root 设备可自行实现。朋友之间发 APK 只能走确认安装。