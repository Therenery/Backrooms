extends RefCounted
## 图标总表：所有 UI 图标的路径、物品映射、取图缓存都集中在这里。
##
## 为什么单独一个文件：
##   - 图标路径只能在这里出现一次，别处一律用 Icons.game_tex("key") 之类取；
##   - 物品 id -> 图标 的映射是游戏数据的一部分，改一处全界面生效（背包/快捷栏/提示）；
##   - 加载过的 Texture2D 缓存住，HUD 每帧刷新也不会反复读盘。
##
## 素材许可：
##   realistic/ 是本项目用 Godot 渲染的程序化 3D 图标，无第三方授权要求。
##   game_icons/ 来自 game-icons.net，CC BY 3.0，必须署名（见 assets/ui/icons/MANIFEST.md）。
##   ui/ 来自 Kenney，CC0，不强制署名。

const GAME_DIR := "res://assets/ui/icons/game_icons/"
const REAL_DIR := "res://assets/ui/icons/realistic/"
const UI_DIR := "res://assets/ui/icons/ui/"

## 写实图标：物品栏、快捷栏、拖放预览用这一套（透明底、全彩，不再染色）。
## 键与 GAME 里的物品键一致；找不到时自动退回 game_icons 的单色图。
const REAL := {
	"water": "item_water.png",
	"food": "item_food.png",
	"bandage": "item_bandage.png",
	"pills": "item_pills.png",
	"flashlight": "item_flashlight.png",
	"battery": "item_battery.png",
	"key": "item_key.png",
	"gas_mask": "item_gas_mask.png",
	"rope": "item_rope.png",
	"crowbar": "item_crowbar.png",
	"extinguisher": "item_extinguisher.png",
	"paper": "item_paper.png",
	"camera": "item_camera.png",
	"walkie_talkie": "item_walkie_talkie.png",
	"toxic_gas": "item_toxic_gas.png",
	"steel_door": "item_steel_door.png",
	"skull": "item_skull.png",
	"materials": "item_materials.png",
	"cloth": "item_cloth.png",
	"knife": "item_knife.png",
	"clock": "item_clock.png",
	"backpack": "item_backpack.png",
	"coin": "item_coin.png",
	"almond": "item_almond.png",
}

## game-icons.net：白色单色图，直接用 modulate 上色（交互提示、HUD 状态图标）
const GAME := {
	"status_life": "status_life.png",
	"status_hunger": "status_hunger.png",
	"status_sanity": "status_sanity.png",
	"status_stamina": "status_stamina.png",
	"flashlight": "item_flashlight.png",
	"battery": "item_battery.png",
	"key": "item_key.png",
	"bandage": "item_bandage.png",
	"water": "item_water.png",
	"walkie_talkie": "item_walkie_talkie.png",
	"gas_mask": "item_gas_mask.png",
	"skull": "item_skull.png",
	"crowbar": "item_crowbar.png",
	"rope": "item_rope.png",
	"extinguisher": "item_extinguisher.png",
	"paper": "item_paper.png",
	"camera": "item_camera.png",
	"toxic_gas": "item_toxic_gas.png",
	"steel_door": "item_steel_door.png",
	"pills": "item_pills.png",
}

## Kenney UI 包：同样是白色单色图（CC0）
const UI := {
	"arrow_up": "kenney_arrowUp.png",
	"arrow_down": "kenney_arrowDown.png",
	"arrow_left": "kenney_arrowLeft.png",
	"arrow_right": "kenney_arrowRight.png",
	"checkmark": "kenney_checkmark.png",
	"cross": "kenney_cross.png",
	"exclamation": "kenney_exclamation.png",
	"information": "kenney_information.png",
	"question": "kenney_question.png",
	"warning": "kenney_warning.png",
	"gear": "kenney_gear.png",
	"home": "kenney_home.png",
	"door": "kenney_door.png",
	"locked": "kenney_locked.png",
	"unlocked": "kenney_unlocked.png",
	"menu_grid": "kenney_menuGrid.png",
	"pause": "kenney_pause.png",
	"power": "kenney_power.png",
	"star": "kenney_star.png",
	"target": "kenney_target.png",
	"trashcan": "kenney_trashcan.png",
	"save": "kenney_save.png",
	"plus": "kenney_plus.png",
	"minus": "kenney_minus.png",
}

## 血条九宫格切片（Kenney RPG 扩展，CC0）
const BAR_BACK := UI_DIR + "rpg_barBack_horizontalMid.png"
const BAR_RED_LEFT := UI_DIR + "rpg_barRed_horizontalLeft.png"
const BAR_RED_MID := UI_DIR + "rpg_barRed_horizontalMid.png"
const BAR_RED_RIGHT := UI_DIR + "rpg_barRed_horizontalRight.png"

## 物品 id -> 图标键。只写"跟 kind 默认值不一样"或需要精确对应的条目。
const ITEM_ICONS := {
	# 饮品
	"almond": "almond", "super_almond": "almond", "thermos_almond": "almond", "thermos": "almond",
	"cashew": "water",
	"liquid_pain": "toxic_gas", "lucky_soy": "water", "water_bottle": "water",
	"huoxiang": "water",
	"bottle_empty": "water", "alcohol": "water",
	# 食物 / 医疗
	"bandage": "bandage", "royal": "food", "ration": "food",
	"warpberries": "food", "fruit": "food", "can_empty": "food",
	# 工具 / 照明
	"flashlight": "flashlight", "glowstick": "flashlight", "lighter": "flashlight",
	"fire_ext": "extinguisher", "fire_axe": "crowbar", "knife": "knife",
	"sprayer": "extinguisher", "smiler_spray": "toxic_gas", "squirt": "water",
	"radio": "walkie_talkie", "paint_can": "food",
	"spray_red": "extinguisher", "spray_blue": "extinguisher",
	"alarm_clock": "clock", "alarm_clock_battery": "clock",
	"chalk": "paper", "marker": "paper", "paper_pen": "paper", "pen": "paper",
	"paper_note": "paper", "sticky_note": "paper", "notebook_item": "paper",
	"paper_crane": "paper", "paper_ball": "paper", "news_old": "paper",
	"toilet_paper": "paper", "cig_butt": "paper", "crafting_kit": "materials",
	# 钥匙 / 电子
	"level_key": "key", "house_keys": "key",
	"phone": "camera", "tablet": "camera", "laptop": "camera",
	"obj93": "camera", "backos": "camera", "battery_aa": "battery",
	# 危险品 / 材料
	"firesalt": "toxic_gas", "gunpowder": "toxic_gas", "dynamite": "toxic_gas",
	"blasting_cap": "toxic_gas", "almond_bomb": "toxic_gas", "gasoline": "toxic_gas",
	"ink": "materials",
	"cloth": "cloth", "plastic": "materials", "electronics": "materials",
	"wood": "materials", "nails": "materials",
	# 容器 / 杂物
	"satchel": "backpack", "waist_bag": "backpack", "suitcase": "backpack",
	"backpack": "backpack", "wallet": "backpack", "presses": "coin",
	# 其它明确对应
	"gas_mask": "gas_mask", "pills": "pills", "rope": "rope",
	"skull": "skull", "battery": "battery",
}

## kind -> 图标键（物品没在 ITEM_ICONS 里时用）
const KIND_ICONS := {
	"drink": "water",
	"food": "food",
	"key": "key",
	"device": "camera",
	"throw": "toxic_gas",
	"tool": "flashlight",
	"material": "materials",
	"misc": "paper",
	"container": "backpack",
}

## shape -> 图标键（kind 也没命中时的兜底；空字符串表示"没有图标，用色块"）
const SHAPE_ICONS := {
	"bottle": "water",
	"key": "key",
	"device": "camera",
	"tool": "flashlight",
	"can": "food",
	"flat": "paper",
	"paper": "paper",
	"news": "paper",
	"box": "materials",
	"coin": "coin",
	"knife": "knife",
	"clock": "clock",
	"spray": "extinguisher",
	"thermos": "water",
	"battery": "battery",
	"pen": "paper",
}

## 交互目标的 label_key -> UI 图标键。props.gd 的通用道具都带 label_key，
## 用它比猜中文文案可靠（换语言也不会失效）。
const LABEL_ICONS := {
	"interact_door": "door",
	"interact_door_wood": "door",
	"interact_gate": "door",
	"interact_open": "door",
	"interact_door_locked": "locked",
	"interact_door_wrongkey": "locked",
	"interact_craft": "gear",
	"interact_computer": "power",
	"interact_terminal": "power",
	"interact_boiler": "power",
	"interact_trader": "star",
	"interact_talk": "question",
	"interact_stairs": "arrow_up",
	"interact_stairs_down": "arrow_down",
	"interact_elevator": "arrow_up",
	"interact_dive": "arrow_down",
	"interact_hole": "arrow_down",
	"interact_car": "target",
	"interact_vending": "star",
	"interact_shelf": "menu_grid",
	"interact_bed": "home",
	"interact_sign": "information",
	"interact_fountain": "water",
	"interact_fridge": "menu_grid",
	"interact_road": "arrow_right",
	"interact_signs": "arrow_right",
	"interact_tower": "arrow_up",
	"interact_window": "target",
	"interact_ext": "extinguisher",
	"interact_sewer": "arrow_down",
	"interact_ladder": "arrow_up",
	"interact_pickup": "plus",
}

## 场景脚本名 -> UI 图标键（没有 label_key 的专用脚本走这里）
const SCRIPT_ICONS := {
	"exit_door": "door",
	"computer": "power",
	"crafting_table": "gear",
	"bed": "home",
	"vending": "star",
	"shelf": "menu_grid",
	"sign": "information",
	"sewer_grate": "arrow_down",
	"sewer_ladder": "arrow_up",
	"ext_mount": "extinguisher",
	"entity": "question",
	"pickup": "plus",
}

static var _cache := {}
static var _scaled := {}

# ---------------------------------------------------------------- 路径与取图

static func game_path(key: String) -> String:
	var f := str(GAME.get(key, ""))
	return GAME_DIR + f if f != "" else ""

static func real_path(key: String) -> String:
	var f := str(REAL.get(key, ""))
	return REAL_DIR + f if f != "" else ""

static func ui_path(key: String) -> String:
	var f := str(UI.get(key, ""))
	return UI_DIR + f if f != "" else ""

## 统一入口：路径为空或资源缺失时返回 null，调用方自己决定退回色块。
static func tex(path: String) -> Texture2D:
	if path == "":
		return null
	if _cache.has(path):
		return _cache[path] as Texture2D
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_cache[path] = t
	return t

static func game_tex(key: String) -> Texture2D:
	return tex(game_path(key))

static func real_tex(key: String) -> Texture2D:
	return tex(real_path(key))

static func ui_tex(key: String) -> Texture2D:
	return tex(ui_path(key))

## 缩到指定像素的副本。Button.icon 会按原图尺寸画（100/256px 太大），
## 所以按钮上的图标统一走这里，缩放结果缓存住。
static func scaled(path: String, px: int) -> Texture2D:
	if path == "":
		return null
	var k := path + "@" + str(px)
	if _scaled.has(k):
		return _scaled[k] as Texture2D
	var t := tex(path)
	if t == null:
		return null
	var img := t.get_image()
	if img == null:
		_scaled[k] = t
		return t
	img = img.duplicate()
	img.resize(px, px, Image.INTERPOLATE_LANCZOS)
	var out := ImageTexture.create_from_image(img)
	_scaled[k] = out
	return out

static func ui_tex_scaled(key: String, px: int) -> Texture2D:
	return scaled(ui_path(key), px)

static func game_tex_scaled(key: String, px: int) -> Texture2D:
	return scaled(game_path(key), px)

## 1x1 纯白贴图：给"没有图标的物品"当色块用（配合 modulate 染色）。
static func white_tex() -> Texture2D:
	var k := "white@1"
	if _scaled.has(k):
		return _scaled[k] as Texture2D
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var t := ImageTexture.create_from_image(img)
	_scaled[k] = t
	return t

## 给按钮挂图标（只给语义明确的按钮用：关闭/返回/确认/设置/存档/警告）。
static func apply_button_icon(b: Button, key: String, px := 16,
		col := Color(0.91, 0.77, 0.42)) -> void:
	var t := ui_tex_scaled(key, px)
	if t == null:
		t = game_tex_scaled(key, px)
	if t == null:
		return
	b.icon = t
	b.expand_icon = false
	b.add_theme_constant_override("h_separation", 8)
	b.add_theme_color_override("icon_normal_color", col)
	b.add_theme_color_override("icon_hover_color", Color(1, 0.94, 0.78))
	b.add_theme_color_override("icon_pressed_color", Color(1, 1, 1))
	b.add_theme_color_override("icon_disabled_color", Color(col.r, col.g, col.b, 0.4))

# ---------------------------------------------------------------- 物品图标

## 物品 id -> 图标键；返回 "" 表示这个物品没有对应图标（调用方用色块）。
static func item_key(id: String) -> String:
	if ITEM_ICONS.has(id):
		return str(ITEM_ICONS[id])
	var d: Dictionary = Items.get_def(id)
	if d.is_empty():
		return ""
	var k := str(d.get("kind", ""))
	if KIND_ICONS.has(k):
		return str(KIND_ICONS[k])
	return str(SHAPE_ICONS.get(str(d.get("shape", "")), ""))

static func item_tex(id: String) -> Texture2D:
	var k := item_key(id)
	var t := real_tex(k)
	return t if t != null else game_tex(k)

## 格子里的短名：超过 6 个字就截断，避免小格子里的长名字压到隔壁。
static func short_name(id: String, limit := 6) -> String:
	var s := Items.name_of(id)
	if s.length() > limit:
		return s.substr(0, limit - 1) + "…"
	return s

## 写实图标是全彩的，不能染色；只有退回单色图标的物品才按物品色上色。
static func item_color(id: String) -> Color:
	if REAL.has(item_key(id)):
		return Color.WHITE
	var c: Color = Items.get_def(id).get("color", Color(0.82, 0.82, 0.82))
	var m := maxf(c.r, maxf(c.g, c.b))
	if m < 0.72:
		c = c.lightened(0.72 - m)
	c.a = 1.0
	return c

# ---------------------------------------------------------------- 构造控件

## 做一个纯显示用的图标（不挡鼠标）。
## 注意设置顺序：先设 expand_mode 再挂贴图，否则 TextureRect 会把 minimum size
## 定成贴图原尺寸（100/256px），之后 size 会被撑回去。
static func make_icon(tex2: Texture2D, px: float, col := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.texture = tex2
	t.size = Vector2(px, px)
	t.modulate = col
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

static func make_game_icon(key: String, px: float, col := Color.WHITE) -> TextureRect:
	return make_icon(game_tex(key), px, col)

static func make_ui_icon(key: String, px: float, col := Color.WHITE) -> TextureRect:
	return make_icon(ui_tex(key), px, col)

# ---------------------------------------------------------------- 交互提示

## 判断准星对着的东西该用哪个图标。优先 label_key（和语言无关），
## 其次脚本名，最后才看文案关键词。
static func prompt_icon(target, text: String) -> String:
	if target == null or not is_instance_valid(target):
		return "exclamation"
	# 锁着的门优先显示锁
	if target.get("locked_key") != null and str(target.get("locked_key")) != "":
		return "locked"
	var lk := ""
	if target.get("label_key") != null:
		lk = str(target.get("label_key"))
	if LABEL_ICONS.has(lk):
		return str(LABEL_ICONS[lk])
	var scr = target.get_script()
	if scr != null:
		var base := str(scr.resource_path).get_file().get_basename()
		if SCRIPT_ICONS.has(base):
			return str(SCRIPT_ICONS[base])
	# 文案兜底：中英文关键词各认一遍
	var low := text.to_lower()
	if "门" in text or "door" in low or "gate" in low:
		return "locked" if ("锁" in text or "locked" in low) else "door"
	if "电脑" in text or "终端" in text or "computer" in low or "terminal" in low:
		return "power"
	if "合成" in text or "craft" in low:
		return "gear"
	if "楼梯" in text or "stairs" in low:
		return "arrow_up"
	if "告示" in text or "sign" in low:
		return "information"
	if "拾取" in text or "pick up" in low or "take" in low:
		return "plus"
	if "交谈" in text or "talk" in low:
		return "question"
	return "exclamation"
