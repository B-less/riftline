extends RefCounted
## Admin privileges. Type the secret code into the callsign box on the main
## menu to turn admin on (type it again to turn it off). Admin:
## - unlocks everything (all Evo levels, Evo tokens, player level),
## - adds an ADMIN button in matches with cheats: god mode, infinite ammo,
##   no reload, fast movement, no recoil, one-shot kills, auto aim, kill all bots.
## Saved on this device only (user://admin.cfg).

const CODE := "!admin"
const SAVE := "user://admin.cfg"

static var _loaded := false
static var _on := false
## Cheats (only active while admin is on).
static var god := false
static var infinite_ammo := false
static var no_reload := false
static var speed := false
static var no_recoil := false
static var one_shot := false
static var auto_aim := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE) == OK:
		_on = bool(cfg.get_value("admin", "on", false))
		god = bool(cfg.get_value("admin", "god", false))
		infinite_ammo = bool(cfg.get_value("admin", "infinite_ammo", false))
		no_reload = bool(cfg.get_value("admin", "no_reload", false))
		speed = bool(cfg.get_value("admin", "speed", false))
		no_recoil = bool(cfg.get_value("admin", "no_recoil", false))
		one_shot = bool(cfg.get_value("admin", "one_shot", false))
		auto_aim = bool(cfg.get_value("admin", "auto_aim", false))


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("admin", "on", _on)
	cfg.set_value("admin", "god", god)
	cfg.set_value("admin", "infinite_ammo", infinite_ammo)
	cfg.set_value("admin", "no_reload", no_reload)
	cfg.set_value("admin", "speed", speed)
	cfg.set_value("admin", "no_recoil", no_recoil)
	cfg.set_value("admin", "one_shot", one_shot)
	cfg.set_value("admin", "auto_aim", auto_aim)
	cfg.save(SAVE)


static func is_on() -> bool:
	_load()
	return _on


static func set_on(on: bool) -> void:
	_load()
	_on = on
	save()
	if on:
		unlock_everything()


## True if `text` is the secret code (spaces and capitals ignored).
static func is_code(text: String) -> bool:
	return text.strip_edges().to_lower() == CODE


static func unlock_everything() -> void:
	var Evo = load("res://game/evo/evo.gd")
	Evo.set_unlock_all(true)
	if int(Evo.tokens()) < 9999:
		Evo.add_tokens(9999 - int(Evo.tokens()))


## Raw cheat switch (for the admin panel), ignoring whether admin is on.
static func get_flag(name: String) -> bool:
	_load()
	match name:
		"god": return god
		"infinite_ammo": return infinite_ammo
		"no_reload": return no_reload
		"speed": return speed
		"no_recoil": return no_recoil
		"one_shot": return one_shot
		"auto_aim": return auto_aim
	return false


static func set_flag(name: String, on: bool) -> void:
	_load()
	match name:
		"god": god = on
		"infinite_ammo": infinite_ammo = on
		"no_reload": no_reload = on
		"speed": speed = on
		"no_recoil": no_recoil = on
		"one_shot": one_shot = on
		"auto_aim": auto_aim = on
	save()


## Cheat checks used by the game (always false unless admin is on).
static func cheat(name: String) -> bool:
	if not is_on():
		return false
	match name:
		"god":
			return god
		"infinite_ammo":
			return infinite_ammo
		"no_reload":
			return no_reload
		"speed":
			return speed
		"no_recoil":
			return no_recoil
		"one_shot":
			return one_shot
		"auto_aim":
			return auto_aim
	return false
