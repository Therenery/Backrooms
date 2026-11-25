extends RefCounted
## 互动道具工厂：每个互动物是 Area3D（层 8），脚本挂在 Area 上。
## 约定：实现 ilabel(player)->String 与 interact(player)。

class_name Props

# 外部模型库：用 preload 而不是全局类名（全局类名在某些运行方式下不注册）
const ModelsDB := preload("res://scripts/world/models.gd")

const FONT_PATH := "res://assets/fonts/NotoSansSC-Regular.otf"

## 下面这几个函数真正的实现在 Prop 内部类里（见 class Prop）。
## 原因：--script / shot 工具模式下 class_name 不注册，内部类里写 Props.xxx
## 会报 "Nonexistent function in base 'GDScript'"；内部类统一走 Prop.xxx，
## 编译期就能解析。外层保留同名转发，外部调用者（level_indoor 等）不受影响。
static var _font: Font = null
static func world_font() -> Font:
	_font = Prop._label_font()
	return _font

static func make_label3d(text: String, size_px := 32, col := Color(0.9, 0.9, 0.9)) -> Label3D:
	return Prop.make_label3d(text, size_px, col)

static func make_area(minb: Vector3, maxb: Vector3) -> Area3D:
	var a := Area3D.new()
	a.collision_layer = Geom.LAYER_INTERACT
	a.collision_mask = 0
	a.monitoring = false
	a.monitorable = true
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = maxb - minb
	cs.shape = b
	cs.position = (minb + maxb) * 0.5
	a.add_child(cs)
	return a

static func box_mesh(size: Vector3, mat: Material, center := Vector3.ZERO) -> MeshInstance3D:
	return Prop.box_mesh(size, mat, center)

static func glyph_text(rng: RandomNumberGenerator, n := 3) -> String:
	return Prop.glyph_text(rng, n)

## 通用可互动道具基类
class Prop extends Area3D:
	# 3D 文字与几何体的公共构造。实现在内部类里，外层 Props.xxx 转发过来，
	# 原因见文件顶部 world_font 上方的注释（--script 模式下 class_name 不注册）。
	static var _font: Font = null

	static func _label_font() -> Font:
		if _font == null:
			# 3D 文字统一用随包发布的字体。SystemFont 在不同机器上字形完全不同，
			# 导出到没装中文字体的机器上还会直接缺字（房号牌变成方块）。
			var ff: FontFile = null
			if ResourceLoader.exists(FONT_PATH):
				ff = load(FONT_PATH) as FontFile
			var names := PackedStringArray(["Microsoft YaHei", "PingFang SC",
				"Noto Sans CJK SC", "WenQuanYi Micro Hei", "DejaVu Sans"])
			if ff != null:
				# 系统字体只做兜底：墙上的几何符号（◈◎▣…）Noto 不一定全覆盖。
				var fb := SystemFont.new()
				fb.font_names = names
				var fv := FontVariation.new()
				fv.base_font = ff
				var fallbacks: Array[Font] = [fb]
				fv.fallbacks = fallbacks
				_font = fv
			else:
				var f := SystemFont.new()
				f.font_names = names
				_font = f
		return _font

	static func make_label3d(text: String, size_px := 32, col := Color(0.9, 0.9, 0.9)) -> Label3D:
		var l := Label3D.new()
		l.text = text
		l.font_size = size_px
		l.modulate = col
		l.font = _label_font()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = false
		l.outline_size = 4
		l.outline_modulate = Color(0, 0, 0, 0.7)
		return l

	static func box_mesh(size: Vector3, mat: Material, center := Vector3.ZERO) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = center
		if mat:
			mi.material_override = mat
		return mi

	static func glyph_text(rng: RandomNumberGenerator, n := 3) -> String:
		var chars := "◈◎▣▤▥▧▨▩▦◉◇◆□■△▲▽▼"
		var out := ""
		for i in range(n):
			out += chars[rng.randi() % chars.length()]
		return out

	var label_key := ""
	var label_args: Array = []
	var enabled := true
	# 语言表节点。不直接写全局名 L：内部类里引用 autoload 全局名
	# 在某些运行方式（--script 工具、shot 工具）下编译不过，
	# 走场景树取节点与基类 ilabel 的取法保持一致。
	func lang_node() -> Node:
		return au("L")
	# 任意 autoload 的取法，同上：不走全局名，走场景树。
	func au(n: String) -> Node:
		var ml := Engine.get_main_loop() as SceneTree
		return ml.root.get_node_or_null(n) if (ml and ml.root) else null
	func ilabel(_p) -> String:
		if not enabled:
			return ""
		var l_node := lang_node()
		if l_node == null:
			return label_key
		if label_args.is_empty():
			return l_node.t(label_key)
		return l_node.tf(label_key, label_args)
	func interact(_p) -> void:
		pass

## 出口门：style metal/wood/staff/house/glyph；target 层级 id 或 "HUB"
class ExitDoor extends Prop:
	var target := ""
	var style := "metal"
	var locked_key := ""       # 要求层级钥匙（meta 里带 level）
	var glyphs := ""
	var frame_mat: Material
	var leaf_mat: Material
	func build(rng: RandomNumberGenerator) -> void:
		label_key = "interact_door"
		if style == "glyph":
			glyphs = Prop.glyph_text(rng, 3)
		var w := 1.3; var h := 2.2; var d := 0.16
		var fm := frame_mat if frame_mat else Geom.pbr_texture("concrete_slab_wall_02", 1.0,
			Color(0.44, 0.42, 0.39), {"normal_scale": 0.40, "roughness": 0.70, "metallic": 0.0})
		var lm := leaf_mat
		if lm == null:
			var c := Color(0.45, 0.47, 0.5)
			match style:
				"metal": c = Color(0.42, 0.45, 0.50)
				"wood": c = Color(0.32, 0.20, 0.12)
				"staff": c = Color(0.35, 0.42, 0.35)
				"house": c = Color(0.50, 0.22, 0.30)
				"glyph": c = Color(0.28, 0.26, 0.24)
				"stall": c = Color(0.85, 0.55, 0.60)
				"iron": c = Color(0.25, 0.12, 0.08)
				"cave": c = Color(0.35, 0.32, 0.30)
				"train": c = Color(0.75, 0.35, 0.25)
				"glass": c = Color(0.6, 0.8, 0.85)
				"gate": c = Color(0.55, 0.6, 0.7)
				"poolslide": c = Color(0.4, 0.7, 0.9)
				"library": c = Color(0.5, 0.38, 0.22)
				"wish": c = Color(0.9, 0.75, 0.95)
			# 门扇是玩家视线正前方的整块面：纯色材质在近距离就是一块塑料板。
			# 木门走木纹，金属/铁门走镀锌钢，其余刷漆门走米白墙漆的细颗粒。
			if style == "glass":
				lm = Geom.plain_material("doorleaf:" + style, c, 0.85)
			elif style in ["wood", "house", "library", "cave"]:
				lm = Geom.pbr_texture("wood", 1.2, c,
					{"normal_scale": 0.55, "roughness": 0.84, "metallic": 0.0})
			elif style in ["metal", "iron", "gate", "staff", "glyph", "train"]:
				lm = Geom.pbr_texture("metal", 1.1, c,
					{"normal_scale": 0.5, "roughness": 0.60, "metallic": 0.45})
			else:
				lm = Geom.pbr_texture("beige_wall_001", 1.0, c,
					{"normal_scale": 0.35, "roughness": 0.80, "metallic": 0.0})
		if style == "stall":
			var st2 := Prop.make_label3d("WC", 26, Color(0.9, 0.9, 0.9))
			st2.position = Vector3(0, 2.45, 0.12)
			add_child(st2)
		var jb := Geom.Builder.new()
		jb.box(Vector3(-w/2 - 0.12, 0, -d), Vector3(-w/2, h + 0.12, d))
		jb.box(Vector3(w/2, 0, -d), Vector3(w/2 + 0.12, h + 0.12, d))
		jb.box(Vector3(-w/2 - 0.12, h, -d), Vector3(w/2 + 0.12, h + 0.12, d))
		var jm := jb.build(fm)
		add_child(jm)
		var leaf := Prop.box_mesh(Vector3(w, h, d * 0.6), lm, Vector3(0, h/2, 0))
		add_child(leaf)
		var body := Geom.box_body(Vector3(w + 0.3, h + 0.2, d * 2.0))
		body.position = Vector3(0, h/2, 0)
		add_child(body)
		if glyphs != "":
			var g := Prop.make_label3d(glyphs, 48, Color(0.85, 0.75, 0.5))
			g.position = Vector3(0, h + 0.45, 0)
			add_child(g)
		if style == "staff":
			var st := Prop.make_label3d("STAFF ONLY", 22, Color(0.8, 0.3, 0.25))
			st.position = Vector3(0, h * 0.62, -d * 0.5 - 0.02)
			add_child(st)
		# 直接把碰撞给本 Area3D
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(w + 0.6, h, 1.4)
		cs.shape = b
		cs.position = Vector3(0, h/2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
		collision_mask = 0
		monitorable = true
	func ilabel(_p) -> String:
		var ln := lang_node()
		if locked_key != "":
			return ln.t("interact_door") + " · " + ln.t("interact_door_locked")
		var t2: String = ln.t("interact_door")
		if target != "" and au("Levels").get_def(target).size() > 0:
			t2 += " → " + au("Levels").title_of(target)
		return t2
	func interact(p) -> void:
		if locked_key != "":
			var idx: int = p.find_item_meta("level_key", "level", locked_key)
			if idx < 0:
				au("Audio").play_ui("error")
				au("Game").msg(lang_node().t("interact_door_locked"), Color(1, 0.7, 0.5))
				return
			if str(p.flat_item(idx).get("meta", {}).get("level", "")) != locked_key:
				au("Audio").play_ui("error")
				au("Game").msg(lang_node().t("interact_door_wrongkey"), Color(1, 0.7, 0.5))
				return
			p.take_at(idx, 1)
		au("Audio").play_world("door/open_" + str(randi_range(1, 2)), global_position)
		get_tree().call_group("game", "request_travel", target, "door")

## 楼梯 / 电梯 / 洞 / 锅炉 / 水门的通用通道
class Passage extends Prop:
	var kind := "stairs"   # stairs elevator hole boiler water gate tower
	var target := ""
	var going_down := false
	var tint := Color(0, 0, 0)
	func build_simple(w := 1.6, h := 2.2, col := Color(0.3, 0.32, 0.35)) -> void:
		var m := Geom.plain_material("passage:" + kind, col, 0.85)
		match kind:
			"stairs":
				label_key = "interact_stairs_down" if going_down else "interact_stairs"
				var jb := Geom.Builder.new()
				for i in range(6):
					var yy := 0.16 * i if not going_down else -0.16 * i
					jb.box(Vector3(-w/2, yy, -1.2 + 0.28 * i), Vector3(w/2, yy + 0.10, -0.92 + 0.28 * i))
				add_child(jb.build(m))
				var glow := OmniLight3D.new()
				glow.light_color = Color(0.55, 0.6, 0.7)
				glow.light_energy = 0.7
				glow.omni_range = 4.0
				glow.position = Vector3(0, h * 0.7, -0.5)
				add_child(glow)
			"elevator":
				label_key = "interact_elevator"
				var cab := Prop.box_mesh(Vector3(w, h, 0.1), m, Vector3(0, h/2, 0))
				add_child(cab)
				var seam := Prop.box_mesh(Vector3(0.04, h, 0.12), Geom.plain_material("elevseam", Color(0.12, 0.12, 0.13)), Vector3(0, h/2, -0.01))
				add_child(seam)
				var pan := Prop.box_mesh(Vector3(0.25, 0.4, 0.06), Geom.plain_material("elevpan", Color(0.6, 0.65, 0.7), 0.4, 0.6), Vector3(w/2 + 0.28, 1.2, 0))
				add_child(pan)
			"hole":
				label_key = "interact_hole"
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.5
				tm.outer_radius = 0.75
				ring.mesh = tm
				ring.rotation_degrees.x = 90
				ring.position.y = 0.05
				ring.material_override = Geom.plain_material("holering", Color(0.05, 0.04, 0.03), 1.0)
				add_child(ring)
				var dark := MeshInstance3D.new()
				var cm2 := CylinderMesh.new()
				cm2.top_radius = 0.5; cm2.bottom_radius = 0.5; cm2.height = 0.06
				dark.mesh = cm2
				dark.position.y = 0.03
				dark.material_override = Geom.plain_material("holedark", Color(0, 0, 0), 1.0)
				add_child(dark)
			"boiler":
				label_key = "interact_boiler"
				add_child(Prop.box_mesh(Vector3(1.2, 2.0, 0.9), m, Vector3(0, 1.0, 0)))
				var pipe := Prop.box_mesh(Vector3(0.2, 2.6, 0.2), Geom.plain_material("boilerpipe", Color(0.35, 0.3, 0.25), 0.6), Vector3(0.8, 1.3, 0))
				add_child(pipe)
			"water":
				label_key = "interact_dive"
				add_child(Prop.box_mesh(Vector3(w, 0.1, 1.2), Geom.plain_material("waterexit", Color(0.1, 0.25, 0.3), 0.3), Vector3(0, 0.05, 0)))
			"gate":
				label_key = "interact_gate"
				var jb2 := Geom.Builder.new()
				jb2.box(Vector3(-w/2, 0, -0.2), Vector3(-w/2 + 0.15, h, 0.2))
				jb2.box(Vector3(w/2 - 0.15, 0, -0.2), Vector3(w/2, h, 0.2))
				jb2.box(Vector3(-w/2, h - 0.15, -0.2), Vector3(w/2, h, 0.2))
				add_child(jb2.build(m))
			"tower":
				label_key = "interact_tower"
				var ct := Prop.box_mesh(Vector3(1.6, 2.6, 1.6), Geom.plain_material("watertower94", Color(0.55, 0.4, 0.3), 0.8), Vector3(0, 3.4, 0))
				add_child(ct)
				var jb3 := Geom.Builder.new()
				for leg in [Vector3(-0.7, 0, -0.7), Vector3(0.7, 0, -0.7), Vector3(-0.7, 0, 0.7), Vector3(0.7, 0, 0.7)]:
					jb3.box(leg - Vector3(0.08, 0, 0.08), leg + Vector3(0.08, 2.2, 0.08))
				add_child(jb3.build(Geom.plain_material("towerlegs", Color(0.3, 0.25, 0.22), 0.9)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(max(w, 1.6), max(h, 2.2), 2.2)
		cs.shape = b
		cs.position = Vector3(0, h/2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
		monitorable = true
		monitoring = false
	func ilabel(_p) -> String:
		var t2: String = lang_node().t(label_key)
		if target != "" and au("Levels").get_def(target).size() > 0:
			t2 += " → " + au("Levels").title_of(target)
		return t2
	func interact(_p) -> void:
		if target == "":
			# 无目标的通道道具（如 94 的水塔）：给补给
			if _p:
				_p.give("almond", 2)
				au("Game").msg(au("Items").display_name("almond") + " +2", Color(0.8, 1, 0.8))
			return
		get_tree().call_group("game", "request_travel", target, kind)

## 售货机（Level 4）：出货杏仁水，有冷却
class Vending extends Prop:
	var cooldown := 0.0
	func build(col := Color(0.20, 0.22, 0.25)) -> void:
		label_key = "interact_vending"
		add_child(Prop.box_mesh(Vector3(1.0, 2.0, 0.7), Geom.plain_material("vending", col, 0.6), Vector3(0, 1.0, 0)))
		var face := Prop.box_mesh(Vector3(0.85, 1.3, 0.05), Geom.plain_material("vendingface", Color(0.25, 0.28, 0.32), 0.3, 0.5), Vector3(0, 1.25, -0.36))
		add_child(face)
		var glow := OmniLight3D.new()
		glow.light_color = Color(0.7, 0.75, 0.82)
		glow.light_energy = 0.45
		glow.omni_range = 3.0
		glow.position = Vector3(0, 1.4, -0.8)
		add_child(glow)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.2, 2.2, 1.0)
		cs.shape = b
		cs.position = Vector3(0, 1.1, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func _process(delta: float) -> void:
		cooldown = maxf(0.0, cooldown - delta)
	func ilabel(_p) -> String:
		if cooldown > 0.0:
			return lang_node().t("interact_vending") + " (" + str(int(cooldown)) + "s)"
		return lang_node().t("interact_vending")
	func interact(p) -> void:
		if cooldown > 0.0:
			return
		cooldown = 90.0
		p.give("almond", 1)

## 货架（Level 11 商店）：无人注视时补满
class Shelf extends Prop:
	var stocked := true
	var restock := 0.0
	func build() -> void:
		label_key = "interact_shelf"
		var jb := Geom.Builder.new()
		var m := Geom.plain_material("shelfwood", Color(0.4, 0.33, 0.25), 0.9)
		jb.box(Vector3(-1.0, 0, -0.3), Vector3(1.0, 0.08, 0.3))
		jb.box(Vector3(-1.0, 0.6, -0.3), Vector3(1.0, 0.68, 0.3))
		jb.box(Vector3(-1.0, 1.2, -0.3), Vector3(1.0, 1.28, 0.3))
		jb.box(Vector3(-1.0, 1.8, -0.3), Vector3(1.0, 1.88, 0.3))
		add_child(jb.build(m))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(2.2, 2.0, 0.9)
		cs.shape = b
		cs.position = Vector3(0, 1.0, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func _process(delta: float) -> void:
		if not stocked:
			restock -= delta
			if restock <= 0.0:
				# 没人看的时候补满（wiki: 物资在无人注视时流动）
				var p = get_tree().get_first_node_in_group("player")
				var seen := false
				if p:
					var to: Vector3 = global_position - p.global_position
					if to.length() < 14.0 and -p.get_camera_forward().normalized().dot(to.normalized()) > 0.3:
						seen = true
				if not seen:
					stocked = true
					au("Game").msg(lang_node().t("shelf_restocked"), Color(0.7, 0.9, 1.0))
	func interact(p) -> void:
		if not stocked:
			return
		stocked = false
		restock = 25.0
		var pool := ["almond", "almond", "ration", "bandage", "glowstick", "tablet", "phone", "cashew"]
		p.give(pool[randi() % pool.size()], 1)

## 合成台
class CraftingTable extends Prop:
	var placed := false
	func build() -> void:
		label_key = "interact_craft"
		add_child(Prop.box_mesh(Vector3(0.9, 0.75, 0.9), Geom.plain_material("crafttab", Color(0.5, 0.38, 0.22), 0.9), Vector3(0, 0.375, 0)))
		add_child(Prop.box_mesh(Vector3(0.96, 0.08, 0.96), Geom.plain_material("crafttop", Color(0.65, 0.5, 0.3), 0.8), Vector3(0, 0.79, 0)))
		var body := Geom.box_body(Vector3(0.95, 0.85, 0.95))
		body.position = Vector3(0, 0.42, 0)
		add_child(body)
		# 这里原来还有一段 CollisionShape3D —— 既没设 shape 也没 add_child，
		# 是个死代码（碰撞已经由上面的 Geom.box_body 提供了）。已删除。
		collision_layer = Geom.LAYER_INTERACT
	func interact(_p) -> void:
		get_tree().call_group("ui", "open_crafting", true)

## 台式电脑 / 终端（只命令行）
class Computer extends Prop:
	var os_name := "reactos"   # reactos / free95 / haiku / kolibri / classic / freedos
	func build() -> void:
		label_key = "interact_terminal" if os_name == "freedos" else "interact_computer"
		var desk := Geom.plain_material("pcdesk", Color(0.45, 0.4, 0.35), 0.9)
		add_child(Prop.box_mesh(Vector3(1.2, 0.08, 0.7), desk, Vector3(0, 0.72, 0)))
		var jb := Geom.Builder.new()
		for leg in [Vector3(-0.55, 0, -0.3), Vector3(0.55, 0, -0.3), Vector3(-0.55, 0, 0.3), Vector3(0.55, 0, 0.3)]:
			jb.box(leg - Vector3(0.04, 0, 0.04), leg + Vector3(0.04, 0.72, 0.04))
		add_child(jb.build(desk))
		var crt := Prop.box_mesh(Vector3(0.55, 0.45, 0.5), Geom.plain_material("crt", Color(0.75, 0.72, 0.65), 0.95), Vector3(0, 1.06, 0.05))
		add_child(crt)
		var scr := Prop.box_mesh(Vector3(0.45, 0.34, 0.02), Geom.plain_material("crtscr", Color(0.2, 0.9, 0.3), 0.3, 0.8), Vector3(0, 1.06, -0.20))
		add_child(scr)
		add_child(Prop.box_mesh(Vector3(0.45, 0.03, 0.22), desk, Vector3(0, 0.78, -0.25)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.5, 1.6, 1.3)
		cs.shape = b
		cs.position = Vector3(0, 0.8, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(_p) -> void:
		get_tree().call_group("ui", "open_computer", os_name, "desktop")

## 床（基地）：休息设重生点
class Bed extends Prop:
	func build() -> void:
		label_key = "interact_bed"
		var m := Geom.plain_material("bedframe", Color(0.35, 0.3, 0.3), 0.9)
		add_child(Prop.box_mesh(Vector3(0.9, 0.3, 2.0), m, Vector3(0, 0.25, 0)))
		add_child(Prop.box_mesh(Vector3(0.85, 0.18, 1.9), Geom.plain_material("mattress", Color(0.8, 0.78, 0.7), 1.0), Vector3(0, 0.5, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.3, 1.0, 2.4)
		cs.shape = b
		cs.position = Vector3(0, 0.5, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		au("Game").spawn_point = global_position + Vector3(0, 0.6, 0)
		au("Game").spawn_level = au("Game").level_id
		au("Game").add_stat("hp", 25)
		au("Game").add_stat("sanity", 10)
		au("Game").add_stat("stamina", 100)
		au("Game").msg(lang_node().t("spawn_set"), Color(0.7, 1.0, 0.8))
		if p:
			p.close_all_ui()

## 窗（Entity 2）：贴近流失理智，低概率惊扰
class WindowEntity extends Prop:
	var scare_cd := 0.0
	func build(w := 1.2, h := 1.4) -> void:
		label_key = "interact_window"
		add_child(Prop.box_mesh(Vector3(w + 0.2, h + 0.2, 0.1), Geom.plain_material("winframe", Color(0.2, 0.18, 0.16), 0.9), Vector3(0, 0, 0)))
		var view_col := Color(0.75, 0.7, 0.55) if randf() < 0.5 else Color(0.1, 0.12, 0.2)
		var view := Prop.box_mesh(Vector3(w, h, 0.04), Geom.plain_material("winview" + str(randi()), view_col, 0.4, 0.5), Vector3(0, 0, 0.04))
		add_child(view)
		var body := Geom.box_body(Vector3(w + 0.3, h + 0.3, 0.3))
		add_child(body)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(w + 0.6, h + 0.8, 1.6)
		cs.shape = b
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func _process(delta: float) -> void:
		scare_cd = maxf(0.0, scare_cd - delta)
		var p = get_tree().get_first_node_in_group("player")
		if p and p.global_position.distance_to(global_position) < 2.2:
			au("Game").add_stat("sanity", -2.5 * delta * au("Game").diff_scale_sanity())
	func interact(_p) -> void:
		if scare_cd > 0.0:
			return
		scare_cd = 20.0
		au("Game").msg(lang_node().t("windows_whisper"), Color(0.8, 0.8, 1.0))
		au("Game").add_stat("sanity", -8.0 * au("Game").diff_scale_sanity())
		if randf() < 0.18:
			au("Game").add_stat("hp", -6.0 * au("Game").diff_scale_dmg())
			au("Game").msg("!", Color(1, 0.4, 0.4))

## 轻量场景陈设：可查看、可翻找，外观优先用模型库里的真模型。
## L0 的办公桌椅、饮水机、纸箱、灭火器等都走这一条，避免每个小物件
## 都单独写一个内部类。loot 非空时只能翻一次；拿到的物品由 HUD 拾取提示反馈。
## 抽屉把手：柜子里每个抽屉一个独立可交互体，瞄哪个开哪个。
## 直接挂在抽屉网格下面，抽屉被拉出时它跟着走，高亮框也按抽屉整体算。
class DrawerHandle extends StaticBody3D:
	var fix: Node = null
	var idx := 0

	func interact(p) -> void:
		if fix != null and is_instance_valid(fix):
			fix.call("interact_drawer", idx, p)

	func ilabel(p) -> String:
		if fix != null and is_instance_valid(fix):
			return str(fix.call("drawer_label", idx, p))
		return ""

	func hl_aabb() -> AABB:
		if fix != null and is_instance_valid(fix):
			return fix.call("drawer_aabb", idx)
		return AABB()

## 箱盖把手：掀盖式箱子的交互体，挂在盖子下面，跟着盖子转。
class LidHandle extends StaticBody3D:
	var fix: Node = null

	func interact(p) -> void:
		if fix != null and is_instance_valid(fix):
			fix.call("interact_lid", p)

	func ilabel(p) -> String:
		if fix != null and is_instance_valid(fix):
			return str(fix.call("lid_label", p))
		return ""

	func hl_aabb() -> AABB:
		if fix != null and is_instance_valid(fix):
			return fix.call("lid_aabb")
		return AABB()

class Fixture extends Prop:
	## 搜刮成功后把固定件自己的 uid 报出去，分块层据此把「已搜过」写进存档；
	## 只对 once 的容器发，非 once 的可以反复翻，不该被记住。
	signal searched(uid: int)
	## 柜内物品变动（放进去 / 取出来）。分块层据此把隔板上的东西写进存档，
	## 走出卸载半径再回来时柜子还是满的。
	signal stored_changed(uid: int, items: Array)
	var model := ""
	var shape := "box"
	var box := Vector3(0.8, 0.9, 0.8)
	var loot: Array = []
	var loot_n := 1
	var once := false
	var used := false
	var remove_on_take := false
	var collide := false
	## 可躲藏的柜子：玩家按 F 钻进去，实体在此期间感知不到他。
	## 只有一人多高、内部有空间的储物柜/衣柜配这个标记。
	var can_hide := false
	## 柜内隔板的高度（柜子局部坐标，脚底 = 0）。非空表示这个柜子能把
	## 物品真的摆进去：每块板上排 shelf_slots 个位置，物品是场上的
	## Pickup 实体，不是数据格子。空数组 = 普通家具，放不了东西。
	var shelves: Array = []
	## 每层隔板能放几件。
	var shelf_slots := 3
	## 格位横向间距与进深位置（柜子局部坐标）。开放货架比柜内格位宽得多，
	## 各模型按自己的宽度覆盖。
	var shelf_x_step := 0.145
	var shelf_z := 0.03
	## 开放式货架：模型本身就是敞开的层板架，没有门也没有盖子。	## 东西直接摆在模型自己的层板上，看得见、右键就拿，不用按一下开柜。
	## 此时 shelves 里存的是层板顶面高度（局部坐标），只用来摆物品和建碰撞。
	var open_shelf := false
	## 床：交互不是翻找，而是睡觉。理智够高才睡得着，低理智只会干躺。
	var sleep_bed := false
	## 抽屉柜：模型里的抽屉是独立网格，能一个一个拉出来，东西真的躺在
	## 抽屉里（实体 Pickup），不是点一下把战利品直接塞进背包。
	## 打开后按网格名里的 "_drawer_" 自动收集，从上到下编号。
	var drawers_enabled := false
	## 每个抽屉能放几件。
	var drawer_slots := 3
	## 一个柜子总共最多抽几件东西。抽屉多不等于战利品多。
	var drawer_loot_max := 3
	## 运行时抽屉表：[{mesh, base, open, items, picks, tween}]，下标 0 是最上层。
	var drawers: Array = []
	## 抽屉拉出的距离（米）。
	const DRAWER_OUT := 0.32
	## 是否已经抽过东西。抽过或读档灌过之后不再重抽。
	var _drawers_filled := false
	## 台面摆放：桌子这类平面家具，东西直接摆在台面上，看得见、伸手就拿。
	## 打开后不再有"翻找"这一步，台面上没有东西就是没有。
	var surface_loot := false
	## 台面高度（柜子局部坐标）。0 = 按模型包围盒顶面自动算。
	var surface_y := 0.0
	## 台面上的东西，空位留 null，下标即格位。
	var surface_items: Array = []
	var _surface_picks: Array = []
	## 开盖：箱子这类模型的盖子是一个独立网格，能掀开，东西在箱子里。
	var lid_enabled := false
	var _lid_mesh: MeshInstance3D = null
	var _lid_pivot: Node3D = null
	var lid_open := false
	var _lid_items: Array = []
	var _lid_picks: Array = []
	var _lid_filled := false
	## 箱体包围盒（柜子局部坐标），高亮框与内部落点都用它。
	var _shell_aabb := AABB()
	## 已放进柜子的东西：[{id, n}]，下标就是隔板格位编号。
	## 空位留 null，不压缩数组——拿走中间一件时，别的物品不该跳到
	## 另一层隔板上。读档时由分块流式器灌回来，再按格位重建 Pickup。
	var shelf_items: Array = []
	## true 时额外生成一个 WORLD 层碰撞盒。分块层的车辆用它挡住玩家，
	## 小型固定件只保留 INTERACT 层，避免走廊里到处是隐形墙。
	var solid := false
	var color := Color(0.5, 0.5, 0.5)
	var sound := ""
	## 交互成功后额外弹一条 HUD 提示（L10 的土堆/麦捆这类没有战利品的物件）。
	var msg_key := ""
	## 读完一句话就结束的告示类固定件（广告柱、广告牌、施工围栏、纪念墙）。
	## 有文案时，interact 会在 HUD 上打一条本地化文本，不消耗、不产物资。
	var message_key := ""
	# 同尺寸碰撞盒共享资源。海面上每块都要建几件，BoxShape3D 的分配不值得重复。
	static var _box_cache := {}
	# 纯程序化固定件的视觉子树缓存。几何与 ArrayMesh 只建一次，之后每块
	# 只新建 MeshInstance 并指向同一份 Mesh 资源，画面完全一致。
	static var _visual_cache := {}
	const _CACHED_SHAPES := ["sheaf", "soilmound", "haybale", "scarecrow",
		"pump", "trough", "woodpile", "gate"]

	func build() -> void:
		var cacheable := model == "" and shape in _CACHED_SHAPES
		var vkey := "%s|%s|%s" % [shape, color.to_html(false), str(box)]
		var vis = _visual_cache.get(vkey) if cacheable else null
		if vis != null:
			for item in vis:
				var mi := MeshInstance3D.new()
				mi.mesh = item[0]
				mi.position = item[1]
				mi.material_override = item[2]
				add_child(mi)
			_finish_build()
			return
		var attached := false
		if model != "" and ModelsDB.has(model):
			# 抽屉柜不整块封死：整块 WORLD 盒会挡在抽屉前面，射线打不到把手。
			# 箱盖柜同理：实心盒会把里面的东西顶出来。
			# 改成自己建往里缩的柜身 / 空心箱壁（见 _build_drawers、_build_model_shell）。
			var r: Dictionary = ModelsDB.spawn_grounded(model,
				collide and not drawers_enabled and not lid_enabled and not open_shelf)
			if r.get("node") != null:
				add_child(r["node"])
				attached = true
		if not attached:
			if shape == "bucket":
				var body := MeshInstance3D.new()
				var cyl := CylinderMesh.new()
				cyl.top_radius = 0.23
				cyl.bottom_radius = 0.18
				cyl.height = 0.36
				body.mesh = cyl
				body.material_override = Geom.plain_material("l0fix_bucket", color, 0.62)
				body.position.y = 0.18
				add_child(body)
				add_child(Prop.box_mesh(Vector3(0.035, 0.85, 0.035),
					Geom.plain_material("l0fix_mop", Color(0.52, 0.42, 0.28), 0.9),
					Vector3(0.16, 0.62, 0.02)))
			elif shape == "mailbox" or shape == "gate" or shape == "tap" \
					or shape == "bin" or shape == "breaker" or shape == "car" \
					or shape == "ad_pillar" or shape == "billboard" \
					or shape == "barrier" or shape == "shelf" or shape == "memorial":
				# 同一形状的盒子集合完全一样。网格只烘一次，所有实例共享同一份
				# ArrayMesh；材质本来就按 "l9fix_<shape>" 缓存，观感不变。
				# 实测 L11 每块的固定件几何从 0.53ms 降到 0.05ms。
				var mk := shape + "|" + color.to_html(false)
				var mesh: ArrayMesh = _shape_meshes.get(mk)
				if mesh == null:
					mesh = _bake_shape(shape)
					_shape_meshes[mk] = mesh
				var smi := MeshInstance3D.new()
				smi.mesh = mesh
				add_child(smi)
			elif shape == "sheaf" or shape == "soilmound" or shape == "haybale" \
					or shape == "scarecrow" or shape == "pump" or shape == "trough" \
					or shape == "woodpile":
				var fb := Geom.Builder.new()
				fb.want_tangents = false
				fb.want_uv = false
				if shape == "sheaf":
					# 一捆割下来的麦秆：六束竖秆 + 中间一道草绳。
					for k in range(6):
						var ang := TAU * float(k) / 6.0
						var ox := cos(ang) * 0.11
						var oz := sin(ang) * 0.11
						fb.box_rot(Vector3(ox, 0.44, oz), Vector3(0.075, 0.90, 0.075), ang)
					fb.box(Vector3(-0.20, 0.36, -0.20), Vector3(0.20, 0.44, 0.20))
					for k in range(5):
						var a2 := TAU * float(k) / 5.0
						fb.box(Vector3(cos(a2) * 0.12 - 0.025, 0.82, sin(a2) * 0.12 - 0.025),
							Vector3(cos(a2) * 0.12 + 0.025, 0.98, sin(a2) * 0.12 + 0.025))
				elif shape == "soilmound":
					# 松土堆：三层收分的土台，边上留一把翻土的痕迹。
					fb.box(Vector3(-0.62, 0.0, -0.55), Vector3(0.62, 0.14, 0.55))
					fb.box(Vector3(-0.44, 0.10, -0.40), Vector3(0.44, 0.26, 0.40))
					fb.box(Vector3(-0.26, 0.22, -0.24), Vector3(0.26, 0.36, 0.24))
					fb.box_rot(Vector3(0.34, 0.04, 0.18), Vector3(0.55, 0.05, 0.09), 0.62)
				elif shape == "haybale":
					# 方草捆：捆身 + 四道压绳。
					fb.box(Vector3(-0.58, 0.0, -0.42), Vector3(0.58, 0.84, 0.42))
					for k in range(4):
						var bx := -0.42 + float(k) * 0.28
						fb.box(Vector3(bx - 0.025, -0.01, -0.44), Vector3(bx + 0.025, 0.85, 0.44))
					fb.box(Vector3(-0.60, 0.80, -0.44), Vector3(0.60, 0.86, 0.44))
				elif shape == "scarecrow":
					# 十字木架 + 旧外套 + 草帽。
					fb.box(Vector3(-0.055, 0.0, -0.055), Vector3(0.055, 2.18, 0.055))
					fb.box(Vector3(-0.82, 1.52, -0.045), Vector3(0.82, 1.61, 0.045))
					fb.box(Vector3(-0.28, 1.08, -0.16), Vector3(0.28, 1.78, 0.16))
					fb.box(Vector3(-0.30, 1.78, -0.13), Vector3(0.30, 1.82, 0.13))
					fb.box(Vector3(-0.13, 1.82, -0.13), Vector3(0.13, 2.08, 0.13))
					fb.box(Vector3(-0.34, 2.08, -0.34), Vector3(0.34, 2.14, 0.34))
					fb.box(Vector3(-0.20, 2.14, -0.20), Vector3(0.20, 2.26, 0.20))
					for sx in [-0.80, 0.64]:
						fb.box(Vector3(sx, 1.42, -0.05), Vector3(sx + 0.16, 1.70, 0.05))
				elif shape == "pump":
					# 手压水泵：石座 + 泵体 + 出水管 + 压杆。
					fb.box(Vector3(-0.34, 0.0, -0.30), Vector3(0.34, 0.18, 0.30))
					fb.box(Vector3(-0.10, 0.18, -0.10), Vector3(0.10, 1.12, 0.10))
					fb.box(Vector3(0.10, 0.62, -0.055), Vector3(0.42, 0.76, 0.055))
					fb.box_rot(Vector3(0.10, 0.98, 0.0), Vector3(0.58, 0.06, 0.06), 0.38)
					fb.box(Vector3(-0.12, 1.10, -0.12), Vector3(0.12, 1.22, 0.12))
				elif shape == "trough":
					# 水槽：四面槽壁 + 槽底。水面单独一层。
					fb.box(Vector3(-0.82, 0.0, -0.36), Vector3(0.82, 0.10, 0.36))
					fb.box(Vector3(-0.82, 0.10, -0.36), Vector3(-0.70, 0.52, 0.36))
					fb.box(Vector3(0.70, 0.10, -0.36), Vector3(0.82, 0.52, 0.36))
					fb.box(Vector3(-0.70, 0.10, -0.36), Vector3(0.70, 0.52, -0.24))
					fb.box(Vector3(-0.70, 0.10, 0.24), Vector3(0.70, 0.52, 0.36))
				else:
					# 柴堆：两层交错的原木。
					for row in range(3):
						for k in range(4):
							var zz := -0.30 + float(k) * 0.20
							fb.box_rot(Vector3(-0.44 + float(row) * 0.02, 0.09 + float(row) * 0.17, zz),
								Vector3(0.92, 0.16, 0.16), 0.02 * float(row))
					for k in range(2):
						fb.box(Vector3(-0.46, 0.0, -0.40 + float(k) * 0.74), Vector3(0.46, 0.04, 0.12))
				_merged_boxes(fb, shape, color, 0.92)
				if shape == "trough":
					add_child(Prop.box_mesh(Vector3(1.34, 0.02, 0.44),
						Geom.plain_material("l10_trough_water", Color(0.32, 0.42, 0.40), 0.08),
						Vector3(0.0, 0.40, 0.0)))
			elif shape == "debris":
				_build_debris()
			elif shape == "buoy":
				_build_buoy()
			elif shape == "cable":
				_build_cable()
			elif shape == "hatch":
				_build_hatch()
			elif shape == "bones":
				_build_bones()
			elif shape == "vent":
				_build_vent()
			else:
				add_child(Prop.box_mesh(box, Geom.plain_material("l0fix_" + model, color, 0.9),
					Vector3(0, box.y * 0.5, 0)))
		if cacheable:
			_visual_cache[vkey] = _snapshot_visual()
		_finish_build()

	## 把视觉子树（直接 MeshInstance 子节点）压成 [mesh, position, material]。
	## 只缓存纯程序化、每件都一模一样的形状；带模型或随机细节的不进这里。
	func _snapshot_visual() -> Array:
		var out: Array = []
		for c in get_children():
			if c is MeshInstance3D:
				var mi: MeshInstance3D = c
				out.append([mi.mesh, mi.position, mi.material_override])
		return out

	func _finish_build() -> void:
		collision_layer = Geom.LAYER_INTERACT
		collision_mask = 0
		monitoring = false
		monitorable = true
		if drawers_enabled:
			_build_drawers()
		if lid_enabled:
			_build_lid()
		if surface_loot:
			_build_surface_loot()
		if open_shelf:
			_build_open_shelf()
		# 抽屉、箱盖、台面各有自己的交互体。整柜再罩一个大盒子的话，
		# 盒子比它们更靠外，射线永远先打中柜子，具体那一格就选不中了。
		# 开放货架同理：整块盒子会挡在层板前面，里面的东西点不到。
		if drawers.is_empty() and _lid_mesh == null and surface_items.is_empty() \
				and not open_shelf:
			var cs := CollisionShape3D.new()
			cs.shape = _box_shared(box + Vector3(0.18, 0.12, 0.18))
			cs.position = Vector3(0, box.y * 0.5, 0)
			add_child(cs)
		if not shelves.is_empty() and not open_shelf:
			_build_shelves()
		if solid:
			var sb := StaticBody3D.new()
			sb.collision_layer = Geom.LAYER_WORLD
			sb.collision_mask = 0
			var scs := CollisionShape3D.new()
			var sbox := BoxShape3D.new()
			sbox.size = box
			scs.shape = sbox
			scs.position = Vector3(0, box.y * 0.5, 0)
			sb.add_child(scs)
			add_child(sb)

	# 形状名 -> 烘好的 ArrayMesh。纯色盒子集合与颜色一一对应，颜色变了就换一份。
	static var _shape_meshes := {}

	# ---------------- 柜内隔板：物品真的摆在上面 ----------------
	#
	# 不做容器界面。柜子里有几块板，板上排几个位置，放进去的东西就是
	# 场上的 Pickup 实体（跟地上捡的是同一个脚本），玩家能看见、能拿走。
	# 隔板自带 WORLD 碰撞，Pickup 自己的落位射线会稳稳压在板面上。

	## 柜内能放的总件数。
	func shelf_cap() -> int:
		return shelves.size() * maxi(shelf_slots, 1)

	## 当前摆了几件（null 空位不算）。
	func shelf_count() -> int:
		var n := 0
		for it in shelf_items:
			if it is Dictionary:
				n += 1
		return n

	## 第 idx 个格位在柜子局部坐标里的位置。沿柜宽（X）排开，靠里（+Z）留出
	## 门的位置；y 抬 2cm 让物品落在板面上而不是嵌进去。
	func shelf_pos(idx: int) -> Vector3:
		if shelves.is_empty():
			return Vector3.ZERO
		var per := maxi(shelf_slots, 1)
		var si := clampi(idx / per, 0, shelves.size() - 1)
		var slot := idx % per
		var y := float(shelves[si])
		var x := (float(slot) - float(per - 1) * 0.5) * shelf_x_step
		return Vector3(x, y + 0.02, shelf_z)

	## 开放货架：模型自己带层板，这里只补碰撞（每层一块薄 WORLD 板），
	## 让物品真的落在板上；不再建柜门、外壳和可见隔板。
	func _build_open_shelf() -> void:
		if shelves.is_empty():
			open_shelf = false
			return
		var ab := _model_aabb_self()
		var w := ab.size.x - 0.06
		var d := ab.size.z - 0.06
		if w < 0.12:
			w = box.x - 0.06
		if d < 0.10:
			d = box.z - 0.06
		var zc := ab.get_center().z if ab.size.length() > 0.001 else 0.0
		for y in shelves:
			var sb := StaticBody3D.new()
			sb.collision_layer = Geom.LAYER_WORLD
			sb.collision_mask = 0
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(w, 0.04, d)
			cs.shape = bs
			sb.add_child(cs)
			# 板顶面正好落在 shelves 记录的高度上：物品生成点再抬 2cm，
			# 落下来刚好贴板，不会半截埋进去。
			sb.position = Vector3(0, float(y) - 0.02, zc)
			add_child(sb)

	## 第一次看见这排货架时把东西摆上去。固定件 uid 播种：没被动过的
	## 货架每次进来摆的东西一致；拿走的写进存档，不再补货。
	func fill_open_shelf() -> void:
		if not open_shelf or not shelf_items.is_empty():
			return
		# 分块层在把固定件挂进场景树之前就调这里；Pickup 的 configure()
		# 要读 global_position 摆名牌，不在树里会报错并算错位置。
		if not is_inside_tree():
			call_deferred("fill_open_shelf")
			return
		var rng := RandomNumberGenerator.new()
		if has_meta("fixture_uid"):
			rng.seed = int(get_meta("fixture_uid")) * 104729
		else:
			rng.randomize()
		var pool: Array = loot if not loot.is_empty() else ["cloth", "paper_pen", "plastic"]
		var n := rng.randi_range(2, mini(shelf_cap(), 4))
		var cap := shelf_cap()
		var used := {}
		for _k in range(n):
			var idx := rng.randi() % cap
			while used.has(idx):
				idx = (idx + 1) % cap
			used[idx] = true
			while shelf_items.size() <= idx:
				shelf_items.append(null)
			shelf_items[idx] = {"id": str(pool[rng.randi() % pool.size()]), "n": 1}
			_spawn_shelf_item(idx, rng)
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), shelf_items)

	## 柜体模型是封死的盒子，正面一整块实心板——门打开也看不到里面。
	## 把模型柜体藏掉，按同样尺寸重建一个开口盒子：背板 + 两侧 + 顶底，
	## 正面留空。门是独立节点，继续用模型的。
	func _build_open_body() -> void:
		var stack: Array = [self]
		while not stack.is_empty():
			var n = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
				if c is MeshInstance3D and str(c.name).begins_with("LockerMain"):
					(c as MeshInstance3D).visible = false
		var mat := Geom.plain_material("locker_body", Color(0.44, 0.46, 0.48), 0.55)
		var W := 0.56
		var H := 1.80
		var D := 0.56
		var T := 0.02
		var parts := [
			# 背板（+Z，远离门）
			Prop.box_mesh(Vector3(W, H, T), mat, Vector3(0, H * 0.5, D * 0.5 - T * 0.5)),
			# 左右侧板
			Prop.box_mesh(Vector3(T, H, D), mat, Vector3(-W * 0.5 + T * 0.5, H * 0.5, 0)),
			Prop.box_mesh(Vector3(T, H, D), mat, Vector3(W * 0.5 - T * 0.5, H * 0.5, 0)),
			# 顶板与底板
			Prop.box_mesh(Vector3(W, T, D), mat, Vector3(0, H - T * 0.5, 0)),
			Prop.box_mesh(Vector3(W, T, D), mat, Vector3(0, T * 0.5, 0)),
		]
		for pm in parts:
			(pm as MeshInstance3D).set_meta("open_body", true)
			add_child(pm)

	## 柜门铰链。建好时门是关着的，玩家交互才拉开——不是一生成就敞着。
	var _door_pivot: Node3D = null
	var door_open := false
	## 开到头约 78°，站在正面能直接看到两层隔板上的东西。
	const DOOR_ANGLE := 78.0
	var _door_tween: Tween = null

	## 找柜门节点（模型里叫 Door_Cube_001）。
	func _find_door(n: Node) -> Node3D:
		for c in n.get_children():
			if c is Node3D and str(c.name).begins_with("Door"):
				return c as Node3D
			var r := _find_door(c)
			if r != null:
				return r
		return null

	## 在铰链那条竖边上建 pivot，把门挂上去。门绕几何中心转会变成旋转门，
	## 所以先量门在父空间里的包围盒，pivot 落在 z 最小那条竖边、x 取门厚中线。
	## 顺带给门做一块跟着摆的 WORLD 碰撞：关着的时候人走不进去。
	func _make_door_pivot() -> void:
		if _door_pivot != null:
			return
		var door := _find_door(self)
		if door == null:
			return
		var holder := door.get_parent()
		if holder == null:
			return
		var local: AABB = ModelsDB.real_aabb(door)
		if local.size.length() < 0.01:
			return
		var hinge := Vector3(local.position.x + local.size.x * 0.5,
			local.position.y, local.position.z)
		var pivot := Node3D.new()
		pivot.name = "DoorPivot"
		pivot.position = hinge
		holder.add_child(pivot)
		var keep := door.transform
		# 摘掉 owner 再换父节点，否则引擎会警告"owner 不一致"。
		# 柜子是运行时搭的，本来就没有场景 owner，清掉没有副作用。
		door.owner = null
		holder.remove_child(door)
		pivot.add_child(door)
		door.transform = Transform3D(keep.basis, keep.origin - hinge)
		var sb := StaticBody3D.new()
		sb.collision_layer = Geom.LAYER_WORLD
		sb.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = local.size
		cs.shape = bs
		sb.add_child(cs)
		sb.position = local.get_center() - hinge
		pivot.add_child(sb)
		_door_pivot = pivot

	## 开合柜门。带一点阻尼，像一块薄铁皮被拉开。
	func set_door_open(on: bool) -> void:
		door_open = on
		if _door_pivot == null:
			return
		if _door_tween != null and _door_tween.is_valid():
			_door_tween.kill()
		_door_tween = create_tween()
		_door_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_door_tween.tween_property(_door_pivot, "rotation:y",
			deg_to_rad(DOOR_ANGLE) if on else 0.0, 0.45)
		var an := au("Audio")
		if an != null and sound != "":
			an.play_world(sound, global_position)

	## 柜体本身是一块实心碰撞盒时，里面的东西会被挤出来。这里换成"壳"：
	## 背板、两侧、顶底各一块薄碰撞，正面留空，东西才能真的落在隔板上，
	## 玩家也能从敞开的门口钻进去躲。
	func _build_shell() -> void:
		var W := 0.56
		var H := 1.80
		var D := 0.56
		var T := 0.03
		var parts := [
			[Vector3(W, H, T), Vector3(0, H * 0.5, D * 0.5 - T * 0.5)],
			[Vector3(T, H, D), Vector3(-W * 0.5 + T * 0.5, H * 0.5, 0)],
			[Vector3(T, H, D), Vector3(W * 0.5 - T * 0.5, H * 0.5, 0)],
			[Vector3(W, T, D), Vector3(0, H - T * 0.5, 0)],
			[Vector3(W, T, D), Vector3(0, T * 0.5, 0)],
		]
		for pv in parts:
			var sb := StaticBody3D.new()
			sb.collision_layer = Geom.LAYER_WORLD
			sb.collision_mask = 0
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = pv[0]
			cs.shape = bs
			sb.add_child(cs)
			sb.position = pv[1]
			add_child(sb)

	## 建隔板：每层一块薄板 + 一个只做 WORLD 层的静态碰撞体。
	## 材质用偏冷的金属灰，和柜体本身的灰蓝接近，远看不突兀。
	func _build_shelves() -> void:
		_build_open_body()
		_make_door_pivot()
		_build_shell()
		var mat := Geom.plain_material("locker_shelf", Color(0.40, 0.42, 0.44), 0.55)
		var size := Vector3(0.46, 0.02, 0.36)
		for y in shelves:
			var yy := float(y)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = size
			mi.mesh = bm
			mi.material_override = mat
			mi.position = Vector3(0, yy, 0.02)
			add_child(mi)
			var sb := StaticBody3D.new()
			sb.collision_layer = Geom.LAYER_WORLD
			sb.collision_mask = 0
			var scs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			scs.shape = bs
			sb.add_child(scs)
			sb.position = Vector3(0, yy, 0.02)
			add_child(sb)

	## 运行时加载 Pickup 脚本。不能 preload：pickup.gd 自己 preload 了
	## props.gd，写成常量就成环，整个脚本编译不过。load() 在运行时解析，
	## 第一次之后缓存住，后面只是取引用。
	static var _pickup_script: GDScript = null

	static func _pickup_gs() -> GDScript:
		if _pickup_script == null:
			_pickup_script = load("res://scripts/world/pickup.gd") as GDScript
		return _pickup_script

	## 按格位号生成柜内那件东西的实体。idx 必须是 shelf_items 里的下标。
	## 落点带一点随机偏移和高度：东西是"丢进去"的，让物理把它摔到板面上，
	## 而不是摆成一条整齐的货架。
	func _spawn_shelf_item(idx: int, rng: RandomNumberGenerator = null) -> void:
		if idx < 0 or idx >= shelf_items.size():
			return
		var gs := _pickup_gs()
		if gs == null:
			return
		if not (shelf_items[idx] is Dictionary):
			return
		var it: Dictionary = shelf_items[idx]
		var pk: Node3D = gs.new()
		pk.set("item_id", str(it.get("id", "")))
		pk.set("count", int(it.get("n", 1)))
		var p := shelf_pos(idx)
		if rng != null:
			p += Vector3(rng.randf_range(-0.05, 0.05), rng.randf_range(0.04, 0.10),
				rng.randf_range(-0.04, 0.04))
		pk.position = p
		# 标记"我在柜子里"：玩家瞄柜子时，交互射线要能穿过柜门选中它；
		# shelf_idx 用来在拿走时从清单里删掉对应那条。
		pk.set_meta("in_fixture", self)
		pk.set_meta("shelf_idx", idx)
		add_child(pk)
		if pk.has_method("build"):
			pk.call("build")
		if rng != null:
			pk.rotation.y = rng.randf() * TAU
		# 拾取球要收小。地上那套 0.55 的球是为了好点中，摆在柜里
		# 会把相邻格位（间距 0.145）和上下层（间距 0.6）全罩住，
		# 瞄下层会先撞上上层的球，拿错东西。
		var bs := pk.get_node_or_null("BodyShape") as CollisionShape3D
		if bs != null and bs.shape is SphereShape3D:
			var sp := SphereShape3D.new()
			sp.radius = 0.16
			bs.shape = sp

	## 把已经摆好的柜内实体全部撤掉。读档重灌时用：先清场再按存档重建，
	## 否则旧实体和新实体会同时压在隔板上。
	func _clear_shelf_picks() -> void:
		for c in get_children():
			if c.has_meta("in_fixture") and c.get_meta("in_fixture") == self:
				remove_child(c)
				c.queue_free()

	## 读档时把柜内清单灌回来，并重建实体。分块层在 build() 之后调用。
	func restore_shelf_items(items: Array) -> void:
		if not drawers.is_empty():
			_restore_drawers(items)
			return
		if surface_loot:
			_restore_surface(items)
			return
		if _lid_mesh != null:
			_restore_lid(items)
			return
		shelf_items.clear()
		_clear_shelf_picks()
		for it in items:
			# null 是空位，要原样保留，否则读档后物品会挤到别的格位
			shelf_items.append(it if it is Dictionary else null)
		for i in range(shelf_items.size()):
			_spawn_shelf_item(i)

	## 把玩家手里那件放进柜子。返回 true 表示这次按键被吃掉了
	## （放成功、或者柜子满了——两种都不该再落到"搜刮"分支上）。
	## 第一次拉开门才把东西放进去。空柜子拉开门就是空的——东西是这一下
	## 才"看见"的。清单同时写进存档，之后再怎么开关都不会重抽。
	## 随机数按固定件 uid 播种：没被碰过的柜子，每次进来摆的东西一致。
	func _fill_on_first_open() -> void:
		if not shelf_items.is_empty():
			return
		var rng := RandomNumberGenerator.new()
		if has_meta("fixture_uid"):
			rng.seed = int(get_meta("fixture_uid")) * 7919
		else:
			rng.randomize()
		var pool: Array = loot if not loot.is_empty() else ["cloth", "paper_pen", "plastic"]
		var n := rng.randi_range(2, mini(shelf_cap(), 4))
		var cap := shelf_cap()
		var used := {}
		for _k in range(n):
			# 散在不同层板上：全塞第一层看起来像仓库摆拍，而且矮层板
			# 蹲下去才看得见，玩家会以为货架是空的。
			var idx := rng.randi() % cap
			while used.has(idx):
				idx = (idx + 1) % cap
			used[idx] = true
			while shelf_items.size() <= idx:
				shelf_items.append(null)
			shelf_items[idx] = {"id": str(pool[rng.randi() % pool.size()]), "n": 1}
			_spawn_shelf_item(idx, rng)
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), shelf_items)

	func store_one(p) -> bool:
		if shelves.is_empty() or p == null:
			return false
		if shelf_count() >= shelf_cap():
			# 满了不弹字：东西塞不进去，只有一声磕在铁皮上的闷响。
			var an0 := au("Audio")
			if an0 != null:
				an0.play_world("world/drop", global_position)
			return true
		if not p.has_method("current_slot"):
			return false
		var s: Dictionary = p.current_slot()
		if s.is_empty():
			return false
		# 用 take_at 的返回值当准：它会自己处理扣减和清空槽位，
		# 拿回来的 {id, n} 才是真正离开手的那一份。
		var got: Dictionary = p.take_at(int(p.hot), 1)
		var id := str(got.get("id", ""))
		if id == "":
			return false
		# 优先填最早的空位，没有空位才往后接
		var slot := -1
		for i2 in range(shelf_items.size()):
			if not (shelf_items[i2] is Dictionary):
				slot = i2
				break
		if slot < 0:
			slot = shelf_items.size()
			shelf_items.append(null)
		shelf_items[slot] = {"id": id, "n": int(got.get("n", 1))}
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		_spawn_shelf_item(slot, rng)
		var an := au("Audio")
		if an != null:
			an.play_world("world/drop", global_position)
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), shelf_items)
		return true

	## 从柜子里拿走第 idx 件（玩家右键拾取时由 Pickup 回调）。
	## exclude 是正在被拿走、马上要 free 的那个节点，重排格位时要跳过它，
	## 否则它还算在"还留着的实体"里，数量永远对不上。
	func take_shelf_item(idx: int, exclude: Node = null) -> void:
		# 抽屉柜：idx 是"抽屉号 × 每屉格数 + 格位"的扁平编号，见 _spawn_drawer_items。
		if not drawers.is_empty():
			var per := maxi(drawer_slots, 1)
			var di := idx / per
			var si := idx % per
			if di < 0 or di >= drawers.size():
				return
			var row: Array = drawers[di]["items"]
			if si < 0 or si >= row.size():
				return
			row[si] = null
			_emit_drawer_state()
			return
		if surface_loot:
			if idx < 0 or idx >= surface_items.size():
				return
			surface_items[idx] = null
			if has_meta("fixture_uid"):
				stored_changed.emit(int(get_meta("fixture_uid")), surface_items)
			return
		if _lid_mesh != null:
			if idx < 0 or idx >= _lid_items.size():
				return
			_lid_items[idx] = null
			_emit_lid_state()
			return
		if idx < 0 or idx >= shelf_items.size():
			return
		# 只把这一格置空，别的物品原地不动。压缩数组会让上层的东西
		# 掉到下层，看起来像被抽走了整排。
		shelf_items[idx] = null
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), shelf_items)

	# ---------------- 抽屉柜：每个抽屉单独拉，东西真放在里面 ----------------
	#
	# 模型里 drawer_cabinet_drawer_01..04 是四个独立网格。这里给每个网格
	# 挂一个可交互把手 + 一块 WORLD 抽屉底板，拉开后把物品实体生成在抽屉里。
	# 关上时把实体收掉（清单留着），再拉开还是那几件——不是每次重抽。

	## 收集模型里的抽屉网格，按高度从上到下编号。找不到就退回普通固定件。
	func _build_drawers() -> void:
		var found: Array = []
		var stack: Array = [self]
		while not stack.is_empty():
			var n = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
				if c is MeshInstance3D:
					var mi := c as MeshInstance3D
					if mi.mesh != null and str(mi.name).contains("_drawer_"):
						found.append(mi)
		if found.is_empty():
			drawers_enabled = false
			return
		# 节点本身的原点可能都在柜脚，比高度要用网格包围盒中心。
		var centers := {}
		for mi in found:
			centers[mi] = _center_in_self(mi)
		found.sort_custom(func(a, b): return float(centers[a].y) > float(centers[b].y))
		var per := maxi(drawer_slots, 1)
		for i in range(found.size()):
			var mi: MeshInstance3D = found[i]
			var ab: AABB = mi.get_aabb()
			if ab.size.length() < 0.02:
				continue
			var handle := DrawerHandle.new()
			handle.fix = self
			handle.idx = drawers.size()
			handle.collision_layer = Geom.LAYER_INTERACT
			handle.collision_mask = 0
			var hs := BoxShape3D.new()
			# 面板只有 15cm 高，前后各留一点，瞄着缝也能选中。
			hs.size = Vector3(maxf(ab.size.x - 0.04, 0.1), maxf(ab.size.y, 0.08),
				maxf(ab.size.z, 0.08) + 0.03)
			var hcs := CollisionShape3D.new()
			hcs.shape = hs
			handle.add_child(hcs)
			handle.position = ab.get_center()
			mi.add_child(handle)
			# 抽屉底板：拉开后物品落在这块板上，不会穿到柜子里。
			var fb := StaticBody3D.new()
			fb.collision_layer = Geom.LAYER_WORLD
			fb.collision_mask = 0
			var fs := BoxShape3D.new()
			fs.size = Vector3(maxf(ab.size.x - 0.10, 0.1), 0.02, maxf(ab.size.z - 0.06, 0.1))
			var fcs := CollisionShape3D.new()
			fcs.shape = fs
			fcs.position = Vector3(ab.get_center().x, ab.position.y + 0.035, ab.get_center().z)
			fb.add_child(fcs)
			mi.add_child(fb)
			drawers.append({
				"mesh": mi,
				"base": mi.position,
				"open": false,
				"items": [],
				"picks": [],
				"tween": null,
			})
			for _k in range(per):
				drawers.back()["items"].append(null)
		if drawers.is_empty():
			drawers_enabled = false
			return
		# 柜身碰撞往里缩：前面留出抽屉面板的位置，射线才能先打到把手。
		# 尺寸用模型实测包围盒，不用定义里那个粗略的 box——桌子这类模型
		# 比 box 宽不少，按 box 建会让人走进桌子里。
		var ab2 := _model_aabb_self()
		if ab2.size.length() < 0.02:
			ab2 = AABB(Vector3.ZERO, box)
		var inset := 0.16
		var sb := StaticBody3D.new()
		sb.collision_layer = Geom.LAYER_WORLD
		sb.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
		var bs := BoxShape3D.new()
		bs.size = Vector3(ab2.size.x, ab2.size.y, maxf(ab2.size.z - inset, 0.12))
		var scs := CollisionShape3D.new()
		scs.shape = bs
		sb.add_child(scs)
		sb.position = Vector3(ab2.get_center().x, ab2.position.y + ab2.size.y * 0.5,
			ab2.get_center().z - inset * 0.5)
		add_child(sb)

	## 网格包围盒中心换到柜子局部坐标（累乘各级 transform，直到 self）。
	func _center_in_self(n: Node3D) -> Vector3:
		var xf := Transform3D()
		var cur: Node = n
		while cur != null and cur != self:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var ab: AABB = (n as MeshInstance3D).get_aabb()
		return xf * ab.get_center()

	func drawer_aabb(idx: int) -> AABB:
		if idx < 0 or idx >= drawers.size():
			return AABB()
		var mi: MeshInstance3D = drawers[idx]["mesh"]
		if mi == null or not is_instance_valid(mi):
			return AABB()
		return mi.global_transform * mi.get_aabb()

	func drawer_label(idx: int, p) -> String:
		if idx < 0 or idx >= drawers.size():
			return ""
		var l_node := lang_node()
		var d: Dictionary = drawers[idx]
		if not bool(d["open"]):
			return str(l_node.t("drawer_open")) if l_node != null else "Open drawer"
		if p != null and p.has_method("current_slot"):
			var held: Dictionary = p.current_slot()
			if not held.is_empty():
				return str(l_node.t("drawer_put")) if l_node != null else "Put inside"
		return str(l_node.t("drawer_close")) if l_node != null else "Close drawer"

	func interact_drawer(idx: int, p) -> void:
		if idx < 0 or idx >= drawers.size():
			return
		var d: Dictionary = drawers[idx]
		if not bool(d["open"]):
			_open_drawer(idx)
			return
		if p != null and p.has_method("current_slot"):
			var held: Dictionary = p.current_slot()
			if not held.is_empty():
				_store_in_drawer(idx, p)
				return
		_close_drawer(idx)

	func _open_drawer(idx: int) -> void:
		var d: Dictionary = drawers[idx]
		d["open"] = true
		_fill_drawers_once()
		var mi: MeshInstance3D = d["mesh"]
		if d["tween"] != null and (d["tween"] as Tween).is_valid():
			(d["tween"] as Tween).kill()
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "position:z", float(d["base"].z) + DRAWER_OUT, 0.34)
		tw.finished.connect(func() -> void:
			if bool(d["open"]):
				_spawn_drawer_items(idx))
		d["tween"] = tw
		_play_creak()

	func _close_drawer(idx: int) -> void:
		var d: Dictionary = drawers[idx]
		d["open"] = false
		_despawn_drawer_items(idx)
		var mi: MeshInstance3D = d["mesh"]
		if d["tween"] != null and (d["tween"] as Tween).is_valid():
			(d["tween"] as Tween).kill()
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(mi, "position:z", float(d["base"].z), 0.30)
		d["tween"] = tw
		_play_creak()

	func _play_creak() -> void:
		var an := au("Audio")
		if an != null and sound != "":
			an.play_world(sound, global_position)

	## 第一次拉开任意一个抽屉时，把所有抽屉的东西抽好。按柜子 uid 播种，
	## 没被碰过的柜子每次进来抽到的东西一致。
	func _fill_drawers_once() -> void:
		if _drawers_filled:
			return
		_drawers_filled = true
		var rng := RandomNumberGenerator.new()
		if has_meta("fixture_uid"):
			rng.seed = int(get_meta("fixture_uid")) * 104729
		else:
			rng.randomize()
		var pool: Array = loot if not loot.is_empty() else ["cloth", "paper_pen", "plastic"]
		for d in drawers:
			var row: Array = []
			while row.size() < int(drawer_slots):
				row.append(null)
			d["items"] = row
		# 总件数封顶：一个柜子 1~drawer_loot_max 件，随机散在不同抽屉里。
		# 抽屉多只是"能翻的地方多"，不该按抽屉数翻倍爆物资。
		var total := rng.randi_range(1, maxi(int(drawer_loot_max), 1))
		var order: Array = []
		for i in range(drawers.size()):
			order.append(i)
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = order[i]
			order[i] = order[j]
			order[j] = tmp
		for k in range(total):
			var di: int = order[k % order.size()]
			var row2: Array = drawers[di]["items"]
			var free := -1
			for s in range(row2.size()):
				if not (row2[s] is Dictionary):
					free = s
					break
			if free >= 0:
				row2[free] = {"id": str(pool[rng.randi() % pool.size()]), "n": 1}
		_emit_drawer_state()

	## 拉开到位后，把清单里的东西生成成实体。位置按抽屉宽度分格，
	## 让它们落成一排歪歪扭扭的样子。
	func _spawn_drawer_items(idx: int) -> void:
		if idx < 0 or idx >= drawers.size():
			return
		var d: Dictionary = drawers[idx]
		if not bool(d["open"]):
			return
		_despawn_drawer_items(idx)
		var gs := _pickup_gs()
		if gs == null:
			return
		var mi: MeshInstance3D = d["mesh"]
		if mi == null or not is_instance_valid(mi):
			return
		var ab: AABB = mi.get_aabb()
		var per := maxi(int(drawer_slots), 1)
		var row: Array = d["items"]
		var picks: Array = d["picks"]
		for s in range(row.size()):
			if not (row[s] is Dictionary):
				continue
			var it: Dictionary = row[s]
			var pk: Node3D = gs.new()
			pk.set("item_id", str(it.get("id", "")))
			pk.set("count", int(it.get("n", 1)))
			var lx := (float(s) - float(per - 1) * 0.5) * (ab.size.x * 0.56 / float(per))
			var p_local := Vector3(ab.get_center().x + lx,
				ab.position.y + 0.09, ab.get_center().z)
			pk.position = to_local(mi.global_transform * p_local)
			pk.set_meta("in_fixture", self)
			pk.set_meta("shelf_idx", idx * per + s)
			add_child(pk)
			if pk.has_method("build"):
				pk.call("build")
			picks.append(pk)

	func _despawn_drawer_items(idx: int) -> void:
		if idx < 0 or idx >= drawers.size():
			return
		var picks: Array = drawers[idx]["picks"]
		for pk in picks:
			if pk != null and is_instance_valid(pk):
				pk.queue_free()
		picks.clear()

	## 玩家往打开的抽屉里放东西。满了就磕一声，不吞物品。
	func _store_in_drawer(idx: int, p) -> bool:
		var d: Dictionary = drawers[idx]
		var row: Array = d["items"]
		var slot := -1
		for i in range(row.size()):
			if not (row[i] is Dictionary):
				slot = i
				break
		if slot < 0:
			_play_creak()
			return true
		if not p.has_method("current_slot"):
			return false
		var held: Dictionary = p.current_slot()
		if held.is_empty():
			return false
		var got: Dictionary = p.take_at(int(p.hot), 1)
		var id := str(got.get("id", ""))
		if id == "":
			return false
		row[slot] = {"id": id, "n": int(got.get("n", 1))}
		_emit_drawer_state()
		_spawn_drawer_items(idx)
		var an := au("Audio")
		if an != null:
			an.play_world("world/drop", global_position)
		return true

	## 抽屉内容写档：扁平成一维数组（抽屉0格0、抽屉0格1……），
	## 读档时按同样的顺序摊回去。
	func _drawer_flat() -> Array:
		var out: Array = []
		for d in drawers:
			for it in d["items"]:
				out.append(it if it is Dictionary else null)
		return out

	func _emit_drawer_state() -> void:
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), _drawer_flat())

	func _restore_drawers(items: Array) -> void:
		_drawers_filled = true
		var per := maxi(int(drawer_slots), 1)
		for i in range(drawers.size()):
			var row: Array = []
			for s in range(per):
				var k := i * per + s
				row.append(items[k] if k < items.size() and items[k] is Dictionary else null)
			drawers[i]["items"] = row

	# ---------------- 台面摆放：桌子上的东西直接看得见 ----------------

	func _build_surface_loot() -> void:
		var ab := _model_aabb_self()
		if ab.size.length() < 0.02:
			surface_loot = false
			return
		var h := surface_y
		if h <= 0.001:
			h = ab.position.y + ab.size.y
		# 台面碰撞：东西得有地方站，不然直接漏到地板上。
		var sb := StaticBody3D.new()
		sb.collision_layer = Geom.LAYER_WORLD
		sb.collision_mask = 0
		var bs := BoxShape3D.new()
		bs.size = Vector3(maxf(ab.size.x - 0.06, 0.2), 0.04, maxf(ab.size.z - 0.06, 0.2))
		var cs := CollisionShape3D.new()
		cs.shape = bs
		sb.add_child(cs)
		sb.position = Vector3(ab.get_center().x, h - 0.02, ab.get_center().z)
		add_child(sb)
		var rng := RandomNumberGenerator.new()
		if has_meta("fixture_uid"):
			rng.seed = int(get_meta("fixture_uid")) * 15485863
		else:
			rng.randomize()
		var pool: Array = loot if not loot.is_empty() else ["cloth", "paper_pen", "plastic"]
		var n := rng.randi_range(1, maxi(int(drawer_loot_max), 1))
		surface_items.clear()
		for _i in range(n):
			surface_items.append({"id": str(pool[rng.randi() % pool.size()]), "n": 1})
		_spawn_surface_items()

	func _spawn_surface_items() -> void:
		_despawn_surface_items()
		var gs := _pickup_gs()
		if gs == null:
			return
		var ab := _model_aabb_self()
		var h := surface_y
		if h <= 0.001:
			h = ab.position.y + ab.size.y
		var n := surface_items.size()
		for i in range(n):
			if not (surface_items[i] is Dictionary):
				continue
			var it: Dictionary = surface_items[i]
			var pk: Node3D = gs.new()
			pk.set("item_id", str(it.get("id", "")))
			pk.set("count", int(it.get("n", 1)))
			# 横向摆开，前后用固定哈希错一点，看起来像随手放的。
			var jitter := (float((i * 7919) % 17) / 16.0 - 0.5)
			var x := ab.get_center().x + (float(i) - float(n - 1) * 0.5) \
				* (ab.size.x * 0.46 / maxf(float(n), 1.0))
			var z := ab.get_center().z + jitter * ab.size.z * 0.32
			pk.position = Vector3(x, h + 0.07, z)
			pk.set_meta("in_fixture", self)
			pk.set_meta("shelf_idx", i)
			add_child(pk)
			if pk.has_method("build"):
				pk.call("build")
			_surface_picks.append(pk)

	func _despawn_surface_items() -> void:
		for pk in _surface_picks:
			if pk != null and is_instance_valid(pk):
				pk.queue_free()
		_surface_picks.clear()

	func _restore_surface(items: Array) -> void:
		surface_items.clear()
		for it in items:
			surface_items.append(it if it is Dictionary else null)
		_spawn_surface_items()

	# ---------------- 掀盖箱：盖子单独转，东西在箱子里 ----------------

	func _build_lid() -> void:
		var found: MeshInstance3D = null
		var stack: Array = [self]
		while not stack.is_empty():
			var n = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
				if found == null and c is MeshInstance3D:
					var nm := str(c.name).to_lower()
					if nm.ends_with("lid") and (c as MeshInstance3D).mesh != null:
						found = c as MeshInstance3D
		if found == null:
			lid_enabled = false
			return
		var holder := found.get_parent()
		if holder == null:
			lid_enabled = false
			return
		_lid_mesh = found
		var ab: AABB = found.transform * found.get_aabb()
		if ab.size.length() < 0.02:
			lid_enabled = false
			_lid_mesh = null
			return
		# 铰链落在盖子后缘（-Z）：绕 X 正转时，前缘抬起来往后翻。
		var hinge := Vector3(ab.get_center().x, ab.get_center().y, ab.position.z)
		var pivot := Node3D.new()
		pivot.name = "LidPivot"
		pivot.position = hinge
		holder.add_child(pivot)
		var keep := found.transform
		found.owner = null
		holder.remove_child(found)
		pivot.add_child(found)
		found.transform = Transform3D(keep.basis, keep.origin - hinge)
		_lid_pivot = pivot
		var handle := LidHandle.new()
		handle.fix = self
		handle.collision_layer = Geom.LAYER_INTERACT
		handle.collision_mask = 0
		var hs := BoxShape3D.new()
		hs.size = Vector3(maxf(ab.size.x, 0.12), maxf(ab.size.y, 0.06) + 0.05,
			maxf(ab.size.z, 0.12))
		var hcs := CollisionShape3D.new()
		hcs.shape = hs
		handle.add_child(hcs)
		handle.position = ab.get_center() - hinge
		pivot.add_child(handle)
		_build_model_shell()

	## 空心箱壁：底板 + 四壁，顶面留空。东西才能落在箱子里而不是被实心盒顶出去。
	func _build_model_shell() -> void:
		var ab := _model_aabb_self()
		if ab.size.length() < 0.02:
			return
		_shell_aabb = ab
		var t := 0.03
		var parts := [
			[Vector3(ab.size.x, t, ab.size.z),
				Vector3(ab.get_center().x, ab.position.y + t * 0.5, ab.get_center().z)],
			[Vector3(t, ab.size.y, ab.size.z),
				Vector3(ab.position.x + t * 0.5, ab.get_center().y, ab.get_center().z)],
			[Vector3(t, ab.size.y, ab.size.z),
				Vector3(ab.position.x + ab.size.x - t * 0.5, ab.get_center().y, ab.get_center().z)],
			[Vector3(ab.size.x, ab.size.y, t),
				Vector3(ab.get_center().x, ab.get_center().y, ab.position.z + t * 0.5)],
			[Vector3(ab.size.x, ab.size.y, t),
				Vector3(ab.get_center().x, ab.get_center().y, ab.position.z + ab.size.z - t * 0.5)],
		]
		for pv in parts:
			var sb := StaticBody3D.new()
			sb.collision_layer = Geom.LAYER_WORLD
			sb.collision_mask = 0
			var bs := BoxShape3D.new()
			bs.size = pv[0]
			var cs := CollisionShape3D.new()
			cs.shape = bs
			sb.add_child(cs)
			sb.position = pv[1]
			add_child(sb)

	func lid_label(p) -> String:
		var l_node := lang_node()
		if not lid_open:
			return str(l_node.t("lid_open")) if l_node != null else "Open the lid"
		if p != null and p.has_method("current_slot"):
			var held: Dictionary = p.current_slot()
			if not held.is_empty():
				return str(l_node.t("lid_put")) if l_node != null else "Put it inside"
		return str(l_node.t("lid_close")) if l_node != null else "Close the lid"

	func lid_aabb() -> AABB:
		var ab := _shell_aabb
		if ab.size.length() < 0.02:
			ab = _model_aabb_self()
		return global_transform * ab

	func interact_lid(p) -> void:
		if _lid_pivot == null:
			return
		if not lid_open:
			_open_lid()
			return
		if p != null and p.has_method("current_slot"):
			var held: Dictionary = p.current_slot()
			if not held.is_empty():
				_store_in_lid(p)
				return
		_close_lid()

	func _open_lid() -> void:
		lid_open = true
		_fill_lid_once()
		if _lid_pivot == null:
			return
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_lid_pivot, "rotation:x", deg_to_rad(100.0), 0.45)
		tw.finished.connect(func() -> void:
			if lid_open:
				_spawn_lid_items())
		_play_creak()

	func _close_lid() -> void:
		lid_open = false
		_despawn_lid_items()
		if _lid_pivot == null:
			return
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(_lid_pivot, "rotation:x", 0.0, 0.38)
		_play_creak()

	func _fill_lid_once() -> void:
		if _lid_filled:
			return
		_lid_filled = true
		var rng := RandomNumberGenerator.new()
		if has_meta("fixture_uid"):
			rng.seed = int(get_meta("fixture_uid")) * 32452843
		else:
			rng.randomize()
		var pool: Array = loot if not loot.is_empty() else ["cloth", "paper_pen", "plastic"]
		var n := rng.randi_range(1, maxi(int(drawer_loot_max), 1))
		_lid_items.clear()
		for _i in range(n):
			_lid_items.append({"id": str(pool[rng.randi() % pool.size()]), "n": 1})
		while _lid_items.size() < int(drawer_slots):
			_lid_items.append(null)
		_emit_lid_state()

	func _spawn_lid_items() -> void:
		if not lid_open:
			return
		_despawn_lid_items()
		var gs := _pickup_gs()
		if gs == null:
			return
		var ab := _shell_aabb
		if ab.size.length() < 0.02:
			ab = _model_aabb_self()
		var per := maxi(int(drawer_slots), 1)
		for i in range(_lid_items.size()):
			if not (_lid_items[i] is Dictionary):
				continue
			var it: Dictionary = _lid_items[i]
			var pk: Node3D = gs.new()
			pk.set("item_id", str(it.get("id", "")))
			pk.set("count", int(it.get("n", 1)))
			var lx := (float(i) - float(per - 1) * 0.5) * (ab.size.x * 0.5 / float(per))
			pk.position = Vector3(ab.get_center().x + lx, ab.position.y + 0.08,
				ab.get_center().z)
			pk.set_meta("in_fixture", self)
			pk.set_meta("shelf_idx", i)
			add_child(pk)
			if pk.has_method("build"):
				pk.call("build")
			_lid_picks.append(pk)

	func _despawn_lid_items() -> void:
		for pk in _lid_picks:
			if pk != null and is_instance_valid(pk):
				pk.queue_free()
		_lid_picks.clear()

	func _store_in_lid(p) -> bool:
		var slot := -1
		for i in range(_lid_items.size()):
			if not (_lid_items[i] is Dictionary):
				slot = i
				break
		if slot < 0:
			_play_creak()
			return true
		if not p.has_method("current_slot"):
			return false
		var held: Dictionary = p.current_slot()
		if held.is_empty():
			return false
		var got: Dictionary = p.take_at(int(p.hot), 1)
		var id := str(got.get("id", ""))
		if id == "":
			return false
		_lid_items[slot] = {"id": id, "n": int(got.get("n", 1))}
		_emit_lid_state()
		_spawn_lid_items()
		var an := au("Audio")
		if an != null:
			an.play_world("world/drop", global_position)
		return true

	func _lid_flat() -> Array:
		var out: Array = []
		for it in _lid_items:
			out.append(it if it is Dictionary else null)
		return out

	func _emit_lid_state() -> void:
		if has_meta("fixture_uid"):
			stored_changed.emit(int(get_meta("fixture_uid")), _lid_flat())

	func _restore_lid(items: Array) -> void:
		_lid_filled = true
		_lid_items.clear()
		for it in items:
			_lid_items.append(it if it is Dictionary else null)
		while _lid_items.size() < int(drawer_slots):
			_lid_items.append(null)

	# ---------------- 局部包围盒 ----------------

	func _aabb_in_self(n: Node3D) -> AABB:
		var xf := Transform3D()
		var cur: Node = n
		while cur != null and cur != self:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		if n is MeshInstance3D:
			return xf * (n as MeshInstance3D).get_aabb()
		return AABB()

	## 整件家具（含所有网格）在柜子局部坐标里的包围盒。
	func _model_aabb_self() -> AABB:
		var out := AABB()
		var has := false
		var stack: Array = [self]
		while not stack.is_empty():
			var n = stack.pop_back()
			for c in n.get_children():
				stack.append(c)
				if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
					var ab := _aabb_in_self(c)
					if ab.size.length() < 0.001:
						continue
					if has:
						out = out.merge(ab)
					else:
						out = ab
						has = true
		return out if has else AABB()

	## 把一种固定件形状的盒子集合烘成一份 ArrayMesh。只在首次遇到该形状时调用。
	func _bake_shape(shape: String) -> ArrayMesh:
		var mat := Geom.plain_material("l9fix_" + shape, color, 0.82)
		var b := Geom.Builder.new()
		b.mat = mat
		# 纯色材质不需要 UV 与切线；关掉后每件固定件少一半提交开销。
		b.want_tangents = false
		b.want_uv = false
		if shape == "mailbox":
			b.box(Vector3(-0.045, 0.0, -0.045), Vector3(0.045, 0.98, 0.045))
			b.box(Vector3(-0.18, 0.98, -0.24), Vector3(0.18, 1.22, 0.24))
			b.box(Vector3(0.18, 1.06, -0.02), Vector3(0.24, 1.18, 0.02))
		elif shape == "gate":
			# 门扇按敞开 90° 摆放，立在围栏缺口一侧，不挡通行。
			for sx in [-0.82, 0.82]:
				b.box(Vector3(sx - 0.05, 0.0, -0.03), Vector3(sx + 0.05, 1.02, 0.03))
			for yy in [0.22, 0.58, 0.94]:
				b.box(Vector3(-0.86, yy, -0.025), Vector3(0.86, yy + 0.07, 0.025))
			for k in range(7):
				var px := -0.78 + float(k) * 0.26
				b.box(Vector3(px - 0.03, 0.10, -0.02), Vector3(px + 0.03, 0.98, 0.02))
		elif shape == "bin":
			# 方形镀锌垃圾桶：四面筒壁 + 桶底 + 斜盖。
			b.box(Vector3(-0.28, 0.0, -0.28), Vector3(0.28, 0.06, 0.28))
			b.box(Vector3(-0.28, 0.06, -0.28), Vector3(-0.23, 0.88, 0.28))
			b.box(Vector3(0.23, 0.06, -0.28), Vector3(0.28, 0.88, 0.28))
			b.box(Vector3(-0.23, 0.06, -0.28), Vector3(0.23, 0.88, -0.23))
			b.box(Vector3(-0.23, 0.06, 0.23), Vector3(0.23, 0.88, 0.28))
			b.box(Vector3(-0.30, 0.88, -0.30), Vector3(0.30, 0.96, 0.30))
		elif shape == "breaker":
			b.box(Vector3(-0.27, 0.0, -0.15), Vector3(0.27, 1.00, 0.15))
			b.box(Vector3(-0.22, 0.10, -0.175), Vector3(0.22, 0.92, -0.145))
			b.box(Vector3(-0.20, 0.16, -0.19), Vector3(0.20, 0.86, -0.17))
			b.box(Vector3(-0.045, 1.00, -0.045), Vector3(0.045, 1.85, 0.045))
			b.box(Vector3(-0.05, 1.72, -0.05), Vector3(0.05, 1.80, 0.05))
		elif shape == "car":
			# 低模轿车：车身、车厢、四个轮子、前后保险杠。
			b.box(Vector3(-0.92, 0.30, -2.18), Vector3(0.92, 0.96, 2.18))
			b.box(Vector3(-0.78, 0.96, -1.12), Vector3(0.78, 1.48, 1.10))
			b.box(Vector3(-0.70, 1.02, -1.28), Vector3(0.70, 1.40, -1.04))
			for sx in [-0.86, 0.86]:
				for sz in [-1.48, 1.48]:
					b.box(Vector3(sx - 0.14, 0.0, sz - 0.34),
						Vector3(sx + 0.14, 0.62, sz + 0.34))
			b.box(Vector3(-0.98, 0.34, -2.26), Vector3(0.98, 0.50, -2.14))
			b.box(Vector3(-0.98, 0.34, 2.14), Vector3(0.98, 0.50, 2.26))
		elif shape == "ad_pillar":
			# 广告柱：方形基座 + 柱身 + 三圈海报套。
			b.box(Vector3(-0.28, 0.0, -0.28), Vector3(0.28, 0.26, 0.28))
			b.box(Vector3(-0.21, 0.22, -0.21), Vector3(0.21, 3.02, 0.21))
			for yy in [0.55, 1.48, 2.41]:
				b.box(Vector3(-0.25, yy, -0.25), Vector3(0.25, yy + 0.56, 0.25))
			b.box(Vector3(-0.31, 3.02, -0.31), Vector3(0.31, 3.18, 0.31))
		elif shape == "billboard":
			# 广告牌：两根立柱 + 面板 + 顶沿。面板朝 -Z。
			for sx in [-1.20, 1.20]:
				b.box(Vector3(sx - 0.08, 0.0, -0.08),
					Vector3(sx + 0.08, 1.46, 0.08))
			b.box(Vector3(-1.60, 1.46, -0.09), Vector3(1.60, 3.04, 0.10))
			b.box(Vector3(-1.68, 3.02, -0.12), Vector3(1.68, 3.13, 0.13))
		elif shape == "barrier":
			# 施工围栏：两只脚 + 边框 + 五根竖条。
			for sx in [-1.05, 1.05]:
				b.box(Vector3(sx - 0.09, 0.0, -0.30),
					Vector3(sx + 0.09, 0.12, 0.30))
				b.box(Vector3(sx - 0.05, 0.10, -0.05),
					Vector3(sx + 0.05, 1.18, 0.05))
			for yy in [0.16, 1.02]:
				b.box(Vector3(-1.10, yy, -0.04), Vector3(1.10, yy + 0.10, 0.04))
			for k in range(5):
				var px2 := -0.88 + float(k) * 0.44
				b.box(Vector3(px2 - 0.035, 0.26, -0.03),
					Vector3(px2 + 0.035, 1.02, 0.03))
		elif shape == "shelf":
			# 底商货架：两侧板 + 背板 + 四层搁板。
			for sx in [-0.96, 0.96]:
				b.box(Vector3(sx - 0.04, 0.0, -0.30),
					Vector3(sx + 0.04, 2.00, 0.30))
			b.box(Vector3(-0.96, 0.0, -0.30), Vector3(0.96, 2.00, -0.26))
			for yy in [0.08, 0.58, 1.08, 1.58]:
				b.box(Vector3(-0.96, yy, -0.30), Vector3(0.96, yy + 0.07, 0.30))
		elif shape == "memorial":
			# 纪念墙：石座 + 碑面 + 铭牌。
			b.box(Vector3(-1.40, 0.0, -0.22), Vector3(1.40, 0.18, 0.22))
			b.box(Vector3(-1.28, 0.18, -0.13), Vector3(1.28, 1.52, 0.13))
			b.box(Vector3(-0.62, 0.94, -0.16), Vector3(0.62, 1.31, -0.12))
		else:
			b.box(Vector3(-0.14, 0.0, -0.14), Vector3(0.14, 0.08, 0.14))
			b.box(Vector3(-0.045, 0.06, -0.045), Vector3(0.045, 0.86, 0.045))
			b.box(Vector3(0.045, 0.72, -0.035), Vector3(0.30, 0.79, 0.035))
			b.box(Vector3(-0.09, 0.80, -0.09), Vector3(0.09, 0.86, 0.09))
		# 直接建 ArrayMesh，不经过 Builder.build()：后者会顺带 new 一个
		# MeshInstance3D，缓存时那个临时节点没人释放，退出时会报节点泄漏。
		var am := ArrayMesh.new()
		var surf := []
		surf.resize(Mesh.ARRAY_MAX)
		surf[Mesh.ARRAY_VERTEX] = b.verts
		surf[Mesh.ARRAY_NORMAL] = b.norms
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surf)
		am.surface_set_material(0, mat)
		return am


	static func _box_shared(size: Vector3) -> BoxShape3D:
		var k := "%.3f/%.3f/%.3f" % [size.x, size.y, size.z]
		var b: BoxShape3D = _box_cache.get(k)
		if b == null:
			b = BoxShape3D.new()
			b.size = size
			_box_cache[k] = b
		return b

	func _l7_mat(key: String, col: Color, rough := 0.85, emit := 0.0) -> StandardMaterial3D:
		return Geom.plain_material("l7fix_" + key, col, rough, emit)

	## 把若干盒子合成一个网格节点。纯色材质不需要切线和 UV，
	## 走 Builder 的快路径；每件陈设从 3~6 个节点降到 1 个。
	func _merged_boxes(b: Geom.Builder, key: String, col: Color, rough := 0.85) -> void:
		b.want_tangents = false
		b.want_uv = false
		add_child(b.build(_l7_mat(key, col, rough)))

	## 漂浮的木板与桶：几块错开的板子，泡水后颜色发暗。
	func _build_debris() -> void:
		var b := Geom.Builder.new()
		b.box_rot(Vector3(0.0, 0.10, 0.0), Vector3(0.92, 0.07, 0.20), 0.42)
		b.box_rot(Vector3(0.06, 0.18, 0.10), Vector3(0.66, 0.06, 0.17), -0.68)
		b.box_rot(Vector3(-0.24, 0.14, 0.16), Vector3(0.34, 0.28, 0.26), 0.80)
		_merged_boxes(b, "debris_wood", color, 0.92)

	## 航标浮筒：橙色球体 + 短杆 + 顶部冷光灯。
	func _build_buoy() -> void:
		var body := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.30
		sm.height = 0.60
		body.mesh = sm
		body.material_override = _l7_mat("buoy_body", color, 0.55)
		body.position.y = 0.32
		add_child(body)
		var pole := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.045
		cyl.bottom_radius = 0.055
		cyl.height = 0.52
		pole.mesh = cyl
		pole.material_override = _l7_mat("buoy_pole", Color(0.24, 0.24, 0.22), 0.60)
		pole.position.y = 0.66
		add_child(pole)
		var lamp := MeshInstance3D.new()
		var ls := SphereMesh.new()
		ls.radius = 0.055
		ls.height = 0.11
		lamp.mesh = ls
		lamp.material_override = _l7_mat("buoy_lamp", Color(0.55, 0.85, 1.0), 0.40, 1.40)
		lamp.position.y = 0.95
		add_child(lamp)

	## 漂浮的缆绳：三圈错开、微微倾斜的黑色线圈。网格资源复用一份。
	func _build_cable() -> void:
		var mat := _l7_mat("cable", color, 0.86)
		var tm := TorusMesh.new()
		tm.inner_radius = 0.22
		tm.outer_radius = 0.30
		for k in range(3):
			var ti := MeshInstance3D.new()
			ti.mesh = tm
			ti.material_override = mat
			ti.position = Vector3(0.0, 0.07 + float(k) * 0.10, 0.0)
			ti.rotation = Vector3(0.35 * float(k), float(k) * 0.7, 0.12)
			ti.scale = Vector3.ONE * (1.0 + 0.18 * float(k))
			add_child(ti)

	## 沉在海底的舱门：厚边框 + 盖板 + 拉杆。
	func _build_hatch() -> void:
		var b := Geom.Builder.new()
		b.box_rot(Vector3(0.0, 0.025, 0.0), Vector3(1.02, 0.05, 1.02), 0.0)
		b.box_rot(Vector3(0.0, 0.10, 0.0), Vector3(0.88, 0.11, 0.88), 0.03)
		b.box_rot(Vector3(0.06, 0.18, 0.10), Vector3(0.30, 0.05, 0.07), 0.0)
		_merged_boxes(b, "hatch", color, 0.72)

	## 人形/鱼类骸骨：脊骨、四根肋骨、一个头骨。
	func _build_bones() -> void:
		var b := Geom.Builder.new()
		b.box_rot(Vector3(0.0, 0.06, 0.0), Vector3(0.05, 0.05, 0.78), 0.0)
		for k in range(4):
			b.box_rot(Vector3(0.0, 0.10 + float(k) * 0.07, -0.26 + float(k) * 0.17),
				Vector3(0.62 - float(k) * 0.06, 0.045, 0.05), 0.10 * float(k))
		_merged_boxes(b, "bone", color, 0.88)
		var skull := MeshInstance3D.new()
		var ss := SphereMesh.new()
		ss.radius = 0.13
		ss.height = 0.20
		skull.mesh = ss
		skull.material_override = _l7_mat("bone", color, 0.88)
		skull.position = Vector3(0.0, 0.13, -0.46)
		add_child(skull)

	## 冒泡的焦油喷口：黑色石圈 + 中央孔 + 少量上升气泡。
	func _build_vent() -> void:
		var b := Geom.Builder.new()
		b.box_rot(Vector3(0.0, 0.07, 0.0), Vector3(0.86, 0.14, 0.86), 0.0)
		b.box_rot(Vector3(0.0, 0.10, 0.0), Vector3(0.36, 0.16, 0.36), 0.0)
		_merged_boxes(b, "vent", color, 0.95)
		var p := CPUParticles3D.new()
		p.amount = 5
		p.lifetime = 2.2
		p.emitting = true
		p.direction = Vector3.UP
		p.spread = 14.0
		p.gravity = Vector3(0.0, 0.45, 0.0)
		p.initial_velocity_min = 0.18
		p.initial_velocity_max = 0.32
		p.scale_amount_min = 0.02
		p.scale_amount_max = 0.05
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.16
		p.position = Vector3(0.0, 0.12, 0.0)
		var sm := SphereMesh.new()
		sm.radius = 0.030
		sm.height = 0.060
		p.mesh = sm
		p.material_override = _l7_mat("vent_bubble", Color(0.55, 0.78, 0.80), 0.25, 0.50)
		add_child(p)

	## 储物柜不弹字。现实里拉开柜子不会跳出一行提示：开门、看见、伸手拿，
	## 三步全在画面上，准星瞄上去的线框已经说明这东西能交互。
	## 只留躲藏那条键位提示——F 不是玩家自己会想到的键。
	func ilabel(p) -> String:
		if _lid_mesh != null:
			return lid_label(p)
		# 抽屉柜整柜不弹字：要开哪一格，直接瞄那一格的把手。
		if not drawers.is_empty():
			return ""
		if not shelves.is_empty():
			if not can_hide:
				return ""
			var l_node := lang_node()
			var hint := str(l_node.t("interact_hide")) if l_node != null else "Hide inside"
			var sn := au("Settings")
			var key := str(sn.bind_text("use_item")) if sn != null else "F"
			return "[" + key + "] " + hint
		var base := super.ilabel(p)
		if not can_hide:
			return base
		var l2 := lang_node()
		var h2 := str(l2.t("interact_hide")) if l2 != null else "Hide inside"
		var s2 := au("Settings")
		var k2 := str(s2.bind_text("use_item")) if s2 != null else "F"
		if base == "":
			return "[" + k2 + "] " + h2
		return base + "   [" + k2 + "] " + h2

	func interact(p) -> void:
		# 床：躺下睡觉，不翻找。
		if sleep_bed:
			if p != null and p.has_method("try_sleep"):
				p.call("try_sleep")
			return
		# 掀盖箱：瞄到箱体任意位置都算操作盖子。
		if _lid_mesh != null:
			interact_lid(p)
			return
		# 抽屉柜：整柜没有可操作的地方，必须瞄准某一格的把手。
		if not drawers.is_empty():
			return
		# 有隔板的柜子不讲文字，只讲动作：
		#   关着 -> 拉开；开着且手里有东西 -> 放进去；开着且空手 -> 关上。
		# 里面的东西是实体，右键拿，跟地上捡的一样。
		if not shelves.is_empty():
			if not door_open:
				set_door_open(true)
				_fill_on_first_open()
				return
			if p != null and p.has_method("current_slot"):
				var held: Dictionary = p.current_slot()
				if not held.is_empty():
					store_one(p)
					return
			set_door_open(false)
			return
		if not enabled or (used and once):
			return
		if message_key != "":
			var gm := au("Game")
			if gm != null:
				gm.msg(lang_node().t(message_key), Color(0.86, 0.90, 1.0))
		var took := true
		if not loot.is_empty():
			used = true
			if p != null:
				var id := str(loot[randi() % loot.size()])
				took = p.give(id, loot_n) == 0
		elif once:
			used = true
		var gn := au("Game")
		if not took:
			# 背包满了：不消耗这次机会，也不把东西弄丢。
			used = false
			if gn != null:
				gn.msg(lang_node().t("inv_full"), Color(1, 0.7, 0.5))
			return
		if once:
			# 翻过一次就不再显示提示，避免玩家对着空柜子反复按。
			enabled = false
			if has_meta("fixture_uid"):
				searched.emit(int(get_meta("fixture_uid")))
		if sound != "":
			au("Audio").play_world(sound, global_position)
		if msg_key != "":
			var ln2 := lang_node()
			if gn != null and ln2 != null:
				gn.msg(ln2.t(msg_key), Color(0.88, 0.86, 0.70))
		if remove_on_take:
			queue_free()

## 容器：冰箱 / 喷泉 / 汽车 / 文件柜
class ContainerProp extends Prop:
	var loot_table := []
	var once := true
	var used := false
	var is_car := false
	## 模型库里的逻辑名。填了且模型存在时，外观用真模型，交互和碰撞照旧。
	## 空字符串或者模型缺失时，退回下面按 size 生成的方块。
	var model := ""
	func build(size := Vector3(0.9, 1.6, 0.7), col := Color(0.6, 0.6, 0.62)) -> void:
		if model != "" and ModelsDB.has(model):
			# 模型脚底贴地、水平居中，交互碰撞体仍按调用方给的 size 建，
			# 这样换模型不会改掉玩家能碰到的范围。
			var r: Dictionary = ModelsDB.spawn_grounded(model)
			if r.get("node") != null:
				add_child(r["node"])
				_add_body(size)
				return
		if is_car:
			# 写实防尘布罩车建模（遮盖布轮廓与下垂折痕，真实比例 1.9x1.45x4.4 米）
			var tarp_mat := Geom.plain_material("cartarp" + str(randi() % 4), Color(0.50, 0.48, 0.44), 0.95)
			var tarp_b := Geom.Builder.new()
			tarp_b.mat = tarp_mat
			# 车体主体布罩
			tarp_b.box(Vector3(-0.95, 0.08, -2.15), Vector3(0.95, 0.75, 2.15))
			# 引擎盖斜坡
			tarp_b.box(Vector3(-0.90, 0.70, 0.5), Vector3(0.90, 0.88, 2.0))
			# 车顶车厢轮廓
			tarp_b.box(Vector3(-0.88, 0.75, -1.2), Vector3(0.88, 1.45, 0.5))
			# 后备箱轮廓
			tarp_b.box(Vector3(-0.90, 0.70, -2.1), Vector3(0.90, 0.95, -1.2))
			# 底部下垂裙边
			tarp_b.box(Vector3(-0.98, 0.0, -2.18), Vector3(0.98, 0.12, 2.18))
			var tmi := tarp_b.build(tarp_mat)
			add_child(tmi)
		else:
			add_child(Prop.box_mesh(size, Geom.pbr_texture("green_metal_rust", 2.0, col), Vector3(0, size.y/2, 0)))

		_add_body(size)

	func _add_body(size: Vector3) -> void:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = size + Vector3(0.5, 0.3, 0.5)
		cs.shape = b
		cs.position = Vector3(0, size.y/2, 0)
		if is_car:
			cs.position.z = 0
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		if used and once:
			return
		used = true
		if loot_table.is_empty():
			return
		var id: String = loot_table[randi() % loot_table.size()]
		p.give(id, 1)

## 防护服尸体：用玩家那套写实防护服模型（user_player）放倒摆在地上。
## 这个模型没有骨架也没有动画，所以只能整体转 90 度躺下——
## 代价是手臂还张着，像倒下时来不及收；后室里看着反而更真。
## 搜一次拿一件东西，搜过就不再有提示。
class Corpse extends Prop:
	var loot_table := []
	var once := true
	var used := false
	var pivot: Node3D = null

	func build(rot_y := 0.0) -> void:
		var info: Dictionary = ModelsDB.spawn("user_player")
		var model: Node3D = info.get("node")
		if model == null:
			return
		pivot = Node3D.new()
		# 先绕 X 放倒，再绕自身长轴转向：-90 度让头顶朝 +Z
		pivot.rotation = Vector3(-PI * 0.5, rot_y, 0.0)
		add_child(pivot)
		pivot.add_child(model)
		_fit_to_floor()
		# 交互盒：躺着的人形，别做成一个站着的立方体
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.1, 0.5, 2.0)
		cs.shape = b
		cs.position = Vector3(0, 0.25, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT

	## 模型原点在身体中心而不是脚底，放倒之后必然一半陷进地里。
	## 这里量一次旋转后的世界包围盒，把最低点抬到 0、水平中心挪到原点。
	func _fit_to_floor() -> void:
		var box := AABB()
		var first := true
		var base := global_position
		for mi in pivot.find_children("*", "MeshInstance3D", true, false):
			var mm: MeshInstance3D = mi
			if not mm.visible or mm.mesh == null:
				continue
			var b: AABB = mm.get_aabb()
			b.position -= base
			if first:
				box = b
				first = false
			else:
				box = box.merge(b)
		if first:
			return
		pivot.position += Vector3(
			-(box.position.x + box.size.x * 0.5),
			-box.position.y,
			-(box.position.z + box.size.z * 0.5))

	func ilabel(_p) -> String:
		if used and once:
			return ""
		var l_node := lang_node()
		return l_node.t("interact_corpse") if l_node != null else "interact_corpse"

	func interact(p) -> void:
		if used and once:
			return
		used = true
		if loot_table.is_empty():
			return
		var id: String = loot_table[randi() % loot_table.size()]
		p.give(id, 1)
		# 走场景树取 Audio，不写全局名：--script / shot 工具模式下 autoload
		# 没注册，整个脚本会因为这一行编译失败，连家具都不生成。
		var au_node := au("Audio")
		if au_node != null:
			au_node.play_at_player("world/page")

## 告示牌
class Sign extends Prop:
	var text_zh := ""
	var text_en := ""
	var arrow := false
	func build(h := 2.0) -> void:
		label_key = "interact_sign"
		add_child(Prop.box_mesh(Vector3(0.08, h, 0.08), Geom.plain_material("signpost", Color(0.3, 0.3, 0.32), 0.9), Vector3(0, h/2, 0)))
		add_child(Prop.box_mesh(Vector3(1.0, 0.5, 0.05), Geom.plain_material("signplate", Color(0.15, 0.35, 0.2), 0.7), Vector3(0, h - 0.3, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.2, h, 0.5)
		cs.shape = b
		cs.position = Vector3(0, h/2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func ilabel(_p) -> String:
		return (text_zh if au("L").current == "zh" else text_en)
	func interact(_p) -> void:
		var a = au("Audio")
		if a != null:
			a.play_world("world/page", global_position)

# ---------- 工厂 ----------

static func exit_door(style: String, target: String, rng: RandomNumberGenerator, locked_key := "") -> Area3D:
	# 变体模式：几何用场景，风格由脚本设（一扇门覆盖 13 种风格）
	var cached := _from_scene("exit_door")
	if cached != null and cached is Area3D:
		cached.set("style", style)
		cached.set("target", target)
		cached.set("locked_key", locked_key)
		cached.call("apply_style", rng)
		return cached as Area3D
	var d := ExitDoor.new()
	d.style = style
	d.target = target
	d.locked_key = locked_key
	d.build(rng)
	return d

static func passage(kind: String, target: String, opts := {}) -> Area3D:
	var p := Passage.new()
	p.kind = kind
	p.target = target
	p.going_down = opts.get("down", false)
	p.build_simple(opts.get("w", 1.6), opts.get("h", 2.2), opts.get("col", Color(0.3, 0.32, 0.35)))
	return p

## 道具场景库：优先用预制场景（可在编辑器里可视化编辑），
## 找不到才回退到 build() 代码生成。形状固定的道具都有场景；
## 带运行时参数的门/通道仍走代码（它们的尺寸/样式是数据驱动的）。
const PROP_SCENES := {
	"crafting_table": "res://scenes/props/crafting_table.tscn",
	"shelf": "res://scenes/props/shelf.tscn",
	"bed": "res://scenes/props/bed.tscn",
	"vending": "res://scenes/props/vending.tscn",
	"computer": "res://scenes/props/computer.tscn",
	"ext_mount": "res://scenes/props/ext_mount.tscn",
	"sewer_ladder": "res://scenes/props/sewer_ladder.tscn",
	"carousel": "res://scenes/props/carousel.tscn",
	"exit_door": "res://scenes/props/exit_door.tscn",
	"sign": "res://scenes/props/sign.tscn",
	"wall_mark": "res://scenes/props/wall_mark.tscn",
	"sticky_note": "res://scenes/props/sticky_note.tscn",
	"sewer_grate": "res://scenes/props/sewer_grate.tscn",
}

## 尝试用预制场景造道具；没有就返回 null（调用方回退到代码生成）
## PackedScene 必须由静态字典强引用：只靠 load() 的缓存，返回的 Ref
## 在实例化后就会被释放，下次再 load 会重新解析整份 .tscn（实测 2~5ms）。
static var _scene_cache := {}
static func _from_scene(key: String) -> Node:
	var path := str(PROP_SCENES.get(key, ""))
	if path == "":
		return null
	if not _scene_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		var ps := load(path) as PackedScene
		if ps == null:
			return null
		_scene_cache[path] = ps
	var n = (_scene_cache[path] as PackedScene).instantiate()
	if n is Node:
		return n as Node
	if n != null:
		n.queue_free()
	return null

static func vending(col := Color(0.20, 0.22, 0.25)) -> Area3D:
	var cached := _from_scene("vending")
	if cached != null:
		return cached
	var v := Vending.new()
	v.build(col)
	return v

static func shelf() -> Area3D:
	var cached := _from_scene("shelf")
	if cached != null:
		return cached
	var s := Shelf.new()
	s.build()
	return s

static func crafting_table() -> Area3D:
	var cached := _from_scene("crafting_table")
	if cached != null:
		return cached
	var c := CraftingTable.new()
	c.placed = true
	c.build()
	return c

static func computer(os_name := "reactos") -> Area3D:
	var cached := _from_scene("computer")
	if cached != null:
		# os_name 是运行时参数，实例化后再设（几何不用重建）
		cached.set("os_name", os_name)
		return cached
	var c := Computer.new()
	c.os_name = os_name
	c.build()
	return c

static func bed() -> Area3D:
	var cached := _from_scene("bed")
	if cached != null:
		return cached
	var b2 := Bed.new()
	b2.build()
	return b2

## 防护服尸体。loot 是能搜出来的东西，空表就只是一具尸体。
static func corpse(loot: Array, rot_y := 0.0) -> Area3D:
	var c: Corpse = Corpse.new()
	c.loot_table = loot
	c.build(rot_y)
	return c

static func window_entity() -> Area3D:
	var w := WindowEntity.new()
	w.build()
	return w

static func container(kind2: String, loot: Array) -> Area3D:
	var c: ContainerProp = ContainerProp.new()
	c.loot_table = loot
	match kind2:
		"fridge":
			c.label_key = "interact_fridge"
			c.build(Vector3(0.9, 1.7, 0.8), Color(0.85, 0.87, 0.88))
		"fountain":
			c.label_key = "interact_fountain"
			# 桶装饮水机：实测 0.255x1.106x0.299 米，碰撞体按它建，
			# 别再用原来 1.2 米见方的方块尺寸，否则玩家离机器还有半米就被挡住。
			c.model = "prop_water_cooler"
			c.build(Vector3(0.34, 1.10, 0.34), Color(0.7, 0.75, 0.78))
		"car":
			c.label_key = "interact_car"
			c.is_car = true
			c.build(Vector3(1.8, 1.3, 4.2), Color(0.25, 0.28, 0.35))
		_:
			c.label_key = "interact_shelf"
			c.build()
	return c

static func sign(text_zh: String, text_en: String, h := 2.2) -> Area3D:
	var cached := _from_scene("sign")
	if cached != null and cached is Area3D:
		cached.set("text_zh", text_zh)
		cached.set("text_en", text_en)
		cached.call("apply_size", h)
		return cached as Area3D
	var s := Sign.new()
	s.text_zh = text_zh
	s.text_en = text_en
	s.build(h)
	return s

## 基地招牌
static func base_banner(text: String) -> Label3D:
	var l := make_label3d(text, 40, Color(1.0, 0.85, 0.55))
	return l

## ============================================================
## 墙标记：粉笔 / 马克笔画的符号（箭头 / X / O）
## ============================================================

const MARK_SYMBOLS := ["arrow_r", "arrow_l", "arrow_u", "arrow_d", "x", "o"]

static func mark_symbol_label(sym: String) -> String:
	var l_node = Engine.get_main_loop().root.get_node_or_null("/root/L") if Engine.get_main_loop() else null
	if l_node and l_node.has_method("t"):
		return l_node.t("wall_mark_" + sym)
	return sym

static func _plot(img: Image, x: int, y: int, col: Color, w: int, chalk: bool) -> void:
	for dx in range(-w, w + 1):
		for dy in range(-w, w + 1):
			if dx * dx + dy * dy > w * w:
				continue
			var px := x + dx
			var py := y + dy
			if px < 1 or py < 1 or px >= 127 or py >= 127:
				continue
			if chalk:
				# 粉笔：断续、带噪点
				if randf() < 0.35:
					continue
				var c := col
				c.a *= randf_range(0.55, 1.0)
				img.set_pixel(px, py, c)
			else:
				img.set_pixel(px, py, col)

static func _line(img: Image, a: Vector2, b: Vector2, col: Color, w: int, chalk: bool) -> void:
	var n := int(a.distance_to(b)) + 1
	for i in range(n + 1):
		var p: Vector2 = a.lerp(b, float(i) / float(n))
		_plot(img, int(p.x), int(p.y), col, w, chalk)

static func _draw_symbol(img: Image, symbol: String, col: Color, chalk: bool) -> void:
	var w := 2 if chalk else 4
	match symbol:
		"arrow_r":
			_line(img, Vector2(18, 64), Vector2(104, 64), col, w, chalk)
			_line(img, Vector2(78, 40), Vector2(104, 64), col, w, chalk)
			_line(img, Vector2(78, 88), Vector2(104, 64), col, w, chalk)
		"arrow_l":
			_line(img, Vector2(110, 64), Vector2(24, 64), col, w, chalk)
			_line(img, Vector2(50, 40), Vector2(24, 64), col, w, chalk)
			_line(img, Vector2(50, 88), Vector2(24, 64), col, w, chalk)
		"arrow_u":
			_line(img, Vector2(64, 110), Vector2(64, 22), col, w, chalk)
			_line(img, Vector2(40, 48), Vector2(64, 22), col, w, chalk)
			_line(img, Vector2(88, 48), Vector2(64, 22), col, w, chalk)
		"arrow_d":
			_line(img, Vector2(64, 18), Vector2(64, 106), col, w, chalk)
			_line(img, Vector2(40, 80), Vector2(64, 106), col, w, chalk)
			_line(img, Vector2(88, 80), Vector2(64, 106), col, w, chalk)
		"x":
			_line(img, Vector2(30, 30), Vector2(98, 98), col, w, chalk)
			_line(img, Vector2(98, 30), Vector2(30, 98), col, w, chalk)
		"o":
			var pts := []
			for i in range(20):
				var t := float(i) / 20.0 * TAU
				pts.append(Vector2(64, 64) + Vector2(cos(t), sin(t)) * 42.0)
			for i in range(20):
				_line(img, pts[i], pts[(i + 1) % 20], col, w, chalk)

## 墙上记号。返回一个薄片节点；调用方负责贴墙朝向。
static func wall_mark(symbol: String, col: Color, kind2: String) -> Node3D:
	var cached := _from_scene("wall_mark")
	if cached != null and cached is Node3D:
		cached.call("apply_symbol", symbol, col, kind2)
		return cached as Node3D
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	mi.mesh = q
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_draw_symbol(img, symbol, col, kind2 == "chalk")
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	mi.material_override = mat
	n.add_child(mi)
	return n

## 便签：黄色小方纸 + 手写字
static func sticky_note_prop(text: String) -> Node3D:
	var cached := _from_scene("sticky_note")
	if cached != null and cached is Node3D:
		cached.call("apply_text", text)
		return cached as Node3D
	var n := Node3D.new()
	var paper := box_mesh(Vector3(0.26, 0.26, 0.008),
		Geom.paper_material(Color(1.0, 0.95, 0.45), 0.4))
	n.add_child(paper)
	var l := make_label3d(text, 24, Color(0.15, 0.12, 0.1))
	l.position = Vector3(-0.11, 0.1, 0.008)
	l.font_size = 24
	l.pixel_size = 0.0012
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = 200
	l.text = text
	n.add_child(l)
	return n

## ============================================================
## 家具（纯装饰 + 碰撞）：桌子 / 椅子 / 凳子 / 长凳 / 床头柜
## ============================================================

static func _furn_mat(tone: String) -> Material:
	match tone:
		"wood": return Geom.make_material("furn_wood", Color(0.45, 0.32, 0.2), "wood", 7)
		"metal": return Geom.pbr_texture("brushed_concrete_04", 0.9, Color(0.60, 0.62, 0.64),
			{"normal_scale": 0.45, "roughness": 0.58, "metallic": 0.0})
		"plastic": return Geom.pbr_texture("beige_wall_001", 0.8, Color(0.70, 0.66, 0.60),
			{"normal_scale": 0.30, "roughness": 0.72, "metallic": 0.0})
		_: return Geom.make_material("furn_wood", Color(0.45, 0.32, 0.2), "wood", 7)

static func _furn_box(body: StaticBody3D, size: Vector3, off: Vector3, mat: Material) -> void:
	var mi := box_mesh(size, mat, off)
	body.add_child(mi)

static func furniture(kind2: String, rng: RandomNumberGenerator) -> StaticBody3D:
	# 优先用真实 CC0 模型（assets/models/）。找不到就退回下面的程序化方块，
	# 所以没下载素材时游戏照样能跑。
	var m := ModelsDB.spawn_with_collision(FURNITURE_MODEL.get(kind2, ""))
	if m["node"] != null:
		var holder: Node3D = m["node"]
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
		body.add_child(holder)
		# 模型原点未必在底部，把包围盒贴到地面
		var box: AABB = m["aabb"]
		holder.position.y = -box.position.y
		return body
	return _furniture_blocky(kind2, rng)

## 逻辑家具名 -> 模型库里的名字（空 = 没有对应模型，直接走程序化）
const FURNITURE_MODEL := {
	"desk": "desk",
	"chair": "chair",
	"shelf": "shelf",
	"table": "side_table",
	"sofa": "sofa",
	"cabinet": "filing_cabinet",
	# 长椅：Poly Haven 的油漆木长椅，实测 1.165x0.889x0.497 米，双人座。
	"bench": "prop_bench_wood",
}

## 原来的方块家具（保留为回退路径）
static func _furniture_blocky(kind2: String, rng: RandomNumberGenerator) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Geom.LAYER_WORLD
	b.collision_mask = Geom.LAYER_PLAYER | Geom.LAYER_ENTITY
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var wood := _furn_mat("wood")
	var metal := _furn_mat("metal")
	var plastic := _furn_mat("plastic")
	match kind2:
		"desk":
			sh.size = Vector3(1.5, 0.85, 0.72)
			cs.position = Vector3(0, 0.43, 0)
			_furn_box(b, Vector3(1.5, 0.05, 0.72), Vector3(0, 0.75, 0), metal)
			_furn_box(b, Vector3(0.05, 0.7, 0.66), Vector3(-0.7, 0.38, 0), metal)
			_furn_box(b, Vector3(0.05, 0.7, 0.66), Vector3(0.7, 0.38, 0), metal)
			_furn_box(b, Vector3(1.45, 0.5, 0.05), Vector3(0, 0.45, -0.3), metal)
		"chair":
			sh.size = Vector3(0.48, 1.0, 0.48)
			cs.position = Vector3(0, 0.5, 0)
			_furn_box(b, Vector3(0.44, 0.05, 0.42), Vector3(0, 0.44, 0), plastic)
			_furn_box(b, Vector3(0.44, 0.52, 0.05), Vector3(0, 0.76, -0.19), plastic)
			for dx in [-0.18, 0.18]:
				for dz in [-0.16, 0.16]:
					_furn_box(b, Vector3(0.04, 0.42, 0.04), Vector3(dx, 0.21, dz), metal)
		"stool":
			sh.size = Vector3(0.42, 0.52, 0.42)
			cs.position = Vector3(0, 0.26, 0)
			_furn_box(b, Vector3(0.36, 0.06, 0.36), Vector3(0, 0.46, 0), wood)
			for dx in [-0.13, 0.13]:
				for dz in [-0.13, 0.13]:
					_furn_box(b, Vector3(0.04, 0.44, 0.04), Vector3(dx, 0.22, dz), wood)
		"bench":
			sh.size = Vector3(1.6, 0.5, 0.45)
			cs.position = Vector3(0, 0.25, 0)
			_furn_box(b, Vector3(1.6, 0.07, 0.42), Vector3(0, 0.42, 0), wood)
			_furn_box(b, Vector3(0.08, 0.4, 0.38), Vector3(-0.68, 0.2, 0), wood)
			_furn_box(b, Vector3(0.08, 0.4, 0.38), Vector3(0.68, 0.2, 0), wood)
		"table":
			sh.size = Vector3(1.7, 0.78, 0.95)
			cs.position = Vector3(0, 0.39, 0)
			_furn_box(b, Vector3(1.7, 0.06, 0.95), Vector3(0, 0.73, 0), wood)
			for dx in [-0.78, 0.78]:
				for dz in [-0.4, 0.4]:
					_furn_box(b, Vector3(0.07, 0.7, 0.07), Vector3(dx, 0.35, dz), wood)
		"nightstand":
			sh.size = Vector3(0.5, 0.6, 0.45)
			cs.position = Vector3(0, 0.3, 0)
			_furn_box(b, Vector3(0.5, 0.6, 0.45), Vector3(0, 0.3, 0), wood)
			_furn_box(b, Vector3(0.42, 0.02, 0.37), Vector3(0, 0.35, 0.045), metal)
		_:
			sh.size = Vector3(0.8, 0.8, 0.8)
			cs.position = Vector3(0, 0.4, 0)
			_furn_box(b, Vector3(0.8, 0.8, 0.8), Vector3(0, 0.4, 0), wood)
	cs.shape = sh
	b.add_child(cs)
	b.rotation.y = rng.randf() * TAU
	return b

## ============================================================
## 挂在墙上的灭火器（按使用键取下获得物品）
## ============================================================

class ExtMount extends Prop:
	func build() -> void:
		label_key = "interact_ext"
		var bracket := Prop.box_mesh(Vector3(0.3, 0.1, 0.14),
			Geom.plain_material("extbracket", Color(0.35, 0.35, 0.35), 0.7), Vector3(0, -0.08, 0.02))
		add_child(bracket)
		var tank := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.09
		cyl.bottom_radius = 0.09
		cyl.height = 0.5
		tank.mesh = cyl
		tank.material_override = Geom.plain_material("extred", Color(0.68, 0.18, 0.16), 0.55)
		tank.position = Vector3(0, 0.2, 0.05)
		add_child(tank)
		var nozzle := MeshInstance3D.new()
		var ncyl := CylinderMesh.new()
		ncyl.top_radius = 0.035
		ncyl.bottom_radius = 0.05
		ncyl.height = 0.12
		nozzle.mesh = ncyl
		nozzle.material_override = Geom.plain_material("extnoz", Color(0.2, 0.2, 0.2), 0.5)
		nozzle.position = Vector3(0, 0.51, 0.05)
		add_child(nozzle)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.4, 0.8, 0.4)
		cs.shape = b
		cs.position = Vector3(0, 0.2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		if p:
			var left: int = p.give("fire_ext", 1)
			if left <= 0:
				queue_free()
			else:
				au("Game").msg(lang_node().t("inv_full"), Color(1, 0.8, 0.6))

static func ext_mount() -> Area3D:
	var cached := _from_scene("ext_mount")
	if cached != null:
		return cached
	var e: Area3D = ExtMount.new()
	e.build()
	return e

## ============================================================
## 井盖与下水道口
## ============================================================

class SewerGrate extends Prop:
	var sewer_idx := -1
	func build() -> void:
		label_key = "interact_sewer"
		# 敞开的井口：外圈 + 黑井 + 半开的盖子
		var ring := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.5
		cyl.bottom_radius = 0.52
		cyl.height = 0.06
		ring.mesh = cyl
		ring.material_override = Geom.plain_material("manring", Color(0.25, 0.26, 0.27), 0.55)
		ring.position = Vector3(0, 0.03, 0)
		add_child(ring)
		var hole := MeshInstance3D.new()
		var hcyl := CylinderMesh.new()
		hcyl.top_radius = 0.44
		hcyl.bottom_radius = 0.44
		hcyl.height = 0.02
		hole.mesh = hcyl
		hole.material_override = Geom.plain_material("manhole_black", Color(0.01, 0.01, 0.01), 1.0)
		hole.position = Vector3(0, 0.035, 0)
		add_child(hole)
		var lid := MeshInstance3D.new()
		var lcyl := CylinderMesh.new()
		lcyl.top_radius = 0.46
		lcyl.bottom_radius = 0.46
		lcyl.height = 0.03
		lid.mesh = lcyl
		lid.material_override = Geom.plain_material("manlid", Color(0.32, 0.33, 0.34), 0.5)
		lid.position = Vector3(0.62, 0.28, 0.1)
		lid.rotation_degrees = Vector3(78, 20, 0)
		add_child(lid)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.0, 0.5, 1.0)
		cs.shape = b
		cs.position = Vector3(0, 0.25, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		get_tree().call_group("level", "sewer_enter", sewer_idx)
		if p:
			p.close_all_ui()

class SewerLadder extends Prop:
	func build() -> void:
		label_key = "interact_ladder"
		var m := Geom.plain_material("ladmetal", Color(0.55, 0.5, 0.4), 0.5)
		for dz in [-0.18, 0.18]:
			add_child(Prop.box_mesh(Vector3(0.05, 2.4, 0.05), m, Vector3(0, 1.2, dz)))
		for i in range(7):
			add_child(Prop.box_mesh(Vector3(0.04, 0.04, 0.4), m, Vector3(0, 0.2 + i * 0.34, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.5, 2.4, 0.7)
		cs.shape = b
		cs.position = Vector3(0, 1.2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		get_tree().call_group("level", "sewer_exit")
		if p:
			p.close_all_ui()

## 封闭的井盖（纯装饰）
static func manhole(rng: RandomNumberGenerator) -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.44
	cyl.height = 0.05
	mi.mesh = cyl
	mi.material_override = Geom.plain_material("manhole_c", Color(0.3, 0.31, 0.32), 0.6)
	mi.position = Vector3(0, 0.025, 0)
	mi.rotation.y = rng.randf() * TAU
	n.add_child(mi)
	return n

static func sewer_grate(idx: int) -> Area3D:
	var cached := _from_scene("sewer_grate")
	if cached != null and cached is Area3D:
		cached.set("sewer_idx", idx)
		return cached as Area3D
	var s := SewerGrate.new()
	s.sewer_idx = idx
	s.build()
	return s

static func sewer_ladder() -> Area3D:
	var cached := _from_scene("sewer_ladder")
	if cached != null:
		return cached
	var l := SewerLadder.new()
	l.build()
	return l

## ============================================================
## 火焰（燃烧瓶/火盐落地后留下；灭火器可扑灭）
## ============================================================

class FirePatch extends Node3D:
	var life := 10.0
	var tick := 0.0
	var light: OmniLight3D
	var planes: Array = []
	var dead := false
	var seed := 0.0
	func build(rng: RandomNumberGenerator) -> void:
		seed = rng.randf() * 10.0
		add_to_group("fires")
		light = OmniLight3D.new()
		light.light_color = Color(1, 0.55, 0.15)
		light.light_energy = 2.2
		light.omni_range = 4.0
		light.position = Vector3(0, 0.5, 0)
		add_child(light)
		for i in range(3):
			var mi := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(0.7, 0.9)
			mi.mesh = q
			mi.position = Vector3(randf_range(-0.2, 0.2), 0.4, randf_range(-0.2, 0.2))
			mi.rotation.y = i * PI / 3.0
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(1, 0.45 + 0.1 * i, 0.05)
			m.emission_enabled = true
			m.emission = Color(1, 0.5, 0.1)
			m.emission_energy_multiplier = 2.2
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.85
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = m
			add_child(mi)
			planes.append(mi)
	func _process(delta: float) -> void:
		if dead:
			return
		life -= delta
		tick -= delta
		var tt := Time.get_ticks_msec() / 1000.0 + seed
		light.light_energy = 1.8 + 0.6 * sin(tt * 9.0) + 0.3 * sin(tt * 23.0)
		for i in range(planes.size()):
			var s := 1.0 + 0.18 * sin(tt * 11.0 + i * 2.1)
			planes[i].scale = Vector3(s, 1.0 + 0.3 * sin(tt * 13.0 + i), s)
		if life <= 0.0:
			_die()
			return
		if life < 2.0:
			var k: float = life / 2.0
			for p2 in planes:
				p2.transparency = 1.0 - k
		if tick <= 0.0:
			tick = 0.5
			var pl = get_tree().get_first_node_in_group("player")
			# FirePatch 继承 Node3D，拿不到基类 au()：直接走场景树取 autoload
			var ml := Engine.get_main_loop() as SceneTree
			var g: Node = ml.root.get_node_or_null("Game") if (ml and ml.root) else null
			if pl and pl.global_position.distance_to(global_position) < 1.2 \
					and g != null and not g.is_creative() and not g.is_spectator():
				pl.hurt(4.0 * g.diff_scale_damage(), "fire", global_position)
			for e_raw in get_tree().get_nodes_in_group("damageable"):
				var e = e_raw
				if e.global_position.distance_to(global_position) < 1.4:
					e.hurt(4.0)
	func extinguish() -> void:
		if dead:
			return
		# 一阵白雾
		for i in range(2):
			var puff := MeshInstance3D.new()
			var q := QuadMesh.new()
			q.size = Vector2(1.0, 1.0)
			puff.mesh = q
			puff.position = Vector3(randf_range(-0.3, 0.3), 0.4, randf_range(-0.3, 0.3))
			puff.rotation.y = randf() * PI
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.95, 0.95, 0.95, 0.6)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			puff.material_override = m
			add_child(puff)
			var tw := create_tween()
			tw.tween_property(puff, "scale", Vector3(2.4, 2.4, 2.4), 0.9)
			tw.parallel().tween_property(puff, "transparency", 1.0, 0.9)
		_die()
	func _die() -> void:
		dead = true
		var tw := create_tween()
		tw.tween_interval(1.0)
		tw.tween_callback(queue_free)
		for p2 in planes:
			p2.visible = false
		if light:
			light.visible = false

static func fire_patch(rng: RandomNumberGenerator) -> Node3D:
	var f := FirePatch.new()
	f.build(rng)
	return f

## ============================================================
## 各层特殊装饰（Playland 旋转木马 / L33 水池与扶梯 / 图书馆书架等）
## ============================================================

class CarouselParts extends Node3D:
	var platform: Node3D
	func build() -> void:
		var pole := MeshInstance3D.new()
		var pc := CylinderMesh.new()
		pc.top_radius = 0.12; pc.bottom_radius = 0.12; pc.height = 3.0
		pole.mesh = pc
		pole.material_override = Geom.plain_material("caropole", Color(0.52, 0.48, 0.38), 0.65)
		pole.position.y = 1.5
		add_child(pole)
		platform = Node3D.new()
		add_child(platform)
		var basep := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = 2.4; bc.bottom_radius = 2.5; bc.height = 0.25
		basep.mesh = bc
		basep.material_override = Geom.plain_material("carobase", Color(0.40, 0.30, 0.30), 0.9)
		basep.position.y = 0.3
		platform.add_child(basep)
		var roof := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05; cm.bottom_radius = 2.7; cm.height = 1.1
		roof.mesh = cm
		roof.material_override = Geom.plain_material("caroroof", Color(0.45, 0.34, 0.28), 0.9)
		roof.position.y = 2.6
		platform.add_child(roof)
		var rand := RandomNumberGenerator.new()
		rand.seed = 1234
		for i in range(5):
			var t := float(i) / 5.0 * TAU
			var horse := Prop.box_mesh(Vector3(0.5, 0.8, 0.25),
				Geom.plain_material("caroh%d" % i, Color(rand.randf_range(0.40, 0.55), rand.randf_range(0.35, 0.48), rand.randf_range(0.28, 0.40)), 0.9),
				Vector3(cos(t) * 1.6, 0.95, sin(t) * 1.6))
			platform.add_child(horse)
	func _process(delta: float) -> void:
		if platform:
			platform.rotation.y += delta * 0.25

static func carousel() -> Node3D:
	var cached := _from_scene("carousel")
	if cached != null:
		return cached
	var c := CarouselParts.new()
	c.build()
	return c

static func small_pool(size: Vector2) -> Node3D:
	# L33 的水池（只是会发光的水面）
	var n := Node3D.new()
	var rim := Prop.box_mesh(Vector3(size.x + 0.4, 0.35, size.y + 0.4),
		Geom.pbr_texture("dirty_tiles", 1.5, Color(0.7, 0.7, 0.75)), Vector3(0, 0.17, 0))
	n.add_child(rim)
	var water := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	water.mesh = q
	water.rotation.x = PI / 2.0
	water.position.y = 0.33
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.25, 0.5, 0.7, 0.75)
	m.emission_enabled = true
	m.emission = Color(0.15, 0.45, 0.6)
	m.emission_energy_multiplier = 0.8
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water.material_override = m
	n.add_child(water)
	return n

static func escalator_step(w: float, steps: int) -> Node3D:
	var n := Node3D.new()
	for i in range(steps):
		var m := Prop.box_mesh(Vector3(w, 0.18, 0.4),
			Geom.pbr_texture("brushed_concrete_04", 0.9, Color(0.48, 0.50, 0.52),
				{"normal_scale": 0.4, "roughness": 0.52, "metallic": 0.0}),
			Vector3(0, 0.09 + i * 0.17, -i * 0.38))
		n.add_child(m)
	return n

## 书架的共享材质。
##
## 原来每个书架都 make_material("bookshelf", ..., seed = 5 + i)，seed 不同 ->
## 材质缓存键不同 -> 每块书架都重新生成一整套 512² 程序化贴图。
## L601 一次摆 3 排、每排 5 个书架 + 15 条书脊，实测在 _place_level_special
## 里吃掉 2.0 秒（占整层生成时间的一半）。
## 改成固定一套木色 + 6 种书脊色，材质缓存能直接复用。
static var _shelf_wood_mat: Material
static var _book_mats: Array = []

static func _shelf_wood() -> Material:
	if _shelf_wood_mat == null:
		_shelf_wood_mat = Geom.make_material("bookshelf", Color(0.42, 0.3, 0.2), "wood", 5)
	return _shelf_wood_mat

static func _book_mat(i: int) -> Material:
	if _book_mats.is_empty():
		var cols := [
			Color(0.62, 0.28, 0.22), Color(0.30, 0.36, 0.52), Color(0.55, 0.50, 0.30),
			Color(0.38, 0.24, 0.18), Color(0.26, 0.34, 0.28), Color(0.58, 0.42, 0.50),
		]
		for k in range(cols.size()):
			_book_mats.append(Geom.plain_material("book_%d" % k, cols[k], 0.9))
	return _book_mats[i % _book_mats.size()]

static func shelf_row(n: int) -> Node3D:
	var root := Node3D.new()
	var wood := _shelf_wood()
	for i in range(n):
		var s := Prop.box_mesh(Vector3(0.5, 2.6, 3.2), wood,
			Vector3(float(i) * 0.7, 1.3, 0))
		root.add_child(s)
		# 书架本体要有碰撞体：以前只有网格，射线打不中它，
		# 摆在架子上的东西会一路穿下去悬在半空，玩家也能直接走进书架里。
		var body := Geom.box_body(Vector3(0.5, 2.6, 3.2))
		body.position = Vector3(float(i) * 0.7, 1.3, 0)
		root.add_child(body)
		# 排书的彩条
		for row in range(3):
			var books := Prop.box_mesh(Vector3(0.44, 0.25, randf_range(1.4, 2.8)),
				_book_mat(i * 3 + row),
				Vector3(float(i) * 0.7, 0.75 + row * 0.8, -0.1))
			root.add_child(books)
	return root

static func glitch_cube(rng: RandomNumberGenerator) -> MeshInstance3D:
	var size := rng.randf_range(0.35, 1.3)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size, size, size)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.12, 0.14)
	m.emission_enabled = true
	m.emission = Color(0.9, 0.15, 0.15)
	m.emission_energy_multiplier = 1.5
	mi.material_override = m
	return mi

static func treehouse(rng: RandomNumberGenerator) -> Node3D:
	var n := Node3D.new()
	var trunk := MeshInstance3D.new()
	var tc := CylinderMesh.new()
	tc.top_radius = 0.9; tc.bottom_radius = 1.6; tc.height = 9.0
	trunk.mesh = tc
	trunk.material_override = Geom.make_material("treebark", Color(0.35, 0.25, 0.15), "brick", 4)
	trunk.position.y = 4.5
	n.add_child(trunk)
	var crown := MeshInstance3D.new()
	var cc := SphereMesh.new()
	cc.radius = 3.2; cc.height = 5.0
	crown.mesh = cc
	crown.material_override = Geom.plain_material("treecrown", Color(0.25, 0.5, 0.2), 1.0)
	crown.position.y = 10.2
	n.add_child(crown)
	# 半空的小木屋
	var hut := Prop.box_mesh(Vector3(3.0, 2.2, 2.6),
		Geom.make_material("treehut", Color(0.55, 0.4, 0.22), "wood", 9), Vector3(1.6, 6.2, 0.4))
	n.add_child(hut)
	var hroof := Prop.box_mesh(Vector3(3.4, 0.2, 3.0),
		Geom.plain_material("treehutroof", Color(0.3, 0.2, 0.14), 0.9), Vector3(1.6, 7.4, 0.4))
	n.add_child(hroof)
	return n
