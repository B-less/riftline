extends Control
## Small Evo skin emblem for the kill feed: a two-tone diamond in the skin's
## colours with its animal's mark inside (wolf ears, dragon flame, viper fang,
## phoenix wings, or seraph wings under a halo). Drawn with _draw, no textures.

const Evo := preload("res://game/evo/evo.gd")

var gun := ""


static func make(gun_id: String, px: float = 22.0) -> Control:
	var b: Control = load("res://game/ui/evo_badge.gd").new()
	b.gun = gun_id
	b.custom_minimum_size = Vector2(px, px)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _draw() -> void:
	var th := Evo.theme(gun)
	if th.is_empty():
		return
	var a: Color = th["a"]
	var b: Color = th["b"]
	var s := size
	var c := s * 0.5
	var r := minf(s.x, s.y) * 0.5
	var outer := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	draw_colored_polygon(outer, b)
	var ri := r * 0.78
	var inner := PackedVector2Array([c + Vector2(0, -ri), c + Vector2(ri, 0), c + Vector2(0, ri), c + Vector2(-ri, 0)])
	draw_colored_polygon(inner, Color(0.05, 0.05, 0.07))
	var k := r * 0.55
	var mark := a.lerp(Color.WHITE, 0.25)
	match String(th.get("animal", "")):
		"wolf":
			# Two pointed ears and a muzzle.
			draw_colored_polygon(PackedVector2Array([c + Vector2(-k * 0.8, -k * 0.1), c + Vector2(-k * 0.45, -k * 0.9), c + Vector2(-k * 0.1, -k * 0.2)]), mark)
			draw_colored_polygon(PackedVector2Array([c + Vector2(k * 0.8, -k * 0.1), c + Vector2(k * 0.45, -k * 0.9), c + Vector2(k * 0.1, -k * 0.2)]), mark)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-k * 0.6, -k * 0.15), c + Vector2(k * 0.6, -k * 0.15), c + Vector2(0, k * 0.85)]), mark)
		"dragon":
			# Flame.
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -k), c + Vector2(k * 0.55, k * 0.1), c + Vector2(k * 0.3, k * 0.75), c + Vector2(-k * 0.3, k * 0.75), c + Vector2(-k * 0.55, k * 0.1), c + Vector2(-k * 0.1, -k * 0.2)]), mark)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -k * 0.1), c + Vector2(k * 0.25, k * 0.55), c + Vector2(-k * 0.25, k * 0.55)]), b)
		"viper":
			# Twin fangs.
			for sx in [-1.0, 1.0]:
				draw_colored_polygon(PackedVector2Array([c + Vector2(sx * k * 0.55, -k * 0.7), c + Vector2(sx * k * 0.15, -k * 0.7), c + Vector2(sx * k * 0.3, k * 0.85)]), mark)
		_:
			# Wings (phoenix, seraph).
			for sx in [-1.0, 1.0]:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, k * 0.15), c + Vector2(sx * k, -k * 0.75), c + Vector2(sx * k * 0.85, -k * 0.1), c + Vector2(sx * k * 0.55, k * 0.5)]), mark)
			if String(th.get("animal", "")) == "seraph":
				draw_arc(c + Vector2(0, -k * 0.75), k * 0.4, 0.0, TAU, 16, b, maxf(1.0, r * 0.1), true)
