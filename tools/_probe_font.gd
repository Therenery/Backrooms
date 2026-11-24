extends SceneTree
## 临时探针：检查像素字体缺字。

func _initialize() -> void:
	var f: Font = load("res://assets/fonts/ArkPixel12-Mono.ttf")
	print("FONT ", f)
	if f == null:
		quit()
		return
	var s := "然即然后立即自然虽然既然即使点击一个按键然后按下新键鼠标也行取消。低理智屏幕特效阴影胶片颗粒与暗角新手引导字幕画质档位亮度伽马视场角主音量音乐音效环境界面应用重置关闭语言操作显示音频本终端为野外记录仪的内置配置程序改动立即生效时写盘绑定点右格后按新键按取消次录制渲染后端档位若出现掉帧先把降到再关与两项对帧率影响最大分辨率垂直同步由启动器控制在此页"
	var miss := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if not f.has_char(c):
			miss += s.substr(i, 1)
	print("MISSING[", miss, "] n=", miss.length())
	quit()
