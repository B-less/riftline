extends Node3D
const Prof := preload("res://game/util/prof.gd")
## First-person weapon system. Lives under the player camera.
##
## Animation is layered every frame:
##   pivot  = hip/ADS pose + sprint / tactical sprint / slide / crouch / wall poses
##            + walk bob + breathing + look sway + recoil and landing springs
##   parts  = keyframed clip offsets (reload, equip, inspect, melee, mantle)
##            + procedural bolt/slide kick on each shot
## Clips blend out smoothly when cancelled, so inspects can be interrupted at any moment.

const Models := preload("res://game/weapons/weapon_models.gd")
const Clips := preload("res://game/weapons/clips.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")
const GunModel := preload("res://game/weapons/gun_model.gd")
const Evo := preload("res://game/evo/evo.gd")
const EvoFx := preload("res://game/evo/evo_fx.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")
const LAVA := preload("res://game/evo/lava_skin.gdshader")

## Primary, secondary, melee.
var loadout: Array[String] = ["ar", "pistol", "knife"]
## Guns picked in the Loadout screen (1-3). They come first in `loadout`,
## followed by the pistol and the knife.
var guns: Array[String] = ["ar"]
const MAX_GUNS := 3

signal hit_confirmed(killed: bool, headshot: bool)
signal hit_dealt(target: Object, damage: int, headshot: bool)
signal ammo_changed
signal weapon_changed(weapon_name: String)
signal slots_changed   # the set of carried weapons changed (weapon table in the HUD)
signal grenade_thrown(from: Vector3, velocity: Vector3)
signal grenades_changed(count: int)
signal heal_event(kind: String, amount: int)   # "cut", "freeze", "jab", "amount", "done", "cancel"
## For LAN play: every shot (start, end, weapon index).
signal fired(from: Vector3, to: Vector3, weapon_idx: int)

var player  # PlayerController (untyped: inner class of main.gd)
var camera: Camera3D
var fx: Node
var sfx: Node
var world: Node

## Scales head bob and sway (settings slider).
var anim_intensity: float = 1.0
var quality: int = 1


class Spring3 extends RefCounted:
	var value := Vector3.ZERO
	var velocity := Vector3.ZERO
	var target := Vector3.ZERO
	var stiffness := 120.0
	var damping := 14.0

	func _init(k: float, d: float) -> void:
		stiffness = k
		damping = d

	func step(dt: float) -> Vector3:
		var h := minf(dt, 0.033)
		velocity += ((target - value) * stiffness - velocity * damping) * h
		value += velocity * h
		return value


const WEAPON_DEFS := [
	{
		"id": "rifle", "name": "VK-7 CARBINE", "melee": false, "auto": true, "rpm": 640.0,
		"damage": 28, "head_mult": 2.0, "mag": 30, "reserve": 120, "range": 150.0,
		"spread_hip": 2.0, "spread_ads": 0.15, "recoil_pitch": 0.55,
		"recoil_yaw": [0.10, -0.12, 0.18, 0.05, -0.20, 0.15, -0.05, 0.22, -0.18, 0.10],
		"kick_z": 0.035, "kick_rot": 3.5, "ads_time": 0.22, "sound": "shot_rifle", "tracer_every": 3,
		"hip_pos": Vector3(0.11, -0.125, -0.37), "hip_rot": Vector3(0, 1, 0), "ads_pos": Vector3(0, -0.072, -0.19),
		"sprint_pos": Vector3(0.03, -0.05, 0.05), "sprint_rot": Vector3(-18, 38, 22),
		"tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(48, 14, -14),
		"profile": {"lh_to_mag": Vector3(0.008, -0.11, 0.24), "lh_to_bolt": Vector3(-0.022, 0.062, 0.17),
			"bolt_pull": Vector3(0, 0, 0.06), "tac_time": 2.1, "empty_time": 2.6, "flourish": "rack"},
	},
	{
		"id": "smg", "name": "MX-9 WASP", "melee": false, "auto": true, "rpm": 900.0,
		"damage": 21, "head_mult": 1.8, "mag": 35, "reserve": 140, "range": 90.0,
		"spread_hip": 2.6, "spread_ads": 0.35, "recoil_pitch": 0.38,
		"recoil_yaw": [0.15, -0.18, 0.12, -0.08, 0.2, -0.22, 0.1, -0.05],
		"kick_z": 0.025, "kick_rot": 2.5, "ads_time": 0.18, "sound": "shot_smg", "tracer_every": 4,
		"hip_pos": Vector3(0.105, -0.12, -0.33), "hip_rot": Vector3(0, 1, 0), "ads_pos": Vector3(0, -0.062, -0.17),
		"sprint_pos": Vector3(0.03, -0.05, 0.05), "sprint_rot": Vector3(-18, 36, 24),
		"tac_pos": Vector3(-0.04, 0.02, 0.07), "tac_rot": Vector3(50, 12, -12),
		"profile": {"lh_to_mag": Vector3(0.004, -0.095, 0.1), "lh_to_bolt": Vector3(-0.026, 0.088, 0.07),
			"bolt_pull": Vector3(0, 0, 0.05), "tac_time": 1.8, "empty_time": 2.25, "flourish": "rack"},
	},
	{
		"id": "pistol", "name": "P-45 WARDEN", "melee": false, "auto": false, "rpm": 420.0,
		"damage": 34, "head_mult": 2.0, "mag": 12, "reserve": 60, "range": 70.0,
		"spread_hip": 1.4, "spread_ads": 0.12, "recoil_pitch": 1.3,
		"recoil_yaw": [0.2, -0.25, 0.15, -0.1],
		"kick_z": 0.04, "kick_rot": 7.0, "ads_time": 0.15, "sound": "shot_pistol", "tracer_every": 0,
		"hip_pos": Vector3(0.1, -0.1, -0.32), "hip_rot": Vector3(0, 1, 0), "ads_pos": Vector3(0, -0.021, -0.3),
		"sprint_pos": Vector3(0.0, -0.06, 0.05), "sprint_rot": Vector3(-35, 20, 10),
		"tac_pos": Vector3(-0.04, 0.03, 0.06), "tac_rot": Vector3(55, 10, -5),
		"profile": {"lh_to_mag": Vector3(0.03, -0.045, 0.015), "lh_to_bolt": Vector3(0.03, 0.08, 0.005),
			"bolt_pull": Vector3(0, 0, 0.035), "tac_time": 1.45, "empty_time": 1.75, "flourish": "spin", "pistol": true},
	},
	{
		"id": "knife", "name": "RIDGEBACK KNIFE", "melee": true, "auto": false, "rpm": 0.0,
		"damage": 55, "head_mult": 1.0, "mag": 0, "reserve": 0, "range": 2.2,
		"hip_pos": Vector3(0.14, -0.14, -0.3), "hip_rot": Vector3(12, -10, -18), "ads_pos": Vector3(0.14, -0.14, -0.3),
		"sprint_pos": Vector3(0.02, -0.03, 0.04), "sprint_rot": Vector3(-12, 22, 12),
		"tac_pos": Vector3(-0.02, 0.0, 0.05), "tac_rot": Vector3(-20, 30, 20),
	},
]

const SLIDE_POS := Vector3(-0.03, 0.02, 0.0)
const SLIDE_ROT := Vector3(0, 0, -28)
const WALL_POS := Vector3(0.0, -0.04, 0.14)
const WALL_ROT := Vector3(30, 10, 0)
const ELBOW_R := Vector3(0.2, -0.36, 0.08)
const ELBOW_L := Vector3(-0.25, -0.42, -0.02)
const BloodHeal := preload("res://game/weapons/blood_heal.gd")
var heal: Node3D   # BloodHeal

var weapons: Array[Dictionary] = []
var showcase_hidden: bool = false
var cur: int = 0
var pivot: Node3D
var _arm_r: Node3D
var _arm_l: Node3D
var _flash_light: OmniLight3D
var showcase_cam: Camera3D
var showcase: bool = false
var _showcase_t: float = 0.0

# Clip state
var action: Dictionary = {}
var action_kind: String = ""
var action_time: float = 0.0
var _ev_index: int = 0
var _blend: Dictionary = {}   # part -> [pos, rot] decaying after a cancel
var _last_inspect: String = ""

# Layer weights
var ads_w: float = 0.0
var sprint_w: float = 0.0
var tac_w: float = 0.0
var slide_w: float = 0.0
var crouch_w: float = 0.0
var wall_w: float = 0.0
var air_w: float = 0.0
var ground_w: float = 1.0
var _bob_phase: float = 0.0
var _time: float = 0.0
var _last_yaw: float = 0.0
var _last_pitch: float = 0.0
var _sway := Spring3.new(140.0, 13.0)
var _recoil_pos := Spring3.new(260.0, 20.0)
var _recoil_rot := Spring3.new(220.0, 18.0)
var _impact_pos := Spring3.new(110.0, 11.0)
var _impact_rot := Spring3.new(110.0, 11.0)

# Firing
var trigger_held: bool = false
var _trigger_was: bool = false
var _cooldown: float = 0.0
var _shots_in_burst: int = 0
var _since_shot: float = 10.0
var _recoil_accum: float = 0.0
var _bolt_kick_t: float = 10.0
var _flash_t: float = 10.0
var slide_locked: bool = false
var _melee_alt: bool = false
var _pending_swap: int = -1
var grenades_left: int = 2
const MAX_GRENADES := 2
var alive: bool = true
var grenade_factory: Callable
var _rng := RandomNumberGenerator.new()
var models: RefCounted
var camo: String = "Factory"
var evo_fx: Node   # EvoFx (themed tracers, impacts, kill effects, spirits)
var _evo_surge: float = 0.0
var _evo_heat: float = 0.0
var _evo_streak: int = 0
var _evo_flex: float = 0.0
var _evo_flex_target: float = 0.0


func set_camo(camo_name: String) -> void:
	camo = camo_name
	if models != null:
		models.call("apply_camo", camo_name)
	if not weapons.is_empty():
		refresh_evo()   # animated camos (Molten Lava) live on the gun overlay


func setup(p_player: Node3D, p_camera: Camera3D, p_world: Node, p_fx: Node, p_sfx: Node) -> void:
	player = p_player
	camera = p_camera
	world = p_world
	fx = p_fx
	sfx = p_sfx
	_rng.randomize()
	pivot = Node3D.new()
	pivot.name = "ViewmodelPivot"
	add_child(pivot)
	models = Models.new(world)
	models.apply_camo(camo)
	_build_weapons()
	_arm_r = models.build_forearm()
	_arm_l = models.build_forearm()
	for arm in [_arm_r, _arm_l]:
		(arm as Node3D).get_node("cuff").visible = false
		add_child(arm)
	heal = BloodHeal.new()
	heal.name = "BloodHeal"
	add_child(heal)
	heal.call("build", models)
	heal.moment.connect(_on_heal_moment)
	heal.healed.connect(func(n: int) -> void: heal_event.emit("amount", n))
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.4)
	_flash_light.light_energy = 2.2
	_flash_light.omni_range = 4.0
	_flash_light.shadow_enabled = false
	_flash_light.visible = false
	add_child(_flash_light)
	showcase_cam = Camera3D.new()
	showcase_cam.near = 0.02
	showcase_cam.fov = 50.0
	add_child(showcase_cam)
	_last_yaw = player.get("_yaw_deg")
	_last_pitch = player.get("_pitch_deg")
	player.connect("landed", _on_landed)
	player.connect("jumped", _on_jumped)
	player.connect("mantle_started", _on_mantle)
	_select(0, true)


func _make_weapon(id: String) -> Dictionary:
	if id == "":
		# Empty primary slot (Battle Royale start): a hidden placeholder that SWAP skips.
		var ph := _make_weapon("pistol")
		ph["empty"] = true
		ph["ammo"] = 0
		ph["reserve"] = 0
		return ph
	var def: Dictionary
	var model: Dictionary
	var clips: Dictionary
	if id == "knife":
		def = (WEAPON_DEFS[3] as Dictionary).duplicate(true)
		model = models.build_knife()
		clips = Clips.knife_set()
	else:
		def = (Catalog.GUNS[id] as Dictionary).duplicate(true)
		def["id"] = id
		def["melee"] = false
		def["auto"] = def["action"] == "auto"
		var pose: Dictionary = Catalog.POSES[def["class"]]
		for key: String in pose.keys():
			def[key] = pose[key]
		def["hip_rot"] = Vector3(0, 1, 0)
		model = GunModel.new(models).build(id, def)
		def["profile"] = model["profile"]
		def["ads_pos"] = model["ads_pos"]
		clips = Clips.gun_set(def["profile"])
		if def["action"] == "pump":
			clips["cycle"] = Clips.pump_clip(def["profile"])
			clips["reload_tac"] = Clips.shells_clip(def["profile"], float(def["tac_time"]), 3)
			clips["reload_empty"] = Clips.shells_clip(def["profile"], float(def["empty_time"]), 4)
		elif def["action"] == "bolt":
			clips["cycle"] = Clips.bolt_clip(def["profile"])
	var root: Node3D = model["root"]
	root.visible = false
	pivot.add_child(root)
	var w := {
		"def": def, "model": model, "clips": clips,
		"ammo": int(def["mag"]), "reserve": int(def["reserve"]), "drawn": false,
	}
	_add_muzzle_flash(w)
	_apply_evo(w)
	var lh: Node3D = model["parts"]["lh"]
	var lh_rest: Transform3D = lh.get_meta("rest")
	clips["throw"] = Clips.throw_clip(lh_rest.origin)
	return w


func _build_weapons() -> void:
	for w in weapons:
		(w["model"]["root"] as Node3D).queue_free()
	weapons.clear()
	for id in loadout:
		weapons.append(_make_weapon(id))
	slots_changed.emit()


## Index of the pistol / knife slot (they follow the guns).
func pistol_slot() -> int:
	return loadout.find("pistol")


## Weapons for the HUD weapon table: [{"idx", "name", "short"}], empty slots skipped.
func slots() -> Array:
	var out: Array = []
	for i in weapons.size():
		var w: Dictionary = weapons[i]
		if bool(w.get("empty", false)):
			continue
		out.append({"idx": i, "name": String(w["def"]["name"]), "short": String(w["def"]["name"]).split(" ")[0]})
	return out


## Carry several guns (Loadout: pick up to three). The first is the main gun.
func set_guns(list: Array) -> void:
	var clean: Array[String] = []
	for g in list:
		var id := String(g)
		if Catalog.GUNS.has(id) and id != "pistol" and not clean.has(id) and clean.size() < MAX_GUNS:
			clean.append(id)
	if clean.is_empty():
		clean.append("ar")
	guns = clean
	var want: Array[String] = []
	want.append_array(clean)
	want.append_array(["pistol", "knife"])
	if want == loadout:
		return
	var keep := String(loadout[cur]) if cur < loadout.size() else ""
	loadout = want
	if pivot == null:
		return
	_cancel_action()
	_build_weapons()
	set_camo(camo)
	var idx := loadout.find(keep)
	_select(idx if idx >= 0 else 0, true)


## First-person sleeves and gloves match the selected character.
func set_outfit(outfit_name: String) -> void:
	if models != null:
		models.call("apply_outfit", outfit_name)


# ==============================================================================
# EVO GUNS
# ==============================================================================

## Re-apply Evo skins and effects (after an upgrade or a switch in the menu).
func refresh_evo() -> void:
	for w in weapons:
		_apply_evo(w)


func evo_level() -> int:
	if weapons.is_empty():
		return 0
	return int(current().get("evo", 0))


func _apply_evo(w: Dictionary) -> void:
	var def: Dictionary = w["def"]
	var id := String(def.get("id", ""))
	var lv := 0 if bool(w.get("empty", false)) else Evo.level(id)
	w["evo"] = lv
	var model: Dictionary = w["model"]
	var mesh: MeshInstance3D = model.get("gun_mesh")
	if w.has("evo_trail") and is_instance_valid(w["evo_trail"]):
		(w["evo_trail"] as Node).queue_free()
	w.erase("evo_trail")
	w["evo_mat"] = EvoFx.apply_skin(mesh, id, lv)
	w["evo_paint"] = mesh.material_overlay if (mesh != null and lv >= 5) else null
	(w["clips"] as Dictionary).erase("evo_inspect")
	# Armour kit on the gun (and crystal plates on the magazine).
	if mesh != null:
		var glb: Node3D = mesh.owner if mesh.owner is Node3D else mesh.get_parent()
		w["evo_kit"] = EvoKit.rebuild(id, lv, glb, (model["parts"] as Dictionary).get("mag"), String(def.get("optic", "")) if lv >= 1 else "")
		# Molten Lava camo: shows on any gun without the full Evo repaint (LV5+).
		# On LV1-4 Evo guns the Evo glow still runs on top of the lava.
		var lava := lv < 5 and camo == "Molten Lava" and not bool(def.get("melee", false))
		for c in glb.get_children():
			if c.name == "EvoOptic":
				glb.remove_child(c)
				c.queue_free()
		if lava:
			var aabb := mesh.get_aabb()
			var lm := ShaderMaterial.new()
			lm.shader = LAVA
			lm.set_shader_parameter("gun_len", aabb.size.z)
			lm.set_shader_parameter("z_front", aabb.position.z)
			lm.next_pass = w.get("evo_mat")
			mesh.material_overlay = lm
			if lv <= 0:
				EvoKit.build_skin_optic("lava", glb, String(def.get("optic", "")))
		# The themed reticle replaces the plain red dot.
		var body: Node3D = (model["parts"] as Dictionary).get("body")
		if body != null and body.has_node("BaseOptic"):
			# The themed sight replaces the plain boxed red dot completely.
			(body.get_node("BaseOptic") as Node3D).visible = not (lv >= 1 or lava) or String(def.get("optic", "")) != "red_dot"
		if body != null:
			for n in body.get_children():
				if n is MeshInstance3D and (n as MeshInstance3D).mesh is SphereMesh:
					(n as MeshInstance3D).visible = lv <= 0 and not lava
	# Evo reloads & first-draw at high levels (same timing as normal).
	var clips: Dictionary = w["clips"]
	if not clips.has("reload_tac_base") and clips.has("reload_tac"):
		clips["reload_tac_base"] = clips["reload_tac"]
		clips["reload_empty_base"] = clips["reload_empty"]
	if not clips.has("first_draw_base") and clips.has("first_draw"):
		clips["first_draw_base"] = clips["first_draw"]
	if clips.has("reload_tac_base"):
		clips["reload_tac"] = clips["reload_tac_base"]
		clips["reload_empty"] = clips["reload_empty_base"]
		if lv >= 5 and def.has("profile") and def.get("action", "") != "pump":
			var sprof: Dictionary = def["profile"]
			var sc := Clips.seraph_reload(sprof)
			clips["reload_tac"] = Clips.retime(sc, float(def["tac_time"]))
			var se := sc.duplicate(true)
			se["name"] = "reload_empty"
			clips["reload_empty"] = Clips.retime(se, float(def["empty_time"]))
		elif lv >= 7 and def.has("profile") and def.get("action", "") != "pump":
			var prof: Dictionary = def["profile"]
			clips["reload_tac"] = Clips.retime(Clips.evo_reload(prof, false), float(def["tac_time"]))
			clips["reload_empty"] = Clips.retime(Clips.evo_reload(prof, true), float(def["empty_time"]))
	if clips.has("first_draw_base"):
		clips["first_draw"] = Clips.evo_first_draw(def["profile"]) if (lv >= 5 and def.has("profile")) else clips["first_draw_base"]
	# Muzzle flash takes the Evo colour from level 2.
	var flash: Node3D = w.get("flash")
	if flash != null:
		var col := Color(1.0, 0.9, 0.7)
		if lv >= 2:
			col = (Evo.theme(id)["b"] as Color).lerp(Color.WHITE, 0.25)
		var fm: StandardMaterial3D = (flash.get_child(0) as MeshInstance3D).material_override
		fm.albedo_color = col
	if lv <= 0 or mesh == null:
		return
	EvoKit.set_kills(w.get("evo_kit"), int(w.get("evo_kills", 0)), false)
	if lv >= 4:
		var aabb := mesh.get_aabb()
		var trail := EvoFx.make_trail(id, aabb.size.z)
		trail.position = aabb.get_center()
		mesh.add_child(trail)
		w["evo_trail"] = trail
	if lv >= 5 and def.has("profile"):
		w["clips"]["evo_inspect"] = Clips.evo_inspect(def["profile"], id)


## An enemy died to your gun: Evo kill effects (level 5+) & counter/streak (level 1+).
func evo_kill(pos: Vector3, headshot: bool) -> void:
	var lv := evo_level()
	if lv <= 0:
		return
	var w := current()
	var total := int(w.get("evo_kills", 0)) + 1
	w["evo_kills"] = total
	_evo_streak += 1
	_buddy_spin = 1.0
	EvoKit.set_kills(w.get("evo_kit"), total, true)
	_evo_surge = 1.0
	if lv < 5 or evo_fx == null:
		return
	evo_fx.kill(pos, String(w["def"]["id"]), lv, headshot)


func _evo_summon() -> void:
	if evo_fx == null or evo_level() < 6:
		return
	evo_fx.summon_view(self, Vector3(0.16, 0.07, -0.96), String(current()["def"]["id"]), 0.64, 3.3)
	_evo_surge = 1.0


## Themed burst during Evo reloads: lightning, embers, venom or frost.
func _evo_moment(at: Node3D, strong: bool, muzzle: bool = false) -> void:
	if evo_fx == null or at == null:
		return
	var id := String(current()["def"]["id"])
	var dir := -camera.global_basis.z if muzzle else camera.global_basis.y * -0.3 - camera.global_basis.z * 0.2
	evo_fx.flare(at.global_position, dir, id, strong)
	_evo_surge = 1.0 if strong else maxf(_evo_surge, 0.6)
	_play_sound(evo_fx.call("moment_sound", id), -4.0 if strong else -7.0)


func _update_evo(delta: float) -> void:
	var w := current()
	var lv := int(w.get("evo", 0))
	if lv <= 0:
		return
	_evo_surge = maxf(0.0, _evo_surge - delta * 0.9)
	_evo_heat = maxf(0.0, _evo_heat - delta * 0.42)
	var streak_norm := clampf(float(_evo_streak) / 4.0, 0.0, 1.0)
	if action_kind == "":
		_evo_flex_target = 0.0
	_evo_flex = move_toward(_evo_flex, _evo_flex_target, delta * (5.0 if _evo_flex_target > _evo_flex else 2.5))
	var kit: Node3D = w.get("evo_kit")
	if kit != null and is_instance_valid(kit) and kit.has_meta("ammo_counter"):
		var am: Label3D = kit.get_meta("ammo_counter")
		var t := "%02d" % int(w.get("ammo", 0))
		if is_instance_valid(am) and am.text != t:
			am.text = t
			am.modulate = Color(1.0, 0.35, 0.25) if int(w.get("ammo", 0)) <= int(int(w["def"]["mag"]) * 0.2) else (Evo.theme(String(w["def"]["id"]))["a"] as Color).lerp(Color.WHITE, 0.45)
	if kit != null and is_instance_valid(kit):
		EvoKit.set_ammo_frac(kit, float(w.get("ammo", 0)) / maxf(1.0, float(w["def"]["mag"])))
	_update_buddy(delta, lv)
	if kit != null and is_instance_valid(kit):
		var eased := _evo_flex * _evo_flex * (3.0 - 2.0 * _evo_flex)
		EvoKit.set_flex(kit, eased)
		EvoKit.set_ads(kit, ads_w > 0.45)
		EvoKit.set_flare(kit, _evo_surge)
		var spin_rate := 1.4 + _evo_surge * 7.0 + _evo_heat * 5.0 + streak_norm * 3.5
		EvoKit.tick(kit, delta, spin_rate, _evo_heat, streak_norm)
	var mat: ShaderMaterial = w.get("evo_mat")
	if mat != null:
		mat.set_shader_parameter("surge", _evo_surge * _evo_surge)
		mat.set_shader_parameter("heat", _evo_heat)
		mat.set_shader_parameter("streak", streak_norm)
	var paint: ShaderMaterial = w.get("evo_paint")
	if paint != null:
		paint.set_shader_parameter("heat", _evo_heat)
		paint.set_shader_parameter("streak", streak_norm)
	var trail: CPUParticles3D = w.get("evo_trail")
	if trail != null and is_instance_valid(trail):
		# A stream while moving, short puffs when standing still.
		var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
		var moving := speed > 0.8
		var puff := fmod(_time, 1.6) < (0.35 if quality > 0 else 0.15)
		# No particles drifting across the sight picture while aiming.
		trail.emitting = (moving or puff) and not showcase_hidden and not is_melee() and ads_w < 0.3


## Swap the primary weapon (from the Loadout screen).
func set_primary(id: String) -> void:
	if not Catalog.GUNS.has(id) or (not guns.is_empty() and guns[0] == id):
		return
	var list: Array = [id]
	for g in guns:
		if g != id:
			list.append(g)
	set_guns(list)


## Battle Royale start: pistol and knife only, little ammo, no grenades.
func set_br_loadout() -> void:
	_cancel_action()
	loadout = ["", "pistol", "knife"]
	_build_weapons()
	weapons[1]["ammo"] = 12
	weapons[1]["reserve"] = 24
	grenades_left = 0
	set_camo(camo)
	_select(1, true)
	grenades_changed.emit(grenades_left)


## Back to the normal loadout after Battle Royale.
func reset_loadout(primary: String) -> void:
	var want: Array[String] = []
	want.append_array(guns if not guns.is_empty() else [primary])
	want.append_array(["pistol", "knife"])
	if loadout == want:
		return
	_cancel_action()
	loadout = want
	_build_weapons()
	set_camo(camo)
	refill()
	_select(0, true)


## Swap the primary for a gun picked up off the floor. Returns the old one.
func pick_up(id: String, ammo: int, reserve: int) -> Dictionary:
	# Replace the gun in your hands if it is one of your guns, else the first gun slot.
	var slot := cur if cur < pistol_slot() else 0
	var old := {"id": loadout[slot], "ammo": int(weapons[slot]["ammo"]), "reserve": int(weapons[slot]["reserve"])}
	var was_empty := bool(weapons[slot].get("empty", false))
	_cancel_action()
	loadout[slot] = id
	(weapons[slot]["model"]["root"] as Node3D).queue_free()
	weapons[slot] = _make_weapon(id)
	weapons[slot]["ammo"] = ammo
	weapons[slot]["reserve"] = reserve
	set_camo(camo)
	_select(slot, false)
	slots_changed.emit()
	if was_empty:
		old["id"] = ""
	return old


## Theme of the scope view for the current gun: {"style": int, "col": Color}, or {} for the plain scope.
func scope_theme() -> Dictionary:
	if weapons.is_empty():
		return {}
	var w := current()
	var lv := int(w.get("evo", 0))
	if lv <= 0:
		if camo == "Molten Lava":
			return {"style": 4, "col": Color(1.0, 0.5, 0.1)}
		return {}
	var id := String(w["def"]["id"])
	var th := Evo.theme(id)
	return {"style": int(EvoKit.RETICLE_STYLE.get(String(th["animal"]), 0)), "col": (th["b"] as Color).lerp(th["a"] as Color, 0.35)}


func is_scoped() -> bool:
	return not is_melee() and String(current()["def"].get("optic", "")) == "scope" and ads_w > 0.85


# ==============================================================================
# PUBLIC INPUT
# ==============================================================================

func current() -> Dictionary:
	return weapons[cur]


func is_melee() -> bool:
	return bool(current()["def"]["melee"])


func set_trigger(held: bool) -> void:
	trigger_held = held


func request_reload() -> void:
	var w := current()
	if is_melee() or action_kind in ["reload", "holster", "equip", "first_draw"]:
		return
	if int(w["ammo"]) >= int(w["def"]["mag"]) or int(w["reserve"]) <= 0:
		return
	_cancel_action()
	var empty := int(w["ammo"]) == 0
	_play(w["clips"]["reload_empty" if empty else "reload_tac"], "reload")


func request_inspect(long: bool) -> void:
	if action_kind != "" and action_kind != "inspect":
		return
	if is_sprinting():
		return
	var clips: Dictionary = current()["clips"]
	var evo_clip: Dictionary = clips.get("evo_inspect", {})
	if long:
		if action_kind == "inspect" and (String(action["name"]) == "inspect_long" or String(action["name"]) == "inspect_evo"):
			return
		_cancel_action()
		if not evo_clip.is_empty():
			_play(evo_clip, "inspect")
			return
		_play(clips["inspect_long"], "inspect")
		_evo_summon()
		return
	if action_kind == "inspect":
		return
	if not evo_clip.is_empty() and _rng.randf() < 0.65:
		_play(evo_clip, "inspect")
		return
	var options: Array = clips["inspects"]
	var pick: Dictionary = options[_rng.randi() % options.size()]
	var guard := 0
	while String(pick["name"]) == _last_inspect and guard < 6:
		pick = options[_rng.randi() % options.size()]
		guard += 1
	_last_inspect = String(pick["name"])
	_play(pick, "inspect")


func request_swap() -> void:
	if action_kind in ["holster"]:
		return
	_pending_swap = (cur + 1) % weapons.size()
	if bool(weapons[_pending_swap].get("empty", false)):
		_pending_swap = (_pending_swap + 1) % weapons.size()
	_cancel_action()
	_play(current()["clips"]["holster"], "holster")


func select_weapon(idx: int) -> void:
	if idx == cur or idx < 0 or idx >= weapons.size():
		return
	_pending_swap = idx
	_cancel_action()
	_play(current()["clips"]["holster"], "holster")


## Blood-crystal heal. Returns false if busy (switching, throwing...).
func start_heal() -> bool:
	if not alive or action_kind in ["holster", "equip", "first_draw", "throw", "heal"]:
		return false
	_cancel_action()
	trigger_held = false
	_play(Clips.heal_clip(float(BloodHeal.LENGTH)), "heal")
	(current()["model"]["parts"]["lh"] as Node3D).visible = false
	_arm_l.visible = true
	heal.call("start")
	return true


func is_healing() -> bool:
	return action_kind == "heal"


func _on_heal_moment(n: String) -> void:
	match n:
		"cut":
			_play_sound("heal_slice", -3.0)
		"freeze":
			_play_sound("evo_frost", -6.0)
		"jab":
			_play_sound("heal_jab", -2.0)
			_play_sound("heal_drain", -8.0)
	heal_event.emit(n, 0)


func request_grenade() -> void:
	if not alive or grenades_left <= 0:
		return
	if action_kind in ["holster", "equip", "first_draw", "throw"]:
		return
	_cancel_action()
	trigger_held = false
	for w in weapons:
		_hand_grenade(w).visible = false
	_play(current()["clips"]["throw"], "throw")
	_arm_l.visible = true
	(current()["model"]["parts"]["lh"] as Node3D).visible = true


func _hand_grenade(w: Dictionary) -> Node3D:
	if w.has("hand_grenade"):
		return w["hand_grenade"]
	var lh: Node3D = w["model"]["parts"]["lh"]
	var g: Node3D
	if grenade_factory.is_valid():
		g = grenade_factory.call()
	else:
		g = Node3D.new()
	g.position = Vector3(0.0, 0.0, -0.035)
	g.visible = false
	for mi in g.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lh.add_child(g)
	w["hand_grenade"] = g
	return g


## Death / respawn
func set_alive(on: bool) -> void:
	alive = on
	_cancel_action()
	trigger_held = false
	if not on:
		_evo_streak = 0
		_evo_heat = 0.0
	pivot.visible = on
	_arm_r.visible = on
	_arm_l.visible = on and not is_melee()
	if on:
		_play(current()["clips"]["equip"], "equip")


func refill() -> void:
	for w in weapons:
		w["ammo"] = int(w["def"]["mag"])
		w["reserve"] = int(w["def"]["reserve"])
	grenades_left = MAX_GRENADES
	slide_locked = false
	ammo_changed.emit()
	grenades_changed.emit(grenades_left)


func set_showcase(on: bool) -> void:
	showcase = on
	showcase_cam.current = on
	if not on:
		camera.current = true


func is_sprinting() -> bool:
	var s: String = player.state_machine.get_state_name()
	return s == "SPRINT" or s == "TAC_SPRINT"


func weapon_name() -> String:
	return String(current()["def"]["name"])


## Short weapon name for the kill feed, e.g. "AR-4".
func short_name() -> String:
	return weapon_name().split(" ")[0]


func ammo_text() -> String:
	if is_melee():
		return "—"
	var w := current()
	return "%d / %d" % [int(w["ammo"]), int(w["reserve"])]


func state_text() -> String:
	return action_kind.to_upper() if action_kind != "" else ("ADS" if ads_w > 0.5 else "READY")


# ==============================================================================
# CLIPS
# ==============================================================================

func _play(c: Dictionary, kind: String) -> void:
	action = c
	action_kind = kind
	action_time = 0.0
	_ev_index = 0


func _cancel_action() -> void:
	if action_kind == "":
		return
	# Snapshot current offsets so the weapon eases back instead of snapping.
	for part_name: String in action["tracks"].keys():
		var s := _sample_track(action["tracks"][part_name], action_time)
		var rot: Vector3 = s[1]
		rot = Vector3(wrapf(rot.x, -180.0, 180.0), wrapf(rot.y, -180.0, 180.0), wrapf(rot.z, -180.0, 180.0))
		_blend[part_name] = [s[0], rot]
	if action_kind == "reload":
		_restore_mag_visibility()
	if action_kind == "throw":
		_hand_grenade(current()).visible = false
		if is_melee():
			_arm_l.visible = false
			(current()["model"]["parts"]["lh"] as Node3D).visible = false
	if action_kind == "heal":
		heal.call("stop")
		(current()["model"]["parts"]["lh"] as Node3D).visible = not is_melee()
		heal_event.emit("cancel", 0)
	action = {}
	action_kind = ""


func _restore_mag_visibility() -> void:
	var parts: Dictionary = current()["model"]["parts"]
	(parts["mag"] as Node3D).visible = true


func _ease(e: String, u: float) -> float:
	match e:
		"linear":
			return u
		"out":
			return 1.0 - pow(1.0 - u, 3.0)
		"in":
			return u * u * u
		"back":
			var c1 := 1.70158
			var c3 := c1 + 1.0
			return 1.0 + c3 * pow(u - 1.0, 3.0) + c1 * pow(u - 1.0, 2.0)
		_:
			return u * u * (3.0 - 2.0 * u)


## Returns [pos, rot] for a track at time t.
func _sample_track(keys: Array, t: float) -> Array:
	if keys.is_empty():
		return [Vector3.ZERO, Vector3.ZERO]
	var first: Array = keys[0]
	if t <= float(first[0]):
		return [first[1], first[2]]
	for i in range(1, keys.size()):
		var b: Array = keys[i]
		if t <= float(b[0]):
			var a: Array = keys[i - 1]
			var span := maxf(0.0001, float(b[0]) - float(a[0]))
			var u := _ease(String(b[3]), clampf((t - float(a[0])) / span, 0.0, 1.0))
			var pa: Vector3 = a[1]
			var pb: Vector3 = b[1]
			var ra: Vector3 = a[2]
			var rb: Vector3 = b[2]
			return [pa.lerp(pb, u), ra.lerp(rb, u)]
	var last: Array = keys[keys.size() - 1]
	return [last[1], last[2]]


func _update_action(delta: float) -> void:
	if action_kind == "":
		return
	action_time += delta
	var events: Array = action["events"]
	while _ev_index < events.size() and action_time >= float(events[_ev_index][0]):
		_on_event(String(events[_ev_index][1]))
		_ev_index += 1
	if action_time >= float(action["length"]):
		var kind := action_kind
		action = {}
		action_kind = ""
		if kind == "holster":
			_select(_pending_swap, false)
		elif kind == "reload":
			_restore_mag_visibility()
		elif kind == "throw" and is_melee():
			_arm_l.visible = false
			(current()["model"]["parts"]["lh"] as Node3D).visible = false
		elif kind == "heal":
			heal.call("stop")
			(current()["model"]["parts"]["lh"] as Node3D).visible = not is_melee()


func _on_event(ev: String) -> void:
	var w := current()
	var parts: Dictionary = w["model"]["parts"]
	match ev:
		"mag_drop":
			var mag: Node3D = parts["mag"]
			if fx != null:
				fx.drop_mag(mag, player.velocity + camera.global_basis.y * -1.2 + camera.global_basis.z * 0.4)
			mag.visible = false
		"mag_show":
			(parts["mag"] as Node3D).visible = true
		"ammo_refill":
			var need := int(w["def"]["mag"]) - int(w["ammo"])
			var take := mini(need, int(w["reserve"]))
			w["ammo"] = int(w["ammo"]) + take
			w["reserve"] = int(w["reserve"]) - take
			ammo_changed.emit()
		"shell_in":
			_play_sound("mag_in", -6.0)
		"slide_release":
			slide_locked = false
			_play_sound("bolt_fwd", -2.0)
		"grenade_show":
			_hand_grenade(w).visible = true
		"throw_release":
			_hand_grenade(w).visible = false
			grenades_left -= 1
			grenades_changed.emit(grenades_left)
			var b := camera.global_basis
			var from := camera.global_position - b.z * 0.45 - b.x * 0.12 - b.y * 0.05
			var vel: Vector3 = -b.z * 17.0 + Vector3.UP * 3.5 + player.velocity
			grenade_thrown.emit(from, vel)
		"melee_hit":
			_melee(false)
		"melee_heavy":
			_melee(true)
		"evo_summon":
			_evo_summon()
			_evo_flex_target = 1.0
		"evo_kit_open":
			_evo_flex_target = 1.0
		"evo_kit_close":
			_evo_flex_target = 0.0
		"evo_mag_out":
			_evo_moment(parts["mag"] as Node3D, false)
		"evo_mag_in":
			_evo_moment(parts["mag"] as Node3D, true)
		"evo_bolt":
			var mz: Node3D = (w["model"]["markers"] as Dictionary).get("muzzle")
			_evo_moment(mz, true, true)
		"seraph_dissolve":
			# The old magazine breaks up into gold feathers and light.
			var m: Node3D = parts["mag"]
			if evo_fx != null:
				evo_fx.call("feathers", m.global_position, String(current()["def"]["id"]))
			m.visible = false
			_play_sound("evo_seraph_dissolve" if _evo_animal(current()) == "seraph" else "evo_magout_" + _evo_animal(current()), -5.0)
		"seraph_gather":
			var m: Node3D = parts["mag"]
			if evo_fx != null:
				evo_fx.call("gather", m.global_position, String(current()["def"]["id"]))
			_evo_surge = maxf(_evo_surge, 0.5)
			_play_sound("evo_seraph_rise" if _evo_animal(current()) == "seraph" else "evo_summon", -6.0)
		"seraph_form":
			# The new magazine appears inside a shell of light that fades.
			var m: Node3D = parts["mag"]
			m.visible = true
			_seraph_shell(m)
		"seraph_lock":
			_evo_moment(parts["mag"] as Node3D, true)
			_evo_flex = 0.15      # wings fold for an instant, then beat open again
			_evo_flex_target = 1.0
			_evo_surge = 1.0
		"evo_roar":
			_evo_surge = 1.0
			_play_sound("evo_roar", -4.0)
		"mag_out", "mag_in":
			# Evo guns use their theme's magazine sounds.
			if int(w.get("evo", 0)) >= 1:
				_play_sound(("evo_magout_" if ev == "mag_out" else "evo_magin_") + _evo_animal(w), -3.0)
			else:
				_play_sound(ev, -3.0)
		_:
			_play_sound(ev, -6.0 if ev == "cloth" else -3.0)


func _seraph_shell(mag: Node3D) -> void:
	var w := current()
	var top: bool = (w["def"] as Dictionary).get("mag_top", false)
	var shell := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.056, 0.04, 0.37) if top else Vector3(0.036, 0.14, 0.07)
	shell.mesh = bm
	if not top:
		shell.position = Vector3(0, -0.07, 0)
	var th := Evo.theme(String((w["def"] as Dictionary).get("id", "")))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = false
	var c: Color = th.get("a", Color(1, 0.8, 0.4))
	m.albedo_color = Color(c.r, c.g, c.b, 0.9)
	shell.material_override = m
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mag.add_child(shell)
	shell.scale = Vector3.ONE * 1.25
	var tw := shell.create_tween().set_parallel(true)
	tw.tween_property(shell, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(shell.queue_free)


var _buddy: Node3D
var _buddy_gun := ""
var _buddy_t := 0.0
var _buddy_spin := 0.0


## Evo buddy: a small floating companion in the skin's style that hovers by
## your left shoulder (LV5+), bobs, watches where you look and spins with a
## flash when you get a kill.
func _update_buddy(delta: float, lv: int) -> void:
	var gid := String(current()["def"].get("id", ""))
	var want := lv >= 5 and alive_view()
	if not want:
		if _buddy != null:
			_buddy.visible = false
		return
	if _buddy == null or _buddy_gun != gid:
		if _buddy != null:
			_buddy.queue_free()
		_buddy = EvoKit.make_buddy(gid)
		_buddy_gun = gid
		_buddy.scale = Vector3.ONE * 1.5
		camera.add_child(_buddy)
	_buddy.visible = ads_w < 0.5
	_buddy_t += delta
	_buddy_spin = maxf(0.0, _buddy_spin - delta * 1.6)
	var sway := Vector3(sin(_buddy_t * 1.3) * 0.012, sin(_buddy_t * 2.1) * 0.016, 0.0)
	_buddy.position = Vector3(-0.27, 0.12, -0.62) + sway
	_buddy.rotation.y = sin(_buddy_t * 0.8) * 0.4 + _buddy_spin * TAU * 2.0
	EvoKit.tick_buddy(_buddy, delta, _evo_surge)


func alive_view() -> bool:
	return visible and camera != null


func _evo_animal(w: Dictionary) -> String:
	return String(Evo.theme(String((w["def"] as Dictionary).get("id", ""))).get("animal", "wolf"))


func _play_sound(sound: String, vol: float = 0.0) -> void:
	if sfx != null:
		sfx.play(sound, vol)


func _select(idx: int, instant: bool) -> void:
	if bool(weapons[idx].get("empty", false)):
		idx = (idx + 1) % weapons.size()
	for i in weapons.size():
		(weapons[i]["model"]["root"] as Node3D).visible = i == idx
	cur = idx
	_pending_swap = -1
	_blend.clear()
	slide_locked = (not is_melee()) and current()["def"]["id"] == "pistol" and int(current()["ammo"]) == 0
	_arm_l.visible = not is_melee()
	var w := current()
	if instant:
		w["drawn"] = true
		_play(w["clips"]["first_draw"], "first_draw")
	elif not bool(w["drawn"]):
		w["drawn"] = true
		_play(w["clips"]["first_draw"], "first_draw")
	else:
		_play(w["clips"]["equip"], "equip")
	weapon_changed.emit(weapon_name())
	ammo_changed.emit()


# ==============================================================================
# PLAYER EVENTS
# ==============================================================================

func _on_landed(intensity: float) -> void:
	_impact_pos.velocity += Vector3(0, -0.55 * intensity, 0.1 * intensity)
	_impact_rot.velocity += Vector3(-45.0 * intensity, 0, 10.0 * intensity)


func _on_jumped() -> void:
	_impact_pos.velocity += Vector3(0, 0.25, 0)
	_impact_rot.velocity += Vector3(18.0, 0, -6.0)


func _on_mantle() -> void:
	if action_kind == "" or action_kind == "inspect":
		_cancel_action()
		_play(current()["clips"]["mantle"], "mantle")


# ==============================================================================
# FRAME UPDATE
# ==============================================================================

func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("weapons", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	if player == null or weapons.is_empty():
		return
	if not alive:
		trigger_held = false
		_update_action(delta)
		return
	_time += delta
	_since_shot += delta
	_bolt_kick_t += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	_update_action(delta)
	if heal != null and bool(heal.get("active")):
		heal.call("step", delta)
	_update_weights(delta)
	_update_fire(delta)
	_update_recoil_recovery(delta)
	_compose_pivot(delta)
	_compose_parts(delta)
	_update_arms()
	_update_flash(delta)
	_update_evo(delta)
	if showcase:
		_update_showcase(delta)
	_trigger_was = trigger_held


func _approach(v: float, target: float, rate: float, delta: float) -> float:
	return lerpf(v, target, 1.0 - exp(-rate * delta))


func _update_weights(delta: float) -> void:
	var state: String = player.state_machine.get_state_name()
	var ads_held: bool = player.get("is_ads_held")
	var busy := action_kind in ["reload", "holster", "equip", "first_draw", "mantle", "throw"]
	var melee := is_melee()

	# Inspect cancels into aim / sprint.
	if action_kind == "inspect" and ((ads_held and not melee) or state == "SPRINT" or state == "TAC_SPRINT" or state == "SLIDE"):
		_cancel_action()

	# Knife: ADS button performs a heavy stab instead of aiming.
	if melee and ads_held and action_kind == "":
		_play(current()["clips"]["stab"], "melee")

	var want_ads := ads_held and not melee and not busy and state != "SLIDE" and state != "SPRINT" and state != "TAC_SPRINT"
	var ads_time: float = current()["def"].get("ads_time", 0.2)
	ads_w = move_toward(ads_w, 1.0 if want_ads else 0.0, delta / ads_time)

	var pose_ok := action_kind == "" or action_kind == "inspect"
	sprint_w = _approach(sprint_w, 1.0 if (state == "SPRINT" and pose_ok) else 0.0, 9.0, delta)
	tac_w = _approach(tac_w, 1.0 if (state == "TAC_SPRINT" and pose_ok) else 0.0, 8.0, delta)
	slide_w = _approach(slide_w, 1.0 if state == "SLIDE" else 0.0, 10.0, delta)
	crouch_w = _approach(crouch_w, 1.0 if state == "CROUCH" else 0.0, 8.0, delta)
	air_w = _approach(air_w, 1.0 if state == "AIR" else 0.0, 6.0, delta)
	ground_w = _approach(ground_w, 1.0 if player.is_on_floor() else 0.0, 10.0, delta)

	# Pull the weapon back when pressed against a wall.
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var from := camera.global_position
	var to := from - camera.global_basis.z * 0.85
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	var hit: Dictionary = space.intersect_ray(q)
	var wall_target := 0.0
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		wall_target = clampf(1.0 - (from.distance_to(hp) - 0.35) / 0.5, 0.0, 1.0)
	wall_w = _approach(wall_w, wall_target, 10.0, delta)

	# Firing blocks sprinting (sprint-to-fire).
	player.set("sprint_blocked", trigger_held and not melee)
	var scoped := is_scoped()
	pivot.visible = not scoped and not showcase_hidden
	_arm_r.visible = pivot.visible
	_arm_l.visible = pivot.visible and (not melee or action_kind == "throw" or action_kind == "heal")
	var fov_target := float(current()["def"].get("scope_fov", 0.0)) if scoped else 0.0
	player.camera_feel.fov_override = fov_target
	player.set("scope_sens_mult", (fov_target / 78.0) if scoped else 1.0)


func _update_fire(delta: float) -> void:
	var w := current()
	var def: Dictionary = w["def"]
	var pressed := trigger_held and not _trigger_was
	if bool(def["melee"]):
		if trigger_held and (action_kind == "" or action_kind == "inspect"):
			_cancel_action()
			_melee_alt = not _melee_alt
			_play(w["clips"]["slash_l" if _melee_alt else "slash_r"], "melee")
		return
	if not trigger_held:
		_shots_in_burst = 0
		return
	if action_kind == "inspect" or action_kind == "mantle" or (action_kind == "heal" and pressed):
		_cancel_action()   # shooting interrupts a heal
	if action_kind != "":
		return
	if sprint_w > 0.35 or tac_w > 0.35 or wall_w > 0.7:
		return
	if not bool(def["auto"]) and not pressed:
		return
	if _cooldown > 0.0:
		return
	if int(w["ammo"]) <= 0:
		if pressed:
			_play_sound("dry_fire", -4.0)
			request_reload()
		return
	_fire(w)
	_cooldown = 60.0 / float(def["rpm"])


const Admin := preload("res://game/util/admin.gd")


## Admin auto aim: turn the view onto the head of the nearest visible enemy
## bot within a wide cone in front of you.
func _auto_aim() -> void:
	var from := camera.global_position
	var fwd := -camera.global_basis.z
	var best: Vector3 = Vector3.INF
	var best_score := INF
	var space := camera.get_world_3d().direct_space_state
	for b in player.get_tree().get_nodes_in_group("rl_targets"):
		if not is_instance_valid(b) or not (b as Node3D).is_visible_in_tree():
			continue
		# bots: alive and not on your side; LAN players: alive and not a teammate
		if b.get("dead") != null:
			if bool(b.get("dead")) or bool(b.get("is_mate")):
				continue
		elif int(b.get("health")) <= 0 or bool(b.call("is_friend")):
			continue
		var head: Vector3 = (b as Node3D).global_position + Vector3(0, 1.55, 0)
		var sk := (b as Node).find_children("*", "Skeleton3D", true, false)
		if not sk.is_empty():
			var s3: Skeleton3D = sk[0]
			var hb := s3.find_bone("Head")
			if hb >= 0:
				head = s3.global_transform * s3.get_bone_global_pose(hb).origin + Vector3(0, 0.08, 0)
		var to := head - from
		var dist := to.length()
		if dist < 0.5 or dist > 250.0:
			continue
		var ang := rad_to_deg(fwd.angle_to(to / dist))
		if ang > 40.0:
			continue
		var q := PhysicsRayQueryParameters3D.create(from, head)
		q.exclude = [player.get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit.get("collider") != b and not ((hit.get("collider") as Node).has_meta("hit_target") and (hit.get("collider") as Node).get_meta("hit_target") == b):
			continue
		var score := ang * 2.0 + dist * 0.05
		if score < best_score:
			best_score = score
			best = head
	if best == Vector3.INF:
		return
	var d := (best - from).normalized()
	player.set("_yaw_deg", rad_to_deg(atan2(-d.x, -d.z)))
	player.set("_pitch_deg", clampf(rad_to_deg(asin(d.y)), -84.0, 84.0))
	player.call("_apply_look_rotation")
	_last_yaw = player.get("_yaw_deg")
	_last_pitch = player.get("_pitch_deg")


func _fire(w: Dictionary) -> void:
	var def: Dictionary = w["def"]
	if not Admin.cheat("no_reload"):
		w["ammo"] = int(w["ammo"]) - 1
	if Admin.cheat("infinite_ammo"):
		w["reserve"] = maxi(int(w["reserve"]), int(w["def"].get("reserve", 0)))
	_shots_in_burst += 1
	_since_shot = 0.0
	_bolt_kick_t = 0.0
	_flash_t = 0.0
	if int(w.get("evo", 0)) >= 1:
		_evo_heat = minf(1.0, _evo_heat + 0.18)
	if def.get("class", "") == "pistol" and int(w["ammo"]) == 0:
		slide_locked = true
	ammo_changed.emit()
	_play_sound(String(def["sound"]), 0.0)
	# Evo guns (LV2+) add their theme's tail to every shot.
	if int(w.get("evo", 0)) >= 2:
		_play_sound("evo_tail_" + _evo_animal(w), -9.0)

	if Admin.cheat("auto_aim"):
		_auto_aim()
	# Hitscan with spread (shotguns fire several pellets)
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	var spread: float = lerpf(float(def["spread_hip"]), float(def["spread_ads"]), ads_w)
	spread += speed * 0.12 * (1.0 - ads_w * 0.7) + air_w * 2.5
	if Admin.cheat("auto_aim"):
		spread = 0.0   # auto aim shots land where they're aimed (the head)
	var from := camera.global_position
	var range_m: float = def["range"]
	var end_point := from - camera.global_basis.z * range_m
	var pellets := int(def.get("pellets", 1))
	for pi in pellets:
		var dir := -camera.global_basis.z
		var ang := deg_to_rad(spread) * sqrt(_rng.randf())
		var rot_axis := camera.global_basis.x.rotated(dir, _rng.randf() * TAU)
		dir = dir.rotated(rot_axis, ang)
		var to := from + dir * range_m
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
		var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(q)
		var pellet_end := to
		if not hit.is_empty():
			pellet_end = hit["position"]
			# Shotgun pellets lose damage with distance.
			var dmg := int(def["damage"])
			if pellets > 1:
				dmg = int(round(dmg * clampf(1.2 - from.distance_to(pellet_end) / range_m, 0.25, 1.0)))
			_apply_hit(hit, dmg, float(def["head_mult"]))
		if pi == 0:
			end_point = pellet_end
	fired.emit(from, end_point, cur)
	# Pump / bolt action: cycle after each shot.
	if w["clips"].has("cycle") and int(w["ammo"]) > 0:
		_play(w["clips"]["cycle"], "cycle")

	var markers: Dictionary = w["model"]["markers"]
	var muzzle: Marker3D = markers["muzzle"]
	var every := int(def["tracer_every"])
	var lv := int(w.get("evo", 0))
	if lv >= 2 and evo_fx != null:
		# Evo tracers: every shot on single-shot guns, every other shot on autos.
		if not bool(def["auto"]) or _shots_in_burst % 2 == 1:
			evo_fx.tracer(muzzle.global_position, end_point, String(def["id"]))
	elif fx != null and every > 0 and _shots_in_burst % every == 1:
		fx.tracer(muzzle.global_position, end_point)
	if fx != null:
		var eject: Marker3D = markers["eject"]
		var b := camera.global_basis
		var v: Vector3 = b.x * _rng.randf_range(1.6, 2.4) + b.y * _rng.randf_range(1.0, 1.6) + b.z * 0.4 + player.velocity
		fx.eject_shell(Transform3D(b.rotated(b.y, PI * 0.5), eject.global_position), v, def["id"] == "pistol")

	# Viewmodel recoil
	var ads_k := lerpf(1.0, 0.45, ads_w)
	var kick_z: float = def["kick_z"]
	var kick_rot: float = def["kick_rot"]
	_recoil_pos.velocity += Vector3(_rng.randf_range(-0.05, 0.05), kick_z * 3.0, kick_z * 30.0) * ads_k
	_recoil_rot.velocity += Vector3(kick_rot * 30.0, _rng.randf_range(-1.0, 1.0) * kick_rot * 6.0, _rng.randf_range(-1.0, 1.0) * kick_rot * 8.0) * ads_k

	# Aim recoil: actual view climb plus a camera shake
	var pattern: Array = def["recoil_yaw"]
	var yaw_k: float = pattern[(_shots_in_burst - 1) % pattern.size()]
	var pitch_k: float = float(def["recoil_pitch"]) * lerpf(1.0, 0.75, ads_w)
	if Admin.cheat("no_recoil"):
		pitch_k = 0.0
		yaw_k = 0.0
	player.set("_pitch_deg", clampf(float(player.get("_pitch_deg")) + pitch_k, -84.0, 84.0))
	player.set("_yaw_deg", float(player.get("_yaw_deg")) - yaw_k)
	player.call("_apply_look_rotation")
	_recoil_accum += pitch_k
	player.camera_feel.add_recoil_kick(pitch_k * 0.8, yaw_k * 0.6, _rng.randf_range(-0.4, 0.4))
	# Don't let recoil read as look-sway.
	_last_yaw = player.get("_yaw_deg")
	_last_pitch = player.get("_pitch_deg")


func _apply_hit(hit: Dictionary, damage: int, head_mult: float) -> void:
	var collider: Object = hit.get("collider")
	var pos: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	if collider != null and collider.has_meta("hit_target"):
		var target: Object = collider.get_meta("hit_target")
		if Admin.cheat("one_shot"):
			damage = 99999
		var res: Dictionary = target.call("take_hit", damage, head_mult, pos, normal, int(hit.get("shape", 0)))
		if fx != null:
			fx.impact(pos, normal, String(res.get("surface", "metal")), collider)
			fx.damage_number(pos, int(res.get("damage", damage)), bool(res.get("headshot", false)))
		var killed := bool(res.get("killed", false))
		var head := bool(res.get("headshot", false))
		_evo_impact(pos, normal)
		if killed:
			evo_kill(pos, head)
		hit_dealt.emit(target, int(res.get("damage", damage)), head)
		hit_confirmed.emit(killed, head)
		_play_sound("kill" if killed else ("headshot" if head else "hitmarker"), -4.0)
		return
	var surface: String = "concrete"
	if collider != null and collider.has_meta("surface"):
		surface = String(collider.get_meta("surface"))
	if fx != null:
		fx.impact(pos, normal, surface, collider)
	_evo_impact(pos, normal)


func _evo_impact(pos: Vector3, normal: Vector3) -> void:
	if evo_fx != null and evo_level() >= 3:
		evo_fx.impact(pos, normal, String(current()["def"]["id"]))


func _melee(heavy: bool) -> void:
	var from := camera.global_position
	var dir := -camera.global_basis.z
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var hit: Dictionary = {}
	# Small fan of rays so slashes are forgiving.
	for off in [Vector2.ZERO, Vector2(0.08, 0), Vector2(-0.08, 0), Vector2(0, 0.06)]:
		var o: Vector2 = off
		var d := (dir + camera.global_basis.x * o.x + camera.global_basis.y * o.y).normalized()
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + d * 2.2, 1, [player.get_rid()])
		hit = space.intersect_ray(q)
		if not hit.is_empty():
			break
	if hit.is_empty():
		return
	var dmg := 100 if heavy else 55
	_play_sound("knife_hit", -2.0)
	_recoil_rot.velocity += Vector3(-40, 0, 25)
	_apply_hit(hit, dmg, 1.0)


func _update_recoil_recovery(delta: float) -> void:
	if _since_shot > 0.12 and _recoil_accum > 0.01:
		var step := minf(_recoil_accum, _recoil_accum * 6.0 * delta + 0.5 * delta) * 0.6
		_recoil_accum -= step / 0.6
		player.set("_pitch_deg", float(player.get("_pitch_deg")) - step)
		player.call("_apply_look_rotation")
		_last_pitch = player.get("_pitch_deg")
	if _since_shot > 1.0:
		_recoil_accum = 0.0


func _compose_pivot(delta: float) -> void:
	var def: Dictionary = current()["def"]
	var a := ads_w * ads_w * (3.0 - 2.0 * ads_w)
	var hip_pos: Vector3 = def["hip_pos"]
	var hip_rot: Vector3 = def["hip_rot"]
	var ads_pos: Vector3 = def["ads_pos"]
	var pos := hip_pos.lerp(ads_pos, a)
	var rot := hip_rot.lerp(Vector3.ZERO, a)
	var not_ads := 1.0 - a
	pos += (def["sprint_pos"] as Vector3) * sprint_w * not_ads + (def["tac_pos"] as Vector3) * tac_w
	rot += (def["sprint_rot"] as Vector3) * sprint_w * not_ads + (def["tac_rot"] as Vector3) * tac_w
	pos += SLIDE_POS * slide_w * (1.0 - a * 0.6)
	rot += SLIDE_ROT * slide_w * (1.0 - a * 0.6)
	pos += Vector3(-0.012, 0.012, 0.0) * crouch_w * not_ads
	rot += Vector3(0, 0, -4) * crouch_w * not_ads
	pos += WALL_POS * wall_w
	rot += WALL_ROT * wall_w * not_ads
	pos += Vector3(0, 0.008, 0) * air_w
	rot += Vector3(-3, 0, 0) * air_w

	# Walk / sprint bob (figure-8)
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	var move_k := clampf(speed / 5.0, 0.0, 1.6) * ground_w
	var sprinting := maxf(sprint_w, tac_w)
	_bob_phase += delta * lerpf(7.5, 10.5, sprinting) * clampf(move_k, 0.35, 1.5) if move_k > 0.05 else 0.0
	var amp_k := move_k * anim_intensity * lerpf(1.0, 0.12, a) * (1.0 - slide_w)
	var ax := lerpf(0.006, 0.016, sprinting) * amp_k
	var ay := lerpf(0.004, 0.011, sprinting) * amp_k
	pos += Vector3(sin(_bob_phase) * ax, sin(_bob_phase * 2.0) * ay, 0.0)
	rot += Vector3(sin(_bob_phase * 2.0) * lerpf(0.8, 2.5, sprinting), sin(_bob_phase) * 0.6, sin(_bob_phase) * lerpf(1.2, 4.0, sprinting)) * amp_k * 1.6

	# Idle breathing
	var breath := anim_intensity * lerpf(1.0, 0.45, a)
	pos += Vector3(sin(_time * 0.8) * 0.0012, sin(_time * 1.6) * 0.0016, 0.0) * breath
	rot += Vector3(sin(_time * 1.6) * 0.35, sin(_time * 0.8) * 0.3, 0.0) * breath

	# Look sway: weapon lags behind camera rotation then springs back.
	var yaw: float = player.get("_yaw_deg")
	var pitch: float = player.get("_pitch_deg")
	var dyaw := (yaw - _last_yaw) / maxf(delta, 0.001)
	var dpitch := (pitch - _last_pitch) / maxf(delta, 0.001)
	_last_yaw = yaw
	_last_pitch = pitch
	var sway_k := 0.018 * anim_intensity * lerpf(1.0, 0.35, a)
	_sway.target = Vector3(clampf(-dpitch * sway_k, -6.0, 6.0), clampf(-dyaw * sway_k, -7.0, 7.0), clampf(dyaw * sway_k * 0.6, -5.0, 5.0))
	var sw := _sway.step(delta)
	rot += sw
	pos += Vector3(sw.y * -0.0015, sw.x * 0.0012, 0.0)

	# Springs
	pos += _recoil_pos.step(delta) * 0.01
	rot += _recoil_rot.step(delta) * 0.1
	pos += _impact_pos.step(delta) * 0.1
	rot += _impact_rot.step(delta) * 0.1

	pivot.transform = Transform3D(Basis.from_euler(rot * (PI / 180.0)), pos)


func _compose_parts(delta: float) -> void:
	var w := current()
	var parts: Dictionary = w["model"]["parts"]
	var root: Node3D = w["model"]["root"]
	var tracks: Dictionary = action["tracks"] if action_kind != "" else {}
	var decay := exp(-14.0 * delta)
	for part_name: String in _blend.keys():
		var b: Array = _blend[part_name]
		b[0] = (b[0] as Vector3) * decay
		b[1] = (b[1] as Vector3) * decay
	var names := ["root", "mag", "bolt", "lh", "rh"]
	for part_name: String in names:
		var p := Vector3.ZERO
		var r := Vector3.ZERO
		if tracks.has(part_name):
			var s := _sample_track(tracks[part_name], action_time)
			p += s[0]
			r += s[1]
		if _blend.has(part_name):
			p += _blend[part_name][0]
			r += _blend[part_name][1]
		if part_name == "bolt" and not is_melee():
			var pull: Vector3 = w["def"]["profile"]["bolt_pull"]
			if slide_locked:
				p += pull
			elif _bolt_kick_t < 0.07:
				p += pull * (1.0 - _bolt_kick_t / 0.07)
		var basis_off := Basis.from_euler(r * (PI / 180.0))
		if part_name == "root":
			root.transform = Transform3D(basis_off, p)
		else:
			var node: Node3D = parts[part_name]
			var rest: Transform3D = node.get_meta("rest")
			node.transform = Transform3D(basis_off * rest.basis, rest.origin + p)
	if (w["model"] as Dictionary).has("links"):
		GunModel.apply_links(w["model"])


func _update_arms() -> void:
	var parts: Dictionary = current()["model"]["parts"]
	var rw := (parts["rh"] as Node3D).get_node("wrist") as Node3D
	_place_arm(_arm_r, ELBOW_R, rw)
	if action_kind == "heal" and bool(heal.get("active")):
		_place_arm(_arm_l, ELBOW_L, heal.call("wrist") as Node3D)
		return
	if _arm_l.visible:
		_place_arm(_arm_l, ELBOW_L, (parts["lh"] as Node3D).get_node("wrist") as Node3D)


func _place_arm(arm: Node3D, elbow: Vector3, wrist: Node3D) -> void:
	var wl := to_local(wrist.global_position)
	var d := wl - elbow
	var length := d.length()
	if length < 0.01:
		return
	var b := Basis.looking_at(d / length, Vector3.UP)
	b.z = b.z * length
	arm.transform = Transform3D(b, (elbow + wl) * 0.5)


# ==============================================================================
# MUZZLE FLASH
# ==============================================================================

static var _flash_tex: ImageTexture


func _flash_texture() -> ImageTexture:
	if _flash_tex != null:
		return _flash_tex
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var p := Vector2(x - 31.5, y - 31.5) / 31.5
			var r := p.length()
			var ang := atan2(p.y, p.x)
			var spikes := pow(absf(cos(ang * 3.0)), 10.0) * 0.8
			var v := clampf((1.0 - r) * 1.6, 0.0, 1.0) * 0.6 + clampf(spikes * (1.0 - r) * 2.0, 0.0, 1.0)
			v = clampf(v * (1.0 - smoothstep(0.75, 1.0, r)), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.85 * v + 0.15, 0.55 * v, v))
	_flash_tex = ImageTexture.create_from_image(img)
	return _flash_tex


func _add_muzzle_flash(w: Dictionary) -> void:
	var markers: Dictionary = w["model"]["markers"]
	var muzzle: Marker3D = markers["muzzle"]
	var flash := Node3D.new()
	flash.name = "Flash"
	flash.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _flash_texture()
	mat.albedo_color = Color(1.0, 0.9, 0.7)
	mat.no_depth_test = false
	var front := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.11, 0.11)
	front.mesh = q
	front.material_override = mat
	flash.add_child(front)
	for i in 2:
		var side := MeshInstance3D.new()
		var qs := QuadMesh.new()
		qs.size = Vector2(0.05, 0.16)
		side.mesh = qs
		side.material_override = mat
		side.rotation_degrees = Vector3(90, 0, 90 * i)
		side.position = Vector3(0, 0, -0.06)
		flash.add_child(side)
	for c in flash.get_children():
		(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle.add_child(flash)
	w["flash"] = flash


func _update_flash(_delta: float) -> void:
	_flash_t += _delta
	if is_melee():
		_flash_light.visible = false
		return
	var flash: Node3D = current()["flash"]
	var on := _flash_t < 0.035
	flash.visible = on
	if on and _flash_t < 0.001 + _delta:
		flash.rotation_degrees = Vector3(0, 0, _rng.randf() * 360.0)
		var s := _rng.randf_range(0.8, 1.25)
		flash.scale = Vector3(s, s, s)
	_flash_light.visible = on and quality > 0
	if on and _flash_t < 0.001 + _delta:
		var lv := evo_level()
		_flash_light.light_color = (Evo.theme(String(current()["def"]["id"]))["a"] as Color).lerp(Color.WHITE, 0.3) if lv >= 2 else Color(1.0, 0.72, 0.4)
	if on:
		_flash_light.global_position = (flash.get_parent() as Node3D).global_position


func _update_showcase(delta: float) -> void:
	_showcase_t += delta
	var center := pivot.position + Vector3(-0.02, 0.0, -0.05)
	var ang := sin(_showcase_t * 0.4) * 1.1 + 0.4
	var eye := center + Vector3(sin(ang) * 0.55, 0.12, -cos(ang) * 0.55 + 0.05)
	showcase_cam.transform = Transform3D(Basis.looking_at(center - eye, Vector3.UP), eye)
