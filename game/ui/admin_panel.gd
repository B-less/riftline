extends PanelContainer
## In-match admin cheats panel (opened from the ADMIN button on the top bar,
## which only shows while admin is on). See game/util/admin.gd.

const Admin := preload("res://game/util/admin.gd")

var game: Node
var hud: Node


func _ready() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.03, 0.92)
	sb.border_color = Color(1.0, 0.72, 0.2)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	var t := Label.new()
	t.text = "ADMIN"
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
	v.add_child(t)
	for c: Array in [["god", "God mode (no damage)"], ["infinite_ammo", "Infinite ammo"],
			["no_reload", "No reload (mag never empties)"], ["speed", "Fast movement"],
			["no_recoil", "No recoil"], ["one_shot", "One-shot kills"], ["auto_aim", "Auto aim (locks onto heads)"]]:
		var cb := CheckButton.new()
		cb.text = String(c[1])
		cb.custom_minimum_size = Vector2(330, 44)
		cb.add_theme_font_size_override("font_size", 18)
		cb.button_pressed = Admin.get_flag(String(c[0]))
		var key := String(c[0])
		cb.toggled.connect(func(on: bool) -> void:
			Admin.set_flag(key, on)
		)
		v.add_child(cb)
	var kill := Button.new()
	kill.text = "KILL ALL BOTS"
	kill.custom_minimum_size = Vector2(330, 46)
	kill.add_theme_font_size_override("font_size", 18)
	kill.pressed.connect(_kill_all)
	v.add_child(kill)
	var refill := Button.new()
	refill.text = "FULL HEALTH + AMMO"
	refill.custom_minimum_size = Vector2(330, 46)
	refill.add_theme_font_size_override("font_size", 18)
	refill.pressed.connect(_refill)
	v.add_child(refill)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(330, 46)
	close.pressed.connect(func() -> void: visible = false)
	v.add_child(close)


func _kill_all() -> void:
	if game == null:
		return
	var n := 0
	for b in (game.get("_bots") as Array):
		if is_instance_valid(b) and b.has_method("take_hit") and int(b.get("health")) > 0:
			var r: Dictionary = b.call("take_hit", 99999, 1.0, (b as Node3D).global_position + Vector3(0, 1, 0), Vector3.UP, 0)
			if bool(r.get("killed", false)):
				n += 1
	if hud != null and hud.has_method("toast"):
		hud.call("toast", "ADMIN: %d bots down" % n, 2.0)


func _refill() -> void:
	if game == null:
		return
	if game.get("health") != null:
		game.set("health", 100)
	var w = game.get("weapons")
	if w != null:
		for wd in (w.get("weapons") as Array):
			var def: Dictionary = wd.get("def", {})
			if def.has("mag"):
				wd["ammo"] = int(def["mag"])
				wd["reserve"] = int(def.get("reserve", 0))
		w.emit_signal("ammo_changed")
	if hud != null and hud.has_method("toast"):
		hud.call("toast", "ADMIN: health and ammo full", 2.0)
