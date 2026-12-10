extends CanvasLayer
## One-tap performance test (Settings -> "Run performance test").
## Turns one thing off at a time for a couple of seconds, measures the frame
## time, and lists how many milliseconds each one costs on THIS device.
## That tells us exactly what to cut for a given phone or tablet.

var main: Node
var _label: Label
var _results: Array = []


static func run(main_node: Node) -> void:
	var t: CanvasLayer = load("res://game/util/perf_test.gd").new()
	t.main = main_node
	t.layer = 90
	main_node.add_child(t)


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -330.0
	panel.offset_right = 330.0
	panel.offset_top = -230.0
	panel.offset_bottom = 230.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.9)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	panel.add_child(v)
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 17)
	_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_label)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(0, 48)
	close.pressed.connect(queue_free)
	v.add_child(close)
	_run()


func _steps() -> Array:
	var world: Node = main.get("world")
	var weapons: Node = main.get("weapons")
	var env: Environment = world.get("env")
	var probe: Node3D = world.get("probe")
	var vp := get_viewport()
	var vprid := vp.get_viewport_rid()
	var soldiers: Array = []
	for n in main.find_children("*", "", true, false):
		if n.get("tree") != null and n.has_method("set_motion"):
			soldiers.append(n)
	var huds: Array = []
	for c in main.get_children():
		if c is CanvasLayer and c != self:
			huds.append(c)
	var res: float = vp.scaling_3d_scale
	var bake_on: float = float(RenderingServer.global_shader_parameter_get("rl_bake_on"))
	var fog: bool = env.fog_enabled
	var bg := env.background_mode
	var bg_col := env.background_color
	var amb_src := env.ambient_light_source
	var amb_col := env.ambient_light_color
	var refl := env.reflected_light_source
	var probe_vis: bool = probe != null and probe.visible
	var adj: bool = env.adjustment_enabled
	var tm := env.tonemap_mode
	var occ: bool = vp.use_occlusion_culling
	var steps := [
		["Baked shadows", func(): RenderingServer.global_shader_parameter_set("rl_bake_on", 0.0), func(): RenderingServer.global_shader_parameter_set("rl_bake_on", bake_on)],
		["Fog", func(): env.fog_enabled = false, func(): env.fog_enabled = fog],
		["Sky (plain colour instead)", func():
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(0.55, 0.62, 0.72),
			func():
				env.background_mode = bg
				env.background_color = bg_col],
		["Sky lighting / reflections", func():
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.55, 0.55, 0.6)
			env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED,
			func():
				env.ambient_light_source = amb_src
				env.ambient_light_color = amb_col
				env.reflected_light_source = refl],
		["Reflection probe", func(): if probe: probe.visible = false, func(): if probe: probe.visible = probe_vis],
		["Colour grading + tone mapping", func():
			env.adjustment_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR,
			func():
				env.adjustment_enabled = adj
				env.tonemap_mode = tm],
		["Occlusion culling", func(): RenderingServer.viewport_set_use_occlusion_culling(vprid, false), func(): RenderingServer.viewport_set_use_occlusion_culling(vprid, occ)],
		["Your gun (viewmodel)", func(): weapons.visible = false, func(): weapons.visible = true],
		["Soldiers / bots", func():
			for s in soldiers: if is_instance_valid(s): s.visible = false,
			func():
				for s in soldiers: if is_instance_valid(s): s.visible = true],
		["HUD / buttons", func():
			for h in huds: h.visible = false,
			func():
				for h in huds: h.visible = true],
		["Resolution %d%% -> 35%%" % roundi(res * 100.0), func(): vp.scaling_3d_scale = 0.35, func(): vp.scaling_3d_scale = res],
	]
	# Only list what is actually on right now (Low already turns some off).
	var keep := []
	for st in steps:
		var n := String(st[0])
		if (n == "Fog" and not fog) or (n == "Baked shadows" and bake_on < 0.5) \
				or (n == "Reflection probe" and not probe_vis) \
				or (n == "Colour grading + tone mapping" and not adj and tm == Environment.TONE_MAPPER_LINEAR) \
				or (n == "Sky lighting / reflections" and amb_src != Environment.AMBIENT_SOURCE_SKY and refl == Environment.REFLECTION_SOURCE_DISABLED) \
				or (n == "Occlusion culling" and not occ) or (n.begins_with("Resolution") and res <= 0.36):
			continue
		keep.append(st)
	return keep


func _measure(seconds: float) -> float:
	await get_tree().create_timer(0.6).timeout   # let it settle
	var t0 := Time.get_ticks_usec()
	var frames := 0
	while Time.get_ticks_usec() - t0 < int(seconds * 1000000.0):
		await get_tree().process_frame
		frames += 1
	return float(Time.get_ticks_usec() - t0) / 1000.0 / maxf(1.0, float(frames))


func _run() -> void:
	var world: Node = main.get("world")
	var game0 = main.get("game")
	if game0 == null or int(game0.get("mode")) == 0:
		_label.text = "PERFORMANCE TEST\n\nStart a match first (PLAY -> Practice -> START), then open Menu -> Settings -> Run performance test.\n\nThe main menu is not what we need to measure."
		return
	var auto_res: bool = bool(world.get("auto_res"))
	world.call("set_auto_res", false, false)
	# Measure the game, not the menu: close the menu and look through your eyes.
	var menu = main.get("menu")
	var game = main.get("game")
	if menu != null and bool(menu.visible) and game != null and int(game.get("mode")) != 0:
		menu.call("close")
		var pl = main.get("player")
		if pl != null:
			(pl.get("camera") as Camera3D).current = true
		var hud = main.get("touch_hud")
		if hud != null:
			hud.visible = true
	_label.text = "Measuring... keep still for about 40 seconds."
	var base := await _measure(2.0)
	var lines: Array = []
	var steps := _steps()
	for i in steps.size():
		var s: Array = steps[i]
		_label.text = "Measuring %d / %d: %s" % [i + 1, steps.size(), s[0]]
		# Measure with and without it back to back, so heat and slow drift
		# on the device don't show up as savings.
		var on_ms := await _measure(1.2)
		(s[1] as Callable).call()
		var off_ms := await _measure(1.2)
		(s[2] as Callable).call()
		lines.append([String(s[0]), on_ms - off_ms])
	world.call("set_auto_res", auto_res, false)
	lines.sort_custom(func(a, b) -> bool: return float(a[1]) > float(b[1]))
	var qn: Array = ["LOW", "MEDIUM", "HIGH"]
	var txt := "PERFORMANCE TEST (graphics: %s)\nNormal frame: %.0f ms (%.0f FPS)\nTime saved by turning off:\n" % [qn[clampi(int(world.get("quality")), 0, 2)], base, 1000.0 / maxf(1.0, base)]
	for l in lines:
		txt += "  %-30s %+.0f ms\n" % [l[0], -float(l[1])]
	txt += "\nScreenshot this and send it."
	_label.text = txt
