# 缺口复查（2026-11-25）

一次通读全工程后的复查结果。分三部分：**这轮改掉的**、**改完仍然有的**、**还没人管的**。

> 说明：本轮环境里没有 Godot 可执行文件，改动用 GDScript 解析器（gdtoolkit `gdparse`）
> 逐文件验证过语法，探针脚本已写好但**没有真机跑过**。合入前请按文末命令复跑。

---

## 一、这轮改掉的

### 1. 读档后柜子里的东西全没了（数据丢失，P1）

**现象**：玩家把杏仁水放进柜子/抽屉/掀盖箱，存档再读档，柜子变成空壳，
放进去的东西凭空消失，柜子还标成"已搜过"。

**根因**：`scripts/core/save_game.gd` 的 `_uid_state_to_json()` 把每条记录
一律写成 uid 字符串：

```gdscript
for uid in inner.keys():
    arr.append(str(uid))     # 值整个丢了
```

而 `Game.chunk_fixtures_used` 里存柜子的记录是 `{used: bool, items: Array}`
（见 `chunk_streamer._on_fixture_stored`），`items` 才是柜内清单。
写档时值被丢掉，读回来只有 `true`，
`chunk_streamer._add_props()` 走的是"老存档 = 只搜过 = 空柜子"那条分支 → 货没了。

**修法**：存档条目支持两种形态——字符串（只表示"处理过"）与字典
`{uid, used, items}`（带柜内清单）。读档两种都认，老存档照常读。

**影响层**：L0 / L1 / L7 / L9 / L10 / L11（分块层里挂了 uid 的容器）。

### 2. 联机后加入的客户端拿不到"已捡 / 已搜"清单（P1）

**现象**：主机先把 L0 的补给捡了、柜子搜过了，新人进来照样看见地上那些东西，
捡一遍等于凭空多出来。

**根因**：`net.gd::_hello()` 只回发世界信息与花名册，
`Game.chunk_loot_taken` / `Game.chunk_fixtures_used` 两张表从没离开过主机。

**修法**：

- 主机把两张表打包进 `_world_info` 的 `extra`（`loot_state`）。
  uid 是 44 位整数，走 RPC 时转成字符串键，免得当成浮点丢精度。
- 客户端在 `connect_ok.emit()` **之前**并进本地状态——建层时生成器
  查的就是这张表，晚了就白建。
- 手工层里随机刷的掉落（以及玩家丢的）不在表里，客户端建好层之后
  主动向主机要一份（`_want_live_loot`），主机按层回发。

### 3. 同一个 uid 被发给好几件掉落物（P2）

**现象**：`level_place.spawn_pickup()` 发号的方式是"扫一遍层里的子节点，
把没编号的都补上同一个号"。场上只要还有一件没编号的东西
（比如闹钟掉出来的那瓶），两件就共用一个 uid。

**后果**：联机校验 `net._loot_in_reach()` 按 uid 找节点，可能找错对象
（合法拾取被判"不在拾取范围内"，或者反过来）；存档把没捡的记成捡过了。

**修法**：`Pickups.spawn()` 本来就支持传 uid，直接发给这一件即可。
客户端的 `client_spawn_loot()` 同样改掉。

### 4. 切出点不同步：客户端留着主机已经没有的出口（P2）

**现象**：`_tear_despawn` 是空实现，客户端的切出点寿命又是自己重掷的，
两边能差出三十秒。玩家会走进一个主机那边早就消失的出口，
客户端本地切了层，从此跟其他玩家不在一层。

**修法**：

- 切出点消失时主机广播 `_tear_despawn`，客户端跟着收掉。
- 客户端按主机给的寿命建点，两边同一时刻消失。
- 编号改成主机全局递增（`Net.next_tear_uid()`）：原来每层都从 1 开始，
  换层之后新层的 1 号会跟旧层的 1 号撞上。

### 5. 动态掉落数量上限形同虚设（P2）

`_tick_loot()` 数场上掉落物时判的是 `get_class() == "Area3D"`，
可掉落物是刚体（`Pickup` 继承 `RigidBody3D`），一个都数不到，
14/26 个的上限从来没生效过，地上的东西会越堆越多。改成按 `loot_uid` 标记数。

### 6. 死代码与文档漂移（P3）

- 删掉空实现的 `_pickup_req` RPC（没有任何地方调用，看着像"拾取要过服务器审批"）。
- `README.md` 的层级统计是旧的：分块层实际 22 个（漏了 L7/L9/L10/L11），
  没接分块的是 14 个（不是 18 个）。已按 `levels_db.gd` 重新核对。
- `docs/OVERNIGHT.md` 还把"284.8 秒单侧判死"列为未解决 P0，
  其实 `docs/NET_FIX.md` 里已经修掉并复跑过 420 秒 soak。文档没跟上。

---

## 二、改完仍然有的

| # | 缺口 | 说明 | 影响 |
|---|------|------|------|
| 1 | **联机以主机那一层为中心** | 主机只模拟自己所在的层；实体与切出点广播不按层过滤，客户端在别的层会收到主机层的坐标 | 多人分散在不同层时体验不完整（多人同层没问题） |
| 2 | **客户端切层是本地的** | `request_travel` 在客户端本地换层，主机不跟着换，只从 `_tf` 里得知对方在别的层 | 同上 |
| 3 | **玩家之间的交易未开放** | 背包页显示"交易与以物易物暂未开放"；NPC 交易（`ui/trade.gd`）是有的 | 需求 §7 的"货币"只覆盖了 NPC |
| 4 | **Clicker 实体没做** | L21 走廊按 Wiki 该常见，项目实体库里没有，`chunk_maze.gd` 显式不生成 | L21 少一类实体 |
| 5 | **手工层缺进层保底** | 14 个手工层里只有 L26 有 `initial_loot`，其余全靠随机散落 | 进层头几秒可能空手的 |
| 6 | **导出包未签名** | 商用渠道会报未知发布者；开了"受控文件夹访问"的机器上 `user://` 写入会被拦 | 发布前必须解决 |
| 7 | **部分层级实体为空** | L6/L10 按 Wiki 本来就无敌意实体；L232/L388 等待策划复查 | 设计决定，不是 bug |

---

## 三、还没人管的

- **真系统 / 真内核**：按 `REQUIREMENTS_v2.md` §11 的决定暂缓，只做模拟桌面 +
  模组后端。七个接口（`fs_list` / `fs_read` / `fs_write` / `fs_delete` /
  `run_command` / `net_available` / `fetch_wiki`）已经拆好并有示例模组，
  proot / v86 随时可以接。
- **导出包体积**：377MB（exe 109MB + pck 268MB）。再压要动贴图分辨率或模型精度。
- **Wiki 资料库**：只镜像了关键层级（`wiki_db.gd`）。全站抓取没做。
- **`game/` 浏览器原型**：存档保留，不再维护。

---

## 四、复跑命令

本轮新增探针：`tools/probe_save_state.gd`（存档往返 + 老档兼容 + 大 uid 精度）。

```bash
GODOT=E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe
$GODOT --headless --path . --script res://tools/probe_save_state.gd      # 新增：存档往返
$GODOT --headless --path . --script res://tools/probe_loot_persist.gd   # 存量：分块补给持久化
$GODOT --headless --path . --script res://tools/probe_clutter.gd         # 存量：地面散落物
$GODOT --headless --path . --script res://tools/accept_levels.gd         # 36 层冒烟
$GODOT --headless --path . --script res://tools/accept_flow.gd -- --mode=boot
$GODOT --headless --path . --script res://tools/net_perm_probe.tscn      # 联机 RPC 权限
$GODOT --headless --path . --script res://tools/net_soak.tscn -- --role server --port 27017 --seconds 420
```

联机部分建议单独验一遍：三个人分别在主机层 / 别的层，
看切出点是否同生共死、后加入的人是否还能捡到已被捡走的补给。

---

## 五、改动清单

| 文件 | 改了什么 |
|------|----------|
| `scripts/core/save_game.gd` | 存档条目支持带内容的字典形态；读写两套格式都认 |
| `scripts/core/net.gd` | 后加入客户端补状态；切出点消失广播；切出点全局编号；删除空 RPC |
| `scripts/main.gd` | 建层后向主机要一份动态掉落 |
| `scripts/world/noclip.gd` | 切出点带联机编号与主机寿命；消失时通知客户端 |
| `scripts/world/level.gd` | `tear_spawned` 信号带 uid；新增 `client_tear_despawn` |
| `scripts/world/gen/level_place.gd` | uid 只发给新生成的那件；切出点广播改走主机编号 |
| `scripts/world/gen/level_runtime.gd` | 动态掉落上限改成真能数到 |
| `tools/probe_save_state.gd` | 新增探针 |
| `README.md` | 层级统计与"已知缺失"按现状重写 |
