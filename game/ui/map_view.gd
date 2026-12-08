extends Control
## Top-down map of the Battle Royale island: places, roads, the zone circles,
## you and your teammates. In the lobby a tap picks your landing spot.

const BRMap := preload("res://game/maps/br_map.gd")

var game: Node
var pick_mode := false        # lobby: tap to choose the drop

signal picked(world_pos: Vector3)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_to_group("hud_block")


func _to_map(p: Vector3) -> Vector2:
	var s := minf(size.x, size.y)
	var l := Vector2(p.x - BRMap.ORIGIN.x, p.z - BRMap.ORIGIN.z)
	return Vector2(size.x * 0.5, size.y * 0.5) + l / (BRMap.HALF * 2.0) * s


func _to_world(v: Vector2) -> Vector3:
	var s := minf(size.x, size.y)
	var l := (v - size * 0.5) / s * (BRMap.HALF * 2.0)
	return BRMap.ORIGIN + Vector3(l.x, 0.0, l.y)


func _gui_input(event: InputEvent) -> void:
	if not pick_mode:
		return
	var pos := Vector2.INF
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		pos = (event as InputEventMouseButton).position
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		pos = (event as InputEventScreenTouch).position
	if pos != Vector2.INF:
		var w := _to_world(pos)
		var lim := BRMap.HALF - 8.0
		w.x = clampf(w.x, BRMap.ORIGIN.x - lim, BRMap.ORIGIN.x + lim)
		w.z = clampf(w.z, BRMap.ORIGIN.z - lim, BRMap.ORIGIN.z + lim)
		picked.emit(w)
		queue_redraw()
		accept_event()


func _process(_d: float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var s := minf(size.x, size.y)
	var r0 := Rect2(size * 0.5 - Vector2(s, s) * 0.5, Vector2(s, s))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.16, 0.2, 0.95))
	var pad := s * 0.03
	draw_rect(r0.grow(-pad * 0.3), Color(0.33, 0.4, 0.22))
	var br: Node = game.get("br")
	var mp: Node = game.get_node_or_null("/root/Main/World/BRMap") if br == null else br.get("map")
	if mp != null:
		for r: Array in mp.get("roads"):
			var a: Vector2 = r[0]
			var b: Vector2 = r[1]
			draw_line(_to_map(BRMap.ORIGIN + Vector3(a.x, 0, a.y)), _to_map(BRMap.ORIGIN + Vector3(b.x, 0, b.y)), Color(0.22, 0.22, 0.24), maxf(2.0, s * 0.012))
		var font := get_theme_default_font()
		for poi: Dictionary in mp.get("pois"):
			var c: Vector3 = BRMap.ORIGIN + (poi["pos"] as Vector3)
			var sz: Vector2 = poi["size"]
			var tl := _to_map(c - Vector3(sz.x * 0.5, 0, sz.y * 0.5))
			var br_ := _to_map(c + Vector3(sz.x * 0.5, 0, sz.y * 0.5))
			draw_rect(Rect2(tl, br_ - tl), Color(0.55, 0.5, 0.42, 0.7))
			var fs := int(clampf(s * 0.032, 9.0, 16.0))
			var tw := font.get_string_size(String(poi["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string_outline(font, (tl + br_) * 0.5 + Vector2(-tw * 0.5, fs * 0.4), String(poi["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
			draw_string(font, (tl + br_) * 0.5 + Vector2(-tw * 0.5, fs * 0.4), String(poi["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.95, 0.85))
	var k := s / (BRMap.HALF * 2.0)
	if br != null:
		var zc: Vector2 = br.get("zone_c")
		var nc: Vector2 = br.get("next_c")
		var zr: float = br.get("zone_r")
		var nr: float = br.get("next_r")
		if bool(br.get("started")):
			_circle(_to_map(Vector3(nc.x, 0, nc.y)), nr * k, Color(1, 1, 1, 0.9), 2.0, r0)
		_circle(_to_map(Vector3(zc.x, 0, zc.y)), zr * k, Color(0.35, 0.6, 1.0, 0.95), 3.0, r0)
	# Drop choice
	var drop: Vector3 = game.get("br_drop")
	if pick_mode and drop != Vector3.INF:
		var dp := _to_map(drop)
		draw_circle(dp, 7.0, Color(1.0, 0.75, 0.2))
		draw_arc(dp, 12.0, 0, TAU, 24, Color(1.0, 0.75, 0.2), 2.0, true)
	# Teammates
	if br != null:
		for b in game.get("_bots"):
			if int(b.get("team")) == 0 and not bool(b.call("is_dead")):
				draw_circle(_to_map((b as Node3D).global_position), 5.0, Color(0.4, 0.7, 1.0))
		for av in (game.get("_avatars") as Dictionary).values():
			if bool(av.get("is_mate")) and (av as Node3D).visible:
				draw_circle(_to_map((av as Node3D).global_position), 5.0, Color(0.4, 0.7, 1.0))
	# You
	if bool(game.get("alive")) and br != null and bool(br.get("started")):
		var pl: Node3D = game.get("player")
		var pp := _to_map(pl.global_position)
		var fwd := -pl.global_basis.z
		var ang := atan2(fwd.x, -fwd.z)
		var tri := PackedVector2Array([pp + Vector2(0, -9).rotated(ang), pp + Vector2(6, 6).rotated(ang), pp + Vector2(-6, 6).rotated(ang)])
		draw_colored_polygon(tri, Color(1.0, 0.85, 0.35))
	if pick_mode:
		var font2 := get_theme_default_font()
		draw_string_outline(font2, Vector2(10, size.y - 12), "TAP TO PICK WHERE YOU LAND", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.9))
		draw_string(font2, Vector2(10, size.y - 12), "TAP TO PICK WHERE YOU LAND", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.85, 0.4))


func _circle(c: Vector2, radius: float, col: Color, w: float, clip: Rect2) -> void:
	var n := 96
	var prev := c + Vector2(radius, 0)
	for i in range(1, n + 1):
		var a := TAU * float(i) / float(n)
		var p := c + Vector2(cos(a), sin(a)) * radius
		if clip.has_point(prev) and clip.has_point(p):
			draw_line(prev, p, col, w, true)
		prev = p
