extends Node3D
## Shooting range: hinged pop-up targets in the lanes and strafing training bots
## in the open yard. Anything shootable carries meta "hit_target" pointing to an
## object with take_hit(damage, head_mult, pos, normal, shape) -> Dictionary.

var world: Node
var sfx: Node
var _rng := RandomNumberGenerator.new()


class PopTarget extends RefCounted:
	var pivot: Node3D
	var body: StaticBody3D
	var down_t: float = -1.0
	var angle: float = 0.0
	var sfx: Node

	func take_hit(damage: int, head_mult: float, _pos: Vector3, _normal: Vector3, shape: int) -> Dictionary:
		var head := shape == 1
		var dmg := int(round(damage * (head_mult if head else 1.0)))
		if down_t < 0.0:
			down_t = 0.0
			if sfx != null:
				sfx.play_at("target_down", pivot.global_position, -2.0)
		return {"damage": dmg, "headshot": head, "killed": true, "surface": "metal"}

	func update(delta: float) -> void:
		if down_t >= 0.0:
			down_t += delta
			if down_t > 2.6:
				down_t = -1.0
		var target_angle := -88.0 if (down_t >= 0.0 and down_t < 2.2) else 0.0
		var rate := 18.0 if target_angle < angle else 5.0
		angle = lerpf(angle, target_angle, 1.0 - exp(-rate * delta))
		pivot.rotation_degrees.x = angle
		body.process_mode = Node.PROCESS_MODE_INHERIT
		(body.get_child(0) as CollisionShape3D).disabled = angle < -45.0
		(body.get_child(1) as CollisionShape3D).disabled = angle < -45.0


class Bot extends CharacterBody3D:
	var health: int = 100
	var dead_t: float = -1.0
	var dir: float = 1.0
	var min_x: float = -6.0
	var max_x: float = 8.0
	var speed: float = 3.0
	var change_t: float = 1.5
	var rng := RandomNumberGenerator.new()
	var visual: Node3D
	var home: Vector3
	var sfx: Node
	var bar: Label3D

	func take_hit(damage: int, head_mult: float, _pos: Vector3, _normal: Vector3, shape: int) -> Dictionary:
		if dead_t >= 0.0:
			return {"damage": 0, "headshot": false, "killed": false, "surface": "flesh"}
		var head := shape == 1
		var dmg := int(round(damage * (head_mult if head else 1.0)))
		health -= dmg
		var killed := health <= 0
		if killed:
			dead_t = 0.0
			health = 0
		_update_bar()
		return {"damage": dmg, "headshot": head, "killed": killed, "surface": "flesh"}

	func _update_bar() -> void:
		if bar != null:
			var n := int(ceil(health / 10.0))
			bar.text = "■".repeat(n) + "□".repeat(10 - n)
			bar.modulate = Color(0.4, 1.0, 0.5) if health > 50 else (Color(1.0, 0.8, 0.2) if health > 25 else Color(1.0, 0.3, 0.25))

	func _physics_process(delta: float) -> void:
		if not is_on_floor():
			velocity.y -= 22.0 * delta
		if dead_t >= 0.0:
			dead_t += delta
			velocity.x = 0.0
			visual.rotation_degrees.x = lerpf(visual.rotation_degrees.x, -90.0, 1.0 - exp(-10.0 * delta))
			visual.position.y = lerpf(visual.position.y, -0.55, 1.0 - exp(-10.0 * delta))
			if dead_t > 3.0:
				dead_t = -1.0
				health = 100
				_update_bar()
				visual.rotation_degrees.x = 0.0
				visual.position.y = 0.0
				global_position = home
			move_and_slide()
			return
		change_t -= delta
		if change_t <= 0.0 or global_position.x < min_x or global_position.x > max_x:
			if global_position.x < min_x:
				dir = 1.0
			elif global_position.x > max_x:
				dir = -1.0
			else:
				dir = -dir if rng.randf() < 0.7 else dir
			change_t = rng.randf_range(0.6, 2.2)
			speed = rng.randf_range(2.0, 4.2)
		velocity.x = lerpf(velocity.x, dir * speed, 1.0 - exp(-8.0 * delta))
		visual.rotation_degrees.z = -velocity.x * 1.5
		move_and_slide()


var _targets: Array[PopTarget] = []


func _ready() -> void:
	_rng.randomize()
	for dist in [20.0, 27.0, 34.0]:
		for tx in [19.5, 22.0, 24.5]:
			_make_target(Vector3(tx, 0.0, dist))
	_make_bot(Vector3(0.0, 0.1, 32.0), -7.0, 9.0)
	_make_bot(Vector3(4.0, 0.1, 37.0), -7.0, 9.0)
	_make_bot(Vector3(-3.0, 0.1, 41.0), -7.0, 9.0)


func _process(delta: float) -> void:
	for t in _targets:
		t.update(delta)


func _mat(c: Color, metallic: float = 0.2, rough: float = 0.6) -> ShaderMaterial:
	return world.make_weapon_material(2, {
		"base_color": c, "base_color_b": c.darkened(0.1), "metallic_base": metallic,
		"roughness_base": rough, "edge_wear": 0.5, "wear_color": Color(0.35, 0.33, 0.3),
		"wear_metallic": 0.8, "rust_amount": 0.08, "local_scale": 3.0, "edge_width": 0.015,
	})


func _mesh_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	mi.set_instance_shader_parameter("box_size", size)


func _make_target(base: Vector3) -> void:
	var stand: Material = world.mats["steel_dark"]
	_mesh_box(self, base + Vector3(0, 0.06, 0), Vector3(0.7, 0.12, 0.4), stand)
	var pivot := Node3D.new()
	pivot.position = base + Vector3(0, 0.12, 0)
	add_child(pivot)
	var body := StaticBody3D.new()
	pivot.add_child(body)
	var torso_col := CollisionShape3D.new()
	var ts := BoxShape3D.new()
	ts.size = Vector3(0.5, 1.05, 0.04)
	torso_col.shape = ts
	torso_col.position = Vector3(0, 0.55, 0)
	body.add_child(torso_col)
	var head_col := CollisionShape3D.new()
	var hs := BoxShape3D.new()
	hs.size = Vector3(0.24, 0.26, 0.04)
	head_col.shape = hs
	head_col.position = Vector3(0, 1.22, 0)
	body.add_child(head_col)
	var plate := _mat(Color(0.82, 0.8, 0.76), 0.4, 0.5)
	var ring := _mat(Color(0.7, 0.12, 0.08), 0.3, 0.5)
	_mesh_box(pivot, Vector3(0, 0.55, 0), Vector3(0.5, 1.05, 0.03), plate)
	_mesh_box(pivot, Vector3(0, 1.22, 0), Vector3(0.24, 0.26, 0.03), plate)
	_mesh_box(pivot, Vector3(0, 0.72, -0.017), Vector3(0.22, 0.22, 0.005), ring)
	_mesh_box(pivot, Vector3(0, 1.22, -0.017), Vector3(0.1, 0.1, 0.005), ring)
	var t := PopTarget.new()
	t.pivot = pivot
	t.body = body
	t.sfx = sfx
	body.set_meta("hit_target", t)
	_targets.append(t)


func _make_bot(pos: Vector3, min_x: float, max_x: float) -> void:
	var bot := Bot.new()
	bot.position = pos
	bot.home = pos
	bot.min_x = min_x
	bot.max_x = max_x
	bot.sfx = sfx
	bot.rng.seed = _rng.randi()
	# shape 0 = body, shape 1 = head (for headshots)
	var body_col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.5
	body_col.shape = cap
	body_col.position = Vector3(0, 0.75, 0)
	bot.add_child(body_col)
	var head_col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.14
	head_col.shape = sph
	head_col.position = Vector3(0, 1.62, 0)
	bot.add_child(head_col)
	bot.set_meta("hit_target", bot)
	var visual := Node3D.new()
	bot.add_child(visual)
	bot.visual = visual
	var shell := _mat(Color(0.78, 0.77, 0.74), 0.1, 0.55)
	var vest := _mat(Color(0.85, 0.4, 0.08), 0.0, 0.8)
	var dark := _mat(Color(0.12, 0.12, 0.13), 0.5, 0.5)
	_mesh_box(visual, Vector3(0, 1.15, 0), Vector3(0.46, 0.55, 0.26), vest)
	_mesh_box(visual, Vector3(0, 0.82, 0), Vector3(0.38, 0.2, 0.22), dark)
	_mesh_box(visual, Vector3(-0.11, 0.38, 0), Vector3(0.15, 0.72, 0.17), shell)
	_mesh_box(visual, Vector3(0.11, 0.38, 0), Vector3(0.15, 0.72, 0.17), shell)
	_mesh_box(visual, Vector3(-0.3, 1.08, 0), Vector3(0.11, 0.55, 0.12), shell)
	_mesh_box(visual, Vector3(0.3, 1.08, 0), Vector3(0.11, 0.55, 0.12), shell)
	_mesh_box(visual, Vector3(0, 1.62, 0), Vector3(0.24, 0.26, 0.25), shell)
	_mesh_box(visual, Vector3(0, 1.64, -0.125), Vector3(0.2, 0.06, 0.01), dark)
	var bar := Label3D.new()
	bar.position = Vector3(0, 2.0, 0)
	bar.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bar.font_size = 28
	bar.pixel_size = 0.004
	bar.outline_size = 6
	visual.add_child(bar)
	bot.bar = bar
	add_child(bot)
	bot._update_bar()
