extends RefCounted
## 给人形模型"穿上衣服"：按几何位置把网格切成鞋 / 裤 / 上衣 / 头发 / 皮肤，
## 每一段单独一个表面、一种颜色。
##
## 为什么不用现成素材：能免费拿到的人形要么是裸体低模（摆进关卡像假人模特），
## 要么是卡通大头比例（放进恐怖场景像走错片场）。蒙皮、骨骼、动画这套骨架
## 现成的模型已经有了，缺的只是"衣服"这一层，按高度重新分面就够了。
##
## 蒙皮权重原样带过去，骨骼动画照旧生效。

class_name CharacterLook

## 默认配色：偏冷的中性色，后室里那种洗旧的工装感。
const CLOTH := {
	"shoe": Color(0.14, 0.13, 0.12),
	"pants": Color(0.21, 0.23, 0.27),
	"shirt": Color(0.55, 0.54, 0.49),
	"skin": Color(0.72, 0.60, 0.50),
	"hair": Color(0.13, 0.11, 0.10),
}

## 分带高度（占全身高度的比例，从脚底往上）。
## 鞋子 0~8%，裤子到 50%，上衣到 84%（盖住肩膀），再往上是脖子和头。
const SHOE_TOP := 0.08
const PANTS_TOP := 0.50
const SHIRT_TOP := 0.84
## 头发：头顶这一段算头发，往下是脸。
const HAIR_TOP := 0.92
## 横向超过这个比例就算"伸在外面的肢体"（手臂、手），一律算皮肤：
## 袖口以下露出的手臂不该被染成上衣色。
const ARM_OUT := 0.45

## 把 mi 的网格换成按部位上色的版本。colors 里缺的键用 CLOTH 的默认值。
static func dress(mi: MeshInstance3D, colors := {}) -> void:
	var mesh := mi.mesh
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var pal := CLOTH.duplicate()
	for k in colors.keys():
		pal[k] = colors[k]
	var box := mesh.get_aabb()
	var size := box.size
	# 判断哪根轴是"身高"。不能取最长的那根：人形在 T-pose 下臂展和身高差不多，
	# 取最长会把 X（左右）当成身高，结果人是按左半边右半边染色的。
	# glTF 是 Y 朝上，Blender 导出是 Z 朝上，X 永远不是身高。
	var up := 2
	if size.y > size.z * 1.2:
		up = 1
	# 横向用剩下两根里较宽的那根（T-pose 下是左右方向）
	var side := 0
	for a in 3:
		if a != up and size[a] > size[side]:
			side = a
	var h := maxf(size[up], 0.000001)
	var half_w := maxf(size[side], 0.000001) * 0.5

	# 四个桶：0 鞋 1 裤 2 上衣 3 皮肤/头发
	var buckets := [[], [], [], []]
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		var tri_count: int = (idx.size() if idx != null else vs.size()) / 3
		for t in tri_count:
			var a0: int = idx[t * 3] if idx != null else t * 3
			var a1: int = idx[t * 3 + 1] if idx != null else t * 3 + 1
			var a2: int = idx[t * 3 + 2] if idx != null else t * 3 + 2
			var c := (vs[a0] + vs[a1] + vs[a2]) / 3.0
			var ty := (c[up] - box.position[up]) / h
			var lat := absf(c[side] - (box.position[side] + size[side] * 0.5))
			var b := 0
			if lat > half_w * ARM_OUT:
				b = 3          # 伸在外面的手臂和手：皮肤
			elif ty < SHOE_TOP:
				b = 0
			elif ty < PANTS_TOP:
				b = 1
			elif ty < SHIRT_TOP:
				b = 2
			else:
				b = 3
			buckets[b].append([s, a0, a1, a2])

	# 重新组装：每个桶一个表面，顶点按需复制
	var out := ArrayMesh.new()
	var keys := ["shoe", "pants", "shirt", "skin"]
	for b in 4:
		var tris: Array = buckets[b]
		if tris.is_empty():
			continue
		var src_cache := {}
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var tan := PackedFloat32Array()
		var uvs := PackedVector2Array()
		var cols := PackedColorArray()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		var indices := PackedInt32Array()
		var has_n := false
		var has_t := false
		var has_uv := false
		var has_b := false
		var has_w := false
		for tri in tris:
			var s: int = tri[0]
			if not src_cache.has(s):
				src_cache[s] = mesh.surface_get_arrays(s)
			var arr2: Array = src_cache[s]
			var sv: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
			if not has_n and arr2[Mesh.ARRAY_NORMAL] != null:
				has_n = true
			if not has_t and arr2[Mesh.ARRAY_TANGENT] != null:
				has_t = true
			if not has_uv and arr2[Mesh.ARRAY_TEX_UV] != null:
				has_uv = true
			if not has_b and arr2[Mesh.ARRAY_BONES] != null:
				has_b = true
			if not has_w and arr2[Mesh.ARRAY_WEIGHTS] != null:
				has_w = true
			for k in 3:
				var vi: int = tri[k + 1]
				indices.append(verts.size())
				verts.append(sv[vi])
				if arr2[Mesh.ARRAY_NORMAL] != null:
					norms.append((arr2[Mesh.ARRAY_NORMAL] as PackedVector3Array)[vi])
				if arr2[Mesh.ARRAY_TANGENT] != null:
					var st: PackedFloat32Array = arr2[Mesh.ARRAY_TANGENT]
					tan.append_array([st[vi * 4], st[vi * 4 + 1], st[vi * 4 + 2], st[vi * 4 + 3]])
				if arr2[Mesh.ARRAY_TEX_UV] != null:
					uvs.append((arr2[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[vi])
				if arr2[Mesh.ARRAY_BONES] != null:
					var sb: PackedInt32Array = arr2[Mesh.ARRAY_BONES]
					# 每顶点固定 4 根骨骼
					bones.append_array([sb[vi * 4], sb[vi * 4 + 1], sb[vi * 4 + 2], sb[vi * 4 + 3]])
				if arr2[Mesh.ARRAY_WEIGHTS] != null:
					var sw: PackedFloat32Array = arr2[Mesh.ARRAY_WEIGHTS]
					weights.append_array([sw[vi * 4], sw[vi * 4 + 1], sw[vi * 4 + 2], sw[vi * 4 + 3]])
		# 头发：头顶那一圈从皮肤里再挑出来，换成深色
		if b == 3:
			var hair_idx := PackedInt32Array()
			var skin_idx := PackedInt32Array()
			for t2 in indices.size() / 3:
				var i0 := indices[t2 * 3]
				var i1 := indices[t2 * 3 + 1]
				var i2 := indices[t2 * 3 + 2]
				var cy := (verts[i0][up] + verts[i1][up] + verts[i2][up]) / 3.0
				var ty2 := (cy - box.position[up]) / h
				if ty2 > HAIR_TOP:
					hair_idx.append_array([i0, i1, i2])
				else:
					skin_idx.append_array([i0, i1, i2])
			if hair_idx.size() > 0:
				var hair := _make_surface(verts, norms, tan, uvs, bones, weights, hair_idx,
					has_n, has_t, has_uv, has_b, has_w)
				if not hair.is_empty():
					out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, hair)
					out.surface_set_material(out.get_surface_count() - 1, _mat(pal["hair"]))
			if skin_idx.size() > 0:
				var skin := _make_surface(verts, norms, tan, uvs, bones, weights, skin_idx,
					has_n, has_t, has_uv, has_b, has_w)
				if not skin.is_empty():
					out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, skin)
					out.surface_set_material(out.get_surface_count() - 1, _mat(pal["skin"]))
			continue
		var arr3 := _make_surface(verts, norms, tan, uvs, bones, weights, indices,
			has_n, has_t, has_uv, has_b, has_w)
		if arr3.is_empty():
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr3)
		out.surface_set_material(out.get_surface_count() - 1, _mat(pal[keys[b]]))
	if out.get_surface_count() == 0:
		return
	mi.mesh = out

static func _make_surface(verts, norms, tan, uvs, bones, weights, indices,
		has_n: bool, has_t: bool, has_uv: bool, has_b: bool, has_w: bool) -> Array:
	if indices.is_empty():
		return []
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_INDEX] = indices
	if has_n:
		a[Mesh.ARRAY_NORMAL] = norms
	if has_t:
		a[Mesh.ARRAY_TANGENT] = tan
	if has_uv:
		a[Mesh.ARRAY_TEX_UV] = uvs
	if has_b:
		a[Mesh.ARRAY_BONES] = bones
	if has_w:
		a[Mesh.ARRAY_WEIGHTS] = weights
	return a

static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.92
	return m
