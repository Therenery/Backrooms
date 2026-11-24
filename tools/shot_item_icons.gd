extends SceneTree
## 把 realistic/ 下的图标拼成一张深色底检查图，输出 F:/__AI__/tmp/icons_test/sheet.png

const DIR := "res://assets/ui/icons/realistic"
const NAMES := [
	"water", "food", "bandage", "pills", "flashlight", "battery", "key",
	"gas_mask", "rope", "crowbar", "extinguisher", "paper", "camera",
	"walkie_talkie", "toxic_gas", "steel_door", "skull",
	"materials", "cloth", "knife", "clock", "backpack", "coin",
]

func _initialize() -> void:
	var cols := 6
	var cell := 128
	var pad := 8
	var rows := int(ceil(float(NAMES.size()) / float(cols)))
	var w := cols * (cell + pad) + pad
	var h := rows * (cell + pad) + pad
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.043, 0.051, 0.050, 1.0))
	for i in range(NAMES.size()):
		var p := ProjectSettings.globalize_path(DIR + "/item_" + str(NAMES[i]) + ".png")
		var img := Image.load_from_file(p)
		if img == null:
			print("MISS ", NAMES[i])
			continue
		img.convert(Image.FORMAT_RGBA8)
		img.resize(cell, cell, Image.INTERPOLATE_LANCZOS)
		var x := pad + (i % cols) * (cell + pad)
		var y := pad + int(i / cols) * (cell + pad)
		out.blend_rect(img, Rect2i(0, 0, cell, cell), Vector2i(x, y))
		# 1px 格线
		for k in range(cell):
			out.set_pixel(x + k, y, Color(0.15, 0.16, 0.15, 1))
			out.set_pixel(x, y + k, Color(0.15, 0.16, 0.15, 1))
	DirAccess.make_dir_recursive_absolute("F:/__AI__/tmp/icons_test")
	out.save_png("F:/__AI__/tmp/icons_test/sheet.png")
	print("SHEET ", w, "x", h)
	quit()
