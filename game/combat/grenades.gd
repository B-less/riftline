extends Node3D
const Prof := preload("res://game/util/prof.gd")
## Frag grenades: bouncing physics projectiles with a fuse. Visual-only copies are
## spawned for grenades thrown by other LAN players; the owner decides the
## detonation point and broadcasts it (see match.gd).

signal exploded(pos: Vector3, owner_id: int, is_local: bool, grenade_id: int)

const FUSE := 2.4
const RADIUS := 6.5

var fx: Node
var sfx: Node
var _grenades: Dictionary = {}  # id -> {"body", "t", "local", "owner"}
var _next_id: int = 1
var _mesh: Mesh
var _mat: Material


func _ready() -> void:
	var m := CylinderMesh.new()
	m.top_radius = 0.032
	m.bottom_radius = 0.032
	m.height = 0.085
	m.radial_segments = 10
	_mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.3, 0.2)
	mat.roughness = 0.6
	mat.metallic = 0.3
	_mat = mat


func make_visual() -> Node3D:
	var n := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _mesh
	body.material_override = _mat
	n.add_child(body)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.012
	cm.bottom_radius = 0.014
	cm.height = 0.03
	cap.mesh = cm
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.35, 0.35, 0.36)
	cap_mat.metallic = 0.8
	cap.material_override = cap_mat
	cap.position = Vector3(0, 0.055, 0)
	n.add_child(cap)
	var lever := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.012, 0.07, 0.006)
	lever.mesh = lm
	lever.material_override = cap_mat
	lever.position = Vector3(0.034, 0.02, 0)
	n.add_child(lever)
	return n


## Throws a grenade. Returns its id.
func throw(from: Vector3, velocity: Vector3, owner_id: int, is_local: bool, fixed_id: int = -1) -> int:
	var id := fixed_id if fixed_id > 0 else _next_id
	_next_id = maxi(_next_id, id) + 1
	var body := RigidBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 1
	body.mass = 0.4
	body.continuous_cd = true
	body.contact_monitor = true
	body.max_contacts_reported = 2
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.8
	body.physics_material_override = pm
	body.angular_damp = 1.0
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.04
	col.shape = shape
	body.add_child(col)
	body.add_child(make_visual())
	add_child(body)
	body.global_position = from
	body.linear_velocity = velocity
	body.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	body.body_entered.connect(func(_b: Node) -> void:
		if sfx != null and body.linear_velocity.length() > 1.5:
			sfx.play_at("grenade_bounce", body.global_position, -6.0, 0.15)
	)
	_grenades[id] = {"body": body, "t": 0.0, "local": is_local, "owner": owner_id}
	return id


## Removes a remote grenade copy and plays its explosion at the owner's position.
func remote_explode(id: int, pos: Vector3) -> void:
	if _grenades.has(id):
		var g: Dictionary = _grenades[id]
		(g["body"] as Node).queue_free()
		_grenades.erase(id)
	if fx != null:
		fx.explosion(pos)


func _physics_process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_physics_process_body(delta)
	Prof.add("grenades", Time.get_ticks_usec() - _pt)


func _physics_process_body(delta: float) -> void:
	for id: int in _grenades.keys():
		var g: Dictionary = _grenades[id]
		var t: float = float(g["t"]) + delta
		g["t"] = t
		var body: RigidBody3D = g["body"]
		# Remote copies wait for the owner's explosion message (with a safety timeout).
		if not bool(g["local"]):
			if t > FUSE + 1.5:
				body.queue_free()
				_grenades.erase(id)
			continue
		if t >= FUSE:
			var pos := body.global_position
			body.queue_free()
			_grenades.erase(id)
			if fx != null:
				fx.explosion(pos)
			exploded.emit(pos, int(g["owner"]), true, id)
