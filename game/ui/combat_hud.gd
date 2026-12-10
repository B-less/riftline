extends CanvasLayer
const Prof := preload("res://game/util/prof.gd")
## Extra combat HUD on top of the touch controls:
## - PICK UP button for floor weapons
## - Mini radar: enemies show as red dots while they are shooting, loot as yellow
## - Medals: double/triple kills, streaks, headshots, revenge, first blood

const RADAR_RANGE := 45.0
const MapView := preload("res://game/ui/map_view.gd")

var game: Node
var player: Node3D
var weapons: Node
var pickups: Node
var sfx: Node
var touch_hud: CanvasLayer

var _pick_btn: Button
var _radar: Control
var _medal_box: VBoxContainer
var _streak := 0
var _multi := 0
var _last_kill_t := -10.0
var _last_killer := ""
var _first_blood := true
var _lobby: PanelContainer
var _lobby_title: Label
var _lobby_mode: Label
var _lobby_clock: Label
var _lobby_list: GridContainer
var _lobby_start: Button
var _lobby_map: Control
# Battle Royale
var _armor_bar: ProgressBar
var _heal_btn: Button
var _zone_label: Label
var _map_btn: Button
var _map_panel: Control
var _result: PanelContainer
var _result_title: Label
var _result_sub: Label
var _spec_label: Label


func setup() -> void:
	layer = 10
	_pick_btn = Button.new()
	_pick_btn.add_to_group("hud_block")
	_pick_btn.custom_minimum_size = Vector2(210, 66)
	_pick_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_pick_btn.offset_left = -105.0
	_pick_btn.offset_right = 105.0
	_pick_btn.offset_top = -190.0
	_pick_btn.offset_bottom = -124.0
	_pick_btn.add_theme_font_size_override("font_size", 18)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.95, 0.68, 0.2, 0.92)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 0.95, 0.8)
	_pick_btn.add_theme_stylebox_override("normal", sb)
	_pick_btn.add_theme_stylebox_override("hover", sb)
	var sbp := sb.duplicate() as StyleBoxFlat
	sbp.bg_color = Color(1.0, 0.85, 0.4)
	_pick_btn.add_theme_stylebox_override("pressed", sbp)
	_pick_btn.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	_pick_btn.add_theme_color_override("font_pressed_color", Color(0.08, 0.06, 0.02))
	_pick_btn.add_theme_color_override("font_hover_color", Color(0.08, 0.06, 0.02))
	_pick_btn.visible = false
	_pick_btn.pressed.connect(func() -> void: pickups.call("pick_up_focus"))
	add_child(_pick_btn)

	_radar = Control.new()
	_radar.position = Vector2(14, 62)
	_radar.size = Vector2(132, 132)
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar.draw.connect(_draw_radar)
	add_child(_radar)

	_medal_box = VBoxContainer.new()
	_medal_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_medal_box.offset_left = -260.0
	_medal_box.offset_right = 260.0
	_medal_box.offset_top = 150.0
	_medal_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_medal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_medal_box)

	_build_lobby()
	_build_br()
	game.hud_event.connect(_on_event)
	pickups.picked.connect(func(text: String) -> void:
		_medal(text, Color(1.0, 0.85, 0.45), 20, false)
	)


func _build_lobby() -> void:
	_lobby = PanelContainer.new()
	_lobby.set_anchors_preset(Control.PRESET_CENTER)
	_lobby.offset_left = -300.0
	_lobby.offset_right = 300.0
	_lobby.offset_top = -190.0
	_lobby.offset_bottom = 190.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.07, 0.9)
	sb.set_corner_radius_all(12)
	sb.border_width_top = 4
	sb.border_color = Color(1.0, 0.62, 0.15)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	_lobby.add_theme_stylebox_override("panel", sb)
	_lobby.visible = false
	add_child(_lobby)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_lobby.add_child(v)
	_lobby_mode = Label.new()
	_lobby_mode.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_mode.add_theme_font_size_override("font_size", 15)
	_lobby_mode.add_theme_color_override("font_color", Color(1.0, 0.7, 0.3))
	v.add_child(_lobby_mode)
	_lobby_title = Label.new()
	_lobby_title.text = "WAITING FOR PLAYERS"
	_lobby_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_title.add_theme_font_size_override("font_size", 26)
	v.add_child(_lobby_title)
	_lobby_clock = Label.new()
	_lobby_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_clock.add_theme_font_size_override("font_size", 46)
	_lobby_clock.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	v.add_child(_lobby_clock)
	_lobby_list = GridContainer.new()
	_lobby_list.columns = 3
	_lobby_list.add_theme_constant_override("h_separation", 18)
	_lobby_list.add_theme_constant_override("v_separation", 4)
	_lobby_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_lobby_list)
	_lobby_start = Button.new()
	_lobby_start.text = "START NOW"
	_lobby_start.add_to_group("hud_block")
	_lobby_start.custom_minimum_size = Vector2(0, 52)
	_lobby_start.add_theme_font_size_override("font_size", 20)
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(1.0, 0.62, 0.15)
	bs.set_corner_radius_all(8)
	_lobby_start.add_theme_stylebox_override("normal", bs)
	_lobby_start.add_theme_stylebox_override("hover", bs)
	_lobby_start.add_theme_stylebox_override("pressed", bs)
	_lobby_start.add_theme_color_override("font_color", Color(0.08, 0.05, 0.02))
	_lobby_start.add_theme_color_override("font_pressed_color", Color(0.08, 0.05, 0.02))
	_lobby_start.add_theme_color_override("font_hover_color", Color(0.08, 0.05, 0.02))
	_lobby_start.pressed.connect(func() -> void: game.call("start_now"))
	v.add_child(_lobby_start)
	_lobby_map = MapView.new()
	_lobby_map.game = game
	_lobby_map.pick_mode = true
	_lobby_map.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_lobby_map.offset_left = -330.0
	_lobby_map.offset_right = -20.0
	_lobby_map.offset_top = -155.0
	_lobby_map.offset_bottom = 155.0
	_lobby_map.visible = false
	_lobby_map.picked.connect(func(p: Vector3) -> void: game.call("choose_drop", p))
	add_child(_lobby_map)


func _refresh_lobby() -> void:
	for c in _lobby_list.get_children():
		c.queue_free()
	var names: Array = game.call("lobby_names")
	for n in names:
		var l := Label.new()
		l.text = "• " + String(n)
		l.add_theme_font_size_override("font_size", 16)
		if String(n) == String(game.get("local_name")):
			l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
		_lobby_list.add_child(l)
	var m := int(game.get("mode"))
	var mode_name := "LAN MATCH"
	if m == 1:
		mode_name = "FREE-FOR-ALL" if bool(game.get("ffa")) else "PRACTICE"
	if game.get("mode_label") != null and String(game.get("mode_label")) != "":
		mode_name = String(game.get("mode_label"))
	_lobby_mode.text = "%s  •  %d PLAYERS" % [mode_name, names.size()]
	_lobby_start.visible = m == 1 or m == 2


func _process(_delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(_delta)
	Prof.add("combathud", Time.get_ticks_usec() - _pt)


func _process_body(_delta: float) -> void:
	var menu_open := (touch_hud.get("_settings_panel") as Control).visible
	var lob: bool = touch_hud.visible and bool(game.get("in_lobby")) and not menu_open
	if lob != _lobby.visible:
		for btn in (touch_hud.get("_buttons") as Dictionary).values():
			(btn as CanvasItem).visible = not lob
		var ch := touch_hud.get("_crosshair") as CanvasItem
		if ch != null:
			ch.visible = not lob
	_lobby.visible = lob
	var br: Node = game.get("br")
	var br_lobby := lob and (br != null or int(game.get("lan_br_size")) > 0)
	_lobby_map.visible = br_lobby and br != null
	if br_lobby:
		_lobby.offset_left = -560.0
		_lobby.offset_right = -10.0
	else:
		_lobby.offset_left = -300.0
		_lobby.offset_right = 300.0
	_update_br(br)
	if lob:
		var t := float(game.get("lobby_left"))
		_lobby_clock.text = "%d:%02d" % [int(ceil(t)) / 60, int(ceil(t)) % 60]
		_lobby_title.text = "WAITING FOR PLAYERS" if t > 3.0 else "MATCH STARTING"
	var in_game: bool = touch_hud.visible and int(game.get("mode")) != 0 and not lob and not menu_open
	_radar.visible = in_game
	var f: Dictionary = pickups.get("focus")
	_pick_btn.visible = in_game and not f.is_empty()
	if _pick_btn.visible:
		_pick_btn.text = "PICK UP\n%s" % String(pickups.Catalog.GUNS[f["id"]]["name"])
	if in_game:
		_radar.queue_redraw()


# ------------------------------------------------------------------------------
# Radar
# ------------------------------------------------------------------------------

func _draw_radar() -> void:
	var c := _radar.size * 0.5
	var r := c.x
	_radar.draw_circle(c, r, Color(0.04, 0.06, 0.08, 0.55))
	_radar.draw_arc(c, r, 0, TAU, 48, Color(0.6, 0.8, 0.95, 0.5), 2.0, true)
	_radar.draw_arc(c, r * 0.5, 0, TAU, 32, Color(0.6, 0.8, 0.95, 0.18), 1.0, true)
	_radar.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(0.6, 0.8, 0.95, 0.12), 1.0)
	_radar.draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(0.6, 0.8, 0.95, 0.12), 1.0)
	var pp := player.global_position
	var fwd := -player.global_basis.z
	var yaw := atan2(fwd.x, -fwd.z)
	var br: Node = game.get("br")
	var rng := RADAR_RANGE if br == null else 90.0
	var to_screen := func(p: Vector3) -> Vector2:
		var d := Vector2(p.x - pp.x, p.z - pp.z) / rng * r
		return d.rotated(-yaw)
	if br != null:
		var zc: Vector2 = br.get("zone_c")
		var nc: Vector2 = br.get("next_c")
		var zp: Vector2 = to_screen.call(Vector3(zc.x, 0, zc.y))
		var np: Vector2 = to_screen.call(Vector3(nc.x, 0, nc.y))
		_clipped_circle(c + zp, float(br.get("zone_r")) / rng * r, c, r - 1.0, Color(0.35, 0.6, 1.0, 0.9), 2.0)
		if bool(br.get("started")):
			_clipped_circle(c + np, float(br.get("next_r")) / rng * r, c, r - 1.0, Color(1, 1, 1, 0.6), 1.0)
		for b in game.get("_bots"):
			if int(b.get("team")) == 0 and not bool(b.call("is_dead")):
				var tv: Vector2 = to_screen.call((b as Node3D).global_position)
				if tv.length() > r - 4.0:
					tv = tv.normalized() * (r - 4.0)
				_radar.draw_circle(c + tv, 4.0, Color(0.4, 0.7, 1.0))
		for av in (game.get("_avatars") as Dictionary).values():
			if bool(av.get("is_mate")) and (av as Node3D).visible:
				var av_v: Vector2 = to_screen.call((av as Node3D).global_position)
				if av_v.length() > r - 4.0:
					av_v = av_v.normalized() * (r - 4.0)
				_radar.draw_circle(c + av_v, 4.0, Color(0.4, 0.7, 1.0))
	# Loot
	for it: Dictionary in pickups.get("items"):
		if float(it["respawn"]) > 0.0:
			continue
		var v: Vector2 = to_screen.call((it["node"] as Node3D).global_position)
		if v.length() < r - 4.0:
			var col := Color(1.0, 0.8, 0.3, 0.9) if it["kind"] == "gun" else Color(0.6, 1.0, 0.5, 0.9)
			if it["kind"] == "armor":
				col = Color(0.5, 0.7, 1.0, 0.9)
			elif it["kind"] == "med":
				col = Color(1.0, 0.5, 0.5, 0.9)
			_radar.draw_rect(Rect2(c + v - Vector2(2.5, 2.5), Vector2(5, 5)), col)
	# Enemies: visible on the radar while shooting (like unsuppressed fire).
	var enemies: Array = []
	enemies.append_array(game.get("_bots") as Array)
	enemies.append_array((game.get("_avatars") as Dictionary).values())
	for e in enemies:
		var n := e as Node3D
		if not is_instance_valid(n) or not n.visible:
			continue
		if n.has_method("is_dead") and bool(n.call("is_dead")):
			continue
		if (n.has_method("is_friend") and bool(n.call("is_friend"))) or n.get("is_mate") == true:
			continue
		var ft := float(n.get("_flash_t"))
		if ft > 2.5:
			continue
		var v: Vector2 = to_screen.call(n.global_position)
		if v.length() > r - 4.0:
			v = v.normalized() * (r - 4.0)
		var a := clampf(1.0 - ft / 2.5, 0.2, 1.0)
		_radar.draw_circle(c + v, 4.5, Color(1.0, 0.2, 0.15, a))
	# You
	var tri := PackedVector2Array([c + Vector2(0, -8), c + Vector2(6, 6), c + Vector2(-6, 6)])
	_radar.draw_colored_polygon(tri, Color(1.0, 0.85, 0.35))


# ------------------------------------------------------------------------------
# Medals
# ------------------------------------------------------------------------------

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"lobby":
			_refresh_lobby()
		"roster":
			if bool(game.get("in_lobby")):
				_refresh_lobby()
		"feed":
			var feed: Array = game.get("kill_feed")
			if feed.is_empty():
				return
			var e: Dictionary = feed.back()
			if float(e["t"]) > 0.05:
				return
			if String(e["killer"]) == "YOU":
				_on_local_kill(e)
			elif _first_blood and String(e["victim"]) != "YOU":
				_first_blood = false
		"died":
			_streak = 0
			_multi = 0
			_last_killer = String(data.get("killer", ""))
			if pickups != null:
				pickups.call("drop_local_primary")
		"spawn":
			if weapons != null and game != null and game.get("br") == null:
				weapons.call("set_primary", String(game.get("local_gun")))
			_spec_label.visible = false
		"zone":
			_medal(String(data.get("text", "")), Color(0.5, 0.75, 1.0), 24, false)
		"spectate":
			_spec_label.text = "SPECTATING  %s" % String(data.get("name", ""))
			_spec_label.visible = true
		"br_out":
			_show_result("ELIMINATED", "Your team placed #%d of %d" % [int(data["place"]), int(data["teams"])], false)
		"br_result":
			if bool(data.get("win", false)):
				_show_result("CHAMPIONS!", "Last team standing  •  %d kills" % int(game.get("kills")), true)
			elif not _result.visible:
				_show_result("MATCH OVER", "%s won  •  you placed #%d" % [String(data.get("winner", "?")), int(data.get("place", 0))], false)
		"match_over":
			_first_blood = true
			_streak = 0


func _on_local_kill(e: Dictionary) -> void:
	var now := Time.get_ticks_msec() * 0.001
	_multi = _multi + 1 if now - _last_kill_t < 4.0 else 1
	_last_kill_t = now
	_streak += 1
	if _first_blood:
		_first_blood = false
		_medal("FIRST BLOOD", Color(1.0, 0.35, 0.3), 30, true)
	var multi_names := {2: "DOUBLE KILL", 3: "TRIPLE KILL", 4: "FURY KILL", 5: "FRENZY KILL"}
	if _multi >= 2:
		_medal(String(multi_names.get(mini(_multi, 5), "FRENZY KILL")), Color(1.0, 0.75, 0.2), 34, true)
	var streaks := {3: "KILLING SPREE", 5: "RAMPAGE", 7: "UNSTOPPABLE", 10: "LEGENDARY", 15: "GODLIKE"}
	if streaks.has(_streak):
		_medal("%s  •  %d STREAK" % [streaks[_streak], _streak], Color(0.55, 0.85, 1.0), 30, true)
	if String(e["victim"]) == _last_killer and _last_killer != "":
		_last_killer = ""
		_medal("REVENGE", Color(0.9, 0.55, 1.0), 26, false)
	if bool(e["head"]):
		_medal("HEADSHOT", Color(1.0, 0.95, 0.9), 22, false)


func _medal(text: String, col: Color, size: int, loud: bool) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_medal_box.add_child(l)
	while _medal_box.get_child_count() > 3:
		_medal_box.get_child(0).free()
	l.pivot_offset = Vector2(260, size * 0.6)
	l.scale = Vector2(1.6, 1.6)
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.12)
	tw.tween_interval(1.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)
	if loud and sfx != null:
		sfx.play("kill", -3.0)


# ------------------------------------------------------------------------------
# Battle Royale HUD
# ------------------------------------------------------------------------------

func _styled_button(text: String, col: Color, dark_text: bool = true) -> Button:
	var b := Button.new()
	b.text = text
	b.add_to_group("hud_block")
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, sb)
	var fc := Color(0.06, 0.05, 0.03) if dark_text else Color(1, 1, 1)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, fc)
	return b


func _build_br() -> void:
	_armor_bar = ProgressBar.new()
	_armor_bar.max_value = 100
	_armor_bar.show_percentage = false
	_armor_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_armor_bar.offset_left = -145.0
	_armor_bar.offset_right = 145.0
	_armor_bar.offset_top = -46.0
	_armor_bar.offset_bottom = -38.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.35, 0.65, 1.0)
	fill.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.set_corner_radius_all(3)
	_armor_bar.add_theme_stylebox_override("fill", fill)
	_armor_bar.add_theme_stylebox_override("background", bg)
	_armor_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_armor_bar.visible = false
	add_child(_armor_bar)

	_heal_btn = _styled_button("HEAL", Color(0.85, 0.25, 0.25), false)
	_heal_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	# Left of the weapon table: the right side is full of action buttons.
	_heal_btn.offset_left = -316.0
	_heal_btn.offset_right = -196.0
	_heal_btn.offset_top = -150.0
	_heal_btn.offset_bottom = -102.0
	_heal_btn.pressed.connect(func() -> void: game.call("use_med"))
	_heal_btn.visible = false
	add_child(_heal_btn)

	_zone_label = Label.new()
	_zone_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_zone_label.offset_left = -260.0
	_zone_label.offset_right = 260.0
	_zone_label.offset_top = 64.0
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.add_theme_font_size_override("font_size", 18)
	_zone_label.add_theme_constant_override("outline_size", 6)
	_zone_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_zone_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_label.visible = false
	add_child(_zone_label)

	_map_btn = _styled_button("MAP", Color(0.2, 0.24, 0.3, 0.9), false)
	_map_btn.position = Vector2(150, 150)
	_map_btn.size = Vector2(64, 40)
	_map_btn.pressed.connect(func() -> void: _map_panel.visible = not _map_panel.visible)
	_map_btn.visible = false
	add_child(_map_btn)

	_map_panel = MapView.new()
	_map_panel.game = game
	_map_panel.set_anchors_preset(Control.PRESET_CENTER)
	_map_panel.offset_left = -250.0
	_map_panel.offset_right = 250.0
	_map_panel.offset_top = -250.0
	_map_panel.offset_bottom = 250.0
	_map_panel.visible = false
	_map_panel.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and (e as InputEventMouseButton).pressed) or (e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed):
			_map_panel.visible = false
	)
	add_child(_map_panel)

	_spec_label = Label.new()
	_spec_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_spec_label.offset_left = -250.0
	_spec_label.offset_right = 250.0
	_spec_label.offset_top = -140.0
	_spec_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spec_label.add_theme_font_size_override("font_size", 20)
	_spec_label.add_theme_color_override("font_color", Color(0.55, 0.8, 1.0))
	_spec_label.add_theme_constant_override("outline_size", 6)
	_spec_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_spec_label.visible = false
	add_child(_spec_label)

	_result = PanelContainer.new()
	_result.set_anchors_preset(Control.PRESET_CENTER)
	_result.offset_left = -270.0
	_result.offset_right = 270.0
	_result.offset_top = -130.0
	_result.offset_bottom = 130.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.92)
	sb.set_corner_radius_all(12)
	sb.border_width_top = 4
	sb.border_color = Color(1.0, 0.62, 0.15)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	_result.add_theme_stylebox_override("panel", sb)
	_result.visible = false
	add_child(_result)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_result.add_child(v)
	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 44)
	v.add_child(_result_title)
	_result_sub = Label.new()
	_result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub.add_theme_font_size_override("font_size", 18)
	v.add_child(_result_sub)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var watch := _styled_button("KEEP WATCHING", Color(0.25, 0.3, 0.38), false)
	watch.custom_minimum_size = Vector2(190, 52)
	watch.pressed.connect(func() -> void: _result.visible = false)
	row.add_child(watch)
	var back := _styled_button("BACK TO MENU", Color(1.0, 0.62, 0.15))
	back.custom_minimum_size = Vector2(190, 52)
	back.pressed.connect(func() -> void:
		_result.visible = false
		game.call("leave", true)
	)
	row.add_child(back)


func _show_result(title: String, sub: String, win: bool) -> void:
	_result_title.text = title
	_result_title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3) if win else Color(1.0, 0.45, 0.4))
	_result_sub.text = sub
	_result.visible = true
	if win and sfx != null:
		sfx.play("kill", 0.0)


func _update_br(br: Node) -> void:
	var hud_on := touch_hud.visible and not bool(game.get("in_lobby")) and not (touch_hud.get("_settings_panel") as Control).visible
	var on := br != null and hud_on
	var alive := bool(game.get("alive"))
	_armor_bar.visible = on and alive and int(game.get("armor")) > 0
	_armor_bar.value = int(game.get("armor"))
	# Heal button in every mode (2 per life outside Battle Royale).
	var meds := int(game.get("meds"))
	var healing := bool(game.get("weapons").call("is_healing")) if game.get("weapons") != null else false
	_heal_btn.visible = hud_on and alive and meds > 0 and int(game.get("mode")) != 0
	_heal_btn.text = "HEALING..." if healing else "HEAL x%d" % meds
	_heal_btn.disabled = healing or int(game.get("health")) >= 100
	_map_btn.visible = on
	if not on:
		_map_panel.visible = false
		_zone_label.visible = false
		if br == null:
			_result.visible = false
		return
	# Hide the "Respawning..." death text: no respawns in Battle Royale.
	var dl := touch_hud.get("_death_label") as Label
	if dl != null and not alive and not _result.visible:
		dl.visible = false
	var t := float(br.call("time_to_next"))
	var txt := ""
	if bool(br.get("shrinking")):
		txt = "ZONE CLOSING  %d:%02d" % [int(t) / 60, int(t) % 60]
	elif int(br.get("phase")) < br.PHASES.size():
		txt = "ZONE SHRINKS IN  %d:%02d" % [int(t) / 60, int(t) % 60]
	else:
		txt = "FINAL ZONE"
	txt += "   •   %d TEAMS LEFT" % int(br.call("teams_alive"))
	var out := alive and bool(br.call("outside", (game.get("player") as Node3D).global_position))
	if out:
		txt = "OUTSIDE THE ZONE - GET TO SAFETY!\n" + txt
	_zone_label.text = txt
	_zone_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35) if out else Color(0.75, 0.88, 1.0))
	_zone_label.visible = true


## Draws a circle outline but only the parts inside the radar disc.
func _clipped_circle(center: Vector2, radius: float, clip_c: Vector2, clip_r: float, col: Color, w: float) -> void:
	var n := 72
	var prev := center + Vector2(radius, 0)
	for i in range(1, n + 1):
		var a := TAU * float(i) / float(n)
		var p := center + Vector2(cos(a), sin(a)) * radius
		if prev.distance_to(clip_c) <= clip_r and p.distance_to(clip_c) <= clip_r:
			_radar.draw_line(prev, p, col, w, true)
		prev = p
