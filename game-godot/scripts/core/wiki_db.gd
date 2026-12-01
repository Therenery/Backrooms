extends Node
## 游戏内资料库：层级 / 实体 / 物品 / 组织。
## 是 Wikidot 英文站内容的摘要，并附原页链接，供游戏内电脑查阅。
## body 为段落数组。cat: level / entity / object / group
##
## 层级页除正文外还有三个可被代码读取的字段：
##   difficulty  生存难度，照原页难度框抄（"0"~"5"、"?"、"Ψ"、"Blanche"）
##   exits       出口数组，每项 {to, via}
##   entrances   入口数组，结构同上
## to 用本工程的层级 id（L1 / HUB / L0B …）。本工程没有的目标写成空串，
## 具体去向写在 via 里，免得指到一个不存在的层级。via 目前只有中文。

const PAGE_ORDER := [
	"level-0","level-1","level-2","level-3","level-4","level-5","level-6",
	"level-7","level-8","level-9","level-10","level-11","level-21","level-26","level-fun",
	"level-33","level-37","level-93","level-94","level-268","level-283","level-388",
	"level-404","level-601","level-666","level-906","the-hub","entity-2","entity-3",
	"entity-4","entity-5","entity-6","entity-7","entity-8","entity-9","entity-10",
	"entity-15","entity-67","entity-121","entity-167","object-1","object-2","object-3","object-28","object-15","object-16","object-44",
	"object-48","object-93","object-100","group-meg","group-bntg", "level-0-1", "level-0-2", "level-6-1", "level-52", "level-232", "level-421", "level-974", "entity-1", "entity-11", "entity-24", "entity-35", "entity-46", "entity-63"]

const BASE_URL := "https://backrooms-wiki.wikidot.com/"

const PAGES := {
	"level-0": {"cat": "level", "title": "Level 0 — 阈限 | Threshold",
		"difficulty": "1",
		"exits": [
			{"to": "L1", "via": "找一堵明灭闪动的墙，撞进去"},
		],
		"entrances": [
			{"to": "", "via": "从现实世界切出，这是最常见的入口"},
			{"to": "L0B", "via": "灯声安静下来、地毯变干、房间像在施工时，可能找到一扇通往 0.2 的门"},
		],
		"body_zh": ["后室的标准入口：无边无际的黄色空房，潮湿地毯与荧光灯嗡鸣。",
			"线性空间在这里失效——沿直线走会回到起点，回头会看到不一样的路。",
			"实体传闻很多，经证实的几乎没有。真正的危险是脱水、迷路和你自己的脑子。",
			"切出：找到一堵明灭闪动的墙，穿过去，到 Level 1。"],
		"body_en": ["The standard entry: endless yellow rooms, damp carpet, humming lights.",
			"Linear space fails here — walk straight and you'll loop; look back and the halls changed.",
			"Entity sightings are unconfirmed. The real dangers are thirst, getting lost, and your own mind.",
			"Exit: find a flickering wall and walk through to Level 1."]},
	"level-1": {"cat": "level", "title": "Level 1 — 可居区 | The Habitable Zone",
		"difficulty": "1",
		"exits": [
			{"to": "L2", "via": "沿管道和仪表逐渐出现的走廊一直走下去"},
			{"to": "HUB", "via": "按特定顺序穿门走走廊"},
		],
		"entrances": [
			{"to": "L0", "via": "穿过明灭的墙"},
			{"to": "L11", "via": "城市里某些建筑的入口"},
			{"to": "", "via": "另有若干门通向 Level 12、40、46、54、162、215、330、409、726 等，本工程未实装"},
		],
		"body_zh": ["水泥 halls 与停车场的混合体，温度宜人，是流浪者的主要聚居层。",
			"头顶的管道会随机传来敲击声；地面偶见积水。",
			"M.E.G. 阿尔法基地、B.N.T.G. 商人之堡、汤姆餐馆都在这层，新手很容易得到帮助。",
			"切出：明灭的墙通 Level 2；也能找到通往枢纽厅的门。"],
		"body_en": ["Concrete halls and parking decks, temperate — the main population center.",
			"Pipes knock at random overhead; puddles here and there.",
			"M.E.G. Base Alpha, the B.N.T.G. Trader's Keep and Tom's Diner are all here.",
			"Exits: flickering walls to Level 2; glyph-marked doors to The Hub."]},
	"level-2": {"cat": "level", "title": "Level 2 — 管道 | Abandoned Utility Halls",
		"difficulty": "3",
		"exits": [
			{"to": "L1", "via": "未上锁的门"},
			{"to": "L3", "via": "未上锁的门"},
			{"to": "L4", "via": "未上锁的门"},
		],
		"entrances": [
			{"to": "L1", "via": "走进比平常更长的走廊"},
			{"to": "", "via": "也有人从前厅直接切出掉进来"},
		],
		"body_zh": ["闷热的维修走廊，遍布机器与蒸汽管线；温度随深度上升，危险也随之上升。",
			"出口：墙上和走廊里未上锁的金属门，通 Level 1、3、4。",
			"实体：笑魇、死亡飞蛾偶尔出现。带上光。"],
		"body_en": ["Sweltering utility tunnels full of machines and steam lines; hotter and worse deeper in.",
			"Exits: unlocked metal doors leading to Levels 1, 3 and 4.",
			"Entities: Smilers and Death Moths on occasion. Bring light."]},
	"level-3": {"cat": "level", "title": "Level 3 — 电站 | Electrical Station",
		"difficulty": "4",
		"exits": [
			{"to": "L4", "via": "非 Entity 81 的电梯，随机去 4 或 5"},
			{"to": "L5", "via": "同上，电梯随机"},
			{"to": "L11", "via": "阿尔法基地里一扇门直通 Level 11 的入口"},
			{"to": "", "via": "偶尔出现停着车的房间，上车去 Level 69"},
		],
		"entrances": [
			{"to": "L2", "via": "Level 2 的大量门，多数被路障和告示挡住"},
			{"to": "L4", "via": "任意非 Entity 81 的电梯"},
			{"to": "L5", "via": "任意非 Entity 81 的电梯"},
			{"to": "L11", "via": "砖砌内墙的建筑"},
		],
		"body_zh": ["砖石机房与电缆隧道，机器轰鸣。极罕见的情况下，卡进墙里的尸体连同紧邻的墙面会整体变成紫色——称为“紫化”，至今只记录到十七例。",
			"物资丰富：火盐、皇家口粮、甚至超级杏仁水都有人捡到过；实体也多。",
			"出口：非 Entity 81 的电梯随机去 Level 4 或 Level 5；阿尔法基地里的一扇门回 Level 11。"],
		"body_en": ["Brick machine rooms and cable tunnels. Walls cycle purple — 'purpification', cause unknown.",
			"Rich supplies: Firesalt, Royal Rations, even Super Almond Water; so are entities.",
			"Exits: elevator up to Level 4, or back down to Level 2."]},
	"level-4": {"cat": "level", "title": "Level 4 — 空办公室 | Abandoned Office",
		# 待核：原页正在重写，生存难度框是空的，只有占位符。
		"difficulty": "1",
		"exits": [
			{"to": "L5", "via": "办公室式楼梯"},
			{"to": "L6", "via": "办公室式楼梯或电梯"},
			{"to": "L3", "via": "电梯"},
			{"to": "", "via": "极少见的地下室楼梯通向 Level 71"},
		],
		"entrances": [
			{"to": "HUB", "via": "在枢纽厅切进墙里"},
			{"to": "L3", "via": "电梯"},
			{"to": "L2", "via": "未上锁的门"},
			{"to": "L283", "via": "掉进「坑」有概率从天花板穿进来"},
		],
		"body_zh": ["无限延伸的空办公室，安全层的标准配置。",
			"售货机、饮水机、喷泉里都是杏仁水——补给的首选之地。",
			"出口：楼梯上 Level 5、下 Level 6，电梯回 Level 3。注意：出口会在你移开视线时消失。",
			"据点：M.E.G. Base Omega、Amor Incrementum、T.B.D.。"],
		"body_en": ["Endless empty offices — the textbook safe level.",
			"Vending machines, coolers and fountains full of Almond Water — the best restock stop.",
			"Exits: stairs up to Level 5, down to Level 6, elevator back to 3. Exits vanish when unobserved.",
			"The Office Market traders hold ground here."]},
	"level-5": {"cat": "level", "title": "Level 5 — 恐怖酒店 | Terror Hotel",
		"difficulty": "2",
		"exits": [
			{"to": "L3", "via": "电梯"},
			{"to": "L4", "via": "沿楼梯往回走"},
			{"to": "L6", "via": "锅炉房深处，极热，不建议"},
			{"to": "L9", "via": "深色木门"},
			{"to": "", "via": "另有森林景色的门去 Level 63、金属门去 98、木门去 427、街机去 40"},
		],
		"entrances": [
			{"to": "L3", "via": "电梯"},
			{"to": "L4", "via": "老式楼梯"},
			{"to": "L10", "via": "Level 10 的房屋"},
			{"to": "", "via": "另有 Level 25 街机、Level 19 破损的门、Level 54 未锁的门等"},
		],
		"body_zh": ["一间 1930 年代的无限酒店，干净得不正常：没有灰尘、没有指纹，但死蛾在楼层里筑了大量巢。",
			"低语、轻拍肩膀、画像的注视——理智的流失从这里开始。",
			"出口：电梯回 Level 3，楼梯回 Level 4；深入锅炉房下 Level 6；深色木门通 Level 9。"],
		"body_en": ["A 1930s infinite hotel, unnaturally clean: no dust, no fingerprints, nothing alive.",
			"Whispers, taps, the paintings' gaze — sanity slips from here.",
			"Exits: elevator to 3, stairs to 4; the boiler room leads down to 6; a dark wooden door leads to 9."]},
	"level-6": {"cat": "level", "title": "Level 6 — 熄灯 | Lights Out",
		# 待核：页面标记 outdated，生存难度框没有数字。
		"difficulty": "pending",
		"exits": [
			{"to": "L7", "via": "往深处走，听见海浪声就找向下的楼梯"},
			{"to": "L61", "via": "绊到一根电线"},
			{"to": "", "via": "极冷的金属大门通向 Level 129"},
		],
		"entrances": [
			{"to": "L5", "via": "锅炉房"},
			{"to": "L4", "via": "Base Omega 附近"},
		],
		"body_zh": ["一层被黑暗彻底吞没的档案库。任何带入的光源都不起作用。",
			"隔音室般的死寂，加上幻听。没有发现实体——但走进去的人很少走出来。",
			"出口：听。找到海浪声的方向，一直走，直到摸到向下的楼梯。下 Level 7。"],
		"body_en": ["An archive swallowed whole by darkness. No light you bring will work.",
			"Anechoic silence, then hallucinated sound. No entities confirmed — few ever walk out.",
			"Exit: listen. Walk toward waves until you find stairs down, to Level 7."]},
	"level-7": {"cat": "level", "title": "Level 7 — 深海恐惧 | Thalassophobia",
		"difficulty": "4",
		"exits": [
			{"to": "L8", "via": "午夜带高山体侧面的水下洞穴"},
			{"to": "L9", "via": "入口房以西约 150 米的圆形石柱阵，中央有一扇木门"},
			{"to": "", "via": "潜入深渊到昏迷会去 Level 83"},
		],
		"entrances": [
			{"to": "L6", "via": "向下的楼梯直通入口房"},
			{"to": "L8", "via": "传闻 Level 8 地面的水坑也能进来"},
		],
		"body_zh": ["淹没的黑暗大厅，水深及胸；或许有更深处。真正的恐惧在水面之下——那些看不到的东西。",
			"出口：深处一个海底洞穴通往 Level 8；水下石台上有一扇木门，通往 Level 9。"],
		"body_en": ["Drowned dark halls, chest-deep water — maybe deeper. The fear is what's below the surface.",
			"Exits: an undersea cave to Level 8; a wooden door on a submerged shelf leads to Level 9."]},
	"level-8": {"cat": "level", "title": "Level 8 — 洞穴系统 | Cave Systems",
		"difficulty": "4",
		"exits": [{"to": "L11", "via": "沿第九大道（Dark Highway）走到尽头，这是最可靠的出口"}, {"to": "L93", "via": "切进某些洞壁，可能到 Level 93"}, {"to": "L2", "via": "Rottnest Jungle 天花板上的通风口，下面有死亡鼠"}, {"to": "", "via": "掉进焦油池，醒来可能在 Level 41 或 91"}],
		"entrances": [
			{"to": "L6", "via": "第九大道的起点水池"},
		],
		"body_zh": ["无边潮湿的岩洞，塌方与回声。笑魇在暗处等你先睡着。",
			"最常见的离开方式：沿第九大道走到尽头，上 Level 11。"],
		"body_en": ["Endless damp caves, rockfalls and echoes. Smilers wait for you to sleep first.",
			"The usual way out: the floor glitches underfoot and you fall through to Level 9."]},
	"level-9": {"cat": "level", "title": "Level 9 — 郊区 | The Suburbs",
		"difficulty": "5",
		"exits": [
			{"to": "L11", "via": "跟着箭头路牌走 100 到 200 英里"},
			{"to": "L10", "via": "离开步道走进草地"},
			{"to": "L283", "via": "找到游乐场，钻进内壁有白色发光窗的管道"},
			{"to": "", "via": "步道也通向 Level 9.1；切穿街面去 Level 60；进房子有概率去 Level 53"},
		],
		"entrances": [
			{"to": "L8", "via": "随机踩穿地板"},
			{"to": "L94", "via": "Level 94 里会动的房子，很少见"},
			{"to": "", "via": "Level 34 的下水道、Level 40 的旋转门、Level 25 的黄色街机等"},
		],
		"body_zh": ["永夜的郊区小镇。枯树、空房、像在脑子里开了电视雪花。心智侵蚀很严重。",
			"出口：跟带箭头的街牌走，一百到二百英里，可抵达 Level 11（游戏里缩短了）。",
			"通向草地的步道会拐向 Level 10。"],
		"body_en": ["An ever-night suburb. Dead trees, empty houses, static behind the eyes. Heavy sanity drain.",
			"Exit: follow the arrowed street signs 100–200 miles to Level 11 (shortened in-game).",
			"Paths into the grass can bend toward Level 10."]},
	"level-10": {"cat": "level", "title": "Level 10 — 麦田 | Bumper Crop",
		"difficulty": "1",
		"exits": [
			{"to": "L11", "via": "沿土路走很久"},
			{"to": "", "via": "找到一片油菜花走进去，去 Level 184"},
			{"to": "", "via": "游进湖里可能到某个水域层级"},
		],
		"entrances": [
			{"to": "L9", "via": "通向草地的步道"},
			{"to": "L11", "via": "某些街道后面的土路"},
			{"to": "", "via": "Level 25 的街机"},
		],
		"body_zh": ["无边无际的麦田与牧场，永远的阴天正午，偶有细雨。拨开麦子走，别停。",
			"建筑大多空置，但常存着有用物资——木材、钉子这类；湖水经检测可安全饮用，只是带点土味。",
			"没有敌意实体，只有土下米深处的虫状生物——挖土别超过一米。沿土路走很久，能走到 Level 11。"],
		"body_en": ["Endless wheat and pasture under a fixed overcast noon with light rain. Keep parting the wheat; don't stop.",
			"The buildings are largely empty inside but often house useful resources — wood and nails; the lake water has been deemed safe for human consumption, with an earthy undertone.",
			"No hostile entities, only wormlike creatures in the soil about a metre down — dig no deeper. Following a dirt road for a prolonged distance leads to Level 11."]},
	"level-11": {"cat": "level", "title": "Level 11 — 不夜城 | The City That Never Sleeps",
		"difficulty": "2",
		"exits": [
			{"to": "L10", "via": "某些街道后面的土路"},
			{"to": "L33", "via": "走进商场或购物中心"},
			{"to": "L232", "via": "走进「Caspian's Antiques」古董店"},
			{"to": "", "via": "出口极多，几乎每层都有通道；原文只列关键项"},
		],
		"entrances": [
			{"to": "", "via": "从几乎任何层级都可能意外掉进来"},
			{"to": "L9", "via": "跟着箭头路牌走到底"},
			{"to": "L10", "via": "沿土路走"},
			{"to": "HUB", "via": "第 10 条隧道里那扇没锁的门"},
		],
		"body_zh": ["无人的不夜城，后室的非正式枢纽层，安全。高楼是黑曜石镜面的幕墙。",
			"商店永远有货——它们在你不看的时候补满。",
			"首都城区、B.N.T.G. 的新时报广场、M.E.G. 前哨都在这里；新时报广场只收冲压币。",
			"这层明灭的墙通向几乎任何层级——枢纽层名副其实。"],
		"body_en": ["An empty sleepless city, the Backrooms' informal hub, safe. Towers sheathed in obsidian glass.",
			"Shops are always stocked — restocking while unwatched.",
			"The Capital, B.N.T.G.'s New Times Square and an M.E.G. outpost all sit here; NTS takes presses only.",
			"Flickering walls here lead almost anywhere — a true hub level."]},
	"level-37": {"cat": "level", "title": "Level 37 — 浅水 | Sublimity",
		"difficulty": "0",
		"exits": [
			{"to": "", "via": "泡进水里可能浮到 Level 130 的泳池"},
			{"to": "", "via": "封闭的黑暗隧道通向 Level 43"},
			{"to": "", "via": "走廊极少见地通向 Level 233"},
		],
		"entrances": [
			{"to": "", "via": "潜入 Level 58 或 119 的水里"},
			{"to": "", "via": "Level 233 的瓷砖区域"},
			{"to": "", "via": "Level 25 的街机"},
		],
		"body_zh": ["纯白瓷砖、浅水池、没有声音被压扁的回响——这里完全无生命。",
			"水里溶着泻盐，泡一会儿理智会自己涨回来。",
			"Wiki 记载的出口通向 Level 130 的泳池、Level 43 的暗隧道与 Level 233 的走廊；游戏内只保留极低概率的随机切出作为保底。"],
		"body_en": ["White tile, shallow pools, flattened sound — utterly lifeless.",
			"Epsom-salt water steadily restores sanity while you soak.",
			"Wiki exits lead deeper; here, flickering walls return you to Level 11."]},
	"level-94": {"cat": "level", "title": "Level 94 — 动画 | Motion",
		# 待核：原页难度框只渲染出占位符，没有数字。
		"difficulty": "3",
		"exits": [
			{"to": "", "via": "通过动画之王的试炼，被送到某个主层"},
			{"to": "L7", "via": "某些房屋"},
			{"to": "L9", "via": "某些房屋"},
			{"to": "", "via": "某些房屋通向 Level 53"},
		],
		"entrances": [
			{"to": "HUB", "via": "枢纽厅地面会出现一个缓慢合拢的长方形洞口"},
		],
		"body_zh": ["一座定格动画风格的卡通小镇，一切都蒙着老胶片的褐色与抖动。",
			"白天安静。入夜，放映开始：它们从角落走出来，别被追上。",
			"维基记载通过动画之王的试炼离开，或从房屋进入 Level 7、9；水塔存着杏仁水。"],
		"body_en": ["A stop-motion cartoon town, sepia-jittered like old film.",
			"Quiet by day. At night the screening starts and they step out — don't be caught.",
			"Per the wiki, the Animation King's trial or certain houses lead out to 7 and 9; the tower stores Almond Water."]},
	"the-hub": {"cat": "level", "title": "The Hub — 枢纽厅",
		"difficulty": "1",
		"exits": [
			{"to": "L1", "via": "第 7 条隧道里那扇没锁的门"},
			{"to": "L11", "via": "第 10 条隧道里那扇没锁的门"},
			{"to": "L94", "via": "地面偶尔出现缓慢合拢的长方形洞口"},
			{"to": "", "via": "第 5 条隧道通向 Level 178；其余门要对应的层级钥匙，且只能单向通过"},
		],
		"entrances": [
			{"to": "L1", "via": "按特定顺序穿门走走廊"},
			{"to": "", "via": "从任何层切出都可能掉进来；也可能在某层临时出现一扇门"},
		],
		"body_zh": ["一条无限延伸的暖光隧道，两侧是没有编号的门。",
			"绝大多数门需要对应的层级钥匙（Object 2）才能打开。",
			"地面偶尔会开出一个缓慢合拢的地洞——那是通往 Level 94 的路。理智在这里缓慢恢复。"],
		"body_en": ["An endless warm-lit tunnel lined with unnumbered doors.",
			"Most doors require their Level Key (Object 2).",
			"A slowly-closing hole in the floor sometimes leads to Level 94. Sanity recovers here."]},



	"level-21": {"cat": "level", "title": "Level 21 — 编号之门 | Numbered Doors",
		"difficulty": "4",
		"exits": [
			{"to": "", "via": "走廊两侧的门随机通向任何地方，包括负数层和子层；也可能把你放回本层或卡在墙上"},
		],
		"entrances": [
			{"to": "", "via": "Level 13 墙上的裂缝最稳定，Level 11、9、6 也偶见"},
			{"to": "", "via": "从 Level 1.5 随机切出"},
		],
		"body_zh": ["四条约 26 英里长的走廊，在层级正中央交汇成一个小广场，广场上摆着椅子。", "走廊两侧的门间距近乎均匀，每扇门上都写着一个编号：8–20 号通对应层级，105 号通 Level 0，356 号通 Level 356，砂岩门通 Level 46，34 号通 Level 669，笑脸门通向派对，无标签的门通 Level 1.5。", "难度 4。走廊深处有实体游荡，广场相对安全，但不要久留。", "其余的门大多随机，可能把你放回本层，也可能让你卡进墙里。"],
		"body_en": ["Four hallways, each roughly 26 miles long, meeting at a small open square with chairs.", "Doors line both sides at near-regular intervals, each carrying a number. The numbers follow no pattern anyone has cracked.", "Difficulty 4. Entities roam the halls; the square is comparatively safe, but do not linger.", "Exits: the lower-numbered doors at the corridor ends lead to Level 9 and Level 388."]},
	"level-26": {"cat": "level", "title": "Level 26 — 欢乐号 =) | The SS Fun =)",
		"difficulty": "5",
		"exits": [
			{"to": "", "via": "摸一张倒置、失焦的派对海报会被切到别的层；也可以跳船"},
		],
		"entrances": [
			{"to": "", "via": "在后室任何地方碰到派对用品（气球、帽子、装饰、海报）都可能切进来"},
			{"to": "", "via": "船显形后也可以登船"},
		],
		"body_zh": ["一艘近五百英尺长的远洋游轮，原名 Adventure，船名被人粗暴地涂改成「SS Fun =)」。", "它不靠航行移动：绿雾覆盖全船，雾散之后船已经在别处了。船上电力从不中断。", "上甲板是一场永不结束的恶魔兄弟会派对现场——垃圾、血污、血红色的泳池。", "下甲板无限延伸，全是派对房间与走廊，这里是派对客的总部。", "入口：Level 246 的「石阵」（Stonehenge 2.0），切入石阵中央即登船。"],
		"body_en": ["An ocean liner nearly five hundred feet long. Her name was Adventure; someone crossed it out and wrote SS Fun =).", "She does not sail. Green fog covers the ship, and when it lifts she is somewhere else. The power never goes out.", "The upper decks are a demonic frat party that never ended — trash, blood spatter, a crimson pool.", "The lower decks go on forever: endless party rooms and corridors. This is the Partygoers' headquarters.", "Entrance: the Circle of Stones (Stonehenge 2.0) on Level 246 — no-clip into its centre to come aboard."]},
	"level-33": {"cat": "level", "title": "Level 33 — 无尽商场 | The Infinite Mall",
		# 待核：页面标记 outdated，难度框只剩一行占位符。
		"difficulty": "2",
		"exits": [
			{"to": "L11", "via": "从进来的门原路返回"},
			{"to": "", "via": "从 Level 22 上楼进来的，下楼原路回去"},
			{"to": "", "via": "办公楼入口通向 Level 45"},
		],
		"entrances": [
			{"to": "L11", "via": "走进 Level 11 的商场或购物中心"},
			{"to": "", "via": "在 Level 22 上楼"},
		],
		"body_zh": ["一座空荡的室内购物中心，店铺多属现实世界的大品牌，但货架上几乎没有商品。", "部分店铺被闸门封死，至今没有已知的打开方式。", "美食广场通常空无一人，偶尔会遇到补货完整的店或餐厅。", "商场会进入「腐蚀状态」，结构开始崩坏，此时危险度骤升。", "出口：从进来的门原路返回 Level 11；从 Level 22 上楼进来的，下楼原路回去；办公楼入口通向 Level 45。"],
		"body_en": ["An empty indoor shopping mall. Most stores belong to real-world chains, but shelves are nearly bare.", "Some stores are sealed behind gates; no known way to open them.", "Food courts are usually empty, though now and then you find one fully stocked.", "The mall enters a 'Corrosion State' where the structure starts to fail. Danger rises sharply.", "Exit: the parking-deck ramp leads to the garage district of Level 11."]},
	"level-93": {"cat": "level", "title": "Level 93 — 山巅 | The Summit",
		"difficulty": "4",
		"exits": [
			{"to": "", "via": "原文说没有已知出口；有说法是往下走能落到 Level 135，但没人复现"},
		],
		"entrances": [
			{"to": "L8", "via": "在 Level 8 切进一个角落，或离开 Level 8 时有千分之一概率"},
			{"to": "", "via": "Level 47 或 135 把自己埋进雪里；Level 115 穿墙；Level 265 走进森林四小时"},
		],
		"body_zh": ["一座没有山脚的山，外形近似喜马拉雅山的珠峰；至今没有人找到它的底部。", "所有已知的后室实体在这里都会死亡，山上只有它们的残骸。", "强风、低温、缺氧、能见度极低。难度 4。", "出口：原页明确写「没有已知出口」。有传闻说向下走会落到 Level 135，但无人复现。"],
		"body_en": ["A mountain with no base, shaped like Everest. Nobody has ever found where it starts.", "Every known Backrooms entity dies here. The slopes hold nothing but their remains.", "High wind, deep cold, thin air, almost no visibility. Difficulty 4.", "Exit: follow a ridge down to a fissure and you no-clip into the cave systems of Level 8."]},
	"level-268": {"cat": "level", "title": "Level 268 — 浴室 | The Bath Room",
		# 待核：原页没有生存难度框。
		"difficulty": "unknown",
		"exits": [],
		"entrances": [],
		"body_zh": ["严格来说，它就是一扇门，算不上可以走进去的层级。", "门会在你内急时出现在 2 到 5 米外；你冲过去，它总在你够到之前关上。", "门后有声音：多数是轻笑，偶尔是「等一下！」「马上就好！」。没有任何记录显示它再次打开过。", "影响范围约 500 米，在这个范围内无法排泄。", "上当的人会得「浴室之耻」：一张撕不掉的厕纸粘在脚上，一周后才消失。", "它几乎在所有层级都被目击过，室外也会出现；没有墙就贴在大石头或悬崖上，什么都没有时，门就自己立在空气里。"],
		"body_en": ["Strictly speaking, it is just a door. There is no level here to walk into.", "The door manifests two to five metres away from anyone with a severe urge to relieve themselves. You run for it; it always closes just before you reach it.", "Voices come from behind it: mostly chuckles, sometimes 'just a minute!' or 'almost done!'. There is no record of it ever opening again.", "The radius of effect is about five hundred metres — inside it, relieving yourself is physically impossible.", "Those who fall for it get the Bath Room's Shame: a strip of indestructible toilet paper stuck to their foot for a week.", "It has been sighted on almost every level, outdoors included. With no wall it clings to boulders or cliffs; with nothing at all, the door simply stands in the air."]},
	"level-283": {"cat": "level", "title": "Level 283 — 游乐场 | PlayLand",
		"difficulty": "3",
		"exits": [
			{"to": "L26", "via": "休息区里一扇写着 FUN 的双开木门"},
			{"to": "L0", "via": "堡垒区一扇没装饰、有霉味的木门"},
			{"to": "L8", "via": "爬管道直到内壁变成灰色岩石"},
			{"to": "L4", "via": "掉进「坑」有概率从天花板穿出"},
			{"to": "L1", "via": "在休息区切穿地板"},
		],
		"entrances": [
			{"to": "L2", "via": "一扇比例滑稽的彩色门"},
			{"to": "L9", "via": "内壁有白色发光窗的游乐管道"},
			{"to": "L10", "via": "蓝色麦田里拔一根麦子"},
			{"to": "", "via": "Level 22 里一辆没有后座的小彩车"},
		],
		"body_zh": ["由各种室内游乐场拼接成的巨型复合体：逼仄的爬行管道、海洋球池、塑料滑梯。", "B.N.T.G. 在 2016 年通过 Level 10 的一片蓝色麦田首次进入这里。", "管道窄到必须匍匐前进，转角处常有意料之外的东西。难度 3。", "出口：休息区写著 FUN 的双开木门通向 Level 26；堡垒区无装饰、有霉味的木门回 Level 0；管道内壁变成灰岩时通向 Level 8；掉进「坑」可能从 Level 4 天花板穿出；在休息区切穿地板到 Level 1。"],
		"body_en": ["A mega-structure of interior playgrounds welded together: cramped crawl tubes, ball pits, plastic slides.", "The B.N.T.G. first entered in 2016 through a square plain of blue wheat on Level 10.", "Tubes so narrow you crawl. Things wait around the corners. Difficulty 3.", "Exit: the tube mouth near 'White Castle' leads back to Level 11."]},
	"level-388": {"cat": "level", "title": "Level 388 — 丰收计划 | The Harvest Project",
		# 待核：原页是 B.N.T.G. 的保密文档，要凭据才能看正文，难度不可见。
		"difficulty": "Restricted",
		"exits": [{"to": "L4", "via": "带门的白色立方体"}, {"to": "", "via": "森林深处可能到 Level 9.3 或 Level 309"}],
		"entrances": [
			{"to": "", "via": "Level 39，原文只给这一条入口"},
		],
		"body_zh": ["一片猩红色的枫树林，土壤里含重铬酸钾与氯化铝，因此几乎只长日本枫与红枫。", "这里有昼夜循环：白天天空米黄，气温约 35°C；夜里天空暗红，气温降到约 -15°C。", "B.N.T.G. 把这一层列为机密资产，原因是林中唯一的实体 Species-388（「绯红漫游者」）有巨大的经济价值。", "出口：找到带门的白色立方体，进入后到 Level 4；往森林深处走可能到 Level 9.3 或 Level 309。"],
		"body_en": ["A scarlet maple forest. The soil is rich in potassium dichromate and aluminium chloride, so almost only Japanese and red maples grow here.", "The level has a day/night cycle: by day the sky is beige-yellow and about 35°C; at night it turns dark red and drops to about -15°C.", "The B.N.T.G. treats the level as a secret asset because of Species-388, the 'Crimson Wanderers', its only known entity.", "Exits: enter a white cube with a door to reach Level 4; walking deep into the forest may lead to Level 9.3 or Level 309."]},
	"level-404": {"cat": "level", "title": "Level 404 — 我亲爱的碎片 | my dearly fragmented",
		# 待核：原页没有生存难度框（页面标记 outdated）。
		"difficulty": "—",
		"exits": [
			{"to": "", "via": "原文写「你为什么会想离开天堂」，没有记录到出口"},
		],
		"entrances": [
			{"to": "", "via": "安全地走进 Level 263、287、12、18 或 481 的紧张症状态"},
		],
		"body_zh": ["这里的平面会相交、对折、弯折，像一块在过量数据下崩溃的硬盘。", "你可能会在这里「长出自己的意识」。如果发生了，用你能找到的最锋利的东西把它切掉。", "空间不连续：走过去看到的是另一片区域，回头是第三片。", "不要试图理解它。低着头，走出去。"],
		"body_en": ["Planes intersect, bisect and bend here, the way a suffering hard drive breaks under the weight of data.", "You may find yourself developing a consciousness. Should that happen, cut it out with the sharpest thing you can find.", "Space is not continuous: walk through and you see a different region; turn around and it is a third one.", "Do not try to understand it. Keep your head down and walk out."]},
	"level-601": {"cat": "level", "title": "Level 601 — 终点 | The End",
		# 待核：原页正在重写，难度框是空的。
		"difficulty": "unknown",
		"exits": [
			{"to": "", "via": "出口存在但没法记录；「假现实」里有时能通到更安全的层"},
		],
		"entrances": [
			{"to": "", "via": "走一扇看着像出口的门，通常带霓虹招牌；也可能随机切出掉进来"},
		],
		"body_zh": ["一个伪装成「逃出后室」的陷阱层级：无尽的现代图书馆，安静到 -6.2 分贝。", "中央区域有金属字拼出的「the end is near」，那里的电脑终端嗡嗡作响。", "几何极不稳定：朝一个方向直走会绕回原处，转身却撞上一堵墙。", "困得久了会生成「假现实」——为你量身定做的、熟悉到可怕的环境。", "建议：待在中央区不要乱走，否则你会开始分不清哪一段记忆是真的。"],
		"body_en": ["A trap level built to look like escaping the Backrooms: an endless modern library, quiet down to -6.2 dB.", "Metal letters spelling 'the end is near' stand at the centre, where the computer terminals buzz loudly.", "The geometry is unstable: walk one way and you loop; turn around and you hit a wall.", "Stay long enough and it generates a 'fake reality' — an environment tailored to you, horribly familiar.", "Advice: stay in the central area. Wander and you will stop being able to tell which memories are yours."]},
	"level-666": {"cat": "level", "title": "Level 666 — 欢迎来到地狱 | Welcome To Hell",
		# 原页难度框写的是 unknown，正文说标为「?」。
		"difficulty": "unknown",
		"exits": [
			{"to": "", "via": "完成并活过「山王仪式」，会到 Level 60"},
		],
		"entrances": [
			{"to": "", "via": "Level 80 的 66 号公路：以限速 1.5 倍冲进沙漠，找到「Welcome To Hell」小屋"},
			{"to": "", "via": "Level 105 的祭坛上把《启示录》13:16-18 念五遍"},
		],
		"body_zh": ["入口是一间挂着「Welcome To Hell」招牌的小屋。", "每个进入者经历的版本都不一样，资料里把它们称作「显现」（Manifestation）。", "2016 年 6 月 16 日，一名流浪者拍下那块招牌后失踪，此后再无音讯。", "难度标为「?」——能回来的人都不愿意细说，所以没人能给出一份稳定的描述。"],
		"body_en": ["The entrance is a shack carrying a universal sign: Welcome To Hell.", "Every visitor experiences a different version. Records call each one a Manifestation.", "On 6/16/2016 a single wanderer photographed the sign and went missing, presumably dead.", "Difficulty is listed as '?' — those who came back will not talk about it, so no stable description exists."]},
	"level-906": {"cat": "level", "title": "Level 906 — 天鹅座档案 | The Cygnus Archive",
		"difficulty": "Blanche",
		"exits": [
			{"to": "", "via": "礼貌地请 Blanche 送你出去，她会带你到任意一个安全层"},
		],
		"entrances": [
			{"to": "", "via": "在散落的书页上用食指从左到右划过 Blanche 的签名"},
		],
		"body_zh": ["一座巨大、似乎无尽的图书馆，哥特、维多利亚与巴洛克风格混在一起；木地板上铺着带金色纹饰的蓝丝绒地毯。", "M.E.G.「新地平线」小队是通过一本书被送进来的；但关于这里的文字记录，比那次发现早得多。", "难度 Blanche：安全、无害。这里没有敌意实体。", "馆内有 Blanche 与 Light Guides；Blanche 会邀请访客喝茶，对无礼的访客先警告，再驱逐。"],
		"body_en": ["A massive, seemingly endless library, extensively decorated — carpet, brass, dark wood shelving.", "M.E.G. Team New Horizons arrived through a book, but written records of this place are far older than that discovery.", "Difficulty Blanche: safe and sound, devoid of harm. No hostile entities here.", "It holds several 'notable areas'; the archive is sorted by a logic that is not human."]},
	"entity-2": {"cat": "entity", "title": "Entity 2 — 窗户 | Windows",
		"body_zh": ["嵌在墙里的窗户。实体本体是一块「掠食性思维空间」。",
			"每扇窗里显示的景色因人而异，与墙外的真实景物无关——那是它从观看者的感知里现编的。",
			"靠近的人会涌起一种强迫性的冲动，想走进去；耳边还有安慰般的低语劝你凑近。一两米之内，它会伸出实体化的手臂把你拽进去。",
			"进去的人成了窗里的剪影，随时间慢慢淡去——它靠吞噬有知觉的猎物维持自身。看见空窗，在心里默念「我在这里，我接受」，然后离开。"],
		"body_en": ["Windows set in walls. The entity itself is a predatory thoughtspace.",
			"Each Window shows a different landscape to each viewer, bearing no resemblance to the real exterior — the image is conjured through the watcher's own perception.",
			"Anyone near feels a compulsory urge to step in; comforting whispers lure you closer. Within one or two metres it manifests a physical arm and pulls you through.",
			"Those taken become silhouettes inside, fading over time — the entity sustains itself by consuming sentient victims. If you find a vacant one, repeat 'I am here, and there is nothing I would do to change that' and leave."]},
	"entity-3": {"cat": "entity", "title": "Entity 3 — 笑魇 | Smilers",
		"body_zh": ["黑暗中的反光眼睛与一排尖牙。它们被光吸引，会追着任何带光的东西跑——把手电扔出去当诱饵，然后关掉你所有的灯。",
			"保命法则：保持对视，慢慢后退。原文 The best way to escape a Smiler is to keep eye contact. 只有你慌乱逃跑或弄出巨响，它才会动手。",
			"驱笑剂（Object 3）能让它退开，或长时间失去感知。"],
		"body_en": ["Reflective eyes and a row of teeth in the dark. They are drawn to light and chase anything that carries one — toss your flashlight as bait, then kill every lamp you own.",
			"Survival rule: keep eye contact and back away slowly. 'The best way to escape a Smiler is to keep eye contact.' It only starts to attack if you panic and retreat, or if a loud noise is made.",
			"A Smiler Exterminator (Object 3) will make it retreat or lose its senses for a long period."]},
	"entity-4": {"cat": "entity", "title": "Entity 4 — 死亡飞蛾 | Death Moths",
		"body_zh": ["翼展 30 到 45 厘米的大型蛾类，成群绕着光源打转。",
			"雄性温和，食腐为生，用针状口器刺吸液体；单只无害，成群能在两小时内吸干一个昏迷的人。",
			"雌性喷腐蚀液，靠群体战术撕开猎物——离灯远点，也离蜂巢状的结构远点。"],
		"body_en": ["Large moths, wingspans of 30 to 45 cm, swarming around light sources.",
			"Males are docile scavengers, piercing and draining liquids with a needle-like proboscis; harmless alone, but a swarm can desiccate an incapacitated human in one to two hours.",
			"Females spray caustic fluid and hunt in swarms — keep clear of lights, and of hive-like structures."]},
	"entity-5": {"cat": "entity", "title": "Entity 5 — 肢团 | Clumps",
		"body_zh": ["由肢体纠缠成的球，漂在走廊里。靠近就会被抓住拽进去。"],
		"body_en": ["A drifting bundle of limbs. Get too close and it pulls you in."]},
	"entity-6": {"cat": "entity", "title": "Entity 6 — 暗行者 | Dullers",
		"body_zh": ["暗灰色人形，没有脸，也没有耳朵。见人通常掉头就跑。",
			"它们的猎法隔着一堵墙：暗行者把长臂切穿墙体，抓住房间另一侧的猎物，拖进自己的走廊。别和它待在同一堵墙的两侧。",
			"讨厌杏仁水——流浪者报告它们绕开杏仁水喷泉，以及一切沾了杏仁水的东西。"],
		"body_en": ["Dark-grey humanoids with no face and no ears. They usually run from anything that gets close.",
			"Their hunt works through a wall: the Duller no-clips its long arm through the wall, grabs the prey on the other side, and drags it into its own hall. Never share a wall with one.",
			"They seem to dislike Almond Water — wanderers report them avoiding Almond Water fountains and anything soaked in it."]},
	"entity-7": {"cat": "entity", "title": "Entity 7 — 杰瑞 | Jerry",
		"body_zh": ["一只蓝色鹦鹉，像紫蓝金刚鹦鹉（Anodorhynchus hyacinthinus）。",
			"会说人话，能像口齿清晰的成年人一样理性交谈；「Jerry」这名字像是它给自己起的。",
			"关于它的传闻互相矛盾：会不会飞、要不要进食、有没有念力，各执一词，没有一版能对上事实。",
			"栖息 Level 274。真正的危险在后头：接触过它的人可能被神经重编程，堕入邪教式的狂信——这批人自称「杰瑞的信徒」。别信墙上劝你去找杰瑞的字条。",
			"原页：https://backrooms-wiki.wikidot.com/entity-7"],
		"body_en": ["A blue parrot likened to the hyacinth macaw (Anodorhynchus hyacinthinus).",
			"It speaks and reasons like an articulate adult human; the name 'Jerry' appears to be its own choice.",
			"Accounts of it contradict one another — flight, diet, even rumored telekinesis. No version is verified.",
			"Habitat: Level 274. The real danger comes after: it can neurally reprogram wanderers who encounter it into cult-like devotion — the Followers of Jerry. Trust no note on a wall that sends you looking for it.",
			"Source: https://backrooms-wiki.wikidot.com/entity-7"]},
	"entity-8": {"cat": "entity", "title": "Entity 8 — 猎犬 | Hounds",
		"body_zh": ["四肢着地的人形，一看见人就扑。",
			"别一看见就跑——原文的 Don't 明确写着 Run away from Hounds the second you see one。",
			"直视能压住它：瞪回去，它会犹豫。撑不了太久，够你稳住阵脚再跑。",
			"听见低吼就藏好，别让它看见你。"],
		"body_en": ["Quadrupedal humanoids that lunge the moment they see a human.",
			"Don't run the second you see one — the wiki's Don't list warns against exactly that.",
			"Direct eye contact intimidates them: stare it down and it hesitates. It won't hold for long, but it's enough to get your bearings and make a run for it.",
			"If you hear growling, stay out of sight."]},
	"entity-9": {"cat": "entity", "title": "Entity 9 — 无面灵 | Facelings",
		"body_zh": ["没有脸的人形。多数温顺，模仿着人类的日常：上班、排队、过节。",
			"个体容易被小事激怒，被故意伤害时会动手——但体质弱于普通成年人，容易甩开。",
			"真正的红线：让它们看见同类被故意伤害。整群会为此暴怒，倾尽全力保护彼此，尤其是幼体。"],
		"body_en": ["Faceless humanoids. Most are docile, imitating human routines: working, queueing, celebrating.",
			"Individuals anger easily and may strike back when intentionally hurt — but they are physically weaker than most human adults, and relatively easy to evade.",
			"The real red line: letting them see one of their kind intentionally harmed. The whole group erupts in defense of each other, above all to protect child facelings."]},
	"entity-10": {"cat": "entity", "title": "Entity 10 — 窃皮者 | Skin-Stealers",
		"body_zh": ["披着人皮的东西。会模仿人的呼救声把你骗过去，凑近了再动手。",
			"它披着谁的样子，几乎分辨不出来。别跟任何落单的“人”贴太近。"],
		"body_en": ["Things wearing human skin. They mimic cries for help to lure you in, then strike.",
			"Nearly indistinguishable from whoever they're wearing. Don't close on lone strangers."]},
	"entity-15": {"cat": "entity", "title": "Entity 15 — 痉挛者 | Wretches",
		"body_zh": ["由人转化而成的人形，皮肤灰红干裂，不停抽搐。极富攻击性。",
			"转化的起因是长期的饥饿、缺水与失眠——这就是「痉挛循环」。转化初期靠进食、休息、杏仁水和皇家口粮可以延缓，本人有机会被救回来。",
			"到了第三阶段就无力回天。听见它们的嘶吼，就知道该跑了。"],
		"body_en": ["Humanlike entities transformed from people: reddish, flaking skin, constant twitching. Highly aggressive.",
			"The cause is prolonged hunger, thirst and sleeplessness — the Wretched Cycle. Early in the transformation, proper sustenance, rest, Almond Water and Royal Rations can stall it, and the person can still be saved.",
			"By Stage 3 all hope is lost. Their snarls tell you when to run."]},
	"entity-67": {"cat": "entity", "title": "Entity 67 — 派对客 | Partygoers",
		"body_zh": ["高大的黄色人形，皮肤光滑如革，咧着血涂的笑脸。=)",
			"它们近视、行动慢——跑是官方建议的第一条。",
			"长着鳗鱼状的吸嘴手臂。被它缠上就没有回头路了：原文明说 The curse is not caused by infection, venom, or disease. This is supernatural.——诅咒属超自然，无药可压。",
			"领袖是 Partygoer Zero，第一个转化成功的人，原文：Partygoer Zero, who acts as a leader figure for these entities。",
			"击杀流程：先切掉鳗鱼状手臂（周身最薄弱的部分，同时断掉它转化人的能力）；胸甲像鳄鱼颚一样咬死，等它张开的瞬间猛攻脸与头部；尸体必须彻底火化，才能阻止再生。",
			"皮肤防火、抗切割与穿刺，还带法拉第笼式的电磁屏蔽。"],
		"body_en": ["Tall bipedal figures with smooth leathery skin and a blood-smeared grin. =)",
			"They're nearsighted and slow. Running is the first thing the wiki tells you to do.",
			"Long eel-like arms end in sucker mouths. Once an arm latches on, there is no way back: the original states 'The curse is not caused by infection, venom, or disease. This is supernatural.' No salve suppresses it.",
			"Their leader is Partygoer Zero, the first of them, who acts as a leader figure for these entities.",
			"How to kill one: cut off the eel-like arms first (the thinnest flesh on it, and it stops the converting); the chest carapace holds shut like a crocodile's jaws — strike the face and head the moment it opens; cremate the body fully or it regenerates.",
			"Their hide is fireproof and resists cuts and punctures, and shields like a Faraday suit."]},
	"entity-167": {"cat": "entity", "title": "Entity 167 — 派对之主 | The Party Hosts",
		"body_zh": ["巨大、贪食的畸形体，看起来由蛋糕和糖霜做成，正中央嵌着一只巨大的人形眼睛。",
			"它完全不能移动，总是黏在墙面或天花板上。身体最厚可达 2 米，通常和它附着的那整块表面一样大。",
			"因为不能动，它无法主动攻击。只有猎物进入范围时才开始进食：眼睛张开，露出嘴与多颗形似生日蜡烛的牙齿，伸出长长的、彩色缎带状附肢缠住流浪者，慢慢拖进口腔。至今没有任何流浪者从它嘴里逃出来。",
			"它是 Entity 67 派对客的首领。派对客靠疑似心灵感应与它沟通、听它指令，整体像蜂群。派对客捕获无法转化的人类后，会拿去喂它。",
			"栖息层：Level Fun、Level 199、Level 188、Level 20（该层已绝迹）。",
			"作者 Stretchsterz · CC BY-SA 3.0 · 原页：https://backrooms-wiki.wikidot.com/entity-167"],
		"body_en": ["A huge, gluttonous malformation that looks as if it were made of cake and frosting, with a single enormous human eye set in its centre.",
			"It cannot move at all. It is always stuck to a wall or a ceiling. Its body can be up to two metres thick and is usually as large as the whole surface it clings to.",
			"Because it cannot move, it cannot attack on its own. It only feeds when prey enters its range: the eye opens to reveal a mouth and rows of teeth shaped like birthday candles, and long, colourful, ribbon-like appendages wrap around the wanderer and slowly drag them into the mouth. No wanderer has ever escaped from a Party Host's mouth.",
			"It is the leader of Entity 67, the Partygoers. Partygoers communicate with it by what appears to be telepathy and follow its orders as a swarm. Partygoers that capture humans who cannot be converted bring them to it as food.",
			"Habitat: Level Fun, Level 199, Level 188, Level 20 (now extinct).",
			"Author: Stretchsterz · CC BY-SA 3.0 · Source: https://backrooms-wiki.wikidot.com/entity-167"]},
	"entity-121": {"cat": "entity", "title": "Entity 121 — 骨盗 | The Bone Thieves",
		"body_zh": ["土豆形的庞然巨物，疙瘩状病黄皮肤。人造武器对它几乎无效。",
			"静止捕食：模仿人声与实体声，把猎物引到面前。听见熟悉的呼唤先掂量一下——它会用松散的套路反复播放学来的声音。",
			"骨窃之力一次只能锁定一个人：被它视线锁定的人，骨头会被无声无息抽光，尸体完好却瘫软如泥。其他人即便与它对视也安然无恙。",
			"进食完毕后皮肤转暗、闭口消化，约一周内失去骨窃能力。别去打扰闭着嘴的骨盗。",
			"作者 Smith Machine · CC BY-SA 3.0 · 原页：https://backrooms-wiki.wikidot.com/entity-121"],
		"body_en": ["Massive, potato-shaped beings with bumpy, sickly yellow skin. Practically impervious to all manmade weaponry.",
			"Stationary predators: they mimic the noises of humans and entities to draw prey near. Weigh every familiar voice you hear — they repeat learned sounds in a loose pattern.",
			"Their bone-thieving power can only be focused on one individual: whoever holds its gaze is silently emptied of every bone, the corpse unmarked but boneless. Anyone else may meet its eyes unharmed.",
			"After a kill the skin dulls and the mouth closes; the bone-thieving capabilities are nullified for at least a week while it digests. Do not disturb a closed-mouthed Bone Thief.",
			"Author: Smith Machine · CC BY-SA 3.0 · Source: https://backrooms-wiki.wikidot.com/entity-121"]},
	"level-fun": {"cat": "level", "title": "Level Fun — 已并入 Level 26 | Redirected",
		# curl 实测：/level-fun 返回 301，重定向到 /level-26。本工程按重定向处理。
		"difficulty": "5",
		"exits": [
			{"to": "", "via": "摸一张倒置、失焦的派对海报会被切到别的层；也可以跳船"},
		],
		"entrances": [
			{"to": "", "via": "在后室任何地方碰到派对用品（气球、帽子、装饰、海报）都可能切进来"},
		],
		"body_zh": ["Wikidot 上 /level-fun 会跳转：curl 实测返回 301，目的地是 level-26。",
			"也就是说，如今的 Level Fun 条目就是 Level 26「The SS Fun =)」——一艘被派对客占据的游轮，正文见那一页。",
			"跳转的原因与原页的维护状态有关。本工程按重定向处理，难度沿用 5。",
			"原页：https://backrooms-wiki.wikidot.com/level-fun → https://backrooms-wiki.wikidot.com/level-26"],
		"body_en": ["On Wikidot, /level-fun redirects: a curl check returns 301, destination level-26.",
			"Today's Level Fun article is Level 26, 'The SS Fun =)' — a cruise ship taken over by the Partygoers. See that page for the full text.",
			"The redirect traces back to how the original page is maintained. This project treats it as a redirect and keeps difficulty 5.",
			"Source: https://backrooms-wiki.wikidot.com/level-fun → https://backrooms-wiki.wikidot.com/level-26"]},

	"object-1": {"cat": "object", "title": "Object 1 — 杏仁水 | Almond Water",
		"body_zh": ["金属保温瓶装的透明液体，后室的生命线。（游戏内额外恢复理智，属可玩性处理。）",
			"原文：Drinking one whole bottle of Almond Water provides the same nutritional value as a healthy, 600-calorie meal——一瓶顶一顿 600 大卡的正餐，一天三瓶就够一个健康人。还含蛋白质、钠、脂肪等营养。",
			"灰色瓶最常见，微甜带杏仁香。其他颜色各有额外功效（蓝瓶助眠、红瓶治小病）。当交易的硬通货用。",
			"不满瓶的别喝——多半被人动过手脚。拿不准就煮沸。"],
		"body_en": ["Clear liquid in metal thermoses, the lifeline of the Backrooms. (In-game it also restores sanity — a gameplay touch.)",
			"Original: one bottle provides the same nutritional value as a healthy, 600-calorie meal — three bottles a day suffice. It also supplies protein, sodium and fat.",
			"Grey is the most common variant, slightly sweet with a hint of almond. Other colors carry extra effects (blue aids sleep, red treats minor illness). It doubles as the standard unit of barter.",
			"Never drink from a bottle that isn't full — someone may have tampered with it. When in doubt, boil the water."]},
	"object-2": {"cat": "object", "title": "Object 2 — 层级钥匙 | Level Keys",
		"body_zh": ["样式多为 17 到 21 世纪的普通钥匙，偶有完全不像钥匙的特例。每把与一个层级绑定。",
			"用法：插入任意合适的锁，顺时针转满三整圈，这扇门就通向钥匙对应的层级。",
			"一次只能打开一条通路，用多少次都行。无门的层级会自己长出一扇门。枢纽厅里那些没有编号的门，靠它们开。"],
		"body_en": ["Most follow common 17th- to 21st-century key designs, though some deviate from a traditional key entirely. Each is bound to one level.",
			"Usage: insert the key into an applicable lock and turn it clockwise three full rotations — the door then leads to the key's corresponding level.",
			"One passageway at a time, unlimited uses. Doorless levels grow one on a surface. They open the unnumbered doors in The Hub."]},
	"object-3": {"cat": "object", "title": "Object 3 — 驱笑剂 | Smiler Repellent",
		"body_zh": ["极稀有的液体，专门对付笑魇。成分接近杏仁水——基本就是杏仁水加几种不明原料。",
			"一滴即可清空 20 米内的所有笑魇；沾过驱笑剂的笑魇会长时间显得虚弱。",
			"最猛的用法是直接接触：笑魇碰到驱笑剂就会从视野里消失，再没有回来过。",
			"作者佚名（页面标记 outdated）· CC BY-SA 3.0 · 原页：https://backrooms-wiki.wikidot.com/object-3"],
		"body_en": ["An extremely rare liquid used to repel Smilers. Its composition is close to Almond Water — mostly Almond Water plus a few unknown ingredients.",
			"A small drop clears the area of Smilers within 20 metres; those struck by it appear weaker for extended periods.",
			"The greatest effect comes from direct contact: a Smiler touched by it disappears from sight, and has never been noted to return.",
			"Author: unattributed (page marked outdated) · CC BY-SA 3.0 · Source: https://backrooms-wiki.wikidot.com/object-3"]},
	"object-28": {"cat": "object", "title": "Object 28 — 幸运豆奶 | Lucky O' Milk",
		"body_zh": ["豆奶饮品，人气仅次于杏仁水——对坚果过敏的人拿它当替代品。成分表：大豆 100%，糖 0%。",
			"玻璃瓶身共六种口味、五种标签：原味、草莓、巧克力、抹茶、香蕉，外加运气（Luck）。",
			"Luck 口味无标签、瓶盖上也没有图案，尝起来和香蕉味一样冲。冷喝会取走你的运气，热喝会给予运气。喝黄的之前，先加热到至少 71 度。",
			"作者 SoyShamoy（页面标记 outdated）· CC BY-SA 3.0 · 原页：https://backrooms-wiki.wikidot.com/object-28"],
		"body_en": ["A soybean-based drink, rivaled in popularity only by Almond Water — the substitute for wanderers with nut allergies. Ingredient list: soybeans 100%, sugars 0%.",
			"Six flavours across five labels on glass bottles: Plain, Strawberry, Chocolate, Matcha, Banana — and Luck.",
			"The Luck flavour has no label and no cap logo, and tastes strongly of bananas. The colder it is, the more luck it takes on consumption; the hotter, the more luck it gives. Heat any yellow bottle to at least 71 °C before drinking.",
			"Author: SoyShamoy (page marked outdated) · CC BY-SA 3.0 · Source: https://backrooms-wiki.wikidot.com/object-28"]},
	"object-15": {"cat": "object", "title": "Object 15 — 火盐 | Firesalt",
		"body_zh": ["橙红色的细小晶体。掷出时炸出火团，烧伤并逼退实体。",
			"受潮就废了——别把它带进 Level 7 的水里。"],
		"body_en": ["Orange-red crystals. Thrown, they burst into flame, burning and repelling entities.",
			"Ruined by water — keep it out of Level 7."]},
	"object-16": {"cat": "object", "title": "Object 16 — 皇家口粮 | Royal Rations",
		"body_zh": ["9×6×3 厘米的石蜡状板块，无包装、无气味，摸上去微凉。极难找到，搜罗它的人从没断过。",
			"原文：any quantity of Royal Rations ingested completely satisfies a wanderer's nutritional needs——任意量入口即满足全部营养所需，一块分食可以吃几个月。",
			"舌尖一碰就涌上欣快感。味道让人停不下来，强成瘾——尝过一次的人惦记多年。",
			"持有它等于被悬赏。老规矩：要么高价出手，要么管住自己的手。"],
		"body_en": ["A slab of paraffin wax, exactly 9×6×3 cm — no wrapper, no odour, slightly cool to the touch. Exceedingly rare, and hunted without cease.",
			"Original: any quantity of Royal Rations ingested completely satisfies a wanderer's nutritional needs. Rationed out, one slab can last someone months.",
			"Euphoria follows the moment it touches your tongue. The taste is impossible to resist and strongly addictive — one taste haunts people for years.",
			"Known possession has been likened to having a bounty on your head. Tradition says: barter it away well, or keep your hands off it."]},
	"object-44": {"cat": "object", "title": "Object 44 — 腰果水 | Cashew Water",
		"body_zh": ["气味与杏仁水几乎一样，但效果相反：喝下去会吸引附近的实体。",
			"别喝。想引开实体的话，倒在地上或者用喷雾器喷。"],
		"body_en": ["Smells almost like Almond Water, opposite effect: drinking it attracts entities.",
			"Don't drink it. To bait entities, pour it on the ground or spray it."]},
	"object-48": {"cat": "object", "title": "Object 48 — 液态痛苦 | Liquid Pain",
		"body_zh": ["深红色液体。喝下去等于自杀。",
			"装进喷雾器或扔出去是强力的武器；也有人拿它交易——总有人需要。"],
		"body_en": ["Deep-red liquid. Drinking it is suicide.",
			"In a sprayer or a thrown bottle it's a weapon; there's always a buyer."]},
	"object-93": {"cat": "object", "title": "Object 93 — 便携式计算机 | Portable Computer",
		"body_zh": ["后室第一台便携式计算机（P.D.C.），1971 年由 Backrooms Remodelling Co. 制造。",
			"出厂没有任何预装程序：开机只有一张空桌面，所有东西都要联网自己下载——从公共数据库到回收站。最流行的资源包是 Backrooms OS（Object 94）。",
			"外壳是来历不明的超强金属；内存不足靠云补，连上 Wi-Fi 即有无限容量。电池不耐用，用完记得充。"],
		"body_en": ["The Backrooms' first portable digital computer (P.D.C.), built in 1971 by the Backrooms Remodelling Co.",
			"No program is built in by default: it boots to an empty desktop, and everything — from the General Public Database to the trash bin — must be downloaded manually. The most popular resource pack is Backrooms OS (Object 94).",
			"The casing is exceptionally durable metal of unknown origin; its limited RAM is offset by unlimited cloud storage over Wi-Fi. The battery drains fast — charge it after every use."]},
	"object-100": {"cat": "object", "title": "Object 100 — 超级杏仁水 | Super Almond Water",
		"body_zh": ["杏仁水的浓缩加强版，极其罕见。一瓶见底：生命、理智、体力全部回满，并短暂强化。",
			"别说你留着不喝——到 Level ! 你就知道了。"],
		"body_en": ["Concentrated Almond Water, exceedingly rare. One bottle: full restore plus a short buff.",
			"Don't hoard it — wait till Level ! and you'll understand."]},

	"group-meg": {"cat": "group", "title": "M.E.G. — 主要探险者集团",
		"body_zh": ["后室最大的探险与救援组织。基地遍布各层：Level 1 的阿尔法基地是总部。",
			"M.E.G. 的目标只有一个：找到出去的路。新手在阿尔法基地能得到水、床位和资料。"],
		"body_en": ["The largest exploration and rescue group. Bases everywhere; Level 1's Base Alpha is HQ.",
			"One goal: a way out. Newcomers get water, a bunk and the database at Base Alpha."]},
	"group-bntg": {"cat": "group", "title": "B.N.T.G. — 后室不结盟贸易集团",
		"body_zh": ["“以繁荣换和平”。经营贸易网络与货币：冲压币。",
			"Level 1 的商人之堡、Level 11 的新时报广场都用冲压币结算；路过的客人按老规矩可以以物易物。"],
		"body_en": ["Peace through Prosperity. They run the trade network and their coin: presses.",
			"Trader's Keep on Level 1 and New Times Square on Level 11 deal in presses; passing wanderers may still barter."]},
	"level-0-1": {"cat": "level", "title": "Level 0.1 — 天顶站 | Zenith Station",
		"difficulty": "0",
		"exits": [
			{"to": "L0", "via": "走回母层，两边可以自由来往"},
			{"to": "L1", "via": "随机切出，通常落到 Level 1"},
		],
		"entrances": [
			{"to": "L0", "via": "从 Level 0 走过去，但 Level 0 太大，很难碰上"},
		],
		"body_zh": ["Level 0.1 是嵌在 Level 0 内部的一座巨型建筑，整体是一个极厚的金属玻璃球壳，壳体宽度相当于数十个城市街区。", "壳内有大量明亮的房间：卧室、厨房、健身房，还有无土栽培温室。多数区域已经严重损坏，裸露的电线与破碎的电子设备随处可见。", "温度和光照随损坏程度剧烈变化：完好区接近室温，损坏区可能一片漆黑，也可能冷热到无法存活。", "出口：走回 Level 0；或随机切出，通常会落到 Level 1。"],
		"body_en": ["Level 0.1 is an enormous megastructure embedded inside Level 0: a metal-and-glass spherical shell dozens of city blocks thick.", "Inside are brightly lit bedrooms, kitchens, gyms and hydroponic greenhouses. Most of the structure is badly damaged, with exposed wiring and broken electronics.", "Temperature and lighting vary wildly with the damage: intact sections stay near room temperature, while damaged ones may be pitch black or lethally hot and cold.", "Exits: walk back into Level 0, or noclip out at random, usually into Level 1."]},

	"level-0-2": {"cat": "level", "title": "Level 0.2 — 翻新残局 | Remodeled Mess",
		"difficulty": "3",
		"exits": [
			{"to": "L0", "via": "找到门走回去"},
		],
		"entrances": [
			{"to": "L0", "via": "灯声安静、地毯变干、房间像在施工时，可能找到一扇门"},
		],
		"body_zh": [
			"Level 0 的「翻新版」：干燥的红地毯、重新刷过的白墙、稳定工作的 Wi-Fi 和插座。",
			"这是神秘组织 Backrooms Remodeling Co. 的改造工程。",
			"整洁只是表面——你碰过的地方会开始崩坏。",
			"偶尔还能遇到一间仍在正常运作的卫生间。难度 3。"],
		"body_en": [
			"A 'remodeled' version of Level 0: dry red carpet, freshly painted white walls, Wi-Fi and outlets that actually work.",
			"The work of a mysterious group known as the Backrooms Remodeling Co.",
			"The neatness is only skin deep — whatever you touch starts to come apart.",
			"Now and then you find a bathroom that still works. Difficulty 3."]},

	"level-6-1": {"cat": "level", "title": "Level 6.1 — 零食层 | The Snackrooms",
		"difficulty": "1",
		"exits": [
			{"to": "L6", "via": "一扇生锈的钢门，门后有尖叫，M.E.G. 把守"},
			{"to": "L11", "via": "周边的滑动玻璃门"},
			{"to": "L3", "via": "钻进任何一个通风口"},
			{"to": "", "via": "一面弯得不自然的墙通向蓝色频道"},
		],
		"entrances": [
			{"to": "L6", "via": "绊到一根电线，切穿地板"},
			{"to": "L11", "via": "走进任何一家餐厅"},
			{"to": "L4", "via": "在售货机上按任意键，切进机器里"},
		],
		"body_zh": [
			"Level 6 的子区：无限延伸的商场美食广场，迷宫般的小吃档口与餐厅。",
			"档口风格跨度极大，从现代小吃店到 1600 年代的酒馆都有。",
			"走廊是 1980 年代商场的装修，摆满藏青色的餐桌椅。",
			"从一家餐厅的后门走出去，可能直接进到另一家餐厅。难度 1。"],
		"body_en": [
			"A sub-section of Level 6: an infinite mall cafeteria, a labyrinth of snack bars and restaurants.",
			"The bars range wildly in age and style, from modern snack joints to taverns dated to the 1600s.",
			"The halls are pure 1980s mall, crowded with navy blue cafeteria tables and chairs.",
			"Walk out the back of one restaurant and you may walk straight into another. Difficulty 1."]},

	"level-52": {"cat": "level", "title": "Level 52 — 目的地已抵达 | DESTINATION REACHED",
		# 待核：原页没有生存难度框，条目写作 Plane #52。
		"difficulty": "—",
		"exits": [
			{"to": "", "via": "原路返回走不通：从里面看，Plane #52 的入口比外面看更小"},
		],
		"entrances": [
			{"to": "", "via": "从 Plane #445 入口外三米处的浅通道爬进去"},
		],
		"body_zh": [
			"几乎无人了解这个层级。",
			"2020 年 9 月 26 日，在 Plane #445 入口外三米处发现三具人类遗骸，腐烂阶段各不相同。",
			"三具都缺肢体或器官，切口粗糙，或者干脆是被撕断的。第三具已成骨架，靠一本笔记本才确认身份。",
			"笔记本属于补给与通讯社的信使 Dina A.，里面记着她在 Plane #52 的经历。"],
		"body_en": [
			"Almost nothing is known about this level.",
			"On 26/09/2020 three human remains were found three metres from the entrance in Plane #445, each at a different stage of decomposition.",
			"All were incomplete — limbs or organs cut off with crude tools, or torn away by force. The last was skeletonized; a notebook was the only way to identify her.",
			"The notebook belonged to Dina A., a courier of the Supplying and Communications Agency, and records her time in Plane #52."]},

	"level-232": {"cat": "level", "title": "Level 232 — 古董店 | The Antique Store",
		"difficulty": "Ψ",
		"exits": [
			{"to": "L5", "via": "在金库里跨过门槛，昏过去后醒在 Level 5 主厅"},
		],
		"entrances": [
			{"to": "L0", "via": "一扇带半透明玻璃的旧木门"},
			{"to": "L11", "via": "走进「Caspian's Antiques」古董店"},
			{"to": "", "via": "Level 31 员工专用门、Level 36「Ezra's Antiques」、Level 40 老式街机区、Level 153「Gael's Antiques」"},
		],
		"body_zh": [
			"迷宫般的无限古董店。过道很窄，有的只有几英尺，有的能延伸几英里。",
			"两侧是高货架，摆满花瓶、黑胶唱片、皮面书、维多利亚时代家具和油画——全都严重老化。",
			"待久了会觉得有人在看你，还会听到微弱的低语。",
			"难度 Ψ：不安全、不稳固、精神危害。", "这里的商品会唤起童年记忆；某些物件是「记忆陷阱」（Memory Snares）。触碰后会进入一段约 20 分钟到 1 小时的记忆，记忆会逐渐扭曲。"],
		"body_en": [
			"A labyrinthine antique store. The aisles are narrow — some a few feet long, others running for miles without warning.",
			"Tall shelving lines both sides: vases, vinyl records, leather-bound books, Victorian furniture, oil paintings — all heavily aged and neglected.",
			"Stay long enough and you feel watched, and hear faint whispering.",
			"Difficulty Ψ: unsafe, unsecure, mental hazard.", "Some objects are Memory Snares: touching one pulls you into a 20-to-60-minute childhood memory that slowly turns wrong."]},

	"level-421": {"cat": "level", "title": "Level 421 — 塑料马里亚纳 | Plastic Mariana",
		# 原页难度框写的是 unknown。
		"difficulty": "unknown",
		"exits": [
			{"to": "", "via": "据传切穿颜色单一的那片塑料球能到 Level 729，几乎做不到"},
		],
		"entrances": [
			{"to": "L0", "via": "球池"},
			{"to": "L3", "via": "球池"},
			{"to": "L283", "via": "游乐区的球池"},
		],
		"body_zh": [
			"一片塑料球的海洋。陷进去很容易，一旦开始下沉就再也停不下来。",
			"下沉时能听见静电噪声，越靠近越响，直到它是你唯一能听到的声音。",
			"纤毛状的肉会抓住你，把你拖向所谓的「塑料马里亚纳海沟」。",
			"挣脱要付出代价——先是一只脚踝，然后是一只手，然后是别的东西。",
			"入口：Level 0、Level 3 的球池，以及 Level 283 的游乐区。"],
		"body_en": [
			"An ocean of plastic balls. Sinking in is easy, and once you start you cannot stop.",
			"Static hisses as you go down, louder the closer it gets, until it is the only sound left.",
			"Ciliated flesh takes hold of you and drags you toward the so-called plastic Mariana's Trench.",
			"Breaking free costs you — first an ankle, then a palm, then something else.",
			"Entrances: ball pits on Level 0 and Level 3, and the play areas inside Level 283."]},

	"level-974": {"cat": "level", "title": "Level 974 — 凯蒂的家 | Kitty's House",
		"difficulty": "0",
		"exits": [
			{"to": "", "via": "把一件「可爱」的东西送给 Kitty，会立刻睡着，醒在某个安全层"},
		],
		"entrances": [
			{"to": "", "via": "身上带着「可爱」的东西切出时，有概率被送到这里"},
		],
		"body_zh": [
			"约 970 平方英尺（90 平方米）的房子，内部全是粉色主题。",
			"没有通向外面的实体门。窗户里显示的只是描绘室外景色的画。",
			"身上带着「可爱」物品的人，切出时有几率来到这里。",
			"难度 0：安全、稳固、没有有害实体。只有餐厅和卧室真正配了家具，主卧空着，只留一张粉白猫床；Kitty 高约 3.2 米。屋主叫 Kitty。"],
		"body_en": [
			"A house of roughly 970 square feet, pink themed throughout.",
			"There is no physical door leading outside. The windows show only artwork depicting what outdoors would look like.",
			"Wanderers carrying something 'cute' have a chance of ending up here when they no-clip.",
			"Difficulty 0: safe, secure, devoid of harmful entities. The owner is called Kitty."]},
	"entity-1": {"cat": "entity", "title": "Entity 1 — 人类 | Humans",
		"body_zh": [
			"智人。智能、几乎无毛、两足，是后室里分布最广、最有影响力的智慧生物之一。",
			"解决问题能力强、学东西快、高度社会化。你遇到的每一个流浪者都属于这一族。",
			"大多数只想活下去：有人组队，有人做买卖，有人替 M.E.G. 跑腿。别默认他们是安全的——绝望的人比实体更难预测。"],
		"body_en": [
			"Homo sapiens. Intelligent, nearly hairless, bipedal — among the most widespread and influential sapient lifeforms in the Backrooms.",
			"Strong problem-solvers, fast learners, highly social. Every wanderer you meet belongs to this species.",
			"Most just want to survive: some group up, some trade, some run errands for the M.E.G. Don't assume they're safe — desperate people are harder to predict than entities."]},

	"entity-11": {"cat": "entity", "title": "Entity 11 — 爆裂者 | Burster",
		"body_zh": [
			"只出现在 Level 3。外形隐约像人，四肢着地爬行，后腿结构更像犬类。",
			"背上长满胼胝，被激怒或捕猎时会爆开，喷出酸性液体——通常糊在脸上，导致视力受损。",
			"平时蜷缩成胎儿状一动不动，很容易被当成尸体。靠近它、或者只是从旁边跑过，都可能触发。",
			"极怕杏仁水：接触会造成严重灼伤，通常恢复不了。",
			"受伤后会结茧硬壳自保。用足够的力量打破茧，它就会死。"],
		"body_en": [
			"Found only on Level 3. Vaguely humanoid, crawling on all fours, with hind legs built more like a canine's.",
			"Its back is covered in calluses that burst when agitated or hunting, spraying acidic fluid — usually into the victim's face, impairing their vision.",
			"It normally lies curled in a fetal position, easily mistaken for a corpse. Approaching it — or merely running past — can set it off.",
			"Extremely vulnerable to Almond Water: contact causes severe burns it rarely recovers from.",
			"When hurt, it cocoons itself. Break the cocoon with enough force and it dies."]},

	"entity-24": {"cat": "entity", "title": "Entity 24 — 死亡鼠 | Death Rat",
		"body_zh": [
			"分布在各层，每个层级的种群都不一样——Level 2 的死亡鼠是无毛的，为了适应那里的高温。",
			"它们原本是普通老鼠，在各自的环境里慢慢变了样子。大多数死亡鼠是无害的。",
			"会触发「尖叫事件」：你听见尖叫，但那不是人的声音，是鼠群在追别的实体。尖叫期间灯会闪，直到追逐结束或猎物死掉。"],
		"body_en": [
			"Present on most levels, with a distinct population on each — the Death Rats of Level 2 are hairless, adapted to the heat.",
			"They began as ordinary rats and slowly reshaped themselves to fit each environment. Most are harmless.",
			"They trigger the Screaming Event: you hear screaming, but it isn't human — it's rats chasing another entity. Lights flicker for the duration, until the chase ends or the prey dies."]},

	"entity-35": {"cat": "entity", "title": "Entity 35 — 光导 | Light Guide",
		"body_zh": [
			"无限小的发光点，聚成光球，像一颗奇点。非常罕见。",
			"它会把你引向补给，也帮你避开危险的东西。能自由改变方向，能穿墙。",
			"完全无害，从未记录过敌意。有初级交流能力——会像跳舞一样移动，会变色。跟着它走。"],
		"body_en": [
			"Infinitely small points of light gathered into an orb, like a singularity. Very rare.",
			"It leads wanderers toward supplies and helps them avoid danger. It moves freely, changes direction at will, and phases through walls.",
			"Entirely docile; no hostility has ever been recorded. It has rudimentary communication — moving in a dance-like way and changing colour. Follow it."]},

	"entity-46": {"cat": "entity", "title": "Entity 46 — 幸运纸鹤 | Lucky Crane",
		"body_zh": [
			"高级折纸做的纸鹤，一英寸到五英寸不等，颜色花纹各异。以前被归类为 Object 33。",
			"被动的、不伤人，允许你把它捡起来把玩，基本不动。",
			"唯一会变敌对的情况：在群落里受到威胁时，整群会一起扑上来。"],
		"body_en": [
			"Paper cranes folded from high-quality origami paper, one to five inches across, in varied patterns and colours. Formerly classified as Object 33.",
			"Passive and non-hostile; they let wanderers pick them up and handle them, and are generally stationary.",
			"The only time they turn hostile: when a colony is threatened, the whole swarm strikes at once."]},
	"entity-63": {"cat": "entity", "title": "Entity 63 — 残缺者 | The Mangled",
		"body_zh": [
			"传闻出现在新近接入的郊区层级。蜘蛛状的生物，大小接近一栋房子，周身裹着浓密的烟幕，从远处看不见它。",
			"它出现之前，周围的温度会先降下来。这是唯一可靠的预警。",
			"关于体型的报告差别极大——有人说是单一实体，有人说是整整一个物种。M.E.G. 至今没能验证任何一种说法。",
			"档案里几乎找不到实据，流传的都是传闻。相信它的人越来越多了。"],
		"body_en": [
			"Rumoured to inhabit the newly accessed suburban level. A spider-like creature roughly the size of a house, wrapped in a thick smokescreen that hides it from a distance.",
			"Before it appears, the temperature around you drops. That is the only reliable warning.",
			"Reports of its size vary wildly — a single entity, or an entire species. The M.E.G. has never been able to verify either claim.",
			"Hard evidence stays thin; the rumour keeps growing. More people believe in it every year."]},
}

func get_page(id: String) -> Dictionary:
	return PAGES.get(id, {})

## 全部页面 id，按 PAGE_ORDER 的顺序。
func all_ids() -> Array:
	return PAGE_ORDER.duplicate()

func pages_in(cat: String) -> Array:
	var out := []
	for id in PAGE_ORDER:
		if PAGES[id]["cat"] == cat:
			out.append(id)
	return out

func title_of(id: String) -> String:
	return str(PAGES.get(id, {}).get("title", id))

## 生存难度。原页没有难度框、或框里只剩占位符的，记 "?"，
## 待核原因写在对应页面上方的注释里。
func difficulty_of(id: String) -> String:
	return str(PAGES.get(id, {}).get("difficulty", "?"))

## 出口：Array，每项 {to: 层级 id, via: 怎么走}。
func exits_of(id: String) -> Array:
	var arr = PAGES.get(id, {}).get("exits", [])
	if arr is Array:
		return arr
	return []

## 入口：结构同 exits_of。
func entrances_of(id: String) -> Array:
	var arr = PAGES.get(id, {}).get("entrances", [])
	if arr is Array:
		return arr
	return []

func body_of(id: String) -> Array:
	return PAGES.get(id, {}).get("body_zh" if L.current == "zh" else "body_en", [])

func url_of(id: String) -> String:
	return BASE_URL + id

func search(q: String) -> Array:
	q = q.to_lower()
	var out := []
	for id in PAGE_ORDER:
		var p: Dictionary = PAGES[id]
		if q == "" or p["title"].to_lower().contains(q):
			out.append(id)
			continue
		for line in body_of(id):
			if line.to_lower().contains(q):
				out.append(id)
				break
	return out
