extends RefCounted
## Turns a CC0 Flat Guns .glb into a first-person viewmodel the weapon system can
## animate. Hand placement follows real technique:
##   rifles/SMGs/DMR/sniper: firing hand on the pistol grip, support hand reaching
##     well forward on the handguard (palm under, thumb along the barrel)
##   pump shotgun: support hand on the pump (it rides the pump when cycling)
##   pistol: thumbs-forward two-hand grip, support hand wrapped around the
##     firing hand just under its thumb
## The model's own bones (Magazine, Bolt / Charging Handle, Slide, Pump) are
## driven by proxy nodes, so reloads move the real magazine and bolt.

const PortWorld := preload("res://game/port_world.gd")
const EvoKit := preload("res://game/evo/evo_kit.gd")

## Where every gun's trigger is placed in weapon-root space (keeps poses consistent).
const TRIGGER_AT := Vector3(0, -0.065, 0.035)

var models  # WeaponModels (hands, materials, red dot)


func _init(p_models) -> void:
	models = p_models


static func bone_pos(sk: Skeleton3D, to_root: Transform3D, name: String, fallback: Vector3) -> Vector3:
	var i := sk.find_bone(name)
	if i < 0:
		return fallback
	return to_root * sk.get_bone_global_rest(i).origin


func build(id: String, def: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.name = id
	var body: Node3D = models.part(root, "body", Vector3.ZERO)
	var glb: Node3D = load("res://assets/guns/%s.glb" % def["model"]).instantiate()
	body.add_child(glb)
	var sk: Skeleton3D = glb.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = glb.find_children("*", "MeshInstance3D", true, false)[0]
	var to_glb := _local_to(glb, sk)
	var aabb: AABB = (_local_to(glb, mi)) * mi.get_aabb()

	var trig := bone_pos(sk, to_glb, "Trigger", Vector3(0, -0.02, 0.05))
	var offset := TRIGGER_AT - trig
	# Bullpups (magazine on top, action behind the grip) sit a little lower and
	# further forward so the long receiver doesn't fill the screen.
	var mag_top: bool = def.get("mag_top", false)
	var shift := Vector3(0, -0.035, -0.06) if mag_top else Vector3.ZERO
	offset += shift
	glb.position = offset
	var p := func(name: String, fb: Vector3) -> Vector3:
		return bone_pos(sk, to_glb, name, fb - offset) + offset
	var trigger: Vector3 = TRIGGER_AT + shift
	var muzzle: Vector3 = p.call("Attach_Muzzle", Vector3(0, offset.y + aabb.end.y - 0.04, offset.z + aabb.position.z + 0.01))
	if sk.find_bone("Attach_Muzzle") < 0:
		muzzle = Vector3(0, trigger.y + 0.05, aabb.position.z + offset.z + 0.01)
	var rail: Vector3 = p.call("Attach_Scope", trigger + Vector3(0, 0.07, -0.04))
	var mag: Vector3 = p.call("Magazine", trigger + Vector3(0, 0.02, -0.06))
	var cls: String = def["class"]

	_apply_materials(mi)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# --- Hands -------------------------------------------------------------
	var rh_pos := trigger + Vector3(0, -0.05, 0.05)
	var rh_rot := Vector3(-18, 0, 0)
	var lh_pos: Vector3
	var lh_rot := Vector3(0, 0, -75)
	match cls:
		"pistol":
			rh_pos = trigger + Vector3(0, -0.05, 0.035)
			rh_rot = Vector3(-14, 0, 0)
			# Thumbs-forward: support hand wraps the firing hand, just under its thumb.
			lh_pos = rh_pos + Vector3(-0.032, -0.008, -0.012)
			lh_rot = Vector3(-14, 25, -10)
		"shotgun":
			if def["action"] == "pump":
				rh_pos = trigger + Vector3(0, -0.035, 0.07)
				rh_rot = Vector3(-30, 0, 0)
				lh_pos = (p.call("Pump", trigger + Vector3(0, 0.0, -0.26)) as Vector3) + Vector3(0, -0.035, 0)
			else:
				lh_pos = Vector3(0, muzzle.y - 0.04, lerpf(trigger.z, muzzle.z, 0.55))
		"smg":
			lh_pos = Vector3(0, muzzle.y - 0.04, lerpf(trigger.z, muzzle.z, 0.62))
			if def.get("mag_top", false):
				# Bullpup PDW: support hand on the front of the thumb-hole loop.
				lh_pos = trigger + Vector3(-0.004, -0.028, -0.082)
				lh_rot = Vector3(-10, 0, -80)
		_:
			# Support hand well forward on the handguard (more control).
			lh_pos = Vector3(-0.004, muzzle.y - 0.038, lerpf(trigger.z, muzzle.z, 0.6))
	var rh: Node3D = models.hand(root, "rh", rh_pos, rh_rot, 1.0)
	var lh: Node3D = models.hand(root, "lh", lh_pos, lh_rot, -1.0)
	PortWorld.merge_boxes(rh)
	PortWorld.merge_boxes(lh)

	# --- Optics ------------------------------------------------------------
	var sight := Vector3(0, rail.y + 0.01, rail.z)
	var optic: String = def["optic"]
	if optic == "red_dot":
		# Raised on a riser when the gun's own iron sights would block the lens.
		var lift := EvoKit.sight_lift(glb)
		var y := rail.y + 0.029 + lift
		var base_optic := Node3D.new()
		base_optic.name = "BaseOptic"
		body.add_child(base_optic)
		if lift > 0.002:
			models.box(base_optic, Vector3(0, rail.y + 0.005 + lift * 0.5, rail.z - 0.01), Vector3(0.022, lift + 0.01, 0.04), "metal")
		models._red_dot(base_optic, y, rail.z - 0.01, 0.05)
		PortWorld.merge_boxes(base_optic)
		sight = Vector3(0, y, rail.z - 0.03)
	elif optic == "scope":
		sight = _scope(body, rail)
	elif cls == "pistol":
		sight = Vector3(0, rail.y + 0.008, rail.z)
	PortWorld.merge_boxes(body)

	# --- Animated part proxies linked to the model's bones -------------------
	var mag_proxy: Node3D = models.part(root, "mag", mag)
	var drop: MeshInstance3D
	if mag_top:
		drop = models.box(mag_proxy, Vector3(0, 0.0, 0.0), Vector3(0.048, 0.03, 0.36), "polymer")
	else:
		drop = models.box(mag_proxy, Vector3(0, -0.07, 0), Vector3(0.028, 0.13, 0.06), "polymer")
	drop.name = "DropMesh"
	drop.visible = false
	var bolt_bones: Array[String] = []
	for b in ["Bolt", "Charging Handle", "Slide", "Pump"]:
		if sk.find_bone(b) >= 0:
			bolt_bones.append(b)
	var bolt_pos: Vector3 = p.call("Charging Handle", p.call("Bolt", p.call("Slide", trigger + Vector3(0, 0.05, 0.05))))
	if def["action"] == "pump":
		bolt_pos = p.call("Pump", trigger + Vector3(0, 0, -0.26))
	var bolt_proxy: Node3D = models.part(root, "bolt", bolt_pos)
	var links: Array = []
	_link(links, sk, to_glb, offset, "Magazine", mag_proxy, mag)
	for b in bolt_bones:
		var bp: Vector3 = p.call(b, bolt_pos)
		_link(links, sk, to_glb, offset, b, bolt_proxy, bp)

	models.marker(root, "muzzle", muzzle + Vector3(0, 0, -0.02))
	models.marker(root, "eject", (p.call("Bolt", trigger + Vector3(0, 0.05, -0.02)) as Vector3) + Vector3(0.03, 0.0, 0))

	# --- Reload choreography profile -----------------------------------------
	var mag_bottom := mag + Vector3(0, -0.1 if cls != "pistol" else -0.07, 0.01)
	if mag_top:
		mag_bottom = mag + Vector3(-0.01, 0.025, 0.15)   # grab the rear of the top magazine
	var pull := Vector3(0, 0, 0.06)
	if cls == "pistol":
		pull = Vector3(0, 0, 0.035)
	elif def["action"] == "pump":
		pull = Vector3(0, 0, 0.09)
	var profile := {
		"lh_to_mag": mag_bottom - lh_pos,
		"lh_to_bolt": bolt_pos + Vector3(0.0, 0.01, 0.0) - lh_pos,
		"bolt_pull": pull,
		"tac_time": def["tac_time"], "empty_time": def["empty_time"],
		"flourish": "spin" if cls == "pistol" else "rack",
		"pistol": cls == "pistol",
		"mag_top": mag_top,
		"shells": def["action"] == "pump",
		"rh_to_bolt": bolt_pos + Vector3(0.035, 0.005, 0.02) - rh_pos,
	}
	# ADS: sight point centred on the eye at a natural distance.
	var eye_dist := 0.22   # red dot: close enough that the lens frames the target
	if optic == "scope":
		eye_dist = 0.1
	elif cls == "pistol":
		eye_dist = 0.3
	elif optic == "irons":
		eye_dist = 0.2
	var ads_pos := Vector3(-sight.x, -sight.y, -eye_dist - sight.z)

	var markers := {}
	for mk in root.find_children("*", "Marker3D", true, false):
		markers[mk.name] = mk
	return {
		"root": root, "markers": markers, "skeleton": sk, "links": links,
		"parts": {"body": body, "mag": mag_proxy, "bolt": bolt_proxy, "rh": rh, "lh": lh},
		"profile": profile, "ads_pos": ads_pos, "sight": sight, "gun_mesh": mi,
	}


func _local_to(ancestor: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != ancestor:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _link(links: Array, sk: Skeleton3D, to_glb: Transform3D, offset: Vector3, bone: String, proxy: Node3D, proxy_rest_pos: Vector3) -> void:
	var i := sk.find_bone(bone)
	if i < 0:
		return
	var rest_global := sk.get_bone_global_rest(i)
	# skeleton space -> weapon root space (glb is offset by `offset` inside body at the root origin)
	var skel_to_root := Transform3D(Basis.IDENTITY, offset) * to_glb
	links.append({"proxy": proxy, "bone": i, "rest_global": rest_global, "skel_to_root": skel_to_root,
		"root_to_skel": skel_to_root.affine_inverse(), "proxy_rest": Transform3D(Basis.IDENTITY, proxy_rest_pos)})


## Called every frame after the proxies have been posed.
static func apply_links(model: Dictionary) -> void:
	var sk: Skeleton3D = model["skeleton"]
	for l: Dictionary in model["links"]:
		var proxy: Node3D = l["proxy"]
		var rest: Transform3D = l["proxy_rest"]
		# Proxy offset relative to its rest, expressed in weapon root space.
		var delta := proxy.transform * rest.affine_inverse()
		var bone_root: Transform3D = (l["skel_to_root"] as Transform3D) * (l["rest_global"] as Transform3D)
		var moved := delta * bone_root
		if not proxy.visible:
			moved = Transform3D(moved.basis.scaled(Vector3(0.001, 0.001, 0.001)), moved.origin)
		sk.set_bone_global_pose(int(l["bone"]), (l["root_to_skel"] as Transform3D) * moved)


func _apply_materials(mi: MeshInstance3D) -> void:
	# Swap the flat colours for the game's weapon materials (worn metal, polymer,
	# furniture) so camos and lighting match the rest of the game.
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		if src is BaseMaterial3D and (src as BaseMaterial3D).albedo_texture != null:
			continue   # textured models (sci-fi guns) keep their own look
		var key := "polymer"
		if src is BaseMaterial3D:
			var c: Color = (src as BaseMaterial3D).albedo_color
			if c.s > 0.18 and c.v > 0.2:
				key = "tan"
			elif c.v < 0.12:
				key = "metal"
			elif c.v > 0.45:
				key = "steel"
		mi.set_surface_override_material(s, models.m[key])


func _scope(body: Node3D, rail: Vector3) -> Vector3:
	var y := rail.y + 0.045
	var z := rail.z - 0.02
	models.box(body, Vector3(0, rail.y + 0.012, z + 0.03), Vector3(0.02, 0.02, 0.025), "metal")
	models.box(body, Vector3(0, rail.y + 0.012, z - 0.07), Vector3(0.02, 0.02, 0.025), "metal")
	var tube: MeshInstance3D = models.cyl(body, Vector3(0, y, z - 0.02), 0.017, 0.2, "metal")
	tube.name = "ScopeTube"
	models.cyl(body, Vector3(0, y, z - 0.14), 0.024, 0.06, "metal")
	models.cyl(body, Vector3(0, y, z + 0.1), 0.021, 0.05, "metal")
	models.cyl(body, Vector3(0, y + 0.024, z - 0.02), 0.009, 0.02, "metal", Vector3.ZERO)
	return Vector3(0, y, z + 0.125)
