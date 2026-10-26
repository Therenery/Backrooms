extends Node
## 合成配方。靠近/放置合成台用 3x3 台配方；随身 2x2 用小配方。
## shapeless: 材料列表（任意摆放）；有 table: true 必须合成台。

const RECIPES := [
	# —— 杏仁水炸弹：Wiki 的战术用法 = 迸溅杏仁水（驱散大多数、杀伤部分实体）——
	{"out": "almond_bomb", "n": 2, "shapeless": ["almond", "blasting_cap"], "table": true,
		"group": "bomb"},
	{"out": "almond_bomb", "n": 1, "shapeless": ["almond", "gunpowder"], "table": true,
		"group": "bomb"},
	{"out": "almond_bomb", "n": 3, "shapeless": ["almond", "dynamite"], "table": true,
		"group": "bomb"},
	# 燃烧瓶：酒精 + 布料（Minecraft 式形状摆法）
	{"out": "molotov", "n": 1, "shapeless": ["alcohol", "cloth"], "table": false},
	{"out": "bandage", "n": 2, "shapeless": ["cloth", "cloth"], "table": false},
	{"out": "bandage", "n": 4, "shapeless": ["cloth", "cloth", "alcohol"], "table": false},
	# 驱笑剂：配方出自 M.E.G. 手册（杏仁水压底 + 火盐 + 塑件做喷头）
	{"out": "smiler_spray", "n": 1, "shapeless": ["almond", "firesalt", "plastic"], "table": true},
	# 合成台套件：塑件 + 电子件凑合一台折叠工作台
	{"out": "crafting_kit", "n": 1, "shapeless": ["plastic", "plastic", "plastic", "electronics"], "table": false},
	# 木料 + 钉子也能钉一张：L0 的纸箱、木箱里正缺这种材料出口
	{"out": "crafting_kit", "n": 1, "shapeless": ["wood", "wood", "nails", "nails"], "table": false},
	# BackOS 要装进一台能开机的机器：旧笔记本 + 系统盘 = Object 93
	{"out": "obj93", "n": 1, "shapeless": ["laptop", "backos"], "table": true},
	# 火盐提纯：2 火药 + 酒精（瞎捣鼓出的粗火盐）
	{"out": "firesalt", "n": 3, "shapeless": ["gunpowder", "gunpowder", "alcohol"], "table": true},
	# 雷管组合：电子件 + 火药
	{"out": "blasting_cap", "n": 2, "shapeless": ["gunpowder", "electronics"], "table": true},
	# 炸药捆：3 火药 + 布料
	{"out": "dynamite", "n": 1, "shapeless": ["gunpowder", "gunpowder", "gunpowder", "cloth"], "table": true},
	# 冲击币反查？不行，冲压币是 B.N.T.G. 造的，不能合成。
	# 荧光棒：塑件 + 电子件（后室的土电工学）
	{"out": "glowstick", "n": 4, "shapeless": ["plastic", "electronics"], "table": false},
]

# 注册一个"燃烧瓶"——物品库里没有就补一个轻量定义
var extra_items := {
	"molotov": {
		"name_zh": "燃烧瓶", "name_en": "Molotov", "num": "",
		"kind": "throw", "shape": "bottle", "color": Color(0.9, 0.6, 0.2), "stack": 8,
		"desc_zh": "塞了布条的酒精瓶。扔出去前得先点着——需要口袋里有打火机。",
		"desc_en": "Alcohol bottle with a rag. Needs a lighter in your pocket to ignite.",
		"throw": {"entity_damage": 35, "splash": 2.5, "burn": 10.0, "needs_lighter": true},
	},
}

func _ready() -> void:
	for id in extra_items.keys():
		if not Items.ITEMS.has(id):
			Items.ITEMS[id] = extra_items[id]

func match_recipe(grid_ids: Array, in_table: bool) -> Dictionary:
	# grid_ids: 物品 id 列表（不含null）。无序匹配。
	var have := {}
	for id in grid_ids:
		have[id] = have.get(id, 0) + 1
	# 合成格里的非空材料总数必须与配方输入数一致：只够配方的子集时，
	# 多出来的材料会被 UI 统一扣掉一整个格子，等于被吞。总数相等时
	# 逐项 >= 已能保证两边多重集完全相同。
	var total := grid_ids.size()
	for r in RECIPES:
		if r.get("table", false) and not in_table:
			continue
		var need := {}
		var need_total := 0
		for id in r["shapeless"]:
			need[id] = need.get(id, 0) + 1
			need_total += 1
		if total != need_total:
			continue
		var ok := true
		for id in need.keys():
			if have.get(id, 0) < need[id]:
				ok = false
				break
		if ok:
			return r
	return {}

func craftable_now(have_counts: Dictionary, in_table: bool) -> Array:
	var out := []
	for r in RECIPES:
		if r.get("table", false) and not in_table:
			continue
		var need := {}
		for id in r["shapeless"]:
			need[id] = need.get(id, 0) + 1
		var ok := true
		for id in need.keys():
			if have_counts.get(id, 0) < need[id]:
				ok = false
				break
		if ok:
			out.append(r)
	return out

func all() -> Array:
	return RECIPES
