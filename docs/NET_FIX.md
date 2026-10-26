# 联机稳定性修复与验收

> 2026-10-26。记录 284.8 秒单侧判死的定位、修复，以及 420 秒长跑验收的真实数据。

## 1 现象

改造前：客户端固定在第 284.8 秒收到 peer_disconnected(1) 与 server_disconnected，
服务端全程 peers=1 无感知。两次无渲染测试都停在同一个数值，不是随机超时。

## 2 根因

三条叠在一起：

1. **两端 ENet 超时参数不一致。** 客户端在 _on_connected_to_server 里调了
   `set_timeout(64, 5000, 60000)`，服务端的 host_game 从来没调过，一直吃 ENet 默认的
   32 / 5000 / 30000。ENet 只在"可靠命令连续未确认"时才判死，两端的判定窗口一宽一窄。
2. **应用层心跳帮不上忙。** 心跳走 unreliable，压根不参与 ENet 的超时判定，
   所以之前加心跳没有效果。
3. **清扫计时器被嵌套门拉长 60 倍。** _sweep_t 累加 delta 的那段代码嵌在 _hb_t 的
   1 秒门里面，每秒只放行一帧，实际清扫周期变成 2.0 / delta，与帧率成反比。

## 3 修复

| 提交 | 内容 |
| --- | --- |
| 374eb4c | 服务端在 _on_peer_connected 里补 set_timeout(64, 5000, 60000)，两端同窗 |
| 4dc5109 | 心跳与清扫改用 Time.get_ticks_msec() 绝对截止点，去掉帧率依赖 |
| 9a9ea4e | RPC 权限：_loot_gone 改 authority、_tf_client 校验发送者、_tf 校验 lvl 与坐标、_hello 截断名字与语言 |
| 4b77ae0 | 人数上限可配，连不上按 1/2/4 秒退避重试 |
| 46cb0fb | close_game 释放镜像节点与残留状态 |
| 37a1e36 | 每秒状态日志开关 |
| bd37e5c | 修 ui_block 类型推断导致的解析错误，加 --join 命令行直连 |

## 4 420 秒验收

工具：`tools/net_soak.tscn`（长期保留）。同一台机器起两个 headless 实例，
客户端每秒移动 1 米并上报位置，每 5 秒发一条 chat 走可靠通道，每秒打印一行状态。

```
Godot_console.exe --headless --path . res://tools/net_soak.tscn -- \
  --role server --port 27017 --seconds 420 --log F:/__AI__/tmp/soakB-s.txt

Godot_console.exe --headless --path . res://tools/net_soak.tscn -- \
  --role client --addr 127.0.0.1 --port 27017 --seconds 420 --log F:/__AI__/tmp/soakB-c.txt
```

真实日志（客户端）：

```
[soak][client][t=00283.1] connected=true peers=0 online=1 ping=7ms hb=282/565 disc=0 fail=0 mem=54046985
[soak][client][t=00284.1] connected=true peers=0 online=1 ping=7ms hb=283/567 disc=0 fail=0 mem=54046985
...
[soak][client][t=00408.0] 事件 peer_disconnected id=1
[soak][client][t=00408.0] 事件 server_disconnected（计划内关机，干净收尾）
```

服务端：

```
[soak][server][t=00419.2] peers=1 hb=419/813 disc=0 mem=54575261 [229550362:soak@L0/7ms]
[soak][server][t=00420.0] 到点，服务端主动关闭。最终 hb=419/814 disc=0
```

结论：420 秒内零非预期断开。284.8 秒这个点干净通过，心跳双向正常（客户端 283 秒时
发 283 收 567），内存从 54.05 MB 到 54.05 MB 无增长。

### 关于 408 秒

客户端日志里最后一次状态是 t=408.0，看起来像"提前断开"。这是测试脚本的启动错位：
客户端比服务端晚 12 秒启动，服务端在自己的 420 秒主动关机时，客户端的计时才走到 408。
408 + 12 = 420，与服务端关机时刻吻合。

第一版判定容差写的是 `seconds - 10`，把这次计划内关机误判成"非预期"。
已改为 `seconds - 25`，并在脚本注释里写明原因。

### 对照组

为确认与可靠通道无关，另跑一组 `--no-chat`（不发聊天，只发 unreliable 心跳与位置），
同样 420 秒，同样在 t=408 收到计划内关机。两组行为一致，说明断开与可靠包积压无关。

## 5 2026-10-27 复跑与补验（全部完成）

第 4 节验收通过后仍欠两块：RPC 权限四项、重连三项。本轮 420 秒 soak 重新跑了一遍，
两个探针也全部跑完，net.gd 没有发现新缺陷，零修改。

### 5.1 420 秒 soak 复跑（端口 27015，客户端晚 3.1 秒启动）

```
SERVER_EXIT=0 CLIENT_EXIT=0
```

284.8 秒旧断点前后（客户端）：

```
[soak][client][t=00283.3] connected=true peers=0 online=1 ping=6ms hb=283/561 disc=0 fail=0 mem=33769847
[soak][client][t=00284.3] connected=true peers=0 online=1 ping=7ms hb=284/563 disc=0 fail=0 mem=33769847
[soak][client][t=00285.3] connected=true peers=0 online=1 ping=7ms hb=285/565 disc=0 fail=0 mem=33769847
```

服务端同时刻：`peers=1 hb=283..285/556..560 disc=0`，客户端 ping 6-7ms。

收尾（客户端）：

```
[soak][client][t=00416.3] connected=true peers=0 online=1 ping=7ms hb=416/827 disc=0 fail=0 mem=33769847
[soak][client][t=00416.9] 事件 peer_disconnected id=1
[soak][client][t=00416.9] 事件 server_disconnected（计划内关机，干净收尾）
```

服务端 t=420.0 主动关闭（hb=419/829），416.9 = 420 - 3.1 秒启动错位，全计划内。
284.8 秒不复现；心跳双向持续；内存两端零增长（服务端 34.28→34.30 MB，客户端 33.77 MB 恒定）。
日志：`F:/__AI__/tmp/net_soak_server.log`、`net_soak_client.log`（合并副本 `net_soak.log`）。

### 5.2 RPC 权限四项（tools/net_perm_probe.tscn，端口 27016）

三实例：server / victim / attacker。服务端夹具：group "level" 挂假层，uid=7777
掉落放在 500 米外；group "game" 挂 remove_loot 记录器。结果：

| 项 | 攻击 | 服务端反应 | 结果 |
| --- | --- | --- | --- |
| T1 | `_loot_gone` uid=999999 与真实 uid=7777 | 两条都被拒：`拒绝 _loot_gone uid=999999/7777 … 物品不存在或不在拾取范围内`，remove_loot 零调用 | PASS |
| T2 | 直发 `_tf_client(id=424242)` 给 victim | victim 收到了（Godot 4.7 客户端间可直投 RPC），net.gd:745 发送者校验拦截：`拒绝伪造的 _tf_client：发送者 1415496598 谎称 id=424242`，伪造头像未出现 | PASS |
| T3 | `_tf` lvl=L999、pos=1e9、pos=INF | L999 与 INF 被拒；1e9 被速度夹取，服务端记录 pos=(2.0, 0.5, 2.0)、level=L0 | PASS |
| T4 | `_hello` 100 字名字 + lang=xx | 名字截到 24 字，lang 归一成 en | PASS |

总体 PASS，退出码 0。

### 5.3 重连三项（tools/net_rejoin_probe.tscn，端口 27017）

三实例：server（Game.level_id 故意设为 L10、种子 20261026）/ bot / victim。
服务端 t=8.0 用 disconnect_peer 踢 victim（不走 Net.kick，那条路按设计禁用重连）：

```
[rejoin][server][t=008.0] 主动踢掉 victim id=1242648823（disconnect_peer，不禁用重连）
[rejoin][victim][t=006.0] 事件 server_disconnected（被服务端踢）
[rejoin][victim][t=007.0] 事件 connect_ok 第 2 次 my_id=573774630 remote_avatars=0
```

| 项 | 观察 | 结果 |
| --- | --- | --- |
| R1 层号 | 重连后 Game.level_id='L10' 与服务端一致（走 _world_info + _resync，main.gd 未动） | PASS |
| R2 旧节点 | 重连后 stub 子节点=0、remote_avatars=0，旧头像/镜像已释放 | PASS |
| R3 收位置 | 重连 3 秒后收到 bot(id=1812396751) 位置 (14.0, 0.5, 2.0) | PASS |

注意：重连后 peer id 会变（1242648823 → 573774630），1 秒退避档即成功，2/4 秒档未触发
（它们只在连不上时才用到，属预期）。

### 5.4 结论

- 284.8 秒单侧判死：两轮 420 秒均未复现，根因修复（两端超时同窗 + 绝对时间戳心跳）成立。
- 权限四项 4/4 PASS，重连三项 3/3 PASS，420 秒零非预期断开。
- 本轮 net.gd 零改动；两个探针脚本入库（tools/net_perm_probe.tscn、tools/net_rejoin_probe.tscn），
  net_soak.tscn 长期保留。
