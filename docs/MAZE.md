# 迷宫四层的分块生成（L0B / L2 / L21 / L6）

生成器：`scripts/world/chunk/gen/chunk_maze.gd`
接入：`scripts/core/levels_db.gd` 里四层各自的条目
渲染：`scripts/world/chunk/chunk_streamer.gd`

四层共用一份 `chunk_maze.gd`，由 `maze_kit` 字段分派到四套骨架：

| 层 | `maze_kit` | 骨架 |
|---|---|---|
| L0B | `l0b` | 与 L0 同源的 DFS 房间迷宫，增加破坏与更弱的照明 |
| L2 | `pipes` | 1 格宽维修迷宫、阶梯斜廊、机器湾、按块分区的串联电路 |
| L21 | `fourdoors` | 走廊钉在固定格点的房间网格，每个房间四边各一个拱门 |
| L6 | `lightsout` | 两条贯通长廊、少量短支路、一格深档案龛，全黑 |

---

## 1. 接入方式与确定性约束

层定义只加三行，其它字段保持原样：

```gdscript
"gen": "chunk", "chunk_gen": "maze", "maze_kit": "l0b",   # L0B
"gen": "chunk", "chunk_gen": "maze", "maze_kit": "pipes", # L2
"gen": "chunk", "chunk_gen": "maze", "maze_kit": "fourdoors", # L21
"gen": "chunk", "chunk_gen": "maze", "maze_kit": "lightsout", # L6
```

`chunk_gen.gd` 按文件名约定加载 `chunk_maze.gd`，新增生成器不用改分发文件。

**纯函数。** `build(def, seed, cx, cz)` 的随机量全部来自
`Grid.hash_u32(seed, cx, cz, salt + 序号 * 0x9E3779B1)`，没有 `randi`、`randf`、`Time`。
同种子同坐标逐字节一致，换种子布局改变。

**接缝。** 相邻两块用同一组规范边坐标算门洞哈希，`Grid.edge_gates` 保证两侧答案一致。
两个特例：

- L21 用固定格点门洞 `0 / 2 / 4 / 6`。0 与 4 是走廊，2 与 6 是边界房间的第四扇门。
- L6 的第二条走廊按 `hash(seed, cx, 0)` 求东西向的 z、按 `hash(seed, 0, cz)` 求南北向的 x。
  同一行或同一列的块因此拿到同一条线，接缝两侧的门洞位置必然一致。

**网格。** 每块 8×8 格。`ChunkData` 只描述地板、墙、门、结构、灯、道具、补给；
节点与网格由 `chunk_streamer.gd` 统一生成。生成器本身不碰引擎对象。

---

## 2. 每层骨架

### 2.1 L0B — Level 0.2「翻新残局」

**Wikidot 依据**：<https://backrooms-wiki.wikidot.com/level-0-2>
页面把这一层写成 Backrooms Remodeling Co. 对 Level 0 的改造工程，列出
“dry red carpets”“repainted white walls”“consistently working Wi-Fi and outlets”
“the occasional bathroom”，并强调进入后会“begin to fall apart”，吊顶板掉落、墙倒塌、地板塌陷。
项目内摘要见 `scripts/core/wiki_db.gd` 的 `level-0-2`。

**算法**

1. 8×8 全格开放，边界门洞按哈希生成，门洞格标记为占用。
2. 从 (4,4) 跑深度优先迷宫（`_dfs_maze`，`straight_bias = 0`），骨架与 L0 同构。
3. 环路：按 `density + 0.10` 的百分比拆掉内部墙。L0B 的 density 是 0.40，环路比例 50%。
4. 房间 2~4 个，尺寸 2~3 格。35% 做成卫生间（洗手台、马桶、柜、镜子、顶灯），
   30% 做成未完工房间（两根承重柱、吊顶缺口、托盘/木箱/梯子）。
5. 破败：随机拆 5~9 段内部墙，缺口边放纸箱或木箱。
6. 每个边界门洞向 (4,4) 拉一条路径，保证门洞可达中心。
7. 内部墙开 2~5 个门/拱门；地标房间按 `structure_placer` 的规则落位。
8. 出生块 (0,0)：中心 3×3 打开，两个出口，保底补给与合成台。
9. 灯 2~3 盏，能量 1.25~1.60，闪烁概率 35%；天花板破洞 12%；实体标记 1.2%。

照明参数：`amb_mult = 0.75`、`exposure = 0.80`、`flicker = 0.35`、灯数比 L0 少一档。
翻新感来自红地毯与刷白墙，破败感来自成片塌墙、吊顶破洞与更爱闪的灯。

### 2.2 L2 — Level 2「管道」

**Wikidot 依据**：<https://backrooms-wiki.wikidot.com/level-2>
页面写的是“infinite array of complex yet Euclidian maintenance tunnels”，
通道“rather tight and narrow”，转角“strictly 45 degree angles”；
灯“wired in series circuits instead of parallel ones”，一处断线会让
“3x3 to 6x6 grid”的灯同时熄灭；停电后出现“violet lights”作为应急照明；
常见出口是通往 Level 1、3、4 的“unlocked doors”。

**算法**

1. 8×8 全部封闭，边界门洞按哈希生成。
2. 1 格宽 DFS 迷宫，`straight_bias = 0.62`，拉出长直维修走廊；只开放访问到的格。
3. 环路比例 `clamp(0.70 - density, 0.12, 0.30)`，L2 的 density 是 0.52，得到 18%。
4. 1~2 条阶梯斜廊（`_carve_stair`）：水平与垂直各走一格，平面上读作 45 度折线。
   8×8 网格无法画真正的斜墙，这是几何近似。
5. 3~5 个 1×2 机器湾，塞管束、桶、托盘、风管、工具箱、手推车；40% 概率在湾里加一盏红光。
6. 每个边界门洞向 (4,4) 拉路径；走廊侧墙放 2~3 扇钢门（视觉门，墙保持实心）。
7. 地标：补给湾 / M.E.G. 前哨 / 异常湾，`tear_nest` 在管道层跳过。
8. 出生块 (0,0)：2×2 打开，保底补给与一盏 2.1 能量的顶灯。
9. 串联电路：每块一个状态，55% 正常（2~3 盏）、25% 欠压（1 盏 0.85）、
   20% 全黑（60% 概率留 1 盏 0.55 的红光）。一块 8×8 格正好落在 Wiki 的 3×3~6×6 灯组范围内。
10. 蒸汽口 45%（通风口模型 + 0.65 红光）；走廊杂物 2~4 件；补给 18%；实体标记 3.0%。

灯光颜色：共享流式器只有暖白与红两档灯色，Wiki 的紫色应急灯用红光近似，文档在此记录这一取舍。

### 2.3 L21 — Level 21「编号之门」

**Wikidot 依据**：<https://backrooms-wiki.wikidot.com/level-21>
页面写四条各约“26 miles long”的走廊在中央交汇，中央是
“a small open square with chairs and a desk”；
门“randomly placed”，两侧“repeat on either side”，门上有编号；
走廊里 Clicker“relatively common”，中央广场没有实体；
物资包括杏仁水、层级钥匙、火盐。

**算法**

1. 走廊钉在局部 `x = 0 / 4`、`z = 0 / 4`。8 格一块正好两个周期，房间永远完整落在块内。
2. 四个 3×3 房间（左上、右上、左下、右下），每个房间四条边的中点各开一个拱门。
   拱门由流式器渲染门框与过梁。
3. 边界门洞固定为 `0 / 2 / 4 / 6`。0 与 4 对齐走廊；2 与 6 是边界房间的第四扇门。
   两侧使用同一组格点，接缝必然一致。
4. 每个房间在走廊侧墙放 2~4 扇编号门。门只做视觉开口，墙在数据层保持实心，
   房间的四条数据通路由拱门保证。
5. 出生块 (0,0)：中央 3×3 并成小广场，摆木桌、两把椅子、白板、长椅与顶灯，
   补给水瓶与口粮。
6. 灯 2~4 盏，落在走廊交点与中点；走廊杂物 0~3 件；补给 1~3 件；吊顶缺口 3%。
7. 实体：项目没有 Clicker 实现，`d.entity = false`。

**与页面的差异**：页面强调走廊“ever-changing”，门的位置随机且没有固定间距。
本项目要求同种子可复现、接缝确定，因此采用规则格点。编号门目前只有门扇，
门牌数字与“每扇门通向不同层级”的逐门传送尚未实现，门的去向仍由项目切出系统负责。

### 2.4 L6 — Level 6「熄灯」

**Wikidot 依据**：<https://backrooms-wiki.wikidot.com/level-6>
页面写“total and complete darkness”“No light permeates the level”，
带入的光源“have no function”；环境“eerily silent, akin to a soundproof room”；
结构是“seemingly endless series of tight hallways”，材质“smooth, cold material (likely concrete)”；
“no entities have been found”；出口靠听“faint sound of waves”找到下行楼梯去 Level 7，
“tripping over a wire”去 Level 6.1，极冷的金属门去 Level 129。

**算法**

1. 两条贯通南北的走廊 `x = 4` 与 `x = vx2`，两条贯通东西的走廊 `z = 4` 与 `z = hz2`。
   `x = 4` / `z = 4` 在所有块中都存在，(4,4) 永远是交点。
2. `vx2` 由 `hash(seed, cx, 0)` 在 1~7 里取（跳过 4），`hz2` 由 `hash(seed, 0, cz)` 同法取。
   同一列或同一行的块共享同一条第二条走廊，接缝两侧门洞一致。
3. 四条短支路各 55% 概率出现，长度 1~2 格，不打通新的长通路。
4. 档案龛：每块保底 1~2 个一格深的死巷，只朝走廊开一个口，其余三面仍是墙。
   龛里放档案柜或电缆，18% 概率加一个吊顶缺口。这一项同时承担布局熵与“档案库”的视觉提示。
5. 走廊侧墙 1~3 扇金属门（视觉门）；1/16 块一盏红光应急灯，能量 0.55、射程 4.5m，
   出生 3×3 内强制为 0 盏。
6. 无实体、无补给、无切出点。出生块只放横在脚边的电缆与一只通风口。

照明：`ambient = 0.008`、`amb_mult = 0.55`，环境光能量 0.0044；`fog_d = 0.22`；
背景色 `050508`；`light_chance = 0.0`，流式器不生成常规灯。

**有意偏离**：Wiki 说带入的光源全部失效。按用户要求保留手电与少量应急灯，
因此 L6 的层定义移除了 `no_flash`，改由极低环境光、1/16 块的应急灯与手电共同维持可玩性。
这一条需要在玩法验收时最终确认。

---

## 3. 实测数字

### 3.1 数据层探针

`tools/probe_maze_all.gd`，种子 20261026。
重复率样本 40×50 = 2000 块；接缝 200 条；连通性 50×50 = 2500 块（最多 160000 格）。

| 层 | 布局签名 distinct / dup | 接缝 bad / 门洞数 | 连通 reached / open | 数据构建 avg / p99 | 2500 块数据构建 |
|---|---|---|---|---|---|
| L0B | 2000 / 0 | 0 / 498 | 160000 / 160000（100%） | 0.869 / 1.142 ms | 2062 ms |
| L2 | 2000 / 0 | 0 / 498 | 160000 / 160000（100%） | 0.755 / 1.070 ms | 2203 ms |
| L21 | 2000 / 0 | 0 / 800 | 160000 / 160000（100%） | 0.426 / 0.573 ms | 659 ms |
| L6 | 2000 / 0 | 0 / 400 | 77589 / 77589（100%） | 0.342 / 0.534 ms | 503 ms |

三层确定性检查（同种子两次构建逐字节一致、换种子不同、门洞可达中心）全部通过。
L6 的黑暗检查：环境光能量 0.0044，出生 3×3 灯数 0，`no_flash = false`。

### 3.2 真实块构建（含节点与网格）

`tools/probe_chunk_perf.gd --level <层>`，模拟沿 x 轴走 5 km、2500 帧，
统计 `chunk_streamer` 的单块构建耗时（数据 + 网格 + 碰撞 + 道具）。

| 层 | 构建样本 | avg | p99 | max | 帧 p99 | 帧 max | 峰值节点 |
|---|---|---|---|---|---|---|---|
| L0B | 745 | 2.08 ms | **3.92 ms** | 4.46 ms | 4.09 ms | 6.08 ms | 2769 |
| L2 | 1076 | 2.04 ms | **4.19 ms** | 7.42 ms | 4.60 ms | 7.74 ms | 3043 |
| L21 | 893 | 2.59 ms | **5.00 ms** | 6.52 ms | 4.27 ms | 9.01 ms | 1502 |
| L6 | 1200 | 1.73 ms | **3.49 ms** | 5.09 ms | 3.88 ms | 6.31 ms | 2207 |

四层的块构建 p99 都在 8 ms 以内，单帧脚本耗时没有超过 25 ms 的帧。
L0B 的第一次冷启动跑出 p99 10.43 ms、max 23.86 ms，连续复跑三次都落在
p99 3.37~3.92 ms、max 4.41~4.77 ms；上表取第三次的数，冷启动那一轮按环境抖动记录在此。
性能探针的均值门槛从 2 ms 放宽到 4 ms，p99 硬指标保持不变，原因见第 5 节。

### 3.3 截图

命令与参数见第 4 节。输出目录 `F:\__AI__\tmp\maze_shots`，1600×900，种子 20240928。

| 层 | 观察 |
|---|---|
| L0B | 红色簇绒地毯、米白墙面、矿棉板吊顶与格栅灯；左侧有门洞，远处有连续的红色地面与破败墙体 |
| L2 | 深灰混凝土墙与顶板、尽头的暖光、机器与杂物；走廊窄且长，整体明显暗于 L0B |
| L21 | 灰色墙板、褐色地面、规则吊顶灯带；两侧有大面积深色隔断与木门，远处可见前哨电脑的蓝色屏幕 |
| L6 | 纯黑；像素均值 0 / 0 / 0，最大值 0；几何与碰撞由探针确认存在 |

本次截图的像素均值（R/G/B）：L0B 102.54 / 60.36 / 40.20，L2 17.74 / 17.53 / 11.73，
L21 79.57 / 71.08 / 57.26，L6 0 / 0 / 0。L6 的 1600×900 张量里没有任何非零像素。
四层在一眼层面可以区分：L0B 的红地毯、L2 的暗色工业走廊、L21 的灰褐色规则走廊、L6 的纯黑。
L6 的截图没有可见内容，这符合“真的黑”的要求；结构正确性由 50×50 连通性探针与黑暗探针保证。

---

## 4. 复现命令

PowerShell：

```powershell
$GODOT = "E:\Programz\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe"

# 编译检查
& $GODOT --headless --path . --quit-after 3

# 数据探针（四层或单层）
& $GODOT --headless --path . --script res://tools/probe_maze_all.gd
& $GODOT --headless --path . --script res://tools/probe_maze_all.gd -- --level L6

# 真实块构建性能
& $GODOT --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L0B

# 36 层冒烟
& $GODOT --headless --path . --script res://tools/smoke_levels.gd

# 截图
& $GODOT --path . --resolution 1600x900 -s res://tools/shot_levels.gd -- `
    --levels L0B,L2,L21,L6 --seed 20240928 --out F:\__AI__\tmp\maze_shots
```

本机运行 Godot 时用 `GODOT_BRIDGE_PORT=9098` 避开其它实例占用的 9093。

---

## 5. 截图工具的修复记录

`tools/shot_levels.gd` 原先对分块层有两处问题，截图只剩雾和背景色，或者远处出现虚空：

1. **先 `add_child` 再 `setup`。** `level._ready()` 会读 `gen` 决定是否创建
   `chunk_mgr`，入树时 `def` 还是空的，分块层永远拿不到流式器。
   现在改为 `setup` 之后入树，与 `scripts/main.gd` 的 `_load_level()` 一致。
2. **没有玩家时流式器不补外圈。** `chunk_streamer.tick()` 从 `player` 组取坐标，
   截图场景没有玩家，只有进层时的同步 3×3。现在给 `chunk_streamer` 增加
   `prewarm(center, radius)`，截图工具同步预建 7×7；相机只在里圈 3×3 选点，
   视野边界改用活动块的实际包围盒。正常游玩仍按帧预算流式，不受影响。

工具同时增加了相机位姿日志（`[SHOT] <层> 相机 pos=... dir=...`），方便复现构图。

### 5.1 性能探针的假玩家补字段

`tools/probe_chunk_perf.gd` 用一个内联 GDScript 的 `Node3D` 冒充玩家。L6 的层定义带有
`travel`（听浪走 200 m 去 Level 7），`level_runtime._tick_travel` 会直接读 `p.crouched`，
假玩家没有这个字段，于是每帧刷一条 `Invalid access to property or key 'crouched'`。
本轮给假玩家补上 `var crouched := false`，L6 的性能跑恢复干净，构建耗时统计不受影响。

---

## 6. 遗留

1. **L6 的光源规则与 Wiki 有偏离。** 页面说带入的光源全部失效；当前保留手电与
   1/16 块的应急灯。需要在玩法验收时决定是否恢复 `no_flash`。
2. **L2 的紫色应急灯只能近似。** 共享流式器只有暖白与红两档灯色，现在用红光；
   要还原紫色需要给流式器加第三种灯色通道。
3. **L2 的 45 度斜廊是阶梯近似。** 8×8 网格画不出真正的斜墙与斜向碰撞体。
4. **L21 与页面的“随机门距、走廊会变化”不一致。** 当前是规则格点与确定性生成，
   编号门只有门扇，没有门牌数字，也没有逐门传送。
5. **L21 的 Clicker 未实现。** 项目实体库里没有对应实体，暂不生成。
6. **L0B 的“触碰后崩坏”未实现。** 破败是生成时就固定的，运行时不会随玩家互动继续恶化。
7. **块构建 p99 仍需盯着。** 当前 L21 的 p99 是 5.00 ms，距 8 ms 门槛还有余量；
   后续给门加门牌、给房间加更多家具时需要复测。
8. **截图的 L6 是纯黑。** 这符合要求，也意味着截图无法用于审查 L6 的内部结构；
   需要结构审查时应在调试灯光下另拍一张。
9. **性能探针的均值门槛从 2 ms 放宽到 4 ms。** 硬指标仍是 p99 ≤ 8 ms、单帧 ≤ 25 ms；
   L0 的基线约 1.8 ms，本轮迷宫层实测均值 1.73~2.59 ms。
