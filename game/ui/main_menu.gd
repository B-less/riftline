extends CanvasLayer
## Main menu: profile card, PLAY / LOADOUT / MULTIPLAYER tabs, your soldier in
## 3D in the middle, mode cards and a big START button. The port slowly orbits
## behind it.

signal practice_requested(difficulty: int, bots: int, ffa: bool, map: String)
signal host_requested(map: String)
signal br_requested(difficulty: int, team_size: int)
signal host_br_requested(team_size: int)
signal join_requested(ip: String)
signal loadout_changed(outfit: String, camo: String)
signal primary_changed(gun: String)
signal evo_changed
signal guns_changed(list: Array)

const Admin := preload("res://game/util/admin.gd")
const Soldier := preload("res://game/actors/soldier.gd")
const Models := preload("res://game/weapons/weapon_models.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")
const UI := preload("res://game/ui/ui_theme.gd")
const Evo := preload("res://game/evo/evo.gd")
const EvoFx := preload("res://game/evo/evo_fx.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")

const PROFILE := "user://profile.cfg"
const MODES := {
	"practice": ["PRACTICE", "You vs bots. Warm up, try guns, no score limit.", "TRAINING"],
	"ffa": ["FREE-FOR-ALL", "Everyone vs everyone. First to 20 kills or most kills in 8 minutes.", "8 MIN"],
	"br": ["BATTLE ROYALE", "12 players on Riftline Island. Loot, survive the zone, be the last team standing.", "12 PLAYERS"],
}

var discovery: Node
var menu_cam: Camera3D
var world: Node
var outfit: String = "Woodland"
var camo: String = "Factory"
var primary: String = "ar"
## Guns you carry (1-3). The first one is the main gun (shown in the menu).
var guns: Array[String] = ["ar"]
const MAX_GUNS := 3
var xp: int = 0

var _name_edit: LineEdit
var _ip_edit: LineEdit
var _rooms_box: VBoxContainer
var _status: Label
var _orbit_t: float = 0.0
var _level_label: Label
var _xp_bar: ProgressBar
var _pages: Dictionary = {}
var _tabs: Dictionary = {}
var _mode: String = "br"
var _mode_cards: Dictionary = {}
var _difficulty: int = 1
var _bots_idx: int = 1
var _team_idx: int = 2
var _lan_mode: String = "dm"
var _map: String = "port"
var _duel_note: Label
var _map_row: Control
var _lan_map_row: Control
var _bots_row: Control
var _team_row: Control
var _lan_team_row: Control
var _start_btn: Button
var _gun_label: Label
var _rooms_label: Label

var _preview_root: Node3D
var _preview_soldier: Node3D
var _preview_cam: Camera3D
var _preview_spirit: Node3D
var _preview_sv: SubViewport
var _preview_kit: Node3D   # Evo kit on the menu soldier (its gyro core spins)
## Weak GPUs (PowerVR GE8300 etc.): the world behind the menu is drawn ONCE
## into a small picture and the main 3D view is switched off while the menu
## is open. The orbiting live view cost ~250 ms a frame on the SM1 tablet.
var _still_tex: TextureRect
var _still_vp: SubViewport
var _still_cam: Camera3D
var _still_on := false
var _still_age := 0.0
var _primary_btns: Dictionary = {}
var _evo_list: VBoxContainer
var _evo_tokens: Label


func _ready() -> void:
	layer = 30
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UI.get_theme()
	add_child(root)
	_load_profile()
	_build_backdrop(root)
	_build_preview(root)
	_build_profile_card(root)
	_build_nav(root)
	_build_play_page(root)
	_build_loadout_page(root)
	_build_evo_page(root)
	_build_lan_page(root)
	for pg: Control in _pages.values():
		_touch_scrollable((pg.get_child(0) as Node).get_child(0))
	_status = Label.new()
	_status.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_status.offset_left = 26.0
	_status.offset_top = -44.0
	_status.offset_right = 560.0
	_status.offset_bottom = -14.0
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	root.add_child(_status)
	_select_tab("play")
	menu_cam = Camera3D.new()
	menu_cam.fov = 60.0
	menu_cam.far = 900.0


# ------------------------------------------------------------------------------
# Layout pieces
# ------------------------------------------------------------------------------

func _build_backdrop(root: Control) -> void:
	for side in ["left", "right", "bottom"]:
		var g := Gradient.new()
		g.set_color(0, Color(0.02, 0.025, 0.035, 0.92))
		g.set_color(1, Color(0.02, 0.025, 0.035, 0.0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.width = 64
		gt.height = 64
		var tr := TextureRect.new()
		tr.texture = gt
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		match side:
			"left":
				tr.set_anchors_preset(Control.PRESET_LEFT_WIDE)
				tr.offset_right = 520.0
			"right":
				gt.fill_from = Vector2(1, 0)
				gt.fill_to = Vector2(0, 0)
				tr.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
				tr.offset_left = -560.0
			"bottom":
				gt.fill_from = Vector2(0, 1)
				gt.fill_to = Vector2(0, 0)
				tr.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
				tr.offset_top = -180.0
		root.add_child(tr)
	# Thin accent line across the top
	var line := ColorRect.new()
	line.color = UI.ACCENT
	line.set_anchors_preset(Control.PRESET_TOP_WIDE)
	line.offset_bottom = 3.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(line)


func _build_profile_card(root: Control) -> void:
	var card := PanelContainer.new()
	card.position = Vector2(22, 18)
	card.custom_minimum_size = Vector2(340, 0)
	card.add_theme_stylebox_override("panel", UI.box(Color(0.06, 0.07, 0.09, 0.88), 4, 0.0, Color(1, 1, 1, 0.08), 1))
	root.add_child(card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	card.add_child(h)
	var av := PanelContainer.new()
	av.custom_minimum_size = Vector2(56, 56)
	av.add_theme_stylebox_override("panel", UI.box(UI.ACCENT, 4))
	h.add_child(av)
	var ini := UI.title("R", 34, Color(0.08, 0.06, 0.03))
	ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	av.add_child(ini)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "TAP TO SET CALLSIGN"
	_name_edit.max_length = 16
	_name_edit.text = _saved_name
	_name_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_name_edit.add_theme_font_override("font", UI.bold)
	_name_edit.add_theme_font_size_override("font_size", 24)
	_name_edit.text_changed.connect(func(t: String) -> void:
		if Admin.is_code(t):
			# Secret admin code: toggle admin, keep the old callsign.
			var on := not Admin.is_on()
			Admin.set_on(on)
			_name_edit.text = _saved_name
			_name_edit.release_focus()
			ini.text = _saved_name.left(1).to_upper() if _saved_name != "" else "R"
			_show_admin_notice(on)
			return
		_saved_name = t.strip_edges()
		ini.text = t.strip_edges().left(1).to_upper() if t.strip_edges() != "" else "R"
		_save_profile()
	)
	ini.text = _saved_name.left(1).to_upper() if _saved_name != "" else "R"
	v.add_child(_name_edit)
	var lv := HBoxContainer.new()
	v.add_child(lv)
	_level_label = UI.title("", 15, UI.ACCENT_2)
	lv.add_child(_level_label)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(150, 6)
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp_bar.add_theme_stylebox_override("fill", UI.box(UI.ACCENT, 2))
	_xp_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.12), 2))
	lv.add_child(_xp_bar)
	_update_level()


func _build_nav(root: Control) -> void:
	var nav := VBoxContainer.new()
	nav.position = Vector2(22, 118)
	nav.add_theme_constant_override("separation", 10)
	root.add_child(nav)
	for tab in [["play", "PLAY"], ["loadout", "LOADOUT"], ["evo", "EVO GUNS"], ["lan", "MULTIPLAYER"]]:
		var b := Button.new()
		b.text = "  " + String(tab[1])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(230, 56)
		b.add_theme_font_size_override("font_size", 24)
		var id: String = tab[0]
		b.pressed.connect(func() -> void: _select_tab(id))
		nav.add_child(b)
		_tabs[id] = b
	var hint := UI.title("v0.6  •  LAN + BOTS", 13, Color(0.5, 0.55, 0.6))
	nav.add_child(hint)


func _select_tab(id: String) -> void:
	for k: String in _pages.keys():
		(_pages[k] as Control).visible = k == id
	for k: String in _tabs.keys():
		var b: Button = _tabs[k]
		if k == id:
			b.add_theme_stylebox_override("normal", UI.box(Color(0.14, 0.12, 0.08, 0.95), 3, 0.18, UI.ACCENT, 2))
			b.add_theme_color_override("font_color", UI.ACCENT_2)
		else:
			b.remove_theme_stylebox_override("normal")
			b.remove_theme_color_override("font_color")
	if id == "lan" and discovery != null:
		_refresh_rooms()
	if id == "evo":
		_refresh_evo_page()


func _page(root: Control, id: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -440.0
	panel.offset_right = -20.0
	panel.offset_top = 18.0
	panel.offset_bottom = -18.0
	panel.add_theme_stylebox_override("panel", UI.box(Color(0.05, 0.06, 0.08, 0.86), 6, 0.0, Color(1, 1, 1, 0.06), 1))
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 12
	panel.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)
	_pages[id] = panel
	return v


## Row of toggle buttons; returns the container.
func _segments(labels: Array, selected: int, on_pick: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	for i in labels.size():
		var b := Button.new()
		b.text = String(labels[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 46)
		var idx := i
		b.pressed.connect(func() -> void: on_pick.call(idx))
		row.add_child(b)
	return row


func _build_play_page(root: Control) -> void:
	var v := _page(root, "play")
	v.add_child(UI.title("SELECT MODE", 16))
	for id: String in ["br", "ffa", "practice"]:
		var info: Array = MODES[id]
		var card := Button.new()
		card.toggle_mode = true
		card.custom_minimum_size = Vector2(0, 92)
		card.add_theme_stylebox_override("normal", UI.box(Color(0.1, 0.115, 0.14, 0.92), 4, 0.0, Color(1, 1, 1, 0.06), 1))
		card.add_theme_stylebox_override("hover", UI.box(Color(0.13, 0.145, 0.17, 0.95), 4, 0.0, Color(1, 1, 1, 0.2), 1))
		card.add_theme_stylebox_override("pressed", UI.box(Color(0.16, 0.12, 0.06, 0.95), 4, 0.0, UI.ACCENT, 2))
		card.add_theme_stylebox_override("hover_pressed", UI.box(Color(0.16, 0.12, 0.06, 0.95), 4, 0.0, UI.ACCENT, 2))
		var cv := VBoxContainer.new()
		cv.set_anchors_preset(Control.PRESET_FULL_RECT)
		cv.offset_left = 16.0
		cv.offset_top = 10.0
		cv.offset_right = -14.0
		cv.add_theme_constant_override("separation", 0)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cv)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(top)
		var t := UI.title(String(info[0]), 26, UI.TEXT)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(t)
		var tag := UI.title(String(info[2]), 13, UI.ACCENT)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(tag)
		var d := Label.new()
		d.text = String(info[1])
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.add_theme_font_size_override("font_size", 15)
		d.add_theme_color_override("font_color", UI.MUTED)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.add_child(d)
		card.pressed.connect(func() -> void: _select_mode(id))
		v.add_child(card)
		_mode_cards[id] = card
	v.add_child(UI.title("BOT DIFFICULTY", 15))
	v.add_child(_segments(["EASY", "NORMAL", "HARD"], _difficulty, func(i: int) -> void: _difficulty = i))
	_map_row = VBoxContainer.new()
	_map_row.add_child(UI.title("MAP", 15))
	_map_row.add_child(_segments(["PORT DISTRICT", "RIFTLINE ISLAND", "HOPELITE 1V1"], 0, func(i: int) -> void: _set_map(["port", "island", "hope"][i])))
	v.add_child(_map_row)
	_duel_note = Label.new()
	_duel_note.text = "HopeLite: small town square for 1v1 duels. You vs one bot (Free-for-all: first to 10 kills)."
	_duel_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_duel_note.add_theme_font_size_override("font_size", 15)
	_duel_note.add_theme_color_override("font_color", UI.ACCENT_2)
	_duel_note.visible = false
	v.add_child(_duel_note)
	_bots_row = VBoxContainer.new()
	_bots_row.add_child(UI.title("BOTS", 15))
	_bots_row.add_child(_segments(["2", "4", "6", "8"], _bots_idx, func(i: int) -> void: _bots_idx = i))
	v.add_child(_bots_row)
	_team_row = VBoxContainer.new()
	_team_row.add_child(UI.title("SQUAD SIZE  (bots fill your team)", 15))
	_team_row.add_child(_segments(["SOLO", "DUO", "SQUAD"], _team_idx, func(i: int) -> void: _team_idx = i))
	v.add_child(_team_row)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	v.add_child(spacer)
	_start_btn = UI.cta("START")
	_start_btn.custom_minimum_size = Vector2(0, 74)
	_start_btn.pressed.connect(_on_start)
	v.add_child(_start_btn)
	_select_mode(_mode)


func _select_mode(id: String) -> void:
	_mode = id
	for k: String in _mode_cards.keys():
		(_mode_cards[k] as Button).button_pressed = k == id
	_bots_row.visible = id != "br" and _map != "hope"
	_map_row.visible = id != "br"
	if _duel_note != null:
		_duel_note.visible = id != "br" and _map == "hope"
	_team_row.visible = id == "br"


func _set_map(id: String) -> void:
	_map = id
	# HopeLite is a 1v1 map: always exactly one opponent.
	if _bots_row != null:
		_bots_row.visible = _mode != "br" and id != "hope"
	if _duel_note != null:
		_duel_note.visible = _mode != "br" and id == "hope"


func _on_start() -> void:
	match _mode:
		"practice":
			practice_requested.emit(_difficulty, 1 if _map == "hope" else [2, 4, 6, 8][_bots_idx], false, _map)
		"ffa":
			practice_requested.emit(_difficulty, 1 if _map == "hope" else [3, 5, 7, 9][_bots_idx], true, _map)
		"br":
			br_requested.emit(_difficulty, [1, 2, 4][_team_idx])


func _build_loadout_page(root: Control) -> void:
	var v := _page(root, "loadout")
	v.add_child(UI.title("WEAPONS  (pick up to 3, switch in game from the weapon table)", 16))
	var pg := GridContainer.new()
	pg.columns = 2
	pg.add_theme_constant_override("h_separation", 8)
	pg.add_theme_constant_override("v_separation", 8)
	v.add_child(pg)
	for gid: String in Catalog.PRIMARIES:
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(0, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func() -> void: _toggle_gun(gid))
		pg.add_child(b)
		_primary_btns[gid] = b
	_refresh_gun_buttons()
	v.add_child(UI.title("OUTFIT", 16))
	var og := GridContainer.new()
	og.columns = 4
	og.add_theme_constant_override("h_separation", 8)
	og.add_theme_constant_override("v_separation", 8)
	v.add_child(og)
	for o: String in Soldier.OUTFITS.keys():
		var oc: Color = (Soldier.OUTFITS[o] as Array)[0]
		og.add_child(_swatch(o, oc, func() -> void:
			outfit = o
			_save_profile()
			_rebuild_preview()
			loadout_changed.emit(outfit, camo)
		))
	v.add_child(UI.title("WEAPON CAMO", 16))
	var cg := GridContainer.new()
	cg.columns = 4
	cg.add_theme_constant_override("h_separation", 8)
	cg.add_theme_constant_override("v_separation", 8)
	v.add_child(cg)
	for c: String in Models.CAMOS.keys():
		var arr: Array = Models.CAMOS[c]
		var cc: Color = arr[1] if c != "Dragon Gold" else Color(1.0, 0.75, 0.3)
		if c == "Molten Lava":
			cc = Color(1.0, 0.38, 0.05)
		cg.add_child(_swatch(c, cc, func() -> void:
			camo = c
			_save_profile()
			_rebuild_preview()
			loadout_changed.emit(outfit, camo)
		))


## Lets a finger drag scroll the page even when it starts on a card, bar or
## button (those swallow the drag by default). Taps still press buttons.
func _touch_scrollable(n: Node) -> void:
	if n is Control:
		var c := n as Control
		if c.mouse_filter == Control.MOUSE_FILTER_STOP:
			c.mouse_filter = Control.MOUSE_FILTER_PASS
	for ch in n.get_children():
		_touch_scrollable(ch)


## Tap a gun: add it to what you carry (up to 3) or take it away (at least 1).
func _toggle_gun(gid: String) -> void:
	if guns.has(gid):
		if guns.size() > 1:
			guns.erase(gid)
	elif guns.size() < MAX_GUNS:
		guns.append(gid)
	else:
		_flash_status("You can carry 3 guns. Tap one to drop it first.")
	_guns_updated()


## Make a gun the main one (first slot), adding it if needed.
func _set_primary(gid: String) -> void:
	guns.erase(gid)
	guns.insert(0, gid)
	while guns.size() > MAX_GUNS:
		guns.pop_back()
	_guns_updated()


func _guns_updated() -> void:
	var old_primary := primary
	primary = guns[0]
	_refresh_gun_buttons()
	_save_profile()
	_rebuild_preview()
	guns_changed.emit(guns.duplicate())
	if primary != old_primary:
		primary_changed.emit(primary)


func _refresh_gun_buttons() -> void:
	for gid: String in _primary_btns.keys():
		var b: Button = _primary_btns[gid]
		var gdef: Dictionary = Catalog.GUNS[gid]
		var slot := guns.find(gid)
		b.set_pressed_no_signal(slot >= 0)
		var tag := "" if slot < 0 else ("  [MAIN]" if slot == 0 else "  [%d]" % (slot + 1))
		b.text = "%s%s\n%s" % [String(gdef["name"]), tag, String(gdef["class"]).to_upper()]


func _flash_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ------------------------------------------------------------------------------
# Evo guns page
# ------------------------------------------------------------------------------

func _build_evo_page(root: Control) -> void:
	var v := _page(root, "evo")
	v.add_child(UI.title("EVO GUNS", 16))
	var info := Label.new()
	info.text = "Evo guns evolve as you use them. Kills earn XP for that gun, matches earn Evo tokens to buy the next level. Looks only: stats never change."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_color_override("font_color", UI.MUTED)
	info.add_theme_font_size_override("font_size", 15)
	v.add_child(info)
	_evo_tokens = UI.title("", 22, UI.ACCENT_2)
	v.add_child(_evo_tokens)
	_evo_list = VBoxContainer.new()
	_evo_list.add_theme_constant_override("separation", 10)
	v.add_child(_evo_list)
	v.add_child(UI.title("LEVELS", 16))
	for i in range(1, Evo.MAX_LEVEL + 1):
		var l := Label.new()
		l.text = "LV %d   %s" % [i, Evo.PERKS[i]]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", UI.TEXT if i < 7 else UI.ACCENT_2)
		v.add_child(l)
	var all := CheckButton.new()
	all.text = "Unlock all levels (testing)"
	all.button_pressed = Evo.unlock_all()
	all.custom_minimum_size = Vector2(0, 50)
	all.toggled.connect(func(on: bool) -> void:
		Evo.set_unlock_all(on)
		_on_evo_changed()
	)
	v.add_child(all)
	_refresh_evo_page()


func _refresh_evo_page() -> void:
	if _evo_list == null:
		return
	_evo_tokens.text = "EVO TOKENS:  %d" % Evo.tokens()
	for c in _evo_list.get_children():
		c.queue_free()
	for gid: String in Evo.THEMES.keys():
		_evo_list.add_child(_evo_card(gid))
	_touch_scrollable(_evo_list)


func _evo_card(gid: String) -> Control:
	var th := Evo.theme(gid)
	var col: Color = th["a"]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(Color(col.r * 0.12, col.g * 0.12, col.b * 0.12, 0.92), 6, 0.0, col if gid == primary else Color(col.r, col.g, col.b, 0.35), 2))
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)
	var lv := Evo.level(gid)
	var earned := Evo.earned_level(gid)
	v.add_child(UI.title("%s   •   %s" % [th["name"], (Catalog.GUNS[gid] as Dictionary)["name"]], 20, col.lightened(0.3)))
	var tag := Label.new()
	tag.text = String(th["tagline"])
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag.add_theme_font_size_override("font_size", 14)
	tag.add_theme_color_override("font_color", UI.MUTED)
	v.add_child(tag)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var lvl := UI.title("LV %d / %d" % [earned, Evo.MAX_LEVEL], 18, UI.TEXT)
	lvl.custom_minimum_size = Vector2(96, 0)
	row.add_child(lvl)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := UI.box(col, 3)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.08), 3))
	var prog: Array = Evo.progress(gid)
	bar.max_value = maxi(1, int(prog[1]))
	bar.value = int(prog[1]) if int(prog[1]) == 0 else int(prog[0])
	if int(prog[1]) == 0:
		bar.max_value = 1
		bar.value = 1
	row.add_child(bar)
	var xpl := Label.new()
	xpl.text = "MAX" if int(prog[1]) == 0 else "%d / %d XP" % [int(prog[0]), int(prog[1])]
	xpl.add_theme_font_size_override("font_size", 14)
	row.add_child(xpl)
	var next := Label.new()
	if earned >= Evo.MAX_LEVEL:
		next.text = "Fully evolved"
	else:
		next.text = "Next  LV %d:  %s" % [earned + 1, Evo.PERKS[earned + 1]]
	if Evo.unlock_all():
		next.text += "   (showing LV 7: unlock all is on)"
	next.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	next.add_theme_font_size_override("font_size", 14)
	next.add_theme_color_override("font_color", UI.ACCENT_2)
	v.add_child(next)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	v.add_child(btns)
	var equip := Button.new()
	equip.text = "EQUIPPED" if gid == primary else "EQUIP"
	equip.disabled = gid == primary
	equip.custom_minimum_size = Vector2(0, 48)
	equip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equip.pressed.connect(func() -> void:
		_set_primary(gid)
		_refresh_evo_page()
	)
	btns.add_child(equip)
	var cost := Evo.upgrade_cost(gid)
	var up := Button.new()
	up.text = "MAXED" if cost == 0 else "UPGRADE  %d" % cost
	up.disabled = cost == 0 or Evo.tokens() < cost
	up.custom_minimum_size = Vector2(0, 48)
	up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	up.pressed.connect(func() -> void:
		if Evo.upgrade(gid):
			_on_evo_changed()
	)
	btns.add_child(up)
	var onoff := Button.new()
	onoff.text = "EVO ON" if Evo.enabled(gid) else "EVO OFF"
	onoff.custom_minimum_size = Vector2(0, 48)
	onoff.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	onoff.pressed.connect(func() -> void:
		Evo.set_enabled(gid, not Evo.enabled(gid))
		_on_evo_changed()
	)
	btns.add_child(onoff)
	if lv == 0 and not Evo.enabled(gid):
		panel.modulate = Color(1, 1, 1, 0.6)
	return panel


func _on_evo_changed() -> void:
	_refresh_evo_page()
	_rebuild_preview()
	_set_still(_weak())


func _weak() -> bool:
	if world == null:
		return false
	return int(world.get("quality")) == 0 or bool(world.call("is_weak_gpu"))


## Freeze the menu backdrop: one render of the map into a small picture,
## main 3D view off. Turning it off restores the live 3D view.
func _set_still(on: bool) -> void:
	var vp := get_viewport()
	if _preview_sv != null:
		_preview_sv.scaling_3d_scale = 0.75 if on else 1.0
	if not on:
		if _still_on:
			vp.disable_3d = false
			_still_tex.visible = false
			_still_on = false
		return
	if _still_vp == null:
		_still_vp = SubViewport.new()
		_still_vp.size = Vector2i(640, 400)
		_still_vp.msaa_3d = Viewport.MSAA_DISABLED
		_still_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_still_cam = Camera3D.new()
		_still_cam.fov = 60.0
		_still_cam.far = 900.0
		_still_vp.add_child(_still_cam)
		add_child(_still_vp)
		_still_tex = TextureRect.new()
		_still_tex.texture = _still_vp.get_texture()
		_still_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
		_still_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_still_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_still_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var root_c: Control = get_child(0) as Control
		root_c.add_child(_still_tex)
		root_c.move_child(_still_tex, 0)
	_still_vp.world_3d = vp.find_world_3d()
	var eye := Vector3(sin(_orbit_t) * 48.0, 14.0, cos(_orbit_t) * 48.0)
	_still_cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, 3, 0) - eye, Vector3.UP), eye)
	_still_cam.current = true
	_still_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_still_age = 0.0
	_still_tex.visible = true
	vp.disable_3d = true
	_still_on = true
	evo_changed.emit()


func _swatch(text: String, c: Color, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(88, 56)
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_stylebox_override("normal", UI.box(c, 4, 0.0, Color(1, 1, 1, 0.25), 1))
	b.add_theme_stylebox_override("hover", UI.box(c, 4, 0.0, UI.ACCENT, 3))
	b.add_theme_stylebox_override("pressed", UI.box(c, 4, 0.0, UI.ACCENT_2, 3))
	var fc := Color.WHITE if c.get_luminance() < 0.55 else Color.BLACK
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, fc)
	b.pressed.connect(on_press)
	return b


func _build_lan_page(root: Control) -> void:
	var v := _page(root, "lan")
	v.add_child(UI.title("HOST A GAME  (same Wi-Fi or hotspot)", 16))
	v.add_child(_segments(["DEATHMATCH", "BATTLE ROYALE"], 0, func(i: int) -> void:
		_lan_mode = "dm" if i == 0 else "br"
		_lan_team_row.visible = _lan_mode == "br"
		_lan_map_row.visible = _lan_mode == "dm"
	))
	_lan_map_row = VBoxContainer.new()
	_lan_map_row.add_child(UI.title("MAP", 15))
	_lan_map_row.add_child(_segments(["PORT DISTRICT", "RIFTLINE ISLAND", "HOPELITE 1V1"], 0, func(i: int) -> void: _set_map(["port", "island", "hope"][i])))
	v.add_child(_lan_map_row)
	_lan_team_row = VBoxContainer.new()
	_lan_team_row.add_child(UI.title("TEAMS", 15))
	_lan_team_row.add_child(_segments(["SOLO", "DUO", "SQUAD"], _team_idx, func(i: int) -> void: _team_idx = i))
	_lan_team_row.visible = false
	v.add_child(_lan_team_row)
	var host := UI.cta("HOST", Color(0.3, 0.8, 0.5))
	host.custom_minimum_size = Vector2(0, 62)
	host.pressed.connect(func() -> void:
		if _lan_mode == "br":
			host_br_requested.emit([1, 2, 4][_team_idx])
		else:
			host_requested.emit(_map)
	)
	v.add_child(host)
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 14)
	v.add_child(sep)
	_rooms_label = UI.title("GAMES NEARBY", 16)
	v.add_child(_rooms_label)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 6)
	v.add_child(_rooms_box)
	var jrow := HBoxContainer.new()
	v.add_child(jrow)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Host IP, e.g. 192.168.43.1"
	_ip_edit.custom_minimum_size = Vector2(0, 50)
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow.add_child(_ip_edit)
	var join := UI.cta("JOIN", Color(0.4, 0.65, 1.0))
	join.add_theme_font_size_override("font_size", 22)
	join.custom_minimum_size = Vector2(110, 50)
	join.pressed.connect(func() -> void:
		if _ip_edit.text.strip_edges() != "":
			join_requested.emit(_ip_edit.text.strip_edges())
	)
	jrow.add_child(join)


# ------------------------------------------------------------------------------
# 3D soldier in the middle of the screen
# ------------------------------------------------------------------------------

func _build_preview(root: Control) -> void:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_CENTER)
	svc.offset_left = -330.0
	svc.offset_right = 150.0
	svc.offset_top = -330.0
	svc.offset_bottom = 330.0
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	sv.msaa_3d = Viewport.MSAA_DISABLED
	svc.add_child(sv)
	_preview_sv = sv
	_preview_root = Node3D.new()
	sv.add_child(_preview_root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.54, 0.62)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	_preview_root.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-28, 30, 0)
	key.light_energy = 1.5
	_preview_root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 205, 0)
	rim.light_color = Color(1.0, 0.7, 0.4)
	rim.light_energy = 1.3
	_preview_root.add_child(rim)
	# Floor disc under the soldier
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.75
	cm.bottom_radius = 0.75
	cm.height = 0.02
	disc.mesh = cm
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(1.0, 0.6, 0.15, 0.25)
	disc.material_override = dm
	_preview_root.add_child(disc)
	_preview_cam = Camera3D.new()
	_preview_cam.fov = 30.0
	_preview_root.add_child(_preview_cam)
	_preview_cam.look_at_from_position(Vector3(0, 1.05, 4.4), Vector3(0, 0.92, 0))
	_gun_label = UI.title("", 18, UI.ACCENT_2)
	_gun_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_gun_label.offset_left = -330.0
	_gun_label.offset_right = 150.0
	_gun_label.offset_top = -120.0
	_gun_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_gun_label)


func _rebuild_preview() -> void:
	if _preview_root == null or world == null:
		return
	if _preview_soldier != null:
		_preview_soldier.queue_free()
	_preview_soldier = Soldier.new()
	_preview_root.add_child(_preview_soldier)
	_preview_soldier.setup(world, outfit, Color(1.0, 0.65, 0.25), primary)
	_preview_soldier.set_motion(0.0, 0.0, 0.0, 0.0)
	_preview_soldier.rotation_degrees.y = 200.0
	var gun_name := String((Catalog.GUNS[primary] as Dictionary)["name"])
	var lv := Evo.level(primary)
	var gm: MeshInstance3D = _preview_soldier.get("gun_mesh")
	EvoFx.apply_skin(gm, primary, lv)
	if gm != null and lv < 5 and camo == "Molten Lava":
		var lm := ShaderMaterial.new()
		lm.shader = preload("res://game/evo/lava_skin.gdshader")
		lm.set_shader_parameter("gun_len", gm.get_aabb().size.z)
		lm.set_shader_parameter("z_front", gm.get_aabb().position.z)
		lm.next_pass = gm.material_overlay
		gm.material_overlay = lm
	if gm != null:
		_preview_kit = EvoKit.rebuild(primary, lv, gm.owner if gm.owner is Node3D else gm.get_parent())
	if _preview_spirit != null:
		_preview_spirit.queue_free()
		_preview_spirit = null
	if lv > 0:
		gun_name = "%s  LV %d" % [Evo.theme(primary)["name"], lv]
	if lv >= 6:
		# The spirit animal looms behind your soldier.
		_preview_spirit = EvoFx.make_spirit(primary, 2.6, not _weak())
		_preview_spirit.position = Vector3(0.0, 1.15, -1.6)
		_preview_root.add_child(_preview_spirit)
	_gun_label.text = "%s   •   %s" % [gun_name, outfit.to_upper()]


# ------------------------------------------------------------------------------
# Profile, XP and level
# ------------------------------------------------------------------------------

var _saved_name := ""


func _load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE) == OK:
		outfit = String(cfg.get_value("profile", "outfit", "Woodland"))
		camo = String(cfg.get_value("profile", "camo", "Factory"))
		primary = String(cfg.get_value("profile", "primary", "ar"))
		guns.clear()
		for g in cfg.get_value("profile", "guns", [primary]):
			if Catalog.GUNS.has(String(g)) and not guns.has(String(g)) and guns.size() < MAX_GUNS:
				guns.append(String(g))
		xp = int(cfg.get_value("profile", "xp", 0))
		_saved_name = String(cfg.get_value("profile", "name", ""))
	if not Catalog.GUNS.has(primary):
		primary = "ar"
	if guns.is_empty() or guns[0] != primary:
		guns.erase(primary)
		guns.insert(0, primary)
		while guns.size() > MAX_GUNS:
			guns.pop_back()


func _save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "name", _name_edit.text.strip_edges() if _name_edit != null else _saved_name)
	cfg.set_value("profile", "outfit", outfit)
	cfg.set_value("profile", "camo", camo)
	cfg.set_value("profile", "primary", primary)
	cfg.set_value("profile", "guns", guns)
	cfg.set_value("profile", "xp", xp)
	cfg.save(PROFILE)


func level() -> int:
	return 1 + int(floor(sqrt(float(xp) / 250.0)))


func add_xp(amount: int) -> void:
	xp += amount
	_save_profile()
	_update_level()


func _update_level() -> void:
	if _level_label == null:
		return
	var lv := level()
	var lo := 250.0 * float((lv - 1) * (lv - 1))
	var hi := 250.0 * float(lv * lv)
	_level_label.text = "LV %d" % lv
	_xp_bar.max_value = hi - lo
	_xp_bar.value = float(xp) - lo


func _show_admin_notice(on: bool) -> void:
	_on_evo_changed()
	var l := Label.new()
	l.text = "ADMIN ON: everything unlocked, cheats in matches (ADMIN button)" if on else "ADMIN OFF"
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	l.position = Vector2(get_viewport().get_visible_rect().size.x * 0.5 - 360, 90)
	l.custom_minimum_size = Vector2(720, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func player_name() -> String:
	var n := _name_edit.text.strip_edges()
	return n if n != "" else "Player%d" % (randi() % 900 + 100)


func set_status(t: String) -> void:
	_status.text = t


# ------------------------------------------------------------------------------
# Open / close, LAN room list, camera orbit
# ------------------------------------------------------------------------------

func open(world_parent: Node3D) -> void:
	visible = true
	if _preview_soldier != null and is_instance_valid(_preview_soldier):
		_preview_soldier.visible = true
	if menu_cam.get_parent() == null:
		world_parent.add_child(menu_cam)
	menu_cam.current = true
	if discovery != null:
		discovery.start_listen()
		if not discovery.rooms_changed.is_connected(_refresh_rooms):
			discovery.rooms_changed.connect(_refresh_rooms)
	_refresh_rooms()
	_update_level()
	_refresh_evo_page()
	_rebuild_preview()


func close() -> void:
	visible = false
	_set_still(false)
	# The preview soldier lives in its own viewport: hide it so it stops animating.
	if _preview_soldier != null and is_instance_valid(_preview_soldier):
		_preview_soldier.visible = false
	if discovery != null and discovery.rooms_changed.is_connected(_refresh_rooms):
		discovery.rooms_changed.disconnect(_refresh_rooms)


func _refresh_rooms() -> void:
	for c in _rooms_box.get_children():
		c.queue_free()
	var rooms: Dictionary = discovery.rooms if discovery != null else {}
	_rooms_label.text = "GAMES NEARBY  (%d)" % rooms.size()
	if rooms.is_empty():
		var none := Label.new()
		none.text = "Searching... or type the host's IP below"
		none.add_theme_color_override("font_color", UI.MUTED)
		_rooms_box.add_child(none)
		return
	for ip: String in rooms.keys():
		var r: Dictionary = rooms[ip]
		var b := Button.new()
		b.text = "%s   •   %d players   •   %s" % [r["name"], int(r["players"]), ip]
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(func() -> void: join_requested.emit(ip))
		_rooms_box.add_child(b)


func _process(delta: float) -> void:
	if _preview_soldier != null and visible:
		_preview_soldier.rotation.y += delta * 0.35
	if _preview_kit != null and is_instance_valid(_preview_kit) and visible:
		EvoKit.tick(_preview_kit, delta, 1.2, 0.0, 0.0)
	if _preview_spirit != null and visible:
		_preview_spirit.position.y = 1.15 + sin(Time.get_ticks_msec() * 0.0015) * 0.05
	if _still_on and visible and _still_age < 3.0:
		# Draw it again once the map and its baked shadows have settled.
		_still_age += delta
		if _still_age >= 3.0:
			_still_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	if not visible or _still_on or menu_cam == null or not menu_cam.is_inside_tree():
		return
	_orbit_t += delta * 0.05
	var eye := Vector3(sin(_orbit_t) * 48.0, 14.0, cos(_orbit_t) * 48.0)
	menu_cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, 3, 0) - eye, Vector3.UP), eye)
