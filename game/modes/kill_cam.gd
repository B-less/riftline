extends Node3D

## Blood Strike–style Kill Cam.
##
## Records movement, aim, shots, and incoming/outgoing hits into a short ring
## buffer. When eliminated, replays the last ~2.2 seconds from the killer's
## First-Person POV (with their weapon viewmodel, ADS zoom, recoil, muzzle flash,
## Evo skin/kit, live crosshair, synced hitmarkers, and slow-motion kill shot),
## alongside a Blood Strike Killer + Combat Recap (damage taken & dealt) HUD.
## Players can toggle 1ST / 3RD POV live or press SKIP to respawn immediately.

const Prof := preload("res://game/util/prof.gd")
const Soldier := preload("res://game/actors/soldier.gd")
const Evo := preload("res://game/evo/evo.gd")
const EvoFx := preload("res://game/evo/evo_fx.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")
const EvoScopeView := preload("res://game/evo/evo_scope_view.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")
const WeaponModels := preload("res://game/weapons/weapon_models.gd")
const GunModel := preload("res://game/weapons/gun_model.gd")
const UITheme := preload("res://game/ui/ui_theme.gd")

signal active_changed(on: bool)
signal finished          # replay over (BR hands over to spectating)
signal skip_pressed

const RATE := 0.1        # sampling interval
const KEEP := 6.0        # seconds kept in the buffer
const PRE := 2.2         # replay starts this long before the kill
const POST := 0.65       # and runs on this long after it
const SLOW_FROM := 0.30  # slow motion from this long before the kill
const SLOW := 0.28       # slow-motion playback speed
const START_DELAY := 0.28

var game: Node
var world: Node
var fx: Node
var evo_fx: Node
var sfx: Node

var enabled: bool = true
var first_person: bool = true
var active: bool = false
var phase: int = 0       # 0 = delay before replay, 1 = replay, 2 = live follow

var _t := 0.0
var _sample_t := 0.0
# key -> Array of [t, pos, yaw, pitch, speed, crouch]
var _tracks: Dictionary = {}
# Array of [t, key, to]
var _shots: Array = []
# Array of [t, attacker_key, dmg, head, weapon, armor_absorbed]
var _hits_in: Array = []
# Array of [t, target_key, dmg, head]
var _hits_dealt: Array = []
var _armor_by_key: Dictionary = {}

# Replay copies (frozen at the moment of death, except new samples keep streaming in).
var _killer: Node3D
var _killer_was_visible := true
var _kkey := ""
var _info: Dictionary = {}
var _rk: Array = []
var _rv: Array = []
var _rshots: Array = []
var _rhits: Array = []
var _rdealt: Array = []
var _death := 0.0
var _rstart := 0.0
var _rt := 0.0
var _shot_i := 0
var _hit_i := 0
var _phase_t := 0.0
var _victim_down := false
var _finished_sent := false

var _cam: Camera3D
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _cam_aim_dir := Vector3.FORWARD
var _last_kshot_to := Vector3.ZERO
var _last_kshot_t := -99.0

# 3rd-person killer stand-in
var _ghost: Node3D
var _ghost_soldier: Node3D
var _ghost_key := ""

# 1st-person killer weapon viewmodel (attached to _cam)
var _fp_wm: WeaponModels
var _fp_root: Node3D
var _fp_pivot: Node3D
var _fp_model: Dictionary = {}
var _fp_kit: Node3D
var _fp_key := ""
var _fp_flash: Node3D
var _fp_flash_light: OmniLight3D
var _fp_flash_t := 10.0
var _fp_ads_w := 0.0
var _fp_kick_z := 0.0
var _fp_kick_rot := 0.0
var _fp_bolt_kick := 0.0
var _fp_bolt_rest_z := 0.0
var _fp_recoil_p := 0.0
var _fp_recoil_y := 0.0
var _fp_bob_t := 0.0
var _fp_gun_def: Dictionary = {}

# UI
var _ui: CanvasLayer
var _ui_bars: Array[ColorRect] = []
var _ui_tag: Label
var _ui_dot: Panel
var _ui_mode: Label
var _ui_prog_bg: ColorRect
var _ui_prog_fill: ColorRect
var _ui_prog_kill: ColorRect
var _ui_pov: Button
var _ui_skip: Button
var _ui_resp: Label
var _ui_flash: ColorRect
var _ui_reticle: _ReticleOverlay

var _ui_card: PanelContainer
var _ui_name: Label
var _ui_badge: Label
var _ui_gun: Label
var _ui_hp: ProgressBar
var _ui_hp_l: Label
var _ui_armor: ProgressBar
var _ui_armor_l: Label
var _ui_armor_row: HBoxContainer
var _ui_dist: Label

var _ui_recap: PanelContainer
var _ui_taken_lbl: Label
var _ui_hits_row: HBoxContainer
var _ui_dealt_lbl: Label

var _ui_t := 0.0


class _ReticleOverlay extends Control:
	var show_crosshair := false
	var ads_w := 0.0
	var scoped := false
	var scope_style := -1
	var scope_col := Color(1.0, 0.45, 0.15)
	var clock := 0.0

	var hm_t := 10.0
	var hm_head := false
	var hm_armor := false
	var hm_dmg := 0
	var pops: Array = []   # [{t, dmg, head, armor, vx, vy}]

	func trigger_hit(dmg: int, head: bool, armor: bool) -> void:
		hm_t = 0.0
		hm_head = head
		hm_armor = armor
		hm_dmg = dmg
		if dmg > 0 or armor:
			pops.append({
				"t": 0.0, "dmg": dmg, "head": head, "armor": armor,
				"x": randf_range(22.0, 44.0), "y": randf_range(-14.0, 6.0),
			})
			if pops.size() > 5:
				pops.pop_front()
		queue_redraw()

	func clear_fx() -> void:
		hm_t = 10.0
		pops.clear()
		show_crosshair = false
		scoped = false
		queue_redraw()

	func tick(delta: float) -> void:
		clock += delta
		var dirty := show_crosshair or scoped
		if hm_t < 0.35:
			hm_t += delta
			dirty = true
		for i in range(pops.size() - 1, -1, -1):
			var p: Dictionary = pops[i]
			p["t"] = float(p["t"]) + delta
			if float(p["t"]) > 0.75:
				pops.remove_at(i)
			dirty = true
		if dirty:
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		if scoped:
			var r := minf(size.x, size.y) * 0.43
			# Dark surround outside the scope circle.
			var steps := 48
			for i in steps:
				var a0 := TAU * float(i) / float(steps)
				var a1 := TAU * float(i + 1) / float(steps)
				var p0 := c + Vector2(cos(a0), sin(a0)) * r
				var p1 := c + Vector2(cos(a1), sin(a1)) * r
				var o0 := c + Vector2(cos(a0), sin(a0)) * (size.length())
				var o1 := c + Vector2(cos(a1), sin(a1)) * (size.length())
				draw_colored_polygon(PackedVector2Array([p0, p1, o1, o0]), Color(0.02, 0.025, 0.03, 0.94))
			if scope_style >= 0:
				EvoScopeView.draw(self, c, r, scope_style, scope_col, clock)
			else:
				draw_arc(c, r, 0.0, TAU, 96, Color(0.05, 0.06, 0.08, 0.95), 5.0, true)
				draw_line(c + Vector2(-r, 0), c + Vector2(-14, 0), Color(0, 0, 0, 0.8), 2.0)
				draw_line(c + Vector2(14, 0), c + Vector2(r, 0), Color(0, 0, 0, 0.8), 2.0)
				draw_line(c + Vector2(0, -r), c + Vector2(0, -14), Color(0, 0, 0, 0.8), 2.0)
				draw_line(c + Vector2(0, 14), c + Vector2(0, r), Color(0, 0, 0, 0.8), 2.0)
				draw_circle(c, 2.5, Color(1.0, 0.25, 0.2, 0.95))
		elif show_crosshair:
			var alpha := clampf(1.0 - ads_w * 0.75, 0.2, 0.9)
			var gap := lerpf(13.0, 6.0, ads_w)
			var tick_len := lerpf(8.0, 5.0, ads_w)
			var col := Color(1.0, 1.0, 1.0, alpha)
			var sh := Color(0.0, 0.0, 0.0, alpha * 0.65)
			for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var a: Vector2 = c + d * gap
				var b: Vector2 = c + d * (gap + tick_len)
				draw_line(a, b, sh, 3.5, true)
				draw_line(a, b, col, 1.6, true)
			draw_circle(c, 1.8, Color(1.0, 0.35, 0.25, alpha))

		# Blood Strike hitmarker X
		if hm_t < 0.26:
			var k := 1.0 - hm_t / 0.26
			var inner := 7.0 + (1.0 - k) * 6.0
			var outer := 18.0 + (1.0 - k) * 10.0
			var hcol := Color(1.0, 0.82, 0.22, k) if hm_head else (Color(0.35, 0.82, 1.0, k) if hm_armor else Color(1.0, 0.26, 0.26, k))
			var w := 3.4 if hm_head else 2.5
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var d := Vector2(sx, sy).normalized()
					draw_line(c + d * inner, c + d * outer, Color(0, 0, 0, k * 0.65), w + 2.2, true)
					draw_line(c + d * inner, c + d * outer, hcol, w, true)
			if hm_head:
				draw_arc(c, outer + 4.0, 0.0, TAU, 24, Color(1.0, 0.82, 0.22, k * 0.85), 1.8, true)

		# Floating damage numbers beside crosshair
		var f := UITheme.bold if UITheme.bold != null else ThemeDB.fallback_font
		for p: Dictionary in pops:
			var pt := float(p["t"])
			var a := clampf(1.0 - pt / 0.75, 0.0, 1.0)
			var pos := c + Vector2(float(p["x"]), float(p["y"]) - pt * 46.0)
			var txt := "-%d" % int(p["dmg"])
			if bool(p["head"]):
				txt += " HEAD"
			elif bool(p["armor"]):
				txt += " ARM"
			var col := Color(1.0, 0.85, 0.25, a) if bool(p["head"]) else (Color(0.45, 0.85, 1.0, a) if bool(p["armor"]) else Color(1.0, 0.35, 0.32, a))
			draw_string(f, pos + Vector2(1.5, 1.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0, 0, 0, a * 0.8))
			draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, col)


func _ready() -> void:
	UITheme.fonts()
	var cfg := ConfigFile.new()
	if cfg.load("user://graphics.cfg") == OK:
		enabled = bool(cfg.get_value("gameplay", "kill_cam", true))
		first_person = bool(cfg.get_value("gameplay", "kill_cam_fpp", true))
	_build_ui()


func set_enabled(on: bool) -> void:
	enabled = on
	var cfg := ConfigFile.new()
	cfg.load("user://graphics.cfg")
	cfg.set_value("gameplay", "kill_cam", on)
	cfg.save("user://graphics.cfg")
	if not on and active:
		stop()


func _set_fpp(on: bool) -> void:
	first_person = on
	var cfg := ConfigFile.new()
	cfg.load("user://graphics.cfg")
	cfg.set_value("gameplay", "kill_cam_fpp", on)
	cfg.save("user://graphics.cfg")
	_sync_pov_visuals()


# ------------------------------------------------------------------------------
# Recording
# ------------------------------------------------------------------------------

static func key_of(n: Object) -> String:
	if n == null:
		return ""
	if n.get("peer_id") != null:
		return "p%d" % int(n.get("peer_id"))
	if n.get("bot_name") != null:
		return "b%d" % n.get_instance_id()
	return "me"


## Someone fired (bots, other players and you): replayed as a tracer + FPP recoil.
func note_shot(who: Object, to: Vector3) -> void:
	if not enabled:
		return
	var k := key_of(who)
	if k != "":
		_shots.append([_t, k, to])
		if active and phase < 2 and (k == _kkey or k == "me"):
			_rshots.append([_t, k, to])


## Records incoming damage against the local player for the Blood Strike combat recap
## and live hitmarkers during the killcam replay.
func record_hit(attacker: Object, dmg: int, head: bool, weapon: String = "", armor_absorbed: int = 0, attacker_armor: int = -1) -> void:
	if not enabled:
		return
	var k := key_of(attacker)
	if k == "":
		k = weapon
	if attacker_armor >= 0 and k != "":
		_armor_by_key[k] = attacker_armor
	var entry := [_t, k, dmg, head, weapon, armor_absorbed]
	_hits_in.append(entry)
	while not _hits_in.is_empty() and _t - float(_hits_in[0][0]) > KEEP:
		_hits_in.pop_front()


## Records damage the local player dealt to an opponent (shown in the recap card).
func record_dealt(target: Object, dmg: int, head: bool) -> void:
	if not enabled or target == null:
		return
	var k := key_of(target)
	if k == "":
		return
	_hits_dealt.append([_t, k, dmg, head])
	while not _hits_dealt.is_empty() and _t - float(_hits_dealt[0][0]) > KEEP:
		_hits_dealt.pop_front()


func _sample(key: String, pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: float) -> void:
	var arr: Array = _tracks.get(key, [])
	if arr.is_empty():
		_tracks[key] = arr
	var s := [_t, pos, yaw, pitch, Vector2(vel.x, vel.z).length(), crouch]
	arr.append(s)
	while arr.size() > 1 and _t - float(arr[0][0]) > KEEP:
		arr.pop_front()
	if active and phase < 2:
		if key == _kkey:
			_rk.append(s)
		elif key == "me":
			_rv.append(s)


func _record() -> void:
	if game == null:
		return
	var pl: Node3D = game.get("player")
	if pl != null and (bool(game.get("alive")) or active):
		var st := String(pl.get("state_machine").call("get_state_name")) if pl.get("state_machine") != null else ""
		var cr := 1.0 if st in ["CROUCH", "SLIDE"] else 0.0
		_sample("me", pl.global_position, pl.rotation.y, float(pl.get("_pitch_deg")), pl.get("velocity"), cr)
	for b in game.get("_bots"):
		if is_instance_valid(b) and not bool(b.call("is_dead")) and (b as Node3D).visible:
			_sample(key_of(b), (b as Node3D).global_position, (b as Node3D).rotation.y, float(b.get("_aim_pitch")), b.get("velocity"), 0.0)
	var avs: Dictionary = game.get("_avatars")
	for id: int in avs.keys():
		var av: Node3D = avs[id]
		if is_instance_valid(av) and not bool(av.get("dead")):
			_sample(key_of(av), av.global_position, av.rotation.y, float(av.get("_pitch")), av.get("_vel"), float(av.get("_crouch")))
	while not _shots.is_empty() and _t - float(_shots[0][0]) > KEEP:
		_shots.pop_front()
	while not _hits_in.is_empty() and _t - float(_hits_in[0][0]) > KEEP:
		_hits_in.pop_front()
	while not _hits_dealt.is_empty() and _t - float(_hits_dealt[0][0]) > KEEP:
		_hits_dealt.pop_front()


func clear() -> void:
	_tracks.clear()
	_shots.clear()
	_hits_in.clear()
	_hits_dealt.clear()
	_armor_by_key.clear()
	if active:
		stop()


# ------------------------------------------------------------------------------
# Playback
# ------------------------------------------------------------------------------

## Called when you die. info: name, weapon, head, hp (-1 unknown), armor (-1 unknown).
## Returns false when there is nothing to replay (no killer, suicide, zone).
func begin(killer: Node3D, info: Dictionary) -> bool:
	if active:
		stop()
	if not enabled or killer == null or not is_instance_valid(killer):
		return false
	_kkey = key_of(killer)
	if _kkey == "me" or not _tracks.has(_kkey) or not _tracks.has("me"):
		return false
	_killer = killer
	_info = info.duplicate()
	if not _info.has("armor") and _armor_by_key.has(_kkey):
		_info["armor"] = int(_armor_by_key[_kkey])
	_death = _t
	_rk = (_tracks[_kkey] as Array).duplicate()
	_rv = (_tracks["me"] as Array).duplicate()
	_rshots.clear()
	for s: Array in _shots:
		if (String(s[1]) == _kkey or String(s[1]) == "me") and float(s[0]) >= _death - PRE - 0.1:
			_rshots.append(s)
	_rhits.clear()
	for h: Array in _hits_in:
		if float(h[0]) >= _death - 4.0:
			_rhits.append(h)
	_rdealt.clear()
	for d: Array in _hits_dealt:
		if String(d[1]) == _kkey and float(d[0]) >= _death - 5.0:
			_rdealt.append(d)
	active = true
	phase = 0
	_phase_t = 0.0
	_victim_down = false
	_finished_sent = false
	_last_kshot_t = -99.0
	_fp_recoil_p = 0.0
	_fp_recoil_y = 0.0
	_fp_kick_z = 0.0
	_fp_kick_rot = 0.0
	_fp_bolt_kick = 0.0
	_fp_ads_w = 0.0
	_fp_flash_t = 10.0
	return true


func _start_replay() -> void:
	phase = 1
	_rstart = maxf(_death - PRE, float(_rk[0][0]) if not _rk.is_empty() else _death - PRE)
	_rstart = maxf(_rstart, float(_rv[0][0]) if not _rv.is_empty() else _rstart)
	_rt = _rstart
	_shot_i = 0
	while _shot_i < _rshots.size() and float(_rshots[_shot_i][0]) < _rt:
		_shot_i += 1
	_hit_i = 0
	while _hit_i < _rhits.size() and float(_rhits[_hit_i][0]) < _rt:
		_hit_i += 1
	_make_ghost()
	if _ghost == null:
		stop()
		return
	if _cam == null:
		_cam = Camera3D.new()
		_cam.name = "KillCamCamera"
		add_child(_cam)
	var pcam: Camera3D = game.get("player").get("camera")
	_cam.far = pcam.far
	_cam.fov = 64.0
	_cam.cull_mask = pcam.cull_mask
	_make_fp_weapon()

	# Your own soldier plays you.
	game.call("_ensure_body")
	var me: Node3D = game.get("local_body")
	if me != null:
		me.call("reset_pose")
		me.visible = true
	_killer_was_visible = _killer.visible if is_instance_valid(_killer) else true
	if is_instance_valid(_killer):
		_killer.visible = false

	_place_ghosts(_rt)
	var k := _sample_at(_rk, _rt)
	var v := _sample_at(_rv, _rt)
	_cam_aim_dir = _killer_aim_dir(k, v, _rt)
	if first_person:
		_cam_pos = _eye_pos(k)
		_cam_look = _cam_pos + _cam_aim_dir * 12.0
	else:
		_cam_pos = _desired_cam(k, v)
		_cam_look = (v[1] as Vector3) + Vector3(0, 1.2, 0)
	_cam.global_position = _cam_pos
	_safe_look(_cam, _cam_look)
	_cam.current = true
	_sync_pov_visuals()
	_show_ui(true)
	active_changed.emit(true)


func _make_ghost() -> void:
	var outfit := "Urban"
	var gun := "ar"
	var lv := 0
	var ks: Node3D = _killer.get("soldier") if is_instance_valid(_killer) else null
	if ks != null:
		outfit = String(ks.get("outfit"))
		gun = String(ks.get("gun_id"))
	if is_instance_valid(_killer) and _killer.get("evo") != null:
		lv = int((_killer.get("evo") as Dictionary).get(gun, 0))
	_info["gun_id"] = gun
	_info["evo"] = lv
	var want := "%s|%s|%d" % [outfit, gun, lv]
	if _ghost != null and want == _ghost_key:
		_ghost_soldier.call("reset_pose")
		return
	if _ghost != null:
		_ghost.queue_free()
	_ghost = Node3D.new()
	_ghost.name = "KillCamKiller"
	add_child(_ghost)
	_ghost_soldier = Soldier.new()
	_ghost.add_child(_ghost_soldier)
	_ghost_soldier.call("setup", world, outfit, Color(0.9, 0.15, 0.1), gun)
	if lv > 0:
		var gm: MeshInstance3D = _ghost_soldier.get("gun_mesh")
		EvoFx.apply_skin(gm, gun, lv)
		if gm != null:
			EvoKit.rebuild(gun, lv, gm.owner if gm.owner is Node3D else gm.get_parent())
	_ghost_key = want


func _make_fp_weapon() -> void:
	if _cam == null:
		return
	if _fp_root == null:
		_fp_root = Node3D.new()
		_fp_root.name = "KillCamFPP"
		_cam.add_child(_fp_root)
		_fp_pivot = Node3D.new()
		_fp_root.add_child(_fp_pivot)
		_fp_flash_light = OmniLight3D.new()
		_fp_flash_light.light_color = Color(1.0, 0.72, 0.4)
		_fp_flash_light.light_energy = 1.8
		_fp_flash_light.omni_range = 3.5
		_fp_flash_light.shadow_enabled = false
		_fp_flash_light.visible = false
		_fp_root.add_child(_fp_flash_light)
	var gun := String(_info.get("gun_id", "ar"))
	var wname := String(_info.get("weapon", ""))
	var lv := int(_info.get("evo", 0))
	if wname in ["FRAG", "KNIFE"] or not Catalog.GUNS.has(gun) or world == null:
		_clear_fp_weapon()
		_fp_gun_def = {}
		return
	var want := "%s|%d" % [gun, lv]
	if not _fp_model.is_empty() and want == _fp_key:
		return
	_clear_fp_weapon()
	if _fp_wm == null:
		_fp_wm = WeaponModels.new(world)
	var def: Dictionary = Catalog.GUNS[gun]
	var cls := String(def.get("class", "rifle"))
	var pose: Dictionary = Catalog.POSES.get(cls, Catalog.POSES["rifle"])
	_fp_gun_def = def.duplicate()
	_fp_gun_def["hip_pos"] = pose["hip_pos"]
	_fp_model = GunModel.new(_fp_wm).build(gun, def)
	var r: Node3D = _fp_model["root"]
	_fp_pivot.add_child(r)
	for mi in r.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fp_kit = null
	var gm: MeshInstance3D = _fp_model.get("gun_mesh")
	if lv > 0 and Evo.is_evo(gun) and gm != null:
		EvoFx.apply_skin(gm, gun, lv)
		var glb_node: Node3D = gm.owner if gm.owner is Node3D else gm.get_parent()
		_fp_kit = EvoKit.rebuild(gun, lv, glb_node, (_fp_model["parts"] as Dictionary).get("mag"), String(def.get("optic", "")))
		if _fp_kit != null:
			for mi in _fp_kit.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var body: Node3D = (_fp_model["parts"] as Dictionary).get("body")
		if body != null:
			for n in body.get_children():
				if n is MeshInstance3D and (n as MeshInstance3D).mesh is SphereMesh:
					(n as MeshInstance3D).visible = false
	var fp_bolt: Node3D = (_fp_model.get("parts", {}) as Dictionary).get("bolt")
	_fp_bolt_rest_z = fp_bolt.position.z if fp_bolt != null else 0.0
	_build_fp_flash(gun, lv)
	_fp_key = want


func _clear_fp_weapon() -> void:
	if _fp_pivot != null:
		for c in _fp_pivot.get_children():
			c.queue_free()
	_fp_model.clear()
	_fp_kit = null
	_fp_flash = null
	_fp_key = ""


func _build_fp_flash(gun: String, lv: int) -> void:
	if _fp_model.is_empty():
		return
	var muzzle: Marker3D = (_fp_model.get("markers", {}) as Dictionary).get("muzzle")
	if muzzle == null:
		return
	_fp_flash = Node3D.new()
	_fp_flash.visible = false
	muzzle.add_child(_fp_flash)
	var col := Color(1.0, 0.9, 0.7)
	if lv >= 2 and Evo.is_evo(gun):
		col = (Evo.theme(gun)["b"] as Color).lerp(Color.WHITE, 0.25)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_color = Color(col.r, col.g, col.b, 0.9)
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for ang in [0.0, 60.0, 120.0]:
		var q := QuadMesh.new()
		q.size = Vector2(0.16, 0.16)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.rotation_degrees.z = ang
		mi.material_override = fm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fp_flash.add_child(mi)


func _sync_pov_visuals() -> void:
	var fpp := first_person and phase == 1
	if _ghost != null:
		_ghost.visible = (phase == 1) and not fpp
	if _fp_root != null:
		_fp_root.visible = fpp and not _fp_model.is_empty()
	if _ui_pov != null:
		_ui_pov.visible = phase == 1
		_ui_pov.text = "POV: 1ST" if first_person else "POV: 3RD"
	if _ui_mode != null and phase == 1:
		_ui_mode.text = "1ST PERSON" if first_person else "3RD PERSON"
	if _ui_reticle != null:
		_ui_reticle.show_crosshair = fpp
		if not fpp:
			_ui_reticle.scoped = false
		_ui_reticle.queue_redraw()


## Linear blend between the two samples around time t.
func _sample_at(arr: Array, t: float) -> Array:
	if arr.is_empty():
		return [t, Vector3.ZERO, 0.0, 0.0, 0.0, 0.0]
	if t <= float(arr[0][0]):
		return arr[0]
	for i in range(1, arr.size()):
		var b: Array = arr[i]
		if float(b[0]) >= t:
			var a: Array = arr[i - 1]
			var k := clampf((t - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0])), 0.0, 1.0)
			return [t, (a[1] as Vector3).lerp(b[1], k), lerp_angle(float(a[2]), float(b[2]), k),
				lerpf(float(a[3]), float(b[3]), k), lerpf(float(a[4]), float(b[4]), k), lerpf(float(a[5]), float(b[5]), k)]
	return arr[arr.size() - 1]


func _place_ghosts(t: float) -> void:
	var k := _sample_at(_rk, t)
	_ghost.global_position = k[1]
	_ghost.rotation = Vector3(0, float(k[2]), 0)
	_ghost_soldier.set("aim_pitch", float(k[3]))
	_ghost_soldier.call("set_motion", float(k[4]), float(k[5]), 0.0, 1.0)
	var me: Node3D = game.get("local_body")
	if me != null and not _victim_down:
		var v := _sample_at(_rv, minf(t, _death))
		me.global_position = v[1]
		me.global_rotation = Vector3(0, float(v[2]), 0)
		me.set("aim_pitch", float(v[3]))
		me.call("set_motion", float(v[4]) if t < _death else 0.0, float(v[5]), 0.0, 1.0)


func _eye_pos(k: Array) -> Vector3:
	return (k[1] as Vector3) + Vector3(0, 1.56 - float(k[5]) * 0.45, 0)


func _killer_aim_dir(k: Array, v: Array, t: float) -> Vector3:
	var b := Basis(Vector3.UP, float(k[2])) * Basis(Vector3.RIGHT, deg_to_rad(float(k[3])))
	var dir := -b.z
	# If the killer fired recently or is near the kill moment, smoothly lock onto their shot line
	# (accounts for 10 Hz sampling latency on fast flicks).
	if t - _last_kshot_t < 0.45 and _last_kshot_to != Vector3.ZERO:
		var to_shot := (_last_kshot_to - _eye_pos(k)).normalized()
		if dir.dot(to_shot) > 0.55:
			dir = dir.slerp(to_shot, 0.72).normalized()
	elif t >= _death - 0.65:
		var vtarget := (v[1] as Vector3) + Vector3(0, 1.25 if bool(_info.get("head", false)) else 1.0, 0)
		var to_v := (vtarget - _eye_pos(k)).normalized()
		if dir.dot(to_v) > 0.65:
			dir = dir.slerp(to_v, 0.55).normalized()
	return dir


func _desired_cam(k: Array, v: Array) -> Vector3:
	var head := _eye_pos(k)
	var target: Vector3 = (v[1] as Vector3) + Vector3(0, 1.2, 0)
	var dir := target - head
	if dir.length() < 0.5:
		dir = Basis(Vector3.UP, float(k[2])) * Vector3.FORWARD
	dir = dir.normalized()
	var flat := Vector3(dir.x, 0, dir.z)
	if flat.length() < 0.1:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	var right := flat.cross(Vector3.UP).normalized()
	var want := head - flat * 2.1 + right * 0.85 + Vector3.UP * 0.42
	return _unblocked(head + right * 0.2, want)


## Pulls the camera in front of walls between the killer's head and it.
func _unblocked(from: Vector3, to: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	var pl = game.get("player")
	if pl is CollisionObject3D:
		ex.append((pl as CollisionObject3D).get_rid())
	if is_instance_valid(_killer) and _killer is CollisionObject3D:
		ex.append((_killer as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, ex)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return to
	var p: Vector3 = hit["position"]
	return p + (from - p).normalized() * 0.2


static func _safe_look(c: Camera3D, at: Vector3) -> void:
	if c.global_position.distance_to(at) > 0.05:
		c.look_at(at, Vector3.UP)


func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_t += delta
	_sample_t -= delta
	if _sample_t <= 0.0:
		_sample_t = RATE
		if enabled and game != null and int(game.get("mode")) != 0:
			_record()
	if active:
		_play(delta)
	_update_ui(delta)
	Prof.add("killcam", Time.get_ticks_usec() - _pt)


func _play(delta: float) -> void:
	_phase_t += delta
	if phase == 0:
		if _phase_t >= START_DELAY:
			_start_replay()
		return
	if phase == 1:
		var slow := _rt > _death - SLOW_FROM
		var prev := _rt
		_rt += delta * (SLOW if slow else 1.0)
		_place_ghosts(_rt)
		# Shots in this step.
		while _shot_i < _rshots.size() and float(_rshots[_shot_i][0]) <= _rt:
			var s: Array = _rshots[_shot_i]
			_shot_i += 1
			if float(s[0]) > prev - 0.001:
				_replay_shot(String(s[1]), s[2])
		# Incoming hits in this step -> Blood Strike hitmarkers + floating damage!
		while _hit_i < _rhits.size() and float(_rhits[_hit_i][0]) <= _rt:
			var h: Array = _rhits[_hit_i]
			_hit_i += 1
			if float(h[0]) > prev - 0.001 and String(h[1]) == _kkey:
				var dmg := int(h[2])
				var hd := bool(h[3])
				var arm := int(h[5]) > 0
				if _ui_reticle != null:
					_ui_reticle.trigger_hit(dmg, hd, arm)
				if sfx != null and not _victim_down:
					sfx.call("play", "headshot" if hd else "hitmarker", -6.0)
		if not _victim_down and _rt >= _death:
			_victim_down = true
			_kill_moment()

		var k := _sample_at(_rk, _rt)
		var v := _sample_at(_rv, minf(_rt, _death))
		if first_person:
			_update_fpp_camera(k, v, delta, slow)
		else:
			var want := _desired_cam(k, v)
			var look: Vector3 = (v[1] as Vector3) + Vector3(0, 1.1 if not _victim_down else 0.6, 0)
			var f := 1.0 - exp(-7.0 * delta)
			_cam_pos = _cam_pos.lerp(want, f)
			_cam_look = _cam_look.lerp(look, f)
			_cam.global_position = _cam_pos
			_safe_look(_cam, _cam_look)
			_cam.fov = lerpf(_cam.fov, 48.0 if slow else 64.0, 1.0 - exp(-5.0 * delta))
			_ghost_soldier.call("update_lod", _cam.global_position.distance_to(_ghost.global_position), true)
			if _ui_reticle != null:
				_ui_reticle.scoped = false
				_ui_reticle.show_crosshair = false

		var me: Node3D = game.get("local_body")
		if me != null:
			me.call("update_lod", _cam.global_position.distance_to(me.global_position), true)
		if _rt >= _death + POST:
			_end_replay()
		return

	# Live: follow the killer until you respawn.
	if is_instance_valid(_killer) and _killer.is_inside_tree():
		var head := _killer.global_position + Vector3(0, 1.55, 0)
		var fwd := -_killer.global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
		var right := fwd.cross(Vector3.UP).normalized()
		var want := _unblocked(head + right * 0.2, head - fwd * 2.1 + right * 0.5 + Vector3.UP * 0.35)
		var f := 1.0 - exp(-5.0 * delta)
		_cam_pos = _cam_pos.lerp(want, f)
		_cam_look = _cam_look.lerp(head + fwd * 8.0 - Vector3.UP * 0.4, f)
		_cam.global_position = _cam_pos
		_safe_look(_cam, _cam_look)
		_cam.fov = lerpf(_cam.fov, 64.0, f)
		if _killer.get("health") != null:
			_info["hp"] = int(_killer.get("health"))


func _update_fpp_camera(k: Array, v: Array, delta: float, slow: bool) -> void:
	var eye := _eye_pos(k)
	var f_pos := 1.0 - exp(-18.0 * delta)
	_cam_pos = _cam_pos.lerp(eye, f_pos)
	var target_dir := _killer_aim_dir(k, v, _rt)
	_cam_aim_dir = _cam_aim_dir.slerp(target_dir, 1.0 - exp(-14.0 * delta)).normalized()
	_fp_recoil_p = lerpf(_fp_recoil_p, 0.0, 1.0 - exp(-12.0 * delta))
	_fp_recoil_y = lerpf(_fp_recoil_y, 0.0, 1.0 - exp(-12.0 * delta))
	var safe_dir := _cam_aim_dir if absf(_cam_aim_dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	var b := Basis.looking_at(safe_dir, Vector3.UP)
	b = b * Basis(Vector3.RIGHT, deg_to_rad(_fp_recoil_p)) * Basis(Vector3.UP, deg_to_rad(_fp_recoil_y))
	_cam.global_position = _cam_pos
	_cam.global_basis = b

	# ADS state: aim down sights when firing or close to the kill moment.
	var firing_recently := (_rt - _last_kshot_t < 0.85) or (_rt >= _death - 1.15 and not _victim_down)
	var want_ads := 1.0 if (firing_recently and not _fp_model.is_empty()) else 0.0
	_fp_ads_w = lerpf(_fp_ads_w, want_ads, 1.0 - exp(-11.0 * delta))
	var optic := String(_fp_gun_def.get("optic", ""))
	var ads_fov := float(_fp_gun_def.get("scope_fov", 50.0)) if optic == "scope" else 50.0
	var want_fov := lerpf(64.0, ads_fov, _fp_ads_w)
	if slow and optic != "scope":
		want_fov -= 4.0
	_cam.fov = lerpf(_cam.fov, want_fov, 1.0 - exp(-10.0 * delta))

	# Viewmodel pose + bob + recoil kick
	if _fp_root != null and not _fp_model.is_empty():
		var spd := float(k[4])
		_fp_bob_t += delta * (1.0 + spd * 1.4) * (SLOW if slow else 1.0)
		_fp_kick_z = lerpf(_fp_kick_z, 0.0, 1.0 - exp(-16.0 * delta))
		_fp_kick_rot = lerpf(_fp_kick_rot, 0.0, 1.0 - exp(-14.0 * delta))
		_fp_bolt_kick = lerpf(_fp_bolt_kick, 0.0, 1.0 - exp(-22.0 * delta))
		var hip_p: Vector3 = _fp_gun_def.get("hip_pos", Vector3(0.11, -0.125, -0.37))
		var ads_p: Vector3 = _fp_model.get("ads_pos", hip_p)
		var a := _fp_ads_w * _fp_ads_w * (3.0 - 2.0 * _fp_ads_w)
		var bob_amp := lerpf(0.008, 0.0015, a) * clampf(spd / 4.5, 0.15, 1.0)
		var bob := Vector3(sin(_fp_bob_t * 3.0) * bob_amp, absf(cos(_fp_bob_t * 3.0)) * bob_amp * 0.7, 0.0)
		_fp_pivot.position = hip_p.lerp(ads_p, a) + bob + Vector3(0, 0, _fp_kick_z)
		_fp_pivot.rotation_degrees = Vector3(_fp_kick_rot, 0.0, 0.0)
		var parts: Dictionary = _fp_model.get("parts", {})
		var bolt: Node3D = parts.get("bolt")
		if bolt != null:
			bolt.position.z = _fp_bolt_rest_z + _fp_bolt_kick
			GunModel.apply_links(_fp_model)
		if _fp_kit != null:
			EvoKit.set_ads(_fp_kit, _fp_ads_w > 0.45)
		var scoped_now := optic == "scope" and _fp_ads_w > 0.82
		_fp_root.visible = not scoped_now
		if _ui_reticle != null:
			_ui_reticle.scoped = scoped_now
			_ui_reticle.show_crosshair = not scoped_now
			_ui_reticle.ads_w = _fp_ads_w
			var gun := String(_info.get("gun_id", "ar"))
			var lv := int(_info.get("evo", 0))
			if lv > 0 and Evo.is_evo(gun):
				var th := Evo.theme(gun)
				_ui_reticle.scope_style = int({"wolf": 0, "dragon": 1, "viper": 2, "phoenix": 3, "seraph": 3, "kitsune": 0, "reaper": 2}.get(String(th.get("animal", "")), 0))
				_ui_reticle.scope_col = th["a"]
			else:
				_ui_reticle.scope_style = -1
	# Muzzle flash decay
	_fp_flash_t += delta
	var fon := _fp_flash_t < 0.055
	if _fp_flash != null:
		_fp_flash.visible = fon
		if fon:
			_fp_flash.rotation.z += delta * 25.0
	if _fp_flash_light != null:
		_fp_flash_light.visible = fon and first_person


func _replay_shot(key: String, to: Vector3) -> void:
	if key == _kkey:
		_last_kshot_to = to
		_last_kshot_t = _rt
		_ghost_soldier.call("fire")
		var from: Vector3
		if first_person and _fp_root != null and _fp_root.visible and not _fp_model.is_empty():
			var m_fp: Marker3D = (_fp_model.get("markers", {}) as Dictionary).get("muzzle")
			from = m_fp.global_position if m_fp != null else _cam.global_position - _cam.global_basis.z * 0.4
			_fp_kick_z = minf(0.06, _fp_kick_z + float(_fp_gun_def.get("kick_z", 0.03)))
			_fp_kick_rot = minf(7.0, _fp_kick_rot + float(_fp_gun_def.get("kick_rot", 3.0)) * 0.65)
			_fp_bolt_kick = 0.035
			_fp_recoil_p += float(_fp_gun_def.get("recoil_pitch", 0.5)) * 0.75
			_fp_recoil_y += randf_range(-0.2, 0.2)
			_fp_flash_t = 0.0
			if _fp_flash_light != null:
				_fp_flash_light.global_position = from
		else:
			var m: Node3D = _ghost_soldier.get("muzzle")
			from = m.global_position if m != null else _ghost.global_position + Vector3(0, 1.4, 0)
		var gun := String(_info.get("gun_id", "ar"))
		if int(_info.get("evo", 0)) >= 2 and evo_fx != null:
			evo_fx.call("tracer", from, to, gun)
		elif fx != null:
			fx.call("tracer", from, to)
		if sfx != null:
			var snd := "shot_rifle"
			if Catalog.GUNS.has(gun):
				snd = String((Catalog.GUNS[gun] as Dictionary).get("sound", snd))
			sfx.call("play_at", snd, from, -5.0)
	else:
		var me: Node3D = game.get("local_body")
		if me == null or _victim_down:
			return
		me.call("fire")
		var m: Node3D = me.get("muzzle")
		if m != null and fx != null:
			fx.call("tracer", m.global_position, to)


func _kill_moment() -> void:
	var me: Node3D = game.get("local_body")
	var k := _sample_at(_rk, _death)
	var v := _sample_at(_rv, _death)
	var dir: Vector3 = (v[1] as Vector3) - (k[1] as Vector3)
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.1 else Vector3.FORWARD
	if me != null:
		me.call("ragdoll", (dir * 5.0 + Vector3(0, 2.5, 0)) * 6.0, bool(_info.get("head", false)))
		var pl = game.get("player")
		if pl is PhysicsBody3D:
			for pb in me.find_children("*", "PhysicalBone3D", true, false):
				(pb as PhysicalBone3D).add_collision_exception_with(pl)
	if sfx != null:
		sfx.call("play", "kill", -4.0)
	var head := bool(_info.get("head", false))
	_ui_flash.color = Color(1.0, 0.78, 0.25, 0.42) if head else Color(1.0, 0.18, 0.2, 0.36)
	# If no hit was recorded via record_hit for the final blow (e.g. instant kill), still flash kill hitmarker.
	if _ui_reticle != null and _ui_reticle.hm_t > 0.15:
		_ui_reticle.trigger_hit(0, head, false)
	var lv := int(_info.get("evo", 0))
	if lv >= 5 and evo_fx != null:
		evo_fx.call("kill", (v[1] as Vector3) + Vector3(0, 1.0, 0), String(_info.get("gun_id", "ar")), lv, head)


func _end_replay() -> void:
	phase = 2
	_phase_t = 0.0
	if _ghost != null:
		_ghost.visible = false
	if _fp_root != null:
		_fp_root.visible = false
	if _fp_flash_light != null:
		_fp_flash_light.visible = false
	if is_instance_valid(_killer):
		_killer.visible = _killer_was_visible
	if _ui_reticle != null:
		_ui_reticle.clear_fx()
	if _ui_pov != null:
		_ui_pov.visible = false
	_ui_mode.text = "LIVE SPECTATE"
	_finished_sent = true
	finished.emit()


## Ends the kill cam (you respawned, skipped, or left the match).
func stop() -> void:
	if not active:
		return
	active = false
	if phase >= 1:
		if _ghost != null:
			_ghost.visible = false
			_ghost_soldier.call("reset_pose")
		if _fp_root != null:
			_fp_root.visible = false
		if _fp_flash_light != null:
			_fp_flash_light.visible = false
		if phase == 1 and is_instance_valid(_killer):
			_killer.visible = _killer_was_visible
		var me: Node3D = game.get("local_body")
		if me != null and not bool(game.call("is_emoting")):
			me.call("reset_pose")
			me.visible = false
			me.position = Vector3.ZERO
			me.rotation = Vector3.ZERO
		if _cam != null and _cam.current:
			var pcam: Camera3D = game.get("player").get("camera")
			pcam.current = true
		if _ui_reticle != null:
			_ui_reticle.clear_fx()
		_show_ui(false)
		active_changed.emit(false)
	phase = 0
	_killer = null
	if not _finished_sent:
		_finished_sent = true
		finished.emit()


# ------------------------------------------------------------------------------
# UI (Blood Strike–style slanted tactical cards, timeline, combat recap)
# ------------------------------------------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 40
	_ui.visible = false
	add_child(_ui)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(root)

	_ui_reticle = _ReticleOverlay.new()
	_ui_reticle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui_reticle)

	_ui_flash = ColorRect.new()
	_ui_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_flash.color = Color(1, 0, 0, 0)
	_ui_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui_flash)

	# Cinema bars.
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0.02, 0.025, 0.035, 0.94)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		if top:
			bar.anchor_bottom = 0.0
		else:
			bar.anchor_top = 1.0
			bar.anchor_bottom = 1.0
		root.add_child(bar)
		_ui_bars.append(bar)

	# Top-left Blood Strike KILLCAM + POV badge.
	var tag := HBoxContainer.new()
	tag.position = Vector2(26, 14)
	tag.add_theme_constant_override("separation", 10)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tag)

	_ui_dot = Panel.new()
	_ui_dot.custom_minimum_size = Vector2(14, 14)
	_ui_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ds := StyleBoxFlat.new()
	ds.bg_color = Color(1.0, 0.2, 0.22)
	ds.set_corner_radius_all(7)
	_ui_dot.add_theme_stylebox_override("panel", ds)
	tag.add_child(_ui_dot)

	_ui_tag = _label("KILLCAM", 28, Color(1, 1, 1), true)
	tag.add_child(_ui_tag)

	var mode_pill := PanelContainer.new()
	mode_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mode_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mode_pill.add_theme_stylebox_override("panel", UITheme.box(Color(0.9, 0.18, 0.22, 0.9), 3, 0.2))
	tag.add_child(mode_pill)
	_ui_mode = _label("1ST PERSON", 16, Color(1, 1, 1), true)
	mode_pill.add_child(_ui_mode)

	# Top-center Respawn countdown + Replay timeline progress bar.
	_ui_resp = _label("", 20, Color(1, 1, 1, 0.92), true)
	_ui_resp.anchor_left = 0.5
	_ui_resp.anchor_right = 0.5
	_ui_resp.offset_left = -220.0
	_ui_resp.offset_right = 220.0
	_ui_resp.offset_top = 10.0
	_ui_resp.offset_bottom = 36.0
	_ui_resp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_ui_resp)

	_ui_prog_bg = ColorRect.new()
	_ui_prog_bg.anchor_left = 0.5
	_ui_prog_bg.anchor_right = 0.5
	_ui_prog_bg.offset_left = -190.0
	_ui_prog_bg.offset_right = 190.0
	_ui_prog_bg.offset_top = 42.0
	_ui_prog_bg.offset_bottom = 47.0
	_ui_prog_bg.color = Color(1, 1, 1, 0.16)
	_ui_prog_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui_prog_bg)

	_ui_prog_fill = ColorRect.new()
	_ui_prog_fill.anchor_bottom = 1.0
	_ui_prog_fill.color = Color(1.0, 0.35, 0.22, 0.95)
	_ui_prog_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_prog_bg.add_child(_ui_prog_fill)

	_ui_prog_kill = ColorRect.new()
	_ui_prog_kill.color = Color(1.0, 0.85, 0.25, 0.95)
	_ui_prog_kill.offset_top = -3.0
	_ui_prog_kill.offset_bottom = 8.0
	_ui_prog_kill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_prog_bg.add_child(_ui_prog_kill)

	# Top-right buttons: POV toggle + SKIP CTA.
	_ui_pov = Button.new()
	_ui_pov.text = "POV: 1ST"
	_ui_pov.add_theme_font_size_override("font_size", 18)
	_ui_pov.anchor_left = 1.0
	_ui_pov.anchor_right = 1.0
	_ui_pov.offset_left = -335.0
	_ui_pov.offset_right = -205.0
	_ui_pov.offset_top = 14.0
	_ui_pov.offset_bottom = 56.0
	_ui_pov.pressed.connect(func() -> void: _set_fpp(not first_person))
	root.add_child(_ui_pov)

	_ui_skip = UITheme.cta("SKIP  ▶", Color(1.0, 0.28, 0.25))
	_ui_skip.add_theme_font_size_override("font_size", 20)
	_ui_skip.anchor_left = 1.0
	_ui_skip.anchor_right = 1.0
	_ui_skip.offset_left = -192.0
	_ui_skip.offset_right = -24.0
	_ui_skip.offset_top = 12.0
	_ui_skip.offset_bottom = 58.0
	_ui_skip.pressed.connect(func() -> void: skip_pressed.emit())
	root.add_child(_ui_skip)

	# Bottom-left: Blood Strike Eliminated-By card.
	_ui_card = PanelContainer.new()
	_ui_card.anchor_left = 0.0
	_ui_card.anchor_right = 0.0
	_ui_card.anchor_top = 1.0
	_ui_card.anchor_bottom = 1.0
	_ui_card.offset_left = 24.0
	_ui_card.offset_right = 490.0
	_ui_card.offset_top = -206.0
	_ui_card.offset_bottom = -18.0
	_ui_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.05, 0.06, 0.08, 0.9)
	cs.border_color = Color(1.0, 0.22, 0.24, 0.95)
	cs.border_width_left = 6
	cs.skew = Vector2(0.08, 0.0)
	cs.set_corner_radius_all(4)
	cs.content_margin_left = 22
	cs.content_margin_right = 18
	cs.content_margin_top = 10
	cs.content_margin_bottom = 10
	_ui_card.add_theme_stylebox_override("panel", cs)
	root.add_child(_ui_card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_card.add_child(v)

	var top_r := HBoxContainer.new()
	top_r.add_theme_constant_override("separation", 10)
	v.add_child(top_r)
	top_r.add_child(_label("ELIMINATED BY", 14, Color(1.0, 0.42, 0.42), true))
	_ui_dist = _label("", 14, Color(0.75, 0.8, 0.86), true)
	_ui_dist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_r.add_child(_ui_dist)

	var nr := HBoxContainer.new()
	nr.add_theme_constant_override("separation", 12)
	v.add_child(nr)
	_ui_name = _label("", 30, Color(1, 1, 1), true)
	nr.add_child(_ui_name)
	_ui_badge = _label("HEADSHOT", 16, Color(1.0, 0.84, 0.28), true)
	_ui_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nr.add_child(_ui_badge)

	_ui_gun = _label("", 18, Color(0.88, 0.9, 0.94), false)
	v.add_child(_ui_gun)

	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 10)
	v.add_child(hr)
	_ui_hp_l = _label("HP", 16, Color(0.88, 0.9, 0.94), true)
	_ui_hp_l.custom_minimum_size = Vector2(72, 0)
	hr.add_child(_ui_hp_l)
	_ui_hp = _make_bar(Color(0.35, 0.9, 0.55))
	hr.add_child(_ui_hp)

	_ui_armor_row = HBoxContainer.new()
	_ui_armor_row.add_theme_constant_override("separation", 10)
	v.add_child(_ui_armor_row)
	_ui_armor_l = _label("ARM", 16, Color(0.42, 0.85, 1.0), true)
	_ui_armor_l.custom_minimum_size = Vector2(72, 0)
	_ui_armor_row.add_child(_ui_armor_l)
	_ui_armor = _make_bar(Color(0.28, 0.78, 1.0))
	_ui_armor_row.add_child(_ui_armor)

	# Bottom-right: Blood Strike Combat Recap card (damage taken & dealt).
	_ui_recap = PanelContainer.new()
	_ui_recap.anchor_left = 1.0
	_ui_recap.anchor_right = 1.0
	_ui_recap.anchor_top = 1.0
	_ui_recap.anchor_bottom = 1.0
	_ui_recap.offset_left = -450.0
	_ui_recap.offset_right = -24.0
	_ui_recap.offset_top = -176.0
	_ui_recap.offset_bottom = -18.0
	_ui_recap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rcs := StyleBoxFlat.new()
	rcs.bg_color = Color(0.05, 0.06, 0.08, 0.9)
	rcs.border_color = Color(1.0, 0.6, 0.12, 0.92)
	rcs.border_width_left = 6
	rcs.skew = Vector2(0.08, 0.0)
	rcs.set_corner_radius_all(4)
	rcs.content_margin_left = 20
	rcs.content_margin_right = 18
	rcs.content_margin_top = 10
	rcs.content_margin_bottom = 10
	_ui_recap.add_theme_stylebox_override("panel", rcs)
	root.add_child(_ui_recap)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_recap.add_child(rv)
	rv.add_child(_label("COMBAT RECAP", 14, Color(1.0, 0.72, 0.28), true))
	_ui_taken_lbl = _label("", 18, Color(1.0, 0.92, 0.92), true)
	rv.add_child(_ui_taken_lbl)

	_ui_hits_row = HBoxContainer.new()
	_ui_hits_row.add_theme_constant_override("separation", 6)
	_ui_hits_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(_ui_hits_row)

	_ui_dealt_lbl = _label("", 16, Color(0.65, 0.92, 0.75), true)
	rv.add_child(_ui_dealt_lbl)


func _make_bar(col: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 100
	bar.custom_minimum_size = Vector2(0, 12)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(2)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	return bar


func _label(text: String, size: int, col: Color, is_bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if is_bold and UITheme.bold != null:
		l.add_theme_font_override("font", UITheme.bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _show_ui(on: bool) -> void:
	_ui.visible = on
	_ui_t = 0.0
	if not on:
		return
	_ui_mode.text = "1ST PERSON" if first_person else "3RD PERSON"
	_ui_name.text = String(_info.get("name", "?"))
	var head := bool(_info.get("head", false))
	var wraw := String(_info.get("weapon", ""))
	if head:
		_ui_badge.text = "HEADSHOT"
		_ui_badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
		_ui_badge.visible = true
	elif wraw in ["FRAG", "KNIFE"]:
		_ui_badge.text = wraw
		_ui_badge.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3))
		_ui_badge.visible = true
	else:
		_ui_badge.visible = false

	var gun := String(_info.get("gun_id", ""))
	var wline := wraw
	if Catalog.GUNS.has(gun) and wraw not in ["FRAG", "KNIFE"]:
		var gdef := Catalog.GUNS[gun] as Dictionary
		wline = "%s  •  %s" % [String(gdef["name"]), String(gdef["class"]).to_upper()]
	var lv := int(_info.get("evo", 0))
	if lv > 0 and Evo.is_evo(gun):
		var th := Evo.theme(gun)
		wline += "  •  %s LV %d" % [th["name"], lv]
		_ui_gun.add_theme_color_override("font_color", (th["a"] as Color).lightened(0.35))
	else:
		_ui_gun.add_theme_color_override("font_color", Color(0.88, 0.9, 0.94))
	_ui_gun.text = wline

	var k := _sample_at(_rk, _death)
	var v := _sample_at(_rv, _death)
	_ui_dist.text = "%d M" % int(round((k[1] as Vector3).distance_to(v[1])))

	_populate_recap()


func _populate_recap() -> void:
	for c in _ui_hits_row.get_children():
		c.queue_free()

	var total_dmg := 0
	var total_arm := 0
	var hit_cnt := 0
	var head_cnt := 0
	var killer_hits: Array = []
	for h: Array in _rhits:
		var from_k := String(h[1]) == _kkey or _rhits.size() == 1
		if from_k:
			killer_hits.append(h)
		total_dmg += int(h[2])
		total_arm += int(h[5])
		hit_cnt += 1
		if bool(h[3]):
			head_cnt += 1

	if hit_cnt > 0:
		var parts := ["TAKEN %d DMG" % (total_dmg + total_arm), "%d %s" % [hit_cnt, "HIT" if hit_cnt == 1 else "HITS"]]
		if head_cnt > 0:
			parts.append("%d HEAD" % head_cnt)
		_ui_taken_lbl.text = "  •  ".join(parts)
	else:
		_ui_taken_lbl.text = "TAKEN 100+ DMG  •  LETHAL BLOW"

	var show_hits := killer_hits if not killer_hits.is_empty() else _rhits
	var start_idx := maxi(0, show_hits.size() - 5)
	for i in range(start_idx, show_hits.size()):
		var h: Array = show_hits[i]
		var hd := bool(h[3])
		var dmg := int(h[2])
		var arm := int(h[5])
		var tag := "HEAD %d" % dmg if hd else ("ARM -%d" % arm if dmg == 0 and arm > 0 else "BODY %d" % dmg)
		var bg := Color(0.95, 0.68, 0.14, 0.25) if hd else (Color(0.22, 0.65, 0.95, 0.25) if arm > 0 else Color(0.95, 0.24, 0.26, 0.22))
		var bd := Color(1.0, 0.82, 0.28, 0.9) if hd else (Color(0.35, 0.82, 1.0, 0.85) if arm > 0 else Color(1.0, 0.35, 0.35, 0.75))
		var pill := PanelContainer.new()
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := UITheme.box(bg, 2, 0.12, bd, 1)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		pill.add_theme_stylebox_override("panel", sb)
		pill.add_child(_label(tag, 13, bd.lightened(0.2), true))
		_ui_hits_row.add_child(pill)

	var dealt_dmg := 0
	var dealt_cnt := _rdealt.size()
	var dealt_head := 0
	for d: Array in _rdealt:
		dealt_dmg += int(d[2])
		if bool(d[3]):
			dealt_head += 1
	if dealt_cnt > 0:
		var dtxt := "YOU DEALT %d DMG  •  %d %s" % [dealt_dmg, dealt_cnt, "HIT" if dealt_cnt == 1 else "HITS"]
		if dealt_head > 0:
			dtxt += " (%d HEAD)" % dealt_head
		_ui_dealt_lbl.text = dtxt
		_ui_dealt_lbl.add_theme_color_override("font_color", Color(0.45, 0.92, 0.65))
	else:
		_ui_dealt_lbl.text = "YOU DEALT 0 DMG TO KILLER"
		_ui_dealt_lbl.add_theme_color_override("font_color", Color(0.62, 0.66, 0.72))


func _update_ui(delta: float) -> void:
	if not _ui.visible:
		return
	_ui_t += delta
	if _ui_reticle != null:
		_ui_reticle.tick(delta)
	var vh := get_viewport().get_visible_rect().size.y
	var bh := vh * 0.08 * clampf(_ui_t / 0.3, 0.0, 1.0)
	_ui_bars[0].offset_bottom = bh
	_ui_bars[1].offset_top = -bh
	_ui_dot.modulate.a = 1.0 if fmod(_ui_t, 0.9) < 0.55 else 0.15
	_ui_flash.color.a = maxf(0.0, _ui_flash.color.a - delta * 0.85)

	var slide := 1.0 - pow(1.0 - clampf(_ui_t / 0.35, 0.0, 1.0), 3.0)
	_ui_card.modulate.a = slide
	_ui_card.offset_top = -206.0 + (1.0 - slide) * 55.0
	_ui_card.offset_bottom = -18.0 + (1.0 - slide) * 55.0
	_ui_recap.modulate.a = slide
	_ui_recap.offset_top = -176.0 + (1.0 - slide) * 55.0
	_ui_recap.offset_bottom = -18.0 + (1.0 - slide) * 55.0

	if phase == 1:
		_ui_prog_bg.visible = true
		var span := maxf(0.1, (_death + POST) - _rstart)
		var pct := clampf((_rt - _rstart) / span, 0.0, 1.0)
		var kpct := clampf((_death - _rstart) / span, 0.0, 1.0)
		_ui_prog_fill.anchor_right = pct
		_ui_prog_fill.offset_right = 0.0
		_ui_prog_kill.anchor_left = kpct
		_ui_prog_kill.anchor_right = kpct
		_ui_prog_kill.offset_left = -2.0
		_ui_prog_kill.offset_right = 2.0
		if _rt > _death - SLOW_FROM and _rt < _death + POST:
			_ui_mode.text = "%s  ×%.1f" % ["1ST POV" if first_person else "3RD POV", SLOW]
		else:
			_ui_mode.text = "1ST PERSON" if first_person else "3RD PERSON"
	else:
		_ui_prog_bg.visible = false

	var hp := int(_info.get("hp", -1))
	_ui_hp.visible = hp >= 0
	_ui_hp_l.text = "HP %d" % hp if hp >= 0 else ""
	if hp >= 0:
		_ui_hp.value = hp
		var fs := _ui_hp.get_theme_stylebox("fill") as StyleBoxFlat
		fs.bg_color = Color(0.35, 0.9, 0.55) if hp > 50 else (Color(1.0, 0.75, 0.25) if hp > 25 else Color(1.0, 0.25, 0.25))

	var arm := int(_info.get("armor", -1))
	_ui_armor_row.visible = arm >= 0
	if arm >= 0:
		_ui_armor_l.text = "ARM %d" % arm
		_ui_armor.value = arm

	var left := float(game.call("respawn_left")) if game != null else -1.0
	_ui_resp.text = "RESPAWN IN %d" % int(ceil(left)) if left > 0.0 else ""
