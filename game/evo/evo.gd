extends RefCounted
## Evo guns: weapons that evolve as you use them.
##
## Every Evo gun has a theme (colours, particles and a spirit animal) and seven
## levels. Levels come from XP earned with that gun (kills, headshots), and Evo
## tokens earned in matches can buy the next level straight away. An
## "unlock all" switch shows every level for testing. Evo is cosmetic only:
## stats never change, so LAN matches stay fair.
##
## Progress is saved in user://evo.cfg. Everything is static, so any script can
## call Evo.level("ar") without needing a node.

const SAVE := "user://evo.cfg"
const MAX_LEVEL := 7

## XP needed to reach each level (index = level).
const XP_FOR := [0, 0, 300, 800, 1600, 2800, 4500, 7000]
const XP_KILL := 100
const XP_HEADSHOT := 50

const THEMES := {
	"ar": {
		"name": "THUNDER WOLF", "animal": "wolf",
		"a": Color(0.25, 0.65, 1.0), "b": Color(0.75, 0.95, 1.0),
		"trail": "spark", "tagline": "Lightning crackles along the barrel; a storm wolf howls on every kill.",
	},
	"ak": {
		"name": "BLAZE DRAGON", "animal": "dragon",
		"a": Color(1.0, 0.35, 0.05), "b": Color(1.0, 0.82, 0.25),
		"trail": "ember", "tagline": "Molten veins and drifting embers; a fire dragon takes flight.",
	},
	"smg": {
		"name": "VENOM VIPER", "animal": "viper",
		"a": Color(0.3, 1.0, 0.25), "b": Color(0.8, 1.0, 0.35),
		"trail": "bubble", "tagline": "Toxic glow and rising venom; a cobra rears from the smoke.",
	},
	"px90": {
		"name": "IMPERIAL SERAPH", "animal": "seraph",
		"a": Color(1.0, 0.76, 0.3), "b": Color(1.0, 0.96, 0.84),
		"trail": "ember", "tagline": "Molten gold light flows through pearl armour; angel wings breathe, and a halo crowns every kill.",
	},
	"zephyr": {
		"name": "CYBER KITSUNE", "animal": "kitsune",
		"a": Color(1.0, 0.45, 0.1), "b": Color(0.3, 0.95, 1.0),
		"trail": "spark", "tagline": "Neon circuits race over pearl armour; nine glowing tails sway and fox-fire orbits the muzzle.",
	},
	"hornet": {
		"name": "PLASMA REAPER", "animal": "reaper",
		"a": Color(0.5, 1.0, 0.3), "b": Color(0.7, 0.3, 1.0),
		"trail": "ember", "tagline": "Black steel breathing toxic plasma; a scythe blade unfolds and runes of light spin around the barrel.",
	},
	"sniper": {
		"name": "FROST PHOENIX", "animal": "phoenix",
		"a": Color(0.4, 0.85, 1.0), "b": Color(0.85, 0.65, 1.0),
		"trail": "snow", "tagline": "Ice-white frost and falling snow; a phoenix spreads its wings.",
	},
}

## What each level adds (index = level).
const PERKS := [
	"",
	"Glowing animated skin and gyro core",
	"Evo tracers, muzzle flash, themed shot sound, kill-feed emblem",
	"Evo bullet impacts, kill + ammo counter on the gun, themed loot crate",
	"Particles drift off the gun as you move",
	"Magic reload, floating buddy, kill effects and Evo kill banner",
	"Spirit animal appears on kills and inspects",
	"MAX: full glow, holographic dome on kills, FINAL BLOW, special inspect",
]

static var _loaded := false
static var _xp: Dictionary = {}        # gun -> xp
static var _off: Dictionary = {}       # gun -> true when the player switched Evo off
static var _tokens: int = 0
static var _unlock_all := false


static func is_evo(gun: String) -> bool:
	return THEMES.has(gun)


static func theme(gun: String) -> Dictionary:
	return THEMES.get(gun, {})


## Level that is actually shown (0 = no Evo effects).
static func level(gun: String) -> int:
	if not is_evo(gun):
		return 0
	_load()
	if _off.has(gun):
		return 0
	if _unlock_all:
		return MAX_LEVEL
	return earned_level(gun)


## Level earned with XP or tokens (ignores the unlock-all and on/off switches).
static func earned_level(gun: String) -> int:
	if not is_evo(gun):
		return 0
	_load()
	var x := xp(gun)
	var lv := 1
	for i in range(2, MAX_LEVEL + 1):
		if x >= int(XP_FOR[i]):
			lv = i
	return lv


static func xp(gun: String) -> int:
	_load()
	return int(_xp.get(gun, 0))


static func tokens() -> int:
	_load()
	return _tokens


static func unlock_all() -> bool:
	_load()
	return _unlock_all


static func set_unlock_all(on: bool) -> void:
	_load()
	_unlock_all = on
	_save()


static func enabled(gun: String) -> bool:
	_load()
	return not _off.has(gun)


static func set_enabled(gun: String, on: bool) -> void:
	_load()
	if on:
		_off.erase(gun)
	else:
		_off[gun] = true
	_save()


## Progress toward the next level as [current_xp_in_level, needed]. needed = 0 at max.
static func progress(gun: String) -> Array:
	var lv := earned_level(gun)
	if lv >= MAX_LEVEL:
		return [0, 0]
	var lo: int = XP_FOR[lv]
	var hi: int = XP_FOR[lv + 1]
	return [xp(gun) - lo, hi - lo]


## Kill with an Evo gun. Returns the new level if it went up, otherwise 0.
static func add_kill(gun: String, headshot: bool) -> int:
	if not is_evo(gun):
		return 0
	_load()
	var before := earned_level(gun)
	_xp[gun] = xp(gun) + XP_KILL + (XP_HEADSHOT if headshot else 0)
	_tokens += 1
	_save()
	var after := earned_level(gun)
	return after if after > before else 0


static func add_tokens(n: int) -> void:
	if n <= 0:
		return
	_load()
	_tokens += n
	_save()


## Token price of the next level (0 when maxed).
static func upgrade_cost(gun: String) -> int:
	var lv := earned_level(gun)
	return 0 if lv >= MAX_LEVEL else 5 * lv


## Spend tokens to reach the next level. Returns true on success.
static func upgrade(gun: String) -> bool:
	if not is_evo(gun):
		return false
	var cost := upgrade_cost(gun)
	if cost <= 0 or tokens() < cost:
		return false
	var lv := earned_level(gun)
	_tokens -= cost
	_xp[gun] = maxi(xp(gun), int(XP_FOR[lv + 1]))
	_save()
	return true


## Shown level of every Evo gun (sent to other LAN players).
static func levels() -> Dictionary:
	var d := {}
	for g: String in THEMES.keys():
		d[g] = level(g)
	return d


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE) != OK:
		return
	_tokens = int(cfg.get_value("evo", "tokens", 0))
	_unlock_all = bool(cfg.get_value("evo", "unlock_all", false))
	for g: String in THEMES.keys():
		_xp[g] = int(cfg.get_value("xp", g, 0))
		if bool(cfg.get_value("off", g, false)):
			_off[g] = true


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("evo", "tokens", _tokens)
	cfg.set_value("evo", "unlock_all", _unlock_all)
	for g: String in THEMES.keys():
		cfg.set_value("xp", g, int(_xp.get(g, 0)))
		cfg.set_value("off", g, _off.has(g))
	cfg.save(SAVE)
