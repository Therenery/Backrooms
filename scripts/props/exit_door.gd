extends Area3D
## 出口门（预制场景 scenes/props/exit_door.tscn 的根脚本）。
##
## 重构说明：抽自 props.gd 的内部类 ExitDoor（内部类没法作为独立脚本存进 .tscn）。
##
## **几何固定在场景里**（门框 3 块 + 门板 + 碰撞体），
## 风格只影响**门板颜色 + 附加标签**，所以那些由 `apply_style()` 在实例化后设
## —— 这就是 `@export` 变体模式：一个场景覆盖 13 种门。

## 风格 -> 门板颜色（与原实现逐字一致）
const STYLE_COLORS := {
	"metal": Color(0.42, 0.45, 0.50),
	"wood": Color(0.32, 0.20, 0.12),
	"staff": Color(0.35, 0.42, 0.35),
	"house": Color(0.50, 0.22, 0.30),
	"glyph": Color(0.28, 0.26, 0.24),
	"stall": Color(0.85, 0.55, 0.60),
	"iron": Color(0.25, 0.12, 0.08),
	"cave": Color(0.35, 0.32, 0.30),
	"train": Color(0.75, 0.35, 0.25),
	"glass": Color(0.6, 0.8, 0.85),
	"gate": Color(0.55, 0.6, 0.7),
	"poolslide": Color(0.4, 0.7, 0.9),
	"library": Color(0.5, 0.38, 0.22),
	"wish": Color(0.9, 0.75, 0.95),
}

@export var style := "metal"
@export var target := ""
@export var locked_key := ""

var glyphs := ""
var leaf_mat: Material = null
var frame_mat: Material = null
## 出口线索：门楣上一块很小的冷色字，走近才淡入；外加每 4 秒一声门轴。
## 不加光源——一层可能有几十扇门，光源会把光照预算吃光。
var _cue: Label3D = null
var _cue_cd := 0.0
var _cue_tick := 0.0
var _player: Node3D = null
const CUE_M := 9.0
const CUE_NEAR_M := 4.5

func _ready() -> void:
	add_to_group("exit_doors")
	_ensure_cue()
	_refresh_cue_text()

## 门楣标记按需创建：apply_style() 可能在节点入树之前就被调用。
func _ensure_cue() -> void:
	if _cue != null and is_instance_valid(_cue):
		return
	_cue = Props.make_label3d("", 24, Color(0.62, 0.86, 0.74, 0.9))
	_cue.name = "ExitCue"
	_cue.position = Vector3(0, 2.35, 0)
	_cue.outline_size = 6
	_cue.outline_modulate = Color(0, 0, 0, 0.85)
	_cue.visible = false
	add_child(_cue)

func _refresh_cue_text() -> void:
	if _cue == null:
		return
	if target == "":
		_cue.text = ""
	elif Levels.get_def(target).size() > 0:
		_cue.text = "▸ " + Levels.title_of(target)
	else:
		_cue.text = "▸ " + target

## 按 style 设门板颜色与标签。实例化后调一次。
func apply_style(rng: RandomNumberGenerator = null) -> void:
	var leaf := get_node_or_null("Leaf") as MeshInstance3D
	if leaf != null:
		var c: Color = STYLE_COLORS.get(style, Color(0.45, 0.47, 0.5))
		leaf.material_override = Geom.plain_material("doorleaf:" + str(style), c, 0.85)
	# 标签：先清掉旧的（允许重复调用）
	for c2 in get_children():
		if c2 is Label3D:
			c2.free()
	if style == "glyph" and rng != null:
		glyphs = Props.glyph_text(rng, 3)
	if glyphs != "":
		var g := Props.make_label3d(glyphs, 48, Color(0.85, 0.75, 0.5))
		g.name = "GlyphLabel"
		g.position = Vector3(0, 2.65, 0)
		add_child(g)
	# 厕所隔间门上的 "WC" 牌
	if style == "stall":
		var st2 := Props.make_label3d("WC", 26, Color(0.9, 0.9, 0.9))
		st2.name = "WcLabel"
		st2.position = Vector3(0, 2.45, 0.12)
		add_child(st2)
	# 员工通道的 "STAFF ONLY" 牌
	if style == "staff":
		var st := Props.make_label3d("STAFF ONLY", 22, Color(0.8, 0.3, 0.25))
		st.name = "StaffLabel"
		st.position = Vector3(0, 2.2 * 0.62, -0.16 * 0.5 - 0.02)
		add_child(st)
	# 门楣出口标记：apply_style 可能早于 _ready，先建好再刷文案
	_ensure_cue()
	_refresh_cue_text()

## 靠近出口时的线索：门楣字淡入 + 轻门轴声。频率压到 5Hz，
## 一扇门每秒只做一次距离判断，几十扇门也不会变成负担。
func _process(delta: float) -> void:
	if _cue == null or not is_instance_valid(_cue):
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			return
	_cue_tick -= delta
	if _cue_tick > 0.0:
		return
	_cue_tick = 0.2
	var d := global_position.distance_to(_player.global_position)
	var has_target := _cue.text != ""
	if has_target and d < CUE_NEAR_M:
		_cue.visible = true
		# 越近越清楚，但封顶 0.92，别抢 HUD 的注意力
		_cue.modulate.a = clampf(1.0 - d / CUE_NEAR_M, 0.30, 0.92)
	else:
		_cue.visible = false
	if has_target and d < CUE_M:
		_cue_cd -= 0.2
		if _cue_cd <= 0.0:
			_cue_cd = randf_range(3.6, 5.5)
			var v := lerpf(-24.0, -13.0, clampf(1.0 - d / CUE_M, 0.0, 1.0))
			Audio.play_world("world/creak_" + str(randi_range(1, 3)),
				global_position + Vector3(0, 1.0, 0), v, randf_range(0.9, 1.05))

func ilabel(_p) -> String:
	if locked_key != "":
		# 锁着的门直接说清要哪一层的钥匙：只写"需要层级钥匙"等于让玩家
		# 回头把整层再翻一遍，是明确卡点。
		var kn := Levels.title_of(locked_key)
		if kn == "":
			kn = locked_key
		return L.t("interact_door") + " · " + L.tf("interact_door_locked_lv", [kn])
	var t2 := L.t("interact_door")
	if target != "" and Levels.get_def(target).size() > 0:
		t2 += " → " + Levels.title_of(target)
	return t2

func interact(p) -> void:
	if locked_key != "":
		var idx: int = p.find_item_meta("level_key", "level", locked_key)
		if idx < 0:
			Audio.play_ui("error")
			Game.msg(L.t("interact_door_locked"), Color(1, 0.7, 0.5))
			return
		if str(p.flat_item(idx).get("meta", {}).get("level", "")) != locked_key:
			Audio.play_ui("error")
			Game.msg(L.t("interact_door_wrongkey"), Color(1, 0.7, 0.5))
			return
		p.take_at(idx, 1)
	Audio.play_world("door/open_" + str(randi_range(1, 2)), global_position)
	get_tree().call_group("game", "request_travel", target, "door")
