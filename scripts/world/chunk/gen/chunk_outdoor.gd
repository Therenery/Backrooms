extends RefCounted
## 室外分块生成器接口。
##
## 这一轮不接入任何层级，只保证接口和室内生成器一致：
##   build(def, seed, cx, cz) -> ChunkData
## 目前实现是最简的平地：全部格点开放、没有墙、没有边界门洞。
## 后续室外层（L9/L11/L93 等）接进来时，在这里补地形高度、道路、建筑与
## 边界接缝即可；chunk_streamer 和探针不需要改。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 3.1))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(1)
	d.walls_h.fill(0)
	d.walls_v.fill(0)
	d.spawn_cell = Vector2i(4, 4)
	return d
