# 本地环境与数据链接（ENV SETUP）

最后更新：2026-12-09

本文说明本机/新机器的仓库外部依赖怎么接回来：训练数据盘、Godot、缺失的 `assets/`。
目标是**仓库只装代码/小数据，体积大的训练产物与素材留在本机盘上**，命令与代码路径不变。

> 原则：训练分片、BC/PPO checkpoint、素材、构建产物都**不入库**。
> 换机器时重跑链接脚本即可，不要把大文件 `git add` 进来。

## 1. 数据目录与链接

训练产物统一放 **`./work\`**（默认；可用 `DATA_ROOT` 改）。仓库里在
`data/` 下建目录链接（Windows junction 或 Git Bash symlink），所以代码里继续写
`data/policy_bc/...`。

| 仓库路径 | 物理位置（默认） | 内容 | 是否入库 |
| --- | --- | --- | --- |
| `data/policy_bc/` | `./work\policy_bc\` | 线上推理权重 | 只 `model.json` 等少量 |
| `data/policy/` | `./work\policy\` | 策略中间产物 | 少量 JSON |
| `data/ppo_std/` | `./work\ppo_std\` | PPO 训练档 | ❌ |
| `data/ppo/` | `./work\ppo\` | 旧 PPO 档 | ❌ |
| `data/bc/` | `./work\bc\` | BC 分片/checkpoint | ❌ |
| `data/cf/`、`data/selfplay*` | `./work\...` | 自我对弈原始轨迹 | ❌ |

`%APPDATA%\Godot\app_userdata\jimibound\human_decisions` 也可以用 junction 指到
`./work\human_decisions\`，但不属于仓库，本文不代管。

### 1.1 重建 `data/policy_bc`（cmd / mklink /J）

Windows 推荐 **目录 junction**（不需要管理员权限）。先删旧链接（**只删链接，不要删目标内容**）：

```bat
:: 如果 data\policy_bc 是旧 junction/symlink
rmdir data\policy_bc

:: 建链接
mklink /J data\policy_bc ./work\policy_bc
```

注意：

- `rmdir` 删的是 junction 本身，不会删 `F:` 上的文件；`del` / `rmdir /S` 用错会伤数据。
- 如果 `data\policy_bc` 是 git 检出的**真实目录**（worktree 常见），先确认本地没有要保留的
  改动，再移走或让脚本 `FORCE=1` 移到 `_trash_env_*`。

### 1.2 Git Bash（ln -s）

```bash
# 仅当 data/policy_bc 是链接或空目录时先移除
rm -f data/policy_bc
ln -s ./work/policy_bc data/policy_bc
```

Git Bash 的 `ln -s` 在未开启开发者模式/无权限时可能退化成复制；优先用上面的
`mklink /J`。需要原生 symlink 时设置 `MSYS=winsymlinks:nativestrict`。

### 1.3 一键脚本（推荐）

`tools/setup_data_symlinks.sh` 幂等重建 `policy_bc / policy / ppo_std / bc / ppo`：

```bash
bash tools/setup_data_symlinks.sh                 # 默认 ./work
DATA_ROOT=/d/jimibound-data bash tools/setup_data_symlinks.sh
bash tools/setup_data_symlinks.sh policy_bc       # 只修一个
DRY_RUN=1 bash tools/setup_data_symlinks.sh       # 先看会做什么
FORCE=1 bash tools/setup_data_symlinks.sh         # 真实目录先移到 _trash_env_*
```

行为：

- 链接已指向正确源 → 跳过；
- 链接指向别处 → 只删链接、重建；
- 目标是**非空真实目录** → 默认拒绝（保护本地数据）；`FORCE=1` 时移到
  `_trash_env_<时间戳>/data/`（可恢复），再建链接；
- Windows 自动用 `cmd /c mklink /J`，其他平台用 `ln -s`。

## 2. 哪些目录被 gitignore（不要入库）

摘自 `.gitignore`，改动前先确认：

```
data/bc/            data/ppo/          data/ppo_std/
data/cf/            data/selfplay*/    data/_*/          data/_*.json
data/policy_bc/model_dg.json
data/policy_bc/model_gpu.json
data/policy_bc/model_narrow.json
data/policy_bc/model_ppo*.json      # 例外：!data/policy_bc/model_ppo.json
assets/             proto/             backup_en/
.venv/              build/             _trash_*/
.claude/worktrees/  # 本地 worktree，永不入库
```

- `data/policy_bc/` 只保留线上推理权重；候选/对照权重（`model_ppo_std*`、`model_gpu` 等）
  放 F: 盘，不要 `git add -f`。
- 如果链接目标里出现 `git status` 看不到但体积暴涨，先查是不是 `git add -A` 穿过了 junction。
- 训练产物统一写 `./work\`，再在 `data/` 建链接；不要写回 C:/E:。

## 3. Godot

| 项 | 值 |
| --- | --- |
| Godot | `godot` |
| 工程路径 | `.`（主工作区；不要用 worktree 跑全量） |

脚本一般支持 `GODOT` 环境变量覆盖：

```bash
GODOT="godot" \
  bash tools/run_tests.sh
bash tools/run_effect_tests.sh
```

无头跑单测时 `--path` 指向**主工作区**：`godot --headless --path . --script res://tests/...`。

## 4. `assets/` 缺失时（junction 做法）

`assets/` 被 gitignore，新 clone/worktree 里通常没有素材。不要把素材复制进仓库，
用 junction 指到本机素材目录：

```bat
:: data\assets 若已被创建为空目录，先删空目录
rmdir assets
mklink /J assets ./work/assets
```

```bash
# Git Bash 等价做法
rm -rf assets          # 仅限空目录/链接；不要在有素材时执行
ln -s /d/jimibound-assets/assets assets
```

- `proto/`、`backup_en/` 同理；`.godot/` 是导入缓存，可让 Godot 重新生成，或从旧工程 junction 过来。
- 素材目录不要在仓库内；`assets/` 已经在 `.gitignore`，确认 `git status` 不出现素材文件。

## 5. 校验

```bash
ls -ld data/policy_bc && readlink data/policy_bc   # 应指向 ./work/policy_bc
node tools/op_vocabulary_stats.js                  # 词表统计（只读）
node tools/audit_effect_ops.js                     # OPS-NO-HANDLER 应为 0
bash tools/run_tests.sh                            # 静态/规则回归
```

## 6. worktree 注意

- `.claude/worktrees/` 已加入 `.gitignore`，worktree 只用于隔离改动，不提交。
- 在 worktree 里 `git add -A` **不要**把主区的 `.claude/worktrees` 带进来；不要在主区未提交时
  从 worktree 操作主区。
- worktree 检出 `data/policy_bc` 等已跟踪文件时会变成真实目录；重跑
  `tools/setup_data_symlinks.sh` 可改回链接（非空目录需 `FORCE=1`，会先移到 `_trash_env_*`）。
- Godot 全量/打包请在**主工作区**跑，避免 worktree 缺 `assets`/`.godot` 或占用双份空间。