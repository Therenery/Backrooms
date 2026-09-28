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

# 通用随机切出点的兜底去向（当出口目标层尚未实装时，也不生成虚假专属门）；
# 只用于 noTearExits=false 的层，权重按主群邻接设置。
const GRAPH := {
	"L0": ["L1"],
	"L1": ["L2", "HUB"],
	"L2": ["L1", "L3", "L4"],
	"L3": ["L4", "L2"],
	"L4": ["L3", "L5", "L6"],
	"L5": ["L4", "L6", "L3"],
	"L6": ["L7"],
	"L7": ["L8", "L9", "L37"],
	"L8": ["L9", "L4"],
	"L9": ["L11", "L10"],
	"L10": ["L11"],
	"L11": ["HUB", "L1", "L37", "LFUN", "L0", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10", "L94", "LEX"],
	"L37": ["L11", "L7"],
	"HUB": [],
	"LFUN": ["L4", "L94"],
	"LEX": ["L0", "L11", "HUB"],
	"L94": ["L7", "L9"],
}

const LEVELS := [
	{
		"id": "L0", "num": "0", "title_zh": "黄色的房间", "title_en": "The Yellow Rooms",
		"cls": 1, "builder": "maze", "wiki": "level-0",
		"desc_zh": "潮湿地毯、黄色墙纸、荧光灯的嗡鸣。这里不直线工作——你走过的路会在背后改变。",
		"desc_en": "Damp carpet, yellow wallpaper, fluorescent hum. Non-linear: halls shift behind you.",
		"size": [22, 22], "cell": 4.2, "wall_h": 2.9, "density": 0.40,
		"col_wall": Color(0.85, 0.80, 0.54), "col_floor": Color(0.75, 0.68, 0.45), "col_ceil": Color(0.89, 0.84, 0.61),
		"fog": Color(0.78, 0.72, 0.49), "fog_d": 0.030, "ambient": 0.55,
		"light_chance": 0.35, "light_col": Color(1.0, 0.95, 0.75), "light_e": 2.6, "flicker": 0.35,
		"sanity_drain": 1.0, "tear_max": 4, "tear_wall_only": true, "tear_dark_bias": true,
		"anim": {"freq": 108.0, "wave": 1, "gain": 0.030, "noise": 0.012},
		"entities": [],
		"loot": {"almond": 0.07, "ration": 0.03, "cloth": 0.04, "plastic": 0.03, "paper_pen": 0.03, "sticky_note": 0.035, "chalk": 0.03, "marker": 0.015, "notebook_item": 0.008},
		"bases": [],
		"exits": [{"to": "L1", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0}],
	},
	{
		"id": "L1", "num": "1", "title_zh": "可居区", "title_en": "The Habitable Zone",
		"cls": 1, "builder": "garage", "wiki": "level-1",
		"desc_zh": "水泥 halls 与停车场。头顶管道会响；这里有 M.E.G. 阿尔法基地、商人之堡和汤姆餐馆。",
		"desc_en": "Concrete halls and parking decks. Pipes knock overhead. Home to Base Alpha, Trader's Keep and Tom's Diner.",
		"size": [20, 20], "cell": 8.0, "wall_h": 3.3, "density": 0.30,
		"col_wall": Color(0.60, 0.60, 0.58), "col_floor": Color(0.37, 0.37, 0.36), "col_ceil": Color(0.42, 0.42, 0.41),
		"fog": Color(0.29, 0.29, 0.28), "fog_d": 0.020, "ambient": 0.36,
		"light_chance": 0.18, "light_col": Color(0.79, 0.84, 0.88), "light_e": 3.6, "flicker": 0.14,
		"sanity_drain": 1.3, "tear_max": 3, "tear_dark_bias": true,
		"anim": {"freq": 62.0, "wave": 2, "gain": 0.045, "noise": 0.022},
		"entities": [{"kind": "duller", "chance": 0.030}, {"kind": "deathmoth", "chance": 0.04},
			{"kind": "jerry", "chance": 0.02}, {"kind": "dog", "chance": 0.012}],
		"loot": {"almond": 0.09, "firesalt": 0.03, "cloth": 0.05, "plastic": 0.05, "alcohol": 0.02,
			"gunpowder": 0.012, "electro": 0.02, "paper_pen": 0.04, "sticky_note": 0.04, "chalk": 0.035, "marker": 0.02, "notebook_item": 0.01, "fire_ext": 0.01},
		"bases": [
			{"group": "meg", "name_key": "base_meg_alpha", "kind": "home", "greeting": "greeting_meg",
				"trades": "meg"},
			{"group": "bntg", "name_key": "base_bntg_keep", "kind": "trade", "greeting": "greeting_trader",
				"trades": "bntg"},
			{"group": "tom", "name_key": "base_toms", "kind": "food", "greeting": "greeting_tom",
				"trades": "tom"},
		],
		"exits": [
			{"to": "L2", "kind": "noclip", "surface": "wall", "w": 3, "chance": 1.0},
			{"to": "HUB", "kind": "door", "style": "glyph", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L2", "num": "2", "title_zh": "管道", "title_en": "Abandoned Utility Halls",
		"cls": 2, "builder": "maze", "wiki": "level-2",
		"desc_zh": "闷热的维修走廊，机器与管线。最常见的出口是通往 Level 1、3、4 的未上锁的门。",
		"desc_en": "Sweltering utility halls of machinery and pipes. Exits: unlocked doors to Levels 1, 3, 4.",
		"size": [26, 26], "cell": 2.9, "wall_h": 2.4, "density": 0.52,
		"col_wall": Color(0.36, 0.39, 0.34), "col_floor": Color(0.24, 0.27, 0.24), "col_ceil": Color(0.28, 0.30, 0.26),
		"fog": Color(0.17, 0.20, 0.17), "fog_d": 0.062, "ambient": 0.18,
		"light_chance": 0.20, "light_col": Color(1.0, 0.85, 0.63), "light_e": 1.7, "flicker": 0.55,
		"sanity_drain": 1.8, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 84.0, "wave": 3, "gain": 0.030, "noise": 0.045},
		"entities": [{"kind": "smiler", "chance": 0.05}, {"kind": "deathmoth", "chance": 0.05},
			{"kind": "clump", "chance": 0.02}],
		"loot": {"cloth": 0.05, "plastic": 0.05, "alcohol": 0.015, "gunpowder": 0.015, "dynamite": 0.004,
			"blasting_cap": 0.008, "electro": 0.02, "almond": 0.05, "paper_pen": 0.02, "sticky_note": 0.02, "chalk": 0.025, "marker": 0.012, "fire_ext": 0.015},
		"bases": [],
		"exits": [
			{"to": "L1", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
			{"to": "L3", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
			{"to": "L4", "kind": "door", "style": "metal", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L3", "num": "3", "title_zh": "电站", "title_en": "Electrical Station",
		"cls": 3, "builder": "maze", "wiki": "level-3",
		"desc_zh": "砖石机房与电线隧道。越往里越热，墙壁周期性地泛紫——他们管那叫“紫化”。",
		"desc_en": "Brick machine rooms and cable tunnels; hotter deeper in, walls cycle purple — 'purpification'.",
		"size": [26, 26], "cell": 3.6, "wall_h": 3.1, "density": 0.44, "purple": true,
		"col_wall": Color(0.30, 0.31, 0.35), "col_floor": Color(0.20, 0.21, 0.24), "col_ceil": Color(0.25, 0.26, 0.30),
		"fog": Color(0.13, 0.13, 0.18), "fog_d": 0.085, "ambient": 0.16,
		"light_chance": 0.10, "light_col": Color(0.81, 0.84, 0.91), "light_e": 1.8, "flicker": 0.75,
		"sanity_drain": 1.5, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 120.0, "wave": 3, "gain": 0.030, "noise": 0.038},
		"entities": [{"kind": "clump", "chance": 0.05}, {"kind": "smiler", "chance": 0.05},
			{"kind": "wretch", "chance": 0.03}],
		"loot": {"firesalt": 0.05, "royal": 0.03, "liquid_pain": 0.02, "super_almond": 0.015,
			"smiler_spray": 0.02, "almond": 0.06, "electro": 0.03, "paper_pen": 0.02, "sticky_note": 0.02, "chalk": 0.025, "marker": 0.012, "fire_ext": 0.012},
		"bases": [],
		"exits": [
			{"to": "L4", "kind": "elevator", "w": 1, "chance": 0.85},
			{"to": "L2", "kind": "door", "style": "metal", "w": 1, "chance": 0.6},
			{"to": "L4", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L4", "num": "4", "title_zh": "空办公室", "title_en": "Abandoned Office",
		"cls": 1, "builder": "maze", "office": true, "wiki": "level-4",
		"desc_zh": "无限延伸的空办公室。售货机、饮水机和喷泉是杏仁水最好的来源；和所有后室出口一样，出口会在你移开视线时消失。",
		"desc_en": "Endless empty offices. Vending machines, coolers and fountains — the best Almond Water source. Exits vanish when unobserved.",
		"size": [24, 24], "cell": 4.6, "wall_h": 2.75, "density": 0.34, "tear_ephemeral": true,
		"col_wall": Color(0.81, 0.79, 0.71), "col_floor": Color(0.56, 0.54, 0.47), "col_ceil": Color(0.85, 0.83, 0.76),
		"fog": Color(0.69, 0.67, 0.57), "fog_d": 0.028, "ambient": 0.62,
		"light_chance": 0.55, "light_col": Color(0.96, 0.97, 1.0), "light_e": 2.3, "flicker": 0.18,
		"sanity_drain": 0.7, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 100.0, "wave": 0, "gain": 0.026, "noise": 0.010},
		"entities": [{"kind": "windows", "chance": 0.02}],
		"loot": {"almond": 0.16, "royal": 0.03, "super_almond": 0.02, "phone": 0.008, "tablet": 0.006,
			"laptop": 0.006, "ration": 0.04, "paper_pen": 0.06, "sticky_note": 0.06, "chalk": 0.03, "marker": 0.03, "notebook_item": 0.02, "paper_note": 0.03},
		"bases": [{"group": "bntg", "name_key": "base_office_market", "kind": "trade",
			"greeting": "greeting_trader", "trades": "bntg"}],
		"exits": [
			{"to": "L5", "kind": "stairs", "w": 1, "chance": 1.0},
			{"to": "L6", "kind": "stairs", "style": "dark", "w": 1, "chance": 1.0},
			{"to": "L3", "kind": "elevator", "w": 1, "chance": 1.0},
			{"to": "L5", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L5", "num": "5", "title_zh": "恐怖酒店", "title_en": "Terror Hotel",
		"cls": 2, "builder": "maze", "hotel": true, "halluc": true, "wiki": "level-5",
		"desc_zh": "1930 年代的无限酒店，干净得不正常。耳语、拍肩、画像里的视线；锅炉房的深处通向下层。",
		"desc_en": "A 1930s infinite hotel, unnaturally clean. Whispers, shoulder taps, staring paintings; the boiler room leads down.",
		"size": [24, 24], "cell": 4.0, "wall_h": 3.2, "density": 0.42,
		"col_wall": Color(0.42, 0.17, 0.16), "col_floor": Color(0.24, 0.10, 0.09), "col_ceil": Color(0.54, 0.42, 0.24),
		"fog": Color(0.29, 0.16, 0.14), "fog_d": 0.038, "ambient": 0.40,
		"light_chance": 0.40, "light_col": Color(1.0, 0.85, 0.66), "light_e": 2.2, "flicker": 0.22,
		"sanity_drain": 1.2, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 96.0, "wave": 2, "gain": 0.030, "noise": 0.020},
		"entities": [{"kind": "duller", "chance": 0.05}, {"kind": "windows", "chance": 0.03},
			{"kind": "skinstealer", "chance": 0.02}],
		"loot": {"almond": 0.06, "royal": 0.03, "bandage": 0.04, "lighter": 0.02, "glowstick": 0.03, "paper_pen": 0.03, "sticky_note": 0.03, "chalk": 0.02, "marker": 0.012, "notebook_item": 0.012},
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
		"cls": -1, "builder": "dark", "no_flash": true, "silence": true, "wiki": "level-6",
		"desc_zh": "纯粹的黑。带入的光源全部失效；没有发现实体，但很少有人走出去。听——海浪声。一直走。",
		"desc_en": "Pure dark. All light fails here; no entities confirmed, few return. Listen for waves. Keep walking.",
		"size": [26, 26], "cell": 2.6, "wall_h": 2.35, "density": 0.62,
		"col_wall": Color(0.17, 0.18, 0.19), "col_floor": Color(0.12, 0.13, 0.14), "col_ceil": Color(0.09, 0.10, 0.11),
		"fog": Color(0.02, 0.02, 0.03), "fog_d": 0.22, "ambient": 0.015,
		"light_chance": 0.0, "light_col": Color(0, 0, 0), "light_e": 0, "flicker": 0.0,
		"sanity_drain": 1.7, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 40.0, "wave": 0, "gain": 0.004, "noise": 0.002},
		"entities": [],
		"loot": {},
		"bases": [],
		"travel": {"to": "L7", "meters": 220, "cue": "waves"},
		"exits": [{"to": "L7", "kind": "travel", "w": 1, "chance": 1.0}],
	},
	{
		"id": "L7", "num": "7", "title_zh": "深海恐惧", "title_en": "Thalassophobia",
		"cls": 4, "builder": "water", "water_h": 1.35, "wiki": "level-7",
		"desc_zh": "淹没的黑暗大厅，水深及胸。恐惧不在实体，而在水面之下。",
		"desc_en": "Drowned dark halls, chest-deep water. The fear isn't entities — it's what's below.",
		"size": [22, 22], "cell": 4.8, "wall_h": 3.8, "density": 0.30,
		"col_wall": Color(0.24, 0.33, 0.35), "col_floor": Color(0.13, 0.19, 0.21), "col_ceil": Color(0.19, 0.28, 0.30),
		"fog": Color(0.07, 0.13, 0.15), "fog_d": 0.072, "ambient": 0.14,
		"light_chance": 0.12, "light_col": Color(0.62, 0.82, 0.88), "light_e": 1.8, "flicker": 0.30,
		"sanity_drain": 1.45, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 52.0, "wave": 0, "gain": 0.020, "noise": 0.05},
		"entities": [{"kind": "thing7", "chance": 0.012}],
		"loot": {"almond": 0.05, "cloth": 0.03},
		"bases": [],
		"exits": [
			{"to": "L8", "kind": "water", "style": "cave", "w": 1, "chance": 1.0},
			{"to": "L9", "kind": "water", "style": "door", "w": 1, "chance": 0.6},
		],
	},
	{
		"id": "L8", "num": "8", "title_zh": "洞穴系统", "title_en": "Cave Systems",
		"cls": 4, "builder": "maze", "no_ceil": true, "bias_floor": true, "wiki": "level-8",
		"desc_zh": "潮湿的岩石洞穴。进 Level 9 最常见的方式是在这层的地板上掉穿过去。",
		"desc_en": "Damp rock caves. The common way to Level 9 is falling straight through this level's floor.",
		"size": [28, 28], "cell": 3.1, "wall_h": 2.6, "density": 0.55,
		"col_wall": Color(0.29, 0.27, 0.25), "col_floor": Color(0.21, 0.20, 0.18), "col_ceil": Color(0.17, 0.16, 0.15),
		"fog": Color(0.11, 0.11, 0.10), "fog_d": 0.066, "ambient": 0.10,
		"light_chance": 0.05, "light_col": Color(0.91, 0.85, 0.69), "light_e": 1.3, "flicker": 0.40,
		"sanity_drain": 1.2, "tear_max": 3, "tear_floor_bias": true, "tear_dark_bias": true,
		"anim": {"freq": 46.0, "wave": 0, "gain": 0.016, "noise": 0.05},
		"entities": [{"kind": "smiler", "chance": 0.06}, {"kind": "thing8", "chance": 0.01},
			{"kind": "deathmoth", "chance": 0.03}],
		"loot": {"almond": 0.06, "firesalt": 0.04, "gunpowder": 0.02, "dynamite": 0.006,
			"blasting_cap": 0.01, "cloth": 0.04},
		"bases": [],
		"exits": [
			{"to": "L9", "kind": "noclip", "surface": "floor", "w": 3, "chance": 1.0},
			{"to": "L4", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "L9", "num": "9", "title_zh": "郊区", "title_en": "The Suburbs",
		"cls": 3, "builder": "suburb", "no_ceil": true, "halluc": true, "wiki": "level-9",
		"desc_zh": "永夜的郊区。跟着带箭头的街牌走，一百到两百英里——游戏里按比例缩短了。",
		"desc_en": "Evernight suburbs. Follow the arrowed street signs a hundred miles — compressed in-game.",
		"size": [26, 26], "cell": 5.2, "wall_h": 2.2, "density": 0.5,
		"col_wall": Color(0.33, 0.31, 0.29), "col_floor": Color(0.19, 0.20, 0.19), "col_ceil": Color(0.10, 0.11, 0.13),
		"fog": Color(0.09, 0.09, 0.11), "fog_d": 0.035, "ambient": 0.16,
		"light_chance": 0.10, "light_col": Color(0.81, 0.85, 0.90), "light_e": 2.6, "flicker": 0.45,
		"sanity_drain": 1.75, "tear_max": 1, "tear_dark_bias": true,
		"anim": {"freq": 38.0, "wave": 0, "gain": 0.012, "noise": 0.03},
		"entities": [{"kind": "duller", "chance": 0.04}, {"kind": "dog", "chance": 0.03},
			{"kind": "skinstealer", "chance": 0.02}, {"kind": "windows", "chance": 0.02}],
		"loot": {"almond": 0.06, "ration": 0.03, "bandage": 0.03, "lighter": 0.015, "paper_pen": 0.03, "sticky_note": 0.03, "chalk": 0.03, "marker": 0.02, "notebook_item": 0.012},
		"bases": [],
		"travel": {"to": "L11", "meters": 340, "cue": "signs"},
		"exits": [
			{"to": "L11", "kind": "travel", "w": 1, "chance": 1.0},
			{"to": "L10", "kind": "gate", "style": "grass", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "L10", "num": "10", "title_zh": "麦田", "title_en": "Bumper Crop",
		"cls": 1, "builder": "field", "no_ceil": true, "wheat": true, "wiki": "level-10",
		"desc_zh": "无边的麦田，永远的阴天正午，偶有细雨。沿土路走，可能走到 Level 11。",
		"desc_en": "Endless wheat under a fixed overcast noon, occasional light rain. The dirt road may lead to Level 11.",
		"size": [40, 40], "cell": 6.4, "wall_h": 2.4, "density": 0.0,
		"col_wall": Color(0.73, 0.66, 0.42), "col_floor": Color(0.79, 0.64, 0.31), "col_ceil": Color(0.75, 0.78, 0.80),
		"fog": Color(0.68, 0.71, 0.74), "fog_d": 0.014, "ambient": 0.72, "outdoor": true,
		"light_chance": 0.0, "light_col": Color(0.95, 0.93, 0.85), "light_e": 2.2, "flicker": 0.0,
		"sanity_drain": 0.35, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 66.0, "wave": 0, "gain": 0.012, "noise": 0.03},
		"entities": [],
		"loot": {},
		"bases": [{"group": "meg", "name_key": "base_granary", "kind": "rest",
			"greeting": "greeting_meg", "trades": "meg"}],
		"travel": {"to": "L11", "meters": 150, "cue": "road"},
		"exits": [{"to": "L11", "kind": "road", "w": 1, "chance": 0.85}],
	},
	{
		"id": "L11", "num": "11", "title_zh": "不夜城", "title_en": "The City That Never Sleeps",
		"cls": 2, "builder": "city", "no_ceil": true, "hub_doors": true, "wiki": "level-11",
		"desc_zh": "无人的不夜城，安全的贸易中枢。商店永远有货——在你不看它们的时候补满。本层的切出点能通向几乎任何层级。",
		"desc_en": "An empty sleepless city and a safe trade hub. Shops restock while unwatched. Noclip spots here can lead almost anywhere.",
		"size": [24, 24], "cell": 5.5, "wall_h": 11.0, "density": 0.62, "outdoor": true,
		"col_wall": Color(0.24, 0.25, 0.28), "col_floor": Color(0.16, 0.17, 0.19), "col_ceil": Color(0.16, 0.18, 0.21),
		"fog": Color(0.15, 0.16, 0.22), "fog_d": 0.016, "ambient": 0.30,
		"light_chance": 0.42, "light_col": Color(0.75, 0.82, 0.91), "light_e": 2.9, "flicker": 0.10,
		"sanity_drain": 0.22, "tear_max": 5, "tear_anywhere": true, "tear_dark_bias": true,
		"anim": {"freq": 58.0, "wave": 0, "gain": 0.016, "noise": 0.02},
		"entities": [{"kind": "faceling", "chance": 0.03}, {"kind": "dog", "chance": 0.01}],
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
		],
	},
	{
		"id": "L37", "num": "37", "title_zh": "浅水", "title_en": "Sublimity",
		"cls": 0, "builder": "water", "water_h": 0.26, "calm": true, "wiki": "level-37",
		"desc_zh": "纯白瓷砖与浅池，完全无生命。水里有泻盐——泡一会儿，理智会自己回来。",
		"desc_en": "White tile and shallow pools, utterly lifeless. Epsom salt in the water quietly restores sanity.",
		"size": [22, 22], "cell": 5.2, "wall_h": 3.6, "density": 0.33,
		"col_wall": Color(0.85, 0.91, 0.90), "col_floor": Color(0.75, 0.84, 0.84), "col_ceil": Color(0.90, 0.95, 0.95),
		"fog": Color(0.66, 0.78, 0.79), "fog_d": 0.030, "ambient": 0.60,
		"light_chance": 0.28, "light_col": Color(0.85, 0.96, 1.0), "light_e": 2.4, "flicker": 0.06,
		"sanity_drain": 0.55, "tear_max": 2, "tear_dark_bias": false,
		"anim": {"freq": 140.0, "wave": 0, "gain": 0.020, "noise": 0.03},
		"entities": [],
		"loot": {},
		"bases": [],
		"exits": [
			{"to": "L11", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
			{"to": "L7", "kind": "water", "style": "pool", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "HUB", "num": "Hub", "title_zh": "枢纽厅", "title_en": "The Hub",
		"cls": 1, "builder": "hub", "recovers": true, "wiki": "the-hub",
		"desc_zh": "无限的中转隧道。门后几乎通向每一层——但大多数门需要对应的层级钥匙。地上偶尔会开出去往 94 的洞。",
		"desc_en": "An endless transit tunnel. Doors lead to nearly every level — most need their Level Key. Holes to Level 94 open in the floor.",
		"size": [30, 6], "cell": 5.2, "wall_h": 4.2, "density": 0.12,
		"col_wall": Color(0.33, 0.31, 0.29), "col_floor": Color(0.16, 0.16, 0.16), "col_ceil": Color(0.22, 0.21, 0.20),
		"fog": Color(0.15, 0.14, 0.12), "fog_d": 0.016, "ambient": 0.34,
		"light_chance": 0.42, "light_col": Color(1.0, 0.78, 0.49), "light_e": 1.7, "flicker": 0.03,
		"sanity_drain": -0.4, "tear_max": 0, "tear_disabled": true,
		"anim": {"freq": 0.0, "wave": 0, "gain": 0.0, "noise": 0.0},
		"entities": [],
		"loot": {"almond": 0.03, "level_key": 0.01},
		"bases": [{"group": "meg", "name_key": "base_meg_alpha", "kind": "home",
			"greeting": "greeting_meg", "trades": "meg"}],
		"exits": [
			{"to": "DOORS", "kind": "door", "style": "glyph", "w": 1, "chance": 1.0},
			{"to": "L94", "kind": "hole", "w": 1, "chance": 0.5},
		],
	},
	{
		"id": "LFUN", "num": "Fun", "title_zh": "派对 =)", "title_en": "Level Fun =)",
		"cls": 4, "builder": "fun", "fun": true, "wiki": "level-fun",
		"desc_zh": "彩带、气球、音乐和笑脸。他们都那么友善——友善得过头了。别吃蛋糕。",
		"desc_en": "Streamers, balloons, music and smiles. Everyone's so friendly — too friendly. Don't eat the cake.",
		"size": [22, 22], "cell": 4.4, "wall_h": 3.0, "density": 0.30,
		"col_wall": Color(0.76, 0.69, 0.29), "col_floor": Color(0.56, 0.35, 0.41), "col_ceil": Color(0.84, 0.77, 0.42),
		"fog": Color(0.62, 0.52, 0.25), "fog_d": 0.033, "ambient": 0.60,
		"light_chance": 0.45, "light_col": Color(1.0, 0.89, 0.48), "light_e": 2.4, "flicker": 0.12,
		"sanity_drain": 0.3, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 148.0, "wave": 3, "gain": 0.038, "noise": 0.012},
		"entities": [{"kind": "partygoer", "chance": 0.08}],
		"loot": {"almond": 0.05, "royal": 0.02, "ration": 0.04},
		"bases": [],
		"exits": [
			{"to": "L4", "kind": "door", "style": "staff", "w": 4, "chance": 0.8},
			{"to": "L94", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
	{
		"id": "LEX", "num": "!", "title_zh": "逃命", "title_en": "Run for Your Life",
		"cls": 5, "builder": "corridor", "safe_light": true, "wiki": "level-run",
		"desc_zh": "红色警报下的无限走廊，身后是实体潮。路灯下是安全的——它们不敢进光里。别停。",
		"desc_en": "Red-alert infinite corridor with a horde behind you. Lit spots are safe — they won't enter light. Don't stop.",
		"size": [60, 8], "cell": 3.4, "wall_h": 2.6, "density": 0.0,
		"col_wall": Color(0.47, 0.21, 0.18), "col_floor": Color(0.25, 0.19, 0.17), "col_ceil": Color(0.29, 0.15, 0.13),
		"fog": Color(0.14, 0.05, 0.04), "fog_d": 0.045, "ambient": 0.34,
		"light_chance": 0.06, "light_col": Color(0.85, 0.89, 0.92), "light_e": 3.0, "flicker": 0.55,
		"sanity_drain": 1.15, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 74.0, "wave": 1, "gain": 0.055, "noise": 0.028},
		"entities": [{"kind": "horde", "chance": 1.0}],
		"loot": {"almond": 0.04, "glowstick": 0.04, "bandage": 0.03, "ration": 0.03},
		"bases": [],
		"exits": [{"to": "RANDOM", "kind": "noclip", "surface": "any", "w": 1, "chance": 1.0}],
	},
	{
		"id": "L94", "num": "94", "title_zh": "动画镇", "title_en": "Motion",
		"cls": 3, "builder": "toon", "no_ceil": true, "toon": true, "dnight": true, "outdoor": true, "wiki": "level-94",
		"desc_zh": "定格动画里的卡通小镇。入夜，放映开始，它们从角落里走出来。水塔里存着整桶的杏仁水。",
		"desc_en": "A stop-motion cartoon town. At night the screening starts and they step out. The water tower stores Almond Water.",
		"size": [22, 22], "cell": 5.8, "wall_h": 2.1, "density": 0.52,
		"col_wall": Color(0.60, 0.55, 0.43), "col_floor": Color(0.46, 0.51, 0.25), "col_ceil": Color(0.56, 0.54, 0.44),
		"fog": Color(0.70, 0.66, 0.53), "fog_d": 0.012, "ambient": 0.85,
		"light_chance": 0.22, "light_col": Color(1.0, 0.91, 0.69), "light_e": 2.3, "flicker": 0.05,
		"sanity_drain": 0.5, "tear_max": 2, "tear_dark_bias": true,
		"anim": {"freq": 88.0, "wave": 2, "gain": 0.028, "noise": 0.018},
		"entities": [{"kind": "animation", "chance": 0.06}],
		"loot": {"almond": 0.13, "cloth": 0.03, "plastic": 0.04, "royal": 0.01},
		"bases": [],
		"exits": [
			{"to": "L7", "kind": "door", "style": "house", "w": 1, "chance": 0.5},
			{"to": "L9", "kind": "door", "style": "house", "w": 1, "chance": 0.5},
			{"to": "L9", "kind": "noclip", "surface": "wall", "w": 1, "chance": 1.0},
		],
	},
]

var by_id := {}

func _ready() -> void:
	for d in LEVELS:
		by_id[d["id"]] = d

func get_def(id: String) -> Dictionary:
	return by_id.get(id, {})

func title_of(id: String) -> String:
	var d := get_def(id)
	if d.is_empty():
		return id
	var t2 = d.get("title_zh" if L.current == "zh" else "title_en", "")
	return "Level " + str(d.get("num", id)) + " · " + str(t2)

func class_of(id: String) -> String:
	var d := get_def(id)
	var c: int = d.get("cls", -1)
	var e: Array = CLASS_TEXT.get(c, CLASS_TEXT[-1])
	return e[0] if L.current == "zh" else e[1]

func wiki_url(id: String) -> String:
	var d := get_def(id)
	return "https://backrooms-wiki.wikidot.com/" + str(d.get("wiki", ""))

func fallback_targets(id: String) -> Array:
	return GRAPH.get(id, [])

func all_ids(include_hub := true) -> Array:
	var out := []
	for d in LEVELS:
		if not include_hub and d["id"] == "HUB":
			continue
		out.append(d["id"])
	return out
