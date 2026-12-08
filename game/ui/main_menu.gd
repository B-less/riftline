extends CanvasLayer
## Title / lobby screen: name, Practice vs bots, Host LAN game, Join LAN game.
## The port slowly orbits behind the menu.

signal practice_requested(difficulty: int, bots: int)
signal host_requested
signal join_requested(ip: String)

const PROFILE := "user://profile.cfg"

var discovery: Node
var menu_cam: Camera3D
var _name_edit: LineEdit
var _diff: OptionButton
var _bots: OptionButton
var _ip_edit: LineEdit
var _rooms_box: VBoxContainer
var _status: Label
var _orbit_t: float = 0.0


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

	v.add_child(_label("PRACTICE"))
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
	var play := _button("PLAY", Color(0.95, 0.55, 0.2))
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.pressed.connect(func() -> void:
		practice_requested.emit(_diff.selected, [2, 4, 6, 8][_bots.selected])
	)
	prow.add_child(play)

	v.add_child(_label("LAN MULTIPLAYER  (same Wi-Fi or hotspot)"))
	var host := _button("HOST GAME", Color(0.3, 0.75, 0.5))
	host.pressed.connect(func() -> void: host_requested.emit())
	v.add_child(host)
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
		return String(cfg.get_value("profile", "name", ""))
	return ""


func _save_name() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "name", _name_edit.text.strip_edges())
	cfg.save(PROFILE)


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
	if not visible or menu_cam == null or not menu_cam.is_inside_tree():
		return
	_orbit_t += delta * 0.06
	var eye := Vector3(sin(_orbit_t) * 48.0, 16.0, cos(_orbit_t) * 48.0)
	menu_cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, 2, 0) - eye, Vector3.UP), eye)
