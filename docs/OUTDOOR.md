# 室外分块地形（L8 / L93 / L404）

> 对象：Level 8「洞穴系统」、Level 93「山巅」、Level 404「我亲爱的碎片」。
> 三层从手写/占位生成器改为 `chunk_gen: outdoor`，由 `outdoor_kit` 选择地貌。
> 所有数字是本机 headless 实测（Godot 4.7.2-stable mono，Forward+，GPU：Intel Arc 140T）。
> 最后一轮复测：2026-10-27。复现命令见第 9 节。

---

## 1. 结论速览

| 层 | `outdoor_kit` | 地形骨架 | 代表元素 | 数据 p99 | 流式 p99 | 活动块 |
|---|---|---|---|---|---|---|
| L8 | `cave` | 洞底 + 洞顶双层高度场，地下河、第九大道、块内竖井 | 岩壁/窄缝、分叉钟乳石、石笋、塌方堆、浮石、发光菌、焦油池、路标 | **1.69 ms** | **5.04 ms** | 25 |
| L93 | `mountain` | 多层 ridged FBM 山体，山脊便道，冰川裂隙 | 雪/岩/碎石/冰、稀疏树木、帐篷（hound/Wretch）、冻尸、风雪、远山剪影 | **2.13 ms** | **5.25 ms** | 25 |
| L404 | `abstract` | 阶梯状色块地表 + 悬浮几何 | 悬浮体块、斜插平面、重复方柱、发光缝、异常色光 | **1.58 ms** | **4.58 ms** | 25 |

数据 p99 取自 `tools/probe_chunk_outdoor.gd` 的 400 块样本，只含 `ChunkData` 生成。
流式 p99 取自 `tools/probe_chunk_perf.gd` 走 5 km 的 745~1010 次真实建块，含网格、碰撞、灯光与构件。

---

## 2. 接入方式

`scripts/core/levels_db.gd` 只给这三层加字段，其它层保持原样：

```gdscript
# L8
"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "cave",

# L93
"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "mountain",

# L404
"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "abstract",
```

`chunk_gen.gd` 按文件名约定加载 `scripts/world/chunk/gen/chunk_outdoor.gd`。
`chunk_streamer.gd` 在 `_populate()` 里看到 `data.has_terrain()` 就走室外分支，
不再建室内地板、吊顶和墙体。

`ChunkData` 新增的室外字段：

| 字段 | 内容 |
|---|---|
| `terrain` | 19×19 绝对世界高度（米） |
| `ceil_terrain` | 19×19 洞顶高度；露天地形为空 |
| `surface` | 19×19 地表类型（岩/雪/冰/碎石/苔藓/河床/抽象色块） |
| `outdoor_kit` | `cave` / `mountain` / `abstract` |
| `water_on` / `water_y` | 静止水面开关与绝对高度 |
| `features` | 岩壁、树、帐篷、悬浮块、切出点等构件 |
| `entity_kind` | 本块实体种类（低概率） |

`to_bytes()` 与 `layout_signature()` 都把高度场、洞顶、地表类型和构件算进去，
所以确定性探针与重复度探针在室外层仍然有效。

---

## 3. 原页依据

### 3.1 Level 8 — Cave Systems

原页：<https://backrooms-wiki.wikidot.com/level-8>

页面把这一层写成「cold, dark, near-infinite karst cave network」，点名了以下结构：

- **The 9th Road**：从 Level 6 入口水池通往 Level 9 的维护路线，穿过「islands of stability」，
  标记间隔「about every 50 metres or so」，路牌写「M.E.G. OUTPOST (8.7 MILES|14 KM)」。
- **Phreatic Tubes / Vadose-stage caves / Breakdown chambers**：承压管状洞、侧向切入的洞道、
  塌顶形成的乱石大厅。
- **Stalagspikes**：钟乳石与石笋在混乱角度上结合，偶发几何形状、郁金香花苞、订书机、带指纹的人手。
- **Floating rocks**：不稳定、不能随便碰的浮石。
- **地下河**：普通水、杏仁水、湖水、突发洪水，以及 95°C 的焦油池「Hands of Tar」。
- **发光菌/细菌**、**light guides**、发蓝光的生物膜；原文强调「Sounds echo louder」「lamps shine dimmer」
  （100 流明的灯只给 12 流明）。
- 温度 10–15°C 到 43°C，焦油 95°C；空气可能缺氧或含硫化氢、氯、氨。
- 实体：Wranglers、蛛形纲、Hands of Tar、Wretches、death rats、deathmoths、smilers 等。

本项目落地的元素：第九大道与 50 米路标、蜿蜒地下河、洞顶/洞底双层高度场、
钟乳石/石笋/石柱、塌方堆、浮石、发光菌与冷色点光、焦油池、岩壁窄缝、
骨骼残骸、切出点、低概率实体。命名区域（Rottnest Jungle、New Movile Cave、
Handyland、The Hive）没有做成独立生物群系，统一由洞穴网络表现；重力异常、
空间回路、Wranglers/蛛形纲没有实现。详见第 8 节。

### 3.2 Level 93 — The Summit

原页：<https://backrooms-wiki.wikidot.com/level-93>

页面写的是「a seemingly baseless mountain alike in appearance to the Himalayan Mountain;
Mount Everest」，并给出：

- 组成「very weak」：Ice、Snow、Sodium、Carbon、低浓度 Iron、Mercury、Arsenic、Bismuth、
  偶尔 Quartz；冰川还含 Dry Ice、Tungsten、Rubidium。
- 冰川会「Scaling / Expanding and Contracting / Absorbing Regions / Solidifying」。
- 树木只在天气周期早期、坡度低于 10° 且面积超过 1█ m² 的平地上出现；
  树种 Silver Birch、Red Oak、Amazon Rosewood、White Spruce。
- 湖泊被标为 DEBUNKED。
- 天气按 Beaufort 级递进：<10 分钟 −9.08°C / 3 级 / 小雪；>2 小时 −88°C 以下 / 12+ 级 /
  强暴风雪、极浓雾、强雷暴、重冰雹；记录最低 −186.94°C。
- 所有已知实体在此死亡，雪里埋着冻尸；红黄帐篷里常有 hounds 与 Wretches（30%）。
- 峰顶有 1/300,000 概率喷发，熔岩速度是常态的 1.9 倍；缺氧会导致 hypoxia。
- 原文写「没有已知出口」，项目 `wiki_db` 与层定义保留「沿山脊下到裂隙，切入 L8」的出口。

本项目落地：连续山脊高度场、雪/岩/碎石/冰分类、山脊便道、稀疏四树种、
帐篷与冻尸、风雪粒子、远山剪影、冷色补光。喷发事件、精确矿物组成、
真正的「无基孤峰」、缺氧/低温玩法没有实现。详见第 8 节。

### 3.3 Level 404 — my dearly fragmented

原页：<https://backrooms-wiki.wikidot.com/level-404>（页面标记 outdated）

原文很短，核心句子：

- 「the planes intersect and bisect and bend」，像「a suffering hard drive」在数据重压下崩溃。
- 「the ground flickers beneath your feet」「the 3d mesh glitches」
  「reality is failing in the most perfect way」「the erroring landscape」。
- 「the skybox」「the sharpest piece of the sky」。
- 「you may find yourself developing a consciousness」；「there's no one else around」；
  「why would you ever want to leave paradise?」。
- 没有正式的 Survival Difficulty，页面标签 `sd-class-0`。

项目层定义补充了「走廊突然截断在半空，超现实几何体互相穿插，同一物件过度重复，
秩序在故障中破碎」。生成器据此落地：阶梯色块地表、悬浮体块/薄板/斜插平面、
过度重复的方柱列、发光缝、暗紫天空与洋红定向光、红/青/紫异常点光、无限暗色底板。
原页没有写的「空间不连续/传送」机制没有实现。详见第 8 节。

---

## 4. 确定性高度场与接缝

### 4.1 采样网格

每块 8 格；每格横向再分 2 段，所以一块的细网格是 16 段 = 17 个采样点。
数组再向四周各多存一圈（-1 与 17），一共 **19×19**。外圈只用于边界法线。

世界细采样坐标用整数索引算：

```gdscript
gx = cx * 16 + (i - 1)
gz = cz * 16 + (j - 1)
wx = gx * (cell / 2.0)
wz = gz * (cell / 2.0)
```

相邻块在共享边上代入同一个整数 `gx/gz`，再做同一次浮点乘法，
得到逐位相同的高度。独立块各自算 `cx*S + k*step` 与 `(cx+1)*S - step`
会引入不同的舍入误差，这里刻意避开。

### 4.2 噪声

所有随机来自 `Grid.hash_u32(seed, ix, iz, salt)` 的快速版本 `Grid.noise01()`。
室外每块要采 361 个点、每点十几层噪声，直接对每个格点做 4 次 FNV 混入
会把数据阶段拖到 6 ms 以上。生成器在第一次 `build()` 时按世界种子预生成
**256×256 的格点随机表**：

- 表由 `Grid.noise01(seed, x, z, SALT_NOISE_TABLE)` 生成，纯整数、跨平台一致。
- 之后每层值噪声只做 4 次静态表查询 + 平滑插值。
- 不同层用 `salt` 偏移表坐标，避免所有层共用同一张图案。
- 256 格周期在雾距内不可见；表只在换种子时重建一次。

`_fbm2()` / `_ridged2()` 把每层值噪声内联展开，
避免 361 点 × 十几层规模下的函数调用开销。

### 4.3 地表分类与接缝

`surface` 也在生成器里按世界坐标分类：

- 山：用相邻细采样算坡度，按坡度/海拔/冰噪声分成雪、岩、碎石、冰。
- 洞穴：按水位、河因子、苔藓噪声分成岩、苔藓、河床。
- 抽象：按所在格的 `Grid.noise01` 分成 A/B/C 三种色块。

边界采样点的邻点在两侧块里都能取到同一批世界高度，
所以坡度与分类也逐位一致。

### 4.4 接缝实测

`tools/probe_chunk_edges.gd` 额外核对每条接缝的：

- 19 个共享边高度；
- 19 个共享边洞顶高度；
- 19 个共享边地表类型；
- 原有门洞数组、墙体开合、门洞可达中心、反向边一致。

三层 200 条接缝实测：

```
level=L8   edges=200 gates=498 terrain=200 max_h_diff=0.000000 bad=0
level=L93  edges=200 gates=498 terrain=200 max_h_diff=0.000000 bad=0
level=L404 edges=200 gates=498 terrain=200 max_h_diff=0.000000 bad=0
```

### 4.5 数据层连通

室外层 `cell_open` 全部为 1、墙体全为 0，边界门洞仍由 `Grid.edge_gates()`
生成，保证接缝探针与连通探针有统一的“门”。玩家真正的阻挡来自高度场、
岩体、树木与帐篷碰撞。50×50 块探针三层都是 100%：

```
level=L8   chunks=2500 cells=160000 reached=160000 (100.00%)
level=L93  chunks=2500 cells=160000 reached=160000 (100.00%)
level=L404 chunks=2500 cells=160000 reached=160000 (100.00%)
```

---

## 5. 三层算法

### 5.1 L8 洞穴（`cave`）

**洞底**

- 一层 64 米波长的值噪声给主起伏（幅度 ±3.5 m）。
- 1.55 米级的高频哈希扰动 ±0.45 m，把洞底打成碎石感；
  用整数全局细采样索引做哈希，共享边逐位一致。
- 地下河：河心与河宽只跟 z 有关，每行算一次；河床下切 1.45 m。
  水位 `CAVE_WATER_Y = -1.25`，低于水位的格点标为河床。
- 第九大道：沿 `x = 4.5 * cell` 的南北向维护通道，宽约 4.8 m，
  压平到 −0.15 m；出生格中心正好落在路上。每 50 米一根路标 + 一盏 0.35 能量的冷光。
- 竖井：18% 的块在内部生成一个圆坑，半径 3.2–5.8 m、深 3.5–6.5 m，
  坑心离块边界至少 2 m。坑完全落在块内，不破坏接缝。

**洞顶**

- `ceil = floor + max(2.35 + noise * 4.4, 3.0)`，最低净高 3.0 m。
- 洞顶渲染降采样到 8×8（3.1 米一格）；洞顶不参与碰撞。
- 洞底渲染也降采样到 8×8，但碰撞由 `_out_floor_collision()` 按 19×19
  全分辨率重建，保证玩家在碎石坡上不会浮起或陷进去。

**构件**

- 岩壁：每块 2 组，每组 2–5 层不规则岩块上下叠起，碰撞用同位球形近似。
- 地面散石：每块 1 颗，半径 0.35–1.20 m；大于 1.05 m 才加球形碰撞。
- 钟乳石 5%/格、石笋 2.5%/格、石柱 0.6%/格（格 = 3.1 m）。
  每个石尖带 ±0.32 倍高度的水平偏移，18% 再从 55% 高度处斜出一根短刺；
  对应原页 stalagspike「grow in chaotic directions / form knots and zigzags」。
- 塌方堆 26%：3–6 块碎石 + 2 块石板。
- 浮石 10%：洞顶与洞底之间漂浮的岩块，无碰撞。
- 发光菌：每块 2 组，冷色自发光 + 一盏 0.8–1.6 能量、6–10 m 范围的点光。
- 骨骼残骸 15%、焦油池 3%、切出点 1.2%、实体 0.8%、补给 9%。

**光照与回声**

- `look_env.gd` 的 LOOK 表给 L8 `exp=1.00`、`amb_mult=4.0`，
  环境光能量约 2.60；`fog_d` 从 0.012 降到 0.006，背景压暗到雾色的 38%。
  原页强调「near-black」，这里提高环境光是可玩性取舍，见第 8 节。
- `Audio._apply_space()` 在 L8 给 `Ambience` 与 `SFX` 总线各挂一个
  `AudioEffectReverb`（room_size 0.86、damping 0.34、wet 0.34、predelay 26 ms），
  离开 L8 时移除。对应原文「Sounds echo louder」。

### 5.2 L93 山巅（`mountain`）

**高度**

```text
h = 14
  + ridged(260m, 2 oct) * 76
  + fbm(108m, 1 oct) * 30
  + fbm(23m, 1 oct) * 4.5
  + fbm(64m, 1 oct) * 12          # 中频岩脊
```

- 山脊便道沿 `x = 4.5 * cell`，把 88% 的高度混到较平滑的版本，
  保证出生点有一条连续可走的带。
- 高海拔处用 ridged 噪声切出窄冰川裂隙，最深 9.5 m。
- 最终 clamp 到 −4..240 m。

**地表**

- 坡度 > 0.72：岩。
- 0.40 < 坡度 ≤ 0.72 且 h < 62：碎石。
- h > 55 且冰噪声 > 0.58：冰。
- 坡度 > 0.52：岩。
- 其余：雪。

**构件**

- 3–8 块碎石/岩块。
- 1–3 面陡直岩壁/冰壁，便道附近跳过。
- 0–4 棵树：只在坡度 < 0.18、海拔 < 48 m 的平地；
  四种程序化树形对应 Silver Birch、Red Oak、Amazon Rosewood、White Spruce。
- 冰棱 35%、帐篷 2%（其中 30% 生成实体，按 7:3 分为 hound 与 Wretch）、
  冻尸 4.5%、冷色补光 20%。
- 切出点 1.2%、补给 9%。雪坡上不刷任何实体：原页写
  「All discovered entities of the Backrooms perish in Level 93」，
  Smilers / Howlers 之类也不会出现，实体只从帐篷里来。

**天气与地平线**

- 420 个 CPUParticles3D 风雪粒子，跟着玩家。
- 远山剪影：半径 360 m、96 段的环形网格，峰高 52–232 m，
  跟随玩家平移（节点 y = 玩家 y − 60），材质双面、无阴影。
  配合雾把 5×5 窗口外的地平线接住。

### 5.3 L404 抽象（`abstract`）

**地表**

- 每个 4.2 m 格一个 ±0.24 m 的小台阶。
- 低频噪声量化成 0.30 m 一档的平台，整体 clamp 到 −1.2..2.4 m。
- 每格按哈希分成 A/B/C 三种单调色块，对应层定义里的 `col_floor` / `col_wall` / `col_ceil`。

**构件**

- 5–9 个悬浮体块：方块、薄板、倾斜方柱，y = 3.5–18 m，带 15°–35° 旋转。
- 1–2 个斜插地表的 `glitch_plane`。
- 22% 的块生成一整排 6–10 根完全相同的方柱（“同一物件过度重复”）。
- 55% 的块在地面叠一个低矮色块。
- 22% 的块生成一道 4 m 高的垂直发光缝。
- 1–3 盏红/青/紫点光；切出点 1.2%、实体 1%、补给 9%。

**天空与光照**

- `look_env.gd` 给 `abstract` 一套暗紫天空、暗红地平线。
- 洋红定向光（energy 0.55、无阴影），LOOOK 表 `amb_mult=1.5`。
- 4000×4000 的暗色底板跟着玩家，y = −1.6，兜住 5×5 窗口外的地平线。

---

## 6. 流式渲染

`chunk_streamer.gd` 的室外分支：

1. **地形网格**：山/抽象地板 16×16 四边形；洞穴地板 8×8，洞顶 8×8。
   每顶点法线由 19×19 邻点中心差分得到，用 `Geom.Builder.tri_n()` 写入。
2. **碰撞**：洞穴地板用 19×19 全分辨率三角形；山脉/抽象直接复用渲染网格顶点。
   洞顶不参与碰撞。岩壁用球形碰撞、帐篷用盒碰撞、树只给高树加干碰撞。
3. **水**：洞穴每块一张静止水面；水位 −1.25 m，材质半透明、低粗糙度、弱水下荧光。
4. **构件**：按材质合并进少量 `Geom.Builder`，最后一次性提交。
5. **灯**：室外灯是 `OmniLight3D`，`shadow_enabled=false`；洞穴菌光/路标光
   在 5×5 窗口内全部可见。
6. **道具/补给/实体/切出点**：道具与补给按 `y` 字段落到地表；
   行走点每块最多 12 个，按固定步长跳着扫；
   实体低概率按块生成，进场时预热本层实体模型；
   切出点每块最多一次，避免卸载重载后反复生成。
7. **窗口**：5×5、`MAX_ACTIVE=25`；室外每帧只卸载 1 块，
   避免一次 `free()` 三块把紧随其后的建块拖慢。

`Geom.Builder` 增加了 `want_uv` 开关与内联的 `tri_n()`：
室外材质都是世界三平面/纯色，不需要 UV；关掉后每块少算三千多次 Vector2 与分支。

---

## 7. 实测数字

### 7.1 确定性

```
level=L8   same_bytes=true seed_diff=true flood=64/64 gates_ok=true
level=L93  same_bytes=true seed_diff=true flood=64/64 gates_ok=true
level=L404 same_bytes=true seed_diff=true flood=64/64 gates_ok=true
```

三组坐标：(0,0)、(3,−2)、(−17,41)；同种子两次构建逐字节一致，换种子不一致。

### 7.2 数据层（400 块，种子 20261026）

| 层 | build avg | p50 | p99 | 签名 p99 | 可走格比例 | 接缝 max_h_diff |
|---|---|---|---|---|---|---|
| L8 | **1.34 ms** | 1.20 ms | **1.69 ms** | 0.59 ms | 98.7% | 0.000000 |
| L93 | **1.77 ms** | 1.67 ms | **2.13 ms** | 0.43 ms | 92.3% | 0.000000 |
| L404 | **1.21 ms** | 1.06 ms | **1.58 ms** | 0.62 ms | 100.0% | 0.000000 |

第一块包含 256×256 噪声表的一次性构建，实测 46–49 ms；p99 已把这块稀释掉。
可走格比例按“坡度 ≤ 1.0 且洞顶净高 ≥ 2 m”粗算。

### 7.3 重复度（45×45 = 2025 块）

| 层 | 块数 | distinct | duplicates | build avg（含签名） |
|---|---|---|---|---|
| L8 | 2025 | 2025 | **0** | 1.675 ms |
| L93 | 2025 | 2025 | **0** | 2.046 ms |
| L404 | 2025 | 2025 | **0** | 1.532 ms |

`layout_signature()` 对室外层混入厘米量化的地形、洞顶、地表与全部构件；
墙体/门洞在三层都是常量，重复度由地形与构件决定。

### 7.4 流式性能（5 km，2 m/帧）

| 层 | 建块 n | 建块 avg | 建块 p99 | 建块 max | 单帧 p99 | 单帧 max | 峰值节点 | 活动块 |
|---|---|---|---|---|---|---|---|---|
| L8 | 1010 | **2.75 ms** | **5.04 ms** | 6.41 ms | 4.70 ms | 6.88 ms | 631 | **25** |
| L93 | 695 | **3.09 ms** | **5.25 ms** | 6.74 ms | 4.18 ms | 7.14 ms | 393 | **25** |
| L404 | 745 | **2.47 ms** | **4.58 ms** | 9.37 ms | 4.06 ms | 9.81 ms | 410 | **25** |

单帧超过 25 ms 的帧数三层都是 0。

分项（累计毫秒 / 建块次数）：

| 层 | data | terrain | collision | features | entity | lights | props | water |
|---|---|---|---|---|---|---|---|---|
| L8 | 1397.5 / 1010 | 502.2 | 297.9 | 457.2 | 56.4 | 14.0 | 18.6 | 19.0 |
| L93 | 1245.0 / 695 | 460.0 | 211.4 | 163.6 | 41.8 | 2.8 | 10.6 | 0.9 |
| L404 | 911.5 / 745 | 499.8 | 228.6 | 119.2 | 39.2 | 13.4 | 13.7 | 1.0 |

L93 的均值 3.09 ms、p99 5.25 ms，距 8 ms 硬指标还有 2.75 ms 余量；
L8/L404 的 p99 分别有 2.96/3.42 ms 余量。L404 单次建块出现过一次 9.37 ms
的离群值（分配器抖动），p99 仍在 4.58 ms。

### 7.5 截图

| 文件 | 视角 | 大小 |
|---|---|---|
| `docs/shots/L8.png` | 洞穴大厅：洞顶石尖、发光菌、湿岩地面与水面 | 672 KB |
| `docs/shots/L93.png` | 山脊：雪坡、暗色岩体、风雪、远山剪影 | 430 KB |
| `docs/shots/L404.png` | 抽象空间：红色悬浮体块、发光缝、异常色光 | 233 KB |

截图工具先 `prewarm(7×7)` 再选点；这是截图路径，不进入正常 5×5 流式窗口。

### 7.6 全层冒烟

`tools/smoke_levels.gd`（36 层 × 3 个种子）：

```
errors: 0
SMOKE OK
```

---

## 8. 已知取舍与遗留

按影响排序：

1. **L8 命名区域没有独立生物群系。** Rottnest Jungle、New Movile Cave、Handyland、
   The Hive 在原页各有一套生态；当前统一由洞穴网络、苔藓、菌光、焦油池表现。
2. **L8 第九大道是直线简化。** 原文是一条穿过稳定岛的维护路线；生成器把它做成
   沿 z 的 4.8 m 宽压平带，每 50 米路标。路线可走、可读，空间变化不如原文。
3. **L8 的物理异常没有实现。** 重力方向变化、空间回路、Wranglers 穿岩、
   蛛形纲群落、Hands of Tar 拖拽都只保留视觉/氛围层。焦油池是深色反光圆盘，
   没有拖拽与 95°C 伤害。
4. **L8 的环境光偏高。** Wiki 写「Normally near-black」，探针与截图需要可读性，
   LOOK 表给 `amb_mult=4.0`（能量 2.60）。这是明确的可玩性取舍。
5. **L8 洞顶/洞底渲染降采样。** 洞顶 8×8、洞底 8×8，碰撞仍 19×19。
   近看洞底会看到 3.1 米级的三角面；雾、水与岩块遮住了大部分。
6. **回声是总线混响。** `AudioEffectReverb` 作用于 Ambience/SFX 两条总线，
   没有按洞穴空间做射线声学；离开 L8 会移除。
7. **L93 没有喷发事件。** 原页的 1/300,000 峰顶喷发、1.9 倍熔岩速度没有实现。
8. **L93 的「无基孤峰」是近似。** 高度场始终有底；远山剪影是跟随玩家的
   环形网格，没有做成流式地形。雾与地平线连续，但玩家走 2 km 后远山图案会跟着走。
9. **L93 的树木是程序化低模。** 四种树种用干 + 八面体/锥形树冠近似，
   没有真实树皮/叶片贴图；稀疏度按原文「只在平地、低温周期早期」收紧。
10. **L93 的低温/缺氧没有独立玩法。** 目前只通过层定义的理智流失与风雪表现，
    没有体温、缺氧条或冻伤。
11. **L404 原页信息很少且标记 outdated。** 生成器的悬浮体块、重复方柱、
    发光缝来自项目层定义的补充描述；原页只写平面相交/对折/弯折、地面闪烁、
    3D 网格故障、天空盒与「developing a consciousness」。
12. **L404 没有空间不连续机制。** 原文与项目描述都提到走过去看到另一片区域；
    当前是连续高度场 + 悬浮几何，没有传送/重排/意识玩法。
13. **L404 的悬浮几何多数没有碰撞。** 玩家可以穿过高处的体块；
    只有低于 3 m 且尺寸大于 2 m 的块加了盒碰撞。
14. **噪声表是 256×256 周期。** 低频层在 2 km 内不会重复；高频层在
    1.6–3.3 km 处可能看到同一图案。雾距内不可见。
15. **GPU / 1080p 未测。** 本报告的数字是 headless 脚本侧耗时；
    截图在 Arc 140T 上 1600×900 渲染，没有做帧率统计。
16. **截图工具会突破 25 块上限。** `prewarm(7×7)` 一次建 49 块，
    只用于截图/探针；正常游玩仍走 5×5 窗口。
17. **L8 实体按块生成是低概率补充。** 层运行时仍会用 `walk_pts` 按 `def.entities`
    刷环境实体；两者叠加后的总量受 7 只上限与流逝回收约束。

---

## 9. 复现命令

```bash
GODOT="E:/Programz/Godot/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe"

# 确定性（3 组坐标 × 双次构建 × 换种子）
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd -- --level L8
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd -- --level L93
"$GODOT" --headless --path . --script res://tools/probe_chunk_determinism.gd -- --level L404

# 接缝（200 条，含高度/洞顶/地表）
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd -- --level L8
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd -- --level L93
"$GODOT" --headless --path . --script res://tools/probe_chunk_edges.gd -- --level L404

# 数据层耗时与接缝（400 块）
"$GODOT" --headless --path . --script res://tools/probe_chunk_outdoor.gd -- --level L8 --n 400
"$GODOT" --headless --path . --script res://tools/probe_chunk_outdoor.gd -- --level L93 --n 400
"$GODOT" --headless --path . --script res://tools/probe_chunk_outdoor.gd -- --level L404 --n 400

# 重复度（45×45 = 2025 块）
"$GODOT" --headless --path . --script res://tools/probe_chunk_uniqueness.gd -- --level L8 --side 45
"$GODOT" --headless --path . --script res://tools/probe_chunk_uniqueness.gd -- --level L93 --side 45
"$GODOT" --headless --path . --script res://tools/probe_chunk_uniqueness.gd -- --level L404 --side 45

# 连通（50×50 = 2500 块 / 160000 格）
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L8
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L93
"$GODOT" --headless --path . --script res://tools/probe_chunk_connectivity.gd -- --level L404

# 流式性能（走 5 km）
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L8
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L93
"$GODOT" --headless --path . --script res://tools/probe_chunk_perf.gd -- --level L404

# 截图（需要渲染后端，不加 --headless）
"$GODOT" --path . --resolution 1600x900 -s res://tools/shot_levels.gd -- \
  --levels L8,L93,L404 --seed 20240928 --out docs/shots

# 36 层冒烟
"$GODOT" --headless --path . --script res://tools/smoke_levels.gd
```

---

## 10. 文件清单

| 文件 | 作用 |
|---|---|
| `scripts/world/chunk/gen/chunk_outdoor.gd` | 三层地貌生成器、噪声表、特征布置 |
| `scripts/world/chunk/chunk_data.gd` | 高度场/洞顶/地表/构件字段与签名 |
| `scripts/world/chunk/chunk_grid.gd` | 快速格点哈希 `noise01` / `noise_u32` / `mix32` |
| `scripts/world/chunk/chunk_streamer.gd` | 室外地形网格、碰撞、水、构件、灯光、实体 |
| `scripts/world/geom.gd` | `want_uv` 开关、内联 `tri_n`、快速提交 |
| `scripts/world/look_env.gd` | 洞穴/山巅/抽象的天空、日光、雾与环境光 |
| `scripts/core/audio.gd` | L8 洞穴混响 |
| `scripts/core/levels_db.gd` | 三层接入字段 |
| `tools/probe_chunk_outdoor.gd` | 室外数据耗时、接缝、确定性、可走性 |
| `tools/probe_chunk_edges.gd` | 接缝门洞 + 高度/洞顶/地表 |
| `tools/probe_chunk_determinism.gd` | 分层确定性 |
| `tools/probe_chunk_live.gd` | 运行时建块/卸载/慢块日志 |
| `tools/shot_levels.gd` | 室外相机眼高与天空可见性修正 |
| `docs/OUTDOOR.md` | 本文 |
