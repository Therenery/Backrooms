extends Node3D
## 一块地上的散落物。
##
## 渲染：一类一个 MultiMesh，五个 draw call 画完一百多件，远处几乎零成本。
## 交互：玩家走到 6.5 米内，那一件"升格"成一个正常的 Pickup 节点，于是地上的
## 纸团和箱子上的补给是同一套东西——同样的名字标签、同样的 E 键、同样的走近
## 就捡。玩家走远、东西又没被动过，再降回批量渲染。
##
## 为什么要升格：MultiMesh 不参与射线检测，也没法单独挂碰撞。整块都做成独立
## 节点的话，一块一百多件就是一百多个 Area3D 加一百多个 _process，物理和脚本
## 开销都吃不消；只在近处把视野里那几件实体化，代价就只是几个节点。

const PickupsScript := preload("res://scripts/world/pickups.gd")

## 升格 / 降回的距离。两个值拉开，站在边界上才不会反复切换。
const PROMOTE_R := 6.5
const DEMOTE_R := 9.5
## 每 0.25 秒最多升格几件。刚进一块地时几十件同时进圈，一次全建完会掉一帧。
const MAX_PER_TICK := 4
## 降回守卫：被磁吸拖走过、或者已经被捡掉一部分的，就留在世界里别塞回地上
const DEMOTE_SLACK := 0.25
## 隐藏实例用的缩放。MultiMesh 没有逐实例可见性，缩到 0 是最省的做法。
const HIDDEN := Vector3(0.001, 0.001, 0.001)

## 每一件的状态。用整数而不是"节点是不是 null"来判断，因为节点被 queue_free
## 之后字典里那一格会被引擎清成 null——只看 null 分不清"还没升格"和"刚被捡走"，
## 后者会被当成前者重新升格一次，地上的纸团就永远捡不完。
const ST_SCATTER := 0   # 还在 MultiMesh 里
const ST_LIVE := 1      # 已经升格成 Pickup 节点
const ST_TAKEN := 2     # 被捡走，实例永久隐藏

var _recs: Array = []
var _tick := 0.0
## 块内序号。uid 是"块坐标 + 这个序号"编出来的，所以一块里所有种类必须共用一个计数器，
## 否则五种杂物各自从 0 数起会撞号。
var _next := 0

## 把一整组 MultiMesh 实例登记进来。id 是物品 id，实例姿态从 MultiMesh 里读，
## 这样碎屑层只管算姿态，这里只管交互。
## taken 里已有的 uid 说明存档里早就捡走了：实例直接隐藏，不参与任何逻辑。
## xforms 是这块地面已经算好的姿态表（和写进 MultiMesh 的是同一份）。
## 有就直接用，没有才回头从 MultiMesh 读——读回要走 GPU，headless 下拿到的永远是单位阵。
func attach(id: String, mm: MultiMesh, uid_of := Callable(), taken := {}, xforms := []) -> void:
	for i in range(mm.instance_count):
		var uid := -1
		if uid_of.is_valid():
			uid = int(uid_of.call(_next))
		_next += 1
		var xf: Transform3D = xforms[i] if i < xforms.size() else mm.get_instance_transform(i)
		var rec := {
			"id": id,
			"mm": mm,
			"idx": i,
			"xf": xf,
			"uid": uid,
			"node": null,
			"state": ST_SCATTER,
		}
		if uid >= 0 and taken.has(uid):
			_hide(rec, true)
			rec["state"] = ST_TAKEN
		_recs.append(rec)

func count() -> int:
	return _recs.size()

func _process(delta: float) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 0.25
	var p = get_tree().get_first_node_in_group("player")
	if p == null:
		return
	var pp: Vector3 = p.global_position
	var budget := MAX_PER_TICK
	for r in _recs:
		var st := int(r["state"])
		if st == ST_TAKEN:
			continue
		var g: Vector3 = to_global(r["xf"].origin)
		var d := Vector2(pp.x - g.x, pp.z - g.z).length()
		if st == ST_LIVE:
			var n = r["node"]
			if n == null or not is_instance_valid(n):
				# 升格出来的节点没了，只可能是被捡走了。实例保持隐藏。
				r["node"] = null
				r["state"] = ST_TAKEN
			elif d > DEMOTE_R:
				_demote(r, g)
			continue
		if d <= PROMOTE_R and budget > 0:
			budget -= 1
			r["node"] = _promote(r)
			r["state"] = ST_LIVE

func _promote(r: Dictionary) -> Node:
	var xf: Transform3D = r["xf"]
	_hide(r, true)
	# 节点原点落在地面上，高度和朝向由 xf 带过去——和批量渲染那份逐位相同。
	var pos := Vector3(xf.origin.x, 0.0, xf.origin.z)
	# 姿态只能留"离地高度 + 朝向"：xf.origin 里的 x/z 是块内坐标，节点位置已经带了
	# 一份，整份塞进去等于加两遍，升格出来的东西会飞出十几米，原地看起来就是"走近就没了"。
	var rest := Transform3D(xf.basis, Vector3(0.0, xf.origin.y, 0.0))
	# uid 一起带过去：捡起来时 Pickup 会把它写进存档，下一块不再长出来。
	return PickupsScript.spawn(self, str(r["id"]), 1, pos, {}, int(r["uid"]), rest)

func _demote(r: Dictionary, g: Vector3) -> void:
	var n = r["node"]
	if n == null or not is_instance_valid(n):
		return
	# 被玩家碰倒过、被风吹动过的都不降回 MultiMesh：批量实例里存的是原来
	# 站着的姿态和位置，塞回去等于让倒下的瓶子自己站起来、被吹走的纸团自己飞回去。
	# 留在世界里当普通掉落物就行。
	if bool(n.get("knocked")) or bool(n.get("moved")):
		return
	if int(n.count) != 1 or n.global_position.distance_to(g) > DEMOTE_SLACK:
		return
	n.queue_free()
	r["node"] = null
	r["state"] = ST_SCATTER
	_hide(r, false)

func _hide(r: Dictionary, on: bool) -> void:
	var mm: MultiMesh = r["mm"]
	var xf: Transform3D = r["xf"]
	if on:
		xf.basis = Basis().scaled(HIDDEN)
	mm.set_instance_transform(int(r["idx"]), xf)
