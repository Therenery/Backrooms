extends RefCounted
## 外部 3D 模型库。
##
## 加载 assets/models/ 下的 CC0 模型（Poly Haven 的 glTF，Kenney 的套件），
## 提供"逻辑名 -> 模型"的映射、尺寸查询和带碰撞的实例化。
##
## 模型是真实比例（米），所以可以直接按 1:1 摆进程序化生成的层里。
## 找不到模型时返回空，调用方应回退到原来的程序化方块。
##
## 注意：**不要靠 class_name 被别处引用**。这个工程里全局类名在某些运行方式下
## 不注册（见 fetch_textures.gd 顶部说明），调用方一律用
##   const ModelsDB := preload("res://scripts/world/models.gd")
## 来引用，别写 Models.xxx。
##
## 许可：Poly Haven / Kenney 均为 CC0 1.0（可商用、免署名、允许再分发）。见 CREDITS.md。

const ROOT := "res://assets/models"

## 缩放修正表。
##
## 有些 Poly Haven 模型是"整套货架/整段风管"这类大件（实测 shelf 有 11×21×5 米），
## 直接按 1:1 摆进走廊会顶穿房间。这里给它们一个缩放系数归一到合理尺寸。
## 没列出的按 1.0 原样使用（大部分单体道具本来就是真实比例，不用动）。
const SCALE_FIX := {
	"shelf": 0.16,          # 实测 10.97x21.41x5.02 -> 1.76x3.43x0.80（仓储式整排货架）
	# 下面三个 2026-10-26 改回 1.0：原来的 0.16/0.35/0.5 是 AABB 算法修好之前
	# 按"没算中间层缩放"的旧实测值算的，实际摆出来只有 34 厘米高，像一排玩具。
	"shelf_tall": 1.0,      # 实测 0.593x2.142x0.502 -> 原样，2.14 米高的单组货架
	"rack": 1.0,            # 实测 0.915x1.900x0.600 -> 原样，1.9 米高的挂衣/置物架
	"display_shelf": 1.0,   # 实测 0.372x1.556x1.078 -> 原样，1.56 米高的陈列柜（档案库/古董店）
	"airduct": 0.22,        # 7.7m 长 -> 约 1.7m 一段
	"airduct_round": 0.22,
	"pipes": 0.30,
	"pipes_small": 0.5,
	"shutter": 0.6,         # 3.1m 宽 -> 约 1.85m
	"shutter_window": 0.6,
	"fluorescent": 0.5,
	"trashcan": 1.0,        # 原始就是 0.61x0.98x0.56 米，别再缩
	"barrier": 1.0,         # 实测 1.545x0.831x0.639 -> 原样，一块标准水泥隔离墩
	"manhole_cover": 1.0,
	"planter": 0.6,
	# Kenney 的车比真车小（轿车实测 1.5x1.3x2.7 米，真车约 1.8x1.5x4.5），
	# 放大约 1.7 倍才像样。
	# Kenney 的车：原始约 1.5x1.3x2.7 米。乘 1.2 后约 1.8x1.55x3.1 米，
	# 宽度对上了真车（1.8 米）。之前给 1.7 太宽，车会挤满车道。
	"car_sedan": 1.2,
	"car_suv": 1.2,
	"car_van": 1.2,
	"car_taxi": 1.2,
	"car_truck": 1.25,
	"car_delivery": 1.25,
	"car_police": 1.2,
	"car_ambulance": 1.25,
	"car_garbage": 1.3,
	"traffic_cone": 1.3,
	"car_debris": 1.2,
	# ---- 用户提供的模型（素材\ 那批）----
	# 2026-10-26 重新实测：这批文件后来重新导出过，旧系数（按 214 米的车、
	# 2.17 米的显示器算）全部失效，摆进关卡里只有几毫米到半米高。
	# 系数 = 目标尺寸 / 实测尺寸，实测值来自 tools/audit_models.gd。
	"user_player": 1.0,          # 实测 1.99m -> 1.79m（原来按 0.905 缩完只有 1.62m，太矮）
	"user_crt": 17.454,          # 0.0218x0.0249x0.0200 -> 0.38x0.43x0.35（桌面 CRT，宽 38cm）
	"user_car": 9.742,           # 0.214x0.167x0.462 -> 2.09x1.63x4.50（车长 4.5 米）
	"user_office": 0.42,         # 15.43x6.13x11.70 -> 6.48x2.58x4.92（整栋两层办公楼，缩到室内能摆）
	"user_hotelhall": 0.30,      # 7.68x9.98x8.01 -> 2.30x2.99x2.40（剖切式两层大厅，压在 3.2 米层高下）
	"user_parking": 0.25,        # 142.6x16.0x138.3 -> 35.7x4.0x34.6（一段地下停车场）
	"user_house94": 0.42,        # 6.78x9.52x5.94 -> 2.85x4.00x2.49（整栋房子，L94 的墙才 2.1 米）
	"user_map": 0.022,           # 实测 44.79x19.71x89.59 -> 0.99x0.43x1.97（整张后室地图板，目前没有调用方）
	"user_neon": 1.0,            # 5.11m，招牌
	# ---- 下载的写实家具 / 道具 ----
	# 系数 = 目标高度 / 实测高度，实测值由 tools/diag_prop_heights.gd 打出。
	# 没列出的就是实测已经符合真实比例，按 1.0 用。
	"prop_desk_metal": 0.952,     # 0.788m -> 0.75m（办公桌标准高）
	"prop_cabinet": 0.957,        # 1.881m -> 1.80m（文件柜）
	"pp_locker_metal": 2.25,      # 0.80m -> 1.80m（单门金属储物柜，可躲藏）
	"pp_file_cabinet": 0.95,      # 1.55m -> 1.47m（四抽屉文件柜）
	"cabinet": 0.957,             # 和 prop_cabinet 同一个抽屉柜，1.881m -> 1.80m
	# 瓶罐类实测高度 -> 目标高度
	"plastic_bottle_gallon": 0.80,    # 0.274m -> 0.22m（500ml 水瓶）
	"wine_bottles_01": 0.85,          # 0.331m -> 0.28m（葡萄酒瓶）
	"can_rusted": 0.76,               # 0.151m -> 0.115m（易拉罐）
	"russian_food_cans_01": 1.30,     # 0.085m -> 0.11m（罐头）
	"prop_office_chair": 0.02214, # 45.17 单位 -> 1.00m（poly.pizza 按厘米导出）
	"prop_arm_chair": 0.880,      # 1.023m -> 0.90m
	"prop_sofa": 0.760,           # 1.118m -> 0.85m（沙发靠背高）
	"prop_coffee_table": 0.860,   # 0.523m -> 0.45m
	"prop_nightstand": 0.929,     # 0.700m -> 0.65m
	# 床不缩：GothicBed 实测 1.494x2.040x1.534，本来就是双人床真实尺寸，
	# 1.53 是含床头板的总高，床面约 0.6m，正好是目标值。
	"prop_floor_lamp": 0.789,     # 2.155m -> 1.70m
	"prop_shelf_steel": 0.0934,   # 21.4m -> 2.00m（Poly Haven 这套货架原模型是 21 米高）
	"prop_box_cardboard": 1.463,  # 0.342m -> 0.50m
	"prop_traffic_cone": 0.775,   # 0.903m -> 0.70m
	"prop_extinguisher_kr": 0.910, # 0.659m -> 0.60m
	"prop_toolbox_metal": 1.009,  # 0.347m -> 0.35m
	"prop_whiteboard": 0.178,     # 6.73m -> 1.20m（原模型按厘米级导出）
	"prop_water_cooler": 0.28,    # 3.95m -> 1.11m，宽度同时收到 0.25m
	"prop_printer": 0.0000222,    # 20262 单位 -> 0.45m（原模型单位是毫米级且坐标偏了 240m）
	"prop_toilet": 0.0033,        # 242 单位 -> 0.80m
	"prop_vent": 0.264,           # 1.704m -> 0.45m（墙上的通风口格栅）
	"prop_coat_rack": 0.179,      # 10.03m -> 1.80m
	"prop_door_pp": 0.523,        # 3.92m -> 2.05m
	# ---- 第二批家具（Poly Haven，2026-10-25 补）----
	# 实测值来自 tools/audit_models.gd，系数 = 目标真实尺寸 / 实测。
	"prop_dining_table": 0.855,   # 2.256x0.877x1.390 -> 1.93x0.75x1.19（六人餐桌，桌高 0.75）
	"prop_dining_chair": 0.925,   # 0.434x0.973x0.576 -> 0.40x0.90x0.53（靠背顶 0.90）
	# 长椅不缩：实测 1.165x0.889x0.497，双人公园长椅就是 1.2 米长、靠背 0.9 米。
	"prop_bench_wood": 1.0,
	"prop_shelf_metal": 0.962,    # 1.003x2.080x0.257 -> 0.96x2.00x0.25（层高 2 米的轻货架）
	"prop_bookshelf": 0.970,      # 1.374x2.063x0.581 -> 1.33x2.00x0.56
	# 矮柜不缩：实测 2.440x0.680x0.520，本身就是 2.4 米长的边柜/矮柜，缩了反而不像。
	"prop_cabinet_wood": 1.0,
	"prop_crate_plastic": 1.136,  # 0.298x0.264x0.408 -> 0.34x0.30x0.46（标准周转箱 30 厘米高）
	# 野餐桌不缩：实测 2.241x0.746x3.022，3 米长的八人桌，桌高 0.75 正好。
	"prop_picnic_table": 1.0,
	# 第三批（2026-10-28）：这两个原始尺寸偏小，按真实器物放大。
	# 电钻 0.183x0.185x0.052 只有 18 厘米，比手掌大不了多少；1.5 倍后 0.27 米，
	# 是标准手电钻的机身长度。弹药箱 0.258 长，1.4 倍后 0.36 米，接近 M2A1 铁箱。
	"prop_drill": 1.5,
	"prop_ammo_box": 1.4,
	# ---- Level 283 游乐场（2026-12-01）----
	# Blender 生成的 pg_* 模型都按真实米制导出，缩放 1.0，不用列。
	# 网上找的 CC0/CC-BY 模型原始单位混乱，这里归一到真实尺寸。
	"pg_vending_textured": 4.176,  # 0.455m 高 -> 1.90m（poly.pizza，CC-BY 3.0）
	"pg_vending_b": 0.675,         # 2.812m 高 -> 1.90m（poly.pizza，CC-BY 3.0）
	"pg_play_structure": 0.80,     # 6.94m 宽 -> 5.55m（poly.pizza，CC-BY 3.0）
	"pg_jungle_gym": 0.25,         # 11.58m 高 -> 2.90m（poly.pizza，CC-BY 3.0）
	"pg_burger": 0.10,             # 1.70m -> 0.17m（poly.pizza，CC0）
	"pg_fries": 0.10,              # 1.33m -> 0.13m（poly.pizza，CC0）
	"pg_soda_cup": 0.10,           # 1.92m -> 0.19m（poly.pizza，CC0）
	"pg_sofa": 1.0,                # 1.57x0.80x0.66m，原样（Poly Haven，CC0）
	# ---- Sketchfab 写实道具（imported/props/sf_*，2026-11-24 接入）----
	# 系数 = 目标尺寸 / 实测尺寸，实测值来自 tools/audit_models.gd。
	# 这批模型的原始单位不统一：locker / soda_can 是米，water_bottle / keys /
	# backpack 是厘米，walkie / tablet 是毫米级，cardboard 是无单位立方体。
	"sf_locker": 0.9443,          # 1.906m -> 1.80m（单门金属储物柜，门是独立节点）
	"sf_water_bottle": 0.007546,  # 29.15cm -> 0.22m（500ml 水瓶）
	"sf_soda_can": 0.6753,        # 0.170m -> 0.115m（易拉罐）
	"sf_keys": 0.0213,            # 4.226 -> 0.09m（钥匙串）
	"sf_walkie": 0.0002846,       # 456.8 -> 0.13m（对讲机，含天线总高）
	"sf_glowstick": 0.002283,     # 65.72cm -> 0.15m（荧光棒）
	"sf_tablet": 0.0006067,       # 395.6 宽 -> 0.24m（平板）
	"sf_bandage": 0.0375,         # 直径 1.60 -> 0.06m（绷带卷）
	"sf_backpack": 0.003425,      # 145.97cm -> 0.50m（大背包，含背带总高）
	"sf_cardboard": 0.1,          # 2.0 -> 0.20m（纸箱，单个）
}

## 取模型的缩放系数
static func get_scale(name: String) -> float:
	return float(SCALE_FIX.get(name, 1.0))

## 朝向修正表（单位：度）。
##
## 有些道具在原始文件里是"立着导出"的，贴地摆放就成了反物理的站姿——
## 断线钳实测 0.151x0.803x0.036，长轴在 Y 上，直接摆进维修间会像一根铁棍插在地上。
## 绕 X 轴 -90° 之后长轴落到 Z 上，厚度 0.036 变成高度，才是钳子平放的样子。
##
## 这里改的是模型自身的旋转，get_aabb() 会跟着重算，所以碰撞盒和贴地偏移都是对的。
const ROT_FIX := {
	"prop_bolt_cutters": Vector3(-90.0, 0.0, 0.0),
	# 储物柜模型的门朝 +X，其余道具一律按 -Z 当正面。转 90° 让门朝 -Z，
	# 靠墙生成时 yaw 才能把柜门转向房间，而不是转过去对着墙。
	"pp_locker_metal": Vector3(0.0, 90.0, 0.0),
	# Sketchfab 的储物柜也是门朝 +X（门板在 x=+0.25 面），同一套约定转 90°。
	# 注意：门节点 Locker_Door 的父节点 Locker_Body 带着 FBX 的 -90° X 轴修正，
	# 所以门在自己的局部空间里绕 Z 转才是"绕竖轴开合"，绕局部 Y 会变成翻盖。
	"sf_locker": Vector3(0.0, 90.0, 0.0),
}

static func get_rot(name: String) -> Vector3:
	return ROT_FIX.get(name, Vector3.ZERO)

## 把轴对齐盒按给定基旋转后重新求轴对齐盒（90° 整数倍时就是换轴，通用写法更省心）
static func _rot_aabb(box: AABB, basis: Basis) -> AABB:
	var center := box.get_center()
	var half := box.size * 0.5
	var res := AABB()
	var first := true
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p: Vector3 = center + basis * Vector3(half.x * sx, half.y * sy, half.z * sz)
				if first:
					res = AABB(p, Vector3.ZERO)
					first = false
				else:
					res = res.expand(p)
	return res

## 逻辑名 -> 模块内相对路径（相对 ROOT，不带 .gltf 后缀）
const CATALOG := {
	# ---- Backrooms 模块化建筑套件（OpenGameArt，CC0）----
	# 图片来源：https://opengameart.org/content/backrooms-builder-kit
	# 1/2/4/8 米制式；墙高以 #2x#N 的 N 为准（2x2=2m 高，2x3/4x4=其他）。
	"kit_wall_2x2": "imported/backrooms_kit/walls__walls__wall_2x2",
	"kit_wall_2x3": "imported/backrooms_kit/walls__walls__wall_2x3",
	"kit_wall_4x4": "imported/backrooms_kit/walls__walls__wall_4x4",
	"kit_corner_2x2": "imported/backrooms_kit/walls__corners__corner_2x2",
	"kit_corner_2x3": "imported/backrooms_kit/walls__corners__corner_2x3",
	"kit_corner_4x4": "imported/backrooms_kit/walls__corners__corner_4x4",
	"kit_t_2x2": "imported/backrooms_kit/walls__t_sections__t_section_2x2",
	"kit_t_2x3": "imported/backrooms_kit/walls__t_sections__t_section_2x3",
	"kit_t_4x4": "imported/backrooms_kit/walls__t_sections__t_section_4x4",
	"kit_floor_2x2": "imported/backrooms_kit/floors__floor_2x2",
	"kit_floor_4x4": "imported/backrooms_kit/floors__floor_4x4",
	"kit_ceiling_2x2": "imported/backrooms_kit/ceiling__ceiling_2x2",
	"kit_ceiling_4x4": "imported/backrooms_kit/ceiling__ceiling_4x4",
	"kit_ceiling_rect_2x2": "imported/backrooms_kit/ceiling__ceiling_rectangle_2x2",
	"kit_ceiling_rect_4x4": "imported/backrooms_kit/ceiling__ceiling_rectangle_4x4",
	"kit_trim_wall_2x2": "imported/backrooms_kit/trim__trim_wall_2x2",
	"kit_trim_wall_4x4": "imported/backrooms_kit/trim__trim_wall_4x4",
	"kit_trim_corner_2x2": "imported/backrooms_kit/trim__trim_corner_2x2",
	"kit_trim_corner_4x4": "imported/backrooms_kit/trim__trim_corner_4x4",
	"kit_trim_t_2x2": "imported/backrooms_kit/trim__trim_t_section_2x2",
	"kit_trim_t_4x4": "imported/backrooms_kit/trim__trim_t_section_4x4",
	"kit_stairs_2x2": "imported/backrooms_kit/stairs__stairs_2x2",
	"kit_stairs_4x2": "imported/backrooms_kit/stairs__stairs_4x2",
	"kit_light_square": "imported/backrooms_kit/lights__sqaure_drop_light",
	"kit_light_circle": "imported/backrooms_kit/lights__circle_drop_light",
	"kit_light_rect": "imported/backrooms_kit/lights__rectangle_drop_light",
	# ---- 家具（Poly Haven）----
	"shelf": "furniture/steel_frame_shelves_01/steel_frame_shelves_01_1k",
	"shelf_tall": "furniture/steel_frame_shelves_02/steel_frame_shelves_02_1k",
	"rack": "furniture/worn_metal_rack/worn_metal_rack_1k",
	"display_shelf": "furniture/wooden_display_shelves_01/wooden_display_shelves_01_1k",
	"filing_cabinet": "furniture/vintage_wooden_drawer_01/vintage_wooden_drawer_01_1k",
	"desk": "furniture/SchoolDesk_01/SchoolDesk_01_1k",
	"chair": "furniture/SchoolChair_01/SchoolChair_01_1k",
	"plastic_chair": "furniture/plastic_monobloc_chair_01/plastic_monobloc_chair_01_1k",
	"side_table": "furniture/side_table_01/side_table_01_1k",
	"sofa": "furniture/sofa_02/sofa_02_1k",
	"ottoman": "furniture/Ottoman_01/Ottoman_01_1k",
	# ---- 道具（Poly Haven）----
	# 瓶罐类：物品手持和掉落都直接吃这些真模型，不再用程序化圆柱。
	"plastic_bottle_gallon": "imported/polyhaven/plastic_bottle_gallon/plastic_bottle_gallon_1k",
	"wine_bottles_01": "imported/polyhaven/wine_bottles_01/wine_bottles_01_1k",
	"can_rusted": "imported/polyhaven/can_rusted/can_rusted_1k",
	"russian_food_cans_01": "imported/polyhaven/russian_food_cans_01/russian_food_cans_01_1k",
	"medical_box": "imported/polyhaven/medical_box/medical_box_1k",
	"spray_paint_bottles_02": "imported/polyhaven/spray_paint_bottles_02/spray_paint_bottles_02_1k",
	"trashcan": "props/metal_trash_can/metal_trash_can_1k",
	"trashbag": "props/trashbag/trashbag_1k",
	"box": "props/cardboard_box_01/cardboard_box_01_1k",
	"wet_floor_sign": "props/WetFloorSign_01/WetFloorSign_01_1k",
	"extinguisher": "props/korean_fire_extinguisher_01/korean_fire_extinguisher_01_1k",
	"hydrant": "props/fire_hydrant/fire_hydrant_1k",
	"fire_alarm": "props/fire_alarm/fire_alarm_1k",
	"tv": "props/Television_01/Television_01_1k",
	"laptop": "props/classic_laptop/classic_laptop_1k",
	"desk_lamp": "props/desk_lamp_arm_01/desk_lamp_arm_01_1k",
	"payphone": "props/korean_public_payphone_01/korean_public_payphone_01_1k",
	"camera": "props/security_camera_01/security_camera_01_1k",
	"power_box": "props/power_box_01/power_box_01_1k",
	"utility_box": "props/utility_box_01/utility_box_01_1k",
	"manhole_cover": "props/water_manhole_cover/water_manhole_cover_1k",
	"barrier": "props/concrete_road_barrier/concrete_road_barrier_1k",
	# ---- 工业 / 建筑构件（Poly Haven）----
	"airduct": "industrial/modular_airduct_rectangular_01/modular_airduct_rectangular_01_1k",
	"airduct_round": "industrial/modular_airduct_circular_01/modular_airduct_circular_01_1k",
	"pipes": "industrial/modular_industrial_pipes_01/modular_industrial_pipes_01_1k",
	"pipes_small": "industrial/modular_pipes/modular_pipes_1k",
	"shutter": "industrial/rollershutter_door/rollershutter_door_1k",
	"shutter_window": "industrial/rollershutter_window_01/rollershutter_window_01_1k",
	"fluorescent": "industrial/mounted_fluorescent_lights/mounted_fluorescent_lights_1k",
	"aircon": "industrial/exterior_aircon_unit/exterior_aircon_unit_1k",
	# ---- 植物（Poly Haven）----
	"plant": "nature/potted_plant_01/potted_plant_01_1k",
	"plant2": "nature/potted_plant_02/potted_plant_02_1k",
	"plant3": "nature/potted_plant_04/potted_plant_04_1k",
	"planter": "nature/planter_box_01/planter_box_01_1k",
	"pot": "nature/planter_pot_clay/planter_pot_clay_1k",
	# ---- 手工器具 / 工具（Poly Haven）----
	# "有人来过"的痕迹：工具随手丢在桌上地上，比纯空房间有故事感得多。
	"wrench": "tools/adjustable_wrench/adjustable_wrench_1k",
	"wrench2": "tools/combination_wrench/combination_wrench_1k",
	"hammer": "tools/cross_pein_hammer/cross_pein_hammer_1k",
	"pliers": "tools/pliers/pliers_1k",
	"pliers2": "tools/tongue_groove_pliers/tongue_groove_pliers_1k",
	"screwdriver": "tools/screwdriver/screwdriver_1k",
	"screwdrivers": "tools/screwdrivers_02/screwdrivers_02_1k",
	"toolbox": "tools/metal_toolbox/metal_toolbox_1k",
	"ladder": "tools/wooden_ladder/wooden_ladder_1k",
	"axe": "tools/wooden_axe_03/wooden_axe_03_1k",
	"knife": "tools/fish_knife/fish_knife_1k",
	# ---- 室内陈设（Poly Haven）----
	"frame": "interior/fancy_picture_frame_01/fancy_picture_frame_01_1k",
	"frame2": "interior/hanging_picture_frame_02/hanging_picture_frame_02_1k",
	"wall_clock": "interior/vintage_telephone_wall_clock/vintage_telephone_wall_clock_1k",
	"wall_clock2": "interior/wall_clock/wall_clock_1k",
	"bed_frame": "interior/old_bed_frame/old_bed_frame_1k",
	"day_bed": "interior/vintage_day_bed/vintage_day_bed_1k",
	"pillows": "interior/throw_pillows_01/throw_pillows_01_1k",
	"sconce": "interior/industrial_caged_sconce/industrial_caged_sconce_1k",
	"office_desk": "interior/metal_office_desk/metal_office_desk_1k",
	"notepads": "interior/office_notepads/office_notepads_1k",
	"torch": "interior/small_plastic_torch/small_plastic_torch_1k",
	"football": "interior/football/football_1k",
	# ---- 车与零件 ----
	"covered_car": "vehicle_parts/covered_car/covered_car_1k",
	"tyre": "vehicle_parts/old_tyre/old_tyre_1k",
	"wheel_rim": "vehicle_parts/rusted_wheel_rim_02/rusted_wheel_rim_02_1k",
	# ---- 车辆与路障（Kenney Car Kit，低模）----
	# 注意：Kenney 是**低模卡通**风格，和 Poly Haven 的写实 PBR 不同。
	# 只用在停车场/郊区这类"远景点缀"，别放近景。
	"car_sedan": "vehicles/kenney_car_kit/Models/GLB format/sedan",
	"car_suv": "vehicles/kenney_car_kit/Models/GLB format/suv",
	"car_van": "vehicles/kenney_car_kit/Models/GLB format/van",
	"car_taxi": "vehicles/kenney_car_kit/Models/GLB format/taxi",
	"car_truck": "vehicles/kenney_car_kit/Models/GLB format/truck",
	"car_delivery": "vehicles/kenney_car_kit/Models/GLB format/delivery",
	"car_police": "vehicles/kenney_car_kit/Models/GLB format/police",
	"car_ambulance": "vehicles/kenney_car_kit/Models/GLB format/ambulance",
	"car_garbage": "vehicles/kenney_car_kit/Models/GLB format/garbage-truck",
	"traffic_cone": "vehicles/kenney_car_kit/Models/GLB format/cone",
	"car_debris": "vehicles/kenney_car_kit/Models/GLB format/debris-door",
	# ---- 用户本地用 Blender 转进来的模型 ----
	# 这些来自工作区的 *.blend.zip（Poly Haven 的 .blend 包），
	# 经过 tools/convert_blend_to_glb.py 转换（贴图重映射 -> 降到 1K JPEG -> 内嵌 glb）。
	# 它们在 4K 下被缩到 1K，尺寸是真实比例。
	# 多数和上面的 Poly Haven glTF 版重复，这里只登记**没有 glTF 版**或需要单独指定的那几个。
	"blend_covered_car": "imported/covered_car_4k/covered_car_4k",
	"blend_trash_can": "imported/metal_trash_can_4k/metal_trash_can_4k",
	"blend_desk": "imported/metal_office_desk_4k/metal_office_desk_4k",
	"blend_bed": "imported/old_bed_frame_4k/old_bed_frame_4k",
	"blend_day_bed": "imported/vintage_day_bed_4k/vintage_day_bed_4k",
	"blend_ladder": "imported/wooden_ladder_4k/wooden_ladder_4k",
	"blend_toolbox": "imported/metal_toolbox_4k/metal_toolbox_4k",
	"blend_sconce": "imported/industrial_caged_sconce_4k/industrial_caged_sconce_4k",
	"blend_wall_clock": "imported/vintage_telephone_wall_clock_4k/vintage_telephone_wall_clock_4k",
	"blend_frame": "imported/fancy_picture_frame_01_4k/fancy_picture_frame_01_4k",
	"blend_frame2": "imported/hanging_picture_frame_02_4k/hanging_picture_frame_02_4k",
	"blend_notepads": "imported/office_notepads_4k/office_notepads_4k",
	"blend_torch": "imported/small_plastic_torch_4k/small_plastic_torch_4k",
	"blend_football": "imported/football_4k/football_4k",
	"blend_tyre": "imported/old_tyre_4k/old_tyre_4k",
	"blend_wheel_rim": "imported/rusted_wheel_rim_02_4k/rusted_wheel_rim_02_4k",
	"blend_pillows": "imported/throw_pillows_01_4k/throw_pillows_01_4k",
	"blend_fire_alarm": "imported/fire_alarm_4k/fire_alarm_4k",
	# ---- 用户第二批下载（素材/ 目录）----
	# 注意：tree_small_02 / grass_medium_01 / celandine_01 / sand_rocks_small_01
	# 四个已移出工程：Poly Haven 的 4K 高模（那棵树 260 万三角面，导出 199MB），
	# 不适合放进游戏。文件在 素材\_转为glb_但过大_未接入\ 里备用。
	"blend_notebook": "imported/binder_notebook_4k/binder_notebook_4k",
	"blend_stationery": "imported/stationery_supplies_4k/stationery_supplies_4k",
	"blend_tape": "imported/medical_tape_4k/medical_tape_4k",
	"blend_gasmask": "imported/old_gas_mask_4k/old_gas_mask_4k",
	"blend_lighter": "imported/vintage_lighter_4k/vintage_lighter_4k",
	"blend_boots": "imported/rubber_boots_4k/rubber_boots_4k",
	"blend_food": "imported/long_life_food_4k/long_life_food_4k",
	"blend_container": "imported/plastic_container_4k/plastic_container_4k",
	"blend_poles": "imported/modular_electricity_poles_4k/modular_electricity_poles_4k",
	"blend_cables": "imported/modular_electric_cables_4k/modular_electric_cables_4k",
	"blend_pipes": "imported/modular_industrial_pipes_01_4k/modular_industrial_pipes_01_4k",
	"blend_grass": "imported/grass_bermuda_01_4k/grass_bermuda_01_4k",
	"blend_periwinkle": "imported/periwinkle_plant_4k/periwinkle_plant_4k",
	"blend_boulder": "imported/namaqualand_boulder_02_4k/namaqualand_boulder_02_4k",
	# ---- 用户提供的实体模型（Quaternius CC-BY 3.0 / Rocketbox MIT，来源见 CREDITS.md）----
	# faceling: Animated Base Character (Quaternius, CC-BY 3.0)
	# wretch: Animated Zombie (Quaternius, CC-BY 3.0)
	# dog: Wolf (Quaternius, CC-BY 3.0)
	# bone_thief: Giant (Quaternius, CC-BY 3.0)
	# human: Security_Male_01 (Microsoft Rocketbox, MIT)。Blender 归一化到 1.78m，
	#        脚底 y=0、面朝 -Z，9,515 三角面 / 80 骨骼 / PBR 贴图内嵌。
	"user_human": "imported/user/user_human",
	"user_faceling": "imported/user/user_faceling",
	"user_wretch": "imported/user/user_wretch",
	"user_dog": "imported/user/user_dog",
	"user_bone_thief": "imported/user/user_bone_thief",
	"user_car": "imported/user/user_car",
	"user_office": "imported/user/user_office",
	"user_parking": "imported/user/user_parking",
	"user_crt": "imported/user/user_crt",
	# ---- 下载的写实家具 / 道具（Poly Haven CC0 + poly.pizza CC-BY 3.0）----
	# 都放在 imported/props/ 下：
	#   Poly Haven 是 gltf + bin + textures/ 三件套，这里指向文件夹里的 *_1k.gltf；
	#   poly.pizza 是单文件 .glb（文件名以 pp_ 开头），单位不统一，多数要缩。
	# 缩放系数见 SCALE_FIX，实测数据见 tools/diag_prop_heights.gd 的输出。
	# 用途对照表：assets/models/imported/props/MANIFEST_models.md
	"prop_desk_metal": "imported/props/metal_office_desk/metal_office_desk_1k",
	"prop_cabinet": "imported/props/drawer_cabinet/drawer_cabinet_1k",
	"pp_locker_metal": "imported/props/locker_metal/pp_locker_metal",
	"pp_file_cabinet": "imported/props/file_cabinet_4d/pp_file_cabinet",
	"prop_office_chair": "imported/props/pp_office_chair",
	"prop_arm_chair": "imported/props/modern_arm_chair_01/modern_arm_chair_01_1k",
	"prop_sofa": "imported/props/sofa_03/sofa_03_1k",
	"prop_coffee_table": "imported/props/CoffeeTable_01/CoffeeTable_01_1k",
	"prop_nightstand": "imported/props/ClassicNightstand_01/ClassicNightstand_01_1k",
	"prop_bed": "imported/props/GothicBed_01/GothicBed_01_1k",
	"prop_floor_lamp": "imported/props/pp_floor_lamp",
	"prop_shelf_steel": "imported/props/steel_frame_shelves_01/steel_frame_shelves_01_1k",
	"prop_trash_can_metal": "imported/props/metal_trash_can/metal_trash_can_1k",
	"prop_box_cardboard": "imported/props/cardboard_box_01/cardboard_box_01_1k",
	"prop_traffic_cone": "imported/props/pp_traffic_cone",
	"prop_extinguisher_kr": "imported/props/korean_fire_extinguisher_01/korean_fire_extinguisher_01_1k",
	"prop_toolbox_metal": "imported/props/metal_toolbox/metal_toolbox_1k",
	"prop_barrel": "imported/props/Barrel_01/Barrel_01_1k",
	"prop_tyre_old": "imported/props/old_tyre/old_tyre_1k",
	"prop_suitcase": "imported/props/vintage_suitcase/vintage_suitcase_1k",
	"prop_crate_wood": "imported/props/wooden_crate_01/wooden_crate_01_1k",
	"prop_table_wood": "imported/props/wooden_table_02/wooden_table_02_1k",
	"prop_chair_school": "imported/props/SchoolChair_01/SchoolChair_01_1k",
	"prop_whiteboard": "imported/props/pp_whiteboard",
	"prop_water_cooler": "imported/props/pp_water_cooler",
	"prop_printer": "imported/props/pp_printer",
	"prop_sink": "imported/props/pp_bathroom_sink",
	"prop_toilet": "imported/props/pp_toilet",
	"prop_mirror": "imported/props/ornate_mirror_01/ornate_mirror_01_1k",
	"prop_pallet": "imported/props/pp_wooden_pallet",
	"prop_vent": "imported/props/pp_vent_register",
	"prop_coat_rack": "imported/props/pp_coat_rack",
	"prop_hand_truck": "imported/props/hand_truck/hand_truck_1k",
	"prop_hydrant": "imported/props/fire_hydrant/fire_hydrant_1k",
	"prop_door_pp": "imported/props/pp_door",
	"prop_airduct": "imported/props/modular_airduct_rectangular_01/modular_airduct_rectangular_01_1k",
	# 复古保温瓶 0.31 米，真实比例不用缩放。杏仁水按 Wiki 设定就装在这种瓶子里。
	"prop_thermos": "imported/props/modified_thermos/modified_thermos_1k",

	# ---- 第三批：五金 / 保洁 / 化验 / 食物杂物（Poly Haven 1K，CC0）----
	# 2026-10-28 实测（tools/probe_polyhaven.gd）：这批全是真实比例，
	# 桶 0.88 米、断线钳 0.80 米、漂白水瓶 0.29 米，所以 SCALE_FIX 里不用登记。
	# 面数是选池子时的硬约束：香蕉 46k、化验台 42k 太重，只手工摆，
	# 进随机池的都是 4k 以下的（水泥袋 0.8k、锈罐 3.5k、钢桶 2.7k）。
	"prop_barrel_steel": "imported/polyhaven/Barrel_02/Barrel_02_1k",
	"prop_barrel_rusty": "imported/polyhaven/barrel_03/barrel_03_1k",
	"prop_ammo_box": "imported/polyhaven/ammo_box/ammo_box_1k",   # 0.26m -> 1.4x = 0.36m 弹药箱
	"prop_bananas": "imported/polyhaven/bananas/bananas_1k",
	"prop_binoculars": "imported/polyhaven/binoculars/binoculars_1k",
	"prop_bleach": "imported/polyhaven/bleach_bottle/bleach_bottle_1k",
	"prop_bolt_cutters": "imported/polyhaven/bolt_cutters_01/bolt_cutters_01_1k",
	"prop_blowtorch": "imported/polyhaven/brass_blowtorch/brass_blowtorch_1k",
	"prop_can_rusted": "imported/polyhaven/can_rusted/can_rusted_1k",
	"prop_cement_bag": "imported/polyhaven/cement_bag/cement_bag_1k",
	"prop_chemistry_set": "imported/polyhaven/chemistry_set/chemistry_set_1k",
	"prop_drill": "imported/polyhaven/drill_01/Drill_01_1k",      # 0.18m -> 1.5x = 0.27m 手电钻
	# ---- 第二批家具（Poly Haven，CC0）----
	# 2026-10-25 补：餐区、阅览区、储物区。之前这些位置没有模型，只能摆方块。
	# 实测尺寸见 tools/audit_models.gd 的输出，系数按"目标真实尺寸 / 实测"算。
	"prop_dining_table": "furniture2/dining_table/dining_table_1k",
	"prop_dining_chair": "furniture2/dining_chair_02/dining_chair_02_1k",
	"prop_bench_wood": "furniture2/painted_wooden_bench/painted_wooden_bench_1k",
	"prop_shelf_metal": "furniture2/Shelf_01/Shelf_01_1k",
	"prop_bookshelf": "furniture2/wooden_bookshelf_worn/wooden_bookshelf_worn_1k",
	"prop_cabinet_wood": "furniture2/modern_wooden_cabinet/modern_wooden_cabinet_1k",
	"prop_crate_plastic": "furniture2/plastic_crate_01/plastic_crate_01_1k",
	"prop_picnic_table": "furniture2/wooden_picnic_table/wooden_picnic_table_1k",
	# ---- 补齐两个只有调用方、没有登记的名字 ----
	# 2026-10-26：把全项目的 ModelsDB.has() 抓了一遍，只有这两个名字一直落空，
	# 于是 level_place 的 "cabinet" 和洞穴的 "namaqualand_boulder_02" 每次都在摆方块。
	# cabinet 就是 prop_cabinet 用的同一个抽屉柜（1.88 米高，缩到 1.80 米）；
	# namaqualand_boulder_02 就是 blend_boulder 指向的那个石头文件，名字本来就是它。
	"cabinet": "imported/props/drawer_cabinet/drawer_cabinet_1k",
	"namaqualand_boulder_02": "imported/namaqualand_boulder_02_4k/namaqualand_boulder_02_4k",
	# ---- Sketchfab 写实道具（CC-BY 4.0，必须署名，见 assets/models/CREDITS.md）----
	# 2026-11-24 接入。每个模型一个文件夹：gltf + bin + textures/，贴图走相对路径。
	# 缩放系数见 SCALE_FIX，实测数据见 tools/audit_models.gd 的输出。
	"sf_locker": "imported/props/sf_locker/sf_locker",
	"sf_water_bottle": "imported/props/sf_water_bottle/sf_water_bottle",
	"sf_soda_can": "imported/props/sf_soda_can/sf_soda_can",
	"sf_keys": "imported/props/sf_keys/sf_keys",
	"sf_walkie": "imported/props/sf_walkie/sf_walkie",
	"sf_glowstick": "imported/props/sf_glowstick/sf_glowstick",
	"sf_tablet": "imported/props/sf_tablet/sf_tablet",
	"sf_bandage": "imported/props/sf_bandage/sf_bandage",
	"sf_backpack": "imported/props/sf_backpack/sf_backpack",
	"sf_cardboard": "imported/props/sf_cardboard/sf_cardboard",
	# ---- Level 283 游乐场（2026-12-01）----
	# Blender 5.2 无头生成，真实米制，Y-up，原点在地面中心。见 assets/models/gen/。
	"pg_tube_red": "gen/pg_tube_red/pg_tube_red",
	"pg_tube_blue": "gen/pg_tube_blue/pg_tube_blue",
	"pg_tube_yellow": "gen/pg_tube_yellow/pg_tube_yellow",
	"pg_tube_window": "gen/pg_tube_window/pg_tube_window",
	"pg_castle_tower_big": "gen/pg_castle_tower_big/pg_castle_tower_big",
	"pg_castle_tower_small": "gen/pg_castle_tower_small/pg_castle_tower_small",
	"pg_castle_wall": "gen/pg_castle_wall/pg_castle_wall",
	"pg_castle_gate": "gen/pg_castle_gate/pg_castle_gate",
	"pg_spiral_slide": "gen/pg_spiral_slide/pg_spiral_slide",
	"pg_swing_set": "gen/pg_swing_set/pg_swing_set",
	"pg_seesaw": "gen/pg_seesaw/pg_seesaw",
	"pg_slide_small": "gen/pg_slide_small/pg_slide_small",
	"pg_merry_go_round": "gen/pg_merry_go_round/pg_merry_go_round",
	"pg_monkey_bars": "gen/pg_monkey_bars/pg_monkey_bars",
	"pg_soft_blocks": "gen/pg_soft_blocks/pg_soft_blocks",
	"pg_vending": "gen/pg_vending/pg_vending",
	"pg_booth_table": "gen/pg_booth_table/pg_booth_table",
	"pg_banquette": "gen/pg_banquette/pg_banquette",
	"pg_food_tray": "gen/pg_food_tray/pg_food_tray",
	"pg_balloon_red": "gen/pg_balloon_red/pg_balloon_red",
	"pg_balloon_yellow": "gen/pg_balloon_yellow/pg_balloon_yellow",
	"pg_balloon_blue": "gen/pg_balloon_blue/pg_balloon_blue",
	"pg_balloon_green": "gen/pg_balloon_green/pg_balloon_green",
	"pg_balloon_pink": "gen/pg_balloon_pink/pg_balloon_pink",
	"pg_ceiling_light": "gen/pg_ceiling_light/pg_ceiling_light",
	# ---- 网上检索的 CC0 / CC-BY 素材（署名见 assets/models/playground/CREDITS.md）----
	"pg_vending_textured": "playground/vending/davesparable_vending_machine/vending_machine",
	"pg_vending_b": "playground/vending/don_carson_vending_machine/vending_machine",
	"pg_play_structure": "playground/climb/play_structure/play_structure",
	"pg_jungle_gym": "playground/monkey_bars/jungle_gym_frame/jungle_gym_frame",
	"pg_chainlink": "playground/fence/chainlink_fence_panel/chainlink_fence_panel",
	"pg_burger": "playground/food/burger/burger",
	"pg_fries": "playground/food/fries/fries",
	"pg_soda_cup": "playground/food/soda_cup/soda_cup",
	"pg_sofa": "playground/booth/sofa_01/Sofa_01_1k",
}

static var _scenes := {}
static var _aabbs := {}
static var _missing := {}
## GLTFDocument 的运行时状态缓存（每个模型只解析一次）
static var _gltf_states := {}
static var _gltf_failed := {}

## 解析出实际文件路径。Poly Haven 是 .gltf（贴图外挂），Kenney 是 .glb（贴图内嵌）。
##
## 除了显式 CATALOG 映射，还支持**按文件名直接引用**两个扁平目录：
##   imported/kenney/<名字>    —— Kenney 套件（298 个）
##   imported/user/<名字>      —— 用户提供的模型（partygoer / smiley / office / map / neon）
## 这样不用在 CATALOG 里逐条登记（那会让本文件膨胀几百行）。
static func _resolve_path(name: String) -> String:
	if CATALOG.has(name):
		var stem := ROOT + "/" + str(CATALOG[name])
		for ext in [".gltf", ".glb"]:
			if ResourceLoader.exists(stem + ext):
				return stem + ext
		return ""
	# 回退：两个扁平目录，按名字直接找
	for sub in ["kenney", "user"]:
		var kstem: String = ROOT + "/imported/" + str(sub) + "/" + name
		for ext in [".gltf", ".glb"]:
			if ResourceLoader.exists(kstem + ext):
				return kstem + ext
	return ""

## 找**磁盘上的原始文件**，不管有没有被 Godot 导入过。
##
## 为什么需要：Godot 的 glb/gltf 导入器**只在编辑器里注册**，非编辑器运行时
## （headless 跑测试、导出的游戏）加载一个还没生成 .import 的文件会报
## `No loader found for resource: ...glb`。
## 但 `GLTFDocument` 是**运行时类**，可以绕开导入系统直接解析 —— 见 _gltf_state()。
static func _raw_path(name: String) -> String:
	var base := ""
	if CATALOG.has(name):
		base = ROOT + "/" + str(CATALOG[name])
	else:
		for sub in ["kenney", "user"]:
			var cand: String = ROOT + "/imported/" + str(sub) + "/" + name
			for ext in [".glb", ".gltf"]:
				if FileAccess.file_exists(cand + ext):
					return cand + ext
		return ""
	for ext in [".glb", ".gltf"]:
		if FileAccess.file_exists(base + ext):
			return base + ext
	return ""

## 用 GLTFDocument 在运行时解析一个 glb/gltf（绕开编辑器导入管线）。
##
## 关键：**GLTFDocument 和 GLTFState 必须成对缓存**。
## 试过只缓存 state 再拿一个新 doc 去 generate_scene() —— 会得到空节点（0 网格），
## 因为 state 与产生它的那个 document 是绑定的。
static func _gltf_state(name: String):
	if _gltf_states.has(name):
		return _gltf_states[name]
	if _gltf_failed.has(name):
		return null
	var p := _raw_path(name)
	if p == "":
		_gltf_failed[name] = true
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(p, st)
	if err != OK:
		_gltf_failed[name] = true
		return null
	# 成对存：{"doc": ..., "state": ...}
	var pair := {"doc": doc, "state": st}
	_gltf_states[name] = pair
	return pair

## 用 GLTFDocument 现场造一个实例（用于未经导入的 glb）。
## 用**当初解析它的那个 document** 来 generate_scene，才能造出完整节点。
##
## 性能：generate_scene() 每次都会重建整棵节点树和网格资源，单个模型 20~40ms。
## 分块流式加载每帧都在建块，这个开销直接顶穿帧预算。所以第一次生成后
## 把它 pack() 成 PackedScene 缓存起来，之后只做 instantiate()（~0.1ms）。
static var _gltf_packed := {}

static func _instantiate_gltf(name: String) -> Node3D:
	if _gltf_packed.has(name):
		return (_gltf_packed[name] as PackedScene).instantiate() as Node3D
	var pair = _gltf_state(name)
	if pair == null:
		return null
	var doc: GLTFDocument = pair["doc"]
	var st: GLTFState = pair["state"]
	var n = doc.generate_scene(st)
	if n == null:
		return null
	var ps := PackedScene.new()
	if ps.pack(n) == OK:
		_gltf_packed[name] = ps
	return n as Node3D

## 模型是否存在（用来决定要不要回退到程序化方块）。
## 两条路：① 已被编辑器导入（PackedScene 可加载）；② 有原始文件，能走 GLTFDocument。
static func has(name: String) -> bool:
	if _scenes.has(name):
		return _scenes[name] != null
	if _missing.has(name):
		return false
	if _resolve_path(name) != "":
		return true
	# 未被导入但有原始文件：GLTFDocument 能现场解析
	if _raw_path(name) != "":
		return true
	_missing[name] = true
	return false

## 取 PackedScene（缓存）。**未经导入的模型会返回 null**，
## 这种模型请用 spawn() —— 它会走 GLTFDocument 运行时解析。
static func get_scene(name: String):
	if _scenes.has(name):
		return _scenes[name]
	var p := _resolve_path(name)
	if p == "":
		return null
	var ps = load(p)
	_scenes[name] = ps
	return ps

## 模型的局部包围盒（已乘缩放系数，用来算碰撞体、地面偏移）
static func get_aabb(name: String) -> AABB:
	if _aabbs.has(name):
		return _aabbs[name]
	var n: Node = null
	var ps = get_scene(name)
	if ps != null:
		n = ps.instantiate()
	else:
		n = _instantiate_gltf(name)
	if n == null:
		return AABB()
	var box := _calc_aabb(n)
	n.free()
	box = AABB(box.position * get_scale(name), box.size * get_scale(name))
	var rot := get_rot(name)
	if rot != Vector3.ZERO:
		box = _rot_aabb(box, Basis.from_euler(rot * (PI / 180.0)))
	_aabbs[name] = box
	return box

static func _calc_aabb(root: Node) -> AABB:
	var result := AABB()
	var first := true
	# 栈里带累积变换：下载来的 glTF 经常是 "Root -> RootNode(带缩放) -> 网格"，
	# 只乘网格自己的 transform 会漏掉中间层的缩放，量出来的尺寸会小好几倍
	# （pp_printer 就因此量出 4507 而不是真实的 20296）。
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair = stack.pop_back()
		var cur: Node = pair[0]
		var xf: Transform3D = pair[1]
		if cur is Node3D:
			xf = xf * (cur as Node3D).transform
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			# 被藏掉的网格（武器之类）不参与尺寸计算
			if not vi.visible:
				continue
			var box := vi.get_aabb()
			for p in [box.position, box.position + box.size,
					box.position + Vector3(box.size.x, 0, 0), box.position + Vector3(0, box.size.y, 0),
					box.position + Vector3(0, 0, box.size.z)]:
				var w: Vector3 = xf * p
				if first:
					result = AABB(w, Vector3.ZERO)
					first = false
				else:
					result = result.expand(w)
		for c in cur.get_children():
			stack.append([c, xf])
	return result

## 实例化一个模型（已应用缩放修正表）。返回 {"node", "size", "height", "aabb", "scale"}
## 找不到模型时 node 为 null，调用方应回退到程序化方块。
##
## 两条路：① 已导入 -> PackedScene.instantiate()；
##         ② 未导入但有原始文件 -> GLTFDocument 现场解析（见 _instantiate_gltf）。
static func spawn(name: String) -> Dictionary:
	var n: Node3D = null
	var ps = get_scene(name)
	if ps != null:
		n = ps.instantiate()
	else:
		n = _instantiate_gltf(name)
	if n == null:
		return {"node": null, "size": Vector3.ZERO, "height": 0.0, "scale": 1.0}
	var sc := get_scale(name)
	n.scale = Vector3(sc, sc, sc)
	n.rotation_degrees = get_rot(name)
	# 有些模型自带一个根偏移，这里沿用它内部的变换
	n.position = Vector3.ZERO
	var box := get_aabb(name)
	return {"node": n, "size": box.size, "height": box.size.y, "aabb": box, "scale": sc}

## 实例化并加一个盒状碰撞体。
## 返回的 node 是一个 Node3D 容器（含模型 + StaticBody3D），调用方直接 add_child 即可。
static func spawn_with_collision(name: String) -> Dictionary:
	var info := spawn(name)
	if info["node"] == null:
		return info
	var box: AABB = info["aabb"]
	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	# 稍微收一点，避免贴墙时卡住玩家
	sh.size = Vector3(maxf(box.size.x - 0.04, 0.05), maxf(box.size.y - 0.04, 0.05), maxf(box.size.z - 0.04, 0.05))
	cs.shape = sh
	cs.position = box.get_center()
	body.add_child(cs)
	var holder := Node3D.new()
	holder.add_child(info["node"])
	holder.add_child(body)
	return {"node": holder, "size": box.size, "height": box.size.y, "aabb": box, "scale": info["scale"]}

## 生成一个"脚底贴地、水平居中"的容器。返回 {"node", "size", "height", "scale"}。
##
## 和 spawn() 的区别：spawn() 直接把模型根节点给你，模型自己的原点在哪就摆在哪；
## 而下载来的 poly.pizza 模型原点经常离谱（pp_printer 的网格坐标偏了 240 米），
## 这里把模型塞进一个容器，按 AABB 把它的脚底挪到 y=0、水平中心挪到 x/z=0，
## 调用方只要把容器放到目标点就行，不用再自己算偏移。
##
## collide=true 时附带一个 AABB 盒碰撞（大型家具用，小杂物不要）。
## 节点当前变换下的真实包围盒。手动累积变换，不依赖节点是否已进场景树。
## 和 get_aabb() 的区别：get_aabb 是把原始 AABB 绕原点转一次，
## 对带 ROT_FIX 的模型，这个结果的中心和模型实际占的位置差一次旋转
## （尺寸对、位置错）。摆家具、算隔板必须用这个。
static func real_aabb(root: Node) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var n: Node = pair[0]
		var xf: Transform3D = pair[1]
		var t: Transform3D = xf
		if n is Node3D:
			t = xf * (n as Node3D).transform
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var b: AABB = t * (n as MeshInstance3D).get_aabb()
			out = b if first else out.merge(b)
			first = false
		for c in n.get_children():
			stack.append([c, t])
	return out

static func spawn_grounded(name: String, collide := false) -> Dictionary:
	var info := spawn(name)
	if info["node"] == null:
		return info
	var box: AABB = info["aabb"]
	var holder := Node3D.new()
	var model: Node3D = info["node"]
	# 居中用实测包围盒。get_aabb 对带 ROT_FIX 的模型给的是"转过的 AABB"，
	# 中心差一次旋转，照它平移柜子会偏出半个身位，隔板就戳到柜体外面。
	var real := real_aabb(model)
	var off := Vector3.ZERO
	if real.size.length() > 0.001:
		off = Vector3(-real.get_center().x, -real.position.y, -real.get_center().z)
	else:
		off = Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)
	# 把模型摆到"脚底在原点、水平居中"的位置
	model.position = off
	holder.add_child(model)
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		# 稍微收一点，避免贴墙时卡住玩家
		sh.size = Vector3(maxf(box.size.x - 0.04, 0.05),
			maxf(box.size.y - 0.02, 0.05), maxf(box.size.z - 0.04, 0.05))
		cs.shape = sh
		cs.position = Vector3(0, box.size.y * 0.5, 0)
		body.add_child(cs)
		holder.add_child(body)
	return {"node": holder, "size": box.size, "height": box.size.y,
		"aabb": box, "scale": info["scale"]}

## 列出所有可用（文件存在）的逻辑名，方便排查
static func available() -> Array:
	var out: Array = []
	for k in CATALOG.keys():
		if has(k):
			out.append(k)
	return out