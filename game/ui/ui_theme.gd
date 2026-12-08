extends RefCounted
## Shared look for every screen: Rajdhani (OFL) font, dark slate panels,
## orange accent, slanted buttons.

const ACCENT := Color(1.0, 0.6, 0.12)
const ACCENT_2 := Color(1.0, 0.82, 0.3)
const PANEL := Color(0.055, 0.065, 0.085, 0.9)
const PANEL_2 := Color(0.1, 0.115, 0.14, 0.92)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.6, 0.65, 0.72)

static var _theme: Theme
static var bold: Font
static var semi: Font


static func fonts() -> void:
	if bold != null:
		return
	bold = load("res://assets/fonts/Rajdhani-Bold.ttf")
	semi = load("res://assets/fonts/Rajdhani-SemiBold.ttf")


static func box(c: Color, radius: int = 4, skew: float = 0.0, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(radius)
	s.skew = Vector2(skew, 0)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.anti_aliasing = true
	return s


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	fonts()
	var t := Theme.new()
	t.default_font = semi
	t.default_font_size = 19
	t.set_color("font_color", "Label", TEXT)
	# Buttons: dark slanted slabs that light up orange
	t.set_stylebox("normal", "Button", box(Color(0.12, 0.135, 0.165, 0.92), 3, 0.18, Color(1, 1, 1, 0.08), 1))
	t.set_stylebox("hover", "Button", box(Color(0.17, 0.19, 0.23, 0.95), 3, 0.18, ACCENT, 1))
	t.set_stylebox("pressed", "Button", box(ACCENT, 3, 0.18))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", box(Color(0.1, 0.1, 0.12, 0.6), 3, 0.18))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color(0.06, 0.05, 0.03))
	t.set_color("font_hover_pressed_color", "Button", Color(0.06, 0.05, 0.03))
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_font("font", "Button", bold)
	t.set_font_size("font_size", "Button", 19)
	# Fields
	var le := box(Color(0.03, 0.035, 0.05, 0.85), 3, 0.0, Color(1, 1, 1, 0.12), 1)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", box(Color(0.03, 0.035, 0.05, 0.9), 3, 0.0, ACCENT, 1))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", ACCENT)
	# Dropdowns
	t.set_stylebox("normal", "OptionButton", box(Color(0.12, 0.135, 0.165, 0.92), 3, 0.0, Color(1, 1, 1, 0.1), 1))
	t.set_stylebox("hover", "OptionButton", box(Color(0.17, 0.19, 0.23, 0.95), 3, 0.0, ACCENT, 1))
	t.set_stylebox("pressed", "OptionButton", box(Color(0.17, 0.19, 0.23, 0.95), 3, 0.0, ACCENT, 1))
	t.set_stylebox("panel", "PopupMenu", box(Color(0.07, 0.08, 0.1, 0.98), 4, 0.0, Color(1, 1, 1, 0.1), 1))
	t.set_stylebox("hover", "PopupMenu", box(ACCENT, 2))
	t.set_color("font_hover_color", "PopupMenu", Color(0.06, 0.05, 0.03))
	t.set_font_size("font_size", "PopupMenu", 20)
	# Panels
	var p := box(PANEL, 6)
	p.content_margin_left = 18
	p.content_margin_right = 18
	p.content_margin_top = 14
	p.content_margin_bottom = 14
	t.set_stylebox("panel", "PanelContainer", p)
	# Sliders / scroll bars
	var grab := box(ACCENT, 8)
	grab.content_margin_left = 3
	grab.content_margin_right = 3
	var track := box(Color(1, 1, 1, 0.04), 3)
	track.content_margin_left = 3
	track.content_margin_right = 3
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT.darkened(0.3), 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 3))
	t.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.12), 3))
	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	_theme = t
	return t


## Big call-to-action button (START, HOST...).
static func cta(text: String, c: Color = ACCENT) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_stylebox_override("normal", box(c, 3, 0.22))
	b.add_theme_stylebox_override("hover", box(c.lightened(0.15), 3, 0.22))
	b.add_theme_stylebox_override("pressed", box(c.darkened(0.15), 3, 0.22))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, Color(0.06, 0.05, 0.03))
	b.add_theme_font_size_override("font_size", 30)
	return b


static func title(text: String, size: int = 15, col: Color = MUTED) -> Label:
	fonts()
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l
