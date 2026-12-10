extends Node3D
## Battle Royale island ("Riftline Island"), built procedurally at ORIGIN, far
## away from the port so both maps exist in one scene.
## Points of interest: Hollow Creek (town), Miller's Farm, the Depot, the
## Crossroads gas station, Radio Hill, plus forests, rocks and roads.
## Boxes are merged per 60 m chunk and per material to keep draw calls low.

const PortWorld := preload("res://game/port_world.gd")

const ORIGIN := Vector3(1600.0, 0.0, 0.0)
const HALF := 180.0
const CHUNK := 60.0
const WALL_H := 3.2
const WALL_T := 0.25

var world: Node   # PortWorld (materials + noise textures)
var loot_spots: Array[Vector3] = []
var drop_spots: Array[Vector3] = []
var pois: Array[Dictionary] = []     # {name, pos (local), size}
var roads: Array = []                # [from, to] local Vector2
var nav_ready := false

var _m: Dictionary = {}
var _batches: Dictionary = {}        # "cx,cz" -> {mat: items}
var _colliders: Dictionary = {}      # "cx,cz|tag" -> StaticBody3D
var _rng := RandomNumberGenerator.new()
var _trees: Array[Transform3D] = []
var _nav_region: NavigationRegion3D
var _batch_glass := true
var _tufts: Array[Transform3D] = []
var _bushes: Array[Transform3D] = []
var _broad: Array[Transform3D] = []
var _barrels: Array[Transform3D] = []


func build() -> void:
	position = ORIGIN
	add_to_group("rl_bake_map")
	_rng.seed = 7171
	_make_materials()
	_ground()
	_roads()
	_town(Vector3(-85, 0, -75))
	_farm(Vector3(90, 0, -95))
	_depot(Vector3(95, 0, 85))
	_crossroads(Vector3(0, 0, 0))
	_radio_hill(Vector3(-95, 0, 90))
	_scatter_cabins()
	_forests()
	_rocks()
	_flush()
	_build_trees()
	_sea()
	_bake_nav()


## Converts a local map position to world space.
func to_world(p: Vector3) -> Vector3:
	return ORIGIN + p


# ------------------------------------------------------------------------------
# Materials
# ------------------------------------------------------------------------------

func _make_materials() -> void:
	var wm: Dictionary = world.get("mats")
	_m["asphalt"] = wm["asphalt"]
	_m["concrete"] = wm["concrete"]
	_m["wood"] = wm["wood"]
	_m["steel"] = wm["steel_grey"]
	_m["wall_metal"] = wm["wall_metal"]
	_m["glass"] = wm["glass"]
	_m["c0"] = wm["container_0"]
	_m["c1"] = wm["container_1"]
	_m["grass"] = world.call("_surface", 5, {
		"base_color": Color(0.27, 0.36, 0.16), "base_color_b": Color(0.45, 0.43, 0.22),
		"dirt_color": Color(0.2, 0.16, 0.1), "roughness_base": 0.95, "bump_strength": 0.5, "tex_scale": 0.3,
	})
	_m["dirt"] = world.call("_surface", 0, {
		"base_color": Color(0.38, 0.31, 0.22), "base_color_b": Color(0.31, 0.25, 0.18),
		"roughness_base": 0.96, "bump_strength": 0.8, "dirt_amount": 0.2, "tex_scale": 0.5,
	})
	_m["brick"] = world.call("_surface", 6, {
		"base_color": Color(0.5, 0.22, 0.15), "base_color_b": Color(0.62, 0.32, 0.22),
		"wear_color": Color(0.62, 0.6, 0.55), "dirt_amount": 0.45, "bump_strength": 0.4,
	})
	_m["plaster"] = world.call("_surface", 7, {
		"base_color": Color(0.78, 0.74, 0.64), "base_color_b": Color(0.7, 0.66, 0.56),
		"wear_color": Color(0.55, 0.3, 0.2), "dirt_amount": 0.5, "bump_strength": 0.35,
	})
	_m["plaster_blue"] = world.call("_surface", 7, {
		"base_color": Color(0.5, 0.6, 0.66), "base_color_b": Color(0.44, 0.53, 0.58),
		"wear_color": Color(0.7, 0.68, 0.62), "dirt_amount": 0.5, "bump_strength": 0.35,
	})
	_m["roof"] = world.call("_surface", 8, {
		"base_color": Color(0.36, 0.17, 0.13), "base_color_b": Color(0.28, 0.14, 0.11),
		"dirt_amount": 0.3, "bump_strength": 0.5,
	})
	_m["roof_grey"] = world.call("_surface", 8, {
		"base_color": Color(0.3, 0.31, 0.33), "base_color_b": Color(0.24, 0.25, 0.27),
		"dirt_amount": 0.3, "bump_strength": 0.5,
	})
	_m["barn"] = world.call("_surface", 4, {
		"base_color": Color(0.52, 0.14, 0.1), "base_color_b": Color(0.42, 0.12, 0.09),
		"dirt_amount": 0.5, "edge_wear": 0.4, "wear_color": Color(0.45, 0.35, 0.25),
	})
	_m["rock"] = world.call("_surface", 0, {
		"base_color": Color(0.46, 0.45, 0.42), "base_color_b": Color(0.36, 0.35, 0.33),
		"roughness_base": 0.9, "bump_strength": 1.2, "dirt_amount": 0.3, "tex_scale": 0.6,
	})
	_m["hay"] = world.call("_surface", 4, {
		"base_color": Color(0.75, 0.62, 0.3), "base_color_b": Color(0.66, 0.53, 0.24),
	})
	_m["road"] = world.call("_surface", 1, {
		"base_color": Color(0.27, 0.27, 0.28), "base_color_b": Color(0.22, 0.22, 0.23),
		"roughness_base": 0.92, "bump_strength": 0.3, "puddle_amount": 0.12, "paint_lines": 0.0, "tex_scale": 0.45,
	})
	_m["gravel"] = world.call("_surface", 0, {
		"base_color": Color(0.5, 0.47, 0.42), "base_color_b": Color(0.42, 0.39, 0.35),
		"roughness_base": 0.97, "bump_strength": 1.1, "dirt_amount": 0.2, "tex_scale": 1.4,
	})
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.85, 0.78, 0.5)
	paint.roughness = 0.7
	_m["paint"] = paint
	var win := StandardMaterial3D.new()
	win.albedo_color = Color(0.08, 0.12, 0.16)
	win.metallic = 0.7
	win.roughness = 0.06
	_m["window"] = win
	_m["frame"] = world.call("_surface", 4, {
		"base_color": Color(0.85, 0.83, 0.78), "base_color_b": Color(0.78, 0.76, 0.7), "dirt_amount": 0.3,
	})
	_m["furniture"] = world.call("_surface", 4, {
		"base_color": Color(0.42, 0.28, 0.17), "base_color_b": Color(0.36, 0.23, 0.14),
	})
	var fabric := StandardMaterial3D.new()
	fabric.albedo_color = Color(0.32, 0.36, 0.42)
	fabric.roughness = 0.95
	_m["fabric"] = fabric
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.05, 0.05, 0.055)
	rubber.roughness = 0.85
	_m["rubber"] = rubber
	var carpaint := StandardMaterial3D.new()
	carpaint.albedo_color = Color(0.55, 0.12, 0.1)
	carpaint.metallic = 0.5
	carpaint.roughness = 0.3
	_m["car_red"] = carpaint
	var carpaint2 := carpaint.duplicate() as StandardMaterial3D
	carpaint2.albedo_color = Color(0.75, 0.76, 0.78)
	_m["car_white"] = carpaint2
	var carpaint3 := carpaint.duplicate() as StandardMaterial3D
	carpaint3.albedo_color = Color(0.12, 0.2, 0.32)
	_m["car_blue"] = carpaint3
	var lampm := StandardMaterial3D.new()
	lampm.albedo_color = Color(1.0, 0.92, 0.75)
	lampm.emission_enabled = true
	lampm.emission = Color(1.0, 0.85, 0.6)
	lampm.emission_energy_multiplier = 1.5
	_m["lamp"] = lampm
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.3, 0.22, 0.15)
	bark.roughness = 0.95
	_m["bark"] = bark
	_m["leaves"] = _foliage(Color(0.14, 0.27, 0.12), Color(0.24, 0.36, 0.15), 0.25)
	_m["leaves_broad"] = _foliage(Color(0.2, 0.33, 0.12), Color(0.36, 0.42, 0.14), 0.35)
	_m["grass_tuft"] = _foliage(Color(0.3, 0.42, 0.16), Color(0.52, 0.5, 0.24), 1.0)
	(_m["grass_tuft"] as ShaderMaterial).set_shader_parameter("up_normal", true)


## Leaves / grass: colour variation per instance and a gentle wind sway.
func _foliage(a: Color, b: Color, sway: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 col_a : source_color;
uniform vec3 col_b : source_color;
uniform float sway = 0.3;
uniform bool up_normal = false;
varying float v_mix;
varying float v_h;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_mix = fract(sin(dot(wp.xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_h = clamp(VERTEX.y, 0.0, 1.0);
	float w = sin(TIME * 1.6 + wp.x * 0.3 + wp.z * 0.2) * sway * max(VERTEX.y, 0.0) * 0.06;
	VERTEX.x += w;
	VERTEX.z += w * 0.6;
}
void fragment() {
	vec3 c = mix(col_a, col_b, v_mix);
	ALBEDO = c * mix(0.75, 1.05, v_h);
	if (up_normal) {
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	}
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("col_a", a)
	m.set_shader_parameter("col_b", b)
	m.set_shader_parameter("sway", sway)
	return m


func _tag(mat_key: String) -> String:
	if mat_key in ["steel", "wall_metal", "c0", "c1"]:
		return "metal"
	if mat_key in ["wood", "barn", "hay"]:
		return "wood"
	return "concrete"


# ------------------------------------------------------------------------------
# Box helpers (local coordinates)
# ------------------------------------------------------------------------------

func _chunk_key(p: Vector3) -> String:
	return "%d,%d" % [int(floor((p.x + HALF) / CHUNK)), int(floor((p.z + HALF) / CHUNK))]


func box(pos: Vector3, size: Vector3, mat_key: String, collide: bool = true, yaw_deg: float = 0.0, rot: Vector3 = Vector3.ZERO) -> void:
	var b := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(yaw_deg + rot.y), deg_to_rad(rot.z)))
	var key := _chunk_key(pos)
	if not _batches.has(key):
		_batches[key] = {}
	var mat: Material = _m[mat_key]
	if not (_batches[key] as Dictionary).has(mat):
		_batches[key][mat] = []
	(_batches[key][mat] as Array).append([Transform3D(b.scaled_local(size), pos), size])
	if collide:
		PortWorld.add_occluder(self, Transform3D(b, pos), size)
		var ck := key + "|" + _tag(mat_key)
		if not _colliders.has(ck):
			var body := StaticBody3D.new()
			body.set_meta("surface", _tag(mat_key))
			add_child(body)
			_colliders[ck] = body
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		col.transform = Transform3D(b, pos)
		(_colliders[ck] as StaticBody3D).add_child(col)


func _flush() -> void:
	for key: String in _batches.keys():
		for mat: Material in (_batches[key] as Dictionary).keys():
			var mi := MeshInstance3D.new()
			mi.mesh = PortWorld.build_box_mesh(_batches[key][mat])
			mi.material_override = PortWorld.merged_material(mat)
			add_child(mi)
	_batches.clear()


## Wall along local X (length) at `pos` (centre bottom), rotated by yaw.
## openings: Array of [centre_x, width, bottom, top]
func wall(pos: Vector3, length: float, yaw: float, mat_key: String, openings: Array = [], height: float = WALL_H) -> void:
	var b := Basis.from_euler(Vector3(0, deg_to_rad(yaw), 0))
	var xs: Array = [-length * 0.5]
	var sorted := openings.duplicate()
	sorted.sort_custom(func(a: Array, c: Array) -> bool: return float(a[0]) < float(c[0]))
	for o: Array in sorted:
		xs.append(float(o[0]) - float(o[1]) * 0.5)
		xs.append(float(o[0]) + float(o[1]) * 0.5)
	xs.append(length * 0.5)
	# solid pieces between openings
	for i in range(0, xs.size(), 2):
		var a: float = xs[i]
		var c: float = xs[i + 1]
		if c - a > 0.02:
			var mid := (a + c) * 0.5
			box(pos + b * Vector3(mid, height * 0.5, 0), Vector3(c - a, height, WALL_T), mat_key, true, yaw)
	# frames and glass
	for o: Array in sorted:
		var fx: float = o[0]
		var fw: float = o[1]
		var flo: float = o[2]
		var fhi: float = o[3]
		var fh := fhi - flo
		for s in [-1.0, 1.0]:
			box(pos + b * Vector3(fx + s * (fw * 0.5 - 0.04), flo + fh * 0.5, 0), Vector3(0.08, fh, WALL_T + 0.06), "frame", false, yaw)
		box(pos + b * Vector3(fx, fhi - 0.04, 0), Vector3(fw, 0.08, WALL_T + 0.06), "frame", false, yaw)
		if flo > 0.3 and fh < 2.0 and _batch_glass:
			box(pos + b * Vector3(fx, flo + fh * 0.5, 0), Vector3(fw - 0.1, fh - 0.1, 0.03), "window", false, yaw)
			box(pos + b * Vector3(fx, flo + fh * 0.5, 0), Vector3(0.05, fh - 0.1, 0.06), "frame", false, yaw)
	# below / above each opening
	for o: Array in sorted:
		var cx: float = o[0]
		var w: float = o[1]
		var lo: float = o[2]
		var hi: float = o[3]
		if lo > 0.02:
			box(pos + b * Vector3(cx, lo * 0.5, 0), Vector3(w, lo, WALL_T), mat_key, true, yaw)
			box(pos + b * Vector3(cx, lo + 0.03, 0.1), Vector3(w + 0.1, 0.06, 0.2), "wood", false, yaw)  # sill
		if hi < height - 0.02:
			box(pos + b * Vector3(cx, (hi + height) * 0.5, 0), Vector3(w, height - hi, WALL_T), mat_key, true, yaw)


# ------------------------------------------------------------------------------
# Terrain and roads
# ------------------------------------------------------------------------------

func _ground() -> void:
	box(Vector3(0, -2, 0), Vector3(HALF * 2.0 + 10.0, 4.0, HALF * 2.0 + 10.0), "grass")
	# Walls at the shoreline.
	for s in [-1.0, 1.0]:
		_wall_collider(Vector3(0, 20, s * (HALF + 4.0)), Vector3(HALF * 2.0 + 20.0, 40, 1))
		_wall_collider(Vector3(s * (HALF + 4.0), 20, 0), Vector3(1, 40, HALF * 2.0 + 20.0))
	# Dirt patches
	for i in 18:
		var p := Vector3(_rng.randf_range(-160, 160), 0.01, _rng.randf_range(-160, 160))
		box(p, Vector3(_rng.randf_range(6, 16), 0.04, _rng.randf_range(6, 16)), "dirt", false, _rng.randf() * 90.0)


func _wall_collider(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)


func _road(a: Vector2, c: Vector2, width: float = 7.0) -> void:
	roads.append([a, c])
	var d := c - a
	var mid := (a + c) * 0.5
	var yaw := rad_to_deg(atan2(d.x, d.y))
	box(Vector3(mid.x, 0.02, mid.y), Vector3(width, 0.05, d.length() + width), "road", false, yaw)
	box(Vector3(mid.x, 0.01, mid.y), Vector3(width + 2.4, 0.04, d.length() + width), "gravel", false, yaw)
	var dir := d.normalized()
	var n := int(d.length() / 6.0)
	for i in n:
		var p := a + dir * (3.0 + i * 6.0)
		box(Vector3(p.x, 0.05, p.y), Vector3(0.14, 0.01, 2.6), "paint", false, yaw)
	# Street lamps and power poles along the road
	var side := Vector2(dir.y, -dir.x)
	var m := int(d.length() / 28.0)
	for i in m:
		var p := a + dir * (14.0 + i * 28.0) + side * (width * 0.5 + 1.6)
		_lamp(Vector3(p.x, 0, p.y), yaw)
		var q := a + dir * (14.0 + i * 28.0) - side * (width * 0.5 + 2.4)
		_pole(Vector3(q.x, 0, q.y), yaw)


func _roads() -> void:
	var c := Vector2(0, 0)
	_road(c, Vector2(-85, -75))
	_road(c, Vector2(90, -95))
	_road(c, Vector2(95, 85))
	_road(c, Vector2(-95, 90))
	_road(Vector2(-85, -75), Vector2(-170, -75), 6.0)
	_road(Vector2(90, -95), Vector2(95, 85), 6.0)


# ------------------------------------------------------------------------------
# Buildings
# ------------------------------------------------------------------------------

## A house you can walk into: door, windows, floor, roof. Two floors get stairs.
func house(c: Vector3, w: float, d: float, yaw: float, floors: int, wall_mat: String, roof_mat: String) -> void:
	var b := Basis.from_euler(Vector3(0, deg_to_rad(yaw), 0))
	var h := WALL_H * floors
	box(c + Vector3(0, 0.08, 0), Vector3(w, 0.16, d), "wood", true, yaw)   # floor
	var win := 1.2
	for f in floors:
		var y := f * WALL_H
		var fo: Array = []
		var bo: Array = []
		var so: Array = []
		if f == 0:
			fo.append([0.0, 1.2, 0.0, 2.2])            # front door
			bo.append([w * 0.3, 1.1, 0.0, 2.2])        # back door
		else:
			fo.append([0.0, win, 1.0, 2.2])
		fo.append([-w * 0.3, win, 1.0, 2.2])
		fo.append([w * 0.3, win, 1.0, 2.2])
		bo.append([-w * 0.25, win, 1.0, 2.2])
		so.append([0.0, win, 1.0, 2.2])
		wall(c + b * Vector3(0, y, d * 0.5), w, yaw, wall_mat, fo)
		wall(c + b * Vector3(0, y, -d * 0.5), w, yaw, wall_mat, bo)
		wall(c + b * Vector3(w * 0.5, y, 0), d - WALL_T, yaw + 90.0, wall_mat, so)
		wall(c + b * Vector3(-w * 0.5, y, 0), d - WALL_T, yaw + 90.0, wall_mat, so)
		# loot inside each floor
		loot_spots.append(to_world(c + b * Vector3(-w * 0.25, y + 0.2, -d * 0.2)))
		if f > 0 or _rng.randf() < 0.6:
			loot_spots.append(to_world(c + b * Vector3(w * 0.25, y + 0.2, d * 0.15)))
	if floors > 1:
		# Upper floor with a stair hole; stairs along the left wall.
		var hole_w := 1.3
		var slab_len := d - 4.4
		box(c + b * Vector3(0, WALL_H, -d * 0.5 + 4.4 + slab_len * 0.5), Vector3(w, 0.2, slab_len), "wood", true, yaw)
		box(c + b * Vector3(hole_w * 0.5, WALL_H, -d * 0.5 + 2.2), Vector3(w - hole_w, 0.2, 4.4), "wood", true, yaw)
		var run := 4.4
		var ang := rad_to_deg(atan2(WALL_H, run))
		box(c + b * Vector3(-w * 0.5 + hole_w * 0.5 + 0.15, WALL_H * 0.5, -d * 0.5 + 2.2), Vector3(hole_w, 0.2, sqrt(run * run + WALL_H * WALL_H)), "wood", true, yaw, Vector3(-ang, 0, 0))
	# Furniture for cover and a lived-in look.
	for f in floors:
		var y := f * WALL_H + 0.16
		var tp := c + b * Vector3(w * 0.15, y + 0.38, d * 0.05)
		box(tp, Vector3(1.4, 0.06, 0.9), "furniture", true, yaw)
		box(tp + Vector3(0, -0.2, 0), Vector3(1.2, 0.34, 0.7), "furniture", false, yaw)
		box(c + b * Vector3(w * 0.5 - 0.5, y + 0.9, -d * 0.25), Vector3(0.6, 1.8, 1.6), "furniture", true, yaw)
		if f == floors - 1:
			box(c + b * Vector3(-w * 0.25, y + 0.25, d * 0.32), Vector3(1.9, 0.5, 1.3), "fabric", true, yaw)
		else:
			box(c + b * Vector3(-w * 0.28, y + 0.42, d * 0.3), Vector3(2.0, 0.85, 0.8), "fabric", true, yaw)
	box(c + b * Vector3(w * 0.3, h + 1.6, -d * 0.2), Vector3(0.7, 2.6, 0.7), "brick", false, yaw)
	# Roof: gable look, flat walkable collider under it.
	box(c + Vector3(0, h + 0.1, 0), Vector3(w + 0.3, 0.2, d + 0.3), "concrete", true, yaw)
	var slope := 22.0
	var half_d := (d + 0.8) * 0.5
	var rl := half_d / cos(deg_to_rad(slope))
	var rise := tan(deg_to_rad(slope)) * half_d
	for s in [-1.0, 1.0]:
		box(c + b * Vector3(0, h + 0.2 + rise * 0.5, s * half_d * 0.5), Vector3(w + 0.8, 0.14, rl), roof_mat, false, yaw, Vector3(s * slope, 0, 0))
	for s in [-1.0, 1.0]:
		box(c + b * Vector3(s * w * 0.5, h + 0.2 + rise * 0.3, 0), Vector3(WALL_T, rise * 0.6, d * 0.8), wall_mat, false, yaw)
	drop_spots.append(to_world(c + b * Vector3(0, 0, d * 0.5 + 3.0)))


func _town(o: Vector3) -> void:
	pois.append({"name": "HOLLOW CREEK", "pos": o, "size": Vector2(70, 60)})
	var mats := ["plaster", "brick", "plaster_blue", "plaster"]
	for gx in 3:
		for gz in 3:
			var p := o + Vector3((gx - 1) * 22.0, 0, (gz - 1) * 20.0)
			if gx == 1 and gz == 1:
				# Town square with a fountain-like plinth
				box(p + Vector3(0, 0.02, 0), Vector3(14, 0.05, 14), "concrete", false)
				for i in 4:
					var bp := p + Vector3(-4.5 + i * 3.0, 0.25, 5.5)
					box(bp, Vector3(1.6, 0.08, 0.45), "furniture", false)
					box(bp + Vector3(0, -0.13, 0), Vector3(0.12, 0.25, 0.4), "steel", false)
				box(p + Vector3(0, 0.45, 0), Vector3(3, 0.9, 3), "concrete")
				loot_spots.append(to_world(p + Vector3(2.5, 0.2, 2.5)))
				continue
			var floors := 2 if (gx + gz) % 2 == 0 else 1
			var yaw := 0.0 if gz != 1 else 90.0
			house(p, _rng.randf_range(8, 10), _rng.randf_range(9, 11), yaw, floors, mats[(gx * 3 + gz) % mats.size()], "roof" if gx != 1 else "roof_grey")
	# Streets
	for gz in [-1, 1]:
		box(o + Vector3(0, 0.02, gz * 10.0), Vector3(70, 0.05, 5), "asphalt", false)
	box(o + Vector3(-11, 0.02, 0), Vector3(5, 0.05, 60), "asphalt", false)
	box(o + Vector3(11, 0.02, 0), Vector3(5, 0.05, 60), "asphalt", false)
	_cars(o + Vector3(0, 0, 10), 3)


func _farm(o: Vector3) -> void:
	pois.append({"name": "MILLER'S FARM", "pos": o, "size": Vector2(60, 50)})
	# Barn: big open shed with a loft
	var bw := 14.0
	var bd := 20.0
	var bh := 7.0
	var bp := o + Vector3(-10, 0, 0)
	box(bp + Vector3(0, 0.08, 0), Vector3(bw, 0.16, bd), "wood")
	wall(bp + Vector3(0, 0, bd * 0.5), bw, 0.0, "barn", [[0.0, 4.5, 0.0, 4.5]], bh)
	wall(bp + Vector3(0, 0, -bd * 0.5), bw, 0.0, "barn", [[0.0, 3.0, 0.0, 3.2]], bh)
	wall(bp + Vector3(bw * 0.5, 0, 0), bd - WALL_T, 90.0, "barn", [[-4.0, 1.4, 1.2, 2.4], [4.0, 1.4, 1.2, 2.4]], bh)
	wall(bp + Vector3(-bw * 0.5, 0, 0), bd - WALL_T, 90.0, "barn", [[-4.0, 1.4, 1.2, 2.4], [4.0, 1.4, 1.2, 2.4]], bh)
	box(bp + Vector3(0, bh + 0.1, 0), Vector3(bw + 0.4, 0.2, bd + 0.4), "barn")
	for s in [-1.0, 1.0]:
		box(bp + Vector3(s * bw * 0.27, bh + 1.6, 0), Vector3(bw * 0.58, 0.15, bd + 0.8), "roof_grey", false, 0.0, Vector3(0, 0, -s * 26.0))
	# Loft with ramp
	box(bp + Vector3(0, 3.4, -bd * 0.5 + 3.5), Vector3(bw - 0.6, 0.2, 7.0), "wood")
	box(bp + Vector3(-bw * 0.5 + 1.2, 1.7, -1.0), Vector3(1.6, 0.2, 7.3), "wood", true, 0.0, Vector3(-28, 0, 0))
	loot_spots.append(to_world(bp + Vector3(2, 3.6, -bd * 0.5 + 2.5)))
	loot_spots.append(to_world(bp + Vector3(-3, 0.2, 4)))
	loot_spots.append(to_world(bp + Vector3(4, 0.2, -2)))
	# Hay bales
	for i in 6:
		box(bp + Vector3(_rng.randf_range(-5, 5), 0.55, _rng.randf_range(-7, 7)), Vector3(1.2, 1.1, 2.2), "hay", true, _rng.randf() * 180.0)
	# Silos
	for i in 2:
		_silo(o + Vector3(8 + i * 6.5, 0, -12))
	# Farmhouse
	house(o + Vector3(14, 0, 12), 9, 10, 180.0, 2, "plaster", "roof")
	# Fences
	for i in 10:
		box(o + Vector3(-28 + i * 6, 0.6, 24), Vector3(5.6, 0.12, 0.12), "wood", false)
		box(o + Vector3(-28 + i * 6, 1.0, 24), Vector3(5.6, 0.12, 0.12), "wood", false)
		box(o + Vector3(-31 + i * 6, 0.65, 24), Vector3(0.18, 1.3, 0.18), "wood")
	for r in 8:
		box(o + Vector3(-30 + r * 2.2, 0.15, -30), Vector3(1.2, 0.3, 24), "dirt", false)
		for k in 12:
			_bushes.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.55, 0.5, 0.55)), o + Vector3(-30 + r * 2.2, 0.35, -41 + k * 2.0)))
	drop_spots.append(to_world(o + Vector3(0, 0, 18)))


func _silo(p: Vector3) -> void:
	var body := StaticBody3D.new()
	body.set_meta("surface", "metal")
	body.position = p + Vector3(0, 6, 0)
	add_child(body)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 2.6
	shape.height = 12.0
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 2.6
	cm.bottom_radius = 2.6
	cm.height = 12.0
	cm.radial_segments = 18
	mi.mesh = cm
	mi.material_override = _m["wall_metal"]
	body.add_child(mi)
	var cap := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.65
	sm.height = 2.6
	sm.radial_segments = 18
	sm.rings = 6
	cap.mesh = sm
	cap.material_override = _m["steel"]
	cap.position.y = 6.0
	body.add_child(cap)


func _warehouse(c: Vector3, w: float, d: float, yaw: float) -> void:
	var b := Basis.from_euler(Vector3(0, deg_to_rad(yaw), 0))
	var h := 7.5
	box(c + Vector3(0, 0.06, 0), Vector3(w, 0.12, d), "concrete", true, yaw)
	wall(c + b * Vector3(0, 0, d * 0.5), w, yaw, "wall_metal", [[-w * 0.25, 5.0, 0.0, 5.0], [w * 0.25, 1.2, 0.0, 2.2]], h)
	wall(c + b * Vector3(0, 0, -d * 0.5), w, yaw, "wall_metal", [[0.0, 5.0, 0.0, 5.0]], h)
	wall(c + b * Vector3(w * 0.5, 0, 0), d - WALL_T, yaw + 90.0, "wall_metal", [[0.0, 1.2, 0.0, 2.2]], h)
	wall(c + b * Vector3(-w * 0.5, 0, 0), d - WALL_T, yaw + 90.0, "wall_metal", [], h)
	box(c + Vector3(0, h + 0.1, 0), Vector3(w + 0.4, 0.2, d + 0.4), "roof_grey", true, yaw)
	# Interior catwalk with stairs
	box(c + b * Vector3(-w * 0.5 + 1.6, 3.6, 0), Vector3(3.0, 0.2, d - 2.0), "steel", true, yaw)
	var ang := rad_to_deg(atan2(3.6, 5.5))
	box(c + b * Vector3(-w * 0.5 + 4.0, 1.8, d * 0.5 - 4.5), Vector3(1.4, 0.2, sqrt(5.5 * 5.5 + 3.6 * 3.6)), "steel", true, yaw, Vector3(ang, 0, 0))
	# Shelving / crates for cover
	for i in 5:
		var p := c + b * Vector3(_rng.randf_range(-w * 0.3, w * 0.35), 0.75, _rng.randf_range(-d * 0.35, d * 0.35))
		box(p, Vector3(1.5, 1.5, 1.5), "wood", true, yaw + _rng.randf_range(-15, 15))
	loot_spots.append(to_world(c + b * Vector3(-w * 0.5 + 1.6, 3.9, -d * 0.3)))
	loot_spots.append(to_world(c + b * Vector3(-w * 0.5 + 1.6, 3.9, d * 0.2)))
	loot_spots.append(to_world(c + b * Vector3(w * 0.2, 0.2, 0)))
	loot_spots.append(to_world(c + b * Vector3(-w * 0.1, 0.2, -d * 0.3)))


func _depot(o: Vector3) -> void:
	pois.append({"name": "THE DEPOT", "pos": o, "size": Vector2(70, 60)})
	box(o + Vector3(0, 0.03, 0), Vector3(70, 0.06, 60), "concrete", false)
	_warehouse(o + Vector3(-15, 0, -10), 18, 26, 0.0)
	_warehouse(o + Vector3(18, 0, 12), 16, 22, 90.0)
	# Container stacks
	for i in 7:
		var p := o + Vector3(_rng.randf_range(-30, 30), 1.3, _rng.randf_range(15, 27))
		if i % 2 == 0:
			p = o + Vector3(_rng.randf_range(5, 30), 1.3, _rng.randf_range(-27, -12))
		var yaw := 0.0 if _rng.randf() < 0.5 else 90.0
		box(p, Vector3(2.44, 2.59, 6.06), "c0" if i % 2 == 0 else "c1", true, yaw)
		if _rng.randf() < 0.4:
			box(p + Vector3(0, 2.59, 0), Vector3(2.44, 2.59, 6.06), "c1", true, yaw + 90.0)
		loot_spots.append(to_world(p + Vector3(2.0, -1.1, 0)))
	for i in 6:
		var bp := o + Vector3(_rng.randf_range(-30, 30), 0, _rng.randf_range(-25, 5))
		for k in 3:
			_barrels.append(Transform3D(Basis.IDENTITY, bp + Vector3(k * 0.65, 0.45, (k % 2) * 0.55)))
		box(bp + Vector3(-1.4, 0.07, 0), Vector3(1.2, 0.14, 1.0), "wood", false)
		box(bp + Vector3(-1.4, 0.55, 0), Vector3(1.1, 0.8, 0.9), "wood", true)
	drop_spots.append(to_world(o + Vector3(0, 0, 0)))


func _crossroads(o: Vector3) -> void:
	pois.append({"name": "CROSSROADS", "pos": o, "size": Vector2(40, 34)})
	box(o + Vector3(0, 0.03, 0), Vector3(36, 0.06, 26), "concrete", false)
	# Canopy on pillars
	for x in [-6.0, 6.0]:
		for z in [-3.0, 3.0]:
			box(o + Vector3(x, 2.4, z), Vector3(0.4, 4.8, 0.4), "steel")
	box(o + Vector3(0, 5.0, 0), Vector3(16, 0.5, 10), "white_paint" if _m.has("white_paint") else "steel", false)
	for x in [-3.0, 3.0]:
		box(o + Vector3(x, 0.7, 0), Vector3(0.8, 1.4, 1.6), "steel")
		loot_spots.append(to_world(o + Vector3(x, 0.2, 2.2)))
	# Shop
	var sp := o + Vector3(0, 0, -12)
	box(sp + Vector3(0, 0.08, 0), Vector3(14, 0.16, 7), "concrete")
	wall(sp + Vector3(0, 0, 3.5), 14, 0.0, "plaster", [[-2.0, 1.4, 0.0, 2.3], [3.5, 3.0, 0.9, 2.4]])
	wall(sp + Vector3(0, 0, -3.5), 14, 0.0, "plaster", [])
	wall(sp + Vector3(7, 0, 0), 7 - WALL_T, 90.0, "plaster", [])
	wall(sp + Vector3(-7, 0, 0), 7 - WALL_T, 90.0, "plaster", [[0.0, 1.1, 0.0, 2.2]])
	box(sp + Vector3(0, WALL_H + 0.1, 0), Vector3(14.4, 0.2, 7.4), "concrete")
	box(sp + Vector3(2, 0.5, -1.5), Vector3(5, 1.0, 0.8), "wood")
	loot_spots.append(to_world(sp + Vector3(-3, 0.2, 0)))
	loot_spots.append(to_world(sp + Vector3(4, 0.2, 1)))
	_cars(o + Vector3(0, 0, 9), 2)
	drop_spots.append(to_world(o + Vector3(0, 0, 8)))


func _radio_hill(o: Vector3) -> void:
	pois.append({"name": "RADIO HILL", "pos": o, "size": Vector2(50, 50)})
	var h := 6.0
	box(o + Vector3(0, h * 0.5, 0), Vector3(40, h, 40), "rock")
	# Ramps up the hill on two sides
	var run := 16.0
	var ang := rad_to_deg(atan2(h, run))
	var l := sqrt(run * run + h * h)
	box(o + Vector3(0, h * 0.5, 20 + run * 0.5 - 0.5), Vector3(8, 0.6, l), "dirt", true, 0.0, Vector3(ang, 0, 0))
	box(o + Vector3(20 + run * 0.5 - 0.5, h * 0.5, 0), Vector3(8, 0.6, l), "dirt", true, 90.0, Vector3(ang, 0, 0))
	# Tower
	var tp := o + Vector3(-6, h, -6)
	for x in [-1.2, 1.2]:
		for z in [-1.2, 1.2]:
			box(tp + Vector3(x, 12, z), Vector3(0.25, 24, 0.25), "steel", false)
	for i in 8:
		box(tp + Vector3(0, 1.5 + i * 3, 0), Vector3(2.6, 0.15, 2.6), "steel", false)
	box(tp + Vector3(0, 12, 0), Vector3(2.4, 24, 2.4), "steel", true)  # collision column only
	# Bunker on the hilltop
	var bp := o + Vector3(6, h, 6)
	box(bp + Vector3(0, 0.1, 0), Vector3(10, 0.2, 8), "concrete")
	wall(bp + Vector3(0, 0, 4), 10, 0.0, "concrete", [[0.0, 1.3, 0.0, 2.2], [-3.2, 2.0, 1.4, 1.9], [3.2, 2.0, 1.4, 1.9]], 2.8)
	wall(bp + Vector3(0, 0, -4), 10, 0.0, "concrete", [[2.0, 2.0, 1.4, 1.9]], 2.8)
	wall(bp + Vector3(5, 0, 0), 8 - WALL_T, 90.0, "concrete", [], 2.8)
	wall(bp + Vector3(-5, 0, 0), 8 - WALL_T, 90.0, "concrete", [[0.0, 1.2, 0.0, 2.2]], 2.8)
	box(bp + Vector3(0, 2.95, 0), Vector3(10.6, 0.3, 8.6), "concrete")
	loot_spots.append(to_world(bp + Vector3(-2, 0.3, -1)))
	loot_spots.append(to_world(bp + Vector3(2.5, 0.3, 1.5)))
	loot_spots.append(to_world(o + Vector3(-12, h + 0.2, 10)))
	drop_spots.append(to_world(o + Vector3(0, h, 0)))


func _scatter_cabins() -> void:
	var spots := [Vector3(-150, 0, 10), Vector3(150, 0, 10), Vector3(20, 0, -150), Vector3(-20, 0, 150),
		Vector3(-140, 0, -150), Vector3(145, 0, 150), Vector3(-40, 0, 40), Vector3(45, 0, -40), Vector3(40, 0, 40)]
	for i in spots.size():
		house(spots[i], 7.0, 8.0, float(i * 37 % 4) * 90.0, 1, "plaster" if i % 2 == 0 else "brick", "roof")


func _cars(p: Vector3, n: int) -> void:
	for i in n:
		var cp := p + Vector3(-8 + i * 7.5 + _rng.randf_range(-1, 1), 0, _rng.randf_range(-1.5, 1.5))
		var yaw := _rng.randf_range(-20, 20) + (90.0 if _rng.randf() < 0.5 else 0.0)
		var col: String = ["car_red", "car_white", "car_blue"][(i + int(p.x)) % 3]
		var b := Basis.from_euler(Vector3(0, deg_to_rad(yaw), 0))
		box(cp + Vector3(0, 0.72, 0), Vector3(1.85, 0.72, 4.3), col, true, yaw)
		box(cp + b * Vector3(0, 1.32, -0.25), Vector3(1.6, 0.52, 2.2), col, false, yaw)
		box(cp + b * Vector3(0, 1.34, -0.25), Vector3(1.64, 0.4, 2.0), "window", false, yaw)
		box(cp + b * Vector3(0, 0.5, 2.17), Vector3(1.9, 0.22, 0.12), "rubber", false, yaw)
		box(cp + b * Vector3(0, 0.5, -2.17), Vector3(1.9, 0.22, 0.12), "rubber", false, yaw)
		box(cp + b * Vector3(0, 0.82, 2.16), Vector3(1.4, 0.12, 0.04), "lamp", false, yaw)
		for sx in [-0.88, 0.88]:
			for sz in [-1.35, 1.35]:
				box(cp + b * Vector3(sx, 0.34, sz), Vector3(0.24, 0.68, 0.68), "rubber", false, yaw)


# ------------------------------------------------------------------------------
# Nature
# ------------------------------------------------------------------------------

func _clear_of_pois(p: Vector3, margin: float) -> bool:
	for poi in pois:
		var c: Vector3 = poi["pos"]
		var s: Vector2 = poi["size"]
		if absf(p.x - c.x) < s.x * 0.5 + margin and absf(p.z - c.z) < s.y * 0.5 + margin:
			return false
	for r: Array in roads:
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		var q := Vector2(p.x, p.z)
		var t := clampf((q - a).dot(b - a) / maxf(0.01, (b - a).length_squared()), 0.0, 1.0)
		if q.distance_to(a + (b - a) * t) < 6.0:
			return false
	return true


func _forests() -> void:
	var centres := [Vector3(-40, 0, -140), Vector3(140, 0, -20), Vector3(-150, 0, 40), Vector3(40, 0, 140),
		Vector3(-130, 0, -10), Vector3(60, 0, -150), Vector3(150, 0, 120), Vector3(-30, 0, 100)]
	for c: Vector3 in centres:
		for i in 22:
			var p := c + Vector3(_rng.randf_range(-28, 28), 0, _rng.randf_range(-28, 28))
			if absf(p.x) > HALF - 4 or absf(p.z) > HALF - 4 or not _clear_of_pois(p, 4.0):
				continue
			_tree(p, _rng.randf_range(0.8, 1.35))
	for i in 40:
		var p := Vector3(_rng.randf_range(-170, 170), 0, _rng.randf_range(-170, 170))
		if _clear_of_pois(p, 6.0):
			_tree(p, _rng.randf_range(0.8, 1.2))


func _tree(p: Vector3, s: float) -> void:
	var xf := Transform3D(Basis.from_euler(Vector3(0, _rng.randf() * TAU, 0)).scaled(Vector3(s, s, s)), p)
	if _rng.randf() < 0.35:
		_broad.append(xf)
	else:
		_trees.append(xf)
	for k in 2:
		_bushes.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.6, 1.1)), p + Vector3(_rng.randf_range(-3, 3), 0.3, _rng.randf_range(-3, 3))))
	var body := StaticBody3D.new()
	body.set_meta("surface", "wood")
	body.position = p + Vector3(0, 2.0 * s, 0)
	add_child(body)
	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 0.3 * s
	cs.height = 4.0 * s
	col.shape = cs
	body.add_child(col)


func _build_trees() -> void:
	# Grass tufts all over the open ground (hidden on Low graphics).
	for i in 1300:
		var cp := Vector3(_rng.randf_range(-175, 175), 0, _rng.randf_range(-175, 175))
		if not _clear_of_pois(cp, 1.0):
			continue
		for k in 6:
			var p := cp + Vector3(_rng.randf_range(-1.2, 1.2), 0, _rng.randf_range(-1.2, 1.2))
			_tufts.append(Transform3D(Basis.from_euler(Vector3(0, _rng.randf() * TAU, 0)).scaled(Vector3.ONE * _rng.randf_range(0.8, 1.6)), p))
	if not _tufts.is_empty():
		var tuft := _tuft_mesh()
		var mm := _multimesh_from(tuft, _tufts, Transform3D.IDENTITY, _m["grass_tuft"])
		mm.add_to_group("far_detail")
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not _bushes.is_empty():
		var bush := SphereMesh.new()
		bush.radius = 0.8
		bush.height = 1.1
		bush.radial_segments = 8
		bush.rings = 4
		_multimesh_from(bush, _bushes, Transform3D.IDENTITY, _m["leaves_broad"])
	if not _broad.is_empty():
		var trunk2 := CylinderMesh.new()
		trunk2.top_radius = 0.2
		trunk2.bottom_radius = 0.32
		trunk2.height = 4.0
		trunk2.radial_segments = 6
		trunk2.rings = 1
		var ball := SphereMesh.new()
		ball.radius = 2.2
		ball.height = 3.6
		ball.radial_segments = 10
		ball.rings = 5
		_multimesh_from(trunk2, _broad, Transform3D(Basis.IDENTITY, Vector3(0, 2.0, 0)), _m["bark"])
		_multimesh_from(ball, _broad, Transform3D(Basis.IDENTITY, Vector3(0, 4.8, 0)), _m["leaves_broad"])
		_multimesh_from(ball, _broad, Transform3D(Basis.IDENTITY.scaled(Vector3(0.7, 0.7, 0.7)), Vector3(1.1, 5.9, 0.6)), _m["leaves_broad"])
	if not _barrels.is_empty():
		var bar := CylinderMesh.new()
		bar.top_radius = 0.3
		bar.bottom_radius = 0.3
		bar.height = 0.9
		bar.radial_segments = 12
		bar.rings = 1
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.2, 0.32, 0.5)
		bm.roughness = 0.5
		bm.metallic = 0.4
		_multimesh_from(bar, _barrels, Transform3D.IDENTITY, bm)
		for t in _barrels:
			var body := StaticBody3D.new()
			body.set_meta("surface", "metal")
			body.position = t.origin
			add_child(body)
			var col := CollisionShape3D.new()
			var cs := CylinderShape3D.new()
			cs.radius = 0.3
			cs.height = 0.9
			col.shape = cs
			body.add_child(col)
	if _trees.is_empty():
		return
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.18
	trunk.bottom_radius = 0.3
	trunk.height = 5.0
	trunk.radial_segments = 6
	trunk.rings = 1
	var crown := CylinderMesh.new()   # cone layers = pine tree
	crown.top_radius = 0.0
	crown.bottom_radius = 2.2
	crown.height = 4.0
	crown.radial_segments = 8
	crown.rings = 1
	_multimesh(trunk, Transform3D(Basis.IDENTITY, Vector3(0, 2.5, 0)), _m["bark"])
	_multimesh(crown, Transform3D(Basis.IDENTITY, Vector3(0, 4.5, 0)), _m["leaves"])
	_multimesh(crown, Transform3D(Basis.IDENTITY.scaled(Vector3(0.75, 0.8, 0.75)), Vector3(0, 6.8, 0)), _m["leaves"])


func _tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var a := float(k) * PI / 4.0 + 0.3
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x) * 0.06
		var lean := dir * 0.12
		st.set_normal(Vector3.UP)
		st.add_vertex(-side)
		st.add_vertex(side)
		st.add_vertex(lean + Vector3(0, 0.45 + 0.1 * float(k % 2), 0))
	st.generate_normals()
	return st.commit()


func _multimesh_from(mesh: Mesh, xforms: Array[Transform3D], local: Transform3D, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i] * local)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)
	return mmi


func _lamp(p: Vector3, yaw: float) -> void:
	box(p + Vector3(0, 3.0, 0), Vector3(0.14, 6.0, 0.14), "steel", true)
	var b := Basis.from_euler(Vector3(0, deg_to_rad(yaw + 90.0), 0))
	box(p + b * Vector3(0, 5.95, 0.7), Vector3(0.1, 0.1, 1.4), "steel", false, yaw + 90.0)
	box(p + b * Vector3(0, 5.85, 1.35), Vector3(0.35, 0.12, 0.6), "lamp", false, yaw + 90.0)


func _pole(p: Vector3, yaw: float) -> void:
	box(p + Vector3(0, 4.5, 0), Vector3(0.24, 9.0, 0.24), "wood", true)
	box(p + Vector3(0, 8.4, 0), Vector3(1.8, 0.14, 0.14), "wood", false, yaw + 90.0)


func _multimesh(mesh: Mesh, local: Transform3D, mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = _trees.size()
	for i in _trees.size():
		mm.set_instance_transform(i, _trees[i] * local)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)


func _rocks() -> void:
	for i in 45:
		var p := Vector3(_rng.randf_range(-170, 170), 0, _rng.randf_range(-170, 170))
		if not _clear_of_pois(p, 3.0):
			continue
		var s := Vector3(_rng.randf_range(1.2, 3.5), _rng.randf_range(0.8, 2.2), _rng.randf_range(1.2, 3.0))
		box(p + Vector3(0, s.y * 0.35, 0), s, "rock", true, _rng.randf() * 180.0, Vector3(_rng.randf_range(-12, 12), 0, _rng.randf_range(-12, 12)))


func _sea() -> void:
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1400, 1400)
	sea.mesh = pm
	sea.position = Vector3(0, -0.6, 0)
	pm.subdivide_width = 64
	pm.subdivide_depth = 64
	var wm := ShaderMaterial.new()
	wm.shader = load("res://game/water.gdshader")
	wm.set_shader_parameter("noise_normal", world.get("_tex_normal"))
	wm.set_shader_parameter("noise_macro", world.get("_tex_macro"))
	wm.set_shader_parameter("shallow_color", Color(0.07, 0.2, 0.22))
	sea.material_override = wm
	add_child(sea)
	# Beach strip around the island
	for s in [-1.0, 1.0]:
		box(Vector3(0, -0.3, s * (HALF + 2.5)), Vector3(HALF * 2.0 + 12.0, 0.6, 5.0), "dirt", false)
		box(Vector3(s * (HALF + 2.5), -0.3, 0), Vector3(5.0, 0.6, HALF * 2.0 + 12.0), "dirt", false)


# ------------------------------------------------------------------------------
# Navigation
# ------------------------------------------------------------------------------

func _bake_nav() -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "BRNavigation"
	add_child(_nav_region)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.35
	nm.cell_height = 0.25
	nm.agent_radius = 0.7   # must be a whole number of cells (2 x 0.35), or Godot rounds it up and warns
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF, -1, -HALF), Vector3(HALF * 2.0, 30, HALF * 2.0))
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, source, self)
	NavigationServer3D.bake_from_source_geometry_data_async(nm, source, func() -> void:
		call_deferred("_apply_nav", nm)
	)


func _apply_nav(nm: NavigationMesh) -> void:
	preload("res://game/ai/nav_prune.gd").prune(nm)
	_nav_region.navigation_mesh = nm
	NavigationServer3D.region_set_navigation_mesh(_nav_region.get_rid(), nm)
	nav_ready = true
