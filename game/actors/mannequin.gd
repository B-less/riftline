extends RefCounted
## Procedural soldier body used by hostile bots and other LAN players.
## build() returns {"root", "parts": {torso, head, arm_l, arm_r, leg_l, leg_r, gun}, "muzzle"}.
## animate() drives a simple walk cycle, crouch and aim pitch.
## make_ragdoll() swaps the body for physics boxes joined at the shoulders/hips/neck.

const RAGDOLL_LAYER := 8


static func _mat(world: Node, c: Color, metallic: float = 0.0, rough: float = 0.7) -> Material:
	return world.make_weapon_material(2, {
		"base_color": c, "base_color_b": c.darkened(0.12), "metallic_base": metallic,
		"roughness_base": rough, "edge_wear": 0.3, "edge_width": 0.012,
		"wear_color": c.lightened(0.25), "local_scale": 4.0,
	})


static func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	mi.set_instance_shader_parameter("box_size", size)
	return mi


static func _pivot(parent: Node3D, pname: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = pname
	n.position = pos
	n.set_meta("rest", n.transform)
	parent.add_child(n)
	return n


static func build(world: Node, team_color: Color) -> Dictionary:
	var root := Node3D.new()
	var cloth := _mat(world, Color(0.26, 0.28, 0.24), 0.0, 0.9)
	var vest := _mat(world, team_color, 0.0, 0.75)
	var dark := _mat(world, Color(0.1, 0.1, 0.11), 0.3, 0.6)
	var skin := _mat(world, Color(0.45, 0.33, 0.25), 0.0, 0.8)
	var gun_mat := _mat(world, Color(0.08, 0.08, 0.09), 0.7, 0.45)

	var torso := _pivot(root, "torso", Vector3(0, 0.95, 0))
	_box(torso, Vector3(0, 0.3, 0), Vector3(0.42, 0.56, 0.24), cloth)
	_box(torso, Vector3(0, 0.33, 0), Vector3(0.45, 0.4, 0.28), vest)
	_box(torso, Vector3(0, 0.02, 0), Vector3(0.36, 0.14, 0.22), dark)
	var head := _pivot(torso, "head", Vector3(0, 0.62, 0))
	_box(head, Vector3(0, 0.1, 0), Vector3(0.2, 0.22, 0.22), skin)
	_box(head, Vector3(0, 0.18, 0), Vector3(0.24, 0.12, 0.26), vest)
	_box(head, Vector3(0, 0.1, -0.115), Vector3(0.17, 0.05, 0.02), dark)
	var arm_r := _pivot(torso, "arm_r", Vector3(0.27, 0.5, 0))
	_box(arm_r, Vector3(0, -0.27, 0), Vector3(0.11, 0.56, 0.12), cloth)
	_box(arm_r, Vector3(0, -0.55, 0), Vector3(0.09, 0.1, 0.1), dark)
	var arm_l := _pivot(torso, "arm_l", Vector3(-0.27, 0.5, 0))
	_box(arm_l, Vector3(0, -0.27, 0), Vector3(0.11, 0.56, 0.12), cloth)
	_box(arm_l, Vector3(0, -0.55, 0), Vector3(0.09, 0.1, 0.1), dark)
	arm_r.rotation_degrees = Vector3(70, 0, 8)
	arm_l.rotation_degrees = Vector3(80, 0, -30)
	arm_r.set_meta("rest", arm_r.transform)
	arm_l.set_meta("rest", arm_l.transform)
	var leg_l := _pivot(root, "leg_l", Vector3(-0.11, 0.95, 0))
	_box(leg_l, Vector3(0, -0.45, 0), Vector3(0.16, 0.9, 0.18), cloth)
	_box(leg_l, Vector3(0, -0.88, -0.04), Vector3(0.17, 0.14, 0.28), dark)
	var leg_r := _pivot(root, "leg_r", Vector3(0.11, 0.95, 0))
	_box(leg_r, Vector3(0, -0.45, 0), Vector3(0.16, 0.9, 0.18), cloth)
	_box(leg_r, Vector3(0, -0.88, -0.04), Vector3(0.17, 0.14, 0.28), dark)
	var gun := _pivot(torso, "gun", Vector3(0.12, 0.38, -0.42))
	_box(gun, Vector3(0, 0, 0), Vector3(0.06, 0.09, 0.5), gun_mat)
	_box(gun, Vector3(0, -0.09, 0.08), Vector3(0.04, 0.12, 0.06), gun_mat)
	_box(gun, Vector3(0, 0.0, 0.32), Vector3(0.05, 0.1, 0.16), gun_mat)
	var muzzle := Marker3D.new()
	muzzle.position = Vector3(0, 0.01, -0.28)
	gun.add_child(muzzle)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return {
		"root": root, "muzzle": muzzle,
		"parts": {"torso": torso, "head": head, "arm_l": arm_l, "arm_r": arm_r, "leg_l": leg_l, "leg_r": leg_r, "gun": gun},
	}


## phase advances with distance walked; move_k 0..1; crouch_k 0..1; pitch in degrees.
static func animate(m: Dictionary, phase: float, move_k: float, crouch_k: float, pitch_deg: float) -> void:
	var parts: Dictionary = m["parts"]
	var swing := sin(phase) * 38.0 * move_k
	var leg_l: Node3D = parts["leg_l"]
	var leg_r: Node3D = parts["leg_r"]
	leg_l.rotation_degrees = Vector3(swing + crouch_k * 70.0, 0, 0)
	leg_r.rotation_degrees = Vector3(-swing + crouch_k * 30.0, 0, 0)
	leg_l.scale = Vector3(1.0, 1.0 - crouch_k * 0.35, 1.0)
	leg_r.scale = Vector3(1.0, 1.0 - crouch_k * 0.35, 1.0)
	var torso: Node3D = parts["torso"]
	torso.position.y = 0.95 - crouch_k * 0.42 + absf(sin(phase)) * 0.03 * move_k
	torso.rotation_degrees = Vector3(clampf(pitch_deg, -60.0, 60.0) * 0.55 + crouch_k * 8.0, 0, sin(phase) * 3.0 * move_k)
	(parts["head"] as Node3D).rotation_degrees.x = clampf(pitch_deg, -60.0, 60.0) * 0.4


static func make_ragdoll(parent: Node, m: Dictionary, impulse: Vector3, hit_part: String = "torso") -> Node3D:
	var holder := Node3D.new()
	holder.name = "Ragdoll"
	parent.add_child(holder)
	var parts: Dictionary = m["parts"]
	var bodies := {}
	for pname: String in ["torso", "head", "arm_l", "arm_r", "leg_l", "leg_r", "gun"]:
		var part: Node3D = parts[pname]
		var body := RigidBody3D.new()
		body.collision_layer = RAGDOLL_LAYER
		body.collision_mask = 1
		body.mass = 3.0 if pname == "torso" else 1.2
		body.linear_damp = 0.15
		body.angular_damp = 1.5
		holder.add_child(body)
		body.global_transform = part.global_transform
		var aabb := AABB()
		var first := true
		for child in part.get_children():
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				var copy := mi.duplicate() as MeshInstance3D
				body.add_child(copy)
				copy.transform = mi.transform
				var box_aabb := Transform3D(Basis.IDENTITY, mi.position) * mi.get_aabb()
				aabb = box_aabb if first else aabb.merge(box_aabb)
				first = false
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = aabb.size * Vector3(0.9, 0.95, 0.9)
		col.shape = shape
		col.position = aabb.get_center()
		body.add_child(col)
		bodies[pname] = body
	var torso: RigidBody3D = bodies["torso"]
	for pname: String in ["head", "arm_l", "arm_r", "leg_l", "leg_r"]:
		var j := PinJoint3D.new()
		holder.add_child(j)
		j.global_position = (parts[pname] as Node3D).global_position
		j.node_a = torso.get_path()
		j.node_b = (bodies[pname] as RigidBody3D).get_path()
	torso.apply_central_impulse(impulse * 2.0)
	var hit_body: RigidBody3D = bodies.get(hit_part, torso)
	hit_body.apply_impulse(impulse, Vector3(0, 0.1, 0))
	(bodies["gun"] as RigidBody3D).apply_central_impulse(impulse * 0.3 + Vector3(0, 1.0, 0))
	var timer := holder.get_tree().create_timer(7.0)
	timer.timeout.connect(holder.queue_free)
	return holder
