extends SceneTree

# 列出模型自带的动画名，用来挑 idle 循环动画。
const NAMES := [
	"res://assets/models/imported/user/user_faceling.glb",
	"res://assets/models/imported/user/user_wretch.glb",
	"res://assets/models/imported/user/user_dog.glb",
	"res://assets/models/imported/user/user_bone_thief.glb",
]

func _init() -> void:
	for p in NAMES:
		var ps := load(p)
		if ps == null:
			print("LOADFAIL ", p)
			continue
		var n: Node = ps.instantiate()
		root.add_child(n)
		var ap := _find_ap(n)
		if ap == null:
			print("NOAP ", p.get_file())
		else:
			var names := ap.get_animation_list()
			print("ANIMS ", p.get_file(), " n=", names.size(), " -> ", ", ".join(names))
		n.queue_free()
	quit()

func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var r := _find_ap(c)
		if r != null:
			return r
	return null
