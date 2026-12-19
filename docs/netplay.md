# 联机对战（局域网 ENet / 公网 WebSocket）

> 状态：可用。房主权威 + 快照回推，不依赖确定性同步；含联机备牌与客机断线重连。
> 专用服务器支持**单进程多桌**（默认 4 桌 / 8 座，可配 1–16 桌）。
> 传输层两条路并存：`enet`（默认，面对面 / 同一 WiFi）与 `ws`（跨公网 / 专用服务器），
> 上层 RPC、意图与快照逻辑完全共用。

## 为什么这么设计

`BattleSim` 里有 RNG、`_far_sight_bf`、几十个 `pending_*` 隐式状态。
如果让两端各跑一遍逻辑（确定性重放），任何一处不一致都会导致状态分叉，
而分叉在卡牌游戏里基本等于死局。

所以走**单一真相源**：

```
房主：唯一一份真实 BattleSim（唯一真相源）
  ↑ 意图（play_card / end_turn / resolve_target …）
  ↓ 全量快照 capture_snapshot()
客机：sim 只是「显示壳」，本地不结算
```

局域网延迟个位数毫秒，一步步同步完全无感；断线重连也天然支持（补一份快照即可）。

## 玩家怎么用

1. 双方连同一个 WiFi。
2. 一方进开始页 → 「联机对战」→「创建房间」，对话框会显示一个 **6 位房间号**。
3. 另一方 → 「联机对战」→ 输入房间号 →「加入房间」（不用填 IP）。
4. 房主选好卡组点「进入对战」；客机也点「进入对战」（客机不选卡组，由房主决定）。
5. 房主完成战前准备后，客机自动收到开局数据并进入对局；等房主时客机会看到全屏大号提示。

房间号靠局域网 UDP 广播找房主：房主在 `28766` 端口听探测包，客机按房号广播，
房主回自己的 IP + 对局端口后客机再走 ENet 连接。找不到（不同 WiFi / 防火墙拦广播）时，
输入框仍接受房主 IP 直连。

## 传输：ENet（局域网）/ WebSocket（公网）

| 传输 | 启动 | 适用 |
|---|---|---|
| `enet`（默认） | `start_host(port)` / `start_client(ip, port)` | 面对面、同一 WiFi；UDP、房号广播 |
| `ws` | `start_host(port, "", "ws")` / `start_client(url, port, "ws")` | 跨公网、专用服务器；TCP，无需 NAT 穿透 |

- `start_client` 在 `ws` 模式下接受 `host`、`host:port` 或完整 `ws://host:port` / `wss://host:port`。
- WebSocket 单包缓冲默认只有 64KB，而开局 bundle 是 MB 级；`NetMatch._ws_tune()` 已把
  收发缓冲上限提到 16MB（只抬上限，不预分配）。
- `ws` 模式不启用 UDP 房号广播（广播过不了公网）；线上找房由大厅服务或直接填服务器地址解决。
- 既有局域网玩法不变：不传第三个参数时永远是 `enet`。

## 专用服务器（本机当服务器）

`scripts/TableManager.gd` 在一个进程里托管 N 个 `MatchServer.gd`（一桌一份 BattleSim）；
桌面控制台与无头入口共用这一套：

| 入口 | 启动 | 场景 |
|---|---|---|
| 桌面控制台 | 双击 `tools/start_server.bat` / 桌面快捷方式 | 打开「基米战场 · 专用服务器」窗口 |
| 无头 | `tools/start_server_headless.bat` 或 `Godot --headless --script res://tools/dedicated_server.gd` | 只有控制台日志，适合 Linux / 远程机 |

服务器本机跑 **N 桌**（默认 4 桌，每桌 2 人 = 8 个座位），每桌一份独立 `BattleSim`；
所有桌共用一个 WebSocket 端口 `28770`。桌数可在控制台启动前改，或无头环境用
`SERVER_TABLES=8` 指定（1–16）。

### 服务器控制台 UI

桌面入口会启动 `scenes/ServerConsole.tscn`：

- **顶部**：运行状态（● 运行中 / ● 已停止）、桌数、监听端口、启动/停止、复制地址。
  停止后可改桌数 / 端口再启动；启动失败会写进日志。
- **桌签**：`桌 1 · 1/2 等待`、`桌 2 · 3:2 对局`……点一下切换当前查看/操作的桌；
  已开局的桌显示对局比分，结束显示终局比分。
- **对局中枢**：当前桌的两个座位（连接 / 准备 / 卡组 / 传奇 / 英雄 / peer id）、
  比分、回合、局数、seed、阶段。
- **控制台按钮**：对当前桌「强制开始」「立即重赛」「取消准备」「清空此桌」。
  「清空此桌」会让桌上客户端回开始页并重新开放该桌，用于卡死/占位。
- **日志**：所有桌的日志带 `[桌 N]` 前缀，实时滚动；可清空、一键打开 `user://reports`。
- **地址**：显示 `ws://127.0.0.1:<port>` 与局域网地址，按钮复制（所有桌共用）。

### 落座 / 准备 / 开局

1. 玩家在开始页选好卡组 / 传奇 / 英雄 / 符文 / 战场，输入 `ws://服务器:28770`
   加入，点「进入对战」。
2. 服务器自动落座：优先填 **还开放** 的桌（未开局），每桌先 side 0、再 side 1；
   一桌两人都准备并开局后，这张桌不再接受新玩家。
3. 进入对局场景后先看到**准备大厅**：标题显示「桌 N」，并显示双方卡组 / 准备状态。
4. 双方各点「我已准备」→ 服务器自动建局并推送开局数据；任何一方取消准备都会回到等待。
5. 未选卡组 / 空卡组 = 该侧使用卡池预构筑。
6. 断线重连：客户端会带原桌号请求落座，服务器优先把原座位还回来（即使该桌已开局）；
   原桌被别人坐满时，会退到其他开放桌。
7. 所有桌都满 / 已开局 → 客户端收到「服务器已满」提示并返回开始页，不再无限重连。
8. 无头测试客户端（`DisplayFit.is_headless()`）自动准备，兼容原有双进程探针。

服务器控制台可以在双方都进入对局场景后「强制开始」跳过准备；连接顺序决定坐次：
先到 side 0，后到 side 1。

### 重赛

- 终局结算页点「再来一局」= **投票重赛**：只表示本侧同意，按钮变成「等待对手同意…」；
  对手也点后服务器才重开。
- 双方同意后服务器保留座位与卡组，广播 `rematch_starting`；客户端自动重开对局场景
  并重新进入准备流程（服务器在重赛时把「场景就绪」直接视为准备，不需要再点一次）。
- 控制台「立即重赛」可不等投票直接强制重开；「取消双方准备」可把大厅退回等待。
- 重赛会换新 seed，不继承上一局比分/战报；上一局战报在终局时已经自动落盘。

### 战报导出

- **终局自动落盘**：服务器在 `sim.winner != -1` 时自动生成
  `user://reports/server_t<桌号>_<时间>.json` + `.md`，控制台打印 Markdown 的绝对路径。
- **对局中随时导出**：任一客户端在对局菜单点「导出战报」→ `request_report()` →
  服务器生成后压缩回传 → 客户端按原有逻辑落盘并打开分享面板。
- JSON 与客户端本地导出的复盘同格式，开始页「战报回放」可直接载入。
- 服务器逐帧记录稳定决策点（同 BattleScreen 的 `_record_replay_snapshot` 口径），
  不记录响应窗中间态。

### 与局域网房主模式的关系

两条路并存，不是替换：

| | 局域网「创建房间」 | 专用服务器 |
|---|---|---|
| 权威端 | 房主的游戏进程 | 服务器进程（桌面控制台 / 无头） |
| 传输 | `enet`（UDP，默认） | `ws`（TCP） |
| 找房 | 6 位房号 + UDP 广播 | 直接填 `ws://` 地址 |
| 玩家 | 房主 + 1 客机 | 每桌 2 个客户端，side 由服务器分配 |
| 桌数 | 1 | 默认 4，可配 1–16（单进程） |
| 落座 | 房主决定 | 自动填开放桌；重连按原桌号回座 |
| 开局 | 房主点「进入对战」直接开 | 双方在大厅点「我已准备」后自动开 |
| 重赛 | 房主本地重开 | 双方投票 / 控制台强制，保留座位与卡组 |
| 掉线 | 房主掉线即终局 | 任一玩家可重连；服务器不倒局就还在 |

两者共用 `NetRules.gd` 的白名单 / 归属校验，以及同一套「意图 → 权威执行 → 快照回推」协议。

## 代码位置

| 文件 | 作用 |
|---|---|
| `scripts/NetMatch.gd` | 传输层：ENet/WebSocket 建房/加入/专用服务器、意图与快照 RPC |
| `scripts/NetRules.gd` | 意图白名单 + side 归属校验（房主与专用服务器共用） |
| `scripts/TableManager.gd` | 多桌管理器：一个进程托管 N 个 MatchServer，维护桌位开放/关闭、聚合状态与日志 |
| `scripts/MatchServer.gd` | 单桌权威对局：大厅准备/重赛、收双方卡组、建 sim、收意图、发牌/调度收口、推快照、导战报 |
| `scripts/MatchReport.gd` | 服务器战报：复盘 JSON + Markdown（与客户端导出同格式） |
| `scripts/ServerConsole.gd` / `scenes/ServerConsole.tscn` | 桌面服务器控制台（座位 / 准备 / 重赛 / 日志 / 地址） |
| `tools/dedicated_server.gd` | 无头服务器入口（打印地址与端口说明） |
| `tools/start_server.bat` | 桌面控制台启动器（桌面快捷方式指向它） |
| `tools/start_server_headless.bat` | 无头启动器（远程 / 无显示器机器） |
| `project.godot` | 注册 autoload `NetMatch` |
| `scripts/StartScreen.gd` | 联机入口：创建房间 / 输入房号或 `ws://` 地址加入 / 进入对战 |
| `scripts/BattleScreen.gd` | 网络接线（见下方清单） |

### BattleScreen 里的接线点

- `_view_side()` / `_human_turn()`：联机时视角与操作权按 `NetMatch.my_side` 固定。
- `_net_intent(method, args)`：客机侧拦截，转成意图发房主，本地不执行。
- `_net_or_call(method, args)`：客机发意图 / 本机直接 `sim.callv`，支付回调与多步待决复用。
- `_net_or_resolve_target(_index)`：选目标/选候选的联机包装。
- `_net_on_intent()`：房主侧执行客机意图 → `_net_after_intent()`（清选择态 / render / 换手 / 回推）。
- `_net_mark_dirty()` / `_net_flush_state()`：`sim.changed` 触发，一帧合并后回推快照。
- `_net_build_shell()` / `_net_on_state()`：客机建显示壳 + 收快照恢复。
- `_finish_mulligan()` / `_net_finish_mulligan_if_ready()`：双方各自调度，房主收口。
  房主本地确认后必须立刻 `_net_push_now()`；客机按「自己这侧是否已确认」弹调度窗，
  不能再按 `mulligan_actor()` 的 0→1 顺序排队（否则客机永远等不到窗口）。
- `_net_show_wait_layer()`：客机等房主时的全屏大号提示（z=300，压过棋盘与结算窗）；
  备牌提交、调度确认、断线重连都会显示。
- `_refresh_damage_panel()` / `_damage_pick/auto/confirm`：战斗伤害分配按 `pending_damage.side`
  分流；联机客机看到自己那侧并走 `choose_damage_target` / `auto_damage_assign` /
  `confirm_damage_assign` 意图，房主看不到客机的面板。纯自对弈在真正的 BattleScreen 里
  `damage_assign_hotseat=true` 才启用；无头纯自对弈模拟默认仍自动分配。
- `_net_sb_submit()` / `_net_sb_finish()` / `_net_sb_maybe_deal()`：联机备牌握手（见下）。
- `_net_update_retry_ui()` / `_net_do_retry()`：客机断线重连条（自动 + 手动）。
- `_export_report()` / `_net_on_report_requested()` / `_net_on_report_received()`：
  战报导出。房主直接生成；客机经 `NetMatch.request_report()` 请求，房主把
  JSON + Markdown GZIP 压缩后回传，客机解压落盘。
- `_toggle_ai_takeover()` / `_apply_ai_takeover()`：任意一侧 AI 接管 / 收回。
  客机发 `set_ai_takeover` 意图由房主改权威 sim；客机侧被 AI 接管后其操作意图被拒。

客机的玩家操作全部走意图（`NET_INTENT_WHITELIST`）：

- 出牌：`play_card` / `play_hero` / `play_spell`；移动 `__move` / `move_group`。
- 能力：`activate_gear` / `activate_legend` / `activate_unit` / `empower_unit` /
  `empower_gear` / `begin_equip` / `resolve_equip(_dynamic)_pay` / `use_black_market` /
  `open_anvil_choice` / `resolve_fizz_pay` / `resolve_exhaust_pay`。
- 响应窗：[待命] `ambush_set` / `ambush_flip` / `ambush_withdraw`；`cast_counter` /
  `decline_counter`；反应循环 `cycle_react(_hero)`。
- 待决选择：弃牌、选目标、看顶（`resolve_peek` / `resolve_predict` / `confirm_reveal` /
  `abandon_peek` / `forecast_play`）、额外费用 / 回响 / 废牌重播 / 刀锋 / 腕豪 / 中亚、
  编队多选、多段伤害收尾等。
- 支付偏好：`set_manual_pay`（客机在支付页点选的符文 / 法力 / 金币先落到房主 sim，
  紧随其后的动作按它结算）。

房主侧 `_net_intent_side_ok()` 会校验 side=1 与单位/装备归属；联机时不再自动收决
对面侧的选目标 / 弃牌 / 看顶（`not _net_active()`），客机只做显示壳，不跑链看门狗。

## 备牌调整（联机）

双方**各换自己那一侧**：房主换 side 0，客机换 side 1（读房主推来的 opp_deck / opp_sideboard）。

- 两侧都跳过 → 直接进调度。
- 客机锁定 → 把最终主牌列表作为 `set_side_deck` 意图发给房主，房主替换 side 1 的牌库。
- 客机跳过 → 发 `__sb_skip`，只通知「我这侧处理完」，不动牌。
- **房主只有收到两侧的完成信号才会发牌**（`_net_sb_maybe_deal`），避免「对方还没换完就开始抽牌」。
- 若客机还没连上就先锁定，房主直接按当前牌库开局；客机中途加入会收到快照直接开打。

## 断线重连

- 客机侧 `_process` 每帧检查连接；断开时顶部出现「连接已断开 · N 秒后自动重连」条，
  3 秒自动重试一次，也可以点「立即重连」。重试次数无上限，房主进程还在就能接回来。
- 重连成功后客机回一次 `send_ready()`，房主 `peer_joined` 时补发开局数据 + 最新快照。
- 房主在对方离线期间照常可以继续操作；客机接回来后靠快照追平。
- **快照必须带瞬态状态**：`capture_snapshot(true)` / `restore_snapshot(st, true)`
  （见 `BattleSim.NET_LIVE_KEYS`）。普通快照为战报回放服务，刻意剔除
  `pending_*` / `spell_chain`；联机若用普通快照，重连后客机看不到响应窗/对决，
  双方会互相等对方「该你了」而卡死。

## 权限

- 房主模式：客机只能操作 `side 1`；专用服务器：每个 peer 由服务器分配 side 0/1。
- 归属校验统一走 `NetRules.side_ok(sim, side, method, args)`（带 side 参数的意图、
  end_turn 当前行动方、单位/装备 uid 归属）。
- 意图走白名单 `NetRules.INTENT_WHITELIST`，白名单外的调用直接拒绝。

## 已知限制

| 项 | 说明 |
|---|---|
| 隐蔽信息 | 快照含**双方手牌**，房主模式与专用服务器都一样。面对面 / 朋友局可接受；公开对战前必须按视角裁剪。 |
| 互联网联机 | 已有专用服务器（`ws`）。服务器机器仍需公网可达：路由器 TCP 28770 转发 + 防火墙放行；暂无公网大厅/房间号分配，加入方直接填 `ws://` 地址。 |
| 房间号 | 局域网靠 UDP 广播（28766）；专用服务器没有 UDP 广播，加入方直接填 `ws://` 地址。 |
| 专用服务器 v3 | 单进程托管 N 桌（默认 4，可选 1–16）；每桌 2 人，共 2N 个座位。双方卡组在进对局时提交，开局后不能改；AI 接管未启用；重赛复用双方卡组。 |
| 桌号选择 | 玩家不能手选桌号：服务器按「先填开放桌」自动落座；重连按原桌号回座。 |
| Android | 导出预设必须勾 `INTERNET` 权限，否则联网被系统直接拦。 |
| 房主掉线 | 房主进程没了就没救（单一真相源在房主手里）。客机重连只对「客机掉线」有效。 |
| 伤害分配 | 交互式分配已覆盖 AI / 纯自对弈 / 联机：两侧都可按 side 0→1 依次选目标顺序，动作走意图。 |

## 参考的开源实现

改服务器大厅 / 重赛时对照过的项目（只借鉴流程，不引入依赖）：

- [`tngklp/godot-multiplayer-lobby-system`](https://github.com/tngklp/godot-multiplayer-lobby-system)：
  服务器权威的 ready 列表、`all_ready` 才允许开始、断线清理座位、房主迁移。
- [`CodingQuests/godot-multiplayer-starter`](https://github.com/CodingQuests/godot-multiplayer-starter)：
  ready 状态只在 LOBBY 阶段生效；回合结束 → `ENDED` → 延迟回大厅 → 清空 ready 再来一局。
- [Nakama Console](https://heroiclabs.com/docs/nakama/getting-started/console/)：
  控制台按「状态 / 玩家与对局 / 日志」分区，日志常驻侧栏，适合运维一眼扫完。

本项目的差异：卡牌对局只有两个座位，不需要大厅列表 / kick / ban；重赛保留座位与卡组，
只换 seed 重建 `BattleSim`，避免两张卡组重新提交。

## 测试

双进程闭环（两个终端各跑一个，或下面这条一次起两个）：

```bash
GODOT="godot"
"$GODOT" --headless --path . --script res://tests/net_match_host.gd &
sleep 1
"$GODOT" --headless --path . --script res://tests/net_match_client.gd
```

WebSocket 通道用同一组探针，只加环境变量（`NET_TRANSPORT=ws`）：

```bash
NET_TRANSPORT=ws "$GODOT" --headless --path . --script res://tests/net_match_host.gd &
sleep 1
NET_TRANSPORT=ws "$GODOT" --headless --path . --script res://tests/net_match_client.gd
```

期望两端同时出现：

- `phase=MAIN`
- `TURN` / `rng` / `H0` / `H1` / `DECK0` / `DECK1` **完全一致**

专用服务器 + 双客户端闭环（服务器常驻，跑完手动杀）：

```bash
"$GODOT" --headless --path . --script res://tools/dedicated_server.gd &
sleep 8
NET_PORT=28770 NET_TRANSPORT=ws "$GODOT" --headless --path . --script res://tests/net_match_client.gd &
sleep 2
NET_PORT=28770 NET_TRANSPORT=ws "$GODOT" --headless --path . --script res://tests/net_match_client.gd
```

多桌落座探针（2 桌，4 个客户端；两端分别应出现 `table=1` / `table=2`）：

```bash
SERVER_TABLES=2 "$GODOT" --headless --path . --script res://tools/dedicated_server.gd &
sleep 6
for i in 1 2 3 4; do
  NET_PORT=28770 "$GODOT" --headless --path . --script res://tests/net_table_probe.gd &
  sleep 0.4
done
```

期望 4 个探针输出 `TABLE_PROBE table=1 side=0/1` 与 `TABLE_PROBE table=2 side=0/1`。
落座策略单测：`verify_table_routing.gd`（7 项：开放/关闭桌、补位、重连回原桌、满员拒绝）。

期望服务器日志出现 `玩家 1 入场` / `玩家 2 入场` / `双方调度完成 · 进入 MAIN`，
两个客户端 `TURN` / `rng` / `H0` / `H1` / `DECK0` / `DECK1` 完全一致。

双方自选卡组 + 战报专项（给两个客户端各配一套不同传奇的卡组）：

```bash
NET_DECK=a NET_PORT=28770 NET_TRANSPORT=ws "$GODOT" --headless --path . \
  --script res://tests/net_match_client.gd
NET_DECK=b NET_PORT=28770 NET_TRANSPORT=ws "$GODOT" --headless --path . \
  --script res://tests/net_match_client.gd
```

期望服务器日志出现两套不同卡组（`测试卡组 A` / `测试卡组 B`）与
`战报已导出：.../user_data/.../reports/server_t*_*.md`；随后跑：

```bash
"$GODOT" --headless --path . --script res://tests/verify_server_report.gd
```

期望 `REPORT ... snapshots=N pass=10 fails=0`（战报能被开始页「载入复盘」路径重建并跳到最后一帧）。

这组探针同时验证了：开局数据传输、调度确认往返、快照恢复、越权拦截。

备牌 + 重连专项（客机会在进 MAIN 后故意断线一次）：

```bash
"$GODOT" --headless --path . --script res://tests/net_sideboard_host.gd &
sleep 2
"$GODOT" --headless --path . --script res://tests/net_sideboard_client.gd
```

期望看到：

- 房主 `S0 has_swapped_in=true has_swapped_out=false`（换备真的改到了牌库）
- 客机 `locked` 后房主 `net_sb_done=[true, true]` 才发牌
- 客机 `reconnected · connected=true`，且重连后 `side` 追平房主（房主在它离线期间过了回合）
- 快照瞬态：`verify_net_snapshot_live.gd` 15/15
- 房号找房：`verify_net_room_join.gd` 8/8（本机回环；错误房号必须超时）
- 客机调度窗 / 结算窗 / 不替客机自动收决：`verify_net_mulligan_ui.gd` 14/14
- 服务器大厅状态机（准备门控 / 强制开始 / 双方投票重赛 / 重赛复用卡组 / 两张桌互不串台）：
  `verify_server_lobby.gd`（25/25，进程内假 NetMatch 驱动，不用起端口）
- 多桌落座策略：`verify_table_routing.gd`（7/7：补位 / 开放桌 / 重连回原桌 / 满员拒绝）
- 房主意图执行端：`verify_net_intents_host.gd` 9/9（法术意图 / 手动支付偏好 / 越权拒绝）
- 客机法术真实往返：`net_spell_host.gd` + `net_spell_client.gd`（客户机点法术 → 房主手牌/废牌堆变化 → 客机快照追平）
- 战斗伤害分配：`verify_net_damage_ui.gd` 16/16（纯自对弈两侧依次问、联机客机看得到 / 房主看不到、客机点目标只发意图）
- AI 接管：`verify_ai_takeover.gd` 19/19（side 0 交给 AI 能自动行动、视角切 side 1、联机意图）
- 联机战报导出：`net_report_host.gd` + `net_report_client.gd`（客机请求 → 房主 110KB JSON / 2KB MD 压缩回传 → 客机落盘）

## 踩过的坑（改代码时别踩回去）

1. **`Node.multiplayer` 在节点不在树内时是 null** —— 统一用 `_mp()`（`get_tree().get_multiplayer()`）。
2. **房主不能用 `rpc_id(1)` 推数据** —— server 的 unique id 恒为 1，那是「发给自己」，
   Godot 会报 `RPC on yourself is not allowed`。必须遍历 `get_peers()` 逐个 `rpc_id(pid)`。
3. **不要在 BattleScreen 里直接写 `NetMatch.xxx`** —— autoload 的全局名在
   `godot --script` 模式下不进编译期作用域，会让所有 load `Battle.tscn` 的测试编译失败。
   用 `_netm_ref()` 走 `/root/NetMatch` 运行时取。
4. **测试脚本里不要再 `new` 一个 NetMatch** —— autoload 已实例化，重名会被改名成 `@Node@N`，
   你的操作全打在那个孤岛节点上，游戏里的单例毫无反应。
