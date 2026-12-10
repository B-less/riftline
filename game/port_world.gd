class_name PortWorld
extends Node3D
const Prof := preload("res://game/util/prof.gd")
## Phase 2: the realistic port environment.
## Builds lighting, sky, materials, the playable map (same collision layout as the
## Phase 1 greybox), props, backdrop, sea and graphics presets, all from code.

const SURFACE_SHADER := preload("res://game/surface.gdshader")
const SURFACE_LITE := preload("res://game/surface_lite.gdshader")

## Every surface material ever made (map, props, viewmodels). On Low they all
## switch to the lite shader (no PBR lighting, two texture reads).
static var _surface_mats: Array[ShaderMaterial] = []
static var lite := false


static func is_surface(mat: Material) -> bool:
	return mat is ShaderMaterial and ((mat as ShaderMaterial).shader == SURFACE_SHADER or (mat as ShaderMaterial).shader == SURFACE_LITE)


static func _register(m: ShaderMaterial) -> void:
	_surface_mats.append(m)
	m.shader = SURFACE_LITE if lite else SURFACE_SHADER


## Switch every surface material between the full and the lite shader.
static func set_lite(on: bool) -> void:
	lite = on
	var sh := SURFACE_LITE if on else SURFACE_SHADER
	for m in _surface_mats:
		if is_instance_valid(m) and m.shader != sh:
			m.shader = sh
const WATER_SHADER := preload("res://game/water.gdshader")
const FENCE_SHADER := preload("res://game/fence.gdshader")
const SETTINGS_PATH := "user://graphics.cfg"
const RenderBake := preload("res://game/render/render_bake.gd")
const SoldierLOD := preload("res://game/actors/soldier.gd")

enum Quality { LOW, MEDIUM, HIGH }
const QUALITY_NAMES := ["Low", "Medium", "High"]

signal quality_changed(q: int)
signal quality_fallback(back_to: String)

var quality: int = Quality.MEDIUM
var player: Node3D

var env: Environment
var sun: DirectionalLight3D
var probe: ReflectionProbe
var dust: GPUParticles3D

var _tex_fine: NoiseTexture2D
var _tex_macro: NoiseTexture2D
var _tex_normal: NoiseTexture2D
var _mats: Dictionary = {}
var mats: Dictionary:
	get:
		return _mats

# Small repeated details are batched into MultiMeshes to keep draw calls low.
var _castings: Array[Transform3D] = []
var _bars: Array[Transform3D] = []
var _posts: Array[Transform3D] = []
# Static boxes merged per material (cuts hundreds of draw calls on phones).
var _batching: bool = false
var _batches: Dictionary = {}   # material -> Array of [Transform3D, size]

# Auto quality detection (first launch only)
var _auto_detect: bool = false
var _auto_stage: int = 0
var _auto_timer: float = 0.0
var _auto_frames: int = 0

const CONTAINER_SIZE := Vector3(2.44, 2.59, 6.06)
const CONTAINER_COLORS := [
	Color(0.50, 0.17, 0.12), Color(0.16, 0.30, 0.48), Color(0.20, 0.36, 0.26),
	Color(0.55, 0.55, 0.53), Color(0.72, 0.36, 0.12), Color(0.80, 0.79, 0.74),
	Color(0.36, 0.13, 0.20), Color(0.12, 0.42, 0.52),
]


func _ready() -> void:
	_make_noise_textures()
	_make_materials()
	_build_environment()
	_batching = true
	_build_ground_and_bounds()
	_build_play_area()
	_build_perimeter()
	_build_props()
	_build_cranes()
	_batching = false
	_flush_batches()
	_build_backdrop()
	_build_sea()
	_build_effects()
	_flush_details()
	_load_quality()
	_bake_navigation()
	var bake := RenderBake.new()
	bake.name = "RenderBake"
	bake.world = self
	add_child(bake)


func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("world", Time.get_ticks_usec() - _pt)


var _tick_t := 2.0

func _process_body(delta: float) -> void:
	_update_quality_guard(delta)
	_update_dynamic_res(delta)
	_update_physics_rate(delta)
	if dust != null and player != null:
		dust.global_position = player.global_position + Vector3(0.0, 1.4, 0.0)
	if _auto_detect:
		_run_auto_detect(delta)


# ==============================================================================
# TEXTURES & MATERIALS
# ==============================================================================

func _noise_tex(seed_val: int, freq: float, octaves: int, as_normal: bool, bump: float = 8.0) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = seed_val
	noise.frequency = freq
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.as_normal_map = as_normal
	tex.bump_strength = bump
	tex.noise = noise
	return tex


func _make_noise_textures() -> void:
	_tex_fine = _noise_tex(11, 0.022, 5, false)
	_tex_macro = _noise_tex(73, 0.006, 3, false)
	_tex_normal = _noise_tex(29, 0.03, 4, true, 6.0)


func _surface(type: int, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	_register(m)
	m.set_shader_parameter("surface_type", type)
	m.set_shader_parameter("noise_fine", _tex_fine)
	m.set_shader_parameter("noise_macro", _tex_macro)
	m.set_shader_parameter("noise_normal", _tex_normal)
	for key: String in params.keys():
		m.set_shader_parameter(key, params[key])
	return m


## Material for viewmodel parts (object-space detail, no grime).
func make_weapon_material(type: int, params: Dictionary) -> ShaderMaterial:
	var p := params.duplicate()
	p["local_space"] = true
	if not p.has("edge_width"):
		p["edge_width"] = 0.0035
	if not p.has("dirt_amount"):
		p["dirt_amount"] = 0.0
	return _surface(type, p)


func _container_mat(c: Color) -> ShaderMaterial:
	return _surface(3, {
		"base_color": c, "base_color_b": c.darkened(0.12),
		"metallic_base": 0.3, "roughness_base": 0.55, "bump_strength": 0.35,
		"rust_amount": 0.32, "edge_wear": 0.7, "wear_color": Color(0.30, 0.22, 0.17),
		"wear_metallic": 0.4, "dirt_amount": 0.45, "tex_scale": 0.5,
	})


func _make_materials() -> void:
	_mats["asphalt"] = _surface(1, {
		"base_color": Color(0.31, 0.31, 0.32), "base_color_b": Color(0.25, 0.25, 0.26),
		"roughness_base": 0.92, "bump_strength": 0.28, "puddle_amount": 0.2,
		"paint_lines": 1.0, "dirt_amount": 0.0, "tex_scale": 0.45,
	})
	_mats["concrete"] = _surface(0, {
		"base_color": Color(0.60, 0.59, 0.56), "base_color_b": Color(0.50, 0.49, 0.46),
		"roughness_base": 0.88, "bump_strength": 0.7, "dirt_amount": 0.45,
		"edge_wear": 0.5, "wear_color": Color(0.70, 0.69, 0.66),
	})
	_mats["quay"] = _surface(0, {
		"base_color": Color(0.55, 0.54, 0.51), "base_color_b": Color(0.46, 0.45, 0.42),
		"roughness_base": 0.86, "bump_strength": 0.6, "dirt_amount": 0.3,
		"slab_size": 4.0, "puddle_amount": 0.14,
	})
	_mats["concrete_yellow"] = _surface(0, {
		"base_color": Color(0.80, 0.60, 0.12), "base_color_b": Color(0.70, 0.52, 0.10),
		"roughness_base": 0.7, "bump_strength": 0.55, "dirt_amount": 0.5,
		"edge_wear": 1.0, "wear_color": Color(0.55, 0.54, 0.51),
	})
	_mats["steel_yellow"] = _surface(2, {
		"base_color": Color(0.82, 0.58, 0.10), "base_color_b": Color(0.74, 0.50, 0.08),
		"metallic_base": 0.35, "roughness_base": 0.5, "bump_strength": 0.3,
		"rust_amount": 0.22, "edge_wear": 0.6, "wear_color": Color(0.35, 0.33, 0.31),
		"wear_metallic": 0.9, "dirt_amount": 0.35,
	})
	_mats["steel_red"] = _surface(2, {
		"base_color": Color(0.56, 0.12, 0.08), "base_color_b": Color(0.46, 0.10, 0.07),
		"metallic_base": 0.35, "roughness_base": 0.5, "bump_strength": 0.3,
		"rust_amount": 0.25, "edge_wear": 0.6, "wear_color": Color(0.35, 0.33, 0.31),
		"wear_metallic": 0.9, "dirt_amount": 0.35,
	})
	_mats["steel_blue"] = _surface(2, {
		"base_color": Color(0.16, 0.33, 0.56), "base_color_b": Color(0.13, 0.28, 0.48),
		"metallic_base": 0.35, "roughness_base": 0.5, "bump_strength": 0.25,
		"rust_amount": 0.18, "edge_wear": 0.4, "wear_color": Color(0.35, 0.33, 0.31),
		"wear_metallic": 0.9, "dirt_amount": 0.25,
	})
	_mats["steel_grey"] = _surface(2, {
		"base_color": Color(0.44, 0.45, 0.46), "base_color_b": Color(0.36, 0.37, 0.38),
		"metallic_base": 0.8, "roughness_base": 0.45, "bump_strength": 0.9,
		"rust_amount": 0.18, "dirt_amount": 0.3, "tex_scale": 0.6,
	})
	_mats["steel_dark"] = _surface(2, {
		"base_color": Color(0.14, 0.14, 0.15), "base_color_b": Color(0.11, 0.11, 0.12),
		"metallic_base": 0.6, "roughness_base": 0.55, "bump_strength": 0.4,
		"rust_amount": 0.3, "dirt_amount": 0.2,
	})
	_mats["white_paint"] = _surface(2, {
		"base_color": Color(0.86, 0.86, 0.83), "base_color_b": Color(0.78, 0.78, 0.75),
		"metallic_base": 0.1, "roughness_base": 0.6, "bump_strength": 0.25,
		"rust_amount": 0.12, "edge_wear": 0.5, "wear_color": Color(0.35, 0.33, 0.31),
		"wear_metallic": 0.8, "dirt_amount": 0.4,
	})
	_mats["wood"] = _surface(4, {
		"base_color": Color(0.58, 0.43, 0.27), "base_color_b": Color(0.46, 0.33, 0.21),
		"roughness_base": 0.85, "bump_strength": 0.5, "dirt_amount": 0.35, "tex_scale": 0.6,
	})
	_mats["rubber"] = _surface(0, {
		"base_color": Color(0.07, 0.07, 0.075), "base_color_b": Color(0.05, 0.05, 0.055),
		"roughness_base": 0.95, "bump_strength": 0.4, "dirt_amount": 0.2,
	})
	_mats["wall_metal"] = _surface(3, {
		"base_color": Color(0.70, 0.71, 0.70), "base_color_b": Color(0.60, 0.61, 0.60),
		"metallic_base": 0.45, "roughness_base": 0.5, "bump_strength": 0.3,
		"rust_amount": 0.2, "dirt_amount": 0.55, "corrugation_freq": 2.2, "tex_scale": 0.4,
	})
	for i in CONTAINER_COLORS.size():
		_mats["container_%d" % i] = _container_mat(CONTAINER_COLORS[i])
	var tint := _container_mat(Color(1, 1, 1))
	tint.set_shader_parameter("fallback_box_size", CONTAINER_SIZE)
	_mats["container_tint"] = tint

	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1.0, 0.85, 0.6)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.8, 0.55)
	lamp.emission_energy_multiplier = 3.0
	_mats["lamp"] = lamp

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.10, 0.13, 0.15)
	glass.metallic = 0.2
	glass.roughness = 0.08
	_mats["glass"] = glass


# ==============================================================================
# GEOMETRY HELPERS
# ==============================================================================

static var _unit_cube: BoxMesh
static var _box_variants: Dictionary = {}


static func unit_cube() -> BoxMesh:
	if _unit_cube == null:
		_unit_cube = BoxMesh.new()
		_unit_cube.size = Vector3.ONE
	return _unit_cube


## Material copy flagged for scaled unit cubes (edge wear reads the size from the transform).
static func box_material(mat: Material) -> Material:
	if not is_surface(mat):
		return mat
	if _box_variants.has(mat):
		return _box_variants[mat]
	var v := (mat as ShaderMaterial).duplicate() as ShaderMaterial
	_register(v)
	v.set_shader_parameter("unit_box", true)
	_box_variants[mat] = v
	return v


## A box of any size: shared unit cube mesh scaled by `size`.
static func make_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = unit_cube()
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = size
	mi.material_override = box_material(mat)
	parent.add_child(mi)
	return mi


func _visual_box(pos: Vector3, size: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	if _batching:
		var local := Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)).scaled(size), pos)
		var xf := (parent.transform * local) if parent != null else local
		if not _batches.has(mat):
			_batches[mat] = []
		(_batches[mat] as Array).append([xf, size])
		return null
	return make_box(parent if parent != null else self, pos, size, mat, rot_deg)


const _FACES := [
	[Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)],
	[Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)],
	[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)],
	[Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)],
	[Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)],
]


## Builds one mesh from many boxes. items: [Transform3D (incl. scale), size].
static func build_box_mesh(items: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGB_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGB_FLOAT)
	if true:
		for item: Array in items:
			var xf: Transform3D = item[0]
			var size: Vector3 = item[1]
			var rot := xf.basis.orthonormalized()
			var size_c := Color(size.x, size.y, size.z)
			for face: Array in _FACES:
				var n: Vector3 = face[0]
				var u: Vector3 = face[1]
				var v: Vector3 = face[2]
				var c := n * 0.5
				var corners := [c - u * 0.5 - v * 0.5, c + u * 0.5 - v * 0.5, c + u * 0.5 + v * 0.5, c - u * 0.5 + v * 0.5]
				var wn := (rot * n).normalized()
				for idx in [0, 2, 1, 0, 3, 2]:
					var lv: Vector3 = corners[idx]
					st.set_normal(wn)
					st.set_custom(0, size_c)
					st.set_custom(1, Color(lv.x * size.x, lv.y * size.y, lv.z * size.z))
					st.add_vertex(xf * lv)
	return st.commit()


func _flush_batches() -> void:
	for mat: Material in _batches.keys():
		var mi := MeshInstance3D.new()
		mi.mesh = build_box_mesh(_batches[mat])
		mi.material_override = merged_material(mat)
		add_child(mi)
	_batches.clear()


static var _merged_variants: Dictionary = {}


static func merged_material(mat: Material) -> Material:
	if not is_surface(mat):
		return mat
	if _merged_variants.has(mat):
		return _merged_variants[mat]
	var v := (mat as ShaderMaterial).duplicate() as ShaderMaterial
	_register(v)
	v.set_shader_parameter("merged", true)
	_merged_variants[mat] = v
	return v


## Sets a shader parameter on a material and on its unit-box / merged copies.
static func set_param_all(mat: ShaderMaterial, param: String, value: Variant) -> void:
	mat.set_shader_parameter(param, value)
	if _box_variants.has(mat):
		(_box_variants[mat] as ShaderMaterial).set_shader_parameter(param, value)
	if _merged_variants.has(mat):
		(_merged_variants[mat] as ShaderMaterial).set_shader_parameter(param, value)
	var bv: Variant = _box_variants.get(mat)
	if bv != null and _merged_variants.has(bv):
		(_merged_variants[bv] as ShaderMaterial).set_shader_parameter(param, value)


## Merges the unit-cube box children of `node` into one mesh per material.
static func merge_boxes(node: Node3D) -> void:
	var groups := {}
	var shadows := {}
	for c in node.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh == _unit_cube and (c as MeshInstance3D).visible:
			var mi := c as MeshInstance3D
			var mat := mi.material_override
			if not groups.has(mat):
				groups[mat] = []
				shadows[mat] = mi.cast_shadow
			(groups[mat] as Array).append([mi.transform, mi.scale.abs()])
			node.remove_child(mi)
			mi.queue_free()
	for mat: Material in groups.keys():
		var merged := MeshInstance3D.new()
		merged.mesh = build_box_mesh(groups[mat])
		merged.material_override = merged_material(mat)
		merged.cast_shadow = shadows[mat]
		node.add_child(merged)


func _surface_tag(mat: Material) -> String:
	for key: String in _mats.keys():
		if _mats[key] == mat:
			if key.begins_with("container") or key.begins_with("steel") or key == "wall_metal" or key == "white_paint":
				return "metal"
			if key == "wood":
				return "wood"
			return "concrete"
	return "concrete"


## Big solid boxes also hide what is behind them (occlusion culling).
static func add_occluder(parent: Node3D, xf: Transform3D, size: Vector3) -> void:
	if size.y < 2.0 or maxf(size.x, size.z) < 2.4 or minf(size.x, size.z) < 0.15:
		return
	var occ := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = size * Vector3(0.98, 0.98, 0.98)
	occ.occluder = bo
	occ.transform = xf
	parent.add_child(occ)


func _solid(pos: Vector3, size: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> StaticBody3D:
	add_occluder(self, Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), pos), size)
	var body := StaticBody3D.new()
	body.set_meta("surface", _surface_tag(mat))
	body.position = pos
	body.rotation_degrees = rot_deg
	add_child(body)
	_visual_box(Vector3.ZERO, size, mat, Vector3.ZERO, body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body


func _collider(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)


func _cylinder(pos: Vector3, radius: float, height: float, mat: Material, collide: bool = false, rot_deg: Vector3 = Vector3.ZERO) -> Node3D:
	var root: Node3D
	if collide:
		var body := StaticBody3D.new()
		body.set_meta("surface", _surface_tag(mat))
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = height
		col.shape = shape
		body.add_child(col)
		root = body
	else:
		root = Node3D.new()
	root.position = pos
	root.rotation_degrees = rot_deg
	add_child(root)
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mi.mesh = mesh
	mi.material_override = mat
	root.add_child(mi)
	return root


## A shipping container with door locking bars and corner castings.
func _container(pos: Vector3, size: Vector3, color_idx: int, collide: bool = true) -> void:
	var mat: Material = _mats["container_%d" % (color_idx % CONTAINER_COLORS.size())]
	if collide:
		_solid(pos, size, mat)
	else:
		_visual_box(pos, size, mat)
	var long_z := size.z >= size.x
	var length := size.z if long_z else size.x
	var width := size.x if long_z else size.z
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var cp := pos + Vector3(sx * (size.x * 0.5 - 0.08), sy * (size.y * 0.5 - 0.06), sz * (size.z * 0.5 - 0.08))
				_castings.append(Transform3D(Basis.IDENTITY, cp))
	if length < 4.0:
		return
	for i in 4:
		var off := (-0.75 + float(i) * 0.5) * width * 0.5
		var bp: Vector3
		if long_z:
			bp = pos + Vector3(off, 0.0, size.z * 0.5 + 0.035)
		else:
			bp = pos + Vector3(size.x * 0.5 + 0.035, 0.0, off)
		_bars.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, size.y * 0.92, 1.0)), bp))


func _detail_multimesh(mesh: Mesh, xforms: Array[Transform3D], mat: Material) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)


func _flush_details() -> void:
	var cast_mesh := BoxMesh.new()
	cast_mesh.size = Vector3(0.18, 0.13, 0.18)
	_detail_multimesh(cast_mesh, _castings, _mats["steel_dark"])
	var bar_mesh := CylinderMesh.new()
	bar_mesh.top_radius = 0.022
	bar_mesh.bottom_radius = 0.022
	bar_mesh.height = 1.0
	bar_mesh.radial_segments = 8
	_detail_multimesh(bar_mesh, _bars, _mats["steel_grey"])
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.05
	post_mesh.bottom_radius = 0.05
	post_mesh.height = 3.2
	post_mesh.radial_segments = 8
	_detail_multimesh(post_mesh, _posts, _mats["steel_grey"])


# ==============================================================================
# ENVIRONMENT
# ==============================================================================

func _build_environment() -> void:
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.36, 0.62)
	sky_mat.sky_horizon_color = Color(0.95, 0.70, 0.50)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.10, 0.10, 0.11)
	sky_mat.ground_horizon_color = Color(0.72, 0.58, 0.47)
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.06
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.15

	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.80, 0.68, 0.58)
	env.fog_density = 0.0032
	env.fog_sun_scatter = 0.35
	env.fog_aerial_perspective = 0.45
	env.fog_sky_affect = 0.2

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.06
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-17.0, 125.0, 0.0)
	sun.light_color = Color(1.0, 0.80, 0.60)
	sun.light_energy = 2.1
	sun.shadow_enabled = true
	sun.shadow_blur = 1.4
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

	probe = ReflectionProbe.new()
	probe.name = "PortReflections"
	probe.size = Vector3(120.0, 40.0, 120.0)
	probe.position = Vector3(0.0, 6.0, 0.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.box_projection = false
	probe.max_distance = 200.0
	add_child(probe)


# ==============================================================================
# MAP (collision layout identical to the Phase 1 greybox)
# ==============================================================================

func _build_ground_and_bounds() -> void:
	_solid(Vector3(0.0, -2.0, 0.0), Vector3(110.0, 4.0, 110.0), _mats["asphalt"])
	# Quay apron of concrete slabs by the water (visual only, 2 cm proud).
	_visual_box(Vector3(0.0, 0.0, 50.0), Vector3(110.0, 0.04, 10.0), _mats["quay"])
	# Kerb along the quay edge.
	_solid(Vector3(0.0, 0.15, 54.8), Vector3(110.0, 0.3, 0.4), _mats["concrete_yellow"])
	# Invisible world bounds.
	_collider(Vector3(0.0, 20.0, -55.5), Vector3(112.0, 40.0, 1.0))
	_collider(Vector3(0.0, 20.0, 55.5), Vector3(112.0, 40.0, 1.0))
	_collider(Vector3(-55.5, 20.0, 0.0), Vector3(1.0, 40.0, 112.0))
	_collider(Vector3(55.5, 20.0, 0.0), Vector3(1.0, 40.0, 112.0))
	# Wide visual ground outside the play area.
	var outer := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(700.0, 400.0)
	outer.mesh = plane
	outer.position = Vector3(0.0, -0.02, -145.0)
	outer.material_override = _mats["asphalt"]
	add_child(outer)


func _build_play_area() -> void:
	# Vault / parkour course
	_solid(Vector3(-3.0, 0.45, -6.0), Vector3(4.0, 0.90, 0.6), _mats["concrete_yellow"])
	_solid(Vector3(3.0, 0.65, -6.0), Vector3(4.0, 1.30, 0.6), _mats["concrete_yellow"])
	_solid(Vector3(0.0, 0.80, -10.5), Vector3(5.0, 1.60, 0.7), _mats["concrete"])
	_solid(Vector3(-8.5, 1.75, -8.5), Vector3(4.5, 1.0, 4.0), _mats["concrete"])
	_solid(Vector3(-10.5, 0.75, -8.5), Vector3(0.5, 1.5, 4.0), _mats["concrete"])
	_solid(Vector3(-6.5, 0.75, -8.5), Vector3(0.5, 1.5, 4.0), _mats["concrete"])

	# Shipping containers
	_container(Vector3(14.0, 1.25, -14.0), Vector3(2.5, 2.5, 6.2), 0)
	_container(Vector3(14.0, 3.75, -14.0), Vector3(2.5, 2.5, 6.2), 1)
	_solid(Vector3(12.0, 0.55, -11.5), Vector3(1.5, 1.1, 1.5), _mats["wood"])
	_container(Vector3(14.0, 1.25, -8.5), Vector3(2.4, 2.5, 2.4), 2)
	_container(Vector3(-18.0, 1.25, -18.0), Vector3(6.2, 2.5, 2.5), 1)
	_container(Vector3(-22.0, 1.25, -23.0), Vector3(2.5, 2.5, 6.2), 0)
	_container(Vector3(-14.0, 1.25, -24.0), Vector3(2.5, 2.5, 6.2), 4)
	_container(Vector3(-18.0, 3.75, -22.5), Vector3(6.2, 2.5, 2.5), 3)

	# Slide ramps and step blocks
	_solid(Vector3(24.0, 2.2, 4.0), Vector3(8.0, 4.4, 8.0), _mats["concrete"])
	_solid(Vector3(24.0, 1.9, -7.2), Vector3(5.5, 0.4, 15.0), _mats["steel_grey"], Vector3(16.0, 0.0, 0.0))
	_solid(Vector3(19.0, 0.65, 6.5), Vector3(2.2, 1.3, 2.2), _mats["concrete_yellow"])
	_solid(Vector3(19.0, 1.35, 3.8), Vector3(2.2, 2.7, 2.2), _mats["concrete_yellow"])
	_solid(Vector3(19.0, 2.00, 1.0), Vector3(2.2, 4.0, 2.2), _mats["concrete_yellow"])
	_solid(Vector3(0.0, 1.6, -26.0), Vector3(7.0, 3.2, 6.0), _mats["concrete"])
	_solid(Vector3(0.0, 1.4, -17.5), Vector3(5.0, 0.4, 12.0), _mats["steel_grey"], Vector3(-15.0, 0.0, 0.0))

	# Open-sided warehouse
	var wx := -34.0
	var wz := 10.0
	_solid(Vector3(wx, 4.4, wz), Vector3(16.0, 0.5, 22.0), _mats["concrete"])
	_solid(Vector3(wx - 7.75, 2.1, wz), Vector3(0.5, 4.2, 22.0), _mats["wall_metal"])
	_solid(Vector3(wx, 2.1, wz + 10.75), Vector3(16.0, 4.2, 0.5), _mats["wall_metal"])
	for pz in [-6.0, 0.0, 6.0]:
		_solid(Vector3(wx + 2.5, 2.1, wz + pz), Vector3(0.9, 4.2, 0.9), _mats["steel_yellow"])
		_solid(Vector3(wx - 2.5, 2.1, wz + pz), Vector3(0.9, 4.2, 0.9), _mats["steel_yellow"])
	_solid(Vector3(wx + 9.5, 2.1, wz + 2.0), Vector3(3.2, 0.4, 16.0), _mats["steel_grey"], Vector3(15.5, 0.0, 0.0))
	# Roof edge trim and hanging lamps inside
	_visual_box(Vector3(wx, 4.75, wz), Vector3(16.2, 0.2, 22.2), _mats["steel_dark"])
	for lz in [-5.0, 3.0]:
		_visual_box(Vector3(wx, 3.95, wz + lz), Vector3(0.5, 0.12, 1.4), _mats["lamp"])

	# Shooting range
	_solid(Vector3(16.0, 0.6, 26.0), Vector3(0.5, 1.2, 24.0), _mats["concrete"])
	_solid(Vector3(28.0, 0.6, 26.0), Vector3(0.5, 1.2, 24.0), _mats["concrete"])
	_container(Vector3(22.0, 1.8, 39.0), Vector3(12.5, 3.6, 1.0), 0)

	# Gantry over the north side
	_solid(Vector3(-14.0, 7.0, -44.0), Vector3(1.2, 14.0, 1.2), _mats["steel_red"])
	_solid(Vector3(2.0, 7.0, -44.0), Vector3(1.2, 14.0, 1.2), _mats["steel_red"])
	_solid(Vector3(-6.0, 14.2, -44.0), Vector3(22.0, 1.4, 1.8), _mats["steel_yellow"])
	_visual_box(Vector3(-6.0, 12.6, -44.0), Vector3(2.2, 1.8, 2.4), _mats["steel_dark"])

	# Inspect booth
	_solid(Vector3(-12.0, 0.25, 14.0), Vector3(6.0, 0.5, 6.0), _mats["concrete"])
	_solid(Vector3(-12.0, 1.9, 16.8), Vector3(6.0, 3.2, 0.4), _mats["container_1"])
	_solid(Vector3(-12.0, 3.6, 14.0), Vector3(6.0, 0.3, 6.0), _mats["concrete"])
	_visual_box(Vector3(-12.0, 3.42, 14.0), Vector3(1.2, 0.06, 1.2), _mats["lamp"])


# ==============================================================================
# PERIMETER
# ==============================================================================

func _build_perimeter() -> void:
	# North: chain-link fence with posts.
	var fence_mat := ShaderMaterial.new()
	fence_mat.shader = FENCE_SHADER
	var x := -54.0
	while x <= 54.0:
		_posts.append(Transform3D(Basis.IDENTITY, Vector3(x, 1.6, -54.6)))
		x += 3.0
	var fence := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(108.0, 2.9)
	fence.mesh = qm
	fence.position = Vector3(0.0, 1.6, -54.6)
	fence.material_override = fence_mat
	add_child(fence)
	_visual_box(Vector3(0.0, 3.15, -54.6), Vector3(108.0, 0.06, 0.06), _mats["steel_grey"])

	# West: wall of stacked containers (2 high).
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var z := -52.0
	var i := 0
	while z <= 52.0:
		for level in 2:
			if level == 1 and i % 5 == 3:
				continue
			var t := Transform3D(Basis.IDENTITY, Vector3(-57.0, CONTAINER_SIZE.y * (0.5 + level), z))
			xforms.append(t)
			colors.append(CONTAINER_COLORS[(i * 3 + level) % CONTAINER_COLORS.size()])
		z += CONTAINER_SIZE.z + 0.25
		i += 1
	_container_multimesh(xforms, colors)

	# East: long corrugated warehouse wall.
	_visual_box(Vector3(62.5, 5.5, 0.0), Vector3(14.0, 11.0, 112.0), _mats["wall_metal"])
	_visual_box(Vector3(62.5, 11.15, 0.0), Vector3(14.6, 0.3, 112.6), _mats["steel_dark"])
	for dz in [-36.0, -12.0, 12.0, 36.0]:
		_visual_box(Vector3(55.45, 2.6, dz), Vector3(0.1, 5.2, 6.0), _mats["steel_grey"])
		_visual_box(Vector3(55.4, 6.4, dz), Vector3(0.12, 0.5, 6.4), _mats["steel_yellow"])
	for wz in [-48.0, -24.0, 0.0, 24.0, 48.0]:
		_visual_box(Vector3(55.42, 8.5, wz), Vector3(0.08, 1.2, 8.0), _mats["glass"])


func _container_multimesh(xforms: Array[Transform3D], colors: Array[Color]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var mesh := BoxMesh.new()
	mesh.size = CONTAINER_SIZE
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		mm.set_instance_color(k, colors[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mats["container_tint"]
	add_child(mmi)
	return mmi


# ==============================================================================
# PROPS
# ==============================================================================

func _build_props() -> void:
	# Oil drums
	var drums := [
		[Vector3(7.0, 0.0, 9.0), "container_1"], [Vector3(7.7, 0.0, 9.3), "container_4"],
		[Vector3(7.3, 0.0, 9.9), "container_1"], [Vector3(-26.0, 0.0, -6.0), "container_0"],
		[Vector3(-25.3, 0.0, -6.4), "container_2"], [Vector3(36.0, 0.0, 30.0), "container_4"],
		[Vector3(36.6, 0.0, 30.5), "container_4"],
	]
	for d in drums:
		var pos: Vector3 = d[0]
		_cylinder(pos + Vector3(0.0, 0.45, 0.0), 0.3, 0.9, _mats[d[1]], true)
		_cylinder(pos + Vector3(0.0, 0.905, 0.0), 0.29, 0.02, _mats["steel_dark"])
	_cylinder(Vector3(8.4, 0.3, 8.6), 0.3, 0.9, _mats["container_0"], true, Vector3(0.0, 30.0, 90.0))

	# Pallet stacks
	for pp in [Vector3(-5.0, 0.0, 24.0), Vector3(-3.5, 0.0, 24.2), Vector3(30.0, 0.0, -30.0)]:
		var base: Vector3 = pp
		for lvl in 4:
			_visual_box(base + Vector3(0.0, 0.07 + lvl * 0.15, 0.0), Vector3(1.2, 0.03, 1.0), _mats["wood"])
			_visual_box(base + Vector3(0.0, 0.025 + lvl * 0.15, 0.0), Vector3(1.2, 0.05, 0.9), _mats["wood"], Vector3(0.0, 0.0, 0.0))
		_collider(base + Vector3(0.0, 0.3, 0.0), Vector3(1.2, 0.6, 1.0))

	# Tyre stack
	for k in 4:
		var tyre := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.22
		tm.outer_radius = 0.45
		tyre.mesh = tm
		tyre.position = Vector3(-40.0 + (k % 2) * 0.05, 0.12 + k * 0.24, -30.0)
		tyre.material_override = _mats["rubber"]
		add_child(tyre)
	_cylinder(Vector3(-40.0, 0.5, -30.0), 0.45, 1.0, _mats["rubber"], true).visible = false

	# Jersey barriers
	for bz in [12.0, 15.2, 18.4, 21.6]:
		_solid(Vector3(40.0, 0.4, bz), Vector3(0.6, 0.8, 3.0), _mats["concrete"])

	# Extra container stack in the open north-east
	_container(Vector3(36.0, 1.295, -24.0), Vector3(2.44, 2.59, 6.06), 5)
	_container(Vector3(39.0, 1.295, -24.0), Vector3(2.44, 2.59, 6.06), 2)
	_container(Vector3(37.5, 3.885, -24.0), Vector3(2.44, 2.59, 6.06), 6)

	# Light poles
	for lp in [Vector3(8.0, 0.0, -20.0), Vector3(-25.0, 0.0, -35.0), Vector3(30.0, 0.0, -38.0),
			Vector3(-8.0, 0.0, 44.0), Vector3(12.0, 0.0, 44.0), Vector3(45.0, 0.0, 2.0), Vector3(-45.0, 0.0, 32.0)]:
		var lpos: Vector3 = lp
		_cylinder(lpos + Vector3(0.0, 4.5, 0.0), 0.12, 9.0, _mats["steel_grey"], true)
		_cylinder(lpos + Vector3(0.0, 0.3, 0.0), 0.2, 0.6, _mats["concrete"])
		_visual_box(lpos + Vector3(0.6, 8.9, 0.0), Vector3(1.3, 0.1, 0.12), _mats["steel_grey"])
		_visual_box(lpos + Vector3(1.15, 8.8, 0.0), Vector3(0.5, 0.12, 0.3), _mats["lamp"])

	# Mooring bollards along the quay
	var bx := -50.0
	while bx <= 50.0:
		_cylinder(Vector3(bx, 0.3, 53.8), 0.22, 0.6, _mats["steel_dark"], true)
		_cylinder(Vector3(bx, 0.63, 53.8), 0.3, 0.06, _mats["steel_dark"])
		bx += 10.0


func _build_cranes() -> void:
	# Ship-to-shore cranes on the quay, booms reaching over the water.
	for cx in [-40.0, 38.0]:
		var cxf: float = cx
		for lx in [-7.0, 7.0]:
			for lz in [40.0, 52.0]:
				_solid(Vector3(cxf + lx, 15.0, lz), Vector3(1.1, 30.0, 1.1), _mats["steel_blue"])
				_visual_box(Vector3(cxf + lx, 0.4, lz), Vector3(1.8, 0.8, 3.0), _mats["steel_dark"])
		for lz2 in [40.0, 52.0]:
			_visual_box(Vector3(cxf, 12.0, lz2), Vector3(15.1, 1.0, 1.0), _mats["steel_blue"])
			_visual_box(Vector3(cxf, 29.5, lz2), Vector3(15.1, 1.2, 1.2), _mats["steel_blue"])
		for side in [-7.0, 7.0]:
			_visual_box(Vector3(cxf + side, 31.0, 62.0), Vector3(1.0, 1.6, 76.0), _mats["steel_blue"])
		_visual_box(Vector3(cxf, 32.4, 47.0), Vector3(9.0, 3.2, 7.0), _mats["white_paint"])
		_visual_box(Vector3(cxf, 29.6, 70.0), Vector3(4.0, 2.0, 3.0), _mats["steel_dark"])
		_visual_box(Vector3(cxf, 38.0, 46.0), Vector3(0.8, 12.0, 0.8), _mats["steel_blue"])


# ==============================================================================
# BACKDROP, SEA, EFFECTS
# ==============================================================================

func _build_backdrop() -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var rot := Basis(Vector3.UP, PI * 0.5)

	# North container yard (rows along X)
	for row in 5:
		var rz := -62.0 - float(row) * 3.2
		var cx := -70.0
		while cx < 70.0:
			var h := rng.randi_range(1, 4)
			if rng.randf() < 0.12:
				cx += CONTAINER_SIZE.z + 0.4
				continue
			for lvl in h:
				xforms.append(Transform3D(rot, Vector3(cx, CONTAINER_SIZE.y * (0.5 + lvl), rz)))
				colors.append(CONTAINER_COLORS[rng.randi() % CONTAINER_COLORS.size()])
			cx += CONTAINER_SIZE.z + 0.4
	# West yard behind the container wall
	for row in 3:
		var rx := -61.0 - float(row) * 3.0
		var cz := -55.0
		while cz < 55.0:
			var h := rng.randi_range(2, 4)
			for lvl in h:
				xforms.append(Transform3D(Basis.IDENTITY, Vector3(rx, CONTAINER_SIZE.y * (0.5 + lvl), cz)))
				colors.append(CONTAINER_COLORS[rng.randi() % CONTAINER_COLORS.size()])
			cz += CONTAINER_SIZE.z + 0.3

	var yards := _container_multimesh(xforms, colors)
	yards.add_to_group("far_detail")
	xforms = []
	colors = []

	# Cargo ship moored out in the harbour
	var ship_z := 150.0
	var hull_mat := _surface(2, {
		"base_color": Color(0.12, 0.12, 0.13), "base_color_b": Color(0.10, 0.10, 0.11),
		"metallic_base": 0.4, "roughness_base": 0.5, "rust_amount": 0.3, "dirt_amount": 0.3,
	})
	for n in [
		_visual_box(Vector3(10.0, 4.0, ship_z), Vector3(170.0, 12.0, 28.0), hull_mat),
		_visual_box(Vector3(10.0, -1.0, ship_z), Vector3(170.4, 3.0, 28.4), _mats["steel_red"]),
		_visual_box(Vector3(-62.0, 18.0, ship_z), Vector3(14.0, 16.0, 24.0), _mats["white_paint"]),
		_visual_box(Vector3(-62.0, 22.0, ship_z - 12.1), Vector3(13.0, 2.0, 0.2), _mats["glass"]),
	]:
		(n as Node).add_to_group("far_detail")
	for sx in range(-50, 90, 7):
		var h2 := rng.randi_range(2, 5)
		for sz in [-9.0, -6.0, -3.0, 0.0, 3.0, 6.0, 9.0]:
			for lvl in h2:
				xforms.append(Transform3D(rot, Vector3(float(sx), 10.0 + CONTAINER_SIZE.y * (0.5 + lvl), ship_z + sz)))
				colors.append(CONTAINER_COLORS[rng.randi() % CONTAINER_COLORS.size()])
	_container_multimesh(xforms, colors).add_to_group("far_detail")

	# Distant warehouses
	_visual_box(Vector3(-20.0, 9.0, -105.0), Vector3(80.0, 18.0, 30.0), _mats["wall_metal"]).add_to_group("far_detail")
	_visual_box(Vector3(60.0, 12.0, -110.0), Vector3(50.0, 24.0, 30.0), _mats["wall_metal"]).add_to_group("far_detail")
	_visual_box(Vector3(-95.0, 7.0, -40.0), Vector3(30.0, 14.0, 60.0), _mats["wall_metal"]).add_to_group("far_detail")


func _build_sea() -> void:
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1400.0, 900.0)
	plane.subdivide_width = 96
	plane.subdivide_depth = 64
	water.mesh = plane
	water.position = Vector3(0.0, -1.5, 500.0)
	var wm := ShaderMaterial.new()
	wm.shader = WATER_SHADER
	wm.set_shader_parameter("noise_normal", _tex_normal)
	wm.set_shader_parameter("noise_macro", _tex_macro)
	water.material_override = wm
	add_child(water)


func _build_effects() -> void:
	# Dust motes drifting in the sunlight around the player.
	dust = GPUParticles3D.new()
	dust.name = "DustMotes"
	dust.amount = 90
	dust.lifetime = 7.0
	dust.preprocess = 7.0
	dust.local_coords = false
	dust.visibility_aabb = AABB(Vector3(-12, -6, -12), Vector3(24, 12, 24))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(9.0, 3.0, 9.0)
	pm.gravity = Vector3(0.0, -0.03, 0.0)
	pm.direction = Vector3(1.0, 0.2, 0.3)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.12
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_scale = 3.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	dust.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.02, 0.02)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dm.albedo_color = Color(1.0, 0.9, 0.75, 0.35)
	qm.material = dm
	dust.draw_pass_1 = qm
	add_child(dust)


# ==============================================================================
# NAVIGATION (for bots)
# ==============================================================================

var nav_region: NavigationRegion3D
var nav_ready: bool = false


func _bake_navigation() -> void:
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.filter_baking_aabb = AABB(Vector3(-55, -1, -55), Vector3(110, 20, 110))
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, source, self)
	# The bake runs on a worker thread; apply the result on the main thread.
	NavigationServer3D.bake_from_source_geometry_data_async(nm, source, func() -> void:
		call_deferred("_apply_navmesh", nm)
	)


func _apply_navmesh(nm: NavigationMesh) -> void:
	preload("res://game/ai/nav_prune.gd").prune(nm)
	nav_region.navigation_mesh = nm
	NavigationServer3D.region_set_navigation_mesh(nav_region.get_rid(), nm)
	nav_ready = true


# ==============================================================================
# GRAPHICS QUALITY
# ==============================================================================

# ------------------------------------------------------------------------------
# Smooth frame rate: FPS cap (physics locked to it) and automatic resolution
# ------------------------------------------------------------------------------
const RES_MIN := 0.4
var fps_cap: int = 60
var auto_res: bool = true
var _res_max: float = 1.0
var _res: float = 1.0
var _ft_avg: float = 0.0
var _res_down_t: float = 0.0
var _res_up_t: float = 0.0


func set_fps_cap(cap: int, save: bool = true) -> void:
	fps_cap = 30 if cap <= 30 else 60
	Engine.max_fps = fps_cap
	# One physics step per frame, never more: when a frame runs late, catching
	# up with extra physics steps makes the next frame later still (a spiral
	# that drops weak tablets to single-digit FPS).
	Engine.physics_ticks_per_second = fps_cap
	Engine.max_physics_steps_per_frame = 1
	_ft_avg = 1.0 / float(fps_cap)
	if save:
		_save_perf()


func set_auto_res(on: bool, save: bool = true) -> void:
	auto_res = on
	if not on:
		_res = _res_max
		get_viewport().scaling_3d_scale = _res
	if save:
		_save_perf()


func _save_perf() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("graphics", "fps_cap", fps_cap)
	cfg.set_value("graphics", "auto_res", auto_res)
	cfg.save(SETTINGS_PATH)


## Lowers the 3D resolution when frames take too long and raises it back when
## there is headroom (the biggest win against lag and phone heat).
func _update_dynamic_res(delta: float) -> void:
	if not auto_res or _auto_detect:
		return
	_ft_avg = lerpf(_ft_avg, minf(delta, 0.2), 0.06)
	var target := 1.0 / float(fps_cap)
	_res_down_t -= delta
	_res_up_t -= delta
	if _ft_avg > target * 1.18 and _res > RES_MIN and _res_down_t <= 0.0:
		_res = maxf(RES_MIN, _res - 0.05)
		_res_down_t = 0.8
		_res_up_t = 4.0
		get_viewport().scaling_3d_scale = _res
	elif _ft_avg < target * 1.04 and _res < _res_max and _res_up_t <= 0.0:
		_res = minf(_res_max, _res + 0.05)
		_res_up_t = 3.0
		get_viewport().scaling_3d_scale = _res


## Physics runs at most one step per frame (no catch-up spiral). If the
## tablet only manages 20 FPS while physics expects 60 steps a second, the
## whole game runs in slow motion. So the physics rate follows the real frame
## rate (a little above it), between 20 and the FPS cap.
func _update_physics_rate(delta: float) -> void:
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 1.0
	var fps := Engine.get_frames_per_second()
	var want := clampi(int(ceil(fps * 1.05)), 20, fps_cap)
	if absi(want - Engine.physics_ticks_per_second) >= 3 or (want == fps_cap and Engine.physics_ticks_per_second != fps_cap):
		Engine.physics_ticks_per_second = want


func resolution_percent() -> int:
	return int(round(get_viewport().scaling_3d_scale * 100.0))


var _guard_prev: int = -1
var _guard_t: float = -1.0
var _guard_errors: int = 0


func apply_quality(q: int, save: bool = true) -> void:
	if save and q != quality:
		# Watch the next seconds: if the GPU floods errors, go back.
		_guard_prev = quality
		_guard_t = 3.0
		_guard_errors = _error_count()
	quality = clampi(q, Quality.LOW, Quality.HIGH)
	var vp := get_viewport()
	var far := 450.0
	match quality:
		Quality.LOW:
			# Built for weak GPUs (PowerVR GE8300, Mali-G52 class): no shadows,
			# reduced resolution, no far scenery, cheap shader path.
			sun.shadow_enabled = false
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.5
			env.glow_enabled = false
			env.fog_density = 0.011
			probe.visible = false
			dust.emitting = false
			dust.visible = false
			far = 140.0
		Quality.MEDIUM:
			sun.shadow_enabled = true
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			sun.directional_shadow_max_distance = 40.0
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.8
			env.glow_enabled = true
			env.fog_density = 0.0032
			probe.visible = true
			dust.visible = true
			dust.emitting = true
			far = 350.0
		Quality.HIGH:
			var weak := is_weak_gpu() or OS.has_feature("mobile")
			sun.shadow_enabled = true
			env.fog_density = 0.0032
			# Phone GPUs: 2 cascades, 2048 atlas, no MSAA (4096 maps and MSAA
			# framebuffers fail on many of them and spam errors every frame).
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if weak else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 70.0 if weak else 100.0
			RenderingServer.directional_shadow_atlas_set_size(2048 if weak else 4096, true)
			vp.msaa_3d = Viewport.MSAA_DISABLED if weak else Viewport.MSAA_4X
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			env.glow_enabled = true
			probe.visible = true
			dust.visible = true
			dust.emitting = true
	# Low: skip the passes the SM1-class tablets measured as costly. Lighting
	# from a fixed colour instead of the sky (no per-pixel sky lookups), no
	# sky reflections, no colour-grading pass, fog without aerial perspective,
	# and no occlusion culling (its CPU rasteriser is slow on Cortex-A53).
	var low := quality == Quality.LOW
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if low else Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.6, 0.57, 0.6)
	env.ambient_light_energy = 0.8 if low else 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if low else Environment.REFLECTION_SOURCE_SKY
	env.adjustment_enabled = not low
	env.fog_aerial_perspective = 0.0 if low else 0.45
	env.fog_sun_scatter = 0.0 if low else 0.35
	RenderingServer.viewport_set_use_occlusion_culling(vp.get_viewport_rid(), not low)
	# Low: every surface uses the lite shader (simple lighting, 2 texture reads).
	RenderingServer.global_shader_parameter_set("rl_lite_sun_dir", -sun.global_basis.z.normalized() if sun.is_inside_tree() else Vector3(0, -1, 0))
	RenderingServer.global_shader_parameter_set("rl_lite_sun_col", sun.light_color * sun.light_energy)
	RenderingServer.global_shader_parameter_set("rl_lite_amb", env.ambient_light_color * env.ambient_light_energy)
	set_lite(low)
	_res_max = vp.scaling_3d_scale
	_res = _res_max
	RenderingServer.global_shader_parameter_set("rl_detail", float(quality))
	SoldierLOD.low_end = quality == 0
	for n in get_tree().get_nodes_in_group("far_detail"):
		(n as Node3D).visible = quality != Quality.LOW
	if player != null and player.get("camera") != null:
		(player.get("camera") as Camera3D).far = far
	if save:
		var cfg := ConfigFile.new()
		cfg.set_value("graphics", "quality", quality)
		cfg.set_value("graphics", "version", 2)
		cfg.save(SETTINGS_PATH)
	quality_changed.emit(quality)


func _error_count() -> int:
	var el := get_node_or_null("/root/ErrorLog")
	if el == null:
		return 0
	return int((el.get("logger") as Object).get("count"))


func _update_quality_guard(delta: float) -> void:
	if _guard_t < 0.0:
		return
	_guard_t -= delta
	if _error_count() - _guard_errors > 15:
		var back := _guard_prev
		_guard_t = -1.0
		apply_quality(back, true)
		_guard_t = -1.0
		quality_fallback.emit(QUALITY_NAMES[back])


static func is_weak_gpu() -> bool:
	var a := RenderingServer.get_video_adapter_name().to_lower()
	for tag in ["powervr", "mali-4", "mali-t", "mali-g31", "mali-g51", "mali-g52", "mali-g57",
			"adreno (tm) 3", "adreno (tm) 4", "adreno (tm) 50", "adreno (tm) 51", "adreno (tm) 60"]:
		if a.contains(tag):
			return true
	return false


func _load_quality() -> void:
	var cfg := ConfigFile.new()
	var pcfg := ConfigFile.new()
	var has_cfg := pcfg.load(SETTINGS_PATH) == OK
	# Weak phones default to a steady 30 FPS instead of a jumpy 40-60.
	set_fps_cap(int(pcfg.get_value("graphics", "fps_cap", 30 if is_weak_gpu() else 60)) if has_cfg else (30 if is_weak_gpu() else 60), false)
	auto_res = bool(pcfg.get_value("graphics", "auto_res", true)) if has_cfg else true
	if cfg.load(SETTINGS_PATH) == OK and int(cfg.get_value("graphics", "version", 1)) >= 2:
		apply_quality(int(cfg.get_value("graphics", "quality")), false)
	elif is_weak_gpu():
		apply_quality(Quality.LOW, true)
	else:
		apply_quality(Quality.MEDIUM, false)
		_auto_detect = true
		_auto_stage = 0
		_auto_timer = 0.0


## First launch: measure FPS on Medium, then settle on Low / Medium / High.
func _run_auto_detect(delta: float) -> void:
	_auto_timer += delta
	_auto_frames += 1
	match _auto_stage:
		0, 2:
			if _auto_timer >= (2.5 if _auto_stage == 0 else 1.5):
				_auto_stage += 1
				_auto_timer = 0.0
				_auto_frames = 0
		1:
			if _auto_timer >= 3.0:
				var fps := float(_auto_frames) / _auto_timer
				if fps < 34.0:
					_finish_auto(Quality.LOW)
				elif fps >= 57.0:
					apply_quality(Quality.HIGH, false)
					_auto_stage = 2
					_auto_timer = 0.0
				else:
					_finish_auto(Quality.MEDIUM)
		3:
			if _auto_timer >= 3.0:
				var fps_high := float(_auto_frames) / _auto_timer
				_finish_auto(Quality.HIGH if fps_high >= 45.0 else Quality.MEDIUM)


func _finish_auto(q: int) -> void:
	_auto_detect = false
	apply_quality(q, true)
