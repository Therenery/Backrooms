extends SceneTree
## 量 imported/props/ 下每个模型的真实包围盒，核对缩放系数是否把尺寸调到了目标值。
## 用法：godot --headless --path . --script res://tools/diag_prop_heights.gd
##
## "原始高度"是**没有乘 SCALE_FIX** 的实测值；"系数"是 models.gd 里实际用的值；
## "成品高度"= 原始高度 × 系数，应该接近"目标高度"。
## 目标值和系数都是按这个脚本量出来的，不靠拍脑袋。

var _done := false

## 逻辑名 -> 目标高度（米）
const TARGETS := {
	"prop_desk_metal": 0.75,       # 办公桌台面高
	"prop_cabinet": 1.80,          # 文件柜
	"prop_office_chair": 1.00,     # 转椅
	"prop_arm_chair": 0.90,        # 休息区扶手椅
	"prop_sofa": 0.85,             # 沙发靠背高
	"prop_coffee_table": 0.45,     # 茶几
	"prop_nightstand": 0.65,       # 床头柜
	"prop_bed": 1.53,              # 含床头板的总高（床面约 0.6），原模型已是真实比例
	"prop_floor_lamp": 1.70,       # 落地灯
	"prop_shelf_steel": 2.00,      # 货架
	"prop_trash_can_metal": 0.91,  # 垃圾桶
	"prop_box_cardboard": 0.50,    # 纸箱
	"prop_traffic_cone": 0.70,     # 锥桶
	"prop_extinguisher_kr": 0.60,  # 灭火器
	"prop_toolbox_metal": 0.35,    # 工具箱
	"prop_barrel": 0.88,           # 铁桶
	"prop_tyre_old": 0.60,         # 轮胎（直径）
	"prop_suitcase": 0.57,         # 行李箱
	"prop_crate_wood": 0.35,       # 木箱
	"prop_table_wood": 0.80,       # 木桌
	"prop_chair_school": 1.01,     # 椅子
	"prop_whiteboard": 1.20,       # 白板
	"prop_water_cooler": 1.11,     # 饮水机
	"prop_printer": 0.45,          # 打印机
	"prop_sink": 0.48,             # 洗手盆（挂墙）
	"prop_toilet": 0.80,           # 马桶
	"prop_mirror": 0.74,           # 镜子
	"prop_pallet": 0.23,           # 托盘
	"prop_vent": 0.45,             # 通风口格栅
	"prop_coat_rack": 1.80,        # 衣帽架
	"prop_hand_truck": 1.40,       # 手推车
	"prop_hydrant": 0.80,          # 消防栓
	"prop_door_pp": 2.05,          # 门
	"prop_airduct": 1.26,          # 通风管道（截面高）
}

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var ModelsDB := preload("res://scripts/world/models.gd")
	print("== 道具模型高度实测 ==")
	print("  %-22s %9s %9s %8s %9s %9s  %s" % [
		"逻辑名", "原始高(m)", "宽(m)", "深(m)", "系数", "成品高(m)", "目标/状态"])
	var bad := 0
	for k in TARGETS.keys():
		var un := str(k)
		if not ModelsDB.has(un):
			print("  %-22s 【文件缺失】" % un)
			bad += 1
			continue
		var r: Dictionary = ModelsDB.spawn(un)
		var n = r.get("node")
		if n == null:
			print("  %-22s 【加载失败】" % un)
			bad += 1
			continue
		# get_aabb 已经乘过当前 SCALE_FIX，这里除回去得到原始尺寸
		var box: AABB = ModelsDB.get_aabb(un)
		var cur := ModelsDB.get_scale(un)
		var raw_h := box.size.y / maxf(cur, 0.00000001)
		var raw_w := box.size.x / maxf(cur, 0.00000001)
		var raw_d := box.size.z / maxf(cur, 0.00000001)
		var tgt: float = TARGETS[un]
		var got := raw_h * cur
		var diff := absf(got - tgt) / maxf(tgt, 0.0001)
		var flag := "OK" if diff <= 0.05 else "偏差 %.0f%%" % (diff * 100.0)
		if diff > 0.05:
			bad += 1
		print("  %-22s %9.3f %9.3f %8.3f %9.5f %9.3f  目标 %.2f  %s" % [
			un, raw_h, raw_w, raw_d, cur, got, tgt, flag])
		(n as Node3D).free()
	print("== 完成：%d 个模型，%d 个超出 5%% 容差 ==" % [TARGETS.size(), bad])
	quit(0)
	return true
