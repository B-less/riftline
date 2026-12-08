extends CanvasLayer
## Title / lobby screen: name, Practice vs bots, Host LAN game, Join LAN game.
## The port slowly orbits behind the menu.

signal practice_requested(difficulty: int, bots: int, ffa: bool)
signal host_requested
signal br_requested(difficulty: int, team_size: int)
signal host_br_requested(team_size: int)
signal join_requested(ip: String)
signal loadout_changed(outfit: String, camo: String)
signal primary_changed(gun: String)

const Soldier := preload("res://game/actors/soldier.gd")
const Models := preload("res://game/weapons/weapon_models.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")

const PROFILE := "user://profile.cfg"

var discovery: Node
var menu_cam: Camera3D
var _name_edit: LineEdit
var _diff: OptionButton
var _ffa_btn: Button
var _br_team: OptionButton
var _bots: OptionButton
var _ip_edit: LineEdit
var _rooms_box: VBoxContainer
var _status: Label
var _orbit_t: float = 0.0
var world: Node
var outfit: String = "Woodland"
var camo: String = "Factory"
var primary: String = "ar"
var _loadout: PanelContainer
var _preview_root: Node3D
var _preview_soldier: Node3D
var _preview_gun: Node3D
var _preview_models: RefCounted


func _ready() -> void:
	layer = 30
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05, 0.45)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 24.0
	panel.offset_right = 24.0 + 470.0
	panel.offset_top = 18.0
	panel.offset_bottom = -18.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.82)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	var title := Label.new()
	title.text = "RIFTLINE"
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Port District  •  LAN combat"
	sub.add_theme_color_override("font_color", Color(0.75, 0.78, 0.82))
	v.add_child(sub)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(0, 46)
	_name_edit.text = _load_name()
	_name_edit.text_changed.connect(func(_t: String) -> void: _save_name())
	v.add_child(_label("CALLSIGN"))
	v.add_child(_name_edit)
	var lo := _button("LOADOUT  •  SKINS", Color(0.75, 0.55, 0.95))
	lo.pressed.connect(_toggle_loadout)
	v.add_child(lo)

	v.add_child(_label("PLAY VS BOTS"))
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 8)
	v.add_child(mrow)
	_ffa_btn = _button("FREE-FOR-ALL", Color(0.95, 0.35, 0.3))
	_ffa_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ffa_btn.pressed.connect(func() -> void:
		practice_requested.emit(_diff.selected, [3, 5, 7, 9][_bots.selected], true)
	)
	mrow.add_child(_ffa_btn)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	v.add_child(prow)
	_diff = OptionButton.new()
	for d in ["Easy", "Normal", "Hard"]:
		_diff.add_item(d)
	_diff.select(1)
	_diff.custom_minimum_size = Vector2(130, 46)
	prow.add_child(_diff)
	_bots = OptionButton.new()
	for n in [2, 4, 6, 8]:
		_bots.add_item("%d bots" % n)
	_bots.select(1)
	_bots.custom_minimum_size = Vector2(120, 46)
	prow.add_child(_bots)
	var play := _button("PRACTICE", Color(0.95, 0.55, 0.2))
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.pressed.connect(func() -> void:
		practice_requested.emit(_diff.selected, [2, 4, 6, 8][_bots.selected], false)
	)
	prow.add_child(play)

	v.add_child(_label("BATTLE ROYALE  (12 players, last team standing)"))
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	v.add_child(brow)
	_br_team = OptionButton.new()
	for t in ["Solo", "Duo", "Squad (4)"]:
		_br_team.add_item(t)
	_br_team.select(2)
	_br_team.custom_minimum_size = Vector2(150, 46)
	brow.add_child(_br_team)
	var brb := _button("BATTLE ROYALE", Color(0.35, 0.6, 1.0))
	brb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brb.pressed.connect(func() -> void:
		br_requested.emit(_diff.selected, [1, 2, 4][_br_team.selected])
	)
	brow.add_child(brb)

	v.add_child(_label("LAN MULTIPLAYER  (same Wi-Fi or hotspot)"))
	var host := _button("HOST GAME", Color(0.3, 0.75, 0.5))
	host.pressed.connect(func() -> void: host_requested.emit())
	v.add_child(host)
	var hbr := _button("HOST BATTLE ROYALE  (teams from the box above)", Color(0.35, 0.6, 1.0))
	hbr.pressed.connect(func() -> void: host_br_requested.emit([1, 2, 4][_br_team.selected]))
	v.add_child(hbr)
	var games := _label("Games found nearby:")
	games.add_theme_font_size_override("font_size", 14)
	v.add_child(games)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 6)
	v.add_child(_rooms_box)
	var none := Label.new()
	none.text = "Searching..."
	none.add_theme_color_override("font_color", Color(0.6, 0.62, 0.66))
	_rooms_box.add_child(none)
	var jrow := HBoxContainer.new()
	jrow.add_theme_constant_override("separation", 8)
	v.add_child(jrow)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Host IP, e.g. 192.168.43.1"
	_ip_edit.custom_minimum_size = Vector2(0, 46)
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow.add_child(_ip_edit)
	var join := _button("JOIN", Color(0.35, 0.6, 0.95))
	join.custom_minimum_size = Vector2(100, 46)
	join.pressed.connect(func() -> void:
		if _ip_edit.text.strip_edges() != "":
			join_requested.emit(_ip_edit.text.strip_edges())
	)
	jrow.add_child(join)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(1.0, 0.6, 0.5))
	v.add_child(_status)

	menu_cam = Camera3D.new()
	menu_cam.fov = 60.0
	menu_cam.far = 900.0


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.55, 0.8, 0.95))
	return l


func _button(t: String, c: Color) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 50)
	var n := StyleBoxFlat.new()
	n.bg_color = c.darkened(0.35)
	n.set_corner_radius_all(6)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = c.darkened(0.15)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_font_size_override("font_size", 18)
	return b


func player_name() -> String:
	var n := _name_edit.text.strip_edges()
	return n if n != "" else "Player%d" % (randi() % 900 + 100)


func _load_name() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) == OK:
		outfit = String(cfg.get_value("profile", "outfit", "Woodland"))
		camo = String(cfg.get_value("profile", "camo", "Factory"))
		primary = String(cfg.get_value("profile", "primary", "ar"))
		return String(cfg.get_value("profile", "name", ""))
	return ""


func _save_name() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "name", _name_edit.text.strip_edges())
	cfg.set_value("profile", "outfit", outfit)
	cfg.set_value("profile", "camo", camo)
	cfg.set_value("profile", "primary", primary)
	cfg.save(PROFILE)


# ------------------------------------------------------------------------------
# Loadout (skins) with a live 3D preview
# ------------------------------------------------------------------------------

func _toggle_loadout() -> void:
	if _loadout == null:
		_build_loadout()
	_loadout.visible = not _loadout.visible


func _swatch_button(text: String, c: Color, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(128, 44)
	var n := StyleBoxFlat.new()
	n.bg_color = c
	n.set_corner_radius_all(6)
	n.border_color = Color(1, 1, 1, 0.35)
	n.set_border_width_all(1)
	var h := n.duplicate() as StyleBoxFlat
	h.border_color = Color(1.0, 0.8, 0.35)
	h.set_border_width_all(3)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color.WHITE if c.get_luminance() < 0.55 else Color.BLACK)
	b.add_theme_constant_override("outline_size", 3)
	b.pressed.connect(on_press)
	return b


func _build_loadout() -> void:
	_loadout = PanelContainer.new()
	_loadout.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_loadout.offset_left = -640.0
	_loadout.offset_right = -18.0
	_loadout.offset_top = 18.0
	_loadout.offset_bottom = -18.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.92)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_loadout.add_theme_stylebox_override("panel", sb)
	add_child(_loadout)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_loadout.add_child(h)

	# 3D preview in its own little world
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(250, 0)
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	svc.add_child(sv)
	_preview_root = Node3D.new()
	sv.add_child(_preview_root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.65)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	_preview_root.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30, 35, 0)
	key.light_energy = 1.4
	_preview_root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 200, 0)
	rim.light_color = Color(1.0, 0.75, 0.45)
	rim.light_energy = 0.9
	_preview_root.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 38.0
	_preview_root.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.15, 3.6), Vector3(0, 0.95, 0))
	_rebuild_preview()

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	h.add_child(right)
	var t := Label.new()
	t.text = "LOADOUT"
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	right.add_child(t)
	right.add_child(_label("PRIMARY WEAPON"))
	var pg := GridContainer.new()
	pg.columns = 2
	right.add_child(pg)
	var class_col := {"rifle": Color(0.25, 0.32, 0.45), "smg": Color(0.3, 0.42, 0.3), "shotgun": Color(0.45, 0.3, 0.22),
		"sniper": Color(0.4, 0.25, 0.4), "dmr": Color(0.35, 0.33, 0.22)}
	for gid: String in Catalog.PRIMARIES:
		var gdef: Dictionary = Catalog.GUNS[gid]
		pg.add_child(_swatch_button(String(gdef["name"]), class_col.get(gdef["class"], Color(0.3, 0.3, 0.3)), func() -> void:
			primary = gid
			_save_name()
			primary_changed.emit(primary)
		))
	right.add_child(_label("OUTFIT"))
	var og := GridContainer.new()
	og.columns = 2
	right.add_child(og)
	for o: String in Soldier.OUTFITS.keys():
		var oc: Color = (Soldier.OUTFITS[o] as Array)[0]
		og.add_child(_swatch_button(o, oc, func() -> void:
			outfit = o
			_save_name()
			_rebuild_preview()
			loadout_changed.emit(outfit, camo)
		))
	right.add_child(_label("WEAPON CAMO"))
	var cg := GridContainer.new()
	cg.columns = 2
	right.add_child(cg)
	for c: String in Models.CAMOS.keys():
		var arr: Array = Models.CAMOS[c]
		var cc: Color = arr[1] if c != "Dragon Gold" else Color(1.0, 0.75, 0.3)
		cg.add_child(_swatch_button(c, cc, func() -> void:
			camo = c
			_save_name()
			loadout_changed.emit(outfit, camo)
		))
	var done := _button("DONE", Color(0.3, 0.75, 0.5))
	done.pressed.connect(func() -> void: _loadout.visible = false)
	right.add_child(done)
	_loadout.visible = false


func _rebuild_preview() -> void:
	if _preview_root == null or world == null:
		return
	if _preview_soldier != null:
		_preview_soldier.queue_free()
	_preview_soldier = Soldier.new()
	_preview_root.add_child(_preview_soldier)
	_preview_soldier.setup(world, outfit, Color(1.0, 0.65, 0.25))
	_preview_soldier.set_motion(0.0, 0.0, 0.0, 0.0)
	_preview_soldier.rotation_degrees.y = 200.0


func set_status(t: String) -> void:
	_status.text = t


func open(world_parent: Node3D) -> void:
	visible = true
	if menu_cam.get_parent() == null:
		world_parent.add_child(menu_cam)
	menu_cam.current = true
	if discovery != null:
		discovery.start_listen()
		if not discovery.rooms_changed.is_connected(_refresh_rooms):
			discovery.rooms_changed.connect(_refresh_rooms)
	_refresh_rooms()


func close() -> void:
	visible = false
	if discovery != null and discovery.rooms_changed.is_connected(_refresh_rooms):
		discovery.rooms_changed.disconnect(_refresh_rooms)


func _refresh_rooms() -> void:
	for c in _rooms_box.get_children():
		c.queue_free()
	var rooms: Dictionary = discovery.rooms if discovery != null else {}
	if rooms.is_empty():
		var none := Label.new()
		none.text = "Searching... (or type the host's IP below)"
		none.add_theme_color_override("font_color", Color(0.6, 0.62, 0.66))
		_rooms_box.add_child(none)
		return
	for ip: String in rooms.keys():
		var r: Dictionary = rooms[ip]
		var b := _button("JOIN  %s  (%d players)  %s" % [r["name"], int(r["players"]), ip], Color(0.35, 0.6, 0.95))
		b.pressed.connect(func() -> void: join_requested.emit(ip))
		_rooms_box.add_child(b)


func _process(delta: float) -> void:
	if _preview_soldier != null and _loadout != null and _loadout.visible:
		_preview_soldier.rotation.y += delta * 0.6
	if not visible or menu_cam == null or not menu_cam.is_inside_tree():
		return
	_orbit_t += delta * 0.06
	var eye := Vector3(sin(_orbit_t) * 48.0, 16.0, cos(_orbit_t) * 48.0)
	menu_cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, 2, 0) - eye, Vector3.UP), eye)
