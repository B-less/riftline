extends RefCounted
## Tiny on-device profiler: systems report how long they took each frame and
## the FPS label shows the biggest costs (averaged over the last second), so
## we can see on the real tablet what is slow.

static var _sum: Dictionary = {}
static var _shown: String = ""
static var _window_start: int = 0
static var _frames: int = 0
static var enabled := true


static func add(key: String, usec: int) -> void:
	if not enabled:
		return
	_sum[key] = int(_sum.get(key, 0)) + usec


## Call once per frame (from the HUD), even when the text isn't refreshed.
static func tick() -> void:
	_frames += 1


## Biggest costs in ms per frame, e.g. "bots 4 • anim 2 • player 1".
static func report() -> String:
	var now := Time.get_ticks_msec()
	if _window_start == 0:
		_window_start = now
	if now - _window_start >= 1000 and _frames > 0:
		var keys := _sum.keys()
		keys.sort_custom(func(a, b) -> bool: return int(_sum[a]) > int(_sum[b]))
		var parts: Array = []
		for i in mini(5, keys.size()):
			parts.append("%s %.0f" % [keys[i], float(_sum[keys[i]]) / _frames / 1000.0])
		_shown = "  •  ".join(parts)
		_sum.clear()
		_frames = 0
		_window_start = now
	return _shown
