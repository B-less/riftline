extends Node3D
## Blood-crystal heal (first person).
## The gun lowers, the left hand comes up palm open, the glowing thumb slices
## the palm, drops of blood fall, a frost burst freezes them in mid-air, they
## pull together into a blood-crystal needle, the hand closes on it and stabs
## it into the right forearm; the crystal drains while health comes back,
## then the hand drops away and the gun comes back up.
## Lives in the weapon system's space (camera space), like the forearms.

signal moment(name: String)     # "cut", "freeze", "jab", "done"
signal healed(amount: int)      # health given back while the crystal drains

const LENGTH := 3.5
const T_UP := 0.35       # hand up and open
const T_CUT0 := 0.5
const T_CUT1 := 0.78     # thumb slice
const T_FREEZE := 1.25   # frost: drops stop
const T_GRAB := 1.62     # crystal formed, hand closes on it
const T_JAB := 1.95      # needle in the forearm
const T_DRAIN := 2.85    # crystal empty
const T_OUT := 3.05
const HEAL := 45

var models: RefCounted   # WeaponModels (materials and box helpers)
var active := false
var t := 0.0
var jab_target := Vector3(-0.06, -0.125, -0.4)   # into the thigh: tip just under the screen edge

var _open: Node3D        # open left hand
var _thumb: Node3D
var _cut: MeshInstance3D
var _fist: Node3D        # closed left hand holding the crystal
var _crystal: Node3D
var _crystal_mi: MeshInstance3D
var _drops: Array[MeshInstance3D] = []
var _drop_v: Array[Vector3] = []
var _frost: CPUParticles3D
var _glow: CPUParticles3D
var _healed := 0
var _fired: Dictionary = {}
var _drop_mat: StandardMaterial3D
var _ice_mat: Material


func build(m: RefCounted) -> void:
	models = m
	visible = false
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.72, 0.52, 0.42)
	skin.roughness = 0.7
	var claw := StandardMaterial3D.new()
	claw.albedo_color = Color(1.0, 0.35, 0.25)
	claw.emission_enabled = true
	claw.emission = Color(1.0, 0.25, 0.15)
	claw.emission_energy_multiplier = 3.0
	var cutm := StandardMaterial3D.new()
	cutm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cutm.albedo_color = Color(0.85, 0.05, 0.08)
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.albedo_color = Color(0.55, 0.02, 0.04)
	_drop_mat.metallic = 0.3
	_drop_mat.roughness = 0.15
	_drop_mat.emission_enabled = true
	_drop_mat.emission = Color(0.6, 0.02, 0.03)
	_ice_mat = load("res://game/evo/evo_kit.gd").call("_crystal_mat", Color(0.95, 0.08, 0.14))

	# --- Open hand: palm toward the camera, fingers up --------------------------
	_open = Node3D.new()
	_open.name = "OpenHand"
	add_child(_open)
	models.call("box", _open, Vector3(0, 0, 0), Vector3(0.078, 0.085, 0.026), "glove")
	_mesh(_open, BoxMesh, Vector3(0.0, 0.004, 0.0135), Vector3(0.058, 0.062, 0.002), skin)   # bare palm (fingerless glove)
	for i in 4:
		var fx := -0.028 + i * 0.0185
		var fl := 0.07 - absf(i - 1.4) * 0.008
		models.call("box", _open, Vector3(fx, 0.042 + fl * 0.5, -0.002), Vector3(0.016, fl, 0.018), "glove", Vector3(-8, 0, (i - 1.5) * -3.0))
	_thumb = Node3D.new()
	_thumb.name = "Thumb"
	_thumb.position = Vector3(0.036, -0.03, 0.006)
	_open.add_child(_thumb)
	models.call("box", _thumb, Vector3(0.012, 0.026, 0.0), Vector3(0.017, 0.055, 0.018), "glove", Vector3(0, 0, -28))
	_mesh(_thumb, BoxMesh, Vector3(0.026, 0.055, 0.004), Vector3(0.008, 0.016, 0.008), claw, Vector3(0, 0, -28))
	models.call("box", _open, Vector3(0.0, -0.058, -0.004), Vector3(0.07, 0.04, 0.034), "glove")
	models.call("marker", _open, "wrist", Vector3(0.0, -0.08, -0.004))
	# the cut across the palm (grows during the slice)
	_cut = _mesh(_open, BoxMesh, Vector3(0, 0, 0.0152), Vector3(0.05, 0.0035, 0.001), cutm, Vector3(0, 0, 18))
	_cut.scale = Vector3(0.001, 1, 1)

	# --- Closed hand with the crystal -----------------------------------------
	_fist = models.call("hand", self, "HealFist", Vector3.ZERO, Vector3.ZERO, -1.0)
	_crystal = Node3D.new()
	_crystal.name = "Crystal"
	add_child(_crystal)
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.012
	cm.height = 0.1
	cm.radial_segments = 6
	cm.rings = 1
	_crystal_mi = MeshInstance3D.new()
	_crystal_mi.mesh = cm
	_crystal_mi.material_override = _ice_mat
	_crystal_mi.position = Vector3(0, -0.05, 0)
	_crystal_mi.rotation_degrees = Vector3(180, 0, 0)      # point down
	_crystal.add_child(_crystal_mi)
	var back := CylinderMesh.new()
	back.top_radius = 0.012
	back.bottom_radius = 0.0
	back.height = 0.055
	back.radial_segments = 6
	back.rings = 1
	var bmi := MeshInstance3D.new()
	bmi.mesh = back
	bmi.material_override = _ice_mat
	bmi.position = Vector3(0, 0.0275, 0)
	bmi.rotation_degrees = Vector3(180, 0, 0)   # facets taper up to a point above the fist
	_crystal.add_child(bmi)

	# --- Drops, frost and glow -------------------------------------------------
	var dm := SphereMesh.new()
	dm.radius = 0.0045
	dm.height = 0.011
	dm.radial_segments = 8
	dm.rings = 4
	for i in 7:
		var d := MeshInstance3D.new()
		d.mesh = dm
		d.material_override = _drop_mat
		d.visible = false
		add_child(d)
		_drops.append(d)
		_drop_v.append(Vector3.ZERO)
	_frost = _burst(Color(0.75, 0.9, 1.0), 40, 0.35, 0.004)
	_glow = _burst(Color(1.0, 0.15, 0.12), 26, 0.5, 0.003)
	for n in [_open, _fist, _crystal]:
		for mi in (n as Node3D).find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _mesh(parent: Node3D, kind, pos: Vector3, size: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh: BoxMesh = kind.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _burst(c: Color, n: int, life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.95
	p.local_coords = true
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.08
	p.initial_velocity_max = 0.35
	p.gravity = Vector3.ZERO
	p.damping_min = 0.5
	p.damping_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = c
	mat.vertex_color_use_as_albedo = true
	q.material = mat
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = g
	add_child(p)
	return p


# ------------------------------------------------------------------------------
# Timeline
# ------------------------------------------------------------------------------

func start() -> void:
	active = true
	t = 0.0
	_healed = 0
	_fired.clear()
	visible = true
	_open.visible = true
	_fist.visible = false
	_crystal.visible = false
	_crystal.scale = Vector3.ONE
	_cut.scale = Vector3(0.001, 1, 1)
	_thumb.rotation_degrees = Vector3.ZERO
	for d in _drops:
		d.visible = false
		d.material_override = _drop_mat
	_place(0.0)


func stop() -> void:
	active = false
	visible = false
	_frost.emitting = false
	_glow.emitting = false


## Where the wrist marker of the visible hand is (for the forearm).
func wrist() -> Node3D:
	return (_fist if _fist.visible else _open).get_node("wrist") as Node3D


func step(delta: float) -> void:
	if not active:
		return
	t += delta
	_place(delta)
	if t >= LENGTH:
		_once("done")
		stop()


func _once(n: String) -> bool:
	if _fired.has(n):
		return false
	_fired[n] = true
	moment.emit(n)
	return true


static func _smooth(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


func _place(delta: float) -> void:
	# Hand path (camera space). Open hand first, fist from T_GRAB.
	var low := Vector3(-0.2, -0.5, -0.4)
	var show := Vector3(-0.085, -0.1, -0.42)
	var grab := Vector3(-0.075, -0.075, -0.41)
	var above := jab_target + Vector3(0.0, 0.065, 0.0)
	var pos := low
	var rot := Vector3(0, 0, 0)
	if t < T_UP:
		var u := _ease_out(t / T_UP)
		pos = low.lerp(show, u)
		rot = Vector3(lerpf(-60.0, 0.0, u), lerpf(-25.0, 12.0, u), lerpf(30.0, 8.0, u))
	elif t < T_GRAB:
		pos = show + Vector3(0, sin(t * 3.0) * 0.002, 0)
		rot = Vector3(0, 12, 8)
		if t > T_FREEZE:
			pos = show.lerp(grab, _smooth(T_FREEZE, T_GRAB, t))
	elif t < T_JAB:
		# raise the needle (point down), then drive it down into the thigh
		var held := Vector3(-25, 10, 0)
		var u := _smooth(T_GRAB, T_JAB - 0.1, t)
		pos = grab.lerp(above, u)
		rot = Vector3(lerpf(0.0, held.x, u), lerpf(12.0, held.y, u), lerpf(8.0, held.z, u))
		if t > T_JAB - 0.1:
			var v := clampf((t - (T_JAB - 0.1)) / 0.1, 0.0, 1.0)
			pos = above.lerp(jab_target, v * v)
			rot = held
	elif t < T_DRAIN:
		# pushing: small tremble, the hand sinks a little as it drains
		var u := _smooth(T_JAB, T_DRAIN, t)
		pos = jab_target + Vector3(sin(t * 47.0) * 0.0012, -0.012 * u, 0.0)
		rot = Vector3(-25, 10, 0)
	elif t < T_OUT:
		var u := _smooth(T_DRAIN, T_OUT, t)
		pos = (jab_target + Vector3(0, -0.012, 0)).lerp(above, u)
		rot = Vector3(-25, 10, 0)
	else:
		var u := _ease_in((t - T_OUT) / (LENGTH - T_OUT))
		pos = above.lerp(Vector3(-0.22, -0.5, -0.35), u)
		rot = Vector3(lerpf(-25.0, -60.0, u), 10, lerpf(0.0, 40.0, u))
	var hb := Basis.from_euler(rot * (PI / 180.0))
	_open.transform = Transform3D(hb, pos)
	_fist.transform = Transform3D(hb, pos)

	# Thumb slice and the cut line.
	if t >= T_CUT0 and t < T_CUT1 + 0.2:
		var u := _smooth(T_CUT0, T_CUT1, t)
		_thumb.rotation_degrees = Vector3(0, 0, lerpf(0.0, 75.0, sin(u * PI)))
		_cut.scale = Vector3(maxf(0.001, u), 1, 1)
		if u > 0.5:
			_once("cut")
	# Drops fall from the cut, then freeze and gather into the crystal.
	var cut_w := _open.global_transform * Vector3(0, 0, 0.016)
	var cut_l := to_local(cut_w)
	for i in _drops.size():
		var d := _drops[i]
		var born := T_CUT1 - 0.05 + i * 0.06
		if t < born:
			d.visible = false
			continue
		if not d.visible:
			d.visible = true
			d.position = cut_l + Vector3(-0.022 + i * 0.007, -0.006, 0.004)
			_drop_v[i] = Vector3(0.0, -0.02, 0.0)
			d.scale = Vector3.ONE * 0.4
		d.scale = d.scale.lerp(Vector3.ONE, 1.0 - exp(-10.0 * delta))
		if t < T_FREEZE:
			_drop_v[i] += Vector3(0, -0.55, 0) * delta
			d.position += _drop_v[i] * delta
		elif t < T_GRAB:
			if d.material_override != _ice_mat:
				d.material_override = _ice_mat
			var target := to_local(_open.global_transform * Vector3(0.0, 0.0, 0.05))
			d.position = d.position.lerp(target, 1.0 - exp(-9.0 * delta))
			d.scale = Vector3.ONE * lerpf(1.0, 0.3, _smooth(T_FREEZE, T_GRAB, t))
		else:
			d.visible = false
	if t >= T_FREEZE and _once("freeze"):
		_frost.position = to_local(_open.global_transform * Vector3(0.0, -0.03, 0.03))
		_frost.restart()
		_frost.emitting = true
	# The crystal grows above the palm, then is held in the fist.
	if t >= T_FREEZE + 0.12:
		_crystal.visible = true
		if t < T_GRAB:
			var g := _smooth(T_FREEZE + 0.12, T_GRAB, t)
			_crystal.transform = Transform3D(_open.transform.basis * Basis(Vector3.UP, t * 6.0), _open.transform * Vector3(0, 0.0, 0.05))
			_crystal.scale = Vector3.ONE * maxf(0.05, g)
		else:
			_open.visible = false
			_fist.visible = true
			var grip := _fist.transform * Vector3(0.0, 0.0, -0.035)
			_crystal.transform = Transform3D(_fist.transform.basis, grip)
			var left := 1.0 - _smooth(T_JAB + 0.05, T_DRAIN, t)
			_crystal.scale = Vector3(1.0, maxf(0.05, left), 1.0)
	if t >= T_JAB and _once("jab"):
		_glow.position = jab_target
		_glow.restart()
		_glow.emitting = true
	# Health comes back while the crystal drains.
	if t >= T_JAB:
		var want := int(round(HEAL * _smooth(T_JAB + 0.05, T_DRAIN, t)))
		if want > _healed:
			healed.emit(want - _healed)
			_healed = want
	if t >= T_OUT:
		_crystal.visible = t < T_OUT + 0.05


static func _ease_out(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 3.0)


static func _ease_in(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u
