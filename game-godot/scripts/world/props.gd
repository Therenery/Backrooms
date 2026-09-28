extends RefCounted
## 互动道具工厂：每个互动物是 Area3D（层 8），脚本挂在 Area 上。
## 约定：实现 ilabel(player)->String 与 interact(player)。

class_name Props

static var _font: Font = null
static func world_font() -> Font:
	if _font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "WenQuanYi Micro Hei", "DejaVu Sans"])
		_font = f
	return _font

static func make_label3d(text: String, size_px := 32, col := Color(0.9, 0.9, 0.9)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size_px
	l.modulate = col
	l.font = world_font()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = false
	l.outline_size = 4
	l.outline_modulate = Color(0, 0, 0, 0.7)
	return l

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

## 通用可互动道具基类
class Prop extends Area3D:
	var label_key := ""
	var label_args: Array = []
	var enabled := true
	func ilabel(_p) -> String:
		if not enabled:
			return ""
		if label_args.is_empty():
			return L.t(label_key)
		return L.tf(label_key, label_args)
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
			glyphs = Props.glyph_text(rng, 3)
		var w := 1.3; var h := 2.2; var d := 0.16
		var fm := frame_mat if frame_mat else Geom.plain_material("doorframe", Color(0.30, 0.30, 0.32), 0.8)
		var lm := leaf_mat
		if lm == null:
			var c := Color(0.45, 0.47, 0.5)
			match style:
				"metal": c = Color(0.42, 0.45, 0.50)
				"wood": c = Color(0.32, 0.20, 0.12)
				"staff": c = Color(0.35, 0.42, 0.35)
				"house": c = Color(0.50, 0.22, 0.30)
				"glyph": c = Color(0.28, 0.26, 0.24)
			lm = Geom.plain_material("doorleaf:" + style, c, 0.85)
		var jb := Geom.Builder.new()
		jb.box(Vector3(-w/2 - 0.12, 0, -d), Vector3(-w/2, h + 0.12, d))
		jb.box(Vector3(w/2, 0, -d), Vector3(w/2 + 0.12, h + 0.12, d))
		jb.box(Vector3(-w/2 - 0.12, h, -d), Vector3(w/2 + 0.12, h + 0.12, d))
		var jm := jb.build(fm)
		add_child(jm)
		var leaf := Props.box_mesh(Vector3(w, h, d * 0.6), lm, Vector3(0, h/2, 0))
		add_child(leaf)
		var body := Geom.box_body(Vector3(w + 0.3, h + 0.2, d * 2.0))
		body.position = Vector3(0, h/2, 0)
		add_child(body)
		if glyphs != "":
			var g := Props.make_label3d(glyphs, 48, Color(0.85, 0.75, 0.5))
			g.position = Vector3(0, h + 0.45, 0)
			add_child(g)
		if style == "staff":
			var st := Props.make_label3d("STAFF ONLY", 22, Color(0.8, 0.3, 0.25))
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
		if locked_key != "":
			return L.t("interact_door") + " · " + L.t("interact_door_locked")
		var t2 := L.t("interact_door")
		if target != "" and Levels.get_def(target).size() > 0:
			t2 += " → " + Levels.title_of(target)
		return t2
	func interact(p) -> void:
		if locked_key != "":
			var idx := p.find_item_meta("level_key", "level", locked_key)
			if idx < 0:
				Game.msg(L.t("interact_door_locked"), Color(1, 0.7, 0.5))
				return
			if str(p.inv[idx].get("meta", {}).get("level", "")) != locked_key:
				Game.msg(L.t("interact_door_wrongkey"), Color(1, 0.7, 0.5))
				return
			p.take_at(idx, 1)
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
				var cab := Props.box_mesh(Vector3(w, h, 0.1), m, Vector3(0, h/2, 0))
				add_child(cab)
				var seam := Props.box_mesh(Vector3(0.04, h, 0.12), Geom.plain_material("elevseam", Color(0.12, 0.12, 0.13)), Vector3(0, h/2, -0.01))
				add_child(seam)
				var pan := Props.box_mesh(Vector3(0.25, 0.4, 0.06), Geom.plain_material("elevpan", Color(0.6, 0.65, 0.7), 0.4, 0.6), Vector3(w/2 + 0.28, 1.2, 0))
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
				add_child(Props.box_mesh(Vector3(1.2, 2.0, 0.9), m, Vector3(0, 1.0, 0)))
				var pipe := Props.box_mesh(Vector3(0.2, 2.6, 0.2), Geom.plain_material("boilerpipe", Color(0.35, 0.3, 0.25), 0.6), Vector3(0.8, 1.3, 0))
				add_child(pipe)
			"water":
				label_key = "interact_dive"
				add_child(Props.box_mesh(Vector3(w, 0.1, 1.2), Geom.plain_material("waterexit", Color(0.1, 0.25, 0.3), 0.3), Vector3(0, 0.05, 0)))
			"gate":
				label_key = "interact_gate"
				var jb2 := Geom.Builder.new()
				jb2.box(Vector3(-w/2, 0, -0.2), Vector3(-w/2 + 0.15, h, 0.2))
				jb2.box(Vector3(w/2 - 0.15, 0, -0.2), Vector3(w/2, h, 0.2))
				jb2.box(Vector3(-w/2, h - 0.15, -0.2), Vector3(w/2, h, 0.2))
				add_child(jb2.build(m))
			"tower":
				label_key = "interact_tower"
				var ct := Props.box_mesh(Vector3(1.6, 2.6, 1.6), Geom.plain_material("watertower94", Color(0.55, 0.4, 0.3), 0.8), Vector3(0, 3.4, 0))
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
		var t2 := L.t(label_key)
		if target != "" and Levels.get_def(target).size() > 0:
			t2 += " → " + Levels.title_of(target)
		return t2
	func interact(_p) -> void:
		if target == "":
			# 无目标的通道道具（如 94 的水塔）：给补给
			if _p:
				_p.give("almond", 2)
				Game.msg(Items.display_name("almond") + " +2", Color(0.8, 1, 0.8))
			return
		get_tree().call_group("game", "request_travel", target, kind)

## 售货机（Level 4）：出货杏仁水，有冷却
class Vending extends Prop:
	var cooldown := 0.0
	func build(col := Color(0.55, 0.65, 0.75)) -> void:
		label_key = "interact_vending"
		add_child(Props.box_mesh(Vector3(1.0, 2.0, 0.7), Geom.plain_material("vending", col, 0.6), Vector3(0, 1.0, 0)))
		var face := Props.box_mesh(Vector3(0.85, 1.3, 0.05), Geom.plain_material("vendingface", Color(0.85, 0.95, 1.0), 0.2, 0.9), Vector3(0, 1.25, -0.36))
		add_child(face)
		var glow := OmniLight3D.new()
		glow.light_color = col.lightened(0.4)
		glow.light_energy = 0.6
		glow.omni_range = 3.0
		glow.position = Vector3(0, 1.4, -0.8)
		add_child(glow)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.2, 2.2, 1.0)
		cs.position = Vector3(0, 1.1, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func _process(delta: float) -> void:
		cooldown = maxf(0.0, cooldown - delta)
	func ilabel(_p) -> String:
		if cooldown > 0.0:
			return L.t("interact_vending") + " (" + str(int(cooldown)) + "s)"
		return L.t("interact_vending")
	func interact(p) -> void:
		if cooldown > 0.0:
			return
		cooldown = 90.0
		p.give("almond", 1)
		Game.msg(L.t("drank_almond") if false else Items.display_name("almond") + " +1", Color(0.8, 1.0, 0.8))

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
					var to := global_position - p.global_position
					if to.length() < 14.0 and -p.get_camera_forward().normalized().dot(to.normalized()) > 0.3:
						seen = true
				if not seen:
					stocked = true
					Game.msg(L.t("shelf_restocked"), Color(0.7, 0.9, 1.0))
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
		add_child(Props.box_mesh(Vector3(0.9, 0.75, 0.9), Geom.plain_material("crafttab", Color(0.5, 0.38, 0.22), 0.9), Vector3(0, 0.375, 0)))
		add_child(Props.box_mesh(Vector3(0.96, 0.08, 0.96), Geom.plain_material("crafttop", Color(0.65, 0.5, 0.3), 0.8), Vector3(0, 0.79, 0)))
		var body := Geom.box_body(Vector3(0.95, 0.85, 0.95))
		body.position = Vector3(0, 0.42, 0)
		add_child(body)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.3, 1.6, 1.3)
		cs.position = Vector3(0, 0.8, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(_p) -> void:
		get_tree().call_group("ui", "open_crafting", true)

## 台式电脑 / 终端（只命令行）
class Computer extends Prop:
	var os_name := "reactos"   # reactos / free95 / haiku / kolibri / classic / freedos
	func build() -> void:
		label_key = "interact_terminal" if os_name == "freedos" else "interact_computer"
		var desk := Geom.plain_material("pcdesk", Color(0.45, 0.4, 0.35), 0.9)
		add_child(Props.box_mesh(Vector3(1.2, 0.08, 0.7), desk, Vector3(0, 0.72, 0)))
		var jb := Geom.Builder.new()
		for leg in [Vector3(-0.55, 0, -0.3), Vector3(0.55, 0, -0.3), Vector3(-0.55, 0, 0.3), Vector3(0.55, 0, 0.3)]:
			jb.box(leg - Vector3(0.04, 0, 0.04), leg + Vector3(0.04, 0.72, 0.04))
		add_child(jb.build(desk))
		var crt := Props.box_mesh(Vector3(0.55, 0.45, 0.5), Geom.plain_material("crt", Color(0.75, 0.72, 0.65), 0.95), Vector3(0, 1.06, 0.05))
		add_child(crt)
		var scr := Props.box_mesh(Vector3(0.45, 0.34, 0.02), Geom.plain_material("crtscr", Color(0.2, 0.9, 0.3), 0.3, 0.8), Vector3(0, 1.06, -0.20))
		add_child(scr)
		add_child(Props.box_mesh(Vector3(0.45, 0.03, 0.22), desk, Vector3(0, 0.78, -0.25)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.5, 1.6, 1.3)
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
		add_child(Props.box_mesh(Vector3(0.9, 0.3, 2.0), m, Vector3(0, 0.25, 0)))
		add_child(Props.box_mesh(Vector3(0.85, 0.18, 1.9), Geom.plain_material("mattress", Color(0.8, 0.78, 0.7), 1.0), Vector3(0, 0.5, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.3, 1.0, 2.4)
		cs.position = Vector3(0, 0.5, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func interact(p) -> void:
		Game.spawn_point = global_position + Vector3(0, 0.6, 0)
		Game.add_stat("hp", 25)
		Game.add_stat("sanity", 10)
		Game.add_stat("stamina", 100)
		Game.msg(L.t("spawn_set"), Color(0.7, 1.0, 0.8))
		if p:
			p.close_all_ui()

## 窗（Entity 2）：贴近流失理智，低概率惊扰
class WindowEntity extends Prop:
	var scare_cd := 0.0
	func build(w := 1.2, h := 1.4) -> void:
		label_key = "interact_window"
		add_child(Props.box_mesh(Vector3(w + 0.2, h + 0.2, 0.1), Geom.plain_material("winframe", Color(0.2, 0.18, 0.16), 0.9), Vector3(0, 0, 0)))
		var view_col := Color(0.75, 0.7, 0.55) if randf() < 0.5 else Color(0.1, 0.12, 0.2)
		var view := Props.box_mesh(Vector3(w, h, 0.04), Geom.plain_material("winview" + str(randi()), view_col, 0.4, 0.5), Vector3(0, 0, 0.04))
		add_child(view)
		var body := Geom.box_body(Vector3(w + 0.3, h + 0.3, 0.3))
		add_child(body)
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(w + 0.6, h + 0.8, 1.6)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func _process(delta: float) -> void:
		scare_cd = maxf(0.0, scare_cd - delta)
		var p = get_tree().get_first_node_in_group("player")
		if p and p.global_position.distance_to(global_position) < 2.2:
			Game.add_stat("sanity", -2.5 * delta * Game.diff_scale_sanity())
	func interact(_p) -> void:
		if scare_cd > 0.0:
			return
		scare_cd = 20.0
		Game.msg(L.t("windows_whisper"), Color(0.8, 0.8, 1.0))
		Game.add_stat("sanity", -8.0 * Game.diff_scale_sanity())
		if randf() < 0.18:
			Game.add_stat("hp", -6.0 * Game.diff_scale_dmg())
			Game.msg("!", Color(1, 0.4, 0.4))

## 容器：冰箱 / 喷泉 / 汽车 / 文件柜
class Container extends Prop:
	var loot_table := []
	var once := true
	var used := false
	func build(size := Vector3(0.9, 1.6, 0.7), col := Color(0.6, 0.6, 0.62)) -> void:
		add_child(Props.box_mesh(size, Geom.plain_material("cont" + str(randi() % 6), col, 0.8), Vector3(0, size.y/2, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = size + Vector3(0.5, 0.3, 0.5)
		cs.position = Vector3(0, size.y/2, 0)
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

## 告示牌
class Sign extends Prop:
	var text_zh := ""
	var text_en := ""
	var arrow := false
	func build(h := 2.0) -> void:
		label_key = "interact_sign"
		add_child(Props.box_mesh(Vector3(0.08, h, 0.08), Geom.plain_material("signpost", Color(0.3, 0.3, 0.32), 0.9), Vector3(0, h/2, 0)))
		add_child(Props.box_mesh(Vector3(1.0, 0.5, 0.05), Geom.plain_material("signplate", Color(0.15, 0.35, 0.2), 0.7), Vector3(0, h - 0.3, 0)))
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(1.2, h, 0.5)
		cs.position = Vector3(0, h/2, 0)
		add_child(cs)
		collision_layer = Geom.LAYER_INTERACT
	func ilabel(_p) -> String:
		return (text_zh if L.current == "zh" else text_en)
	func interact(_p) -> void:
		pass

# ---------- 工厂 ----------

static func exit_door(style: String, target: String, rng: RandomNumberGenerator, locked_key := "") -> Area3D:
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

static func vending(col := Color(0.55, 0.65, 0.75)) -> Area3D:
	var v := Vending.new()
	v.build(col)
	return v

static func shelf() -> Area3D:
	var s := Shelf.new()
	s.build()
	return s

static func crafting_table() -> Area3D:
	var c := CraftingTable.new()
	c.placed = true
	c.build()
	return c

static func computer(os_name := "reactos") -> Area3D:
	var c := Computer.new()
	c.os_name = os_name
	c.build()
	return c

static func bed() -> Area3D:
	var b2 := Bed.new()
	b2.build()
	return b2

static func window_entity() -> Area3D:
	var w := WindowEntity.new()
	w.build()
	return w

static func container(kind2: String, loot: Array) -> Area3D:
	var c := Container.new()
	c.loot_table = loot
	match kind2:
		"fridge":
			c.label_key = "interact_fridge"
			c.build(Vector3(0.9, 1.7, 0.8), Color(0.85, 0.87, 0.88))
		"fountain":
			c.label_key = "interact_fountain"
			c.build(Vector3(1.2, 1.0, 1.2), Color(0.7, 0.75, 0.78))
		"car":
			c.label_key = "interact_car"
			c.build(Vector3(1.8, 1.3, 4.2), Color(0.25, 0.28, 0.35))
		_:
			c.label_key = "interact_shelf"
			c.build()
	return c

static func sign(text_zh: String, text_en: String, h := 2.2) -> Area3D:
	var s := Sign.new()
	s.text_zh = text_zh
	s.text_en = text_en
	s.build(h)
	return s

## 基地招牌
static func base_banner(text: String) -> Label3D:
	var l := make_label3d(text, 40, Color(1.0, 0.85, 0.55))
	return l
