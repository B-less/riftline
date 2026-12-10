extends Node3D
const Prof := preload("res://game/util/prof.gd")
## Animated soldier built on the CC0 Quaternius "Universal Animation Library"
## mannequin (65-bone humanoid, 45 animations). Used for bots and LAN players.
##
## Animation tree:
##   locomotion blend space (idle / walk / jog / sprint) -> crouch blend
##   -> upper-body aim layer (filtered to spine, arms, head)
##   -> shoot / reload one-shots (upper body) -> hit one-shot -> emote one-shot (full body)
## Death switches to a physics ragdoll built from PhysicalBone3D nodes.

const MODEL := preload("res://assets/characters/UAL1_Standard.fbx")
const CAMO_SHADER := preload("res://game/actors/camo.gdshader")
const P := "Armature|"

const LOOPING := ["Idle", "Walk", "Jog_Fwd", "Sprint", "Crouch_Idle", "Crouch_Fwd", "Pistol_Idle",
	"Pistol_Aim_Neutral", "Dance", "Idle_Talking", "Sitting_Idle", "Swim_Idle", "Spell_Simple_Idle", "Sword_Idle"]

## Emote name -> animation (all from the CC0 library).
const EMOTES := {
	"Dance": "Dance", "Taunt": "Punch_Cross", "Shadow Box": "Punch_Jab", "Chill": "Sitting_Idle",
	"Chat": "Idle_Talking", "Roll": "Roll", "Power Up": "Spell_Simple_Shoot", "Salute": "Interact",
	"Push-Up": "Push", "Fix It": "Fixing_Kneeling",
}

## Outfit skins: [uniform base, uniform pattern A, pattern B, gear, skin, pattern scale]
const OUTFITS := {
	"Woodland": [Color(0.30, 0.33, 0.22), Color(0.18, 0.22, 0.12), Color(0.38, 0.30, 0.18), Color(0.12, 0.13, 0.10), Color(0.55, 0.40, 0.30), 3.0],
	"Desert": [Color(0.66, 0.56, 0.40), Color(0.52, 0.42, 0.28), Color(0.76, 0.68, 0.52), Color(0.36, 0.30, 0.22), Color(0.45, 0.32, 0.24), 2.5],
	"Urban": [Color(0.42, 0.43, 0.45), Color(0.22, 0.23, 0.25), Color(0.62, 0.63, 0.64), Color(0.10, 0.10, 0.11), Color(0.60, 0.45, 0.35), 3.5],
	"Night Ops": [Color(0.10, 0.11, 0.13), Color(0.05, 0.05, 0.06), Color(0.16, 0.17, 0.20), Color(0.04, 0.04, 0.05), Color(0.35, 0.25, 0.20), 3.0],
	"Arctic": [Color(0.86, 0.88, 0.90), Color(0.66, 0.70, 0.74), Color(0.95, 0.96, 0.97), Color(0.30, 0.32, 0.35), Color(0.62, 0.48, 0.38), 2.0],
	"Crimson": [Color(0.45, 0.08, 0.07), Color(0.25, 0.04, 0.04), Color(0.62, 0.14, 0.10), Color(0.08, 0.07, 0.07), Color(0.50, 0.36, 0.28), 3.0],
	"Tiger": [Color(0.80, 0.50, 0.12), Color(0.08, 0.06, 0.05), Color(0.90, 0.62, 0.20), Color(0.10, 0.09, 0.08), Color(0.55, 0.40, 0.30), 6.0],
	"Gold Elite": [Color(0.85, 0.66, 0.22), Color(0.60, 0.44, 0.12), Color(1.00, 0.82, 0.40), Color(0.15, 0.12, 0.08), Color(0.55, 0.40, 0.30), 2.0],
}

var model: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer
var tree: AnimationTree
var muzzle: Marker3D
var gun_root: Node3D
var gun_mesh: MeshInstance3D   # the gun's mesh (Evo skins go on top of it)
var outfit: String = "Woodland"
var ragdolled: bool = false

var _blend: AnimationNodeBlendTree
var _emote_anim: AnimationNodeAnimation
var _sim: PhysicalBoneSimulator3D
var _world: Node
var _gear: Array[Node3D] = []

static var _loops_set: bool = false


var gun_id: String = "ar"


func setup(world: Node, outfit_name: String, team_color: Color, p_gun: String = "ar") -> void:
	gun_id = p_gun
	_world = world
	outfit = outfit_name if OUTFITS.has(outfit_name) else "Woodland"
	model = MODEL.instantiate()
	model.rotation_degrees.y = 0.0  # the library model already faces -Z
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	_ensure_loops()
	_apply_outfit(team_color)
	_build_gear(team_color)
	_build_gun()
	_build_tree()


func _ensure_loops() -> void:
	if _loops_set:
		return
	_loops_set = true
	for a in LOOPING:
		if anim.has_animation(P + a):
			anim.get_animation(P + a).loop_mode = Animation.LOOP_LINEAR


# ------------------------------------------------------------------------------
# Look
# ------------------------------------------------------------------------------

func _apply_outfit(team_color: Color) -> void:
	var o: Array = OUTFITS[outfit]
	var uniform := ShaderMaterial.new()
	uniform.shader = CAMO_SHADER
	uniform.set_shader_parameter("base", o[0])
	uniform.set_shader_parameter("col_a", o[1])
	uniform.set_shader_parameter("col_b", o[2])
	uniform.set_shader_parameter("skin", o[4])
	uniform.set_shader_parameter("pattern_scale", float(o[5]))
	uniform.set_shader_parameter("team", team_color)
	var gear := StandardMaterial3D.new()
	gear.albedo_color = o[3]
	gear.roughness = 0.6
	gear.metallic = 0.2
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.set_surface_override_material(0, uniform)
		if m.mesh.get_surface_count() > 1:
			m.set_surface_override_material(1, gear)


func _gear_mat(c: Color, metallic: float = 0.1, rough: float = 0.7) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.metallic = metallic
	mat.roughness = rough
	return mat


func _attach(bone: String) -> BoneAttachment3D:
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	skeleton.add_child(ba)
	return ba


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3, mat: Material, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	mi.material_override = mat
	parent.add_child(mi)
	_gear.append(mi)
	return mi


func _build_gear(team_color: Color) -> void:
	var o: Array = OUTFITS[outfit]
	var gear := _gear_mat(o[3], 0.25, 0.55)
	var vest := _gear_mat((o[3] as Color).lerp(o[0], 0.35), 0.05, 0.8)
	var team := _gear_mat(team_color, 0.0, 0.5)
	team.emission_enabled = true
	team.emission = team_color
	team.emission_energy_multiplier = 0.4
	# Helmet (bone-local axes: Y runs up the bone)
	var head := _attach("Head")
	var helmet := SphereMesh.new()
	helmet.radius = 0.135
	helmet.height = 0.2
	helmet.is_hemisphere = true
	helmet.radial_segments = 16
	helmet.rings = 6
	_mesh(head, helmet, Vector3(0, 0.1, 0.005), Vector3.ZERO, gear, Vector3(1.0, 1.0, 1.12))
	var rim := CylinderMesh.new()
	rim.top_radius = 0.142
	rim.bottom_radius = 0.142
	rim.height = 0.018
	rim.radial_segments = 16
	_mesh(head, rim, Vector3(0, 0.1, 0.005), Vector3.ZERO, gear, Vector3(1.0, 1.0, 1.12))
	var goggles := BoxMesh.new()
	goggles.size = Vector3(0.17, 0.045, 0.04)
	_mesh(head, goggles, Vector3(0, 0.12, 0.105), Vector3(-10, 0, 0), _gear_mat(Color(0.05, 0.06, 0.07), 0.6, 0.15))
	var band := BoxMesh.new()
	band.size = Vector3(0.05, 0.025, 0.02)
	_mesh(head, band, Vector3(0.11, 0.13, 0.0), Vector3.ZERO, team)
	# Plate carrier vest on the upper spine
	var chest := _attach("spine_03")
	var plate := BoxMesh.new()
	plate.size = Vector3(0.34, 0.34, 0.08)
	_mesh(chest, plate, Vector3(0, 0.04, 0.12), Vector3.ZERO, vest)
	_mesh(chest, plate, Vector3(0, 0.04, -0.13), Vector3.ZERO, vest, Vector3(1.0, 1.0, 0.8))
	var pouch := BoxMesh.new()
	pouch.size = Vector3(0.07, 0.09, 0.05)
	for x in [-0.1, 0.0, 0.1]:
		_mesh(chest, pouch, Vector3(x, -0.06, 0.18), Vector3.ZERO, gear)
	var patch := BoxMesh.new()
	patch.size = Vector3(0.08, 0.05, 0.01)
	_mesh(chest, patch, Vector3(0.08, 0.15, 0.165), Vector3.ZERO, team)
	# Backpack
	var pack := BoxMesh.new()
	pack.size = Vector3(0.28, 0.32, 0.14)
	_mesh(chest, pack, Vector3(0, 0.0, -0.24), Vector3.ZERO, vest)
	# Belt + holster
	var pelvis := _attach("pelvis")
	var belt := CylinderMesh.new()
	belt.top_radius = 0.17
	belt.bottom_radius = 0.17
	belt.height = 0.06
	belt.radial_segments = 14
	_mesh(pelvis, belt, Vector3(0, 0.08, 0), Vector3.ZERO, gear, Vector3(1.0, 1.0, 0.75))
	var holster := BoxMesh.new()
	holster.size = Vector3(0.05, 0.16, 0.09)
	_mesh(pelvis, holster, Vector3(0.18, -0.02, 0), Vector3.ZERO, gear)
	# Knee pads and boots
	for side in ["l", "r"]:
		var calf := _attach("calf_" + side)
		var pad := BoxMesh.new()
		pad.size = Vector3(0.1, 0.1, 0.06)
		_mesh(calf, pad, Vector3(0, 0.02, 0.06), Vector3.ZERO, gear)
		var hand := _attach("hand_" + side)
		var glove := BoxMesh.new()
		glove.size = Vector3(0.09, 0.1, 0.05)
		_mesh(hand, glove, Vector3(0, 0.05, 0), Vector3.ZERO, _gear_mat(Color(0.1, 0.1, 0.09), 0.0, 0.9))
	_skin_gear()


## Bakes all the gear (helmet, vest, pouches, pack, belt, pads, gloves) into ONE
## mesh skinned to the character's skeleton, coloured per vertex. Before this
## every soldier cost ~10 extra draw calls and 7 bone attachments updated on
## the CPU each frame; on weak tablets draw calls are the main CPU cost.
func _skin_gear() -> void:
	var st := SurfaceTool.new()
	st.set_skin_weight_count(SurfaceTool.SKIN_4_WEIGHTS)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var done: Array[Node] = []
	var bones := PackedInt32Array([0, 0, 0, 0])
	var weights := PackedFloat32Array([1.0, 0.0, 0.0, 0.0])
	for ba in skeleton.get_children():
		if not (ba is BoneAttachment3D):
			continue
		var bi := skeleton.find_bone((ba as BoneAttachment3D).bone_name)
		if bi < 0:
			continue
		var rest := skeleton.get_bone_global_rest(bi)
		bones[0] = bi
		for c in ba.get_children():
			if not (c is MeshInstance3D):
				continue
			var mi := c as MeshInstance3D
			var col := Color(1, 1, 1)
			var mat := mi.material_override as StandardMaterial3D
			if mat != null:
				col = mat.albedo_color
				if mat.emission_enabled:
					col = mat.emission.lightened(0.15)
			var xf := rest * mi.transform
			var arr := mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx = arr[Mesh.ARRAY_INDEX]
			var order: PackedInt32Array = idx if idx != null and (idx as PackedInt32Array).size() > 0 else PackedInt32Array(range(verts.size()))
			for i in order:
				st.set_color(col)
				st.set_normal((xf.basis * norms[i]).normalized())
				st.set_bones(bones)
				st.set_weights(weights)
				st.add_vertex(xf * verts[i])
		done.append(ba)
	if done.is_empty():
		return
	var gm := StandardMaterial3D.new()
	gm.vertex_color_use_as_albedo = true
	gm.vertex_color_is_srgb = true
	gm.roughness = 0.65
	gm.metallic = 0.15
	var mi := MeshInstance3D.new()
	mi.name = "Gear"
	mi.mesh = st.commit()
	mi.material_override = gm
	skeleton.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = skeleton.create_skin_from_rest_transforms()
	for ba in done:
		skeleton.remove_child(ba)
		ba.queue_free()
	_gear.clear()
	_gear.append(mi)


## Merges a node's MeshInstance3D children into one mesh per material.
static func _merge_children(node: Node3D) -> void:
	var groups := {}
	for c in node.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var mat := mi.material_override
			if not groups.has(mat):
				groups[mat] = []
			(groups[mat] as Array).append(mi)
	for mat: Material in groups.keys():
		var list: Array = groups[mat]
		if list.size() < 2:
			continue
		var st := SurfaceTool.new()
		for mi: MeshInstance3D in list:
			st.append_from(mi.mesh, 0, mi.transform)
			node.remove_child(mi)
			mi.queue_free()
		var merged := MeshInstance3D.new()
		merged.mesh = st.commit()
		merged.material_override = mat
		node.add_child(merged)


var aim_pitch: float = 0.0
var _gun_glb: Node3D
var _butt := Vector3.ZERO          # stock butt in gun space (goes into the shoulder pocket)
var _ik_r: SkeletonIK3D
var _ik_l: SkeletonIK3D
var _shoulder_r: int = -1

const Catalog := preload("res://game/weapons/gun_catalog.gd")


func _gun_bone(sk: Skeleton3D, to_root: Transform3D, n: String, fb: Vector3) -> Vector3:
	var i := sk.find_bone(n)
	return fb if i < 0 else to_root * sk.get_bone_global_rest(i).origin


func _build_gun() -> void:
	_shoulder_r = skeleton.find_bone("upperarm_r")
	gun_root = Node3D.new()
	gun_root.name = "Gun"
	add_child(gun_root)
	if gun_id == "knife":
		_build_knife()
		return
	var model_name: String = (Catalog.GUNS.get(gun_id, Catalog.GUNS["ar"]) as Dictionary)["model"]
	_gun_glb = load("res://assets/guns/%s.glb" % model_name).instantiate()
	gun_root.add_child(_gun_glb)
	var gsk: Skeleton3D = _gun_glb.find_children("*", "Skeleton3D", true, false)[0]
	var gmi: MeshInstance3D = _gun_glb.find_children("*", "MeshInstance3D", true, false)[0]
	var to_root := Transform3D.IDENTITY
	var n: Node = gsk
	while n != _gun_glb:
		to_root = (n as Node3D).transform * to_root
		n = n.get_parent()
	var mt := Transform3D.IDENTITY
	n = gmi
	while n != _gun_glb:
		mt = (n as Node3D).transform * mt
		n = n.get_parent()
	var aabb := mt * gmi.get_aabb()
	gun_mesh = gmi
	gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var trig := _gun_bone(gsk, to_root, "Trigger", Vector3(0, -0.02, 0.06))
	var muzzle_p := _gun_bone(gsk, to_root, "Attach_Muzzle", Vector3(0, trig.y + 0.04, aabb.position.z))
	if gsk.find_bone("Attach_Muzzle") < 0:
		muzzle_p = Vector3(0, trig.y + 0.04, aabb.position.z)
	# Stock butt: rear end of the model, at about the height of the bore.
	_butt = Vector3(0, lerpf(trig.y, muzzle_p.y, 0.6), aabb.end.z - 0.01)
	muzzle = Marker3D.new()
	muzzle.position = muzzle_p + Vector3(0, 0, -0.02)
	gun_root.add_child(muzzle)
	# IK targets: firing hand on the pistol grip, support hand well forward on the handguard.
	var grip := Marker3D.new()
	grip.name = "GripTarget"
	grip.position = trig + Vector3(0.0, -0.05, 0.05)
	gun_root.add_child(grip)
	var guard := Marker3D.new()
	guard.name = "GuardTarget"
	var pump_i := gsk.find_bone("Pump")
	if pump_i >= 0:
		guard.position = (to_root * gsk.get_bone_global_rest(pump_i).origin) + Vector3(0, -0.035, 0)
	else:
		guard.position = Vector3(0, muzzle_p.y - 0.04, lerpf(trig.z, muzzle_p.z, 0.6))
	gun_root.add_child(guard)
	_ik_r = _make_ik("upperarm_r", "hand_r", grip, Vector3(-0.45, 0.1, 0.95))
	_ik_l = _make_ik("upperarm_l", "hand_l", guard, Vector3(0.45, 0.3, 0.9))


## Knife in the right hand: handle in the fist, blade forward, arms relaxed
## (no rifle IK). `gun_root` and `muzzle` still exist so other code keeps working.
var _knife_node: Node3D
const KNIFE_GRIP_POS := Vector3(0.0, 0.075, 0.035)
const KNIFE_GRIP_ROT := Vector3(180.0, 0.0, 90.0)


func _build_knife() -> void:
	gun_mesh = null
	_butt = Vector3.ZERO
	_ik_r = null
	_ik_l = null
	muzzle = Marker3D.new()
	gun_root.add_child(muzzle)
	var hand := _attach("hand_r")
	hand.name = "KnifeHand"
	_knife_node = Node3D.new()
	_knife_node.name = "Knife"
	_knife_node.position = KNIFE_GRIP_POS
	_knife_node.rotation_degrees = KNIFE_GRIP_ROT
	hand.add_child(_knife_node)
	var handle_m := _gear_mat(Color(0.08, 0.08, 0.08), 0.0, 0.85)
	var steel := _gear_mat(Color(0.75, 0.77, 0.8), 1.0, 0.25)
	# Handle runs along local Z through the fist, the blade sticks out along -Z.
	var handle := BoxMesh.new()
	handle.size = Vector3(0.026, 0.032, 0.115)
	_mesh(_knife_node, handle, Vector3(0, 0, 0.0), Vector3.ZERO, handle_m)
	var guard := BoxMesh.new()
	guard.size = Vector3(0.05, 0.012, 0.012)
	_mesh(_knife_node, guard, Vector3(0, 0, -0.062), Vector3.ZERO, steel)
	var blade := PrismMesh.new()
	blade.size = Vector3(0.034, 0.17, 0.006)
	_mesh(_knife_node, blade, Vector3(0, 0, -0.152), Vector3(-90, 0, 0), steel)
	for mi in _knife_node.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func is_knife() -> bool:
	return gun_id == "knife"


## Swap the gun in the soldier's hands (picked up a different weapon).
func set_gun(id: String) -> void:
	if id == "":
		id = "pistol"
	if id == gun_id or gun_root == null:
		return
	gun_id = id
	if _knife_node != null and is_instance_valid(_knife_node):
		_knife_node.get_parent().queue_free()
		_knife_node = null
	var was_visible := gun_root.visible
	for ik in [_ik_r, _ik_l]:
		if ik != null:
			(ik as Node).queue_free()
	gun_root.queue_free()
	_build_gun()
	gun_root.visible = was_visible
	if ragdolled or not was_visible:
		_set_ik(false)


func _make_ik(root_bone: String, tip_bone: String, target: Node3D, magnet: Vector3) -> SkeletonIK3D:
	var ik := SkeletonIK3D.new()
	ik.root_bone = root_bone
	ik.tip_bone = tip_bone
	ik.override_tip_basis = false
	ik.use_magnet = true
	ik.magnet = magnet
	ik.max_iterations = 8
	skeleton.add_child(ik)
	ik.target_node = ik.get_path_to(target)
	ik.start()
	return ik


## Rifle shouldered: butt in the right shoulder pocket, barrel along the aim line.
var _paused := false


func _process(delta: float) -> void:
	# Hidden soldiers (your own body outside emotes, the kill cam stand-in,
	# far-away bots) skip animation and hand IK entirely: on 4-core A53
	# tablets these were costing several ms a frame for nothing on screen.
	if not is_visible_in_tree():
		if not _paused:
			_paused = true
			_set_ik(false)
		return
	if _paused:
		_paused = false
		if lod == 0 and not ragdolled and gun_root != null and gun_root.visible and _knife_node == null:
			_set_ik(true)
	var _pt := Time.get_ticks_usec()
	_tick_anim(delta)
	Prof.add("anim", Time.get_ticks_usec() - _pt)
	if _knife_node != null:
		_knife_node.visible = gun_root != null and gun_root.visible
		return
	if gun_root == null or ragdolled or not gun_root.visible:
		return
	var sk := skeleton.global_transform
	var shoulder := sk * skeleton.get_bone_global_pose(_shoulder_r).origin
	var fwd := (-global_basis.z).rotated(global_basis.x, deg_to_rad(aim_pitch))
	var right := global_basis.x
	# The pocket sits just inside the shoulder joint, slightly forward and down.
	var pocket := shoulder - right * 0.05 + fwd * 0.04 - Vector3.UP * 0.03
	var b := Basis.looking_at(fwd, Vector3.UP)
	gun_root.global_transform = Transform3D(b, pocket - b * _butt)


# ------------------------------------------------------------------------------
# Animation tree
# ------------------------------------------------------------------------------

## 4.7 wants named blend points; 4.5 has no name argument.
func _add_point(space: AnimationNodeBlendSpace1D, clip_name: String, pos: float) -> void:
	if Engine.get_version_info()["minor"] >= 7:
		space.call("add_blend_point", _clip(clip_name), pos, -1, StringName(clip_name))
	else:
		space.add_blend_point(_clip(clip_name), pos)


func _clip(name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = P + name
	return a


func _upper_filter(node: AnimationNode) -> void:
	node.filter_enabled = true
	var skel_path := String(model.get_path_to(skeleton))
	for i in skeleton.get_bone_count():
		var bn := skeleton.get_bone_name(i)
		if bn.begins_with("spine") or bn.begins_with("neck") or bn == "Head" or bn.contains("clavicle") \
				or bn.contains("arm") or bn.contains("hand") or bn.contains("index") or bn.contains("middle") \
				or bn.contains("pinky") or bn.contains("ring") or bn.contains("thumb"):
			node.set_filter_path(NodePath(skel_path + ":" + bn), true)


func _build_tree() -> void:
	tree = AnimationTree.new()
	model.add_child(tree)
	tree.root_node = NodePath("..")
	# Advanced by hand (_tick_anim) so far and off-screen soldiers animate at a
	# lower rate: skeletal blending is the biggest CPU cost on weak phones.
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.anim_player = tree.get_path_to(anim)
	_blend = AnimationNodeBlendTree.new()

	var loco := AnimationNodeBlendSpace1D.new()
	_add_point(loco, "Idle", 0.0)
	_add_point(loco, "Walk", 1.6)
	_add_point(loco, "Jog_Fwd", 4.0)
	_add_point(loco, "Sprint", 7.5)
	loco.min_space = 0.0
	loco.max_space = 8.0
	_blend.add_node("loco", loco, Vector2(0, 0))

	var crouch_loco := AnimationNodeBlendSpace1D.new()
	_add_point(crouch_loco, "Crouch_Idle", 0.0)
	_add_point(crouch_loco, "Crouch_Fwd", 2.5)
	crouch_loco.min_space = 0.0
	crouch_loco.max_space = 3.0
	_blend.add_node("crouch_loco", crouch_loco, Vector2(0, 200))

	var crouch := AnimationNodeBlend2.new()
	_blend.add_node("crouch", crouch, Vector2(250, 100))
	_blend.connect_node("crouch", 0, "loco")
	_blend.connect_node("crouch", 1, "crouch_loco")

	var air_clip := _clip("Jump")
	_blend.add_node("air_clip", air_clip, Vector2(250, 300))
	var air := AnimationNodeBlend2.new()
	_blend.add_node("air", air, Vector2(450, 100))
	_blend.connect_node("air", 0, "crouch")
	_blend.connect_node("air", 1, "air_clip")

	_blend.add_node("aim_clip", _clip("Pistol_Aim_Neutral"), Vector2(450, 300))
	var aim := AnimationNodeBlend2.new()
	_upper_filter(aim)
	_blend.add_node("aim", aim, Vector2(650, 100))
	_blend.connect_node("aim", 0, "air")
	_blend.connect_node("aim", 1, "aim_clip")

	var shoot := AnimationNodeOneShot.new()
	_upper_filter(shoot)
	shoot.fadein_time = 0.03
	shoot.fadeout_time = 0.1
	_blend.add_node("shoot_clip", _clip("Pistol_Shoot"), Vector2(650, 300))
	_blend.add_node("shoot", shoot, Vector2(850, 100))
	_blend.connect_node("shoot", 0, "aim")
	_blend.connect_node("shoot", 1, "shoot_clip")

	var reload := AnimationNodeOneShot.new()
	_upper_filter(reload)
	reload.fadein_time = 0.1
	reload.fadeout_time = 0.15
	_blend.add_node("reload_clip", _clip("Pistol_Reload"), Vector2(850, 300))
	_blend.add_node("reload", reload, Vector2(1050, 100))
	_blend.connect_node("reload", 0, "shoot")
	_blend.connect_node("reload", 1, "reload_clip")

	var hit := AnimationNodeOneShot.new()
	hit.fadein_time = 0.05
	hit.fadeout_time = 0.15
	_blend.add_node("hit_clip", _clip("Hit_Chest"), Vector2(1050, 300))
	_blend.add_node("hit", hit, Vector2(1250, 100))
	_blend.connect_node("hit", 0, "reload")
	_blend.connect_node("hit", 1, "hit_clip")

	var emote := AnimationNodeOneShot.new()
	emote.fadein_time = 0.2
	emote.fadeout_time = 0.25
	_emote_anim = _clip("Dance")
	_blend.add_node("emote_clip", _emote_anim, Vector2(1250, 300))
	_blend.add_node("emote", emote, Vector2(1450, 100))
	_blend.connect_node("emote", 0, "hit")
	_blend.connect_node("emote", 1, "emote_clip")

	_blend.connect_node("output", 0, "emote")
	tree.tree_root = _blend
	tree.active = true
	tree.set("parameters/aim/blend_amount", 1.0)


## speed m/s, crouch 0..1, air 0..1, aim 0..1 (gun raised)
func set_motion(speed: float, crouch: float, air: float, aim: float = 1.0) -> void:
	if ragdolled or tree == null:
		return
	tree.set("parameters/loco/blend_position", speed)
	tree.set("parameters/crouch_loco/blend_position", minf(speed, 3.0))
	tree.set("parameters/crouch/blend_amount", crouch)
	tree.set("parameters/air/blend_amount", air)
	# Knife: arms stay relaxed in the run cycle instead of the rifle aim pose.
	tree.set("parameters/aim/blend_amount", 0.0 if gun_id == "knife" else aim)


func fire() -> void:
	if not ragdolled and tree != null:
		tree.set("parameters/shoot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func reload() -> void:
	if not ragdolled and tree != null:
		tree.set("parameters/reload/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func hit_react(head: bool) -> void:
	if ragdolled or tree == null:
		return
	(_blend.get_node("hit_clip") as AnimationNodeAnimation).animation = P + ("Hit_Head" if head else "Hit_Chest")
	tree.set("parameters/hit/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func play_emote(emote_name: String) -> float:
	if ragdolled or tree == null or not EMOTES.has(emote_name):
		return 0.0
	var a := P + String(EMOTES[emote_name])
	_emote_anim.animation = a
	gun_root.visible = false
	_set_ik(false)
	tree.set("parameters/emote/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	var length := anim.get_animation(a).length
	if anim.get_animation(a).loop_mode != Animation.LOOP_NONE:
		length = maxf(length, 4.0)
	get_tree().create_timer(length).timeout.connect(func() -> void:
		if is_instance_valid(gun_root):
			gun_root.visible = true
			_set_ik(true)
	)
	return length


func stop_emote() -> void:
	if tree != null:
		tree.set("parameters/emote/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
	gun_root.visible = true
	_set_ik(true)


func _set_ik(on: bool) -> void:
	for ik in [_ik_r, _ik_l]:
		if ik == null:
			continue
		if on:
			(ik as SkeletonIK3D).start()
		else:
			(ik as SkeletonIK3D).stop()


# ------------------------------------------------------------------------------
# Level of detail: far soldiers cost less
# ------------------------------------------------------------------------------
var lod: int = 0
var _lod_meshes: Array = []
var on_screen := true
var _anim_acc := 0.0
var _anim_frame := 0
## Set on the Low preset: cheaper soldiers (closer IK cut-off, slower far animation).
static var low_end := false


func _tick_anim(delta: float) -> void:
	if tree == null or ragdolled or not tree.active:
		return
	_anim_acc += delta
	_anim_frame += 1
	var every := 1
	if not on_screen:
		every = 6
	elif lod >= 1:
		every = 3 if low_end else 2
	elif low_end:
		every = 2 if is_inside_tree() and get_viewport().get_camera_3d() != null and global_position.distance_to(get_viewport().get_camera_3d().global_position) > 8.0 else 1
	if _anim_frame % every != 0:
		return
	tree.advance(_anim_acc)
	_anim_acc = 0.0


## 0 = full (IK hands, shadows), 1 = medium (no IK, no shadows), 2 = hidden.
func update_lod(cam_dist: float, seen: bool = true) -> void:
	on_screen = seen
	var near := 12.0 if low_end else 35.0
	var want := 0 if cam_dist < near else (1 if cam_dist < 150.0 else 2)
	if want == lod:
		return
	if _lod_meshes.is_empty():
		_lod_meshes = find_children("*", "MeshInstance3D", true, false)
	lod = want
	visible = want < 2
	if tree != null and not ragdolled:
		tree.active = want < 2
	if gun_root != null and gun_root.visible and not ragdolled:
		_set_ik(want == 0)
	for mi in _lod_meshes:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func is_emoting() -> bool:
	return tree != null and bool(tree.get("parameters/emote/active"))


# ------------------------------------------------------------------------------
# Ragdoll
# ------------------------------------------------------------------------------

const RAG_BONES := [
	# bone, child bone (for length), radius, joint type
	["pelvis", "spine_01", 0.13, PhysicalBone3D.JOINT_TYPE_NONE],
	["spine_02", "spine_03", 0.14, PhysicalBone3D.JOINT_TYPE_CONE],
	["spine_03", "neck_01", 0.15, PhysicalBone3D.JOINT_TYPE_CONE],
	["Head", "", 0.11, PhysicalBone3D.JOINT_TYPE_CONE],
	["upperarm_l", "lowerarm_l", 0.05, PhysicalBone3D.JOINT_TYPE_CONE],
	["lowerarm_l", "hand_l", 0.045, PhysicalBone3D.JOINT_TYPE_HINGE],
	["upperarm_r", "lowerarm_r", 0.05, PhysicalBone3D.JOINT_TYPE_CONE],
	["lowerarm_r", "hand_r", 0.045, PhysicalBone3D.JOINT_TYPE_HINGE],
	["thigh_l", "calf_l", 0.075, PhysicalBone3D.JOINT_TYPE_CONE],
	["calf_l", "foot_l", 0.06, PhysicalBone3D.JOINT_TYPE_HINGE],
	["thigh_r", "calf_r", 0.075, PhysicalBone3D.JOINT_TYPE_CONE],
	["calf_r", "foot_r", 0.06, PhysicalBone3D.JOINT_TYPE_HINGE],
]


func _build_ragdoll() -> void:
	_sim = PhysicalBoneSimulator3D.new()
	skeleton.add_child(_sim)
	for spec: Array in RAG_BONES:
		var bone: String = spec[0]
		var idx := skeleton.find_bone(bone)
		if idx < 0:
			continue
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + bone
		pb.bone_name = bone
		pb.joint_type = spec[3]
		pb.mass = 4.0 if bone.begins_with("spine") or bone == "pelvis" else 1.5
		pb.friction = 0.9
		pb.linear_damp = 0.3
		pb.angular_damp = 2.0
		pb.collision_layer = 8
		pb.collision_mask = 1
		# Same layout as Godot's editor "Create Physical Skeleton":
		# capsule along the bone towards its child, joint at the bone's head.
		var child_rest := Vector3(0, 0.22, 0)
		var child := String(spec[1])
		if child != "" and skeleton.find_bone(child) >= 0:
			child_rest = skeleton.get_bone_rest(skeleton.find_bone(child)).origin
		var half := maxf(child_rest.length() * 0.5, 0.05)
		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = minf(float(spec[2]), half * 0.9)
		cap.height = maxf(half * 2.0, cap.radius * 2.0 + 0.01)
		col.shape = cap
		col.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), Vector3.ZERO)
		pb.add_child(col)
		var up := Vector3.UP
		if up.cross(child_rest).is_zero_approx():
			up = Vector3(0, 0, 1)
		var body := Transform3D()
		body.basis = Basis.looking_at(child_rest, up)
		body.origin = body.basis * Vector3(0, 0, -half)
		pb.body_offset = body
		pb.joint_offset = Transform3D(Basis.IDENTITY, Vector3(0, 0, half))
		_sim.add_child(pb)
		if spec[3] == PhysicalBone3D.JOINT_TYPE_HINGE:
			pb.set("joint_constraints/angular_limit_enabled", true)
			pb.set("joint_constraints/angular_limit_upper", 140.0)
			pb.set("joint_constraints/angular_limit_lower", 0.0)
		elif spec[3] == PhysicalBone3D.JOINT_TYPE_CONE:
			pb.set("joint_constraints/swing_span", 50.0)
			pb.set("joint_constraints/twist_span", 30.0)


func ragdoll(impulse: Vector3, head: bool = false) -> void:
	if ragdolled:
		return
	ragdolled = true
	_set_ik(false)
	if tree != null:
		tree.active = false
	if _sim == null:
		_build_ragdoll()
	_sim.physical_bones_start_simulation()
	var target := "PB_Head" if head else "PB_spine_03"
	for pb in _sim.get_children():
		if pb is PhysicalBone3D:
			var k := 1.0 if pb.name == target else 0.35
			(pb as PhysicalBone3D).apply_central_impulse(impulse * k)
	# Drop the gun as a loose prop.
	gun_root.visible = false


func reset_pose() -> void:
	ragdolled = false
	if _sim != null:
		_sim.physical_bones_stop_simulation()
	if tree != null:
		tree.active = true
	gun_root.visible = true
	_set_ik(true)
