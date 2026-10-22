extends CharacterBody3D
## 通用实体：外观 + 行为由 ENTITY_DEFS 驱动。服务器模拟，客户端镜像。
## 危险程度按 Wikidot 原文：成年派对客战力≈成年男子，挨几下拳头就倒；
## 无面灵、杰瑞通常完全无害；笑魇被光吸引；暗行者怕杏仁水等。

var kind := "faceling"
var def := {}
var hp := 20.0
var state := "wander"     # wander / chase / stalk / flee / passive / mimic / hidden
var target: Node3D
var attack_cd := 0.0
var touch_cd := 0.0
var wander_to := Vector3.ZERO
var wander_wait := 0.0

## 外部模型库（Kenney CC0 角色）。工程约定：不用 class_name，一律 preload。
const ModelsDB := preload("res://scripts/world/models.gd")
var life := 0.0
var provoked := false
var speed_mult := 1.0
var moth_female := false

var body_root: Node3D
var mat: ShaderMaterial = null
var dead := false
var anim_player: AnimationPlayer = null
var current_anim := ""
var _anim_idle := ""
var _anim_walk := ""
var _anim_run := ""

const ENTITY_DEFS := {
	"smiler": {"name": ["笑魇", "Smiler"], "hp": 30, "dmg": 12, "speed": 2.4, "aggro": 18,
		"attack_r": 1.6, "behavior": "smiler", "ghost": true, "scale": 1.4, "sanity_aura": 6.0,
		"sanity_dps": 3.0, "light_lure": true, "wiki": "entity-3", "num": "3",
		"almond_kill": true, "hostile": true},
	"deathmoth": {"name": ["死亡飞蛾", "Death Moth"], "hp": 5, "dmg": 6, "speed": 3.0, "aggro": 14,
		"attack_r": 2.2, "behavior": "moth", "flying": true, "scale": 0.5, "wiki": "entity-4", "num": "4",
		"light_lure": true, "hostile": true},
	"clump": {"name": ["肢团", "Clump"], "hp": 25, "dmg": 18, "speed": 1.4, "aggro": 10,
		"attack_r": 1.3, "behavior": "drift", "ghost": true, "scale": 1.5, "wiki": "entity-5", "num": "5",
		"almond_kill": true, "hostile": true},
	"duller": {"name": ["暗行者", "Duller"], "hp": 35, "dmg": 14, "speed": 2.6, "aggro": 20,
		"attack_r": 1.7, "behavior": "angel", "ghost": true, "scale": 1.9, "wiki": "entity-6", "num": "6",
		"almond_kill": true, "sanity_aura": 7.0, "sanity_dps": 2.0, "hostile": true},
	"jerry": {"name": ["杰瑞", "Jerry"], "hp": 30, "dmg": 0, "speed": 1.2, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "scale": 0.6, "bird": true, "wiki": "entity-7", "num": "7",
		"hostile": false, "jerry_touch": true},
	"dog": {"name": ["猎犬", "Hound"], "hp": 25, "dmg": 15, "speed": 3.6, "aggro": 16,
		"attack_r": 1.7, "behavior": "chase", "quad": true, "scale": 1.0, "wiki": "entity-8", "num": "8",
		"almond_kill": true, "hostile": true},
	"faceling": {"name": ["无面灵", "Faceling"], "hp": 30, "dmg": 10, "speed": 1.6, "aggro": 0,
		"attack_r": 1.6, "behavior": "faceling", "humanoid": true, "scale": 1.0, "wiki": "entity-9", "num": "9",
		"hostile": false},
	"skinstealer": {"name": ["窃皮者", "Skin-Stealer"], "hp": 40, "dmg": 18, "speed": 3.2, "aggro": 9,
		"attack_r": 1.8, "behavior": "mimic", "humanoid": true, "scale": 1.0, "wiki": "entity-10", "num": "10",
		"almond_kill": true, "hostile": true},
	"wretch": {"name": ["痉挛者", "Wretch"], "hp": 35, "dmg": 14, "speed": 3.4, "aggro": 18,
		"attack_r": 1.7, "behavior": "chase", "humanoid": true, "scale": 1.0, "wiki": "entity-15", "num": "15",
		"hostile": true, "almond_kill": true},
	# 派对客（Entity 67）——Wiki 原文：皮肤防火抗切割穿刺，有法拉第笼
	# 特性，强度超过凯夫拉；胸口甲壳闭合时像石头一样难刺穿；手臂缠住人
	# 几乎没生还机会；能转化人类；官方建议第一条是"跑"（它们近视且行动
	# 缓慢）。所以 hp 大幅提高（普通人打不动），dmg 拉高（缠住就是死），
	# speed 降低（行动缓慢）。没有护甲/抗性字段，靠数值体现。
	"partygoer": {"name": ["派对客", "Partygoer"], "hp": 200, "dmg": 35, "speed": 1.1, "aggro": 20,
		"attack_r": 1.8, "behavior": "chase", "party": true, "scale": 1.05, "wiki": "entity-67", "num": "67",
		"hostile": true, "infect": 12.0, "almond_kill": true},
	"animation": {"name": ["动画生物", "Animation"], "hp": 30, "dmg": 12, "speed": 3.0, "aggro": 22,
		"attack_r": 1.6, "behavior": "chase", "toon": true, "scale": 1.2, "wiki": "level-94",
		"hostile": true, "night_only": true},
	"thing7": {"name": ["水下之物", "Thing On Level 7"], "hp": 100, "dmg": 25, "speed": 2.2, "aggro": 26,
		"attack_r": 2.4, "behavior": "lurk", "ghost": true, "scale": 3.0, "wiki": "level-7",
		"hostile": true, "sanity_aura": 14.0, "sanity_dps": 4.0},
	"thing8": {"name": ["洞中之物", "Thing On Level 8"], "hp": 80, "dmg": 22, "speed": 2.8, "aggro": 24,
		"attack_r": 2.0, "behavior": "chase", "ghost": true, "scale": 2.6, "wiki": "level-8",
		"hostile": true, "almond_kill": true},
	"windows": {"name": ["窗户", "Windows"], "hp": 9999, "dmg": 16, "speed": 0.0, "aggro": 12,
		"attack_r": 3.5, "behavior": "window", "ghost": true, "scale": 2.0, "wiki": "entity-2", "num": "2",
		"hostile": true, "sanity_aura": 8.0, "sanity_dps": 2.5, "static_form": true},
	"horde": {"name": ["实体潮", "The Horde"], "hp": 25, "dmg": 16, "speed": 3.4, "aggro": 200,
		"attack_r": 1.8, "behavior": "horde", "ghost": true, "scale": 1.8, "wiki": "level-run",
		"hostile": true},
	"hellspawn": {"name": ["地狱爪牙", "Hellspawn"], "hp": 55, "dmg": 20, "speed": 3.6, "aggro": 22,
		"attack_r": 1.9, "behavior": "chase", "humanoid": true, "scale": 1.15, "wiki": "level-666",
		"hostile": true, "sanity_aura": 7.0, "sanity_dps": 2.5},
	"wm_face": {"name": ["怀德梅之脸", "Wytchmer's Face"], "hp": 40, "dmg": 14, "speed": 2.2, "aggro": 20,
		"attack_r": 1.6, "behavior": "angel", "ghost": true, "scale": 1.6, "wiki": "level-404",
		"hostile": true, "sanity_aura": 8.0, "sanity_dps": 2.5},
	"hack": {"name": ["咔嚓者", "The Snipt"], "hp": 30, "dmg": 16, "speed": 2.8, "aggro": 16,
		"attack_r": 1.6, "behavior": "chase", "quad": true, "scale": 1.1, "wiki": "level-404",
		"hostile": true},
	"squippy": {"name": ["木偶斯奎皮", "Squippy"], "hp": 9999, "dmg": 0, "speed": 1.0, "aggro": 0,
		"attack_r": 0, "behavior": "passive", "humanoid": true, "scale": 0.55, "wiki": "level-906",
		"hostile": false},
	# 骨盗（Entity 121）——巨大、土豆形、凹凸不平的病态黄色皮肤。
	# 免疫所有人造武器（只有核武器能杀），hp 设 9999 体现这点。
	# 完全静止，不追人；靠模仿声音引诱猎物；杀招是"对视去骨"，秒杀。
	# 一次只能锁定一个人，所以不是被锁定的那个看它眼睛是安全的。
	"bone_thief": {"name": ["骨盗", "Bone Thief"], "hp": 9999, "dmg": 999, "speed": 0.0, "aggro": 0,
		"attack_r": 12.0, "behavior": "bonethief", "ghost": true, "scale": 2.2, "wiki": "entity-121", "num": "121",
		"hostile": true, "static_form": true},
	# 友好 NPC — 流浪者（可交换物品）
	"npc_wanderer": {"name": ["流浪者", "Wanderer"], "hp": 9999, "dmg": 0, "speed": 1.2, "aggro": 0,
		"attack_r": 0, "behavior": "npc", "humanoid": true, "scale": 1.0, "hostile": false, "trader": true, "trades": "bntg"},
}

var trade_key := ""

static func get_def(kind2: String) -> Dictionary:
	return ENTITY_DEFS.get(kind2, {})

static func e_name(kind2: String) -> String:
	var d := get_def(kind2)
	if d.is_empty():
		return kind2
	var n: Array = d.get("name", [kind2, kind2])
	return n[0] if L.current == "zh" else n[1]

## 全部实体种类（给 /summon 补全用）
static func all_kinds() -> Array:
	var out: Array = ENTITY_DEFS.keys()
	out.sort()
	return out

func setup(kind2: String, level_def: Dictionary) -> void:
	kind = kind2
	def = get_def(kind2)
	# 死亡飞蛾：只有雌蛾会攻击（晓艾尔杜/弹字典读者和官方描述一致）
	if kind2 == "deathmoth":
		moth_female = randf() < 0.5
	hp = float(def.get("hp", 20))
	trade_key = str(def.get("trades", ""))
	collision_layer = Geom.LAYER_ENTITY
	collision_mask = Geom.LAYER_WORLD
	add_to_group("entities")
	if def.get("hostile", false):
		add_to_group("damageable")
	_build_root()
	# 外观
	# 先试**用户提供的专用模型**（如果有），它比任何程序化外观都贴切。
	# 注意：幽灵类（笑魇）原本用 _ghost_tex(randi()) 每只随机贴图；
	# 用户给了 "smiley" 模型后优先用它 —— 真模型 > 随机程序化贴图。
	var used_user_model := false
	if USER_MODEL.has(kind2) and not has_meta("bake_force_code"):
		var un := str(USER_MODEL[kind2])
		if ModelsDB.has(un):
			var r0: Dictionary = ModelsDB.spawn(un)
			var n0 = r0.get("node")
			if n0 != null:
				var nn := n0 as Node3D
				# 这些模型不是按"米"导出的，尺寸差异很大，按表归一
				var usc := float(USER_MODEL_SCALE.get(un, 1.0))
				nn.scale = Vector3(usc, usc, usc)
				body_root.add_child(nn)
				used_user_model = true
				# 记录视觉来源，方便自检/排查（别靠网格数猜）
				set_meta("visual_source", "user:" + un)
	if not used_user_model:
		if def.get("ghost", false):
			_build_ghost()
		elif def.get("humanoid", false) or def.get("party", false):
			_build_humanoid()
		elif def.get("bird", false):
			_build_bird()
		elif def.get("quad", false):
			_build_quad()
		elif def.get("flying", false):
			_build_moth()
		elif def.get("toon", false):
			_build_toon()
	# 体型
	#
	# 注意是**相乘**不是赋值：Kenney 角色那条路会把 body_root 直接替换成模型节点
	# （模型自己带了归一缩放），赋值的会把它冲掉 —— 实测表现就是"改了系数没反应，
	# 一直停在 2.70 米"。相乘则能让模型缩放和 def 体型叠加。
	var s := float(def.get("scale", 1.0))
	body_root.scale = body_root.scale * Vector3(s, s, s)
	# 模型挂到 body_root 之后，递归查找 AnimationPlayer 并初始化动画
	anim_player = _find_anim_player(body_root)
	if anim_player != null:
		_anim_idle = _pick_anim("idle")
		_anim_walk = _pick_anim("walk")
		_anim_run = _pick_anim("run")
		_update_anim()
	# 碰撞
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35 * s
	cap.height = 1.5 * s
	cs.shape = cap
	cs.position = Vector3(0, 0.85 * s, 0)
	add_child(cs)
	# 昼夜：仅夜间
	if def.get("night_only", false) and level_def.get("dnight", false):
		visible = false
	else:
		visible = true

func _ready() -> void:
	pass

func _build_root() -> void:
	body_root = Node3D.new()
	add_child(body_root)

func _ghost_tex(seed2: int, base: Color) -> ImageTexture:
	var px := 64
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = seed2
	noise.frequency = 5.0 / px * 8.0
	for y in range(px):
		for x in range(px):
			var dx := (x - px/2.0) / (px/2.0)
			var dy := (y - px/2.0) / (px/2.0)
			var r := sqrt(dx*dx + dy*dy)
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((0.95 - r) * (0.55 + 0.75 * n), 0.0, 1.0)
			var c := base * (0.6 + 0.7 * n)
			c.a = a
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

func _build_ghost() -> void:
	var base := Color(0.06, 0.06, 0.08)
	if kind == "thing7": base = Color(0.05, 0.10, 0.12)
	var spr := Sprite3D.new()
	spr.texture = _ghost_tex(randi(), base)
	spr.position = Vector3(0, 1.2, 0)
	spr.pixel_size = 0.02
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.double_sided = true
	body_root.add_child(spr)
	# 眼睛
	var eye_mat := StandardMaterial3D.new()
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1, 1, 0.95)
	eye_mat.emission_energy_multiplier = 2.5
	eye_mat.albedo_color = Color(0, 0, 0)
	for sx in [-0.22, 0.22]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.10, 0.14)
		e.mesh = q
		e.material_override = eye_mat
		e.position = Vector3(sx, 1.75, -0.3)
		body_root.add_child(e)
	if kind == "smiler":
		# 咧嘴：一条弯曲白弧
		var grin := MeshInstance3D.new()
		var q2 := QuadMesh.new()
		q2.size = Vector2(0.62, 0.10)
		grin.mesh = q2
		var gm := StandardMaterial3D.new()
		gm.emission_enabled = true
		gm.emission = Color(1, 1, 0.9)
		gm.emission_energy_multiplier = 2.2
		grin.material_override = gm
		grin.position = Vector3(0, 1.35, -0.3)
		grin.rotation_degrees.z = 0
		body_root.add_child(grin)

## 人形实体 -> Kenney CC0 角色模型（assets/models/imported/kenney/char_*.glb）。
## 这些是 18 个低多边形角色，比原来手搓的盒子人好得多。
## 映射是按"气质"挑的：面灵用最普通的，派对客用鲜艳的，剥皮者用暗的。
const KENNEY_CHAR := {
	"faceling": "char_character-a",
	"partygoer": "char_character-h",
	"skinstealer": "char_character-m",
	"wretch": "char_character-c",
}

## 用户提供的专用模型（assets/models/imported/user/），**优先级高于 Kenney 通用角色**。
## 这些是"就是这个实体本人"的模型，比通用角色贴切得多。
const USER_MODEL := {
	"partygoer": "user_partygoer",
	"smiler": "user_smiley",
	"skinstealer": "user_skinstealer",
	"faceling": "user_faceling",
	"wretch": "user_wretch",
	"dog": "user_dog",
	"bone_thief": "user_bone_thief",
}

## 用户模型的缩放修正。
##
## **这些系数是实测反推的**，不是拍脑袋：先按 1.0 跑一遍，用 tools/diag_entities.gd
## 量出每个模型的实际高度，再按"目标高度 / 实测高度"算出系数。
## 教训：之前是按 AABB 的 x 尺寸估的，结果剥皮者高了 4.78 米、派对客只有 1.24 米。
const USER_MODEL_SCALE := {
	"user_partygoer": 1.16,      # -> 约 2.0 米
	"user_smiley": 0.62,         # -> 约 1.8 米（飘着的脸）
	"user_skinstealer": 0.16,    # -> 约 2.2 米
	# 以下 4 个由 tools/diag_user_model_heights.gd 实测反推（2026-10-22）：
	#   实测高度 → 目标高度 → 系数
	"user_faceling": 1.039,      # 1.83m -> 1.9m
	"user_wretch": 0.221,        # 8.15m -> 1.8m（Quaternius 僵尸导出尺度偏大）
	"user_dog": 0.336,           # 2.68m -> 0.9m（四足犬，按肩高量）
	"user_bone_thief": 0.574,    # 4.53m -> 2.6m（MushroomKing 原始偏大）
}

## Kenney 角色模型的缩放：实测原尺寸 2.57 米，压到约 1.9 米才像人。
const KENNEY_CHAR_SCALE := 0.74

## 人形的视觉原型做成了场景（可视化编辑）：scenes/entities/<kind>.tscn。
## 里面只有 **视觉子树**（躯干/头/四肢的网格与材质），碰撞体和行为仍在代码里。
##
## 优先级：**Kenney 角色模型 > 预制场景 > 代码盒子**。
## 为什么只烘这几种：它们的几何与配色由 `kind` 完全决定；
## 而幽灵（_build_ghost）用 `_ghost_tex(randi())` 每只生成不同贴图，
## 烘成场景会把所有幽灵固定成同一张脸 —— 那是功能退化，所以不烘。
static func _humanoid_scene_path(kind2: String) -> String:
	match kind2:
		"faceling", "partygoer", "skinstealer", "wretch":
			return "res://scenes/entities/" + kind2 + ".tscn"
	return ""

## 取模型节点。优先用户专用模型，其次 Kenney 通用角色。没有就返回 null。
func _try_model_node() -> Node3D:
	# ① 用户专用模型（就是这个实体本人）
	var un := str(USER_MODEL.get(kind, ""))
	if un != "" and ModelsDB.has(un):
		var r0: Dictionary = ModelsDB.spawn(un)
		var n0 = r0.get("node")
		if n0 != null:
			return n0 as Node3D
	# ② Kenney 通用角色
	var mn := str(KENNEY_CHAR.get(kind, ""))
	if mn == "" or not ModelsDB.has(mn):
		return null
	var r: Dictionary = ModelsDB.spawn(mn)
	var nd = r.get("node")
	if nd == null:
		return null
	var n := nd as Node3D
	# 实体整体的碰撞体高度约 1.9 米；Kenney 角色实测 2.57 米，压到约 1.9 米
	n.scale = Vector3.ONE * KENNEY_CHAR_SCALE
	set_meta("visual_source", "kenney:" + mn)
	return n

## 兼容旧名
func _try_kenney_char() -> Node3D:
	return _try_model_node()

func _build_humanoid() -> void:
	# 0) 最优先：Kenney CC0 角色模型（真模型，不是盒子）
	if not has_meta("bake_force_code"):
		var kn := _try_kenney_char()
		if kn != null:
			var old0 := body_root
			body_root = kn
			add_child(body_root)
			if old0 != null and is_instance_valid(old0):
				old0.free()
			return
	# 1) 场景优先：有预制场景就把整个 body_root 换成它的实例。
	# 直接替换根节点（而不是把子节点一个个搬过来）—— 搬的话实例化场景的
	# 子节点还带着原场景的 owner，会报 "owner inconsistent" 警告。
	# `bake_force_code` 是给烘焙器用的：它要从代码生成的结果里打包出场景，
	# 如果这里又去加载那个场景，就会形成自引用（Godot 会报 circular reference）。
	var sp := _humanoid_scene_path(kind)
	if sp != "" and ResourceLoader.exists(sp) and not has_meta("bake_force_code"):
		var inst = (load(sp) as PackedScene).instantiate()
		if inst is Node3D:
			var old := body_root
			body_root = inst as Node3D
			add_child(body_root)
			if old != null and is_instance_valid(old):
				old.free()
			return
		if inst != null:
			inst.free()
	# ---- 回退：代码生成（与场景内容一致）----
	var is_party: bool = def.get("party", false)
	var is_stealer := kind == "skinstealer"
	var skin := Color(0.75, 0.62, 0.5)
	var shirt := Color(0.3, 0.35, 0.4)
	if is_party:
		skin = Color(0.9, 0.8, 0.3)
		shirt = Color(0.9, 0.8, 0.3)
	if kind == "faceling":
		shirt = Color(0.4, 0.42, 0.45)
	if kind == "wretch":
		skin = Color(0.55, 0.5, 0.35)
		shirt = Color(0.25, 0.2, 0.18)
	if is_stealer:
		skin = Color(0.8, 0.7, 0.6)
	var bm := Geom.plain_material("hskin:" + kind + str(randi() % 4), skin, 0.95)
	var sm2 := Geom.plain_material("hshirt:" + kind + str(randi() % 4), shirt, 0.95)
	# 身体 (躯干)
	var torso := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.75, 0.25)
	torso.mesh = box
	torso.material_override = sm2
	torso.position = Vector3(0, 1.15, 0)
	body_root.add_child(torso)
	# 头
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.22
	head.mesh = sph
	head.material_override = bm
	head.position = Vector3(0, 1.68, 0)
	body_root.add_child(head)
	# 手臂
	var arm_l := MeshInstance3D.new()
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.12, 0.7, 0.12)
	arm_l.mesh = arm_mesh
	arm_l.material_override = sm2
	arm_l.position = Vector3(0.28, 1.15, 0)
	body_root.add_child(arm_l)
	var arm_r := MeshInstance3D.new()
	arm_r.mesh = arm_mesh
	arm_r.material_override = sm2
	arm_r.position = Vector3(-0.28, 1.15, 0)
	body_root.add_child(arm_r)
	# 腿部
	var leg_l := MeshInstance3D.new()
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.16, 0.75, 0.16)
	leg_l.mesh = leg_mesh
	leg_l.material_override = bm
	leg_l.position = Vector3(0.12, 0.38, 0)
	body_root.add_child(leg_l)
	var leg_r := MeshInstance3D.new()
	leg_r.mesh = leg_mesh
	leg_r.material_override = bm
	leg_r.position = Vector3(-0.12, 0.38, 0)
	body_root.add_child(leg_r)
	
	# 商人专属外观：大背包
	if def.get("trader", false):
		var pack := MeshInstance3D.new()
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(0.48, 0.6, 0.35)
		pack.mesh = pmesh
		pack.material_override = Geom.plain_material("backpack", Color(0.35, 0.28, 0.18), 0.9)
		pack.position = Vector3(0, 1.2, 0.25)
		body_root.add_child(pack)
	if is_party:
		# 咧笑 + 气球
		var grin := MeshInstance3D.new()
		var q3 := QuadMesh.new()
		q3.size = Vector2(0.3, 0.07)
		grin.mesh = q3
		var gm2 := StandardMaterial3D.new()
		gm2.emission_enabled = true
		gm2.emission = Color(0.9, 0.2, 0.2)
		gm2.emission_energy_multiplier = 1.6
		grin.material_override = gm2
		grin.position = Vector3(0, 1.62, -0.21)
		body_root.add_child(grin)
		var bal := MeshInstance3D.new()
		var bsp := SphereMesh.new()
		bsp.radius = 0.18
		bal.mesh = bsp
		var cols := [Color(0.9, 0.2, 0.3), Color(0.2, 0.5, 0.9), Color(0.9, 0.8, 0.2)]
		bal.material_override = Geom.plain_material("balloon" + str(randi() % 99), cols[randi() % cols.size()], 0.4, 0.4)
		bal.position = Vector3(0.45, 1.9, 0)
		body_root.add_child(bal)

func _build_bird() -> void:
	var bm2 := Geom.plain_material("jerry", Color(0.25, 0.45, 0.95), 0.8)
	var bod := MeshInstance3D.new()
	var cap2 := CapsuleMesh.new()
	cap2.radius = 0.18
	cap2.height = 0.4
	bod.mesh = cap2
	bod.material_override = bm2
	bod.position = Vector3(0, 0.9, 0)
	bod.rotation_degrees.x = 30
	body_root.add_child(bod)
	var head2 := MeshInstance3D.new()
	var sph2 := SphereMesh.new()
	sph2.radius = 0.14
	head2.mesh = sph2
	head2.material_override = bm2
	head2.position = Vector3(0, 1.16, -0.1)
	body_root.add_child(head2)
	var beak := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.05
	cone.height = 0.16
	beak.mesh = cone
	beak.material_override = Geom.plain_material("beak", Color(0.9, 0.6, 0.1), 0.8)
	beak.position = Vector3(0, 1.14, -0.24)
	beak.rotation_degrees.x = 90
	body_root.add_child(beak)

func _build_quad() -> void:
	var bm3 := Geom.plain_material("hound", Color(0.35, 0.28, 0.2), 1.0)
	var bod2 := MeshInstance3D.new()
	var box2 := BoxMesh.new()
	box2.size = Vector3(0.45, 0.5, 1.1)
	bod2.mesh = box2
	bod2.material_override = bm3
	bod2.position = Vector3(0, 0.5, 0)
	body_root.add_child(bod2)
	var head3 := MeshInstance3D.new()
	var box3 := BoxMesh.new()
	box3.size = Vector3(0.3, 0.3, 0.4)
	head3.mesh = box3
	head3.material_override = bm3
	head3.position = Vector3(0, 0.75, -0.6)
	body_root.add_child(head3)
	var eye_m := StandardMaterial3D.new()
	eye_m.emission_enabled = true
	eye_m.emission = Color(1, 0.8, 0.4)
	eye_m.emission_energy_multiplier = 1.6
	for sx in [-0.08, 0.08]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.05, 0.05)
		e.mesh = q
		e.material_override = eye_m
		e.position = Vector3(sx, 0.8, -0.81)
		body_root.add_child(e)

func _build_moth() -> void:
	var bm4 := Geom.plain_material("moth", Color(0.5, 0.45, 0.4), 1.0)
	for i in range(3):
		var wing := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.3, 0.2)
		wing.mesh = q
		wing.material_override = bm4
		wing.position = Vector3(randf_range(-0.2, 0.2), 1.0 + randf_range(-0.1, 0.4), randf_range(-0.2, 0.2))
		body_root.add_child(wing)

func _build_toon() -> void:
	var bm5 := Geom.plain_material("toon" + str(randi() % 8), Color(0.12, 0.1, 0.09), 1.0)
	var bod3 := MeshInstance3D.new()
	var cap3 := CapsuleMesh.new()
	cap3.radius = 0.3
	cap3.height = 1.3
	bod3.mesh = cap3
	bod3.material_override = bm5
	bod3.position = Vector3(0, 0.85, 0)
	body_root.add_child(bod3)
	var eye_m2 := StandardMaterial3D.new()
	eye_m2.emission_enabled = true
	eye_m2.emission = Color(1, 1, 1)
	eye_m2.emission_energy_multiplier = 3.0
	for sx in [-0.12, 0.12]:
		var e := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.12)
		e.mesh = q
		e.material_override = eye_m2
		e.position = Vector3(sx, 1.4, -0.3)
		body_root.add_child(e)

## 递归查找 AnimationPlayer
func _find_anim_player(n: Node) -> AnimationPlayer:
	if n == null:
		return null
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var r := _find_anim_player(c)
		if r != null:
			return r
	return null

## 从 AnimationPlayer 的动画列表中按关键词挑动画并设置循环
@warning_ignore("shadowed_variable")
func _pick_anim(kind: String) -> String:
	if anim_player == null or not is_instance_valid(anim_player):
		return ""
	var anims := anim_player.get_animation_list()
	if anims.is_empty():
		return ""
	var k := kind.to_lower()
	var picked := ""
	if k in ["idle", "stand", "站立"]:
		# 站立：优先 "idle"（但别选到 "idle_talking"/"idle_hitreact" 这类，先精确匹配结尾是 idle 的，退而求其次再包含）
		# ① 精确匹配以 idle 结尾的（如 Rig|Idle, Zombie|ZombieIdle, AnimalArmature|Idle）
		for a in anims:
			var l := a.to_lower()
			if l.ends_with("idle"):
				if not ("crouch" in l or "sitting" in l or "talking" in l or "hitreact" in l or "sword" in l or "pistol" in l or "spell" in l or "swim" in l):
					picked = a
					break
		# ② 若过滤太严格没挑到，再匹配任意以 idle 结尾的
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if l.ends_with("idle"):
					picked = a
					break
		# ③ 退而求其次，包含 idle 的
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "idle" in l and not ("hitreact" in l or "talking" in l):
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "idle" in l:
					picked = a
					break
	elif k in ["walk", "行走"]:
		# 行走：优先 "walk"，其次 "jog_fwd"，其次 "gallop"
		for a in anims:
			var l := a.to_lower()
			if "walk" in l:
				picked = a
				break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "jog_fwd" in l:
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "gallop" in l:
					picked = a
					break
	elif k in ["run", "奔跑"]:
		# 奔跑：优先 "run"，其次 "sprint"，其次 "gallop"
		for a in anims:
			var l := a.to_lower()
			if "run" in l:
				picked = a
				break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "sprint" in l:
					picked = a
					break
		if picked == "":
			for a in anims:
				var l := a.to_lower()
				if "gallop" in l:
					picked = a
					break

	if picked != "":
		var anim: Animation = anim_player.get_animation(picked)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR
	return picked

## 根据实体当前移动速度更新并播放动画
func _update_anim() -> void:
	if anim_player == null or not is_instance_valid(anim_player):
		return
	if _anim_idle == "" and _anim_walk == "" and _anim_run == "":
		_anim_idle = _pick_anim("idle")
		_anim_walk = _pick_anim("walk")
		_anim_run = _pick_anim("run")

	var speed := float(def.get("speed", 1.5)) * speed_mult
	var cur_speed := Vector2(velocity.x, velocity.z).length()
	var target_anim := ""
	if speed > 0.0 and cur_speed > speed * 0.55:
		target_anim = _anim_run if _anim_run != "" else (_anim_walk if _anim_walk != "" else _anim_idle)
	elif speed > 0.0 and cur_speed > speed * 0.15:
		target_anim = _anim_walk if _anim_walk != "" else _anim_idle
	else:
		target_anim = _anim_idle

	if target_anim == "":
		return
	if target_anim != current_anim:
		current_anim = target_anim
		anim_player.play(target_anim)

# ---- 行为 ----

func _physics_process(delta: float) -> void:
	if Net.connected and not Net.is_server:
		return  # 客户端镜像只做插值（net_apply）
	if dead:
		return
	life += delta
	attack_cd = maxf(0.0, attack_cd - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
	_lure_msg_cd = maxf(0.0, _lure_msg_cd - delta)

	# 和平难度：不追不咬
	var hostile: bool = def.get("hostile", false) and Game.difficulty != "peaceful"
	if kind == "faceling" and provoked:
		hostile = true
	if hostile and not dead:
		_growl_cd -= delta
		if _growl_cd <= 0.0:
			_growl_cd = randf_range(4.0, 9.0)
			_play_entity_growl(-4.0, 1.0)

	var p := _nearest_player()
	var behavior := str(def.get("behavior", "passive"))
	var speed := float(def.get("speed", 1.5)) * speed_mult

	# 夜晚限制
	if def.get("night_only", false):
		var lvl = get_tree().get_first_node_in_group("level")
		var night := bool(lvl.get_meta("is_night", false)) if lvl else true
		visible = night and not dead
		if not night:
			return

	match behavior:
		"passive", "npc", "faceling":
			_wander(delta, speed)
			if behavior == "faceling" and hostile and p and _dist(p) < float(def.get("aggro", 10)):
				_chase_player(p, speed)
				_try_attack(p)
		"smiler":
			# 维基原文：住暗处、一般不出来；被光源吸引——玩家手电亮着会凑近；
			# 把手电直直照它脸会激怒它；把亮着的东西扔出去可以把它引开。
			if p and hostile:
				var d := _dist(p)
				var player_lit := bool(p.get_meta("flash_on", false))
				var lure_node = _nearest_lit_drop(20.0)
				if lure_node != null:
					# 丢出去的光最重要
					var dl: float = global_position.distance_to(lure_node.global_position)
					if dl > 1.6:
						_chase_player(lure_node, speed * 1.05)
					else:
						_stand_still()
				elif player_lit and d < 13.0:
					if p.is_looking_at(global_position, 0.87) and d < 11.0:
						# 被照脸：激怒
						_chase_player(p, speed * 1.5)
						_try_attack(p)
					elif _is_lit_here():
						_move_to_dark(delta, speed)
					else:
						_chase_player(p, speed * 1.0)
						_try_attack(p)
				elif d < 4.5:
					# 黑暗里靠得太近
					_chase_player(p, speed * 1.35)
					_try_attack(p)
				elif _is_lit_here():
					_move_to_dark(delta, speed)
				else:
					_hide_in_dark(delta)
				# 直视掉理智
				if d < float(def.get("sanity_aura", 6)) and p.is_looking_at(global_position, 0.7):
					Game.add_stat("sanity", -float(def.get("sanity_dps", 3)) * delta * Game.diff_scale_sanity())
			else:
				_wander(delta, speed * 0.4)
		"angel":
			# 暗行者：你看它它不动；你移开视线它接近
			if p and hostile:
				var d := _dist(p)
				if p.is_looking_at(global_position, 0.55) and d < 14.0:
					_stand_still()
				elif d < float(def.get("aggro", 20)):
					_chase_player(p, speed)
					_try_attack(p)
			else:
				_wander(delta, speed * 0.3)
		"moth":
			# 雌蛾酸液会烧你；雄蛾只围着光转，碰你也没事
			if moth_female and p and hostile and _dist(p) < float(def.get("attack_r", 2.2)):
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_fly_to_light(delta, speed)
		"drift":
			if p and hostile and _dist(p) < float(def.get("aggro", 10)):
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_wander(delta, speed * 0.6)
		"chase":
			if p and hostile and _dist(p) < float(def.get("aggro", 18)):
				_chase_player(p, speed)
				_try_attack(p)
			else:
				_wander(delta, speed * 0.5)
		"mimic":
			# 窃皮者: 站立呼救，靠近时爆发追逐
			if p and hostile:
				var d := _dist(p)
				if d < 5.0:
					_chase_player(p, speed)
					_try_attack(p)
				elif d < float(def.get("aggro", 9)):
					_stand_still()
				else:
					_wander(delta, speed * 0.3)
			else:
				_wander(delta, speed * 0.3)
		"lurk":
			# Level 7 水下：缓慢接近泡在水里的人
			if p and hostile and p.get_meta("in_water", false):
				if _dist(p) < float(def.get("aggro", 26)):
					_chase_player(p, speed)
					_try_attack(p)
			else:
				_wander(delta, speed * 0.4)
		"horde":
			if p and hostile:
				var lvl = get_tree().get_first_node_in_group("level")
				var safe := false
				if lvl and lvl.has_method("is_safe_here"):
					safe = lvl.is_safe_here(global_position) or lvl.is_safe_here(p.global_position)
				if safe:
					_stand_still()
				else:
					_chase_player(p, speed * 1.05)
					_try_attack(p)
		"window":
			# 窗户：不动，盯着看它的人；够近就抓
			_stand_still()
			if p and hostile and _dist(p) < float(def.get("attack_r", 3.5)):
				_try_attack(p)
		"bonethief":
			# 骨盗：完全静止的捕食者，不追人。
			# 杀招是"对视去骨"——玩家在 12 米内并且视线朝向它时触发秒杀。
			# 一次只能锁定一个人：锁定后只对那一个人判定，别人看它没事。
			# 背对它、绕到它背后就安全。
			_stand_still()
			if not p:
				_bone_target = null
			else:
				var bd := _dist(p)
				# 25 米内显示引诱提示（占位音效用文字代替）
				if bd < 25.0 and _lure_msg_cd <= 0.0:
					_lure_msg_cd = 8.0
					var lure := "黑暗中传来一个熟悉的声音，在叫你的名字……" if L.current == "zh" else "A familiar voice calls your name from the dark..."
					Game.msg(lure, Color(0.8, 0.75, 0.5))
				# 还没锁定目标：找第一个看着自己眼睛的人
				if _bone_target == null:
					if hostile and bd < float(def.get("attack_r", 12.0)):
						if p.is_looking_at(global_position, 0.6):
							_bone_target = p
				# 已锁定：只对锁定的人生效
				if _bone_target != null and is_instance_valid(_bone_target) and not _bone_target.get_meta("spectator", false):
					var td := _dist(_bone_target)
					if td < float(def.get("attack_r", 12.0)):
						if _bone_target.is_looking_at(global_position, 0.6) and attack_cd <= 0.0:
							attack_cd = 2.0
							_bone_target.hurt(float(def.get("dmg", 999)) * Game.diff_scale_dmg(),
									def.get("name", ["", ""])[0])
					else:
						# 锁定目标背过了/绕到背后了，释放锁定
						_bone_target = null
				elif _bone_target != null and not is_instance_valid(_bone_target):
					_bone_target = null

	# 杰瑞的触碰快乐
	if def.get("jerry_touch", false) and p and _dist(p) < 1.3 and touch_cd <= 0.0:
		touch_cd = 12.0
		Game.add_stat("sanity", 90)
		Game.msg(L.t("jerry_touch"), Color(0.6, 0.9, 1.0))

	# 理智光环
	if def.get("sanity_aura", 0.0) > 0.0 and p and _dist(p) < float(def.get("sanity_aura", 0.0)) and hostile:
		Game.add_stat("sanity", -float(def.get("sanity_dps", 2.0)) * 0.35 * delta * Game.diff_scale_sanity())

	# 重力
	if not def.get("flying", false):
		if not is_on_floor():
			velocity.y -= 18.0 * delta
		else:
			velocity.y = -0.5
	else:
		velocity.y = 0
	move_and_slide()
	_update_anim()

func _dist(p: Node3D) -> float:
	return global_position.distance_to(p.global_position)

func _nearest_player() -> Node3D:
	var players = get_tree().get_nodes_in_group("player")
	var best = null
	var bd := 1e9
	for pl in players:
		if pl.get_meta("spectator", false):
			continue
		var d := _dist(pl)
		if d < bd:
			bd = d
			best = pl
	return best

func _chase_player(p: Node3D, speed: float) -> void:
	if not _spotted_player:
		_spotted_player = true
		_play_entity_growl(1.0, 1.15)
	target = p
	var dir := (p.global_position - global_position)
	dir.y = 0
	if dir.length() > 0.01:
		dir = dir.normalized()
		# 简单避障：正面被挡则侧移
		if not _path_clear(dir):
			dir = dir.rotated(Vector3.UP, PI / 3.0)
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.12)

func _try_attack(p) -> void:
	if attack_cd > 0.0:
		return
	if _dist(p) > float(def.get("attack_r", 1.6)):
		return
	attack_cd = 1.25
	var dmg := float(def.get("dmg", 10)) * Game.diff_scale_dmg()
	if dmg > 0.0:
		p.hurt(dmg, def.get("name", ["", ""])[0])
		if def.get("infect", 0.0) > 0.0:
			Game.infection = clampf(Game.infection + float(def.get("infect", 0.0)), 0.0, 100.0)
			Game.msg(L.t("infected"), Color(1.0, 0.5, 0.5))

func _wander(delta: float, speed: float) -> void:
	wander_wait -= delta
	if wander_wait <= 0.0 or global_position.distance_to(wander_to) < 1.2:
		wander_wait = randf_range(2.0, 6.0)
		var lvl = get_tree().get_first_node_in_group("level")
		if lvl and lvl.has_meta("walk_points"):
			var pts: Array = lvl.get_meta("walk_points")
			if not pts.is_empty():
				wander_to = pts[randi() % pts.size()]
				return
		wander_to = global_position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))
	var dir := (wander_to - global_position)
	dir.y = 0
	if dir.length() > 0.5:
		dir = dir.normalized()
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.08)
	else:
		velocity.x = 0
		velocity.z = 0

func _stand_still() -> void:
	velocity.x = 0
	velocity.z = 0

func _hide_in_dark(_delta: float) -> void:
	_stand_still()

func _is_lit_here() -> bool:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl and lvl.has_method("is_lit"):
		return lvl.is_lit(global_position)
	return false

func _nearest_lit_drop(range_d: float):
	var best = null
	var bd := range_d
	for n in get_tree().get_nodes_in_group("light_drops"):
		if n is Node3D:
			var d: float = global_position.distance_to((n as Node3D).global_position)
			if d < bd:
				bd = d
				best = n
	return best

var _dark_target := Vector3.INF

## 骨盗：一次只能锁定一个目标（去骨）。锁定后只对这个人生效，
## 其他人哪怕对视也没事。
var _bone_target: Node3D = null
## 引诱提示冷却，避免每帧刷屏
var _lure_msg_cd := 0.0
var _growl_cd := 0.0
var _spotted_player := false

func _base_growl_pitch() -> float:
	match kind:
		"bone_thief": return 0.55
		"dog": return 1.25
		"partygoer": return 1.0
		_: return 0.85

func _play_entity_growl(vol_db := 0.0, pitch_mult := 1.0) -> void:
	var p := _nearest_player()
	if p == null:
		return
	if global_position.distance_to(p.global_position) > 60.0:
		return
	var sound := "entity/growl_" + str(randi_range(1, 5))
	var pitch := _base_growl_pitch() * pitch_mult * randf_range(0.95, 1.05)
	Audio.play_world(sound, global_position, vol_db, pitch)

func _move_to_dark(delta: float, speed := 1.2) -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl == null or not lvl.get("walk_pts") is Array or (lvl.walk_pts as Array).is_empty():
		_stand_still()
		return
	if _dark_target == Vector3.INF or global_position.distance_to(_dark_target) < 1.2 or randf() < delta * 0.25:
		# 挑一个离所有灯都挺远的点
		var best := global_position
		var best_score := 8.0
		for i in range(14):
			var c: Vector3 = lvl.walk_pts[(lvl.rng as RandomNumberGenerator).randi() % (lvl.walk_pts as Array).size()]
			if c.distance_to(global_position) > 30.0:
				continue
			var score := 999.0
			for lp in lvl.light_pts:
				score = minf(score, c.distance_to(lp))
			if score > best_score:
				best_score = score
				best = c
		_dark_target = best
	var dir := _dark_target - global_position
	dir.y = 0
	if dir.length() > 0.01:
		dir = dir.normalized()
		velocity.x = dir.x * speed * 0.9
		velocity.z = dir.z * speed * 0.9
		rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 0.1)

func _fly_to_light(delta: float, speed: float) -> void:
	var lvl = get_tree().get_first_node_in_group("level")
	var light_pts: Array = []
	if lvl and lvl.has_meta("light_points"):
		light_pts = lvl.get_meta("light_points")
	if light_pts.is_empty():
		_wander(delta, speed * 0.5)
		return
	# 找最近光源，绕圈
	var best := Vector3.ZERO
	var bd := 1e9
	for lp in light_pts:
		var d := global_position.distance_to(lp)
		if d < bd:
			bd = d
			best = lp
	var t := Time.get_ticks_msec() / 1000.0
	var orbit := best + Vector3(cos(t * 1.4 + float(get_index())) * 1.4, -0.6, sin(t * 1.4 + float(get_index())) * 1.4)
	var dir := (orbit - global_position)
	velocity = dir.normalized() * speed if dir.length() > 0.3 else Vector3.ZERO
	# 雌性偶尔吐酸：站在灯下太久会挨一口
	var p := _nearest_player()
	if p and _dist(p) < float(def.get("attack_r", 2.2)) and attack_cd <= 0.0:
		attack_cd = 3.0
		p.hurt(float(def.get("dmg", 6)) * Game.diff_scale_dmg(), def.get("name", ["x", "x"])[1])

func _path_clear(dir: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.8, 0),
		global_position + Vector3(0, 0.8, 0) + dir * 1.2, Geom.LAYER_WORLD, [self])
	return space.intersect_ray(q).is_empty()

# ---- 受击 ----

func hurt(dmg: float, _from = null) -> void:
	if dead:
		return
	hp -= dmg
	if kind == "faceling":
		provoked = true
	_play_entity_growl(2.0, 1.25)
	if hp <= 0.0:
		die()

func splash_almond() -> void:
	# 杏仁水迸溅：驱散大多数，杀死一部分
	if not def.get("hostile", false):
		return
	if def.get("almond_kill", false) and randf() < 0.45:
		die()
	else:
		_repel(12.0)

func die() -> void:
	_play_entity_growl(0.0, 0.75)
	dead = true
	visible = false
	set_physics_process(false)
	await get_tree().create_timer(0.4).timeout
	queue_free()

func _repel(dist: float) -> void:
	var p := _nearest_player()
	if p == null:
		return
	var dir := (global_position - p.global_position)
	dir.y = 0
	dir = dir.normalized() * dist
	var lvl = get_tree().get_first_node_in_group("level")
	if lvl and lvl.has_meta("walk_points"):
		var pts: Array = lvl.get_meta("walk_points")
		var best := global_position
		var bd := 0.0
		for i in range(10):
			var c: Vector3 = pts[randi() % pts.size()]
			var d := c.distance_to(p.global_position)
			if d > bd:
				bd = d
				best = c
		global_position = best
	else:
		global_position += dir

# ---- 互动 ----

func ilabel(_p) -> String:
	if def.get("trader", false):
		return L.t("interact_trader") + " · " + e_name(kind)
	if def.get("humanoid", false) and not def.get("hostile", false):
		return L.t("interact_talk") + " · " + e_name(kind)
	return e_name(kind)

func interact(_p) -> void:
	if def.get("trader", false):
		get_tree().call_group("ui", "open_trade", trade_key, e_name(kind))

# ---- 网络镜像 ----

func net_apply(pos: Vector3, _yaw: float, _st: int) -> void:
	global_position = global_position.lerp(pos, 0.35)
	rotation.y = lerp_angle(rotation.y, _yaw, 0.35)
