extends RefCounted

const PortWorld := preload("res://game/port_world.gd")
## Builds the procedural first-person weapons and gloved hands.
## Coordinates: metres, gun points down -Z, +Y up, +X right.
## Every model returns {"root", "parts", "markers"}; animated parts are
## "body", "mag", "bolt" (charging handle or pistol slide), "lh", "rh".

var world: Node  # PortWorld, for shared noise textures
var m: Dictionary = {}


func _init(p_world: Node) -> void:
	world = p_world
	m["metal"] = world.make_weapon_material(2, {
		"base_color": Color(0.11, 0.115, 0.12), "base_color_b": Color(0.09, 0.095, 0.1),
		"metallic_base": 0.75, "roughness_base": 0.42, "edge_wear": 0.3, "edge_width": 0.0022,
		"wear_color": Color(0.34, 0.34, 0.35), "wear_metallic": 1.0, "local_scale": 9.0,
	})
	m["polymer"] = world.make_weapon_material(0, {
		"base_color": Color(0.085, 0.085, 0.08), "base_color_b": Color(0.07, 0.07, 0.068),
		"metallic_base": 0.0, "roughness_base": 0.72, "edge_wear": 0.25, "edge_width": 0.002,
		"wear_color": Color(0.16, 0.16, 0.15), "local_scale": 12.0,
	})
	m["tan"] = world.make_weapon_material(0, {
		"base_color": Color(0.55, 0.47, 0.34), "base_color_b": Color(0.5, 0.42, 0.3),
		"metallic_base": 0.0, "roughness_base": 0.7, "edge_wear": 0.3, "edge_width": 0.002,
		"wear_color": Color(0.36, 0.32, 0.25), "local_scale": 12.0,
	})
	m["steel"] = world.make_weapon_material(2, {
		"base_color": Color(0.62, 0.63, 0.64), "base_color_b": Color(0.56, 0.57, 0.58),
		"metallic_base": 1.0, "roughness_base": 0.22, "local_scale": 14.0,
	})
	m["glove"] = world.make_weapon_material(0, {
		"base_color": Color(0.16, 0.15, 0.13), "base_color_b": Color(0.13, 0.12, 0.1),
		"roughness_base": 0.85, "local_scale": 18.0,
	})
	m["knuckle"] = world.make_weapon_material(0, {
		"base_color": Color(0.07, 0.07, 0.07), "base_color_b": Color(0.06, 0.06, 0.06),
		"roughness_base": 0.6, "local_scale": 18.0,
	})
	m["sleeve"] = world.make_weapon_material(4, {
		"base_color": Color(0.27, 0.29, 0.21), "base_color_b": Color(0.22, 0.24, 0.17),
		"roughness_base": 0.95, "local_scale": 10.0,
	})
	var dot := StandardMaterial3D.new()
	dot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot.albedo_color = Color(1.0, 0.1, 0.08)
	dot.emission_enabled = true
	dot.emission = Color(1.0, 0.1, 0.05)
	dot.emission_energy_multiplier = 6.0
	m["dot"] = dot
	var lens := StandardMaterial3D.new()
	lens.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lens.albedo_color = Color(0.45, 0.6, 0.65, 0.05)   # nearly clear glass
	lens.metallic = 0.3
	lens.roughness = 0.05
	m["lens"] = lens


# ------------------------------------------------------------------------------
# Weapon camos (skins)
# ------------------------------------------------------------------------------

## name -> [metal base, polymer base, furniture base, camo amount, camo A, camo B, scale, digital, metallic, roughness]
const CAMOS := {
	"Factory": [Color(0.11, 0.115, 0.12), Color(0.085, 0.085, 0.08), Color(0.55, 0.47, 0.34), 0.0, Color(), Color(), 1.0, 0.0, 0.75, 0.42],
	"Woodland": [Color(0.12, 0.13, 0.1), Color(0.24, 0.27, 0.17), Color(0.3, 0.33, 0.2), 1.0, Color(0.13, 0.17, 0.09), Color(0.38, 0.3, 0.18), 1.2, 0.0, 0.5, 0.55],
	"Digital": [Color(0.18, 0.19, 0.2), Color(0.42, 0.43, 0.45), Color(0.5, 0.52, 0.55), 1.0, Color(0.2, 0.21, 0.23), Color(0.72, 0.73, 0.75), 1.5, 1.0, 0.4, 0.5],
	"Desert Tiger": [Color(0.3, 0.25, 0.18), Color(0.7, 0.58, 0.38), Color(0.74, 0.62, 0.42), 1.0, Color(0.45, 0.33, 0.18), Color(0.16, 0.12, 0.08), 2.2, 0.0, 0.3, 0.6],
	"Arctic": [Color(0.75, 0.77, 0.8), Color(0.88, 0.9, 0.92), Color(0.9, 0.92, 0.94), 1.0, Color(0.62, 0.66, 0.7), Color(0.98, 0.98, 0.99), 1.0, 0.0, 0.3, 0.5],
	"Crimson": [Color(0.12, 0.05, 0.05), Color(0.5, 0.07, 0.06), Color(0.6, 0.1, 0.08), 1.0, Color(0.25, 0.03, 0.03), Color(0.08, 0.06, 0.06), 1.4, 0.0, 0.6, 0.4],
	"Obsidian": [Color(0.03, 0.03, 0.035), Color(0.04, 0.04, 0.045), Color(0.05, 0.05, 0.06), 0.0, Color(), Color(), 1.0, 0.0, 0.9, 0.2],
	"Dragon Gold": [Color(1.0, 0.75, 0.3), Color(0.95, 0.7, 0.25), Color(0.08, 0.07, 0.06), 0.0, Color(), Color(), 1.0, 0.0, 1.0, 0.22],
	# Animated: the gun itself gets the lava overlay (see weapon_system._apply_evo).
	"Molten Lava": [Color(0.04, 0.035, 0.03), Color(0.05, 0.04, 0.035), Color(0.06, 0.05, 0.04), 0.0, Color(), Color(), 1.0, 0.0, 0.6, 0.45],
}

var camo: String = "Factory"


## First-person sleeves wear the selected character's uniform (same colours and
## camo pattern as the soldier), and the gloves match the character's gloves.
func apply_outfit(outfit_name: String) -> void:
	var outfits: Dictionary = preload("res://game/actors/soldier.gd").OUTFITS
	if not outfits.has(outfit_name):
		return
	var o: Array = outfits[outfit_name]
	var sleeve: ShaderMaterial = m["sleeve"]
	PortWorld.set_param_all(sleeve, "base_color", o[0])
	PortWorld.set_param_all(sleeve, "base_color_b", (o[0] as Color).darkened(0.12))
	PortWorld.set_param_all(sleeve, "camo_amount", 0.75)
	PortWorld.set_param_all(sleeve, "camo_a", o[1])
	PortWorld.set_param_all(sleeve, "camo_b", o[2])
	PortWorld.set_param_all(sleeve, "camo_scale", float(o[5]) * 9.0)
	PortWorld.set_param_all(sleeve, "camo_digital", 0.0)
	var glove: ShaderMaterial = m["glove"]
	var gear: Color = (o[3] as Color).lerp(Color(0.1, 0.1, 0.09), 0.5)
	PortWorld.set_param_all(glove, "base_color", gear)
	PortWorld.set_param_all(glove, "base_color_b", gear.darkened(0.15))


func apply_camo(camo_name: String) -> void:
	if not CAMOS.has(camo_name):
		camo_name = "Factory"
	camo = camo_name
	var c: Array = CAMOS[camo_name]
	var targets := {"metal": c[0], "polymer": c[1], "tan": c[2]}
	for key: String in targets.keys():
		var mat: ShaderMaterial = m[key]
		var base: Color = targets[key]
		PortWorld.set_param_all(mat, "base_color", base)
		PortWorld.set_param_all(mat, "base_color_b", base.darkened(0.1))
		var amount: float = c[3] if key != "metal" or camo_name == "Arctic" else float(c[3]) * 0.4
		PortWorld.set_param_all(mat, "camo_amount", amount)
		PortWorld.set_param_all(mat, "camo_a", c[4])
		PortWorld.set_param_all(mat, "camo_b", c[5])
		PortWorld.set_param_all(mat, "camo_scale", c[6])
		PortWorld.set_param_all(mat, "camo_digital", c[7])
		if key == "metal" or camo_name in ["Dragon Gold", "Obsidian"]:
			PortWorld.set_param_all(mat, "metallic_base", c[8])
			PortWorld.set_param_all(mat, "roughness_base", c[9])


# ------------------------------------------------------------------------------
# Primitive helpers
# ------------------------------------------------------------------------------

func box(parent: Node3D, pos: Vector3, size: Vector3, mat_key: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := PortWorld.make_box(parent, pos, size, m[mat_key], rot)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Cylinder along Z (barrels) unless rot is given.
func cyl(parent: Node3D, pos: Vector3, r: float, h: float, mat_key: String, rot: Vector3 = Vector3(90, 0, 0), segs: int = 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = segs
	mesh.rings = 1
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = m[mat_key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func part(parent: Node3D, part_name: String, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = part_name
	n.position = pos
	n.rotation_degrees = rot
	n.set_meta("rest", n.transform)
	parent.add_child(n)
	return n


func marker(parent: Node3D, marker_name: String, pos: Vector3) -> Marker3D:
	var mk := Marker3D.new()
	mk.name = marker_name
	mk.position = pos
	parent.add_child(mk)
	return mk


## Gloved hand. `side` = 1 right, -1 left. Wrist marker sits behind the palm.
func hand(parent: Node3D, part_name: String, pos: Vector3, rot: Vector3, side: float) -> Node3D:
	var h := part(parent, part_name, pos, rot)
	# palm on the outer side of the grip
	box(h, Vector3(0.024 * side, 0.0, 0.01), Vector3(0.022, 0.062, 0.07), "glove")
	# four fingers wrapped around the front, slightly staggered
	for i in 4:
		var fy := 0.022 - i * 0.015
		var fz := -0.03 - absf(i - 1.5) * 0.002
		box(h, Vector3(0.002 * side, fy, fz), Vector3(0.048, 0.013, 0.018), "glove", Vector3(0, 0, 0))
		box(h, Vector3(-0.022 * side, fy, fz + 0.012), Vector3(0.012, 0.012, 0.026), "glove")
	# knuckle pads
	box(h, Vector3(0.026 * side, 0.0, -0.022), Vector3(0.01, 0.056, 0.016), "knuckle")
	# thumb over the top
	box(h, Vector3(-0.012 * side, 0.032, 0.0), Vector3(0.014, 0.014, 0.045), "glove", Vector3(0, 20 * side, 0))
	# back of hand / wrist
	box(h, Vector3(0.026 * side, -0.004, 0.055), Vector3(0.04, 0.05, 0.045), "glove")
	marker(h, "wrist", Vector3(0.028 * side, -0.004, 0.08))
	return h


func _finish(root: Node3D, parts: Dictionary) -> Dictionary:
	# One draw call per material per part instead of one per box.
	for pn: String in parts.keys():
		PortWorld.merge_boxes(parts[pn] as Node3D)
	var markers := {}
	for mk in root.find_children("*", "Marker3D", true, false):
		markers[mk.name] = mk
	return {"root": root, "parts": parts, "markers": markers}


func _red_dot(parent: Node3D, y: float, z: float, width: float) -> void:
	box(parent, Vector3(0, y - 0.024, z), Vector3(0.026, 0.01, 0.05), "metal")
	box(parent, Vector3(0, y + 0.022, z), Vector3(width, 0.006, 0.05), "metal")
	box(parent, Vector3(width * 0.5, y, z), Vector3(0.006, 0.05, 0.05), "metal")
	box(parent, Vector3(-width * 0.5, y, z), Vector3(0.006, 0.05, 0.05), "metal")
	box(parent, Vector3(0, y - 0.017, z - 0.022), Vector3(width, 0.006, 0.006), "metal")
	var lens := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(width - 0.006, 0.04)
	lens.mesh = q
	lens.position = Vector3(0, y + 0.002, z - 0.022)
	lens.material_override = m["lens"]
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(lens)
	var dot := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.0011
	s.height = 0.0022
	s.radial_segments = 6
	s.rings = 3
	dot.mesh = s
	dot.position = Vector3(0, y, z - 0.021)
	dot.material_override = m["dot"]
	parent.add_child(dot)


# ------------------------------------------------------------------------------
# VK-7 carbine (assault rifle)
# ------------------------------------------------------------------------------

func build_rifle() -> Dictionary:
	var root := Node3D.new()
	root.name = "VK7"
	var body := part(root, "body", Vector3.ZERO)
	box(body, Vector3(0, 0, 0), Vector3(0.05, 0.055, 0.26), "metal")
	box(body, Vector3(0, -0.045, 0.02), Vector3(0.045, 0.04, 0.2), "metal")
	box(body, Vector3(0, 0.032, -0.03), Vector3(0.024, 0.01, 0.30), "metal")
	box(body, Vector3(0, -0.004, -0.255), Vector3(0.056, 0.062, 0.25), "polymer")
	for i in 3:
		var vz := -0.19 - i * 0.06
		box(body, Vector3(0.0285, -0.004, vz), Vector3(0.002, 0.03, 0.035), "metal")
		box(body, Vector3(-0.0285, -0.004, vz), Vector3(0.002, 0.03, 0.035), "metal")
	box(body, Vector3(0, -0.039, -0.255), Vector3(0.03, 0.008, 0.2), "metal")
	cyl(body, Vector3(0, 0, -0.44), 0.011, 0.14, "metal")
	box(body, Vector3(0, 0.012, -0.395), Vector3(0.024, 0.026, 0.03), "metal")
	box(body, Vector3(0, 0.03, -0.395), Vector3(0.006, 0.03, 0.01), "metal")
	cyl(body, Vector3(0, 0, -0.535), 0.017, 0.06, "metal")
	box(body, Vector3(0.0172, 0.0, -0.53), Vector3(0.002, 0.012, 0.03), "knuckle")
	box(body, Vector3(-0.0172, 0.0, -0.53), Vector3(0.002, 0.012, 0.03), "knuckle")
	cyl(body, Vector3(0, -0.005, 0.2), 0.015, 0.14, "metal")
	box(body, Vector3(0, -0.022, 0.29), Vector3(0.04, 0.07, 0.15), "tan")
	box(body, Vector3(0, -0.065, 0.31), Vector3(0.036, 0.02, 0.09), "tan", Vector3(-12, 0, 0))
	box(body, Vector3(0, -0.028, 0.369), Vector3(0.043, 0.09, 0.014), "knuckle")
	box(body, Vector3(0, -0.105, 0.078), Vector3(0.032, 0.1, 0.042), "tan", Vector3(-18, 0, 0))
	box(body, Vector3(0, -0.075, 0.028), Vector3(0.012, 0.006, 0.075), "metal")
	box(body, Vector3(0, -0.07, 0.04), Vector3(0.005, 0.022, 0.006), "metal", Vector3(15, 0, 0))
	box(body, Vector3(0.0255, 0.006, 0.0), Vector3(0.002, 0.022, 0.06), "knuckle")
	box(body, Vector3(-0.026, -0.03, 0.035), Vector3(0.004, 0.012, 0.02), "metal")
	_red_dot(body, 0.072, -0.03, 0.04)
	var mag := part(root, "mag", Vector3(0, -0.1, -0.045), Vector3(12, 0, 0))
	box(mag, Vector3(0, 0, 0), Vector3(0.026, 0.12, 0.062), "polymer")
	box(mag, Vector3(0, -0.064, 0.0), Vector3(0.03, 0.01, 0.068), "polymer")
	box(mag, Vector3(0.0135, -0.01, 0), Vector3(0.002, 0.08, 0.04), "knuckle")
	box(mag, Vector3(0, 0.062, -0.012), Vector3(0.01, 0.006, 0.03), "steel")
	box(body, Vector3(-0.0255, 0.012, -0.06), Vector3(0.002, 0.008, 0.11), "knuckle")
	var bolt := part(root, "bolt", Vector3(-0.03, 0.012, -0.1))
	box(bolt, Vector3(-0.006, 0, 0), Vector3(0.016, 0.009, 0.011), "metal")
	box(bolt, Vector3(-0.014, 0, 0), Vector3(0.006, 0.014, 0.016), "metal")
	var rh := hand(root, "rh", Vector3(0.0, -0.1, 0.085), Vector3(-18, 0, 0), 1.0)
	var lh := hand(root, "lh", Vector3(-0.008, -0.05, -0.27), Vector3(0, 0, -75), -1.0)
	marker(root, "muzzle", Vector3(0, 0, -0.57))
	marker(root, "eject", Vector3(0.03, 0.006, 0.0))
	return _finish(root, {"body": body, "mag": mag, "bolt": bolt, "rh": rh, "lh": lh})


# ------------------------------------------------------------------------------
# MX-9 Wasp (SMG)
# ------------------------------------------------------------------------------

func build_smg() -> Dictionary:
	var root := Node3D.new()
	root.name = "MX9"
	var body := part(root, "body", Vector3.ZERO)
	box(body, Vector3(0, 0, -0.01), Vector3(0.048, 0.058, 0.24), "polymer")
	box(body, Vector3(0, 0.033, -0.04), Vector3(0.022, 0.009, 0.2), "metal")
	box(body, Vector3(0, -0.002, -0.17), Vector3(0.044, 0.048, 0.09), "metal")
	cyl(body, Vector3(0, 0, -0.235), 0.01, 0.05, "metal")
	cyl(body, Vector3(0, 0, -0.27), 0.015, 0.03, "metal")
	box(body, Vector3(0, -0.06, -0.16), Vector3(0.028, 0.08, 0.03), "polymer", Vector3(8, 0, 0))
	box(body, Vector3(0, -0.085, 0.07), Vector3(0.03, 0.09, 0.04), "polymer", Vector3(-15, 0, 0))
	box(body, Vector3(0, -0.068, 0.022), Vector3(0.011, 0.006, 0.065), "metal")
	box(body, Vector3(0.033, -0.012, 0.1), Vector3(0.006, 0.026, 0.18), "metal")
	box(body, Vector3(0.033, -0.012, 0.19), Vector3(0.008, 0.06, 0.012), "knuckle")
	box(body, Vector3(0.0245, 0.006, -0.02), Vector3(0.002, 0.02, 0.05), "knuckle")
	_red_dot(body, 0.062, -0.04, 0.036)
	var mag := part(root, "mag", Vector3(0, -0.1, -0.06))
	box(mag, Vector3(0, 0, 0), Vector3(0.022, 0.13, 0.034), "metal")
	box(mag, Vector3(0, -0.068, 0), Vector3(0.026, 0.01, 0.04), "polymer")
	var bolt := part(root, "bolt", Vector3(-0.03, 0.018, -0.09))
	box(bolt, Vector3(0, 0, 0), Vector3(0.016, 0.01, 0.014), "metal")
	var rh := hand(root, "rh", Vector3(0.0, -0.085, 0.078), Vector3(-15, 0, 0), 1.0)
	var lh := hand(root, "lh", Vector3(-0.004, -0.07, -0.16), Vector3(8, 0, -20), -1.0)
	marker(root, "muzzle", Vector3(0, 0, -0.29))
	marker(root, "eject", Vector3(0.028, 0.006, -0.02))
	return _finish(root, {"body": body, "mag": mag, "bolt": bolt, "rh": rh, "lh": lh})


# ------------------------------------------------------------------------------
# P-45 Warden (pistol)
# ------------------------------------------------------------------------------

func build_pistol() -> Dictionary:
	var root := Node3D.new()
	root.name = "P45"
	var body := part(root, "body", Vector3.ZERO)
	box(body, Vector3(0, -0.022, -0.035), Vector3(0.026, 0.018, 0.15), "polymer")
	box(body, Vector3(0, -0.072, 0.045), Vector3(0.03, 0.095, 0.044), "polymer", Vector3(-14, 0, 0))
	box(body, Vector3(0, -0.04, -0.008), Vector3(0.01, 0.005, 0.06), "polymer")
	box(body, Vector3(0, -0.036, 0.004), Vector3(0.004, 0.018, 0.005), "metal", Vector3(10, 0, 0))
	box(body, Vector3(0, -0.03, -0.09), Vector3(0.018, 0.008, 0.03), "polymer")
	cyl(body, Vector3(0, 0.002, -0.112), 0.0068, 0.012, "metal")
	var slide := part(root, "bolt", Vector3(0, 0.0, -0.03))
	box(slide, Vector3(0, 0, 0), Vector3(0.028, 0.034, 0.185), "metal")
	box(slide, Vector3(0, 0.0195, -0.085), Vector3(0.004, 0.006, 0.006), "metal")
	box(slide, Vector3(0.006, 0.0195, 0.085), Vector3(0.005, 0.007, 0.007), "metal")
	box(slide, Vector3(-0.006, 0.0195, 0.085), Vector3(0.005, 0.007, 0.007), "metal")
	for i in 5:
		box(slide, Vector3(0.0145, 0.0, 0.05 + i * 0.008), Vector3(0.002, 0.024, 0.003), "knuckle")
		box(slide, Vector3(-0.0145, 0.0, 0.05 + i * 0.008), Vector3(0.002, 0.024, 0.003), "knuckle")
	box(slide, Vector3(0.0145, 0.004, -0.01), Vector3(0.002, 0.014, 0.035), "knuckle")
	var mag := part(root, "mag", Vector3(0, -0.075, 0.047), Vector3(-14, 0, 0))
	box(mag, Vector3(0, 0, 0), Vector3(0.022, 0.09, 0.034), "metal")
	box(mag, Vector3(0, -0.05, 0.002), Vector3(0.026, 0.01, 0.038), "polymer")
	var rh := hand(root, "rh", Vector3(0.0, -0.075, 0.055), Vector3(-14, 0, 0), 1.0)
	var lh := hand(root, "lh", Vector3(-0.03, -0.08, 0.045), Vector3(-14, 25, -10), -1.0)
	marker(root, "muzzle", Vector3(0, 0.002, -0.125))
	marker(root, "eject", Vector3(0.016, 0.01, -0.02))
	return _finish(root, {"body": body, "mag": mag, "bolt": slide, "rh": rh, "lh": lh})


# ------------------------------------------------------------------------------
# Ridgeback combat knife
# ------------------------------------------------------------------------------

func build_knife() -> Dictionary:
	var root := Node3D.new()
	root.name = "Knife"
	var body := part(root, "body", Vector3.ZERO)
	cyl(body, Vector3(0, 0, 0.035), 0.015, 0.11, "polymer")
	for i in 4:
		cyl(body, Vector3(0, 0, 0.0 + i * 0.022), 0.0158, 0.006, "knuckle")
	box(body, Vector3(0, 0, 0.093), Vector3(0.026, 0.024, 0.01), "metal")
	box(body, Vector3(0, 0.004, -0.024), Vector3(0.02, 0.058, 0.008), "metal")
	box(body, Vector3(0, 0.006, -0.11), Vector3(0.004, 0.03, 0.16), "steel")
	box(body, Vector3(0, -0.009, -0.11), Vector3(0.0025, 0.006, 0.16), "steel")
	box(body, Vector3(0, 0.018, -0.1), Vector3(0.0055, 0.008, 0.12), "metal")
	box(body, Vector3(0, 0.012, -0.2), Vector3(0.0035, 0.02, 0.04), "steel", Vector3(-28, 0, 0))
	var mag := part(root, "mag", Vector3.ZERO)
	var bolt := part(root, "bolt", Vector3.ZERO)
	var rh := hand(root, "rh", Vector3(0.0, -0.005, 0.035), Vector3(0, 0, 0), 1.0)
	var lh := hand(root, "lh", Vector3(-0.25, -0.3, 0.15), Vector3(0, 0, -60), -1.0)
	lh.visible = false
	marker(root, "muzzle", Vector3(0, 0.0, -0.22))
	marker(root, "eject", Vector3(0, 0, 0))
	return _finish(root, {"body": body, "mag": mag, "bolt": bolt, "rh": rh, "lh": lh})


## Forearm sleeve that the weapon system stretches from elbow to wrist each frame.
func build_forearm() -> Node3D:
	var arm := Node3D.new()
	var sleeve := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.03
	mesh.bottom_radius = 0.04
	mesh.height = 1.0
	mesh.radial_segments = 10
	sleeve.mesh = mesh
	sleeve.rotation_degrees = Vector3(90, 0, 0)
	sleeve.material_override = m["sleeve"]
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sleeve.name = "sleeve"
	arm.add_child(sleeve)
	var cuff := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.034
	cm.bottom_radius = 0.034
	cm.height = 0.03
	cm.radial_segments = 10
	cuff.mesh = cm
	cuff.rotation_degrees = Vector3(90, 0, 0)
	cuff.material_override = m["glove"]
	cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cuff.name = "cuff"
	arm.add_child(cuff)
	return arm
