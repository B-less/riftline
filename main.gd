extends Node3D

const PortWorldScript := preload("res://game/port_world.gd")
const SfxScript := preload("res://game/audio/sfx.gd")
const FxScript := preload("res://game/fx/fx.gd")
const RangeScript := preload("res://game/range/shooting_range.gd")
const WeaponSystemScript := preload("res://game/weapons/weapon_system.gd")
const GrenadesScript := preload("res://game/combat/grenades.gd")
const MatchScript := preload("res://game/net/match.gd")
const MenuScript := preload("res://game/ui/main_menu.gd")
const EvoFxScript := preload("res://game/evo/evo_fx.gd")
const Evo := preload("res://game/evo/evo.gd")
const Prof := preload("res://game/util/prof.gd")
const EvoScopeView := preload("res://game/evo/evo_scope_view.gd")

var player: PlayerController
var touch_hud: TouchHUD
var world: PortWorldScript
var sfx: SfxScript
var fx: FxScript
var evo_fx: EvoFxScript
var shooting_range: RangeScript
var weapons: WeaponSystemScript
var grenades: GrenadesScript
var game: MatchScript
var menu: MenuScript

var _loading: CanvasLayer
var _loading_bar: ProgressBar
var _loading_label: Label

const UITheme := preload("res://game/ui/ui_theme.gd")

func _ready() -> void:
	# The on-disk shader cache crashed some phone drivers (PowerVR GE8300) on
	# the next launch. It is off now; delete any cache an older build left.
	_remove_dir("user://shader_cache")
	# One look for every screen (menu, HUD, panels).
	get_tree().root.theme = UITheme.get_theme()
	# Show a loading screen immediately, then build the game over several frames
	# so the phone never sits on a black screen.
	_build_loading_screen()
	var steps: Array = [
		["Building the port...", _setup_world],
		["Spawning player...", _setup_player],
		["Loading weapons and effects...", _setup_systems],
		["Preparing HUD...", _setup_hud],
		["Starting...", _setup_menu],
	]
	for i in steps.size():
		var step: Array = steps[i]
		_loading_label.text = String(step[0])
		_loading_bar.value = float(i) / steps.size() * 100.0
		await get_tree().process_frame
		await get_tree().process_frame
		if step[1] == _setup_menu:
			# Compile effect shaders now, before anything can start a match.
			_loading_label.text = "Preparing effects..."
			await _warmup_effects()
			_loading_label.text = String(step[0])
		(step[1] as Callable).call()
	_loading_bar.value = 100.0
	await get_tree().process_frame
	var tw := create_tween()
	tw.tween_property(_loading.get_node("Root"), "modulate:a", 0.0, 0.4)
	tw.tween_callback(_loading.queue_free)

## Draws every effect once behind the loading screen so the GPU compiles its
## shaders now. Without this the first grenade blast / shot freezes the game
## on phone GPUs (they compile shaders very slowly).
func _warmup_effects() -> void:
	var cam: Camera3D = player.camera
	cam.current = true
	weapons.set_alive(true)
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var p := cam.global_position + fwd * 6.0
	p.y = 0.3
	var saved_sfx: Node = fx.sfx
	fx.sfx = null
	fx.warming = true
	var sol: Node3D = load("res://game/actors/soldier.gd").new()
	add_child(sol)
	sol.call("setup", world, "Urban", Color(0.9, 0.15, 0.1), "ak")
	sol.global_position = p + fwd * 1.5
	var nade: Node3D = grenades.make_visual()
	add_child(nade)
	nade.global_position = cam.global_position + fwd * 1.0 + Vector3(0, -0.25, 0)
	fx.explosion(p)
	for surf in ["concrete", "metal", "wood", "flesh"]:
		fx.impact(p + Vector3(randf_range(-1, 1), 0.6, 0), -fwd, surf)
	fx.tracer(cam.global_position + Vector3(0.2, -0.2, 0), p + Vector3(0, 1, 0))
	var fl: OmniLight3D = weapons.get("_flash_light")
	if fl != null:
		fl.visible = true
	var evo_show := _warmup_evo(cam, p, fwd)
	for i in 8:
		await get_tree().process_frame
	evo_show.queue_free()
	evo_fx.sfx = sfx
	evo_fx.clear()
	if fl != null:
		fl.visible = false
	fx.warming = false
	fx.sfx = saved_sfx
	sol.queue_free()
	nade.queue_free()
	for d in fx.get("_decals"):
		(d as Node3D).visible = false
	weapons.set_alive(false)


func _remove_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


## Evo guns and skins use their own shaders (skin glow, livery paint, lava,
## polished kit metal, crystals, reticles, particles). Draw one of each behind
## the loading screen so none of them compiles mid-match.
func _warmup_evo(cam: Camera3D, p: Vector3, fwd: Vector3) -> Node3D:
	var EvoKit := preload("res://game/evo/evo_kit.gd")
	var Catalog := preload("res://game/weapons/gun_catalog.gd")
	var show := Node3D.new()
	add_child(show)
	var right := fwd.cross(Vector3.UP).normalized()
	var guns := ["ar", "ak", "smg", "sniper", "dmr"]
	for i in guns.size():
		var gid: String = guns[i]
		var glb: Node3D = load("res://assets/guns/%s.glb" % (Catalog.GUNS[gid] as Dictionary)["model"]).instantiate()
		show.add_child(glb)
		glb.global_position = cam.global_position + fwd * 2.2 + right * (float(i) - 2.0) * 0.45 + Vector3(0, -0.2, 0)
		var mi: MeshInstance3D = glb.find_children("*", "MeshInstance3D", true, false)[0]
		if gid == "dmr":
			# Molten Lava camo and its sight.
			var lm := ShaderMaterial.new()
			lm.shader = preload("res://game/evo/lava_skin.gdshader")
			mi.material_overlay = lm
			EvoKit.build_skin_optic("lava", glb, "red_dot")
		else:
			# LV7 on one gun (paint + glow + full kit), LV3 on the others (glow only).
			var lv := 7 if i % 2 == 0 else 3
			EvoFxScript.apply_skin(mi, gid, lv)
			EvoKit.build(gid, lv, glb, null, "scope" if gid == "sniper" else "red_dot")
	evo_fx.sfx = null
	evo_fx.kill(p + Vector3(0, 1.0, 0), "ar", 7, true)
	evo_fx.tracer(cam.global_position + Vector3(0.2, -0.2, 0), p + Vector3(0, 1, 0), "ak")
	evo_fx.impact(p + Vector3(0, 0.5, 0), -fwd, "smg")
	evo_fx.flare(p + Vector3(0, 0.8, 0), Vector3.UP, "sniper", true)
	var trail := EvoFxScript.make_trail("ak", 0.6)
	show.add_child(trail)
	trail.global_position = cam.global_position + fwd * 2.0
	return show


func _build_loading_screen() -> void:
	_loading = CanvasLayer.new()
	_loading.layer = 100
	add_child(_loading)
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.045, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -220.0
	box.offset_right = 220.0
	box.offset_top = -70.0
	box.offset_bottom = 70.0
	box.add_theme_constant_override("separation", 14)
	root.add_child(box)
	var title := Label.new()
	title.text = "RIFTLINE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	box.add_child(title)
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 10)
	_loading_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.65, 0.25)
	fill.set_corner_radius_all(4)
	var bgs := StyleBoxFlat.new()
	bgs.bg_color = Color(0.15, 0.16, 0.2)
	bgs.set_corner_radius_all(4)
	_loading_bar.add_theme_stylebox_override("fill", fill)
	_loading_bar.add_theme_stylebox_override("background", bgs)
	box.add_child(_loading_bar)
	_loading_label = Label.new()
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_label.add_theme_color_override("font_color", Color(0.7, 0.73, 0.78))
	box.add_child(_loading_label)
	var ver := Label.new()
	ver.text = "v%s  •  %s" % [ProjectSettings.get_setting("application/config/version", "?"), RenderingServer.get_video_adapter_name()]
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -400.0
	ver.offset_top = -34.0
	ver.offset_right = -14.0
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.add_theme_color_override("font_color", Color(0.45, 0.47, 0.52))
	root.add_child(ver)

func _setup_menu() -> void:
	menu = MenuScript.new()
	menu.name = "Menu"
	menu.discovery = game.discovery
	menu.world = world
	add_child(menu)
	game.local_outfit = menu.outfit
	game.local_gun = menu.primary
	weapons.set_camo(menu.camo)
	weapons.set_outfit(menu.outfit)
	weapons.set_guns(menu.guns)
	menu.primary_changed.connect(func(g: String) -> void:
		game.local_gun = g
	)
	menu.guns_changed.connect(func(list: Array) -> void:
		weapons.set_guns(list)
	)
	# Your character (and other players' view of you) holds what you hold:
	# the gun you switched to, the pistol, or the knife.
	weapons.weapon_changed.connect(func(_n: String) -> void:
		if not weapons.weapons.is_empty():
			game.local_gun_changed(String(weapons.current()["def"]["id"]))
	)
	menu.evo_changed.connect(func() -> void:
		weapons.refresh_evo()
		game.local_evo_changed()
	)
	menu.loadout_changed.connect(func(o: String, c: String) -> void:
		game.set_outfit(o)
		weapons.set_outfit(o)
		weapons.set_camo(c)
	)
	menu.practice_requested.connect(func(d: int, n: int, ffa: bool, map: String) -> void:
		game.local_name = menu.player_name()
		_enter_game()
		game.start_practice(d, n, ffa, map)
		if map == "hope":
			touch_hud.toast("HOPELITE  •  1V1 DUEL  •  First to %d kills" % game.kill_limit() if ffa else "HOPELITE  •  1V1 DUEL", 4.0)
		elif ffa:
			touch_hud.toast("FREE-FOR-ALL  •  First to %d kills wins" % game.kill_limit(), 4.0)
	)
	menu.br_requested.connect(func(d: int, ts: int) -> void:
		game.local_name = menu.player_name()
		_enter_game()
		game.start_br(d, ts)
	)
	menu.host_br_requested.connect(func(ts: int) -> void:
		game.local_name = menu.player_name()
		var err: String = game.host_br(ts)
		if err != "":
			menu.set_status(err)
			return
		_enter_game()
		touch_hud.toast("HOSTING BATTLE ROYALE  •  Friends join: %s" % game.host_ip, 8.0)
	)
	menu.host_requested.connect(func(map: String) -> void:
		game.local_name = menu.player_name()
		var err: String = game.host_game(map)
		if err != "":
			menu.set_status(err)
			return
		_enter_game()
		touch_hud.toast("HOSTING  •  Friends join: %s" % game.host_ip, 8.0)
	)
	menu.join_requested.connect(func(ip: String) -> void:
		game.local_name = menu.player_name()
		var err := game.join_game(ip)
		if err != "":
			menu.set_status(err)
			return
		_enter_game()
	)
	# Kill cam takes over the screen: hide the touch controls while it runs.
	game.killcam.active_changed.connect(func(on: bool) -> void:
		touch_hud.release_all_touches()
		touch_hud.visible = (not on) and game.mode != MatchScript.Mode.MENU and not menu.visible
	)
	game.mode_changed.connect(func(m: int) -> void:
		if m == MatchScript.Mode.MENU:
			touch_hud.visible = false
			menu.open(self)
	)
	game.hud_event.connect(func(kind: String, data: Dictionary) -> void:
		if kind == "error":
			menu.set_status(String(data.get("text", "")))
		# XP: kills, wins and good placements level up your profile.
		elif kind == "feed" and not game.kill_feed.is_empty():
			var e: Dictionary = game.kill_feed.back()
			if String(e["killer"]) == "YOU" and float(e["t"]) < 0.05:
				menu.add_xp(150 if bool(e["head"]) else 100)
				_evo_kill_xp(bool(e["head"]))
		elif kind == "match_over":
			var won := String(data.get("winner", "")) == "YOU"
			if won:
				menu.add_xp(500)
			Evo.add_tokens(15 if won else 5)
		elif kind == "br_result":
			menu.add_xp(1000 if bool(data.get("win", false)) else maxi(0, 400 - int(data.get("place", 12)) * 40))
			Evo.add_tokens(20 if bool(data.get("win", false)) else maxi(3, 12 - int(data.get("place", 12))))
	)
	player.frozen = true
	weapons.set_alive(false)
	touch_hud.visible = false
	menu.open(self)
	call_deferred("_autostart")

## A kill with an Evo gun earns that gun XP (and a token); celebrate level-ups.
func _evo_kill_xp(head: bool) -> void:
	if weapons.weapons.is_empty() or weapons.is_melee():
		return
	var gun := String(weapons.current()["def"]["id"])
	var up := Evo.add_kill(gun, head)
	if up > 0 and not Evo.unlock_all() and Evo.enabled(gun):
		var th := Evo.theme(gun)
		evo_fx.banner("%s  LV %d" % [th["name"], up], String(Evo.PERKS[up]).to_upper(), th["a"])
		sfx.play("evo_level", -2.0, 0.0)
		weapons.refresh_evo()
		game.local_evo_changed()

func _enter_game() -> void:
	menu.close()
	menu.set_status("")
	touch_hud.visible = true

## Command-line shortcuts (used for automated tests): --practice, --host, --join=IP, --name=X
func _autostart() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--name="):
			game.local_name = a.substr(7)
		elif a.begins_with("--lobby="):
			game.lobby_time_override = float(a.substr(8))
	for a in OS.get_cmdline_user_args():
		if a == "--practice":
			_enter_game()
			game.start_practice(1, 4)
		elif a == "--ffa":
			_enter_game()
			game.start_practice(1, 7, true)
		elif a == "--island":
			_enter_game()
			game.start_practice(1, 5, true, "island")
		elif a.begins_with("--br="):
			_enter_game()
			game.start_br(1, int(a.substr(5)))
		elif a.begins_with("--hostbr="):
			game.host_br(int(a.substr(9)))
			_enter_game()
		elif a == "--host":
			game.host_game()
			_enter_game()
		elif a.begins_with("--join="):
			game.join_game(a.substr(7))
			_enter_game()

func _setup_systems() -> void:
	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	sfx.player = player
	fx = FxScript.new()
	fx.name = "Fx"
	fx.sfx = sfx
	add_child(fx)
	shooting_range = RangeScript.new()
	shooting_range.name = "ShootingRange"
	shooting_range.world = world
	shooting_range.sfx = sfx
	add_child(shooting_range)
	evo_fx = EvoFxScript.new()
	evo_fx.name = "EvoFx"
	evo_fx.sfx = sfx
	add_child(evo_fx)
	weapons = WeaponSystemScript.new()
	weapons.name = "Weapons"
	weapons.evo_fx = evo_fx
	player.camera.add_child(weapons)
	weapons.setup(player, player.camera, world, fx, sfx)
	grenades = GrenadesScript.new()
	grenades.name = "Grenades"
	grenades.fx = fx
	grenades.sfx = sfx
	add_child(grenades)
	weapons.grenade_factory = grenades.make_visual
	game = MatchScript.new()
	game.name = "Match"
	game.world = world
	game.player = player
	game.weapons = weapons
	game.fx = fx
	game.sfx = sfx
	game.evo_fx = evo_fx
	game.grenades = grenades
	add_child(game)
	game.setup()
	world.quality_changed.connect(func(q: int) -> void:
		fx.quality = q
		weapons.quality = q
		evo_fx.quality = q
	)
	evo_fx.quality = world.quality
	fx.quality = world.quality
	weapons.quality = world.quality
	player.jumped.connect(func() -> void: sfx.play("jump", -10.0))
	player.landed.connect(func(i: float) -> void: sfx.play("land", lerpf(-14.0, -2.0, i)))
	player.slide_started.connect(func() -> void: sfx.play("slide", -6.0))
	player.mantle_started.connect(func() -> void: sfx.play("cloth", -4.0))

func _setup_world() -> void:
	world = PortWorldScript.new()
	world.name = "PortWorld"
	add_child(world)

func _setup_player() -> void:
	player = PlayerController.new()
	player.name = "Player"
	player.position = Vector3(0.0, 0.1, 4.0)
	add_child(player)
	world.player = player
	world.apply_quality(world.quality, false)

const PickupsScript := preload("res://game/combat/pickups.gd")
const CombatHudScript := preload("res://game/ui/combat_hud.gd")

func _setup_hud() -> void:
	touch_hud = TouchHUD.new()
	touch_hud.name = "TouchHUD"
	touch_hud.world = world
	touch_hud.weapons = weapons
	touch_hud.sfx = sfx
	touch_hud.game = game
	add_child(touch_hud)
	touch_hud.setup(player, player.ctrl_config)
	var pk := PickupsScript.new()
	pk.name = "Pickups"
	pk.game = game
	pk.player = player
	pk.weapons = weapons
	pk.sfx = sfx
	add_child(pk)
	game.pickups = pk
	var ch := CombatHudScript.new()
	ch.name = "CombatHud"
	ch.game = game
	ch.player = player
	ch.weapons = weapons
	ch.pickups = pk
	ch.sfx = sfx
	ch.touch_hud = touch_hud
	add_child(ch)
	ch.setup()
	world.quality_fallback.connect(func(back: String) -> void:
		touch_hud.toast("This phone can't run that setting - switched back to %s" % back, 5.0)
	)


# ==============================================================================
# CONFIGS
# ==============================================================================

class MovementConfig extends Resource:
	@export_group("Speeds (m/s)")
	@export var walk_speed: float = 4.8
	@export var sprint_speed: float = 7.4
	@export var tac_sprint_speed: float = 9.1
	@export var crouch_speed: float = 2.8
	@export var ads_speed_mult: float = 0.65
	@export var strafe_speed_mult: float = 0.90
	@export var backward_speed_mult: float = 0.78

	@export_group("Acceleration Curves")
	@export var ground_accel: float = 24.0
	@export var ground_decel: float = 28.0
	@export var sprint_accel: float = 18.0
	@export var air_accel: float = 10.5
	@export var air_max_speed: float = 7.6

	@export_group("Jump & Gravity")
	@export var gravity: float = 22.0
	@export var jump_velocity: float = 7.8
	@export var coyote_time: float = 0.14
	@export var jump_buffer_time: float = 0.14

	@export_group("Crouch & Slide")
	@export var stand_height: float = 1.80
	@export var crouch_height: float = 1.05
	@export var stand_eye_height: float = 1.62
	@export var crouch_eye_height: float = 0.92
	@export var capsule_radius: float = 0.36
	@export var crouch_transition_speed: float = 12.0

	@export var slide_trigger_min_speed: float = 6.0
	@export var slide_initial_boost: float = 3.2
	@export var slide_max_speed: float = 13.5
	@export var slide_min_exit_speed: float = 3.4
	@export var slide_friction_flat: float = 6.8
	@export var slide_downhill_accel: float = 14.5
	@export var slide_uphill_friction: float = 14.0
	@export var slide_steer_accel: float = 5.5
	@export var slide_max_duration: float = 1.15
	@export var slide_cooldown: float = 0.28
	@export var slide_jump_speed_preserve: float = 1.04

	@export_group("Mantle / Vault")
	@export var mantle_min_height: float = 0.50
	@export var mantle_max_height: float = 1.85
	@export var mantle_reach: float = 0.90
	@export var mantle_duration: float = 0.38
	@export var mantle_exit_speed: float = 4.2

	@export_group("Lean")
	@export var lean_offset: float = 0.28
	@export var lean_speed: float = 11.0


class CameraConfig extends Resource:
	@export_group("FOV")
	@export var base_fov: float = 78.0
	@export var sprint_fov_boost: float = 8.0
	@export var tac_sprint_fov_boost: float = 10.5
	@export var slide_fov_boost: float = 12.0
	@export var ads_fov_shift: float = -20.0
	@export var fov_lerp_speed: float = 10.0

	@export_group("Head Bob")
	@export var walk_bob_freq: float = 9.5
	@export var walk_bob_amp_y: float = 0.032
	@export var walk_bob_amp_x: float = 0.020
	@export var sprint_bob_freq: float = 13.2
	@export var sprint_bob_amp_y: float = 0.058
	@export var sprint_bob_amp_x: float = 0.036
	@export var tac_sprint_bob_freq: float = 15.0
	@export var tac_sprint_bob_amp_y: float = 0.072
	@export var tac_sprint_bob_amp_x: float = 0.044
	@export var crouch_bob_mult: float = 0.55
	@export var ads_bob_mult: float = 0.35

	@export_group("Tilt & Lean")
	@export var strafe_tilt_deg: float = 2.4
	@export var slide_tilt_deg: float = 7.5
	@export var lean_roll_deg: float = 9.5
	@export var tilt_lerp_speed: float = 10.5

	@export_group("Springs (Landing, Mantle, Recoil)")
	@export var landing_stiffness: float = 165.0
	@export var landing_damping: float = 18.0
	@export var landing_max_dip: float = 0.24
	@export var landing_max_pitch_deg: float = 5.5

	@export var recoil_stiffness: float = 260.0
	@export var recoil_damping: float = 22.0


class ControlsConfig extends Resource:
	@export_group("Look & Gyro")
	@export var look_sensitivity: float = 0.24
	@export var ads_sensitivity_mult: float = 0.58
	@export var gyro_enabled: bool = false
	@export var gyro_sensitivity: float = 1.15
	@export var gyro_deadzone: float = 0.015
	@export var pitch_min_deg: float = -84.0
	@export var pitch_max_deg: float = 84.0

	@export_group("Virtual Joystick")
	@export var joystick_outer_radius: float = 92.0
	@export var joystick_knob_radius: float = 38.0
	@export var joystick_deadzone: float = 0.14
	@export var joystick_sprint_threshold: float = 0.85
	@export var joystick_tac_reset_threshold: float = 0.45
	@export var joystick_double_tap_window: float = 0.38

	@export_group("Touch Gestures")
	@export var inspect_hold_threshold: float = 0.32


# ==============================================================================
# SPRINGS
# ==============================================================================

class SpringFloat extends RefCounted:
	var value: float = 0.0
	var target: float = 0.0
	var velocity: float = 0.0
	var stiffness: float = 180.0
	var damping: float = 18.0

	func _init(p_stiffness: float = 180.0, p_damping: float = 18.0) -> void:
		stiffness = p_stiffness
		damping = p_damping

	func configure(p_stiffness: float, p_damping: float) -> void:
		stiffness = p_stiffness
		damping = p_damping

	func add_impulse(impulse: float) -> void:
		velocity += impulse

	func step(delta: float) -> float:
		var dt := minf(delta, 0.05)
		var force := (target - value) * stiffness
		var damp_force := velocity * damping
		velocity += (force - damp_force) * dt
		value += velocity * dt
		return value

	func reset(new_value: float = 0.0) -> void:
		value = new_value
		target = new_value
		velocity = 0.0


class SpringVector3 extends RefCounted:
	var value: Vector3 = Vector3.ZERO
	var target: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var stiffness: float = 180.0
	var damping: float = 18.0

	func _init(p_stiffness: float = 180.0, p_damping: float = 18.0) -> void:
		stiffness = p_stiffness
		damping = p_damping

	func configure(p_stiffness: float, p_damping: float) -> void:
		stiffness = p_stiffness
		damping = p_damping

	func add_impulse(impulse: Vector3) -> void:
		velocity += impulse

	func step(delta: float) -> Vector3:
		var dt := minf(delta, 0.05)
		var force := (target - value) * stiffness
		var damp_force := velocity * damping
		velocity += (force - damp_force) * dt
		value += velocity * dt
		return value

	func reset(new_value: Vector3 = Vector3.ZERO) -> void:
		value = new_value
		target = new_value
		velocity = Vector3.ZERO


# ==============================================================================
# MOVEMENT STATE MACHINE & CAMERA FEEL
# ==============================================================================

class MovementStateMachine extends RefCounted:
	enum State {
		IDLE,
		WALK,
		SPRINT,
		TAC_SPRINT,
		CROUCH,
		SLIDE,
		AIR,
		MANTLE,
	}

	signal state_changed(old_state: State, new_state: State)

	var current_state: State = State.IDLE
	var previous_state: State = State.IDLE
	var state_time: float = 0.0

	func update(delta: float) -> void:
		state_time += delta

	func set_state(new_state: State) -> void:
		if new_state == current_state:
			return
		previous_state = current_state
		current_state = new_state
		state_time = 0.0
		state_changed.emit(previous_state, current_state)

	func is_grounded_state() -> bool:
		return current_state != State.AIR and current_state != State.MANTLE

	func is_sprinting_state() -> bool:
		return current_state == State.SPRINT or current_state == State.TAC_SPRINT

	func is_crouched_state() -> bool:
		return current_state == State.CROUCH or current_state == State.SLIDE

	func allows_lean() -> bool:
		return current_state == State.IDLE or current_state == State.WALK or current_state == State.CROUCH

	func get_state_name(s: State = current_state) -> String:
		match s:
			State.IDLE:
				return "IDLE"
			State.WALK:
				return "WALK"
			State.SPRINT:
				return "SPRINT"
			State.TAC_SPRINT:
				return "TAC_SPRINT"
			State.CROUCH:
				return "CROUCH"
			State.SLIDE:
				return "SLIDE"
			State.AIR:
				return "AIR"
			State.MANTLE:
				return "MANTLE"
			_:
				return "UNKNOWN"


class CameraFeel extends Node3D:
	var config: CameraConfig
	var camera: Camera3D

	var _bob_phase: float = 0.0
	## Animation intensity slider (0..1.5)
	var bob_scale: float = 1.0
	## Death camera (set by the match): drop towards the floor and roll.
	var extra_drop: float = 0.0
	var extra_roll: float = 0.0
	## Scope zoom (0 = none), set by the weapon system.
	var fov_override: float = 0.0
	var _current_fov: float = 78.0
	var _current_roll_deg: float = 0.0
	var _current_lean_x: float = 0.0

	var _landing_pos_spring: SpringFloat
	var _landing_pitch_spring: SpringFloat
	var _recoil_rot_spring: SpringVector3
	var _mantle_pitch_spring: SpringFloat
	var _mantle_roll_spring: SpringFloat

	func setup(p_config: CameraConfig, p_camera: Camera3D) -> void:
		config = p_config
		camera = p_camera
		_current_fov = config.base_fov
		camera.fov = _current_fov

		_landing_pos_spring = SpringFloat.new(config.landing_stiffness, config.landing_damping)
		_landing_pitch_spring = SpringFloat.new(config.landing_stiffness, config.landing_damping)
		_recoil_rot_spring = SpringVector3.new(config.recoil_stiffness, config.recoil_damping)
		_mantle_pitch_spring = SpringFloat.new(150.0, 16.0)
		_mantle_roll_spring = SpringFloat.new(150.0, 16.0)

	func set_base_fov(fov: float) -> void:
		config.base_fov = clampf(fov, 60.0, 105.0)

	func apply_landing_impact(normalized_intensity: float) -> void:
		var intensity := clampf(normalized_intensity, 0.0, 1.0)
		_landing_pos_spring.add_impulse(-intensity * config.landing_max_dip * 22.0)
		_landing_pitch_spring.add_impulse(-intensity * config.landing_max_pitch_deg * 18.0)

	func apply_mantle_impulse() -> void:
		_landing_pos_spring.add_impulse(-2.2)
		_mantle_pitch_spring.add_impulse(-65.0)
		_mantle_roll_spring.add_impulse(42.0)

	func add_recoil_kick(pitch_deg: float, yaw_deg: float, roll_deg: float = 0.0) -> void:
		_recoil_rot_spring.add_impulse(Vector3(pitch_deg, yaw_deg, roll_deg) * 18.0)

	func update_feel(
		delta: float,
		state: MovementStateMachine.State,
		local_horizontal_vel: Vector2,
		horizontal_speed: float,
		is_ads: bool,
		lean_dir: int,
		slide_tilt_sign: float,
		wall_lean_limit: float
	) -> void:
		if camera == null or config == null:
			return

		var target_fov := config.base_fov
		if fov_override > 0.0:
			target_fov = fov_override
		elif is_ads and state != MovementStateMachine.State.SLIDE:
			target_fov += config.ads_fov_shift
		elif state == MovementStateMachine.State.SPRINT:
			target_fov += config.sprint_fov_boost
		elif state == MovementStateMachine.State.TAC_SPRINT:
			target_fov += config.tac_sprint_fov_boost
		elif state == MovementStateMachine.State.SLIDE:
			target_fov += config.slide_fov_boost

		_current_fov = lerpf(_current_fov, target_fov, 1.0 - exp(-config.fov_lerp_speed * delta))
		camera.fov = _current_fov

		var bob_freq := 0.0
		var bob_amp_x := 0.0
		var bob_amp_y := 0.0

		match state:
			MovementStateMachine.State.WALK:
				bob_freq = config.walk_bob_freq
				bob_amp_x = config.walk_bob_amp_x
				bob_amp_y = config.walk_bob_amp_y
			MovementStateMachine.State.SPRINT:
				bob_freq = config.sprint_bob_freq
				bob_amp_x = config.sprint_bob_amp_x
				bob_amp_y = config.sprint_bob_amp_y
			MovementStateMachine.State.TAC_SPRINT:
				bob_freq = config.tac_sprint_bob_freq
				bob_amp_x = config.tac_sprint_bob_amp_x
				bob_amp_y = config.tac_sprint_bob_amp_y
			MovementStateMachine.State.CROUCH:
				bob_freq = config.walk_bob_freq * 0.85
				bob_amp_x = config.walk_bob_amp_x * config.crouch_bob_mult
				bob_amp_y = config.walk_bob_amp_y * config.crouch_bob_mult

		var speed_factor := clampf(horizontal_speed / 4.8, 0.0, 1.4)
		if bob_freq > 0.0 and speed_factor > 0.05:
			_bob_phase += delta * bob_freq * clampf(speed_factor, 0.5, 1.35)
		else:
			_bob_phase = fmod(_bob_phase, TAU)

		var ads_scale := (config.ads_bob_mult if is_ads else 1.0) * bob_scale
		var bob_offset_x := cos(_bob_phase * 0.5) * bob_amp_x * speed_factor * ads_scale
		var bob_offset_y := absf(sin(_bob_phase)) * bob_amp_y * speed_factor * ads_scale - (bob_amp_y * 0.5 * speed_factor * ads_scale)

		var target_roll_deg := 0.0
		var strafe_norm := clampf(local_horizontal_vel.x / 5.0, -1.0, 1.0)
		target_roll_deg -= strafe_norm * config.strafe_tilt_deg

		if state == MovementStateMachine.State.SLIDE:
			target_roll_deg += slide_tilt_sign * config.slide_tilt_deg

		var target_lean_x := float(lean_dir) * wall_lean_limit
		target_roll_deg -= float(lean_dir) * config.lean_roll_deg * (wall_lean_limit / maxf(0.01, 0.28))

		_current_roll_deg = lerpf(_current_roll_deg, target_roll_deg, 1.0 - exp(-config.tilt_lerp_speed * delta))
		_current_lean_x = lerpf(_current_lean_x, target_lean_x, 1.0 - exp(-config.tilt_lerp_speed * delta))

		var land_y := clampf(_landing_pos_spring.step(delta), -config.landing_max_dip, config.landing_max_dip * 0.5)
		var land_pitch := _landing_pitch_spring.step(delta)
		var mantle_pitch := _mantle_pitch_spring.step(delta)
		var mantle_roll := _mantle_roll_spring.step(delta)
		var recoil_rot := _recoil_rot_spring.step(delta)

		camera.position = Vector3(_current_lean_x + bob_offset_x, bob_offset_y + land_y - extra_drop, 0.0)
		camera.rotation_degrees = Vector3(
			land_pitch + mantle_pitch + recoil_rot.x,
			recoil_rot.y,
			_current_roll_deg + mantle_roll + recoil_rot.z + extra_roll
		)


# ==============================================================================
# PLAYER CONTROLLER
# ==============================================================================

class PlayerController extends CharacterBody3D:
	signal movement_state_changed(state_name: String)
	signal landed(intensity: float)
	signal jumped
	signal slide_started
	signal mantle_started

	## Set by the weapon system while firing (sprint-to-fire).
	var sprint_blocked: bool = false
	## No movement / look input (menus, death).
	var frozen: bool = false
	var fall_cap: float = 0.0   # >0 while parachuting (Battle Royale drop)
	## Lower look speed while scoped in.
	var scope_sens_mult: float = 1.0

	var move_config: MovementConfig = MovementConfig.new()
	var cam_config: CameraConfig = CameraConfig.new()
	var ctrl_config: ControlsConfig = ControlsConfig.new()

	var state_machine: MovementStateMachine = MovementStateMachine.new()
	var camera_feel: CameraFeel

	var collision_shape: CollisionShape3D
	var capsule_shape: CapsuleShape3D
	var camera_pivot: Node3D
	var camera_rig: Node3D
	var camera: Camera3D

	var move_input: Vector2 = Vector2.ZERO
	var sprint_intent: bool = false
	var tac_sprint_intent: bool = false
	var is_ads_held: bool = false

	var _yaw_deg: float = 0.0
	var _pitch_deg: float = 0.0
	var _lean_dir: int = 0
	var _wants_crouch: bool = false

	var _coyote_timer: float = 0.0
	var _jump_buffer_timer: float = 0.0
	var _slide_timer: float = 0.0
	var _slide_cooldown_timer: float = 0.0
	var _slide_dir: Vector3 = Vector3.FORWARD
	var _slide_tilt_sign: float = 1.0

	var _mantle_timer: float = 0.0
	var _mantle_start: Vector3 = Vector3.ZERO
	var _mantle_mid: Vector3 = Vector3.ZERO
	var _mantle_end: Vector3 = Vector3.ZERO

	var _current_capsule_height: float = 1.80
	var _current_eye_height: float = 1.62
	var _was_on_floor: bool = true
	var _peak_fall_speed: float = 0.0

	func _ready() -> void:
		floor_max_angle = deg_to_rad(48.0)
		floor_snap_length = 0.25
		wall_min_slide_angle = deg_to_rad(15.0)
		_build_rig()
		state_machine.state_changed.connect(_on_state_changed)
		movement_state_changed.emit(state_machine.get_state_name())

	func _build_rig() -> void:
		collision_shape = CollisionShape3D.new()
		collision_shape.name = "BodyCollider"
		capsule_shape = CapsuleShape3D.new()
		capsule_shape.radius = move_config.capsule_radius
		capsule_shape.height = move_config.stand_height
		collision_shape.shape = capsule_shape
		collision_shape.position = Vector3(0.0, move_config.stand_height * 0.5, 0.0)
		add_child(collision_shape)

		camera_pivot = Node3D.new()
		camera_pivot.name = "CameraPivot"
		camera_pivot.position = Vector3(0.0, move_config.stand_eye_height, 0.0)
		add_child(camera_pivot)

		camera_rig = CameraFeel.new()
		camera_rig.name = "CameraRig"
		camera_pivot.add_child(camera_rig)
		camera_feel = camera_rig as CameraFeel

		camera = Camera3D.new()
		camera.name = "PlayerCamera"
		camera.current = true
		camera.near = 0.05
		camera.far = 450.0
		camera_rig.add_child(camera)

		camera_feel.setup(cam_config, camera)

	func _on_state_changed(_old_s: MovementStateMachine.State, new_s: MovementStateMachine.State) -> void:
		movement_state_changed.emit(state_machine.get_state_name(new_s))

	func set_move_vector(vec: Vector2, sprint: bool, tac_sprint: bool) -> void:
		if frozen:
			vec = Vector2.ZERO
			sprint = false
			tac_sprint = false
		move_input = vec
		sprint_intent = sprint
		tac_sprint_intent = tac_sprint

	func add_look_delta(delta_px: Vector2) -> void:
		if frozen:
			return
		var mult := ctrl_config.ads_sensitivity_mult if is_ads_held else 1.0
		var sens := ctrl_config.look_sensitivity * mult * scope_sens_mult
		_yaw_deg -= delta_px.x * sens
		_pitch_deg = clampf(_pitch_deg - delta_px.y * sens, ctrl_config.pitch_min_deg, ctrl_config.pitch_max_deg)
		_apply_look_rotation()

	func set_ads_held(held: bool) -> void:
		is_ads_held = held

	func request_jump() -> void:
		if frozen:
			return
		_jump_buffer_timer = move_config.jump_buffer_time

	func request_crouch_or_slide() -> void:
		if frozen:
			return
		if state_machine.current_state == MovementStateMachine.State.MANTLE:
			return

		if state_machine.current_state == MovementStateMachine.State.SLIDE:
			_wants_crouch = false
			return

		var horiz_speed := Vector2(velocity.x, velocity.z).length()
		var can_slide := is_on_floor() and _slide_cooldown_timer <= 0.0 and (
			state_machine.is_sprinting_state() or horiz_speed >= move_config.slide_trigger_min_speed
		)

		if can_slide and move_input.y > 0.25:
			_start_slide()
			return

		_wants_crouch = not _wants_crouch

	func toggle_lean(dir: int) -> void:
		if _lean_dir == dir:
			_lean_dir = 0
		else:
			_lean_dir = dir

	func _apply_look_rotation() -> void:
		rotation_degrees.y = _yaw_deg
		if camera_pivot != null:
			camera_pivot.rotation_degrees.x = _pitch_deg

	func _process(delta: float) -> void:
		if ctrl_config.gyro_enabled and not frozen:
			var gyro := Input.get_gyroscope()
			if gyro.length() > ctrl_config.gyro_deadzone:
				var mult := ctrl_config.ads_sensitivity_mult if is_ads_held else 1.0
				var gyro_scale := rad_to_deg(delta) * ctrl_config.gyro_sensitivity * mult
				_yaw_deg += gyro.y * gyro_scale
				_pitch_deg = clampf(_pitch_deg + gyro.x * gyro_scale, ctrl_config.pitch_min_deg, ctrl_config.pitch_max_deg)
				_apply_look_rotation()

	func _physics_process(delta: float) -> void:
		var _pt := Time.get_ticks_usec()
		_physics_body(delta)
		Prof.add("player", Time.get_ticks_usec() - _pt)

	func _physics_body(delta: float) -> void:
		state_machine.update(delta)
		_slide_cooldown_timer = maxf(0.0, _slide_cooldown_timer - delta)
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)

		if not state_machine.allows_lean() and _lean_dir != 0:
			_lean_dir = 0

		if state_machine.current_state == MovementStateMachine.State.MANTLE:
			_process_mantle(delta)
			_update_collider_and_eye(delta, false)
			_update_camera_feel(delta)
			return

		var grounded := is_on_floor()
		if grounded:
			_coyote_timer = move_config.coyote_time
			if not _was_on_floor and _peak_fall_speed < -2.5:
				var impact := clampf((-_peak_fall_speed - 2.5) / 13.0, 0.12, 1.0)
				camera_feel.apply_landing_impact(impact)
				landed.emit(impact)
			_peak_fall_speed = 0.0
		else:
			_coyote_timer = maxf(0.0, _coyote_timer - delta)
			if velocity.y < _peak_fall_speed:
				_peak_fall_speed = velocity.y

		_was_on_floor = grounded

		if _try_mantle(grounded):
			_update_collider_and_eye(delta, false)
			_update_camera_feel(delta)
			return

		if state_machine.current_state == MovementStateMachine.State.SLIDE:
			_process_slide(delta, grounded)
		elif not grounded:
			state_machine.set_state(MovementStateMachine.State.AIR)
			_process_air(delta)
		else:
			_process_ground(delta)

		if _jump_buffer_timer > 0.0:
			if state_machine.current_state == MovementStateMachine.State.SLIDE:
				_execute_slide_jump()
			elif _coyote_timer > 0.0 and _can_stand_up():
				_execute_jump()

		move_and_slide()

		if is_on_floor() and velocity.y <= 0.1:
			floor_snap_length = 0.25

		var crouch_shape := state_machine.is_crouched_state() or _wants_crouch
		_update_collider_and_eye(delta, crouch_shape)
		_update_camera_feel(delta)

	func _get_wish_direction() -> Vector3:
		var forward := -global_transform.basis.z
		var right := global_transform.basis.x
		forward.y = 0.0
		right.y = 0.0
		forward = forward.normalized()
		right = right.normalized()
		var wish := (forward * move_input.y + right * move_input.x)
		if wish.length_squared() > 1.0:
			wish = wish.normalized()
		return wish

	func _process_ground(delta: float) -> void:
		var wish_dir := _get_wish_direction()
		var has_move := wish_dir.length_squared() > 0.01
		var forced_crouch := _wants_crouch or (state_machine.is_crouched_state() and not _can_stand_up())

		if forced_crouch:
			state_machine.set_state(MovementStateMachine.State.CROUCH)
		elif not has_move:
			state_machine.set_state(MovementStateMachine.State.IDLE)
		elif tac_sprint_intent and move_input.y > 0.65 and not is_ads_held and not sprint_blocked:
			state_machine.set_state(MovementStateMachine.State.TAC_SPRINT)
		elif sprint_intent and move_input.y > 0.65 and not is_ads_held and not sprint_blocked:
			state_machine.set_state(MovementStateMachine.State.SPRINT)
		else:
			state_machine.set_state(MovementStateMachine.State.WALK)

		var target_speed := 0.0
		match state_machine.current_state:
			MovementStateMachine.State.WALK:
				target_speed = move_config.walk_speed
				if move_input.y < -0.1:
					target_speed *= move_config.backward_speed_mult
				elif absf(move_input.x) > absf(move_input.y):
					target_speed *= move_config.strafe_speed_mult
			MovementStateMachine.State.SPRINT:
				target_speed = move_config.sprint_speed
			MovementStateMachine.State.TAC_SPRINT:
				target_speed = move_config.tac_sprint_speed
			MovementStateMachine.State.CROUCH:
				target_speed = move_config.crouch_speed

		if is_ads_held and not state_machine.is_sprinting_state():
			target_speed *= move_config.ads_speed_mult

		if preload("res://game/util/admin.gd").cheat("speed"):
			target_speed *= 1.6
		var target_vel := wish_dir * target_speed
		var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
		var rate := move_config.sprint_accel if state_machine.is_sprinting_state() else move_config.ground_accel
		if not has_move:
			rate = move_config.ground_decel

		horiz_vel = horiz_vel.move_toward(target_vel, rate * delta)
		velocity.x = horiz_vel.x
		velocity.z = horiz_vel.z
		velocity.y = 0.0

	func _process_air(delta: float) -> void:
		velocity.y -= move_config.gravity * delta
		if fall_cap > 0.0:
			velocity.y = maxf(velocity.y, -fall_cap)
		var wish_dir := _get_wish_direction()
		if wish_dir.length_squared() > 0.01:
			var horiz := Vector3(velocity.x, 0.0, velocity.z)
			var current_proj := horiz.dot(wish_dir)
			var add_speed := move_config.air_max_speed - current_proj
			if add_speed > 0.0:
				var accel_step := minf(move_config.air_accel * move_config.air_max_speed * delta, add_speed)
				horiz += wish_dir * accel_step
				velocity.x = horiz.x
				velocity.z = horiz.z

	func _start_slide() -> void:
		slide_started.emit()
		state_machine.set_state(MovementStateMachine.State.SLIDE)
		_wants_crouch = true
		_slide_timer = 0.0
		_lean_dir = 0

		var horiz := Vector3(velocity.x, 0.0, velocity.z)
		if horiz.length() > 0.5:
			_slide_dir = horiz.normalized()
		else:
			_slide_dir = (-global_transform.basis.z * Vector3(1, 0, 1)).normalized()

		_slide_tilt_sign = -1.0 if move_input.x >= 0.0 else 1.0
		var boosted_speed := minf(horiz.length() + move_config.slide_initial_boost, move_config.slide_max_speed)
		velocity.x = _slide_dir.x * boosted_speed
		velocity.z = _slide_dir.z * boosted_speed

	func _process_slide(delta: float, grounded: bool) -> void:
		_slide_timer += delta
		if not grounded:
			velocity.y -= move_config.gravity * delta
			if _slide_timer > 0.2:
				_wants_crouch = false
				state_machine.set_state(MovementStateMachine.State.AIR)
			return

		var horiz := Vector3(velocity.x, 0.0, velocity.z)
		var speed := horiz.length()
		var floor_normal := get_floor_normal()

		var downhill := Vector3.DOWN - floor_normal * Vector3.DOWN.dot(floor_normal)
		var slope_dot := 0.0
		if downhill.length_squared() > 0.001 and speed > 0.1:
			var downhill_dir := downhill.normalized()
			slope_dot = horiz.normalized().dot(downhill_dir)

		var wish := _get_wish_direction()
		if wish.length_squared() > 0.01 and speed > 0.5:
			var side_wish := wish - _slide_dir * wish.dot(_slide_dir)
			_slide_dir = (_slide_dir + side_wish * move_config.slide_steer_accel * delta * 0.25).normalized()

		if slope_dot > 0.08:
			speed = minf(speed + move_config.slide_downhill_accel * slope_dot * delta, move_config.slide_max_speed)
		else:
			var friction := move_config.slide_friction_flat
			if slope_dot < -0.08:
				friction = move_config.slide_uphill_friction
			speed = maxf(0.0, speed - friction * delta)

		horiz = _slide_dir * speed
		velocity.x = horiz.x
		velocity.z = horiz.z
		velocity.y = 0.0

		var expired := _slide_timer >= move_config.slide_max_duration and slope_dot <= 0.12
		if speed <= move_config.slide_min_exit_speed or expired:
			_slide_cooldown_timer = move_config.slide_cooldown
			if _can_stand_up() and not _wants_crouch:
				state_machine.set_state(MovementStateMachine.State.WALK)
			else:
				_wants_crouch = true
				state_machine.set_state(MovementStateMachine.State.CROUCH)

	func _execute_jump() -> void:
		jumped.emit()
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		_wants_crouch = false
		floor_snap_length = 0.0
		velocity.y = move_config.jump_velocity
		state_machine.set_state(MovementStateMachine.State.AIR)

	func _execute_slide_jump() -> void:
		jumped.emit()
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		_wants_crouch = false
		_slide_cooldown_timer = move_config.slide_cooldown
		floor_snap_length = 0.0

		var horiz := Vector3(velocity.x, 0.0, velocity.z)
		var preserved := maxf(horiz.length() * move_config.slide_jump_speed_preserve, move_config.sprint_speed)
		preserved = minf(preserved, move_config.slide_max_speed)
		if horiz.length_squared() > 0.01:
			horiz = horiz.normalized() * preserved
			velocity.x = horiz.x
			velocity.z = horiz.z

		velocity.y = move_config.jump_velocity * 1.04
		state_machine.set_state(MovementStateMachine.State.AIR)

	func _try_mantle(grounded: bool) -> bool:
		if move_input.y < 0.30:
			return false
		if grounded and _jump_buffer_timer <= 0.0:
			return false
		if not grounded and velocity.y > 4.5:
			return false

		var space := get_world_3d().direct_space_state
		var forward := -global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()

		var wall_hit: Dictionary = {}
		for check_h: float in [0.75, 1.15, 0.48]:
			var from: Vector3 = global_position + Vector3.UP * check_h
			var to: Vector3 = from + forward * move_config.mantle_reach
			var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask, [get_rid()])
			var hit := space.intersect_ray(query)
			if not hit.is_empty() and hit.normal.y < 0.35:
				wall_hit = hit
				break

		if wall_hit.is_empty():
			return false

		var wall_normal_horiz := Vector3(wall_hit.normal.x, 0.0, wall_hit.normal.z).normalized()
		var probe_xz: Vector3 = Vector3(wall_hit.position.x, global_position.y, wall_hit.position.z) - wall_normal_horiz * 0.42
		var down_from := probe_xz + Vector3.UP * (move_config.mantle_max_height + 0.35)
		var down_to := probe_xz + Vector3.UP * (move_config.mantle_min_height - 0.15)
		var down_query := PhysicsRayQueryParameters3D.create(down_from, down_to, collision_mask, [get_rid()])
		var top_hit := space.intersect_ray(down_query)
		if top_hit.is_empty() or top_hit.normal.y < 0.72:
			return false

		var ledge_height: float = top_hit.position.y - global_position.y
		if ledge_height < move_config.mantle_min_height or ledge_height > move_config.mantle_max_height:
			return false

		var clearance_shape := CapsuleShape3D.new()
		clearance_shape.radius = move_config.capsule_radius * 0.9
		clearance_shape.height = move_config.stand_height * 0.92
		var shape_query := PhysicsShapeQueryParameters3D.new()
		shape_query.shape = clearance_shape
		shape_query.collision_mask = collision_mask
		shape_query.exclude = [get_rid()]
		shape_query.transform = Transform3D(Basis.IDENTITY, top_hit.position + Vector3.UP * (move_config.stand_height * 0.52))
		if not space.intersect_shape(shape_query, 1).is_empty():
			return false

		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		_wants_crouch = false
		_lean_dir = 0
		_mantle_timer = 0.0
		_mantle_start = global_position
		_mantle_end = top_hit.position + Vector3.UP * 0.03
		_mantle_mid = Vector3(
			lerpf(_mantle_start.x, _mantle_end.x, 0.22),
			_mantle_end.y + 0.14,
			lerpf(_mantle_start.z, _mantle_end.z, 0.22)
		)
		velocity = Vector3.ZERO
		state_machine.set_state(MovementStateMachine.State.MANTLE)
		camera_feel.apply_mantle_impulse()
		mantle_started.emit()
		return true

	func _process_mantle(delta: float) -> void:
		_mantle_timer += delta
		var t := clampf(_mantle_timer / move_config.mantle_duration, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - t, 2.2)

		var a := _mantle_start.lerp(_mantle_mid, eased)
		var b := _mantle_mid.lerp(_mantle_end, eased)
		global_position = a.lerp(b, eased)

		if t >= 1.0:
			global_position = _mantle_end
			var forward := -global_transform.basis.z
			forward.y = 0.0
			forward = forward.normalized()
			velocity = forward * move_config.mantle_exit_speed
			state_machine.set_state(MovementStateMachine.State.WALK)

	func _can_stand_up() -> bool:
		if _current_capsule_height >= move_config.stand_height - 0.08:
			return true
		var space := get_world_3d().direct_space_state
		var check_shape := SphereShape3D.new()
		check_shape.radius = move_config.capsule_radius * 0.92
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = check_shape
		query.collision_mask = collision_mask
		query.exclude = [get_rid()]
		var head_center := global_position + Vector3.UP * (move_config.stand_height - move_config.capsule_radius - 0.02)
		query.transform = Transform3D(Basis.IDENTITY, head_center)
		return space.intersect_shape(query, 1).is_empty()

	func _update_collider_and_eye(delta: float, crouched: bool) -> void:
		var target_h := move_config.crouch_height if crouched else move_config.stand_height
		var target_eye := move_config.crouch_eye_height if crouched else move_config.stand_eye_height

		var rate := 1.0 - exp(-move_config.crouch_transition_speed * delta)
		_current_capsule_height = lerpf(_current_capsule_height, target_h, rate)
		_current_eye_height = lerpf(_current_eye_height, target_eye, rate)

		capsule_shape.height = _current_capsule_height
		collision_shape.position.y = _current_capsule_height * 0.5
		camera_pivot.position.y = _current_eye_height

	func _compute_wall_lean_limit() -> float:
		if _lean_dir == 0:
			return move_config.lean_offset
		var space := get_world_3d().direct_space_state
		var right := global_transform.basis.x
		var start := camera_pivot.global_position
		var finish := start + right * float(_lean_dir) * (move_config.lean_offset + 0.16)
		var query := PhysicsRayQueryParameters3D.create(start, finish, collision_mask, [get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return move_config.lean_offset
		var dist := start.distance_to(hit.position) - 0.16
		return clampf(dist, 0.0, move_config.lean_offset)

	func _update_camera_feel(delta: float) -> void:
		var horiz := Vector3(velocity.x, 0.0, velocity.z)
		var forward := -global_transform.basis.z
		var right := global_transform.basis.x
		forward.y = 0.0
		right.y = 0.0
		var local_vel := Vector2(horiz.dot(right.normalized()), horiz.dot(forward.normalized()))
		var wall_limit := _compute_wall_lean_limit()
		camera_feel.update_feel(
			delta,
			state_machine.current_state,
			local_vel,
			horiz.length(),
			is_ads_held,
			_lean_dir,
			_slide_tilt_sign,
			wall_limit
		)


# ==============================================================================
# HUD & MULTI-TOUCH CONTROLS
# ==============================================================================

class HUDLayoutStore extends RefCounted:
	const SAVE_PATH := "user://hud_layout.json"

	static func get_defaults() -> Dictionary:
		return {
			"fire": {"x": 0.86, "y": 0.68, "scale": 1.18},
			"ads": {"x": 0.92, "y": 0.45, "scale": 0.96},
			"jump": {"x": 0.74, "y": 0.76, "scale": 0.95},
			"crouch": {"x": 0.75, "y": 0.56, "scale": 0.95},
			"reload": {"x": 0.85, "y": 0.30, "scale": 0.85},
			"inspect": {"x": 0.74, "y": 0.25, "scale": 0.82},
			"swap": {"x": 0.63, "y": 0.84, "scale": 0.88},
			"lean_l": {"x": 0.11, "y": 0.34, "scale": 0.82},
			"lean_r": {"x": 0.21, "y": 0.34, "scale": 0.82},
			"grenade": {"x": 0.63, "y": 0.6, "scale": 0.82},
		}

	static func load_layout() -> Dictionary:
		var layout := get_defaults()
		if not FileAccess.file_exists(SAVE_PATH):
			return layout

		var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
		if file == null:
			return layout

		var parsed: Variant = JSON.parse_string(file.get_as_text())
		if parsed is Dictionary:
			for key in layout.keys():
				if parsed.has(key) and parsed[key] is Dictionary:
					var entry: Dictionary = parsed[key]
					layout[key]["x"] = clampf(float(entry.get("x", layout[key]["x"])), 0.05, 0.95)
					layout[key]["y"] = clampf(float(entry.get("y", layout[key]["y"])), 0.10, 0.92)
					layout[key]["scale"] = clampf(float(entry.get("scale", layout[key]["scale"])), 0.65, 1.55)
		return layout

	static func save_layout(layout: Dictionary) -> void:
		var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(layout, "\t"))


class VirtualJoystick extends Control:
	var config: ControlsConfig
	var active_finger: int = -1

	var output_vector: Vector2 = Vector2.ZERO
	var is_sprint: bool = false
	var is_tac_sprint: bool = false

	var _anchor_pos: Vector2 = Vector2.ZERO
	var _knob_pos: Vector2 = Vector2.ZERO
	var _rest_pos: Vector2 = Vector2(180.0, 520.0)

	var _last_forward_peak_time: float = -10.0
	var _armed_for_tac_sprint: bool = false
	var _was_above_sprint_threshold: bool = false

	func setup(p_config: ControlsConfig, rest_position: Vector2) -> void:
		config = p_config
		_rest_pos = rest_position
		_anchor_pos = rest_position
		_knob_pos = rest_position
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func set_rest_position(pos: Vector2) -> void:
		_rest_pos = pos
		if active_finger == -1:
			_anchor_pos = pos
			_knob_pos = pos
			queue_redraw()

	func begin_touch(finger_index: int, pos: Vector2) -> void:
		active_finger = finger_index
		_anchor_pos = pos
		_knob_pos = pos
		_update_stick(pos)

	func drag_touch(pos: Vector2) -> void:
		if active_finger == -1:
			return
		_update_stick(pos)

	func end_touch() -> void:
		active_finger = -1
		_anchor_pos = _rest_pos
		_knob_pos = _rest_pos
		output_vector = Vector2.ZERO
		is_sprint = false
		is_tac_sprint = false
		if _was_above_sprint_threshold:
			_last_forward_peak_time = Time.get_ticks_msec() * 0.001
			_armed_for_tac_sprint = true
			_was_above_sprint_threshold = false
		queue_redraw()

	func _update_stick(pos: Vector2) -> void:
		var delta := pos - _anchor_pos
		var radius := config.joystick_outer_radius
		if delta.length() > radius:
			delta = delta.normalized() * radius
		_knob_pos = _anchor_pos + delta

		var norm := delta / radius
		var mag := norm.length()
		if mag < config.joystick_deadzone:
			output_vector = Vector2.ZERO
		else:
			var remapped := (mag - config.joystick_deadzone) / (1.0 - config.joystick_deadzone)
			var dir := norm.normalized()
			output_vector = Vector2(dir.x, -dir.y) * clampf(remapped, 0.0, 1.0)

		var now := Time.get_ticks_msec() * 0.001
		var forward_push := output_vector.y

		if forward_push >= config.joystick_sprint_threshold:
			if not _was_above_sprint_threshold:
				if _armed_for_tac_sprint and (now - _last_forward_peak_time) <= config.joystick_double_tap_window:
					is_tac_sprint = true
				_armed_for_tac_sprint = false
			_was_above_sprint_threshold = true
			is_sprint = true
		else:
			if _was_above_sprint_threshold and forward_push <= config.joystick_tac_reset_threshold:
				_last_forward_peak_time = now
				_armed_for_tac_sprint = true
				_was_above_sprint_threshold = false

			if forward_push < 0.65:
				is_sprint = false
				is_tac_sprint = false

		queue_redraw()

	func _draw() -> void:
		if config == null:
			return
		var r := config.joystick_outer_radius
		var knob_r := config.joystick_knob_radius
		var alpha := 0.72 if active_finger != -1 else 0.34
		# Pre-drawn discs: 3 draw calls instead of ~11 (anti-aliased arcs).
		if _base_tex == null or not is_equal_approx(_base_r, r) or not is_equal_approx(_knob_r, knob_r):
			_base_r = r
			_knob_r = knob_r
			_base_tex = _disc_tex(r, Color(0.06, 0.08, 0.10, 0.45), Color(0.75, 0.85, 0.95, 1.0), 2.0)
			_knob_tex = _disc_tex(knob_r, Color(1, 1, 1, 1), Color(0.1, 0.12, 0.15, 0.75), 2.0)
		var bs := _base_tex.get_size()
		draw_texture_rect(_base_tex, Rect2(_anchor_pos - bs * 0.5, bs), false, Color(1, 1, 1, alpha))

		var sprint_color := Color(1.0, 0.72, 0.24, 0.92) if is_tac_sprint else (Color(0.35, 0.92, 0.62, 0.85) if is_sprint else Color(0.8, 0.85, 0.9, alpha * 0.65))
		draw_arc(_anchor_pos, r * config.joystick_sprint_threshold, -PI * 0.8, -PI * 0.2, 20, sprint_color, 3.0 if is_sprint else 1.5, false)

		var knob_col := Color(0.95, 0.72, 0.30, 0.85) if is_tac_sprint else Color(0.88, 0.92, 0.98, alpha + 0.18)
		var ks := _knob_tex.get_size()
		draw_texture_rect(_knob_tex, Rect2(_knob_pos - ks * 0.5, ks), false, knob_col)

	var _base_tex: ImageTexture
	var _knob_tex: ImageTexture
	var _base_r := 0.0
	var _knob_r := 0.0

	## Smooth filled circle with a ring, rasterised once on the CPU.
	static func _disc_tex(radius: float, fill: Color, ring: Color, ring_w: float) -> ImageTexture:
		var n := int(ceil(radius * 2.0 + 4.0))
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var c := Vector2(n, n) * 0.5
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
				var fa := clampf(radius - d + 0.5, 0.0, 1.0) * fill.a
				var ra := clampf(ring_w * 0.5 - absf(d - (radius - ring_w * 0.5)) + 0.5, 0.0, 1.0) * ring.a
				var oa := ra + fa * (1.0 - ra)
				if oa <= 0.001:
					continue
				var rgb := (Vector3(ring.r, ring.g, ring.b) * ra + Vector3(fill.r, fill.g, fill.b) * fa * (1.0 - ra)) / oa
				img.set_pixel(x, y, Color(rgb.x, rgb.y, rgb.z, oa))
		return ImageTexture.create_from_image(img)


class TouchActionButton extends Control:
	signal button_pressed(action_id: String)
	signal button_released(action_id: String)

	var action_id: String = ""
	var label_text: String = ""
	var base_size: Vector2 = Vector2(94.0, 94.0)
	var accent_color: Color = Color(0.92, 0.65, 0.25, 1.0)

	var active_finger: int = -1
	var is_pressed_state: bool = false
	var is_toggled_on: bool = false
	var edit_mode: bool = false:
		set(v):
			edit_mode = v
			_refresh_mat()
	var is_selected_in_editor: bool = false
	# Pre-drawn look (normal / pressed / toggled) in a shared texture: one draw
	# call instead of ~9 (circles, anti-aliased arcs and icon strokes). On weak
	# tablets the HUD's draw calls cost more CPU than the whole 3D scene.
	var painter: bool = false
	var baked_tex: Texture2D
	var baked_regions: Array = []
	var baked_size := Vector2.ZERO
	static var _premul_mat: CanvasItemMaterial

	func _use_baked() -> bool:
		return not painter and not edit_mode and baked_tex != null and baked_size.is_equal_approx(size) and baked_regions.size() == 3

	func _refresh_mat() -> void:
		if _premul_mat == null:
			_premul_mat = CanvasItemMaterial.new()
			_premul_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		material = _premul_mat if _use_baked() else null
		queue_redraw()
	var normalized_pos: Vector2 = Vector2(0.8, 0.7)
	var button_scale: float = 1.0

	func setup(p_id: String, p_label: String, p_base_size: Vector2, p_accent: Color) -> void:
		action_id = p_id
		label_text = p_label
		base_size = p_base_size
		accent_color = p_accent
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		apply_layout(normalized_pos, button_scale, get_viewport_rect().size)

	func apply_layout(norm_pos: Vector2, p_scale: float, viewport_size: Vector2) -> void:
		normalized_pos = Vector2(clampf(norm_pos.x, 0.05, 0.95), clampf(norm_pos.y, 0.08, 0.92))
		button_scale = clampf(p_scale, 0.65, 1.55)
		size = base_size * button_scale
		var center := Vector2(normalized_pos.x * viewport_size.x, normalized_pos.y * viewport_size.y)
		position = center - size * 0.5
		_refresh_mat()

	func set_pressed_finger(finger_index: int) -> void:
		active_finger = finger_index
		if not is_pressed_state:
			is_pressed_state = true
			button_pressed.emit(action_id)
			queue_redraw()

	func release_finger() -> void:
		active_finger = -1
		if is_pressed_state:
			is_pressed_state = false
			button_released.emit(action_id)
			queue_redraw()

	func set_toggled(toggled: bool) -> void:
		is_toggled_on = toggled
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.46
		if _use_baked():
			var st := 1 if is_pressed_state else (2 if is_toggled_on else 0)
			draw_texture_rect_region(baked_tex, Rect2(Vector2.ZERO, size), baked_regions[st])
			_sync_caption.call_deferred()
			return

		var fill := Color(0.08, 0.10, 0.13, 0.58)
		var border := Color(0.82, 0.87, 0.94, 0.52)

		if is_pressed_state:
			fill = Color(accent_color.r, accent_color.g, accent_color.b, 0.55)
			border = accent_color
		elif is_toggled_on:
			fill = Color(accent_color.r, accent_color.g, accent_color.b, 0.32)
			border = accent_color

		if edit_mode:
			border = Color(0.25, 0.95, 0.85, 0.95) if is_selected_in_editor else Color(0.95, 0.85, 0.30, 0.78)

		draw_circle(center, radius, fill)
		draw_circle(center, radius * 0.86, Color(1, 1, 1, 0.035))
		draw_arc(center, radius, 0.0, TAU, 40, border, 3.0 if (is_pressed_state or is_selected_in_editor) else 1.6, true)
		var ic := Color(0.97, 0.98, 1.0, 0.95) if not is_pressed_state else Color(1, 1, 1)
		var k := radius * 0.42
		_draw_icon(center, k, ic)
		# Small caption under the icon (grenade count etc.)
		var font := get_theme_default_font()
		var cap := "" if painter else _caption()
		if cap != "":
			var fs := int(round(13.0 * button_scale))
			draw_string(font, Vector2(0.0, center.y + radius * 0.78), cap, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color(1, 1, 1, 0.8))

	var _cap_label: Label

	## Caption (grenade count) as a child label: the baked look is drawn with
	## premultiplied blending, which text can't share.
	func _sync_caption() -> void:
		var cap := _caption() if _use_baked() else ""
		if cap == "" and _cap_label == null:
			return
		if _cap_label == null:
			_cap_label = Label.new()
			_cap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_cap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_cap_label.use_parent_material = false
			add_child(_cap_label)
		_cap_label.visible = cap != ""
		_cap_label.text = cap
		var fs := int(round(13.0 * button_scale))
		_cap_label.add_theme_font_size_override("font_size", fs)
		_cap_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
		var radius := minf(size.x, size.y) * 0.46
		_cap_label.position = Vector2(0.0, size.y * 0.5 + radius * 0.78 - fs)
		_cap_label.size = Vector2(size.x, fs * 1.4)

	func _caption() -> String:
		if action_id == "grenade":
			return label_text.replace("NADE ", "x")
		return ""

	func _draw_icon(c: Vector2, k: float, col: Color) -> void:
		var w := maxf(2.0, k * 0.16)
		match action_id:
			"fire":
				# bullet
				var body := PackedVector2Array([c + Vector2(-k * 0.32, k * 0.9), c + Vector2(k * 0.32, k * 0.9), c + Vector2(k * 0.32, -k * 0.25),
					c + Vector2(0, -k * 0.95), c + Vector2(-k * 0.32, -k * 0.25)])
				draw_colored_polygon(body, col)
				draw_line(c + Vector2(-k * 0.42, k * 0.55), c + Vector2(k * 0.42, k * 0.55), Color(0, 0, 0, 0.5), w * 0.6)
			"ads":
				draw_arc(c, k * 0.72, 0, TAU, 28, col, w, true)
				for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
					draw_line(c + d * k * 0.3, c + d * k * 1.05, col, w * 0.8, true)
				draw_circle(c, w * 0.7, col)
			"jump":
				draw_line(c + Vector2(0, k * 0.85), c + Vector2(0, -k * 0.6), col, w * 1.2, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -k), c + Vector2(k * 0.6, -k * 0.25), c + Vector2(-k * 0.6, -k * 0.25)]), col)
			"crouch":
				# sliding figure: head + low body + motion lines
				draw_circle(c + Vector2(k * 0.45, -k * 0.35), k * 0.22, col)
				draw_line(c + Vector2(k * 0.3, -k * 0.1), c + Vector2(-k * 0.5, k * 0.45), col, w * 1.3, true)
				draw_line(c + Vector2(-k * 0.5, k * 0.45), c + Vector2(k * 0.6, k * 0.6), col, w * 1.1, true)
				for i in 3:
					var y := -k * 0.5 + float(i) * k * 0.3
					draw_line(c + Vector2(-k * 1.0, y), c + Vector2(-k * 0.55, y), Color(col, 0.6), w * 0.6, true)
			"reload":
				draw_arc(c, k * 0.72, -PI * 0.15, PI * 1.45, 24, col, w, true)
				var tip := c + Vector2(cos(-PI * 0.15), sin(-PI * 0.15)) * k * 0.72
				draw_colored_polygon(PackedVector2Array([tip + Vector2(-k * 0.05, -k * 0.38), tip + Vector2(k * 0.38, k * 0.08), tip + Vector2(-k * 0.3, k * 0.12)]), col)
			"inspect":
				# eye
				var pts := PackedVector2Array()
				for i in 17:
					var a := PI * float(i) / 16.0
					pts.append(c + Vector2(-cos(a) * k, -sin(a) * k * 0.55))
				for i in 17:
					var a := PI * float(i) / 16.0
					pts.append(c + Vector2(cos(a) * k, sin(a) * k * 0.55))
				draw_polyline(pts, col, w * 0.8, true)
				draw_circle(c, k * 0.3, col)
			"swap":
				draw_line(c + Vector2(-k * 0.8, -k * 0.3), c + Vector2(k * 0.6, -k * 0.3), col, w, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(k * 0.9, -k * 0.3), c + Vector2(k * 0.45, -k * 0.62), c + Vector2(k * 0.45, k * 0.02)]), col)
				draw_line(c + Vector2(k * 0.8, k * 0.35), c + Vector2(-k * 0.6, k * 0.35), col, w, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-k * 0.9, k * 0.35), c + Vector2(-k * 0.45, k * 0.03), c + Vector2(-k * 0.45, k * 0.67)]), col)
			"lean_l", "lean_r":
				var s := -1.0 if action_id == "lean_l" else 1.0
				draw_circle(c + Vector2(s * k * 0.45, -k * 0.6), k * 0.22, col)
				draw_line(c + Vector2(s * k * 0.35, -k * 0.35), c + Vector2(-s * k * 0.1, k * 0.85), col, w * 1.3, true)
				draw_arc(c, k * 0.95, -PI * 0.5 - s * 0.9, -PI * 0.5 - s * 0.2, 10, Color(col, 0.6), w * 0.7, true)
			"grenade":
				draw_circle(c + Vector2(0, k * 0.15), k * 0.55, col)
				draw_rect(Rect2(c + Vector2(-k * 0.2, -k * 0.65), Vector2(k * 0.4, k * 0.3)), col)
				draw_arc(c + Vector2(k * 0.35, -k * 0.6), k * 0.2, 0, TAU, 12, col, w * 0.6, true)
			_:
				var font := get_theme_default_font()
				draw_string(font, Vector2(0.0, c.y + 6.0), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, col)


class TouchHUD extends CanvasLayer:
	signal fire_state_changed(pressed: bool)
	signal reload_requested()
	signal inspect_tapped()
	signal inspect_held()
	signal swap_requested()

	var player: PlayerController
	var controls_config: ControlsConfig
	var world: PortWorldScript
	var weapons: WeaponSystemScript
	var sfx: SfxScript

	var _ammo_label: Label
	var _weapon_label: Label
	var _health_bar: ProgressBar
	var _view_btn: Button
	var _hit_t: float = 10.0
	var _hit_kill: bool = false
	var _hit_head: bool = false
	var game: MatchScript
	var _feed_box: VBoxContainer
	var _death_label: Label
	var _toast_label: Label
	var _admin_btn: Button
	var _toast_t: float = 0.0
	var _score_panel: PanelContainer
	var _score_grid: GridContainer
	var _score_title: Label
	var _net_label: Label
	var _vignette: TextureRect
	var _dmg_flash: float = 0.0
	var _dmg_dirs: Array[Dictionary] = []
	var _dead_t: float = -1.0
	var _death_text: String = ""
	var _over_t: float = -1.0
	var _health: int = 100

	var _joystick: VirtualJoystick
	var _buttons: Dictionary = {}
	var _ammo_prompt: Label
	var _weapon_names: HBoxContainer
	var _crosshair_key := Vector3(-1, -1, -1)
	var _debug_t: float = 0.0
	var _ammo_prompt_t: float = 0.0
	var _layout_data: Dictionary = {}

	var _look_finger: int = -1
	var _inspect_press_time: float = -1.0
	var _inspect_hold_fired: bool = false

	var _edit_mode: bool = false
	var _selected_button_id: String = "fire"
	var _editor_drag_finger: int = -1
	var _editor_drag_offset: Vector2 = Vector2.ZERO

	var _crosshair: Control
	var show_debug: bool = false
	var _hp_label: Label
	var _mag_label: Label
	var _crosshair_spread: float = 10.0
	var _debug_label: Label
	var _measure_on := false
	var _weapon_bar: HBoxContainer
	var _settings_panel: PanelContainer
	var _edit_toolbar: PanelContainer
	var _size_slider: HSlider
	var _selected_label: Label

	func setup(p_player: PlayerController, p_ctrl_config: ControlsConfig) -> void:
		player = p_player
		controls_config = p_ctrl_config
		layer = 10
		_layout_data = HUDLayoutStore.load_layout()

		_build_joystick()
		_build_action_buttons()
		_build_crosshair()
		_build_debug_and_top_bar()
		_build_settings_panel()
		_build_edit_toolbar()
		_build_combat_hud()
		_build_match_hud()
		move_child(_settings_panel, get_child_count() - 1)

		get_viewport().size_changed.connect(_on_viewport_resized)
		_on_viewport_resized()

	func _build_joystick() -> void:
		_joystick = VirtualJoystick.new()
		_joystick.name = "VirtualJoystick"
		add_child(_joystick)
		var vp := get_viewport().get_visible_rect().size
		_joystick.setup(controls_config, Vector2(vp.x * 0.14, vp.y * 0.72))

	func _build_action_buttons() -> void:
		var defs := [
			["fire", "FIRE", Vector2(104, 104), Color(0.95, 0.42, 0.25)],
			["ads", "ADS", Vector2(84, 84), Color(0.35, 0.78, 0.98)],
			["jump", "JUMP", Vector2(88, 88), Color(0.35, 0.92, 0.62)],
			["crouch", "SLIDE", Vector2(88, 88), Color(0.95, 0.75, 0.25)],
			["reload", "RLD", Vector2(76, 76), Color(0.75, 0.84, 0.96)],
			["inspect", "INSP", Vector2(76, 76), Color(0.85, 0.62, 0.98)],
			["swap", "SWAP", Vector2(78, 78), Color(0.75, 0.84, 0.96)],
			["lean_l", "< Q", Vector2(72, 72), Color(0.45, 0.85, 0.95)],
			["lean_r", "E >", Vector2(72, 72), Color(0.45, 0.85, 0.95)],
			["grenade", "NADE 2", Vector2(76, 76), Color(0.6, 0.85, 0.35)],
		]
		for d in defs:
			var id: String = d[0]
			var btn := TouchActionButton.new()
			btn.name = "Btn_" + id
			add_child(btn)
			btn.setup(id, d[1], d[2], d[3])
			btn.button_pressed.connect(_on_action_pressed)
			btn.button_released.connect(_on_action_released)
			_buttons[id] = btn

	func _build_crosshair() -> void:
		_crosshair = Control.new()
		_crosshair.name = "Crosshair"
		_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
		_crosshair.draw.connect(_draw_crosshair)
		add_child(_crosshair)
		# Drawn first, so the sniper scope's black surround sits UNDER the
		# joystick and buttons instead of covering them.
		move_child.call_deferred(_crosshair, 0)
		# Ammo prompt under the crosshair: LOW AMMO / RELOAD / NO AMMO.
		_ammo_prompt = Label.new()
		_ammo_prompt.name = "AmmoPrompt"
		_ammo_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ammo_prompt.set_anchors_preset(Control.PRESET_CENTER)
		_ammo_prompt.offset_left = -260.0
		_ammo_prompt.offset_right = 260.0
		_ammo_prompt.offset_top = 58.0
		_ammo_prompt.offset_bottom = 104.0
		_ammo_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ammo_prompt.add_theme_font_size_override("font_size", 26)
		_ammo_prompt.add_theme_constant_override("outline_size", 7)
		_ammo_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		_ammo_prompt.visible = false
		add_child(_ammo_prompt)

	func _draw_crosshair() -> void:
		var c := _crosshair.size * 0.5
		var gap := _crosshair_spread
		var line_len := 8.0
		var col := Color(0.96, 0.98, 1.0, 0.88)
		if weapons != null and weapons.is_scoped():
			# Scope view: dark ring around the lens, fine reticle with mil dots.
			var sz := _crosshair.size
			var r := minf(sz.x, sz.y) * 0.47
			var w := maxf(sz.x, sz.y) * 1.2
			_crosshair.draw_arc(c, r + w * 0.5, 0.0, TAU, 96, Color(0, 0, 0, 1), w, true)
			_crosshair.draw_arc(c, r, 0.0, TAU, 96, Color(0.02, 0.02, 0.02, 0.85), 10.0, true)
			var rc := Color(0.02, 0.02, 0.02, 0.95)
			_crosshair.draw_line(c - Vector2(r, 0), c - Vector2(18, 0), rc, 2.0)
			_crosshair.draw_line(c + Vector2(18, 0), c + Vector2(r, 0), rc, 2.0)
			_crosshair.draw_line(c - Vector2(0, r), c - Vector2(0, 18), rc, 2.0)
			_crosshair.draw_line(c + Vector2(0, 18), c + Vector2(0, r), rc, 2.0)
			var theme: Dictionary = weapons.scope_theme()
			if not theme.is_empty():
				EvoScopeView.draw(_crosshair, c, r, int(theme["style"]), theme["col"], Time.get_ticks_msec() / 1000.0)
				return
			_crosshair.draw_line(c - Vector2(18, 0), c + Vector2(18, 0), Color(0.9, 0.1, 0.08, 0.9), 1.0)
			_crosshair.draw_line(c - Vector2(0, 18), c + Vector2(0, 18), Color(0.9, 0.1, 0.08, 0.9), 1.0)
			for i in range(1, 6):
				var d := float(i) * r * 0.12
				_crosshair.draw_circle(c + Vector2(d, 0), 2.0, rc)
				_crosshair.draw_circle(c - Vector2(d, 0), 2.0, rc)
				_crosshair.draw_circle(c + Vector2(0, d), 2.0, rc)
			return
		_crosshair.draw_circle(c, 1.8, col)
		for d: Dictionary in _dmg_dirs:
			var a := 1.0 - float(d["t"]) / 1.3
			if a <= 0.0:
				continue
			var cam := player.camera
			var v: Vector3 = cam.global_basis.inverse() * ((d["from"] as Vector3) - cam.global_position)
			var ang := atan2(v.x, -v.z) - PI * 0.5
			_crosshair.draw_arc(c, 120.0, ang - 0.32, ang + 0.32, 18, Color(1.0, 0.15, 0.1, 0.85 * a), 7.0, true)
		if _hit_t < 0.28:
			var a := 1.0 - _hit_t / 0.28
			var hc := Color(1.0, 0.25, 0.2, a) if _hit_kill else (Color(1.0, 0.85, 0.3, a) if _hit_head else Color(1, 1, 1, a))
			var r0 := 7.0 + (1.0 - a) * 3.0
			var r1 := r0 + (10.0 if _hit_kill else 7.0)
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var dv: Vector2 = d.normalized()
				_crosshair.draw_line(c + dv * r0, c + dv * r1, hc, 2.5 if _hit_kill else 2.0, true)
		if not player.is_ads_held:
			_crosshair.draw_line(c + Vector2(-gap - line_len, 0), c + Vector2(-gap, 0), col, 2.0)
			_crosshair.draw_line(c + Vector2(gap, 0), c + Vector2(gap + line_len, 0), col, 2.0)
			_crosshair.draw_line(c + Vector2(0, -gap - line_len), c + Vector2(0, -gap), col, 2.0)
			_crosshair.draw_line(c + Vector2(0, gap), c + Vector2(0, gap + line_len), col, 2.0)

	func _build_debug_and_top_bar() -> void:
		var top_hbox := HBoxContainer.new()
		top_hbox.name = "TopBar"
		top_hbox.position = Vector2(18.0, 14.0)
		top_hbox.add_theme_constant_override("separation", 12)
		add_child(top_hbox)

		var menu_btn := Button.new()
		menu_btn.text = "≡  MENU"
		menu_btn.custom_minimum_size = Vector2(110, 42)
		menu_btn.pressed.connect(_toggle_settings_panel)
		top_hbox.add_child(menu_btn)

		# Admin cheats (only while admin is on: secret code in the callsign box).
		var admin_btn := Button.new()
		admin_btn.text = "ADMIN"
		admin_btn.custom_minimum_size = Vector2(96, 42)
		admin_btn.add_theme_color_override("font_color", Color(1.0, 0.78, 0.3))
		admin_btn.visible = preload("res://game/util/admin.gd").is_on()
		top_hbox.add_child(admin_btn)
		var admin_panel = preload("res://game/ui/admin_panel.gd").new()
		admin_panel.game = game
		admin_panel.hud = self
		admin_panel.visible = false
		admin_panel.position = Vector2(18.0, 64.0)
		var admin_layer := CanvasLayer.new()
		admin_layer.layer = 60   # above the minimap and other HUD layers
		add_child(admin_layer)
		admin_layer.add_child(admin_panel)
		admin_btn.pressed.connect(func() -> void: admin_panel.visible = not admin_panel.visible)
		_admin_btn = admin_btn

		_debug_label = Label.new()
		_debug_label.name = "DebugOverlay"
		_debug_label.add_theme_font_size_override("font_size", 14)
		_debug_label.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85, 0.7))
		_debug_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_debug_label.add_theme_constant_override("outline_size", 3)
		top_hbox.add_child(_debug_label)

	func _build_combat_hud() -> void:
		var panel := VBoxContainer.new()
		panel.name = "AmmoPanel"
		panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		panel.offset_left = -260.0
		panel.offset_right = -20.0
		panel.offset_top = 14.0
		panel.alignment = BoxContainer.ALIGNMENT_END
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_weapon_label = Label.new()
		_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_weapon_label.add_theme_font_size_override("font_size", 15)
		_weapon_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92, 0.9))
		_weapon_label.add_theme_constant_override("outline_size", 4)
		_weapon_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		panel.add_child(_weapon_label)
		var arow := HBoxContainer.new()
		arow.alignment = BoxContainer.ALIGNMENT_END
		arow.add_theme_constant_override("separation", 6)
		arow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(arow)
		_mag_label = Label.new()
		_mag_label.add_theme_font_override("font", load("res://assets/fonts/Rajdhani-Bold.ttf"))
		_mag_label.add_theme_font_size_override("font_size", 46)
		_mag_label.add_theme_constant_override("outline_size", 6)
		_mag_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		arow.add_child(_mag_label)
		_ammo_label = Label.new()
		_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_ammo_label.add_theme_font_size_override("font_size", 22)
		_ammo_label.add_theme_constant_override("outline_size", 5)
		_ammo_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		_ammo_label.add_theme_color_override("font_color", Color(0.8, 0.84, 0.9))
		arow.add_child(_ammo_label)

		_health_bar = ProgressBar.new()
		_health_bar.name = "Health"
		_health_bar.max_value = 100.0
		_health_bar.value = 100.0
		_health_bar.show_percentage = false
		_health_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_health_bar.offset_left = -145.0
		_health_bar.offset_right = 145.0
		_health_bar.offset_top = -32.0
		_health_bar.offset_bottom = -20.0
		_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.35, 0.9, 0.55, 0.85)
		fill.set_corner_radius_all(3)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.05, 0.06, 0.08, 0.55)
		bg.set_corner_radius_all(3)
		_health_bar.add_theme_stylebox_override("fill", fill)
		_health_bar.add_theme_stylebox_override("background", bg)
		add_child(_health_bar)
		# Weapon table: every weapon you carry, tap one to switch to it.
		_weapon_bar = HBoxContainer.new()
		_weapon_bar.name = "WeaponTable"
		_weapon_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_weapon_bar.offset_left = -300.0
		_weapon_bar.offset_right = 300.0
		_weapon_bar.offset_top = -92.0
		_weapon_bar.offset_bottom = -44.0
		_weapon_bar.alignment = BoxContainer.ALIGNMENT_CENTER
		_weapon_bar.add_theme_constant_override("separation", 6)
		_weapon_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_weapon_bar)
		# Names drawn in a second row on top, so all boxes batch into one draw
		# and all text into another (box/text/box/text cost a draw call each).
		_weapon_names = HBoxContainer.new()
		_weapon_names.name = "WeaponNames"
		_weapon_names.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_weapon_names.offset_left = -300.0
		_weapon_names.offset_right = 300.0
		_weapon_names.offset_top = -92.0
		_weapon_names.offset_bottom = -44.0
		_weapon_names.alignment = BoxContainer.ALIGNMENT_CENTER
		_weapon_names.add_theme_constant_override("separation", 6)
		_weapon_names.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_weapon_names)
		_hp_label = Label.new()
		_hp_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_hp_label.offset_left = -215.0
		_hp_label.offset_right = -152.0
		_hp_label.offset_top = -44.0
		_hp_label.offset_bottom = -12.0
		_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_hp_label.add_theme_font_override("font", load("res://assets/fonts/Rajdhani-Bold.ttf"))
		_hp_label.add_theme_font_size_override("font_size", 26)
		_hp_label.add_theme_constant_override("outline_size", 5)
		_hp_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		_hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_hp_label)

		_view_btn = Button.new()
		_view_btn.text = "SHOWCASE VIEW"
		_view_btn.toggle_mode = true
		_view_btn.visible = false
		_view_btn.custom_minimum_size = Vector2(190, 46)
		_view_btn.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_view_btn.offset_left = -95.0
		_view_btn.offset_right = 95.0
		_view_btn.offset_top = 70.0
		_view_btn.toggled.connect(func(on: bool) -> void:
			if weapons != null:
				weapons.set_showcase(on)
		)
		add_child(_view_btn)

		if weapons != null:
			fire_state_changed.connect(weapons.set_trigger)
			reload_requested.connect(weapons.request_reload)
			inspect_tapped.connect(func() -> void: weapons.request_inspect(false))
			inspect_held.connect(func() -> void: weapons.request_inspect(true))
			swap_requested.connect(weapons.request_swap)
			weapons.hit_confirmed.connect(_on_hit_confirmed)
			weapons.ammo_changed.connect(_refresh_ammo)
			weapons.weapon_changed.connect(func(_n: String) -> void:
				_refresh_ammo()
				_refresh_weapon_bar()
			)
			weapons.slots_changed.connect(_refresh_weapon_bar)
			_refresh_ammo()
			_refresh_weapon_bar()

	func _build_match_hud() -> void:
		_vignette = TextureRect.new()
		var g := Gradient.new()
		g.set_color(0, Color(0.6, 0.0, 0.0, 0.0))
		g.set_color(1, Color(0.55, 0.0, 0.0, 0.85))
		g.add_point(0.55, Color(0.6, 0.0, 0.0, 0.0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.05, 0.5)
		_vignette.texture = gt
		_vignette.stretch_mode = TextureRect.STRETCH_SCALE
		_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vignette.modulate.a = 0.0
		add_child(_vignette)
		move_child(_vignette, 0)

		_feed_box = VBoxContainer.new()
		_feed_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_feed_box.offset_left = -360.0
		_feed_box.offset_right = -20.0
		_feed_box.offset_top = 92.0
		_feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_feed_box)

		_death_label = Label.new()
		_death_label.set_anchors_preset(Control.PRESET_CENTER)
		_death_label.offset_left = -300.0
		_death_label.offset_right = 300.0
		_death_label.offset_top = -255.0
		_death_label.offset_bottom = -175.0
		_death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_death_label.add_theme_font_size_override("font_size", 28)
		_death_label.add_theme_constant_override("outline_size", 8)
		_death_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_death_label.visible = false
		add_child(_death_label)

		_toast_label = Label.new()
		_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_toast_label.offset_left = -360.0
		_toast_label.offset_right = 360.0
		_toast_label.offset_top = 124.0
		_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast_label.add_theme_font_size_override("font_size", 20)
		_toast_label.add_theme_constant_override("outline_size", 6)
		_toast_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_toast_label)

		var top_bar := get_node("TopBar") as HBoxContainer
		var emote_btn := Button.new()
		emote_btn.text = "EMOTE"
		emote_btn.custom_minimum_size = Vector2(90, 44)
		emote_btn.pressed.connect(func() -> void:
			_emote_panel.visible = not _emote_panel.visible
		)
		top_bar.add_child(emote_btn)
		top_bar.move_child(emote_btn, 1)
		_build_emote_panel()

		var score_btn := Button.new()
		score_btn.text = "SCORE"
		score_btn.custom_minimum_size = Vector2(90, 44)
		score_btn.pressed.connect(func() -> void:
			_score_panel.visible = not _score_panel.visible
			_refresh_scores()
		)
		top_bar.add_child(score_btn)
		top_bar.move_child(score_btn, 1)
		_net_label = Label.new()
		_net_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
		_net_label.add_theme_font_size_override("font_size", 17)
		var chip := StyleBoxFlat.new()
		chip.bg_color = Color(0.03, 0.04, 0.06, 0.65)
		chip.set_corner_radius_all(3)
		chip.content_margin_left = 12
		chip.content_margin_right = 12
		chip.content_margin_top = 6
		chip.content_margin_bottom = 6
		_net_label.add_theme_stylebox_override("normal", chip)
		top_bar.add_child(_net_label)

		_score_panel = PanelContainer.new()
		_score_panel.visible = false
		_score_panel.set_anchors_preset(Control.PRESET_CENTER)
		_score_panel.offset_left = -230.0
		_score_panel.offset_right = 230.0
		_score_panel.offset_top = -170.0
		_score_panel.offset_bottom = 170.0
		_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_score_panel)
		var sv := VBoxContainer.new()
		_score_panel.add_child(sv)
		var st := Label.new()
		st.text = "SCOREBOARD"
		_score_title = st
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sv.add_child(st)
		_score_grid = GridContainer.new()
		_score_grid.columns = 3
		_score_grid.add_theme_constant_override("h_separation", 30)
		sv.add_child(_score_grid)

		if game != null:
			game.hud_event.connect(_on_game_event)
		if weapons != null:
			weapons.grenades_changed.connect(func(n: int) -> void:
				var b: TouchActionButton = _buttons["grenade"]
				b.label_text = "NADE %d" % n
				b.queue_redraw()
			)

	var _emote_panel: PanelContainer

	func _build_emote_panel() -> void:
		_emote_panel = PanelContainer.new()
		_emote_panel.visible = false
		_emote_panel.set_anchors_preset(Control.PRESET_CENTER)
		_emote_panel.offset_left = -280.0
		_emote_panel.offset_right = 280.0
		_emote_panel.offset_top = -150.0
		_emote_panel.offset_bottom = 150.0
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.06, 0.08, 0.85)
		sb.set_corner_radius_all(12)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 10
		sb.content_margin_bottom = 10
		_emote_panel.add_theme_stylebox_override("panel", sb)
		add_child(_emote_panel)
		var v := VBoxContainer.new()
		_emote_panel.add_child(v)
		var t := Label.new()
		t.text = "EMOTES"
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
		v.add_child(t)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		v.add_child(grid)
		for e: String in preload("res://game/actors/soldier.gd").EMOTES.keys():
			var b := Button.new()
			b.text = e
			b.custom_minimum_size = Vector2(170, 52)
			b.pressed.connect(func() -> void:
				_emote_panel.visible = false
				if game != null:
					game.local_emote(e)
			)
			grid.add_child(b)

	func toast(text: String, duration: float = 3.0) -> void:
		_toast_label.text = text
		_toast_t = duration

	func _on_game_event(kind: String, data: Dictionary) -> void:
		match kind:
			"health":
				var hp := int(data["hp"])
				if hp < _health:
					_dmg_flash = 1.0
				_health = hp
				_health_bar.value = hp
				var fill := _health_bar.get_theme_stylebox("fill") as StyleBoxFlat
				fill.bg_color = Color(0.35, 0.9, 0.55, 0.85) if hp > 50 else (Color(1.0, 0.75, 0.25, 0.9) if hp > 25 else Color(1.0, 0.3, 0.25, 0.95))
			"damage":
				_dmg_dirs.append({"from": data["from"], "t": 0.0})
				if _dmg_dirs.size() > 4:
					_dmg_dirs.pop_front()
			"died":
				release_all_touches()
				_dead_t = 0.0
				var w := String(data.get("weapon", ""))
				_death_text = "KILLED BY %s  [%s]%s" % [data.get("killer", "?"), w, "  HEADSHOT" if bool(data.get("head", false)) else ""]
				_death_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
				_death_label.visible = true
			"spawn":
				release_all_touches()
				_dead_t = -1.0
				_death_label.visible = false
				_dmg_dirs.clear()
				_health = 100
				_health_bar.value = 100
			"feed":
				_refresh_feed()
				_refresh_scores()
			"roster":
				_refresh_scores()
			"status":
				toast(String(data.get("text", "")))
			"match_over":
				_over_t = 0.0
				_death_label.visible = true
				_death_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
				var win := String(data.get("winner", "?"))
				if win == "YOU":
					_death_label.text = "VICTORY  •  YOU WIN THE MATCH\nNew match starting..."
				elif data.has("place"):
					_death_label.text = "%s WINS  •  You placed #%d of %d\nNew match starting..." % [win, int(data["place"]), int(data["players"])]
				else:
					_death_label.text = "%s WINS THE MATCH\nNew match starting..." % win
				_score_panel.visible = true
				_refresh_scores()

	func _refresh_feed() -> void:
		for c in _feed_box.get_children():
			c.queue_free()
		if game == null:
			return
		for e: Dictionary in game.kill_feed:
			var mine := String(e["killer"]) == "YOU"
			var me_dead := String(e["victim"]) == "YOU"
			var chip := PanelContainer.new()
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.45, 0.3, 0.05, 0.75) if mine else (Color(0.45, 0.08, 0.06, 0.75) if me_dead else Color(0.03, 0.04, 0.06, 0.62))
			sb.set_corner_radius_all(3)
			sb.skew = Vector2(0.2, 0)
			sb.content_margin_left = 10
			sb.content_margin_right = 12
			sb.content_margin_top = 2
			sb.content_margin_bottom = 2
			chip.add_theme_stylebox_override("panel", sb)
			chip.size_flags_horizontal = Control.SIZE_SHRINK_END
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var l := Label.new()
			l.text = "%s   %s%s   %s" % [e["killer"], e["weapon"], "  ◎" if bool(e["head"]) else "", e["victim"]]
			l.add_theme_font_size_override("font_size", 16)
			l.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6) if mine else Color(0.95, 0.96, 0.98))
			var evo_gun := String(e.get("evo", ""))
			if evo_gun != "" and Evo.is_evo(evo_gun):
				# Evo kill: the skin's emblem and colours.
				var th := Evo.theme(evo_gun)
				var ca: Color = th["a"]
				sb.bg_color = Color(ca.r * 0.35, ca.g * 0.35, ca.b * 0.35, 0.82)
				sb.border_color = th["b"]
				sb.set_border_width_all(1)
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 6)
				row.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row.add_child(preload("res://game/ui/evo_badge.gd").make(evo_gun, 20.0))
				row.add_child(l)
				chip.add_child(row)
			else:
				chip.add_child(l)
			chip.set_meta("entry", e)
			_feed_box.add_child(chip)

	func _refresh_scores() -> void:
		if game == null or _score_grid == null:
			return
		if _score_title != null:
			_score_title.text = "SCOREBOARD   (first to %d kills)" % game.kill_limit()
		for c in _score_grid.get_children():
			c.queue_free()
		for h in ["PLAYER", "KILLS", "DEATHS"]:
			var hl := Label.new()
			hl.text = h
			hl.add_theme_color_override("font_color", Color(0.55, 0.8, 0.95))
			_score_grid.add_child(hl)
		for r: Dictionary in game.scoreboard():
			for v in [r["name"], str(r["kills"]), str(r["deaths"])]:
				var l := Label.new()
				l.text = String(v)
				if bool(r["me"]):
					l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
				_score_grid.add_child(l)

	func _refresh_weapon_bar() -> void:
		if weapons == null or _weapon_bar == null or weapons.weapons.is_empty():
			return
		for c in _weapon_bar.get_children():
			c.queue_free()
		for c in _weapon_names.get_children():
			c.queue_free()
		for s: Dictionary in weapons.slots():
			var idx: int = s["idx"]
			var b := Button.new()
			var nm := Label.new()
			nm.text = String(s["short"])
			nm.custom_minimum_size = Vector2(104, 46)
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			nm.add_theme_font_size_override("font_size", 16)
			nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nm.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05) if idx == weapons.cur else Color(0.92, 0.94, 0.97))
			_weapon_names.add_child(nm)
			b.custom_minimum_size = Vector2(104, 46)
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_font_size_override("font_size", 16)
			var on: bool = idx == weapons.cur
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.95, 0.62, 0.2, 0.85) if on else Color(0.05, 0.06, 0.08, 0.55)
			sb.border_color = Color(1, 1, 1, 0.5 if on else 0.15)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(6)
			for st in ["normal", "hover", "pressed", "focus"]:
				b.add_theme_stylebox_override(st, sb)
			b.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05) if on else Color(0.92, 0.94, 0.97))
			b.pressed.connect(func() -> void: weapons.select_weapon(idx))
			_weapon_bar.add_child(b)

	func _refresh_ammo() -> void:
		if weapons == null:
			return
		_weapon_label.text = weapons.weapon_name()
		var w: Dictionary = weapons.current()
		if weapons.is_melee():
			_mag_label.text = "—"
			_ammo_label.text = ""
		else:
			_mag_label.text = str(int(w["ammo"]))
			_ammo_label.text = "/ %d" % int(w["reserve"])
		var low := not weapons.is_melee() and int(w["ammo"]) <= int(int(w["def"]["mag"]) * 0.25)
		_mag_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if low else Color(0.97, 0.98, 1.0))

	## Tells you when the magazine runs low or empty, and what to do about it.
	func _update_ammo_prompt(delta: float) -> void:
		if _ammo_prompt == null:
			return
		_ammo_prompt_t += delta
		var text := ""
		var col := Color(1, 1, 1)
		var pulse := false
		var reload_hint := false
		var dead := game != null and not game.alive
		if weapons != null and not weapons.weapons.is_empty() and not weapons.is_melee() and not dead and not weapons.is_scoped():
			var w: Dictionary = weapons.current()
			var ammo := int(w["ammo"])
			var reserve := int(w["reserve"])
			var mag := int(w["def"]["mag"])
			if String(weapons.action_kind) == "reload":
				text = "RELOADING..."
				col = Color(0.85, 0.9, 1.0)
			elif ammo <= 0 and reserve > 0:
				text = "RELOAD"
				col = Color(1.0, 0.35, 0.3)
				pulse = true
				reload_hint = true
			elif ammo <= 0:
				var other := false
				for o: Dictionary in weapons.weapons:
					if o != w and not bool(o["def"].get("melee", false)) and int(o["ammo"]) + int(o["reserve"]) > 0:
						other = true
				text = "NO AMMO  •  %s" % ("SWITCH WEAPON" if other else "PICK UP A GUN")
				col = Color(1.0, 0.3, 0.25)
				pulse = true
			elif ammo <= maxi(1, int(mag * 0.25)):
				text = "LOW AMMO" if reserve > 0 else "LAST BULLETS  •  NO SPARE AMMO"
				col = Color(1.0, 0.8, 0.3)
				reload_hint = reserve > 0
		_ammo_prompt.visible = text != ""
		if text != "":
			_ammo_prompt.text = text
			var a := 0.55 + 0.45 * absf(sin(_ammo_prompt_t * 5.0)) if pulse else 1.0
			_ammo_prompt.add_theme_color_override("font_color", Color(col.r, col.g, col.b, a))
		# Make the reload button glow while a reload is needed.
		if _buttons.has("reload"):
			var rb: Control = _buttons["reload"]
			rb.modulate = Color(1.0, 0.55 + 0.45 * absf(sin(_ammo_prompt_t * 5.0)), 0.5, 1.0) if reload_hint else Color(1, 1, 1, 1)

	func _on_hit_confirmed(killed: bool, headshot: bool) -> void:
		_hit_t = 0.0
		_hit_kill = killed
		_hit_head = headshot

	func _build_settings_panel() -> void:
		_settings_panel = PanelContainer.new()
		_settings_panel.name = "SettingsPanel"
		_settings_panel.visible = false
		_settings_panel.custom_minimum_size = Vector2(480, 0)
		_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
		_settings_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_settings_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		var psb := UITheme.box(Color(0.045, 0.055, 0.075, 0.97), 6, 0.0, Color(1, 1, 1, 0.08), 1)
		psb.border_width_top = 4
		psb.border_color = UITheme.ACCENT
		psb.content_margin_left = 24
		psb.content_margin_right = 24
		psb.content_margin_top = 16
		psb.content_margin_bottom = 18
		_settings_panel.add_theme_stylebox_override("panel", psb)
		add_child(_settings_panel)

		var sscroll := ScrollContainer.new()
		sscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sscroll.custom_minimum_size = Vector2(500, minf(560.0, get_viewport().get_visible_rect().size.y - 80.0))
		_settings_panel.add_child(sscroll)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 12)
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sscroll.add_child(vbox)

		var title := Label.new()
		title.text = "SETTINGS"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 28)
		title.add_theme_color_override("font_color", UITheme.ACCENT_2)
		vbox.add_child(title)

		var sens_label := Label.new()
		sens_label.text = "Look Sensitivity: %.2f" % controls_config.look_sensitivity
		vbox.add_child(sens_label)
		var sens_slider := HSlider.new()
		sens_slider.min_value = 0.08
		sens_slider.max_value = 0.70
		sens_slider.step = 0.01
		sens_slider.value = controls_config.look_sensitivity
		sens_slider.custom_minimum_size = Vector2(0, 36)
		sens_slider.value_changed.connect(func(v: float) -> void:
			controls_config.look_sensitivity = v
			sens_label.text = "Look Sensitivity: %.2f" % v
		)
		vbox.add_child(sens_slider)

		var fov_label := Label.new()
		fov_label.text = "Base FOV: %d" % int(player.cam_config.base_fov)
		vbox.add_child(fov_label)
		var fov_slider := HSlider.new()
		fov_slider.min_value = 65.0
		fov_slider.max_value = 100.0
		fov_slider.step = 1.0
		fov_slider.value = player.cam_config.base_fov
		fov_slider.custom_minimum_size = Vector2(0, 36)
		fov_slider.value_changed.connect(func(v: float) -> void:
			player.camera_feel.set_base_fov(v)
			fov_label.text = "Base FOV: %d" % int(v)
		)
		vbox.add_child(fov_slider)

		var gyro_check := CheckButton.new()
		gyro_check.text = "Gyroscope Aiming"
		gyro_check.button_pressed = controls_config.gyro_enabled
		gyro_check.custom_minimum_size = Vector2(0, 40)
		gyro_check.toggled.connect(func(on: bool) -> void:
			controls_config.gyro_enabled = on
		)
		vbox.add_child(gyro_check)

		var gyro_label := Label.new()
		gyro_label.text = "Gyro Sensitivity: %.2f" % controls_config.gyro_sensitivity
		vbox.add_child(gyro_label)
		var gyro_slider := HSlider.new()
		gyro_slider.min_value = 0.30
		gyro_slider.max_value = 3.00
		gyro_slider.step = 0.05
		gyro_slider.value = controls_config.gyro_sensitivity
		gyro_slider.custom_minimum_size = Vector2(0, 36)
		gyro_slider.value_changed.connect(func(v: float) -> void:
			controls_config.gyro_sensitivity = v
			gyro_label.text = "Gyro Sensitivity: %.2f" % v
		)
		vbox.add_child(gyro_slider)

		var anim_label := Label.new()
		anim_label.text = "Animation Intensity: 100%"
		vbox.add_child(anim_label)
		var anim_slider := HSlider.new()
		anim_slider.min_value = 0.0
		anim_slider.max_value = 1.5
		anim_slider.step = 0.05
		anim_slider.value = 1.0
		anim_slider.custom_minimum_size = Vector2(0, 36)
		anim_slider.value_changed.connect(func(v: float) -> void:
			anim_label.text = "Animation Intensity: %d%%" % int(round(v * 100.0))
			player.camera_feel.bob_scale = v
			if weapons != null:
				weapons.anim_intensity = v
		)
		vbox.add_child(anim_slider)

		if world != null:
			var gfx_row := HBoxContainer.new()
			gfx_row.add_theme_constant_override("separation", 10)
			vbox.add_child(gfx_row)
			var gfx_label := Label.new()
			gfx_label.text = "Graphics"
			gfx_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gfx_row.add_child(gfx_label)
			var gfx_opt := OptionButton.new()
			gfx_opt.custom_minimum_size = Vector2(170, 44)
			for qname: String in PortWorldScript.QUALITY_NAMES:
				gfx_opt.add_item(qname)
			gfx_opt.select(world.quality)
			gfx_opt.item_selected.connect(func(idx: int) -> void:
				world.apply_quality(idx, true)
			)
			world.quality_changed.connect(func(q: int) -> void:
				gfx_opt.select(q)
			)
			gfx_row.add_child(gfx_opt)

			var fps_row := HBoxContainer.new()
			fps_row.add_theme_constant_override("separation", 10)
			vbox.add_child(fps_row)
			var fps_label := Label.new()
			fps_label.text = "Frame rate (30 = steadier, cooler phone)"
			fps_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			fps_row.add_child(fps_label)
			var fps_opt := OptionButton.new()
			fps_opt.custom_minimum_size = Vector2(170, 44)
			fps_opt.add_item("30 FPS")
			fps_opt.add_item("60 FPS")
			fps_opt.select(0 if world.fps_cap <= 30 else 1)
			fps_opt.item_selected.connect(func(idx: int) -> void:
				world.set_fps_cap(30 if idx == 0 else 60, true)
			)
			fps_row.add_child(fps_opt)

			var res_check := CheckButton.new()
			res_check.text = "Auto resolution (drops sharpness to keep FPS smooth)"
			res_check.button_pressed = world.auto_res
			res_check.toggled.connect(func(on: bool) -> void: world.set_auto_res(on, true))
			vbox.add_child(res_check)

			var bake_node: Node = world.get_node_or_null("RenderBake")
			if bake_node != null:
				var bake_check := CheckButton.new()
				bake_check.text = "Baked shadows (turn off for more FPS on weak phones)"
				bake_check.button_pressed = bool(bake_node.get("enabled"))
				bake_check.toggled.connect(func(on: bool) -> void: bake_node.call("set_enabled", on))
				vbox.add_child(bake_check)

			var kc_check := CheckButton.new()
			kc_check.text = "Kill cam (replay of how you were eliminated)"
			var kc_cfg := ConfigFile.new()
			kc_cfg.load("user://graphics.cfg")
			kc_check.button_pressed = bool(kc_cfg.get_value("gameplay", "kill_cam", true))
			kc_check.toggled.connect(func(on: bool) -> void:
				if game != null:
					game.killcam.call("set_enabled", on)
			)
			vbox.add_child(kc_check)

			var perf_btn := Button.new()
			perf_btn.text = "Run performance test (30 s, stay in the match)"
			perf_btn.custom_minimum_size = Vector2(0, 48)
			perf_btn.pressed.connect(func() -> void:
				_settings_panel.visible = false
				preload("res://game/util/perf_test.gd").run(get_parent())
			)
			vbox.add_child(perf_btn)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		vbox.add_child(hbox)

		var edit_hud_btn := Button.new()
		edit_hud_btn.text = "Edit HUD Layout"
		edit_hud_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit_hud_btn.custom_minimum_size = Vector2(0, 46)
		edit_hud_btn.pressed.connect(func() -> void:
			_settings_panel.visible = false
			_set_edit_mode(true)
		)
		hbox.add_child(edit_hud_btn)

		var leave_btn := Button.new()
		leave_btn.text = "Leave Match"
		leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		leave_btn.custom_minimum_size = Vector2(0, 46)
		leave_btn.pressed.connect(func() -> void:
			_settings_panel.visible = false
			if game != null:
				game.leave(true)
		)
		hbox.add_child(leave_btn)

		var close_btn := Button.new()
		close_btn.text = "Resume"
		close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		close_btn.custom_minimum_size = Vector2(0, 46)
		close_btn.pressed.connect(func() -> void:
			_settings_panel.visible = false
		)
		hbox.add_child(close_btn)

	func _build_edit_toolbar() -> void:
		_edit_toolbar = PanelContainer.new()
		_edit_toolbar.name = "HUDEditToolbar"
		_edit_toolbar.visible = false
		_edit_toolbar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		_edit_toolbar.offset_left = 220.0
		_edit_toolbar.offset_right = -220.0
		_edit_toolbar.offset_top = 12.0
		add_child(_edit_toolbar)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 12)
		_edit_toolbar.add_child(hbox)

		_selected_label = Label.new()
		_selected_label.text = "Btn: FIRE"
		hbox.add_child(_selected_label)

		_size_slider = HSlider.new()
		_size_slider.min_value = 0.65
		_size_slider.max_value = 1.55
		_size_slider.step = 0.02
		_size_slider.custom_minimum_size = Vector2(180, 36)
		_size_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_size_slider.value_changed.connect(_on_editor_size_changed)
		hbox.add_child(_size_slider)

		var reset_btn := Button.new()
		reset_btn.text = "Reset"
		reset_btn.custom_minimum_size = Vector2(80, 42)
		reset_btn.pressed.connect(_on_editor_reset)
		hbox.add_child(reset_btn)

		var save_btn := Button.new()
		save_btn.text = "Save & Exit"
		save_btn.custom_minimum_size = Vector2(115, 42)
		save_btn.pressed.connect(_on_editor_save_and_exit)
		hbox.add_child(save_btn)

	func _toggle_settings_panel() -> void:
		if _edit_mode:
			return
		_settings_panel.visible = not _settings_panel.visible
		if _settings_panel.visible:
			_settings_panel.position = (get_viewport().get_visible_rect().size - _settings_panel.size) * 0.5

	## Pre-draws every button's three looks into one shared texture.
	var _baking := false
	func _bake_buttons() -> void:
		if _baking or _buttons.is_empty():
			return
		_baking = true
		var btns: Array = _buttons.values()
		var cell := Vector2.ZERO
		for b: TouchActionButton in btns:
			cell = cell.max(b.size)
		cell = (cell + Vector2(4, 4)).ceil()
		var vp := SubViewport.new()
		vp.disable_3d = true
		vp.transparent_bg = true
		vp.size = Vector2i(int(cell.x) * 3, int(cell.y) * btns.size())
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(vp)
		var sizes: Array = []
		for i in btns.size():
			var b: TouchActionButton = btns[i]
			sizes.append(b.size)
			for st in 3:
				var p := TouchActionButton.new()
				p.painter = true
				p.action_id = b.action_id
				p.label_text = b.label_text
				p.accent_color = b.accent_color
				p.button_scale = b.button_scale
				p.is_pressed_state = st == 1
				p.is_toggled_on = st == 2
				p.position = Vector2(st * cell.x, i * cell.y)
				vp.add_child(p)
				p.size = b.size
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		vp.queue_free()
		_baking = false
		if img == null or img.is_empty():
			return
		var tex := ImageTexture.create_from_image(img)
		for i in btns.size():
			var b: TouchActionButton = btns[i]
			if not is_instance_valid(b) or not b.size.is_equal_approx(sizes[i]):
				continue
			b.baked_tex = tex
			b.baked_regions = [Rect2(Vector2(0, i * cell.y), b.size), Rect2(Vector2(cell.x, i * cell.y), b.size), Rect2(Vector2(cell.x * 2.0, i * cell.y), b.size)]
			b.baked_size = b.size
			b._refresh_mat()

	func _set_edit_mode(enabled: bool) -> void:
		if not enabled:
			_bake_buttons.call_deferred()
		_edit_mode = enabled
		_edit_toolbar.visible = enabled
		for id in _buttons.keys():
			var btn: TouchActionButton = _buttons[id]
			btn.edit_mode = enabled
			btn.is_selected_in_editor = (id == _selected_button_id)
			btn.release_finger()
			btn.queue_redraw()
		if enabled:
			_select_editor_button(_selected_button_id)

	func _select_editor_button(id: String) -> void:
		_selected_button_id = id
		for k in _buttons.keys():
			var b: TouchActionButton = _buttons[k]
			b.is_selected_in_editor = (k == id)
			b.queue_redraw()
		var sel: TouchActionButton = _buttons[id]
		_selected_label.text = "Btn: " + sel.label_text
		_size_slider.set_value_no_signal(sel.button_scale)

	func _on_editor_size_changed(val: float) -> void:
		if not _buttons.has(_selected_button_id):
			return
		var btn: TouchActionButton = _buttons[_selected_button_id]
		btn.apply_layout(btn.normalized_pos, val, get_viewport().get_visible_rect().size)
		_layout_data[_selected_button_id]["scale"] = val

	func _on_editor_reset() -> void:
		_layout_data = HUDLayoutStore.get_defaults()
		_on_viewport_resized()
		_select_editor_button(_selected_button_id)

	func _on_editor_save_and_exit() -> void:
		HUDLayoutStore.save_layout(_layout_data)
		_set_edit_mode(false)

	func _on_viewport_resized() -> void:
		var vp := get_viewport().get_visible_rect().size
		if _joystick != null:
			_joystick.set_rest_position(Vector2(vp.x * 0.14, vp.y * 0.72))
		for id in _buttons.keys():
			var btn: TouchActionButton = _buttons[id]
			var entry: Dictionary = _layout_data.get(id, {"x": 0.8, "y": 0.7, "scale": 1.0})
			btn.apply_layout(Vector2(entry["x"], entry["y"]), entry["scale"], vp)
		_bake_buttons.call_deferred()
		if _settings_panel != null and _settings_panel.visible:
			_settings_panel.position = (vp - _settings_panel.size) * 0.5

	func _input(event: InputEvent) -> void:
		if not visible or _settings_panel.visible or (_emote_panel != null and _emote_panel.visible):
			# Hidden (kill cam, menus): still let go of anything a finger
			# lifts from, or fire/aim stay held after you respawn.
			if event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
				_release_finger((event as InputEventScreenTouch).index)
			return

		if _edit_mode:
			_handle_editor_touch(event)
			return

		if event is InputEventScreenTouch:
			_handle_touch_event(event as InputEventScreenTouch)
		elif event is InputEventScreenDrag:
			_handle_drag_event(event as InputEventScreenDrag)

	func _handle_editor_touch(event: InputEvent) -> void:
		var vp := get_viewport().get_visible_rect().size
		if event is InputEventScreenTouch:
			var touch := event as InputEventScreenTouch
			if touch.pressed and _editor_drag_finger == -1:
				if _edit_toolbar.get_global_rect().has_point(touch.position):
					return
				for id in _buttons.keys():
					var btn: TouchActionButton = _buttons[id]
					if btn.get_global_rect().has_point(touch.position):
						_editor_drag_finger = touch.index
						_select_editor_button(id)
						var center := btn.position + btn.size * 0.5
						_editor_drag_offset = center - touch.position
						get_viewport().set_input_as_handled()
						return
			elif not touch.pressed and touch.index == _editor_drag_finger:
				_editor_drag_finger = -1
				get_viewport().set_input_as_handled()
		elif event is InputEventScreenDrag:
			var drag := event as InputEventScreenDrag
			if drag.index == _editor_drag_finger and _buttons.has(_selected_button_id):
				var btn: TouchActionButton = _buttons[_selected_button_id]
				var new_center := drag.position + _editor_drag_offset
				var norm := Vector2(new_center.x / maxf(1.0, vp.x), new_center.y / maxf(1.0, vp.y))
				btn.apply_layout(norm, btn.button_scale, vp)
				_layout_data[_selected_button_id]["x"] = btn.normalized_pos.x
				_layout_data[_selected_button_id]["y"] = btn.normalized_pos.y
				get_viewport().set_input_as_handled()

	func _handle_touch_event(touch: InputEventScreenTouch) -> void:
		var vp := get_viewport().get_visible_rect().size
		if touch.pressed:
			for id in _buttons.keys():
				var btn: TouchActionButton = _buttons[id]
				if btn.active_finger == -1 and btn.get_global_rect().has_point(touch.position):
					btn.set_pressed_finger(touch.index)
					return

			if touch.position.x < 180.0 and touch.position.y < 75.0:
				return

			for blk in get_tree().get_nodes_in_group("hud_block"):
				var bc := blk as Control
				if bc.is_visible_in_tree() and bc.get_global_rect().has_point(touch.position):
					return

			if touch.position.x < vp.x * 0.45 and _joystick.active_finger == -1:
				_joystick.begin_touch(touch.index, touch.position)
				return

			if _look_finger == -1:
				_look_finger = touch.index
		else:
			if touch.index == _joystick.active_finger:
				_joystick.end_touch()
				return
			if touch.index == _look_finger:
				_look_finger = -1
				return
			for id in _buttons.keys():
				var btn: TouchActionButton = _buttons[id]
				if btn.active_finger == touch.index:
					btn.release_finger()
					return

	func _handle_drag_event(drag: InputEventScreenDrag) -> void:
		if drag.index == _joystick.active_finger:
			_joystick.drag_touch(drag.position)
			return
		if drag.index == _look_finger:
			player.add_look_delta(drag.relative)
			return
		for id in ["fire", "ads"]:
			var btn: TouchActionButton = _buttons[id]
			if btn.active_finger == drag.index and _look_finger == -1:
				player.add_look_delta(drag.relative)
				return

	func _release_finger(index: int) -> void:
		if index == _joystick.active_finger:
			_joystick.end_touch()
		if index == _look_finger:
			_look_finger = -1
		for id in _buttons.keys():
			var btn: TouchActionButton = _buttons[id]
			if btn.active_finger == index:
				btn.release_finger()

	## Lets go of every button, the joystick and the look finger (when the HUD
	## is hidden, and on death/respawn), so nothing stays pressed.
	func release_all_touches() -> void:
		for id in _buttons.keys():
			var btn: TouchActionButton = _buttons[id]
			if btn.active_finger != -1 or btn.is_pressed_state:
				btn.release_finger()
		if _joystick != null and _joystick.active_finger != -1:
			_joystick.end_touch()
		_look_finger = -1
		if player != null:
			player.set_ads_held(false)
		fire_state_changed.emit(false)

	func _on_action_pressed(action_id: String) -> void:
		match action_id:
			"jump":
				player.request_jump()
			"crouch":
				player.request_crouch_or_slide()
			"ads":
				player.set_ads_held(true)
			"lean_l":
				player.toggle_lean(-1)
			"lean_r":
				player.toggle_lean(1)
			"fire":
				fire_state_changed.emit(true)
				_crosshair_spread = 22.0
			"reload":
				reload_requested.emit()
			"swap":
				swap_requested.emit()
			"grenade":
				if weapons != null:
					weapons.request_grenade()
			"inspect":
				_inspect_press_time = Time.get_ticks_msec() * 0.001
				_inspect_hold_fired = false

	func _on_action_released(action_id: String) -> void:
		match action_id:
			"ads":
				player.set_ads_held(false)
			"fire":
				fire_state_changed.emit(false)
			"inspect":
				if _inspect_press_time > 0.0 and not _inspect_hold_fired:
					inspect_tapped.emit()
				_inspect_press_time = -1.0

	func _process(delta: float) -> void:
		if _admin_btn != null and _admin_btn.visible != preload("res://game/util/admin.gd").is_on():
			_admin_btn.visible = not _admin_btn.visible
		var _pt := Time.get_ticks_usec()
		_hud_process(delta)
		Prof.add("hud", Time.get_ticks_usec() - _pt)

	func _hud_process(delta: float) -> void:
		if player == null:
			return
		_hit_t += delta
		_update_ammo_prompt(delta)
		if not visible:
			return
		_toast_t -= delta
		_toast_label.modulate.a = clampf(_toast_t, 0.0, 1.0)
		_dmg_flash = maxf(0.0, _dmg_flash - delta * 1.6)
		var low := clampf((45.0 - _health) / 45.0, 0.0, 1.0) * 0.7
		_vignette.modulate.a = maxf(_dmg_flash * 0.6, low)
		# A full-screen image costs fill rate even when invisible: skip it at 0.
		_vignette.visible = _vignette.modulate.a > 0.01
		var k := _dmg_dirs.size() - 1
		while k >= 0:
			_dmg_dirs[k]["t"] = float(_dmg_dirs[k]["t"]) + delta
			if float(_dmg_dirs[k]["t"]) > 1.3:
				_dmg_dirs.remove_at(k)
			k -= 1
		if _dead_t >= 0.0:
			_dead_t += delta
		if _dead_t >= 0.0 and _over_t < 0.0:
			var left := maxf(0.0, float(game.respawn_left())) if game != null else 0.0
			_death_label.text = "%s\nRespawning in %.0f" % [_death_text, ceil(left)] if left > 0.0 else "%s\nRespawning..." % _death_text
		if _over_t >= 0.0:
			_over_t += delta
			if _over_t > 8.0:
				_over_t = -1.0
				_score_panel.visible = false
				if _dead_t < 0.0:
					_death_label.visible = false
		for l in _feed_box.get_children():
			var e: Dictionary = l.get_meta("entry")
			(l as CanvasItem).modulate.a = clampf(7.0 - float(e["t"]), 0.0, 1.0)
		if game != null:
			match game.mode:
				MatchScript.Mode.HOST:
					_net_label.text = "HOST %s  •  %d players" % [game.host_ip, game.roster.size()]
				MatchScript.Mode.CLIENT:
					_net_label.text = "LAN  •  %d players" % game.roster.size()
				MatchScript.Mode.PRACTICE when game.br != null:
					_net_label.text = "BATTLE ROYALE  •  %d TEAMS LEFT  •  %d KILLS" % [int(game.br.teams_alive()), game.kills]
				MatchScript.Mode.PRACTICE when game.ffa:
					var tl: float = game.time_left()
					var rows: Array = game.scoreboard()
					var lead := int(rows[0]["kills"]) if not rows.is_empty() else 0
					_net_label.text = "FFA  %d:%02d  •  YOU %d  •  LEAD %d/%d" % [int(tl) / 60, int(tl) % 60, game.kills, lead, game.kill_limit()]
				MatchScript.Mode.PRACTICE:
					_net_label.text = "PRACTICE %s  •  %d bots  •  %d kills" % [MatchScript.DIFFICULTY_NAMES[game.difficulty], game._bots.size(), game.kills]
				_:
					_net_label.text = ""
		if weapons != null:
			var p := player.global_position
			var in_booth := p.x > -15.5 and p.x < -8.5 and p.z > 10.5 and p.z < 17.5
			_view_btn.visible = in_booth
			if not in_booth and _view_btn.button_pressed:
				_view_btn.button_pressed = false

		player.set_move_vector(_joystick.output_vector, _joystick.is_sprint, _joystick.is_tac_sprint)

		if _inspect_press_time > 0.0 and not _inspect_hold_fired:
			var elapsed := Time.get_ticks_msec() * 0.001 - _inspect_press_time
			if elapsed >= controls_config.inspect_hold_threshold:
				_inspect_hold_fired = true
				inspect_held.emit()

		var cur_state := player.state_machine.current_state
		(_buttons["crouch"] as TouchActionButton).set_toggled(player.state_machine.is_crouched_state())
		(_buttons["ads"] as TouchActionButton).set_toggled(player.is_ads_held)
		(_buttons["lean_l"] as TouchActionButton).set_toggled(player._lean_dir == -1)
		(_buttons["lean_r"] as TouchActionButton).set_toggled(player._lean_dir == 1)

		var horiz_speed := Vector2(player.velocity.x, player.velocity.z).length()
		var target_spread := 8.0 + horiz_speed * 1.45
		if cur_state == MovementStateMachine.State.AIR:
			target_spread += 10.0
		elif cur_state == MovementStateMachine.State.CROUCH:
			target_spread *= 0.72
		_crosshair_spread = lerpf(_crosshair_spread, target_spread, 1.0 - exp(-12.0 * delta))
		if _hp_label != null:
			var hpv := int(_health_bar.value)
			_hp_label.text = str(hpv)
			_hp_label.visible = _health_bar.visible
			var fsb := _health_bar.get_theme_stylebox("fill") as StyleBoxFlat
			if fsb != null:
				fsb.bg_color = Color(0.35, 0.9, 0.55, 0.9) if hpv > 50 else (Color(1.0, 0.75, 0.25, 0.9) if hpv > 25 else Color(1.0, 0.3, 0.25, 0.95))
		# Redraw the crosshair only when it changes (cheaper on weak GPUs/CPUs).
		var ch_key := Vector3(snappedf(_crosshair_spread, 0.25), 1.0 if (weapons != null and weapons.is_scoped()) else 0.0, _hit_t if _hit_t < 0.5 else 1.0)
		if player.is_ads_held:
			ch_key.x += 1000.0
		if ch_key != _crosshair_key or not _dmg_dirs.is_empty() or (weapons != null and weapons.is_scoped()):
			_crosshair_key = ch_key
			_crosshair.queue_redraw()

		Prof.tick()
		_debug_t -= delta
		if _debug_t > 0.0:
			return
		_debug_t = 0.5   # the stats text twice a second (re-shaping text every frame is costly)
		var fps := Engine.get_frames_per_second()
		var state_str := player.state_machine.get_state_name(cur_state)
		var wstate: String = weapons.state_text() if weapons != null else ""
		if show_debug:
			_debug_label.text = "FPS: %d  |  %.1f m/s  |  %s  |  %s  |  Floor: %s" % [
				fps,
				horiz_speed,
				state_str,
				wstate,
				"YES" if player.is_on_floor() else "NO"
			]
		else:
			# Where the frame time goes: game code, render setup (CPU), GPU, draw calls.
			var vp_rid := get_viewport().get_viewport_rid()
			if not _measure_on:
				RenderingServer.viewport_set_measure_render_time(vp_rid, true)
				_measure_on = true
			var logic_ms := (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
			var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
			var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
			var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			var phys_engine := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			_debug_label.text = "%d FPS  •  %d%%  •  game %.0fms  •  phys %.0f  •  cpu %.0fms  •  %d draws\n%s" % [fps, world.resolution_percent() if world != null else 100, logic_ms, phys_engine, cpu_ms, draws, Prof.report()]
