extends RefCounted
## Spirit animals drawn as glowing outlines. Each animal is a set of strokes in
## a 2D box roughly -1..1; the points along those strokes become emission points
## for a particle system, so the animal shimmers into being out of light.

const STEP := 0.022

static var _cache: Dictionary = {}


static func points(animal: String) -> PackedVector3Array:
	if _cache.has(animal):
		return _cache[animal]
	var strokes: Array = []
	match animal:
		"wolf":
			strokes = _wolf()
		"dragon":
			strokes = _dragon()
		"viper":
			strokes = _viper()
		_:
			strokes = _phoenix()
	var out := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(animal)
	for s: Array in strokes:
		_sample(s, out, rng)
	_cache[animal] = out
	return out


static func _sample(stroke: Array, out: PackedVector3Array, rng: RandomNumberGenerator) -> void:
	for i in range(stroke.size() - 1):
		var a: Vector2 = stroke[i]
		var b: Vector2 = stroke[i + 1]
		var n := maxi(1, int(ceil(a.distance_to(b) / STEP)))
		for j in n:
			var p := a.lerp(b, float(j) / float(n))
			out.append(Vector3(p.x, p.y, rng.randf_range(-0.03, 0.03)))
	if stroke.size() == 1:
		var q: Vector2 = stroke[0]
		for j in 6:
			out.append(Vector3(q.x + rng.randf_range(-0.02, 0.02), q.y + rng.randf_range(-0.02, 0.02), 0.0))


static func _arc(c: Vector2, rx: float, ry: float, a0: float, a1: float, n: int = 24) -> Array:
	var arr: Array = []
	for i in n + 1:
		var a := lerpf(deg_to_rad(a0), deg_to_rad(a1), float(i) / float(n))
		arr.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return arr


static func _mirror(stroke: Array) -> Array:
	var arr: Array = []
	for p: Vector2 in stroke:
		arr.append(Vector2(-p.x, p.y))
	return arr


static func _v(arr: Array) -> Array:
	var out: Array = []
	for i in range(0, arr.size(), 2):
		out.append(Vector2(float(arr[i]), float(arr[i + 1])))
	return out


## Storm wolf emblem: front-facing head with pointed ears and fur tufts.
static func _wolf() -> Array:
	var half: Array = [
		# Head between the ears, ear, cheek with fur tufts, jaw to the chin.
		_v([0.0, 0.6, 0.1, 0.56, 0.42, 1.0, 0.5, 0.42, 0.62, 0.26, 0.74, 0.06, 0.6, 0.02, 0.7, -0.18,
			0.5, -0.24, 0.42, -0.44, 0.24, -0.62, 0.1, -0.8, 0.0, -0.84]),
		# Inner ear.
		_v([0.2, 0.58, 0.39, 0.86, 0.42, 0.52]),
		# Slanted eye and brow.
		_v([0.12, 0.22, 0.3, 0.3, 0.36, 0.24, 0.2, 0.16, 0.12, 0.22]),
		_v([0.06, 0.38, 0.34, 0.43]),
		# Muzzle bridge, nose, mouth.
		_v([0.08, 0.12, 0.11, -0.34]),
		_v([0.0, -0.38, 0.13, -0.37, 0.11, -0.48, 0.0, -0.52]),
		_v([0.0, -0.52, 0.0, -0.6, 0.17, -0.67]),
		# Fur strokes on the cheek.
		_v([0.36, -0.05, 0.5, -0.1]),
		_v([0.3, -0.25, 0.42, -0.32]),
	]
	var s: Array = []
	for st: Array in half:
		s.append(st)
		s.append(_mirror(st))
	# Lightning mark on the forehead.
	s.append(_v([0.04, 0.58, -0.05, 0.46, 0.04, 0.44, -0.04, 0.3]))
	s.append([Vector2(0.24, 0.23)])
	s.append([Vector2(-0.24, 0.23)])
	return s


## Winged fire dragon in flight.
static func _dragon() -> Array:
	var s: Array = []
	# Body: tail tip -> hips -> back -> neck -> head (top line) and the belly line under it.
	s.append(_v([-1.05, -0.55, -0.8, -0.35, -0.55, -0.12, -0.3, -0.02, 0.0, 0.05, 0.2, 0.12, 0.32, 0.3, 0.42, 0.48, 0.52, 0.58]))
	s.append(_v([-1.05, -0.55, -0.82, -0.42, -0.56, -0.24, -0.3, -0.16, 0.0, -0.12, 0.2, -0.04, 0.3, 0.12, 0.38, 0.32, 0.48, 0.44]))
	# Tail spade.
	s.append(_v([-1.05, -0.55, -1.2, -0.5, -1.15, -0.65, -1.05, -0.55]))
	# Head: skull, snout, jaw, horns, eye, flame breath.
	s.append(_v([0.52, 0.58, 0.68, 0.62, 0.86, 0.56, 0.92, 0.52, 0.82, 0.5, 0.66, 0.5]))
	s.append(_v([0.48, 0.44, 0.62, 0.44, 0.84, 0.42, 0.66, 0.38, 0.5, 0.4]))
	s.append(_v([0.55, 0.6, 0.44, 0.78, 0.36, 0.84]))
	s.append(_v([0.6, 0.61, 0.54, 0.8, 0.5, 0.9]))
	s.append([Vector2(0.66, 0.56)])
	s.append(_v([0.95, 0.48, 1.08, 0.5, 1.15, 0.44, 1.22, 0.47]))
	s.append(_v([0.95, 0.46, 1.1, 0.4, 1.2, 0.36]))
	# Wing: shoulder -> wrist -> tip, scalloped trailing edge, finger bones.
	s.append(_v([0.05, 0.08, -0.02, 0.45, -0.18, 0.85, -0.42, 1.0, -0.7, 1.02]))
	s.append(_v([-0.7, 1.02, -0.68, 0.8, -0.78, 0.62, -0.6, 0.55, -0.62, 0.35, -0.45, 0.3, -0.42, 0.12, -0.25, 0.04]))
	s.append(_v([-0.18, 0.85, -0.68, 0.8]))
	s.append(_v([-0.18, 0.85, -0.6, 0.55]))
	s.append(_v([-0.18, 0.85, -0.45, 0.3]))
	# Far wing peeking above the back.
	s.append(_v([0.15, 0.12, 0.2, 0.45, 0.1, 0.75, -0.05, 0.62, -0.02, 0.4, -0.12, 0.3]))
	# Legs and claws.
	s.append(_v([0.12, -0.08, 0.18, -0.32, 0.28, -0.4, 0.3, -0.36]))
	s.append(_v([-0.4, -0.18, -0.36, -0.42, -0.26, -0.5, -0.22, -0.46]))
	# Spines along the back.
	for i in 5:
		var x := -0.7 + i * 0.22
		var y := -0.26 + i * 0.07 + (0.12 if i > 2 else 0.0)
		s.append(_v([x - 0.04, y, x, y + 0.08, x + 0.04, y]))
	return s


## Cobra rearing up with its hood spread (front view).
static func _viper() -> Array:
	var s: Array = []
	# Coils on the ground.
	s.append(_arc(Vector2(0, -0.78), 0.6, 0.14, 0, 360, 40))
	s.append(_arc(Vector2(0.05, -0.66), 0.42, 0.11, 0, 360, 32))
	# Body rising in an S from the coils to the hood.
	s.append(_v([0.35, -0.66, 0.3, -0.45, 0.12, -0.3, -0.06, -0.1, -0.08, 0.05, 0.0, 0.18]))
	s.append(_v([0.5, -0.66, 0.44, -0.42, 0.24, -0.25, 0.06, -0.06, 0.06, 0.06, 0.08, 0.18]))
	# Belly scales.
	for i in 5:
		var t := float(i) / 4.0
		var c := Vector2(lerpf(0.4, 0.02, t) + sin(t * PI) * -0.1, lerpf(-0.55, 0.1, t))
		s.append([c + Vector2(-0.05, 0), c + Vector2(0.05, 0)])
	# Hood.
	s.append(_v([0.0, 0.18, -0.22, 0.3, -0.38, 0.5, -0.36, 0.72, -0.2, 0.86, -0.1, 0.9]))
	s.append(_mirror(_v([0.0, 0.18, -0.22, 0.3, -0.38, 0.5, -0.36, 0.72, -0.2, 0.86, -0.1, 0.9])))
	# Hood markings (spectacle pattern).
	s.append(_arc(Vector2(-0.13, 0.55), 0.07, 0.09, 0, 360, 14))
	s.append(_arc(Vector2(0.13, 0.55), 0.07, 0.09, 0, 360, 14))
	s.append(_v([-0.07, 0.55, 0.07, 0.55]))
	# Head, eyes, fangs, forked tongue.
	s.append(_arc(Vector2(0, 0.97), 0.14, 0.11, 0, 360, 24))
	s.append([Vector2(-0.06, 1.0)])
	s.append([Vector2(0.06, 1.0)])
	s.append(_v([-0.04, 0.88, -0.035, 0.82]))
	s.append(_v([0.04, 0.88, 0.035, 0.82]))
	s.append(_v([0.0, 0.86, 0.0, 0.72, -0.05, 0.66]))
	s.append(_v([0.0, 0.72, 0.05, 0.66]))
	# Venom drops.
	s.append([Vector2(-0.035, 0.76)])
	s.append([Vector2(0.035, 0.7)])
	return s


## Phoenix with wings spread and long tail plumes (front view).
static func _phoenix() -> Array:
	var s: Array = []
	# Body and head.
	s.append(_arc(Vector2(0, 0.0), 0.13, 0.32, 0, 360, 30))
	s.append(_arc(Vector2(0, 0.42), 0.09, 0.09, 0, 360, 16))
	# Beak and crest.
	s.append(_v([-0.03, 0.38, 0.0, 0.28, 0.03, 0.38]))
	s.append(_v([0.0, 0.5, -0.1, 0.7, -0.16, 0.74]))
	s.append(_v([0.0, 0.51, 0.0, 0.76, -0.03, 0.82]))
	s.append(_v([0.0, 0.5, 0.1, 0.7, 0.16, 0.74]))
	s.append([Vector2(-0.035, 0.44)])
	s.append([Vector2(0.035, 0.44)])
	# Right wing: leading edge, feather tips back to the body, feather lines.
	var lead := _v([0.1, 0.16, 0.3, 0.32, 0.55, 0.52, 0.8, 0.7, 1.05, 0.82])
	var trail := _v([1.05, 0.82, 0.95, 0.58, 1.0, 0.5, 0.82, 0.38, 0.86, 0.28, 0.66, 0.2, 0.68, 0.08, 0.48, 0.04, 0.46, -0.08, 0.28, -0.04, 0.12, -0.1])
	s.append(lead)
	s.append(trail)
	s.append(_v([0.4, 0.42, 0.95, 0.58]))
	s.append(_v([0.38, 0.36, 0.82, 0.38]))
	s.append(_v([0.34, 0.28, 0.66, 0.2]))
	s.append(_v([0.28, 0.2, 0.48, 0.04]))
	s.append(_mirror(lead))
	s.append(_mirror(trail))
	s.append(_mirror(_v([0.4, 0.42, 0.95, 0.58])))
	s.append(_mirror(_v([0.38, 0.36, 0.82, 0.38])))
	s.append(_mirror(_v([0.34, 0.28, 0.66, 0.2])))
	s.append(_mirror(_v([0.28, 0.2, 0.48, 0.04])))
	# Tail plumes with curled tips.
	s.append(_v([0.0, -0.32, 0.0, -0.7, 0.02, -1.0]))
	s.append(_arc(Vector2(0.06, -1.0), 0.05, 0.05, 180, 540, 14))
	s.append(_v([-0.05, -0.3, -0.22, -0.62, -0.42, -0.9]))
	s.append(_arc(Vector2(-0.47, -0.88), 0.05, 0.05, 0, 330, 12))
	s.append(_v([0.05, -0.3, 0.22, -0.62, 0.42, -0.9]))
	s.append(_arc(Vector2(0.47, -0.88), 0.05, 0.05, 180, 510, 12))
	s.append(_v([-0.08, -0.26, -0.4, -0.45, -0.68, -0.58]))
	s.append(_v([0.08, -0.26, 0.4, -0.45, 0.68, -0.58]))
	return s
