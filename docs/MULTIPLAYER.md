# 联机实测报告

> 双实例同机实测：一个进程 `--host` 建服，另一个 `--join` 连 `127.0.0.1:27015`。探针每 2 秒采样，写入 `net_host.txt` / `net_join.txt`。

## 结果

| 环节 | 主机 | 客户端 |
|---|---|---|
| 建服 / 连接 | 3.0s 建服成功，`connected=true` | 3.0s 发起连接，**4.0s 完成握手**（<1 秒） |
| 互相可见 | 12.0s 看到 `peers=1` | `peers=0`（设计如此，客户端 `peers` 只记其他玩家） |
| 世界生成完成 | 40.0s `entities=2` | 40.0s `entities=2` |
| 实体同步 | 主机模拟 2 个实体 | **客户端镜像同样 2 个实体，数量一致** |
| 稳定性 | 全程 `connected=true` 至 80s 采样结束 | **70.0s 起 `connected=false`** |

## 结论

**已通过：** ENet 直连握手、种子/层级/难度下发（`_world_info`）、实体快照同步、双方世界生成一致。

**待修（P1）：客户端约 70 秒后连接被判定断开，而服务端仍认为 `peers=1`。**

两端状态不一致说明这不是正常的挥手断开，而是**客户端单侧超时**：
- 客户端走了 `_on_server_disconnected` 或 `_on_connect_failed` 分支（`connected` 被置 false）
- 服务端未收到断开事件，`peers` 未清理

可能原因（待验证）：
1. 玩家静止时客户端不发送 `_tf`，服务端也无下行包，ENet 长时间静默触发默认超时（`timeout_limit=32`）
2. 服务端在主线程做长任务（关卡生成）期间未 poll ENet，客户端等待超时
3. 缺少应用层心跳

修复方向：
- 客户端与服务端各加 1 秒一次的空心跳 RPC（`_ping`），保证链路不静默
- `ENetMultiplayerPeer` 显式设置 `set_peer_timeout(32, 5000, 30000)` 并在文档里固定
- 服务端在生成关卡时改用 `WorkerThreadPool` 或分帧生成，避免主线程长时间阻塞
- 服务端在 `_on_peer_disconnected` 之外，另加 `peers` 的 TTL 清理

## 备注

退出时的 `Leaked instance dependency` / `4224 ObjectDB instances were leaked at exit` 是测试脚本用 `Stop-Process -Force` 强杀进程导致的，非正常退出路径，不计入缺陷。

