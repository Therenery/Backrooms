extends SceneTree
## 交互射线探针：把每种互动道具单独摆出来，从玩家眼高沿 -Z 打物理射线。
##
## 为什么需要它：probe_interact_count.gd 只数"有没有 ilabel/interact 方法"，
## 碰撞体 shape 为 null 的道具照样能通过。实测玩家按 E 走的是
## player.interact_target() 的 intersect_ray，所以这里直接复现那条射线。
##
## 用法（在项目根目录）：
##   godot --headless --path . --script res://tools/probe_interact_ray.gd
## 退出码 0 = 全部命中。
##
## 摆放方式：每个道具按自身碰撞盒中心对齐到眼高 EYE，射线严格水平朝 -Z。
## 道具之间隔 SPACING 米，避免射线打到邻居。

const EYE := 1.6
const RAY_FROM_Z := 2.6
const RAY_TO_Z := -1.2
const SPACING := 6.0
## 等物理服务器把这些 Area3D/Shape 注册进空间再打射线
const PHYSICS_WAIT_FRAMES := 4
## 与 player.interact_target() 一致的遮挡层
const RAY_MASK := 1 | 4 | 8 | 16
## 对照组的 x 坐标，和正式道具隔开，避免互相遮挡
const CONTROL_X := -30.0

var frame := 0
var built := false
var props: Array = []   # [{"name": String, "node": Node3D}]
var ctl_empty: Area3D
var ctl_shaped: Area3D

func _process(_delta: float) -> bool:
	frame += 1
	if not built:
		_build()
		built = true
		return false
	if frame < PHYSICS_WAIT_FRAMES:
		return false
	var fails := _cast_all()
	quit(0 if fails == 0 else 1)
	return true

func _build() -> void:
	var P = load("res://scripts/world/props.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261026
	# 覆盖 P0-1 涉及的全部场景道具，外加同类的容器/门/通道
	var makers := [
		["bed", func(): return P.bed()],
		["computer", func(): return P.computer("reactos")],
		["vending", func(): return P.vending()],
		["shelf", func(): return P.shelf()],
		["crafting_table", func(): return P.crafting_table()],
		["sign", func(): return P.sign("测试", "test", 2.0)],
		["ext_mount", func(): return P.ext_mount()],
		["sewer_grate", func(): return P.sewer_grate(0)],
		["sewer_ladder", func(): return P.sewer_ladder()],
		["window_entity", func(): return P.window_entity()],
		["fridge", func(): return P.container("fridge", [])],
		["fountain", func(): return P.container("fountain", [])],
		["car", func(): return P.container("car", [])],
		["exit_door", func(): return P.exit_door("metal", "L1", rng)],
		["passage", func(): return P.passage("door", "L1")],
	]
	var x := 0.0
	for m in makers:
		var n = (m[1] as Callable).call()
		if n == null or not (n is Node3D):
			print("  BUILD FAIL: ", m[0])
			props.append({"name": m[0], "node": null})
			continue
		n.name = "Probe_" + str(m[0])
		root.add_child(n)
		# 把碰撞盒中心抬到眼高，射线才能水平穿过（低矮道具如地漏/工作台）
		var center := _shape_center(n)
		if center != null:
			n.global_position = Vector3(x, EYE - float(center.y), 0)
		else:
			n.global_position = Vector3(x, 0, 0)
		props.append({"name": m[0], "node": n})
		x += SPACING
	_build_controls()

## 自检对照：空 shape 必须打不中，有 shape 必须命中。
## 没有这组对照，探针只能证明"当前全部命中"；一旦射线逻辑退化，
## 整批空碰撞体仍可能全 PASS，P0-1 的盲区就等于没补上。
func _build_controls() -> void:
	ctl_empty = _make_control("ProbeControlEmpty", false)
	ctl_empty.global_position = Vector3(CONTROL_X, EYE, 0)
	ctl_shaped = _make_control("ProbeControlShaped", true)
	ctl_shaped.global_position = Vector3(CONTROL_X - SPACING, EYE, 0)

func _make_control(nm: String, with_shape: bool) -> Area3D:
	var a := Area3D.new()
	a.name = nm
	a.collision_layer = 8
	a.collision_mask = 0
	var cs := CollisionShape3D.new()
	if with_shape:
		var b := BoxShape3D.new()
		b.size = Vector3(1, 1, 1)
		cs.shape = b
	a.add_child(cs)
	root.add_child(a)
	return a

## 找道具自己的第一个碰撞体，返回它在节点局部坐标里的中心（无 shape 返回 null）
func _shape_center(n: Node) -> Variant:
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CollisionShape3D:
			var cs := cur as CollisionShape3D
			if cs.shape != null:
				return n.to_local(cs.global_position)
		for c in cur.get_children():
			stack.append(c)
	return null

func _cast_all() -> int:
	var space := root.world_3d.direct_space_state
	var fails := 0
	print("---- self-check ----")
	var ctl_fails := _check_controls(space)
	print("---- interact ray probe ----")
	print("%-16s %-6s %s" % ["prop", "hit", "collider"])
	for e in props:
		var name: String = str(e["name"])
		var n = e["node"]
		if n == null or not is_instance_valid(n):
			print("%-16s %-6s %s" % [name, "NO", "(build failed)"])
			fails += 1
			continue
		var shape_center = _shape_center(n)
		var from := Vector3(n.global_position.x, EYE, RAY_FROM_Z)
		var to := Vector3(n.global_position.x, EYE, RAY_TO_Z)
		var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK)
		q.collide_with_areas = true
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			print("%-16s %-6s %s" % [name, "NO", "射线未命中" + ("（无碰撞体/空 shape）" if shape_center == null else "")])
			fails += 1
			continue
		var c = hit.get("collider")
		var ok_type := c is Area3D or c is StaticBody3D
		var ok_owner := _belongs_to(c, n)
		var ok_interact := _find_interactable(c) != null
		var ok: bool = ok_type and ok_owner and ok_interact
		var cls: String = c.get_class() if c != null else "null"
		var node_name := str(c.name) if c != null else "null"
		print("%-16s %-6s %s (%s)%s" % [name, "yes" if ok else "NO", node_name, cls,
			"" if ok else "  期望本道具的 Area3D/StaticBody3D 且带交互方法"])
		if not ok:
			fails += 1
	print("----")
	print("hit %d/%d" % [props.size() - fails, props.size()])
	if fails == 0 and ctl_fails == 0:
		print("PROBE interact ray PASS")
	else:
		print("PROBE interact ray FAILED")
	return fails + ctl_fails

func _check_controls(space: PhysicsDirectSpaceState3D) -> int:
	var ctl_fails := 0
	if ctl_empty == null or ctl_shaped == null:
		print("controls         NO     (对照节点缺失)")
		return 1
	var e := _ray_at(space, ctl_empty.global_position.x)
	var s := _ray_at(space, ctl_shaped.global_position.x)
	var empty_ok: bool = e.is_empty()
	var shaped_ok: bool = not s.is_empty() and s.get("collider") == ctl_shaped
	print("%-16s %-6s %s" % ["empty-shape ctl", "miss" if empty_ok else "HIT",
		"空 shape 不应被命中" if empty_ok else "射线打中了空 shape，判定逻辑失效"])
	print("%-16s %-6s %s" % ["shaped ctl", "hit" if shaped_ok else "MISS",
		"对照命中" if shaped_ok else "有 shape 却未命中，物理查询异常"])
	if not empty_ok:
		ctl_fails += 1
	if not shaped_ok:
		ctl_fails += 1
	return ctl_fails

func _ray_at(space: PhysicsDirectSpaceState3D, x: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, EYE, RAY_FROM_Z),
		Vector3(x, EYE, RAY_TO_Z), RAY_MASK)
	q.collide_with_areas = true
	return space.intersect_ray(q)

## 命中的碰撞体必须属于本道具实例，避免打到隔壁道具也算过
func _belongs_to(c: Node, prop: Node) -> bool:
	var cur := c
	for _i in range(8):
		if cur == null:
			return false
		if cur == prop:
			return true
		cur = cur.get_parent()
	return false

## 复刻 player.interact_target()：最多向上找 4 层父节点
func _find_interactable(c: Node) -> Node:
	var cur := c
	for _i in range(4):
		if cur == null:
			return null
		if cur.has_method("ilabel") or cur.has_method("interact"):
			return cur
		cur = cur.get_parent()
	return null
