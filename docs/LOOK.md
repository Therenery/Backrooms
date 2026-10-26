# LOOK.md — 画面与渲染

> 2026-10-26 整理。记录这一轮画面改造的最终参数、贴图管线、后处理方案，以及实测的 draw call 数字。
> 后续调画面先读这份，避免凭印象反复横跳。
>
> **2026-10-26 LOOK2 更新**：环境/后期配置整体搬到 `scripts/world/look_env.gd`
> （按层 id + builder 两级配置表，新增每层雾色温与 SSR 点名），本文第 1/2 节的
> 参数表现以 look_env.gd 为准；本轮改动明细见 `docs/LOOK2.md`。
>
> **2026-10-26 LOOK5 更新**：L0 灯盘、体积雾、墙纸、地毯与纸材质重做，
> 曝光 0.97、辉光 0.58/1.05、体积雾 0.022 + 深度雾 0.006。
> 逐项参数与前后亮度统计见 `docs/LOOK5.md`。

---

## 0. 一句话

后室的画面走**低饱和 + 胶片颗粒 + 暗角 + 很淡的分级**。核心手段是三件套：WorldEnvironment 的色调映射与遮蔽、4000K 荧光灯、一层全屏后处理（post_fx）。每一项都刻意调小，叠起来出层次，单项不该被一眼看出。

---

## 1. 分层基调（LOOK 表）

重点层各有一套很轻的色调。定义在 `scripts/world/look_env.gd` 顶部的 `LOOK` 常量
（2026-10-26 前在 `level.gd`，现已随管线一起搬走）：

| 层 | exp 曝光 | contrast 对比 | sat 饱和 | tint 色偏 | ssao 遮蔽 | vol 体积雾密度 | lift 暗部抬升 | grain 颗粒 | vig 暗角 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| L0 | 0.97 | 1.03 | 1.00 | (1.00, 1.01, 0.97) 暖黄 | 1.40 | 0.022 | 0.012 | 0.020 | 0.13 |
| L5 | 0.84 | 1.05 | 0.88 | (1.03, 1.00, 0.96) 暖酒红 | 1.45 | 0.008 | 0.010 | 0.022 | 0.18 |
| L11 | 0.92 | 1.05 | 0.90 | (0.97, 0.99, 1.04) 冷青 | 1.35 | 0（露天） | 0.008 | 0.018 | 0.14 |

没列出的层按雾色推一个更淡的色偏（`_fog_tint`），并用层定义里的 `exposure` 作曝光。

---

## 2. WorldEnvironment（`look_env.gd` 的 `make_env()`）

| 项 | 值 | 说明 |
| --- | --- | --- |
| 色调映射 | ACES，white 1.35 | 统一用 ACES，白墙不会死白，高光压得住 |
| SSAO | 开，radius 0.95，intensity 1.35~1.45，power 1.45 | 半径落在 0.8~1.2 区间，强度按层覆盖 |
| SSIL | 室内且环境光能量 ≥ 0.30 时开 | radius 1.2，intensity 0.55；暗层开了只是噪声 |
| SSR | 仅 L7 / L37 / L268 | 泳池、浴室、水层才开 |
| 辉光 | 开，intensity 0.40（L0 0.58），bloom 0.03，threshold 1.00（L0 1.05） | 只留 3~5 层辉光，低层大面积糊光 |
| 体积雾 | 室内 0.005~0.022（L0 0.022，行程 64 m，前向散射 0.25） | 够让灯光出光柱，又不糊住远处 |
| 深度雾 | 露天层 0.0016~0.0045；L0 叠 0.006 | 与体积雾配合，走廊尽头渐隐 |
| 环境光 | 每通道下限 0.35，energy = max(base, floor) × mult | 铺底光，最可靠的可见度来源 |

环境参数每次进层会打一行 `[env] ...` 日志，headless 和正常启动都能看到，方便对截图。

---

## 3. 灯光（`_unify_lights()` / `_tune_shadows()`）

- **色温**：荧光灯管层统一 4000K，颜色约 (1.00, 0.87, 0.72)。旅馆、洞穴、城市的灯各自保留色温（层定义里 `"lamp": "keep"`）。
- **能量上限**：非分块层单盏 ≤ 2.2（`LIGHT_ENERGY_MAX`）；分块层 L0 灯光 2.2~2.5、射程 7.6~8.4 m、衰减 1.15。以前同一根灯管亮度差四倍，现在收进窄带，层次交给曝光和环境光。
- **数量上限**：室内 64 盏、露天 40 盏（`LIGHT_CAP_*`）。超出的灯只留自发光灯罩，不再当光源算。
- **实时阴影**：只给离出生点最近的 2 盏灯（14 米内）开，`SHADOW_LIGHT_MAX = 2`。露天层的太阳阴影只在麦田、山巅、游轮开（4 级级联，55 米外切掉）。

---

## 4. 后处理（`scripts/ui/post_fx.gd` + `.gdshader`）

一层全屏 `CanvasLayer`，压在 3D 之上、HUD 之下（`main.gd` 里实例化，切层时 `apply_grade(level.grade)` 刷新）。

- **颗粒**：逐帧哈希噪声，暗部多、亮部少。
- **暗角**：椭圆距离，四角压暗。
- **分级**：色偏 + 暗部抬升 + 饱和 + 对比，参数全部按层从 `level.grade` 传进来。

设置里有总开关（`设置 → 胶片颗粒与暗角`），对应 `Settings.post_fx`。关掉只是画面更干净，帧率基本不变。

---

## 5. PBR 贴图管线（`scripts/world/geom.gd`）

- `pbr_texture()` 优先加载 `assets/textures/<id>_{diff,nor_gl,arm}_1k.jpg` 的真实 CC0 贴图，缺失时退回程序化生成。
- **三平面世界坐标投影**（`uv1_triplanar` + `uv1_world_triplanar`），彻底解决大面拉伸和转角接缝。
- **UV 平铺**：`uv1_scale = 1 / tile_meters`。墙纸、混凝土墙 2 米一张，地毯 2 米，沥青 4 米，瓷砖 1.5 米，吊顶 2.4 米。
- **染色**：`tex_tint()` 保留色相、压低浓度，避免深色定义色乘到照片贴图上烧成荧光色。
- **L0 黄墙纸**：`l0_wallpaper`（diff / nor_gl / arm 三张齐全），2 米一循环，法线强度 1.0（贴图内已烘 2.2）。地毯 `l0_carpet` 同为 2 米一循环，干处粗糙度 0.95、水渍处 0.55。
- **纸张**：`l0_paper` 放在 `assets/textures/paper/`；`TEX_DIRS` 已补 `paper/`，便签、散落纸张与纸片道具都能加载到纸纤维、泛黄边缘与咖啡渍。

---

## 6. 性能实测（draw call）

机位固定在出生点（眼高 1.65 米，朝走廊纵深方向）。1280×720、Forward+、Intel Arc 140T、关垂直同步与帧率上限。

| 层 | draw calls | primitives | 平均帧耗 | 帧率 | 灯（含熄灭） | 阴影灯 | meshes | nodes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| L0 | 141 | 143,045 | 4.40 ms | 227 fps | 163 | 2 | 108 | 370 |
| L5 | 879 | 242,347 | 6.25 ms | 160 fps | 134 | 2 | 570 | 1723 |
| L11 | 262 | 445,903 | 4.31 ms | 232 fps | 56 | 0 | 364 | 796 |

三层都在 60 fps 之上，余量充足。L5 是室内最重的一层（570 个 mesh、家具多），draw call 最高；L11 三角形最多但合批好、draw call 反而低。

> 游戏内还有一道 `[budget]` 自检：进层稳定 1.5 秒后统计 90 帧，打印 draw call、三角形、灯数、阴影灯数、网格数。正式游玩时在控制台可见。

---

## 7. 复测方法

```bash
# 1) 启动冒烟：只到主菜单，3 帧退出，看有没有启动期报错
Godot_v4.7.2-stable_mono_win64_console.exe --headless --path . --quit-after 3

# 2) 逐层性能：实际生成 L0/L5/L11，测 draw call / 三角形 / 帧耗（需渲染上下文）
Godot_v4.7.2-stable_mono_win64_console.exe --path . --resolution 1280x720 --audio-driver Dummy res://tools/_perf_scene.tscn

# 3) 画面探针：四个固定朝向各测 40 帧，存 4 张截图供人眼比对
Godot_v4.7.2-stable_mono_win64_console.exe --path . --resolution 1600x900 --audio-driver Dummy res://tools/_look_probe.tscn -- --tag <名字>
```

探针工具（`tools/_look_probe.gd`、`tools/_perf_scene.gd`、`tools/_perf_probe.gd`）是临时脚本，用完即删。`--tag` 支持 `nodetail` / `noclip` / `hidewall` / `hideall` / `nomulti` / `noprop` / `noenv` / `nosun` 等后缀，用来定位是哪一类节点吃掉了 draw call。
