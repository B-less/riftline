extends StaticBody3D
## Another LAN player, as seen on this device. Smoothly follows the 20 Hz state
## packets, animates the soldier body, shows their shots, and reports hits on it
## to the host (the host owns health and decides kills).

const Soldier := preload("res://game/actors/soldier.gd")
const EvoFx := preload("res://game/evo/evo_fx.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")

var peer_id: int = 0
var display_name: String = "Player"
var match_node: Node
var world: Node
var fx: Node
var sfx: Node
var evo_fx: Node
var evo: Dictionary = {}   # their Evo levels: gun -> level
var dead: bool = false

var soldier: Node3D  # Soldier
var outfit: String = "Urban"
var gun: String = "ar"
var _target_pos := Vector3.ZERO
var _target_yaw: float = 0.0
var _pitch: float = 0.0
var _vel := Vector3.ZERO
var _state: int = 0
var _crouch: float = 0.0
var _phase: float = 0.0
var _tag: Label3D
var _body_col: CollisionShape3D
var _head_col: CollisionShape3D
var _flash: MeshInstance3D
var _flash_t: float = 10.0
var _has_state: bool = false

const STATE_CROUCH := 4
const STATE_SLIDE := 5


static func color_for(id: int) -> Color:
	var palette := [Color(0.2, 0.45, 0.85), Color(0.85, 0.55, 0.1), Color(0.2, 0.7, 0.35), Color(0.7, 0.25, 0.75),
		Color(0.15, 0.7, 0.75), Color(0.85, 0.8, 0.2), Color(0.9, 0.35, 0.45), Color(0.5, 0.55, 0.6)]
	return palette[absi(id) % palette.size()]


func _ready() -> void:
	add_to_group("rl_targets")   # admin auto aim
	collision_layer = 1
	collision_mask = 0
	_body_col = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.55
	_body_col.shape = cap
	_body_col.position = Vector3(0, 0.78, 0)
	add_child(_body_col)
	_head_col = CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.15
	_head_col.shape = sph
	_head_col.position = Vector3(0, 1.66, 0)
	add_child(_head_col)
	set_meta("hit_target", self)
	soldier = Soldier.new()
	add_child(soldier)
	soldier.setup(world, outfit, color_for(peer_id), gun)
	_tag = Label3D.new()
	_tag.text = display_name
	_tag.position = Vector3(0, 2.05, 0)
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.font_size = 28
	_tag.pixel_size = 0.004
	_tag.outline_size = 7
	_tag.modulate = color_for(peer_id).lightened(0.35)
	add_child(_tag)
	_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	_flash.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.7, 0.35)
	_flash.material_override = mat
	_flash.visible = false
	soldier.muzzle.add_child(_flash)
	_apply_evo()
	visible = false


func set_display_name(n: String) -> void:
	display_name = n
	if _tag != null:
		_tag.text = n


func apply_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3, state: int) -> void:
	_target_pos = pos
	_target_yaw = deg_to_rad(yaw)
	_pitch = pitch
	_vel = vel
	_state = state
	if not _has_state:
		_has_state = true
		global_position = pos
		rotation.y = _target_yaw
		if not dead:
			visible = true


func _process(delta: float) -> void:
	_flash_t += delta
	if is_instance_valid(_flash):
		_flash.visible = _flash_t < 0.05
	var cam := get_viewport().get_camera_3d()
	if cam != null and soldier != null and not dead:
		soldier.call("update_lod", global_position.distance_to(cam.global_position), cam.is_position_in_frustum(global_position + Vector3(0, 1.0, 0)))
	if not _has_state or dead:
		return
	# Extrapolate slightly with velocity, then ease toward it (hides 20 Hz updates).
	var predicted := _target_pos + _vel * 0.05
	global_position = global_position.lerp(predicted, 1.0 - exp(-18.0 * delta))
	rotation.y = lerp_angle(rotation.y, _target_yaw, 1.0 - exp(-20.0 * delta))
	var crouch_target := 1.0 if (_state == STATE_CROUCH or _state == STATE_SLIDE) else 0.0
	_crouch = lerpf(_crouch, crouch_target, 1.0 - exp(-10.0 * delta))
	var spd := Vector2(_vel.x, _vel.z).length()
	soldier.set("aim_pitch", _pitch)
	soldier.set_motion(spd, _crouch, 1.0 if _state == 6 else 0.0, 0.0 if (_state == 2 or _state == 3) else 1.0)
	_body_col.position.y = 0.78 - _crouch * 0.3
	_head_col.position.y = 1.66 - _crouch * 0.55


func take_hit(damage: int, head_mult: float, _pos: Vector3, _normal: Vector3, shape: int) -> Dictionary:
	if dead:
		return {"damage": 0, "headshot": false, "killed": false, "surface": "flesh"}
	var head := shape == 1
	var dmg := int(round(damage * (head_mult if head else 1.0)))
	soldier.hit_react(head)
	if match_node != null:
		match_node.call("report_hit", peer_id, dmg, head)
	return {"damage": dmg, "headshot": head, "killed": false, "surface": "flesh"}


var is_mate := false


## Battle Royale: teammates get a blue name tag (and show on the radar).
func set_team_color(mate: bool) -> void:
	is_mate = mate
	if _tag != null:
		_tag.modulate = Color(0.45, 0.75, 1.0) if mate else Color(1.0, 0.45, 0.4)


func set_gun(id: String) -> void:
	gun = id
	if soldier == null:
		return
	if _flash.get_parent() != null:
		_flash.get_parent().remove_child(_flash)
	soldier.set_gun(id)
	soldier.muzzle.add_child(_flash)
	_apply_evo()


## Their Evo gun levels (from the roster).
func set_evo(levels: Dictionary) -> void:
	evo = levels
	_apply_evo()


func _evo_level() -> int:
	return int(evo.get(gun, 0))


func _apply_evo() -> void:
	if soldier == null:
		return
	var gm: MeshInstance3D = soldier.get("gun_mesh")
	EvoFx.apply_skin(gm, gun, _evo_level())
	if gm != null:
		EvoKit.rebuild(gun, _evo_level(), gm.owner if gm.owner is Node3D else gm.get_parent())


func show_fire(from: Vector3, to: Vector3) -> void:
	_flash_t = 0.0
	soldier.fire()
	var muzzle: Marker3D = soldier.muzzle
	if sfx != null:
		sfx.play_at("shot_rifle", muzzle.global_position, 0.0)
	var lv := _evo_level()
	if lv >= 2 and evo_fx != null:
		evo_fx.tracer(muzzle.global_position, to, gun)
	elif fx != null:
		fx.tracer(muzzle.global_position, to)
	if fx != null:
		var space := get_world_3d().direct_space_state
		var dir := (to - from).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, to + dir * 0.1, 1, [get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var col: Object = hit.get("collider")
			var surface := "concrete"
			if col != null and col.has_meta("surface"):
				surface = String(col.get_meta("surface"))
			if col != null and col.has_meta("hit_target"):
				surface = "flesh"
			fx.impact(hit["position"], hit["normal"], surface, col)
			if lv >= 3 and evo_fx != null:
				evo_fx.impact(hit["position"], hit["normal"], gun)


func die(impulse: Vector3, head: bool) -> void:
	if dead:
		return
	dead = true
	if not _has_state:
		visible = false
		_body_col.disabled = true
		_head_col.disabled = true
		return
	soldier.ragdoll(impulse * 6.0, head)
	_body_col.disabled = true
	_head_col.disabled = true


func respawn(pos: Vector3) -> void:
	dead = false
	global_position = pos
	_target_pos = pos
	_body_col.disabled = false
	_head_col.disabled = false
	soldier.reset_pose()
	soldier.visible = int(soldier.get("lod")) < 2
	visible = _has_state


func play_emote(emote_name: String) -> void:
	if not dead:
		soldier.play_emote(emote_name)


func set_outfit(o: String) -> void:
	if o == outfit or soldier == null:
		outfit = o
		return
	outfit = o
	# Take the muzzle flash off the old body first: freeing the old soldier would
	# free it too, and _process would then crash every frame on a dead node
	# (which also stopped this player from moving on screen).
	if _flash.get_parent() != null:
		_flash.get_parent().remove_child(_flash)
	var old := soldier
	remove_child(old)
	old.queue_free()
	soldier = Soldier.new()
	add_child(soldier)
	soldier.setup(world, outfit, color_for(peer_id), gun)
	soldier.muzzle.add_child(_flash)
	_apply_evo()
	if dead:
		soldier.visible = false
