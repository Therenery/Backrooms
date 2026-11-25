extends Node
## 物品数据库。后室特有物品带 Wikidot 编号（num 非空），
## display_name() 会把编号前缀到名字上作为唯一标记；现实物品 num 为空。

# kind: drink 饮品 / food 食物 / throw 投掷 / tool 工具 / device 设备
#       material 材料 / key 钥匙 / misc 杂物 / container 容器（可穿戴）
# shape: bottle / box / can / tool / key / device / coin —— 决定掉落物外观

var ITEMS := {
	# ---- 后室物品（有编号）----
	"almond": {
		"name_zh": "杏仁水", "name_en": "Almond Water", "num": "1",
		"kind": "drink", "shape": "thermos", "color": Color(0.94, 0.88, 0.68),
		"stack": 16, "wiki": "object-1",
		"desc_zh": "Object 1。后室最重要的补给：微甜的杏仁味，能稳住理智、稍微恢复生命。砸出去能逼退实体——爆裂者极怕它。",
		"desc_en": "Object 1. The Backrooms' staple: faintly sweet, restores sanity and a little health. Thrown, it repels entities — and Bursters fear it.",
		"use": {"sanity": 30, "hp": 5, "hunger": 4},
		"throw": {"entity_damage": 0, "splash": 2.0},
	},
	"super_almond": {
		"name_zh": "超级杏仁水", "name_en": "Super Almond Water", "num": "100",
		"kind": "drink", "shape": "thermos", "color": Color(1.0, 0.95, 0.55),
		"stack": 4, "wiki": "object-100",
		"desc_zh": "Object 100。极其罕见的加强版：大幅回复并短暂增强体质。砸出去的迸溅对爆裂者是灾难性的。",
		"desc_en": "Object 100. Extremely rare: full restore plus a short-lived physical buff. Thrown, the splash is catastrophic for Bursters.",
		"use": {"sanity": 100, "hp": 60, "hunger": 30, "buff": 60.0},
		"throw": {"entity_damage": 25, "splash": 2.0},
	},
	"cashew": {
		"name_zh": "腰果水", "name_en": "Cashew Water", "num": "44",
		"kind": "drink", "shape": "bottle", "color": Color(0.72, 0.62, 0.42),
		"stack": 16, "wiki": "object-44",
		"desc_zh": "Object 44。气味与杏仁水几乎一样——但会吸引实体。别喝，除非你知道自己在干什么。",
		"desc_en": "Object 44. Smells almost like Almond Water — but it attracts entities. Don't drink it.",
		"use": {"sanity": 10, "lure": 40.0},
	},
	"liquid_pain": {
		"name_zh": "液态痛苦", "name_en": "Liquid Pain", "num": "48",
		"kind": "drink", "shape": "bottle", "color": Color(0.8, 0.1, 0.08),
		"stack": 8, "wiki": "object-48",
		"desc_zh": "Object 48。喝下去等于自杀；装进喷雾器或砸出去，却是强力的武器。",
		"desc_en": "Object 48. Drinking it is suicide; in a sprayer or a thrown bottle it's a weapon.",
		"use": {"hp": -45, "sanity": -20},
		"throw": {"entity_damage": 40, "splash": 2.5},
	},
	"firesalt": {
		"name_zh": "火盐", "name_en": "Firesalt", "num": "15",
		"kind": "throw", "shape": "box", "color": Color(1.0, 0.55, 0.15),
		"stack": 32, "wiki": "object-15",
		"desc_zh": "Object 15。小撮掷出即炸出火团，能烧伤并逼退实体；受潮就废了。",
		"desc_en": "Object 15. A pinch bursts into flame when thrown; burns and repels entities.",
		"throw": {"entity_damage": 25, "splash": 2.0, "burn": 6.0},
	},
	"royal": {
		"name_zh": "皇家口粮", "name_en": "Royal Rations", "num": "16",
		"kind": "food", "shape": "box", "color": Color(0.85, 0.72, 0.35),
		"stack": 8, "wiki": "object-16",
		"desc_zh": "Object 16。吃一份就像回了家：饱腹、愈合、好运。流浪者之间公认的硬通货。",
		"desc_en": "Object 16. One serving feels like home: food, healing, luck. A barter classic.",
		"use": {"hunger": 100, "hp": 30, "sanity": 15},
	},
	"level_key": {
		"name_zh": "层级钥匙", "name_en": "Level Key", "num": "2",
		"kind": "key", "shape": "key", "color": Color(0.8, 0.8, 0.85),
		"stack": 8, "wiki": "object-2",
		"desc_zh": "Object 2。开对应层级的门——尤其是枢纽厅里那些没有编号的门。",
		"desc_en": "Object 2. Opens the door of its level — especially the unmarked doors in The Hub.",
	},
	"obj93": {
		"name_zh": "便携式计算机", "name_en": "Portable Computer", "num": "93",
		"kind": "device", "shape": "device", "color": Color(0.3, 0.3, 0.34), "stack": 1, "mass": 0.6,
		"wiki": "object-93", "device_os": "backrom",
		"desc_zh": "Object 93——“后室第一台便携式计算机！” M.E.G. 配发，内置资料库。",
		"desc_en": "Object 93 — the first portable Backrooms computer. M.E.G. issue, database onboard.",
	},
	"almond_bomb": {
		"name_zh": "杏仁水炸弹", "name_en": "Almond Water Bomb", "num": "",
		"kind": "throw", "shape": "can", "color": Color(0.9, 0.85, 0.6),
		"stack": 8, "mass": 0.7, "custom_badge": ["M.E.G. 野战配方", "M.E.G. field recipe"],
		"desc_zh": "杏仁水 + 雷管/火药/炸药。炸开后迸溅杏仁水：驱散大多数实体，杀死部分实体。",
		"desc_en": "Almond Water + blasting cap / gunpowder / dynamite. The splash repels most entities and kills some.",
		"throw": {"bomb": true, "entity_damage": 60, "repel": 14.0, "kill_chance": 0.45, "splash": 5.0},
		"is_backrooms": true,
	},
	"smiler_spray": {
		"name_zh": "驱笑剂", "name_en": "Smiler Repellent", "num": "",
		"kind": "tool", "shape": "tool", "color": Color(0.55, 0.65, 0.9),
		"stack": 4, "charges": 6, "custom_badge": ["M.E.G. 制式", "M.E.G. issue"],
		"desc_zh": "M.E.G. 对笑魇的实验性驱避喷剂。近距离朝它脸上喷。",
		"desc_en": "M.E.G.'s experimental repellent for Smilers. Spray it in their face, up close.",
		"use_tool": {"repel_kind": "smiler", "range": 4.0},
		"is_backrooms": true,
	},
	"lucky_soy": {
		"name_zh": "幸运豆奶", "name_en": "Lucky Soy Milk", "num": "",
		"kind": "drink", "shape": "bottle", "color": Color(0.92, 0.88, 0.75),
		"stack": 16,
		"desc_zh": "Wikidot 未收录编号",
		"desc_en": "Not catalogued on Wikidot (no object number).",
		"use": {"sanity": 25, "hp": 10, "hunger": 10},
		"is_backrooms": true,
	},
	"backos": {
		"name_zh": "BackOS", "name_en": "BackOS", "num": "",
		"kind": "device", "shape": "device", "color": Color(0.25, 0.55, 0.75),
		"stack": 1,
		"desc_zh": "后室便携式计算机安装的操作系统。单独一张盘跑不起来，得装进能开机的机器。",
		"desc_en": "The operating system on Backrooms portable computers. A disk alone does nothing; it needs a working machine.",
		"use_msg_key": "use_backos", "use_sfx": "world/page",
		"is_backrooms": true,
	},
	# ---- 现实物品 ----
	"blasting_cap": {
		"name_zh": "雷管", "name_en": "Blasting Cap",
		"kind": "material", "shape": "can", "color": Color(0.6, 0.2, 0.15), "stack": 16, "mass": 0.05,
		"desc_zh": "工业雷管。小心拿放。", "desc_en": "Industrial blasting cap. Handle with care.",
	},
	"gunpowder": {
		"name_zh": "火药", "name_en": "Gunpowder",
		"kind": "material", "shape": "box", "color": Color(0.2, 0.2, 0.2), "stack": 32, "mass": 0.5,
		"desc_zh": "黑火药，受潮就点不着。", "desc_en": "Black powder. Useless when wet.",
	},
	"dynamite": {
		"name_zh": "炸药", "name_en": "Dynamite",
		"kind": "material", "shape": "can", "color": Color(0.75, 0.25, 0.1), "stack": 8, "mass": 0.6,
		"desc_zh": "捆好的炸药棒。", "desc_en": "A bundle of dynamite sticks.",
	},
	"alcohol": {
		"name_zh": "酒精", "name_en": "Alcohol",
		"kind": "throw", "shape": "bottle", "color": Color(0.9, 0.85, 0.55), "stack": 8,
		"desc_zh": "医用酒精。能消毒，口袋里有打火机的话，也能点着扔出去。",
		"desc_en": "Medical alcohol. Disinfects — or burns, if you carry a lighter.",
		"throw": {"entity_damage": 15, "splash": 2.0, "burn": 8.0, "needs_lighter": true},
	},
	"lighter": {
		"name_zh": "打火机", "name_en": "Lighter",
		"kind": "tool", "shape": "tool", "color": Color(0.9, 0.5, 0.15), "stack": 1,
		"desc_zh": "还能打着。拿在手里就是一点光。", "desc_en": "Still sparks. A little light in your hand.",
		"use_tool": {"hand_light": 6.0},
	},
	"sprayer": {
		"name_zh": "喷雾器", "name_en": "Sprayer",
		"kind": "tool", "shape": "tool", "color": Color(0.5, 0.7, 0.5), "stack": 1, "mass": 1.5,
		"desc_zh": "手持喷壶。装杏仁水驱暗行者，装液态痛苦伤敌，装腰果水……你真要装腰果水？",
		"desc_en": "A hand sprayer. Load Almond Water to repel Dullers, Liquid Pain to hurt, Cashew Water to… really?",
		"use_tool": {"spray": 12, "range": 5.0},
	},
	"bandage": {
		"name_zh": "绷带", "name_en": "Bandage",
		"kind": "food", "shape": "box", "color": Color(0.95, 0.95, 0.9), "stack": 16,
		"desc_zh": "干净的绷带，止血用。", "desc_en": "Clean bandage. Stops the bleeding.",
		"use": {"hp": 20},
	},
	"ration": {
		"name_zh": "压缩口粮", "name_en": "Ration Bar",
		"kind": "food", "shape": "box", "color": Color(0.55, 0.45, 0.3), "stack": 16,
		"desc_zh": "又干又硬，但顶饱。", "desc_en": "Dry and dense. Fills you up.",
		"use": {"hunger": 35, "hp": 2},
	},
	"cloth": {
		"name_zh": "布料", "name_en": "Cloth",
		"kind": "material", "shape": "box", "color": Color(0.7, 0.7, 0.75), "stack": 32,
		"desc_zh": "撕下来的布条。", "desc_en": "Torn strips of cloth.",
	},
	"plastic": {
		"name_zh": "塑件", "name_en": "Plastic",
		"kind": "material", "shape": "box", "color": Color(0.85, 0.85, 0.9), "stack": 32,
		"desc_zh": "轻质塑料块。", "desc_en": "Chopped plastic chunks.",
	},
	"electronics": {
		"name_zh": "电子元件", "name_en": "Electronics",
		"kind": "material", "shape": "box", "color": Color(0.2, 0.5, 0.3), "stack": 16,
		"desc_zh": "电路板和线材。", "desc_en": "Circuit boards and wire.",
	},
	# Wikidot Level 10：谷仓/棚屋里最常见的资源就是木材和钉子
	"wood": {
		"name_zh": "木料", "name_en": "Wood Planks",
		"kind": "material", "shape": "box", "color": Color(0.55, 0.42, 0.26), "stack": 16,
		"desc_zh": "从谷仓和棚屋里拆下来的木板。这一层最不缺的就是它。",
		"desc_en": "Planks pulled from barns and sheds. This level has plenty.",
		"use_msg_key": "use_wood", "use_sfx": "world/creak_2",
	},
	"nails": {
		"name_zh": "钉子", "name_en": "Nails",
		"kind": "material", "shape": "can", "color": Color(0.62, 0.62, 0.66), "stack": 32,
		"desc_zh": "一小盒钉子，谷仓货架上的常客。",
		"desc_en": "A small box of nails, a staple of every barn shelf.",
		"use_msg_key": "use_nails", "use_sfx": "world/drop",
	},
	"phone": {
		"name_zh": "手机", "name_en": "Phone",
		"kind": "device", "shape": "device", "color": Color(0.1, 0.1, 0.12), "stack": 1, "mass": 0.2,
		"device_os": "pocket", "desc_zh": "还有电。没信号，但自带电筒和备忘录。",
		"desc_en": "Still charged. No bars, but the flashlight app works.",
	},
	"charger": {
		"name_zh": "充电器", "name_en": "Charger",
		"kind": "device", "shape": "device", "color": Color(0.90, 0.90, 0.88), "stack": 1, "mass": 0.08,
		"desc_zh": "手机充电头，线还缠着。这层楼没有插座。",
		"desc_en": "Phone charger, cable still coiled. There are no sockets down here.",
	},
	"tablet": {
		"name_zh": "平板", "name_en": "Tablet",
		"kind": "device", "shape": "device", "color": Color(0.25, 0.25, 0.3), "stack": 1, "mass": 0.5,
		"device_os": "pocket", "desc_zh": "屏幕大，看资料舒服。",
		"desc_en": "Big screen. Comfortable for reading the database.",
	},
	"laptop": {
		"name_zh": "笔记本电脑", "name_en": "Laptop",
		"kind": "device", "shape": "device", "color": Color(0.3, 0.3, 0.33), "stack": 1, "mass": 2.0,
		"device_os": "free95", "desc_zh": "旧是旧了点，开机没问题。",
		"desc_en": "Old, but it boots.",
	},
	"glowstick": {
		"name_zh": "荧光棒", "name_en": "Glowstick",
		"kind": "tool", "shape": "tool", "color": Color(0.4, 1.0, 0.5), "stack": 16,
		"desc_zh": "掰亮的那一瞬很安心。Level 6 除外。", "desc_en": "Comforting when it cracks. Not in Level 6.",
		"use_tool": {"hand_light": 12.0, "temp": true},
	},
	"presses": {
		"name_zh": "冲压币", "name_en": "Presses",
		"kind": "misc", "shape": "coin", "color": Color(0.85, 0.6, 0.9), "stack": 99,
		"desc_zh": "B.N.T.G. 的塑料硬币货币，在后室聚落间通用。",
		"desc_en": "B.N.T.G.'s plastic-coin currency, accepted across their communities.",
	},
	"crafting_kit": {
		"name_zh": "工作台（套件）", "name_en": "Workbench (Kit)",
		"kind": "misc", "shape": "box", "color": Color(0.6, 0.45, 0.25), "stack": 4, "mass": 11.0,
		"desc_zh": "可放置在地面上的简易木质工作台，台面散落着手工工具与木屑。",
		"desc_en": "A placeable wooden worktable with scattered hand tools and shavings.",
		"placeable": "crafting_table",
	},
	"paper_crane": {
		"name_zh": "幸运纸鹤", "name_en": "Lucky Crane",
		"kind": "misc", "shape": "flat", "color": Color(0.95, 0.92, 0.88),
		"stack": 10, "weight": 0.05,
		"desc_zh": "高级折纸做的纸鹤，1~5 英寸。被动、不伤人。据说是好运的象征。",
		"desc_en": "Paper cranes folded from high-quality origami paper, 1-5 inches across. Passive and non-hostile. Said to be a symbol of good luck.",
	},
	"paint_can": {
		"name_zh": "油漆罐", "name_en": "Paint Can",
		"kind": "tool", "shape": "can", "color": Color(0.80, 0.22, 0.14), "stack": 1, "mass": 4.0,
		"desc_zh": "半罐红漆，盖子被撬开过。倒在脚前的地上留一片，回头能顺着找回来。",
		"desc_en": "Half a can of red paint, prised open. Pour it at your feet and follow it back later.",
		"use_tool": {"paint": true},
	},
	"pen": {
		"name_zh": "圆珠笔", "name_en": "Ballpoint Pen",
		"kind": "tool", "shape": "pen", "color": Color(0.18, 0.18, 0.22), "stack": 1,
		"desc_zh": "最普通的那种按动圆珠笔。笔是耐用的，墨水不是——写一张耗一格。",
		"desc_en": "The most ordinary click pen there is. The pen lasts; the ink does not — one note per charge.",
		"use_tool": {"write": true, "ink": true},
	},
	"ink": {
		"name_zh": "墨水", "name_en": "Ink",
		"kind": "material", "shape": "can", "color": Color(0.10, 0.10, 0.14), "stack": 8,
		"desc_zh": "一小瓶黑墨水，拧开有股化学味。给圆珠笔续命用。",
		"desc_en": "A small bottle of black ink, faintly chemical. Keeps the pen alive.",
		"use_msg_key": "ink_use",
	},
	"knife": {
		"name_zh": "小刀", "name_en": "Pocket Knife",
		"kind": "tool", "shape": "knife", "color": Color(0.74, 0.74, 0.77), "stack": 1,
		"desc_zh": "折刀，刃口卷了但还能用。比空手快，也比空手重。",
		"desc_en": "A folding knife, edge rolled but serviceable. Faster and heavier than a bare fist.",
		"use_tool": {"melee": 9.0},
	},
	# ---- 喷漆罐 ----
	# 和粉笔/马克笔共用同一套墙面标记：按 R 换符号，喷出去的颜色由罐子定。
	# 一罐喷一次，用完就空。
	"spray_red": {
		"name_zh": "红漆喷罐", "name_en": "Red Spray Can",
		"kind": "tool", "shape": "spray", "color": Color(0.78, 0.15, 0.11), "stack": 6,
		"desc_zh": "红色喷漆。按 R 换符号，对着墙喷一个箭头或叉，回来时顺着找。",
		"desc_en": "Red spray paint. Press R to change the symbol, spray an arrow or a cross on a wall, follow it back.",
		"use_tool": {"wallmarks": "spray"},
	},
	"spray_blue": {
		"name_zh": "蓝漆喷罐", "name_en": "Blue Spray Can",
		"kind": "tool", "shape": "spray", "color": Color(0.16, 0.32, 0.86), "stack": 6,
		"desc_zh": "蓝色喷漆，漆面比红的更哑一点。",
		"desc_en": "Blue spray paint, a shade flatter than the red.",
		"use_tool": {"wallmarks": "spray"},
	},
	# ---- 闹钟 ----
	# 上弦后放在地上会响十几秒。响的时候整层的实体都往这边走——
	# 它的用处是替你出声，不是告诉你几点。响完自己停，还能捡回来再上一次弦。
	"alarm_clock": {
		"name_zh": "发条闹钟", "name_en": "Wind-Up Alarm Clock",
		"kind": "tool", "shape": "clock", "color": Color(0.74, 0.68, 0.56), "stack": 1,
		"desc_zh": "双铃发条闹钟，后盖的旋钮还能拧。上弦放在地上，它会替你响一阵子。",
		"desc_en": "A twin-bell wind-up alarm clock; the knob on the back still turns. Wind it, set it down, and it makes noise on your behalf.",
		"use_tool": {"alarm": true},
	},
	# 电池闹钟：和发条闹钟干同一件事，代价不同——发条不耗东西，电池每响一次吃一节五号电池。
	# 两条并行留着，玩家自己权衡是攒电池还是每次多摇两下。
	"alarm_clock_battery": {
		"name_zh": "电池闹钟", "name_en": "Battery Alarm Clock",
		"kind": "tool", "shape": "clock", "color": Color(0.58, 0.61, 0.66), "stack": 1,
		"desc_zh": "塑料壳的电池闹钟，后盖能推开。装一节五号电池，响一次。",
		"desc_en": "A plastic-cased alarm clock with a sliding battery door. One AA cell buys one alarm.",
		"use_tool": {"alarm": true, "needs_battery": true},
	},
	"battery_aa": {
		"name_zh": "五号电池", "name_en": "AA Battery",
		"kind": "material", "shape": "battery", "color": Color(0.17, 0.17, 0.19), "stack": 8,
		"desc_zh": "一节五号干电池，外壳有点发胀。电池闹钟响一次耗一节。",
		"desc_en": "A single AA cell, the casing slightly swollen. One cell per alarm.",
		"use_msg_key": "battery_use",
	},
	# ---- 保温瓶 ----
	# 后室里的水基本都是杏仁水，所以保温瓶是"容器"而不是"饮料"：
	# 空的能反复灌，灌满了喝掉又变回空的。不额外记状态，两个 id 来回换就够了。
	"thermos": {
		"name_zh": "空保温瓶", "name_en": "Empty Thermos",
		"kind": "tool", "shape": "thermos", "color": Color(0.62, 0.63, 0.60), "stack": 4,
		"desc_zh": "厚壁不锈钢保温瓶，瓶盖能拧下来当杯子。后室的水基本都是杏仁水，灌满就能带走。",
		"desc_en": "A thick-walled steel thermos; the cap doubles as a cup. Most water down here is Almond Water — fill it and carry it.",
		"use_tool": {"fill": true},
	},
	"thermos_almond": {
		"name_zh": "保温瓶（杏仁水）", "name_en": "Thermos (Almond Water)",
		"kind": "drink", "shape": "thermos", "color": Color(0.94, 0.88, 0.68), "stack": 4,
		"desc_zh": "灌满的保温瓶。喝完瓶子还在，找水再灌。",
		"desc_en": "Filled to the neck. Drinking leaves the bottle behind — fill it again.",
		"use": {"sanity": 22, "hp": 3, "hunger": 3},
		"returns": "thermos",
	},
	# ---- 散落物 ----
	# 地上那些零碎和补给共用一个物品表：都能捡、都能堆叠、都能扔。
	# 表里只写"它是什么"，不写"它有没有用"——那是玩家看着自己的背包决定的。
	"paper_ball": {
		"name_zh": "揉皱的纸", "name_en": "Crumpled Paper",
		"kind": "misc", "shape": "paper", "color": Color(0.58, 0.56, 0.50), "stack": 20,
		"desc_zh": "一团揉皱的纸，边缘泛黄，展开也看不出写过什么。",
		"desc_en": "A crumpled sheet, yellowed at the edges. Flattened out, it says nothing.",
	},
	"news_old": {
		"name_zh": "旧报纸", "name_en": "Old Newspaper",
		"kind": "misc", "shape": "news", "color": Color(0.48, 0.46, 0.40), "stack": 20,
		"desc_zh": "受潮发脆的报纸，日期那一栏糊成一片。",
		"desc_en": "A damp, brittle newspaper. The date line has blurred into pulp.",
	},
	"can_empty": {
		"name_zh": "空易拉罐", "name_en": "Empty Can",
		"kind": "misc", "shape": "can", "color": Color(0.42, 0.43, 0.45), "stack": 12,
		"desc_zh": "捏扁的空罐子，铝皮上还留着一点甜味。",
		"desc_en": "An empty can, dented. The aluminium still smells faintly sweet.",
	},
	"bottle_empty": {
		"name_zh": "空玻璃瓶", "name_en": "Empty Bottle",
		"kind": "misc", "shape": "bottle", "color": Color(0.12, 0.22, 0.11), "stack": 12,
		"desc_zh": "厚壁玻璃瓶，瓶口缺了一角。敲在墙上会响很久。",
		"desc_en": "A thick-walled bottle with a chipped lip. Struck against a wall, it rings for a long time.",
	},
	"cig_butt": {
		"name_zh": "烟蒂", "name_en": "Cigarette Butt",
		"kind": "misc", "shape": "butt", "color": Color(0.55, 0.53, 0.47), "stack": 40,
		"desc_zh": "踩扁的烟蒂，滤嘴咬得很深。这里不该有人抽烟。",
		"desc_en": "A flattened butt, the filter chewed deep. Nobody should be smoking here.",
	},
	# ---- 纸笔类 ----
	"paper_pen": {
		"name_zh": "纸和笔", "name_en": "Pen and Paper",
		"kind": "tool", "shape": "flat", "color": Color(0.95, 0.95, 0.9), "stack": 8,
		"desc_zh": "一叠纸，附带一支笔。写字留条，可以丢给别人看。每写一张用掉一页。",
		"desc_en": "A stack of paper with a pen. Write notes and leave them for others. One page per note.",
		"use_tool": {"write": true},
	},
	"paper_note": {
		"name_zh": "纸条", "name_en": "Paper Note",
		"kind": "tool", "shape": "flat", "color": Color(0.98, 0.98, 0.95), "stack": 8,
		"desc_zh": "写了字的纸条。拿在手里按使用键读。",
		"desc_en": "A handwritten note. Hold it and use to read.",
		"use_tool": {"read_note": true},
	},
	"sticky_note": {
		"name_zh": "便签纸", "name_en": "Sticky Notes",
		"kind": "tool", "shape": "flat", "color": Color(1.0, 0.95, 0.45), "stack": 16,
		"desc_zh": "黄色小贴纸。写完贴在墙上，给别人（或以后的自己）指路。",
		"desc_en": "Yellow adhesive notes. Write and stick on walls to mark the way.",
		"use_tool": {"sticky": true},
	},
	"notebook_item": {
		"name_zh": "笔记本", "name_en": "Notebook",
		"kind": "tool", "shape": "flat", "color": Color(0.35, 0.45, 0.55), "stack": 1,
		"desc_zh": "皮面笔记本，可以写很多页。内容会随存档保存。",
		"desc_en": "A leather-bound notebook with many pages. Contents persist with your save.",
		"use_tool": {"notebook": true},
	},
	"chalk": {
		"name_zh": "多色粉笔", "name_en": "Colored Chalk",
		"kind": "tool", "shape": "tool", "color": Color(1.0, 1.0, 1.0), "stack": 24,
		"desc_zh": "一小盒彩色粉笔。对着墙按使用键画记号（颜色随机），再按一次换图形。探路必备。",
		"desc_en": "A little box of colored chalk. Use on a wall to draw a symbol (random color); use again to change symbol. Essential for pathfinding.",
		"use_tool": {"wallmarks": "chalk"},
	},
	"marker": {
		"name_zh": "马克笔", "name_en": "Marker Pen",
		"kind": "tool", "shape": "tool", "color": Color(0.15, 0.15, 0.2), "stack": 4,
		"desc_zh": "粗头油性笔，记号比粉笔更醒目、更持久；偶尔会没墨。",
		"desc_en": "A fat permanent marker — bolder and longer-lasting marks than chalk, but it can run dry.",
		"use_tool": {"wallmarks": "marker"},
	},
	"fire_ext": {
		"name_zh": "灭火器", "name_en": "Fire Extinguisher",
		"kind": "tool", "shape": "tool", "color": Color(0.85, 0.15, 0.1), "stack": 1, "mass": 5.0,
		"desc_zh": "红色手提灭火器，还剩不少压。能扑灭火焰，喷到实体脸上也能逼停它一下。",
		"desc_en": "A red hand-held extinguisher, pressure mostly intact. Puts out fires; a blast in the face gives entities pause.",
		"use_tool": {"extinguish": true, "charges": 12},
	},
	"warpberries": {
		"name_zh": "扭曲莓", "name_en": "Warpberries", "num": "74",
		"kind": "food", "shape": "box", "color": Color(0.45, 0.2, 0.7), "stack": 8, "wiki": "object-74",
		"desc_zh": "Object 74。那层果子吃一颗就会'眨'出一条路。把人瞬移到同一层的随机位置。",
		"desc_en": "Object 74. One berry blinks you sideways — teleports you to a random spot in the current level.",
		"use": {"sanity": -5, "teleport_local": 1},
	},
	"radio": {
		"name_zh": "非自愿便携收音机", "name_en": "Involuntarily Portable Radio", "num": "77",
		"kind": "tool", "shape": "tool", "color": Color(0.5, 0.45, 0.35), "stack": 1, "mass": 1.2, "wiki": "object-77",
		"desc_zh": "Object 77。它自己会一直嘀咕。拿着它，身上的信号越是靠近切出点就越是脆。",
		"desc_en": "Object 77. It mutters to itself constantly. Its crackle grows sharper near no-clipping points.",
		"use_tool": {"signal_finder": true},
	},
	"squirt": {
		"name_zh": "超级水枪", "name_en": "Squirt Gun", "num": "19",
		"kind": "tool", "shape": "tool", "color": Color(0.3, 0.6, 1.0), "stack": 1, "wiki": "object-19",
		"desc_zh": "Object 19。水？还是别的什么？没人知道它的水箱从哪儿进水。洗澡嬉戏用。",
		"desc_en": "Object 19. Water? Really? Nobody knows where the tank feeds from. Mostly for goofing around.",
		"use_tool": {"squirt": 8.0},
	},
	"fire_axe": {
		"name_zh": "消防斧", "name_en": "Fire Axe",
		"kind": "tool", "shape": "tool", "color": Color(0.7, 0.15, 0.1), "stack": 1, "mass": 3.5,
		"desc_zh": "购物中心消防柜里来的。比拳头重很多，对着实体抡下去总没错。",
		"desc_en": "Straight out of a mall fire cabinet. Heavier than fists — swung into an entity, it never disappoints.",
		"use_tool": {"melee": 30.0, "range": 2.4},
	},
	"water_bottle": {
		"name_zh": "瓶装水", "name_en": "Bottled Water",
		"kind": "drink", "shape": "bottle", "color": Color(0.7, 0.85, 0.95), "stack": 8,
		"desc_zh": "干净的瓶装水。解渴，但对理智没什么帮助。",
		"desc_en": "Clean bottled water. Quenches thirst, does nothing for your head.",
		"use": {"hunger": 6, "hp": 3},
	},
	"huoxiang": {
		"name_zh": "藿香正气水", "name_en": "Huoxiang Zhengqi Water",
		"kind": "drink", "shape": "bottle", "color": Color(0.42, 0.28, 0.12), "stack": 8,
		"desc_zh": "小玻璃瓶装的中成药，又苦又冲。中暑、胸闷、头昏时灌一支，暑气能压下去。",
		"desc_en": "A small amber vial of Chinese herbal medicine, bitter and pungent. Down one for heatstroke, chest tightness or dizziness.",
		"use": {"hp": 3, "sanity": 12, "hunger": 2, "cure": "heat"},
	},
	"gasoline": {
		"name_zh": "汽油", "name_en": "Gasoline",
		"kind": "material", "shape": "can", "color": Color(0.78, 0.55, 0.16), "stack": 8, "mass": 8.0,
		"desc_zh": "铁皮桶里的汽油，给载具加油用。",
		"desc_en": "Gasoline in a jerry can. Fuel for vehicles.",
		"fuel": true,
	},
	"fruit": {
		"name_zh": "水果", "name_en": "Fruit",
		"kind": "food", "shape": "box", "color": Color(0.85, 0.45, 0.25), "stack": 12,
		"desc_zh": "随手摘来的果子，洗不洗都那样。咬下去汁水很足。",
		"desc_en": "Fruit picked wherever you found it. Juicy enough, washed or not.",
		"use": {"hunger": 22, "sanity": 3},
	},
	"satchel": {
		"name_zh": "挎包", "name_en": "Satchel",
		"kind": "container", "shape": "box", "color": Color(0.45, 0.35, 0.24), "stack": 1, "mass": 0.7,
		"slot": "satchel", "capacity": 3,
		"desc_zh": "斜挎在身侧的小包，能塞下三样小东西。左右各背一个。",
		"desc_en": "A small shoulder bag for three odds and ends. Wear one on each side.",
	},
	"waist_bag": {
		"name_zh": "腰包", "name_en": "Waist Bag",
		"kind": "container", "shape": "box", "color": Color(0.30, 0.32, 0.28), "stack": 1, "mass": 0.4,
		"slot": "waist", "capacity": 4,
		"desc_zh": "系在腰上的方包，四格，拿取比背包顺手。",
		"desc_en": "A square bag strapped at the waist. Four slots, handier than a backpack.",
	},
	"suitcase": {
		"name_zh": "拉杆箱", "name_en": "Suitcase",
		"kind": "container", "shape": "box", "color": Color(0.25, 0.28, 0.34), "stack": 1, "mass": 3.5,
		"slot": "towed", "capacity": 12,
		"desc_zh": "带轮子的硬壳拉杆箱，能装不少东西，但拖着它就跑不起来了。",
		"desc_en": "A hard-shell suitcase on wheels. Hauls a lot, but you can't run while dragging it.",
	},

	# ---- 前厅随身物品：玩家是刚从现实切进来的普通人，身上带着什么纯看运气 ----
	"backpack": {
		"name_zh": "双肩包", "name_en": "Backpack",
		"kind": "container", "shape": "box", "color": Color(0.22, 0.26, 0.32), "stack": 1, "mass": 0.9,
		"slot": "back", "capacity": 8,
		"desc_zh": "从前厅背过来的双肩包，拉链有点卡。能装八格；背上一个，胸前再挂一个会明显拖慢脚步。",
		"desc_en": "The backpack you carried in from the Frontrooms. The zipper sticks. Holds eight slots; wear a second one across your chest and the weight will slow you down.",
	},
	"wallet": {
		"name_zh": "钱包", "name_en": "Wallet",
		"kind": "misc", "shape": "box", "color": Color(0.28, 0.20, 0.16), "stack": 1,
		"desc_zh": "几张卡、一点零钱、一张过期的会员卡。在这里一文不值，可你还是揣着。",
		"desc_en": "A few cards, some loose change, an expired loyalty card. Worthless down here. You keep it anyway.",
		"use_msg_key": "use_wallet", "use_sfx": "world/page",
	},
	"house_keys": {
		"name_zh": "家门钥匙", "name_en": "House Keys",
		"kind": "key", "shape": "key", "color": Color(0.75, 0.72, 0.55), "stack": 1,
		"desc_zh": "一把开不了任何后室门的老钥匙。可它是唯一还连着上面那个世界的东西。",
		"desc_en": "An old key that opens nothing down here. It is the only thing still connected to the world above.",
	},
	"toilet_paper": {
		"name_zh": "撕不掉的厕纸", "name_en": "Indestructible Toilet Paper",
		"kind": "misc", "shape": "box", "color": Color(0.95, 0.95, 0.93), "stack": 1,
		"desc_zh": "浴室之耻。粘在脚上，撕掉会自己回来。有些社群把它当成成人礼。",
		"desc_en": "The Bath Room's Shame. Stuck to your foot. Peel it off and it comes back. Some communities treat it as a rite of passage.",
	},
}

## 按外形给的默认单件质量（kg）。数字按现实里同类物件估：
## 一瓶 500ml 饮料连瓶 0.55、一个空易拉罐 0.03（但没开的 0.35）、
## 一把美工刀 0.25、一枚硬币 0.01。特例在物品定义里写 "mass" 覆盖。
## 只做量级区分——玩家要感觉到"桶比瓶子重"，不需要精确到克。
const MASS_BY_SHAPE := {
	"bottle": 0.55, "thermos": 0.75, "can": 0.35, "spray": 0.45,
	"box": 0.40, "flat": 0.12, "paper": 0.05, "news": 0.08,
	"tool": 0.90, "knife": 0.25, "pen": 0.02, "key": 0.03,
	"device": 0.45, "clock": 0.55, "battery": 0.05,
	"coin": 0.01, "butt": 0.005,
}

## 单件质量（kg）。没写 "mass" 的按外形查默认表。
func mass_of(id: String) -> float:
	var d: Dictionary = ITEMS.get(id, {})
	if d.has("mass"):
		return float(d["mass"])
	return float(MASS_BY_SHAPE.get(str(d.get("shape", "")), 0.4))

func has(id: String) -> bool:
	return ITEMS.has(id)

func get_def(id: String) -> Dictionary:
	return ITEMS.get(id, {})

func name_of(id: String) -> String:
	var d: Dictionary = ITEMS.get(id, {})
	if d.is_empty():
		return id
	return d.get("name_zh" if L.current == "zh" else "name_en", id)

func display_name(id: String) -> String:
	# 后室物品名前加编号
	var d: Dictionary = ITEMS.get(id, {})
	var n := name_of(id)
	var num := str(d.get("num", ""))
	if num != "":
		return "Object " + num + " · " + n
	return n

func desc_of(id: String) -> String:
	var d: Dictionary = ITEMS.get(id, {})
	return d.get("desc_zh" if L.current == "zh" else "desc_en", "")

func is_backrooms(id: String) -> bool:
	var d: Dictionary = ITEMS.get(id, {})
	return str(d.get("num", "")) != "" or d.get("is_backrooms", false)

func stack_of(id: String) -> int:
	return ITEMS.get(id, {}).get("stack", 16)

func kind_of(id: String) -> String:
	return ITEMS.get(id, {}).get("kind", "misc")

func all_ids() -> Array:
	return ITEMS.keys()
