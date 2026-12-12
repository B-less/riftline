extends Node3D
const Prof := preload("res://game/util/prof.gd")
## Evo gun effects: themed tracers and impacts, kill bursts, spirit animals made
## of light, the drifting trail particles on the gun, the glowing skin material,
## and the Evo banner ("THUNDER WOLF  -  EVO KILL").
##
## Uses CPU particles throughout: they are cheap for these small counts and run
## on every phone GPU (no float textures needed).

const Evo := preload("res://game/evo/evo.gd")
const Shapes := preload("res://game/evo/evo_shapes.gd")
const SKIN := preload("res://game/evo/evo_skin.gdshader")
const PAINT := preload("res://game/evo/evo_paint.gdshader")

const STYLE := {"wolf": 0.0, "dragon": 1.0, "viper": 2.0, "phoenix": 3.0, "seraph": 4.0, "kitsune": 5.0, "reaper": 6.0}

var sfx: Node
var quality: int = 1

var _tracers: Array[Dictionary] = []
var _tracer_next: int = 0
var _bursts: Array[CPUParticles3D] = []
var _burst_next: int = 0
var _big: Array[CPUParticles3D] = []
var _big_next: int = 0
var _spirits: Array[Dictionary] = []
var _banner_layer: CanvasLayer
var _banner: Label
var _banner_sub: Label
var _banner_t: float = 10.0

static var _soft: GradientTexture2D


# ==============================================================================
# Shared builders (static so the menu and remote players can use them too)
# ==============================================================================

static func soft_texture() -> GradientTexture2D:
	if _soft == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		_soft = GradientTexture2D.new()
		_soft.gradient = g
		_soft.fill = GradientTexture2D.FILL_RADIAL
		_soft.fill_from = Vector2(0.5, 0.5)
		_soft.fill_to = Vector2(1.0, 0.5)
		_soft.width = 32
		_soft.height = 32
	return _soft


static func glow_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = soft_texture()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_receive_shadows = true
	return m


static func _ramp(a: Color, b: Color, start_alpha: float = 1.0) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(b.r, b.g, b.b, start_alpha))
	g.set_color(1, Color(a.r, a.g, a.b, 0.0))
	g.add_point(0.4, Color(a.r, a.g, a.b, start_alpha * 0.85))
	return g


static func _fade_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.3))
	c.add_point(Vector2(0.2, 1.0))
	c.add_point(Vector2(1.0, 0.0))
	return c


static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	return q


## Glowing skin, put on top of the gun's own materials. Returns the material so
## the caller can flash it (surge) during inspects and kills.
static func apply_skin(mesh: MeshInstance3D, gun: String, level: int) -> ShaderMaterial:
	if mesh == null:
		return null
	if level <= 0 or not Evo.is_evo(gun):
		mesh.material_overlay = null
		return null
	var th := Evo.theme(gun)
	var mat := ShaderMaterial.new()
	mat.shader = SKIN
	mat.set_shader_parameter("col_a", th["a"])
	mat.set_shader_parameter("col_b", th["b"])
	mat.set_shader_parameter("level", float(level))
	mat.set_shader_parameter("style", float(STYLE.get(th["animal"], 0.0)))
	var aabb := mesh.get_aabb()
	mat.set_shader_parameter("gun_len", maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)))
	mat.set_shader_parameter("z_front", aabb.position.z)
	mesh.material_overlay = mat
	if level >= 5:
		# Full Evo livery: the gun is repainted, with the glow drawn on top.
		var paint := ShaderMaterial.new()
		paint.shader = PAINT
		paint.set_shader_parameter("style", float(STYLE.get(th["animal"], 0.0)))
		paint.set_shader_parameter("coverage", 1.0)
		paint.set_shader_parameter("gun_len", maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)))
		paint.set_shader_parameter("z_front", aabb.position.z)
		paint.set_shader_parameter("y_mid", aabb.get_center().y)
		paint.next_pass = mat
		mesh.material_overlay = paint
	return mat


## A spirit animal made of light, facing +Z, about `size` metres tall.
## Particles keep spawning until `emitting` is turned off.
static func make_spirit(gun: String, size: float, dense: bool = true, glow: float = 1.0) -> Node3D:
	var th := Evo.theme(gun)
	var root := Node3D.new()
	root.name = "EvoSpirit"
	root.scale = Vector3.ONE * size * 0.5
	var pts := Shapes.points(String(th.get("animal", "wolf")))
	var core_mat := glow_material()
	var core := CPUParticles3D.new()
	core.name = "Core"
	core.amount = 900 if dense else 560
	core.lifetime = 1.2
	core.local_coords = true
	core.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	core.emission_points = pts
	core.direction = Vector3(0, 1, 0)
	core.spread = 180.0
	core.initial_velocity_min = 0.0
	core.initial_velocity_max = 0.05
	core.gravity = Vector3(0, 0.08, 0)
	core.scale_amount_min = 0.6
	core.scale_amount_max = 1.5
	core.scale_amount_curve = _fade_curve()
	core.color_ramp = _ramp(th["a"], th["b"], glow)
	core.mesh = _quad(0.09, core_mat)
	root.add_child(core)
	var mist_mat := glow_material()
	var mist := CPUParticles3D.new()
	mist.name = "Mist"
	mist.amount = 70 if dense else 36
	mist.lifetime = 1.1
	mist.local_coords = true
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	mist.emission_points = pts
	mist.spread = 180.0
	mist.initial_velocity_min = 0.0
	mist.initial_velocity_max = 0.08
	mist.gravity = Vector3(0, 0.1, 0)
	mist.scale_amount_curve = _fade_curve()
	mist.color_ramp = _ramp(th["a"], th["a"], 0.22 * glow * glow)
	mist.mesh = _quad(0.42, mist_mat)
	root.add_child(mist)
	root.set_meta("mats", [core_mat, mist_mat])
	root.set_meta("emitters", [core, mist])
	return root


static func set_spirit_alpha(spirit: Node3D, a: float) -> void:
	for m: StandardMaterial3D in spirit.get_meta("mats", []):
		m.albedo_color = Color(1, 1, 1, clampf(a, 0.0, 1.0))


static func set_spirit_emitting(spirit: Node3D, on: bool) -> void:
	for e: CPUParticles3D in spirit.get_meta("emitters", []):
		e.emitting = on


## Particles drifting off the gun (sparks, embers, venom bubbles or snow).
## `length` is the gun's length; place the node at the middle of the gun.
static func make_trail(gun: String, length: float) -> CPUParticles3D:
	var th := Evo.theme(gun)
	var p := CPUParticles3D.new()
	p.name = "EvoTrail"
	p.local_coords = false
	p.amount = 28
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.012, 0.018, length * 0.42)
	p.spread = 180.0
	p.scale_amount_curve = _fade_curve()
	p.color_ramp = _ramp(th["a"], th["b"])
	var size := 0.016
	match String(th["trail"]):
		"spark":
			p.lifetime = 0.35
			p.amount = 34
			p.initial_velocity_min = 0.25
			p.initial_velocity_max = 0.7
			p.gravity = Vector3.ZERO
			p.damping_min = 1.5
			p.damping_max = 3.0
			size = 0.011
		"ember":
			p.direction = Vector3(0, 1, 0)
			p.spread = 40.0
			p.initial_velocity_min = 0.05
			p.initial_velocity_max = 0.2
			p.gravity = Vector3(0, 0.45, 0)
			size = 0.014
		"bubble":
			p.direction = Vector3(0, 1, 0)
			p.spread = 30.0
			p.initial_velocity_min = 0.03
			p.initial_velocity_max = 0.12
			p.gravity = Vector3(0, 0.25, 0)
			p.lifetime = 1.2
			size = 0.02
		_:
			p.direction = Vector3(0, -1, 0)
			p.spread = 60.0
			p.initial_velocity_min = 0.02
			p.initial_velocity_max = 0.08
			p.gravity = Vector3(0, -0.3, 0)
			p.lifetime = 1.3
			size = 0.014
	p.mesh = _quad(size, glow_material())
	return p


# ==============================================================================
# World effects
# ==============================================================================

func _ready() -> void:
	for i in 12:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1, 1, 1)
		mi.mesh = box
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.disable_receive_shadows = true
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_tracers.append({"mi": mi, "mat": m, "t": 10.0, "col": Color.WHITE})
	for i in 6:
		_bursts.append(_make_burst(16, 0.4, 0.018))
	for i in 3:
		_big.append(_make_burst(70, 0.9, 0.05))
	_feather_p = _make_feathers()
	_gather_p = _make_burst(40, 0.4, 0.016)
	_build_banner()


var _feather_p: CPUParticles3D
var _gather_p: CPUParticles3D


## Gold and white feathers that drift and tumble (Imperial Seraph reload).
func _make_feathers() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 28
	p.lifetime = 1.1
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.02, 0.01, 0.12)
	p.direction = Vector3(0, 1, 0)
	p.spread = 80.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 1.1
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.gravity = Vector3(0, -0.5, 0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.2
	p.scale_amount_curve = _fade_curve()
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.034)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 1.0)
	gt.width = 16
	gt.height = 32
	m.albedo_texture = gt
	q.material = m
	p.mesh = q
	var cr := Gradient.new()
	cr.set_color(0, Color(1.0, 0.97, 0.88, 1.0))
	cr.add_point(0.5, Color(1.0, 0.82, 0.4, 0.9))
	cr.set_color(1, Color(1.0, 0.7, 0.3, 0.0))
	p.color_ramp = cr
	add_child(p)
	return p


func feathers(pos: Vector3, gun: String) -> void:
	if _feather_p == null:
		return
	# Feathers for the winged skins, glowing shards in the skin colours for the rest.
	var th := Evo.theme(gun)
	if not th.is_empty():
		var winged := String(th["animal"]) in ["seraph", "phoenix"]
		var cr := Gradient.new()
		cr.set_color(0, Color(1.0, 0.97, 0.88, 1.0) if winged else (th["b"] as Color).lerp(Color.WHITE, 0.4))
		cr.add_point(0.5, (th["a"] as Color))
		cr.set_color(1, Color((th["a"] as Color).r, (th["a"] as Color).g, (th["a"] as Color).b, 0.0))
		_feather_p.color_ramp = cr
	_feather_p.global_transform = Transform3D(Basis.IDENTITY, pos)
	_feather_p.restart()
	flare(pos, Vector3.UP, gun, false)


## Light gathering inward to a point (the new magazine forming).
func gather(pos: Vector3, gun: String) -> void:
	if _gather_p == null or not Evo.is_evo(gun):
		return
	var th := Evo.theme(gun)
	var p := _gather_p
	p.color_ramp = _ramp(th["b"], th["a"])
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.14
	p.explosiveness = 0.2
	p.lifetime = 0.4
	p.spread = 180.0
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.05
	p.radial_accel_min = -3.5
	p.radial_accel_max = -2.5
	p.damping_min = 0.0
	p.damping_max = 0.0
	p.gravity = Vector3.ZERO
	p.global_transform = Transform3D(Basis.IDENTITY, pos)
	p.restart()


func _make_burst(amount: int, life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.direction = Vector3(0, 0, 1)
	p.spread = 70.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 5.0
	p.damping_min = 2.0
	p.damping_max = 5.0
	p.gravity = Vector3(0, -2.0, 0)
	p.scale_amount_curve = _fade_curve()
	p.mesh = _quad(size, glow_material())
	add_child(p)
	return p


## Bright themed beam from the muzzle to where the bullet landed.
func tracer(from: Vector3, to: Vector3, gun: String) -> void:
	var dist := from.distance_to(to)
	if dist < 0.5 or not Evo.is_evo(gun):
		return
	var d: Dictionary = _tracers[_tracer_next]
	_tracer_next = (_tracer_next + 1) % _tracers.size()
	var mi: MeshInstance3D = d["mi"]
	var dir := (to - from) / dist
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var b := Basis.looking_at(dir, up)
	mi.global_transform = Transform3D(b.scaled(Vector3(0.012, 0.012, dist)), from + dir * dist * 0.5)
	mi.visible = true
	d["t"] = 0.0
	d["col"] = (Evo.theme(gun)["b"] as Color)


## Themed spark burst where a bullet hits.
func impact(pos: Vector3, normal: Vector3, gun: String) -> void:
	if not Evo.is_evo(gun):
		return
	var p := _bursts[_burst_next]
	_burst_next = (_burst_next + 1) % _bursts.size()
	_reset_burst(p)
	_fire_burst(p, pos, normal, gun)


func _reset_burst(p: CPUParticles3D) -> void:
	p.spread = 70.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -2.0, 0)


func _fire_burst(p: CPUParticles3D, pos: Vector3, normal: Vector3, gun: String) -> void:
	var th := Evo.theme(gun)
	p.color_ramp = _ramp(th["a"], th["b"])
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	p.global_transform = Transform3D(Basis.looking_at(-n, up), pos + n * 0.02)
	p.restart()


## Themed burst for Evo reload moments: lightning sparks, embers, venom drips
## or frost. `dir` is where it should spray.
func flare(pos: Vector3, dir: Vector3, gun: String, strong: bool) -> void:
	if not Evo.is_evo(gun):
		return
	var th := Evo.theme(gun)
	var p: CPUParticles3D
	if strong:
		p = _big[_big_next]
		_big_next = (_big_next + 1) % _big.size()
	else:
		p = _bursts[_burst_next]
		_burst_next = (_burst_next + 1) % _bursts.size()
	p.spread = 55.0 if strong else 80.0
	match String(th["trail"]):
		"spark":
			p.gravity = Vector3.ZERO
			p.initial_velocity_min = 1.5
			p.initial_velocity_max = 4.5
		"ember":
			p.gravity = Vector3(0, 1.5, 0)
			p.initial_velocity_min = 0.6
			p.initial_velocity_max = 2.5
		"bubble":
			p.gravity = Vector3(0, -3.0, 0)
			p.initial_velocity_min = 0.3
			p.initial_velocity_max = 1.2
		_:
			p.gravity = Vector3(0, -0.8, 0)
			p.initial_velocity_min = 0.4
			p.initial_velocity_max = 2.0
	_fire_burst(p, pos, dir, gun)


## Sound for an Evo reload moment.
func moment_sound(gun: String) -> String:
	match String(Evo.theme(gun).get("animal", "")):
		"wolf":
			return "evo_zap"
		"dragon":
			return "evo_flame"
		"viper":
			return "evo_hiss"
		"seraph":
			return "evo_choir"
		"kitsune":
			return "evo_zap"
		"reaper":
			return "evo_hiss"
	return "evo_frost"


## Evo kill: a burst of the gun's colours, the spirit animal rising from the
## body (level 6+), the banner and a sound.
func kill(pos: Vector3, gun: String, level: int, headshot: bool) -> void:
	if level < 5 or not Evo.is_evo(gun):
		return
	var th := Evo.theme(gun)
	var p := _big[_big_next]
	_big_next = (_big_next + 1) % _big.size()
	_reset_burst(p)
	p.spread = 180.0
	p.gravity = Vector3(0, 1.2, 0)
	_fire_burst(p, pos, Vector3.UP, gun)
	if level >= 6:
		summon_world(pos, gun, 2.4, 1.9)
	if level >= 7:
		dome(pos, gun, 2.2)
	banner(String(th["name"]), "EVO HEADSHOT" if headshot else "EVO KILL", th["a"])
	if sfx != null:
		sfx.play("evo_kill", -2.0, 0.04)


const HOLO := preload("res://game/evo/evo_holo.gdshader")


## LV7: a holographic hex dome in the skin's colours that springs up over the
## spot and fades.
func dome(pos: Vector3, gun: String, radius: float, life: float = 1.6) -> void:
	var th := Evo.theme(gun)
	if th.is_empty():
		return
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 1.0
	sm.radial_segments = 24
	sm.rings = 12
	sm.is_hemisphere = true
	mi.mesh = sm
	var m := ShaderMaterial.new()
	m.shader = HOLO
	m.set_shader_parameter("col", (th["b"] as Color).lerp(th["a"], 0.35))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = pos - Vector3(0, 1.0, 0)
	mi.extra_cull_margin = 4.0
	mi.scale = Vector3.ONE * 0.1
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * radius, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(v: float) -> void: m.set_shader_parameter("fade", v), 1.0, 0.0, life).set_delay(0.2)
	tw.tween_callback(mi.queue_free)


## Your kill ended the match with an Evo gun: big dome, banner and a short
## slow-motion moment.
func final_blow(pos: Vector3, gun: String) -> void:
	var th := Evo.theme(gun)
	if th.is_empty():
		return
	dome(pos, gun, 4.5, 2.6)
	summon_world(pos, gun, 3.2, 2.6)
	banner("FINAL BLOW", String(th["name"]), th["a"])
	if sfx != null:
		sfx.play("evo_roar", 0.0, 0.0)
	Engine.time_scale = 0.35
	get_tree().create_timer(0.9, true, false, true).timeout.connect(func() -> void: Engine.time_scale = 1.0)


## Spirit animal standing in the world (faces the camera, rises and fades).
func summon_world(pos: Vector3, gun: String, size: float, duration: float) -> void:
	var s := make_spirit(gun, size, quality > 0)
	add_child(s)
	s.global_position = pos + Vector3(0, size * 0.4, 0)
	_spirits.append({"node": s, "t": 0.0, "dur": duration, "world": true, "base": s.global_position, "size": size})


## Spirit animal inside the first-person view (child of `parent`, which should
## sit under the camera so the animal faces you).
func summon_view(parent: Node3D, offset: Vector3, gun: String, size: float, duration: float) -> void:
	# Close to the eye the particles overlap a lot, so draw it fainter and thinner.
	var s := make_spirit(gun, size, false, 0.56)
	parent.add_child(s)
	var origin := Vector3(0.05, -0.02, -0.74)
	s.position = origin
	_spirits.append({"node": s, "t": 0.0, "dur": duration, "world": false, "origin": origin, "base": offset, "size": size})
	if sfx != null:
		sfx.play("evo_summon", -3.0, 0.02)


## Removes every running effect at once (used after the loading warm-up).
func clear() -> void:
	for sp: Dictionary in _spirits:
		if is_instance_valid(sp["node"]):
			(sp["node"] as Node).queue_free()
	_spirits.clear()
	for d: Dictionary in _tracers:
		(d["mi"] as MeshInstance3D).visible = false
		d["t"] = 10.0
	for p in _bursts + _big:
		p.emitting = false
	_banner_t = 10.0


func banner(title: String, sub: String, col: Color) -> void:
	_banner.text = title
	_banner_sub.text = sub
	_banner.add_theme_color_override("font_color", col.lightened(0.25))
	_banner.add_theme_color_override("font_outline_color", col.darkened(0.6))
	_banner_t = 0.0


func _build_banner() -> void:
	_banner_layer = CanvasLayer.new()
	_banner_layer.layer = 24
	add_child(_banner_layer)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.offset_left = -400.0
	box.offset_right = 400.0
	box.offset_top = 96.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", -4)
	_banner_layer.add_child(box)
	_banner = Label.new()
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 40)
	_banner.add_theme_constant_override("outline_size", 10)
	box.add_child(_banner)
	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 20)
	_banner_sub.add_theme_constant_override("outline_size", 6)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	box.add_child(_banner_sub)
	box.pivot_offset = Vector2(400, 30)
	box.modulate.a = 0.0
	_banner.set_meta("box", box)


func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("evofx", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	for d: Dictionary in _tracers:
		var t: float = d["t"]
		if t > 1.0:
			continue
		t += delta
		d["t"] = t
		var a := clampf(1.0 - t / 0.14, 0.0, 1.0)
		var c: Color = d["col"]
		(d["mat"] as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, a)
		if a <= 0.0:
			(d["mi"] as MeshInstance3D).visible = false
			d["t"] = 10.0
	_update_spirits(delta)
	# Banner: pop in, hold, fade.
	var box: Control = _banner.get_meta("box")
	if _banner_t < 3.0:
		_banner_t += delta
		var a := clampf(_banner_t / 0.12, 0.0, 1.0) * clampf((2.0 - _banner_t) / 0.4, 0.0, 1.0)
		box.modulate.a = a
		var s := 1.0 + 0.35 * exp(-_banner_t * 12.0)
		box.scale = Vector2(s, s)
	else:
		box.modulate.a = 0.0


func _update_spirits(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	for i in range(_spirits.size() - 1, -1, -1):
		var sp: Dictionary = _spirits[i]
		var node: Node3D = sp["node"]
		if not is_instance_valid(node):
			_spirits.remove_at(i)
			continue
		var t: float = float(sp["t"]) + delta
		sp["t"] = t
		var dur: float = sp["dur"]
		var size: float = sp["size"]
		# Grow in with a little overshoot, then fade out near the end.
		var grow := clampf(t / 0.35, 0.0, 1.0)
		grow = 1.0 + 2.7 * pow(grow - 1.0, 3.0) + 1.7 * pow(grow - 1.0, 2.0)
		node.scale = Vector3.ONE * size * 0.5 * maxf(0.05, grow)
		var fade := clampf((dur - t) / 0.45, 0.0, 1.0)
		set_spirit_alpha(node, fade)
		if t > dur - 0.5:
			set_spirit_emitting(node, false)
		if bool(sp["world"]):
			var base: Vector3 = sp["base"]
			node.global_position = base + Vector3(0, t * 0.6, 0)
			if cam != null:
				var to_cam := cam.global_position - node.global_position
				to_cam.y = 0.0
				if to_cam.length() > 0.01:
					node.global_basis = Basis.looking_at(-to_cam.normalized(), Vector3.UP).scaled(node.scale)
		else:
			var base_v: Vector3 = sp["base"]
			var origin_v: Vector3 = sp.get("origin", base_v)
			var u := clampf(t / 0.55, 0.0, 1.0)
			var ease_u := 1.0 - pow(1.0 - u, 3.0)
			var pos_v := origin_v.lerp(base_v, ease_u)
			node.position = pos_v + Vector3(sin(t * 1.45) * 0.018, sin(t * 2.2) * 0.012, 0.0)
			node.rotation_degrees = Vector3(sin(t * 1.3) * 3.0, -14.0 * ease_u + sin(t * 1.1) * 4.5, 0.0)
		if t >= dur:
			node.queue_free()
			_spirits.remove_at(i)
