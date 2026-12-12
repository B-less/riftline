extends CharacterBody3D
const Prof := preload("res://game/util/prof.gd")
## Hostile training bot for Practice mode.
## Patrols the port on the navmesh, spots the player with line-of-sight checks,
## reacts after a short delay, then strafes and fires in bursts. Accuracy falls off
## with distance and when the player is moving fast or crouched. Ragdolls on death.

const Soldier := preload("res://game/actors/soldier.gd")
const Catalog := preload("res://game/weapons/gun_catalog.gd")

enum AIState { PATROL, ENGAGE, SEARCH, DEAD }

var bot_name: String = "BOT"
var match_node: Node
var player  # PlayerController
var fx: Node
var sfx: Node
var world: Node
var spawn_points: Array[Vector3] = []
var ffa: bool = false           # Free-for-all: also fights the other bots
var team: int = -1              # Battle Royale team (0 = your team); -1 = everyone is an enemy
var kills: int = 0
var deaths: int = 0
var gun_name: String = "RIFLE"
var _gun_sound: String = "shot_rifle"
var _target: Node3D             # who we are fighting (player or another bot)

# Difficulty knobs
var reaction_time: float = 0.45
var accuracy: float = 0.32
var damage_min: int = 9
var damage_max: int = 14
var view_range: float = 45.0

var health: int = 100
var state: int = AIState.PATROL
var soldier: Node3D  # Soldier
var _agent: NavigationAgent3D
var _rng := RandomNumberGenerator.new()
var _phase: float = 0.0
var _sense_t: float = 0.0
var _sees_player: bool = false
var _seen_for: float = 0.0
var _last_seen_pos := Vector3.ZERO
var _lost_t: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_t: float = 0.0
var _burst_left: int = 0
var _shot_t: float = 0.0
var _burst_pause: float = 0.0
var _flash_t: float = 10.0
var _flash: MeshInstance3D
var _respawn_t: float = -1.0
var _patrol_target := Vector3.ZERO
var _aim_pitch: float = 0.0
var _repath_t: float = 0.0
var _stuck_t: float = 0.0
var _stuck_from := Vector3.ZERO
var _goal := Vector3.ZERO      # where we're heading (used directly until the navmesh exists)
var _nav_live: bool = false    # true once the baked navmesh is on the map


func _ready() -> void:
	add_to_group("rl_bots")
	add_to_group("rl_targets")
	_rng.randomize()
	collision_layer = 1
	collision_mask = 1
	var body_col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.55
	body_col.shape = cap
	body_col.position = Vector3(0, 0.78, 0)
	add_child(body_col)
	var head_col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.15
	head_col.shape = sph
	head_col.position = Vector3(0, 1.66, 0)
	add_child(head_col)
	set_meta("hit_target", self)
	soldier = Soldier.new()
	add_child(soldier)
	var outfits: Array = Soldier.OUTFITS.keys()
	var guns := ["ar", "ak", "smg", "px90", "zephyr", "hornet", "vx5", "ks12", "dmr"]
	var gid: String = guns[_rng.randi() % guns.size()]
	var gdef: Dictionary = Catalog.GUNS[gid]
	gun_name = String(gdef["name"]).get_slice(" ", 0)
	_gun_sound = String(gdef["sound"])
	soldier.setup(world, outfits[_rng.randi() % outfits.size()], Color(0.9, 0.15, 0.1), gid)
	_build_flash()
	var tag := Label3D.new()
	tag.text = bot_name
	tag.position = Vector3(0, 2.05, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 26
	tag.pixel_size = 0.004
	tag.outline_size = 6
	tag.modulate = Color(0.45, 0.75, 1.0) if team == 0 else Color(1.0, 0.45, 0.4)
	add_child(tag)
	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 0.8
	_agent.target_desired_distance = 1.0
	_agent.radius = 0.4
	_agent.height = 1.8
	add_child(_agent)
	_pick_patrol_target()


func _build_flash() -> void:
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	_flash.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.75, 0.4)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	mat.albedo_texture = gt
	_flash.material_override = mat
	_flash.visible = false
	soldier.muzzle.add_child(_flash)


# ------------------------------------------------------------------------------
# Damage
# ------------------------------------------------------------------------------

func _br() -> Node:
	return match_node.get("br") if match_node != null else null


## Teammates of the local player can't be hurt by them.
func is_friend() -> bool:
	return team == 0 and _br() != null


func take_hit(damage: int, head_mult: float, pos: Vector3, normal: Vector3, shape: int) -> Dictionary:
	if state == AIState.DEAD or is_friend():
		return {"damage": 0, "headshot": false, "killed": false, "surface": "flesh"}
	var head := shape == 1
	var dmg := int(round(damage * (head_mult if head else 1.0)))
	health -= dmg
	# Getting shot reveals the shooter.
	if player != null:
		_last_seen_pos = player.global_position
		if state != AIState.ENGAGE:
			_target = player
		if state == AIState.PATROL:
			state = AIState.SEARCH
			_lost_t = 0.0
	var killed := health <= 0
	if not killed:
		soldier.hit_react(head)
	if killed:
		_die(-normal * (6.0 if head else 4.0) + Vector3(0, 1.5, 0), "head" if head else "torso")
		if match_node != null:
			match_node.call("on_bot_killed", self, head)
	return {"damage": dmg, "headshot": head, "killed": killed, "surface": "flesh"}


## Shot by another bot (Free-for-all).
func take_bot_hit(damage: int, attacker: Node3D, head: bool) -> void:
	if state == AIState.DEAD:
		return
	health -= damage
	if state != AIState.ENGAGE and is_instance_valid(attacker):
		_target = attacker
		_last_seen_pos = attacker.global_position
		state = AIState.SEARCH
		_lost_t = 0.0
	if health <= 0:
		var dir := (global_position - attacker.global_position).normalized()
		_die(dir * (6.0 if head else 4.0) + Vector3(0, 1.5, 0), "head" if head else "torso")
		if match_node != null:
			match_node.call("on_bot_killed_by_bot", self, attacker, head)
	else:
		soldier.hit_react(head)


func take_zone_damage(d: int) -> void:
	if state == AIState.DEAD:
		return
	health -= d
	if health <= 0:
		_die(Vector3(0, 2, 0), "torso")
		if match_node != null:
			match_node.call("on_bot_zone_death", self)


func take_explosion(damage: int, from: Vector3) -> void:
	if state == AIState.DEAD or is_friend():
		return
	health -= damage
	if health <= 0:
		var dir := (global_position + Vector3.UP - from).normalized()
		_die(dir * 9.0 + Vector3(0, 4.0, 0), "torso")
		if match_node != null:
			match_node.call("on_bot_killed", self, false)


func _die(impulse: Vector3, part: String) -> void:
	state = AIState.DEAD
	health = 0
	soldier.ragdoll(impulse * 6.0, part == "head")
	for c in get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).disabled = true
		elif c is Label3D:
			(c as Label3D).visible = false
	_respawn_t = 6.0
	velocity = Vector3.ZERO
	var pk: Node = match_node.get("pickups") if match_node != null else null
	if pk != null:
		var d: Dictionary = Catalog.GUNS[soldier.gun_id]
		pk.call("drop_gun", soldier.gun_id, global_position, _rng.randi_range(int(d["mag"]) / 2, int(d["mag"])), int(d["mag"]) * _rng.randi_range(1, 2))


func _respawn() -> void:
	state = AIState.PATROL
	health = 100
	_seen_for = 0.0
	_sees_player = false
	var best := spawn_points[0] if not spawn_points.is_empty() else Vector3.ZERO
	var best_score := -1.0
	for sp in spawn_points:
		var d: float = sp.distance_to(player.global_position) if player != null else 0.0
		# avoid spawning on top of other bots
		var crowd := 0.0
		for other in get_parent().get_children():
			if other != self and other is CharacterBody3D and (other as Node3D).global_position.distance_to(sp) < 4.0:
				crowd += 30.0
		var score := d - crowd + _rng.randf() * 15.0
		if score > best_score:
			best_score = score
			best = sp
	global_position = best + Vector3(_rng.randf_range(-1.5, 1.5), 0.0, _rng.randf_range(-1.5, 1.5))
	velocity = Vector3.ZERO
	soldier.reset_pose()
	for c in get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).disabled = false
		elif c is Label3D:
			(c as Label3D).visible = true
	_pick_patrol_target()


# ------------------------------------------------------------------------------
# AI
# ------------------------------------------------------------------------------

func _player_alive() -> bool:
	return player != null and match_node != null and bool(match_node.call("is_local_alive"))


func _eye() -> Vector3:
	return global_position + Vector3(0, 1.6, 0)


func is_dead() -> bool:
	return state == AIState.DEAD


func _alive(t: Node3D) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	if t == player:
		return _player_alive()
	return t.has_method("is_dead") and not bool(t.call("is_dead"))


## Picks the nearest visible enemy; keeps the current one while it stays visible.
func _sense_target() -> bool:
	if not ffa:
		_target = player
		return _can_see(player)
	if _alive(_target) and _can_see(_target):
		return true
	var best: Node3D = null
	var bd := 1e9
	var cands: Array = [player]
	if match_node != null:
		cands.append_array(match_node.get("_bots") as Array)
	for c in cands:
		var t := c as Node3D
		if t == self or not _alive(t) or _same_team(t):
			continue
		var d := global_position.distance_to(t.global_position)
		if d < bd and _can_see(t):
			bd = d
			best = t
	if best != null:
		_target = best
		return true
	return false


func _same_team(t: Node3D) -> bool:
	if team < 0:
		return false
	if t == player:
		return team == 0
	return int(t.get("team")) == team


func _can_see(t: Node3D) -> bool:
	if not _alive(t):
		return false
	var target: Vector3 = t.global_position + Vector3(0, 1.3, 0)
	var dist := _eye().distance_to(target)
	if dist > view_range:
		return false
	# Field of view (wide) unless very close.
	var fwd := -global_basis.z
	var to_p := (target - _eye()).normalized()
	if dist > 6.0 and fwd.dot(to_p) < -0.2 and state == AIState.PATROL:
		return false
	var q := PhysicsRayQueryParameters3D.create(_eye(), target, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.get("collider") == t


func _pick_patrol_target() -> void:
	if spawn_points.is_empty():
		return
	var br := _br()
	if br != null:
		if team == 0 and _player_alive():
			# Teammates stay close to you.
			_patrol_target = player.global_position + Vector3(_rng.randf_range(-7, 7), 0, _rng.randf_range(-7, 7))
		elif bool(br.get("started")) and _rng.randf() < 0.7:
			_patrol_target = br.call("safe_point", _rng)
		else:
			_patrol_target = spawn_points[_rng.randi() % spawn_points.size()] + Vector3(_rng.randf_range(-6, 6), 0, _rng.randf_range(-6, 6))
		_nav_to(_patrol_target)
		_patrol_target = _goal
		return
	if player != null and _rng.randf() < (0.3 if ffa else 0.55):
		# Hunt: head for the player's rough area (they don't know exactly where).
		var p: Vector3 = player.global_position
		_patrol_target = p + Vector3(_rng.randf_range(-12, 12), 0, _rng.randf_range(-12, 12))
		var mc: Vector3 = match_node.call("map_centre") if match_node != null else Vector3.ZERO
		var mh: Vector2 = match_node.call("map_half") if match_node != null else Vector2(50, 50)
		_patrol_target.x = clampf(_patrol_target.x, mc.x - mh.x, mc.x + mh.x)
		_patrol_target.z = clampf(_patrol_target.z, mc.z - mh.y, mc.z + mh.y)
	else:
		_patrol_target = spawn_points[_rng.randi() % spawn_points.size()] + Vector3(_rng.randf_range(-4, 4), 0, _rng.randf_range(-4, 4))
	_nav_to(_patrol_target)
	_patrol_target = _goal


# ------------------------------------------------------------------------------
# Navigation helpers. The navmesh is baked on a background thread, so for the
# first moments of a match the map is empty. Querying a path then makes Godot
# log "not expect to not find the most reachable polygons", so until the mesh is
# live the bot just walks straight at its goal.
# ------------------------------------------------------------------------------

func _nav_ok() -> bool:
	if _nav_live:
		return true
	if _agent == null or not is_inside_tree():
		return false
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	_nav_live = NavigationServer3D.map_get_closest_point_owner(map, global_position).is_valid()
	if _nav_live:
		# Mesh just came online: hand the goal we were walking toward to the agent.
		_agent.target_position = NavigationServer3D.map_get_closest_point(map, _goal)
	return _nav_live


func _nav_to(pos: Vector3) -> void:
	if _nav_ok():
		# Snap the goal onto the navmesh so the query always has a real end polygon.
		pos = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, pos)
		if _agent.target_position.distance_squared_to(pos) > 0.04:
			_agent.target_position = pos
	_goal = pos


func _nav_next() -> Vector3:
	if _nav_ok():
		return _agent.get_next_path_position()
	return _goal


func _nav_done() -> bool:
	if _nav_ok():
		return _agent.is_navigation_finished()
	var d := _goal - global_position
	d.y = 0.0
	return d.length() < 1.0


var _phys_n := 0
var _skip_acc := 0.0


func _physics_process(delta: float) -> void:
	# Low preset: bots you can't see and that aren't fighting think and move
	# every other step (with the time saved up), halving their CPU cost.
	_phys_n += 1
	if Soldier.low_end and state != AIState.ENGAGE and state != AIState.DEAD and not bool(soldier.get("on_screen")) and _phys_n % 2 == 1:
		_skip_acc += delta
		return
	delta += _skip_acc
	_skip_acc = 0.0
	var _pt := Time.get_ticks_usec()
	_physics_process_body(delta)
	Prof.add("bots", Time.get_ticks_usec() - _pt)


func _physics_process_body(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 22.0 * delta
	else:
		velocity.y = 0.0
	_flash_t += delta
	_flash.visible = _flash_t < 0.04
	if state == AIState.DEAD:
		_respawn_t -= delta
		if _respawn_t <= 0.0 and not _match_frozen() and _br() == null:
			_respawn()
		return
	if _match_frozen():
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		soldier.set_motion(0.0, 0.0, 0.0, 0.0)
		return

	_sense_t -= delta
	if _sense_t <= 0.0:
		_sense_t = 0.15
		var had := _target
		_sees_player = _sense_target()
		if _target != had:
			_seen_for = 0.0
	if _sees_player:
		_seen_for += delta
		_last_seen_pos = _target.global_position
		_lost_t = 0.0
		state = AIState.ENGAGE
	else:
		_seen_for = 0.0
		if state == AIState.ENGAGE:
			state = AIState.SEARCH
			_nav_to(_last_seen_pos)
		if state == AIState.SEARCH:
			_lost_t += delta
			if _lost_t > 6.0:
				state = AIState.PATROL
				_pick_patrol_target()

	# Re-path regularly and recover when stuck.
	_repath_t -= delta
	_stuck_t += delta
	if _stuck_t > 2.5:
		if state != AIState.ENGAGE and global_position.distance_to(_stuck_from) < 0.6:
			_pick_patrol_target()
		_stuck_t = 0.0
		_stuck_from = global_position
	if _repath_t <= 0.0 and state == AIState.PATROL:
		_repath_t = 3.0
		if team == 0 and _br() != null:
			_pick_patrol_target()
		_nav_to(_patrol_target)

	var move_target := Vector3.ZERO
	var speed := 3.2
	var face := Vector3.ZERO
	match state:
		AIState.PATROL:
			if _nav_done():
				_pick_patrol_target()
			move_target = _nav_next()
		AIState.SEARCH:
			speed = 4.0
			_nav_to(_last_seen_pos)
			move_target = _nav_next()
		AIState.ENGAGE:
			face = _target.global_position
			var dist := global_position.distance_to(_target.global_position)
			_strafe_t -= delta
			if _strafe_t <= 0.0:
				_strafe_t = _rng.randf_range(0.7, 1.6)
				_strafe_dir = -_strafe_dir if _rng.randf() < 0.75 else _strafe_dir
			var to_p: Vector3 = (_target.global_position - global_position)
			to_p.y = 0.0
			to_p = to_p.normalized()
			var side := Vector3(-to_p.z, 0.0, to_p.x) * _strafe_dir
			var wish := side
			if dist > 20.0:
				wish = (wish * 0.5 + to_p).normalized()
				speed = 3.6
			elif dist < 7.0:
				wish = (wish - to_p * 0.6).normalized()
				speed = 2.6
			else:
				speed = 2.4
			# Short combat strafes steer directly: re-querying a path every frame
			# is wasted work on a phone and often targets a spot off the navmesh.
			move_target = global_position + wish * 2.5
			_update_shooting(delta, dist)

	var horiz := Vector3.ZERO
	if move_target != Vector3.ZERO:
		var d := move_target - global_position
		d.y = 0.0
		if d.length() > 0.15:
			horiz = d.normalized() * speed
	velocity.x = lerpf(velocity.x, horiz.x, 1.0 - exp(-8.0 * delta))
	velocity.z = lerpf(velocity.z, horiz.z, 1.0 - exp(-8.0 * delta))
	move_and_slide()

	# Facing: toward the player when engaging, otherwise along movement.
	var look_dir := Vector3.ZERO
	if face != Vector3.ZERO:
		look_dir = face - global_position
		var dy: float = (_target.global_position.y + 1.2) - (global_position.y + 1.5)
		_aim_pitch = lerpf(_aim_pitch, rad_to_deg(atan2(dy, Vector2(look_dir.x, look_dir.z).length())), 0.2)
	else:
		look_dir = Vector3(velocity.x, 0, velocity.z)
		_aim_pitch = lerpf(_aim_pitch, 0.0, 0.1)
	look_dir.y = 0.0
	if look_dir.length() > 0.1:
		var target_yaw := atan2(-look_dir.x, -look_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-10.0 * delta))

	var spd := Vector2(velocity.x, velocity.z).length()
	# Far away bots skip skeletal animation (big map performance).
	var cam := get_viewport().get_camera_3d()
	if cam != null and not bool(soldier.get("ragdolled")):
		soldier.call("update_lod", global_position.distance_to(cam.global_position), cam.is_position_in_frustum(global_position + Vector3(0, 1.0, 0)))
	soldier.set("aim_pitch", _aim_pitch)
	soldier.set_motion(spd, 0.0, 0.0 if is_on_floor() else 1.0, 1.0 if state == AIState.ENGAGE else 0.6)


func _update_shooting(delta: float, dist: float) -> void:
	if _seen_for < reaction_time:
		return
	_shot_t -= delta
	if _burst_left <= 0:
		_burst_pause -= delta
		if _burst_pause <= 0.0:
			_burst_left = _rng.randi_range(3, 6)
		return
	if _shot_t > 0.0:
		return
	_shot_t = 0.1
	_burst_left -= 1
	if _burst_left <= 0:
		_burst_pause = _rng.randf_range(0.45, 1.0)
	_fire(dist)


func _fire(dist: float) -> void:
	_flash_t = 0.0
	soldier.fire()
	var muzzle: Marker3D = soldier.muzzle
	var from := muzzle.global_position
	if sfx != null:
		sfx.play_at(_gun_sound, from, -1.0)
	if _target != player:
		_fire_at_bot(from, dist)
		return
	var pspeed: float = Vector2(player.velocity.x, player.velocity.z).length()
	var chance := accuracy * clampf(1.15 - dist / 55.0, 0.15, 1.0)
	chance *= lerpf(1.0, 0.55, clampf(pspeed / 9.0, 0.0, 1.0))
	if player.state_machine.get_state_name() in ["CROUCH", "SLIDE"]:
		chance *= 0.8
	var target: Vector3 = player.global_position + Vector3(0, 1.2, 0)
	if _rng.randf() < chance:
		var dmg := _rng.randi_range(damage_min, damage_max)
		_note_shot(target)
		match_node.call("damage_local", dmg, global_position + Vector3(0, 1.5, 0), bot_name, gun_name, false, self)
		if fx != null and _rng.randf() < 0.4:
			fx.tracer(from, target)
		return
	# Miss: bullet lands near the player.
	var miss := target + Vector3(_rng.randf_range(-1.2, 1.2), _rng.randf_range(-0.9, 0.9), _rng.randf_range(-1.2, 1.2))
	var dir := (miss - from).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 80.0, 1, [get_rid(), player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * 80.0
	if not hit.is_empty():
		end = hit["position"]
		if fx != null:
			var surface := "concrete"
			var col: Object = hit.get("collider")
			if col != null and col.has_meta("surface"):
				surface = String(col.get_meta("surface"))
			fx.impact(end, hit["normal"], surface, col)
	if fx != null and _rng.randf() < 0.5:
		fx.tracer(from, end)
	_note_shot(end)
	# Near-miss crack when the bullet passes close to the player.
	if sfx != null and _rng.randf() < 0.4:
		sfx.play_at("whiz", player.global_position + dir * 0.5, -4.0, 0.2)


## Kill cam recording (shots at the player are replayed if they kill you).
func _note_shot(to: Vector3) -> void:
	var kc = match_node.get("killcam") if match_node != null else null
	if kc != null:
		kc.call("note_shot", self, to)


func _match_frozen() -> bool:
	return match_node != null and (bool(match_node.get("_match_over")) or bool(match_node.get("in_lobby")))


func _fire_at_bot(from: Vector3, dist: float) -> void:
	var t := _target
	var tv: Vector3 = (t as CharacterBody3D).velocity if t is CharacterBody3D else Vector3.ZERO
	var chance := accuracy * clampf(1.15 - dist / 55.0, 0.15, 1.0)
	chance *= lerpf(1.0, 0.6, clampf(Vector2(tv.x, tv.z).length() / 6.0, 0.0, 1.0))
	var aim := t.global_position + Vector3(0, 1.2, 0)
	if _rng.randf() < chance:
		var head := _rng.randf() < 0.12
		var dmg := _rng.randi_range(damage_min, damage_max)
		if head:
			dmg = int(dmg * 1.8)
		if fx != null:
			if _rng.randf() < 0.5:
				fx.tracer(from, aim)
		t.call("take_bot_hit", dmg, self, head)
		return
	var miss := aim + Vector3(_rng.randf_range(-1.2, 1.2), _rng.randf_range(-0.9, 0.9), _rng.randf_range(-1.2, 1.2))
	var dir := (miss - from).normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 80.0, 1, [get_rid(), (t as CollisionObject3D).get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var end := from + dir * 80.0
	if not hit.is_empty():
		end = hit["position"]
		if fx != null:
			var col: Object = hit.get("collider")
			var surface := "concrete"
			if col != null and col.has_meta("surface"):
				surface = String(col.get_meta("surface"))
			fx.impact(end, hit["normal"], surface, col)
	if fx != null and _rng.randf() < 0.5:
		fx.tracer(from, end)
