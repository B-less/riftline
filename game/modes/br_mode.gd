extends Node
const Prof := preload("res://game/util/prof.gd")
## Battle Royale rules: shrinking zone, teams (solo / duo / squad), no respawns,
## eliminations, placement and spectating. Runs vs bots (offline) or on LAN
## (host is the authority for damage and the result; the zone is computed from a
## shared seed on every machine).

const BRMap := preload("res://game/maps/br_map.gd")

# [wait before shrinking, shrink duration, radius after, damage per second]
const PHASES := [
	[50.0, 40.0, 125.0, 1],
	[40.0, 35.0, 80.0, 2],
	[35.0, 30.0, 45.0, 4],
	[30.0, 25.0, 20.0, 7],
	[25.0, 30.0, 0.0, 12],
]
const START_RADIUS := 260.0

var game: Node          # Match
var map: Node3D         # BRMap
var team_size: int = 1
var lan := false

# Zone (world-space XZ)
var zone_c := Vector2.ZERO
var zone_r := START_RADIUS
var prev_c := Vector2.ZERO
var prev_r := START_RADIUS
var next_c := Vector2.ZERO
var next_r := START_RADIUS
var phase := 0
var phase_t := 0.0
var shrinking := false
var dps := 1
var started := false
var _zone_rng := RandomNumberGenerator.new()
var _zone_mesh: MeshInstance3D
var _tick := 0.0

# Teams: team id -> {"name": String, "alive": bool, "place": int}
var teams: Dictionary = {}
var my_team := 0
var over := false
var my_place := 0
var _spec_cam: Camera3D
var _spec_target: Node3D


func setup(p_game: Node, p_map: Node3D, p_team_size: int, seed_val: int, p_lan: bool) -> void:
	game = p_game
	map = p_map
	team_size = p_team_size
	lan = p_lan
	_zone_rng.seed = seed_val
	var o: Vector3 = BRMap.ORIGIN
	zone_c = Vector2(o.x, o.z)
	zone_r = START_RADIUS
	prev_c = zone_c
	prev_r = zone_r
	_pick_next()
	_build_zone_mesh()


func mode_name() -> String:
	return "BATTLE ROYALE  •  %s" % (["", "SOLO", "DUOS", "", "SQUADS"][team_size])


func add_team(id: int, team_name: String) -> void:
	teams[id] = {"name": team_name, "alive": true, "place": 0}


func teams_alive() -> int:
	var n := 0
	for t: int in teams.keys():
		if bool(teams[t]["alive"]):
			n += 1
	return n


func begin() -> void:
	started = true
	phase = 0
	phase_t = 0.0
	shrinking = false


# ------------------------------------------------------------------------------
# Zone
# ------------------------------------------------------------------------------

func _pick_next() -> void:
	if phase >= PHASES.size():
		next_c = zone_c
		next_r = 0.0
		return
	var nr: float = PHASES[phase][2]
	var ang := _zone_rng.randf() * TAU
	var d := _zone_rng.randf() * maxf(0.0, minf(zone_r, 150.0) - nr) * 0.85
	next_c = zone_c + Vector2(cos(ang), sin(ang)) * d
	# keep the circle on the island
	var o: Vector3 = BRMap.ORIGIN
	var lim: float = BRMap.HALF - maxf(nr * 0.5, 10.0)
	next_c.x = clampf(next_c.x, o.x - lim, o.x + lim)
	next_c.y = clampf(next_c.y, o.z - lim, o.z + lim)
	next_r = nr


func _build_zone_mesh() -> void:
	_zone_mesh = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 160.0
	cm.radial_segments = 64
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	_zone_mesh.mesh = cm
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
void fragment() {
	float band = 0.55 + 0.45 * sin(UV.y * 90.0 - TIME * 2.0);
	float fade = 1.0 - smoothstep(0.55, 1.0, 1.0 - UV.y);
	ALBEDO = vec3(0.25, 0.55, 1.0) * band;
	ALPHA = 0.35 * fade;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_zone_mesh.material_override = mat
	_zone_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_zone_mesh)
	_update_zone_mesh()


func _update_zone_mesh() -> void:
	if _zone_mesh == null:
		return
	var r := maxf(zone_r, 0.5)
	_zone_mesh.global_transform = Transform3D(Basis.from_scale(Vector3(r, 1.0, r)), Vector3(zone_c.x, 70.0, zone_c.y))


func outside(p: Vector3) -> bool:
	return Vector2(p.x, p.z).distance_to(zone_c) > zone_r


func time_to_next() -> float:
	if phase >= PHASES.size():
		return 0.0
	var ph: Array = PHASES[phase]
	return (float(ph[0]) - phase_t) if not shrinking else (float(ph[1]) - phase_t)


## A point inside the next safe circle (bots head there).
func safe_point(rng: RandomNumberGenerator) -> Vector3:
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * maxf(next_r * 0.7, 4.0)
	var c := next_c if started else zone_c
	return Vector3(c.x + cos(a) * d, 0.0, c.y + sin(a) * d)


func _process(delta: float) -> void:
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("br", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	if _spec_cam != null:
		_update_spectate()
	if not started or over:
		return
	if phase < PHASES.size():
		var ph: Array = PHASES[phase]
		phase_t += delta
		if not shrinking:
			if phase_t >= float(ph[0]):
				shrinking = true
				phase_t = 0.0
				prev_c = zone_c
				prev_r = zone_r
				game.hud_event.emit("zone", {"text": "THE ZONE IS CLOSING"})
		else:
			var k := clampf(phase_t / float(ph[1]), 0.0, 1.0)
			zone_c = prev_c.lerp(next_c, k)
			zone_r = lerpf(prev_r, next_r, k)
			if k >= 1.0:
				dps = int(ph[3])
				phase += 1
				phase_t = 0.0
				shrinking = false
				_pick_next()
				if phase < PHASES.size():
					game.hud_event.emit("zone", {"text": "NEW SAFE ZONE MARKED"})
	_update_zone_mesh()
	_tick -= delta
	if _tick <= 0.0:
		_tick = 1.0
		_zone_damage()


func _zone_damage() -> void:
	if lan:
		if int(game.get("mode")) == 2:
			game.call("br_server_zone_tick", dps + 1)
		return
	if bool(game.get("alive")) and outside(game.player.global_position):
		game.call("damage_local", dps + 1, game.player.global_position + Vector3.UP * 3.0, "THE ZONE", "ZONE", false, null)
	for b in game.get("_bots"):
		if is_instance_valid(b) and not bool(b.call("is_dead")) and outside((b as Node3D).global_position):
			b.call("take_zone_damage", dps + 1)


# ------------------------------------------------------------------------------
# Eliminations
# ------------------------------------------------------------------------------

## Called after any death: marks wiped teams and finds the winner.
func check_teams(alive_fn: Callable) -> void:
	if over:
		return
	for t: int in teams.keys():
		if bool(teams[t]["alive"]) and not bool(alive_fn.call(t)):
			var place := teams_alive()
			teams[t]["alive"] = false
			teams[t]["place"] = place
			game.hud_event.emit("zone", {"text": "%s ELIMINATED  •  %d LEFT" % [teams[t]["name"], place - 1]})
			if t == my_team:
				my_place = place
				game.hud_event.emit("br_out", {"place": place, "teams": teams.size()})
	if teams_alive() <= 1:
		over = true
		var winner := -1
		for t: int in teams.keys():
			if bool(teams[t]["alive"]):
				winner = t
				teams[t]["place"] = 1
		if winner == my_team:
			my_place = 1
		game.hud_event.emit("br_result", {"place": my_place, "teams": teams.size(), "win": winner == my_team,
			"winner": String(teams[winner]["name"]) if winner >= 0 else "NOBODY"})


# ------------------------------------------------------------------------------
# Spectating a teammate after you are knocked out
# ------------------------------------------------------------------------------

func spectate(target: Node3D) -> void:
	if target == null:
		stop_spectate()
		return
	_spec_target = target
	if _spec_cam == null:
		_spec_cam = Camera3D.new()
		_spec_cam.fov = 70.0
		_spec_cam.far = 400.0
		add_child(_spec_cam)
	_spec_cam.current = true


func stop_spectate() -> void:
	if _spec_cam != null:
		_spec_cam.queue_free()
		_spec_cam = null
	_spec_target = null


func _update_spectate() -> void:
	if not is_instance_valid(_spec_target):
		return
	var t := _spec_target.global_transform
	var back := t.basis.z.normalized()
	var want := t.origin + back * 3.2 + Vector3.UP * 2.0 + t.basis.x * 0.6
	_spec_cam.global_position = _spec_cam.global_position.lerp(want, 0.15)
	_spec_cam.look_at(t.origin + Vector3.UP * 1.5 - back * 6.0, Vector3.UP)
