extends CharacterBody3D
## 玩家：第一人称控制、物品栏、使用/投掷/挥拳、手电、蹲伏、体力、
## 饥饿与理智代谢、观察者/创造飞行。联机时把自己的变换发给服务器。
##
## 节点结构在 **scenes/player/player.tscn** 里（可视化编辑）：
##   Player (CharacterBody3D)          <- 本脚本挂这里
##   ├── BodyShape (CollisionShape3D)
##   ├── Head (Node3D)                 <- 视角俯仰
##   │   ├── Camera (Camera3D)
##   │   │   ├── Flashlight (SpotLight3D)
##   │   │   └── ItemMount (Node3D)    <- 手持物挂点
##   │   └── HandLight (OmniLight3D)
## 脚本**不再自己 new 这些节点**，只引用它们。

## 外部模型库（给玩家加可见的身体模型用）。工程约定：不用 class_name，一律 preload。
const ModelsDB := preload("res://scripts/world/models.gd")
## 图标总表（交互提示用哪个图标）
const Icons := preload("res://scripts/ui/ui_icons.gd")
## 上弦闹钟：放下之后自己响，响的时候把整层实体往那边引
const AlarmClockScript := preload("res://scripts/props/alarm_clock.gd")

const WALK_SPEED := 3.4
const RUN_SPEED := 5.6
const CROUCH_SPEED := 1.7
const FLY_SPEED := 9.0
const JUMP_VEL := 4.8
## L7 游泳：横向速度低于走路，垂直靠跳跃/蹲伏控制。
const SWIM_SPEED := 2.2
const SWIM_RUN := 3.5
const SWIM_UP := 2.3
const SWIM_DOWN := 2.3
## Wiki 原文：空气允许屏息约 30 分钟。这里按秒计。
const BREATH_MAX := 1800.0
## 快捷栏格数（HUD 底部 9 格）。扁平物品数组的前 INV_HOT 格就是快捷栏。
const INV_HOT := 9

## 空身负重（kg）。身上的衣服、口袋里的零碎不算，超过这个数才开始变慢。
## 8kg 大约是十瓶水，或者一个灭火器加几件杂物——轻装探索不该有任何惩罚。
const FREE_MASS := 8.0
## 超重减速：每多 1kg 掉 2% 速度，最低压到 ×0.55。
## 20kg 掉到 0.76，30kg 掉到 0.56，再往上就到底了。
const MASS_SLOW := 0.020
const MASS_SLOW_MIN := 0.55
## 超重耐力惩罚：每公斤额外多烧 0.22/s。跑起来 14/s 是基准，
## 背 40kg 时接近 23/s，满条体力只能冲刺 4 秒半。
const MASS_STAMINA := 0.22

## 穿戴槽位固定顺序；get_inventory() 按这个顺序拼扁平数组。
const SLOT_ORDER := [
	"hand_l", "hand_r",
	"pocket_0", "pocket_1", "pocket_2", "pocket_3",
	"satchel_l", "satchel_r",
	"waist",
	"back", "chest",
	"towed",
]
## 不装容器也自带 1 格的槽位。
const FIXED_SLOTS := ["hand_l", "hand_r", "pocket_0", "pocket_1", "pocket_2", "pocket_3"]
## 容器物品的 slot 字段 -> 可以装它的穿戴槽位。
const CONTAINER_TARGETS := {
	"satchel": ["satchel_l", "satchel_r"],
	"waist": ["waist"],
	"back": ["back", "chest"],
	"towed": ["towed"],
}

## 物品栏：槽位名 -> {container: 容器物品 id 或 "", items: [{id,n,meta}, ...]}
var inv: Dictionary = {}
var hot := 0
var flying := false
var dead := false
var yaw := 0.0
var pitch := 0.0
var crouched := false
## 躲藏：正缩在哪个柜子里。非空时移动锁死、实体感知不到（见 entity._nearest_player）。
var hidden_in: Node3D = null
var _hide_return := Vector3.ZERO
var _hide_yaw := 0.0
var speed2d := 0.0
var punch_cd := 0.0
var light_charge := 0.0      # 手持光源剩余时间（打火机/荧光棒）
var phone_light := false
var battery := 100.0         # 个人设备电量
var net_timer := 0.0
## L7 水下状态：屏息余量、相机环境覆盖、入水/出水边沿。
var breath := BREATH_MAX
var underwater := false
var swimming := false
var _uw_env: Environment = null
var _breath_warn_low := false
var _breath_warn_crit := false
var _was_underwater := 0.0

# 这些节点在 scenes/player/player.tscn 里；_ready() 时按路径取。
# 取不到就代码生成（回退路径，见 _build_nodes）。
var cam: Camera3D
var head: Node3D
var flash: SpotLight3D
var item_mount: Node3D
var cap: CollisionShape3D
var hand_light_node: OmniLight3D

var ui_locked := false       # 打开界面时锁视角

## 拾取播报开关：初始装备发放时是 false（开局刷一排"拾取 xx"很吵），
## 进游戏后由 main 打开，之后每次 give 都会给 HUD 发拾取提示并计入统计。
var announce_pickups := false

func _ready() -> void:
	add_to_group("player")
	# 场景里没有搭好的子节点 -> 回退到代码生成。
	# 这样"脚本直接 new"（老路径、测试工具、烘焙工具）也不会炸；
	# 正常游戏走的是 player.tscn，节点都在场景里、可在编辑器里编辑。
	if get_node_or_null("Head/Camera") == null:
		_build_nodes()
	cam = $Head/Camera
	head = $Head
	flash = $Head/Camera/Flashlight
	item_mount = $Head/Camera/ItemMount
	cap = $BodyShape
	hand_light_node = $Head/HandLight
	collision_layer = Geom.LAYER_PLAYER
	collision_mask = Geom.LAYER_WORLD
	cam.fov = Settings.fov
	flash.visible = false
	_build_body_model()
	_build_interact_hl()

	# 物品栏必须在 _ready() 里就位：HUD/UI 下一帧就会读它。
	# 注意：这行必须留在 _ready() 内 —— 我加身体模型时曾把初始化误嵌进
	# _build_body_model() 的函数体，结果 inv 一直是空的，
	# give()/current_slot() 全部拿不到东西（smoke_play 立刻报错）。
	_clear_inventory()
	if Game.is_creative():
		flying = true

## 给玩家挂载身体模型（第一人称隐藏自身模型，避免穿模或阻挡视线）。
func _build_body_model() -> void:
	if ModelsDB.has("user_player"):
		var r: Dictionary = ModelsDB.spawn("user_player")
		var nd = r.get("node")
		if nd != null:
			var n := nd as Node3D
			n.name = "BodyModel"
			n.position = Vector3.ZERO
			# 第一人称隐藏自己的模型
			n.visible = false
			add_child(n)
			move_child(n, 0)
			return
	# 回退：简单躯干，同样隐藏
	var mi := MeshInstance3D.new()
	mi.name = "BodyModel"
	mi.visible = false
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 1.4, 0.28)
	mi.mesh = bm
	mi.material_override = Geom.plain_material("playerbody", Color(0.45, 0.42, 0.35), 0.9)
	mi.position = Vector3(0, 0.75, 0)
	add_child(mi)
	move_child(mi, 0)

## 代码生成回退路径（与 scenes/player/player.tscn 的结构、参数完全一致）
func _build_nodes() -> void:
	var c := CollisionShape3D.new()
	c.name = "BodyShape"
	var caps := CapsuleShape3D.new()
	caps.radius = 0.32
	caps.height = 1.8
	c.shape = caps
	c.position = Vector3(0, 0.9, 0)
	add_child(c)

	var hd := Node3D.new()
	hd.name = "Head"
	hd.position = Vector3(0, 1.68, 0)
	add_child(hd)

	var cm := Camera3D.new()
	cm.name = "Camera"
	hd.add_child(cm)

	var fl := SpotLight3D.new()
	fl.name = "Flashlight"
	fl.spot_range = 14.0
	fl.spot_angle = 38.0
	fl.light_energy = 2.4
	fl.light_color = Color(1.0, 0.96, 0.86)
	fl.spot_angle_attenuation = 1.4
	fl.visible = false
	fl.position = Vector3(0.18, -0.12, 0)
	cm.add_child(fl)

	var im := Node3D.new()
	im.name = "ItemMount"
	im.position = Vector3(0.34, -0.30, -0.50)
	cm.add_child(im)

	var hl := OmniLight3D.new()
	hl.name = "HandLight"
	hl.light_energy = 0.0
	hl.omni_range = 5.0
	hl.light_color = Color(1.0, 0.8, 0.55)
	hd.add_child(hl)

## 初始化空物品栏：固定槽位各 1 格，容器槽位等着穿戴。
func _clear_inventory() -> void:
	inv.clear()
	for slot in SLOT_ORDER:
		inv[slot] = {"container": "", "items": []}
		if slot in FIXED_SLOTS:
			inv[slot]["items"].append({})

## 槽位里的格子数组。返回的是真实引用，改它等于改背包。
func slot_items(slot: String) -> Array:
	var s: Dictionary = inv.get(slot, {})
	if s.is_empty():
		return []
	return s.get("items", [])

## 槽位当前格数：固定槽位 1 格；容器槽位空着是 0，装了容器按容器容量。
func slot_capacity(slot: String) -> int:
	var s: Dictionary = inv.get(slot, {})
	var cid := str(s.get("container", ""))
	if cid != "":
		return int(Items.get_def(cid).get("capacity", 0))
	return 1 if slot in FIXED_SLOTS else 0

## 往槽位里装容器（双肩包/挎包/腰包/拉杆箱）。槽位类型不匹配或已占用则失败。
## carry_items：从手里这件容器物品里带过来的内容物。卸下时装进 meta，
## 重新背上时原样放回格子——东西不会因为摘包掉一地。
func equip_container(slot: String, id: String, carry_items: Array = []) -> bool:
	var ok := _equip_container_raw(slot, id)
	if ok and not carry_items.is_empty():
		var cells: Array = inv[slot].get("items", [])
		for i in range(mini(carry_items.size(), cells.size())):
			var it = carry_items[i]
			if it is Dictionary and not (it as Dictionary).is_empty():
				cells[i] = it
	if ok:
		inv_updated()
	return ok

## 不触发界面刷新的内部版本，读档过程中批量调用。
func _equip_container_raw(slot: String, id: String) -> bool:
	var d := Items.get_def(id)
	if str(d.get("kind", "")) != "container":
		return false
	var targets: Array = CONTAINER_TARGETS.get(str(d.get("slot", "")), [])
	if not targets.has(slot):
		return false
	if str(inv.get(slot, {}).get("container", "")) != "":
		return false
	var cap := int(d.get("capacity", 0))
	if cap <= 0:
		return false
	var items: Array = []
	for i in range(cap):
		items.append({})
	inv[slot] = {"container": id, "items": items}
	return true

## 卸下容器：返回 {container, items}，槽位恢复为空；没装容器返回 {}。
func unequip_container(slot: String) -> Dictionary:
	var s: Dictionary = inv.get(slot, {})
	var cid := str(s.get("container", ""))
	if cid == "":
		return {}
	var out := {"container": cid, "items": (s.get("items", []) as Array).duplicate(true)}
	inv[slot] = {"container": "", "items": []}
	inv_updated()
	return out

## 扁平下标 -> {slot, local}。get_inventory()/HUD/旧 UI 都按扁平下标访问。
func _flat_addr(i: int) -> Dictionary:
	var off := 0
	for slot in SLOT_ORDER:
		var n := slot_capacity(slot)
		if i < off + n:
			return {"slot": slot, "local": i - off}
		off += n
	return {}

## 扁平下标对应的真实格子。返回空字典表示越界，但字典引用仍指向原格。
func flat_item(i: int) -> Dictionary:
	var a := _flat_addr(i)
	if a.is_empty():
		return {}
	var items: Array = slot_items(str(a["slot"]))
	var local: int = int(a["local"])
	if local < 0 or local >= items.size():
		return {}
	return items[local]

## 写回扁平下标对应的格子（不刷新界面，调用方负责 inv_updated）。
func set_flat_item(i: int, item: Dictionary) -> void:
	var a := _flat_addr(i)
	if a.is_empty():
		return
	var items: Array = slot_items(str(a["slot"]))
	items[int(a["local"])] = item

## 全部槽位总格数：基础 6，满配 32，拉杆箱再 +12。
func inv_total_capacity() -> int:
	var n := 0
	for slot in SLOT_ORDER:
		n += slot_capacity(slot)
	return n

## 已占用的格子数（HUD 显示用）。
func inv_used() -> int:
	var n := 0
	for slot in SLOT_ORDER:
		for s in slot_items(slot):
			if not s.is_empty():
				n += 1
	return n

## 旧接口：现在返回扁平总格数。
func inv_capacity() -> int:
	return inv_total_capacity()

func current_slot() -> Dictionary:
	return flat_item(hot)

func give(id: String, n := 1, meta := {}) -> int:
	var left := _give_impl(id, n, meta)
	var got := n - left
	if got > 0 and announce_pickups:
		# 拾取提示（HUD 底部一行）+ 运行统计/配方提示记账
		get_tree().call_group("hud", "pickup_toast", Items.display_name(id), got)
		get_tree().call_group("game", "on_item_gave", got, id)
	return left

func _give_impl(id: String, n := 1, meta := {}) -> int:
	# 返回放不进去的数量
	# 搬不动的直接拒收：沙发、冰箱这类东西捡起来会跟着人飘，比捡不到还怪。
	if ItemVisual.grip_for_hand(id, 0, _packed_mass(meta)) == ItemVisual.Grip.NONE:
		Game.msg(L.t("too_heavy"), Color(1, 0.8, 0.6))
		return n
	var stack := Items.stack_of(id)
	# 1) 先和已有同类堆叠（所有槽位，包括容器里的）
	for slot in SLOT_ORDER:
		var items := slot_items(slot)
		for i in range(items.size()):
			var s: Dictionary = items[i]
			if s.get("id", "") == id and int(s["n"]) < stack:
				var take: int = mini(n, stack - int(s["n"]))
				s["n"] = int(s["n"]) + take
				n -= take
				if n <= 0:
					inv_updated()
					return 0
	# 2) 找空格。扁平顺序开头就是快捷栏（手、口袋、左挎包），
	#    新到手的东西优先落在能被 1-9 直接选中的格子里。
	var total := inv_total_capacity()
	for i in range(total):
		var a := _flat_addr(i)
		var items2: Array = slot_items(str(a["slot"]))
		var local: int = int(a["local"])
		if items2[local].is_empty():
			var take2: int = mini(n, stack)
			items2[local] = {"id": id, "n": take2, "meta": meta.duplicate()}
			n -= take2
			if n <= 0:
				inv_updated()
				return 0
	inv_updated()
	return n

func has_item(id: String) -> int:
	return count_item(id)

## 找第一个匹配 meta 的格子，返回扁平下标；找不到 -1。
func find_item_meta(id: String, key: String, val) -> int:
	var total := inv_total_capacity()
	for i in range(total):
		var s := flat_item(i)
		if s.get("id", "") == id and str(s.get("meta", {}).get(key, "")) == str(val):
			return i
	return -1

func take_at(i: int, n := 1) -> Dictionary:
	var s: Dictionary = flat_item(i)
	if s.is_empty():
		return {}
	s["n"] = int(s["n"]) - n
	var out := {"id": s["id"], "n": n, "meta": s.get("meta", {})}
	if int(s["n"]) <= 0:
		set_flat_item(i, {})
	inv_updated()
	return out

func take_item(id: String, n := 1) -> bool:
	if count_item(id) < n:
		return false
	var left := n
	for slot in SLOT_ORDER:
		var items := slot_items(slot)
		for i in range(items.size()):
			if left <= 0:
				break
			var s: Dictionary = items[i]
			if s.get("id", "") == id:
				var t: int = mini(int(s["n"]), left)
				s["n"] = int(s["n"]) - t
				left -= t
				if int(s["n"]) <= 0:
					items[i] = {}
		if left <= 0:
			break
	inv_updated()
	return true

func count_item(id: String) -> int:
	var n := 0
	for slot in SLOT_ORDER:
		for s in slot_items(slot):
			if s.get("id", "") == id:
				n += int(s.get("n", 0))
	return n

func inv_updated() -> void:
	get_tree().call_group("ui", "refresh_inventory")
	_update_held()

## 扁平数组：按 SLOT_ORDER 把所有槽位的 items 依次拼起来。
## 旧 UI / 存档探针继续用这个接口；要改单个格子用 set_flat_item()。
func get_inventory() -> Array:
	var out: Array = []
	for slot in SLOT_ORDER:
		for s in slot_items(slot):
			out.append((s as Dictionary).duplicate(true))
	return out

## 存档用：完整槽位字典的深拷贝。
func get_inv_state() -> Dictionary:
	return inv.duplicate(true)

## 读档：新档传槽位字典，旧档传扁平数组，两种都接。
func set_inventory(v) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		_load_state_inv(v)
	elif typeof(v) == TYPE_ARRAY:
		_load_legacy_inv(v)
	else:
		_clear_inventory()
	inv_updated()

func _load_state_inv(d: Dictionary) -> void:
	_clear_inventory()
	for slot in SLOT_ORDER:
		var raw = d.get(slot, null)
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var cid := str(raw.get("container", ""))
		if cid != "" and not _equip_container_raw(slot, cid):
			continue
		var raw_items = raw.get("items", [])
		if typeof(raw_items) != TYPE_ARRAY:
			continue
		var items := slot_items(slot)
		for i in range(mini(items.size(), (raw_items as Array).size())):
			var it = raw_items[i]
			items[i] = it.duplicate(true) if typeof(it) == TYPE_DICTIONARY else {}

## 旧档（36/45 格扁平数组）：前 6 格按顺序进双手和口袋，其余依次装进
## back/chest 双肩包、左右挎包、腰包、拉杆箱，合计 6 + 8 + 8 + 3 + 3 + 4 + 12 = 44 格；
## 45 格满档仍剩的追加到拉杆箱末尾，只提示不丢弃。
func _load_legacy_inv(a: Array) -> void:
	_clear_inventory()
	var base := ["hand_l", "hand_r", "pocket_0", "pocket_1", "pocket_2", "pocket_3"]
	for i in range(mini(base.size(), a.size())):
		var it = a[i]
		if typeof(it) == TYPE_DICTIONARY and str(it.get("id", "")) != "":
			slot_items(str(base[i]))[0] = it.duplicate(true)
	var rest: Array = []
	for i in range(base.size(), a.size()):
		var it2 = a[i]
		if typeof(it2) == TYPE_DICTIONARY and str(it2.get("id", "")) != "":
			rest.append(it2.duplicate(true))
	var plan := [
		["back", "backpack"], ["chest", "backpack"],
		["satchel_l", "satchel"], ["satchel_r", "satchel"],
		["waist", "waist_bag"], ["towed", "suitcase"],
	]
	for p in plan:
		if rest.is_empty():
			break
		if _equip_container_raw(str(p[0]), str(p[1])):
			_fill_slot_stacks(str(p[0]), rest)
	if not rest.is_empty():
		# 全部容器装满后仍有剩（只可能出现在 45 格满档）：追加到拉杆箱末尾，
		# 超出容量也保留，让存档和界面的遍历照常带上它们。
		slot_items("towed").append_array(rest)
		push_warning("旧存档物品超出全部容器容量，%d 组已追加到拉杆箱末尾" % rest.size())

func _fill_slot_stacks(slot: String, stacks: Array) -> void:
	var items := slot_items(slot)
	for i in range(items.size()):
		if stacks.is_empty():
			return
		items[i] = stacks.pop_front()

func _input(event: InputEvent) -> void:
	# 视角旋转放在 _input，不放 _unhandled_input：
	# 鼠标被捕获时，移动事件会在 GUI 之前就被 _input 吃掉，
	# 走 _unhandled_input 有可能是收不到的（实测就是收不到，导致完全转不了头）。
	if dead or ui_locked:
		return
	# 鼠标没被捕获就别转视角：ESC 暂停、开背包时鼠标会被放出来，
	# 那时候移动鼠标还在转头，等于视角没和鼠标解绑。
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		_apply_look(event.relative)

func _apply_look(rel: Vector2) -> void:
	if rel == Vector2.ZERO:
		return
	var s := 0.0023 * maxf(Settings.sensitivity, 0.05)
	yaw -= rel.x * s
	pitch -= rel.y * s
	pitch = clampf(pitch, -1.45, 1.45)
	rotation.y = yaw
	if head:
		head.rotation.x = pitch

func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if ui_locked:
		return
	if event is InputEventMouseButton:
		# 松开右键就停扫。按住右键扫一圈，是为了不用一件一件去瞄。
		if not event.pressed:
			if event.button_index == MOUSE_BUTTON_RIGHT:
				_sweeping = false
			var inter_up: PackedInt32Array = Settings.binds.get("interact", PackedInt32Array([MOUSE_BUTTON_RIGHT]))
			if _charging and event.button_index in inter_up:
				_finish_charge()
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			# 窗口刚获得焦点时鼠标还没被捕获。捕获它，并继续处理这次点击——
			# 原来这里直接 return，玩家要点两下才能互动，第一下像是没反应。
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		# 互动键（默认右键）：瞄到可交互目标就互动；没瞄到东西不立刻动作，
		# 手里是投掷物时进入蓄力，按住再松开才扔。
		var inter: PackedInt32Array = Settings.binds.get("interact", PackedInt32Array([MOUSE_BUTTON_RIGHT]))
		if event.button_index in inter:
			var t = interact_target(true)
			if t != null and t.has_method("interact"):
				t.interact(self)
				# 从地上东西起手的这一下之后按住不放，就接着扫脚边一圈——
				# 地上撒着上百件零碎，一件一件瞄太累了。
				if t.is_in_group("pickups"):
					_sweeping = true
					_sweep_cd = SWEEP_INTERVAL
				return
			_start_charge()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			hot = (hot + INV_HOT - 1) % INV_HOT
			inv_updated()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			hot = (hot + 1) % INV_HOT
			inv_updated()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			use_held(false)
	# 数字键
	for i in range(INV_HOT):
		if event is InputEventKey and event.pressed and not event.echo:
			if event.physical_keycode == KEY_1 + i:
				hot = i
				inv_updated()

func _process(delta: float) -> void:
	punch_cd = maxf(0.0, punch_cd - delta)
	_sleep_cd = maxf(0.0, _sleep_cd - delta)
	# 准星线框：跟着目标呼吸；锁界面/死亡时立刻收掉，免得留在画面里
	_hl_phase += delta
	_hl_tick -= delta
	if _it_hl != null and _it_hl.visible:
		if ui_locked or dead or not Settings.item_highlight \
				or _it_hl_target == null or not is_instance_valid(_it_hl_target):
			_it_hl.visible = false
		elif _it_hl_mat != null:
			_it_hl_mat.albedo_color.a = 0.55 + 0.22 * sin(_hl_phase * 5.0)
			if _hl_tick <= 0.0:
				_hl_tick = 0.05
				_update_hl_box()
	if _sweeping:
		_sweep_cd -= delta
		if _sweep_cd <= 0.0:
			_sweep_cd = SWEEP_INTERVAL
			# 脚边扫干净了就别一直扫，等下一次按键
			if _sweep_pickups() <= 0:
				_sweeping = false
	# 蓄力：界面打开、死亡或换了手持物就取消，避免松开时扔错东西
	if _charging:
		if dead or ui_locked or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_charging = false
		else:
			var s := current_slot()
			if s.is_empty() or str(s["id"]) != _charge_item:
				_charging = false
			else:
				_charge_t = minf(_charge_t + delta, CHARGE_MAX)
	_animate_held(delta)
	var no_flash_here := _no_flash_here()
	# L6 等"光源失效"层：不把任何手持光源算作亮着，HUD 也不显示手电图标。
	set_meta("flash_on", not no_flash_here and ((flash and flash.visible) or light_charge > 0.0 or phone_light))
	if no_flash_here:
		# Wiki："light sources brought into the level have no function."
		# 不扣手持光源时长，也不扣设备电量；现有光直接熄灭，不报错。
		light_charge = 0.0
		phone_light = false
		hand_light_node.light_energy = 0.0
		if flash.visible:
			flash.visible = false
	elif light_charge > 0.0:
		light_charge -= delta
		hand_light_node.light_energy = 0.9
		if light_charge <= 0.0:
			hand_light_node.light_energy = 0.0
	# 设备电量（只在光真的有效时消耗）
	if phone_light and not no_flash_here:
		battery = maxf(0.0, battery - delta * 0.25)
		if battery <= 0.0:
			phone_light = false
			Game.msg(L.t("device_low"), Color(1, 0.7, 0.5))
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not ui_locked:
		if Input.is_action_just_pressed("flashlight"):
			if no_flash_here:
				pass
			elif Game.is_spectator():
				pass
			else:
				flash.visible = not flash.visible
		# F 在左右手之间来回切。使用物品已经绑在鼠标左键上，这里用 elif：
		# 老配置里 use_item 还留着 F，两个动作会同时触发，切手优先。
		# 对着可躲藏的柜子时，F 先当"躲进去/出来"——同一个键按上下文分流，
		# 玩家不用再记一个键；旁边没有柜子时才轮到切手。
		if Input.is_action_just_pressed("swap_hand"):
			if not try_hide():
				# 当前这只手已经要两只手抱的东西（灭火器、拉杆箱、消防斧），
				# 切手只是换个主导手，另一只手还是腾不出来，没意义。
				var cur := current_slot()
				var cur_side := -1 if hot == 0 else 1
				if not cur.is_empty() and ItemVisual.grip_for_hand(str(cur["id"]), cur_side, _packed_mass(cur.get("meta", {}))) == ItemVisual.Grip.TWO:
					Game.msg(L.t("grip_two_hint"), Color(1, 0.8, 0.6))
				else:
					hot = 1 if hot == 0 else 0
					inv_updated()
		elif Input.is_action_just_pressed("use_item"):
			use_held(false)
		if Input.is_action_just_pressed("throw_item"):
			use_held(true)
		if Input.is_action_just_pressed("drop"):
			drop_held()
		if Input.is_action_just_pressed("fly") and (Game.is_creative() or Game.is_spectator()):
			flying = not flying

	# 联机：报自己位置
	if Net.connected:
		net_timer -= delta
		if net_timer <= 0.0:
			net_timer = 1.0 / 15.0
			Net.rpc("_tf", global_position, yaw, pitch, Game.level_id, crouched)

	_tick_body_audio(delta)

## 身体声音：心跳（hp<35）与喘息（stamina<15）。
## 节拍随状态变：血越少心跳越密越沉，喘息固定节奏直到体力回上来。
## 素材不在时 Audio 内部直接返回，不报错（素材由另一个 agent 按
## heart/beat_N、breath/in_N、breath/out_N 清单补）。
func _tick_body_audio(delta: float) -> void:
	if dead or Game.is_creative() or Game.is_spectator():
		Audio.set_tinnitus(0.0)
		return
	_heart_cd -= delta
	if Game.hp < 35.0 and _heart_cd <= 0.0:
		# 35 血时 1.1 秒一跳，濒死压到 0.42 秒一跳
		_heart_cd = lerpf(0.42, 1.1, clampf(Game.hp / 35.0, 0.0, 1.0))
		Audio.heartbeat(Game.hp)
	_breath_cd -= delta
	if Game.stamina < 15.0 and _breath_cd <= 0.0:
		# 越累喘得越密：力竭时 1.0 秒一口，刚掉下警戒线 1.5 秒一口
		_breath_cd = lerpf(1.0, 1.5, clampf(Game.stamina / 15.0, 0.0, 1.0))
		Audio.breath(Game.stamina)
	# 耳鸣：理智低于 55 起出现，越低越明显，回到 55 以上慢慢退掉
	var tin := 0.0
	if Game.sanity < 55.0:
		tin = clampf((55.0 - Game.sanity) / 45.0, 0.0, 1.0)
	Audio.set_tinnitus(tin)

func _no_flash_here() -> bool:
	return Levels.get_def(Game.level_id).get("no_flash", false)

func _physics_process(delta: float) -> void:
	if dead:
		return
	var spectator := Game.is_spectator()
	if spectator:
		set_meta("spectator", true)
		if cap.disabled == false:
			cap.disabled = true
	else:
		set_meta("spectator", false)
		if cap.disabled:
			cap.disabled = false

	if hidden_in != null:
		# 躲着的时候只能看和等，不能动。理智/体力照常结算，
		# 脚步声与碰撞全停——实体在外面听不到你。
		velocity = Vector3.ZERO
		_tick_stats(delta)
		_head_bob(delta)
		_tick_camera_feel(delta)
		return

	if flying or spectator:
		_fly_move(delta)
	elif _swim_ready():
		_swim_move(delta)
	else:
		_walk_move(delta)
	move_and_slide()
	_guard_bounds()
	speed2d = Vector2(velocity.x, velocity.z).length()
	_tick_water(delta)
	_tick_stats(delta)
	_head_bob(delta)
	_tick_camera_feel(delta)
	_tick_footstep(delta)

## 防止掉出关卡 / 掉进虚空。
##
## 外墙能挡走路，但 /tp、切出、飞行、被实体击退都可能把人送出边界；
## 边界外没有地板，人会一直下坠。这里做两件事：
##   1. 位置夹回关卡矩形内
##   2. 掉到地板以下太多就直接送回出生点（并提示）
func _guard_bounds() -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null:
		return
	if lvl.has_method("fall_limit_y") and global_position.y < float(lvl.fall_limit_y()):
		Audio.play_at_player("glitch/phase_" + str(randi_range(1, 5)), -20.0)
		var back: Vector3 = Game.entry_pos
		if lvl.has_method("get_spawn"):
			back = lvl.get_spawn()
		global_position = back
		velocity = Vector3.ZERO
		Game.msg(L.t("msg_fell_out"), Color(0.9, 0.7, 0.5))
		return
	if not lvl.has_method("clamp_to_bounds"):
		return
	# 飞行/观察者模式也夹取（否则一飞就出界）
	var p := global_position
	var c: Vector3 = lvl.clamp_to_bounds(p)
	if c.x != p.x or c.z != p.z:
		global_position = Vector3(c.x, p.y, c.z)
		velocity.x = 0.0
		velocity.z = 0.0

func _input_dir() -> Vector3:
	var d := Vector3.ZERO
	if ui_locked:
		return d
	if Input.is_action_pressed("move_forward"):
		d -= transform.basis.z
	if Input.is_action_pressed("move_back"):
		d += transform.basis.z
	if Input.is_action_pressed("move_left"):
		d -= transform.basis.x
	if Input.is_action_pressed("move_right"):
		d += transform.basis.x
	return d

## 全身负重（kg）：两只手、口袋、挎包、背包、胸挂、拖箱里的东西全算。
## 容器本身的空重也计入——背包在 inv 的 container 字段里，不在 items 里。
func carry_mass() -> float:
	var m := 0.0
	for slot in inv:
		var s: Dictionary = inv[slot]
		var cid := str(s.get("container", ""))
		if cid != "":
			m += Items.mass_of(cid)
		for it in s.get("items", []):
			m += item_mass(it)
	return m

## 单件物品的总重：本体 + 它装着的东西。
## 背包从背上卸下来时会带着内容物一起变成一件物品，重量必须算进去，
## 否则装满东西的包拿在手里和空包一样轻。
func item_mass(it) -> float:
	if not (it is Dictionary) or (it as Dictionary).is_empty():
		return 0.0
	var d: Dictionary = it
	var id := str(d.get("id", ""))
	if id == "":
		return 0.0
	var m := Items.mass_of(id) * float(d.get("n", 1))
	m += _packed_mass(d.get("meta", {}))
	return m

## 容器 meta 里内容物的总重。
func _packed_mass(meta) -> float:
	if not (meta is Dictionary):
		return 0.0
	var m := 0.0
	for sub in (meta as Dictionary).get("items", []):
		if sub is Dictionary and not (sub as Dictionary).is_empty():
			m += Items.mass_of(str(sub.get("id", ""))) * float(sub.get("n", 1))
	return m

## 全身负重状态。走路速度、冲刺消耗、脚步、FOV、界面都从这里取，
## 同一件事只算一套，不在各处各写一遍。
##   mass           全身重量（含容器空重与内容物）
##   over           超出空身负重的部分
##   speed_mult     移动速度倍率（超重 × 双包 × 拖箱）
##   can_sprint     能否冲刺（拖着拉杆箱时不能）
##   stamina_drain  冲刺时每秒体力消耗
func carry_state() -> Dictionary:
	var mass := carry_mass()
	var over := maxf(mass - FREE_MASS, 0.0)
	var mult := clampf(1.0 - over * MASS_SLOW, MASS_SLOW_MIN, 1.0)
	var back: Dictionary = inv.get("back", {})
	var chest: Dictionary = inv.get("chest", {})
	if str(back.get("container", "")) != "" and str(chest.get("container", "")) != "":
		mult *= 0.95
	var towed := str(inv.get("towed", {}).get("container", "")) != ""
	if towed:
		mult *= 0.75
	return {
		"mass": mass,
		"over": over,
		"speed_mult": mult,
		"can_sprint": not towed,
		"stamina_drain": 14.0 + mass * MASS_STAMINA,
	}

## 载重减速。三档叠乘：
##   1) 超过 FREE_MASS 的部分线性减速，最低 ×0.55；
##   2) 背+胸同时有包 ×0.95 —— 两个包主要是累赘，重量已经在第 1 档算过；
##   3) 拖着拉杆箱 ×0.75，并且不能跑。
func carry_speed_mult() -> float:
	return float(carry_state()["speed_mult"])

func can_sprint() -> bool:
	return bool(carry_state()["can_sprint"])

func _walk_move(delta: float) -> void:
	swimming = false
	var dir := _input_dir()
	# 一帧只取一次负重状态：速度、冲刺、体力消耗用同一份数据。
	var st := carry_state()
	var locked := ui_locked
	var want_run := not locked and Input.is_action_pressed("sprint") and Game.stamina > 1.0 and bool(st["can_sprint"])
	crouched = not locked and Input.is_action_pressed("crouch")
	var speed := (CROUCH_SPEED if crouched else (RUN_SPEED if want_run else WALK_SPEED)) * float(st["speed_mult"])
	# 水中减速
	if get_meta("in_water", false):
		speed *= 0.45
	if dir.length() > 0.01:
		dir = dir.normalized()
		velocity.x = move_toward(velocity.x, dir.x * speed, 40.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * speed, 40.0 * delta)
		if want_run and not crouched:
			# 负重直接加在冲刺消耗上：背 40kg 时从 14/s 涨到 23/s，
			# 同样的体力条只能跑一半距离。轻装冲刺的节奏不变。
			Game.add_stat("stamina", -float(st["stamina_drain"]) * delta)
		else:
			Game.add_stat("stamina", 9.0 * delta)
	else:
		velocity.x = move_toward(velocity.x, 0, 45.0 * delta)
		velocity.z = move_toward(velocity.z, 0, 45.0 * delta)
		Game.add_stat("stamina", 12.0 * delta)

	if is_on_floor():
		if Input.is_action_just_pressed("jump") and not ui_locked and not crouched:
			velocity.y = JUMP_VEL
	else:
		velocity.y = maxf(velocity.y - 14.0 * delta, -30.0)

	# 蹲伏
	var target_h := 1.2 if crouched else 1.8
	var cap_shape := cap.shape as CapsuleShape3D
	cap_shape.height = lerpf(cap_shape.height, target_h, 0.2)
	cap.position.y = cap_shape.height * 0.5
	head.position.y = lerpf(head.position.y, 1.05 if crouched else 1.68, 0.15)

func _fly_move(delta: float) -> void:
	swimming = false
	var dir := _input_dir().normalized()
	var up := 0.0
	# 打字时空格不能带着人往上飞：聊天框开着就锁住升降。
	if Input.is_action_pressed("jump") and not ui_locked:
		up += 1.0
	if Input.is_action_pressed("crouch") and not ui_locked:
		up -= 1.0
	velocity = dir * FLY_SPEED * (2.0 if Input.is_action_pressed("sprint") else 1.0)
	velocity.y += up * FLY_SPEED
	velocity = velocity.limit_length(FLY_SPEED * 2.0)
	if velocity.length() < 0.01:
		velocity = Vector3.ZERO

# =====================================================================================
# L7 游泳 / 水下状态
# =====================================================================================

func _level_def() -> Dictionary:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null:
		return {}
	var d = lvl.get("def")
	return d if d is Dictionary else {}

func _water_y() -> float:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null or not lvl.has_meta("water_y"):
		return -1.0e20
	return float(lvl.get_meta("water_y"))

## 身体没入水中且脚离开地面时切换到游泳。站在海床/坡道上仍走原来的
## 行走逻辑（水中减速已在 _walk_move 里处理），避免浮力把人顶离地面。
func _swim_ready() -> bool:
	if not bool(_level_def().get("swim", false)):
		return false
	var wy := _water_y()
	if wy < -1.0e19:
		return false
	if is_on_floor():
		return false
	return global_position.y < wy - 0.10

func _swim_move(delta: float) -> void:
	swimming = true
	crouched = false
	var dir := _input_dir()
	var want_run := not ui_locked and Input.is_action_pressed("sprint") and Game.stamina > 1.0 and can_sprint()
	var speed := SWIM_RUN if want_run else SWIM_SPEED
	if dir.length() > 0.01 and not ui_locked:
		dir = dir.normalized()
		velocity.x = move_toward(velocity.x, dir.x * speed, 6.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * speed, 6.0 * delta)
		Game.add_stat("stamina", (-7.0 if want_run else 4.0) * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 2.2 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 2.2 * delta)
		Game.add_stat("stamina", 8.0 * delta)
	var vy_target := 0.45
	if ui_locked:
		vy_target = 0.0
	elif Input.is_action_pressed("jump"):
		vy_target = SWIM_UP
	elif Input.is_action_pressed("crouch"):
		vy_target = -SWIM_DOWN
	velocity.y = move_toward(velocity.y, vy_target, 4.5 * delta)
	# 浮力上限：脚最多升到水面下 1.12 m，头肩留在水面上换气。
	var wy := _water_y()
	if wy > -1.0e19 and global_position.y > wy - 1.12 and velocity.y > 0.0:
		velocity.y = 0.0
	var cap_shape := cap.shape as CapsuleShape3D
	cap_shape.height = lerpf(cap_shape.height, 1.8, 0.2)
	cap.position.y = cap_shape.height * 0.5
	head.position.y = lerpf(head.position.y, 1.68, 0.15)

func _tick_water(delta: float) -> void:
	var d := _level_def()
	if not bool(d.get("swim", false)):
		if underwater:
			underwater = false
			_apply_underwater(false)
		return
	var wy := _water_y()
	var uw := wy > -1.0e19 and cam != null and cam.global_position.y < wy
	if uw != underwater:
		underwater = uw
		_apply_underwater(uw)
		if uw:
			_was_underwater = 0.0
		elif _was_underwater > 1.2:
			# 上浮到水面才允许换气，入水前的那口气已经用掉了。
			Audio.play_at_player("breath/in_1", -8.0)
	if uw:
		_was_underwater += delta
		breath = maxf(breath - delta, 0.0)
		if breath <= 120.0 and not _breath_warn_low:
			_breath_warn_low = true
			Game.msg(L.t("l7_breath_low"), Color(0.65, 0.85, 0.95))
		if breath <= 30.0 and not _breath_warn_crit:
			_breath_warn_crit = true
			Game.msg(L.t("l7_breath_critical"), Color(1.0, 0.55, 0.35))
		if breath <= 0.0:
			# 原文只说屏息约 30 分钟，没有写缺氧伤害；这里只压理智，不扣血。
			Game.add_stat("sanity", -1.6 * delta)
		get_tree().call_group("hud", "set_breath", breath, true)
	else:
		if breath < BREATH_MAX:
			breath = minf(BREATH_MAX, breath + 8.0 * delta)
		_breath_warn_low = false
		_breath_warn_crit = false
		get_tree().call_group("hud", "set_breath", breath, false)

## 入水/出水一次性的视觉、音频与 HUD 切换。相机环境覆盖只在水下生效，
## 出水面立刻恢复 WorldEnvironment，避免把整层的雾和天空一起带出水面。
func _apply_underwater(on: bool) -> void:
	if cam != null:
		if on:
			if _uw_env == null:
				_uw_env = _make_uw_env()
			cam.environment = _uw_env
		else:
			cam.environment = null
	Audio.set_underwater(on)
	get_tree().call_group("hud", "set_underwater", on)

func _make_uw_env() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.012, 0.055, 0.075)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.12, 0.28, 0.34)
	e.ambient_light_energy = 0.60
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.90
	e.tonemap_white = 1.25
	e.fog_enabled = true
	e.fog_light_color = Color(0.025, 0.100, 0.130)
	e.fog_density = 0.085
	e.fog_aerial_perspective = 0.0
	e.fog_sky_affect = 0.0
	e.ssr_enabled = true
	e.glow_enabled = true
	e.glow_intensity = 0.30
	e.adjustment_enabled = true
	e.adjustment_brightness = Settings.gamma_to_brightness()
	return e

var _bob_t := 0.0
var _footstep_timer := 0.0
var _heart_cd := 0.0    # 下一次心跳
var _breath_cd := 0.0   # 下一次喘息

func _tick_footstep(delta: float) -> void:
	if underwater or flying or Game.is_spectator() or not is_on_floor():
		_footstep_timer = 0.0
		return
	if speed2d < 0.25:
		_footstep_timer = 0.0
		return
	
	# 按移动速度决定步频：走约 0.55 秒一步，跑约 0.36 秒一步，站住不走
	var want_run: bool = Input.is_action_pressed("sprint") and Game.stamina > 1.0 \
		and not crouched and can_sprint()
	var interval := 0.55
	if crouched:
		interval = 0.75
	elif want_run:
		interval = 0.36
	else:
		var t := clampf((speed2d - WALK_SPEED) / maxf(RUN_SPEED - WALK_SPEED, 0.1), 0.0, 1.0)
		interval = lerpf(0.55, 0.36, t)
	
	_footstep_timer += delta
	if _footstep_timer >= interval:
		_footstep_timer = 0.0
		var surf := _detect_surface()
		# 跑步的步频与落地力度都不同：0 走 / 1 跑
		var gait := clampf((speed2d - WALK_SPEED) / maxf(RUN_SPEED - WALK_SPEED, 0.1), 0.0, 1.0)
		Audio.footstep(surf, gait)

func _detect_surface() -> String:
	# 从脚下向下打一条射线，看命中面的材质/表面种类
	var space := get_world_3d().direct_space_state
	if space != null:
		var from := global_position + Vector3(0, 0.2, 0)
		var to := global_position + Vector3(0, -0.8, 0)
		var query := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD, [get_rid()])
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var collider = hit.get("collider")
			if collider != null:
				if collider.has_meta("surface"):
					var s: String = str(collider.get_meta("surface"))
					return _normalize_surface(s)
				if collider.has_meta("floor_kind"):
					var s2: String = str(collider.get_meta("floor_kind"))
					return _normalize_surface(s2)
				var cname: String = collider.name.to_lower()
				if "carpet" in cname or "rug" in cname:
					return "carpet"
				if "wood" in cname or "plank" in cname:
					return "wood"
				if "grass" in cname or "field" in cname or "dirt" in cname:
					return "grass"
				if "snow" in cname or "ice" in cname:
					return "snow"
				if "grate" in cname or "metal" in cname or "steel" in cname:
					return "metal"
				if "water" in cname or "puddle" in cname or "pool" in cname:
					return "water"
				if "concrete" in cname or "tile" in cname or "stone" in cname:
					return "concrete"

	# 拿不到就按当前层级 builder 给默认值
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl != null:
		if lvl.has_method("_floor_surface_kind"):
			var fk: String = str(lvl._floor_surface_kind())
			return _normalize_surface(fk)
		if "def" in lvl and lvl.def is Dictionary:
			var bld: String = str(lvl.def.get("builder", ""))
			var lid: String = str(lvl.def.get("id", ""))
			return _default_surface_by_level(lid, bld)
	
	var d := Levels.get_def(Game.level_id)
	return _default_surface_by_level(Game.level_id, str(d.get("builder", "")))

func _normalize_surface(raw: String) -> String:
	var s := raw.to_lower()
	if "carpet" in s or "rug" in s:
		return "carpet"
	if "wood" in s or "timber" in s or "plank" in s:
		return "wood"
	if "grass" in s or "field" in s or "dirt" in s or "sand" in s:
		return "grass"
	if "snow" in s or "ice" in s or "frost" in s:
		return "snow"
	if "metal" in s or "grate" in s or "steel" in s or "iron" in s:
		return "metal"
	if "water" in s or "puddle" in s or "pool" in s or "wet" in s:
		return "water"
	return "concrete"

func _default_surface_by_level(lid: String, bld: String) -> String:
	match lid:
		"L0", "L4", "L5", "L26":
			return "carpet"
		"L10":
			return "grass"
		"L8":
			return "concrete"
		"L7", "L37":
			return "water"
	match bld:
		"maze", "hotel", "office", "fun":
			return "carpet"
		"field":
			return "grass"
		"snow", "winter":
			return "snow"
		"library":
			return "wood"
		"pipes":
			return "metal"
		_:
			return "concrete"
func _head_bob(delta: float) -> void:
	if not Settings.view_bob:
		# 关掉摇晃后把上一次的偏移收回去，别让相机停在半空。
		var ease_off: float = clampf(delta * 8.0, 0.0, 1.0)
		cam.position = cam.position.lerp(Vector3.ZERO, ease_off)
		head.rotation.z = lerpf(head.rotation.z, 0.0, ease_off)
		return
	if flying or Game.is_spectator() or not is_on_floor():
		# 离地/飞行时把上一次的偏移收回去，别让头一直歪着。
		var back: float = clampf(delta * 8.0, 0.0, 1.0)
		cam.position = cam.position.lerp(Vector3.ZERO, back)
		head.rotation.z = lerpf(head.rotation.z, 0.0, back)
		return
	var sp := speed2d
	_bob_t += delta * sp * 1.6
	var k: float = minf(sp / WALK_SPEED, 1.2)
	# 每一步上下 4.5cm、左右 2.6cm，再加不到 1° 的左右倾斜。
	# 之前只有 2.8/2.0cm 且没有倾斜，走起来几乎察觉不到。
	cam.position.y = sin(_bob_t * 2.0) * 0.045 * k
	cam.position.x = cos(_bob_t) * 0.026 * k
	head.rotation.z = cos(_bob_t) * 0.010 * k

# ---- LOOK2 相机手感 ----
# 手持晃动 / 奔跑 FOV / 急停回弹。三条都刻意调小：追求"手拿着设备"的真实感，
# 幅度大到能被感知为"晃"就过头了。
var _sway_t := 0.0
var _fov_cur := 0.0
var _rebound := 0.0
var _last_speed := 0.0

func _tick_camera_feel(delta: float) -> void:
	if cam == null:
		return
	if flying or Game.is_spectator() or dead:
		cam.rotation = Vector3.ZERO
		cam.fov = Settings.fov
		head.rotation.x = pitch
		return
	# 1) 手持晃动：两轴低频叠加噪声。站住时只剩呼吸幅度，走动时略大。
	#    幅度上限约 0.004 弧度（0.23°），低于人类可感知的"摇晃"，只留质感。
	_sway_t += delta
	var sway_amp := 0.0016 + 0.0022 * clampf(speed2d / RUN_SPEED, 0.0, 1.0)
	var nx := sin(_sway_t * 1.1) * 0.6 + sin(_sway_t * 2.7 + 1.3) * 0.4
	var ny := sin(_sway_t * 1.4 + 0.7) * 0.6 + sin(_sway_t * 3.1 + 2.1) * 0.4
	cam.rotation = Vector3(ny * sway_amp, nx * sway_amp, nx * sway_amp * 0.5)
	# 2) 奔跑 FOV：平滑推到 82 左右。基础 FOV 已经 ≥82 就不再推（玩家自己调高了）。
	var want_run: bool = Input.is_action_pressed("sprint") and Game.stamina > 1.0 \
		and speed2d > WALK_SPEED + 0.5 and not crouched and is_on_floor() and can_sprint()
	var target_fov := Settings.fov + clampf(82.0 - Settings.fov, 0.0, 8.0) * (1.0 if want_run else 0.0)
	if _fov_cur <= 0.0:
		_fov_cur = Settings.fov
	_fov_cur = lerpf(_fov_cur, target_fov, 1.0 - exp(-6.0 * delta))
	cam.fov = _fov_cur
	# 3) 急停回弹：速度骤降（松开 sprint 撞墙、急停转身）时给一个很小的前倾，
	#    用指数衰减自然回弹。上限 0.035 弧度（2°）。
	var dv := _last_speed - speed2d
	_last_speed = speed2d
	if dv > 2.5 and is_on_floor():
		_rebound = minf(_rebound + dv * 0.008, 0.035)
	_rebound = lerpf(_rebound, 0.0, 1.0 - exp(-8.0 * delta))
	# head.rotation.x 平时只在鼠标移动时写，这里每帧补上回弹偏移
	head.rotation.x = pitch + _rebound

func _tick_stats(delta: float) -> void:
	if Game.is_creative() or Game.is_spectator():
		return
	# 饥饿。原值 -0.22/s：100 点约 7.5 分钟见底，新手在 L0 迷路两圈
	# 就开始掉血，节奏太狠。放宽到 -0.12/s（约 14 分钟见底），
	# 杏仁水从"救命稻草"变回"探索补给"。
	Game.add_stat("hunger", -delta * 0.12)
	if Game.hunger <= 0.0:
		Game.add_stat("hp", -delta * 1.2)
		if Game.hp <= 0.0:
			die("starve")
			return
	# 被动回血。可玩性取舍，非 Wiki 设定：全项目原本只有物品能回血，
	# 资源零再生，玩家没有任何办法回到稳定态。现在吃饱（饥饿>60）、
	# 神志清明（理智>40）时每秒回 0.4，上限仍是 100。
	# 条件卡住"带伤硬闯"的玩法：想回血就得先停下吃东西、找亮处待着。
	if Game.hunger > 60.0 and Game.sanity > 40.0 and Game.hp < 100.0:
		Game.add_stat("hp", 0.4 * delta)
	# 理智恢复/流失由 level 控制 drain；这里处理感染与增益
	if Game.buff_time > 0.0:
		Game.buff_time -= delta
		Game.add_stat("hp", 2.5 * delta)
		Game.add_stat("sanity", 1.5 * delta)
	if Game.infection > 0.0:
		Game.infection = minf(100.0, Game.infection + delta * 0.6)
		Game.add_stat("sanity", -delta * Game.infection * 0.02)
		Game.add_stat("hp", -delta * Game.infection * 0.012)
		if Game.hp <= 0.0:
			die("entity")
			return
	if Game.hp <= 0.0 and not dead:
		die("entity")

func hurt(dmg: float, _cause := "", from_pos = null) -> void:
	if dead or Game.is_creative() or Game.is_spectator():
		return
	Game.add_stat("hp", -dmg)
	get_tree().call_group("ui", "damage_flash")
	# 受击字幕朝伤害来源；没给来源（摔落 / 自伤）就按正前。
	SubtitleFeed.say("sub_hurt", from_pos if from_pos is Vector3 else global_position)
	if Game.hp <= 0.0:
		die("entity", _cause)

func die(cause := "entity", from := "") -> void:
	if dead:
		return
	dead = true
	Game.died.emit(cause if from == "" else from)

func respawn(pos: Vector3) -> void:
	dead = false
	Game.respawn_stats()
	global_position = pos
	velocity = Vector3.ZERO

# ---- 互动 ----

## 按住右键横扫：正前方锥形内、够得着又没被墙挡住的东西一起收进来。
## 半径 2.8m 大约是一步半，夹角余弦 0.45 约等于左右各 63°。
const SWEEP_R := 2.8
const SWEEP_DOT := 0.45
const SWEEP_MAX := 12
const SWEEP_INTERVAL := 0.22
var _sweeping := false
var _sweep_cd := 0.0

## 蓄力投掷：右键没瞄到东西时按住蓄力，松开才扔。
## 轻点（< CHARGE_MIN）不触发任何动作；满蓄力约 1.1 秒，力度 0.55~1.75 倍。
const CHARGE_MIN := 0.22
const CHARGE_MAX := 1.10
const CHARGE_POWER_MIN := 0.55
const CHARGE_POWER_MAX := 1.75
var _charging := false
var _charge_t := 0.0
var _charge_item := ""
## 当前挂在 ItemMount 下的手持 rig，蓄力动画逐帧改它们的 transform
var _held_rigs: Array = []

## 交互射线的容错：单一中心射线太苛刻——准星偏开物品几厘米、或者物品本身
## 很矮（易拉罐、地上的纸），明明压在上面也拿不到。这里做三层：
##   1. 中心射线（最准，3m）
##   2. 准星周围 8 条小角度辅助射线（±2.4° / ±4.8°），补物品边缘
##   3. 近距球形兜底（正前方 1.5m、40° 锥内），专治低头看脚边的东西
## 三层都要求命中的对象实现 ilabel()/interact()，兜底层还要过遮挡检查。
const INTERACT_R := 3.0
const INTERACT_CONE_DOT := 0.42
const INTERACT_PROBE_R := 1.5

## 交互目标缓存：main 每帧问一次提示文案，射线不能每帧打 9 条。
## 70ms 内复用上一次结果，按下交互键时强制刷新。
var _it_target: Object = null
var _it_stamp := -1.0
var _it_yaw := 0.0
var _it_pitch := 0.0
## 准星高亮：目标包围盒的线框，跟着准星走，告诉玩家"现在按有反应"
var _it_hl: MeshInstance3D = null
var _it_hl_mat: StandardMaterial3D = null
var _it_hl_target: Object = null
var _it_hl_aabb := AABB()
var _hl_phase := 0.0
var _hl_tick := 0.0
var _focus_snd := 0.0

## 从命中的碰撞体往上找 4 层，找到实现交互接口的节点。
func _node_interactable(c) -> Object:
	for _i in range(4):
		if c == null:
			return null
		if c.has_method("ilabel") or c.has_method("interact"):
			return c
		c = c.get_parent()
	return null

func _ray_interact(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * dist,
		Geom.LAYER_WORLD | Geom.LAYER_INTERACT | Geom.LAYER_ENTITY | Geom.LAYER_PICKUP, [self])
	q.collide_with_areas = true
	return space.intersect_ray(q)

## 瞄到带隔板的柜子时，穿过柜体再打一条，看是不是正对着里面摆的东西。
## 柜子的交互盒比柜体大一圈、柜体本身还有 WORLD 碰撞，两条都会把射线
## 停在柜门外——不排除的话隔板上的物品永远选不中。排除整棵碰撞子树后
## 只认"确实属于这个柜子"的物品，避免穿柜打到后面的别的东西。
func _ray_inside_fixture(fix, from: Vector3, fwd: Vector3) -> Object:
	if fix == null or not (fix is Node3D) or not fix.has_method("shelf_cap"):
		return null
	if int(fix.call("shelf_cap")) <= 0:
		return null
	var space := get_world_3d().direct_space_state
	if space == null:
		return null
	var ex: Array[RID] = [get_rid()]
	# 柜子自己的交互盒也要排除：它比柜体大一圈，不排掉射线就停在柜门外。
	if fix is CollisionObject3D:
		ex.append((fix as CollisionObject3D).get_rid())
	var st: Array = [fix]
	while not st.is_empty():
		var nn = st.pop_back()
		for cc in nn.get_children():
			# 隔板上的物品是柜子的子节点，但它们是我们要打中的目标，
			# 不能跟着柜体一起排除，否则穿柜射线永远打空。
			if cc.has_meta("in_fixture"):
				continue
			st.append(cc)
			if cc is CollisionObject3D:
				ex.append((cc as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * INTERACT_R,
		Geom.LAYER_WORLD | Geom.LAYER_INTERACT | Geom.LAYER_ENTITY | Geom.LAYER_PICKUP, ex)
	q.collide_with_areas = true
	var h := space.intersect_ray(q)
	if h.is_empty():
		return null
	var c = _node_interactable(h.get("collider"))
	if c == null or not (c is Node3D):
		return null
	return c if (c.has_meta("in_fixture") and c.get_meta("in_fixture") == fix) else null

func _find_interact_target() -> Object:
	if ui_locked or dead:
		return null
	var space := get_world_3d().direct_space_state
	if space == null:
		return null
	var from := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var right := cam.global_transform.basis.x
	var up := cam.global_transform.basis.y
	# 中心先打：命中就用它，行为最符合"我瞄的就是它"
	var hit := _ray_interact(from, fwd, INTERACT_R)
	if not hit.is_empty():
		var c0 = _node_interactable(hit.get("collider"))
		if c0 != null:
			# 柜子有隔板且正对着里面的东西 —— 那件东西优先，
			# 不然站在柜前永远是"放/搜柜子"，拿不出自己摆进去的物品。
			var inner = _ray_inside_fixture(c0, from, fwd)
			if inner != null:
				return inner
			return c0
	# 辅助射线：距离越远，同样的角度偏得越多，正好补上"远处物品看起来很小"
	var best: Object = null
	var best_d := 1e9
	for deg in [2.4, 4.8]:
		var t := tan(deg_to_rad(float(deg)))
		for sgn in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			var dir := (fwd + right * float(sgn.x) * t + up * float(sgn.y) * t).normalized()
			var h := _ray_interact(from, dir, INTERACT_R)
			if h.is_empty():
				continue
			var c2 = _node_interactable(h.get("collider"))
			if c2 == null:
				continue
			var d: float = from.distance_to(h["position"])
			if d < best_d:
				best_d = d
				best = c2
	if best != null:
		return best
	# 球形兜底：只覆盖正前方一小段，避免"隔着墙按到背后的东西"
	var shape := SphereShape3D.new()
	shape.radius = 0.9
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = shape
	sq.transform = Transform3D(Basis(), from + fwd * INTERACT_PROBE_R)
	sq.collision_mask = Geom.LAYER_INTERACT | Geom.LAYER_PICKUP | Geom.LAYER_ENTITY
	sq.collide_with_areas = true
	for h2 in space.intersect_shape(sq, 8):
		var c3 = _node_interactable(h2.get("collider"))
		if c3 == null or not (c3 is Node3D):
			continue
		var center := _interact_center(c3)
		var to := center - from
		if to.length() < 0.05:
			continue
		if to.normalized().dot(fwd) < INTERACT_CONE_DOT:
			continue
		# 遮挡检查：从相机到物体中心，世界层有东西挡着就不算。
		# 目标自己的实体碰撞盒要排除：柜子、桌子这些带 WORLD 碰撞的家具，
		# 不排除的话射线永远先打中它自己，站在跟前也选不中。
		var ex: Array[RID] = [get_rid()]
		var st3: Array = [c3]
		while not st3.is_empty():
			var nn = st3.pop_back()
			for cc in nn.get_children():
				st3.append(cc)
				if cc is CollisionObject3D:
					ex.append((cc as CollisionObject3D).get_rid())
		if c3 is CollisionObject3D:
			ex.append((c3 as CollisionObject3D).get_rid())
		# 柜子里的物品：柜体自己的碰撞盒会把射线挡在门外，站在柜前
		# 永远选不中隔板上的东西。把所属柜子的整棵碰撞子树一起排除，
		# 射线才能穿进去打到物品。
		var in_fix = c3.get_meta("in_fixture") if c3.has_meta("in_fixture") else null
		if in_fix != null and is_instance_valid(in_fix):
			var st4: Array = [in_fix]
			while not st4.is_empty():
				var nn4 = st4.pop_back()
				for cc4 in nn4.get_children():
					st4.append(cc4)
					if cc4 is CollisionObject3D:
						ex.append((cc4 as CollisionObject3D).get_rid())
			if in_fix is CollisionObject3D:
				ex.append((in_fix as CollisionObject3D).get_rid())
		var occ := PhysicsRayQueryParameters3D.create(from, center, Geom.LAYER_WORLD, ex)
		if not space.intersect_ray(occ).is_empty():
			continue
		var dd := to.length()
		if dd < best_d:
			best_d = dd
			best = c3
	return best

## 交互目标的几何中心：有网格就用网格包围盒，没有就退回节点原点上方。
func _interact_center(c: Object) -> Vector3:
	var n := c as Node3D
	if n == null:
		return Vector3.ZERO
	# 抽屉把手这类"节点本身没有网格"的目标自己报包围盒。
	if c.has_method("hl_aabb"):
		var hb: AABB = c.call("hl_aabb")
		if hb.size.length() > 0.01:
			return hb.get_center()
	var box := _target_aabb(n)
	if box.size.length() > 0.01:
		return box.get_center()
	return n.global_position + Vector3(0, 0.5, 0)

## 递归合并子网格的全局包围盒。物品、门、电脑都是一棵小树，几十个节点封顶。
func _target_aabb(n: Node3D) -> AABB:
	var out := AABB()
	var has := false
	var stack: Array = [n]
	while not stack.is_empty():
		var x = stack.pop_back()
		if x is MeshInstance3D:
			var mi := x as MeshInstance3D
			if mi.mesh != null and mi.visible:
				var b: AABB = mi.global_transform * mi.get_aabb()
				if has:
					out = out.merge(b)
				else:
					out = b
					has = true
		for ch in x.get_children():
			stack.append(ch)
	return out if has else AABB()

func interact_target(force := false) -> Object:
	var now := Time.get_ticks_msec() / 1000.0
	# 视角动了就立刻重测。70ms 的纯时间缓存，在转头扫过一排东西时
	# 就是"准星已经压上下一件、线框还留在上一件"的错位感。
	var turned := absf(angle_difference(yaw, _it_yaw)) > 0.02 \
			or absf(pitch - _it_pitch) > 0.02
	# 缓存里也要包括"没瞄到东西"：否则玩家走在走廊里时，每一帧都会打
	# 9 条辅助射线 + 一次球形查询，白白吃掉物理线程。
	if not force and not turned and now - _it_stamp < 0.07:
		if _it_target != null and not is_instance_valid(_it_target):
			_it_target = null
			_on_focus_changed(null)
		return _it_target
	_it_yaw = yaw
	_it_pitch = pitch
	_it_stamp = now
	var t := _find_interact_target()
	if t != _it_target:
		_on_focus_changed(t)
	_it_target = t
	return t

## 目标切换时更新线框高亮，并给一声很轻的提示音（0.3 秒冷却，扫过一排东西时不吵）。
func _on_focus_changed(t: Object) -> void:
	_it_hl_target = t
	if t == null or not (t is Node3D):
		if _it_hl != null:
			_it_hl.visible = false
		return
	if _it_hl == null:
		return
	# 高亮可以在设置里关掉。关掉时线框一直藏着，但下面那声"对上了"
	# 的提示音保留——没有线框时它是唯一能确认准星咬住目标的反馈。
	if Settings.item_highlight:
		_update_hl_box()
		_it_hl.visible = true
	else:
		_it_hl.visible = false
	var now := Time.get_ticks_msec() / 1000.0
	if now - _focus_snd > 0.3:
		_focus_snd = now
		Audio.play_ui("hover", 1.12)

## 线框每 0.1 秒跟一次目标包围盒：物品会往下落、门会开、实体在走，
## 只在"切换目标"时算一次会让框停在旧位置。
func _update_hl_box() -> void:
	if _it_hl == null or _it_hl_target == null or not is_instance_valid(_it_hl_target) \
			or not (_it_hl_target is Node3D):
		return
	var box: AABB
	if _it_hl_target.has_method("hl_aabb"):
		box = _it_hl_target.call("hl_aabb")
	else:
		box = _target_aabb(_it_hl_target as Node3D)
	if box.size.length() < 0.02:
		box = AABB((_it_hl_target as Node3D).global_position - Vector3(0.25, 0.25, 0.25),
			Vector3(0.5, 0.5, 0.5))
	_it_hl_aabb = box
	var pad := 0.035
	_it_hl.global_transform = Transform3D(
		Basis().scaled(box.size + Vector3(pad, pad, pad) * 2.0), box.get_center())

## 线框网格：单位立方体的 12 条边，缩放到目标包围盒。
func _build_interact_hl() -> void:
	if _it_hl != null and is_instance_valid(_it_hl):
		return
	_it_hl = MeshInstance3D.new()
	_it_hl.name = "InteractHL"
	_it_hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.58, 0.96, 0.74, 0.72)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_it_hl_mat = m
	_it_hl.material_override = m
	var p := [
		Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5),
		Vector3(0.5, 0.5, -0.5), Vector3(-0.5, 0.5, -0.5),
		Vector3(-0.5, -0.5, 0.5), Vector3(0.5, -0.5, 0.5),
		Vector3(0.5, 0.5, 0.5), Vector3(-0.5, 0.5, 0.5),
	]
	var edges := [[0, 1], [1, 2], [2, 3], [3, 0], [4, 5], [5, 6], [6, 7], [7, 4],
		[0, 4], [1, 5], [2, 6], [3, 7]]
	var verts := PackedVector3Array()
	for e in edges:
		verts.append(p[e[0]])
		verts.append(p[e[1]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	_it_hl.mesh = mesh
	add_child(_it_hl)
	_it_hl.visible = false

func try_interact() -> void:
	var t = interact_target(true)
	if t and t.has_method("interact"):
		t.interact(self)

## 右键没瞄到东西时：手里是投掷物才开始蓄力，否则什么都不做。
func _start_charge() -> void:
	var s := current_slot()
	if s.is_empty():
		return
	var id := str(s["id"])
	var th: Dictionary = Items.get_def(id).get("throw", {})
	if th.is_empty():
		return
	if th.get("needs_lighter", false) and count_item("lighter") <= 0:
		Game.msg(L.t("lighter_need"), Color(1, 0.7, 0.5))
		return
	_charging = true
	_charge_t = 0.0
	_charge_item = id

## 松开右键：按住时间不够就当没按过；够长就按蓄力比例扔出去。
func _finish_charge() -> void:
	var held := _charge_t
	_charging = false
	_charge_t = 0.0
	if held < CHARGE_MIN:
		return
	var s := current_slot()
	if s.is_empty() or str(s["id"]) != _charge_item:
		return
	var ratio := clampf(inverse_lerp(CHARGE_MIN, CHARGE_MAX, held), 0.0, 1.0)
	_throw(s, lerpf(CHARGE_POWER_MIN, CHARGE_POWER_MAX, ratio))

## 给 HUD 用：没在蓄力返回 -1，蓄力中返回 0..1。
func charge_ratio() -> float:
	if not _charging:
		return -1.0
	return clampf(_charge_t / CHARGE_MAX, 0.0, 1.0)

## F 键：对着可躲藏的柜子时躲进去；已经在柜子里就出来。
## 返回 true 表示这次按键被躲藏逻辑吃掉了，调用方不再去使用手持物品。
func try_hide() -> bool:
	if hidden_in != null:
		exit_hide()
		return true
	var t = interact_target(true)
	if t == null or not bool(t.get("can_hide")):
		return false
	enter_hide(t)
	return true

func enter_hide(fixture: Node3D) -> void:
	_hide_return = global_position
	_hide_yaw = yaw
	hidden_in = fixture
	set_meta("hidden", true)
	# 站进柜子中心并关掉碰撞：柜子自己的碰撞盒把玩家挡在外面，
	# 不关的话 move_and_slide 会把人挤出来。
	cap.disabled = true
	velocity = Vector3.ZERO
	var p: Vector3 = fixture.global_position
	global_position = Vector3(p.x, p.y + 0.1, p.z)
	# 朝柜门看：fixture 的正面是它自身 -Z 转 rotation.y 之后的方向
	yaw = fixture.rotation.y
	Game.msg(L.t("hide_enter"), Color(0.75, 0.85, 0.75))

func exit_hide() -> void:
	if hidden_in == null:
		return
	hidden_in = null
	set_meta("hidden", false)
	cap.disabled = false
	global_position = _hide_return
	yaw = _hide_yaw
	Game.msg(L.t("hide_exit"), Color(0.85, 0.9, 0.85))

func interact_label() -> String:
	var t = interact_target()
	if t and t.has_method("ilabel"):
		var s: String = t.ilabel(self)
		if s != "":
			return "[" + Settings.bind_text("interact") + "] " + s
	return ""

## 按住右键横扫：把正前方锥形里够得着的东西一起收进包里。
## 视线被墙挡住的不捡（射线只打世界层），一次最多 12 件，免得一口气吞掉半间屋子。
func _sweep_pickups() -> int:
	if ui_locked or dead:
		return 0
	var space := get_world_3d().direct_space_state
	if space == null:
		return 0
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var n := 0
	for p in get_tree().get_nodes_in_group("pickups"):
		if n >= SWEEP_MAX:
			break
		if not is_instance_valid(p) or not p.has_method("interact"):
			continue
		var to: Vector3 = p.global_position - origin
		var d := to.length()
		if d > SWEEP_R or d < 0.01:
			continue
		if to.normalized().dot(fwd) < SWEEP_DOT:
			continue
		var q := PhysicsRayQueryParameters3D.create(origin, p.global_position, Geom.LAYER_WORLD, [self])
		if not space.intersect_ray(q).is_empty():
			continue
		p.interact(self, true)
		n += 1
	if n > 0:
		# 一次扫一堆只出一声，不然连响十几下像卡带
		Audio.play_at_player("world/pickup_" + str(randi_range(1, 2)))
	return n

## 给 HUD 用：文案 + 该用哪个图标（图标键见 ui_icons.gd）。
## 键帽由 HUD 画，这里只给动作文案，避免出现"按 E"这种写死文字。
func interact_info() -> Dictionary:
	var t = interact_target()
	if t and t.has_method("ilabel"):
		var s: String = t.ilabel(self)
		if s != "":
			# 键帽交给 HUD 按"互动"动作的绑定画，拾取和开门保持一致。
			return {"text": s, "icon": Icons.prompt_icon(t, s)}
	return {}

# ---- 物品使用 ----

func use_held(alt: bool) -> void:
	if ui_locked or dead:
		return
	var s := current_slot()
	if s.is_empty():
		if not alt:
			_punch()
		return
	if alt:
		_throw(s)
		return
	_use(s)

func _use(s: Dictionary) -> void:
	var id: String = s["id"]
	var d := Items.get_def(id)
	var kind := str(d.get("kind", ""))
	match kind:
		"drink":
			# 咕咚声先于提示文字：耳朵先确认"喝下去了"
			Audio.play_at_player("player/drink")
			var use: Dictionary = d.get("use", {})
			var drink_keys := {
				"almond": "drank_almond",
				"super_almond": "drank_super",
				"water_bottle": "drank_water",
				"lucky_soy": "drank_lucky",
				"cashew": "drank_cashew",
				"liquid_pain": "drank_pain",
			}
			var dkey := str(drink_keys.get(id, ""))
			if dkey != "":
				var dcol := Color(0.8, 1.0, 0.8)
				if id == "liquid_pain":
					dcol = Color(1, 0.4, 0.4)
				elif id == "cashew":
					dcol = Color(1, 0.7, 0.4)
				Game.msg(L.t(dkey), dcol)
			if id == "cashew":
				_attract_lure(float(use.get("lure", 40.0)))
			_apply_use(use)
			take_at(hot, 1)
			# 喝完把容器还回去：保温瓶这类东西不该喝一次就没了
			var back := str(d.get("returns", ""))
			if back != "":
				give(back, 1)
		"food":
			var use2: Dictionary = d.get("use", {})
			Audio.play_at_player("player/eat")
			var food_keys := {
				"royal": "ate_royal",
				"ration": "ate_food",
				"bandage": "bandaged",
				"warpberries": "ate_berries",
			}
			var fkey := str(food_keys.get(id, ""))
			if fkey != "":
				Game.msg(L.t(fkey), Color(0.9, 1.0, 0.85))
			_apply_use(use2)
			take_at(hot, 1)
		"tool":
			_use_tool(s)
		"device":
			if str(d.get("use_msg_key", "")) != "":
				_inspect_item(s)
			else:
				get_tree().call_group("ui", "open_device", str(d.get("device_os", "pocket")), id)
		"container":
			_wear_container(s)
		"misc":
			if str(d.get("placeable", "")) == "crafting_table":
				_place_table(s)
			elif str(d.get("use_msg_key", "")) != "":
				_inspect_item(s)
		"material":
			if str(d.get("use_msg_key", "")) != "":
				_inspect_item(s)

## 没有直接消耗效果的物品：使用时给一句定位说明 + 一点手感音。
## 木料/钉子/BackOS/钱包都走这里，避免"拿起来毫无反应"。
func _inspect_item(s: Dictionary) -> void:
	var d := Items.get_def(s["id"])
	var key := str(d.get("use_msg_key", ""))
	if key == "":
		return
	Game.msg(L.t(key), Color(0.92, 0.92, 0.85))
	var sfx := str(d.get("use_sfx", ""))
	if sfx != "":
		Audio.play_at_player(sfx)

## 容器类物品（双肩包/挎包/腰包/拉杆箱）：找合适且空着的穿戴槽装上，物品消耗掉。
func _wear_container(s: Dictionary) -> void:
	var id: String = s["id"]
	var target := _free_container_slot(id)
	if target == "":
		Game.msg(L.t("pack_already"), Color(0.9, 0.85, 0.6))
		return
	take_at(hot, 1)
	equip_container(target, id)
	Audio.play_at_player("world/pickup_1")
	var cap := int(Items.get_def(id).get("capacity", 0))
	Game.msg(L.tf("container_equipped", [Items.display_name(id), cap]), Color(0.8, 1.0, 0.85))

func _free_container_slot(id: String) -> String:
	var targets: Array = CONTAINER_TARGETS.get(str(Items.get_def(id).get("slot", "")), [])
	for slot in targets:
		if str(inv.get(slot, {}).get("container", "")) == "":
			return str(slot)
	return ""

func _use_tool(s: Dictionary) -> void:
	var id: String = s["id"]
	var d := Items.get_def(id)
	var tool: Dictionary = d.get("use_tool", {})
	if tool.has("melee"):
		_melee(float(tool["melee"]))
		return
	if tool.has("paint"):
		_pour_paint()
		return
	if tool.has("fill"):
		_fill_thermos()
		return
	if tool.get("alarm", false):
		_wind_alarm(s)
		return
	if tool.has("hand_light"):
		# 光源失效层：打火机/荧光棒点不亮，也不消耗物品。
		if _no_flash_here():
			return
		light_charge = float(tool.get("hand_light", 6.0)) * 10.0
		if tool.get("temp", false):
			take_at(hot, 1)
		return
	if tool.has("repel_kind"):
		_repel_in_front(str(tool.get("repel_kind")), float(tool.get("range", 4.0)))
		if randf() < 0.34:
			take_at(hot, 1)
		return
	if tool.has("spray"):
		_spray(s, tool)
		return
	if tool.get("write", false):
		# 圆珠笔要耗墨水，纸和笔不用：写一张记一格
		if tool.get("ink", false):
			if count_item("ink") <= 0:
				Game.msg(L.t("ink_empty"), Color(1, 0.8, 0.6))
				return
			take_item("ink", 1)
		get_tree().call_group("ui", "open_writer", {"mode": "paper"})
		return
	if tool.get("read_note", false):
		get_tree().call_group("ui", "open_writer", {"mode": "read", "text": str(s.get("meta", {}).get("text", ""))})
		return
	if tool.get("sticky", false):
		get_tree().call_group("ui", "open_writer", {"mode": "sticky"})
		return
	if tool.get("notebook", false):
		get_tree().call_group("ui", "open_writer", {"mode": "notebook"})
		return
	if tool.has("wallmarks"):
		_wallmark(str(tool.get("wallmarks")))
		return
	if tool.get("extinguish", false):
		_extinguish(s)
		return
	if tool.get("signal_finder", false):
		_radio_ping()
		return
	if tool.has("squirt"):
		var lvl = get_tree().get_first_node_in_group("level")
		if lvl:
			lvl.squirt_water(cam.global_position, get_camera_forward())
		Game.msg(L.t("squirt_msg"), Color(0.5, 0.7, 1.0))
		return
	if tool.has("melee"):
		_melee_swing(float(tool.get("melee", 25.0)), float(tool.get("range", 2.2)))
		return

func _melee_swing(dmg: float, r: float) -> void:
	if punch_cd > 0.0:
		return
	punch_cd = 0.55
	Audio.play_at_player("player/punch_1" if randf() < 0.5 else "player/punch_2", -4.0)
	var e = _entity_in_front(r, 0.6)
	if e:
		e.hurt(dmg, self)
		var en: Array = e.def.get("name", ["?", "?"])
		Game.msg(L.tf("axe_hit", [en[0] if L.current == "zh" else en[1]]), Color(1, 0.8, 0.6))

func _radio_ping() -> void:
	# 收音机：离切出点越近，杂音越明显
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null:
		return
	var node2 = lvl.nearest_tear(global_position)
	if node2 == null:
		Game.msg(L.t("radio_far"), Color(0.8, 0.8, 0.7))
		return
	var d: float = global_position.distance_to(node2.global_position)
	if d < 6.0:
		Game.msg(L.t("radio_close"), Color(1, 0.9, 0.3))
	elif d < 15.0:
		Game.msg(L.t("radio_mid"), Color(0.9, 0.85, 0.5))
	else:
		Game.msg(L.t("radio_far"), Color(0.8, 0.8, 0.7))

## 纸笔/粉笔等：面前的墙面命中点
func wall_hit(max_d := 2.6) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := cam.global_position
	var to := from + cam.global_transform.basis.z * -max_d
	var q := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD, [self])
	return space.intersect_ray(q)

const MARK_SYMS := ["arrow_r", "arrow_l", "arrow_u", "arrow_d", "x", "o"]
var mark_symbol_idx := 0

func cycle_mark_symbol() -> void:
	var s := current_slot()
	if s.is_empty():
		return
	var d := Items.get_def(s["id"])
	if not d.get("use_tool", {}).has("wallmarks"):
		return
	mark_symbol_idx = (mark_symbol_idx + 1) % MARK_SYMS.size()
	Game.msg(L.tf("wall_mark_switch", [Props.mark_symbol_label(MARK_SYMS[mark_symbol_idx])]), Color(1, 1, 0.8))

func _wallmark(kind2: String) -> void:
	var hit := wall_hit(2.4)
	if hit.is_empty():
		Game.msg(L.t("writer_no_wall"), Color(1, 0.8, 0.6))
		return
	var col := Color.WHITE
	if kind2 == "spray":
		# 喷漆的颜色由罐子自己带，不跟马克笔的固定配色走
		var sp := current_slot()
		col = Color(Items.get_def(str(sp.get("id", ""))).get("color", Color(0.78, 0.15, 0.11)))
	elif kind2 == "chalk":
		var palette := [Color(1, 1, 1), Color(1, 0.85, 0.4), Color(0.6, 0.8, 1), Color(1, 0.6, 0.7), Color(0.6, 1, 0.6)]
		col = palette[randi() % palette.size()]
	else:
		var palette2 := [Color(0.1, 0.1, 0.1), Color(0.75, 0.15, 0.12), Color(0.15, 0.3, 0.85)]
		col = palette2[randi() % palette2.size()]
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl:
		lvl.add_wall_mark(hit["position"], hit["normal"], MARK_SYMS[mark_symbol_idx], col, kind2)
	Game.msg(L.tf("wall_marked", [Props.mark_symbol_label(MARK_SYMS[mark_symbol_idx])]), Color(1, 1, 0.85))
	if kind2 == "chalk" or kind2 == "spray":
		take_at(hot, 1)
	elif randf() < 0.18:
		take_at(hot, 1)
		Game.msg(L.t("marker_dry"), Color(1, 0.8, 0.6))

func _extinguish(s: Dictionary) -> void:
	var meta: Dictionary = s.get("meta", {})
	var charges: int = int(meta.get("charges", 12))
	if charges <= 0:
		Game.msg(L.t("ext_empty"), Color(1, 0.8, 0.6))
		return
	charges -= 1
	s["meta"] = {"charges": charges}
	inv_updated()
	var lvl = get_tree().get_first_node_in_group("level")
	var from := cam.global_position
	var fwd := get_camera_forward()
	if lvl:
		lvl.ext_puff(from + fwd * 0.6, fwd)
		var put: bool = lvl.extinguish_fires_in_front(from, fwd, 3.5)
		lvl.extinguish_stagger(from, fwd, 3.5)
		if put:
			Game.msg(L.t("ext_put_out"), Color(0.7, 1, 0.7))
	Game.msg(L.t("ext_use") + " (" + str(charges) + ")", Color(0.85, 0.9, 1))

func _spray(s: Dictionary, tool: Dictionary) -> void:
	var meta: Dictionary = s.get("meta", {})
	var charges: int = int(meta.get("charges", 0))
	if charges <= 0:
		# 找液体装填
		for fid in ["almond", "liquid_pain", "cashew"]:
			if has_item(fid) > 0:
				take_item(fid, 1)
				s["meta"] = {"fluid": fid, "charges": int(tool.get("spray", 12))}
				Game.msg(L.tf("sprayer_loaded", [Items.display_name(fid), int(tool.get("spray", 12))]), Color(0.7, 0.9, 1))
				inv_updated()
				return
		Game.msg(L.t("sprayer_empty"), Color(1, 0.8, 0.6))
		return
	charges -= 1
	var fluid := str(meta.get("fluid", "almond"))
	s["meta"] = {"fluid": fluid, "charges": charges}
	var hit_ent = _entity_in_front(float(tool.get("range", 5.0)), 0.9)
	if hit_ent:
		match fluid:
			"almond":
				hit_ent.splash_almond()
			"liquid_pain":
				hit_ent.hurt(35.0)
				hit_ent._repel(6.0)
			"cashew":
				_attract_lure(30.0)
	Game.msg(Items.name_of(fluid) + " -1", Color(0.8, 0.9, 1))
	inv_updated()

func _repel_in_front(k: String, r: float) -> void:
	var hit = _entity_in_front(r, 0.85)
	if hit and hit.kind == k:
		hit._repel(10.0)

func _entity_in_front(r: float, dot := 0.8):
	var best = null
	var bd := 1e9
	for e_raw in get_tree().get_nodes_in_group("damageable"):
		var e = e_raw
		var d := global_position.distance_to(e.global_position)
		if d < r and is_looking_at(e.global_position, dot) and d < bd:
			bd = d
			best = e
	return best

func _punch() -> void:
	if punch_cd > 0.0:
		return
	punch_cd = 0.38
	# 挥拳的两声轮着放：punch_1 空挥偏"嗖"，punch_2 偏"闷"
	Audio.play_at_player("player/punch_1" if randf() < 0.5 else "player/punch_2", -4.0)
	var e = _entity_in_front(2.1, 0.55)
	if e:
		e.hurt(4.0 + (1.5 if Game.buff_time > 0.0 else 0.0), self)
		# 世界反馈：小幅击退
		if e.has_method("_repel"):
			pass

## 近战挥击：拿着刀斧时左键改成砍击。比空手快一点、重一倍。
func _melee(dmg: float) -> void:
	if punch_cd > 0.0:
		return
	punch_cd = 0.30
	Audio.play_at_player("player/punch_1", -3.0)
	var e = _entity_in_front(2.0, 0.5)
	if e:
		e.hurt(dmg + (1.5 if Game.buff_time > 0.0 else 0.0), self)

func _throw(s: Dictionary, power := 1.0) -> void:
	var id: String = s["id"]
	var d := Items.get_def(id)
	var th: Dictionary = d.get("throw", {})
	if th.is_empty():
		return
	if th.get("needs_lighter", false) and count_item("lighter") <= 0:
		Game.msg(L.t("lighter_need"), Color(1, 0.7, 0.5))
		return
	take_at(hot, 1)
	Audio.play_at_player("player/throw")
	# 投掷物：简单抛物线，power 由蓄力时长决定（0.55~1.75 倍）
	get_tree().call_group("level", "throw_projectile", self, id, th, cam.global_position, -cam.global_transform.basis.z, power)

func _apply_use(use: Dictionary) -> void:
	if use.has("hp"): Game.add_stat("hp", float(use["hp"]))
	if use.has("sanity"): Game.add_stat("sanity", float(use["sanity"]))
	if use.has("hunger"): Game.add_stat("hunger", float(use["hunger"]))
	if use.has("buff"): Game.buff_time = maxf(Game.buff_time, float(use["buff"]))
	if use.has("teleport_local"):
		Game.msg(L.t("warp_tele"), Color(0.7, 0.5, 1.0))
		get_tree().call_group("level", "teleport_player_random")

## 倒漆：在脚前地面上留一片漆渍，用来标路。倒一次用掉一罐。
func _pour_paint() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var from := global_position + Vector3(0, 1.0, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -2.0, 0), Geom.LAYER_WORLD, [self])
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var tex: Texture2D = load("res://assets/textures/decals/Leaking001/stain.png")
	if tex == null:
		return
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	var w := randf_range(0.7, 1.1)
	quad.size = Vector2(w, w)
	mi.mesh = quad
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.78, 0.16, 0.10, 0.95)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.55
	mi.material_override = m
	mi.position = hit.position + Vector3(0, 0.012, 0)
	mi.rotation = Vector3(-PI * 0.5, randf() * TAU, 0)
	var parent := get_parent()
	if parent == null:
		return
	parent.add_child(mi)
	take_at(hot, 1)
	Audio.play_at_player("player/drink")

## 灌水：后室的水体基本都是杏仁水，L37 那种浅水池还带泻盐。
## 只在有水的层、而且人确实站在水里（或池边）才能灌。
func _fill_thermos() -> void:
	var def := Levels.get_def(Game.level_id)
	var wh := float(def.get("water_h", 0.0))
	if wh <= 0.0 or global_position.y > wh + 0.6:
		Game.msg(L.t("fill_no_water"), Color(1, 0.85, 0.6))
		return
	if give("thermos_almond", 1) > 0:
		Game.msg(L.t("inv_full"), Color(1, 0.8, 0.6))
		return
	take_at(hot, 1)
	Audio.play_at_player("player/drink")
	Game.msg(L.t("fill_ok"), Color(0.8, 1.0, 0.85))

## 上弦闹钟：放在脚前的地上，它响它的，你走你的。
## 响的那十几秒整层的实体都会朝它走，所以别放在自己打算躲的地方。
func _wind_alarm(s: Dictionary) -> void:
	var id: String = str(s.get("id", "alarm_clock"))
	var tool: Dictionary = Items.get_def(id).get("use_tool", {})
	# 电池闹钟每响一次吃一节五号电池；发条闹钟不耗东西。
	var needs_cell := bool(tool.get("needs_battery", false))
	if needs_cell and count_item("battery_aa") <= 0:
		Game.msg(L.t("alarm_no_battery"), Color(1.0, 0.8, 0.6))
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var from := global_position + Vector3(0, 1.0, 0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -2.0, 0), Geom.LAYER_WORLD, [self])
	var hit := space.intersect_ray(q)
	var parent := get_parent()
	if parent == null:
		return
	# 电池先确认能装进去再扣，免得摆放失败白吃一节
	if needs_cell and not take_item("battery_aa", 1):
		Game.msg(L.t("alarm_no_battery"), Color(1.0, 0.8, 0.6))
		return
	# 射线没打到地面（脚下那块区块还在流式加载、或者人正站在半空）就放在脚底。
	# 玩家总归是站在什么东西上的，不该因为一次射线落空就不让放。
	var spot: Vector3 = hit.get("position", global_position)
	var c := AlarmClockScript.new()
	c.item_id = id
	c.position = spot + Vector3(0, 0.01, 0)
	c.rotation.y = randf() * TAU
	parent.add_child(c)
	take_at(hot, 1)
	Audio.play_at_player("world/drop")
	Game.msg(L.t("alarm_wound"), Color(1.0, 0.85, 0.55))

func _attract_lure(r: float) -> void:
	get_tree().call_group("level", "lure_entities", global_position, r)

func _place_table(s: Dictionary) -> void:
	var space := get_world_3d().direct_space_state
	var from := cam.global_position
	var to := from + cam.global_transform.basis.z * -3.0
	var q := PhysicsRayQueryParameters3D.create(from, to, Geom.LAYER_WORLD, [self])
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		Game.msg(L.t("place_no_room"), Color(1.0, 0.72, 0.5))
		return
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null:
		Game.msg(L.t("place_no_room"), Color(1.0, 0.72, 0.5))
		return
	var t := Props.crafting_table()
	t.position = hit.get("position", to) + Vector3(0, 0.02, 0)
	lvl.add_child(t)
	take_at(hot, 1)
	Audio.play_at_player("world/craft")
	Game.msg(L.t("place_table"), Color(0.85, 1.0, 0.85))

func drop_held() -> void:
	var s := current_slot()
	if s.is_empty():
		return
	Audio.play_at_player("world/drop")
	var out := take_at(hot, 1)
	var meta: Dictionary = out.get("meta", {})
	# 发光物品扔在地上还是亮着的（引开笑魇的经典操作）
	var dd: Dictionary = Items.get_def(out["id"])
	var tool: Dictionary = dd.get("use_tool", {})
	if tool.has("hand_light") and not _no_flash_here():
		meta = meta.duplicate()
		meta["lit"] = true
	get_tree().call_group("level", "spawn_pickup", out["id"], 1, global_position + get_camera_forward() * 0.8 + Vector3(0, 0.4, 0), meta)

func _update_held() -> void:
	for c in item_mount.get_children():
		c.queue_free()
	_held_rigs.clear()
	# 两只手各画各的：左手槽在画面左下，右手槽在右下。
	# 双手物品占满两只手，单独摆到画面中下，这时另一只手什么都不拿。
	var act := current_slot()
	# 按物品实际所在的那只手判定：同样一件 12kg 的工具箱，
	# 右手能单手提，左手只能双手抱。
	var act_side := -1 if hot == 0 else 1
	if not act.is_empty() and ItemVisual.grip_for_hand(str(act["id"]), act_side, _packed_mass(act.get("meta", {}))) == ItemVisual.Grip.TWO:
		var m0 := _held_body(act, true, 0)
		if m0 != null:
			item_mount.add_child(m0)
		return
	var lh := _hand_item("hand_l")
	if not lh.is_empty():
		var m1 := _held_body(lh, hot == 0, -1)
		if m1 != null:
			item_mount.add_child(m1)
	var rh := _hand_item("hand_r")
	if not rh.is_empty():
		var m2 := _held_body(rh, hot == 1, 1)
		if m2 != null:
			item_mount.add_child(m2)

## 手槽里的第一格（手只有一格）。
func _hand_item(slot: String) -> Dictionary:
	var arr := slot_items(slot)
	if arr.is_empty():
		return {}
	return arr[0]

## 造一只手（或双手）连同它抓着的物品。side：-1 左手、1 右手、0 双手居中。
## 物品用 ItemVisual 的网格/材质（真模型优先），手用 HandVisual 的程序化模型。
## 返回的 rig 挂在 ItemMount 下，蓄力动画改 rig 的 position/rotation。
func _held_body(it: Dictionary, active: bool, side: int) -> Node3D:
	var id := str(it.get("id", ""))
	var item: Node3D = ItemVisual.make_body(id)
	var grip := ItemVisual.grip_for_hand(id, side, _packed_mass(it.get("meta", {})))
	# 搬不动的东西不该出现在手里；存档里万一有，直接不画。
	if grip == ItemVisual.Grip.NONE:
		return null
	var bb: AABB = item.get_meta("aabb", AABB(Vector3.ZERO, Vector3.ONE * 0.2))
	var longest: float = maxf(bb.size.x, maxf(bb.size.y, bb.size.z))
	var two := grip == ItemVisual.Grip.TWO
	# 手持物按真实尺寸放，不再按画面适配统一压到 16cm。
	# 只给大件设上限：单手 34cm、双手 55cm，超过才缩，避免顶穿镜头。
	var cap: float = 0.55 if two else 0.34
	var sc: float = minf(1.0, cap / maxf(longest, 0.001))
	# 非激活手小一圈，玩家一眼能看出哪只手动得了
	if not active and side != 0:
		sc *= 0.92
	item.scale = Vector3.ONE * sc
	# 物品在 rig 里的位置：往手心上方抬一点，让手抓在它的下半截
	match side:
		-1:
			item.position = Vector3(-0.02, 0.02, 0.0)
		0:
			item.position = Vector3(0.0, 0.05, 0.0)
		_:
			item.position = Vector3(0.02, 0.02, 0.0)
	# 按 id 先摆正"正面"：袋子、箱包不把正面翻上来就只能看见一个顶面
	var rot := Vector3(12, -20, 8)
	match id:
		"firesalt", "gunpowder", "royal":
			rot = Vector3(34, -26, 6)
		"cloth", "bandage", "toilet_paper":
			rot = Vector3(22, -52, 4)
		"suitcase", "backpack", "satchel", "waist_bag":
			rot = Vector3(18, -34, 4)
		"wallet", "ration":
			rot = Vector3(48, -30, 4)
	# 再按形状兜底覆盖：刀、手机、纸片的朝向比 id 更可靠。
	# 真模型和程序化网格的原始朝向不同，所以分两套。
	var real_model := item.has_meta("real_model")
	match str(Items.get_def(id).get("shape", "box")):
		"knife":
			rot = Vector3(8, -14, 10) if real_model else Vector3(-6, -96, 18)
		"device":
			rot = Vector3(6, -14, 4)
		"flat":
			rot = Vector3(16, -26, 0) if real_model else Vector3(62, -20, 0)
	# 左手镜像：绕 Y / Z 反向，长条物在两侧朝内，不是两根平行筷子
	if side < 0:
		rot.y = -rot.y
		rot.z = -rot.z
	item.rotation_degrees = rot

	# 暂时只画物品，不画手：程序手太丑，等以后接人物模型的真手。
	# 物品悬浮在画面左下/右下，靠缩放和位置区分左右手。
	var rig := Node3D.new()
	rig.name = "HeldRig"
	rig.add_child(item)
	# 大件往下沉：按真实尺寸拿，背包/行李箱会挡住准星。
	# 越长沉得越多，小件（钥匙、打火机）不动。
	var drop := clampf((longest * sc - 0.16) * 0.55, 0.0, 0.14)
	match side:
		-1:
			rig.position = Vector3(-0.64, 0.01 - drop, 0.02)
		0:
			rig.position = Vector3(-0.30, -0.03 - drop, 0.03)
		_:
			rig.position = Vector3(0.0, 0.04 - drop, 0.02)
	rig.set_meta("base_pos", rig.position)
	rig.set_meta("active", active)
	rig.set_meta("side", side)
	_held_rigs.append(rig)
	return rig

## 蓄力动画：往后拉、往下沉、枪口上抬，满蓄力时轻微发抖。
## 松开或取消后自动回到基准位，不靠重建节点。
func _animate_held(delta: float) -> void:
	if _held_rigs.is_empty():
		return
	var t := charge_ratio()
	var k: float = clampf(delta * 16.0, 0.0, 1.0)
	# 手持物跟着步伐轻晃，相位和头部摇晃一致。静止时为 0。
	var bob_k: float = 0.0
	if Settings.view_bob and not flying and not Game.is_spectator() and is_on_floor():
		bob_k = minf(speed2d / WALK_SPEED, 1.2)
	for r in _held_rigs:
		if r == null or not is_instance_valid(r):
			continue
		var base: Vector3 = r.get_meta("base_pos", Vector3.ZERO)
		var want := base
		var want_rot := Vector3.ZERO
		if bob_k > 0.0:
			want += Vector3(cos(_bob_t) * 0.010, sin(_bob_t * 2.0) * 0.016, 0.0) * bob_k
		if t >= 0.0 and bool(r.get_meta("active", false)):
			var e := t * t
			want += Vector3(0.018, -0.032, 0.070) * e
			want_rot = Vector3(-24.0 * e, 7.0 * e, -5.0 * e)
			if t > 0.65:
				var amp: float = (t - 0.65) / 0.35 * 0.0035
				var ms := float(Time.get_ticks_msec())
				want.x += sin(ms * 0.045) * amp
				want.y += cos(ms * 0.061) * amp
		(r as Node3D).position = (r as Node3D).position.lerp(want, k)
		(r as Node3D).rotation_degrees = (r as Node3D).rotation_degrees.lerp(want_rot, k)

# ---- 供外部查询 ----

func get_camera_pos() -> Vector3:
	return cam.global_position

func get_camera_forward() -> Vector3:
	return -cam.global_transform.basis.z

func get_speed2d() -> float:
	return speed2d

func is_looking_at(pos: Vector3, dot := 0.9) -> bool:
	var to := (pos - get_camera_pos()).normalized()
	return get_camera_forward().dot(to) > dot

func set_ui_locked(v: bool) -> void:
	ui_locked = v
	if v:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func close_all_ui() -> void:
	get_tree().call_group("ui", "close_all")

## 睡觉：理智够高才睡得着。低理智时神经一直绷着，躺下也只会越躺越清醒。
## 睡一觉回理智、体力，顺带消耗一点饥饿；同一张床短时间内不能反复睡。
## 联机不跳时间，只做黑屏过场和状态恢复，不会让两端的世界时间对不上。
var _sleeping := false
var _sleep_cd := 0.0

func try_sleep() -> bool:
	if _sleeping or dead:
		return false
	if float(Game.sanity) < 60.0:
		Game.msg(L.t("sleep_cant"), Color(1.0, 0.72, 0.55))
		var an0 := get_node_or_null("/root/Audio")
		if an0 != null:
			an0.call("play_ui", "ui/error")
		return false
	if _sleep_cd > 0.0:
		Game.msg(L.t("sleep_rested"), Color(0.86, 0.88, 0.94))
		return false
	_sleeping = true
	_sleep_cd = 150.0
	close_all_ui()
	ui_locked = true
	var hud = get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("fade_out"):
		hud.call("fade_out", func(): _sleep_restore(hud), 1.5)
	else:
		_sleep_restore(null)
	return true

func _sleep_restore(hud) -> void:
	Game.add_stat("sanity", 45.0)
	Game.add_stat("stamina", 100.0)
	Game.add_stat("hp", 12.0)
	Game.add_stat("hunger", -10.0)
	if hud != null and hud.has_method("fade_in"):
		hud.call("fade_in")
	await get_tree().create_timer(0.6).timeout
	_sleeping = false
	ui_locked = false
