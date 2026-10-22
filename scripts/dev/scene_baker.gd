extends Node
## 场景烘焙工具：把"代码手捏的节点树"导出成标准 .tscn。
##
## 为什么这么做：手写 .tscn 文本很容易出格式错误（ExtResource id、owner、变换），
## 而 Godot 自己的 PackedScene.pack() + ResourceSaver.save() 保证格式一定合法。
##
## 用法：
##   godot --headless --path . scenes/_bake.tscn -- --only player
##
## 产出：scenes/player/player.tscn 等；之后脚本改成 preload 场景并 instantiate。
##
## 注意：用逐帧状态机，不用 await（_process 不能等）。

var _stage := 0
var _only := "all"
var _p: Node = null
var _ui: Node = null
var _ui_queue: Array = []
var _ui_index := 0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--only" and i + 1 < args.size():
			_only = str(args[i + 1])
	print("== 场景烘焙开始（only=", _only, "）==")

func _process(_delta: float) -> void:
	match _stage:
		0:
			if _only in ["all", "player"]:
				_start_player()
			else:
				_stage = 10
		1:
			# 等一帧：player._ready() 里建好了碰撞体/相机/手电
			_stage = 2
		2:
			# 清掉动态的手持物网格（那些不该进场景文件）
			if _p != null and is_instance_valid(_p):
				var mount = _p.get("item_mount")
				if mount != null and is_instance_valid(mount):
					for c in (mount as Node).get_children():
						c.queue_free()
			_stage = 3
		3:
			_save_player()
			_stage = 10
		10:
			# UI 烘焙（逐个来，每个之间等一帧让 _ready 跑完）
			if _only in ["all", "ui"] and _ui_queue.is_empty():
				_ui_queue = [
					["hud", "res://scripts/ui/hud.gd", "res://scenes/ui/hud.tscn"],
					["inventory", "res://scripts/ui/inventory_ui.gd", "res://scenes/ui/inventory_ui.tscn"],
					["chat", "res://scripts/ui/chat_console.gd", "res://scenes/ui/chat_console.tscn"],
					["computer", "res://scripts/ui/computer.gd", "res://scenes/ui/computer.tscn"],
					["writer", "res://scripts/ui/writer_ui.gd", "res://scenes/ui/writer_ui.tscn"],
					# trade 没有烘焙：它的 _rebuild() 每次打开清空并重建整个界面
					# （交易列表是数据驱动的），没有静态骨架可烘，烘了也是空场景。
					["menus", "res://scripts/ui/menus.gd", "res://scenes/ui/menus.tscn"],
					["settings", "res://scripts/ui/settings_ui.gd", "res://scenes/ui/settings_ui.tscn"],
				]
				_ui_index = 0
			if _only in ["all", "ui"] and _ui_index < _ui_queue.size():
				_start_ui(_ui_queue[_ui_index])
				_stage = 11
			elif _stage == 10:
				_stage = 90
		11:
			_stage = 12
		12:
			_save_ui(_ui_queue[_ui_index])
			_ui_index += 1
			_stage = 10 if _ui_index < _ui_queue.size() else 20
		20:
			# 道具烘焙：每个道具一个场景（形状固定，运行时参数由脚本给）
			if _only in ["all", "props"] and _prop_queue.is_empty() and not _props_done:
				_props_done = true
				_prop_queue = [
					["crafting_table", "res://scenes/props/crafting_table.tscn"],
					["shelf", "res://scenes/props/shelf.tscn"],
					["bed", "res://scenes/props/bed.tscn"],
					["vending", "res://scenes/props/vending.tscn"],
					["computer", "res://scenes/props/computer.tscn"],
					# 无参数、无随机的才适合烘成单一场景。
					# 参数化（sign 的文字 / container 的尺寸颜色 / shelf_row 的排数）
					# 或随机的（manhole/fire_patch/glitch_cube/treehouse/furniture）
					# 不烘 —— 见 README「什么时候不该做成场景」。
					["ext_mount", "res://scenes/props/ext_mount.tscn"],
					["sewer_ladder", "res://scenes/props/sewer_ladder.tscn"],
					["carousel", "res://scenes/props/carousel.tscn"],
					# 变体模式：几何固定、风格由脚本在实例化后设（@export 风格变量）。
					# 一扇门覆盖 13 种风格。
					["exit_door", "res://scenes/props/exit_door.tscn"],
					# 文字/符号/序号参数化，但几何固定：几何进场景，参数走 @export
					["sign", "res://scenes/props/sign.tscn"],
					["wall_mark", "res://scenes/props/wall_mark.tscn"],
					["sticky_note", "res://scenes/props/sticky_note.tscn"],
					["sewer_grate", "res://scenes/props/sewer_grate.tscn"],
				]
			if _prop_index < _prop_queue.size():
				_start_prop(_prop_queue[_prop_index])
				_stage = 21
			else:
				_stage = 30
		21:
			_stage = 22
		22:
			_save_prop(_prop_queue[_prop_index])
			_prop_index += 1
			_stage = 20
		30:
			# 实体视觉原型（每实例随机的那些不烘，见 README）
			if _only in ["all", "entities"] and _ent_queue.is_empty() and not _ents_done:
				_ents_done = true
				_ent_queue = [
					["faceling", "res://scenes/entities/faceling.tscn"],
					["partygoer", "res://scenes/entities/partygoer.tscn"],
					["skinstealer", "res://scenes/entities/skinstealer.tscn"],
					["wretch", "res://scenes/entities/wretch.tscn"],
				]
			if _ent_index < _ent_queue.size():
				_start_ent(_ent_queue[_ent_index])
				_stage = 31
			else:
				_stage = 90
		31:
			_stage = 32
		32:
			_save_ent(_ent_queue[_ent_index])
			_ent_index += 1
			_stage = 30
		90:
			print("== 场景烘焙结束 ==")
			get_tree().quit(0)

# ---------------- 道具 ----------------

var _prop_queue: Array = []
var _prop_index := 0
var _props_done := false
var _prop: Node = null

## 实体视觉原型（人形那几种）。**只烘 body_root**：
## 碰撞体/行为/材质改色都是按实例的，留给脚本。
var _ent_queue: Array = []
var _ent_index := 0
var _ents_done := false
var _ent: Node = null

func _start_ent(spec: Array) -> void:
	var kind := str(spec[0])
	print("-- 实体: ", kind, " --")
	var EntScript = load("res://scripts/entities/entity.gd")
	if EntScript == null:
		print("  【加载不到 entity.gd】")
		return
	_ent = EntScript.new()
	# 关键：让实体**走代码生成**，不要去加载已有的 scenes/entities/*.tscn。
	# 否则烘焙器会把"正在保存的那个场景"当成输入，Godot 报
	# "Circular reference to resource being saved"。
	_ent.set_meta("bake_force_code", true)
	add_child(_ent)
	var lv_db = get_tree().root.get_node_or_null("Levels")
	var ldef: Dictionary = lv_db.get_def("L0") if lv_db != null else {}
	_ent.setup(kind, ldef)

func _save_ent(spec: Array) -> void:
	var kind := str(spec[0])
	var out_path := str(spec[1])
	if _ent == null or not is_instance_valid(_ent):
		print("  【", kind, " 无效】")
		return
	var br = _ent.get("body_root")
	if br == null or not is_instance_valid(br):
		print("  【", kind, " 没有 body_root】")
		_ent.queue_free()
		_ent = null
		return
	# 把 body_root 从实体上摘下来单独打包 —— 只烘视觉子树，
	# 碰撞体（在实体根上）和按实例改的材质都留给脚本。
	var root_node := Node3D.new()
	root_node.name = kind.to_pascal_case()
	br.get_parent().remove_child(br)
	root_node.add_child(br)
	br.name = "Body"
	_name_humanoid(br)
	_set_owners(root_node, root_node)
	var ps := PackedScene.new()
	var err := ps.pack(root_node)
	if err != OK:
		print("  【", kind, " 打包失败】err=", err)
		root_node.free()
		_ent.queue_free()
		_ent = null
		return
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err2 := ResourceSaver.save(ps, out_path)
	print("  ", kind, " 保存 err=", err2, "  节点数=", _count_nodes(root_node))
	root_node.free()
	_ent.queue_free()
	_ent = null

## 给人形实体的部位起名。靠 **网格形状 + 位置** 判断，
## 因为代码 new 出来的节点没有名字（叫 @MeshInstance3D@7 那种）。
func _name_humanoid(root: Node) -> void:
	var meshes: Array = []
	for c in root.get_children():
		if c is MeshInstance3D:
			meshes.append(c)
	for m in meshes:
		var mi := m as MeshInstance3D
		var nm := "Mesh"
		if mi.mesh is SphereMesh:
			# 实测坐标：头在 y=1.68、半径 0.22；派对客的气球在 y=1.9、半径 0.18。
			# 阈值原来写成 1.45，把**头**误判成了气球（4 个实体都长出了 Balloon）。
			var sph := mi.mesh as SphereMesh
			var is_head: bool = mi.position.y < 1.75 and sph.radius > 0.2
			nm = "Head" if is_head else "Balloon"
		elif mi.mesh is BoxMesh:
			var size: Vector3 = (mi.mesh as BoxMesh).size
			var p: Vector3 = mi.position
			if size.y < 0.16:
				nm = "Pack"
			elif size.z > 0.2:
				nm = "Torso"
			elif absf(p.x) > 0.2:
				nm = "ArmL" if p.x > 0.0 else "ArmR"
			else:
				nm = "LegL" if p.x > 0.0 else "LegR"
		elif mi.mesh is QuadMesh:
			nm = "Grin"
		mi.name = nm

func _start_prop(spec: Array) -> void:
	var label := str(spec[0])
	print("-- 道具: ", label, " --")
	var PropsDB = load("res://scripts/world/props.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var n: Node = null
	match label:
		"crafting_table": n = PropsDB.crafting_table()
		"shelf": n = PropsDB.shelf()
		"bed": n = PropsDB.bed()
		"vending": n = PropsDB.vending()
		"computer": n = PropsDB.computer()
		"ext_mount": n = PropsDB.ext_mount()
		"sewer_ladder": n = PropsDB.sewer_ladder()
		"carousel": n = PropsDB.carousel()
		"exit_door":
			var rng2 := RandomNumberGenerator.new()
			rng2.seed = 7
			# 用一个中性风格烘几何；真实风格由脚本 apply_style() 在实例化后设
			n = PropsDB.exit_door("metal", "", rng2)
		"sign":
			# 烘基准高度 2.0 的几何；真实高度由 apply_size() 在实例化后调
			n = PropsDB.sign("", "", 2.0)
		"wall_mark":
			# 只取几何（薄片）；符号贴图由 apply_symbol() 在实例化后生成
			n = PropsDB.wall_mark("x", Color.WHITE, "marker")
		"sticky_note":
			n = PropsDB.sticky_note_prop("")
		"sewer_grate":
			n = PropsDB.sewer_grate(-1)
	if n == null:
		print("  【工厂返回 null】", label)
		return
	_prop = n
	add_child(_prop)

func _save_prop(spec: Array) -> void:
	var label := str(spec[0])
	var out_path := str(spec[1])
	if _prop == null or not is_instance_valid(_prop):
		print("  【", label, " 无效】")
		return
	_prop.name = label.to_pascal_case()
	_name_children(_prop)
	# carousel.gd 靠 "Platform" 这个名字找平台节点（要让它自转），
	# 而代码里 platform 是个匿名 Node3D，所以这里显式改名。
	if label == "carousel":
		var plf = _prop.get("platform")
		if plf != null and plf is Node:
			(plf as Node).name = "Platform"
	# exit_door：门板/门框起名，并清掉**风格相关**的标签
	# （glyph 的字形、staff 的 "STAFF ONLY"、stall 的 "WC"）——
	# 那些是按风格临时加的，进固定场景会变成所有门都挂同一块牌子。
	if label == "exit_door":
		var n2 := 0
		for c in _prop.get_children():
			if c is MeshInstance3D:
				n2 += 1
				if n2 == 1:
					(c as Node).name = "Frame"
				elif n2 == 2:
					(c as Node).name = "Leaf"
			elif c is Label3D:
				(c as Node).name = "TempLabel"
		for c2 in _prop.get_children():
			if c2 is Label3D:
				c2.free()
	if label == "sign":
		var sn := 0
		for c in _prop.get_children():
			if c is MeshInstance3D:
				sn += 1
				(c as Node).name = "Post" if sn == 1 else "Plate"
			elif c is CollisionShape3D:
				(c as Node).name = "BodyShape"
	if label == "wall_mark":
		for c in _prop.get_children():
			if c is MeshInstance3D:
				(c as Node).name = "Quad"
				# 占位材质不进场景：真实贴图由 apply_symbol() 生成
				(c as MeshInstance3D).material_override = null
	if label == "sticky_note":
		var pn := 0
		for c in _prop.get_children():
			if c is MeshInstance3D:
				pn += 1
				(c as Node).name = "Paper"
			elif c is Label3D:
				c.name = "NameLabel"
				(c as Label3D).text = ""
	if label == "sewer_grate":
		var gn := 0
		for c in _prop.get_children():
			if c is MeshInstance3D:
				gn += 1
				match gn:
					1: (c as Node).name = "Ring"
					2: (c as Node).name = "Hole"
					3: (c as Node).name = "Lid"
					_: (c as Node).name = "Mesh%d" % gn
			elif c is CollisionShape3D:
				(c as Node).name = "BodyShape"
	_set_owners(_prop, _prop)
	var ps := PackedScene.new()
	var err := ps.pack(_prop)
	if err != OK:
		print("  【", label, " 打包失败】err=", err)
		_prop.queue_free()
		_prop = null
		return
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err2 := ResourceSaver.save(ps, out_path)
	print("  ", label, " 保存 err=", err2, "  节点数=", _count_nodes(_prop))
	_prop.queue_free()
	_prop = null

## 给道具的直接子节点起名：按类型 + 序号
func _name_children(root: Node) -> void:
	var counters := {}
	for c in root.get_children():
		var base := "Node"
		if c is MeshInstance3D:
			base = "Mesh"
		elif c is CollisionShape3D:
			base = "Shape"
		elif c is Label3D:
			base = "Label"
		elif c is OmniLight3D:
			base = "Light"
		elif c is StaticBody3D:
			base = "Body"
		elif c is Area3D:
			base = "Area"
		elif c is Node3D:
			base = "Pivot"
		var k: int = int(counters.get(base, 0)) + 1
		counters[base] = k
		c.name = base if k == 1 else "%s%d" % [base, k]
		_name_children(c)

func _start_player() -> void:
	print("-- 玩家 --")
	var PlayerScript = load("res://scripts/player/player.gd")
	if PlayerScript == null:
		print("  【加载不到 player.gd】")
		_stage = 10
		return
	_p = PlayerScript.new()
	add_child(_p)
	_stage = 1

func _save_player() -> void:
	if _p == null or not is_instance_valid(_p):
		print("  【玩家节点无效】")
		return
	# 起有意义的名字。代码 new 出来的节点会拿到 "@CharacterBody3D@2" 这种自动名，
	# 那种名字在编辑器里根本没法认，可视化编辑等于白搭。
	_p.name = "Player"
	_rename_player_tree(_p)
	_set_owners(_p, _p)
	var ps := PackedScene.new()
	var err := ps.pack(_p)
	if err != OK:
		print("  【玩家打包失败】err=", err)
		_p.queue_free()
		return
	DirAccess.make_dir_recursive_absolute("res://scenes/player")
	var err2 := ResourceSaver.save(ps, "res://scenes/player/player.tscn")
	print("  玩家保存 err=", err2, "  节点数=", _count_nodes(_p))
	_dump_names(_p, "")
	_p.queue_free()

# ---------------- UI ----------------

func _start_ui(spec: Array) -> void:
	var label := str(spec[0])
	var script_path := str(spec[1])
	print("-- UI: ", label, " --")
	var sc = load(script_path)
	if sc == null:
		print("  【加载不到 ", script_path, "】")
		return
	_ui = sc.new()
	# 告诉脚本"现在是烘焙"，让它跳过数据驱动的动态面板
	# （否则那些面板会被烘进场景文件，运行时又会重建一遍 → 重复）。
	_ui.set_meta("bake_no_dynamic", true)
	add_child(_ui)

func _save_ui(spec: Array) -> void:
	var label := str(spec[0])
	var out_path := str(spec[2])
	if _ui == null or not is_instance_valid(_ui):
		print("  【", label, " 节点无效】")
		return
	_ui.name = label.capitalize().replace(" ", "")
	# 起有意义的名字 —— 不然场景里全是 "@Control@4"，没法可视化编辑
	if label == "writer":
		_name_writer(_ui)
	elif label == "chat":
		# 聊天框的节点名已在 _build() 里起好；这里只需清掉运行时内容，
		# 否则日志文本和补全项会被存进场景，一启动就显示出来。
		var lg := _ui.get_node_or_null("Root/Box/Panel/Log")
		if lg != null and lg is RichTextLabel:
			(lg as RichTextLabel).clear()
		var sb := _ui.get_node_or_null("Root/SugPanel/SugBox")
		if sb != null:
			for c in sb.get_children():
				c.free()
	elif label == "settings":
		# 设置界面的**外壳**（Panel/Bg/Scroll/Box）是要烘焙的；
		# Box 里的设置行是数据驱动的动态内容，不能进场景。
		var bx := _ui.get_node_or_null("Panel/Scroll/Box")
		if bx != null:
			for c in bx.get_children():
				c.free()
	elif label == "menus":
		# menus 的 _build() 只做 dim + root + PausePanel（固定骨架），
		# 主菜单和死亡界面是 _ready() 里另外建的**数据驱动**面板，不进场景。
		# 这里顺手把它们去掉，保证场景里只有固定骨架。
		var r := _ui.get_node_or_null("Root")
		if r != null:
			for c in r.get_children():
				if str(c.name) in ["MainPanel", "SubPanel", "DeathPanel"]:
					c.free()
		# 暂停面板默认不可见
		var pp := _ui.get_node_or_null("Root/PausePanel")
		if pp != null and pp is Control:
			(pp as Control).visible = false
	elif label == "hud":
		# HUD 里有两类是**运行时数据**，不能进场景：
		#   1. 消息框里的文本（push_msg 动态加的）
		#   2. 快捷栏格子里的物品名/数量（refresh_hotbar 填的）
		# 只清内容，格子本身（Cell1..Cell9）保留，骨架才是要烘焙的东西。
		var mb := _ui.get_node_or_null("MsgHolder/MsgBox")
		if mb != null:
			for c in mb.get_children():
				c.free()
		var hb := _ui.get_node_or_null("HotbarHolder/Hotbar")
		if hb != null:
			for cell in hb.get_children():
				for lab in cell.get_children():
					if lab is VBoxContainer:
						for l2 in lab.get_children():
							if l2 is Label:
								(l2 as Label).text = ""
		# 状态条的填充宽度是运行时按血量算的，复位到满
		var bar_root := _ui.get_node_or_null("Bars")
		if bar_root != null:
			for row in bar_root.get_children():
				var fg := row.get_node_or_null("BarBg/Bar")
				if fg != null and fg is ColorRect:
					(fg as ColorRect).anchor_right = 1.0
		# 调试标签和黑屏过渡不该是可见状态
		var dbg := _ui.get_node_or_null("DebugLbl")
		if dbg != null and dbg is Control:
			(dbg as Control).visible = false
	_set_owners(_ui, _ui)
	var ps := PackedScene.new()
	var err := ps.pack(_ui)
	if err != OK:
		print("  【", label, " 打包失败】err=", err)
		_ui.queue_free()
		_ui = null
		return
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err2 := ResourceSaver.save(ps, out_path)
	print("  ", label, " 保存 err=", err2, "  节点数=", _count_nodes(_ui))
	_ui.queue_free()
	_ui = null

## writer_ui 的节点命名（与 _bind_scene() 里的路径一一对应）
func _name_writer(root: Node) -> void:
	var dim := root.get_node_or_null("ColorRect")
	if dim != null:
		dim.name = "Dim"
	# Panel 是第二个子节点（第一个是 Dim）
	var kids := root.get_children()
	for c in kids:
		if c is PanelContainer:
			c.name = "Panel"
			for cc in c.get_children():
				if cc is VBoxContainer:
					cc.name = "VBox"
					var n := 0
					for ccc in cc.get_children():
						if ccc is Label:
							n += 1
							ccc.name = "Title" if n == 1 else "Hint"
						elif ccc is LineEdit:
							ccc.name = "LineEdit"
						elif ccc is TextEdit:
							ccc.name = "TextEdit"
						elif ccc is HBoxContainer:
							ccc.name = "Row"
							var b := 0
							for btn in ccc.get_children():
								if btn is Button:
									b += 1
									btn.name = "OkBtn" if b == 1 else "CancelBtn"

## 按"类型 + 出现顺序"给玩家节点起名
func _rename_player_tree(root: Node) -> void:
	for c in root.get_children():
		if c is CollisionShape3D:
			c.name = "BodyShape"
		elif c is Node3D and not (c is Camera3D) and not (c is Light3D):
			# 头节点（挂着相机的那个）
			var has_cam := false
			for cc in c.get_children():
				if cc is Camera3D:
					has_cam = true
			c.name = "Head" if has_cam else "HandAnchor"
		elif c is Camera3D:
			c.name = "Camera"
		elif c is SpotLight3D:
			c.name = "Flashlight"
		elif c is OmniLight3D:
			c.name = "HandLight"
		_rename_player_tree(c)
	# Camera 下面还有手电和手持物挂点
	var cam := root.get_node_or_null("Head/Camera")
	if cam != null:
		for c2 in cam.get_children():
			if c2 is SpotLight3D:
				c2.name = "Flashlight"
			elif c2 is Node3D and not (c2 is Light3D):
				c2.name = "ItemMount"

func _dump_names(n: Node, indent: String) -> void:
	print(indent, "- ", n.name, "  (", n.get_class(), ")")
	for c in n.get_children():
		_dump_names(c, indent + "  ")

## PackedScene.pack 只包含 **owner == root** 的节点，所以要先递归设 owner
func _set_owners(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_set_owners(c, root)

func _count_nodes(n: Node) -> int:
	var k := 1
	for c in n.get_children():
		k += _count_nodes(c)
	return k
