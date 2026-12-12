extends Node3D
const Prof := preload("res://game/util/prof.gd")
## Weapons and ammo lying on the floor.
## - Floor guns at fixed spots around the port (respawn 30 s after being taken)
## - Guns dropped by killed bots and by you when you die (vanish after 35 s)
## - Ammo crates that refill your reserve ammo (respawn 25 s)
## Walk over a gun you already carry to take its ammo; for a different gun the
## HUD shows a PICK UP button that swaps it with your primary.

const Catalog := preload("res://game/weapons/gun_catalog.gd")
const Evo := preload("res://game/evo/evo.gd")

const PICK_RANGE := 2.0
const DROP_LIFE := 35.0
const MAX_DROPS := 10
const GUN_RESPAWN := 30.0
const CRATE_RESPAWN := 25.0
const FLOOR_GUNS := ["sniper", "pump", "dmr", "ks12", "ak", "vx5", "smg", "px90", "zephyr", "hornet", "sniper", "pump", "dmr"]

var game: Node
var player: Node3D
var weapons: Node
var sfx: Node

var items: Array[Dictionary] = []    # {node, kind, id, ammo, reserve, life, home, respawn}
var focus: Dictionary = {}           # gun the PICK UP button would take
var _placed_maps := {}
var _scan_t := 0.0
var _ring_mat: StandardMaterial3D
var _crate_mat: StandardMaterial3D
var _uid_n := 0

signal picked(text: String)


func _ready() -> void:
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.albedo_color = Color(1.0, 0.75, 0.25, 0.55)
	_crate_mat = StandardMaterial3D.new()
	_crate_mat.albedo_color = Color(0.24, 0.3, 0.18)
	_crate_mat.roughness = 0.8


## Called once the map exists: puts guns and ammo crates around the port.
func place_world_items(spawn_points: Array[Vector3]) -> void:
	if spawn_points.is_empty():
		return
	var key := str(spawn_points[0].snapped(Vector3.ONE))
	if _placed_maps.has(key):
		return
	_placed_maps[key] = true
	var offsets := [Vector3(3, 0, 2), Vector3(-3, 0, 3), Vector3(2.5, 0, -3), Vector3(-2, 0, -3)]
	var gi := 0
	for i in spawn_points.size():
		var p := _floor_at(spawn_points[i] + (offsets[i % offsets.size()] as Vector3))
		if p == Vector3.INF:
			continue
		if i % 3 == 2:
			_add_crate(p)
		elif gi < FLOOR_GUNS.size():
			var id: String = FLOOR_GUNS[gi]
			gi += 1
			var d: Dictionary = Catalog.GUNS[id]
			_add_gun(id, p, int(d["mag"]), int(d["mag"]) * 2, -1.0, true)


func _floor_at(p: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 6, 0), p + Vector3(0, -3, 0), 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return Vector3.INF
	var y: float = (hit["position"] as Vector3).y
	if y > 1.0:  # landed on a roof or container top - skip
		return Vector3.INF
	return hit["position"]


# ------------------------------------------------------------------------------
# Items
# ------------------------------------------------------------------------------

func drop_gun(id: String, pos: Vector3, ammo: int, reserve: int) -> void:
	if not Catalog.GUNS.has(id) or id == "pistol":
		return
	if game != null and bool(game.call("is_networked")):
		game.call("net_loot_drop", id, pos, ammo, reserve)
		return
	add_drop("", id, pos, ammo, reserve)


## Creates a dropped gun (uid from the network, or "" for a local one).
func add_drop(uid: String, id: String, pos: Vector3, ammo: int, reserve: int) -> void:
	_next_uid = uid
	var p := _floor_at(pos)
	if p == Vector3.INF:
		p = Vector3(pos.x, maxf(pos.y, 0.0), pos.z)
	_add_gun(id, p, ammo, reserve, DROP_LIFE, false)
	var drops := items.filter(func(it: Dictionary) -> bool: return float(it["life"]) > 0.0)
	if drops.size() > MAX_DROPS:
		_remove(drops[0])


func _add_gun(id: String, pos: Vector3, ammo: int, reserve: int, life: float, home: bool) -> void:
	var def: Dictionary = Catalog.GUNS[id]
	var root := Node3D.new()
	add_child(root)
	root.global_position = pos
	var holder := Node3D.new()
	holder.position = Vector3(0, 0.07, 0)
	holder.rotation = Vector3(0, randf() * TAU, deg_to_rad(90))   # lying on its side
	root.add_child(holder)
	var glb: Node3D = (load("res://assets/guns/%s.glb" % def["model"]) as PackedScene).instantiate()
	holder.add_child(glb)
	for mi in glb.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.55
	cm.height = 0.01
	cm.radial_segments = 20
	cm.rings = 1
	ring.mesh = cm
	ring.material_override = _ring_mat
	ring.position.y = 0.02
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var tag := Label3D.new()
	tag.text = String(def["name"])
	tag.position = Vector3(0, 0.55, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 22
	tag.pixel_size = 0.004
	tag.outline_size = 6
	tag.modulate = Color(1.0, 0.85, 0.45)
	tag.visible = false
	root.add_child(tag)
	items.append({"node": root, "kind": "gun", "id": id, "ammo": ammo, "reserve": reserve,
		"life": life, "home": pos if home else Vector3.INF, "respawn": -1.0, "tag": tag, "holder": holder,
		"uid": _next_uid if _next_uid != "" else "g%d" % _uid_n})
	_uid_n += 1
	_next_uid = ""
	_near_only(root)


## Loot only draws within 35 m: each item is several draw calls, and on
## weak tablets every draw call costs real CPU time.
static func _near_only(root: Node3D) -> void:
	for g in root.find_children("*", "GeometryInstance3D", true, false):
		if g is Label3D:
			continue
		(g as GeometryInstance3D).visibility_range_end = 35.0
		(g as GeometryInstance3D).visibility_range_end_margin = 3.0


func _add_crate(pos: Vector3, home: bool = true) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = pos
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.32, 0.4)
	box.mesh = bm
	box.material_override = _crate_mat
	box.position.y = 0.16
	root.add_child(box)
	var stripe := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.62, 0.06, 0.42)
	stripe.mesh = sm
	stripe.material_override = _ring_mat
	stripe.position.y = 0.2
	root.add_child(stripe)
	var tag := Label3D.new()
	tag.text = "AMMO"
	tag.position = Vector3(0, 0.6, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 22
	tag.pixel_size = 0.004
	tag.outline_size = 6
	tag.modulate = Color(0.7, 1.0, 0.55)
	tag.visible = false
	root.add_child(tag)
	_near_only(root)
	items.append({"node": root, "kind": "ammo", "id": "", "ammo": 0, "reserve": 0,
		"life": -1.0, "home": pos if home else Vector3.INF, "respawn": -1.0, "tag": tag,
		"uid": _next_uid if _next_uid != "" else "a%d" % _uid_n})
	_uid_n += 1
	_next_uid = ""


var _next_uid := ""


## Evo kill reward: a crate in the skin's colours where the enemy fell. Walking
## over it refills every gun's ammo and adds a grenade. Vanishes after 30 s.
func add_evo_crate(pos: Vector3, gun: String) -> void:
	var EvoKit = load("res://game/evo/evo_kit.gd")
	var th := Evo.theme(gun)
	if th.is_empty():
		return
	var style: Dictionary = EvoKit.STYLE.get(String(th["animal"]), EvoKit.STYLE["wolf"])
	var root := Node3D.new()
	add_child(root)
	# Land on the ground under the body (or right where it fell, on a roof).
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3(0, 1.0, 0), pos + Vector3(0, -4.0, 0), 1))
	root.global_position = (hit["position"] as Vector3) if not hit.is_empty() else pos
	var holder := Node3D.new()
	root.add_child(holder)
	var parts := [
		[Vector3(0, 0.17, 0), Vector3(0.56, 0.3, 0.4), String(style["plate"])],
		[Vector3(0, 0.34, 0), Vector3(0.6, 0.05, 0.44), String(style["trim"])],
		[Vector3(0, 0.03, 0), Vector3(0.6, 0.06, 0.44), String(style["dark"])],
		[Vector3(0.285, 0.17, 0), Vector3(0.02, 0.3, 0.3), String(style["trim"])],
		[Vector3(-0.285, 0.17, 0), Vector3(0.02, 0.3, 0.3), String(style["trim"])],
	]
	for pr: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = pr[1]
		mi.mesh = bm
		mi.material_override = EvoKit.mat(String(pr[2]), th["a"])
		mi.position = pr[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
	# Glowing crystal on the lid and a soft beam of light so it's easy to spot.
	var gem := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.12, 0.2, 0.12)
	gem.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = (th["a"] as Color).lerp(Color.WHITE, 0.3)
	gem.material_override = gm
	gem.position = Vector3(0, 0.47, 0)
	holder.add_child(gem)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.18
	cm.bottom_radius = 0.3
	cm.height = 2.4
	cm.radial_segments = 10
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ca: Color = th["a"]
	bmat.albedo_color = Color(ca.r, ca.g, ca.b, 0.16)
	beam.material_override = bmat
	beam.position = Vector3(0, 1.2, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	var tag := Label3D.new()
	tag.text = "%s CRATE" % String(th["name"])
	tag.position = Vector3(0, 0.8, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 22
	tag.pixel_size = 0.004
	tag.outline_size = 6
	tag.modulate = (th["b"] as Color)
	tag.visible = false
	root.add_child(tag)
	if sfx != null:
		sfx.call("play_at", "evo_kill", root.global_position, -8.0)
	items.append({"node": root, "kind": "evo_crate", "id": gun, "ammo": 0, "reserve": 0,
		"life": 30.0, "home": Vector3.INF, "respawn": -1.0, "tag": tag, "holder": holder,
		"uid": "e%d" % _uid_n})
	_uid_n += 1


func remove_uid(uid: String) -> void:
	for it in items:
		if String(it.get("uid", "")) == uid and float(it["respawn"]) <= 0.0:
			_remove(it, false)
			return


func _remove(it: Dictionary, broadcast: bool = true) -> void:
	if broadcast and game != null and bool(game.call("is_networked")):
		game.call("net_loot_take", String(it.get("uid", "")))
	if focus == it:
		focus = {}
	if it["home"] != Vector3.INF:
		# Fixed spot: hide and come back later.
		(it["node"] as Node3D).visible = false
		it["respawn"] = CRATE_RESPAWN if it["kind"] == "ammo" else GUN_RESPAWN
		return
	(it["node"] as Node).queue_free()
	items.erase(it)


func clear_drops() -> void:
	for it in items.duplicate():
		if it["home"] == Vector3.INF:
			(it["node"] as Node).queue_free()
			items.erase(it)
		else:
			(it["node"] as Node3D).visible = true
			it["respawn"] = -1.0
	focus = {}


# ------------------------------------------------------------------------------
# Per frame
# ------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("pickups", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for it in items.duplicate():
		var n := it["node"] as Node3D
		if float(it["respawn"]) > 0.0:
			it["respawn"] = float(it["respawn"]) - delta
			if float(it["respawn"]) <= 0.0:
				n.visible = true
				if it["kind"] == "gun":
					var d: Dictionary = Catalog.GUNS[it["id"]]
					it["ammo"] = int(d["mag"])
					it["reserve"] = int(d["mag"]) * 2
			continue
		if float(it["life"]) > 0.0:
			it["life"] = float(it["life"]) - delta
			if float(it["life"]) <= 0.0:
				_remove(it)
				continue
			n.visible = float(it["life"]) > 4.0 or fmod(t, 0.3) < 0.18   # blink before vanishing
		if it.has("holder"):
			(it["holder"] as Node3D).position.y = 0.07 + sin(t * 2.2 + n.global_position.x) * 0.02
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.1
		_scan()


func _player_alive() -> bool:
	return player != null and game != null and bool(game.call("is_local_alive"))


func _scan() -> void:
	focus = {}
	if not _player_alive():
		for it in items:
			(it["tag"] as Label3D).visible = false
		return
	var pp: Vector3 = player.global_position
	var best_d := PICK_RANGE
	for it in items.duplicate():
		if float(it["respawn"]) > 0.0:
			continue
		var d := pp.distance_to((it["node"] as Node3D).global_position)
		(it["tag"] as Label3D).visible = d < 7.0
		if d > PICK_RANGE:
			continue
		if it["kind"] == "ammo":
			if _take_ammo(-1):
				picked.emit("AMMO REFILLED")
				_remove(it)
			continue
		if it["kind"] == "evo_crate":
			_take_ammo(-1)
			if int(weapons.get("grenades_left")) < 3:
				weapons.set("grenades_left", int(weapons.get("grenades_left")) + 1)
				weapons.emit_signal("grenades_changed", int(weapons.get("grenades_left")))
			picked.emit("%s CRATE: AMMO + GRENADE" % String(Evo.theme(String(it["id"])).get("name", "EVO")))
			if sfx != null:
				sfx.play("evo_level", -6.0)
			_remove(it)
			continue
		if it["kind"] == "armor":
			if int(it["ammo"]) > int(game.get("armor")):
				game.call("add_armor", int(it["ammo"]))
				picked.emit("ARMOR LV%d" % (1 if int(it["ammo"]) <= 50 else 2))
				if sfx != null:
					sfx.play("cloth", -1.0)
				_remove(it)
			continue
		if it["kind"] == "med":
			if int(game.get("meds")) < 5:
				game.set("meds", int(game.get("meds")) + 1)
				game.hud_event.emit("meds", {})
				picked.emit("+1 MED KIT")
				_remove(it)
			continue
		if it["kind"] == "nade":
			if int(weapons.get("grenades_left")) < 3:
				weapons.set("grenades_left", int(weapons.get("grenades_left")) + 1)
				weapons.emit_signal("grenades_changed", int(weapons.get("grenades_left")))
				picked.emit("+1 GRENADE")
				_remove(it)
			continue
		var held := weapons.get("loadout") as Array[String]
		var slot := held.find(String(it["id"]))
		if slot >= 0:
			# Same gun: scavenge its ammo.
			var add := int(it["ammo"]) + int(it["reserve"])
			if _take_ammo(slot, add):
				picked.emit("+%d AMMO" % add)
				_remove(it)
			continue
		if d < best_d:
			best_d = d
			focus = it


## Adds reserve ammo. slot -1 = every gun to full reserve.
func _take_ammo(slot: int, amount: int = 0) -> bool:
	var ws: Array = weapons.get("weapons")
	var took := false
	for i in ws.size():
		if slot >= 0 and i != slot:
			continue
		var w: Dictionary = ws[i]
		if bool(w["def"].get("melee", false)):
			continue
		var cap := int(w["def"]["reserve"])
		if int(w["reserve"]) >= cap:
			continue
		w["reserve"] = cap if slot < 0 else mini(cap, int(w["reserve"]) + amount)
		took = true
	if took:
		weapons.emit_signal("ammo_changed")
		if sfx != null:
			sfx.play("mag_in", -4.0)
	return took


## PICK UP button: swap the focused gun with your primary.
func pick_up_focus() -> void:
	if focus.is_empty() or not _player_alive():
		return
	var it := focus
	focus = {}
	var old: Dictionary = weapons.call("pick_up", String(it["id"]), int(it["ammo"]), int(it["reserve"]))
	_remove(it)
	var fwd := -player.global_basis.z
	drop_gun(String(old["id"]), player.global_position + fwd * 0.6, int(old["ammo"]), int(old["reserve"]))
	if sfx != null:
		sfx.play("cloth", -2.0)
	picked.emit(String((Catalog.GUNS[it["id"]] as Dictionary)["name"]))
	if game != null:
		game.call("local_gun_changed", String(it["id"]))


## Your primary falls to the floor when you die.
func drop_local_primary() -> void:
	var ws: Array = weapons.get("weapons")
	if ws.is_empty():
		return
	var w: Dictionary = ws[0]
	drop_gun(String((weapons.get("loadout") as Array[String])[0]), player.global_position, int(w["ammo"]), int(w["reserve"]))


# ------------------------------------------------------------------------------
# Battle Royale loot
# ------------------------------------------------------------------------------

## Scatters loot over the island from a seed (identical on every LAN machine).
func place_br_loot(spots: Array[Vector3], seed_val: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var guns := ["ar", "ak", "smg", "px90", "vx5", "pump", "ks12", "sniper", "dmr", "ar", "ak", "smg", "px90", "vx5"]
	var n := 0
	for spot in spots:
		var count := 1 if rng.randf() < 0.6 else 2
		for k in count:
			var p := spot + Vector3(rng.randf_range(-0.8, 0.8) + k * 1.1, 0.0, rng.randf_range(-0.8, 0.8))
			var r := rng.randf()
			_next_uid = "br%d" % n
			n += 1
			if r < 0.42:
				var id: String = guns[rng.randi() % guns.size()]
				var d: Dictionary = Catalog.GUNS[id]
				_add_gun(id, p, int(d["mag"]), int(d["mag"]), -1.0, false)
			elif r < 0.6:
				_add_crate(p, false)
			elif r < 0.75:
				_add_misc("armor", p, 100 if rng.randf() < 0.35 else 50)
			elif r < 0.92:
				_add_misc("med", p, 0)
			else:
				_add_misc("nade", p, 0)


func _add_misc(kind: String, pos: Vector3, value: int) -> void:
	var root := Node3D.new()
	add_child(root)
	root.global_position = pos
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	var label := ""
	var lc := Color.WHITE
	match kind:
		"armor":
			var bm := BoxMesh.new()
			bm.size = Vector3(0.45, 0.12, 0.55)
			mi.mesh = bm
			mat.albedo_color = Color(0.2, 0.3, 0.5) if value > 50 else Color(0.32, 0.36, 0.26)
			label = "ARMOR LV%d" % (2 if value > 50 else 1)
			lc = Color(0.5, 0.75, 1.0)
		"med":
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(0.36, 0.2, 0.26)
			mi.mesh = bm2
			mat.albedo_color = Color(0.92, 0.92, 0.9)
			var cross := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(0.2, 0.01, 0.06)
			cross.mesh = cm
			var cmat := StandardMaterial3D.new()
			cmat.albedo_color = Color(0.85, 0.1, 0.1)
			cross.material_override = cmat
			cross.position.y = 0.21
			root.add_child(cross)
			var cross2 := cross.duplicate() as MeshInstance3D
			cross2.rotation.y = PI * 0.5
			root.add_child(cross2)
			label = "MED KIT"
			lc = Color(1.0, 0.6, 0.6)
		_:
			var sm := SphereMesh.new()
			sm.radius = 0.08
			sm.height = 0.16
			mi.mesh = sm
			mat.albedo_color = Color(0.25, 0.32, 0.2)
			label = "GRENADE"
			lc = Color(0.75, 0.9, 0.55)
	mat.roughness = 0.8
	mi.material_override = mat
	mi.position.y = 0.1
	root.add_child(mi)
	var tag := Label3D.new()
	tag.text = label
	tag.position = Vector3(0, 0.55, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 22
	tag.pixel_size = 0.004
	tag.outline_size = 6
	tag.modulate = lc
	tag.visible = false
	root.add_child(tag)
	items.append({"node": root, "kind": kind, "id": "", "ammo": value, "reserve": 0,
		"life": -1.0, "home": Vector3.INF, "respawn": -1.0, "tag": tag,
		"uid": _next_uid if _next_uid != "" else "m%d" % _uid_n})
	_uid_n += 1
	_next_uid = ""
	_near_only(root)
