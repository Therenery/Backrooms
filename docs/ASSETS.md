# 模型资产清单与取舍

> 2026-10-26 核对。尺寸全部由 `tools/audit_models.gd` 在 headless 下实测，
> 单位是米，面数是三角面。复现命令见第 1 节。
>
> 本文只谈 3D 模型。贴图在 `CREDITS.md`，Wiki 设定的署名在 `ATTRIBUTION.md`。

## 0. 结论

- `ModelsDB.has()` 在 `scripts/` 里共 **119 处**调用，写死的名字 66 个，
  另有 6 个名字来自运行期数组（`level_outdoor` 的石头/营地、`level_indoor` 的杂物、`level_place` 的配方）。
- 用真实关卡生成跑了两遍（种子 1 / 7777，覆盖全部层级），运行期请求到的名字共 109 个。
  **落空只有 2 个**：`cabinet`（4 次）、`namaqualand_boulder_02`（14 次）。已补齐，复测落空 0。
- CATALOG 现有 **187 条**，全部能实例化，失败 0。
- 本轮新增外部模型 **0 个**。缺的几件（自动售货机、储物柜、床垫）在 CC0 / CC-BY 库里
  找不到风格匹配的，理由见第 5 节。改动集中在 **9 处尺寸错误**（其中 6 处真的出现在关卡里，
  第 3 节），以及两个一直落空的名字（第 4 节）。

## 1. 复现命令

```bash
# 全量实例化自检：每个 CATALOG 条目的原始尺寸、面数、缩放后的尺寸
godot --headless --path . --script res://tools/audit_models.gd

# 引用探针：真实生成每一层，统计每个逻辑名被请求/落空的次数
godot --headless --path . --script res://tools/_probe_model_refs.gd
```

第二条依赖 `models.gd` 里的临时探针变量，跑完就删掉了。要再跑一次，
在 `has()` 里加回计数即可，输出格式见第 2 节的表。

## 2. 引用最多的道具（按真实生成时的请求次数，两个种子合计）

| 逻辑名 | 请求 | 模型来源 | 缩放后尺寸（米） | 面数 |
| --- | --- | --- | --- | --- |
| display_shelf | 3290 | Poly Haven `wooden_display_shelves_01` | 0.37 × 1.56 × 1.08 | 3 174 |
| prop_bookshelf | 514 | Poly Haven `wooden_bookshelf_worn` | 1.33 × 2.00 × 0.56 | 10 106 |
| prop_bed | 510 | Poly Haven `GothicBed_01` | 1.49 × 1.53 × 2.04 | 18 745 |
| prop_nightstand | 496 | Poly Haven `ClassicNightstand_01` | 0.53 × 0.65 × 0.39 | 2 002 |
| prop_cabinet | 238 | Poly Haven `drawer_cabinet` | 1.09 × 1.80 × 0.47 | 26 406 |
| prop_chair_school | 188 | Poly Haven `SchoolChair_01` | 0.57 × 1.01 × 0.68 | 5 072 |
| prop_sink | 170 | poly.pizza `pp_bathroom_sink`（CC0） | 0.71 × 0.48 × 0.45 | 162 |
| extinguisher | 134 | Poly Haven `korean_fire_extinguisher_01` | 0.25 × 0.60 × 0.33 | 9 913 |
| prop_desk_metal | 134 | Poly Haven `metal_office_desk` | 1.90 × 0.75 × 0.90 | 6 898 |
| prop_office_chair | 126 | poly.pizza `pp_office_chair`（CC-BY 3.0） | 0.54 × 1.00 × 0.53 | 2 222 |
| trashcan | 93 | Poly Haven `metal_trash_can` | 0.91 × 0.91 × 0.56 | 13 960 |
| prop_toilet | 62 | poly.pizza `pp_toilet`（CC-BY 3.0） | 0.64 × 0.80 × 0.63 | 2 864 |
| shelf | 53 | Poly Haven `steel_frame_shelves_01` | 1.76 × 3.43 × 0.80 | 4 348 |
| user_crt | 34 | 用户提供（Sketchfab） | 0.38 × 0.44 × 0.35 | 3 042 |
| prop_water_cooler | 22 | poly.pizza `pp_water_cooler`（CC-BY 3.0） | 0.26 × 1.11 × 0.30 | 1 566 |

完整列表跑一次探针就有。

## 3. 本轮修掉的 9 处尺寸错误

起因：`_calc_aabb()` 在 2026-10-25 改成"把中间层的缩放也算进去"（见该函数的注释）。
SCALE_FIX 里的系数是按改之前量的尺寸反推的，凡是 glTF 里带 0.01 缩放节点的模型，
改完之后实测值小了 100 倍，系数没跟着改，摆进关卡里就成了玩具。

| 逻辑名 | 旧系数 → 新系数 | 实测（米） | 修之前摆出来 | 修之后 |
| --- | --- | --- | --- | --- |
| user_car | 0.021 → 9.742 | 0.214 × 0.167 × 0.462 | 车长 4.5 **毫米**，等于没有 | 2.09 × 1.63 × 4.50 |
| user_crt | 0.42 → 17.454 | 0.022 × 0.025 × 0.020 | 显示器宽 9 毫米 | 0.38 × 0.44 × 0.35 |
| user_hotelhall | 0.066 → 0.30 | 7.68 × 9.98 × 8.01 | 0.51 × 0.66 × 0.53 | 2.30 × 2.99 × 2.40 |
| user_house94 | 0.035 → 0.42 | 6.78 × 9.52 × 5.94 | 0.24 × 0.33 × 0.21 | 2.85 × 4.00 × 2.49 |
| display_shelf | 0.5 → 1.0 | 0.372 × 1.556 × 1.078 | 0.19 × 0.78 × 0.54（齐膝） | 0.37 × 1.56 × 1.08（齐胸） |
| barrier | 0.55 → 1.0 | 1.545 × 0.831 × 0.639 | 0.85 米宽 | 1.55 米宽 |
| shelf_tall | 0.16 → 1.0 | 0.593 × 2.142 × 0.502 | 0.10 × 0.34 × 0.08 | 原尺寸（2.14 米高） |
| rack | 0.35 → 1.0 | 0.915 × 1.900 × 0.600 | 0.32 × 0.67 × 0.21 | 原尺寸（1.9 米高） |
| user_map | 1.0 → 0.022 | 44.79 × 19.71 × 89.59 | 89.6 米长 | 0.99 × 0.43 × 1.97 |

`display_shelf` 的影响最大：`level_indoor._gen_library()` 里它被摆了 3290 次，
缩放 0.5 时一排排都是齐膝的矮柜，改成 1.0 之后才是正常的书架高度。

`shelf_tall`、`rack`、`user_map` 目前没有调用方，改它们只是把表修正，避免以后接入时踩坑。

## 4. 补齐的两个落空 id

| id | 接到哪 | 系数 | 尺寸 |
| --- | --- | --- | --- |
| `cabinet` | `imported/props/drawer_cabinet/drawer_cabinet_1k` | 0.957 | 1.09 × 1.80 × 0.47 |
| `namaqualand_boulder_02` | `imported/namaqualand_boulder_02_4k/namaqualand_boulder_02_4k` | 1.0 | 2.53 × 0.88 × 1.24 |

`cabinet` 是 `level_place` 室内配方里的通用柜子，和 `prop_cabinet` 用同一个模型。
`namaqualand_boulder_02` 本来就是那块石头的官方名字，之前只有 `blend_boulder` 这个别名登记过。

## 5. 还在用程序化方块的东西

| 东西 | 为什么还没换 |
| --- | --- |
| 自动售货机 | CC0 库（Poly Haven / Kenney / OpenGameArt）里只有 tiko479 的 [Vending Machines (Low Poly Style)](https://opengameart.org/content/vending-machines-low-poly-style)，纯色低模，红绿机身、贴纸饮料杯。放进写实 PBR 的走廊里比现在的三块板更出戏，所以保留 `scenes/props/vending.tscn` 的程序化版本。 |
| 储物柜 | OpenGameArt 的 [Security Locker](https://opengameart.org/content/security-locker) 是科幻风格（CC-BY 4.0），和 Level 4 / 268 的旧办公楼不搭。Poly Haven 的柜子都是木柜。 |
| 床垫 | 没有任何 CC0 独立床垫。床位一直用 `prop_bed`（GothicBed 整套床架），床垫单独摆没有意义。 |
| 告示牌 | 用的是 `Props.sign()` 生成的贴图文字牌，内容随层变化（出口指示、楼层号、M.E.G. 告示）。静态模型没法换字。 |
| 墙 / 地 / 顶 / 踢脚线 | 走 `Geom.Builder` 的合批方块，属于关卡几何。`kit_*` 那套 26 个模块已经登记，但 `_kit()` 没有调用方（见第 7 节）。 |

## 6. `素材\` 目录里没接进来的文件

| 文件 | 三角面 | 体积 | 结论 |
| --- | --- | --- | --- |
| `hazmat_guy_-_backrooms_explorer.glb` | 960 000 | 35 MB | 不接。单个人形 96 万面，超过 20 万面红线，减面到能用的程度会糊掉防护服的褶皱。 |
| `rec_room_-_backrooms_level_4.glb` | 1 000 680 | 179 MB | 不接。45214 个网格、90686 个节点，光加载就会卡住主线程。 |
| `cave_in_lancieux.glb` | 1 000 014 | 50 MB | 不接。100 万面的洞穴扫描，同上。 |
| `cave_lp_9k_free_download.glb` | 18 373 | 40 MB | 面数够低，但贴图是 8K，40 MB 里 39 MB 是图。要用得先缩到 1K，本轮没做。 |
| `free_wall_outlets_and_switches_pack.glb` | 778 | 63 KB | 可用，但插座面板只有 8.6 厘米，现在合批成一个网格（1 个 draw call）。换成模型后每层 30 多个实例，要么上 MultiMesh 要么加 draw call，收益不抵成本，暂不接。 |
| `hotel_hall.glb` / `underground_parking (1).glb` / `partygoer...` / `smiley...` / `true_level_94_house.glb` / `neon_fun.glb` / `backrooms_map...` / `2022_ford_kuga...` / `escape_the_backrooms_skinstealer...` | — | — | 已经在 `assets/models/imported/user/` 里（多数是减面后的版本），尺寸见第 3 节。 |

## 7. 登记了但没人用的条目

CATALOG 的 187 条里有 **86 条**在两个种子的全关卡生成中没有被请求过，分三类：

- **26 个 `kit_*` 模块**（Backrooms Builder Kit，OpenGameArt CC0）：`level_indoor._kit()`
  和 `level.gd._kit()` 都有定义，但全项目没有调用点。这套模块留着是为了以后换掉方块墙。
- **17 个 `blend_*`**：和 glTF 版重复的 .blend 转换件，只在个别调用点当备选。
- **其余是备选款式**：`car_suv`、`day_bed`、`ottoman`、`laptop`、`aircon`、
  `shutter`、`fluorescent`、`pipes_small` 等，配方里权重为 0 或没被任何层选中。

这些不影响运行，只是提醒：CATALOG 的条数不等于"关卡里真的会出现"。

## 8. 超过 5 万面的模型（性能取舍）

`audit_models.gd` 的实测结果：

| 模型 | 面数 | 说明 |
| --- | --- | --- |
| blend_grass | 225 125 | 一丛草。室外层按 1.6 权重撒，实测最费的一个。 |
| blend_poles | 200 610 | 电线杆整套（103 个网格）。只在 L2/L3/L9/L11 出现。 |
| blend_boulder / namaqualand_boulder_02 | 183 681 | 同一块石头的两个名字，洞穴/室外撒 5% 格子。 |
| plant | 176 226 | 盆栽。Poly Haven 的 1K 版仍带这么多面。 |
| pipes_small | 94 856 | 小管件。 |
| hydrant / prop_hydrant | 86 316 | 消防栓，两个名字指向同一个文件。 |
| blend_boots | 70 008 | 一双胶靴。 |
| blend_periwinkle | 67 388 | 长春花。 |
| barrier | 60 928 | 水泥隔离墩，室外配方权重 2.0，用得最多。 |

这些是本轮之前就存在的，没有改动。要压性能，优先看 `blend_grass`、`plant`、
`barrier` 三个——它们数量大、面数高，减面或换低模版收益最明显。

## 9. 许可

- Poly Haven 的模型与贴图：CC0 1.0，免署名。
- Kenney 的车辆与生存套件：CC0 1.0。
- poly.pizza 的 11 个模型：**CC-BY 3.0，必须署名**，作者与链接见 `CREDITS.md`。
- 用户提供的 Sketchfab 模型：来源与许可未附，`CREDITS.md` 里按"待核实"登记。
