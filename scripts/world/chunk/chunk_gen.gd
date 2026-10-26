extends RefCounted
## 分块生成器入口。必须是 (seed, cx, cz) 的纯函数。
##
## 层定义用 "chunk_gen" 选择类型：
##   indoor  —— 室内迷宫（L0 使用）
##   outdoor —— 室外地形（本轮只留接口）
## 找不到时退回 indoor，保证 L0 不会因为漏写字段而变空。

const Indoor := preload("res://scripts/world/chunk/gen/chunk_indoor.gd")
const Outdoor := preload("res://scripts/world/chunk/gen/chunk_outdoor.gd")

static func build(def: Dictionary, seed: int, cx: int, cz: int):
	var kind := str(def.get("chunk_gen", "indoor"))
	if kind == "outdoor":
		return Outdoor.build(def, seed, cx, cz)
	return Indoor.build(def, seed, cx, cz)

## 该层会用到、值得提前预热的所有模型 id。
static func warmup_ids(def: Dictionary) -> Array:
	var kind := str(def.get("chunk_gen", "indoor"))
	if kind == "outdoor":
		return []
	return Indoor.warmup_ids(def)
