extends SceneTree
## 生成 default_bus_layout.tres（音频总线骨架）。
##
## 手写 .tres 的总线效果序列化格式容易出错，这里用 AudioServer 建一遍再存盘，
## 保证 Godot 自己读得懂。
##
##   godot --headless --path . --script res://tools/gen_bus_layout.gd
##
## 总线结构：
##   Master
##   ├─ Music
##   ├─ SFX ── SFX_Muffled（被墙挡住 / 隔层的声源走这条，带低通）
##   ├─ Ambience
##   └─ UI
## SFX 与 Ambience 各带一条混响，运行时由 audio.gd 按层级声学改参数。

const OUT := "res://default_bus_layout.tres"

func _process(_delta: float) -> bool:
	AudioServer.set_bus_count(6)
	var names := ["Master", "Music", "SFX", "SFX_Muffled", "Ambience", "UI"]
	AudioServer.set_bus_name(0, names[0])
	AudioServer.set_bus_volume_db(0, 0.0)
	for i in range(1, names.size()):
		AudioServer.set_bus_name(i, names[i])
		AudioServer.set_bus_send(i, "Master")
		AudioServer.set_bus_volume_db(i, 0.0)
	AudioServer.set_bus_send(3, "SFX")
	# 重复运行时先摘掉旧效果，否则每跑一次就多叠一层混响/低通
	for i in names.size():
		for j in range(AudioServer.get_bus_effect_count(i) - 1, -1, -1):
			AudioServer.remove_bus_effect(i, j)

	var rev_sfx := AudioEffectReverb.new()
	rev_sfx.room_size = 0.22
	rev_sfx.damping = 0.58
	rev_sfx.spread = 0.6
	rev_sfx.dry = 1.0
	rev_sfx.wet = 0.10
	rev_sfx.predelay_msec = 12.0
	rev_sfx.hipass = 0.10
	AudioServer.add_bus_effect(2, rev_sfx)

	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 720.0
	lp.resonance = 0.65
	AudioServer.add_bus_effect(3, lp)

	var rev_amb := AudioEffectReverb.new()
	rev_amb.room_size = 0.30
	rev_amb.damping = 0.50
	rev_amb.spread = 0.7
	rev_amb.dry = 1.0
	rev_amb.wet = 0.06
	rev_amb.predelay_msec = 16.0
	rev_amb.hipass = 0.08
	AudioServer.add_bus_effect(4, rev_amb)

	var layout := AudioServer.generate_bus_layout()
	var err := ResourceSaver.save(layout, OUT)
	print("saved ", OUT, " err=", err)
	quit(0)
	return true
