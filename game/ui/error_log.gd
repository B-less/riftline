extends CanvasLayer
## On-screen error log for phones (where you can't see the console).
## Captures engine and script errors through a custom Logger and shows a red
## badge; tap it to read the details (screenshot them for debugging).

class CaptureLogger extends Logger:
	var _mutex := Mutex.new()
	var lines: PackedStringArray = []
	var count: int = 0
	var _repeats: Dictionary = {}

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind := "WARNING" if error_type == ERROR_TYPE_WARNING else "ERROR"
		var msg := rationale if rationale != "" else code
		var key := "%s: %s\n   at %s (%s:%d)" % [kind, msg, function, file.get_file(), line]
		_mutex.lock()
		# The same error every frame becomes one line with a counter.
		var n: int = int(_repeats.get(key, 0)) + 1
		_repeats[key] = n
		if n == 1:
			lines.append(key)
			if lines.size() > 40:
				lines.remove_at(0)
		else:
			var i := lines.find(key if n == 2 else "%s   (x%d)" % [key, n - 1])
			if i >= 0:
				lines[i] = "%s   (x%d)" % [key, n]
		if error_type != ERROR_TYPE_WARNING:
			count += 1
		_mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if not error:
			return
		_mutex.lock()
		lines.append(message.strip_edges())
		if lines.size() > 40:
			lines.remove_at(0)
		count += 1
		_mutex.unlock()

	func snapshot() -> Array:
		_mutex.lock()
		var out := [count, "\n".join(lines)]
		_mutex.unlock()
		return out


var logger := CaptureLogger.new()
var _badge: Button
var _panel: PanelContainer
var _text: RichTextLabel
var _last_count: int = 0


func _init() -> void:
	OS.add_logger(logger)


func _ready() -> void:
	layer = 120
	_badge = Button.new()
	_badge.visible = false
	_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_badge.offset_left = 12.0
	_badge.offset_top = -56.0
	_badge.offset_right = 210.0
	_badge.offset_bottom = -12.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.75, 0.12, 0.1, 0.9)
	sb.set_corner_radius_all(8)
	_badge.add_theme_stylebox_override("normal", sb)
	_badge.add_theme_stylebox_override("hover", sb)
	_badge.add_theme_stylebox_override("pressed", sb)
	_badge.pressed.connect(func() -> void: _panel.visible = not _panel.visible)
	add_child(_badge)

	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 20.0
	_panel.offset_top = 20.0
	_panel.offset_right = -20.0
	_panel.offset_bottom = -70.0
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.03, 0.03, 0.04, 0.94)
	psb.set_corner_radius_all(8)
	psb.content_margin_left = 14
	psb.content_margin_right = 14
	psb.content_margin_top = 10
	psb.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", psb)
	add_child(_panel)
	_text = RichTextLabel.new()
	_text.scroll_following = true
	_text.selection_enabled = true
	_text.add_theme_font_size_override("normal_font_size", 14)
	_panel.add_child(_text)


func _process(_delta: float) -> void:
	var snap := logger.snapshot()
	var count: int = snap[0]
	if count != _last_count:
		_last_count = count
		_badge.visible = count > 0
		_badge.text = "%d error%s — tap to view" % [count, "" if count == 1 else "s"]
	if _panel.visible:
		var header := "RIFTLINE %s  •  Godot %s  •  %s  •  %s\n\n" % [
			ProjectSettings.get_setting("application/config/version", "?"),
			Engine.get_version_info()["string"], OS.get_name(), RenderingServer.get_video_adapter_name()]
		_text.text = header + String(snap[1])
