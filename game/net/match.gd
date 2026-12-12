extends Node
const Admin := preload("res://game/util/admin.gd")
const Prof := preload("res://game/util/prof.gd")
## Runs a game session.
##   PRACTICE - solo against hostile bots (health, deaths, respawns handled locally)
##   HOST     - LAN free-for-all server (this phone also plays)
##   CLIENT   - joined someone else's LAN game
## Each player simulates their own movement and shooting (responsive on LAN) and
## streams their state at 20 Hz. The host owns health, kills, scores and respawns.

const HostileBot := preload("res://game/ai/hostile_bot.gd")
const RemoteAvatar := preload("res://game/net/remote_avatar.gd")
const Evo := preload("res://game/evo/evo.gd")
const Discovery := preload("res://game/net/lan_discovery.gd")
const Soldier := preload("res://game/actors/soldier.gd")

const PORT := 24570
const MAX_PLAYERS := 16
const KILL_LIMIT := 20
const RESPAWN_TIME := 3.5
const WEAPON_NAMES := ["VK-7", "MX-9", "P-45", "KNIFE", "FRAG"]
const GRENADE_ID := 4
const GRENADE_RADIUS := 6.5
const BOT_NAMES := ["BOT ALPHA", "BOT BRAVO", "BOT CHARLIE", "BOT DELTA", "BOT ECHO", "BOT FOXTROT", "BOT GOLF", "BOT HOTEL",
	"BOT INDIA", "BOT JULIET", "BOT KILO", "BOT LIMA", "BOT MIKE", "BOT NOVA"]
const BRMode := preload("res://game/modes/br_mode.gd")
const BRMap := preload("res://game/maps/br_map.gd")
const HopeMap := preload("res://game/maps/hope_map.gd")
const DUEL_KILL_LIMIT := 10     # HopeLite 1v1: first to 10
const BR_PLAYERS := 12
const KillCam := preload("res://game/modes/kill_cam.gd")
const KILLCAM_RESPAWN := 6.0     # respawn wait when the kill cam runs (skippable)

enum Mode { MENU, PRACTICE, HOST, CLIENT }

signal hud_event(kind: String, data: Dictionary)
signal mode_changed(mode: int)

var mode: int = Mode.MENU
var world: Node
var player  # PlayerController
var weapons: Node
var fx: Node
var sfx: Node
var evo_fx: Node
var grenades: Node
var pickups: Node
# Battle Royale
var br: Node = null                 # BRMode while a Battle Royale is running
var armor: int = 0
var meds: int = 0
var br_drop := Vector3.INF          # landing spot picked on the lobby map
var lan_br_size: int = 0            # LAN host chose Battle Royale (team size)
var _peer_team: Dictionary = {}     # LAN BR: peer -> team
var _dead_peers: Dictionary = {}
var _drop_choice: Dictionary = {}   # LAN BR: peer -> Vector3
var _armor_srv: Dictionary = {}
var _loot_n: int = 0
var _port_spawns: Array[Vector3] = []
var _br_seed: int = 0
var map_id: String = "port"     # deathmatch map: "port", "island" or "hope" (HopeLite 1v1)
var _br_names: Dictionary = {}
# Waiting lobby before every match
const LOBBY_BOTS := 8.0
const LOBBY_LAN := 30.0
var lobby_time_override: float = -1.0
var in_lobby: bool = false
var lobby_left: float = 0.0
var _lobby_len: float = 0.0
var _lobby_sync_t: float = 0.0
var _protect_t: float = 0.0   # spawn protection
var discovery: Node

var local_name: String = "Player"
var local_outfit: String = "Woodland"
var local_gun: String = "ar"
var local_body: Node3D          # your own soldier, shown during emotes
var _emote_cam: Camera3D
var _emote_t: float = -1.0
var _emote_len: float = 0.0
var _emote_orbit: float = 0.0
var difficulty: int = 1
var ffa: bool = false                 # Free-for-all vs bots (practice otherwise)
var mode_label: String = ""          # shown in lobby (e.g. BATTLE ROYALE - SQUADS)
const FFA_TIME := 480.0               # 8-minute matches
var match_time: float = 0.0
var _ffa_over_t: float = -1.0
const DIFFICULTY_NAMES := ["EASY", "NORMAL", "HARD"]
var health: int = 100
var alive: bool = false
var kills: int = 0
var deaths: int = 0
var kill_feed: Array[Dictionary] = []
var roster: Dictionary = {}   # peer -> {"name", "kills", "deaths"}
var host_ip: String = ""

var spawn_points: Array[Vector3] = [
	Vector3(0, 0.1, 4), Vector3(-30, 0.1, -30), Vector3(30, 0.1, -20), Vector3(-40, 0.1, 42),
	Vector3(35, 0.1, 47), Vector3(-20, 0.1, 25), Vector3(46, 0.1, -46), Vector3(-46, 0.1, -10),
	Vector3(8, 0.1, -40), Vector3(-8, 0.1, -46), Vector3(45, 0.1, 10), Vector3(-34, 0.1, 10),
]

var _bots: Array = []
var _avatars: Dictionary = {}   # peer -> RemoteAvatar
var _respawn_t: float = -1.0
var _since_damage: float = 10.0
var _send_t: float = 0.0
var _grenade_counter: int = 0
var _restock_t: float = 0.0
# Host-only state
var _hp: Dictionary = {}
var _god_srv: Dictionary = {}   # peer id -> admin god mode on (server side)
var _god_sent := false
var _god_sync_t := 0.0
var _alive_srv: Dictionary = {}
var _respawn_srv: Dictionary = {}
var _last_dmg_srv: Dictionary = {}
var _regen_t: float = 0.0
var _match_over: bool = false
var _death_fx_t: float = -1.0
var killcam: Node3D            # KillCam
var respawn_wait: float = RESPAWN_TIME
var _death_clock: float = 0.0


func setup() -> void:
	discovery = Discovery.new()
	discovery.name = "Discovery"
	add_child(discovery)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# Version check before anyone joins: two different builds have different
	# network calls and would flood each other with RPC errors.
	var sm := multiplayer as SceneMultiplayer
	if sm != null:
		sm.auth_callback = _on_auth
		sm.auth_timeout = 6.0
		sm.peer_authenticating.connect(_on_peer_authenticating)
		sm.peer_authentication_failed.connect(_on_auth_failed)
	weapons.grenade_thrown.connect(_on_local_grenade)
	weapons.fired.connect(_on_local_fired)
	grenades.exploded.connect(_on_grenade_exploded)
	killcam = KillCam.new()
	killcam.name = "KillCam"
	killcam.set("game", self)
	killcam.set("world", world)
	killcam.set("fx", fx)
	killcam.set("evo_fx", evo_fx)
	killcam.set("sfx", sfx)
	add_child(killcam)
	killcam.skip_pressed.connect(skip_respawn)
	weapons.fired.connect(func(_from: Vector3, to: Vector3, _idx: int) -> void: killcam.call("note_shot", player, to))
	weapons.heal_event.connect(_on_heal_event)
	weapons.hit_dealt.connect(func(target: Object, dmg: int, head: bool) -> void: killcam.call("record_dealt", target, dmg, head))


# ==============================================================================
# EMOTES
# ==============================================================================

func _ensure_body() -> void:
	if local_body != null and local_body.get("outfit") == local_outfit:
		return
	if local_body != null:
		local_body.queue_free()
	local_body = Soldier.new()
	player.add_child(local_body)
	local_body.setup(world, local_outfit, Color(1.0, 0.65, 0.25), local_gun)
	local_body.visible = false
	if _emote_cam == null:
		_emote_cam = Camera3D.new()
		_emote_cam.fov = 60.0
		player.add_child(_emote_cam)


func set_outfit(o: String) -> void:
	local_outfit = o
	if local_body != null:
		_ensure_body()


func is_emoting() -> bool:
	return _emote_t >= 0.0


func local_emote(emote_name: String) -> void:
	if not alive or mode == Mode.MENU or not player.is_on_floor():
		return
	if is_emoting():
		_end_emote()
		return
	_ensure_body()
	local_body.visible = true
	local_body.rotation = Vector3.ZERO
	_emote_len = local_body.play_emote(emote_name)
	if _emote_len <= 0.0:
		local_body.visible = false
		return
	_emote_t = 0.0
	_emote_orbit = 0.0
	player.set("frozen", true)
	weapons.set_alive(false)
	_emote_cam.current = true
	if is_networked():
		_net_emote.rpc(emote_name)


func _end_emote() -> void:
	if not is_emoting():
		return
	_emote_t = -1.0
	if local_body != null:
		local_body.stop_emote()
		local_body.visible = false
	if alive:
		player.set("frozen", false)
		weapons.set_alive(true)
		player.camera.current = true


func _update_emote(delta: float) -> void:
	if not is_emoting():
		return
	_emote_t += delta
	_emote_orbit += delta * 0.5
	# Third-person camera swinging around to the front of your soldier.
	var yaw := PI + sin(_emote_orbit) * 0.9
	var eye := Vector3(sin(yaw) * 3.0, 1.7, cos(yaw) * 3.0)
	_emote_cam.position = eye
	_emote_cam.look_at(player.global_position + Vector3(0, 1.0, 0), Vector3.UP)
	if _emote_t >= _emote_len or not alive:
		_end_emote()


@rpc("any_peer", "call_remote", "reliable")
func _net_emote(emote_name: String) -> void:
	var av := _get_avatar(multiplayer.get_remote_sender_id())
	if av != null:
		av.call("play_emote", emote_name)


func my_id() -> int:
	return multiplayer.get_unique_id() if is_networked() else 1


func is_networked() -> bool:
	return mode == Mode.HOST or mode == Mode.CLIENT


func is_local_alive() -> bool:
	return alive


# ==============================================================================
# STARTING / LEAVING
# ==============================================================================

func start_practice(difficulty_idx: int, bot_count: int, p_ffa: bool = false, p_map: String = "port") -> void:
	leave(false)
	_apply_map(p_map)
	mode = Mode.PRACTICE
	ffa = p_ffa
	kills = 0
	deaths = 0
	match_time = 0.0
	_match_over = false
	_ffa_over_t = -1.0
	difficulty = difficulty_idx
	for i in bot_count:
		var b := _spawn_bot(i, difficulty_idx, -1)
		b.global_position = spawn_points[(i * 5 + 3) % spawn_points.size()] + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
	mode_changed.emit(mode)
	_begin_lobby(LOBBY_BOTS)


func _spawn_bot(i: int, difficulty_idx: int, team: int) -> Node3D:
	var react: Array[float] = [1.0, 0.5, 0.25]
	var acc: Array[float] = [0.12, 0.26, 0.42]
	var dmg_min: Array[int] = [6, 9, 12]
	var dmg_max: Array[int] = [9, 13, 17]
	var sight: Array[float] = [30.0, 45.0, 60.0]
	var b := HostileBot.new()
	b.name = "Bot%d" % i
	b.bot_name = BOT_NAMES[i % BOT_NAMES.size()]
	b.match_node = self
	b.player = player
	b.fx = fx
	b.sfx = sfx
	b.world = world
	b.spawn_points = spawn_points
	b.reaction_time = react[difficulty_idx]
	b.accuracy = acc[difficulty_idx]
	b.damage_min = dmg_min[difficulty_idx]
	b.damage_max = dmg_max[difficulty_idx]
	b.view_range = sight[difficulty_idx]
	b.ffa = ffa
	b.team = team
	add_child(b)
	b.visible = false
	_bots.append(b)
	return b


# ==============================================================================
# BATTLE ROYALE
# ==============================================================================

## Switches deathmatch spawns between the port and Riftline Island.
func _apply_map(id: String) -> void:
	if _port_spawns.is_empty():
		_port_spawns = spawn_points.duplicate()
	map_id = id
	if id == "island":
		var mp := _ensure_br_map()
		var centre: Vector3 = BRMap.ORIGIN + Vector3(-45, 0, -40)
		var pts: Array[Vector3] = []
		for p: Vector3 in mp.get("drop_spots"):
			if p.distance_to(centre) < 78.0:
				pts.append(p)
		for p: Vector3 in mp.get("loot_spots"):
			if p.distance_to(centre) < 70.0 and p.y < 0.5 and pts.size() < 24:
				pts.append(Vector3(p.x, 0.1, p.z))
		spawn_points.assign(pts)
	elif id == "hope":
		var hm := _ensure_hope_map()
		spawn_points.assign(hm.get("spawn_spots"))
	else:
		spawn_points.assign(_port_spawns)


func map_centre() -> Vector3:
	if br != null or map_id == "island":
		return BRMap.ORIGIN + (Vector3(-45, 0, -40) if br == null else Vector3.ZERO)
	if map_id == "hope":
		return HopeMap.ORIGIN
	return Vector3.ZERO


## Half size of the deathmatch play area (x, z) around map_centre().
func map_half() -> Vector2:
	if br != null:
		return Vector2(170, 170)
	if map_id == "island":
		return Vector2(75, 75)
	if map_id == "hope":
		return Vector2(HopeMap.HALF_X - 1.5, HopeMap.HALF_Z - 1.5)
	return Vector2(50, 50)


func kill_limit() -> int:
	return DUEL_KILL_LIMIT if map_id == "hope" else KILL_LIMIT


func _ensure_hope_map() -> Node3D:
	var mp := world.get_node_or_null("HopeMap") as Node3D
	if mp == null:
		mp = HopeMap.new()
		mp.name = "HopeMap"
		mp.set("world", world)
		world.add_child(mp)
		mp.call("build")
	return mp


@rpc("authority", "call_remote", "reliable")
func _net_map(id: String) -> void:
	_apply_map(id)


func _ensure_br_map() -> Node3D:
	var mp := world.get_node_or_null("BRMap") as Node3D
	if mp == null:
		mp = BRMap.new()
		mp.name = "BRMap"
		mp.set("world", world)
		world.add_child(mp)
		mp.call("build")
	return mp


func _br_common(mp: Node3D, team_size: int, seed_val: int, lan: bool) -> void:
	if _port_spawns.is_empty():
		_port_spawns = spawn_points.duplicate()
	br = BRMode.new()
	br.name = "BR"
	add_child(br)
	br.call("setup", self, mp, team_size, seed_val, lan)
	mode_label = String(br.call("mode_name"))
	spawn_points.assign(mp.get("drop_spots"))
	armor = 0
	meds = 0
	br_drop = Vector3.INF
	_dead_peers.clear()
	pickups.call("place_br_loot", mp.get("loot_spots"), seed_val)
	weapons.call("set_br_loadout")
	hud_event.emit("meds", {})
	hud_event.emit("armor", {})


## Battle Royale vs bots. team_size 1 / 2 / 4; bots fill every team.
func start_br(difficulty_idx: int, team_size: int) -> void:
	leave(false)
	var mp := _ensure_br_map()
	mode = Mode.PRACTICE
	ffa = true
	difficulty = difficulty_idx
	kills = 0
	deaths = 0
	_match_over = false
	_br_common(mp, team_size, randi(), false)
	var nteams := BR_PLAYERS / team_size
	for t in nteams:
		br.call("add_team", t, "YOUR SQUAD" if t == 0 else "SQUAD %d" % (t + 1))
	br.set("my_team", 0)
	var drops: Array[Vector3] = spawn_points
	for i in BR_PLAYERS - 1:
		var team := (i + 1) / team_size
		var b := _spawn_bot(i, difficulty_idx, team)
		var base: Vector3 = drops[(team * 5 + 2) % drops.size()]
		if team == 0:
			base = drops[0]
		b.global_position = base + Vector3(randf_range(-4, 4), 0.2, randf_range(-4, 4))
		if team_size == 1:
			(br.get("teams") as Dictionary)[team]["name"] = String(b.get("bot_name"))
	mode_changed.emit(mode)
	_begin_lobby(LOBBY_BOTS + 6.0)


func _team_alive_offline(t: int) -> bool:
	if t == 0 and alive:
		return true
	for b in _bots:
		if int(b.get("team")) == t and not bool(b.call("is_dead")):
			return true
	return false


func _team_alive_lan(t: int) -> bool:
	for id: int in _peer_team.keys():
		if int(_peer_team[id]) == t and not _dead_peers.has(id) and roster.has(id):
			return true
	return false


func _br_check() -> void:
	if br == null:
		return
	br.call("check_teams", Callable(self, "_team_alive_lan" if is_networked() else "_team_alive_offline"))


func on_bot_zone_death(bot: Node) -> void:
	bot.set("deaths", int(bot.get("deaths")) + 1)
	_add_feed("THE ZONE", String(bot.get("bot_name")), "ZONE", false)
	_br_check()


## After you are knocked out: watch a living teammate if there is one.
func _br_after_local_death() -> void:
	_br_check()
	_respawn_t = -1.0
	var mate: Node3D = null
	if is_networked():
		for id: int in _peer_team.keys():
			if id != my_id() and int(_peer_team[id]) == int(br.get("my_team")) and not _dead_peers.has(id):
				mate = _get_avatar(id)
				break
	else:
		for b in _bots:
			if int(b.get("team")) == 0 and not bool(b.call("is_dead")):
				mate = b
				break
	if mate != null:
		var watch := func() -> void:
			if br != null and not alive and is_instance_valid(mate):
				killcam.call("stop")
				br.call("spectate", mate)
				hud_event.emit("spectate", {"name": String(mate.get("bot_name")) if mate.get("bot_name") != null else "TEAMMATE"})
		if bool(killcam.get("active")):
			# Watch the kill cam first, then your teammate.
			killcam.finished.connect(func() -> void: get_tree().create_timer(1.2).timeout.connect(watch), CONNECT_ONE_SHOT)
		else:
			get_tree().create_timer(2.5).timeout.connect(watch)


func add_armor(v: int) -> void:
	armor = maxi(armor, v)
	hud_event.emit("armor", {})
	if is_networked() and mode == Mode.CLIENT:
		_net_armor.rpc_id(1, armor)
	elif mode == Mode.HOST:
		_armor_srv[1] = armor


## Blood-crystal heal: plays the animation; the med kit is used up at the
## jab and health comes back while the crystal drains (45 HP). Shooting,
## reloading, switching or throwing cancels it (no med used before the jab).
func use_med() -> void:
	if meds <= 0 or not alive or health >= 100 or weapons.call("is_healing"):
		return
	weapons.call("start_heal")


var _heal_pending := 0

func _on_heal_event(kind: String, amount: int) -> void:
	match kind:
		"jab":
			meds = maxi(0, meds - 1)
			hud_event.emit("meds", {})
			hud_event.emit("heal", {"jab": true})
		"amount":
			if not alive:
				return
			if is_networked():
				_heal_pending += amount
				if _heal_pending >= 15:
					_send_heal()
			else:
				health = mini(100, health + amount)
				hud_event.emit("health", {"hp": health})
		"done", "cancel":
			_send_heal()
			hud_event.emit("heal", {"end": true})


func _send_heal() -> void:
	if _heal_pending <= 0 or not is_networked():
		_heal_pending = 0
		return
	if mode == Mode.HOST:
		_server_heal(1, _heal_pending)
	else:
		_net_heal.rpc_id(1, _heal_pending)
	_heal_pending = 0


@rpc("any_peer", "call_remote", "reliable")
func _net_armor(v: int) -> void:
	_armor_srv[multiplayer.get_remote_sender_id()] = v


@rpc("any_peer", "call_remote", "reliable")
func _net_heal(amount: int) -> void:
	_server_heal(multiplayer.get_remote_sender_id(), amount)


func _server_heal(id: int, amount: int) -> void:
	if mode != Mode.HOST or not bool(_alive_srv.get(id, false)):
		return
	_hp[id] = mini(100, int(_hp[id]) + amount)
	_net_health.rpc(id, int(_hp[id]), Vector3.ZERO)


@rpc("authority", "call_local", "reliable")
func _net_armor_set(peer: int, v: int) -> void:
	if peer == my_id():
		armor = v
		hud_event.emit("armor", {})


## LAN: the host runs the zone damage for every player.
func br_server_zone_tick(dmg: int) -> void:
	for id: int in roster.keys():
		if bool(_alive_srv.get(id, false)) and bool(br.call("outside", _position_of(id))):
			_server_apply_hit(id, id, dmg, false, "ZONE")


## Lobby map tap: where you want to land.
func choose_drop(p: Vector3) -> void:
	br_drop = p
	if mode == Mode.CLIENT:
		_net_drop_choice.rpc_id(1, p)
	elif mode == Mode.HOST:
		_drop_choice[1] = p


@rpc("any_peer", "call_remote", "reliable")
func _net_drop_choice(p: Vector3) -> void:
	_drop_choice[multiplayer.get_remote_sender_id()] = p


@rpc("authority", "call_local", "reliable")
func _net_br_start(seed_val: int, team_size: int, teams: Dictionary, team_names: Dictionary) -> void:
	var mp := _ensure_br_map()
	if br != null:
		br.queue_free()
	_br_common(mp, team_size, seed_val, true)
	_peer_team = teams
	for t: int in team_names.keys():
		br.call("add_team", t, String(team_names[t]))
	br.set("my_team", int(teams.get(my_id(), -1)))
	br.call("begin")
	for id: int in _avatars.keys():
		(_avatars[id] as Node).call("set_team_color", int(teams.get(id, -2)) == int(teams.get(my_id(), -1)))


# ---------------- loot sync (LAN) ----------------

func net_loot_take(uid: String) -> void:
	if uid != "":
		_net_loot_take.rpc(uid)


@rpc("any_peer", "call_remote", "reliable")
func _net_loot_take(uid: String) -> void:
	pickups.call("remove_uid", uid)


func net_loot_drop(id: String, pos: Vector3, ammo: int, reserve: int) -> void:
	_loot_n += 1
	_net_loot_drop.rpc("p%d_%d" % [my_id(), _loot_n], id, pos, ammo, reserve)


@rpc("any_peer", "call_local", "reliable")
func _net_loot_drop(uid: String, id: String, pos: Vector3, ammo: int, reserve: int) -> void:
	pickups.call("add_drop", uid, id, pos, ammo, reserve)


func host_br(team_size: int) -> String:
	var err := host_game()
	if err == "":
		lan_br_size = team_size
		mode_label = "BATTLE ROYALE  •  %s" % (["", "SOLO", "DUOS", "", "SQUADS"][team_size])
		hud_event.emit("lobby", {})
	return err


func host_game(p_map: String = "port") -> String:
	leave(false)
	_apply_map(p_map)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		return "Could not host (error %d). Is another game already running?" % err
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	_match_over = false
	roster = {1: {"name": local_name, "kills": 0, "deaths": 0, "outfit": local_outfit, "gun": local_gun, "evo": Evo.levels()}}
	_hp = {1: 100}
	_alive_srv = {1: true}
	var ips := Discovery.local_ips()
	host_ip = ips[0] if not ips.is_empty() else "?"
	discovery.start_broadcast(func() -> Array: return [local_name, roster.size(), PORT])
	_alive_srv = {1: false}
	mode_changed.emit(mode)
	_begin_lobby(LOBBY_LAN)
	hud_event.emit("roster", {})
	return ""


func join_game(ip: String) -> String:
	leave(false)
	_authed = false
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip.strip_edges(), PORT)
	if err != OK:
		return "Could not connect (error %d)" % err
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	host_ip = ip
	mode_changed.emit(mode)
	hud_event.emit("status", {"text": "Connecting to %s..." % ip})
	return ""


func leave(to_menu: bool = true) -> void:
	if killcam != null:
		killcam.call("clear")
	for b in _bots:
		if is_instance_valid(b):
			(b as Node).queue_free()
	_bots.clear()
	for id: int in _avatars.keys():
		(_avatars[id] as Node).queue_free()
	_avatars.clear()
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	discovery.stop()
	roster.clear()
	kill_feed.clear()
	_respawn_srv.clear()
	alive = false
	_respawn_t = -1.0
	_match_over = false
	in_lobby = false
	if br != null:
		br.call("stop_spectate")
		br.queue_free()
		br = null
		mode_label = ""
		player.set("fall_cap", 0.0)
		player.camera.current = true
		weapons.call("reset_loadout", local_gun)
		armor = 0
		meds = 0
	_apply_map("port")
	lan_br_size = 0
	_peer_team.clear()
	_dead_peers.clear()
	_drop_choice.clear()
	_armor_srv.clear()
	if pickups != null:
		pickups.call("clear_drops")
	_ffa_over_t = -1.0
	if to_menu:
		mode = Mode.MENU
		player.set("frozen", true)
		weapons.set_alive(false)
		mode_changed.emit(mode)


# ==============================================================================
# LOCAL PLAYER LIFE CYCLE
# ==============================================================================

func _pick_spawn(avoid: Array) -> Vector3:
	var best := spawn_points[randi() % spawn_points.size()]
	var best_score := -1.0
	for sp in spawn_points:
		var nearest := 999.0
		for a: Vector3 in avoid:
			nearest = minf(nearest, sp.distance_to(a))
		var score := nearest + randf() * 8.0
		if score > best_score:
			best_score = score
			best = sp
	return best


func _enemy_positions() -> Array:
	var out: Array = []
	for b in _bots:
		out.append((b as Node3D).global_position)
	for id: int in _avatars.keys():
		out.append((_avatars[id] as Node3D).global_position)
	return out


func _spawn_local(pos: Vector3) -> void:
	killcam.call("stop")
	in_lobby = false
	alive = true
	health = 100
	if br == null:
		meds = 2   # two blood-crystal heals per life outside Battle Royale
		hud_event.emit("meds", {})
	_since_damage = 10.0
	_respawn_t = -1.0
	player.global_position = pos
	player.velocity = Vector3.ZERO
	# Face the centre of the map.
	var to_c: Vector3 = map_centre() - pos
	if br != null:
		player.set("fall_cap", 7.0)
	player.set("_yaw_deg", rad_to_deg(atan2(-to_c.x, -to_c.z)))
	player.set("_pitch_deg", 0.0)
	player.call("_apply_look_rotation")
	player.set("frozen", false)
	player.camera_feel.extra_drop = 0.0
	player.camera_feel.extra_roll = 0.0
	player.camera.current = true
	if br == null:
		weapons.refill()
	weapons.set_alive(true)
	_death_fx_t = -1.0
	_protect_t = 1.5
	if pickups != null and br == null:
		pickups.call("place_world_items", spawn_points)
	hud_event.emit("spawn", {})
	hud_event.emit("health", {"hp": health})


func _local_die(killer: String, weapon: String, head: bool, killer_node: Node3D = null, killer_hp: int = -1) -> void:
	if not alive:
		return
	_end_emote()
	alive = false
	health = 0
	deaths += 1
	player.set("frozen", true)
	weapons.set_alive(false)
	_death_fx_t = 0.0
	if sfx != null:
		sfx.play("death", -2.0)
	hud_event.emit("health", {"hp": 0})
	hud_event.emit("died", {"killer": killer, "weapon": weapon, "head": head})
	var cam_on := bool(killcam.call("begin", killer_node, {"name": killer, "weapon": weapon, "head": head, "hp": killer_hp}))
	var by_player := killer_node != null
	_death_clock = 0.0
	respawn_wait = KILLCAM_RESPAWN if (cam_on or (is_networked() and by_player)) else RESPAWN_TIME
	if not is_networked():
		respawn_wait = KILLCAM_RESPAWN if cam_on else RESPAWN_TIME
		_respawn_t = respawn_wait
	elif not cam_on and by_player and br == null:
		# The host waits longer when someone killed you (kill cam); skip that wait.
		_request_respawn_in(RESPAWN_TIME)
	if br != null:
		_br_after_local_death()


## Seconds until you respawn (-1 when unknown or no respawn).
func respawn_left() -> float:
	if alive or br != null:
		return -1.0
	if not is_networked():
		return _respawn_t
	if mode == Mode.HOST:
		return float(_respawn_srv.get(1, -1.0))
	return maxf(0.0, respawn_wait - _death_clock)


## SKIP on the kill cam: respawn now instead of watching.
func skip_respawn() -> void:
	killcam.call("stop")
	if alive or br != null:
		return
	_request_respawn_in(0.3)


func _request_respawn_in(t: float) -> void:
	if not is_networked():
		_respawn_t = minf(_respawn_t, t)
	elif mode == Mode.HOST:
		if _respawn_srv.has(1):
			_respawn_srv[1] = minf(float(_respawn_srv[1]), t)
	else:
		respawn_wait = minf(respawn_wait, _death_clock + t)
		_net_respawn_in.rpc_id(1, t)


@rpc("any_peer", "call_remote", "reliable")
func _net_respawn_in(t: float) -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	if _respawn_srv.has(id):
		_respawn_srv[id] = minf(float(_respawn_srv[id]), maxf(0.2, t))


## Practice-mode damage (from hostile bots or your own grenade).
func damage_local(amount: int, from_pos: Vector3, attacker: String, weapon: String, head: bool, attacker_node: Node = null) -> void:
	if not alive or is_networked() or _match_over or _protect_t > 0.0:
		return
	if preload("res://game/util/admin.gd").cheat("god"):
		return
	var absorb := 0
	if armor > 0 and weapon != "ZONE":
		absorb = mini(armor, int(amount * 0.55))
		armor -= absorb
		amount -= absorb
		hud_event.emit("armor", {})
	if killcam != null:
		killcam.call("record_hit", attacker_node, amount, head, weapon, absorb)
	health = maxi(0, health - amount)
	_since_damage = 0.0
	_on_local_hurt(from_pos)
	if health <= 0:
		_add_feed(attacker, "YOU", weapon, head)
		var kn: Node3D = attacker_node as Node3D if attacker_node != null and is_instance_valid(attacker_node) else null
		_local_die(attacker, weapon, head, kn, int(kn.get("health")) if kn != null and kn.get("health") != null else -1)
		if attacker_node != null and is_instance_valid(attacker_node):
			attacker_node.set("kills", int(attacker_node.get("kills")) + 1)
			_check_ffa_win(attacker, int(attacker_node.get("kills")))


func _on_local_hurt(from_pos: Vector3) -> void:
	if sfx != null:
		sfx.play("hurt", -4.0, 0.1)
	player.camera_feel.add_recoil_kick(randf_range(-1.5, 1.5), randf_range(-1.5, 1.5), randf_range(-2.0, 2.0))
	hud_event.emit("health", {"hp": health})
	hud_event.emit("damage", {"from": from_pos})


func on_bot_killed(bot: Node, head: bool) -> void:
	kills += 1
	bot.set("deaths", int(bot.get("deaths")) + 1)
	# Evo guns: skin emblem in the kill feed (LV2+) and a themed loot crate
	# where the enemy fell (LV3+).
	var evo_lv := int(weapons.call("evo_level"))
	var cur: Dictionary = weapons.call("current")
	var gid := String((cur.get("def", {}) as Dictionary).get("id", ""))
	_add_feed("YOU", String(bot.get("bot_name")), String(weapons.call("short_name")), head, gid if evo_lv >= 2 else "")
	if evo_lv >= 3 and pickups != null and bot is Node3D:
		pickups.call("add_evo_crate", (bot as Node3D).global_position, gid)
	var was_over := _match_over
	_check_ffa_win("YOU", kills)
	if _match_over and not was_over and evo_lv >= 7 and bot is Node3D:
		var efx = weapons.get("evo_fx")
		if efx != null:
			efx.call("final_blow", (bot as Node3D).global_position + Vector3(0, 1.0, 0), gid)
	_br_check()


func on_bot_killed_by_bot(victim: Node, killer: Node, head: bool) -> void:
	victim.set("deaths", int(victim.get("deaths")) + 1)
	killer.set("kills", int(killer.get("kills")) + 1)
	_add_feed(String(killer.get("bot_name")), String(victim.get("bot_name")), String(killer.get("gun_name")), head)
	_check_ffa_win(String(killer.get("bot_name")), int(killer.get("kills")))
	_br_check()


# ==============================================================================
# FREE-FOR-ALL
# ==============================================================================

func time_left() -> float:
	return maxf(0.0, FFA_TIME - match_time)


func _check_ffa_win(who: String, score: int) -> void:
	if ffa and br == null and not _match_over and score >= kill_limit():
		_end_ffa(who)


func _end_ffa(winner: String) -> void:
	_match_over = true
	_ffa_over_t = 8.0
	player.set("frozen", true)
	weapons.set_alive(false)
	var rows := scoreboard()
	var place := 1
	for i in rows.size():
		if bool(rows[i]["me"]):
			place = i + 1
	hud_event.emit("match_over", {"winner": winner, "place": place, "players": rows.size()})


func _restart_ffa() -> void:
	_match_over = false
	_ffa_over_t = -1.0
	match_time = 0.0
	kills = 0
	deaths = 0
	kill_feed.clear()
	for b in _bots:
		b.set("kills", 0)
		b.set("deaths", 0)
		b.call("_respawn")
	_spawn_local(_pick_spawn(_enemy_positions()))
	weapons.set("grenades_left", 2)
	weapons.emit_signal("grenades_changed", 2)
	hud_event.emit("feed", {})


func _add_feed(killer: String, victim: String, weapon: String, head: bool, evo_gun: String = "") -> void:
	kill_feed.append({"killer": killer, "victim": victim, "weapon": weapon, "head": head, "t": 0.0, "evo": evo_gun})
	if kill_feed.size() > 5:
		kill_feed.pop_front()
	hud_event.emit("feed", {})


## Admin god mode in LAN games: the server must know, since it applies damage.
@rpc("any_peer", "call_remote", "reliable")
func _net_admin_god(on: bool) -> void:
	if mode == Mode.HOST:
		_god_srv[multiplayer.get_remote_sender_id()] = on


func _sync_admin_god(delta: float) -> void:
	_god_sync_t -= delta
	if _god_sync_t > 0.0 or not is_networked() or mode == Mode.HOST:
		return
	_god_sync_t = 1.0
	var on := Admin.cheat("god")
	if on != _god_sent:
		_god_sent = on
		_net_admin_god.rpc_id(1, on)


func _process(delta: float) -> void:
	_sync_admin_god(delta)
	var _pt := Time.get_ticks_usec()
	_process_body(delta)
	Prof.add("match", Time.get_ticks_usec() - _pt)


func _process_body(delta: float) -> void:
	_update_emote(delta)
	_update_lobby(delta)
	if in_lobby and mode == Mode.CLIENT:
		lobby_left = maxf(0.0, lobby_left - delta)
	_protect_t -= delta
	if not alive:
		_death_clock += delta
	for e in kill_feed:
		e["t"] = float(e["t"]) + delta
	# Death camera: drop and roll.
	if _death_fx_t >= 0.0:
		_death_fx_t += delta
		var k := clampf(_death_fx_t / 0.6, 0.0, 1.0)
		k = 1.0 - pow(1.0 - k, 3.0)
		player.camera_feel.extra_drop = 1.15 * k
		player.camera_feel.extra_roll = 35.0 * k
	if mode == Mode.PRACTICE and ffa and not in_lobby and br == null:
		if _match_over:
			_ffa_over_t -= delta
			if _ffa_over_t <= 0.0:
				_restart_ffa()
			return
		match_time += delta
		if match_time >= FFA_TIME:
			var rows := scoreboard()
			_end_ffa("YOU" if bool(rows[0]["me"]) else String(rows[0]["name"]))
			return
	if mode == Mode.PRACTICE:
		if alive and player.get("fall_cap") != null and float(player.get("fall_cap")) > 0.0 and player.is_on_floor() and _protect_t < 0.0:
			player.set("fall_cap", 0.0)
		if alive and br == null:
			_since_damage += delta
			if _since_damage > 5.0 and health < 100:
				health = mini(100, health + int(ceil(30.0 * delta)))
				hud_event.emit("health", {"hp": health})
			if weapons.get("grenades_left") < 2:
				_restock_t += delta
				if _restock_t > 20.0:
					_restock_t = 0.0
					weapons.set("grenades_left", int(weapons.get("grenades_left")) + 1)
					weapons.emit_signal("grenades_changed", int(weapons.get("grenades_left")))
		elif _respawn_t > 0.0:
			_respawn_t -= delta
			hud_event.emit("respawn_timer", {"t": _respawn_t})
			if _respawn_t <= 0.0:
				_spawn_local(_pick_spawn(_enemy_positions()))
	if is_networked():
		_send_t -= delta
		if _send_t <= 0.0 and alive:
			_send_t = 0.05
			_send_state()
		if mode == Mode.HOST:
			_server_tick(delta)


# ==============================================================================
# GRENADES
# ==============================================================================

func _on_local_grenade(from: Vector3, velocity: Vector3) -> void:
	_grenade_counter += 1
	var id := my_id() * 1000 + (_grenade_counter % 1000)
	grenades.throw(from, velocity, my_id(), true, id)
	if is_networked():
		_net_grenade_thrown.rpc(id, from, velocity)


func _on_grenade_exploded(pos: Vector3, owner_id: int, is_local: bool, grenade_id: int) -> void:
	if not is_local:
		return
	if is_networked():
		_net_grenade_exploded.rpc(grenade_id, pos)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	# Damage helper with line of sight.
	var dmg_at := func(target: Vector3, exclude: Array) -> int:
		var d := pos.distance_to(target)
		if d > GRENADE_RADIUS:
			return 0
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.2, target, 1, exclude)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			return 0
		return int(round(130.0 * pow(1.0 - d / GRENADE_RADIUS, 1.2)))
	# Self
	if alive:
		var self_dmg: int = dmg_at.call(player.global_position + Vector3.UP * 1.0, [player.get_rid()])
		if self_dmg > 0:
			if is_networked():
				report_hit(my_id(), self_dmg, false, "FRAG")
			else:
				damage_local(self_dmg, pos, "YOUR GRENADE", "FRAG", false)
	# Bots (practice)
	for b in _bots:
		var bot := b as Node3D
		var bd: int = dmg_at.call(bot.global_position + Vector3.UP * 1.0, [bot.get_rid()])
		if bd > 0:
			if killcam != null:
				killcam.call("record_dealt", bot, bd, false)
			bot.call("take_explosion", bd, pos)
	# Remote players
	for id: int in _avatars.keys():
		var av: Node3D = _avatars[id]
		if av.get("dead"):
			continue
		var ad: int = dmg_at.call(av.global_position + Vector3.UP * 1.0, [av.get_rid()])
		if ad > 0:
			if killcam != null:
				killcam.call("record_dealt", av, ad, false)
			report_hit(id, ad, false, "FRAG")
	# Range targets and training bots
	var sq := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = GRENADE_RADIUS
	sq.shape = sphere
	sq.transform = Transform3D(Basis.IDENTITY, pos)
	sq.collision_mask = 1
	var done := {}
	for r: Dictionary in space.intersect_shape(sq, 32):
		var c: Object = r.get("collider")
		if c == null or not c.has_meta("hit_target") or done.has(c):
			continue
		done[c] = true
		if c is RemoteAvatar or c is HostileBot:
			continue
		var t: Object = c.get_meta("hit_target")
		var cpos: Vector3 = (c as Node3D).global_position
		var dd := int(round(130.0 * pow(clampf(1.0 - pos.distance_to(cpos) / GRENADE_RADIUS, 0.0, 1.0), 1.2)))
		if dd > 0:
			var res: Dictionary = t.call("take_hit", dd, 1.0, cpos + Vector3.UP, Vector3.UP, 0)
			fx.damage_number(cpos + Vector3.UP * 1.6, int(res.get("damage", dd)), false)
	# Camera shake for the local player by distance.
	var dist: float = player.global_position.distance_to(pos)
	if dist < 25.0:
		var s := (1.0 - dist / 25.0) * 6.0
		player.camera_feel.add_recoil_kick(randf_range(-s, s), randf_range(-s, s), randf_range(-s, s))


# ==============================================================================
# NETWORKING: state streaming
# ==============================================================================

func _state_code(s: String) -> int:
	return ["IDLE", "WALK", "SPRINT", "TAC_SPRINT", "CROUCH", "SLIDE", "AIR", "MANTLE"].find(s)


func _send_state() -> void:
	var s: String = player.state_machine.get_state_name()
	_net_state.rpc(player.global_position, float(player.get("_yaw_deg")), float(player.get("_pitch_deg")),
		player.velocity, _state_code(s), int(weapons.get("cur")))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _net_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3, state: int, _weapon: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	var av := _get_avatar(id)
	if av != null and not bool(av.get("dead")):
		av.call("apply_state", pos, yaw, pitch, vel, state)


func _get_avatar(id: int) -> Node3D:
	if id == my_id() or id == 0:
		return null
	if _avatars.has(id):
		return _avatars[id]
	var av := RemoteAvatar.new()
	av.name = "Avatar%d" % id
	av.peer_id = id
	av.match_node = self
	av.world = world
	av.fx = fx
	av.sfx = sfx
	av.display_name = String(roster.get(id, {}).get("name", "Player"))
	av.outfit = String(roster.get(id, {}).get("outfit", "Urban"))
	av.gun = String(roster.get(id, {}).get("gun", "ar"))
	av.evo = roster.get(id, {}).get("evo", {}) as Dictionary
	av.evo_fx = evo_fx
	add_child(av)
	_avatars[id] = av
	if br != null:
		av.call("set_team_color", _peer_team.get(id, -2) == _peer_team.get(my_id(), -1))
	return av


func _on_local_fired(from: Vector3, to: Vector3, weapon_idx: int) -> void:
	if is_networked():
		_net_fired.rpc(from, to, weapon_idx)


@rpc("any_peer", "call_remote", "unreliable")
func _net_fired(from: Vector3, to: Vector3, _weapon_idx: int) -> void:
	var av := _get_avatar(multiplayer.get_remote_sender_id())
	if av != null:
		av.call("show_fire", from, to)
		killcam.call("note_shot", av, to)


@rpc("any_peer", "call_remote", "reliable")
func _net_grenade_thrown(id: int, from: Vector3, vel: Vector3) -> void:
	grenades.throw(from, vel, multiplayer.get_remote_sender_id(), false, id)


@rpc("any_peer", "call_remote", "reliable")
func _net_grenade_exploded(id: int, pos: Vector3) -> void:
	grenades.remote_explode(id, pos)


# ==============================================================================
# NETWORKING: connection lifecycle
# ==============================================================================

## You picked up a different gun: show it in your hands on everyone's screen.
func local_gun_changed(id: String) -> void:
	if local_body != null:
		local_body.call("set_gun", id)
	if is_networked():
		_net_gun.rpc(id)


@rpc("any_peer", "call_remote", "reliable")
func _net_gun(id: String) -> void:
	var av := _get_avatar(multiplayer.get_remote_sender_id())
	if av != null:
		av.call("set_gun", id)


## Identifies this build's network protocol: every RPC's name and argument
## count. Any change to them changes the id, so old and new builds can't mix.
static var _proto := ""

func net_protocol() -> String:
	if _proto != "":
		return _proto
	var s: Script = get_script()
	var cfg: Dictionary = s.get_rpc_config()
	var parts: Array[String] = []
	for m: Dictionary in s.get_script_method_list():
		if cfg.has(StringName(m["name"])):
			parts.append("%s/%d" % [m["name"], (m["args"] as Array).size()])
	parts.sort()
	_proto = "%s-%08x" % [String(ProjectSettings.get_setting("application/config/version", "?")), hash(",".join(parts))]
	return _proto


func _on_peer_authenticating(id: int) -> void:
	(multiplayer as SceneMultiplayer).send_auth(id, net_protocol().to_utf8_buffer())


func _on_auth(id: int, data: PackedByteArray) -> void:
	var sm := multiplayer as SceneMultiplayer
	var theirs := data.get_string_from_utf8()
	if theirs == net_protocol():
		sm.complete_auth(id)
		_authed = true
		return
	_auth_mismatch = theirs
	# Not from inside the network callback (closing the peer there crashes).
	sm.disconnect_peer.call_deferred(id)


var _auth_mismatch := ""
var _authed := false

func _on_auth_failed(id: int) -> void:
	_auth_failed_later.call_deferred(id)


func _auth_failed_later(_id: int) -> void:
	var msg := "A player with a different RIFTLINE version tried to join. Everyone needs the same APK." if mode == Mode.HOST \
		else "The host has a different RIFTLINE version (yours: %s, host: %s). Install the same APK on both devices." % [net_protocol(), _auth_mismatch if _auth_mismatch != "" else "a different build"]
	_auth_mismatch = ""
	if mode == Mode.HOST:
		hud_event.emit("status", {"text": msg})
	else:
		leave(true)
		hud_event.emit("error", {"text": msg})


func _on_connected() -> void:
	hud_event.emit("status", {"text": "Connected"})
	_net_hello.rpc_id(1, local_name, local_outfit, local_gun, Evo.levels())


func _on_connection_failed() -> void:
	leave(true)
	hud_event.emit("error", {"text": "Could not reach the host. Same Wi-Fi? Correct IP?"})


func _on_server_disconnected() -> void:
	if not _authed:
		return   # rejected during the version check: that message says why
	leave(true)
	hud_event.emit("error", {"text": "The host ended the game."})


func _on_peer_connected(_id: int) -> void:
	pass


func _on_peer_disconnected(id: int) -> void:
	if br != null:
		_dead_peers[id] = true
		call_deferred("_br_check")
	if _avatars.has(id):
		(_avatars[id] as Node).queue_free()
		_avatars.erase(id)
	if mode == Mode.HOST and roster.has(id):
		var n := String(roster[id]["name"])
		roster.erase(id)
		_hp.erase(id)
		_alive_srv.erase(id)
		_respawn_srv.erase(id)
		_net_roster.rpc(roster)
		_net_notice.rpc("%s left" % n)


@rpc("any_peer", "call_remote", "reliable")
func _net_hello(player_name: String, outfit_name: String = "Urban", gun: String = "ar", evo: Dictionary = {}) -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	var clean := player_name.strip_edges().left(16)
	if clean == "":
		clean = "Player%d" % (id % 1000)
	roster[id] = {"name": clean, "kills": 0, "deaths": 0, "outfit": outfit_name, "gun": gun, "evo": evo}
	_hp[id] = 100
	if map_id != "port":
		_net_map.rpc_id(id, map_id)
	_net_roster.rpc(roster)
	_net_notice.rpc("%s joined" % clean)
	if in_lobby:
		_alive_srv[id] = false
		_net_lobby.rpc_id(id, lobby_left, _lobby_len)
		return
	if br != null:
		# Battle Royale already running: join as a spectator.
		_alive_srv[id] = false
		_dead_peers[id] = true
		_net_br_start.rpc_id(id, _br_seed, lan_br_size, _peer_team, _br_names)
		return
	_alive_srv[id] = true
	# Tell the newcomer about everyone's current life state, then spawn them.
	for pid: int in _alive_srv.keys():
		if pid != id and not bool(_alive_srv[pid]):
			_net_died.rpc_id(id, pid, 0, "", false, Vector3.ZERO, -1)
	_net_respawned.rpc(id, _pick_spawn(_all_positions_except(id)))


## Your Evo levels changed (upgrade, level-up, switch): tell everyone.
func local_evo_changed() -> void:
	if not is_networked():
		return
	if mode == Mode.HOST:
		if roster.has(1):
			roster[1]["evo"] = Evo.levels()
			_net_roster.rpc(roster)
	else:
		_net_evo.rpc_id(1, Evo.levels())


@rpc("any_peer", "call_remote", "reliable")
func _net_evo(levels: Dictionary) -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	if roster.has(id):
		roster[id]["evo"] = levels
		_net_roster.rpc(roster)


@rpc("authority", "call_local", "reliable")
func _net_roster(data: Dictionary) -> void:
	roster = data
	for id: int in _avatars.keys():
		if roster.has(id):
			(_avatars[id] as Node).call("set_display_name", String(roster[id]["name"]))
			(_avatars[id] as Node).call("set_outfit", String(roster[id].get("outfit", "Urban")))
			(_avatars[id] as Node).call("set_evo", roster[id].get("evo", {}) as Dictionary)
	hud_event.emit("roster", {})


@rpc("authority", "call_local", "reliable")
func _net_notice(text: String) -> void:
	hud_event.emit("status", {"text": text})


# ==============================================================================
# NETWORKING: damage, deaths, respawns (host is authoritative)
# ==============================================================================

## Called when this device's bullet / grenade hits a networked player.
func report_hit(victim: int, dmg: int, head: bool, weapon: String = "") -> void:
	if not is_networked():
		return
	var w := weapon if weapon != "" else String(weapons.call("short_name"))
	if mode == Mode.HOST:
		_server_apply_hit(1, victim, dmg, head, w)
	else:
		_net_report_hit.rpc_id(1, victim, dmg, head, w)


@rpc("any_peer", "call_remote", "reliable")
func _net_report_hit(victim: int, dmg: int, head: bool, weapon: String) -> void:
	if mode != Mode.HOST:
		return
	_server_apply_hit(multiplayer.get_remote_sender_id(), victim, dmg, head, weapon)


func _position_of(id: int) -> Vector3:
	if id == 1 and mode == Mode.HOST:
		return player.global_position
	if _avatars.has(id):
		return (_avatars[id] as Node3D).global_position
	return Vector3.ZERO


func _all_positions_except(id: int) -> Array:
	var out: Array = []
	for pid: int in _alive_srv.keys():
		if pid != id and bool(_alive_srv[pid]):
			out.append(_position_of(pid))
	return out


func _server_apply_hit(attacker: int, victim: int, dmg: int, head: bool, weapon: String) -> void:
	if _match_over or not _hp.has(victim) or not bool(_alive_srv.get(victim, false)):
		return
	if attacker != victim and not bool(_alive_srv.get(attacker, false)):
		return
	# Admin: god mode (the victim told us) and one-shot kills (huge damage).
	if bool(_god_srv.get(victim, false)) or (victim == my_id() and Admin.cheat("god")):
		return
	var admin_shot := dmg >= 9999
	dmg = clampi(dmg, 0, 200) if not admin_shot else 9999
	if br != null and attacker != victim and _peer_team.get(attacker, -1) == _peer_team.get(victim, -2):
		return
	var absorb := 0
	if br != null and weapon != "ZONE" and int(_armor_srv.get(victim, 0)) > 0 and not admin_shot:
		absorb = mini(int(_armor_srv[victim]), int(dmg * 0.55))
		_armor_srv[victim] = int(_armor_srv[victim]) - absorb
		dmg -= absorb
		_net_armor_set.rpc(victim, int(_armor_srv[victim]))
	var hp: int = int(_hp[victim]) - dmg
	_hp[victim] = hp
	_last_dmg_srv[victim] = 0.0
	var a_arm := int(_armor_srv.get(attacker, -1)) if (br != null and attacker != victim) else -1
	if victim == my_id():
		_net_hit_log(attacker, dmg, head, weapon, absorb, a_arm)
	else:
		_net_hit_log.rpc_id(victim, attacker, dmg, head, weapon, absorb, a_arm)
	_net_health.rpc(victim, maxi(hp, 0), _position_of(attacker) + Vector3.UP * 1.5)
	if hp <= 0:
		_alive_srv[victim] = false
		if br == null:
			_respawn_srv[victim] = KILLCAM_RESPAWN if (attacker != victim and weapon != "ZONE") else RESPAWN_TIME
		if roster.has(victim):
			roster[victim]["deaths"] = int(roster[victim]["deaths"]) + 1
		if attacker != victim and roster.has(attacker):
			roster[attacker]["kills"] = int(roster[attacker]["kills"]) + 1
		var dir := (_position_of(victim) - _position_of(attacker))
		dir.y = 0.0
		var impulse := dir.normalized() * (9.0 if weapon == "FRAG" else 5.0) + Vector3(0, 2.5, 0)
		_net_died.rpc(victim, attacker, weapon, head, impulse, int(_hp.get(attacker, -1)) if attacker != victim else -1)
		_net_roster.rpc(roster)
		if br == null and attacker != victim and roster.has(attacker) and int(roster[attacker]["kills"]) >= kill_limit():
			_match_over = true
			_net_match_over.rpc(String(roster[attacker]["name"]))
			get_tree().create_timer(8.0).timeout.connect(_server_restart_match)


@rpc("authority", "call_local", "reliable")
func _net_hit_log(attacker: int, dmg: int, head: bool, weapon: String, absorb: int, attacker_armor: int) -> void:
	if killcam == null:
		return
	var kav: Node3D = _get_avatar(attacker) if attacker != my_id() and attacker != 0 else null
	killcam.call("record_hit", kav, dmg, head, weapon, absorb, attacker_armor)


@rpc("authority", "call_local", "reliable")
func _net_health(peer: int, hp: int, from_pos: Vector3) -> void:
	if peer != my_id():
		return
	var lower := hp < health
	health = hp
	if lower and hp > 0:
		_on_local_hurt(from_pos)
	else:
		hud_event.emit("health", {"hp": health})


@rpc("authority", "call_local", "reliable")
func _net_died(victim: int, killer: int, weapon: String, head: bool, impulse: Vector3, killer_hp: int) -> void:
	var kname := "YOU" if killer == my_id() else String(roster.get(killer, {}).get("name", "?"))
	var vname := "YOU" if victim == my_id() else String(roster.get(victim, {}).get("name", "?"))
	var wname: String = weapon
	if impulse != Vector3.ZERO or killer != 0:
		_add_feed(kname if killer != victim else vname, vname if killer != victim else "(self)", wname, head)
	if br != null:
		_dead_peers[victim] = true
	if victim == my_id():
		var kav: Node3D = _get_avatar(killer) if (killer != victim and killer != 0) else null
		_local_die(kname if killer != victim else ("THE ZONE" if weapon == "ZONE" else "YOURSELF"), wname, head, kav, killer_hp)
	else:
		var av := _get_avatar(victim)
		if av != null:
			av.call("die", impulse, head)
		if killer == my_id():
			kills += 1
			if av != null:
				weapons.call("evo_kill", av.global_position + Vector3(0, 1.0, 0), head)
			weapons.emit_signal("hit_confirmed", true, head)
			if sfx != null:
				sfx.play("kill", -3.0)
	if br != null and victim != my_id():
		_br_check()


@rpc("authority", "call_local", "reliable")
func _net_respawned(peer: int, pos: Vector3) -> void:
	if peer == my_id():
		_spawn_local(pos)
	else:
		var av := _get_avatar(peer)
		if av != null:
			av.call("respawn", pos)


@rpc("authority", "call_local", "reliable")
func _net_match_over(winner: String) -> void:
	hud_event.emit("match_over", {"winner": winner})


func _server_restart_match() -> void:
	if mode != Mode.HOST:
		return
	_match_over = false
	for id: int in roster.keys():
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
	_net_roster.rpc(roster)
	for id: int in _hp.keys():
		_hp[id] = 100
		_alive_srv[id] = true
		_net_health.rpc(id, 100, Vector3.ZERO)
		_net_respawned.rpc(id, _pick_spawn(_all_positions_except(id)))
	_respawn_srv.clear()


func _server_tick(delta: float) -> void:
	if in_lobby:
		_lobby_sync_t -= delta
		if _lobby_sync_t <= 0.0:
			_lobby_sync_t = 1.0
			_net_lobby.rpc(lobby_left, _lobby_len)
		if lobby_left <= 0.0:
			_server_begin()
		return
	for id: int in _respawn_srv.keys():
		var t: float = float(_respawn_srv[id]) - delta
		_respawn_srv[id] = t
		if t <= 0.0:
			_respawn_srv.erase(id)
			if _hp.has(id):
				_hp[id] = 100
				_alive_srv[id] = true
				_last_dmg_srv[id] = 10.0
				_net_respawned.rpc(id, _pick_spawn(_all_positions_except(id)))
				_net_health.rpc(id, 100, Vector3.ZERO)
	# Health regeneration after 5 s without damage.
	for id: int in _last_dmg_srv.keys():
		_last_dmg_srv[id] = float(_last_dmg_srv[id]) + delta
	_regen_t -= delta
	if _regen_t <= 0.0:
		_regen_t = 0.5
		for id: int in _hp.keys():
			if br == null and bool(_alive_srv.get(id, false)) and int(_hp[id]) < 100 and float(_last_dmg_srv.get(id, 10.0)) > 5.0:
				_hp[id] = mini(100, int(_hp[id]) + 15)
				_net_health.rpc(id, int(_hp[id]), Vector3.ZERO)
	# Respawn timer display for the host's own player
	if not alive and _respawn_srv.has(1):
		hud_event.emit("respawn_timer", {"t": float(_respawn_srv[1])})


# ==============================================================================
# LOBBY
# ==============================================================================

func _begin_lobby(default_len: float) -> void:
	_lobby_len = default_len if lobby_time_override < 0.0 else lobby_time_override
	lobby_left = _lobby_len
	in_lobby = true
	alive = false
	player.set("frozen", true)
	weapons.set_alive(false)
	var p: Vector3 = spawn_points[0]
	player.global_position = p
	hud_event.emit("lobby", {})
	if _lobby_len <= 0.0:
		lobby_left = 0.0
		if mode == Mode.HOST:
			_server_begin()
		else:
			_start_local_match()


func _update_lobby(delta: float) -> void:
	if not in_lobby:
		return
	lobby_left = maxf(0.0, lobby_left - delta)
	if mode == Mode.PRACTICE:
		# Bots trickle in during the countdown.
		var shown := clampf((_lobby_len - lobby_left) / maxf(0.5, _lobby_len - 2.0), 0.0, 1.0)
		for i in _bots.size():
			var b := _bots[i] as Node3D
			if not b.visible and float(i + 1) / float(_bots.size()) <= shown + 0.001:
				b.visible = true
				hud_event.emit("lobby", {})
		if lobby_left <= 0.0:
			_start_local_match()


func _start_local_match() -> void:
	in_lobby = false
	for b in _bots:
		(b as Node3D).visible = true
	match_time = 0.0
	kills = 0
	deaths = 0
	kill_feed.clear()
	hud_event.emit("lobby_end", {})
	if br != null:
		br.call("begin")
		var land: Vector3 = br_drop if br_drop != Vector3.INF else spawn_points[randi() % spawn_points.size()]
		_spawn_local(land + Vector3(0, 55, 0))
		return
	_spawn_local(_pick_spawn(_enemy_positions()))


## Host: START NOW button.
func start_now() -> void:
	if in_lobby and (mode == Mode.HOST or mode == Mode.PRACTICE):
		lobby_left = 0.0


func _server_begin() -> void:
	in_lobby = false
	if lan_br_size > 0:
		_server_begin_br()
		return
	_net_lobby.rpc(-1.0, 0.0)
	for id: int in roster.keys():
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
		_hp[id] = 100
		_alive_srv[id] = true
	_net_roster.rpc(roster)
	var taken: Array = []
	for id: int in roster.keys():
		var sp := _pick_spawn(taken)
		taken.append(sp)
		_net_respawned.rpc(id, sp)


func _server_begin_br() -> void:
	var ids: Array = roster.keys()
	ids.sort()
	var teams := {}
	var names := {}
	for i in ids.size():
		var t: int = i / lan_br_size
		teams[ids[i]] = t
		if lan_br_size == 1:
			names[t] = String(roster[ids[i]]["name"])
		else:
			names[t] = "SQUAD %d" % (t + 1)
	_net_lobby.rpc(-1.0, 0.0)
	_br_seed = randi()
	_br_names = names
	_net_br_start.rpc(_br_seed, lan_br_size, teams, names)
	var mp := _ensure_br_map()
	var drops: Array = mp.get("drop_spots")
	for id: int in ids:
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
		_hp[id] = 100
		_alive_srv[id] = true
		_armor_srv[id] = 0
		var land: Vector3 = _drop_choice.get(id, drops[(int(teams[id]) * 5 + randi() % 3) % drops.size()])
		_net_respawned.rpc(id, land + Vector3(randf_range(-3, 3), 55, randf_range(-3, 3)))
	_net_roster.rpc(roster)


@rpc("authority", "call_local", "reliable")
func _net_lobby(left: float, total: float) -> void:
	if mode == Mode.HOST:
		if left < 0.0:
			hud_event.emit("lobby_end", {})
		return
	if left < 0.0:
		in_lobby = false
		hud_event.emit("lobby_end", {})
		return
	if not in_lobby:
		in_lobby = true
		alive = false
		player.set("frozen", true)
		weapons.set_alive(false)
	lobby_left = left
	_lobby_len = total
	hud_event.emit("lobby", {})


func lobby_names() -> Array:
	var out: Array = []
	if mode == Mode.PRACTICE:
		out.append(local_name)
		for b in _bots:
			if (b as Node3D).visible:
				out.append(String(b.get("bot_name")))
	else:
		for id: int in roster.keys():
			out.append(String(roster[id]["name"]))
	return out


func scoreboard() -> Array:
	var rows: Array = []
	if mode == Mode.PRACTICE:
		rows.append({"name": local_name, "kills": kills, "deaths": deaths, "me": true})
		if ffa:
			for b in _bots:
				rows.append({"name": String(b.get("bot_name")), "kills": int(b.get("kills")), "deaths": int(b.get("deaths")), "me": false})
			rows.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
				if int(a["kills"]) != int(c["kills"]):
					return int(a["kills"]) > int(c["kills"])
				return int(a["deaths"]) < int(c["deaths"]))
		return rows
	for id: int in roster.keys():
		var r: Dictionary = roster[id]
		rows.append({"name": r["name"], "kills": r["kills"], "deaths": r["deaths"], "me": id == my_id()})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["kills"]) > int(b["kills"]))
	return rows
