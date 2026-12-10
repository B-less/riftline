extends Node3D
## HopeLite: a small sunlit old-town square built for 1v1 duels.
## 30 x 50 m, point-symmetric (each half is the other turned 180 degrees), so
## both players get the same routes:
##   - a shaded spawn terrace with a canopy and three ramps down
##   - a stone fountain in the middle of the square (low cover)
##   - a little shop on one lane (close quarters, doors and windows)
##   - a covered market arcade on the other lane (stalls and crates)
##   - crates, a hand cart, planters and low walls in between
## Everything is merged per material (about a dozen draw calls).

const PortWorld := preload("res://game/port_world.gd")

const ORIGIN := Vector3(0.0, 0.0, -1600.0)
const HALF_X := 15.5
const HALF_Z := 25.5
const FACADE_H := 6.2

var world: Node
var spawn_spots: Array[Vector3] = []   # world space
var nav_ready := false

var _m: Dictionary = {}
var _batches: Dictionary = {}     # material -> items
var _bodies: Dictionary = {}      # surface tag -> StaticBody3D
var _nav_region: NavigationRegion3D
var _rng := RandomNumberGenerator.new()


func build() -> void:
	position = ORIGIN
	add_to_group("rl_bake_map")
	_rng.seed = 1717
	_materials()
	_ground()
	_facades()
	_fountain()
	for s in [1.0, -1.0]:
		_half(s)
	_flush()
	_details()
	_bake_nav()


func to_world(p: Vector3) -> Vector3:
	return ORIGIN + p


# ------------------------------------------------------------------------------
# Materials
# ------------------------------------------------------------------------------

func _materials() -> void:
	var wm: Dictionary = world.get("mats")
	_m["wood"] = wm["wood"]
	_m["glass"] = wm["glass"]
	_m["steel"] = wm["steel_grey"]
	_m["paving"] = world.call("_surface", 0, {
		"base_color": Color(0.66, 0.6, 0.52), "base_color_b": Color(0.58, 0.52, 0.45),
		"roughness_base": 0.88, "bump_strength": 0.5, "dirt_amount": 0.25, "slab_size": 1.1, "tex_scale": 0.6,
	})
	_m["stone"] = world.call("_surface", 0, {
		"base_color": Color(0.74, 0.7, 0.62), "base_color_b": Color(0.66, 0.62, 0.55),
		"roughness_base": 0.85, "bump_strength": 0.7, "dirt_amount": 0.35, "tex_scale": 0.9,
	})
	_m["cream"] = world.call("_surface", 7, {
		"base_color": Color(0.88, 0.82, 0.69), "base_color_b": Color(0.82, 0.76, 0.63),
		"wear_color": Color(0.62, 0.4, 0.3), "dirt_amount": 0.35, "bump_strength": 0.35,
	})
	_m["terra"] = world.call("_surface", 7, {
		"base_color": Color(0.8, 0.5, 0.36), "base_color_b": Color(0.74, 0.45, 0.32),
		"wear_color": Color(0.85, 0.78, 0.66), "dirt_amount": 0.35, "bump_strength": 0.35,
	})
	_m["sky"] = world.call("_surface", 7, {
		"base_color": Color(0.55, 0.7, 0.74), "base_color_b": Color(0.5, 0.64, 0.68),
		"wear_color": Color(0.86, 0.8, 0.68), "dirt_amount": 0.35, "bump_strength": 0.35,
	})
	_m["roof"] = world.call("_surface", 8, {
		"base_color": Color(0.66, 0.3, 0.18), "base_color_b": Color(0.56, 0.25, 0.15),
		"dirt_amount": 0.25, "bump_strength": 0.5,
	})
	_m["brick"] = world.call("_surface", 6, {
		"base_color": Color(0.62, 0.32, 0.22), "base_color_b": Color(0.7, 0.4, 0.28),
		"wear_color": Color(0.78, 0.74, 0.66), "dirt_amount": 0.3, "bump_strength": 0.4,
	})
	_m["shutter"] = world.call("_surface", 4, {
		"base_color": Color(0.16, 0.42, 0.44), "base_color_b": Color(0.13, 0.36, 0.38), "dirt_amount": 0.2,
	})
	_m["crate"] = world.call("_surface", 4, {
		"base_color": Color(0.6, 0.45, 0.28), "base_color_b": Color(0.52, 0.38, 0.23), "edge_wear": 0.4,
	})
	var win := StandardMaterial3D.new()
	win.albedo_color = Color(0.1, 0.13, 0.16)
	win.metallic = 0.6
	win.roughness = 0.1
	_m["window"] = win
	_m["cloth_a"] = _cloth(Color(0.85, 0.3, 0.22))
	_m["cloth_b"] = _cloth(Color(0.95, 0.78, 0.35))
	_m["cloth_c"] = _cloth(Color(0.22, 0.55, 0.6))
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.3, 0.5, 0.2)
	leaf.roughness = 0.9
	_m["leaf"] = leaf
	var water := StandardMaterial3D.new()
	water.albedo_color = Color(0.2, 0.48, 0.55)
	water.metallic = 0.3
	water.roughness = 0.05
	_m["water"] = water
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1.0, 0.85, 0.55)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.8, 0.5)
	lamp.emission_energy_multiplier = 1.6
	_m["lamp"] = lamp
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.12, 0.12, 0.13)
	iron.metallic = 0.6
	iron.roughness = 0.5
	_m["iron"] = iron


func _cloth(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _tag(k: String) -> String:
	if k in ["wood", "crate", "shutter"]:
		return "wood"
	if k in ["steel", "iron"]:
		return "metal"
	return "concrete"


# ------------------------------------------------------------------------------
# Box helpers
# ------------------------------------------------------------------------------

## Box with its centre at pos (local map space). rot in degrees.
func box(pos: Vector3, size: Vector3, k: String, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> void:
	_box_b(Basis.from_euler(rot * (PI / 180.0)), pos, size, k, collide)


func _box_b(b: Basis, pos: Vector3, size: Vector3, k: String, collide: bool) -> void:
	var mat: Material = _m[k]
	if not _batches.has(mat):
		_batches[mat] = []
	(_batches[mat] as Array).append([Transform3D(b.scaled_local(size), pos), size])
	if collide:
		var tag := _tag(k)
		if not _bodies.has(tag):
			var body := StaticBody3D.new()
			body.set_meta("surface", tag)
			add_child(body)
			_bodies[tag] = body
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		col.transform = Transform3D(b, pos)
		(_bodies[tag] as StaticBody3D).add_child(col)
		PortWorld.add_occluder(self, Transform3D(b, pos), size)


## Box placed in one half of the map: s = 1 as written, s = -1 turned 180 degrees.
func sbox(s: float, pos: Vector3, size: Vector3, k: String, collide: bool = true, rot: Vector3 = Vector3.ZERO) -> void:
	var turn := Basis(Vector3.UP, 0.0 if s > 0.0 else PI)
	_box_b(turn * Basis.from_euler(rot * (PI / 180.0)), turn * pos, size, k, collide)


## Walkable ramp from `low` (on the ground) up to `high`, in one half.
func ramp(s: float, low: Vector3, high: Vector3, width: float, k: String = "stone") -> void:
	var turn := Basis(Vector3.UP, 0.0 if s > 0.0 else PI)
	var a := turn * low
	var c := turn * high
	var dir := (c - a).normalized()
	var b := Basis.looking_at(dir, Vector3.UP)
	var th := 0.3
	var len := a.distance_to(c) + 0.15
	_box_b(b, (a + c) * 0.5 - b.y * th * 0.5, Vector3(width, th, len), k, true)


## Wall along local X at `pos` (centre bottom) with openings [centre, width, bottom, top].
func wall(s: float, pos: Vector3, length: float, yaw: float, k: String, height: float, openings: Array = []) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(yaw))
	var xs: Array = [-length * 0.5]
	var sorted := openings.duplicate()
	sorted.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	for o: Array in sorted:
		xs.append(float(o[0]) - float(o[1]) * 0.5)
		xs.append(float(o[0]) + float(o[1]) * 0.5)
	xs.append(length * 0.5)
	for i in range(0, xs.size(), 2):
		var x0: float = xs[i]
		var x1: float = xs[i + 1]
		if x1 - x0 > 0.02:
			sbox(s, pos + b * Vector3((x0 + x1) * 0.5, height * 0.5, 0), Vector3(x1 - x0, height, 0.3), k, true, Vector3(0, yaw, 0))
	for o: Array in sorted:
		var cx: float = o[0]
		var w: float = o[1]
		var lo: float = o[2]
		var hi: float = o[3]
		if lo > 0.02:
			sbox(s, pos + b * Vector3(cx, lo * 0.5, 0), Vector3(w, lo, 0.3), k, true, Vector3(0, yaw, 0))
			sbox(s, pos + b * Vector3(cx, lo + 0.04, 0), Vector3(w + 0.16, 0.08, 0.42), "stone", false, Vector3(0, yaw, 0))
		if hi < height - 0.02:
			sbox(s, pos + b * Vector3(cx, (hi + height) * 0.5, 0), Vector3(w, height - hi, 0.3), k, true, Vector3(0, yaw, 0))
		# stone frame
		sbox(s, pos + b * Vector3(cx, hi + 0.06, 0), Vector3(w + 0.24, 0.12, 0.38), "stone", false, Vector3(0, yaw, 0))


func _flush() -> void:
	for mat: Material in _batches.keys():
		var mi := MeshInstance3D.new()
		mi.mesh = PortWorld.build_box_mesh(_batches[mat])
		mi.material_override = PortWorld.merged_material(mat)
		add_child(mi)
	_batches.clear()


# ------------------------------------------------------------------------------
# Layout
# ------------------------------------------------------------------------------

func _ground() -> void:
	box(Vector3(0, -0.5, 0), Vector3(HALF_X * 2.0 + 2.0, 1.0, HALF_Z * 2.0 + 2.0), "paving")
	# Darker stone band around the fountain.
	box(Vector3(0, 0.005, 0), Vector3(9.0, 0.01, 9.0), "stone", false)
	box(Vector3(0, 0.006, 0), Vector3(9.0, 0.01, 9.0), "stone", false, Vector3(0, 45, 0))
	# Tall invisible walls so nobody leaves the square.
	for sx in [-1.0, 1.0]:
		_collider(Vector3(sx * (HALF_X + 0.6), 15.0, 0), Vector3(1.0, 30.0, HALF_Z * 2.0 + 4.0))
	for sz in [-1.0, 1.0]:
		_collider(Vector3(0, 15.0, sz * (HALF_Z + 0.6)), Vector3(HALF_X * 2.0 + 4.0, 30.0, 1.0))
	# Wide visual ground outside (seen through gaps and from the terraces).
	var outer := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(260, 260)
	outer.mesh = pm
	outer.position = Vector3(0, -0.03, 0)
	outer.material_override = _m["paving"]
	add_child(outer)


func _collider(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)


## The houses that close the square: plastered walls, windows with shutters,
## balconies, cornices and tiled roofs.
func _facades() -> void:
	var cols := ["cream", "terra", "cream", "sky", "terra", "cream", "sky", "cream"]
	var ci := 0
	# Long sides (x = +-HALF_X), sections along z.
	for sx in [-1.0, 1.0]:
		var z := -HALF_Z
		while z < HALF_Z - 0.1:
			var w := minf(6.4, HALF_Z - z)
			var k: String = cols[ci % cols.size()]
			ci += 1
			var h := FACADE_H + float(ci % 3) * 0.7
			var c := Vector3(sx * (HALF_X + 0.4), h * 0.5, z + w * 0.5)
			box(c, Vector3(0.8, h, w), k)
			_roof_x(sx, c.z, w, h)
			for wz in [z + w * 0.28, z + w * 0.72]:
				for wy in [1.9, 4.4]:
					if wy == 1.9 and ci % 2 == 0:
						continue
					_window(Vector3(sx * HALF_X, wy, wz), sx)
			if ci % 3 == 1:
				_balcony(Vector3(sx * HALF_X, 3.3, z + w * 0.5), sx)
			z += w
	# Short sides behind the spawn terraces (z = +-HALF_Z), sections along x.
	for sz in [-1.0, 1.0]:
		var x := -HALF_X
		while x < HALF_X - 0.1:
			var w := minf(7.75, HALF_X - x)
			var k: String = cols[ci % cols.size()]
			ci += 1
			var h := FACADE_H + 1.4 + float(ci % 2) * 0.8
			var c := Vector3(x + w * 0.5, h * 0.5, sz * (HALF_Z + 0.4))
			box(c, Vector3(w, h, 0.8), k)
			box(Vector3(c.x, h + 0.12, c.z), Vector3(w + 0.1, 0.24, 1.3), "stone", false)
			box(Vector3(c.x, h + 0.9, c.z + sz * 1.3), Vector3(w + 0.1, 0.18, 3.6), "roof", false, Vector3(sz * 24.0, 0, 0))
			for wx in [x + w * 0.3, x + w * 0.7]:
				_window(Vector3(wx, 5.0, sz * HALF_Z), 0.0, sz)
			x += w


func _roof_x(sx: float, z: float, w: float, h: float) -> void:
	box(Vector3(sx * (HALF_X + 0.3), h + 0.12, z), Vector3(1.4, 0.24, w + 0.05), "stone", false)
	box(Vector3(sx * (HALF_X + 1.55), h + 0.85, z), Vector3(3.4, 0.18, w + 0.05), "roof", false, Vector3(0, 0, -sx * 24.0))


## Window on a facade. sx: facing for long sides (+-1), or sz for short sides.
func _window(p: Vector3, sx: float, sz: float = 0.0) -> void:
	if sz == 0.0:
		box(p + Vector3(-sx * 0.02, 0, 0), Vector3(0.06, 1.3, 0.9), "window", false)
		box(p + Vector3(-sx * 0.04, -0.72, 0), Vector3(0.22, 0.1, 1.1), "stone", false)
		box(p + Vector3(-sx * 0.04, 0.72, 0), Vector3(0.14, 0.12, 1.1), "stone", false)
		for s in [-1.0, 1.0]:
			box(p + Vector3(-sx * 0.06, 0, s * 0.72), Vector3(0.05, 1.35, 0.5), "shutter", false, Vector3(0, s * sx * 18.0, 0))
	else:
		box(p + Vector3(0, 0, -sz * 0.02), Vector3(0.9, 1.3, 0.06), "window", false)
		box(p + Vector3(0, -0.72, -sz * 0.04), Vector3(1.1, 0.1, 0.22), "stone", false)
		for s in [-1.0, 1.0]:
			box(p + Vector3(s * 0.72, 0, -sz * 0.06), Vector3(0.5, 1.35, 0.05), "shutter", false)


func _balcony(p: Vector3, sx: float) -> void:
	box(p + Vector3(-sx * 0.55, 0, 0), Vector3(1.1, 0.14, 2.6), "stone", false)
	box(p + Vector3(-sx * 1.05, 0.5, 0), Vector3(0.05, 0.9, 2.6), "iron", false)
	for i in 7:
		box(p + Vector3(-sx * 1.05, 0.45, -1.2 + i * 0.4), Vector3(0.04, 0.9, 0.04), "iron", false)
	box(p + Vector3(-sx * 0.02, 1.15, 0), Vector3(0.06, 2.1, 1.0), "window", false)
	box(p + Vector3(-sx * 0.9, 1.0, 0.6), Vector3(0.5, 0.35, 0.5), "leaf", false)


func _fountain() -> void:
	# Octagonal basin (8-sided cylinder) with 8 rim stones on top.
	var apothem := 2.3
	_octagon(Vector3(0, 0.38, 0), apothem, 0.76, "stone", true)
	var side := 2.0 * apothem * tan(deg_to_rad(22.5))
	for i in 8:
		var a := float(i) * PI / 4.0
		var d := Vector3(sin(a), 0, cos(a))
		box(d * (apothem - 0.1) + Vector3(0, 0.82, 0), Vector3(side + 0.05, 0.16, 0.5), "stone", false, Vector3(0, rad_to_deg(a), 0))
	_octagon(Vector3(0, 0.77, 0), apothem - 0.3, 0.02, "water", false)
	# Pedestal, bowl and finial.
	box(Vector3(0, 1.4, 0), Vector3(0.8, 1.3, 0.8), "stone", true)
	box(Vector3(0, 1.4, 0), Vector3(0.8, 1.3, 0.8), "stone", false, Vector3(0, 45, 0))
	_octagon(Vector3(0, 2.1, 0), 0.95, 0.22, "stone", true)
	_octagon(Vector3(0, 2.22, 0), 0.75, 0.03, "water", false)
	box(Vector3(0, 2.55, 0), Vector3(0.3, 0.7, 0.3), "stone", false)
	box(Vector3(0, 2.98, 0), Vector3(0.42, 0.2, 0.42), "stone", false, Vector3(0, 45, 0))


## Eight-sided slab (centre pos, apothem, height).
func _octagon(pos: Vector3, apothem: float, h: float, k: String, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	var r := apothem / cos(deg_to_rad(22.5))
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	mi.position = pos
	mi.rotation.y = deg_to_rad(22.5)
	mi.material_override = _m[k]
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		body.set_meta("surface", _tag(k))
		body.position = pos
		add_child(body)
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = apothem
		shape.height = h
		col.shape = shape
		body.add_child(col)


## One half of the square (s = -1 is the same half turned around).
func _half(s: float) -> void:
	# --- Spawn terrace with canopy ------------------------------------------
	sbox(s, Vector3(0, 0.45, 22.75), Vector3(16.0, 0.9, 5.5), "stone")
	sbox(s, Vector3(0, 0.92, 20.05), Vector3(16.0, 0.06, 0.2), "stone", false)
	ramp(s, Vector3(0, 0.0, 16.6), Vector3(0, 0.9, 20.0), 2.8)
	for sx in [-1.0, 1.0]:
		ramp(s, Vector3(sx * 11.4, 0.0, 22.75), Vector3(sx * 8.0, 0.9, 22.75), 5.5)
		# parapets either side of the middle ramp
		sbox(s, Vector3(sx * 4.8, 1.2, 20.2), Vector3(6.2, 0.6, 0.35), "cream")
		sbox(s, Vector3(sx * 4.8, 1.53, 20.2), Vector3(6.3, 0.08, 0.45), "stone", false)
		for cx in [2.4, 7.6]:
			sbox(s, Vector3(sx * cx, 2.4, 20.6), Vector3(0.36, 3.0, 0.36), "stone")
	sbox(s, Vector3(0, 3.98, 22.85), Vector3(16.6, 0.16, 5.3), "wood", false)
	sbox(s, Vector3(0, 4.12, 22.9), Vector3(16.8, 0.14, 5.5), "roof", false, Vector3(-8, 0, 0))
	sbox(s, Vector3(0, 3.82, 20.55), Vector3(16.6, 0.2, 0.3), "wood", false)
	for lx in [-5.0, 0.0, 5.0]:
		sbox(s, Vector3(lx, 3.72, 22.5), Vector3(0.3, 0.12, 0.3), "lamp", false)
	# crates in the front corners of the spawn area
	for sx in [-1.0, 1.0]:
		sbox(s, Vector3(sx * 14.3, 0.6, 18.0), Vector3(1.2, 1.2, 1.2), "crate")
		sbox(s, Vector3(sx * 14.4, 0.5, 16.7), Vector3(1.0, 1.0, 1.0), "crate", true, Vector3(0, 20, 0))
	# --- Shop on the +x lane ----------------------------------------------------
	var h := 3.4
	wall(s, Vector3(9.0, 0, 9.5), 7.0, 90.0, "terra", h, [[-2.0, 1.3, 1.0, 2.0], [0.0, 1.4, 0.0, 2.3], [2.0, 1.3, 1.0, 2.0]])
	wall(s, Vector3(12.25, 0, 13.0), 6.5, 0.0, "terra", h, [[-0.2, 1.6, 0.0, 2.3]])
	wall(s, Vector3(12.25, 0, 6.0), 6.5, 0.0, "terra", h, [[-1.7, 1.2, 1.0, 2.0], [0.9, 1.6, 0.0, 2.3]])
	sbox(s, Vector3(12.3, h + 0.1, 9.5), Vector3(6.9, 0.2, 7.4), "stone")
	sbox(s, Vector3(12.3, h + 0.35, 9.5), Vector3(7.1, 0.3, 7.6), "brick", false)
	sbox(s, Vector3(13.9, 0.5, 9.5), Vector3(0.8, 1.0, 3.6), "wood")          # counter
	sbox(s, Vector3(15.0, 1.2, 9.5), Vector3(0.5, 2.4, 4.4), "crate")         # shelves
	sbox(s, Vector3(10.0, 0.4, 12.2), Vector3(0.8, 0.8, 0.8), "crate", true, Vector3(0, 15, 0))
	sbox(s, Vector3(8.45, 2.65, 9.5), Vector3(0.9, 0.06, 2.2), "cloth_c", false, Vector3(0, 0, -18))
	sbox(s, Vector3(12.05, 2.65, 13.45), Vector3(2.2, 0.06, 0.9), "cloth_b", false, Vector3(18, 0, 0))
	# --- Market arcade on the -x lane --------------------------------------------
	for z in [3.2, 6.8, 10.4, 14.0]:
		sbox(s, Vector3(-10.4, 1.55, z), Vector3(0.4, 3.1, 0.4), "stone")
	sbox(s, Vector3(-12.95, 3.2, 8.6), Vector3(5.5, 0.2, 11.6), "stone", false)
	sbox(s, Vector3(-12.95, 3.42, 8.6), Vector3(5.7, 0.2, 11.8), "roof", false, Vector3(0, 0, 6))
	sbox(s, Vector3(-10.4, 2.95, 8.6), Vector3(0.45, 0.3, 11.6), "stone", false)
	var cloth := ["cloth_a", "cloth_b"]
	for i in 2:
		var z := 5.0 + float(i) * 7.0
		sbox(s, Vector3(-13.0, 0.5, z), Vector3(1.0, 1.0, 2.6), "wood")
		sbox(s, Vector3(-13.0, 1.04, z), Vector3(1.1, 0.08, 2.7), "crate", false)
		sbox(s, Vector3(-12.3, 2.35, z), Vector3(1.6, 0.05, 2.9), cloth[i], false, Vector3(0, 0, 16))
		for dz in [-1.3, 1.3]:
			sbox(s, Vector3(-11.6, 1.2, z + dz), Vector3(0.08, 2.4, 0.08), "wood", false)
	sbox(s, Vector3(-14.6, 0.55, 8.6), Vector3(1.1, 1.1, 1.1), "crate")
	sbox(s, Vector3(-14.7, 1.65, 8.4), Vector3(0.9, 1.1, 0.9), "crate", true, Vector3(0, 25, 0))
	# --- Cover in the square ----------------------------------------------------
	sbox(s, Vector3(-4.6, 0.55, 6.6), Vector3(4.0, 1.1, 0.45), "brick")
	sbox(s, Vector3(-4.6, 1.14, 6.6), Vector3(4.2, 0.08, 0.6), "stone", false)
	sbox(s, Vector3(4.4, 0.6, 9.2), Vector3(1.2, 1.2, 1.2), "crate")
	sbox(s, Vector3(5.65, 0.6, 9.5), Vector3(1.2, 1.2, 1.2), "crate", true, Vector3(0, 12, 0))
	sbox(s, Vector3(4.9, 1.8, 9.3), Vector3(1.15, 1.15, 1.15), "crate", true, Vector3(0, -8, 0))
	# hand cart
	sbox(s, Vector3(6.6, 0.85, 2.6), Vector3(1.3, 0.55, 2.2), "wood", true, Vector3(0, 30, 0))
	sbox(s, Vector3(6.6, 0.4, 2.6), Vector3(1.6, 0.8, 0.2), "iron", false, Vector3(0, 30, 0))
	# planter with a small tree
	sbox(s, Vector3(-1.6, 0.4, 12.6), Vector3(2.6, 0.8, 1.3), "stone")
	sbox(s, Vector3(-1.6, 0.82, 12.6), Vector3(2.3, 0.06, 1.0), "leaf", false)
	_tree(s, Vector3(-2.3, 0.8, 12.6), 1.0)
	_tree(s, Vector3(-0.9, 0.8, 12.6), 0.8)
	# barrels by the shop
	for bz in [5.0, 4.2]:
		sbox(s, Vector3(8.3, 0.5, bz), Vector3(0.65, 1.0, 0.65), "steel")
	# lamp posts
	for lp in [Vector3(-6.5, 0, 3.4), Vector3(3.2, 0, 15.0)]:
		sbox(s, lp + Vector3(0, 1.6, 0), Vector3(0.14, 3.2, 0.14), "iron")
		sbox(s, lp + Vector3(0, 3.3, 0), Vector3(0.32, 0.36, 0.32), "lamp", false)
		sbox(s, lp + Vector3(0, 3.52, 0), Vector3(0.42, 0.08, 0.42), "iron", false)
	# Spawn spots on the terrace and at its feet.
	var turn := Basis(Vector3.UP, 0.0 if s > 0.0 else PI)
	for p in [Vector3(-5.0, 1.0, 23.2), Vector3(5.0, 1.0, 23.2), Vector3(0.0, 1.0, 23.8),
			Vector3(-12.8, 0.1, 20.5), Vector3(12.8, 0.1, 20.5)]:
		spawn_spots.append(ORIGIN + turn * p)


func _tree(s: float, p: Vector3, k: float) -> void:
	sbox(s, p + Vector3(0, 0.9 * k, 0), Vector3(0.14, 1.8 * k, 0.14), "wood", false)
	sbox(s, p + Vector3(0, 2.0 * k, 0), Vector3(1.1, 0.9, 1.1) * k, "leaf", false, Vector3(0, 20, 0))
	sbox(s, p + Vector3(0, 2.4 * k, 0), Vector3(0.8, 0.7, 0.8) * k, "leaf", false, Vector3(0, 55, 0))


## Name sign, string lights and hanging flags (no collision).
func _details() -> void:
	for s in [1.0, -1.0]:
		var sign := Label3D.new()
		sign.text = "HOPELITE"
		sign.font_size = 150
		sign.pixel_size = 0.006
		sign.outline_size = 18
		sign.modulate = Color(1.0, 0.9, 0.65)
		sign.outline_modulate = Color(0.25, 0.12, 0.06)
		sign.shaded = false
		var turn := Basis(Vector3.UP, 0.0 if s > 0.0 else PI)
		# Label3D reads from its +Z side: turn it to face into the square.
		sign.transform = Transform3D(turn * Basis(Vector3.UP, PI), turn * Vector3(0, 4.25, 20.36))
		add_child(sign)
	# Bunting across the square between the facades.
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var flag := PrismMesh.new()
	flag.size = Vector3(0.35, 0.42, 0.01)
	mm.mesh = flag
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	var palette := [Color(0.9, 0.3, 0.22), Color(0.97, 0.8, 0.35), Color(0.22, 0.58, 0.62), Color(0.95, 0.95, 0.9)]
	for z in [-14.0, -4.0, 4.0, 14.0]:
		var n := 34
		for i in n:
			var t := float(i) / float(n - 1)
			var x := lerpf(-HALF_X, HALF_X, t)
			var y := 5.6 - sin(t * PI) * 1.1
			xf.append(Transform3D(Basis(Vector3.RIGHT, PI), Vector3(x, y - 0.2, z + sin(t * 9.0) * 0.2)))
			cols.append(palette[i % palette.size()])
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var fm := StandardMaterial3D.new()
	fm.vertex_color_use_as_albedo = true
	fm.roughness = 0.9
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	mmi.material_override = fm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	# A distant skyline over the rooftops.
	var sky := MeshInstance3D.new()
	var sm := ArrayMesh.new()
	var items: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 26:
		var a := float(i) / 26.0 * TAU
		var r := rng.randf_range(80.0, 115.0)
		var hh := rng.randf_range(14.0, 30.0)
		var p := Vector3(sin(a) * r * 0.75, hh * 0.5, cos(a) * r)
		items.append([Transform3D(Basis(Vector3.UP, a).scaled_local(Vector3(rng.randf_range(8, 14), hh, 8)), p), Vector3(10, hh, 8)])
	sm = PortWorld.build_box_mesh(items)
	sky.mesh = sm
	sky.material_override = PortWorld.merged_material(_m["stone"])
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky.add_to_group("far_detail")
	add_child(sky)


# ------------------------------------------------------------------------------
# Navigation
# ------------------------------------------------------------------------------

func _bake_nav() -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "HopeNavigation"
	add_child(_nav_region)
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.cell_size = 0.25
	nm.cell_height = 0.25   # must match the navigation map
	nm.agent_radius = 0.5   # whole number of cells (2 x 0.25)
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF_X, -1, -HALF_Z), Vector3(HALF_X * 2.0, 8, HALF_Z * 2.0))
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
