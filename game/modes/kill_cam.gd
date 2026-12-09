extends Node3D
## Kill cam.
## Everyone in the match is sampled 10 times a second into a short buffer
## (position, facing, speed, crouch, shots). When you are eliminated the last
## couple of seconds are replayed from behind your killer's shoulder: two
## stand-in soldiers (the killer and you) re-enact the fight, the killing shot
## plays in slow motion, then the camera follows your killer live until you
## respawn. A card shows who got you, with what, from how far and their health.

const Prof := preload("res://game/util/prof.gd")
const Soldier := preload("res://game/actors/soldier.gd")
const Evo := preload("res://game/evo/evo.gd")
const EvoFx := preload("res://game/evo/evo_fx.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")

signal active_changed(on: bool)
signal finished          # replay over (BR hands over to spectating)
signal skip_pressed

const RATE := 0.1        # sampling interval
const KEEP := 4.0        # seconds kept in the buffer
const PRE := 2.2         # replay starts this long before the kill
const POST := 0.4        # and runs on this long after it
const SLOW_FROM := 0.25  # slow motion from this long before the kill...
const SLOW := 0.3        # ...at this speed
const START_DELAY := 0.8 # let the death camera fall first

var game: Node           # Match
var world: Node
var fx: Node
var evo_fx: Node
var sfx: Node
var enabled := true

var active := false
var phase := 0           # 0 waiting, 1 replay, 2 live follow
var _t := 0.0
var _sample_t := 0.0
var _tracks: Dictionary = {}     # key -> Array of [t, pos, yaw, pitch, speed, crouch]
var _shots: Array = []           # [t, key, to]

var _killer: Node3D
var _kkey := ""
var _info: Dictionary = {}
var _death := 0.0
var _rt := 0.0
var _phase_t := 0.0
var _rk: Array = []
var _rv: Array = []
var _rshots: Array = []
var _shot_i := 0
var _victim_down := false
var _finished_sent := false
var _killer_was_visible := true
var _cam: Camera3D
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _ghost: Node3D               # holder for the killer stand-in
var _ghost_soldier: Node3D
var _ghost_key := ""
var _ui: CanvasLayer
var _ui_bars: Array[ColorRect] = []
var _ui_tag: Label
var _ui_dot: Panel
var _ui_mode: Label
var _ui_card: PanelContainer
var _ui_name: Label
var _ui_head: Label
var _ui_gun: Label
var _ui_hp: ProgressBar
var _ui_hp_l: Label
var _ui_dist: Label
var _ui_resp: Label
var _ui_skip: Button
var _ui_flash: ColorRect
var _ui_t := 0.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://graphics.cfg") == OK:
		enabled = bool(cfg.get_value("gameplay", "kill_cam", true))
	_build_ui()


func set_enabled(on: bool) -> void:
	enabled = on
	var cfg := ConfigFile.new()
	cfg.load("user://graphics.cfg")
	cfg.set_value("gameplay", "kill_cam", on)
	cfg.save("user://graphics.cfg")
	if not on and active:
		stop()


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


## Someone fired (bots, other players and you): replayed as a tracer.
func note_shot(who: Object, to: Vector3) -> void:
	if not enabled:
		return
	var k := key_of(who)
	if k != "":
		_shots.append([_t, k, to])
		if active and phase < 2 and (k == _kkey or k == "me"):
			_rshots.append([_t, k, to])


func _sample(key: String, pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: float) -> void:
	var arr: Array = _tracks.get(key, [])
	if arr.is_empty():
		_tracks[key] = arr
	var s := [_t, pos, yaw, pitch, Vector2(vel.x, vel.z).length(), crouch]
	arr.append(s)
	while arr.size() > 1 and _t - float(arr[0][0]) > KEEP:
		arr.pop_front()
	# Keep feeding the replay copies while the replay is running.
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


func clear() -> void:
	_tracks.clear()
	_shots.clear()
	if active:
		stop()


# ------------------------------------------------------------------------------
# Playback
# ------------------------------------------------------------------------------

## Called when you die. info: name, weapon, head, hp (-1 unknown).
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
	_info = info
	_death = _t
	_rk = (_tracks[_kkey] as Array).duplicate()
	_rv = (_tracks["me"] as Array).duplicate()
	_rshots.clear()
	for s: Array in _shots:
		if (String(s[1]) == _kkey or String(s[1]) == "me") and float(s[0]) >= _death - PRE - 0.1:
			_rshots.append(s)
	active = true
	phase = 0
	_phase_t = 0.0
	_victim_down = false
	_finished_sent = false
	return true


func _start_replay() -> void:
	phase = 1
	_rt = maxf(_death - PRE, float(_rk[0][0]) if not _rk.is_empty() else _death - PRE)
	_rt = maxf(_rt, float(_rv[0][0]) if not _rv.is_empty() else _rt)
	_shot_i = 0
	while _shot_i < _rshots.size() and float(_rshots[_shot_i][0]) < _rt:
		_shot_i += 1
	_make_ghost()
	if _ghost == null:
		stop()
		return
	# Your own soldier plays you.
	game.call("_ensure_body")
	var me: Node3D = game.get("local_body")
	if me != null:
		me.call("reset_pose")
		me.visible = true
	_killer_was_visible = _killer.visible if is_instance_valid(_killer) else true
	if is_instance_valid(_killer):
		_killer.visible = false
	if _cam == null:
		_cam = Camera3D.new()
		_cam.name = "KillCamCamera"
		add_child(_cam)
	var pcam: Camera3D = game.get("player").get("camera")
	_cam.far = pcam.far
	_cam.fov = 64.0
	_cam.cull_mask = pcam.cull_mask
	_place_ghosts(_rt)
	var k := _sample_at(_rk, _rt)
	var v := _sample_at(_rv, _rt)
	_cam_pos = _desired_cam(k, v)
	_cam_look = (v[1] as Vector3) + Vector3(0, 1.2, 0)
	_cam.global_position = _cam_pos
	_safe_look(_cam, _cam_look)
	_cam.current = true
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
	if _killer.get("evo") != null:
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


func _desired_cam(k: Array, v: Array) -> Vector3:
	var head: Vector3 = (k[1] as Vector3) + Vector3(0, 1.55 - float(k[5]) * 0.45, 0)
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
	# Over the right shoulder: the killer sits on the left, you in the middle.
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
		if not _victim_down and _rt >= _death:
			_victim_down = true
			_kill_moment()
		var k := _sample_at(_rk, _rt)
		var v := _sample_at(_rv, minf(_rt, _death))
		var want := _desired_cam(k, v)
		var look: Vector3 = (v[1] as Vector3) + Vector3(0, 1.1 if not _victim_down else 0.6, 0)
		var f := 1.0 - exp(-7.0 * delta)
		_cam_pos = _cam_pos.lerp(want, f)
		_cam_look = _cam_look.lerp(look, f)
		_cam.global_position = _cam_pos
		_safe_look(_cam, _cam_look)
		_cam.fov = lerpf(_cam.fov, 46.0 if slow else 64.0, 1.0 - exp(-5.0 * delta))
		_ghost_soldier.call("update_lod", _cam.global_position.distance_to(_ghost.global_position), true)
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


func _replay_shot(key: String, to: Vector3) -> void:
	if key == _kkey:
		_ghost_soldier.call("fire")
		var m: Node3D = _ghost_soldier.get("muzzle")
		var from := m.global_position if m != null else _ghost.global_position + Vector3(0, 1.4, 0)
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
		# Your (frozen, invisible) player body stands on this spot: don't let the
		# ragdoll land on top of it.
		var pl = game.get("player")
		if pl is PhysicsBody3D:
			for pb in me.find_children("*", "PhysicalBone3D", true, false):
				(pb as PhysicalBone3D).add_collision_exception_with(pl)
	if sfx != null:
		sfx.call("play", "kill", -6.0)
	_ui_flash.color = Color(1.0, 0.2, 0.15, 0.35) if not bool(_info.get("head", false)) else Color(1.0, 0.8, 0.3, 0.4)
	var lv := int(_info.get("evo", 0))
	if lv >= 5 and evo_fx != null:
		evo_fx.call("kill", (v[1] as Vector3) + Vector3(0, 1.0, 0), String(_info.get("gun_id", "ar")), lv, bool(_info.get("head", false)))


func _end_replay() -> void:
	phase = 2
	_phase_t = 0.0
	if _ghost != null:
		_ghost.visible = false
	if is_instance_valid(_killer):
		_killer.visible = _killer_was_visible
	_ui_mode.text = "LIVE"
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
		_show_ui(false)
		active_changed.emit(false)
	phase = 0
	_killer = null
	if not _finished_sent:
		_finished_sent = true
		finished.emit()


# ------------------------------------------------------------------------------
# UI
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
	_ui_flash = ColorRect.new()
	_ui_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_flash.color = Color(1, 0, 0, 0)
	_ui_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ui_flash)
	# Cinema bars.
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.92)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		if top:
			bar.anchor_bottom = 0.0
		else:
			bar.anchor_top = 1.0
			bar.anchor_bottom = 1.0
		root.add_child(bar)
		_ui_bars.append(bar)
	# KILLCAM tag, top left.
	var tag := HBoxContainer.new()
	tag.position = Vector2(28, 18)
	tag.add_theme_constant_override("separation", 10)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tag)
	_ui_dot = Panel.new()
	_ui_dot.custom_minimum_size = Vector2(18, 18)
	_ui_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ds := StyleBoxFlat.new()
	ds.bg_color = Color(1.0, 0.2, 0.15)
	ds.set_corner_radius_all(9)
	_ui_dot.add_theme_stylebox_override("panel", ds)
	tag.add_child(_ui_dot)
	_ui_tag = _label("KILLCAM", 30, Color(1, 1, 1))
	tag.add_child(_ui_tag)
	_ui_mode = _label("REPLAY", 20, Color(1.0, 0.45, 0.4))
	_ui_mode.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.add_child(_ui_mode)
	# Skip, top right.
	_ui_skip = Button.new()
	_ui_skip.text = "SKIP  ▶"
	_ui_skip.add_theme_font_size_override("font_size", 24)
	_ui_skip.anchor_left = 1.0
	_ui_skip.anchor_right = 1.0
	_ui_skip.offset_left = -190.0
	_ui_skip.offset_right = -24.0
	_ui_skip.offset_top = 14.0
	_ui_skip.offset_bottom = 74.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.border_color = Color(1, 1, 1, 0.5)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	_ui_skip.add_theme_stylebox_override("normal", sb)
	_ui_skip.add_theme_stylebox_override("hover", sb)
	_ui_skip.add_theme_stylebox_override("pressed", sb)
	_ui_skip.pressed.connect(func() -> void: skip_pressed.emit())
	root.add_child(_ui_skip)
	# Killer card, bottom centre.
	_ui_card = PanelContainer.new()
	_ui_card.anchor_left = 0.0
	_ui_card.anchor_right = 0.0
	_ui_card.anchor_top = 1.0
	_ui_card.anchor_bottom = 1.0
	_ui_card.offset_left = 24.0
	_ui_card.offset_right = 480.0
	_ui_card.offset_top = -190.0
	_ui_card.offset_bottom = -20.0
	_ui_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.06, 0.06, 0.08, 0.86)
	cs.border_color = Color(1.0, 0.3, 0.25, 0.9)
	cs.border_width_left = 6
	cs.set_corner_radius_all(6)
	cs.content_margin_left = 22
	cs.content_margin_right = 18
	cs.content_margin_top = 12
	cs.content_margin_bottom = 12
	_ui_card.add_theme_stylebox_override("panel", cs)
	root.add_child(_ui_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_card.add_child(v)
	v.add_child(_label("ELIMINATED BY", 16, Color(1.0, 0.55, 0.5)))
	var nr := HBoxContainer.new()
	nr.add_theme_constant_override("separation", 14)
	v.add_child(nr)
	_ui_name = _label("", 30, Color(1, 1, 1))
	nr.add_child(_ui_name)
	_ui_head = _label("HEADSHOT", 18, Color(1.0, 0.82, 0.3))
	_ui_head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nr.add_child(_ui_head)
	_ui_gun = _label("", 19, Color(0.85, 0.87, 0.9))
	v.add_child(_ui_gun)
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 12)
	v.add_child(hr)
	_ui_hp_l = _label("HP", 18, Color(0.85, 0.87, 0.9))
	_ui_hp_l.custom_minimum_size = Vector2(84, 0)
	hr.add_child(_ui_hp_l)
	_ui_hp = ProgressBar.new()
	_ui_hp.show_percentage = false
	_ui_hp.max_value = 100
	_ui_hp.custom_minimum_size = Vector2(0, 14)
	_ui_hp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_hp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.35, 0.9, 0.55)
	fill.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.1)
	bg.set_corner_radius_all(3)
	_ui_hp.add_theme_stylebox_override("fill", fill)
	_ui_hp.add_theme_stylebox_override("background", bg)
	hr.add_child(_ui_hp)
	_ui_dist = _label("", 18, Color(0.85, 0.87, 0.9))
	_ui_dist.custom_minimum_size = Vector2(80, 0)
	_ui_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hr.add_child(_ui_dist)
	_ui_resp = _label("", 20, Color(1, 1, 1, 0.85))
	_ui_resp.anchor_left = 0.5
	_ui_resp.anchor_right = 0.5
	_ui_resp.offset_left = -200.0
	_ui_resp.offset_right = 200.0
	_ui_resp.offset_top = 22.0
	_ui_resp.offset_bottom = 52.0
	_ui_resp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_ui_resp)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _show_ui(on: bool) -> void:
	_ui.visible = on
	_ui_t = 0.0
	if not on:
		return
	_ui_mode.text = "REPLAY"
	_ui_name.text = String(_info.get("name", "?"))
	_ui_head.visible = bool(_info.get("head", false))
	var gun := String(_info.get("gun_id", ""))
	var wline := String(_info.get("weapon", ""))
	if Catalog.GUNS.has(gun) and String(_info.get("weapon", "")) not in ["FRAG", "KNIFE"]:
		wline = String((Catalog.GUNS[gun] as Dictionary)["name"])
	var lv := int(_info.get("evo", 0))
	if lv > 0 and Evo.is_evo(gun):
		var th := Evo.theme(gun)
		wline += "   •   %s  LV %d" % [th["name"], lv]
		_ui_gun.add_theme_color_override("font_color", (th["a"] as Color).lightened(0.35))
	else:
		_ui_gun.add_theme_color_override("font_color", Color(0.85, 0.87, 0.9))
	_ui_gun.text = wline
	var k := _sample_at(_rk, _death)
	var v := _sample_at(_rv, _death)
	_ui_dist.text = "%d m" % int(round((k[1] as Vector3).distance_to(v[1])))


func _update_ui(delta: float) -> void:
	if not _ui.visible:
		return
	_ui_t += delta
	var vh := get_viewport().get_visible_rect().size.y
	var bh := vh * 0.085 * clampf(_ui_t / 0.35, 0.0, 1.0)
	_ui_bars[0].offset_bottom = bh
	_ui_bars[1].offset_top = -bh
	_ui_dot.modulate.a = 1.0 if fmod(_ui_t, 1.0) < 0.6 else 0.15
	_ui_flash.color.a = maxf(0.0, _ui_flash.color.a - delta * 0.8)
	var slide := 1.0 - pow(1.0 - clampf(_ui_t / 0.4, 0.0, 1.0), 3.0)
	_ui_card.modulate.a = slide
	_ui_card.offset_top = -190.0 + (1.0 - slide) * 60.0
	_ui_card.offset_bottom = -20.0 + (1.0 - slide) * 60.0
	if phase == 1 and _rt > _death - SLOW_FROM and _rt < _death + POST:
		_ui_mode.text = "REPLAY  ×%.1f" % SLOW
	var hp := int(_info.get("hp", -1))
	_ui_hp.visible = hp >= 0
	_ui_hp_l.text = "HP %d" % hp if hp >= 0 else ""
	if hp >= 0:
		_ui_hp.value = hp
		var fs := _ui_hp.get_theme_stylebox("fill") as StyleBoxFlat
		fs.bg_color = Color(0.35, 0.9, 0.55) if hp > 50 else (Color(1.0, 0.75, 0.25) if hp > 25 else Color(1.0, 0.3, 0.25))
	var left := float(game.call("respawn_left")) if game != null else -1.0
	_ui_resp.text = "Respawn in %d" % int(ceil(left)) if left > 0.0 else ""
