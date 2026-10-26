# 分块无限生成（Chunked Infinite Generation）

> 对象：分块无限生成体系。最初只服务 Level 0「阈限」，现已覆盖 21 个层定义；
> 下面以 L0 为样板说明哈希、接缝、流式与性能，Layer 1 的生成器与原页依据见 `docs/L1.md`，
> Layer 7 的海洋与游泳见 `docs/L7.md`。
> 下面以 L0 为样板说明哈希、接缝、流式与性能，Layer 1 的生成器与原页依据见 `docs/L1.md`。
> L10 麦田的地形、水塘、土路、树篱与谷仓见 `docs/L10.md`。
> 所有数字都是本机 headless 实测（Godot 4.7.2-stable mono，Forward+，种子 20261026），复现命令见文末。

---

## 1. 结论速览

| 指标 | 目标 | 实测 | 结论 |
|---|---|---|---|
| 每块构建耗时（均值） | ≤ 2 ms | **1.84 ms**（745 块样本） | 达标 |
| 每块构建耗时（p99） | ≤ 8 ms | **4.80 ms** | 达标 |
| 流式期间单帧脚本耗时 | ≤ 25 ms | **最大 8.33 ms**，超 25 ms 帧数 **0 / 2500** | 达标 |
| 活动块数 | ≤ 25 | **25**（峰值与终值一致） | 达标 |
| 节点数 | 有上限 | **峰值 837**（25 块） | 达标 |
| 10 000 块布局重复数 | 0 | **0**（10 000 个互不相同） | 达标 |
| 50×50 块连通性 | 不可达 0 | **160 000 / 160 000 格可达** | 达标 |
| 200 条接缝两侧一致性 | 全一致 | **bad = 0**，共 498 个门洞 | 达标 |
| 同种子同坐标字节一致 | 是 | **是**（3 组坐标 × 双次构建） | 达标 |

帧率本身（1080p ≥ 60 fps）本轮没有新的可信数据：项目视口固定 1280×720，改窗口分辨率不会改变 3D 渲染目标，所以「1080p」这个前提在当前工程里量不出来。这条留作未完成项，见第 9 节。

---

## 2. 目录与职责

```
scripts/world/chunk/
  chunk_grid.gd        坐标换算 + 整数哈希（所有随机性的唯一来源）
  chunk_data.gd        一块的纯数据描述（无节点、无引擎单例）
  chunk_gen.gd         生成器入口，按 def["chunk_gen"] 分发
  chunk_streamer.gd    流式加载：窗口调度、卸载、对象池、材质、灯光
  structure_placer.gd  地标分布（256 m 区域哈希）
  gen/chunk_indoor.gd  L0 室内迷宫生成器
  gen/chunk_warehouse.gd  L1 可居区仓库生成器
  gen/chunk_maze.gd    管道/熄灯/编号之门等迷宫变体
  gen/chunk_rooms.gd   房间类通用生成器（station/office/hotel…）
  gen/chunk_outdoor.gd 室外生成器（洞穴/抽象/山巅）
  gen/chunk_ocean.gd   海洋生成器（L7，海床/水面/岛礁地标）
  gen/chunk_suburbs.gd L9 郊区生成器（街道/住宅/院落/地标）
  gen/chunk_field.gd   L10 麦田生成器（土路/树篱/耕地/农舍/水塘）
  gen/chunk_city.gd    L11 城市生成器（路网/四象限楼宇/底商/街头固定件）
  gen/chunk_mall.gd    L33 商场生成器（中庭走廊/商铺隔间/卷帘门/扶梯井/喷泉）
```

分层的意义：`chunk_data` 与各生成器完全不碰引擎节点，所以探针可以在无场景的情况下把 10 000 块跑完（0.605 ms/块），也可以在将来直接丢进线程池。`chunk_streamer` 是唯一把数据变成节点的地方。

### 覆盖层表

| 层 | 标题 | `chunk_gen` | 套件 | 备注 |
|---|---|---|---|---|
| L0 | 阈限 | indoor | — | 分块体系的首个接入层 |
| L0B | 翻新残局 | maze | l0b | |
| L1 | 可居区 | warehouse | — | 本轮的仓库生成器，见 `docs/L1.md` |
| L2 | 管道 | maze | pipes | |
| L3 | 电站 | rooms | station | |
| L4 | 空办公室 | rooms | office | |
| L5 | 恐怖酒店 | rooms | hotel | |
| L6 | 熄灯 | maze | lightsout | |
| L7 | 深海恐惧 | ocean | ocean | 海床 + 逐块水面 + 游泳，见 `docs/L7.md` |
| L8 | 洞穴系统 | outdoor | cave | |
| L9 | 郊区 | suburbs | — | 街道/可进入住宅，见 `docs/L9.md` |
| L10 | 麦田 | field | — | 土路/树篱/耕地/谷仓/水塘，见 `docs/L10.md` |
| L11 | 不夜城 | city | — | 街区块网/可进入底商/卤素街灯，见 `docs/L11.md` |
| L21 | 编号之门 | maze | fourdoors | |
| L33 | 无尽商场 | mall | — | 中庭走廊/商铺隔间/卷帘门/停摆扶梯/喷泉，见 `docs/L33.md` |
| L61 | 零食层 | rooms | snack | |
| L93 | 山巅 | outdoor | mountain | |
| L232 | 古董店 | rooms | library_antique | |
| L268 | 浴室 | rooms | bathroom | |
| L283 | 腐坏之地 | rooms | playland | |
| L404 | 我亲爱的碎片 | outdoor | abstract | |
| L601 | 终点 | rooms | library_end | |
| L906 | 天鹅座档案 | rooms | library_archive | |

未列出的层仍走旧的 `tiled` / 手工生成路径；分块只接管显式写了
`"gen": "chunk"` 的层定义。

L11 与 L9 都按 8 格切块；L11 的格宽 5.5 m，一块 44 m。
城市路网沿块边界拼合，四象限放楼宇或停车场，中央留 8×8 m 广场。
实测建块均值 3.45 ms、p99 6.58 ms、over25ms = 0，详见 `docs/L11.md`。

---

## 3. 坐标系与哈希

- 一块 = 8×8 格。L0 的 `cell` 是 4.2 m，所以一块 **33.6 m**。
- 世界坐标 → 块坐标用向下取整除法（`floor_div`），负坐标同样成立。
- 格子 (cx, cz, 局部 x, 局部 z) 与块内中心点的换算都在 `chunk_grid.gd`。

哈希用 32 位整数运算：

```
hash_u32(a, b, c, d):
    h = 0x811C9DC5
    h = (h ^ a) * 0x01000193
    h = (h ^ b) * 0x01000193
    h = (h ^ c) * 0x01000193
    h = (h ^ d) * 0x01000193
    h = mix32(h)          # murmur3 风格的两次乘法雪崩
```

两个细节决定了跨平台一致：

1. **`mix32` 里的乘法拆成 16 位两半**（`_mul32`）。GDScript 的 `int` 是 64 位有符号，两个接近 2³² 的数直接相乘会越过 2⁶³ 变成负数，不同平台/版本的溢出行为一旦有差异，地图就会分叉。
2. **没有浮点参与随机**。`_randf` 取哈希低 24 位再除以 2²⁴，除数是 2 的幂，浮点表示精确。

生成器里的「随机流」是一个五元数组 `[seed, cx, cz, salt, counter]`，每次取数都把 counter 加一后重新哈希一次。它没有递推状态，所以调用顺序之外不存在隐藏状态，多线程也不会互相污染。

---

## 4. 确定性

硬约束：**同种子 + 同坐标，在任何机器、任何时间，产出逐字节相同**。

- 全工程 `randi` / `randf` / `Time` / 共享 RNG 在分块生成路径里一次都没用。
- `chunk_data.to_bytes()` 是完整序列化（含坐标与种子）；`layout_signature()` 是结构指纹（不含坐标、种子、灯、道具、补给、地标）。
- 布局指纹刻意只看「空间长什么样」：地板、墙、门洞、柱、拱、天花板破洞。把灯和补给也算进去会让重复率虚低，掩盖真正的问题（同一张迷宫图反复出现）。

实测（`tools/probe_chunk_determinism.gd`）：

```
(0, 0)     same_bytes=true  seed_diff=true  flood=64/64  gates_ok=true
(3, -2)    same_bytes=true  seed_diff=true  flood=64/64  gates_ok=true
(-17, 41)  same_bytes=true  seed_diff=true  flood=64/64  gates_ok=true
```

---

## 5. 接缝一致性

两块之间的门洞位置必须两边算出同一个答案，否则会出现「这边是墙、那边是洞」的错位。

做法是把接缝映射到**规范坐标**：

| 接缝 | 谁算 | 参数 |
|---|---|---|
| 块 (cx, cz) 的南边 | 自己和南邻 | `edge_gates(seed, axis=1, cx, cz)` |
| 块 (cx, cz) 的北边 | 自己和北邻 | `edge_gates(seed, axis=1, cx, cz-1)` |
| 块 (cx, cz) 的东边 | 自己和东邻 | `edge_gates(seed, axis=0, cx, cz)` |
| 块 (cx, cz) 的西边 | 自己和西邻 | `edge_gates(seed, axis=0, cx-1, cz)` |

同一条接缝的两个邻居代入的是同一组 `(axis, ex, ez)`，所以结果必然相同。每条边取 2~3 个门洞，步长取奇数保证格位不重复。

**墙的归属**：一块只建自己的北边界（z=0）和西边界（x=0）；东、南边界由邻块作为它的北/西边界来建。这样接缝处不会出现两层重叠的墙，也不会出现谁都不建的缝。

实测（`tools/probe_chunk_edges.gd`，200 条随机接缝）：

```
edges=200  axis_ns=107  axis_ew=93  gates=498  avg_gates=2.49  bad=0
```

每条接缝都验证了四件事：两侧门洞数组完全相同、两侧对应的墙确实开着、两侧门洞都能从块内部走到中心、反向的那条边也一致。

---

## 6. 室内生成器

`gen/chunk_indoor.gd` 的步骤：

1. 64 格全部有地板，128 条格边全部有墙。
2. 打开四条边界的共享门洞。
3. 随机深度优先打通成一棵迷宫树。
4. 按 `def["density"]`（L0 = 0.40）拆墙形成环路。环路让空间接近 Wiki 描述的「房间与走廊交错」，同时把每块的墙段数量压下来——墙段数量是构建耗时的大头。
5. 挖 3~5 个矩形房间，房间边上留拱门，大房间加柱子。
6. 从每个边界门洞向中心 (4,4) 挖一条通道，保证门洞不是死洞。
7. 随机挑 2~5 面内部墙开成门或拱门（先收集候选再抽，避免逐边掷骰子经常一个门都开不出来）。
8. 地标房间（补给点 / M.E.G. 前哨 / 异常房间 / 撕裂缝巢）。
9. 出生块 (0,0)：中心 3×3 打开成房间，额外开两个出口，摆新手补给和合成台。
10. 3~5 盏灯、0~2 件道具、20% 概率补给、0.2% 概率实体标记、4% 概率天花板破洞。

实测每块平均 37.0 段墙、3.50 个门、10.00 个门洞。

### 布局签名与重复率

签名算法：把 `cell_open`（64 字节）、`walls_h`（72 字节）、`walls_v`（72 字节）、`doors_h`、`doors_v`、结构标记列表按固定顺序拼成字符串，再走两路 32 位 FNV 拼成 16 位十六进制。不包含坐标、种子、灯、道具、补给、地标。

10 000 块（100×100 区域）实测：

```
chunks=10000  distinct=10000  duplicates=0  dup_ratio=0.0000%
max_multiplicity=1
avg_walls=37.0  avg_doors=3.50  avg_gates=10.00
build_total=6046ms  avg=0.605ms/chunk
```

---

## 7. 连通性

`tools/probe_chunk_connectivity.gd` 铺开 50×50 块（2 500 块 / 160 000 格），从 (0,0) 块的中心格出发做一次跨块洪泛。跨块时按全局格边界查墙：块内查本块的 `walls_v[lx+1]`，到边界就查东邻块的 `walls_v[0]`（同一面墙）。

```
chunks=2500  cells=160000  reached=160000 (100.00%)  build=1215ms
unreachable_chunks=0
```

---

## 8. 流式调度与性能

### 窗口

- 活动窗口 5×5（半径 2），最多 25 块。
- 每帧最多建 1 块。
- 每帧最多卸 3 块。一次卸 5 块会在同一帧释放一百多个节点，紧接着的建块被分配器拖到 15~20 ms；分摊到多帧后单块耗时回到 2 ms 以内。
- 玩家跨块超过 4 块（传送、读档）时走 `_recenter`：同步建好周围 3×3，其余入队。这是唯一允许一帧建多块的地方，目的是防止玩家落进没有地板的空块。
- 块容器进对象池复用（上限 32）。

### 构建耗时分布

`tools/probe_chunk_perf.gd` 模拟沿 x 轴走 5 km（2 m/帧，约 120 m/s，远快于正常行走）：

```
walk=5000m  frames=2500  avg=0.503ms  p50=0.040ms  p99=3.927ms  max=5.640ms  over25ms=0
chunk_build n=745  avg=1.98ms  p99=3.92ms  max=4.92ms
peak_nodes=1331  max_active=25  final_active=25
```

L1 同条件（`--level L1`）：

```
walk=5000m  frames=2500  avg=0.611ms  p50=0.046ms  p99=5.949ms  max=9.163ms  over25ms=0
chunk_build n=625  avg=2.77ms  p99=6.25ms  max=7.24ms
peak_nodes=2216  max_active=25  final_active=25
```

分项（745 块累计）：`data=422.8ms`、`mesh=393.1ms`、`walls=304.4ms`、`landmark=70.1ms`、`stains=39.7ms`、`lights=35.6ms`、`floor=31.6ms`、`props=25.4ms`、`loot=24.3ms`、`ceil=10.9ms`。

### 为达标做的四件事

1. **`Geom.Builder` 增加快速提交路径。** 原来每个顶点走 `SurfaceTool.set_normal/set_uv/add_vertex` 三次 GDScript 调用，再加 `generate_tangents()`；6000 顶点实测 2.14 ms。`pbr_texture` 用的是世界三平面投影（`uv1_world_triplanar`），切线根本不参与着色，于是加了 `want_tangents` 开关：关掉时直接用 `ArrayMesh.add_surface_from_arrays` 提交，同样 6000 顶点降到 0.41 ms。该开关默认 `true`，其余 36 个层级的生成器行为完全不变。
2. **模型预热。** 首次解析 glTF / 实例化带 SubViewport 的道具要 30~90 ms。进场时把本层用到的 8 个模型全部实例化一遍再释放（实测 137 ms，一次性），并留一份 M.E.G. 电脑原型给后续 `duplicate()`。没有这一步，玩家走到第一个前哨会掉一帧 90 ms。
3. **墙碰撞合成一个三角网格。** 原来每段墙一个 `BoxShape3D`，一块 40 多个 `CollisionShape3D`，光节点创建就 0.6 ms；改成整块一个 `ConcavePolygonShape3D`（直接 `set_faces(builder.verts)`，省掉从网格里再抽一遍面）。墙厚 0.3 m，玩家胶囊半径 0.32、每物理帧位移 < 0.1 m，没有穿透风险。
4. **墙只建四个侧面。** 顶面被吊顶盖住、底面被地板盖住，六面全建等于白扔三分之一顶点。

### 灯与行走点

- 每块 3~5 盏 `OmniLight3D`，`shadow_enabled = false`（L0 原来只给 2 盏开阴影，分块后 25 块全开会直接把 GPU 打爆）。
- 只有内圈 3×3 的灯 `visible = true`，外圈保持熄灭；停电事件（`level.blackout`）时全灭。这个逻辑每帧只扫 25 个键。
- `level.walk_pts` / `level.light_pts` / meta 里的 `walk_points` / `light_points` 每 6 帧最多重建一次。实体与补给每 7~9 秒才用一次这些数组，晚几帧无影响；每帧重建 1600 个点会白烧近 1 ms。
- 重建时按块坐标排序。Dictionary 的键顺序取决于插入顺序，也就是建块顺序，而建块顺序取决于帧调度；联机两端必须拿到同一份数组。

### 掉落与容器的持久化（P1-9）

块卸载再加载会重跑生成器，原来会把已经捡走的补给和搜刮过的柜子原样再摆一遍。现在的做法：

- **确定性 uid**：`1 << 44 | ((cx+32768) & 0xFFFF) << 28 | ((cz+32768) & 0xFFFF) << 12 | idx`。第 44 位是分块标记，随后 16+16 位是块坐标，低 12 位是 `data.loot` / `data.props` 的数组下标。整个值小于 2⁴⁵，JSON 数字不会丢精度；动态掉落 uid 从 1 开始，不会撞车。
- **状态表**：`Game.chunk_loot_taken` / `Game.chunk_fixtures_used` 按层 id 分开存 `{ uid: true }`。L0 与 L1 的 (0,0) 都从同一个 uid 区间开始，不分层会互相误判。
- **建块时跳过**：`_add_loot` 遇到已拾取的 uid 直接不生成；`_add_props` 遇到已搜刮的容器只建空壳（`used=true, enabled=false`），拿走整件的（灭火器）不再生成。容器第一次搜刮成功时通过 `Fixture.searched(uid)` 信号写状态。
- **删除递归**：`level.remove_loot(uid)` 遍历整棵子树，能覆盖 `ChunkStreamer -> Chunk_x_z -> Pickup`；`main.remove_loot` 只做转发。`Net._loot_in_reach` 同样改成递归查找，联机校验才能看到块内的掉落。
- **存档**：`save_game.gd` 把两张表写成 `层 id -> [uid 字符串]`（排序后写入），读档时还原；旧存档没有这两个字段时按空表处理。
- **联机**：拾取后 `pickup._collect -> Game.loot_taken -> Net._loot_gone` 的现有链路不变，只是服务端校验与客户端删除现在都能找到块内掉落；收到 RPC 的一端也会 `mark_loot_taken`，当前已加载的块不会残留。

实测（`tools/probe_loot_persist.gd`，25 块，每块最多模拟拾取 2 件并搜刮 1 个容器）：

```
块坐标      拾取前   拾取后   重载后   容器
(0,0)          16      14      14   有
(-1,1)          1       0       0   有
totals: pre=21 picked=7 reload=14
PROBE loot_persist PASS
```

### 原型复用陷阱（前哨电脑）

`_warmup()` 留了一份 `_computer_proto` 给前哨的 `duplicate()`，但原型被设成 `visible=false`、`process_mode=DISABLED`。`duplicate()` 会连这两项状态一起复制，所以 `_add_landmarks()` 必须在挂进树之前还原 `visible=true` 与 `PROCESS_MODE_INHERIT`，否则前哨的电脑永远看不见。

第二个坑是重复装配：`Node.duplicate()` 复制 metadata，**不复制脚本成员变量**。`computer.gd` 用 `visual_source` meta 做“已装配”标记，副本进入场景树时直接返回；否则每次 duplicate 都会再挂一份 `user_crt` 模型，同位置叠 2~3 层。

缩放只保留一套：`ModelsDB.SCALE_FIX["user_crt"] = 17.454`（目标宽 38 cm），`computer.gd` 不再乘 0.42；模型缺失时才保留场景里的程序化方块。

实测（`tools/probe_outpost_computer.gd`）：

```
ok   prototype stays hidden/disabled
ok   meg_outpost chunk found at (12, -11)
ok   computer visible / processing
ok   visual source = user:user_crt
ok   model holder count = 1
ok   screen width = 0.380m
ok   screen height = 0.435m
PROBE outpost_computer PASS
```

---

## 9. 接入方式

`levels_db.gd` 的 L0 定义新增两个字段：

```gdscript
"gen": "chunk",        # chunk / tiled / handmade
"chunk_gen": "indoor", # indoor / outdoor
```

`level.gd` 里：

- `gen` 默认值按 `def["infinite"]` 推导，旧层不写这个字段时行为不变。
- `setup()` 见到 `gen == "chunk"` 就把 `builder` 改成 `"chunk"`，跳过手写生成器、跳过出口/基地/道具/细节，只保留环境、切出系统、跨层现象。
- `walk_bounds` 放大到 ±1e7。`player.gd` 的 `_guard_bounds()` 每物理帧都会调 `clamp_to_bounds()`，不放开就会把玩家拽回 92 m 的旧范围。
- `_ready()` 见到 `gen == "chunk"` 走 `_setup_chunked()`：建 `ChunkStreamer` 节点、`setup()`、把出生点写回 `player_spawn` 与 `Game.entry_pos`。
- `_process()` 把 `delta` 转发给 `chunk_mgr.tick()`。

回退：把 L0 的 `"gen"` 改成 `"tiled"`（或删掉），立刻回到旧的 3×3 拼贴实现，代码原样保留。

---

## 10. 未完成与已知风险

按影响排序：

1. **1080p / 60 fps 没有可信数据。** 工程视口固定 1280×720（`stretch=canvas_items`），`--resolution` 只改窗口不改 3D 渲染目标。要验证必须先把 `content_scale_size` 改成 1920×1080 再测。本轮只给出脚本侧耗时（L0 帧均 0.503 ms、峰值 5.64 ms；L1 帧均 0.611 ms、峰值 9.16 ms），GPU 侧未测。
2. **`_recenter` 同步建 9 块。** 传送/读档时会有一帧 9 块的构建（约 17 ms 脚本侧）。正常行走不会触发，但这是已知的长帧来源。
3. **联机仍未完全打通。** 掉落查找、确定性 uid、拾取广播已经补齐（见 8 节），剩下的缺口：
   - 后加入的客户端不会收到「之前已经捡走」的历史集合，只会从自己的存档/内存状态出发。
   - 容器搜刮状态只写本地 `Game.chunk_fixtures_used`，没有广播给其他端。
   - 实体标记（`ChunkData.entity`）只有布尔值，没有种类与网络 id，还没有真正生成实体。
4. **存档只覆盖掉落与容器。** 已捡走的补给、搜刮过的固定容器现在会落盘；开过的门、墙上的记号、掉在地上的动态物品仍不记录，重进同一层会恢复原状。分块地图本身可复现，其余动态状态还没有容器。
5. **`_tick_flicker` 用全局 `randf()`。** 每帧对上百盏灯取随机数，帧率不同则消耗序列不同。视觉上无感，但严格确定性要求下这是个缺口。
6. **L9 郊区是平地。** 草坪用一张平面，街道与房屋全部程序化；没有地形起伏、
   没有可开合的门扇，街区密度固定为每块两户。
7. **`chunk_streamer` 与 `PropBatch` 未合并。** 每块 0~2 件道具是独立节点，25 块最多 50 个额外 draw call。当前实测 193~204 draw call，还有余量。

---

## 11. 复现命令

```bash
GODOT="E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe"

# 确定性（3 组坐标 × 双次构建 × 换种子）
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd

# 接缝一致性（200 条随机接缝）
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd

# 重复率（10 000 块）
"$GODOT" --headless --path . --script res://tools/probe_chunk_uniqueness.gd

# 连通性（50×50 块 / 160 000 格）
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd

# 性能（走 5 km，可加 --level L1）
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L0
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L1

# 连通性（L1）
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L1

# 性能 / 确定性 / 接缝 / 连通性 / 互动密度（L7）
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L7
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd -- --level L7
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd -- --level L7
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L7
"$GODOT" --headless --path . --script res://tools/probe_interact_count.gd -- --level L7

# 性能 / 确定性 / 接缝 / 连通性 / 互动密度（L10 麦田）
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L10
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd -- --level L10
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd -- --level L10
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L10
"$GODOT" --headless --path . --script res://tools/probe_interact_count.gd -- --level L10

# 运行时集成（真建 L0、真走、真卸载）
"$GODOT" --headless --path . --script res://tools/probe_chunk_live.gd

# 补给/容器持久化（25 块，拾取 → 卸载 → 重建）
"$GODOT" --headless --path . --script res://tools/probe_loot_persist.gd

# 前哨电脑可见性与缩放
"$GODOT" --headless --path . --script res://tools/probe_outpost_computer.gd

# 全层冒烟（36 层）
"$GODOT" --headless --path . --script res://tools/smoke_levels.gd
```
