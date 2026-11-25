# The Backrooms

Godot 4 工程（4.7，Forward+）。这是一个以**切入与切出**为主题的后室游戏，不是密室逃脱：
没有"从门到门找钥匙"的流程，核心玩法是在非线性的无限空间里边走边观察——
世界会在你背后改变，墙面偶尔会出现显示错误般的**明灭切出点**，穿过去就是另一层。
所有层级规则、实体危险程度、物品分布以英文 Backrooms Wiki（Wikidot）为准。

## 架构：什么该做成场景，什么该用代码生成

这条界线是踩过坑之后定下来的，改东西前先读这里。

### 地图：程序化生成（代码），不做场景

层级是**种子化随机**的（同一个种子每次生成一样），一层有几千个网格块。
手工摆节点做不到种子化，也会把编辑器拖死。这部分保留在
`scripts/world/level.gd` 的 `_gen_*()` 里。层级参数是**数据表**，改
`scripts/core/levels_db.gd` 就行，不用碰代码。

### 静态内容：做成场景（可视化编辑）

玩家、UI、形状固定的道具，都必须是 `.tscn`：

| 场景 | 说明 |
| --- | --- |
| `scenes/player/player.tscn` | 玩家（碰撞体/相机/手电/手持物挂点） |
| `scenes/props/*.tscn` | 合成台、货架、床、售货机、电脑、灭火器挂架、下水道爬梯、旋转木马 |
| `scenes/entities/*.tscn` | 人形实体（4 种）的**视觉子树** |
| `scenes/pickups/pickup.tscn` | 掉落物骨架（碰撞体 + 自转挂点） |
| `scenes/ui/*.tscn` | 6 套界面（hud / inventory / menus / writer / chat / settings） |

脚本**不自己 new 这些节点**，只按路径引用；同时保留"场景里没有就代码生成"的
回退路径，这样脚本单独 `new()`（测试工具、烘焙器）也不会炸。

### 掉落物：骨架进场景，外观按数据配

`scenes/pickups/pickup.tscn` 里只有**固定结构**（碰撞球 + 自转挂点 + 脚本）。
物品网格的形状（flat/bottle/can/key/device/coin/tool/box 共 8 种）和颜色
由 `Items.get_def(item_id)` 决定，属于**数据驱动的每实例外观**，一个场景装不下，
所以留在 `pickup.gd` 的 `configure()` 里按实例配。`Pickups.spawn()` 改为实例化场景。

### 什么时候**不该**做成场景

判定标准只有一条：**两次 build 出来的外观一样不一样**。
注意别被"假随机"骗了 —— 有些代码写着 `randi()` 但只用在**材质缓存键**上，
颜色本身由 `kind` 决定，那种是确定的、可以烘。

真实例随机外观的例子：

| 对象 | 随机的是什么 |
| --- | --- |
| 实体 `_build_ghost()`（幽灵） | `spr.texture = _ghost_tex(randi(), base)` —— **每只贴图不同** |
| `ExitDoor` | `glyphs = Props.glyph_text(rng, 3)` —— 字形字符串随机 |
| `WindowEntity` | `view_col = ... if randf() < 0.5` —— 颜色随机 |

**假随机**（可以安全烘）：
`Geom.plain_material("hskin:" + kind + str(randi() % 4), skin)` ——
`randi()` 只是让缓存键不同，`skin` 由 `kind` 完全决定。

### 已经烘好的实体

`scenes/entities/{faceling,partygoer,skinstealer,wretch}.tscn` ——
这四类的几何与配色由 `kind` 完全决定，所以烘了。
**只烘 `body_root`（视觉子树）**，碰撞体和行为仍在 `entity.gd` 里。
`_build_humanoid()` 场景优先，找不到才代码生成。

幽灵类（smiler / thing7 / thing8）**故意不烘**：它们的贴图每实例随机，
烘了会把所有幽灵固定成同一张脸。

### 已判定**不烘**的

| 对象 | 原因 |
| --- | --- |
| `trade` UI | `_rebuild()` 每次清空并重建整个界面，没有静态骨架 |
| `computer` UI | `close_all()` 会 free 掉所有子节点（含 `layer_root`），每次打开完全重建 |

### 变体模式：一个场景覆盖多种风格

以门为例。`ExitDoor` 有 **14 种风格**（metal/wood/staff/house/glyph/stall/iron/
cave/train/glass/gate/poolslide/library/wish），但**几何完全一样**
（门框 3 块 + 门板），风格只改**门板颜色**和**附加标签**。

所以做法是：

1. 几何烘进 `scenes/props/exit_door.tscn`（门框 + 门板 + 碰撞体）
2. 风格做成脚本变量：`@export var style`、`@export var target`、`@export var locked_key`
3. 实例化后调 `apply_style(rng)` 设颜色与标签

`Props.exit_door()` 就是"实例化场景 → 设风格 → 返回"。自检确认：
**14 种风格用到 1 个场景、得到 14 种不同颜色**；`glyph`/`staff`/`stall`
各带 1 个标签，其余 0 个。

这也解决了"随机字形"的问题：`glyph` 的字形**不在场景里**，而是实例化时
按 rng 生成 —— 几何固定、随机部分留给脚本。

### 道具清单：13 个已烘 / 11 个故意不烘

已烘：`crafting_table`、`shelf`、`bed`、`vending`、`computer`、
`ext_mount`、`sewer_ladder`、`carousel`、`exit_door`（14 风格变体）、
`sign`（高度变体）、`wall_mark`（符号变体）、`sticky_note`（文字变体）、
`sewer_grate`（序号参数）。

**不烘的 11 个及原因**：

| 原因 | 工厂 | 为什么 |
| --- | --- | --- |
| **几何随参数变**（网格尺寸本身变） | `container(size,col)`、`small_pool(size)`、`escalator_step(w,steps)`、`shelf_row(n)`、`passage(w,h,col)` | 一个场景装不下任意尺寸/排数 |
| **随机几何** | `manhole(rng)`（旋转）、`fire_patch(rng)`、`glitch_cube(rng)`（尺寸）、`treehouse(rng)`、`furniture(kind,rng)` | 需先决定"随机是否可接受被固定" |
| **视角随机** | `window_entity()` | `if randf()<0.5` 决定窗外是白天还是夜 |

第一类也能收编，做法同门/路牌：**几何烘基准版 + `@export` 尺寸参数
+ 实例化后 `apply_*()` 缩放**。但 `container`/`passage` 的尺寸是连续值，
缩放会拉伸贴图，所以优先保持代码生成。

### 烘焙工具

`.tscn` 不要手写（`ExtResource` id / `owner` / 变换很容易写错）。
用 `scenes/_bake.tscn` 让 Godot 自己打包：

```
godot --headless --path . scenes/_bake.tscn -- --only player
godot --headless --path . scenes/_bake.tscn -- --only ui
godot --headless --path . scenes/_bake.tscn -- --only all
```

两个必须注意的点：

1. **内部类没法作为独立脚本存进 .tscn。** `props.gd` 里的 `class CraftingTable`
   会被序列化成**空的子资源**，场景在编辑器里没有行为。所以要先把内部类抽成
   `scripts/props/*.gd` 独立文件。
2. **节点名要有意义。** 代码 `new()` 出来的节点叫 `@CharacterBody3D@2`，那种名字
   在编辑器里没法认，可视化编辑等于白搭。烘焙器会给玩家和道具重命名；
   UI 目前还是自动名（待办）。

## 运行

1. 用 Godot 4.7 或更高版本打开本目录（project.godot）。
2. 按 F5 运行。

打包导出：Project → Export，按平台模板导出即可。没有外部素材依赖，全部资源程序化生成。

### 在终端里跑（Windows）

下面的命令**假设 `godot` 已经在系统 PATH 里**。如果你没配过 PATH，直接用完整路径，
并把 `GODOT` 换成你自己的 exe 位置（本工程开发时用的是）：

```powershell
$GODOT = "E:\Programz\Godot\Godot_v4.6-stable_mono_win64\Godot_v4.6-stable_mono_win64_console.exe"
cd "F:\Projectsz\THE BACKROOMS\Backrooms-main\Backrooms-main\game-godot"
```

要点：

- 用 **`_console.exe`**，它会实时把输出打到终端；另一个 exe 不带控制台。
- **必须先 `cd` 到 game-godot 目录**，因为 `--path .` 的 `.` 指当前目录。
- PowerShell 里调用带空格的路径要用 `&`，即 `& $GODOT --headless ...`。

### 关于「Failed to load script ... Parse error」

这个报错在旧版工程里会出现，原因是 Godot **4.4 起把「从 Variant 值推断类型」
（`var x := <Variant>`）从警告升级成了硬错误**，4.3 时不报。工程已经逐处改成显式类型，
另外在 `project.godot` 的 `[debug]` 里把 `gdscript/warnings/inference_on_variant`
固定为 Warn，避免以后再踩。若你本地仍看到该提示，先删掉 `.godot/` 缓存再打开工程。

工程自带几个开发自检脚本（`--` 之后是本脚本自己的参数）：

```
& $GODOT --headless --path . --script res://tools/check_scripts.gd   # 纯语法检查
& $GODOT --headless --path . --script res://tools/smoke_levels.gd    # 29 个层级能否真实生成
& $GODOT --headless --path . --script res://tools/smoke_play.gd      # 玩家 + 40 件物品跑一遍
& $GODOT --headless --path . --script res://tools/tex_preview.gd     # 导出贴图预览图
& $GODOT --headless --path . --script res://tools/scan_models.gd     # 扫描 assets/models 的模型尺寸
& $GODOT --headless --path . --script res://tools/fetch_textures.gd  # 下载 CC0 贴图
```

> 注意：`--script` 模式下 Godot **不注册 autoload 也不注册 class_name**，
> 所以 `smoke_levels.gd` / `smoke_play.gd` / `check_scripts.gd` 有时会误报
> "Identifier not found: L/Game/Geom"。判断工程是否完好，请以
> `& $GODOT --headless --path . --import` 的输出（应为空）加上正常启动为准。

截图（看真实渲染效果，输出到 `user://shot_<层>.png`）：

```
& $GODOT --path . --resolution 1600x900 --scene res://scenes/_shot.tscn -- --levels L0,L10,L37
& $GODOT --path . --fullscreen --resolution 1920x1080 --scene res://scenes/_shot.tscn -- --levels L0
```

## 画面与材质

贴图有两种来源，`Geom` 会**优先用真实贴图**，没有就退回程序化生成：

1. **程序化 PBR**（默认，版权 100% 干净）：`Geom.surface()` 生成 512×512 的
   albedo + 法线 + 粗糙度三张图，无缝平铺，图案包括黄壁纸、办公地毯、矿棉板吊顶、
   瓷砖、混凝土、沥青、木护墙板、砖墙。
2. **真实 CC0 贴图**：放到 `assets/textures/<表面>/{albedo,normal,roughness}.png|jpg` 即可自动启用。
   用下面这条命令从 ambientCG / Poly Haven 批量下载（两家都是 **CC0 1.0**：可商用、免署名、
   允许把原始文件放进游戏；许可见 https://docs.ambientcg.com/license/ 与
   https://polyhaven.com/license ）：

```
& $GODOT --headless --path . --script res://tools/fetch_textures.gd
& $GODOT --headless --path . --script res://tools/fetch_textures.gd -- --size 4K --only wallpaper,ceiling
& $GODOT --headless --path . --script res://tools/fetch_textures.gd -- --source polyhaven
```

下完重启编辑器让它导入即可。

**版权注意**：只用 CC0 / 公有领域素材。ambientCG、Poly Haven、3DTextures.me 是 CC0；
而 FreePBR 免费档禁止商用、textures.com 禁止用于开源项目、Pixabay/Pexels 禁止把原图单独再分发。
另外**不要用 AI 生成图**做最终素材：纯 AI 输出的可版权性在多数国家还不确定。
引入素材后请在 `CREDITS.md` 登记来源与许可。

## 引入外部 3D 模型

### glb 不导入也能用：GLTFDocument 运行时回退

**这是接入外部模型的关键机制。**

Godot 的 glb/gltf 导入器**只在编辑器里注册**。非编辑器运行时（headless 跑测试、
导出的游戏）加载一个还没生成 `.import` 的文件会直接报
`No loader found for resource: ...glb`。

但 `GLTFDocument` / `GLTFState` 是**运行时类**，可以绕开导入管线现场解析：

```gdscript
var doc := GLTFDocument.new()
var state := GLTFState.new()
doc.append_from_file(path, state)      # err = 0 表示成功
var node := doc.generate_scene(state)  # 得到真节点
```

`models.gd` 的 `_gltf_state()` / `_instantiate_gltf()` 就干这个，
`has()` / `spawn()` / `get_aabb()` 都加了这条回退。

**两个必踩的坑**（都踩过并修了）：

1. **`GLTFDocument` 和 `GLTFState` 必须成对缓存。**
   只缓存 state、每次拿一个新 doc 去 `generate_scene()`，会得到**空节点（0 网格）**——
   state 是绑定在产生它的那个 document 上的。
2. **贴图目录要一起复制。** Kenney 的 glb 用相对 URI 引用
   `Textures/texture-*.png`，只复制 `.glb` 会满屏
   `Can't open file from path ...Textures/texture-a.png`。

好处：**新增模型零等待**，不需要先在编辑器里导入一遍。

### CC0 模型来源（已接入）

| 来源 | 内容 |
| --- | --- |
| [Poly Haven](https://polyhaven.com/) | 家具/工业件 `.gltf` |
| [backrooms builder kit](https://opengameart.org/content/backrooms-builder-kit) | 模块化墙/地/顶/踢脚线/楼梯/吊灯 **26 件**，恐怖旅馆用它搭 |
| [Kenney](https://kenney.nl/assets/category:3D) | **18 个角色** + 280 个道具 |

**Kenney 直链怎么拿**：下载按钮是 JS 生成的，但真实 zip 直链就写在页面的
`#inline-download` 区块里，形如
`https://kenney.nl/media/pages/assets/<slug>/<hash>/kenney_<slug>.zip`。
`tools/fetch_kenney.ps1` 会自动抠出来下载。

已接入的 Kenney 包：`blocky-characters`（角色）、`survival-kit`（桶/箱/床铺）、
`food-kit`（食物）。放在 `assets/models/imported/kenney/`，前缀 `char_`/`prop_`/`food_`，
**按文件名直接引用**：

```gdscript
ModelsDB.spawn("char_character-a")   # 角色（实体/玩家外观）
ModelsDB.spawn("prop_barrel")        # 道具
```

不用在 `CATALOG` 里逐条登记——`_resolve_path()` 会回退到 `imported/kenney/<名字>`。

### 用户提供的模型（`assets/models/imported/user/`）

放在工作区 `素材\` 里的 glb，**按文件名直接引用**（`_resolve_path` 回退到 `imported/user/`）：

| 逻辑名 | 来源 | 用途 |
| --- | --- | --- |
| `user_partygoer` | `partygoer_entity_67_remake_backrooms.glb` | 派对客实体（**优先于** Kenney 通用角色） |
| `user_smiley` | `smiley_for_the_backrooms.glb` | 笑魇实体（**优先于**随机程序化贴图） |
| `user_skinstealer` | `escape_the_backrooms_skinstealer (1).glb` → 减面 0.35 | 剥皮者实体 |
| `user_player` | `hazmat_guy_-_backrooms_explorer.glb` → 减面 0.12 | 玩家/远程形象（防化服探索者） |
| `user_crt` | `crt_monitor_.fbx.glb` | **台式电脑道具的外观**（替换场景里 5 个程序化网格） |
| `user_hotelhall` | `hotel_hall.glb` → 减面 0.08 | 酒店大厅 |
| `user_parking` | `underground_parking (1).glb` | 地下停车场 |
| `user_car` | `2022_ford_kuga_phev_st-line.glb` → 减面 0.25 | 车辆 |
| `user_house94` | `true_level_94_house.glb` → 减面 0.6 | Level 94 房子 |
| `user_office` | `free_loft_18_mini_office_v.optimization.glb` | 办公室 |
| `user_map` / `user_neon` | `backrooms_map_packed_blender_3.2.0.glb` / `neon_fun.glb` | 装饰 |

### 用户模型进生成器（`_place_real_props` 的配方）

这些大件已按层型挂进各层的道具配方：

| 模型 | 出现在 | 缩放 | 实测尺寸 |
| --- | --- | --- | --- |
| `user_car` | city / suburb / field（室外层，取代 Kenney 卡通车当主车） | 0.021 | 4.49 m |
| `user_office` | L1 / L4 / L11 / L33 | 0.42 | 8.02 m |
| `user_parking` | L2 / L3 / L6 / garage | 0.25 | 30.5 m |
| `user_hotelhall` | L5 | 0.066 | 40.0 m |
| `user_house94` | L94 | 0.035 | 16.4 m |
| `user_neon` | L11 / L9 / L37 / LEX | 1.0 | 5.11 m |

缩放系数同样写在 `ModelsDB.SCALE_FIX` 里，**按实测尺寸反推**。

### 缩放的教训：**按实测高度反推，别按 AABB 猜**

实体模型不是按"米"导出的，尺寸差异极大。第一版按 AABB 的 x 尺寸估系数，
结果剥皮者高了 **4.78 米**、派对客只有 **1.24 米**。

正确做法：先用 1.0 跑一遍，用 `tools/diag_entities.gd` 量出**实际高度**，
再按 `目标高度 / 实测高度` 算系数。自检现在会直接打印高度并校验：

| 模型 | 系数 | 实测 |
| --- | --- | --- |
| `user_partygoer` | 1.16 | 1.99 m |
| `user_smiley` | 0.62 | 1.79 m |
| `user_skinstealer` | 0.16 | 2.19 m |
| Kenney 角色 | 0.74 | 2.00 m |

**配套的坑**：`setup()` 里 `body_root.scale = Vector3(s,s,s)` 是**赋值**，
而 Kenney 那条路会把 `body_root` 直接替换成模型节点 —— 赋值会把模型自己的归一缩放
冲掉（表现是"改了系数没反应"）。必须改成**相乘**。

（自检里量高度还有个小坑：实体没加进场景树，`global_transform` 是单位矩阵，
会量到未缩放的原始尺寸。得沿节点链手动累加局部变换。）

**大件必须先减面**——原始模型面数过高：

| 模型 | 原始 | 减面后 |
| --- | --- | --- |
| `hazmat_guy`（玩家） | 34 MB / **96 万三角面** | 5.9 MB |
| `hotel_hall`（大厅） | 90 MB / **184 万三角面** / 603 m | 7.1 MB |
| `ford_kuga`（车） | 22 MB / 15.7 万 | 6.8 MB |
| `level_94_house` | 3.9 MB | 1.6 MB |

用 `tools/decimate_user_models.ps1`（内部调 `tools/decimate_glb.py`）：
Blender 的 Decimate 修改器减面 + 贴图缩到 1K JPEG 重嵌。

**关键：减面前必须先合并网格。**
有些模型（`rec_room_-_backrooms_level_4.glb`）是**几万个独立小对象**拼起来的
（实测 45000+ 个 `Object_xxxxx`）。如果给每个对象单独加 Decimate 修改器，
就是几万次 `modifier_apply` —— 实测跑了 **49 分钟 CPU 还卡在导入阶段**。
`decimate_glb.py` 现在检测到网格数 > 8 就先用 `object.join()` 合并成一个，
再减一次面，快几个数量级。

### 统一管理（models.gd）
工程共接入 **约 370 个 CC0 模型**，通过 `scripts/world/models.gd` 管理：

- 逻辑名 -> 模型 的映射（`ModelsDB.CATALOG`），带**缩放修正表**（有些模型是"整套货架"，
  实测 11×21×5 米，不修正会顶穿房间）。
- `ModelsDB.spawn_with_collision(name)` 返回带盒状碰撞的容器，直接 `add_child` 即可。
- **找不到模型时返回空，调用方自动回退到原来的程序化方块**——所以素材没下载也能跑。
- `level.gd` 的 `_place_real_props()` 按层型撒道具：室内撒垃圾桶/纸箱/警示牌/灭火器/盆栽，
  办公层加桌椅货架，管道层加风管配电箱，室外层加路障和车。

补充下载（`--only` 可只下某组）：

```
& $GODOT --headless --path . --script res://tools/fetch_models.gd -- --size 1k
& $GODOT --headless --path . --script res://tools/fetch_models.gd -- --only furniture,props
& $GODOT --headless --path . --script res://tools/fetch_models.gd -- --only industrial,nature
```

> **Kenney 的下载链接是页面 JS 动态生成的，脚本抓不到。** 需手动下载
> [Car Kit](https://kenney.nl/assets/car-kit) 后解压到
> `assets/models/vehicles/kenney_car_kit/`（里面要有 `Models/GLB format/*.glb`）。
> 它是**低模卡通**风格，与 Poly Haven 的写实 PBR 不同，所以只当停车场/郊区远景点缀，别放近景。

量尺寸（用来和层级网格对齐）：

```
& $GODOT --headless --path . --script res://tools/scan_models.gd
```

### 用 Blender 转换只有 .blend 的素材

Poly Haven 等站的 `.blend.zip` 包里**只有 .blend + 外挂贴图，没有 glTF**，
Godot 读不了 .blend（需要本机装 Blender）。工程带了转换工具：

```
# 单个转换
blender --background --factory-startup --python tools/convert_blend_to_glb.py -- \
    <in.blend> <out.glb> <textures_dir> 1024

# 批量（把工作区所有 *.blend.zip 转成 assets/models/imported/<name>/<name>.glb）
powershell -NoProfile -ExecutionPolicy Bypass -File tools/import_blend_packs.ps1
```

脚本做了三件关键的事（缺一不可）：

1. **重映射贴图路径**——zip 里的贴图是外挂的，不重映射 Blender 找不到图，
   导出的 glb 会只有几何没有贴图（日志里是 `has no size and cannot be exported`）。
2. **导出前 `pack_all()`**——不打包的话 glTF 导出器拿不到图数据。
3. **把贴图缩到 1K 并转 JPEG**——原始 4K 贴图内嵌进 glb 会让单个模型到 **250MB**，
   降到 1K+JPEG 后是 **约 1MB**（实测：垃圾桶 252MB → 1.25MB）。

> 注意：如果素材在 Poly Haven 上也有 **glTF 版本**（1K 贴图、体积小），
> 直接用 `tools/fetch_models.gd` 下 glTF 更省事；Blender 管道留给
> **只有 .blend 的素材**。

画面相关的实现要点：

- 平铺尺寸按真实比例：壁纸 1.2 米、矿棉板 1.2 米、地毯 2 米一张贴图，
  所以走近不会变成马赛克；过滤用线性 + 各向异性（`project.godot` 里设了 8×）。
- 环境加了 SSAO、曝光/对比、以及按真实尺寸的平铺，避免整屏糊成一片。
- 窗口缩放：`window/stretch/mode="canvas_items"` + `aspect="expand"`。
  **不要**把 `window_width_override` 设成和 viewport 一样大——那样全屏时 3D 画布会固定在
  1280×720 再被放大，看起来"视野特别小"。

## 收录层级（29）

Level 0–11（0 黄色房间 / 1 可居区 / 2 管道 / 3 电站 / 4 空办公室 / 5 恐怖酒店 /
6 熄灯 / 7 深海恐惧 / 8 洞穴 / 9 郊区 / 10 麦田 / 11 不夜城）+ Level 37、Level 94、
The Hub、Level Fun、Level !，以及著名层级：
Level 21 编号之门（八扇带编号的门，通往随机层级）、Level 33 无尽购物之旅
（地下水池与货梯）、Level 93 洞窟山（比丘泥人雷或）、Level 189 洗手间
（《Escape the Backrooms》同款）、Level 283 游乐之地（旋转木马与糖果架）、
Level 388 永昼落日、Level 404 我深深地破碎（红色故障立方体会闪现错乱）、
Level 666 地狱欢迎你（恶魔出没，它知道你干了什么）、Level 810 终末机场候机厅、
Level 906 浮空树屋、「终点」The End（伪装的图书馆终端）、Level 3999 真正的结局
（完成意愿清单即可回家）。

进出方式逐条按 Wiki：明灭墙切出、未上锁的门（L2）、电梯与楼梯（L3–L5）、锅炉房（L5）、
深色木门（L5→9）、听声摸黑走到楼梯（L6→7）、海底洞穴与水下木门（L7）、掉穿地板（L8→9）、
沿街牌/土路步行（L9/L10→11）、枢纽厅钥匙门与地洞（Hub/94）、员工通道（Fun→4）等。
"可能"发生的出口带概率判定，不是 100%。

## 切出点（本作核心机制）

- 随机生成在较暗的位置、随机消失；你移开视线它老化得更快（Wiki：出口会在无人注视时消失）。
- 外观是 z-fighting 式高频闪烁：两张错位贴片 + 着色器故障，
  图样随**观察者位置 / 朝向 / 移动速度**变化。
- 穿过即**黑屏一下**切换层级；一般无音效无粒子（入水切出是例外，带深蓝过场）。
- Level 11 的切出点按 Wiki 通向几乎任意层级；Level ! 的通向随机层。

## 系统一览

- 理智（Sanity）：黑暗、实体注视、幻听层级会侵蚀；杏仁水、杰瑞、Level 37 泻盐水、枢纽厅能恢复。
- 生命 / 饱食 / 体力（疾跑）、感染（派对客抓咬，皇家口粮压制）、增益（超级杏仁水）。
- 物品：全部 Wikidot 编号物件——Object 1 杏仁水、Object 2 层级钥匙、Object 13 办公终端、
  Object 15 火盐、Object 16 皇家口粮、Object 19 水枪（浇灭小火苗）、
  Object 44 腰果水、Object 48 液态痛苦、Object 74 跃迁果（吃下随机瞬移）、
  Object 77 便携式收音机（杂音越响离切出点越近）、
  Object 93 便携式计算机、Object 100 超级杏仁水；说明栏盖有"后室物品 Object N"标志。
  另有瓶装饮用水（补水回血）与消防斧（近战利器）。
- 现实世界物品：
  - **纸和笔**：写纸条，可以丢给别人看；
  - **便签纸**：写完贴在墙上指路；
  - **笔记本**：随手记东西，内容随存档保存；
  - **多色粉笔 / 马克笔**：在墙上画箭头、X、O 标记（按 R 换图形，颜色随机），探路不迷向；
  - **灭火器**：扑灭燃烧瓶/火盐留下的火焰，喷实体一脸也能逼停它；墙上挂的可以直接取下；
  - 桌椅、板凳、长凳、床头柜、床等家具（床可以记录重生点）；
  - 街道上有井盖，个别能掀开——顺梯子下去是一条小下水道，里面有补给（也可能有别的东西）。
- 合成（Minecraft 式）：物品栏 2x2 / 合成台 3x3（**E 打开**）+ 配方书。
  杏仁水 + 雷管 / 火药 / 炸药 → **杏仁水炸弹**（迸溅杏仁水，驱散大多数、杀死部分实体）；
  酒精 + 布料 → 燃烧瓶（需打火机）；驱笑剂、火盐提纯、炸药捆等。
- 现实物品：喷雾器（装杏仁水/液态痛苦/腰果水使用）、打火机、酒精、绷带、布料、塑件等。
- 负重与手提：全身超过 8kg 开始变慢，越重走得越慢、疾跑掉体力越快。
  两只手力量不一样：右手能单手提 13kg，左手 9kg，同一件东西可能右手能拎、左手只能双手抱。
  背包从背上卸下时里面的东西跟着一起走：空包单手拎得动，装几罐油漆就要双手，再重只能背着。
  手持物按真实尺寸显示，大件会往下沉一点，不挡准星。
- 现象（Phenomena）：Level 0 会突发**全层灯灭**（黑暗中笑脸会摸出来）；各层深处会
  不时传来**远处的怪声**（尖叫、拖拽、咚咚、小孩哭、电话铃，纯氛围）。
- 实体（新增）：地狱之子（Level 666 的恶魔）、怀德梅之脸（天使般游移的面具）、
  \"哈客\"（Level 404 的侦测怪）、木傀儡（Level 906 的无害人偶）。死亡飞蛾分清雌雄：
  **只有雌蛾会追人喷酸**，雄蛾只围着灯转。
- 实体（危险程度按原文）：笑魇（**躲在暗处**、被光源引出、手电照脸会激怒它、
  把亮着的东西扔出去能把它引走、驱笑剂可退）、死亡飞蛾（雌蛾吐酸）、肢团、
  暗行者（你看它它停、怕杏仁水）、杰瑞（摸摸回复理智）、猎犬、无面灵（温顺，记仇）、
  窃皮者（拟人呼救）、痉挛者、**派对客（成年男子战力，徒手可以打赢）**、窗户（Entity 2）、
  Level 94 夜间动画生物、Level ! 实体潮（灯下安全）。
- 据点与交易：M.E.G. 阿尔法基地（L1）、B.N.T.G. 商人之堡（L1）、汤姆餐馆（L1）、
  办公市场（L4）、谷仓庇护所（L10）、首都城区与新时报广场（L11）。
  B.N.T.G. 只收自己的货币**冲压币（presses）**，其他点以物易物；过路人按规矩可以换。
- 电脑与手持设备：老式台式机（E 使用）和手机 / 平板 / 笔记本 / Object 93（手持物开机）。
  多种界面：ReactOS 风、Win95 风、Haiku 风、KolibriOS 风、经典 Mac 风、FreeDOS 纯命令行、
  B.u.R.S（Object 93）、PocketOS（手机平板）。内含**游戏内资料库**（层级/实体/物品/组织摘要 +
  一键打开 Wikidot 原文）、终端（FreeDOS 命令行可 PAGES/READ/OPEN）、记事本、手机电筒。
- 多语言：中文 / English（设置或 /lang）。
- 键位绑定：设置 → 按键，全程可改。
- 亮度：伽马滑杆。
- 难度：和平 / 简单 / 普通 / 困难；模式：生存 / 创造（飞行+免伤）/ 观察者（穿墙隐身）。
- 终端命令（T 打开，/ 开头）：help gamemode difficulty give level tp heal feed sanity
  kill seed list kick time clear lang。
- 联机（类 Minecraft Java 直连）：创建房间 = 主机，其他人 **直连 IP:端口**（默认 25565，
  上限 1024 人）；单机中可在暂停菜单"对局域网开放"。聊天同屏、命令带权限。
- 存档：自动存档（每分钟 + 切层），主菜单"继续游戏"。

## 默认键位

| 键 | 功能 |
| --- | --- |
| WASD / 方向键 | 移动 |
| Shift | 疾跑（消耗体力） |
| Space | 跳跃 |
| **Ctrl** | **蹲下** |
| **鼠标右键** | **互动（开门、拾取、开合成台/电脑、躲进柜子）** |
| **鼠标左键** | **使用物品（空手 = 挥拳）** |
| **E** | **物品栏（含 2×2 随身合成）** |
| **F** | **左右手切换** |
| G | 投掷 |
| T | 聊天 / 命令 |
| Z | 手电筒（Level 6 无效） |
| R | 切换墙标记图形（拿粉笔/马克笔时） |
| Q | 丢弃手中物品（亮着的光源丢出去能把笑魇引走） |
| V | 飞行开关（创造/观察者） |
| P | 玩家列表 |

## 真实性说明

- Wikidot 英文站没有 Level 188 页面；窗户作为实体 Entity 2 单独存在，本作照此处理。
- 层级钥匙（Object 2）用于 Hub 那些**没有编号**的门；每局随机一扇门不用钥匙。
- 切出点"较暗处生成、随机消失、移开视线加速消失、概率改道"均按 Wiki 叙述实现。
- 资料库页面是逐条摘要，不是逐字转载；电脑里可一键打开原页面核对。

逐层核对记录见 `../game/WIKI_AUDIT.md`。
