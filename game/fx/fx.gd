extends Node3D
const Prof := preload("res://game/util/prof.gd")
## World effects: bullet-hole decals, impact particles per surface, ejected shell
## casings, tracers, dropped magazines and floating damage numbers. Everything is
## pooled so firing never allocates new nodes.

var sfx: Node
var quality: int = 1

const DECAL_POOL := 64
const SHELL_POOL := 26
const EMITTERS_PER_TYPE := 5

var _decal_tex: Dictionary = {}
var _decals: Array[Decal] = []
var _next_decal: int = 0

var _emitters: Dictionary = {}     # type -> Array[GPUParticles3D]
var _emitter_next: Dictionary = {}

var _shells: Array[RigidBody3D] = []
var _shell_next: int = 0
var _shell_mesh_rifle: CylinderMesh
var _shell_mesh_pistol: CylinderMesh
var _brass: StandardMaterial3D

var _tracers: Array[MeshInstance3D] = []
var _tracer_data: Array[Dictionary] = []
var _tracer_next: int = 0

var _drops: Array[RigidBody3D] = []
var _numbers: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _soft_tex: GradientTexture2D


var _boom_light: OmniLight3D
var _boom_t: float = 10.0
var warming := false   # loading-screen shader warm-up
var _scorch_tex: ImageTexture


func _ready() -> void:
	_rng.randomize()
	_soft_tex = _radial_texture(Color(1, 1, 1, 1), Color(1, 1, 1, 0))
	_build_decal_textures()
	for i in DECAL_POOL:
		var d := Decal.new()
		d.size = Vector3(0.12, 0.08, 0.12)
		d.visible = false
		d.upper_fade = 0.2
		d.lower_fade = 0.2
		d.distance_fade_enabled = true
		d.distance_fade_begin = 30.0
		d.distance_fade_length = 10.0
		add_child(d)
		_decals.append(d)
	_build_emitters()
	_build_explosion_emitters()
	_build_shells()
	_build_tracers()
	_boom_light = OmniLight3D.new()
	_boom_light.light_color = Color(1.0, 0.65, 0.3)
	_boom_light.omni_range = 14.0
	_boom_light.visible = false
	add_child(_boom_light)
	_scorch_tex = _hole_texture(Color(0.03, 0.03, 0.03), Color(0.12, 0.11, 0.1), 14.0, 30.0, 14)


func _radial_texture(inner: Color, outer: Color) -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, inner)
	g.set_color(1, outer)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


# ------------------------------------------------------------------------------
# Decal textures (generated)
# ------------------------------------------------------------------------------

func _build_decal_textures() -> void:
	_decal_tex["concrete"] = _hole_texture(Color(0.08, 0.075, 0.07), Color(0.42, 0.41, 0.39), 5.0, 14.0, 10)
	_decal_tex["metal"] = _hole_texture(Color(0.05, 0.05, 0.05), Color(0.75, 0.74, 0.70), 3.5, 9.0, 0)
	_decal_tex["wood"] = _hole_texture(Color(0.10, 0.06, 0.03), Color(0.55, 0.40, 0.24), 4.5, 12.0, 6)
	_decal_tex["flesh"] = _hole_texture(Color(0.25, 0.02, 0.02), Color(0.45, 0.05, 0.05), 4.0, 10.0, 0)


func _hole_texture(core: Color, rim: Color, core_r: float, rim_r: float, cracks: int) -> ImageTexture:
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(32.0, 32.0)
	var crack_angles: Array[float] = []
	for k in cracks:
		crack_angles.append(_rng.randf() * TAU)
	for y in size:
		for x in size:
			var p := Vector2(x, y) - c
			var r := p.length()
			var a := 0.0
			var col := rim
			var jitter := _rng.randf_range(-1.2, 1.2)
			if r < core_r + jitter:
				col = core
				a = 1.0
			elif r < rim_r + jitter * 2.0:
				var f := (r - core_r) / (rim_r - core_r)
				col = core.lerp(rim, f)
				a = (1.0 - f) * 0.9
			var ang := atan2(p.y, p.x)
			for ca in crack_angles:
				var da := absf(wrapf(ang - ca, -PI, PI))
				if r > core_r and r < rim_r * 2.1 and da * r < 0.9:
					col = core
					a = maxf(a, 0.75 * (1.0 - r / (rim_r * 2.1)))
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------------------
# Particles
# ------------------------------------------------------------------------------

func _emitter(type: String, amount: int, lifetime: float, mesh: Mesh, pm: ParticleProcessMaterial) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.one_shot = true
	e.emitting = false
	e.explosiveness = 1.0
	e.amount = amount
	e.lifetime = lifetime
	e.local_coords = false
	e.process_material = pm
	e.draw_pass_1 = mesh
	e.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	add_child(e)
	return e


func _build_emitters() -> void:
	# Concrete: grey dust puff + chips
	var dust_pm := ParticleProcessMaterial.new()
	dust_pm.direction = Vector3(0, 1, 0)
	dust_pm.spread = 30.0
	dust_pm.initial_velocity_min = 0.6
	dust_pm.initial_velocity_max = 1.8
	dust_pm.gravity = Vector3(0, -0.6, 0)
	dust_pm.damping_min = 2.0
	dust_pm.damping_max = 3.0
	dust_pm.scale_min = 0.6
	dust_pm.scale_max = 1.2
	var dust_curve := CurveTexture.new()
	var dc := Curve.new()
	dc.add_point(Vector2(0, 0.3))
	dc.add_point(Vector2(1, 1.0))
	dust_curve.curve = dc
	dust_pm.scale_curve = dust_curve
	var dust_ramp := GradientTexture1D.new()
	var dg := Gradient.new()
	dg.set_color(0, Color(1, 1, 1, 0.55))
	dg.set_color(1, Color(1, 1, 1, 0.0))
	dust_ramp.gradient = dg
	dust_pm.color_ramp = dust_ramp
	var dust_mesh := QuadMesh.new()
	dust_mesh.size = Vector2(0.28, 0.28)
	var dust_mat := StandardMaterial3D.new()
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dust_mat.vertex_color_use_as_albedo = true
	dust_mat.albedo_color = Color(0.62, 0.59, 0.55)
	dust_mat.albedo_texture = _soft_tex
	dust_mesh.material = dust_mat

	var chip_pm := ParticleProcessMaterial.new()
	chip_pm.direction = Vector3(0, 1, 0)
	chip_pm.spread = 45.0
	chip_pm.initial_velocity_min = 2.0
	chip_pm.initial_velocity_max = 4.5
	chip_pm.gravity = Vector3(0, -9.8, 0)
	chip_pm.angular_velocity_min = -400.0
	chip_pm.angular_velocity_max = 400.0
	chip_pm.scale_min = 0.5
	chip_pm.scale_max = 1.2
	var chip_mesh := BoxMesh.new()
	chip_mesh.size = Vector3(0.012, 0.01, 0.014)
	var chip_mat := StandardMaterial3D.new()
	chip_mat.albedo_color = Color(0.5, 0.49, 0.46)
	chip_mat.roughness = 0.9
	chip_mesh.material = chip_mat

	# Metal: sparks
	var spark_pm := ParticleProcessMaterial.new()
	spark_pm.direction = Vector3(0, 1, 0)
	spark_pm.spread = 55.0
	spark_pm.initial_velocity_min = 3.0
	spark_pm.initial_velocity_max = 8.0
	spark_pm.gravity = Vector3(0, -9.8, 0)
	spark_pm.particle_flag_align_y = true
	spark_pm.scale_min = 0.6
	spark_pm.scale_max = 1.0
	var spark_mesh := QuadMesh.new()
	spark_mesh.size = Vector2(0.008, 0.07)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.75, 0.35)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.6, 0.2)
	spark_mat.emission_energy_multiplier = 4.0
	spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spark_mat.billboard_keep_scale = true
	spark_mesh.material = spark_mat

	# Wood: splinters
	var wood_pm := chip_pm.duplicate() as ParticleProcessMaterial
	var wood_mesh := BoxMesh.new()
	wood_mesh.size = Vector3(0.006, 0.006, 0.035)
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.55, 0.40, 0.24)
	wood_mesh.material = wood_mat

	# Flesh (bots): small dark-red puff
	var flesh_mesh := dust_mesh.duplicate() as QuadMesh
	var flesh_mat := dust_mat.duplicate() as StandardMaterial3D
	flesh_mat.albedo_color = Color(0.45, 0.05, 0.05)
	flesh_mesh.material = flesh_mat
	flesh_mesh.size = Vector2(0.16, 0.16)

	var defs := {
		"dust": [8, 0.9, dust_mesh, dust_pm],
		"chips": [10, 0.8, chip_mesh, chip_pm],
		"sparks": [14, 0.35, spark_mesh, spark_pm],
		"splinters": [9, 0.9, wood_mesh, wood_pm],
		"flesh": [6, 0.5, flesh_mesh, dust_pm],
	}
	for type: String in defs.keys():
		var d: Array = defs[type]
		var arr: Array[GPUParticles3D] = []
		for i in EMITTERS_PER_TYPE:
			arr.append(_emitter(type, int(d[0]), float(d[1]), d[2] as Mesh, d[3] as ParticleProcessMaterial))
		_emitters[type] = arr
		_emitter_next[type] = 0


func _burst(type: String, pos: Vector3, normal: Vector3) -> void:
	if quality == 0 and type == "dust":
		return
	var arr: Array[GPUParticles3D] = []
	arr.assign(_emitters[type])
	var i: int = _emitter_next[type]
	_emitter_next[type] = (i + 1) % arr.size()
	var e := arr[i]
	e.global_transform = Transform3D(_basis_from_normal(normal), pos + normal * 0.02)
	e.restart()


static func _basis_from_normal(n: Vector3) -> Basis:
	var up := n.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	return Basis(x, up, z)


func _soft_quad(size: float, color: Color, additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.albedo_texture = _soft_tex
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = m
	return q


func _ramp(a: Color, b: Color) -> GradientTexture1D:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


func _grow_curve(start: float) -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0, start))
	c.add_point(Vector2(1, 1.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


func _build_explosion_emitters() -> void:
	var fire_pm := ParticleProcessMaterial.new()
	fire_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	fire_pm.emission_sphere_radius = 0.6
	fire_pm.direction = Vector3(0, 1, 0)
	fire_pm.spread = 180.0
	fire_pm.initial_velocity_min = 2.0
	fire_pm.initial_velocity_max = 6.0
	fire_pm.damping_min = 6.0
	fire_pm.damping_max = 9.0
	fire_pm.gravity = Vector3(0, 1.5, 0)
	fire_pm.scale_min = 0.8
	fire_pm.scale_max = 1.6
	fire_pm.scale_curve = _grow_curve(0.4)
	fire_pm.color_ramp = _ramp(Color(1.0, 0.9, 0.6, 1.0), Color(0.6, 0.15, 0.02, 0.0))
	var smoke_pm := ParticleProcessMaterial.new()
	smoke_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	smoke_pm.emission_sphere_radius = 0.8
	smoke_pm.direction = Vector3(0, 1, 0)
	smoke_pm.spread = 70.0
	smoke_pm.initial_velocity_min = 1.0
	smoke_pm.initial_velocity_max = 3.0
	smoke_pm.damping_min = 1.5
	smoke_pm.damping_max = 2.5
	smoke_pm.gravity = Vector3(0, 0.6, 0)
	smoke_pm.scale_min = 1.0
	smoke_pm.scale_max = 1.8
	smoke_pm.scale_curve = _grow_curve(0.3)
	smoke_pm.color_ramp = _ramp(Color(0.25, 0.23, 0.21, 0.7), Color(0.4, 0.38, 0.36, 0.0))
	var debris_pm := ParticleProcessMaterial.new()
	debris_pm.direction = Vector3(0, 1, 0)
	debris_pm.spread = 60.0
	debris_pm.initial_velocity_min = 5.0
	debris_pm.initial_velocity_max = 12.0
	debris_pm.gravity = Vector3(0, -9.8, 0)
	debris_pm.angular_velocity_min = -500.0
	debris_pm.angular_velocity_max = 500.0
	var debris_mesh := BoxMesh.new()
	debris_mesh.size = Vector3(0.03, 0.025, 0.035)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.3, 0.29, 0.27)
	debris_mesh.material = dm
	var defs := {
		"fireball": [14, 0.55, _soft_quad(1.6, Color(1, 1, 1), true), fire_pm],
		"smoke": [16, 3.0, _soft_quad(2.4, Color(1, 1, 1), false), smoke_pm],
		"debris": [22, 1.4, debris_mesh, debris_pm],
	}
	for type: String in defs.keys():
		var d: Array = defs[type]
		var arr: Array[GPUParticles3D] = []
		for i in 3:
			var e := _emitter(type, int(d[0]), float(d[1]), d[2] as Mesh, d[3] as ParticleProcessMaterial)
			e.visibility_aabb = AABB(Vector3(-8, -4, -8), Vector3(16, 14, 16))
			arr.append(e)
		_emitters[type] = arr
		_emitter_next[type] = 0


func explosion(pos: Vector3) -> void:
	_burst("fireball", pos, Vector3.UP)
	if quality > 0:
		_burst("smoke", pos, Vector3.UP)
	_burst("debris", pos, Vector3.UP)
	_boom_light.global_position = pos + Vector3(0, 0.8, 0)
	_boom_t = 0.0
	if sfx != null:
		sfx.play_at("explosion", pos, 4.0, 0.08)
	# Scorch mark on the ground below.
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * 1.5, 1)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var d := _decals[_next_decal]
		_next_decal = (_next_decal + 1) % _decals.size()
		d.texture_albedo = _scorch_tex
		d.size = Vector3(3.2, 1.0, 3.2)
		d.global_transform = Transform3D(_basis_from_normal(hit["normal"]).rotated(Vector3.UP, _rng.randf() * TAU), hit["position"])
		d.visible = true
	# Push loose physics objects (shells, mags, ragdolls).
	var sq := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 6.0
	sq.shape = sphere
	sq.transform = Transform3D(Basis.IDENTITY, pos)
	sq.collision_mask = 4 | 8
	for r: Dictionary in space.intersect_shape(sq, 48):
		var c: Object = r.get("collider")
		if c is RigidBody3D:
			var rb := c as RigidBody3D
			if rb.freeze:
				continue
			var dir := rb.global_position - pos
			var k := clampf(1.0 - dir.length() / 6.0, 0.0, 1.0)
			rb.apply_central_impulse((dir.normalized() + Vector3.UP * 0.6) * k * 8.0 * rb.mass)


# ------------------------------------------------------------------------------
# Impacts
# ------------------------------------------------------------------------------

func impact(pos: Vector3, normal: Vector3, surface: String, collider: Object = null) -> void:
	match surface:
		"metal":
			_burst("sparks", pos, normal)
		"wood":
			_burst("splinters", pos, normal)
			_burst("dust", pos, normal)
		"flesh":
			_burst("flesh", pos, normal)
		_:
			_burst("dust", pos, normal)
			_burst("chips", pos, normal)
	if sfx != null:
		sfx.play_at("impact_" + surface, pos, -6.0)
	if surface != "flesh" and (collider == null or collider is StaticBody3D):
		_place_decal(pos, normal, surface, collider)


func _place_decal(pos: Vector3, normal: Vector3, surface: String, collider: Object) -> void:
	var d := _decals[_next_decal]
	_next_decal = (_next_decal + 1) % _decals.size()
	var tex: Texture2D = _decal_tex.get(surface, _decal_tex["concrete"])
	d.texture_albedo = tex
	var b := _basis_from_normal(normal).rotated(normal.normalized(), _rng.randf() * TAU)
	var s := _rng.randf_range(0.85, 1.2)
	d.size = Vector3(0.11 * s, 0.08, 0.11 * s)
	d.global_transform = Transform3D(b, pos)
	d.visible = true


# ------------------------------------------------------------------------------
# Shell casings
# ------------------------------------------------------------------------------

func _build_shells() -> void:
	_brass = StandardMaterial3D.new()
	_brass.albedo_color = Color(0.78, 0.6, 0.28)
	_brass.metallic = 0.9
	_brass.roughness = 0.3
	_shell_mesh_rifle = CylinderMesh.new()
	_shell_mesh_rifle.top_radius = 0.0045
	_shell_mesh_rifle.bottom_radius = 0.0055
	_shell_mesh_rifle.height = 0.045
	_shell_mesh_rifle.radial_segments = 8
	_shell_mesh_rifle.material = _brass
	_shell_mesh_pistol = _shell_mesh_rifle.duplicate() as CylinderMesh
	_shell_mesh_pistol.height = 0.022
	_shell_mesh_pistol.top_radius = 0.0048
	_shell_mesh_pistol.bottom_radius = 0.0048
	for i in SHELL_POOL:
		var b := RigidBody3D.new()
		b.collision_layer = 4
		b.collision_mask = 1
		b.mass = 0.02
		b.continuous_cd = true
		b.contact_monitor = true
		b.max_contacts_reported = 1
		var col := CollisionShape3D.new()
		var shape := CapsuleShape3D.new()
		shape.radius = 0.006
		shape.height = 0.04
		col.shape = shape
		col.rotation_degrees = Vector3(90, 0, 0)
		b.add_child(col)
		var mi := MeshInstance3D.new()
		mi.mesh = _shell_mesh_rifle
		mi.rotation_degrees = Vector3(90, 0, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(mi)
		b.set_meta("mesh", mi)
		b.set_meta("tinked", false)
		b.freeze = true
		b.visible = false
		b.body_entered.connect(_on_shell_hit.bind(b))
		add_child(b)
		_shells.append(b)


func eject_shell(xform: Transform3D, velocity: Vector3, pistol: bool) -> void:
	var b := _shells[_shell_next]
	_shell_next = (_shell_next + 1) % _shells.size()
	var mi: MeshInstance3D = b.get_meta("mesh")
	mi.mesh = _shell_mesh_pistol if pistol else _shell_mesh_rifle
	b.freeze = false
	b.visible = true
	b.global_transform = xform
	b.linear_velocity = velocity
	b.angular_velocity = Vector3(_rng.randf_range(-25, 25), _rng.randf_range(-25, 25), _rng.randf_range(-25, 25))
	b.set_meta("tinked", false)
	b.sleeping = false


func _on_shell_hit(_body: Node, shell: RigidBody3D) -> void:
	if bool(shell.get_meta("tinked")):
		return
	shell.set_meta("tinked", true)
	if sfx != null:
		sfx.play_at("shell", shell.global_position, -12.0, 0.15)


# ------------------------------------------------------------------------------
# Dropped magazines
# ------------------------------------------------------------------------------

func drop_mag(source: Node3D, velocity: Vector3) -> void:
	var b := RigidBody3D.new()
	b.collision_layer = 4
	b.collision_mask = 1
	b.mass = 0.4
	add_child(b)
	b.global_transform = source.global_transform
	var copy := source.duplicate() as Node3D
	copy.transform = Transform3D.IDENTITY
	copy.visible = true
	for child in copy.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mi.name == "DropMesh":
			mi.visible = true
	b.add_child(copy)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.03, 0.12, 0.06)
	col.shape = shape
	b.add_child(col)
	b.linear_velocity = velocity
	b.angular_velocity = Vector3(_rng.randf_range(-4, 4), _rng.randf_range(-2, 2), _rng.randf_range(-4, 4))
	_drops.append(b)
	if _drops.size() > 6:
		var old := _drops.pop_front() as RigidBody3D
		if is_instance_valid(old):
			old.queue_free()


# ------------------------------------------------------------------------------
# Tracers
# ------------------------------------------------------------------------------

func _build_tracers() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.012, 0.012, 1.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.82, 0.5)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.35)
	mat.emission_energy_multiplier = 6.0
	mesh.material = mat
	for i in 8:
		var t := MeshInstance3D.new()
		t.mesh = mesh
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t.visible = false
		add_child(t)
		_tracers.append(t)
		_tracer_data.append({"from": Vector3.ZERO, "dir": Vector3.FORWARD, "dist": 0.0, "travel": 0.0})


func tracer(from: Vector3, to: Vector3) -> void:
	var dist := from.distance_to(to)
	if dist < 3.0:
		return
	var t := _tracers[_tracer_next]
	var d := _tracer_data[_tracer_next]
	_tracer_next = (_tracer_next + 1) % _tracers.size()
	d["from"] = from
	d["dir"] = (to - from) / dist
	d["dist"] = dist
	d["travel"] = 0.0
	t.visible = true
	t.global_transform = Transform3D(Basis.looking_at(d["dir"]), from)


# ------------------------------------------------------------------------------
# Damage numbers
# ------------------------------------------------------------------------------

func damage_number(pos: Vector3, amount: int, headshot: bool) -> void:
	var l := Label3D.new()
	l.text = str(amount)
	l.font_size = 64
	l.pixel_size = 0.004
	l.outline_size = 12
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.modulate = Color(1.0, 0.85, 0.25) if headshot else Color(1, 1, 1)
	l.outline_modulate = Color(0, 0, 0, 0.8)
	add_child(l)
	l.global_position = pos + Vector3(_rng.randf_range(-0.15, 0.15), 0.1, 0.0)
	_numbers.append({"node": l, "age": 0.0})


func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("fx", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	_boom_t += delta
	_boom_light.visible = _boom_t < 0.3 and (quality > 0 or warming)
	if _boom_light.visible:
		_boom_light.light_energy = 9.0 * (1.0 - _boom_t / 0.3)
	for i in _tracers.size():
		var t := _tracers[i]
		if not t.visible:
			continue
		var d := _tracer_data[i]
		var travel: float = float(d["travel"]) + 320.0 * delta
		d["travel"] = travel
		if travel >= float(d["dist"]):
			t.visible = false
			continue
		var from: Vector3 = d["from"]
		var dir: Vector3 = d["dir"]
		t.global_position = from + dir * travel
	var k := _numbers.size() - 1
	while k >= 0:
		var n: Dictionary = _numbers[k]
		var l: Label3D = n["node"]
		var age: float = float(n["age"]) + delta
		n["age"] = age
		l.global_position += Vector3(0.0, 0.8 * delta, 0.0)
		l.modulate.a = clampf(1.0 - (age - 0.5) / 0.4, 0.0, 1.0)
		if age > 0.9:
			l.queue_free()
			_numbers.remove_at(k)
		k -= 1
