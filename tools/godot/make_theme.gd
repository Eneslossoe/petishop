extends SceneTree
## Generates res://assets/ui/theme.tres (project-wide UI theme).
##   godot --headless --script res://tools/godot/make_theme.gd

const BG := Color(0.063, 0.067, 0.075, 0.94)
const BG_SOLID := Color(0.075, 0.08, 0.09, 1.0)
const RAISED := Color(0.12, 0.125, 0.14, 1.0)
const HOVER := Color(0.17, 0.175, 0.19, 1.0)
const BORDER := Color(1, 1, 1, 0.075)
const TEXT := Color(0.91, 0.91, 0.9)
const DIM := Color(0.6, 0.61, 0.63)
const ACCENT := Color(0.93, 0.55, 0.2)
const ACCENT_DARK := Color(0.62, 0.34, 0.1)


func _init() -> void:
	var t := Theme.new()
	var inter := load("res://assets/fonts/Inter_500Medium.ttf")
	var inter_sb := load("res://assets/fonts/Inter_600SemiBold.ttf")
	t.default_font = inter
	t.default_font_size = 17
	# panels
	t.set_stylebox("panel", "Panel", _box(BG, 6, BORDER))
	t.set_stylebox("panel", "PanelContainer", _box(BG, 6, BORDER, 18))
	t.set_stylebox("panel", "PopupPanel", _box(BG_SOLID, 6, BORDER, 12))
	t.set_stylebox("panel", "PopupMenu", _box(BG_SOLID, 4, BORDER, 6))
	t.set_stylebox("hover", "PopupMenu", _box(HOVER, 3))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	# labels
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	t.set_color("default_color", "RichTextLabel", TEXT)
	# buttons
	for cls in ["Button", "OptionButton", "MenuButton", "CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, _box(RAISED, 5, BORDER, 0, Vector4(16, 9, 16, 9)))
		t.set_stylebox("hover", cls, _box(HOVER, 5, Color(1, 1, 1, 0.14), 0, Vector4(16, 9, 16, 9)))
		t.set_stylebox("pressed", cls, _box(ACCENT_DARK, 5, ACCENT, 0, Vector4(16, 9, 16, 9)))
		t.set_stylebox("disabled", cls, _box(Color(0.09, 0.095, 0.105), 5, Color(1, 1, 1, 0.03), 0, Vector4(16, 9, 16, 9)))
		t.set_stylebox("focus", cls, _box(Color(0, 0, 0, 0), 5, Color(ACCENT, 0.7), 0, Vector4(16, 9, 16, 9)))
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(0.4, 0.41, 0.43))
		t.set_font("font", cls, inter_sb)
		t.set_font_size("font_size", cls, 16)
	for cls in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, _box(Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 0, Vector4(4, 6, 4, 6)))
		t.set_stylebox("hover", cls, _box(Color(1, 1, 1, 0.04), 4, Color(0, 0, 0, 0), 0, Vector4(4, 6, 4, 6)))
		t.set_stylebox("pressed", cls, _box(Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 0, Vector4(4, 6, 4, 6)))
		t.set_stylebox("hover_pressed", cls, _box(Color(1, 1, 1, 0.04), 4, Color(0, 0, 0, 0), 0, Vector4(4, 6, 4, 6)))
	# line edit / spin
	t.set_stylebox("normal", "LineEdit", _box(Color(0.045, 0.048, 0.055), 4, Color(1, 1, 1, 0.1), 0, Vector4(12, 8, 12, 8)))
	t.set_stylebox("focus", "LineEdit", _box(Color(0.045, 0.048, 0.055), 4, ACCENT, 0, Vector4(12, 8, 12, 8)))
	t.set_stylebox("read_only", "LineEdit", _box(Color(0.06, 0.063, 0.07), 4, Color(1, 1, 1, 0.05), 0, Vector4(12, 8, 12, 8)))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.35))
	# sliders
	var groove := _box(Color(0.2, 0.205, 0.22), 3)
	groove.content_margin_top = 3
	groove.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", groove)
	var fill := _box(ACCENT, 3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _dot(18, Color(0.95, 0.95, 0.94)))
	t.set_icon("grabber_highlight", "HSlider", _dot(18, Color.WHITE))
	# tabs
	t.set_stylebox("panel", "TabContainer", _box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, Vector4(0, 14, 0, 0)))
	t.set_stylebox("tab_selected", "TabContainer", _underline(ACCENT))
	t.set_stylebox("tab_unselected", "TabContainer", _underline(Color(0, 0, 0, 0)))
	t.set_stylebox("tab_hovered", "TabContainer", _underline(Color(1, 1, 1, 0.2)))
	t.set_stylebox("tabbar_background", "TabContainer", _underline(Color(1, 1, 1, 0.06), 1))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", DIM)
	t.set_color("font_hovered_color", "TabContainer", TEXT)
	t.set_font("font", "TabContainer", inter_sb)
	t.set_font_size("font_size", "TabContainer", 17)
	# scroll bars
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, _box(Color(1, 1, 1, 0.03), 4))
		t.set_stylebox("grabber", cls, _box(Color(1, 1, 1, 0.16), 4))
		t.set_stylebox("grabber_highlight", cls, _box(Color(1, 1, 1, 0.26), 4))
		t.set_stylebox("grabber_pressed", cls, _box(Color(ACCENT, 0.7), 4))
	# item lists / trees
	t.set_stylebox("panel", "ItemList", _box(Color(0.05, 0.053, 0.06), 4, BORDER, 6))
	t.set_stylebox("selected", "ItemList", _box(Color(ACCENT, 0.25), 3))
	t.set_stylebox("selected_focus", "ItemList", _box(Color(ACCENT, 0.3), 3))
	t.set_stylebox("hovered", "ItemList", _box(Color(1, 1, 1, 0.05), 3))
	t.set_color("font_color", "ItemList", TEXT)
	# separators / tooltips / progress
	t.set_stylebox("separator", "HSeparator", _line(Color(1, 1, 1, 0.08)))
	t.set_constant("separation", "HSeparator", 14)
	t.set_stylebox("panel", "TooltipPanel", _box(BG_SOLID, 4, BORDER, 8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("background", "ProgressBar", _box(Color(1, 1, 1, 0.07), 3))
	t.set_stylebox("fill", "ProgressBar", _box(ACCENT, 3))
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 10)
	ResourceSaver.save(t, "res://assets/ui/theme.tres")
	print("theme saved")
	quit()


func _box(c: Color, r := 4, border := Color(0, 0, 0, 0), pad := 0, margins := Vector4(-1, -1, -1, -1)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(1)
	if pad > 0:
		s.set_content_margin_all(pad)
	if margins.x >= 0:
		s.content_margin_left = margins.x
		s.content_margin_top = margins.y
		s.content_margin_right = margins.z
		s.content_margin_bottom = margins.w
	s.anti_aliasing = true
	return s


func _underline(c: Color, w := 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0)
	s.border_color = c
	s.border_width_bottom = w
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 8
	s.content_margin_bottom = 10
	return s


func _line(c: Color) -> StyleBoxLine:
	var s := StyleBoxLine.new()
	s.color = c
	s.thickness = 1
	return s


func _dot(size: int, c: Color) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var r := size * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - 1.0 - d + 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, a))
	return ImageTexture.create_from_image(img)
