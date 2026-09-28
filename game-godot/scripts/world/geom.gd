extends RefCounted
## 几何构建工具：程序化噪点贴图 + 大批面合并网格（地板/墙/天花各一个 MeshInstance3D），
## 墙与地板分别生成 trimesh 碰撞。所有函数静态化。

class_name Geom

const LAYER_WORLD := 1
const LAYER_PICKUP := 16
const LAYER_INTERACT := 8
const LAYER_ENTITY := 4
const LAYER_PLAYER := 2

static var _tex_cache := {}
static var _mat_cache := {}

## 程序化贴图：pattern 支持 noise / brick / tile / stripes / carpet / checker
static func make_texture(key: String, base: Color, pattern := "noise", seed := 1, px := 128) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := Image.create(px, px, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 6.0 / float(px) * 8.0
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	for y in range(px):
		for x in range(px):
			var v := 1.0
			match pattern:
				"noise":
					v = 0.88 + 0.24 * (noise.get_noise_2d(x, y) * 0.5 + 0.5)
				"carpet":
					v = 0.80 + 0.30 * (noise.get_noise_2d(x * 2, y * 2) * 0.5 + 0.5)
					v *= 0.94 + 0.06 * sin(float(x) * 0.8)
				"stripes":
					v = 0.92 + 0.10 * sin(float(x) * 3.14159 / 8.0)
					v *= 0.92 + 0.15 * (noise.get_noise_2d(x, y) * 0.5 + 0.5)
				"tile":
					var gx := 1.0 if (x % 32) > 1 and (y % 32) > 1 else 0.72
					v = gx * (0.90 + 0.18 * (noise.get_noise_2d(x, y) * 0.5 + 0.5))
				"brick":
					var row := int(y / 16)
					var off := (row % 2) * 16
					var xx := (x + off) % 32
					var gx2 := 1.0 if xx > 1 and (y % 16) > 1 else 0.70
					v = gx2 * (0.82 + 0.28 * (noise.get_noise_2d(x, y) * 0.5 + 0.5))
				"checker":
					var c := ((int(x / 16) + int(y / 16)) % 2)
					v = (0.9 if c == 0 else 0.7) + 0.1 * (noise.get_noise_2d(x, y) * 0.5 + 0.5)
			var c2 := base * v
			c2.a = 1.0
			img.set_pixel(x, y, c2)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex

static func make_material(key: String, base: Color, pattern := "noise", seed := 1,
		rough := 0.95, uv := 2.0, emissive := Color(0, 0, 0, 0)) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = make_texture(key + ":tex", base, pattern, seed)
	m.albedo_color = Color(1, 1, 1)
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.vertex_color_use_as_albedo = true
	m.uv1_scale = Vector3(uv, uv, uv)
	if emissive.a > 0.0:
		m.emission_enabled = true
		m.emission = Color(emissive.r, emissive.g, emissive.b)
		m.emission_energy_multiplier = emissive.a
	_mat_cache[key] = m
	return m

static func plain_material(key: String, col: Color, rough := 0.9, emissive_e := 0.0) -> StandardMaterial3D:
	var k := "plain:" + key
	if _mat_cache.has(k):
		return _mat_cache[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.vertex_color_use_as_albedo = true
	if emissive_e > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emissive_e
	_mat_cache[k] = m
	return m

## ---- 面 builder ----
class Builder:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var mat: Material
	var uv_scale := 0.5
	var vert_hash := 0.15   # 顶点色暗斑
	var cols := PackedColorArray()
	var use_col := false
	var base_col := Color(1, 1, 1)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		# abcd 逆时针（从法线侧看）
		var tris := [a, b, c, a, c, d]
		for v in tris:
			verts.append(v)
			norms.append(n)
			if use_col:
				cols.append(base_col * (1.0 - vert_hash * randf()))
			uvs.append(Vector2(v.x + v.z, v.y) * uv_scale)
	func triangle(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		for v in [a, b, c]:
			verts.append(v)
			norms.append(n)
			if use_col:
				cols.append(base_col * (1.0 - vert_hash * randf()))
			uvs.append(Vector2(v.x + v.z, v.y) * uv_scale)

	func box(minb: Vector3, maxb: Vector3, faces := 63) -> void:
		var x0 := minb.x; var y0 := minb.y; var z0 := minb.z
		var x1 := maxb.x; var y1 := maxb.y; var z1 := maxb.z
		if faces & 1:  # +X
			quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(1, 0, 0))
		if faces & 2:  # -X
			quad(Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(-1, 0, 0))
		if faces & 4:  # +Y
			quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 1, 0))
		if faces & 8:  # -Y
			quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(0, -1, 0))
		if faces & 16:  # +Z
			quad(Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(0, 0, 1))
		if faces & 32:  # -Z
			quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 0, -1))

	func is_empty() -> bool:
		return verts.is_empty()

	func build(node_mat: Material) -> MeshInstance3D:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if use_col:
			st.set_color(Color.WHITE)
		for i in range(verts.size()):
			st.set_normal(norms[i])
			if use_col:
				st.set_color(cols[i])
			st.set_uv(uvs[i])
			st.add_vertex(verts[i])
		if node_mat:
			st.set_material(node_mat)
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		return mi

static func add_collision(mi: MeshInstance3D, layer := LAYER_WORLD) -> StaticBody3D:
	var shape := mi.mesh.create_trimesh_shape()
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body

static func box_body(size: Vector3, layer := LAYER_WORLD) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	body.add_child(cs)
	return body
