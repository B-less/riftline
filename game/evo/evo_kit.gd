extends RefCounted
## Evo armour kits: sculpted pieces that clip onto an Evo gun, in the style of
## mobile-shooter Evo skins. Each theme gets its own animal:
##   Thunder Wolf   - white enamel, silver and gold, wolf head on the muzzle
##   Blaze Dragon   - gold and crimson, horned dragon jaw and wings
##   Venom Viper    - black chrome and emerald, cobra head and a flaring hood
##   Frost Phoenix  - pearl white and gold, beak, crest and feather wings
##
## The kit grows with the Evo level:
##   1 trim and a side crystal, 3 armour plates, 4 crystal mag plates,
##   all levels: a big working gyro core on the left of the receiver
##   5 the animal head, 6 ears / horns / wings / hood (these flex during Evo
##   reloads and inspects), 7 crown crystals, glowing core and tail blades.
##
## Everything is built from code (extruded profiles, blades, faceted crystals)
## and merged per material, so a full kit costs only a few draw calls.
## Pieces are placed in the gun .glb's own space, so the same kit works on the
## first-person viewmodel, on third-person soldiers and in the menu.

const Evo := preload("res://game/evo/evo.gd")
const CRYSTAL := preload("res://game/evo/evo_crystal.gdshader")
const RETICLE := preload("res://game/evo/evo_reticle.gdshader")
const LAVA := preload("res://game/evo/lava_skin.gdshader")
const RETICLE_STYLE := {"wolf": 0.0, "dragon": 2.0, "viper": 1.0, "phoenix": 3.0, "lava": 4.0, "seraph": 5.0, "kitsune": 6.0, "reaper": 7.0}
const HOLOSIGHT := preload("res://game/evo/evo_holosight.gdshader")

const STYLE := {
	"wolf": {"trim": "gold", "plate": "white", "dark": "silver"},
	"dragon": {"trim": "gold", "plate": "crimson", "dark": "black"},
	"viper": {"trim": "silver", "plate": "emerald", "dark": "black"},
	"phoenix": {"trim": "gold", "plate": "pearl", "dark": "ice"},
	"seraph": {"trim": "gold", "plate": "pearl", "dark": "black"},
	"kitsune": {"trim": "silver", "plate": "pearl", "dark": "black"},
	"reaper": {"trim": "silver", "plate": "black", "dark": "black"},
	"lava": {"trim": "black", "plate": "black", "dark": "black"},
}

## Head side profiles: (distance back from the head's front, height above the
## barrel). Top edge front to back, then bottom edge back to front.
const HEADS := {
	"wolf": {"len": 0.13, "pts": [0.0, 0.016, 0.025, 0.021, 0.05, 0.028, 0.075, 0.036, 0.1, 0.04, 0.13, 0.033,
		0.13, -0.03, 0.1, -0.034, 0.06, -0.03, 0.03, -0.024, 0.0, -0.016]},
	"dragon": {"len": 0.15, "pts": [0.0, 0.012, 0.03, 0.018, 0.06, 0.022, 0.09, 0.031, 0.12, 0.038, 0.15, 0.03,
		0.15, -0.028, 0.125, -0.04, 0.1, -0.03, 0.075, -0.038, 0.05, -0.028, 0.025, -0.032, 0.0, -0.016]},
	"viper": {"len": 0.11, "pts": [0.0, 0.01, 0.03, 0.02, 0.07, 0.028, 0.11, 0.024,
		0.11, -0.02, 0.06, -0.023, 0.02, -0.016, 0.0, -0.012]},
	# Kitsune: a slim pointed fox snout.
	"kitsune": {"len": 0.12, "pts": [0.0, 0.006, 0.03, 0.012, 0.07, 0.022, 0.12, 0.032,
		0.12, -0.026, 0.08, -0.02, 0.035, -0.012, 0.0, -0.006]},
	# Reaper: a blunt skull, wide at the brow.
	"reaper": {"len": 0.1, "pts": [0.0, 0.012, 0.02, 0.026, 0.06, 0.036, 0.1, 0.034,
		0.1, -0.03, 0.06, -0.034, 0.025, -0.02, 0.0, -0.012]},
	# Seraph: no beast head, a sleek pearl shroud that tapers to the muzzle.
	"seraph": {"len": 0.13, "pts": [0.0, 0.008, 0.03, 0.015, 0.07, 0.023, 0.13, 0.03,
		0.13, -0.024, 0.07, -0.02, 0.0, -0.01]},
	"phoenix": {"len": 0.12, "pts": [0.0, 0.0, 0.02, 0.012, 0.05, 0.024, 0.08, 0.034, 0.12, 0.03,
		0.12, -0.024, 0.07, -0.022, 0.03, -0.014, 0.0, -0.004]},
}

static var _mats: Dictionary = {}
static var _glow := Color.BLACK   # theme colour of the kit being built


# ==============================================================================
# Public
# ==============================================================================

## Builds the kit under `glb` (the gun's .glb root). If `mag_node` is given (the
## viewmodel's magazine proxy), mag pieces go on it so they move with reloads.
## Returns the kit root, or null when there is nothing to build.
static func build(gun: String, level: int, glb: Node3D, mag_node: Node3D = null, optic: String = "") -> Node3D:
	if level <= 0 or not Evo.is_evo(gun) or glb == null:
		return null
	var th := Evo.theme(gun)
	var animal := String(th["animal"])
	var a := _anchors(glb)
	if a.is_empty():
		return null
	var kit := Node3D.new()
	kit.name = "EvoKit"
	kit.set_meta("anchors", a)
	kit.set_meta("first_person", optic != "")
	var crystal_mat := _crystal_mat(th["a"])
	_glow = th["a"]
	var per_kit := optic != ""
	var kit_mats := _all_mats(_glow, per_kit)
	var b := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	var flex: Array = []

	var M: Vector3 = a["muzzle"]
	var S: Vector3 = a["scope"]
	var T: Vector3 = a["trigger"]
	var aabb: AABB = a["aabb"]
	var xw: float = aabb.size.x * 0.5 * 0.62
	var zb: float = aabb.end.z

	# --- Level 1: trim and side crystals -----------------------------------
	var core_at: Vector3 = a.get("Evo_Core", Vector3(0, T.y + 0.034, T.z - 0.058))
	var rec_front := lerpf(M.z, T.z, 0.55)
	var rec_back := T.z + 0.02
	for sx in [-1.0, 1.0]:
		var x: float = sx * (xw + 0.003)
		if sx < 0.0:
			continue   # the gyro core fills the left side
		b.strip("trim", Vector3(x, T.y + 0.045, (rec_front + rec_back) * 0.5), rec_back - rec_front, 0.006, 0.003)
		b.strip("trim", Vector3(x, T.y + 0.012, (rec_front + rec_back) * 0.5 + 0.01), rec_back - rec_front - 0.03, 0.004, 0.003)
		if sx > 0.0:   # the gyro core takes this spot on the left side
			b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(x + sx * 0.004, core_at.y - 0.004, core_at.z + 0.008)), 0.026, 0.007, 6, Vector3(sx, 0, 0))
	# Gyro core on every Evo gun: a big working gyroscope on the left of the receiver.
	var core_r := clampf((S.y - T.y) * 0.36, 0.02, 0.026)
	_build_core(kit, animal, crystal_mat, kit_mats, Vector3(-xw - 0.002, core_at.y, core_at.z), level, core_r)

	# --- Level 3: armour plates & holographic kill counter -----------------
	if level >= 3:
		var hg_front := M.z + 0.055
		var hg_back := lerpf(M.z, T.z, 0.62)
		var hg_y := M.y - 0.006
		if a.has("Evo_Plates"):
			var P: Vector3 = a["Evo_Plates"]
			hg_front = P.z - 0.04
			hg_back = P.z + 0.04
			hg_y = P.y
		for sx in [-1.0, 1.0]:
			var x: float = sx * (xw + 0.004)
			var c := Vector3(x, hg_y, (hg_front + hg_back) * 0.5)
			var hl2 := hg_back - hg_front
			b.armour("plate", c, hl2 * 0.92, 0.026, 0.004)
			b.armour("trim", c - Vector3(sx * 0.0018, 0, 0), hl2, 0.034, 0.003)
			b.strip("trim", c + Vector3(sx * 0.0025, 0, 0), hl2 * 0.6, 0.004, 0.003)
			b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), c + Vector3(sx * 0.005, 0, -hl2 * 0.22)), 0.016, 0.005, 6, Vector3(sx, 0, 0))
			b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), c + Vector3(sx * 0.005, 0, hl2 * 0.22)), 0.016, 0.005, 6, Vector3(sx, 0, 0))
			if level >= 5:
				# Gold filigree curls at both ends of the plate.
				var cxf := Transform3D(Basis.IDENTITY, c + Vector3(sx * 0.0035, 0.004, -hl2 * 0.36))
				b.curl("trim", cxf, 0.009, 1.4, 0.0022, 0.002)
				b.curl("trim", Transform3D(Basis.IDENTITY.scaled(Vector3(1, 1, -1)), c + Vector3(sx * 0.0035, 0.004, hl2 * 0.36)), 0.009, 1.4, 0.0022, 0.002)
			# Shield on the front of the stock.
			var sc := Vector3(x, T.y + 0.03, T.z + 0.085)
			if a.has("Evo_Stock"):
				sc = Vector3(x, (a["Evo_Stock"] as Vector3).y, (a["Evo_Stock"] as Vector3).z)
			b.armour("plate", sc, 0.07, 0.026, 0.004)
			b.armour("dark", sc - Vector3(sx * 0.0018, 0, 0), 0.082, 0.034, 0.003)
			b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), sc + Vector3(sx * 0.005, 0, 0)), 0.02, 0.006, 6, Vector3(sx, 0, 0))
			if level >= 5:
				b.curl("trim", Transform3D(Basis.IDENTITY, sc + Vector3(sx * 0.0035, 0.002, 0.022)), 0.008, 1.3, 0.002, 0.002)

	# --- Level 4: crystal magazine plates -------------------------------------
	if level >= 4 and a.has("mag"):
		var G: Vector3 = a["mag"]
		var mb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
		for sx in [-1.0, 1.0]:
			if a.has("Evo_MagTop"):
				# Magazine on top of the gun: long crystal strip along each side.
				var mt: Vector3 = a["Evo_MagTop"]
				var cm := Vector3(sx * 0.0255, mt.y, mt.z)
				mb.plate("dark", cm, 0.2, 0.02, 0.003, 0.006)
				mb.strip("trim", cm + Vector3(sx * 0.0018, 0.0085, 0), 0.2, 0.003, 0.002)
				mb.strip("trim", cm + Vector3(sx * 0.0018, -0.0085, 0), 0.2, 0.003, 0.002)
				for k in 3:
					mb.crystal(Transform3D(Basis.from_euler(Vector3(0, 0, 0)), cm + Vector3(sx * 0.003, 0.0, -0.06 + k * 0.06)), 0.04, 0.005, 6, Vector3(sx, 0, 0))
				continue
			var c := G + Vector3(sx * 0.016, -0.065, 0.0)
			mb.plate("dark", c, 0.045, 0.06, 0.003, 0.01)
			mb.crystal(Transform3D(Basis.from_euler(Vector3(deg_to_rad(90.0), 0, 0)), c + Vector3(sx * 0.0045, 0.0, 0.0)), 0.04, 0.006, 6, Vector3(sx, 0, 0))
		var mag_piece := mb.finish("EvoMag")
		if mag_node != null:
			mag_piece.position = -G
			mag_node.add_child(mag_piece)
		else:
			kit.add_child(mag_piece)

	# --- Level 5: the animal head on the muzzle --------------------------------
	var head_top := 0.04
	if level >= 5:
		var rise_max := (S.y - M.y) + 0.012
		head_top = _head(b, animal, M, rise_max)

	# --- Level 6: ears / horns / wings / hood (flexing) ------------------------
	if level >= 6:
		_big_pieces(b, kit, flex, animal, crystal_mat, kit_mats, M, T, xw, zb, head_top, level)

	# --- Level 7: crown crystals, glowing core, tail blades --------------------
	if level >= 7:
		var hl: float = float(HEADS[animal]["len"])
		if animal == "kitsune":
			# Three fox-fire orbs circling the muzzle.
			var orbit := Node3D.new()
			orbit.position = Vector3(0, M.y, M.z + hl * 0.3)
			kit.add_child(orbit)
			for i in 3:
				var orb := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 0.014
				sm.height = 0.028
				sm.radial_segments = 10
				sm.rings = 5
				orb.mesh = sm
				orb.material_override = crystal_mat
				orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var ang := TAU * float(i) / 3.0
				orb.position = Vector3(cos(ang), sin(ang), 0.0) * 0.065
				orbit.add_child(orb)
			kit.set_meta("orbit", orbit)
		if animal == "reaper":
			# Two rings of glowing runes spinning in opposite directions around
			# the barrel.
			for r in 2:
				var rb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				var rad := 0.045 + r * 0.014
				var n := 12 + r * 4
				for k in n:
					var ang := TAU * float(k) / float(n)
					var d := Vector3(cos(ang), sin(ang), 0.0)
					rb.box("crystal" if k % 2 == 0 else "trim", Transform3D(Basis(Vector3(0, 0, 1), ang), d * rad), Vector3(0.006, 0.014 if k % 2 == 0 else 0.006, 0.004))
				var ring := rb.finish("Runes%d" % r)
				ring.position = Vector3(0, M.y, M.z - 0.015 + r * 0.035)
				kit.add_child(ring)
				var rr: Array = kit.get_meta("rune_rings", [])
				rr.append([ring, 1.0 if r == 0 else -1.4])
				kit.set_meta("rune_rings", rr)
		if animal == "seraph":
			# A spiked golden halo floats above the muzzle and slowly turns
			# (folds away when aiming, like the other tall pieces).
			var halo_node := _side_node(kit, flex, Vector3(0, M.y + head_top + 0.03, M.z + hl * 0.45), Vector3(1, 0, 0), 0.0)
			var hb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
			hb.ring("crystal", Transform3D.IDENTITY, 0.024, 0.005, 0.003, 28)
			hb.ring("trim", Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.002)), 0.028, 0.004, 0.004, 28)
			for k in 8:
				var ang := TAU * float(k) / 8.0
				var d := Vector3(cos(ang), sin(ang), 0.0)
				hb.crystal(Transform3D(Basis.looking_at(-d, Vector3(0, 0, 1)), d * 0.031), 0.012, 0.0016, 4)
			var halo := hb.finish("Halo")
			halo.rotation_degrees = Vector3(72, 0, 0)
			halo_node.add_child(halo)
			kit.set_meta("halo", halo)
		for sx in [-1.0, 1.0]:
			b.crystal(Transform3D(Basis.from_euler(Vector3(deg_to_rad(-60.0), deg_to_rad(sx * 25.0), 0)), Vector3(sx * 0.012, M.y + head_top * 0.85, M.z + hl * 0.55)), 0.03, 0.005)
			if sx > 0.0:
				b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(sx * (xw + 0.009), core_at.y - 0.004, core_at.z + 0.008)), 0.04, 0.011, 6, Vector3(sx, 0, 0))
		for i in 3:
			var ang := -20.0 - i * 18.0
			b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(ang), 0, 0)), Vector3(0, T.y + 0.01 - i * 0.012, zb - 0.01)), 0.07 - i * 0.012, 0.016, 0.004, -0.25)

	# Holographic receiver kill counter (first-person viewmodel, LV3+).
	if level >= 3 and optic != "":
		_build_counter(b, kit, th["a"], th["b"], Vector3(-xw - 0.007, T.y + 0.052, T.z + 0.004))

	var static_part := b.finish("EvoKitStatic")
	kit.add_child(static_part)
	# Themed sight (first-person only: third-person guns have no optic model).
	if optic != "":
		var opt := _optic(animal, th["a"], th["b"], S, optic, crystal_mat, kit_mats, sight_lift(glb) if optic == "red_dot" else 0.0)
		kit.add_child(opt)
		kit.set_meta("optic", opt)
	kit.set_meta("crystals", [crystal_mat])
	kit.set_meta("mats", kit_mats.values())
	kit.set_meta("flex", flex)
	glb.add_child(kit)
	return kit


## Floating Evo buddy: a glowing crystal heart inside a spinning ring, with
## the skin's own mark (wings, ears, horns, tails or fangs) on either side.
static func make_buddy(gun: String) -> Node3D:
	var th := Evo.theme(gun)
	var root := Node3D.new()
	root.name = "EvoBuddy"
	if th.is_empty():
		return root
	var animal := String(th["animal"])
	var crystal_mat := _crystal_mat(th["a"])
	var kmats := _all_mats(th["a"], true)
	var b := _Builder.new(STYLE.get(animal, STYLE["wolf"]), crystal_mat, kmats)
	b.crystal(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, -0.012, 0)), 0.028, 0.011, 6)
	b.crystal(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.012, 0)), 0.024, 0.011, 6)
	for sx in [-1.0, 1.0]:
		var side := Basis(Vector3.UP, sx * PI * 0.5)
		match animal:
			"seraph", "phoenix":
				for i in 3:
					b.blade("plate" if i > 0 else "trim", Transform3D(side * Basis(Vector3.RIGHT, deg_to_rad(-20.0 - i * 22.0)), Vector3(sx * 0.008, 0.004, 0)), 0.04 - i * 0.006, 0.01, 0.002, 0.25)
			"kitsune", "wolf":
				b.blade("plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-80.0), deg_to_rad(sx * 25.0), 0)), Vector3(sx * 0.008, 0.016, 0)), 0.022, 0.012, 0.003, 0.0)
			"dragon", "reaper":
				b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-45.0), deg_to_rad(sx * 35.0), 0)), Vector3(sx * 0.008, 0.014, 0)), 0.03, 0.008, 0.003, -0.4)
			_:
				b.blade("dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-120.0), deg_to_rad(sx * 30.0), 0)), Vector3(sx * 0.006, -0.008, 0)), 0.025, 0.006, 0.003, 0.3)
	root.add_child(b.finish("Body"))
	var rb := _Builder.new(STYLE.get(animal, STYLE["wolf"]), crystal_mat, kmats)
	rb.ring("trim", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), 0.026, 0.004, 0.003, 20)
	rb.ring("crystal", Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), 0.021, 0.002, 0.002, 20)
	var ring := rb.finish("Ring")
	ring.rotation_degrees = Vector3(20, 0, 15)
	root.add_child(ring)
	root.set_meta("ring", ring)
	root.set_meta("crystal", crystal_mat)
	# a faint trail of motes
	var tr := CPUParticles3D.new()
	tr.amount = 10
	tr.lifetime = 0.9
	tr.local_coords = false
	tr.gravity = Vector3(0, 0.15, 0)
	tr.initial_velocity_min = 0.0
	tr.initial_velocity_max = 0.03
	tr.scale_amount_min = 0.6
	var EvoFxS = load("res://game/evo/evo_fx.gd")
	tr.mesh = EvoFxS._quad(0.006, EvoFxS.glow_material())
	tr.color = (th["a"] as Color).lerp(Color.WHITE, 0.3)
	root.add_child(tr)
	return root


static func tick_buddy(buddy: Node3D, delta: float, surge: float) -> void:
	if buddy == null or not buddy.has_meta("ring"):
		return
	var ring: Node3D = buddy.get_meta("ring")
	ring.rotate_object_local(Vector3(0, 1, 0), delta * (2.0 + surge * 8.0))
	var cm: ShaderMaterial = buddy.get_meta("crystal")
	if cm != null:
		cm.set_shader_parameter("flare", surge)


## Removes any old kit from `glb` (and `mag_node`) and builds the one for `level`.
static func rebuild(gun: String, level: int, glb: Node3D, mag_node: Node3D = null, optic: String = "") -> Node3D:
	if glb != null:
		for c in glb.get_children():
			if c.name == "EvoKit":
				glb.remove_child(c)
				c.queue_free()
	if mag_node != null:
		for c in mag_node.get_children():
			if c.name == "EvoMag":
				mag_node.remove_child(c)
				c.queue_free()
	return build(gun, level, glb, mag_node, optic)


## 0..1: how far the flexing pieces are opened (reload / inspect flourish).
static func set_flex(kit: Node3D, amount: float) -> void:
	if kit == null or not is_instance_valid(kit):
		return
	for f: Dictionary in kit.get_meta("flex", []):
		var n: Node3D = f["node"]
		n.basis = Basis(f["axis"], deg_to_rad(float(f["angle"]) * amount))


## Hide the tall flexing pieces while aiming down sights, and dim the receiver counter.
static func set_ads(kit: Node3D, ads: bool) -> void:
	if kit == null or not is_instance_valid(kit):
		return
	for f: Dictionary in kit.get_meta("flex", []):
		var holder := (f["node"] as Node3D).get_parent() as Node3D
		holder.visible = not ads
	var lbl: Label3D = kit.get_meta("counter") if kit.has_meta("counter") else null
	if lbl != null and is_instance_valid(lbl):
		var c: Color = kit.get_meta("counter_col", Color.WHITE)
		lbl.modulate = Color(c.r, c.g, c.b, 0.2 if ads else 1.0)


static func set_flare(kit: Node3D, amount: float) -> void:
	if kit == null or not is_instance_valid(kit):
		return
	for m: ShaderMaterial in kit.get_meta("crystals", []):
		m.set_shader_parameter("flare", amount)
	for m: ShaderMaterial in kit.get_meta("mats", []):
		m.set_shader_parameter("flare", amount)


## Updates rotating energy core rings and reactive firing heat / killstreak glow.
static func tick(kit: Node3D, delta: float, spin_rate: float, heat: float, streak: float) -> void:
	if kit == null or not is_instance_valid(kit):
		return
	var tt := float(kit.get_meta("anim_t", 0.0)) + delta
	kit.set_meta("anim_t", tt)
	for e: Array in kit.get_meta("tails", []):
		if is_instance_valid(e[0]):
			var ph: float = e[1]
			(e[0] as Node3D).rotation_degrees = Vector3(sin(tt * 1.7 + ph) * 9.0, float(e[2]) + sin(tt * 1.3 + ph * 1.3) * 7.0, sin(tt * 2.1 + ph) * 5.0)
	var orb_n: Node3D = kit.get_meta("orbit") if kit.has_meta("orbit") else null
	if orb_n != null and is_instance_valid(orb_n):
		orb_n.rotate_object_local(Vector3(0, 0, 1), delta * (2.0 + spin_rate * 0.6))
		for c in orb_n.get_children():
			(c as Node3D).scale = Vector3.ONE * (0.85 + 0.3 * sin(tt * 6.0 + c.get_index() * 2.1))
	for e: Array in kit.get_meta("rune_rings", []):
		if is_instance_valid(e[0]):
			(e[0] as Node3D).rotate_object_local(Vector3(0, 0, 1), delta * float(e[1]) * (0.8 + spin_rate * 0.5))
	var br: Array = kit.get_meta("breathe", [])
	if not br.is_empty():
		var bt := float(kit.get_meta("breathe_t", 0.0)) + delta
		kit.set_meta("breathe_t", bt)
		for e: Array in br:
			if is_instance_valid(e[0]):
				(e[0] as Node3D).rotation.z = float(e[1]) * -(0.06 + 0.06 * sin(bt * 1.6))
	var opt: Node3D = kit.get_meta("optic") if kit.has_meta("optic") else null
	if opt != null and is_instance_valid(opt):
		for e: Array in opt.get_meta("anim", []):
			var n: Node3D = e[0]
			if not is_instance_valid(n):
				continue
			match String(e[1]):
				"spin":
					n.rotate_object_local(Vector3(0, 0, 1), delta * float(e[2]) * (0.8 + spin_rate * 0.25))
				"breathe":
					n.rotation.z = float(e[2]) * (0.05 + 0.06 * sin(tt * 1.6))
				"flicker":
					# Lightning: one bolt at a time, re-picked often, brighter while firing.
					var on := int(tt * (11.0 + heat * 20.0)) % 4
					for c in n.get_children():
						(c as Node3D).visible = c.get_index() == on
				"holo":
					var hm := (n as MeshInstance3D).material_override as ShaderMaterial
					if hm != null:
						hm.set_shader_parameter("surge", heat)
	var hl_n: Node3D = kit.get_meta("halo") if kit.has_meta("halo") else null
	if hl_n != null and is_instance_valid(hl_n):
		hl_n.rotate_object_local(Vector3(0, 0, 1), delta * 0.6)
	var gy: Array = kit.get_meta("gyro", [])
	if gy.size() == 3 and is_instance_valid(gy[0]):
		# Flywheel fast; gimbals slowly precess and nod.
		(gy[2] as Node3D).rotate_y(delta * spin_rate * 7.0)
		(gy[0] as Node3D).rotate_y(delta * spin_rate * 0.35)
		var inner := gy[1] as Node3D
		inner.set_meta("t", float(inner.get_meta("t", 0.0)) + delta * (0.6 + spin_rate * 0.25))
		inner.rotation.x = deg_to_rad(70.0) + sin(float(inner.get_meta("t"))) * 0.6
	var rings: Array = kit.get_meta("core_rings", [])
	if rings.size() >= 1 and is_instance_valid(rings[0]):
		(rings[0] as Node3D).rotate_z(delta * spin_rate)
	if rings.size() >= 2 and is_instance_valid(rings[1]):
		(rings[1] as Node3D).rotate_z(-delta * spin_rate * 1.45)
	var lbl: Label3D = kit.get_meta("counter") if kit.has_meta("counter") else null
	if lbl != null and is_instance_valid(lbl):
		lbl.scale = lbl.scale.lerp(Vector3.ONE, minf(1.0, delta * 10.0))
	for m: ShaderMaterial in kit.get_meta("crystals", []):
		m.set_shader_parameter("heat", heat)
		m.set_shader_parameter("streak", streak)
	for m: ShaderMaterial in kit.get_meta("mats", []):
		m.set_shader_parameter("heat", heat)
		m.set_shader_parameter("streak", streak)


## Updates the built-in holographic kill counter on the receiver.
static func set_kills(kit: Node3D, count: int, pulse: bool = false) -> void:
	if kit == null or not is_instance_valid(kit):
		return
	var lbl: Label3D = kit.get_meta("counter") if kit.has_meta("counter") else null
	if lbl == null or not is_instance_valid(lbl):
		return
	lbl.text = "%02d" % mini(maxi(count, 0), 99)
	if pulse:
		lbl.scale = Vector3.ONE * 1.42


# ==============================================================================
# Pieces
# ==============================================================================

## Head built around the barrel at the muzzle. Returns its top height above the barrel.
static func _head(b: _Builder, animal: String, M: Vector3, rise_max: float) -> float:
	var h: Dictionary = HEADS[animal]
	var hl: float = h["len"]
	var raw: Array = h["pts"]
	var top := 0.0
	for i in range(1, raw.size(), 2):
		top = maxf(top, float(raw[i]))
	var sy := minf(1.0, rise_max / top)
	var prof := PackedVector2Array()
	var prof_back := PackedVector2Array()
	for i in range(0, raw.size(), 2):
		prof.append(Vector2(float(raw[i]), float(raw[i + 1]) * sy))
		prof_back.append(Vector2(float(raw[i]) * 1.04 + 0.004, float(raw[i + 1]) * sy * 1.12))
	var base := Vector3(0, M.y, M.z + 0.004)
	var half_w := 0.019 if animal != "viper" else 0.024
	for sx in [-1.0, 1.0]:
		b.extrude("plate", Transform3D(Basis.IDENTITY, base + Vector3(sx * half_w, 0, 0)), prof, 0.005)
		b.extrude("dark", Transform3D(Basis.IDENTITY, base + Vector3(sx * (half_w - 0.003), 0, 0)), prof_back, 0.004)
		if animal == "seraph":
			continue
		# Eyes.
		var eye := base + Vector3(sx * (half_w + 0.0025), top * sy * 0.5, hl * 0.5)
		b.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 12.0), 0)), eye), 0.024 if animal != "viper" else 0.018, 0.0055)
		# Gold brow / cheek line.
		b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-8.0), deg_to_rad(sx * 4.0), 0)), eye + Vector3(sx * 0.001, 0.008, 0.006)), hl * 0.55, 0.007, 0.003, 0.1)
	if animal == "seraph":
		# Glowing halo around the muzzle, set in a gold ring.
		var hc := base + Vector3(0, top * sy * 0.15, 0.012)
		b.ring("crystal", Transform3D(Basis.IDENTITY, hc), 0.027, 0.006, 0.004, 24)
		b.ring("trim", Transform3D(Basis.IDENTITY, hc + Vector3(0, 0, 0.003)), 0.032, 0.004, 0.005, 24)
		# Small feathered fins swept back along each side of the shroud.
		for sx in [-1.0, 1.0]:
			for i in 3:
				b.blade("trim" if i == 0 else "plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-14.0 + i * 12.0), deg_to_rad(sx * 7.0), 0)), base + Vector3(sx * (half_w + 0.004 + i * 0.001), top * sy * (0.55 - i * 0.4), hl * 0.25)), hl * (0.85 - i * 0.12), 0.012, 0.003, 0.18)
	# Cheek fur / scales sweeping back past the head.
	for sx in ([] if animal == "seraph" else [-1.0, 1.0]):
		for i in 2:
			b.blade("trim" if i == 0 else "dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-6.0 + i * 16.0), deg_to_rad(sx * 8.0), 0)), base + Vector3(sx * (half_w + 0.004), top * sy * (0.1 - i * 0.5), hl * 0.45)), hl * 0.8, 0.012, 0.003, 0.12)
	# Top ridge plates following the profile.
	var n := 5
	for i in n:
		var u0 := hl * float(i) / n
		var u1 := hl * float(i + 1) / n
		var v0 := _profile_top(prof, u0)
		var v1 := _profile_top(prof, u1)
		var ang := atan2(v1 - v0, u1 - u0)
		var c := base + Vector3(0, (v0 + v1) * 0.5 + 0.002, (u0 + u1) * 0.5)
		b.box("dark" if i % 2 == 0 else "trim", Transform3D(Basis.from_euler(Vector3(ang, 0, 0)), c), Vector3(half_w * 2.0 + 0.006, 0.004, (u1 - u0) * 1.05))
	# Jaw extras.
	match animal:
		"wolf", "dragon":
			for i in 3:
				for sx in [-1.0, 1.0]:
					var tp := base + Vector3(sx * (0.006 + i * 0.004), -0.012 * sy, 0.01 + i * 0.012)
					b.crystal_mat_key("plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(90.0), 0, 0)), tp), 0.012, 0.0022, 4)
		"viper":
			for sx in [-1.0, 1.0]:
				b.crystal(Transform3D(Basis.from_euler(Vector3(deg_to_rad(80.0), 0, 0)), base + Vector3(sx * 0.008, -0.014, 0.012)), 0.03, 0.0035)
		"phoenix":
			b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(4.0), 0, 0)), base + Vector3(0, -0.002, 0.0)), 0.05, 0.01, 0.006, 0.0)
	return top * sy


## Level 6 sculpts. Each side is its own node so it can flex open.
static func _big_pieces(_b_static: _Builder, kit: Node3D, flex: Array, animal: String, crystal_mat: ShaderMaterial,
		kit_mats: Dictionary, M: Vector3, T: Vector3, xw: float, zb: float, head_top: float, level: int) -> void:
	var hl: float = float(HEADS[animal]["len"])
	# Tall pieces on top of the head (ears, horns, crest) fold away when aiming
	# down sights so they never block the view.
	var b := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	var top_node := _side_node(kit, flex, Vector3.ZERO, Vector3(1, 0, 0), 0.0)
	var head_back := M.z + 0.004 + hl
	match animal:
		"wolf":
			for sx in [-1.0, 1.0]:
				# Ears: swept back from the top of the head.
				b.blade("dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-55.0), deg_to_rad(sx * 18.0), 0)), Vector3(sx * 0.012, M.y + head_top * 0.9, head_back - 0.03)), 0.05, 0.02, 0.004, 0.15)
				b.blade("plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-55.0), deg_to_rad(sx * 18.0), 0)), Vector3(sx * 0.0135, M.y + head_top * 0.9 + 0.002, head_back - 0.028)), 0.036, 0.011, 0.004, 0.15)
				# Mane: blades sweeping back along the gun, flaring out on reloads.
				var mane := _side_node(kit, flex, Vector3(sx * (xw + 0.006), M.y + 0.012, head_back), Vector3(0, 0, 1), sx * -28.0)
				var mb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				for i in 4:
					var key := "trim" if i % 2 == 0 else "dark"
					mb.blade(key, Transform3D(Basis.from_euler(Vector3(deg_to_rad(-6.0 + i * 9.0), deg_to_rad(sx * 6.0), 0)), Vector3(0, 0.012 - i * 0.01, 0)), 0.12 - i * 0.015, 0.016, 0.004, 0.18)
				mane.add_child(mb.finish("Mane"))
		"dragon":
			for sx in [-1.0, 1.0]:
				b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-25.0), deg_to_rad(sx * 22.0), 0)), Vector3(sx * 0.014, M.y + head_top * 0.85, head_back - 0.04)), 0.08, 0.014, 0.005, 0.35)
				b.blade("dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-12.0), deg_to_rad(sx * 30.0), 0)), Vector3(sx * 0.018, M.y + head_top * 0.5, head_back - 0.02)), 0.05, 0.01, 0.004, 0.25)
				# Wings on the receiver.
				var wing := _side_node(kit, flex, Vector3(sx * (xw + 0.006), T.y + 0.06, T.z - 0.06), Vector3(0, 0, 1), sx * -24.0)
				var wb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				for i in 4:
					var key := "trim" if i == 0 else ("plate" if i % 2 == 1 else "dark")
					wb.blade(key, Transform3D(Basis.from_euler(Vector3(deg_to_rad(-35.0 + i * 14.0), deg_to_rad(sx * 14.0), deg_to_rad(sx * -10.0))), Vector3(0, 0, i * 0.004)), 0.15 - i * 0.022, 0.024 - i * 0.003, 0.004, 0.3)
				wb.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(sx * 0.004, 0.0, 0.0)), 0.026, 0.008)
				wing.add_child(wb.finish("Wing"))
		"kitsune":
			# Nine glowing fox tails fanned out behind the stock. Each one sways
			# on its own (tick) and they flare wide on reloads and inspects.
			var tails: Array = []
			var an: Dictionary = kit.get_meta("anchors", {})
			var st: Vector3 = an.get("Evo_Stock", Vector3(0, T.y + 0.05, zb - 0.03))
			for i in 5:
				var u := float(i) / 4.0
				var fan := lerpf(-75.0, 75.0, u)
				var root := Vector3(0, st.y + 0.01, st.z + 0.02)
				var tail := _side_node(kit, flex, root, Vector3(0, 1, 0), fan * 0.35)
				tail.get_parent().rotation_degrees.y = fan
				# A plump tail: a chain of tapered pearl segments curling up and
				# back, a black band, and a glowing fox-fire tip.
				var seg_mat: Material = mat("pearl")
				var p := Vector3.ZERO
				var dir := Vector3(0, 0.15, 1).normalized()
				for j in 14:
					var t := float(j) / 13.0
					var seg := MeshInstance3D.new()
					var sm := SphereMesh.new()
					var r := (0.014 + 0.016 * sin(t * PI * 0.8)) * (1.0 - t * 0.35)
					sm.radius = r
					sm.height = r * 2.0
					sm.radial_segments = 10
					sm.rings = 5
					seg.mesh = sm
					seg.material_override = crystal_mat if j >= 11 else seg_mat
					seg.scale = Vector3(1.0, 1.0, 1.9)
					seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					seg.position = p
					seg.basis = Basis.looking_at(-dir, Vector3.UP) * Basis.from_scale(Vector3(1.0, 1.0, 1.9))
					tail.add_child(seg)
					p += dir * r * 1.5
					dir = (Basis(Vector3.RIGHT, deg_to_rad(-7.5)) * dir).normalized()
				if kit.get_meta("first_person", false):
					tail.get_parent().scale = Vector3.ONE * 0.32   # right beside the camera
				tails.append([tail.get_parent(), float(i) * 0.7, fan])
			kit.set_meta("tails", tails)
			for sx in [-1.0, 1.0]:
				# tall pointed ears
				b.blade("plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-75.0), deg_to_rad(sx * 18.0), 0)), Vector3(sx * 0.012, M.y + head_top * 0.9, M.z + 0.085)), 0.045, 0.02, 0.004, 0.05)
				b.blade("crystal", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-75.0), deg_to_rad(sx * 18.0), 0)), Vector3(sx * 0.0135, M.y + head_top * 0.9 + 0.002, M.z + 0.086)), 0.035, 0.01, 0.004, 0.05)
		"reaper":
			# A scythe blade folded under the barrel that swings down on reloads
			# and inspects, and spectral rib blades along both sides.
			var an2: Dictionary = kit.get_meta("anchors", {})
			var pl: Vector3 = an2.get("Evo_Plates", Vector3(0, M.y - 0.02, lerpf(M.z, T.z, 0.5)))
			var hinge := _side_node(kit, flex, Vector3(0, pl.y - 0.04, pl.z + 0.06), Vector3(1, 0, 0), 55.0)
			var sb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
			sb.blade("trim", Transform3D(Basis(Vector3.RIGHT, deg_to_rad(170.0)), Vector3.ZERO), 0.27, 0.045, 0.004, -0.5)
			sb.blade("crystal", Transform3D(Basis(Vector3.RIGHT, deg_to_rad(170.0)), Vector3(0, -0.005, 0.0)), 0.25, 0.012, 0.005, -0.5)
			sb.blade("dark", Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-10.0)), Vector3(0, 0, -0.004)), 0.05, 0.016, 0.006, 0.0)
			hinge.add_child(sb.finish("Scythe"))
			for sx in [-1.0, 1.0]:
				for i in 4:
					var z := pl.z + 0.07 - i * 0.03
					b.blade("dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-200.0), deg_to_rad(sx * 70.0), 0)), Vector3(sx * (xw + 0.004), pl.y + 0.03, z)), 0.06 - i * 0.008, 0.01, 0.003, 0.35)
				# horns on the skull
				b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-40.0), deg_to_rad(sx * 30.0), 0)), Vector3(sx * 0.014, M.y + head_top * 0.9, M.z + 0.07)), 0.05, 0.012, 0.004, -0.4)
		"seraph":
			# Angel wings rising from the rear of the gun: pearl primaries, gold
			# coverts and a black leading edge. They breathe slowly all the time
			# and spread wide on reloads and inspects.
			var an: Dictionary = kit.get_meta("anchors", {})
			var mt: Vector3 = an.get("Evo_MagTop", Vector3(0, T.y + 0.09, T.z))
			var breathe: Array = []
			for sx in [-1.0, 1.0]:
				var root := Vector3(sx * (xw + 0.004), mt.y + 0.004, mt.z + 0.11)
				var wing := _side_node(kit, flex, root, Vector3(0, 0, 1), sx * -26.0)
				if kit.get_meta("first_person", false):
					# First person: the wings sit right beside the camera, so
					# they are smaller and lean further out.
					wing.get_parent().scale = Vector3.ONE * 0.42
				breathe.append([wing.get_parent(), sx])
				var wb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				var tilt := Basis(Vector3.UP, deg_to_rad(sx * 10.0))
				# Wing arm (leading edge) rising up and back, in gold and black.
				var arm_ang := deg_to_rad(-52.0)
				var arm_len := 0.13
				var arm_dir := Basis(Vector3.RIGHT, arm_ang) * Vector3(0, 0, 1)
				wb.blade("trim", Transform3D(tilt * Basis(Vector3.RIGHT, arm_ang), Vector3.ZERO), arm_len, 0.016, 0.005, -0.08)
				wb.blade("dark", Transform3D(tilt * Basis(Vector3.RIGHT, arm_ang), Vector3(sx * -0.002, 0.004, -0.002)), arm_len * 0.9, 0.008, 0.004, -0.08)
				# Flight feathers hang back from the arm, longest at the tip;
				# a row of shorter gold coverts lies over their roots.
				var nf := 8
				for k in nf:
					var t := float(k) / float(nf - 1)
					var at := tilt * (arm_dir * arm_len * (0.12 + 0.88 * t))
					var fang := deg_to_rad(lerpf(28.0, -18.0, t))
					wb.blade("plate", Transform3D(tilt * Basis(Vector3.RIGHT, fang), at + Vector3(sx * 0.0007 * k, 0, 0)), lerpf(0.055, 0.12, t), 0.02, 0.0025, -0.12)
					if k % 2 == 0:
						wb.blade("trim", Transform3D(tilt * Basis(Vector3.RIGHT, fang - 0.1), at + Vector3(sx * 0.004, 0.002, 0)), lerpf(0.03, 0.05, t), 0.016, 0.0025, -0.1)
				wb.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(sx * 0.008, 0.004, -0.01)), 0.026, 0.008)
				wing.add_child(wb.finish("Wing"))
			kit.set_meta("breathe", breathe)
		"viper":
			for sx in [-1.0, 1.0]:
				# Hood: big fanned plates that open like a cobra's hood.
				# Starts right behind the head and ends in front of the gyro core.
				var hood := _side_node(kit, flex, Vector3(sx * (xw + 0.004), M.y + 0.004, lerpf(M.z, T.z, 0.34)), Vector3(0, 1, 0), sx * 32.0)
				var hb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				var oval := PackedVector2Array()
				for i in 20:
					var t := TAU * float(i) / 20.0
					oval.append(Vector2(cos(t) * 0.038 + 0.04, sin(t) * 0.024 + (0.008 if cos(t) > 0 else 0.0)))
				hb.extrude("plate", Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 6.0), 0)), Vector3(sx * 0.006, 0, 0)), oval, 0.004)
				var rim := PackedVector2Array()
				for p in oval:
					rim.append(Vector2(0.04 + (p.x - 0.04) * 1.14, p.y * 1.18))
				hb.extrude("trim", Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 6.0), 0)), Vector3(sx * 0.003, 0, 0)), rim, 0.003)
				for i in 3:
					hb.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(sx * 0.009, 0.012 - i * 0.01, 0.03 + i * 0.022)), 0.014, 0.005)
				for i in 4:
					hb.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-30.0 + i * 20.0), 0, 0)), Vector3(sx * 0.0085, 0, 0.02)), 0.06, 0.004, 0.002, 0.0)
				hood.add_child(hb.finish("Hood"))
				# Scale plates along the stock.
				for i in 4:
					b.box("trim" if i % 2 == 0 else "dark", Transform3D(Basis.from_euler(Vector3(0, 0, deg_to_rad(sx * 8.0))), Vector3(sx * (xw + 0.004), T.y + 0.035, T.z + 0.05 + i * 0.03)), Vector3(0.004, 0.022, 0.024))
		_:
			# Crest feathers on the head.
			for i in 3:
				b.blade("trim" if i != 1 else "plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-40.0 - i * 12.0), 0, 0)), Vector3(0, M.y + head_top * 0.9, head_back - 0.05 + i * 0.012)), 0.06 - i * 0.008, 0.012, 0.004, 0.3)
			# Feather blades along the barrel's underside.
			for i in 4:
				b.blade("plate" if i % 2 == 0 else "trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(25.0 + i * 4.0), 0, 0)), Vector3(0, M.y - 0.02, M.z + 0.08 + i * 0.03)), 0.07, 0.012, 0.004, -0.2)
			# Wings on the stock.
			for sx in [-1.0, 1.0]:
				var wing := _side_node(kit, flex, Vector3(sx * (xw + 0.006), T.y + 0.05, T.z + 0.06), Vector3(0, 0, 1), sx * -22.0)
				var wb := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
				for i in 5:
					var key := "plate" if i % 2 == 0 else "trim"
					wb.blade(key, Transform3D(Basis.from_euler(Vector3(deg_to_rad(-50.0 + i * 13.0), deg_to_rad(sx * 10.0), deg_to_rad(sx * -12.0))), Vector3(0, 0, i * 0.006)), 0.16 - i * 0.02, 0.02, 0.004, 0.25)
				wb.crystal(Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(sx * 90.0), 0)), Vector3(sx * 0.004, 0.0, 0.0)), 0.028, 0.008)
				wing.add_child(wb.finish("Wing"))


	top_node.add_child(b.finish("Top"))


## Gyro core: a big working gyroscope in a machined housing on the left side
## of the receiver, on every Evo gun. A round window with a bolted bezel and a
## glass cover; inside, an outer gimbal (turns on two pins top and bottom), an
## inner gimbal (turns on two pins left and right) and a fast flywheel with a
## caged energy orb at its hub. tick() spins it like a real gyroscope: the
## flywheel fast, the gimbals slowly precessing; all faster while firing.
## Higher levels add gold accents (LV5) and crystal points on the bezel (LV7).
static func _build_core(kit: Node3D, animal: String, crystal_mat: ShaderMaterial, kit_mats: Dictionary, pos: Vector3, level: int, R: float) -> void:
	var core := Node3D.new()
	core.name = "EvoCore"
	core.position = pos
	core.rotation_degrees = Vector3(0.0, -90.0, 0.0)   # local +Z points out of the gun's left side
	kit.add_child(core)
	var acc := "trim" if level >= 5 else "silver"
	var zc := R * 0.5            # gimbal centre, half sunk into the window
	var zf := R * 1.0            # front face of the bezel
	var up := Basis(Vector3.RIGHT, PI * 0.5)       # turns a Z-axis tube to the Y axis
	var side := Basis(Vector3.UP, PI * 0.5)        # turns a Z-axis tube to the X axis

	# --- Housing: window well, bezel with bolts, glass, pivot pins ----------
	var bf := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	bf.tube("black", Transform3D(Basis.IDENTITY, Vector3(0, 0, zf * 0.5)), R * 1.2, zf, 24)
	bf.ring("black", Transform3D(Basis.IDENTITY, Vector3(0, 0, zf)), R * 1.36, R * 0.34, R * 0.22, 24)
	bf.ring(acc, Transform3D(Basis.IDENTITY, Vector3(0, 0, zf + R * 0.11)), R * 1.36, R * 0.12, R * 0.05, 24)
	bf.ring("dark", Transform3D(Basis.IDENTITY, Vector3(0, 0, zf + R * 0.02)), R * 1.21, R * 0.06, R * 0.24, 24)
	for k in 8:
		var a := TAU * (float(k) + 0.5) / 8.0
		bf.tube("silver", Transform3D(Basis.IDENTITY, Vector3(cos(a), sin(a), 0.0) * R * 1.47 + Vector3(0, 0, zf + R * 0.08)), R * 0.07, R * 0.12, 6)
	# Energy glow inside the well: a crystal lip near the floor.
	bf.ring("crystal", Transform3D(Basis.IDENTITY, Vector3(0, 0, R * 0.08)), R * 1.08, R * 0.16, R * 0.06, 24)
	bf.ring("crystal", Transform3D(Basis.IDENTITY, Vector3(0, 0, R * 0.08)), R * 0.45, R * 0.1, R * 0.05, 16)
	# Pivot pins for the outer gimbal (top and bottom of the well).
	for sy in [-1.0, 1.0]:
		bf.tube("silver", Transform3D(up, Vector3(0, sy * R * 1.06, zc)), R * 0.07, R * 0.26, 8)
		bf.tube(acc, Transform3D(up, Vector3(0, sy * R * 1.17, zc)), R * 0.12, R * 0.06, 10)
	if level >= 7:
		for k in 4:
			var a := TAU * (float(k) + 0.5) / 4.0
			var d := Vector3(cos(a), sin(a), 0.0)
			bf.crystal(Transform3D(Basis.looking_at(-d, Vector3(0, 0, 1)), d * R * 1.62 + Vector3(0, 0, zf)), R * 0.7, R * 0.16, 4)
	core.add_child(bf.finish("CoreFrame"))
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = R * 1.2
	gm.bottom_radius = R * 1.2
	gm.height = R * 0.02
	gm.radial_segments = 24
	gm.rings = 1
	glass.mesh = gm
	glass.rotation_degrees = Vector3(90, 0, 0)
	glass.position = Vector3(0, 0, zf + R * 0.04)
	var glm := StandardMaterial3D.new()
	glm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glm.albedo_color = Color(0.75, 0.85, 1.0, 0.1)
	glm.metallic_specular = 1.0
	glm.roughness = 0.05
	glass.material_override = glm
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(glass)

	# --- Outer gimbal: spins on the vertical (Y) pins -------------------------
	var outer := Node3D.new()
	outer.name = "GimbalOuter"
	outer.position = Vector3(0, 0, zc)
	core.add_child(outer)
	var bo := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	bo.ring("dark", Transform3D.IDENTITY, R * 0.98, R * 0.14, R * 0.2, 24)
	for sx in [-1.0, 1.0]:
		bo.tube("silver", Transform3D(side, Vector3(sx * R * 0.86, 0, 0)), R * 0.06, R * 0.22, 8)   # pins for the inner gimbal
		bo.tube(acc, Transform3D(side, Vector3(sx * R * 0.92, 0, 0)), R * 0.1, R * 0.07, 10)
	for sy in [-1.0, 1.0]:
		bo.tube(acc, Transform3D(up, Vector3(0, sy * R * 0.94, 0)), R * 0.1, R * 0.08, 10)
	outer.add_child(bo.finish("Ring"))

	# --- Inner gimbal: spins on the horizontal (X) pins -----------------------
	var inner := Node3D.new()
	inner.name = "GimbalInner"
	inner.rotation_degrees = Vector3(70, 0, 0)
	outer.add_child(inner)
	var bi := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	bi.ring(acc, Transform3D.IDENTITY, R * 0.78, R * 0.12, R * 0.16, 22)
	for sy in [-1.0, 1.0]:
		bi.tube("silver", Transform3D(up, Vector3(0, sy * R * 0.66, 0)), R * 0.05, R * 0.2, 8)    # flywheel axle
	inner.add_child(bi.finish("Ring"))

	# --- Flywheel with the caged energy orb at its hub ---------------------------
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	inner.add_child(rotor)
	var br := _Builder.new(STYLE[animal], crystal_mat, kit_mats)
	# Flywheel: heavy rim and spokes in the X-Z plane, spinning around Y.
	br.ring("black", Transform3D(up, Vector3.ZERO), R * 0.6, R * 0.16, R * 0.12, 22)
	br.ring(acc, Transform3D(up, Vector3(0, R * 0.065, 0)), R * 0.6, R * 0.06, R * 0.02, 22)
	for k in 6:
		var a := TAU * float(k) / 6.0
		var d := Vector3(cos(a), 0.0, sin(a))
		br.tube("silver", Transform3D(Basis.looking_at(d, Vector3.UP), d * R * 0.42), R * 0.04, R * 0.3, 6)
	# Cage around the orb: two crossed bands.
	br.ring("silver", Transform3D.IDENTITY, R * 0.4, R * 0.05, R * 0.05, 16)
	br.ring("silver", Transform3D(side, Vector3.ZERO), R * 0.4, R * 0.05, R * 0.05, 16)
	rotor.add_child(br.finish("Flywheel"))
	var orb := MeshInstance3D.new()
	var om := SphereMesh.new()
	om.radius = R * 0.34
	om.height = R * 0.68
	om.radial_segments = 16
	om.rings = 8
	orb.mesh = om
	orb.material_override = crystal_mat
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rotor.add_child(orb)
	var halo := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = R * 0.5
	hm.height = R * 1.0
	hm.radial_segments = 12
	hm.rings = 6
	halo.mesh = hm
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.albedo_color = Color(_glow.r, _glow.g, _glow.b, 0.3)
	hmat.rim_enabled = false
	hmat.disable_receive_shadows = true
	halo.material_override = hmat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(halo)
	halo.position = Vector3(0, 0, zc)
	# Glow on the floor of the well.
	var floor_g := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(R * 2.3, R * 2.3)
	floor_g.mesh = fq
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var gg := Gradient.new()
	gg.set_color(0, Color(_glow.r, _glow.g, _glow.b, 0.9))
	gg.set_color(1, Color(_glow.r, _glow.g, _glow.b, 0.0))
	gt.gradient = gg
	gt.width = 64
	gt.height = 64
	fmat.albedo_texture = gt
	floor_g.material_override = fmat
	floor_g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_g.position = Vector3(0, 0, R * 0.06)
	core.add_child(floor_g)

	kit.set_meta("core_rings", [])
	kit.set_meta("gyro", [outer, inner, rotor])


## Built-in holographic kill counter on the receiver left side (first-person viewmodel, LV3+).
static func _build_counter(b: _Builder, kit: Node3D, col_a: Color, col_b: Color, pos: Vector3) -> void:
	var panel_rot := Basis.from_euler(Vector3(0.0, deg_to_rad(12.0), 0.0))
	b.box("dark", Transform3D(panel_rot, pos), Vector3(0.0035, 0.015, 0.028))
	b.box("trim", Transform3D(panel_rot, pos + Vector3(0.001, 0.0075, 0.0)), Vector3(0.004, 0.0022, 0.03))
	b.box("trim", Transform3D(panel_rot, pos + Vector3(0.001, -0.0075, 0.0)), Vector3(0.004, 0.0022, 0.03))
	var lbl := Label3D.new()
	lbl.name = "KillCounter"
	lbl.text = "00"
	var font_res := load("res://assets/fonts/Rajdhani-Bold.ttf")
	if font_res is Font:
		lbl.font = font_res
	lbl.font_size = 38
	lbl.pixel_size = 0.00034
	lbl.shaded = false
	lbl.double_sided = false
	lbl.no_depth_test = false
	lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glow_col := col_b.lerp(Color.WHITE, 0.35)
	lbl.modulate = glow_col
	lbl.outline_modulate = col_a.darkened(0.55)
	lbl.outline_size = 5
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.position = pos + Vector3(-0.0028, 0.0, 0.0)
	lbl.rotation_degrees = Vector3(0.0, -78.0, 0.0)
	kit.add_child(lbl)
	kit.set_meta("counter", lbl)
	kit.set_meta("counter_col", glow_col)
	# Ammo readout under it (updated by the weapon system).
	b.box("dark", Transform3D(panel_rot, pos + Vector3(0, -0.019, 0)), Vector3(0.0035, 0.012, 0.028))
	var am := lbl.duplicate() as Label3D
	am.name = "AmmoCounter"
	am.text = "--"
	am.font_size = 30
	am.modulate = col_a.lerp(Color.WHITE, 0.45)
	am.position = pos + Vector3(-0.0028, -0.019, 0.0)
	kit.add_child(am)
	kit.set_meta("ammo_counter", am)


## Themed sight for a skin. No two themes share a shape, and none is a box
## with glass in it: each is an open frame around a round window, with the
## theme's bulk kept low or at the back so the view stays clear.
##   wolf     open silver ring, wolf ears and a lightning arc between the tips
##   dragon   lower-jaw crescent with teeth holding a molten lens, swept horns
##   viper    a snake coiled round the window, head and fangs on top
##   phoenix  ice disc held between two feather prongs (scope: frost crown)
##   seraph   upright golden halo with a crown and feather wing brackets
##   kitsune  no glass: a hologram projected from two fox ears, nine-tail ammo meter
##   reaper   open scythe-blade crescent at the front, a skull at the back
##   lava     broken molten ring with drips
## `S` is the scope rail point in .glb space.
static func _optic(animal: String, a: Color, bcol: Color, S: Vector3, optic: String, crystal_mat: ShaderMaterial, kit_mats: Dictionary, lift: float = 0.0) -> Node3D:
	var b := _Builder.new(STYLE.get(animal, STYLE["wolf"]), crystal_mat, kit_mats)
	var root := Node3D.new()
	root.name = "EvoOptic"
	var anim: Array = []
	var glow_col := bcol.lerp(a, 0.35)
	if optic == "red_dot":
		var o := Vector3(0, S.y + 0.029 + lift, S.z - 0.01)
		var R := 0.0205                 # clear window radius
		var zf := o.z - 0.012           # front frame plane (lens plane)
		var foot := S.y + lift          # rail top
		if lift > 0.002:
			# Sculpted riser (tapers towards the top) instead of a block.
			b.extrude("dark", Transform3D(Basis.IDENTITY, Vector3.ZERO), PackedVector2Array([Vector2(o.z - 0.024, S.y), Vector2(o.z + 0.02, S.y), Vector2(o.z + 0.012, foot), Vector2(o.z - 0.016, foot)]), 0.013)
			b.extrude("trim", Transform3D(Basis.IDENTITY, Vector3.ZERO), PackedVector2Array([Vector2(o.z - 0.02, S.y + lift * 0.35), Vector2(o.z + 0.016, S.y + lift * 0.35), Vector2(o.z + 0.013, S.y + lift * 0.6), Vector2(o.z - 0.017, S.y + lift * 0.6)]), 0.0145)
		var lens_tint := a
		var lens_on := true
		match animal:
			"wolf":
				# Open ring (gap at the top, where the lightning jumps).
				b.arc("trim", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf)), R + 0.0016, 0.0032, 0.006, deg_to_rad(-55.0), deg_to_rad(235.0), 30)
				b.arc("dark", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf + 0.004)), R + 0.003, 0.002, 0.004, deg_to_rad(-55.0), deg_to_rad(235.0), 30)
				for sx in [-1.0, 1.0]:
					# Tall wolf ears rising from either side of the gap.
					var base0 := Vector2(sx * (R + 0.004), 0.006)
					var base1 := Vector2(sx * (R * 0.45), R + 0.002)
					var tip := Vector2(sx * (R + 0.006), R + 0.026)
					b.extrude("plate", Transform3D(FRONT, Vector3(0, o.y, zf + 0.001)), PackedVector2Array([base0, tip, base1]), 0.004)
					var c := (base0 + base1 + tip) / 3.0
					b.extrude("trim", Transform3D(FRONT, Vector3(0, o.y, zf - 0.0015)), PackedVector2Array([c + (base0 - c) * 0.55, c + (tip - c) * 0.62, c + (base1 - c) * 0.55]), 0.0015)
					# Fangs on the jaw under the window.
					b.blade("trim", Transform3D(_front_dir(Vector2(-sx * 0.25, 1.0)), Vector3(sx * 0.008, o.y - R - 0.0075, zf)), 0.008, 0.0035, 0.002, 0.0)
				# Jaw: a crescent of silver under the window.
				b.extrude("dark", Transform3D(FRONT, Vector3(0, o.y, zf + 0.002)), _crescent(R + 0.004, 200.0, 340.0, 0.003, 0.0075), 0.006)
				# Lightning arcing between the ear tips (three flickering variants).
				var arcs := Node3D.new()
				arcs.name = "Lightning"
				for v in 3:
					arcs.add_child(_zigzag(Vector3(-(R + 0.004), o.y + R + 0.016, zf - 0.0005), Vector3(R + 0.004, o.y + R + 0.016, zf - 0.0005), 7, 0.0055, 0.0011, glow_col, 1000 + v))
				root.add_child(arcs)
				anim.append([arcs, "flicker", 0.0])
				lens_tint = a.lerp(Color(0.6, 0.85, 1.0), 0.5)
			"dragon":
				# Lower jaw: thick crimson crescent, gold lip, top left open.
				b.extrude("plate", Transform3D(FRONT, Vector3(0, o.y, zf + 0.002)), _crescent(R + 0.0045, 185.0, 355.0, 0.0025, 0.0095), 0.008)
				b.arc("trim", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf - 0.0025)), R + 0.0012, 0.0016, 0.003, deg_to_rad(190.0), deg_to_rad(350.0), 22)
				# Two long teeth at the jaw ends hold the lens.
				for sx in [-1.0, 1.0]:
					b.blade("trim", Transform3D(_front_dir(Vector2(-sx * 0.35, 1.0)), Vector3(sx * (R + 0.003), o.y - 0.002, zf - 0.001)), 0.016, 0.005, 0.003, 0.1)
					# Horns sweep up and back over the shooter's line, well outside the window.
					b.blade("dark", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-14.0), deg_to_rad(sx * 30.0), 0)), Vector3(sx * (R + 0.007), o.y + 0.002, zf + 0.004)), 0.032, 0.007, 0.0035, 0.3)
					b.blade("trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-6.0), deg_to_rad(sx * 40.0), 0)), Vector3(sx * (R + 0.008), o.y - 0.005, zf + 0.006)), 0.022, 0.005, 0.003, 0.25)
				# Small teeth along the jaw, outside the window edge.
				for i in 5:
					var ang := deg_to_rad(215.0 + i * 27.5)
					var d := Vector2(cos(ang), sin(ang))
					b.crystal_mat_key("trim", Transform3D(_front_dir(d), Vector3(d.x * (R + 0.0025), o.y + d.y * (R + 0.0025), zf - 0.002)), 0.0045, 0.0013, 4)
				# Ember gem on the chin.
				b.crystal(Transform3D(Basis.IDENTITY, Vector3(0, o.y - R - 0.008, zf - 0.004)), 0.008, 0.003, 6)
				lens_tint = Color(1.0, 0.45, 0.1)
			"viper":
				# A snake coiled one and a quarter turns round the window.
				var segs := 14
				var turns := 1.2
				for i in segs:
					var t0 := float(i) / segs
					var t1 := float(i + 1) / segs
					var a0 := 90.0 - t0 * turns * 360.0
					var a1 := 90.0 - t1 * turns * 360.0
					var r0 := R + 0.003 + t0 * 0.0075
					var w0 := 0.0055 * (1.0 - t0 * 0.6)
					var w1 := 0.0055 * (1.0 - t1 * 0.6)
					b.extrude("plate" if i % 2 == 0 else "dark", Transform3D(FRONT, Vector3(0, o.y, zf + 0.001 + t0 * 0.003)), _crescent_r(r0, r0 + 0.0075 / segs, a1, a0, w1, w0), 0.006 - t0 * 0.002)
				# Head on top, tilted down at the window, with fangs.
				var hp := Vector2(0.0, R + 0.0095)
				var head := PackedVector2Array([hp + Vector2(-0.011, 0.002), hp + Vector2(-0.006, 0.009), hp + Vector2(0.006, 0.009), hp + Vector2(0.011, 0.002), hp + Vector2(0.004, -0.006), hp + Vector2(-0.004, -0.006)])
				b.extrude("plate", Transform3D(FRONT, Vector3(0, o.y, zf - 0.001)), head, 0.008)
				b.extrude("dark", Transform3D(FRONT, Vector3(0, o.y, zf - 0.0055)), _inset_poly(head, 0.0025), 0.0015)
				for sx in [-1.0, 1.0]:
					b.blade("trim", Transform3D(_front_dir(Vector2(-sx * 0.15, -1.0)), Vector3(sx * 0.0035, o.y + R + 0.0045, zf - 0.003)), 0.0065, 0.0022, 0.0015, 0.0)
					b.crystal(Transform3D(Basis.IDENTITY, Vector3(sx * 0.0045, o.y + R + 0.013, zf - 0.006)), 0.004, 0.0016, 5)
				lens_tint = Color(0.35, 1.0, 0.45)
			"phoenix":
				# Clear ice disc held between two feather prongs.
				b.ring("dark", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf)), R + 0.0015, 0.0025, 0.005, 30)
				for sx in [-1.0, 1.0]:
					for i in 3:
						var dir := Vector2(sx * cos(deg_to_rad(70.0 - i * 28.0)), sin(deg_to_rad(70.0 - i * 28.0)))
						b.blade("trim" if i == 1 else "plate", Transform3D(_front_dir(dir), Vector3(sx * (R + 0.003), o.y + 0.004 - i * 0.004, zf + 0.001)), 0.026 - i * 0.005, 0.007, 0.002, -sx * 0.25)
				for k in 6:
					var ang := TAU * float(k) / 6.0 + PI / 6.0
					var d := Vector2(cos(ang), sin(ang))
					b.crystal(Transform3D(_front_dir(-d), Vector3(d.x * (R + 0.004), o.y + d.y * (R + 0.004), zf - 0.001)), 0.007, 0.0016, 4)
				lens_tint = Color(0.6, 0.9, 1.0)
			"seraph":
				# Upright golden halo on a slim stalk.
				b.ring("trim", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf)), R + 0.0022, 0.0045, 0.006, 32)
				b.ring("plate", Transform3D(Basis.IDENTITY, Vector3(0, o.y, zf + 0.0045)), R + 0.0028, 0.0022, 0.003, 32)
				# Crown of rays on the upper arc.
				for k in 7:
					var ang := deg_to_rad(45.0 + k * 15.0)
					var d := Vector2(cos(ang), sin(ang))
					var ln := 0.013 if k == 3 else (0.0095 if k % 2 == 1 else 0.007)
					b.crystal(Transform3D(_front_dir(-d), Vector3(d.x * (R + 0.0045), o.y + d.y * (R + 0.0045), zf - 0.0005)), ln, 0.0017, 4)
				var root_wing: Array = []
				for sx in [-1.0, 1.0]:
					var wb := _Builder.new(STYLE["seraph"], crystal_mat, kit_mats)
					for i in 3:
						var ang2 := deg_to_rad(8.0 + i * 20.0)
						var dir := Vector2(sx * cos(ang2), sin(ang2))
						wb.blade("plate" if i != 1 else "trim", Transform3D(_front_dir(dir), Vector3(sx * 0.0015, -0.002 + i * 0.002, 0.0)), 0.03 - i * 0.004, 0.009, 0.002, sx * 0.3)
					wb.blade("trim", Transform3D(_front_dir(Vector2(sx, -0.25)), Vector3(sx * 0.001, -0.004, -0.001)), 0.017, 0.006, 0.002, -sx * 0.2)
					var wing := wb.finish("Wing")
					var pivot := Node3D.new()
					pivot.name = "WingPivot"
					pivot.position = Vector3(sx * (R + 0.005), o.y - 0.003, zf + 0.002)
					pivot.add_child(wing)
					root.add_child(pivot)
					anim.append([pivot, "breathe", sx])
				# Slow-spinning outer bead ring.
				var hb := _Builder.new(STYLE["seraph"], crystal_mat, kit_mats)
				hb.ring("trim", Transform3D.IDENTITY, R + 0.0072, 0.0012, 0.0015, 36)
				for k in 12:
					var ang := TAU * float(k) / 12.0
					hb.crystal(Transform3D(Basis.IDENTITY, Vector3(cos(ang), sin(ang), 0.0) * (R + 0.0072)), 0.003, 0.0013, 4)
				var beads := hb.finish("HaloBeads")
				beads.position = Vector3(0, o.y, zf + 0.002)
				root.add_child(beads)
				anim.append([beads, "spin", 0.5])
				lens_tint = Color(1.0, 0.85, 0.5)
			"kitsune":
				# No glass: a hologram projected between two fox-ear emitters.
				lens_on = false
				for sx in [-1.0, 1.0]:
					var e0 := Vector2(sx * (R + 0.002), -R - 0.004)
					var e1 := Vector2(sx * (R + 0.0085), -R - 0.004)
					var tip := Vector2(sx * (R + 0.007), R + 0.02)
					var ear := PackedVector2Array([e0, e1, tip])
					b.extrude("plate", Transform3D(FRONT, Vector3(0, o.y, o.z + 0.008)), ear, 0.006)
					var c := (e0 + e1 + tip) / 3.0
					b.extrude("crystal", Transform3D(FRONT, Vector3(0, o.y, o.z + 0.0045)), PackedVector2Array([c + (e0 - c) * 0.5, c + (e1 - c) * 0.5, c + (tip - c) * 0.7]), 0.0015)
					# Projector lens at the ear tip.
					b.crystal(Transform3D(Basis.IDENTITY, Vector3(tip.x * 0.92, o.y + R + 0.012, o.z + 0.004)), 0.006, 0.0018, 6)
				# Emitter base under the screen.
				# Emitter: a slim wedge on the rail joining the two ear posts.
				b.extrude("dark", Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)), PackedVector2Array([Vector2(o.z - 0.014, foot), Vector2(o.z + 0.018, foot), Vector2(o.z + 0.014, o.y - R - 0.004), Vector2(o.z - 0.004, o.y - R - 0.006)]), 0.012)
				b.extrude("dark", Transform3D(Basis.IDENTITY, Vector3(0, o.y - R - 0.0065, o.z + 0.008)), PackedVector2Array([Vector2(-0.004, -0.0025), Vector2(0.004, -0.0025), Vector2(0.004, 0.0015), Vector2(-0.004, 0.0015)]), 2.0 * R + 0.018)
				b.crystal(Transform3D(Basis.IDENTITY, Vector3(0, o.y - R - 0.004, o.z - 0.004)), 0.006, 0.002, 6)
				var holo := MeshInstance3D.new()
				holo.name = "HoloScreen"
				var hq := QuadMesh.new()
				hq.size = Vector2(2.0 * R + 0.006, 2.0 * R + 0.006)
				holo.mesh = hq
				var hm := ShaderMaterial.new()
				hm.shader = HOLOSIGHT
				hm.set_shader_parameter("col", bcol)
				hm.set_shader_parameter("col2", a)
				holo.material_override = hm
				holo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				holo.position = Vector3(0, o.y, zf)
				root.add_child(holo)
				# Nine-tail ammo meter under the screen.
				var meter: Array = []
				var lit_m := _glow_mat(a)
				var dim_m := _glow_mat(a * 0.18)
				for k in 9:
					var a0 := 205.0 + k * 15.0
					var seg := MeshInstance3D.new()
					var am := ArrayMesh.new()
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					var poly := _crescent(R + 0.0055, a0, a0 + 11.5, 0.0022, 0.0034)
					var idx := Geometry2D.triangulate_polygon(poly)
					for ii in idx:
						st.set_normal(Vector3(0, 0, 1))
						st.add_vertex(Vector3(poly[ii].x, poly[ii].y, 0.0))
					am = st.commit()
					seg.mesh = am
					seg.material_override = lit_m
					seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					seg.position = Vector3(0, o.y, zf - 0.0005)
					seg.set_meta("lit", lit_m)
					seg.set_meta("dim", dim_m)
					root.add_child(seg)
					meter.append(seg)
				root.set_meta("tail_meter", meter)
				anim.append([holo, "holo", 0.0])
			"reaper":
				# Open scythe-blade crescent, pointed at both ends, gap at the top.
				b.extrude("trim", Transform3D(FRONT, Vector3(0, o.y, zf)), _blade_arc(R + 0.0035, 118.0, 418.0, 0.0075), 0.0045)
				b.extrude("crystal", Transform3D(FRONT, Vector3(0, o.y, zf - 0.0028)), _crescent(R + 0.0006, 135.0, 400.0, 0.0008, 0.0016), 0.0012)
				# The blade's spine curls past the top into a hooked tip.
				b.blade("trim", Transform3D(_front_dir(Vector2(1.0, -0.55)), Vector3(cos(deg_to_rad(58.0)) * (R + 0.004), o.y + sin(deg_to_rad(58.0)) * (R + 0.004), zf)), 0.011, 0.004, 0.003, -0.4)
				# Skull at the back, kept below the sight line.
				var sk := PackedVector2Array()
				var sc := Vector2(0, -R - 0.0105)
				for i in 13:
					var ang := deg_to_rad(-20.0 + i * (220.0 / 12.0))
					sk.append(sc + Vector2(cos(ang) * 0.0125, sin(ang) * 0.0095 + 0.002))
				sk.append(sc + Vector2(-0.0075, -0.0085))
				sk.append(sc + Vector2(-0.004, -0.011))
				sk.append(sc + Vector2(0.004, -0.011))
				sk.append(sc + Vector2(0.0075, -0.0085))
				b.extrude("dark", Transform3D(FRONT, Vector3(0, o.y, o.z + 0.014)), sk, 0.012)
				for sx in [-1.0, 1.0]:
					b.crystal(Transform3D(Basis.IDENTITY, Vector3(sx * 0.0048, o.y - R - 0.0085, o.z + 0.0075)), 0.006, 0.0026, 6)
				# Teeth.
				for i in 4:
					b.box("trim", Transform3D(Basis.IDENTITY, Vector3(-0.0042 + i * 0.0028, o.y - R - 0.019, o.z + 0.0085)), Vector3(0.0018, 0.003, 0.002))
				# Snath: a slim stalk from the skull to the blade.
				b.extrude("dark", Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)), PackedVector2Array([Vector2(zf - 0.004, foot), Vector2(o.z + 0.02, foot), Vector2(o.z + 0.016, o.y - R - 0.002), Vector2(zf + 0.004, o.y - R - 0.004)]), 0.008)
				# A rune ring behind the blade turns slowly.
				var rb := _Builder.new(STYLE["reaper"], crystal_mat, kit_mats)
				for k in 6:
					var a0 := k * 60.0
					rb.extrude("crystal", Transform3D(FRONT, Vector3.ZERO), _crescent(R + 0.0085, a0, a0 + 38.0, 0.0012, 0.0012), 0.001)
				var rr := rb.finish("RuneRing")
				rr.position = Vector3(0, o.y, zf + 0.004)
				root.add_child(rr)
				anim.append([rr, "spin", -0.8])
				lens_tint = Color(0.4, 1.0, 0.5)
			_:
				# Lava: broken molten ring with drips.
				for k in 4:
					var a0 := 22.0 + k * 90.0
					b.extrude("trim", Transform3D(FRONT, Vector3(0, o.y, zf)), _crescent(R + 0.003, a0, a0 + 66.0, 0.0035, 0.0055), 0.006)
				for sx in [-1.0, 0.0, 1.0]:
					b.crystal(Transform3D(_front_dir(Vector2(0, -1)), Vector3(sx * 0.009, o.y - R - 0.006 + absf(sx) * 0.002, zf - 0.001)), 0.007, 0.0018, 5)
				lens_tint = Color(1.0, 0.4, 0.05)
		# Shared mount: a slim tapered post from the rail to the frame (kitsune
		# and reaper bring their own).
		if animal != "kitsune" and animal != "reaper":
			var top_y := o.y - R - 0.003
			b.extrude("dark", Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)), PackedVector2Array([Vector2(zf - 0.008, foot), Vector2(o.z + 0.016, foot), Vector2(o.z + 0.006, top_y), Vector2(zf + 0.001, top_y)]), 0.012)
			b.extrude("trim", Transform3D(Basis.IDENTITY, Vector3(0, 0, 0)), PackedVector2Array([Vector2(zf - 0.01, foot), Vector2(o.z + 0.018, foot), Vector2(o.z + 0.017, foot + 0.0025), Vector2(zf - 0.009, foot + 0.0025)]), 0.018)
		root.add_child(b.finish("Housing"))
		if lens_on:
			var lens := MeshInstance3D.new()
			lens.name = "Lens"
			var cm := CylinderMesh.new()
			cm.top_radius = R + 0.0008
			cm.bottom_radius = R + 0.0008
			cm.height = 0.0008
			cm.radial_segments = 28
			cm.rings = 1
			lens.mesh = cm
			var lm := StandardMaterial3D.new()
			lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lm.albedo_color = Color(lens_tint.r, lens_tint.g, lens_tint.b, 0.07)
			lm.metallic = 0.2
			lm.roughness = 0.05
			lm.rim_enabled = true
			lm.rim = 0.6
			lens.material_override = lm
			lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			lens.rotation_degrees = Vector3(90, 0, 0)
			lens.position = Vector3(0, o.y, zf)
			root.add_child(lens)
		# Themed reticle in the window.
		var q := QuadMesh.new()
		q.size = Vector2(0.026, 0.026)
		var rm := ShaderMaterial.new()
		rm.shader = RETICLE
		rm.set_shader_parameter("style", float(RETICLE_STYLE.get(animal, 0.0)))
		rm.set_shader_parameter("col", glow_col)
		var rq := MeshInstance3D.new()
		rq.name = "Reticle"
		rq.mesh = q
		rq.material_override = rm
		rq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rq.position = Vector3(0, o.y, o.z - 0.0105)
		root.add_child(rq)
	elif optic == "scope":
		var y := S.y + 0.045
		var z := S.z - 0.04
		var zo := z - 0.148            # objective (front) end
		var ze := z + 0.124            # eyepiece (rear) end
		if animal == "phoenix" or animal == "lava" or not STYLE.has(animal):
			# Frost crown round the objective: ice ring and radiating shards.
			b.ring("dark", Transform3D(Basis.IDENTITY, Vector3(0, y, zo)), 0.029, 0.005, 0.01, 28)
			for k in 10:
				var ang := TAU * float(k) / 10.0 + 0.3
				var d := Vector2(cos(ang), sin(ang))
				var ln := 0.032 if k % 2 == 0 else 0.019
				b.crystal(Transform3D(_front_dir(-d), Vector3(d.x * 0.03, y + d.y * 0.03, zo + 0.002)), ln, 0.0045, 4)
			# Glowing ice disc over the objective.
			var disc := MeshInstance3D.new()
			var dm := CylinderMesh.new()
			dm.top_radius = 0.025
			dm.bottom_radius = 0.025
			dm.height = 0.003
			dm.radial_segments = 24
			disc.mesh = dm
			disc.material_override = crystal_mat
			disc.rotation_degrees = Vector3(90, 0, 0)
			disc.position = Vector3(0, y, zo - 0.004)
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(disc)
			# Feather wings swept back along both sides of the tube.
			for sx in [-1.0, 1.0]:
				for i in 4:
					b.blade("plate" if i % 2 == 0 else "trim", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-6.0 - i * 9.0), deg_to_rad(sx * (12.0 + i * 6.0)), 0)), Vector3(sx * 0.02, y + 0.004 + i * 0.003, z - 0.12 + i * 0.03)), 0.11 - i * 0.015, 0.014, 0.003, 0.2)
			# Ice bands with a turning frost ring in the middle.
			for bz in [z - 0.06, z + 0.05]:
				b.ring("dark", Transform3D(Basis.IDENTITY, Vector3(0, y, bz)), 0.0215, 0.003, 0.012, 24)
			# Eyepiece crest: three feathers fanning back over the top.
			for i in 3:
				b.blade("trim" if i == 1 else "plate", Transform3D(Basis.from_euler(Vector3(deg_to_rad(-12.0 - i * 12.0), 0, 0)), Vector3(0, y + 0.019, ze - 0.06 + i * 0.014)), 0.06 - i * 0.012, 0.011, 0.003, 0.35)
			var fb := _Builder.new(STYLE.get(animal, STYLE["phoenix"]), crystal_mat, kit_mats)
			for k in 6:
				var ang := TAU * float(k) / 6.0
				fb.crystal(Transform3D(_front_dir(-Vector2(cos(ang), sin(ang))), Vector3(cos(ang), sin(ang), 0.0) * 0.024), 0.009, 0.0022, 4)
			fb.ring("dark", Transform3D.IDENTITY, 0.0235, 0.0025, 0.006, 24)
			var fr := fb.finish("FrostRing")
			fr.position = Vector3(0, y, z - 0.035)
			root.add_child(fr)
			anim.append([fr, "spin", 0.7])
		else:
			for i in 4:
				var bz := z - 0.08 + i * 0.05
				b.tube("trim" if i % 2 == 0 else "dark", Transform3D(Basis.IDENTITY, Vector3(0, y, bz)), 0.0195, 0.008)
			b.tube("trim", Transform3D(Basis.IDENTITY, Vector3(0, y, zo)), 0.0265, 0.008)
			b.tube("trim", Transform3D(Basis.IDENTITY, Vector3(0, y, ze)), 0.023, 0.006)
		root.add_child(b.finish("ScopeKit"))
	if animal == "lava":
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			if mi.name != "Reticle" and mi.name != "Lens" and (mi as MeshInstance3D).material_override != crystal_mat:
				var lm2 := ShaderMaterial.new()
				lm2.shader = LAVA
				lm2.set_shader_parameter("gun_len", 0.12)
				lm2.set_shader_parameter("z_front", -0.06)
				(mi as MeshInstance3D).material_overlay = lm2
	root.set_meta("anim", anim)
	return root


## Basis that lays a shape flat facing the shooter: profile x -> world x.
const FRONT := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0))


## Basis for a blade / crystal lying in the sight's front plane, pointing along `d`.
static func _front_dir(d: Vector2) -> Basis:
	var z := Vector3(d.x, d.y, 0.0).normalized()
	var y := Vector3(-z.y, z.x, 0.0)
	return Basis(Vector3(0, 0, 1), y, z)


## Flat crescent (an arc band) from angle a0 to a1 in degrees, centred on the
## origin. Width goes w0 at the ends to w1 at the middle.
static func _crescent(r: float, a0: float, a1: float, w0: float, w1: float, n: int = 18) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in n + 1:
		var t := float(i) / n
		var ang := deg_to_rad(lerpf(a0, a1, t))
		var w := lerpf(w0, w1, sin(t * PI))
		var d := Vector2(cos(ang), sin(ang))
		outer.append(d * (r + w * 0.5))
		inner.append(d * (r - w * 0.5))
	inner.reverse()
	outer.append_array(inner)
	return outer


## Arc band whose radius goes r0 -> r1 (for coils); width w0 -> w1.
static func _crescent_r(r0: float, r1: float, a0: float, a1: float, w0: float, w1: float, n: int = 6) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in n + 1:
		var t := float(i) / n
		var ang := deg_to_rad(lerpf(a0, a1, t))
		var r := lerpf(r0, r1, t)
		var w := lerpf(w0, w1, t)
		var d := Vector2(cos(ang), sin(ang))
		outer.append(d * (r + w * 0.5))
		inner.append(d * (r - w * 0.5))
	inner.reverse()
	outer.append_array(inner)
	return outer


## Scythe blade: an arc band with sharp points at both ends, its edge on the inside.
static func _blade_arc(r: float, a0: float, a1: float, w: float, n: int = 28) -> PackedVector2Array:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in n + 1:
		var t := float(i) / n
		var ang := deg_to_rad(lerpf(a0, a1, t))
		var ww := w * pow(sin(t * PI), 0.6) + 0.0004
		var d := Vector2(cos(ang), sin(ang))
		outer.append(d * (r + ww * 0.3))
		inner.append(d * (r - ww * 0.7))
	inner.reverse()
	outer.append_array(inner)
	return outer


static func _inset_poly(p: PackedVector2Array, d: float) -> PackedVector2Array:
	var c := Vector2.ZERO
	for v in p:
		c += v
	c /= p.size()
	var out := PackedVector2Array()
	for v in p:
		out.append(c + (v - c) * maxf(0.1, 1.0 - d / maxf(0.001, (v - c).length())))
	return out


static func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	return m


## Jagged glowing bolt from p0 to p1 in the sight's front plane.
static func _zigzag(p0: Vector3, p1: Vector3, steps: int, amp: float, width: float, col: Color, seed_v: int) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var pts: Array[Vector3] = [p0]
	for i in range(1, steps):
		var t := float(i) / steps
		var p := p0.lerp(p1, t)
		p.y += rng.randf_range(-amp, amp) * sin(t * PI)
		pts.append(p)
	pts.append(p1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size() - 1:
		var a := pts[i]
		var c := pts[i + 1]
		var d := (c - a).normalized()
		var n := Vector3(-d.y, d.x, 0.0) * width * 0.5
		for v in [a - n, a + n, c + n, a - n, c + n, c - n]:
			st.set_normal(Vector3(0, 0, 1))
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _glow_mat(col.lerp(Color.WHITE, 0.35) * 1.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Lights the kitsune sight's nine-tail meter for the ammo left (0..1).
static func set_ammo_frac(kit: Node3D, frac: float) -> void:
	if kit == null or not is_instance_valid(kit) or not kit.has_meta("optic"):
		return
	var opt: Node3D = kit.get_meta("optic")
	if not is_instance_valid(opt) or not opt.has_meta("tail_meter"):
		return
	var segs: Array = opt.get_meta("tail_meter")
	var lit := int(ceil(clampf(frac, 0.0, 1.0) * segs.size()))
	for i in segs.size():
		var m: MeshInstance3D = segs[i]
		m.material_override = m.get_meta("lit") if i < lit else m.get_meta("dim")


## Molten Lava (or any non-Evo skin) sight on its own. Returns the optic node.
static func build_skin_optic(skin: String, glb: Node3D, optic: String) -> Node3D:
	if glb == null or optic == "":
		return null
	for c in glb.get_children():
		if c.name == "EvoOptic":
			glb.remove_child(c)
			c.queue_free()
	var an := _anchors(glb)
	if an.is_empty():
		return null
	var a := Color(1.0, 0.35, 0.05)
	var bcol := Color(1.0, 0.8, 0.3)
	_glow = a
	var n := _optic(skin, a, bcol, an["scope"], optic, _crystal_mat(a), _all_mats(_glow), sight_lift(glb) if optic == "red_dot" else 0.0)
	glb.add_child(n)
	return n


static func _side_node(kit: Node3D, flex: Array, pivot: Vector3, axis: Vector3, angle: float) -> Node3D:
	var holder := Node3D.new()
	holder.position = pivot
	kit.add_child(holder)
	var n := Node3D.new()
	holder.add_child(n)
	flex.append({"node": n, "axis": axis.normalized(), "angle": angle})
	return n


static func _profile_top(prof: PackedVector2Array, u: float) -> float:
	# The top edge is the first half of the points, front to back.
	var best := prof[0].y
	for i in range(prof.size() - 1):
		var a := prof[i]
		var c := prof[i + 1]
		if c.x < a.x:
			break
		if u >= a.x and u <= c.x:
			var t := 0.0 if is_equal_approx(c.x, a.x) else (u - a.x) / (c.x - a.x)
			return lerpf(a.y, c.y, t)
		best = c.y
	return best


# ==============================================================================
# Anchors and materials
# ==============================================================================

static var _lift_cache: Dictionary = {}

## How far a red dot must sit above the rail so the gun's own iron sights stay
## in the bottom of the lens instead of blocking the view through it.
static func sight_lift(glb: Node3D) -> float:
	var mis := glb.find_children("*", "MeshInstance3D", true, false)
	if mis.is_empty():
		return 0.0
	var mi: MeshInstance3D = mis[0]
	if mi.mesh == null:
		return 0.0
	var key := mi.mesh.resource_path if mi.mesh.resource_path != "" else str(mi.mesh.get_instance_id())
	if _lift_cache.has(key):
		return float(_lift_cache[key])
	var an := _anchors(glb)
	var lift := 0.0
	if not an.is_empty():
		var S: Vector3 = an["scope"]
		var xf := _local_to(glb, mi)
		var top := -INF
		for si in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				var w := xf * v
				if absf(w.x) < 0.018 and (w.z > S.z + 0.02 or w.z < S.z - 0.06):
					top = maxf(top, w.y)
		if top > -INF:
			lift = clampf(top + 0.014 - (S.y + 0.029), 0.0, 0.04)
	_lift_cache[key] = lift
	return lift


static func _anchors(glb: Node3D) -> Dictionary:
	var sks := glb.find_children("*", "Skeleton3D", true, false)
	var mis := glb.find_children("*", "MeshInstance3D", true, false)
	if sks.is_empty() or mis.is_empty():
		return {}
	var sk: Skeleton3D = sks[0]
	var mi: MeshInstance3D = mis[0]
	var sk_xf := _local_to(glb, sk)
	var aabb := _local_to(glb, mi) * mi.get_aabb()
	var bone := func(n: String, fb: Vector3) -> Vector3:
		var i := sk.find_bone(n)
		return fb if i < 0 else sk_xf * sk.get_bone_global_rest(i).origin
	var trig: Vector3 = bone.call("Trigger", Vector3(0, aabb.get_center().y, aabb.get_center().z + 0.05))
	var muzzle: Vector3 = bone.call("Attach_Muzzle", Vector3(0, trig.y + 0.04, aabb.position.z + 0.03))
	var d := {
		"aabb": aabb, "trigger": trig, "muzzle": muzzle,
		"scope": bone.call("Attach_Scope", Vector3(0, muzzle.y + 0.03, trig.z - 0.05)),
	}
	if sk.find_bone("Magazine") >= 0:
		d["mag"] = bone.call("Magazine", Vector3.ZERO)
	# Optional placement bones for guns whose layout differs from a classic
	# rifle (e.g. the PX-90 bullpup): gyro core, side plates, stock shield and
	# a magazine riding on top of the gun.
	for n in ["Evo_Core", "Evo_Plates", "Evo_Stock", "Evo_MagTop"]:
		if sk.find_bone(n) >= 0:
			d[n] = bone.call(n, Vector3.ZERO)
	return d


static func _local_to(ancestor: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


const METAL := preload("res://game/evo/evo_metal.gdshader")

## [base colour, metal (0 enamel .. 1 polished), roughness, glowing veins]
const FINISH := {
	"gold": [Color(1.0, 0.78, 0.34), 1.0, 0.16, 0.0],
	"silver": [Color(0.93, 0.95, 0.98), 1.0, 0.12, 0.0],
	"black": [Color(0.22, 0.22, 0.25), 1.0, 0.1, 0.0],
	"white": [Color(0.86, 0.88, 0.92), 0.0, 0.25, 0.35],
	"crimson": [Color(0.62, 0.06, 0.04), 0.35, 0.2, 0.45],
	"emerald": [Color(0.05, 0.5, 0.25), 0.45, 0.16, 0.45],
	"pearl": [Color(0.97, 0.97, 1.0), 0.15, 0.2, 0.35],
	"ice": [Color(0.62, 0.82, 0.97), 0.85, 0.12, 0.0],
	"ivory": [Color(0.95, 0.9, 0.8), 0.0, 0.22, 0.3],
}


static func mat(key: String, glow: Color = Color.BLACK) -> Material:
	var ck := "%s|%s" % [key, glow.to_html()]
	if _mats.has(ck):
		return _mats[ck]
	var f: Array = FINISH.get(key, FINISH["silver"])
	var m := ShaderMaterial.new()
	m.shader = METAL
	m.set_shader_parameter("base_color", f[0])
	m.set_shader_parameter("metal", f[1])
	m.set_shader_parameter("rough", f[2])
	m.set_shader_parameter("veins", f[3])
	m.set_shader_parameter("glow", glow)
	if key == "gold":
		m.set_shader_parameter("tint_sky", Color(1.0, 0.95, 0.82))
	_mats[ck] = m
	return m


static func _all_mats(glow: Color = Color.BLACK, uncached: bool = false) -> Dictionary:
	var d := {}
	for k: String in FINISH.keys():
		var m := mat(k, glow)
		d[k] = m.duplicate() if uncached else m
	return d


static func _crystal_mat(c: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CRYSTAL
	m.set_shader_parameter("col", c)
	return m


# ==============================================================================
# Mesh builder: shapes added with a transform, merged per material.
# ==============================================================================

class _Builder:
	var style: Dictionary
	var crystal_m: ShaderMaterial
	var mats: Dictionary
	var sts: Dictionary = {}   # material key -> SurfaceTool

	func _init(p_style: Dictionary, crystal_mat: ShaderMaterial, p_mats: Dictionary) -> void:
		style = p_style
		crystal_m = crystal_mat
		mats = p_mats

	func _st(key: String) -> SurfaceTool:
		if not sts.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			sts[key] = st
		return sts[key]

	## Adds a triangle facing `n` (fixes the winding so it's the front face).
	func tri(key: String, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		var st := _st(key)
		if (b - a).cross(c - a).dot(n) > 0.0:
			var t := b
			b = c
			c = t
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(b)
		st.set_normal(n)
		st.add_vertex(c)

	func _face(key: String, a: Vector3, b: Vector3, c: Vector3, center: Vector3) -> void:
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-14:
			return
		n = n.normalized()
		if n.dot((a + b + c) / 3.0 - center) < 0.0:
			n = -n
		tri(key, a, b, c, n)

	func _key(k: String) -> String:
		return String(style.get(k, k))

	## A 2D profile (x = along the gun, y = up) extruded sideways.
	## A 2D profile (x = along the gun, y = up) extruded sideways, with a
	## chamfered (bevelled) edge on both faces so the rims catch the light.
	func extrude(k: String, xf: Transform3D, poly: PackedVector2Array, thick: float, bevel: float = -1.0) -> void:
		var key := _key(k)
		if _signed_area(poly) < 0.0:
			poly = poly.duplicate()
			poly.reverse()
		var h := thick * 0.5
		if bevel < 0.0:
			bevel = minf(thick * 0.45, _min_extent(poly) * 0.18)
		var inner := _inset(poly, bevel) if bevel > 0.0005 else poly
		var hb := h - bevel * 0.7 if bevel > 0.0005 else h
		var idx := Geometry2D.triangulate_polygon(inner)
		if idx.is_empty():
			inner = poly
			hb = h
			idx = Geometry2D.triangulate_polygon(poly)
			if idx.is_empty():
				return
		var P := func(p: Vector2, x: float) -> Vector3:
			return xf * Vector3(x, p.y, p.x)
		var nx := (xf.basis * Vector3(1, 0, 0)).normalized()
		for i in range(0, idx.size(), 3):
			var p0 := inner[idx[i]]
			var p1 := inner[idx[i + 1]]
			var p2 := inner[idx[i + 2]]
			tri(key, P.call(p0, h), P.call(p1, h), P.call(p2, h), nx)
			tri(key, P.call(p0, -h), P.call(p1, -h), P.call(p2, -h), -nx)
		var cnt := poly.size()
		for i in cnt:
			var j := (i + 1) % cnt
			var a := poly[i]
			var c := poly[j]
			var e := c - a
			var out2 := Vector2(e.y, -e.x).normalized()
			var out3 := (xf.basis * Vector3(0, out2.y, out2.x)).normalized()
			# Side wall.
			_quad(key, P.call(a, hb), P.call(c, hb), P.call(c, -hb), P.call(a, -hb), out3)
			if hb < h:
				var ai := inner[i]
				var ci := inner[j]
				_quad(key, P.call(ai, h), P.call(ci, h), P.call(c, hb), P.call(a, hb), (out3 + nx).normalized())
				_quad(key, P.call(ai, -h), P.call(ci, -h), P.call(c, -hb), P.call(a, -hb), (out3 - nx).normalized())

	func _quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, expect: Vector3) -> void:
		var n := (b - a).cross(d - a)
		if n.length_squared() < 1e-16:
			n = (c - b).cross(a - b)
			if n.length_squared() < 1e-16:
				return
		n = n.normalized()
		if n.dot(expect) < 0.0:
			n = -n
		tri(key, a, b, c, n)
		tri(key, a, c, d, n)

	static func _signed_area(poly: PackedVector2Array) -> float:
		var s := 0.0
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			s += a.x * b.y - b.x * a.y
		return s * 0.5

	static func _min_extent(poly: PackedVector2Array) -> float:
		var lo := poly[0]
		var hi := poly[0]
		for p in poly:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
		return minf(hi.x - lo.x, hi.y - lo.y)

	## Moves every corner of a counter-clockwise polygon inward by d (mitred).
	static func _inset(poly: PackedVector2Array, d: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		var n := poly.size()
		for i in n:
			var a := poly[(i - 1 + n) % n]
			var p := poly[i]
			var c := poly[(i + 1) % n]
			var e1 := (p - a).normalized()
			var e2 := (c - p).normalized()
			var n1 := Vector2(e1.y, -e1.x)
			var n2 := Vector2(e2.y, -e2.x)
			var m := n1 + n2
			if m.length_squared() < 1e-8:
				m = n1
			m = m.normalized()
			var k := d / maxf(0.35, m.dot(n1))
			out.append(p - m * k)
		return out

	## Chamfered plate (length along z, height along y), centred at c.
	func plate(k: String, c: Vector3, length: float, height: float, thick: float, chamfer: float) -> void:
		var l := length * 0.5
		var hh := height * 0.5
		var ch := minf(chamfer, minf(l, hh) * 0.9)
		var poly := PackedVector2Array([
			Vector2(-l + ch, hh), Vector2(l - ch, hh), Vector2(l, hh - ch), Vector2(l, -hh + ch),
			Vector2(l - ch, -hh), Vector2(-l + ch, -hh), Vector2(-l, -hh + ch), Vector2(-l, hh - ch),
		])
		extrude(k, Transform3D(Basis.IDENTITY, c), poly, thick)

	## Pointed armour plate (stretched hexagon with a notch at the back).
	func armour(k: String, c: Vector3, length: float, height: float, thick: float) -> void:
		var l := length * 0.5
		var hh := height * 0.5
		var poly := PackedVector2Array([
			Vector2(-l, 0.0), Vector2(-l * 0.55, hh), Vector2(l * 0.7, hh), Vector2(l, hh * 0.35),
			Vector2(l * 0.82, 0.0), Vector2(l, -hh * 0.35), Vector2(l * 0.7, -hh), Vector2(-l * 0.55, -hh),
		])
		extrude(k, Transform3D(Basis.IDENTITY, c), poly, thick)

	## Long thin strip with pointed ends.
	func strip(k: String, c: Vector3, length: float, height: float, thick: float) -> void:
		var l := length * 0.5
		var hh := height * 0.5
		var poly := PackedVector2Array([Vector2(-l, 0), Vector2(-l + hh * 2.5, hh), Vector2(l - hh * 2.5, hh), Vector2(l, 0), Vector2(l - hh * 2.5, -hh), Vector2(-l + hh * 2.5, -hh)])
		extrude(k, Transform3D(Basis.IDENTITY, c), poly, thick)

	## Curved tapering blade growing along local +Z from its root.
	func blade(k: String, xf: Transform3D, length: float, width: float, thick: float, curve: float) -> void:
		var top := PackedVector2Array()
		var bot := PackedVector2Array()
		var n := 8
		for i in n + 1:
			var t := float(i) / n
			var cv := curve * t * t * length
			var w := width * pow(1.0 - t, 0.75) * 0.5 + 0.0004
			top.append(Vector2(t * length, cv + w))
			bot.append(Vector2(t * length, cv - w))
		var poly := PackedVector2Array()
		poly.append_array(top)
		bot.reverse()
		poly.append_array(bot.slice(1))
		extrude(k, xf, poly, thick)

	func box(k: String, xf: Transform3D, size: Vector3) -> void:
		var poly := PackedVector2Array([Vector2(-size.z * 0.5, -size.y * 0.5), Vector2(size.z * 0.5, -size.y * 0.5), Vector2(size.z * 0.5, size.y * 0.5), Vector2(-size.z * 0.5, size.y * 0.5)])
		extrude(k, xf, poly, size.x)

	## Faceted crystal pointing along local -Z. With `socket` (the surface
	## normal it sits on) it gets a gold bezel underneath, like a set gem.
	func crystal(xf: Transform3D, length: float, radius: float, sides: int = 6, socket: Vector3 = Vector3.ZERO) -> void:
		crystal_mat_key("crystal", xf, length, radius, sides)
		if socket != Vector3.ZERO:
			var nx := socket.normalized()
			var ax := -(xf.basis * Vector3(0, 0, 1))
			ax = (ax - nx * ax.dot(nx))
			if ax.length() < 0.01:
				ax = Vector3(0, 0, 1) - nx * nx.z
			ax = ax.normalized()
			var ay := ax.cross(nx).normalized()
			var bxf := Transform3D(Basis(nx, ay, ax), xf.origin - nx * radius * 0.35)
			var l := length * 0.62
			var w := radius * 1.9
			var poly := PackedVector2Array([Vector2(-l, 0), Vector2(-l * 0.45, w), Vector2(l * 0.45, w), Vector2(l, 0), Vector2(l * 0.45, -w), Vector2(-l * 0.45, -w)])
			extrude("trim", bxf, poly, radius * 0.7)

	## Short ring / cylinder band around local Z.
	func tube(k: String, xf: Transform3D, radius: float, length: float, sides: int = 14) -> void:
		var key := _key(k)
		var h := length * 0.5
		for i in sides:
			var a0 := TAU * float(i) / sides
			var a1 := TAU * float(i + 1) / sides
			var p0 := Vector3(cos(a0) * radius, sin(a0) * radius, 0)
			var p1 := Vector3(cos(a1) * radius, sin(a1) * radius, 0)
			var n := xf.basis * ((p0 + p1) * 0.5).normalized()
			_quad(key, xf * (p0 + Vector3(0, 0, -h)), xf * (p1 + Vector3(0, 0, -h)), xf * (p1 + Vector3(0, 0, h)), xf * (p0 + Vector3(0, 0, h)), n)
			# End caps (rings show as solid discs from outside only at the rims).
			tri(key, xf * Vector3(0, 0, -h), xf * (p0 + Vector3(0, 0, -h)), xf * (p1 + Vector3(0, 0, -h)), -(xf.basis * Vector3(0, 0, 1)).normalized())

	## Hollow open ring around local Z (for rotating energy cores).
	func ring(k: String, xf: Transform3D, radius: float, width: float, thick: float, sides: int = 16) -> void:
		var key := _key(k)
		var ro := radius + width * 0.5
		var ri := maxf(0.001, radius - width * 0.5)
		var h := thick * 0.5
		var nz := (xf.basis * Vector3(0, 0, 1)).normalized()
		for i in sides:
			var a0 := TAU * float(i) / sides
			var a1 := TAU * float(i + 1) / sides
			var c0 := Vector3(cos(a0), sin(a0), 0.0)
			var c1 := Vector3(cos(a1), sin(a1), 0.0)
			var no := (xf.basis * (c0 + c1) * 0.5).normalized()
			var o0 := c0 * ro
			var o1 := c1 * ro
			var i0 := c0 * ri
			var i1 := c1 * ri
			_quad(key, xf * (o0 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, h)), xf * (o0 + Vector3(0, 0, h)), no)
			_quad(key, xf * (i0 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, -h)), xf * (i0 + Vector3(0, 0, -h)), -no)
			_quad(key, xf * (i0 + Vector3(0, 0, h)), xf * (o0 + Vector3(0, 0, h)), xf * (o1 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, h)), nz)
			_quad(key, xf * (o0 + Vector3(0, 0, -h)), xf * (i0 + Vector3(0, 0, -h)), xf * (i1 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, -h)), -nz)

	## Open ring (arc) around local Z from angle a0 to a1 (radians), with end caps.
	func arc(k: String, xf: Transform3D, radius: float, width: float, thick: float, a0: float, a1: float, sides: int = 16) -> void:
		var key := _key(k)
		var ro := radius + width * 0.5
		var ri := maxf(0.001, radius - width * 0.5)
		var h := thick * 0.5
		var nz := (xf.basis * Vector3(0, 0, 1)).normalized()
		for i in sides:
			var t0 := lerpf(a0, a1, float(i) / sides)
			var t1 := lerpf(a0, a1, float(i + 1) / sides)
			var c0 := Vector3(cos(t0), sin(t0), 0.0)
			var c1 := Vector3(cos(t1), sin(t1), 0.0)
			var no := (xf.basis * (c0 + c1) * 0.5).normalized()
			var o0 := c0 * ro
			var o1 := c1 * ro
			var i0 := c0 * ri
			var i1 := c1 * ri
			_quad(key, xf * (o0 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, h)), xf * (o0 + Vector3(0, 0, h)), no)
			_quad(key, xf * (i0 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, -h)), xf * (i0 + Vector3(0, 0, -h)), -no)
			_quad(key, xf * (i0 + Vector3(0, 0, h)), xf * (o0 + Vector3(0, 0, h)), xf * (o1 + Vector3(0, 0, h)), xf * (i1 + Vector3(0, 0, h)), nz)
			_quad(key, xf * (o0 + Vector3(0, 0, -h)), xf * (i0 + Vector3(0, 0, -h)), xf * (i1 + Vector3(0, 0, -h)), xf * (o1 + Vector3(0, 0, -h)), -nz)
		for e in [[a0, -1.0], [a1, 1.0]]:
			var c := Vector3(cos(e[0]), sin(e[0]), 0.0)
			var tn := xf.basis * (Vector3(-sin(e[0]), cos(e[0]), 0.0) * float(e[1]))
			_quad(key, xf * (c * ri + Vector3(0, 0, -h)), xf * (c * ro + Vector3(0, 0, -h)), xf * (c * ro + Vector3(0, 0, h)), xf * (c * ri + Vector3(0, 0, h)), tn)

	## Gold filigree: a flat spiral curl in the local (z, y) plane.
	func curl(k: String, xf: Transform3D, radius: float, turns: float, width: float, thick: float) -> void:
		var top := PackedVector2Array()
		var bot := PackedVector2Array()
		var n := int(18 * turns) + 4
		for i in n + 1:
			var t := float(i) / n
			var r := radius * (1.0 - 0.75 * t)
			var a := t * turns * TAU
			var c := Vector2(cos(a), sin(a)) * r
			var nn := Vector2(cos(a), sin(a))
			var w := width * (1.0 - 0.6 * t) * 0.5
			top.append(c + nn * w)
			bot.append(c - nn * w)
		var poly := PackedVector2Array()
		poly.append_array(top)
		bot.reverse()
		poly.append_array(bot)
		extrude(k, xf, poly, thick, 0.0)

	func crystal_mat_key(k: String, xf: Transform3D, length: float, radius: float, sides: int = 6) -> void:
		var key := "crystal" if k == "crystal" else _key(k)
		var back := xf * Vector3(0, 0, length * 0.3)
		var front := xf * Vector3(0, 0, -length * 0.7)
		var center := xf * Vector3(0, 0, -length * 0.1)
		var ring: Array[Vector3] = []
		for i in sides:
			var a := TAU * float(i) / float(sides)
			ring.append(xf * Vector3(cos(a) * radius, sin(a) * radius, 0))
		for i in sides:
			var r0 := ring[i]
			var r1 := ring[(i + 1) % sides]
			_face(key, r0, r1, front, center)
			_face(key, r0, r1, back, center)

	func finish(node_name: String) -> Node3D:
		var root := Node3D.new()
		root.name = node_name
		for key: String in sts.keys():
			var st: SurfaceTool = sts[key]
			var mesh := st.commit()
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = crystal_m if key == "crystal" else mats[key]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
		return root
