extends RefCounted
## Themed sniper scope view (drawn by the HUD while scoped in).
## Each skin dresses the scope edge and the centre of the reticle:
##   0 wolf     crackling lightning around the edge, wolf-head reticle
##   1 dragon   flames licking in from the edge, slit-eye reticle
##   2 viper    venom dripping from the top, fang reticle
##   3 phoenix  frost crystals and a cold rim, wing reticle
##   4 lava     glowing cracks spreading from the edge, broken-ring reticle

static func draw(ci: CanvasItem, c: Vector2, r: float, style: int, col: Color, t: float) -> void:
	var rng := RandomNumberGenerator.new()
	# Glowing rim.
	ci.draw_arc(c, r - 2.0, 0.0, TAU, 128, Color(col.r, col.g, col.b, 0.85), 3.0, true)
	ci.draw_arc(c, r - 8.0, 0.0, TAU, 128, Color(col.r, col.g, col.b, 0.25), 10.0, true)
	match style:
		0:
			rng.seed = int(t * 12.0)
			for k in 7:
				var a0 := rng.randf() * TAU
				var pts := PackedVector2Array()
				var steps := 7
				for i in steps + 1:
					var a := a0 + float(i) * 0.05
					var rr := r - 4.0 - rng.randf() * 16.0
					pts.append(c + Vector2(cos(a), sin(a)) * rr)
				ci.draw_polyline(pts, Color(0.75, 0.92, 1.0, 0.95), 2.0, true)
				ci.draw_polyline(pts, Color(col.r, col.g, col.b, 0.35), 6.0, true)
		1:
			rng.seed = 7
			for i in 72:
				var a := TAU * float(i) / 72.0 + rng.randf() * 0.05
				var flick := 0.5 + 0.5 * sin(t * (6.0 + rng.randf() * 5.0) + rng.randf() * 20.0)
				var l := 10.0 + 26.0 * flick * rng.randf()
				var d := Vector2(cos(a), sin(a))
				ci.draw_line(c + d * r, c + d * (r - l), Color(1.0, 0.35, 0.05, 0.75), 5.0, true)
				ci.draw_line(c + d * r, c + d * (r - l * 0.55), Color(1.0, 0.85, 0.3, 0.9), 2.0, true)
		2:
			rng.seed = 11
			for i in 12:
				var a := -PI * 0.5 + (rng.randf() - 0.5) * 2.4
				var speed := 0.25 + rng.randf() * 0.35
				var ph := fmod(t * speed + rng.randf(), 1.0)
				var base := c + Vector2(cos(a), sin(a)) * (r - 3.0)
				var len := 8.0 + ph * 46.0
				ci.draw_line(base, base + Vector2(0, len), Color(col.r, col.g, col.b, 0.8), 4.0, true)
				ci.draw_circle(base + Vector2(0, len), 3.5 + ph * 1.5, Color(col.r * 0.8, col.g, col.b * 0.6, 0.9))
		3:
			rng.seed = 23
			ci.draw_arc(c, r - 18.0, 0.0, TAU, 128, Color(0.85, 0.95, 1.0, 0.12), 26.0, true)
			for i in 30:
				var a := rng.randf() * TAU
				var rr := r - 10.0 - rng.randf() * 28.0
				var p := c + Vector2(cos(a), sin(a)) * rr
				var s := 4.0 + rng.randf() * 7.0
				var tw := 0.6 + 0.4 * sin(t * 2.0 + float(i))
				for k in 3:
					var sa := float(k) * PI / 3.0 + a
					var dv := Vector2(cos(sa), sin(sa)) * s
					ci.draw_line(p - dv, p + dv, Color(0.85, 0.97, 1.0, 0.8 * tw), 1.5, true)
		_:
			rng.seed = 31
			var pulse := 0.75 + 0.25 * sin(t * 2.5)
			for k in 10:
				var a := rng.randf() * TAU
				var pts := PackedVector2Array([c + Vector2(cos(a), sin(a)) * r])
				var cur := a
				var rr := r
				for i in 5:
					cur += (rng.randf() - 0.5) * 0.12
					rr -= 6.0 + rng.randf() * 9.0
					pts.append(c + Vector2(cos(cur), sin(cur)) * rr)
				ci.draw_polyline(pts, Color(1.0, 0.3, 0.03, 0.5 * pulse), 6.0, true)
				ci.draw_polyline(pts, Color(1.0, 0.82, 0.35, 0.95 * pulse), 2.0, true)
	_emblem(ci, c, style, col)


## Glowing emblem around the centre of the crosshair.
static func _emblem(ci: CanvasItem, c: Vector2, style: int, col: Color) -> void:
	var k := Color(col.r, col.g, col.b, 0.95)
	var g := Color(col.r, col.g, col.b, 0.3)
	var s := 30.0
	var lines: Array = []
	match style:
		0:
			lines = [[-0.55, 0.25, -0.42, 0.75], [-0.42, 0.75, -0.18, 0.4], [0.55, 0.25, 0.42, 0.75], [0.42, 0.75, 0.18, 0.4],
				[-0.55, 0.25, -0.45, -0.25], [0.55, 0.25, 0.45, -0.25], [-0.45, -0.25, 0.0, -0.7], [0.45, -0.25, 0.0, -0.7]]
		1:
			var pts := PackedVector2Array()
			for i in 33:
				var a := TAU * float(i) / 32.0
				pts.append(c + Vector2(cos(a) * 0.8, sin(a) * 0.38) * s)
			ci.draw_polyline(pts, g, 6.0, true)
			ci.draw_polyline(pts, k, 2.0, true)
			lines = [[0.0, 0.32, 0.0, 0.1], [0.0, -0.1, 0.0, -0.32]]
		2:
			for sx in [-1.0, 1.0]:
				var pts := PackedVector2Array()
				for i in 7:
					var t := float(i) / 6.0
					pts.append(c + Vector2(sx * (0.5 - 0.3 * t * t), -(0.6 - 0.75 * t)) * s)
				ci.draw_polyline(pts, g, 6.0, true)
				ci.draw_polyline(pts, k, 2.5, true)
		3:
			for sx in [-1.0, 1.0]:
				for j in 3:
					var rr := (0.3 + j * 0.18) * s
					var pts := PackedVector2Array()
					for i in 9:
						var a := deg_to_rad(lerpf(10.0 + j * 6.0, 70.0 - j * 8.0, float(i) / 8.0))
						pts.append(c + Vector2(sx * cos(a), -sin(a)) * rr + Vector2(0, 0.1 * s))
					ci.draw_polyline(pts, k, 1.8, true)
		_:
			for q in 4:
				var a0 := float(q) * PI * 0.5 + 0.25
				ci.draw_arc(c, 0.55 * s, a0, a0 + 1.07, 12, g, 6.0, true)
				ci.draw_arc(c, 0.55 * s, a0, a0 + 1.07, 12, k, 2.0, true)
	for l: Array in lines:
		var a := c + Vector2(float(l[0]), -float(l[1])) * s
		var b := c + Vector2(float(l[2]), -float(l[3])) * s
		ci.draw_line(a, b, g, 6.0, true)
		ci.draw_line(a, b, k, 2.0, true)
	ci.draw_circle(c, 2.2, k)
