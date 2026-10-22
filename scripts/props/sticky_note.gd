extends Node3D
## 便签（预制场景 scenes/props/sticky_note.tscn 的根脚本）。
##
## 变体模式：**几何固定**（黄色小方纸 0.26×0.26×0.008），文字是运行时数据。
## 纸片烘进场景；文字标签由 `apply_text()` 在实例化后生成。
##
## 文字本身也可以直接在编辑器里改场景里的 Label3D，不必走脚本 ——
## 两者都支持：场景里有 NameLabel 就复用，没有才新建。

var note_text := ""

func apply_text(t: String) -> void:
	note_text = t
	var l := get_node_or_null("NameLabel") as Label3D
	if l == null:
		l = Props.make_label3d(t, 24, Color(0.15, 0.12, 0.1))
		l.name = "NameLabel"
		add_child(l)
	l.position = Vector3(-0.11, 0.1, 0.008)
	l.font_size = 24
	l.pixel_size = 0.0012
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = 200
	l.text = t
