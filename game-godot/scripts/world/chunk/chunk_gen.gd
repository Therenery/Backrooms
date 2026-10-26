extends RefCounted
## 分块生成器入口。必须是 (seed, cx, cz) 的纯函数。
##
## 层定义用 "chunk_gen" 选择类型，按命名约定去找脚本：
##   "indoor"  -> res://scripts/world/chunk/gen/chunk_indoor.gd
##   "rooms"   -> res://scripts/world/chunk/gen/chunk_rooms.gd
##   "outdoor" -> res://scripts/world/chunk/gen/chunk_outdoor.gd
##
## 新增一类生成器只需要往 gen/ 里丢一个 chunk_<名字>.gd，本文件不用改。
## 约定：每个生成器必须实现
##   static func build(def: Dictionary, seed: int, cx: int, cz: int) -> ChunkData
##   static func warmup_ids(def: Dictionary) -> Array
## 找不到对应脚本时退回 indoor，保证任何层都不会因为写错字段而变空。

const GEN_DIR := "res://scripts/world/chunk/gen/"
const DEFAULT_KIND := "indoor"

static func _gen_script(kind: String) -> Script:
	var path := GEN_DIR + "chunk_" + kind + ".gd"
	if ResourceLoader.exists(path):
		return load(path)
	return load(GEN_DIR + "chunk_" + DEFAULT_KIND + ".gd")

static func build(def: Dictionary, seed: int, cx: int, cz: int):
	var s := _gen_script(str(def.get("chunk_gen", DEFAULT_KIND)))
	return s.build(def, seed, cx, cz)

static func warmup_ids(def: Dictionary) -> Array:
	var s := _gen_script(str(def.get("chunk_gen", DEFAULT_KIND)))
	return s.warmup_ids(def)
