# 素材来源与许可（CREDITS）

本项目的代码与程序化生成内容为原创。下面列出**外部素材**及其许可。

**当前状态：工程已引入外部素材**（Poly Haven / Kenney / poly.pizza / OpenGameArt 的贴图与模型，
以及用户提供的 Sketchfab 模型）。清单在本文末尾的"已引入的素材"。
下面的速查表用来判断一个素材能不能进仓库。

## 记录规则

引入任何外部素材时，请在此文件补一行，并写清：

- 素材名 / 来源页面 URL
- 作者
- 许可名称与版本
- 是否修改过
- 下载日期
- 许可页面的核实日期（素材站的许可条款可能变更；**已获得的授权不可撤销**，
  所以要保留"下载当时"的证据）

标准的 CC-BY 署名格式（OpenGameArt 官方模板）：

```
"[素材名]" by [作者名] licensed [许可名 版本]: [素材页 URL]
```

## 许可速查（按安全性排序）

| 来源 | 许可 | 需署名 | 可再分发原始文件 | 能否进开源仓库 |
| --- | --- | --- | --- | --- |
| ambientCG | CC0 1.0 | 否 | 是（明确允许） | 可以 |
| Poly Haven（贴图/模型/HDRI） | CC0 | 否 | 是（明确允许） | 可以 |
| 3DTextures.me | CC0 1.0 | 否 | 是（明确允许） | 可以 |
| cgbookcase.com | CC0 1.0 | 否 | 是 | 可以 |
| TextureCan | CC0 1.0 | 否 | 是（明确允许） | 可以 |
| Kenney.nl | CC0 | 否 | 是 | 可以（低模卡通风，风格可能不合） |
| KayKit / Kay Lousberg | CC0 1.0 | 否 | 是 | 可以（渐变图集风，风格可能不合） |
| Oxygen3D 后室资产包 | CC0 1.0 | 否 | 是 | 可以 |
| NaiveGoblin 后室资产包 | **CC-BY 4.0** | **是** | 是 | 可以（必须署名） |
| Sketchfab（逐模型） | 多为 CC-BY | 视情况 | 视情况 | 需逐个核实 |
| Quaternius | **QAL v1.0（非 CC0）** | — | **否** | 不可以 |
| ShareTextures | 自定义 CC0 | — | **否** | 不可以 |
| FreePBR | 免费档**禁止商用** | — | 否 | 不可以 |
| textures.com | 专有许可 | — | 否（且禁止用于开源项目） | 不可以 |
| Pixabay / Pexels | 自有许可 | 否 | 否（禁止以原样再分发） | 不可以 |
| 各开源"后室"游戏项目 | 多为**无许可**或 **GPL-3.0** | — | — | 不可以 |

## 关于 AI 生成内容

本项目的贴图与几何由程序化算法生成，**不使用 AI 生成图片/模型作为最终素材**。
纯 AI 输出的可版权性在多数国家尚不明确，用它做商业发行的素材存在法律不确定性。
若将来引入带 AI 辅助声明的素材包（例如 Oxygen3D Vol.2 标注了 `AI Assisted`），
请在此处单独声明。

## 已引入的素材

### 贴图（PBR 贴图集，2K）

| 表面 | 素材 | 来源 | 许可 |
| --- | --- | --- | --- |
| 壁纸 | `decrepit_wallpaper` | [Poly Haven](https://polyhaven.com/a/decrepit_wallpaper) | CC0 1.0 |
| 地毯 | `dirty_carpet` | [Poly Haven](https://polyhaven.com/a/dirty_carpet) | CC0 1.0 |
| 吊顶 | `ceiling_interior` | [Poly Haven](https://polyhaven.com/a/ceiling_interior) | CC0 1.0 |
| 瓷砖 | `long_white_tiles` | [Poly Haven](https://polyhaven.com/a/long_white_tiles) | CC0 1.0 |
| 混凝土 | `worn_concrete_floor` | [Poly Haven](https://polyhaven.com/a/worn_concrete_floor) | CC0 1.0 |
| 沥青 | `worn_asphalt` | [Poly Haven](https://polyhaven.com/a/worn_asphalt) | CC0 1.0 |
| 木饰面 | `dark_wooden_planks` | [Poly Haven](https://polyhaven.com/a/dark_wooden_planks) | CC0 1.0 |
| 办公墙 | `painted_plaster_wall` | [Poly Haven](https://polyhaven.com/a/painted_plaster_wall) | CC0 1.0 |
| L0 壁纸 | `Wallpaper002C`（霉斑木屑纸壁纸） | [ambientCG](https://ambientcg.com/a/Wallpaper002C) | CC0 1.0 |
| L0 地毯 | `Carpet011`（浅黄圈绒毯） | [ambientCG](https://ambientcg.com/a/Carpet011) | CC0 1.0 |
| L0 吊顶 | `OfficeCeiling003`（办公室矿棉板） | [ambientCG](https://ambientcg.com/a/OfficeCeiling003) | CC0 1.0 |

下载方式：`tools/fetch_textures.gd`。

### 3D 模型

CATALOG 共 187 条，全部为下列来源（2026-10-26 核对）：

| 用途 | 数量 | 来源 | 许可 |
| --- | --- | --- | --- |
| 家具（货架/课桌椅/沙发/文件柜/餐桌/书柜…） | 19 | [Poly Haven models](https://polyhaven.com/models) | CC0 1.0 |
| 道具（垃圾桶/纸箱/警示牌/灭火器/配电箱/马桶/洗手台…） | 51 | Poly Haven 40 + poly.pizza 11 | 见下两节 |
| 工业构件（风管/管道/卷帘门/荧光灯/空调外机…） | 8 | Poly Haven | CC0 1.0 |
| 植物（盆栽/花箱） | 5 | Poly Haven | CC0 1.0 |
| 手工器具（扳手/锤/钳/螺丝刀/梯子/斧…） | 11 | Poly Haven | CC0 1.0 |
| 室内陈设（挂画/挂钟/床架/壁灯/台灯…） | 12 | Poly Haven | CC0 1.0 |
| 车辆零件（防尘罩车/轮胎/轮毂） | 3 | Poly Haven | CC0 1.0 |
| 车辆与路障（轿车/SUV/货车/救护/警车/锥桶…） | 11 | [Kenney Car Kit](https://kenney.nl/assets/car-kit) | CC0 1.0 |
| 后室建筑模块（墙/角/T 形/地/顶/踢脚/楼梯/灯） | 26 | [Backrooms Builder Kit](https://opengameart.org/content/backrooms-builder-kit) | CC0 1.0 |

### 需要署名的模型（CC-BY 3.0，poly.pizza）

这 11 个模型**必须署名**，随游戏分发时请保留本节：

| 逻辑名 | 素材 | 作者 | 许可 | 来源 |
| --- | --- | --- | --- | --- |
| prop_office_chair | Office Chair | CMHT Oculus | CC-BY 3.0 | https://poly.pizza/m/dCEsSsJJ1Md |
| prop_printer | Printer | Poly by Google | CC-BY 3.0 | https://poly.pizza/m/7NKDv75jVeg |
| prop_water_cooler | Water Cooler | J-Toastie | CC-BY 3.0 | https://poly.pizza/m/zWi9p5FSxD |
| prop_whiteboard | Whiteboard | jeremy | CC-BY 3.0 | https://poly.pizza/m/cYQOKE7Wd7D |
| prop_coat_rack | Coat Rack | jeremy | CC-BY 3.0 | https://poly.pizza/m/7TegTC5DiEH |
| prop_floor_lamp | Floor Lamp | Zsky | CC-BY 3.0 | https://poly.pizza/m/LtyiCbMRhC |
| prop_traffic_cone | Traffic Cone | J-Toastie | CC-BY 3.0 | https://poly.pizza/m/WoXpAJT0oD |
| prop_pallet | Wooden Pallet | Jarlan Perez | CC-BY 3.0 | https://poly.pizza/m/6n7prn8XGYU |
| prop_door_pp | Door | Poly by Google | CC-BY 3.0 | https://poly.pizza/m/dRvd7q2nO-6 |
| prop_vent | Vent Register | J-Toastie | CC-BY 3.0 | https://poly.pizza/m/GD2xyqUesu |
| prop_toilet | Toilet | Poly by Google | CC-BY 3.0 | https://poly.pizza/m/1Xudt9ErVxm |

`prop_sink`（`pp_bathroom_sink`，作者 CreativeTrio）在 poly.pizza 上标注为 CC0，
登记在这里只是备查：https://poly.pizza/m/7yXd2z5Kvp

### 用户提供的模型（许可待核实）

`assets/models/imported/user/` 下的这些文件来自用户，随工程一起提供，来源多为 Sketchfab：

`user_car`、`user_crt`、`user_office`、`user_parking`、`user_hotelhall`、`user_house94`、
`user_map`、`user_neon`、`user_player`、`user_partygoer`、`user_smiley`、`user_skinstealer`。

其中四个角色模型（faceling / wretch / dog / bone_thief）来自 Quaternius，
按其 QAL 许可**不可再分发**，正式发行前需要替换或单独取得授权。
其余模型没有附带作者与许可信息，**发行前必须逐件核实**，不要默认它们是 CC0。

### 用 Blender 本地转换的模型（`assets/models/imported/`）

28 个，来自工作区的 `*.blend.zip`（Poly Haven 的 .blend 包），
经 `tools/import_blend_packs.ps1` 用 Blender 转成 glb（贴图重映射 + 缩到 1K + 内嵌 JPEG）。
包含：金属办公桌、垃圾桶、旧床架、躺椅、木梯、工具盒、铁丝壁灯、
挂钟/电话钟、两幅挂画、记事本、手电、足球、旧轮胎、锈轮毂、抱枕、火警手报、
以及一套手工器具（活动扳手、梅花扳手、羊角锤、钳子、水泵钳、螺丝刀×2、木斧、鱼刀）。

**这些同样是 Poly Haven 的 CC0 素材**（同一个模型的 .blend 版）。
多数与上面的 glTF 版重复，保留是因为它们来自你本地的下载、且经过转换流程验证。

下载方式：`tools/fetch_models.gd`。Poly Haven 走官方 API 自动下载；
**Kenney 的下载链接由页面 JS 动态生成，脚本抓不到**，需手动下载
（[Car Kit 直链](https://kenney.nl/media/pages/assets/car-kit/1a312ec241-1775131960/kenney_car-kit.zip)）
后解压到 `assets/models/vehicles/kenney_car_kit/`。

上面这批 Poly Haven 的 .blend 转换件全部是 CC0 1.0：可商用、免署名、允许再分发。

**但工程里并非全部免署名**：`prop_*` 里的 11 个 poly.pizza 模型是 CC-BY 3.0，
必须保留上一节的作者表；`imported/user/` 下的模型许可待核实，
其中 Quaternius 的四个角色模型不可再分发。

### 本地合成的音频（`assets/audio/` 的新增 17 键）

heart/beat_1..2、breath/in_1、breath/out_1、player/drink、player/eat、
player/punch_1..2、player/throw、entity/step_1..3、entity/death_1..2、
music/ambient_1..3 —— 这批音效由本工程用 ffmpeg 滤镜
（`aevalsrc` 正弦/噪声合成 + 包络 + 滤波）在本地合成，配方在
`tools/audio_gen/gen_all.sh`，可随时全量重生成。

**无第三方素材，许可 CC0**，可商用、免署名、允许再分发。
规格与验证见 `docs/AUDIO.md`。


### user_hazmat（防护服尸体，2026-10-28 引入）

| 字段 | 内容 |
| --- | --- |
| 素材名 | Character Hazmat |
| 来源页面 | https://poly.pizza/m/z3TSQYx1Kn |
| 直链 | https://static.poly.pizza/484450a4-b76c-4e76-95d2-352337bb41e8.glb |
| 作者 | Quaternius |
| 许可 | **CC0 1.0（Public Domain）** https://creativecommons.org/publicdomain/zero/1.0/ |
| 是否修改 | 是：实例化时隐藏包里自带的 14 个武器网格（都不带 skin），整体缩放到 1.80m |
| 下载日期 | 2026-10-28 |
| 许可核实日期 | 2026-10-28（poly.pizza 页面标注 Public Domain） |

**注意**：这是从 poly.pizza 单独下载的 CC0 版本，**不是** `imported/user/` 下那四个
用户提供的 Quaternius 角色模型（那四个按约定不可再分发）。本文件按 CC0 可再分发，
但仓库公开前仍建议再核一次 poly.pizza 页面上的许可标注。
