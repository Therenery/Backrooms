extends SceneTree
## 把 user:// 下的 L5 截图压成 1920 宽的 JPEG，落到 F:\__AI__\tmp\l5jpg\。
## 之后由 PowerShell 复制到天翼云盘。WSL 里没有 PIL / ImageMagick，
## 借 Godot 自己的 Image 做缩放最省事。
##   godot --headless --path . --script res://tools/_shot_export.gd

const NAMES := ["shot_L5", "shot_L5_hall", "shot_L5_lobby",
	"shot_L5_corridor", "shot_L5_door", "shot_L5_wall"]
const LABELS := ["1-出生点-大堂", "2-大堂全景", "3-大堂反向",
	"4-客房走廊", "5-客房门", "6-墙面细节"]
const OUT_DIR := "F:/__AI__/tmp/l5jpg/"

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	for i in range(NAMES.size()):
		var src := ProjectSettings.globalize_path("user://" + NAMES[i] + ".png")
		var img := Image.load_from_file(src)
		if img == null:
			print("EXPORT 缺图 ", src)
			continue
		img.resize(1920, 1200, Image.INTERPOLATE_LANCZOS)
		var err := img.save_jpg(OUT_DIR + LABELS[i] + ".jpg", 0.90)
		print("EXPORT ", LABELS[i], " err=", err)
	quit()
