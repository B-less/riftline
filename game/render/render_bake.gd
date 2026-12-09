extends Node
## RIFTLINE render pipeline, phase 2: baked lighting.
##
## When a map is on screen for the first time, two orthographic cameras render
## it once into textures:
##   - from the sun: how far each point is from the sun (a static shadow map)
##   - from above:   how high the map is everywhere (used for ambient occlusion)
## surface.gdshader reads those textures every frame, so sun shadows and soft
## contact shadows cost only a few texture reads, even on the Low preset where
## real-time shadows are switched off.
##
## The bake follows the player: the port and the battle royale island each get
## their own bake when you go there. The bake cameras are recognised by the
## shader through their unique far planes (see bake_mode in surface.gdshader).

const SUN_NEAR := 0.05
const SUN_FAR := 701.0        # far - near must match BAKE_SUN_RANGE in surface.gdshader
const H_FAR := 503.0          # far - near must match BAKE_H_RANGE
const M_FAR := 403.0          # far - near must match BAKE_M_RANGE (shade mask)

const AREAS := {
	"port": {"center": Vector3(0, 0, 0), "half": 64.0, "ymin": -4.0, "ymax": 46.0},
	"br": {"center": Vector3(1600, 0, 0), "half": 194.0, "ymin": -8.0, "ymax": 72.0},
	"hope": {"center": Vector3(0, 0, -1600), "half": 34.0, "ymin": -2.0, "ymax": 12.0},
}

## Shadow darkness and AO per quality preset (Low, Medium, High).
const DARK := [0.55, 0.56, 0.58]
const AO := [0.85, 1.0, 1.0]

var world: Node      # PortWorld (sun, player, quality)
var area := ""
var _busy := false
var _check_t := 0.0
var _last_quality := -1
var _last_fade := -1.0
var _sun_tex: ImageTexture
var _h_tex: ImageTexture
var _lut_tex: ImageTexture
var _mask_tex: ImageTexture
var _baked := false
## Player setting (Settings: "Baked shadows"). Off = no extra shading cost.
var enabled := true


func set_enabled(on: bool) -> void:
	enabled = on
	RenderingServer.global_shader_parameter_set("rl_bake_on", 1.0 if (on and _baked) else 0.0)
	var cfg := ConfigFile.new()
	cfg.load("user://graphics.cfg")
	cfg.set_value("graphics", "baked_shadows", on)
	cfg.save("user://graphics.cfg")


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://graphics.cfg") == OK:
		enabled = bool(cfg.get_value("graphics", "baked_shadows", true))


func _process(delta: float) -> void:
	_update_tier()
	_check_t -= delta
	if _busy or _check_t > 0.0:
		return
	_check_t = 0.5
	var want := _area_for(_viewer_pos())
	if want != "" and want != area and _map_ready(want):
		_bake(want)


func _viewer_pos() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		return cam.global_position
	return Vector3.ZERO


func _area_for(p: Vector3) -> String:
	for key: String in AREAS.keys():
		var a: Dictionary = AREAS[key]
		var c: Vector3 = a["center"]
		var h: float = float(a["half"]) + 150.0
		if absf(p.x - c.x) < h and absf(p.z - c.z) < h:
			return key
	return ""


func _map_ready(key: String) -> bool:
	if key == "port":
		return true
	for n in get_tree().get_nodes_in_group("rl_bake_map"):
		if (n as Node3D).global_position.distance_to(AREAS[key]["center"]) < 50.0:
			return true
	return false


## Real-time shadows cover the area near the camera on Medium/High; baked
## shadows take over beyond them. On Low the bake does everything.
func _update_tier() -> void:
	if world == null:
		return
	var q := int(world.get("quality"))
	var sun: DirectionalLight3D = world.get("sun")
	var fade := sun.directional_shadow_max_distance if (sun != null and sun.shadow_enabled) else 0.0
	if q == _last_quality and is_equal_approx(fade, _last_fade):
		return
	_last_quality = q
	_last_fade = fade
	RenderingServer.global_shader_parameter_set("rl_bake_dark", DARK[clampi(q, 0, 2)])
	RenderingServer.global_shader_parameter_set("rl_bake_cheap", 1.0 if q == 0 else 0.0)
	RenderingServer.global_shader_parameter_set("rl_bake_ao", AO[clampi(q, 0, 2)])
	RenderingServer.global_shader_parameter_set("rl_bake_fade", fade)


func _bake_env() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.glow_enabled = false
	e.fog_enabled = false
	e.adjustment_enabled = false
	return e


func _make_vp(size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_scale = 1.0
	vp.use_debanding = false
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	return vp


## The bake must see the full surface shader (it writes the bake values);
## the Low preset's lite shader is switched back on afterwards.
func _bake(key: String) -> void:
	var PW = load("res://game/port_world.gd")
	var was_lite: bool = PW.lite
	if was_lite:
		PW.set_lite(false)
	await _bake_inner(key)
	if was_lite and int(world.get("quality")) == 0:
		PW.set_lite(true)


func _bake_inner(key: String) -> void:
	_busy = true
	var a: Dictionary = AREAS[key]
	var c: Vector3 = a["center"]
	var half: float = a["half"]
	var ymin: float = a["ymin"]
	var ymax: float = a["ymax"]
	var sun: DirectionalLight3D = world.get("sun")
	var fwd := -sun.global_basis.z.normalized()
	var up_hint := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.FORWARD
	var sb := Basis.looking_at(fwd, up_hint)
	var right := sb.x
	var up := sb.y
	# Fit the sun camera around the map box.
	var ext := Vector2.ZERO
	for i in 8:
		var corner := c + Vector3(half if i & 1 else -half, ymax if i & 2 else ymin, half if i & 4 else -half)
		var rel := corner - c
		ext.x = maxf(ext.x, absf(rel.dot(right)))
		ext.y = maxf(ext.y, absf(rel.dot(up)))
	ext += Vector2(2, 2)
	var res_w := 2048 if int(world.get("quality")) > 0 else 1536
	var res_h := clampi(int(round(res_w * ext.y / ext.x)), 256, 2048)
	var origin := c - fwd * 350.0

	var vp_sun := _make_vp(Vector2i(res_w, res_h))
	var cam_sun := Camera3D.new()
	cam_sun.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam_sun.keep_aspect = Camera3D.KEEP_WIDTH
	cam_sun.size = ext.x * 2.0
	cam_sun.near = SUN_NEAR
	cam_sun.far = SUN_FAR
	cam_sun.environment = _bake_env()
	vp_sun.add_child(cam_sun)
	cam_sun.global_transform = Transform3D(sb, origin)
	cam_sun.current = true

	var h_res := 1024 if half < 100.0 else 2048
	var vp_h := _make_vp(Vector2i(h_res, h_res))
	var cam_h := Camera3D.new()
	cam_h.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam_h.keep_aspect = Camera3D.KEEP_WIDTH
	cam_h.size = half * 2.0
	cam_h.near = SUN_NEAR
	cam_h.far = H_FAR
	cam_h.environment = _bake_env()
	vp_h.add_child(cam_h)
	# Looking straight down with image-up = -Z, so image x = +X and image y = +Z.
	cam_h.global_transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3(c.x, ymax + 200.0, c.z))
	cam_h.current = true

	# Pass the bake parameters before rendering (the encode uses them).
	RenderingServer.global_shader_parameter_set("rl_bake_sun_o", origin)
	RenderingServer.global_shader_parameter_set("rl_bake_sun_r", right)
	RenderingServer.global_shader_parameter_set("rl_bake_sun_u", up)
	RenderingServer.global_shader_parameter_set("rl_bake_sun_f", fwd)
	RenderingServer.global_shader_parameter_set("rl_bake_sun_dim", Vector4(ext.x * 2.0, ext.x * 2.0 * float(res_h) / float(res_w), res_w, res_h))
	RenderingServer.global_shader_parameter_set("rl_bake_h_o", Vector3(c.x, 0.0, c.z))
	RenderingServer.global_shader_parameter_set("rl_bake_h_dim", Vector4(half * 2.0, ymin, ymax - ymin, h_res))
	# Old bake must not shade the new bake pass.
	RenderingServer.global_shader_parameter_set("rl_bake_on", 0.0)
	# First find out how this renderer stores colours: OpenGL keeps them as
	# written, the Vulkan renderer encodes them as sRGB. Then write accordingly.
	RenderingServer.global_shader_parameter_set("rl_bake_srgb", 0.0)
	var probe := _make_calibration()
	probe.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var probe_img := probe.get_texture().get_image()
	probe.queue_free()
	var srgb := false
	if probe_img != null and not probe_img.is_empty():
		probe_img.convert(Image.FORMAT_RGBA8)
		var mid := probe_img.get_pixel(64, 2).r   # wrote 0.25; sRGB storage gives ~0.54
		srgb = mid > 0.4
	RenderingServer.global_shader_parameter_set("rl_bake_srgb", 1.0 if srgb else 0.0)

	var vp_cal := _make_calibration()
	vp_sun.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp_h.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp_cal.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(vp_sun):
		_busy = false
		return
	var img_sun := vp_sun.get_texture().get_image()
	var img_h := vp_h.get_texture().get_image()
	var img_cal := vp_cal.get_texture().get_image()
	vp_sun.queue_free()
	vp_h.queue_free()
	vp_cal.queue_free()
	var lut := _build_lut(img_cal)
	if img_sun == null or img_h == null or img_sun.is_empty() or img_h.is_empty():
		_busy = false
		area = key   # don't retry every half second
		return
	img_sun.convert(Image.FORMAT_RGBA8)
	img_h.convert(Image.FORMAT_RGBA8)
	# Sanity check: open ground sits at y = 0, so the most common height value
	# must decode to 0. If this GPU stored the bake differently (colour
	# conversion), skip baked lighting rather than shade the map wrongly.
	if lut.is_empty() or not _ground_ok(img_h, ymin, ymax, lut):
		push_warning("[RenderBake] bake values look wrong on this GPU; baked lighting off")
		_busy = false
		area = key
		return
	_sun_tex = ImageTexture.create_from_image(img_sun)
	_h_tex = ImageTexture.create_from_image(img_h)
	RenderingServer.global_shader_parameter_set("rl_bake_sun", _sun_tex)
	RenderingServer.global_shader_parameter_set("rl_bake_height", _h_tex)
	var lut_img := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for i in 256:
		var v := float(lut[i]) / 255.0
		lut_img.set_pixel(i, 0, Color(v, v, v, 1.0))
	_lut_tex = ImageTexture.create_from_image(lut_img)
	RenderingServer.global_shader_parameter_set("rl_bake_lut", _lut_tex)
	# Most GPUs store the values exactly: then skip the correction reads.
	var exact := true
	for i in range(32, 256):
		if absi(lut[i] - i) > 0:
			exact = false
			break
	RenderingServer.global_shader_parameter_set("rl_bake_lut_on", 0.0 if exact else 1.0)
	# Third pass: the finished shading seen from above, for the Low preset
	# (one texture read per pixel instead of the full shadow + AO lookups).
	var cheap_was := 1.0 if int(world.get("quality")) == 0 else 0.0
	RenderingServer.global_shader_parameter_set("rl_bake_cheap", 0.0)
	var vp_m := _make_vp(Vector2i(h_res, h_res))
	var cam_m := Camera3D.new()
	cam_m.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam_m.keep_aspect = Camera3D.KEEP_WIDTH
	cam_m.size = half * 2.0
	cam_m.near = SUN_NEAR
	cam_m.far = M_FAR
	cam_m.environment = _bake_env()
	vp_m.add_child(cam_m)
	cam_m.global_transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3(c.x, ymax + 150.0, c.z))
	cam_m.current = true
	vp_m.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img_m := vp_m.get_texture().get_image()
	vp_m.queue_free()
	RenderingServer.global_shader_parameter_set("rl_bake_cheap", cheap_was)
	if img_m != null and not img_m.is_empty():
		img_m.convert(Image.FORMAT_RGBA8)
		img_m.generate_mipmaps()
		_mask_tex = ImageTexture.create_from_image(img_m)
		RenderingServer.global_shader_parameter_set("rl_bake_mask", _mask_tex)
	_baked = true
	RenderingServer.global_shader_parameter_set("rl_bake_on", 1.0 if enabled else 0.0)
	area = key
	_busy = false
	print("[RenderBake] baked %s: sun %dx%d, height %d" % [key, res_w, res_h, h_res])


## Renders a 0..255 ramp the same way as the bake (own tiny world), so we can
## see exactly what this GPU does to stored values and undo it.
func _make_calibration() -> SubViewport:
	var vp := _make_vp(Vector2i(256, 4))
	vp.own_world_3d = true
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = 256.0
	cam.near = SUN_NEAR
	cam.far = 50.0
	cam.environment = _bake_env()
	vp.add_child(cam)
	cam.position = Vector3(0, 0, 10)
	cam.current = true
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(256, 8)
	mi.mesh = q
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode cull_disabled;\nglobal uniform float rl_bake_srgb;\nvoid fragment() { ALBEDO = vec3(0.0); SPECULAR = 0.0; ROUGHNESS = 1.0; vec3 v = vec3(floor(UV.x * 256.0) / 255.0); if (rl_bake_srgb > 0.5) { v = mix(v / 12.92, pow((v + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), v)); } EMISSION = v; }\n"
	var m := ShaderMaterial.new()
	m.shader = sh
	mi.material_override = m
	vp.add_child(mi)
	return vp


## lut[stored byte] = the byte the shader wrote. Empty if the ramp is unusable.
func _build_lut(img: Image) -> PackedInt32Array:
	if img == null or img.is_empty():
		return PackedInt32Array()
	img.convert(Image.FORMAT_RGBA8)
	var t := PackedInt32Array()
	t.resize(256)
	for i in 256:
		t[i] = int(round(img.get_pixel(i, 2).r * 255.0))
	if t[0] > t[255]:
		t.reverse()
	# Must rise steadily over the range the bake uses (32..255).
	for i in range(33, 256):
		if t[i] < t[i - 1]:
			return PackedInt32Array()
	if t[255] - t[32] < 180:
		return PackedInt32Array()
	var lut := PackedInt32Array()
	lut.resize(256)
	for s in 256:
		var best := 0
		var best_err := 9999
		for i in 256:
			var e := absi(t[i] - s)
			if e < best_err:
				best_err = e
				best = i
		lut[s] = best
	return lut


func _ground_ok(img: Image, ymin: float, ymax: float, lut: PackedInt32Array) -> bool:
	var counts := {}
	var w := img.get_width()
	var h := img.get_height()
	for y in range(0, h, 16):
		for x in range(0, w, 16):
			var c := img.get_pixel(x, y)
			if c.b < 0.5:
				continue
			var k := lut[clampi(int(round(c.r * 255.0)), 0, 255)]
			counts[k] = int(counts.get(k, 0)) + 1
	var best := -1
	var best_n := 0
	for k: int in counts.keys():
		if int(counts[k]) > best_n:
			best_n = counts[k]
			best = k
	var expect := 32 + int(round((0.0 - ymin) / (ymax - ymin) * 223.0))
	print("[RenderBake] ground check: got %d expected %d" % [best, expect])
	# Allow half a metre of error (small maps like HopeLite have fine height
	# steps, so a few steps off is still correct), and never less than 2 steps.
	var tol := maxi(2, int(ceil(0.5 / (ymax - ymin) * 223.0)))
	return best >= 0 and absi(best - expect) <= tol


## Debug: the last baked textures (for screenshots / tests).
func debug_images() -> Array:
	return [_sun_tex, _h_tex, _mask_tex]
