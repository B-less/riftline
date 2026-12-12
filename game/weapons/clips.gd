extends RefCounted
## Keyframed animation clips for the viewmodels.
## A clip is {"name", "length", "tracks": {part: [key...]}, "events": [[t, name]...]}
## A key is [time, position_offset, rotation_offset_degrees, ease].
## Offsets are added on top of the part's rest pose (and, for "root", on top of
## all the procedural sway/bob/recoil layers).
## Eases: "inout" (default), "out" (fast start), "in" (fast end), "back" (overshoot), "linear".

const Z := Vector3.ZERO


static func k(t: float, p: Vector3 = Z, r: Vector3 = Z, e: String = "inout") -> Array:
	return [t, p, r, e]


static func clip(clip_name: String, length: float, tracks: Dictionary, events: Array = []) -> Dictionary:
	return {"name": clip_name, "length": length, "tracks": tracks, "events": events}


## Scales all key and event times so the clip lasts `length`.
static func retime(c: Dictionary, length: float) -> Dictionary:
	var s: float = length / float(c["length"])
	var tracks := {}
	for part_name: String in c["tracks"].keys():
		var keys: Array = []
		for key: Array in c["tracks"][part_name]:
			keys.append([float(key[0]) * s, key[1], key[2], key[3]])
		tracks[part_name] = keys
	var events: Array = []
	for ev: Array in c["events"]:
		events.append([float(ev[0]) * s, ev[1]])
	return clip(String(c["name"]), length, tracks, events)


# ==============================================================================
# GUN CLIPS (shared choreography, tuned per weapon via a profile dictionary)
# profile: lh_to_mag, lh_to_bolt, bolt_pull (Vector3), pistol (bool),
#          tac_time, empty_time, flourish (String)
# ==============================================================================

static func gun_set(p: Dictionary) -> Dictionary:
	return {
		"reload_tac": retime(_reload(p, false), float(p["tac_time"])),
		"reload_empty": retime(_reload(p, true), float(p["empty_time"])),
		"equip": _equip(p),
		"holster": _holster(),
		"first_draw": _first_draw(p),
		"mantle": _mantle(),
		# (a magazine on top of the gun has no drop-and-show inspect)
		"inspects": [_inspect_side(p), _inspect_flip(p), _inspect_special(p)] if p.get("mag_top", false) else [_inspect_side(p), _inspect_flip(p), _inspect_mag(p), _inspect_special(p)],
		"inspect_long": _inspect_long(p),
	}


## Evo max-level reloads: the same choreography and timing as the normal
## reload, plus themed moments (mag out / mag in / bolt) and a show-off tilt at
## the end while the kit's wings, hood or mane flare open.
static func evo_reload(p: Dictionary, empty: bool) -> Dictionary:
	var c := _reload(p, empty)
	var tracks: Dictionary = c["tracks"]
	var events: Array = c["events"]
	var length: float = c["length"]
	var pistol: bool = p.get("pistol", false)
	var root: Array = []
	var cut := 1.62 if not empty else 2.08
	for key: Array in tracks["root"]:
		if float(key[0]) <= cut + 0.001:
			root.append(key)
	if empty and not pistol:
		root.append_array([
			k(2.26, Vector3(-0.004, 0.012, 0.0), Vector3(4, 10, -26), "out"),
			k(2.6, Z),
		])
	else:
		root.append_array([
			k(1.8, Vector3(-0.004, 0.012, 0.0), Vector3(5, 8, -28), "out"),
			k(length, Z),
		])
	tracks["root"] = root
	events.append_array([[0.12, "evo_kit_open"], [length - 0.35, "evo_kit_close"], [1.47, "evo_mag_in"]])
	if empty:
		events.append([0.24, "evo_mag_out"])
		if not pistol:
			events.append([2.04, "evo_bolt"])
	else:
		events.append([0.4, "evo_mag_out"])
	return clip(String(c["name"]), length, tracks, events)


## Evo "magic" reload (every Evo gun, LV5+), same length as a normal reload:
## 1. tilt and slide the old magazine off; it dissolves into gold feathers
## 2. the gun turns to show its side while a new magazine forms out of
##    gathering light above it
## 3. it glides home by itself and locks with a holy burst; the wings beat
## 4. a sharp snap of the charging handle, then settle.
static func seraph_reload(p: Dictionary) -> Dictionary:
	var lm: Vector3 = p["lh_to_mag"]
	var lb: Vector3 = p["lh_to_bolt"]
	var pull: Vector3 = p["bolt_pull"]
	var top: bool = p.get("mag_top", false)
	var mag_out := Vector3(0.0, 0.07, 0.17) if top else Vector3(0, -0.15, 0.03)
	var form_at := Vector3(0.0, 0.05, 0.06) if top else Vector3(0, -0.09, 0.0)
	var mag_entry := Vector3(0.0, 0.012, 0.022) if top else Vector3(0, -0.015, 0.002)
	var show := Vector3(8, 28, -10)     # turn the gun's left side (core, wing) to the camera
	var tracks := {}
	tracks["root"] = [
		k(0.0), k(0.2, Vector3(0.01, -0.012, 0.01), Vector3(8, -8, -22), "out"),
		k(0.5, Vector3(0.012, -0.016, 0.012), Vector3(6, -10, -26)),
		# bring the gun in toward the centre of the screen to show it off
		k(0.72, Vector3(-0.045, 0.03, -0.01), show, "out"),
		k(1.02, Vector3(-0.05, 0.036, -0.014), show + Vector3(2, 2, 0)),
		k(1.36, Vector3(-0.03, 0.02, -0.01), show + Vector3(0, -6, 0), "in"),
		# the slap drives the gun down a little
		k(1.44, Vector3(0.0, -0.018, 0.0), Vector3(-6, 10, -6), "out"),
		k(1.58, Vector3(0.0, -0.004, 0.0), Vector3(2, 6, -4), "out"),
		# charging handle snap with a quick cant
		k(1.7, Vector3(-0.006, 0.0, 0.006), Vector3(4, 14, 22)),
		k(1.8, Vector3(-0.008, -0.004, 0.01), Vector3(2, 14, 26), "out"),
		k(1.9, Vector3(-0.004, 0.0, 0.0), Vector3(-2, 6, 10), "out"),
		k(2.2, Z),
	]
	tracks["mag"] = [
		k(0.0), k(0.24), k(0.5, mag_out, Vector3(-10, 0, 0), "out"),
		# hidden while it dissolves; reappears forming above the gun
		k(0.55, form_at, Z), k(1.02, form_at, Z),
		k(1.3, mag_entry, Z, "in"), k(1.42, Z, Z, "out"), k(2.2, Z),
	]
	tracks["lh"] = [
		k(0.0), k(0.22, lm, Z, "out"), k(0.5, lm + mag_out, Vector3(-10, 0, 0), "out"),
		# open palm rising over the gun while the light gathers
		# the hand returns to the grip: the new magazine forms out of light and
		# glides home by itself
		k(0.78, Vector3(0, -0.01, 0.01), Vector3(-6, 0, 4), "out"), k(1.3, Z),
		k(1.42, Vector3(0, -0.006, 0), Z, "out"), k(1.5, Z),
		k(1.62, lb + Vector3(0, 0.01, -0.02), Z, "out"), k(1.7, lb),
		k(1.8, lb + pull, Z, "out"), k(1.88, lb + Vector3(0, 0.01, -0.01)),
		k(2.2, Z),
	]
	tracks["bolt"] = [k(0.0), k(1.7), k(1.8, pull, Z, "out"), k(1.85, Z, Z, "in"), k(2.2)]
	var events: Array = [
		[0.05, "cloth"], [0.12, "evo_kit_open"], [0.3, "mag_out"],
		[0.52, "seraph_dissolve"], [0.62, "seraph_gather"], [0.98, "seraph_form"],
		[1.42, "mag_in"], [1.42, "ammo_refill"], [1.44, "seraph_lock"],
		[1.79, "bolt_back"], [1.85, "bolt_fwd"], [1.9, "evo_kit_close"], [2.0, "cloth"],
	]
	return clip("reload_tac", 2.2, tracks, events)


static func _reload(p: Dictionary, empty: bool) -> Dictionary:
	var lm: Vector3 = p["lh_to_mag"]
	var lb: Vector3 = p["lh_to_bolt"]
	var pistol: bool = p.get("pistol", false)
	var pouch := Vector3(-0.07, -0.42, 0.14)
	var pouch_rot := Vector3(-40, 0, 35)
	var mag_out := Vector3(0, -0.15, 0.03)
	var mag_near := Vector3(0, -0.12, 0.025)
	var mag_entry := Vector3(0, -0.015, 0.002)
	if pistol:
		mag_out = Vector3(0, -0.11, 0.025)
		mag_near = Vector3(0, -0.09, 0.02)
	if p.get("mag_top", false):
		# Magazine on top (bullpup PDW): tilt it up at the rear, slide it back
		# off the gun, and in again the same way.
		mag_out = Vector3(0.0, 0.07, 0.17)
		mag_near = Vector3(0.0, 0.05, 0.12)
		mag_entry = Vector3(0.0, 0.01, 0.02)
	var tilt := Vector3(6, -10, -24) if not pistol else Vector3(8, -6, -14)
	var tracks := {}
	var events: Array = [[0.05, "cloth"]]
	tracks["root"] = [
		k(0.0), k(0.22, Vector3(0.012, -0.02, 0.012), tilt, "out"),
		k(1.42, Vector3(0.012, -0.022, 0.012), tilt + Vector3(1, 0, -2)),
		k(1.50, Vector3(0.012, -0.03, 0.012), tilt + Vector3(4, 0, -3), "out"),
		k(1.62, Vector3(0.012, -0.02, 0.012), tilt),
	]
	if empty:
		tracks["mag"] = [
			k(0.0), k(0.95, pouch, pouch_rot), k(1.22, mag_near, Vector3(-12, 0, 0), "out"),
			k(1.42, mag_entry, Z), k(1.50, Z, Z, "out"), k(2.6, Z),
		]
		tracks["lh"] = [
			k(0.0), k(0.22, lm + Vector3(0, -0.02, 0), Z, "out"),
			k(0.55, lm + pouch, Vector3(-30, 0, 20)), k(0.9, lm + pouch, Vector3(-30, 0, 20)),
			k(1.22, lm + mag_near, Z, "out"), k(1.42, lm + mag_entry), k(1.50, lm + Vector3(0, -0.005, 0), Z, "out"),
		]
		events.append_array([[0.24, "mag_drop"], [0.9, "mag_show"], [1.47, "mag_in"], [1.47, "ammo_refill"]])
		if pistol:
			tracks["lh"].append_array([k(1.7, lm * 0.5), k(1.95, Z)])
			tracks["root"].append_array([k(1.72, Vector3(0.0, -0.01, 0.0), Vector3(-6, 4, -6), "out"), k(1.95, Z)])
			events.append([1.74, "slide_release"])
			return clip("reload_empty", 2.0, tracks, events)
		tracks["lh"].append_array([
			k(1.78, lb + Vector3(0, 0.01, -0.02), Z, "out"), k(1.88, lb + Vector3(0, 0.0, 0.0)),
			k(1.98, lb + Vector3(p["bolt_pull"]), Z, "out"), k(2.06, lb + Vector3(0, 0.01, -0.01)),
			k(2.4, Z), k(2.6, Z),
		])
		tracks["bolt"] = [k(0.0), k(1.88), k(1.98, p["bolt_pull"], Z, "out"), k(2.03, Z, Z, "in"), k(2.6)]
		tracks["root"].append_array([
			k(1.85, Vector3(-0.01, 0.0, 0.01), Vector3(4, 12, 18)), k(1.98, Vector3(-0.01, -0.005, 0.015), Vector3(2, 12, 20), "out"),
			k(2.08, Vector3(-0.01, 0.0, 0.0), Vector3(-3, 10, 16), "out"), k(2.6, Z),
		])
		events.append_array([[1.97, "bolt_back"], [2.04, "bolt_fwd"], [2.15, "cloth"]])
		return clip("reload_empty", 2.6, tracks, events)
	tracks["mag"] = [
		k(0.0), k(0.28), k(0.48, mag_out, Vector3(-15, 0, 0), "out"),
		k(0.75, pouch, pouch_rot), k(0.95, pouch, pouch_rot),
		k(1.22, mag_near, Vector3(-12, 0, 0), "out"), k(1.42, mag_entry, Z), k(1.50, Z, Z, "out"), k(2.1, Z),
	]
	tracks["lh"] = [
		k(0.0), k(0.26, lm, Z, "out"), k(0.48, lm + mag_out, Vector3(-10, 0, 0), "out"),
		k(0.75, lm + pouch, Vector3(-30, 0, 20)), k(0.95, lm + pouch, Vector3(-30, 0, 20)),
		k(1.22, lm + mag_near, Z, "out"), k(1.42, lm + mag_entry), k(1.50, lm + Vector3(0, -0.006, 0), Z, "out"),
		k(1.85, Z), k(2.1, Z),
	]
	tracks["root"].append_array([k(1.9, Z), k(2.1, Z)])
	events.append_array([[0.4, "mag_out"], [1.47, "mag_in"], [1.47, "ammo_refill"], [1.7, "cloth"]])
	return clip("reload_tac", 2.1, tracks, events)


static func _equip(_p: Dictionary) -> Dictionary:
	return clip("equip", 0.5, {
		"root": [k(0.0, Vector3(0.02, -0.26, 0.1), Vector3(-45, 10, 30)), k(0.36, Vector3(0, 0.006, 0), Vector3(3, 0, -2), "out"), k(0.5)],
	}, [[0.02, "cloth"], [0.3, "rattle"]])


static func _holster() -> Dictionary:
	return clip("holster", 0.3, {
		"root": [k(0.0), k(0.3, Vector3(0.02, -0.26, 0.1), Vector3(-45, 10, 30), "in")],
	}, [[0.0, "cloth"]])


static func _first_draw(p: Dictionary) -> Dictionary:
	var lb: Vector3 = p["lh_to_bolt"]
	var flourish: String = p.get("flourish", "rack")
	if flourish == "spin":
		return clip("first_draw", 1.15, {
			"root": [
				k(0.0, Vector3(0.02, -0.26, 0.1), Vector3(-45, 10, 30)),
				k(0.25, Vector3(0.0, 0.0, 0.0), Z, "out"),
				k(0.3, Vector3(0.0, 0.01, 0.0), Vector3(-15, 0, 0)),
				k(0.5, Vector3(0.0, 0.02, 0.0), Vector3(-200, 0, 0), "linear"),
				k(0.7, Vector3(0.0, 0.01, 0.0), Vector3(-370, 0, 0), "out"),
				k(0.82, Z, Vector3(-357, 0, 0)), k(1.15, Z, Vector3(-360, 0, 0)),
			],
			"lh": [k(0.0, Vector3(-0.1, -0.2, 0.05)), k(0.3, Vector3(-0.1, -0.2, 0.05)), k(0.9, Z, Z, "out"), k(1.15)],
		}, [[0.02, "cloth"], [0.32, "spin"], [0.85, "rattle"]])
	return clip("first_draw", 1.3, {
		"root": [
			k(0.0, Vector3(0.02, -0.26, 0.1), Vector3(-45, 10, 30)),
			k(0.38, Vector3(-0.02, 0.015, 0.02), Vector3(6, 18, 32), "out"),
			k(0.72, Vector3(-0.02, 0.012, 0.02), Vector3(4, 16, 28)),
			k(0.95, Vector3(0, 0.004, 0), Vector3(-2, -1, -2), "out"), k(1.3),
		],
		"lh": [k(0.0), k(0.3), k(0.5, lb, Z, "out"), k(0.6, lb + Vector3(p["bolt_pull"])), k(0.66, lb), k(1.0, Z), k(1.3)],
		"bolt": [k(0.0), k(0.5), k(0.6, p["bolt_pull"], Z, "out"), k(0.65, Z, Z, "in"), k(1.3)],
	}, [[0.02, "cloth"], [0.58, "bolt_back"], [0.66, "bolt_fwd"], [1.0, "rattle"]])


## Evo LV5+ first draw: same crisp draw with flexing armor kit pulse & energy bolt surge.
static func evo_first_draw(p: Dictionary) -> Dictionary:
	var c := _first_draw(p)
	var events: Array = (c["events"] as Array).duplicate()
	var len_c: float = float(c["length"])
	events.append_array([[0.18, "evo_kit_open"], [minf(0.64, len_c * 0.55), "evo_bolt"], [len_c - 0.25, "evo_kit_close"]])
	return clip(String(c["name"]), len_c, c["tracks"], events)


static func _mantle() -> Dictionary:
	return clip("mantle", 0.5, {
		"root": [k(0.0), k(0.12, Vector3(0.05, -0.12, 0.05), Vector3(-25, 12, 25), "out"), k(0.32, Vector3(0.04, -0.1, 0.04), Vector3(-20, 10, 20)), k(0.5)],
		"lh": [k(0.0), k(0.12, Vector3(-0.12, -0.06, -0.2), Vector3(-60, 0, 40), "out"), k(0.3, Vector3(-0.1, -0.12, -0.12), Vector3(-50, 0, 30)), k(0.5)],
	}, [[0.02, "cloth"]])


# --- Inspects -----------------------------------------------------------------

static func _inspect_side(_p: Dictionary) -> Dictionary:
	return clip("inspect_side", 2.4, {
		"root": [
			k(0.0), k(0.18, Vector3(0.005, -0.008, 0.006), Vector3(-3, -3, -4), "out"),
			k(0.62, Vector3(-0.08, 0.04, 0.06), Vector3(8, 42, 34)),
			k(1.5, Vector3(-0.082, 0.044, 0.058), Vector3(10, 46, 36)),
			k(1.78, Vector3(-0.05, 0.03, 0.04), Vector3(4, 24, 20)),
			k(2.1, Vector3(0.004, -0.004, 0), Vector3(-2, -3, -3), "out"), k(2.4),
		],
	}, [[0.1, "cloth"], [1.7, "cloth"], [2.05, "rattle"]])


static func _inspect_flip(_p: Dictionary) -> Dictionary:
	return clip("inspect_flip", 2.9, {
		"root": [
			k(0.0), k(0.2, Vector3(0.004, -0.01, 0.006), Vector3(-3, 3, 4), "out"),
			k(0.6, Vector3(-0.07, 0.04, 0.06), Vector3(8, 40, 32)),
			k(1.15, Vector3(-0.072, 0.042, 0.06), Vector3(10, 42, 34)),
			k(1.6, Vector3(-0.03, 0.05, 0.05), Vector3(12, -38, -70), "inout"),
			k(2.2, Vector3(-0.03, 0.052, 0.05), Vector3(14, -40, -72)),
			k(2.6, Vector3(0, -0.004, 0), Vector3(-2, 2, 3), "out"), k(2.9),
		],
		"lh": [k(0.0), k(1.15), k(1.4, Vector3(0.0, -0.03, 0.02), Vector3(0, 0, 25)), k(1.6, Z, Vector3(0, 0, 10)), k(2.6, Z), k(2.9)],
	}, [[0.12, "cloth"], [1.2, "cloth"], [1.55, "rattle"], [2.55, "cloth"]])


static func _inspect_mag(p: Dictionary) -> Dictionary:
	var lm: Vector3 = p["lh_to_mag"]
	return clip("inspect_mag", 2.7, {
		"root": [
			k(0.0), k(0.3, Vector3(0.01, 0.02, 0.02), Vector3(6, -10, -26)),
			k(2.2, Vector3(0.01, 0.022, 0.02), Vector3(7, -11, -27)), k(2.7),
		],
		"mag": [
			k(0.0), k(0.45), k(0.7, Vector3(0, -0.07, 0.01), Vector3(-8, 0, 0), "out"),
			k(0.95, Vector3(-0.01, -0.085, 0.03), Vector3(-10, 25, -30)),
			k(1.55, Vector3(-0.01, -0.086, 0.03), Vector3(-10, 28, -32)),
			k(1.8, Vector3(0, -0.02, 0.004), Z), k(1.88, Z, Z, "out"), k(2.7),
		],
		"lh": [
			k(0.0), k(0.42, lm, Z, "out"), k(0.7, lm + Vector3(0, -0.07, 0.01)),
			k(0.95, lm + Vector3(-0.01, -0.085, 0.03), Vector3(0, 25, -30)),
			k(1.55, lm + Vector3(-0.01, -0.086, 0.03), Vector3(0, 28, -32)),
			k(1.8, lm + Vector3(0, -0.02, 0.004)), k(1.88, lm + Vector3(0, -0.006, 0), Z, "out"),
			k(2.35, Z), k(2.7),
		],
	}, [[0.1, "cloth"], [0.62, "mag_out"], [1.86, "mag_in"], [2.3, "cloth"]])


static func _inspect_special(p: Dictionary) -> Dictionary:
	var lb: Vector3 = p["lh_to_bolt"]
	if p.get("pistol", false):
		return clip("inspect_spin", 2.2, {
			"root": [
				k(0.0), k(0.25, Vector3(0.0, 0.0, 0.01), Vector3(12, 0, 0), "out"),
				k(0.6, Vector3(0.0, 0.02, 0.0), Vector3(-190, 0, 0), "linear"),
				k(0.9, Vector3(0.0, 0.01, 0.0), Vector3(-372, 0, 0), "out"),
				k(1.05, Z, Vector3(-358, 0, 0)), k(1.2, Z, Vector3(-360, 0, 0)),
				k(1.5, Vector3(-0.04, 0.03, 0.04), Vector3(-350, 38, 28)),
				k(1.95, Vector3(0.0, 0.0, 0.0), Vector3(-361, -1, -1), "out"), k(2.2, Z, Vector3(-360, 0, 0)),
			],
			"lh": [k(0.0), k(0.2, Vector3(-0.08, -0.15, 0.05)), k(1.2, Vector3(-0.08, -0.15, 0.05)), k(1.9, Z, Z, "out"), k(2.2)],
		}, [[0.25, "spin"], [0.95, "rattle"], [1.4, "cloth"]])
	return clip("inspect_chamber", 2.5, {
		"root": [
			k(0.0), k(0.35, Vector3(-0.02, 0.02, 0.02), Vector3(6, 16, 26)),
			k(1.9, Vector3(-0.02, 0.022, 0.02), Vector3(7, 17, 27)), k(2.5),
		],
		"lh": [
			k(0.0), k(0.4, lb, Z, "out"), k(0.75, lb + Vector3(p["bolt_pull"]) * 0.6), k(1.45, lb + Vector3(p["bolt_pull"]) * 0.6),
			k(1.58, lb, Z, "out"), k(2.1, Z), k(2.5),
		],
		"bolt": [k(0.0), k(0.4), k(0.75, Vector3(p["bolt_pull"]) * 0.6), k(1.45, Vector3(p["bolt_pull"]) * 0.6), k(1.55, Z, Z, "in"), k(2.5)],
	}, [[0.1, "cloth"], [0.6, "bolt_back"], [1.55, "bolt_fwd"], [2.0, "cloth"]])


## Evo Blood Strike-style showcase inspects, tailored per Evo weapon.
static func evo_inspect(p: Dictionary, gun_id: String = "ar") -> Dictionary:
	var lm: Vector3 = p["lh_to_mag"]
	var lb: Vector3 = p["lh_to_bolt"]
	var pull: Vector3 = p["bolt_pull"]
	var off := Vector3(-0.08, -0.15, 0.05)
	match gun_id:
		"ak":
			# Blaze Dragon: lift upright, eject & 360-flip the crystal mag, slam it home, flare wings.
			return clip("inspect_evo", 3.6, {
				"root": [
					k(0.0),
					k(0.35, Vector3(-0.02, 0.03, 0.02), Vector3(12, -14, -22), "out"),
					k(1.45, Vector3(-0.025, 0.04, 0.02), Vector3(14, -12, -24)),
					k(1.62, Vector3(-0.02, 0.025, 0.025), Vector3(18, -10, -28), "out"),
					k(2.05, Vector3(-0.085, 0.05, 0.06), Vector3(10, 44, 32), "inout"),
					k(2.95, Vector3(-0.088, 0.054, 0.06), Vector3(12, 46, 34)),
					k(3.3, Vector3(0.004, -0.004, 0.0), Vector3(-2, -3, -3), "out"),
					k(3.6),
				],
				"mag": [
					k(0.0), k(0.45),
					k(0.68, Vector3(0.0, -0.08, 0.015), Vector3(-12, 0, 0), "out"),
					k(0.92, Vector3(-0.01, -0.04, 0.025), Vector3(-190, 15, -18), "linear"),
					k(1.22, Vector3(-0.01, -0.065, 0.02), Vector3(-372, 10, -10), "out"),
					k(1.48, Vector3(0.0, -0.015, 0.004), Vector3(-360, 0, 0)),
					k(1.58, Z, Vector3(-360, 0, 0), "out"),
					k(3.6, Z, Vector3(-360, 0, 0)),
				],
				"lh": [
					k(0.0), k(0.38, lm, Z, "out"),
					k(0.68, lm + Vector3(0.0, -0.08, 0.015)),
					k(0.95, lm + Vector3(-0.02, -0.1, 0.03), Vector3(-12, 18, -22)),
					k(1.25, lm + Vector3(-0.01, -0.065, 0.02), Vector3(0, 12, -12)),
					k(1.58, lm + Vector3(0.0, -0.005, 0.0), Z, "out"),
					k(2.0, off, Z, "inout"),
					k(3.0, off),
					k(3.35, Z, Z, "out"),
					k(3.6),
				],
			}, [
				[0.12, "cloth"], [0.58, "mag_out"], [0.6, "evo_mag_out"],
				[1.56, "mag_in"], [1.56, "evo_mag_in"], [1.82, "evo_summon"],
				[2.05, "evo_roar"], [3.0, "evo_kit_close"], [3.3, "cloth"],
			])
		"smg":
			# Venom Viper: fast barrel roll, cobra hood flares wide, left hand racks bolt + roar.
			return clip("inspect_evo", 3.4, {
				"root": [
					k(0.0),
					k(0.24, Vector3(-0.03, 0.04, 0.0), Vector3(6, 12, 10), "out"),
					k(0.5, Vector3(-0.04, 0.08, 0.0), Vector3(10, 18, -12)),
					k(0.95, Vector3(-0.04, 0.085, 0.0), Vector3(10, 18, -372), "linear"),
					k(1.18, Vector3(-0.05, 0.045, 0.02), Vector3(6, 22, -356), "out"),
					k(1.52, Vector3(-0.02, 0.02, 0.02), Vector3(4, 16, -334), "out"),
					k(1.88, Vector3(-0.09, 0.05, 0.07), Vector3(10, 48, -324), "inout"),
					k(2.8, Vector3(-0.092, 0.054, 0.07), Vector3(12, 50, -322)),
					k(3.15, Vector3(0.004, -0.004, 0.0), Vector3(-2, -3, -363), "out"),
					k(3.4, Z, Vector3(0, 0, -360)),
				],
				"lh": [
					k(0.0), k(0.22, off), k(1.18, off),
					k(1.42, lb, Z, "out"), k(1.56, lb + pull, Z, "out"), k(1.66, lb),
					k(1.95, off, Z, "out"), k(2.8, off), k(3.15, Z, Z, "out"), k(3.4),
				],
				"bolt": [k(0.0), k(1.42), k(1.56, pull, Z, "out"), k(1.64, Z, Z, "in"), k(3.4)],
			}, [
				[0.18, "evo_kit_open"], [0.5, "spin"], [1.18, "rattle"],
				[1.48, "bolt_back"], [1.62, "bolt_fwd"], [1.62, "evo_bolt"],
				[1.72, "evo_summon"], [1.92, "evo_roar"], [2.88, "evo_kit_close"], [3.15, "cloth"],
			])
		"sniper":
			# Frost Phoenix: tilt receiver, pull bolt back to showcase crystal core, spread phoenix wings, slam bolt shut.
			var rb: Vector3 = p.get("rh_to_bolt", Vector3(0.03, 0.06, -0.04))
			var spull := pull * 1.35
			return clip("inspect_evo", 3.8, {
				"root": [
					k(0.0),
					k(0.4, Vector3(-0.06, 0.03, 0.04), Vector3(8, 28, 24), "out"),
					k(1.1, Vector3(-0.07, 0.04, 0.05), Vector3(10, 36, 32)),
					k(2.75, Vector3(-0.085, 0.05, 0.065), Vector3(12, 44, 36)),
					k(3.1, Vector3(-0.05, 0.03, 0.04), Vector3(6, 20, 18), "out"),
					k(3.45, Vector3(0.004, -0.004, 0.0), Vector3(-2, -3, -3), "out"),
					k(3.8),
				],
				"rh": [
					k(0.0), k(0.45),
					k(0.65, rb, Vector3(0, 0, 35), "out"),
					k(0.8, rb + Vector3(0, 0.01, 0), Vector3(0, 0, 62)),
					k(1.05, rb + spull, Vector3(0, 0, 62), "out"),
					k(2.65, rb + spull, Vector3(0, 0, 62)),
					k(2.9, rb, Vector3(0, 0, 62), "in"),
					k(3.08, rb, Vector3(0, 0, 20)),
					k(3.4, Z, Z, "out"), k(3.8),
				],
				"bolt": [
					k(0.0), k(0.8),
					k(1.05, spull, Z, "out"),
					k(2.65, spull),
					k(2.9, Z, Z, "in"),
					k(3.8),
				],
			}, [
				[0.12, "cloth"], [0.9, "bolt_back"], [1.05, "evo_bolt"],
				[1.25, "evo_summon"], [1.55, "evo_roar"],
				[2.85, "bolt_fwd"], [2.9, "evo_kit_close"], [3.35, "cloth"],
			])
		_:
			# Thunder Wolf ("ar"): crisp tilt, left hand sweeps receiver & slaps bolt handle, mane flares wide.
			return clip("inspect_evo", 3.5, {
				"root": [
					k(0.0),
					k(0.32, Vector3(-0.05, 0.03, 0.04), Vector3(8, 30, 26), "out"),
					k(0.7, Vector3(-0.06, 0.035, 0.04), Vector3(6, 24, 20)),
					k(1.05, Vector3(-0.04, 0.03, 0.03), Vector3(10, 20, -14), "out"),
					k(1.65, Vector3(-0.095, 0.052, 0.07), Vector3(10, 48, 36), "inout"),
					k(2.85, Vector3(-0.098, 0.055, 0.07), Vector3(12, 50, 38)),
					k(3.22, Vector3(0.004, -0.004, 0.0), Vector3(-2, -3, -3), "out"),
					k(3.5),
				],
				"lh": [
					k(0.0), k(0.32, off, Z, "out"),
					k(0.75, lb + Vector3(0, 0.01, -0.02), Z, "out"),
					k(0.95, lb + pull, Z, "out"),
					k(1.08, lb, Z, "in"),
					k(1.45, off, Z, "out"),
					k(2.85, off),
					k(3.22, Z, Z, "out"), k(3.5),
				],
				"bolt": [k(0.0), k(0.8), k(0.95, pull, Z, "out"), k(1.06, Z, Z, "in"), k(3.5)],
			}, [
				[0.1, "cloth"], [0.25, "evo_kit_open"], [0.9, "bolt_back"],
				[1.04, "bolt_fwd"], [1.05, "evo_bolt"], [1.25, "evo_summon"],
				[1.65, "evo_roar"], [2.9, "evo_kit_close"], [3.2, "cloth"],
			])


static func _inspect_long(p: Dictionary) -> Dictionary:
	# Extended showcase: side view, flip, then the weapon's special move.
	var parts: Array = [_inspect_side(p), _inspect_flip(p), _inspect_special(p)]
	var tracks := {}
	var events: Array = []
	var offset := 0.0
	for c: Dictionary in parts:
		var len_c: float = c["length"]
		for part_name: String in c["tracks"].keys():
			if not tracks.has(part_name):
				tracks[part_name] = [k(0.0)]
			var arr: Array = tracks[part_name]
			if offset > 0.0:
				arr.append(k(offset))
			for key: Array in c["tracks"][part_name]:
				arr.append([float(key[0]) + offset, key[1], key[2], key[3]])
		for ev: Array in c["events"]:
			events.append([float(ev[0]) + offset, ev[1]])
		offset += len_c
	return clip("inspect_long", offset, tracks, events)


# ==============================================================================
# KNIFE
# ==============================================================================

static func knife_set() -> Dictionary:
	return {
		"equip": clip("equip", 0.45, {
			"root": [k(0.0, Vector3(0.05, -0.25, 0.1), Vector3(-30, 20, 40)), k(0.32, Vector3(0, 0.005, 0), Vector3(2, 0, -3), "out"), k(0.45)],
		}, [[0.05, "swish"]]),
		"holster": _holster(),
		"first_draw": clip("first_draw", 1.0, {
			"root": [
				k(0.0, Vector3(0.05, -0.25, 0.1), Vector3(-30, 20, 40)),
				k(0.25, Vector3(-0.03, 0.03, 0.0), Vector3(0, 0, 0), "out"),
				k(0.6, Vector3(-0.03, 0.04, 0.0), Vector3(0, 0, 360), "linear"),
				k(0.75, Vector3(0, 0.0, 0), Vector3(0, 0, 362), "out"), k(1.0, Z, Vector3(0, 0, 360)),
			],
		}, [[0.25, "spin"], [0.7, "swish"]]),
		"mantle": _mantle(),
		"slash_r": clip("slash_r", 0.42, {
			"root": [
				k(0.0), k(0.09, Vector3(0.07, 0.05, 0.05), Vector3(10, 35, -25), "out"),
				k(0.19, Vector3(-0.2, -0.06, -0.1), Vector3(-15, -70, 45), "in"),
				k(0.42, Z, Z, "inout"),
			],
		}, [[0.1, "swish"], [0.15, "melee_hit"]]),
		"slash_l": clip("slash_l", 0.42, {
			"root": [
				k(0.0), k(0.09, Vector3(-0.08, 0.06, 0.04), Vector3(10, -30, 40), "out"),
				k(0.19, Vector3(0.12, -0.08, -0.1), Vector3(-10, 60, -50), "in"),
				k(0.42, Z, Z, "inout"),
			],
		}, [[0.1, "swish"], [0.15, "melee_hit"]]),
		"stab": clip("stab", 0.7, {
			"root": [
				k(0.0), k(0.18, Vector3(0.0, 0.03, 0.12), Vector3(8, 0, 0), "out"),
				k(0.28, Vector3(-0.1, 0.05, -0.22), Vector3(-5, -12, 0), "in"),
				k(0.4, Vector3(-0.1, 0.05, -0.2), Vector3(-5, -12, 0)), k(0.7),
			],
		}, [[0.2, "swish"], [0.27, "melee_heavy"]]),
		"inspects": [
			clip("inspect_twirl", 1.8, {
				"root": [
					k(0.0), k(0.2, Vector3(-0.04, 0.04, 0.02), Vector3(10, -10, 10), "out"),
					k(0.5, Vector3(-0.05, 0.05, 0.02), Vector3(10, -10, 190), "linear"),
					k(0.8, Vector3(-0.05, 0.05, 0.02), Vector3(10, -10, 370), "linear"),
					k(1.0, Vector3(-0.05, 0.045, 0.02), Vector3(10, -10, 362), "out"),
					k(1.5, Vector3(0, 0, 0), Vector3(0, 0, 359), "inout"), k(1.8, Z, Vector3(0, 0, 360)),
				],
			}, [[0.2, "spin"], [0.6, "swish"]]),
			clip("inspect_toss", 1.9, {
				"root": [
					k(0.0), k(0.2, Vector3(-0.02, -0.02, 0.0), Vector3(-10, 0, 0), "out"),
					k(0.55, Vector3(-0.04, 0.14, -0.02), Vector3(-200, 0, 10), "out"),
					k(0.9, Vector3(-0.03, 0.02, 0.0), Vector3(-370, 0, 0), "in"),
					k(1.0, Vector3(-0.03, -0.005, 0.0), Vector3(-362, 0, 0), "out"),
					k(1.6, Z, Vector3(-360, 0, 0)), k(1.9, Z, Vector3(-360, 0, 0)),
				],
				"rh": [k(0.0), k(0.25), k(0.35, Vector3(0, -0.06, 0.04), Vector3(20, 0, 0), "out"), k(0.85, Vector3(0, -0.03, 0.02)), k(0.95, Z, Z, "out"), k(1.9)],
			}, [[0.25, "swish"], [0.95, "rattle"]]),
			clip("inspect_blade", 2.4, {
				"root": [
					k(0.0), k(0.4, Vector3(-0.08, 0.06, 0.05), Vector3(15, 50, 50)),
					k(1.0, Vector3(-0.08, 0.065, 0.05), Vector3(15, 54, 52)),
					k(1.45, Vector3(-0.05, 0.07, 0.04), Vector3(15, -40, -50)),
					k(2.0, Vector3(-0.05, 0.072, 0.04), Vector3(15, -42, -52)),
					k(2.4),
				],
			}, [[0.1, "cloth"], [1.2, "swish"]]),
		],
		"inspect_long": clip("inspect_long", 3.4, {
			"root": [
				k(0.0), k(0.25, Vector3(-0.08, 0.06, 0.05), Vector3(15, 50, 50)),
				k(0.9, Vector3(-0.08, 0.065, 0.05), Vector3(15, 54, 52)),
				k(1.2, Vector3(-0.05, 0.05, 0.02), Vector3(10, -10, 10)),
				k(1.5, Vector3(-0.05, 0.05, 0.02), Vector3(10, -10, 190), "linear"),
				k(1.8, Vector3(-0.05, 0.05, 0.02), Vector3(10, -10, 370), "linear"),
				k(2.0, Vector3(-0.04, 0.03, 0.0), Vector3(10, -10, 360), "out"),
				k(2.4, Vector3(-0.04, 0.16, -0.02), Vector3(-190, -10, 360), "out"),
				k(2.75, Vector3(-0.03, 0.0, 0.0), Vector3(-362, 0, 360), "in"),
				k(3.4, Z, Vector3(-360, 0, 360)),
			],
		}, [[0.1, "cloth"], [1.25, "spin"], [2.05, "swish"], [2.78, "rattle"]]),
	}


# ==============================================================================
# GRENADE THROW (left hand; weapon dips to the right)
# ==============================================================================

static func throw_clip(lh_rest: Vector3) -> Dictionary:
	var windup := Vector3(-0.2, 0.02, 0.06) - lh_rest
	var cock := Vector3(-0.17, 0.1, 0.12) - lh_rest
	var release := Vector3(-0.08, 0.14, -0.5) - lh_rest
	var follow := Vector3(0.02, -0.05, -0.38) - lh_rest
	return clip("throw", 0.9, {
		"root": [
			k(0.0), k(0.16, Vector3(0.05, -0.1, 0.05), Vector3(-22, 14, 26), "out"),
			k(0.66, Vector3(0.05, -0.11, 0.05), Vector3(-24, 14, 28)), k(0.9, Z, Z),
		],
		"lh": [
			k(0.0), k(0.16, windup, Vector3(0, 0, 40), "out"), k(0.4, cock, Vector3(-40, 20, 60)),
			k(0.52, release, Vector3(30, -10, 20), "in"), k(0.66, follow, Vector3(40, 0, 0), "out"), k(0.9, Z, Z),
		],
	}, [[0.04, "pin"], [0.12, "grenade_show"], [0.5, "throw_release"], [0.48, "swish"]])


## Blood-crystal heal: the gun drops low and right while the left hand works,
## then comes back up. (The hand itself is animated by BloodHeal.)
static func heal_clip(length: float) -> Dictionary:
	var low := Vector3(0.035, -0.055, 0.03)
	var lr := Vector3(-9, 5, 12)
	return clip("heal", length, {
		"root": [k(0.0), k(0.3, low, lr, "out"), k(length - 0.4, low, lr), k(length, Z, Z)],
	}, [[0.0, "cloth"], [length - 0.4, "cloth"]])


# ==============================================================================
# ACTION CYCLING (pump shotgun, bolt-action sniper) and shell loading
# ==============================================================================

## Pump: the support hand rides the pump back and forward.
static func pump_clip(p: Dictionary) -> Dictionary:
	var pull: Vector3 = p["bolt_pull"]
	return clip("pump", 0.42, {
		"bolt": [k(0.0), k(0.08), k(0.18, pull, Z, "out"), k(0.32, Z, Z, "in"), k(0.42)],
		"lh": [k(0.0), k(0.08), k(0.18, pull, Vector3(-4, 0, 0), "out"), k(0.32, Z, Z, "in"), k(0.42)],
		"root": [k(0.0), k(0.1, Vector3(0.0, -0.006, 0.01), Vector3(-3, 2, 4)), k(0.2, Vector3(0.0, -0.01, 0.02), Vector3(-5, 3, 6)), k(0.42)],
	}, [[0.14, "bolt_back"], [0.3, "bolt_fwd"]])


## Bolt action: firing hand leaves the grip, lifts and pulls the bolt, pushes it home.
static func bolt_clip(p: Dictionary) -> Dictionary:
	var rb: Vector3 = p.get("rh_to_bolt", Vector3(0.03, 0.06, -0.04))
	var pull: Vector3 = p["bolt_pull"] * 1.4
	return clip("bolt", 0.75, {
		"rh": [k(0.0), k(0.14, rb, Vector3(0, 0, 30), "out"), k(0.24, rb + Vector3(0, 0.01, 0), Vector3(0, 0, 60)),
			k(0.36, rb + pull, Vector3(0, 0, 60), "out"), k(0.48, rb, Vector3(0, 0, 60), "in"), k(0.56, rb, Vector3(0, 0, 20)), k(0.75, Z, Z, "out")],
		"bolt": [k(0.0), k(0.24), k(0.36, pull, Z, "out"), k(0.48, Z, Z, "in"), k(0.75)],
		"root": [k(0.0), k(0.14, Vector3(-0.01, 0.0, 0.01), Vector3(3, 8, 14)), k(0.56, Vector3(-0.01, 0.0, 0.01), Vector3(3, 8, 14)), k(0.75)],
	}, [[0.3, "bolt_back"], [0.46, "bolt_fwd"]])


## Shotgun reload: shells pushed one by one into the loading port, then a pump.
static func shells_clip(p: Dictionary, length: float, inserts: int) -> Dictionary:
	var port: Vector3 = p["lh_to_mag"] + Vector3(0, 0.03, -0.02)
	var tracks := {
		"root": [k(0.0), k(0.25, Vector3(0.01, -0.02, 0.01), Vector3(8, -6, -32), "out")],
		"lh": [k(0.0), k(0.25, port + Vector3(-0.04, -0.08, 0.04), Vector3(-20, 0, 30), "out")],
	}
	var events: Array = [[0.05, "cloth"]]
	var t := 0.3
	var step := (length - 0.85) / float(max(inserts, 1))
	for i in inserts:
		tracks["lh"].append_array([
			k(t, port + Vector3(-0.04, -0.08, 0.04), Vector3(-20, 0, 30)),
			k(t + step * 0.45, port, Vector3(0, 0, 0), "out"),
			k(t + step * 0.6, port + Vector3(0, 0.01, -0.01), Vector3(0, 0, 0)),
		])
		events.append([t + step * 0.5, "shell_in"])
		t += step
	tracks["root"].append_array([k(t, Vector3(0.01, -0.02, 0.01), Vector3(8, -6, -32)), k(t + 0.3, Z, Z)])
	tracks["lh"].append_array([k(t + 0.1, Z, Z), k(t + 0.3, Z, Z)])
	tracks["bolt"] = [k(0.0), k(t + 0.3), k(t + 0.42, p["bolt_pull"], Z, "out"), k(t + 0.55, Z, Z, "in"), k(length)]
	tracks["lh"].append_array([k(t + 0.42, p["bolt_pull"]), k(t + 0.55, Z, Z, "in")])
	events.append_array([[t + 0.05, "ammo_refill"], [t + 0.38, "bolt_back"], [t + 0.52, "bolt_fwd"]])
	return clip("reload_shells", length, tracks, events)
