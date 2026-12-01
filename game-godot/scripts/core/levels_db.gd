extends Node
## 层级数据库。进出方式、实体与物品分布按英文 Wikidot 页面核对，
## 详细核对记录见 game/WIKI_AUDIT.md。
## builder: maze / garage / corridor / city / suburb / field / hub / fun / toon / water / dark
## exit.kind: noclip(随机切出点)  door  stairs  elevator  travel(步行)  water  hole  gate  boiler  road
## exit.chance: 该出口实际通往目标的概率（Wiki 说"可能"就不是 1.0）

const CLASS_TEXT := {
	0: ["Class 0 · 安全 · 稳定 · 无实体", "Class 0 · Safe · Stable · Devoid of entities"],
	1: ["Class 1 · 安全 · 稳定 · 实体极少", "Class 1 · Safe · Stable · Minimal entities"],
	2: ["Class 2 · 较安全 · 少量实体", "Class 2 · Mostly safe · Few entities"],
	3: ["Class 3 · 不安全 · 实体中等", "Class 3 · Unsafe · Moderate entities"],
	4: ["Class 4 · 危险 · 实体众多", "Class 4 · Dangerous · Many entities"],
	5: ["Class 5 · 危险 · 实体侵染", "Class 5 · Dangerous · Entity infestation"],
	-1: ["Class 未定", "Class Undetermined"],
}

## 原页难度框不是数字时的原始标记。cls 只保留 0–5 与 -1，
## 这里存原页写的是什么，避免把 Ψ / Blanche / Restricted / unknown / pending / 无框
## 统统折成 Class 0 或 Class 5 去骗玩家。
const CLASS_TAGS := {
	"Ψ": ["未定 · Ψ（精神危害）", "Undetermined · Ψ (mental hazard)"],
	"Blanche": ["未定 · Blanche 辖区", "Undetermined · Blanche's domain"],
	"Restricted": ["未定 · Restricted（受限记录）", "Undetermined · Restricted"],
	"unknown": ["未定 · 原页标记 unknown", "Undetermined · marked unknown by the wiki"],
	"pending": ["未定 · 原页标记 pending", "Undetermined · marked pending by the wiki"],
	"none": ["未定 · 原页无评级", "Undetermined · unrated on the wiki"],
}

# 通用随机切出点的兜底去向（当出口目标层尚未实装时，也不生成虚假专属门）；
# 只用于 noTearExits=false 的层，权重按主群邻接设置。
const GRAPH := {
	"L0": ["L1", "L0A", "L0B", "L974"],
	"L0B": ["L0"],
	"L0A": ["L0", "L1"],
	"L1": ["L2", "HUB"],
	"L2": ["L1", "L3", "L4"],
	"L3": ["L4", "L5", "L11"],
	"L4": ["L3", "L5", "L6"],
	"L5": ["L3", "L4", "L6", "L9"],
	"L6": ["L7", "L61"],
	"L61": ["L6", "L11", "L3"],
	"L7": ["L8", "L9"],
	"L8": ["L11", "L93", "L2"],
	"L9": ["L11", "L10", "L21"],
	"L10": ["L11"],
	"L11": ["HUB", "L1", "L37", "L26", "L0", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L94", "L268", "L283", "L601", "L33", "L388", "L52", "L232"],
	"L94": ["L7", "L9"],
	"L21": ["L9", "L0", "L26"],
	"L232": ["L5"],
	"L33": ["L11"],
	"L37": ["L11"],
	"L52": ["L0"],
	"L93": ["L0"],
	"L283": ["L26", "L0", "L8", "L4", "L1"],
	"L388": ["L4"],
	"L404": ["L0"],
	"L421": ["L283"],
	"L601": ["L0"],
	"L666": ["L6"],
	"L906": ["L0", "L1", "L11", "L37"],
	"L974": ["L0", "L1", "L11", "L37"],
	"L268": ["L11"],
	"L810": ["L283", "L33"],
	"L3999": ["L268"],
	"HUB": [],
	"LEX": ["L0", "L11", "HUB"],
}

## 层级编号按 Wikidot 修正后，旧存档里的 id 仍然要能读。
const ALIAS := {"L189": "L268", "LEND": "L601", "LFUN": "L26"}

const LEVELS := [
	{
		"id": "L0", "num": "0", "title_zh": "阈限", "title_en": "Threshold",
		"net": false, "net_ms": 0,
		"cls": 1, "builder": "maze", "infinite": true, "wiki": "level-0", "wind": 0.05,
		# 几何生成方式：坐标哈希分块，真正无限。旧拼贴实现保留为 "tiled" 回退。
		"gen": "chunk", "chunk_gen": "indoor",
		"desc_zh": "潮湿地毯、黄色墙纸、荧光灯的嗡鸣。这里不直线工作——你走过的路会在背后改变。",
		"desc_en": "Damp carpet, yellow wallpaper, fluorescent hum. Non-linear: halls shift behind you.",
		"size": [22, 22], "cell": 4.2, "wall_h": 4.6, "density": 0.40,
		# 内装细节：墙角护条、插座、通风口、明装线管、吊顶缺板、墙纸起翘。
		# ceil_var 让最大的一间房做下沉吊顶，dust 在灯下补一层空气灰尘。
		"detail_fitout": true, "ceil_var": 0.28, "dust": true,
		"col_wall": Color(0.85, 0.80, 0.54), "col_floor": Color(0.75, 0.68, 0.45), "col_ceil": Color(0.89, 0.84, 0.61),
		"fog": Color(0.78, 0.72, 0.49), "fog_d": 0.030, "ambient": 0.80,
		# LOOK3：确定性布灯（每 4~6 个可走格点一盏），灯更强、衰减更长，
		# 让墙面和地毯真的被荧光灯染黄。flicker 0.35×0.35 ≈ 12% 灯管闪烁，保持。
		"light_every": 5, "light_col": Color(1.0, 0.95, 0.75), "light_e": 1.6,
		"light_range_mult": 1.25, "light_att": 0.6, "flicker": 0.35,
		"sanity_drain": 1.0, "tear_max": 4, "tear_wall_only": true, "tear_dark_bias": true,
		# 荧光灯嗡鸣：60Hz 正弦（与 amb/hum_* 的基频对齐，不打架），音量压到很低，
		# 主体交给素材里的镇流器嘶声。原来是 108Hz 三角波，叠在 900Hz 的旧素材上
		# 听起来像电子设备的滴答声，用户直接指出「怎么是数码感的滴滴声」。
		"anim": {"freq": 60.0, "wave": 0, "gain": 0.010, "noise": 0.004},
		"entities": [{"kind": "lightguide", "chance": 0.004}],
		"loot": {"almond": 0.09, "ration": 0.03, "cloth": 0.04, "plastic": 0.03, "paper_pen": 0.03, "sticky_note": 0.035, "chalk": 0.03, "marker": 0.015, "notebook_item": 0.008,
			"thermos": 0.02, "paint_can": 0.015, "spray_red": 0.02, "alarm_clock": 0.012,
			"alarm_clock_battery": 0.010, "battery_aa": 0.030},
		# 开局先撒一批：Level 0 是新手层，Wiki 里杏仁水也是这里最常见的补给。
		# 打火机是前期关键道具（点酒精/燃烧瓶），在 L0 保底出一份。
		"initial_loot": {"almond": 8, "lighter": 1, "sticky_note": 2, "chalk": 2, "paper_pen": 2},
		"bases": [],
		"exits": [{"to": "L1", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0}, {"to": "L0A", "kind": "noclip", "surface": "wall", "w": 1, "chance": 0.15}, {"to": "L0B", "kind": "door", "style": "wood", "w": 1, "chance": 0.2}, {"to": "L974", "kind": "noclip", "surface": "wall", "w": 1, "chance": 0.05}],
	},
	{
		"id": "L0A", "num": "0.1", "title_zh": "天顶站", "title_en": "Zenith Station",
		"net": true, "net_ms": 180,
		"cls": 0, "builder": "zenith", "no_volfog": true, "wiki": "level-0-1", "wind": 0.06,
		"desc_zh": "嵌在 Level 0 内部的巨型金属玻璃球壳，壳体厚达数十个街区。壳内是卧室、厨房、健身房与无土温室；受损区域的温度与光照会失控，最冷和最热的地方都足以致命。",
		"desc_en": "An enormous metal-and-glass spherical shell embedded in Level 0, its shell dozens of city blocks thick. Inside are bedrooms, kitchens, gyms and hydroponic greenhouses; damaged sections swing from lethal cold to lethal heat.",
		"size": [24, 24], "cell": 4.0, "wall_h": 3.6, "density": 0.25,
		"col_wall": Color(0.55, 0.58, 0.62), "col_floor": Color(0.42, 0.45, 0.48), "col_ceil": Color(0.38, 0.40, 0.45),
		"fog": Color(0.08, 0.10, 0.15), "fog_d": 0.001, "ambient": 0.62, "ambient_floor": 0.60, "exposure": 0.82, "amb_mult": 0.65,
		"light_chance": 0.5, "light_col": Color(0.85, 0.92, 1.0), "light_e": 2.8, "flicker": 0.0,
		"sanity_drain": 0.0, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 48.0, "wave": 0, "gain": 0.012, "noise": 0.004},
		"entities": [],
		"loot": {"almond": 0.08, "ration": 0.05, "notebook_item": 0.05, "paper_pen": 0.04, "radio": 0.03, "alarm_clock": 0.015,
			"alarm_clock_battery": 0.012, "battery_aa": 0.035},
		"bases": [],
		"exits": [
			{"to": "L0", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
			{"to": "L1", "kind": "noclip", "surface": "wall", "w": 1, "chance": 0.2},
		],
	},
	{
		"id": "L0B", "num": "0.2", "title_zh": "翻新残局", "title_en": "Remodeled Mess",
		"net": true, "net_ms": 15,
		"cls": 3, "builder": "maze", "remodel": true, "infinite": true, "wiki": "level-0-2", "wind": 0.05,
		# 与 L0 同源的房间迷宫，骨架在 chunk_maze.gd 里按 l0b 重写。
		# 更破败、更暗、实体更多：环路 +10%，灯 2~3 盏、闪烁 35%，破墙 5~9 段。
		"gen": "chunk", "chunk_gen": "maze", "maze_kit": "l0b",
		"desc_zh": "Level 0 的翻新版：干燥红地毯、刷白的墙面、稳定工作的 Wi-Fi 和插座。整洁只是表面——被触碰过的地方会迅速剥落崩坏。偶尔能找到还在运转的卫生间。",
		"desc_en": "A remodeled Level 0: dry red carpet, freshly painted white walls, working Wi-Fi and outlets. Skin-deep neatness that crumbles on interaction. Occasional functioning bathrooms.",
		"size": [22, 22], "cell": 4.2, "wall_h": 3.1, "density": 0.40,
		# 翻新版自称有插座和 Wi-Fi，这里真的把插座、通风口做出来；
		# 整洁只是表面，墙纸起翘和吊顶缺板也一并打开。
		"detail_fitout": true, "dust": true,
		"col_wall": Color(0.76, 0.76, 0.76), "col_floor": Color(0.72, 0.16, 0.18), "col_ceil": Color(0.72, 0.72, 0.72),
		"fog": Color(0.55, 0.55, 0.55), "fog_d": 0.015, "ambient": 0.46, "amb_mult": 0.75,
		"exposure": 0.80,
		"light_chance": 0.30, "light_col": Color(1.0, 1.0, 0.98), "light_e": 1.60, "flicker": 0.35,
		"sanity_drain": 0.8, "tear_max": 3, "tear_wall_only": true, "tear_dark_bias": false,
		"anim": {"freq": 120.0, "wave": 0, "gain": 0.012, "noise": 0.008},
		"entities": [{"kind": "wretch", "chance": 0.02}, {"kind": "duller", "chance": 0.02}],
		"loot": {"almond": 0.08, "electronics": 0.07, "plastic": 0.05, "paper_pen": 0.04, "cloth": 0.04},
		"bases": [],
		"exits": [
			{"to": "L0", "kind": "door", "style": "wood", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L1", "num": "1", "title_zh": "可居区", "title_en": "The Habitable Zone",
		"net": true, "net_ms": 120,
		"cls": 1, "builder": "garage", "infinite": true, "wiki": "level-1", "wind": 0.10,
		# 原页的低天花仓库：8×8 格、每格 5 米，一块 40 米。
		# 比 L0 的 4.2 米格更宽，才能放下货架排、隔板生活区和整跨空仓库。
		"gen": "chunk", "chunk_gen": "warehouse",
		"gar_col_step": 3, "gar_cars": 0.5, "gar_zone": "blue",
		"desc_zh": "水泥 halls 与停车场。头顶管道会响；这里有 M.E.G. 阿尔法基地、商人之堡和汤姆餐馆。",
		"desc_en": "Concrete halls and parking decks. Pipes knock overhead. Home to Base Alpha, Trader's Keep and Tom's Diner.",
		"size": [20, 20], "cell": 5.0, "wall_h": 3.3, "density": 0.35,
		"col_wall": Color(0.60, 0.60, 0.58), "col_floor": Color(0.38, 0.39, 0.40), "col_ceil": Color(0.56, 0.56, 0.55),
		"fog": Color(0.29, 0.29, 0.28), "fog_d": 0.020, "ambient": 0.62, "ambient_floor": 0.58, "exposure": 1.0,
		# LOOK3：统一灯能量上限 2.2 对仓库太空旷；放开到 3.4，
		# 衰减放长，让顶灯真的把水泥地照出青灰。
		"light_e_max": 3.4, "light_range_mult": 1.15, "light_att": 0.65,
		"light_chance": 0.18, "light_col": Color(0.85, 0.88, 0.92), "light_e": 4.4, "flicker": 0.14,
		"sanity_drain": 1.3, "tear_max": 3, "tear_dark_bias": true,
		"anim": {"freq": 62.0, "wave": 2, "gain": 0.045, "noise": 0.022},
		"entities": [
			{"kind": "duller", "chance": 0.03},
			{"kind": "deathmoth", "chance": 0.04},
			{"kind": "dog", "chance": 0.012},
			{"kind": "bone_thief", "chance": 0.004},
			{"kind": "human", "chance": 0.02},
			{"kind": "deathrat", "chance": 0.015},
			{"kind": "lightguide", "chance": 0.005}
		],
		"loot": {"almond": 0.09, "firesalt": 0.03, "cloth": 0.05, "plastic": 0.05, "alcohol": 0.02,
			"gunpowder": 0.012, "electronics": 0.02, "paper_pen": 0.04, "sticky_note": 0.04, "chalk": 0.035, "marker": 0.02, "notebook_item": 0.01, "fire_ext": 0.01,
			"thermos": 0.02, "spray_blue": 0.02, "knife": 0.02},
		"initial_loot": {"almond": 5, "firesalt": 1, "cloth": 2},
		"bases": [
			{"group": "meg", "name_key": "base_meg_alpha", "kind": "home", "greeting": "greeting_meg",
				"trades": "meg"},
			{"group": "bntg", "name_key": "base_bntg_keep", "kind": "trade", "greeting": "greeting_trader",
				"trades": "bntg"},
			{"group": "tom", "name_key": "base_toms", "kind": "food", "greeting": "greeting_tom",
				"trades": "tom"},
		],
		"exits": [
			{"to": "L2", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
			{"to": "HUB", "kind": "door", "style": "glyph", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L2", "num": "2", "title_zh": "管道", "title_en": "Abandoned Utility Halls",
		"net": true, "net_ms": 350,
		"cls": 3, "builder": "pipes", "infinite": true, "no_volfog": true, "ssao_i": 0.9, "exposure": 0.85, "wiki": "level-2", "wind": 0.12,
		# 1 格宽维修走廊 + 45 度阶梯斜廊 + 机器湾。串联电路按块分区停电。
		"gen": "chunk", "chunk_gen": "maze", "maze_kit": "pipes",
		"amb_mult": 0.90,
		"desc_zh": "闷热的维修走廊，机器与管线。最常见的出口是通往 Level 1、3、4 的未上锁的门。",
		"desc_en": "Sweltering utility halls of machinery and pipes. Exits: unlocked doors to Levels 1, 3, 4.",
		"size": [26, 26], "cell": 2.9, "wall_h": 2.4, "density": 0.52,
		"col_wall": Color(0.58, 0.60, 0.55), "col_floor": Color(0.44, 0.46, 0.42), "col_ceil": Color(0.46, 0.48, 0.43),
		"fog": Color(0.28, 0.31, 0.28), "fog_d": 0.040, "ambient": 0.30,
		"light_chance": 0.20, "light_col": Color(1.0, 0.85, 0.63), "light_e": 2.0, "flicker": 0.55,
		"sanity_drain": 1.8, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 84.0, "wave": 3, "gain": 0.030, "noise": 0.045},
		"entities": [
			{"kind": "smiler", "chance": 0.05},
			{"kind": "deathmoth", "chance": 0.05},
			{"kind": "clump", "chance": 0.02},
			{"kind": "bone_thief", "chance": 0.004},
			{"kind": "deathrat", "chance": 0.03},
			{"kind": "dog", "chance": 0.12},
			{"kind": "windows", "chance": 0.06},
			{"kind": "jerry", "chance": 0.02}
		],
		"loot": {"cloth": 0.05, "plastic": 0.05, "alcohol": 0.015, "gunpowder": 0.015, "dynamite": 0.004,
			"blasting_cap": 0.008, "electronics": 0.02, "almond": 0.05, "paper_pen": 0.02, "sticky_note": 0.02, "chalk": 0.025, "marker": 0.012, "fire_ext": 0.015},
		# 进层保底：慢速随机刷要 6~9 秒才开转，先撒两瓶水解渴
		"initial_loot": {"almond": 2, "bandage": 1},
		"bases": [],
		"exits": [
			{"to": "L1", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
			{"to": "L3", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
			{"to": "L4", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L3", "num": "3", "title_zh": "电站", "title_en": "Electrical Station",
		"net": true, "net_ms": 180,
		"cls": 4, "builder": "station", "infinite": true, "wiki": "level-3", "wind": 0.14,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "station",
		"desc_zh": "砖石机房与电线隧道。越往里越热，墙壁周期性地泛紫——他们管那叫“紫化”。",
		"desc_en": "Brick machine rooms and cable tunnels; hotter deeper in, walls cycle purple — 'purpification'.",
		"size": [26, 26], "cell": 3.6, "wall_h": 3.1, "density": 0.44, "purple": true,
		"col_wall": Color(0.48, 0.48, 0.52), "col_floor": Color(0.38, 0.38, 0.42), "col_ceil": Color(0.40, 0.40, 0.45),
		"fog": Color(0.25, 0.22, 0.30), "fog_d": 0.015, "ambient": 0.72, "ambient_floor": 0.68, "exposure": 1.18, "amb_mult": 0.85,
		"light_chance": 0.40, "light_col": Color(0.90, 0.92, 0.96), "light_e": 4.8, "flicker": 0.15,
		"sanity_drain": 1.5, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 120.0, "wave": 3, "gain": 0.030, "noise": 0.038},
		"entities": [
			{"kind": "clump", "chance": 0.05},
			{"kind": "smiler", "chance": 0.05},
			{"kind": "wretch", "chance": 0.03},
			{"kind": "bone_thief", "chance": 0.004},
			{"kind": "burster", "chance": 0.02},
			{"kind": "dog", "chance": 0.1},
			{"kind": "evolved_faceling", "chance": 0.04}
		],
		"loot": {"firesalt": 0.05, "royal": 0.03, "liquid_pain": 0.02, "super_almond": 0.015,
			"smiler_spray": 0.02, "almond": 0.06, "electronics": 0.03, "paper_pen": 0.02, "sticky_note": 0.02, "chalk": 0.025, "marker": 0.012, "fire_ext": 0.012},
		"bases": [],
		"exits": [
			{"to": "L4", "kind": "elevator", "w": 1, "chance": 0.5},
			{"to": "L5", "kind": "elevator", "w": 1, "chance": 0.5},
			{"to": "L11", "kind": "door", "style": "staff", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L4", "num": "4", "title_zh": "空办公室", "title_en": "Abandoned Office",
		"net": true, "net_ms": 90,
		"cls": 1, "builder": "office", "infinite": true, "office": true, "wiki": "level-4", "wind": 0.10,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "office",
		"desc_zh": "无限延伸的空办公室。售货机、饮水机和喷泉是杏仁水最好的来源；和所有后室出口一样，出口会在你移开视线时消失。",
		"desc_en": "Endless empty offices. Vending machines, coolers and fountains — the best Almond Water source. Exits vanish when unobserved.",
		"size": [24, 24], "cell": 4.6, "wall_h": 2.75, "density": 0.34, "tear_ephemeral": true,
		"col_wall": Color(0.89, 0.88, 0.85), "col_floor": Color(0.29, 0.30, 0.32), "col_ceil": Color(0.80, 0.80, 0.78),
		"fog": Color(0.72, 0.71, 0.65), "fog_d": 0.020, "ambient": 0.62, "ambient_floor": 0.58, "exposure": 1.02,
		"light_chance": 0.55, "light_col": Color(0.96, 0.97, 1.0), "light_e": 3.2, "flicker": 0.15,
		"sanity_drain": 0.7, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 100.0, "wave": 0, "gain": 0.026, "noise": 0.010},
		"entities": [
			{"kind": "dog", "chance": 0.08},
			{"kind": "duller", "chance": 0.1}
		],
		"loot": {"almond": 0.16, "royal": 0.03, "super_almond": 0.02, "phone": 0.008, "tablet": 0.006,
			"laptop": 0.006, "ration": 0.04, "paper_pen": 0.06, "sticky_note": 0.06, "chalk": 0.03, "marker": 0.03, "notebook_item": 0.02, "paper_note": 0.03},
		"initial_loot": {"almond": 6, "ration": 2, "paper_pen": 3, "sticky_note": 3, "chalk": 2, "marker": 2},
		"bases": [{"group": "bntg", "name_key": "base_office_market", "kind": "trade",
			"greeting": "greeting_trader", "trades": "bntg"}],
		"exits": [
			{"to": "L5", "kind": "stairs", "w": 1, "chance": 1.0},
			{"to": "L6", "kind": "stairs", "w": 1, "chance": 1.0},
			{"to": "L3", "kind": "elevator", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L5", "num": "5", "title_zh": "恐怖酒店", "title_en": "Terror Hotel",
		"net": true, "net_ms": 280,
		"cls": 2, "builder": "hotel", "hotel": true, "halluc": true, "wiki": "level-5", "wind": 0.07,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "hotel",
		"desc_zh": "1930 年代的无限酒店，干净得不正常。耳语、拍肩、画像里的视线；锅炉房的深处通向下层。",
		"desc_en": "A 1930s infinite hotel, unnaturally clean. Whispers, shoulder taps, staring paintings; the boiler room leads down.",
		"size": [24, 24], "cell": 4.0, "wall_h": 4.8, "density": 0.42,
		"col_wall": Color(0.88, 0.82, 0.72), "col_floor": Color(0.50, 0.20, 0.18), "col_ceil": Color(0.95, 0.90, 0.79),
		"fog": Color(0.34, 0.19, 0.16), "fog_d": 0.020, "ambient": 0.82, "ambient_floor": 0.72, "amb_mult": 0.86, "exposure": 1.14,
		# LOOK3：酒红地毯反照率低，灯能量上限放开，否则大厅一片死黑。
		"light_e_max": 3.8,
		"light_chance": 0.55, "light_col": Color(1.0, 0.85, 0.66), "light_e": 3.6, "flicker": 0.22,
		"sanity_drain": 1.2, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 96.0, "wave": 2, "gain": 0.030, "noise": 0.020},
		"entities": [
			{"kind": "deathmoth", "chance": 0.1},
			{"kind": "duller", "chance": 0.05},
			{"kind": "windows", "chance": 0.03},
			{"kind": "skinstealer", "chance": 0.02},
			{"kind": "dog", "chance": 0.05}
		],
		"loot": {"almond": 0.06, "royal": 0.03, "bandage": 0.04, "lighter": 0.02, "glowstick": 0.03, "paper_pen": 0.03, "sticky_note": 0.03, "chalk": 0.02, "marker": 0.012, "notebook_item": 0.012},
		# 进层保底：客房里总该翻出点住客留下的东西
		"initial_loot": {"almond": 3, "bandage": 1, "glowstick": 1},
		"bases": [],
		"exits": [
			{"to": "L3", "kind": "elevator", "w": 1, "chance": 1.0},
			{"to": "L4", "kind": "stairs", "w": 1, "chance": 1.0},
			{"to": "L6", "kind": "boiler", "w": 1, "chance": 1.0},
			{"to": "L9", "kind": "door", "style": "wood", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L6", "num": "6", "title_zh": "熄灯", "title_en": "Lights Out",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "pending", "builder": "lightsout", "infinite": true, "ambient_floor": 0.0, "silence": true, "wiki": "level-6", "wind": 0.00,
		# Wiki 原文："No light permeates the level, and light sources brought into
		# the level have no function." 因此本层所有便携光源（手电、打火机、荧光棒、
		# 手机灯）一律失效，生成器不布任何灯，环境光与背景色压到纯黑。
		# no_flash 同时让 player.gd 不再消耗手持光源与设备电量。
		"no_flash": true,
		"gen": "chunk", "chunk_gen": "maze", "maze_kit": "lightsout",
		"amb_mult": 0.0,
		"desc_zh": "纯粹的黑。带入的光源全部失效；没有发现实体，但很少有人走出去。听——海浪声。一直走。",
		"desc_en": "Pure dark. All light fails here; no entities confirmed, few return. Listen for waves. Keep walking.",
		"size": [26, 26], "cell": 2.6, "wall_h": 2.35, "density": 0.85,
		"amb": "none", "amb_vol": -80.0,
		"col_wall": Color(0.17, 0.18, 0.19), "col_floor": Color(0.12, 0.13, 0.14), "col_ceil": Color(0.09, 0.10, 0.11),
		"fog": Color(0, 0, 0), "fog_d": 0.0, "ambient": 0.0,
		"light_chance": 0.0, "light_col": Color(0, 0, 0), "light_e": 0, "flicker": 0.0,
		# 黑暗与死寂的压迫感：不跟风声时理智照常明显下滑；on_route 时
		# level_runtime._tick_sanity 会乘 wind_relief，2 km 步行仍能活着走到出口。
		"sanity_drain": 0.55, "wind_relief": 0.15, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 40.0, "wave": 0, "gain": 0.004, "noise": 0.002},
		"entities": [],
		"loot": {},
		"bases": [],
		# 海浪声在 +X 方向。travel 只计朝 +X 的位移，声音线索与出口方向一致。
		"travel": {"to": "L7", "meters": 220, "cue": "waves", "axis": "x", "sign": 1},
		"exits": [{"to": "L7", "kind": "travel", "w": 1, "chance": 1.0}, {"to": "L61", "kind": "door", "style": "metal", "w": 1, "chance": 0.35}],
	},
	{
		"id": "L61", "num": "6.1", "title_zh": "零食层", "title_en": "The Snackrooms",
		"net": true, "net_ms": 60,
		"cls": 1, "builder": "snack", "infinite": true, "wiki": "level-6-1", "wind": 0.06,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "snack",
		"desc_zh": "Level 6 的子区：无限延伸的 1980 年代商场美食广场，成排小吃档口与藏青餐桌椅，从现代快餐到 1600 年代酒馆应有尽有。餐厅后门常互通。",
		"desc_en": "A sub-section of Level 6: an infinite 1980s mall cafeteria, lined with food stalls and navy blue chairs, ranging from modern diners to 1600s taverns.",
		"size": [24, 24], "cell": 4.5, "wall_h": 3.4, "density": 0.32,
		"col_wall": Color(0.88, 0.84, 0.78), "col_floor": Color(0.84, 0.80, 0.72), "col_ceil": Color(0.92, 0.90, 0.85),
		"fog": Color(0.75, 0.72, 0.66), "fog_d": 0.012, "ambient": 0.72, "exposure": 1.22,
		"light_chance": 0.55, "light_col": Color(1.0, 0.95, 0.86), "light_e": 4.8, "flicker": 0.04,
		"sanity_drain": 0.0, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 60.0, "wave": 0, "gain": 0.010, "noise": 0.005},
		"entities": [{"kind": "faceling", "chance": 0.04}],
		"loot": {"almond": 0.15, "ration": 0.15, "water_bottle": 0.10, "cloth": 0.04},
		"bases": [],
		"exits": [
			{"to": "L6", "kind": "door", "style": "iron", "w": 1, "chance": 0.5},
			{"to": "L11", "kind": "door", "style": "glass", "w": 1, "chance": 0.5},
			{"to": "L3", "kind": "hole", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L7", "num": "7", "title_zh": "深海恐惧", "title_en": "Thalassophobia",
		"net": true, "net_ms": 2200,
		"cls": 4, "builder": "water", "outdoor": true, "no_ceil": true, "wind": 0.10,
		"infinite": true, "swim": true, "wiki": "level-7",
		"gen": "chunk", "chunk_gen": "ocean", "outdoor_kit": "ocean",
		"desc_zh": "没有边际的深海。昏暗天光落在起伏的海床上，锈铁、缆绳与骸骨散落各处；越往深处，光越少。",
		"desc_en": "An endless ocean under dim natural light. Rusted metal, cables and bones litter the seabed; the deeper you go, the less light remains.",
		"size": [22, 22], "cell": 4.8, "wall_h": 6.0, "density": 0.22,
		"col_wall": Color(0.30, 0.38, 0.40), "col_floor": Color(0.28, 0.30, 0.26), "col_ceil": Color(0.16, 0.24, 0.27),
		"fog": Color(0.10, 0.18, 0.21), "fog_d": 0.060, "ambient": 0.46, "ambient_floor": 0.40, "exposure": 0.96, "amb_mult": 0.72,
		"sky_top": Color(0.10, 0.16, 0.20), "sky_horizon": Color(0.26, 0.33, 0.35), "sun_e": 0.18,
		"lamp": "keep", "light_chance": 0.0, "light_col": Color(0.82, 0.92, 1.0), "light_e": 0.0, "flicker": 0.0,
		"sanity_drain": 1.45, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 42.0, "wave": 0, "gain": 0.016, "noise": 0.05},
		"amb": "low", "amb_vol": -15.0,
		"entities": [
			{"kind": "thing7", "chance": 0.006},
			{"kind": "tiny", "chance": 0.02}
		],
		"loot": {"almond": 0.05, "cloth": 0.03, "water_bottle": 0.02},
		"bases": [],
		"exits": [
			{"to": "L8", "kind": "water", "style": "cave", "w": 1, "chance": 1.0},
			{"to": "L9", "kind": "water", "style": "door", "w": 1, "chance": 0.6},
		],
	},
	{
		"id": "L8", "num": "8", "title_zh": "洞穴系统", "title_en": "Cave Systems",
		"net": false, "net_ms": 0,
		"cls": 4, "builder": "cave", "infinite": true, "no_volfog": true, "ssao_i": 1.1, "bias_floor": true, "wiki": "level-8", "wind": 0.18,
		"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "cave",
		"desc_zh": "潮湿的岩石洞穴。进 Level 9 最常见的方式是在这层的地板上掉穿过去。",
		"desc_en": "Damp rock caves. The common way to Level 9 is falling straight through this level's floor.",
		"size": [28, 28], "cell": 3.1, "wall_h": 2.6, "density": 0.55,
		"col_wall": Color(0.40, 0.38, 0.35), "col_floor": Color(0.32, 0.30, 0.28), "col_ceil": Color(0.28, 0.26, 0.24),
		"fog": Color(0.18, 0.18, 0.18), "fog_d": 0.006, "ambient": 0.65, "ambient_floor": 0.62, "exposure": 1.08, "amb_mult": 0.75,
		"light_chance": 0.16, "light_col": Color(0.75, 0.82, 0.95), "light_e": 4.2, "flicker": 0.15,
		"sanity_drain": 1.2, "tear_max": 3, "tear_floor_bias": true, "tear_dark_bias": true,
		"anim": {"freq": 46.0, "wave": 0, "gain": 0.016, "noise": 0.05},
		"entities": [
			{"kind": "smiler", "chance": 0.06},
			{"kind": "deathmoth", "chance": 0.03},
			{"kind": "lightguide", "chance": 0.01},
			{"kind": "wrangler", "chance": 0.05},
			{"kind": "arachnid", "chance": 0.04}
		],
		"loot": {"almond": 0.06, "firesalt": 0.04, "gunpowder": 0.02, "dynamite": 0.006,
			"blasting_cap": 0.01, "cloth": 0.04},
		"bases": [],
		"exits": [
			{"to": "L11", "kind": "road", "w": 1, "chance": 1.0},
			{"to": "L93", "kind": "noclip", "surface": "wall", "w": 1, "chance": 0.3},
			{"to": "L2", "kind": "hole", "w": 1, "chance": 0.2},
		],
	},
	{
		"id": "L9", "num": "9", "title_zh": "郊区", "title_en": "The Suburbs",
		"net": true, "net_ms": 1800,
		"cls": 5, "builder": "suburb", "ssao_i": 1.1, "no_ceil": true, "halluc": true, "wiki": "level-9", "wind": 0.52,
		# 分块无限郊区：街道沿块边界铺开，房屋可进入。
		"gen": "chunk", "chunk_gen": "suburbs", "outdoor_kit": "suburb", "outdoor": true,
		"sky_top": Color(0.012, 0.016, 0.030), "sky_horizon": Color(0.055, 0.065, 0.100),
		"sun_e": 0.05,
		"desc_zh": "永夜的郊区。跟着带箭头的街牌走，一百到两百英里——游戏里按比例缩短了。",
		"desc_en": "Evernight suburbs. Follow the arrowed street signs a hundred miles — compressed in-game.",
		"size": [26, 26], "cell": 5.2, "wall_h": 2.2, "density": 0.5,
		"col_wall": Color(0.55, 0.52, 0.48), "col_floor": Color(0.40, 0.41, 0.39), "col_ceil": Color(0.30, 0.32, 0.36),
		"fog": Color(0.10, 0.11, 0.14), "fog_d": 0.035, "ambient": 0.38, "ambient_floor": 0.38, "exposure": 1.02,
		"light_chance": 0.35, "light_col": Color(0.92, 0.94, 0.98), "light_e": 4.4, "flicker": 0.25,
		"sanity_drain": 1.75, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 38.0, "wave": 0, "gain": 0.012, "noise": 0.03},
		"entities": [
			{"kind": "smiler", "chance": 0.05},
			{"kind": "dog", "chance": 0.05},
			{"kind": "deathmoth", "chance": 0.04},
			{"kind": "skinstealer", "chance": 0.02},
			{"kind": "mangled", "chance": 0.02},
			{"kind": "jerry", "chance": 0.02},
			{"kind": "deathrat", "chance": 0.03},
			{"kind": "transporter", "chance": 0.01}
		],
		"loot": {"almond": 0.06, "ration": 0.03, "bandage": 0.03, "lighter": 0.015, "paper_pen": 0.03, "sticky_note": 0.03, "chalk": 0.03, "marker": 0.02, "notebook_item": 0.012},
		"bases": [],
		"travel": {"to": "L11", "meters": 340, "cue": "signs"},
		"exits": [{"to": "L21", "kind": "door", "style": "train", "w": 1, "chance": 0.4},
			{"to": "L11", "kind": "travel", "w": 1, "chance": 1.0},
			{"to": "L10", "kind": "gate", "style": "grass", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L10", "num": "10", "title_zh": "麦田", "title_en": "Bumper Crop",
		"net": true, "net_ms": 650,
		"cls": 1, "builder": "field", "no_ceil": true, "wheat": true, "wiki": "level-10", "wind": 0.62,
		# 分块无限麦田：格宽 5.2 m，一块 41.6 m。旧 field 生成器保留作回退。
		"gen": "chunk", "chunk_gen": "field", "outdoor_kit": "field",
		"field_road_off": 0.5, "field_crop": "wheat", "field_fence": true, "field_silo": true,
		"desc_zh": "无边的麦田，永远的阴天正午，偶有细雨。沿土路走，可能走到 Level 11。",
		"desc_en": "Endless wheat under a fixed overcast noon, occasional light rain. The dirt road may lead to Level 11.",
		"size": [40, 40], "cell": 5.2, "wall_h": 2.4, "density": 0.0,
		"col_wall": Color(0.73, 0.66, 0.42), "col_floor": Color(0.79, 0.64, 0.31), "col_ceil": Color(0.75, 0.78, 0.80),
		"fog": Color(0.55, 0.58, 0.60), "fog_d": 0.014, "ambient": 0.40, "ambient_floor": 0.40, "exposure": 0.95, "outdoor": true,
		# 原页：overcast, leaden sky，光照不随时间变化。天空压成铅灰，
		# 定向光只做阴天的漫射主光，开阴影但能量不高。
		"sky_top": Color(0.33, 0.35, 0.38), "sky_horizon": Color(0.50, 0.52, 0.53), "sun_e": 0.55,
		"light_chance": 0.0, "light_col": Color(0.95, 0.93, 0.85), "light_e": 2.2, "flicker": 0.0,
		"sanity_drain": 0.35, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 66.0, "wave": 0, "gain": 0.012, "noise": 0.03},
		"entities": [],
		# Wikidot level-10：谷仓/棚屋里的资源是木材与钉子；M.E.G. 只在谷仓
		# 短暂停留（没有专属前哨）。木料/钉子散在田里的建筑点位；
		# 谷仓营地（base_loot）放 M.E.G. 常备补给：杏仁水、口粮、绷带。
		"initial_loot": {"wood": 4, "nails": 3, "almond": 2, "ration": 1, "bandage": 1},
		"base_loot": {"almond": 2, "ration": 2, "bandage": 1, "wood": 1, "nails": 1},
		"loot": {"wood": 0.26, "nails": 0.18, "almond": 0.18, "water_bottle": 0.18, "cloth": 0.20},
		"bases": [{"group": "meg", "name_key": "base_granary", "kind": "rest",
			"greeting": "greeting_meg", "trades": "meg"}],
		"travel": {"to": "L11", "meters": 150, "cue": "road"},
		"exits": [
			{"to": "L11", "kind": "road", "w": 1, "chance": 0.85},
		],
	},
	{
		"id": "L11", "num": "11", "title_zh": "不夜城", "title_en": "The City That Never Sleeps",
		"net": true, "net_ms": 80,
		"cls": 2, "builder": "city", "exposure": 1.00, "no_ceil": true, "hub_doors": true, "wiki": "level-11", "wind": 0.45,
		# 分块无限城市：路网沿块边界铺开，四象限放楼宇/停车场，中央 8×8 m 广场。
		"gen": "chunk", "chunk_gen": "city", "outdoor_kit": "city", "outdoor": true,
		# 原页正文没有天空、太阳与昼夜描述；图片说明出现「blue sky streaked with
		# thin clouds」。这里按薄云黄昏做，太阳压低，让街灯与店面灯的光池
		# 看得见；不照抄 L9 的永夜。
		"sky_top": Color(0.22, 0.31, 0.46), "sky_horizon": Color(0.56, 0.60, 0.66),
		"cloud_cover": 0.52, "sky_cover_col": Color(0.90, 0.93, 0.96),
		"sun_e": 0.32, "ssao_i": 1.15,
		"desc_zh": "无人的不夜城，安全的贸易中枢。商店永远有货——在你不看它们的时候补满。本层的切出点能通向几乎任何层级。",
		"desc_en": "An empty sleepless city and a safe trade hub. Shops restock while unwatched. Noclip spots here can lead almost anywhere.",
		"size": [24, 24], "cell": 5.5, "wall_h": 11.0, "density": 0.62,
		"col_wall": Color(0.48, 0.49, 0.50), "col_floor": Color(0.18, 0.19, 0.20), "col_ceil": Color(0.16, 0.18, 0.21),
		"fog": Color(0.38, 0.41, 0.46), "fog_d": 0.012, "ambient": 0.36, "ambient_floor": 0.36,
		"amb_col": Color(0.48, 0.53, 0.60),
		"light_chance": 0.42, "light_col": Color(1.0, 0.84, 0.62), "light_e": 2.9, "flicker": 0.10,
		"sanity_drain": 0.22, "tear_max": 5, "tear_anywhere": true, "tear_dark_bias": true,
		"anim": {"freq": 58.0, "wave": 0, "gain": 0.016, "noise": 0.02},
		"entities": [
			{"kind": "faceling", "chance": 0.05},
			{"kind": "dog", "chance": 0.02},
			{"kind": "luckycrane", "chance": 0.02},
			{"kind": "human", "chance": 0.008},
			{"kind": "keymaster", "chance": 0.01}
		],
		"loot": {"almond": 0.14, "phone": 0.01, "tablet": 0.008, "laptop": 0.01, "obj93": 0.002,
			"ration": 0.06, "bandage": 0.04, "glowstick": 0.04, "alcohol": 0.03, "paper_pen": 0.05, "sticky_note": 0.05, "chalk": 0.04, "marker": 0.03, "notebook_item": 0.02, "fire_ext": 0.008},
		"bases": [
			{"group": "city", "name_key": "base_capital", "kind": "home", "greeting": "greeting_trader",
				"trades": "city"},
			{"group": "bntg", "name_key": "base_bntg_nts", "kind": "trade", "greeting": "greeting_trader",
				"trades": "bntg"},
			{"group": "meg", "name_key": "base_meg_beta", "kind": "home", "greeting": "greeting_meg",
				"trades": "meg"},
		],
		"exits": [
			{"to": "ANY", "kind": "noclip", "surface": "any", "w": 1, "chance": 1.0},
			{"to": "HUB", "kind": "door", "style": "glyph", "w": 1, "chance": 0.5},
			{"to": "L232", "kind": "door", "style": "wood", "w": 1, "chance": 0.25},
		],
	},
	{
		"id": "L52", "num": "52", "title_zh": "目的地已抵达", "title_en": "DESTINATION REACHED",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "none", "builder": "corridor", "wiki": "level-52", "wind": 0.08,
		"corr_segs": 10, "corr_width": 1.2, "corr_turn": "alt", "corr_rooms": 1, "corr_hall": 0,
		"desc_zh": "Plane #52 是一处石灰岩溶洞，入口是 Plane #445 外一条低矮难行的通道，进去后无法原路退出。洞内没有自然光，钟乳石低垂，墙上满是赭红色手印与史前动物壁画。Dina A. 的笔记在这里终止。",
		"desc_en": "Plane #52 is a limestone cave entered through a shallow, difficult passage from Plane #445; the entrance cannot be used to leave. No natural light, low stalactites, ochre handprints and prehistoric animal drawings on every wall. Dina A.'s diary ends here.",
		"size": [56, 10], "cell": 3.8, "wall_h": 3.0, "density": 0.0,
		"col_wall": Color(0.55, 0.55, 0.58), "col_floor": Color(0.45, 0.45, 0.48), "col_ceil": Color(0.48, 0.48, 0.50),
		"fog": Color(0.25, 0.25, 0.28), "fog_d": 0.012, "ambient": 0.72, "ambient_floor": 0.68, "exposure": 1.05, "amb_mult": 0.85,
		"light_chance": 0.40, "light_col": Color(0.88, 0.90, 0.96), "light_e": 3.8, "flicker": 0.15,
		"sanity_drain": 2.2, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 32.0, "wave": 2, "gain": 0.065, "noise": 0.045},
		"entities": [],
		"loot": {"notebook_item": 0.15, "paper_pen": 0.08, "bandage": 0.05, "ration": 0.03},
		"bases": [],
		"exits": [
			{"to": "L0", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.02, "hidden": true},
		],
	},
	{
		"id": "L37", "num": "37", "title_zh": "浅水", "title_en": "Sublimity",
		"net": false, "net_ms": 0,
		"cls": 0, "builder": "water", "water_h": 0.26, "calm": true, "wiki": "level-37", "wind": 0.15,
		"desc_zh": "纯白瓷砖与浅池，完全无生命。水里有泻盐——泡一会儿，理智会自己回来。",
		"desc_en": "White tile and shallow pools, utterly lifeless. Epsom salt in the water quietly restores sanity.",
		"size": [22, 22], "cell": 5.2, "wall_h": 3.6, "density": 0.33,
		"col_wall": Color(0.85, 0.91, 0.90), "col_floor": Color(0.75, 0.84, 0.84), "col_ceil": Color(0.90, 0.95, 0.95),
		"fog": Color(0.66, 0.78, 0.79), "fog_d": 0.030, "ambient": 0.60,
		"light_chance": 0.28, "light_col": Color(0.85, 0.96, 1.0), "light_e": 2.4, "flicker": 0.06,
		"sanity_drain": 0.55, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 140.0, "wave": 0, "gain": 0.020, "noise": 0.03},
		"entities": [],
		"loot": {"thermos": 0.05},
		"bases": [],
		"exits": [
			{"to": "L11", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.02, "hidden": true},
		],
	},
	{
		"id": "HUB", "num": "Hub", "title_zh": "枢纽厅", "title_en": "The Hub",
		"net": true, "net_ms": 150,
		"cls": 1, "builder": "hub", "recovers": true, "wiki": "the-hub", "wind": 0.08,
		"desc_zh": "无限的中转隧道。门后几乎通向每一层——但大多数门需要对应的层级钥匙。地上偶尔会开出去往 94 的洞。",
		"desc_en": "An endless transit tunnel. Doors lead to nearly every level — most need their Level Key. Holes to Level 94 open in the floor.",
		"size": [30, 6], "cell": 5.2, "wall_h": 4.2, "density": 0.12,
		"col_wall": Color(0.56, 0.54, 0.52), "col_floor": Color(0.48, 0.48, 0.48), "col_ceil": Color(0.45, 0.44, 0.42),
		"fog": Color(0.28, 0.28, 0.26), "fog_d": 0.010, "ambient": 0.72, "ambient_floor": 0.68, "exposure": 1.16, "amb_mult": 0.85,
		"light_chance": 0.60, "light_col": Color(1.0, 0.88, 0.65), "light_e": 4.8, "flicker": 0.02,
		"sanity_drain": -0.4, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 0.0, "wave": 0, "gain": 0.0, "noise": 0.0},
		"entities": [
			{"kind": "keymaster", "chance": 0.02}
		],
		"loot": {"almond": 0.03, "level_key": 0.01},
		"bases": [{"group": "meg", "name_key": "base_meg_alpha", "kind": "home",
			"greeting": "greeting_meg", "trades": "meg"}],
		"exits": [
			{"to": "DOORS", "kind": "door", "style": "glyph", "w": 1, "chance": 1.0},
			{"to": "L94", "kind": "hole", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L26", "num": "26", "title_zh": "欢乐号 =)", "title_en": "The SS Fun =)",
		"net": false, "net_ms": 0,
		"cls": 5, "builder": "cruise", "fun": true, "wiki": "level-26", "wind": 0.60,
		"desc_zh": "彩带、气球、音乐和笑脸。他们都那么友善——友善得过头了。别吃蛋糕。",
		"desc_en": "Streamers, balloons, music and smiles. Everyone's so friendly — too friendly. Don't eat the cake.",
		"size": [36, 18], "cell": 4.0, "wall_h": 3.4, "density": 0.30, "outdoor": true,
		"col_wall": Color(0.78, 0.74, 0.60), "col_floor": Color(0.45, 0.35, 0.25), "col_ceil": Color(0.84, 0.80, 0.70),
		"fog": Color(0.25, 0.35, 0.25), "fog_d": 0.015, "ambient": 0.38, "ambient_floor": 0.35, "exposure": 0.65,
		"sky_top": Color(0.20, 0.32, 0.40), "sky_horizon": Color(0.40, 0.48, 0.55), "sun_e": 0.22,
		"light_chance": 0.35, "light_col": Color(1.0, 0.89, 0.55), "light_e": 1.8, "flicker": 0.05,
		"sanity_drain": 0.3, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 148.0, "wave": 3, "gain": 0.038, "noise": 0.012},
		# 派对之主（Entity 167）原文栖息层：Level Fun、Level 199、Level 188、
		# Level 20（已绝迹）。工程里没有 199 / 188 / 20，Level Fun 也没有独立
		# 层级，只有派对客总部 L26（The SS Fun =)）能放。每局最多一只，
		# 由 level_runtime 的 party_host_roll / party_host_done 两个 meta 控制。
		"entities": [
			{"kind": "partygoer", "chance": 0.08},
			{"kind": "party_host", "chance": 0.5},
			{"kind": "balloon", "chance": 0.03}
		],
		"loot": {"almond": 0.05, "royal": 0.02, "ration": 0.04},
		# 进层保底：派对客总在盯着你，进层就该有东西可拿
		"initial_loot": {"almond": 2, "ration": 1},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
			{"to": "RANDOM", "kind": "water", "style": "pool", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "LEX", "num": "!", "title_zh": "逃命", "title_en": "Run for Your Life",
		"net": false, "net_ms": 0, "hidden": true,
		"cls": 5, "builder": "corridor", "safe_light": true, "wiki": "", "noncanon": true, "wind": 0.06,
		"corr_turn": "spiral", "corr_segs": 10, "corr_rooms": 2,
		"desc_zh": "红色警报下的无限走廊，身后是实体潮。路灯下是安全的——它们不敢进光里。别停。",
		"desc_en": "Red-alert infinite corridor with a horde behind you. Lit spots are safe — they won't enter light. Don't stop.",
		"size": [60, 8], "cell": 3.4, "wall_h": 2.6, "density": 0.0,
		"col_wall": Color(0.62, 0.35, 0.32), "col_floor": Color(0.46, 0.38, 0.35), "col_ceil": Color(0.50, 0.32, 0.28),
		"fog": Color(0.28, 0.18, 0.15), "fog_d": 0.012, "ambient": 0.76, "ambient_floor": 0.72, "exposure": 1.15, "amb_mult": 0.85,
		"light_chance": 0.35, "light_col": Color(0.98, 0.95, 0.98), "light_e": 4.8, "flicker": 0.15,
		"sanity_drain": 1.15, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 74.0, "wave": 1, "gain": 0.055, "noise": 0.028},
		"entities": [{"kind": "horde", "chance": 1.0}],
		"loot": {"almond": 0.04, "glowstick": 0.04, "bandage": 0.03, "ration": 0.03},
		"bases": [],
		"exits": [{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 1.0}],
	},
	{
		"id": "L94", "num": "94", "title_zh": "动画镇", "title_en": "Motion",
		"net": true, "net_ms": 2500,
		"cls": 3, "builder": "toon", "no_ceil": true, "toon": true, "dnight": true, "outdoor": true, "wiki": "level-94", "wind": 0.35,
		"desc_zh": "定格动画里的卡通小镇。入夜，放映开始，它们从角落里走出来。水塔里存着整桶的杏仁水。",
		"desc_en": "A stop-motion cartoon town. At night the screening starts and they step out. The water tower stores Almond Water.",
		"size": [22, 22], "cell": 5.8, "wall_h": 2.1, "density": 0.52,
		"col_wall": Color(0.60, 0.55, 0.43), "col_floor": Color(0.46, 0.51, 0.25), "col_ceil": Color(0.56, 0.54, 0.44),
		"fog": Color(0.60, 0.56, 0.48), "fog_d": 0.012, "ambient": 0.40, "ambient_floor": 0.40, "exposure": 0.74,
		"sky_top": Color(0.44, 0.40, 0.32), "sky_horizon": Color(0.60, 0.56, 0.46), "sun_e": 0.45,
		"lamp": "keep", "light_chance": 0.22, "light_col": Color(1.0, 0.91, 0.69), "light_e": 2.3, "flicker": 0.05,
		"sanity_drain": 0.5, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 88.0, "wave": 2, "gain": 0.028, "noise": 0.018},
		"entities": [
			{"kind": "animation", "chance": 0.06},
			{"kind": "smiler", "chance": 0.04},
			{"kind": "skinstealer", "chance": 0.03},
			{"kind": "dog", "chance": 0.04},
			{"kind": "deathmoth", "chance": 0.03},
			{"kind": "deathrat", "chance": 0.03}
		],
		"loot": {"almond": 0.13, "cloth": 0.03, "plastic": 0.04, "royal": 0.01},
		"bases": [],
		"exits": [
			{"to": "L7", "kind": "door", "style": "house", "w": 1, "chance": 0.5},
			{"to": "L9", "kind": "door", "style": "house", "w": 1, "chance": 0.5},
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.5},
		],
	},
	{	# Level 268「The Bath Room」：Wiki 里它是一扇永远够不到的门（跨层现象），不是可探索关卡。
	# 这套无限浴室仅作为素材保留，hidden=true 无任何入口；真正的 268 由跨层随机事件呈现。
		"id": "L268", "num": "268", "title_zh": "浴室", "title_en": "The Bath Room",
		"net": false, "net_ms": 0, "hidden": true,
		"cls": -1, "cls_tag": "unknown", "builder": "bathroom", "infinite": true, "tile_r": 2, "wiki": "level-268",
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "bathroom",
		"desc_zh": "白瓷砖、粉红的隔断、永远湿漉漉的地板。洗手池里偶尔有皇家口粮。别在隔间前逗留。",
		"desc_en": "White tiles, pink stall walls, eternally wet floor. Royal Rations sometimes turn up at the sinks. Don't linger by the stalls.",
		"size": [18, 16], "cell": 3.6, "wall_h": 2.7, "density": 0.42,
		"col_wall": Color(0.92, 0.90, 0.88), "col_floor": Color(0.68, 0.72, 0.74), "col_ceil": Color(0.88, 0.86, 0.84),
		"fog": Color(0.72, 0.74, 0.75), "fog_d": 0.015, "ambient": 0.74, "ambient_floor": 0.70, "exposure": 0.98, "amb_mult": 0.85,
		"light_chance": 0.45, "light_col": Color(0.9, 0.97, 1.0), "light_e": 3.4, "flicker": 0.10,
		"sanity_drain": 0.7, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 96.0, "wave": 1, "gain": 0.035, "noise": 0.02},
		"entities": [
			{"kind": "clump", "chance": 0.1},
			{"kind": "faceling", "chance": 0.05}
		],
		"loot": {"royal": 0.05, "almond": 0.06, "cloth": 0.05, "chalk": 0.03, "sprayer": 0.02},
		"bases": [],
		"exits": [
			{"to": "L11", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L3999", "num": "3999", "title_zh": "真正的结局", "title_en": "The True Ending",
		"net": true, "net_ms": 100,
		"cls": 0, "builder": "corridor", "safe_light": true, "wiki": "", "hidden": true, "noncanon": true, "wind": 0.05,
		"corr_turn": "rand", "corr_segs": 14, "corr_width": 1.5, "corr_hall": 1,
		"desc_zh": "霓虹的走廊，一杯温热的咖啡。没有实体，没有危险。传说看过'效果检查清单'的人可以许下回家的愿望。",
		"desc_en": "Neon corridors and a warm cup of coffee. No entities, no danger. Legend says those who clear the 'effects checklist' may wish themselves home.",
		"size": [40, 6], "cell": 3.4, "wall_h": 2.8, "density": 0.0,
		"col_wall": Color(0.60, 0.52, 0.70), "col_floor": Color(0.50, 0.42, 0.60), "col_ceil": Color(0.65, 0.55, 0.75),
		"fog": Color(0.40, 0.32, 0.52), "fog_d": 0.012, "ambient": 0.75, "ambient_floor": 0.70, "exposure": 1.22, "amb_mult": 0.85,
		"lamp": "keep", "light_chance": 0.65, "light_col": Color(1.0, 0.90, 0.96), "light_e": 5.5, "flicker": 0.05,
		"sanity_drain": -0.5, "tear_max": 0,
		"anim": {"freq": 60.0, "wave": 1, "gain": 0.02, "noise": 0.008},
		"entities": [], "loot": {"almond": 0.05, "royal": 0.05, "radio": 0.03},
		"bases": [],
		"exits": [{"to": "HUB", "kind": "door", "style": "wish", "w": 1, "chance": 1.0, "note": "wish"}],
		"special": "l3999",
	},
	{
		"id": "L666", "num": "666", "title_zh": "欢迎来到地狱", "title_en": "Welcome To Hell",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "unknown", "builder": "dark", "wiki": "level-666", "wind": 0.20,
		"desc_zh": "温度在爬升。铁门后传来的不是蜂鸣，是心跳。'它知道你做了什么。'——别回应任何名字。",
		"desc_en": "The heat climbs. Behind the iron doors is a heartbeat, not a hum. 'It knows what you did.' — Don't answer any name.",
		"size": [20, 20], "cell": 4.0, "wall_h": 3.2, "density": 0.40,
		"col_wall": Color(0.52, 0.24, 0.18), "col_floor": Color(0.34, 0.20, 0.16), "col_ceil": Color(0.40, 0.22, 0.16),
		"fog": Color(0.25, 0.12, 0.08), "fog_d": 0.018, "ambient": 0.65, "ambient_floor": 0.60, "exposure": 1.25, "amb_mult": 0.75,
		"lamp": "keep", "light_chance": 0.45, "light_col": Color(1.0, 0.78, 0.45), "light_e": 5.6, "flicker": 0.15,
		"sanity_drain": 1.6, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 54.0, "wave": 3, "gain": 0.05, "noise": 0.05},
		"entities": [
			{"kind": "hellspawn", "chance": 0.22},
			{"kind": "wretch", "chance": 0.1},
			{"kind": "duller", "chance": 0.08}
		],
		"loot": {"firesalt": 0.06, "liquid_pain": 0.04, "bandage": 0.05},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.02, "hidden": true},
		],
	},
	{
		"id": "L404", "num": "404", "title_zh": "我亲爱的碎片", "title_en": "my dearly fragmented",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "none", "builder": "abstract", "no_ceil": true, "outdoor": true, "infinite": true, "wiki": "level-404", "wind": 1.00,
		"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "abstract",
		"desc_zh": "平面在此相交、对折与弯折，宛若在重压下崩溃的硬盘。走廊突然截断在半空，超现实的几何体互相穿插，同一物件过度重复，秩序在故障中破碎。",
		"desc_en": "Planes intersect, bisect and bend like a dying hard drive under data weight. Fractured corridors sever mid-air amid surreal, orderly glitch geometry.",
		"size": [24, 24], "cell": 4.2, "wall_h": 4.5, "density": 0.2,
		"col_wall": Color(0.65, 0.15, 0.18), "col_floor": Color(0.18, 0.16, 0.22), "col_ceil": Color(0.24, 0.12, 0.20),
		"fog": Color(0.20, 0.06, 0.10), "fog_d": 0.025, "ambient": 0.48,
		"lamp": "keep", "light_chance": 0.2, "light_col": Color(1.0, 0.35, 0.45), "light_e": 2.5, "flicker": 0.3,
		"sanity_drain": 1.8, "tear_max": 3, "tear_anywhere": true,
		"anim": {"freq": 72.0, "wave": 3, "gain": 0.045, "noise": 0.06},
		"entities": [
			{"kind": "wm_face", "chance": 0.16},
			{"kind": "hack", "chance": 0.12}
		],
		"loot": {"warpberries": 0.06, "firesalt": 0.04, "almond": 0.04},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.02, "hidden": true},
		],
		"special": "l404",
	},
	{
		"id": "L601", "num": "601", "title_zh": "终点", "title_en": "The End",
		"net": true, "net_ms": 320,
		"cls": -1, "cls_tag": "unknown", "builder": "library", "infinite": true, "ssao_i": 1.2, "exposure": 0.95, "wiki": "level-601", "wind": 0.04,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "library_end",
		"desc_zh": "无尽书架与一台静止的老式终端机。屏幕蓝光微微颤动，它试图让你相信一切已经结束。据说走廊深处能听到书页翻动的沙沙声。",
		"desc_en": "Endless shelves and a solitary CRT terminal humming softly in the dark. Rumor says you can hear pages rustling in the depths.",
		"size": [20, 14], "cell": 4.6, "wall_h": 3.4, "density": 0.55,
		"col_wall": Color(0.55, 0.42, 0.28), "col_floor": Color(0.44, 0.34, 0.22), "col_ceil": Color(0.5, 0.42, 0.3),
		"fog": Color(0.35, 0.28, 0.2), "fog_d": 0.04, "ambient": 0.45,
		"light_chance": 0.2, "light_col": Color(0.9, 0.8, 0.5), "light_e": 2.6, "flicker": 0.15,
		"sanity_drain": 0.9, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 45.0, "wave": 0, "gain": 0.02, "noise": 0.01},
		"entities": [
			{"kind": "partygoer", "chance": 0.06}
		],
		"loot": {"paper_pen": 0.1, "notebook_item": 0.05, "squirt": 0.02, "warpberries": 0.03},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "door", "style": "wish", "w": 1, "chance": 0.3},
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.02, "hidden": true},
		],
		"special": "lend",
	},
	{
		"id": "L283", "num": "283", "title_zh": "游乐场", "title_en": "PlayLand",
		"net": false, "net_ms": 0,
		"cls": 3, "builder": "playland", "infinite": false, "wiki": "level-283", "wind": 0.08,
		"desc_zh": "室内游乐场拼成的巨型复合体：缠绕的塑料管道、五十英尺高的充气城堡、深不见底的球池、迷宫走廊与休息区。彩绘在剥落，Carnies 在暗处看着你。",
		"desc_en": "A megastructure of conjoined indoor playgrounds: winding plastic Tubes, fifty-foot inflatable Fortresses, bottomless Ball Pits, maze corridors and Lounges. The paint is peeling; Carnies watch from the dark.",
		"size": [36, 36], "cell": 4.0, "wall_h": 5.6, "density": 0.30, "dnight": true,
		"col_wall": Color(0.86, 0.62, 0.30), "col_floor": Color(0.70, 0.48, 0.30), "col_ceil": Color(0.92, 0.78, 0.52),
		"fog": Color(0.66, 0.5, 0.3), "fog_d": 0.022, "ambient": 0.65, "ambient_floor": 0.55, "exposure": 0.98,
		"light_chance": 0.38, "light_col": Color(1.0, 0.88, 0.55), "light_e": 3.4, "flicker": 0.15,
		"sanity_drain": 0.7, "tear_max": 3, "tear_dark_bias": true,
		"anim": {"freq": 90.0, "wave": 1, "gain": 0.03, "noise": 0.015},
		"entities": [
			{"kind": "dog", "chance": 0.06},
			{"kind": "smiler", "chance": 0.05},
			{"kind": "skinstealer", "chance": 0.04},
			{"kind": "wretch", "chance": 0.04},
			{"kind": "clump", "chance": 0.04},
			{"kind": "carny", "chance": 0.05}
		],
		"loot": {"ration": 0.06, "squirt": 0.03, "chalk": 0.04, "marker": 0.03, "glowstick": 0.03, "presses": 0.05},
		"bases": [],
		"exits": [
			{"to": "L26", "kind": "door", "style": "wood", "w": 1, "chance": 0.35},
			{"to": "L0", "kind": "door", "style": "wood", "w": 1, "chance": 0.3},
			{"to": "L8", "kind": "hole", "w": 1, "chance": 0.25},
			{"to": "L4", "kind": "hole", "w": 1, "chance": 0.2},
			{"to": "L1", "kind": "noclip", "surface": "floor", "w": 1, "chance": 0.2},
		],
		"special": "l283",
	},
	{
		"id": "L421", "num": "421", "title_zh": "塑料马里亚纳", "title_en": "Plastic Mariana",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "unknown", "builder": "ballpit", "infinite": false, "wiki": "level-421", "wind": 0.05,
		"desc_zh": "塑料球构成的无尽海洋。一旦陷落便持续下沉，静电噪声随深度愈发尖锐；深处潜伏着将人拖向海沟的肉质纤毛。极难逃脱。",
		"desc_en": "An ocean of plastic balls. Sinking cannot be stopped; static screams louder with depth, and ciliated flesh lurks in the trench below.",
		"size": [28, 28], "cell": 4.2, "wall_h": 4.8, "density": 0.20,
		"col_wall": Color(0.48, 0.40, 0.54), "col_floor": Color(0.35, 0.28, 0.42), "col_ceil": Color(0.40, 0.32, 0.46),
		"fog": Color(0.24, 0.18, 0.28), "fog_d": 0.018, "ambient": 0.70, "ambient_floor": 0.65, "exposure": 1.10, "amb_mult": 0.85,
		"lamp": "keep", "light_chance": 0.40, "light_col": Color(0.95, 0.85, 1.0), "light_e": 4.6, "flicker": 0.15,
		"sanity_drain": 2.4, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 160.0, "wave": 1, "gain": 0.07, "noise": 0.085},
		"entities": [{"kind": "wretch", "chance": 0.02}],
		"loot": {"plastic": 0.15, "cloth": 0.06, "almond": 0.04},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.01, "hidden": true},
		],
	},
	{
		"id": "L906", "num": "906", "title_zh": "天鹅座档案", "title_en": "The Cygnus Archive",
		"net": true, "net_ms": 160,
		"cls": -1, "cls_tag": "Blanche", "builder": "library", "infinite": false, "wiki": "level-906", "wind": 0.04,
		# L906 改回单张手工生成器（l906_archive.gd）：chunk 房间套件出不来通顶书架与彩玻顶。
		"desc_zh": "一座似乎无尽的图书馆，哥特、维多利亚与巴洛克风格混在一起。烛台照亮高得看不见顶的书架，木地板上铺着带金色纹饰的蓝丝绒地毯。Blanche 与 Light Guides 住在这里。",
		"desc_en": "A seemingly endless library mixing gothic, Victorian and baroque architecture. Candelabras light shelves that climb out of sight; blue velvet carpets with golden ornaments cover the wooden floor. Blanche and the Light Guides live here.",
		"size": [24, 24], "cell": 4.5, "wall_h": 3.8, "density": 0.35,
		"col_wall": Color(0.42, 0.26, 0.14), "col_floor": Color(0.12, 0.30, 0.18), "col_ceil": Color(0.88, 0.84, 0.76),
		"fog": Color(0.78, 0.74, 0.65), "fog_d": 0.008, "ambient": 0.80, "ambient_floor": 0.78, "exposure": 0.90,
		"light_chance": 0.45, "light_col": Color(1.0, 0.92, 0.78), "light_e": 2.0, "light_range": 8.5, "flicker": 0.0,
		"sanity_drain": 0.0, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 40.0, "wave": 0, "gain": 0.01, "noise": 0.005},
		"entities": [
			{"kind": "blanche", "chance": 0.02},
			{"kind": "lightguide", "chance": 0.05}
		],
		"loot": {"paper_pen": 0.10, "notebook_item": 0.08, "almond": 0.05, "radio": 0.03},
		"bases": [],
		"exits": [
			{"to": "SAFE", "kind": "door", "style": "wish", "w": 1, "chance": 1.0},
		],
		"special": "l906",
	},
	{
		"id": "L21", "num": "21", "title_zh": "编号之门", "title_en": "Numbered Doors",
		"net": false, "net_ms": 0,
		"cls": 4, "builder": "fourdoors", "infinite": true, "wiki": "level-21", "wind": 0.10,
		# 四门房间网格：走廊钉在局部 x=0/4、z=0/4，每个房间四条边各一个拱门。
		"gen": "chunk", "chunk_gen": "maze", "maze_kit": "fourdoors",
		"amb_mult": 1.0, "exposure": 1.0,
		"desc_zh": "四条极长的走廊在中心交汇成一个小广场。广场上摆着椅子与一张书桌，四条走廊两侧等距排布着数不尽的编号门：8–20 号通对应层级，105 号通 Level 0，无标签的门通 Level 1.5。",
		"desc_en": "Four immense hallways meet at a central square with chairs and a desk. Numbered doors line the corridors: 8–20 lead to their levels, 105 to Level 0, unlabeled doors to Level 1.5.",
		"size": [48, 48], "cell": 3.5, "wall_h": 3.0, "density": 0.0,
		"col_wall": Color(0.65, 0.68, 0.72), "col_floor": Color(0.42, 0.40, 0.38), "col_ceil": Color(0.70, 0.72, 0.75),
		"fog": Color(0.52, 0.55, 0.60), "fog_d": 0.02, "ambient": 0.65,
		"light_chance": 0.45, "light_col": Color(0.95, 0.95, 1.0), "light_e": 2.4, "flicker": 0.15,
		"sanity_drain": 0.6, "tear_max": 2,
		"anim": {"freq": 100.0, "wave": 1, "gain": 0.04, "noise": 0.03},
		"entities": [
			{"kind": "clicker", "chance": 0.06}
		], "loot": {"ration": 0.05, "water_bottle": 0.06},
		"bases": [],
		"exits": [
			{"to": "L9", "kind": "door", "style": "train", "w": 1, "chance": 0.4},
			{"to": "L0", "kind": "door", "style": "train", "w": 1, "chance": 0.3},
			{"to": "L26", "kind": "door", "style": "stall", "w": 1, "chance": 0.2},
		],
		"special": "l21",
	},
	{
		"id": "L232", "num": "232", "title_zh": "古董店", "title_en": "The Antique Store",
		"net": false, "net_ms": 0,
		"cls": -1, "cls_tag": "Ψ", "builder": "library", "antique": true, "infinite": true, "wiki": "level-232", "wind": 0.05,
		"gen": "chunk", "chunk_gen": "rooms", "room_kit": "library_antique",
		"desc_zh": "迷宫般的无尽古董店。狭窄过道两侧是摆满老旧花瓶、黑胶唱片、油画与维多利亚家具的高货架。久留会感到被窥视与低语。难度 Ψ：精神危害。",
		"desc_en": "A labyrinthine infinite antique shop. High shelves line narrow aisles, loaded with dusty vases, vinyls, paintings and Victorian furniture. Unsettling whispers linger. Difficulty Ψ.",
		"size": [26, 26], "cell": 3.8, "wall_h": 3.6, "density": 0.40,
		"col_wall": Color(0.48, 0.35, 0.26), "col_floor": Color(0.38, 0.28, 0.25), "col_ceil": Color(0.44, 0.35, 0.28),
		"fog": Color(0.24, 0.20, 0.16), "fog_d": 0.015, "ambient": 0.65, "ambient_floor": 0.60, "exposure": 0.98, "amb_mult": 0.75,
		"light_chance": 0.40, "light_col": Color(1.0, 0.88, 0.65), "light_e": 3.2, "flicker": 0.10,
		"sanity_drain": 2.5, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 80.0, "wave": 2, "gain": 0.05, "noise": 0.035},
		"entities": [],
		"loot": {"notebook_item": 0.08, "paper_pen": 0.06, "almond": 0.05, "radio": 0.04, "cloth": 0.06},
		"bases": [],
		"exits": [
			{"to": "L5", "kind": "door", "style": "gate", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L33", "num": "33", "title_zh": "无尽商场", "title_en": "The Infinite Mall",
		"net": true, "net_ms": 220,
		"cls": 2, "builder": "garage", "wiki": "level-33", "wind": 0.09,
		"gar_col_step": 5, "gar_ramp": true, "gar_cars": 0.3, "gar_zone": "green",
		"desc_zh": "废弃的购物中心。越往深处走，商场越旧：墙纸剥落、霉斑蔓延、地面开始积水，灯从偶尔闪烁到彻底不亮。Hound、Duller、Death Rat 与 Skin-Stealer 会随腐蚀加深而变多。",
		"desc_en": "An abandoned shopping mall. The deeper you go, the more corroded it becomes: wallpaper peels, mold spreads, water floods the floor, lights fail. Hounds, Dullers, Death Rats and Skin-Stealers grow more common as it decays.",
		"size": [20, 20], "cell": 4.4, "wall_h": 3.4, "density": 0.35,
		"col_wall": Color(0.70, 0.68, 0.64), "col_floor": Color(0.68, 0.66, 0.62), "col_ceil": Color(0.65, 0.65, 0.62),
		"fog": Color(0.55, 0.52, 0.48), "fog_d": 0.018, "ambient": 0.58, "ambient_floor": 0.52, "exposure": 0.95,
		"light_chance": 0.40, "light_col": Color(0.95, 0.95, 0.9), "light_e": 3.6, "flicker": 0.10,
		"sanity_drain": 0.5, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 88.0, "wave": 1, "gain": 0.03, "noise": 0.02},
		"entities": [
			{"kind": "dog", "chance": 0.04},
			{"kind": "duller", "chance": 0.05},
			{"kind": "deathrat", "chance": 0.05},
			{"kind": "skinstealer", "chance": 0.02},
			{"kind": "smiler", "chance": 0.02},
			{"kind": "anithika", "chance": 0.01}
		],
		"loot": {"cloth": 0.05, "plastic": 0.06, "phone": 0.02, "fire_axe": 0.02, "squirt": 0.03},
		"bases": [{"group": "meg", "name_key": "base_meg_gamma", "kind": "trade", "greeting": "greeting_meg", "trades": "meg"}],
		"exits": [
			{"to": "L11", "kind": "door", "style": "glass", "w": 1, "chance": 1.0},
		],
		"special": "l33",
	},
	{
		"id": "L810", "num": "810", "title_zh": "终究", "title_en": "Terminus",
		"net": true, "net_ms": 1600,
		"cls": 2, "builder": "garage", "wiki": "", "hidden": true, "noncanon": true, "wind": 0.10,
		"gar_col_step": 4, "gar_cars": 0.7, "gar_zone": "yellow",
		"desc_zh": "灰白色的无限候机厅。座位成排,登机牌的日期模糊。广播偶尔会念出悲伤的航班名。",
		"desc_en": "A gray-white infinite departure lounge. Rows of seats, the flight dates faded. The intercom sometimes reads out sorrowful flight names.",
		"size": [22, 22], "cell": 4.6, "wall_h": 3.2, "density": 0.35,
		"col_wall": Color(0.75, 0.75, 0.72), "col_floor": Color(0.62, 0.62, 0.6), "col_ceil": Color(0.8, 0.8, 0.78),
		"fog": Color(0.56, 0.56, 0.54), "fog_d": 0.025, "ambient": 0.62, "ambient_floor": 0.56, "exposure": 0.86,
		"light_chance": 0.35, "light_col": Color(0.9, 0.92, 0.95), "light_e": 2.3, "flicker": 0.2,
		"sanity_drain": 0.8, "tear_max": 3, "tear_dark_bias": true,
		"anim": {"freq": 83.0, "wave": 1, "gain": 0.03, "noise": 0.02},
		"entities": [{"kind": "faceling", "chance": 0.08}],
		"loot": {"ration": 0.05, "water_bottle": 0.05, "phone": 0.02},
		"bases": [],
		"exits": [{"to": "L283", "kind": "door", "style": "gate", "w": 1, "chance": 1.0}, {"to": "L33", "kind": "noclip", "surface": "floor", "w": 1, "chance": 0.5}],
	},
	{
		"id": "L388", "num": "388", "title_zh": "丰收计划", "title_en": "The Harvest Project",
		"net": true, "net_ms": 2100,
		"cls": -1, "cls_tag": "Restricted", "builder": "field", "no_ceil": true, "outdoor": true, "wiki": "level-388", "wind": 0.55,
		"field_road_off": 0.35, "field_road_bend": -4.0, "field_crop": "wheat", "field_hay": 6,
		"desc_zh": "猩红色的枫树林，土壤里含重铬酸钾与氯化铝。白天天空米黄、气温约 35°C；入夜转为暗红，降到 -15°C。B.N.T.G. 把这里当作机密资产，因为林中的 Species-388 有巨大的经济价值。",
		"desc_en": "A scarlet maple forest growing from soil rich in potassium dichromate and aluminium chloride. Day: beige-yellow sky, about 35°C. Night: dark red, around -15°C. The B.N.T.G. treats the level as a secret asset because of Species-388.",
		"size": [26, 26], "cell": 5.2, "wall_h": 2.2, "density": 0.05,
		"col_wall": Color(0.85, 0.55, 0.35), "col_floor": Color(0.82, 0.60, 0.35), "col_ceil": Color(0.9, 0.65, 0.45),
		"fog": Color(0.68, 0.48, 0.32), "fog_d": 0.014, "ambient": 0.46, "ambient_floor": 0.46, "exposure": 0.78,
		"sky_top": Color(0.50, 0.34, 0.24), "sky_horizon": Color(0.78, 0.62, 0.45), "sun_e": 0.48,
		"light_chance": 0.15, "light_col": Color(1.0, 0.7, 0.4), "light_e": 2.0, "flicker": 0.05,
		"sanity_drain": 0.2, "tear_max": 1,
		"anim": {"freq": 70.0, "wave": 0, "gain": 0.02, "noise": 0.008},
		"entities": [
			{"kind": "species388", "chance": 0.08}
		], "loot": {"warpberries": 0.08, "almond": 0.05},
		"bases": [],
		"exits": [
			{"to": "L4", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
		],
		"special": "l388",
	},
	{
		"id": "L93", "num": "93", "title_zh": "山巅", "title_en": "The Summit",
		"net": false, "net_ms": 0,
		"cls": 4, "builder": "mountain", "no_ceil": true, "outdoor": true, "infinite": true, "wiki": "level-93", "wind": 0.85,
		"gen": "chunk", "chunk_gen": "outdoor", "outdoor_kit": "mountain",
		"desc_zh": "一座看似没有山基的无尽孤峰，酷似喜马拉雅山脉与珠穆朗玛峰。所有实体在此死亡。狂暴的风雪撕扯着视野，极度的严寒不断削减理智与体温。",
		"desc_en": "A seemingly baseless mountain resembling Mount Everest. All discovered entities perish here. Howling blizzards, sheer rock faces, and fatal subzero cold.",
		"size": [26, 26], "cell": 4.5, "wall_h": 6.0, "density": 0.35,
		"col_wall": Color(0.32, 0.35, 0.38), "col_floor": Color(0.75, 0.80, 0.86), "col_ceil": Color(0.70, 0.75, 0.82),
		"fog": Color(0.60, 0.66, 0.72), "fog_d": 0.045, "ambient": 0.35, "ambient_floor": 0.35, "exposure": 0.68,
		"sky_top": Color(0.35, 0.42, 0.52), "sky_horizon": Color(0.55, 0.60, 0.68), "sun_e": 0.32,
		"light_chance": 0.15, "light_col": Color(0.85, 0.92, 1.0), "light_e": 2.2, "flicker": 0.2,
		"sanity_drain": 2.2, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 35.0, "wave": 2, "gain": 0.05, "noise": 0.04},
		"entities": [],
		"loot": {"firesalt": 0.08, "bandage": 0.06, "almond": 0.04},
		"bases": [],
		"exits": [
			{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 0.01, "hidden": true},
		],
	},
	{
		"id": "L974", "num": "974", "title_zh": "凯蒂的家", "title_en": "Kitty's House",
		"net": true, "net_ms": 20,
		"cls": 0, "builder": "house", "infinite": false, "wiki": "level-974", "wind": 0.30,
		"desc_zh": "约 970 平方英尺的全粉色住宅，只有餐厅和卧室真正配了家具，主卧空着，只留一张粉白猫床。屋主 Kitty 高约 3.2 米。窗户里显示的是画出来的户外。",
		"desc_en": "A 970 sq ft pink-themed home. Only the dining room and the normal bedroom are furnished; the master bedroom is empty but for a pink-and-white cat bed. Kitty stands about 3.2 m tall. Windows show painted outdoor scenes.",
		"size": [10, 10], "cell": 3.2, "wall_h": 2.8, "density": 0.0,
		"col_wall": Color(0.72, 0.58, 0.62), "col_floor": Color(0.65, 0.50, 0.56), "col_ceil": Color(0.75, 0.65, 0.68),
		"fog": Color(0.70, 0.62, 0.66), "fog_d": 0.005, "ambient": 0.38, "ambient_floor": 0.38, "exposure": 0.62,
		"light_chance": 0.50, "light_col": Color(1.0, 0.92, 0.94), "light_e": 1.5, "flicker": 0.0,
		"sanity_drain": 0.0, "tear_max": 1, "tear_wall_only": true, "tear_dark_bias": false,
		"anim": {"freq": 40.0, "wave": 0, "gain": 0.008, "noise": 0.003},
		"entities": [
			{"kind": "kitty", "chance": 0.05}
		],
		"loot": {"almond": 0.10, "ration": 0.08, "squirt": 0.05, "paper_pen": 0.05},
		"bases": [],
		"exits": [
			{"to": "SAFE", "kind": "door", "style": "house", "w": 1, "chance": 1.0},
		],
	},

]

var by_id := {}

func _ready() -> void:
	_init_by_id()

func _init_by_id() -> void:
	for d in LEVELS:
		var copied: Dictionary = d.duplicate()
		_apply_amb_defaults(copied)
		by_id[copied["id"]] = copied

func _apply_amb_defaults(d: Dictionary) -> void:
	var id: String = str(d.get("id", ""))
	if id == "L6" or bool(d.get("silence", false)):
		# 消音室（L6）：原文就是 soundproof room，不该有任何底噪。
		d["amb"] = "none"
		d["amb_vol"] = -80.0
		return
	if not d.has("amb"):
		var builder: String = str(d.get("builder", ""))
		var cls: int = int(d.get("cls", -1))
		if id == "L666":
			d["amb"] = "none"
			d["amb_vol"] = -30.0
		elif id == "L93":
			d["amb"] = "drone"
			d["amb_vol"] = -24.0
		elif id == "HUB" or cls == 0:
			d["amb"] = "hum"
			d["amb_vol"] = -8.0
		elif builder in ["station", "garage"]:
			d["amb"] = "hum+drone"
			d["amb_vol"] = -12.0
		elif builder in ["cave", "water", "field", "dark", "city", "suburb"]:
			d["amb"] = "drone"
			d["amb_vol"] = -12.0
		elif builder in ["maze", "office", "hotel", "pipes", "bathroom", "library", "corridor", "fun", "playland", "toon"]:
			d["amb"] = "hum"
			d["amb_vol"] = -12.0
		else:
			d["amb"] = "hum"
			d["amb_vol"] = -12.0
	elif not d.has("amb_vol"):
		d["amb_vol"] = -12.0

func get_def(id: String) -> Dictionary:
	if by_id.is_empty():
		_init_by_id()
	var k := str(ALIAS.get(id, id))
	return by_id.get(k, {})

func title_of(id: String) -> String:
	var d := get_def(id)
	if d.is_empty():
		return id
	var t2 = d.get("title_zh" if L.current == "zh" else "title_en", "")
	return "Level " + str(d.get("num", id)) + " · " + str(t2)

func class_of(id: String) -> String:
	var d := get_def(id)
	var c: int = d.get("cls", -1)
	if c < 0:
		var tag := str(d.get("cls_tag", ""))
		if CLASS_TAGS.has(tag):
			var te: Array = CLASS_TAGS[tag]
			return te[0] if L.current == "zh" else te[1]
	var e: Array = CLASS_TEXT.get(c, CLASS_TEXT[-1])
	return e[0] if L.current == "zh" else e[1]

## 选层器/终端用的短标签：数字难度直接给数字，特殊框给原始标记。
func class_short(id: String) -> String:
	var d := get_def(id)
	var c: int = d.get("cls", -1)
	if c >= 0:
		return str(c)
	var tag := str(d.get("cls_tag", ""))
	if tag == "" or tag == "none":
		return "—"
	return tag

func has_net(id: String) -> bool:
	return get_def(id).get("net", false)

func net_ms(id: String) -> int:
	return get_def(id).get("net_ms", 0)

func wiki_url(id: String) -> String:
	var d := get_def(id)
	var slug := str(d.get("wiki", ""))
	# 空 slug 表示 Wikidot 上没有对应页面（非正典内容），不要拼出一个必然 404 的链接。
	if slug == "":
		return ""
	return "https://backrooms-wiki.wikidot.com/" + slug

func fallback_targets(id: String) -> Array:
	return GRAPH.get(id, [])

## 出口概率判定。Wiki 写的是"可能"通到别处，那每个出口都该有自己的骰子。
##
## 算法：
##   1. 遍历本层 exits 里 kind == method 的条目，记下 matched；
##   2. 每条各自按 chance 掷一次（chance 缺省 1.0，必中），命中的进候选；
##   3. 候选按 w 加权抽一个（w 缺省 1），返回它的 to；
##   4. 一条都没中时 target 为空串，调用方改用 fallback_targets。
##
## 返回 {"matched": 同类出口数, "target": 命中的目标}。
## matched == 0 表示本层没有这种出口（例如 /tp 的 command），调用方保留原目标。
func roll_exit_target(from_id: String, method: String) -> Dictionary:
	var def := get_def(from_id)
	var matched := 0
	var hits: Array = []
	for e in def.get("exits", []):
		if bool(e.get("hidden", false)):
			continue
		if str(e.get("kind", "")) != method:
			continue
		matched += 1
		if randf() <= float(e.get("chance", 1.0)):
			hits.append(e)
	if hits.is_empty():
		return {"matched": matched, "target": ""}
	var total := 0.0
	for e in hits:
		total += maxf(0.0, float(e.get("w", 1)))
	if total <= 0.0:
		return {"matched": matched, "target": str(hits[0].get("to", ""))}
	var r := randf() * total
	for e in hits:
		r -= maxf(0.0, float(e.get("w", 1)))
		if r <= 0.0:
			return {"matched": matched, "target": str(e.get("to", ""))}
	return {"matched": matched, "target": str(hits[hits.size() - 1].get("to", ""))}

func all_ids(include_hub := true, include_hidden := false) -> Array:
	# 隐藏层（如 Level !）不进任何随机池和列表，只能靠特定条件进入。
	var out := []
	for d in LEVELS:
		if not include_hub and d["id"] == "HUB":
			continue
		if not include_hidden and bool(d.get("hidden", false)):
			continue
		out.append(d["id"])
	return out
