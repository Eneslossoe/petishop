class_name UIKit
extends RefCounted
## Small helpers for building the code-driven UI consistently.

const TEXT := Color(0.91, 0.91, 0.9)
const DIM := Color(0.6, 0.61, 0.63)
const FAINT := Color(0.42, 0.43, 0.45)
const ACCENT := Color(0.93, 0.55, 0.2)
const GOOD := Color(0.45, 0.78, 0.5)
const BAD := Color(0.9, 0.38, 0.32)
const PANEL_BG := Color(0.063, 0.067, 0.075, 0.94)

const F_REG := preload("res://assets/fonts/Inter_400Regular.ttf")
const F_MED := preload("res://assets/fonts/Inter_500Medium.ttf")
const F_SEMI := preload("res://assets/fonts/Inter_600SemiBold.ttf")
const F_BOLD := preload("res://assets/fonts/Inter_700Bold.ttf")
const F_COND := preload("res://assets/fonts/BarlowCondensed_600SemiBold.ttf")
const F_COND_B := preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
const F_MONO := preload("res://assets/fonts/JetBrainsMono_500Medium.ttf")


static func label(text: String, size := 17, color := TEXT, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font:
		l.add_theme_font_override("font", font)
	return l


## The PETISHOP logo (emblem + wordmark + tagline) at the given height.
static func logo(height: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load("res://assets/ui/logo.png")
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var s := t.texture.get_size()
	t.custom_minimum_size = Vector2(height * s.x / s.y, height)
	return t


## Compact brand row for headers: the bag emblem and the PETISHOP name.
static func brand(size := 30) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(size * 0.3))
	var m := TextureRect.new()
	m.texture = load("res://assets/ui/logo_mark.png")
	m.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	m.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	m.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	m.custom_minimum_size = Vector2(size * 1.1, size * 1.1)
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(m)
	var l := label("PETISHOP", size, ACCENT, F_COND_B)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return h


## A wrapping paragraph: takes the width its container gives it.
static func para(text: String, size := 15, color := DIM, font: Font = null) -> Label:
	var l := label(text, size, color, font)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 240
	return l


static func title(text: String, size := 30) -> Label:
	return label(text, size, TEXT, F_COND_B)


static func caption(text: String) -> Label:
	var l := label(text.to_upper(), 13, DIM, F_SEMI)
	return l


static func panel(pad := 22, bg := PANEL_BG) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(6)
	s.border_color = Color(1, 1, 1, 0.075)
	s.set_border_width_all(1)
	s.set_content_margin_all(pad)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	p.add_theme_stylebox_override("panel", s)
	return p


static func button(text: String, primary := false, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	if min_w > 0:
		b.custom_minimum_size.x = min_w
	if primary:
		var n := StyleBoxFlat.new()
		n.bg_color = ACCENT
		n.set_corner_radius_all(5)
		n.content_margin_left = 18
		n.content_margin_right = 18
		n.content_margin_top = 9
		n.content_margin_bottom = 9
		var h := n.duplicate()
		h.bg_color = ACCENT.lightened(0.12)
		var p := n.duplicate()
		p.bg_color = ACCENT.darkened(0.15)
		var d := n.duplicate()
		d.bg_color = Color(0.25, 0.22, 0.2)
		b.add_theme_stylebox_override("normal", n)
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("pressed", p)
		b.add_theme_stylebox_override("focus", h)
		b.add_theme_stylebox_override("disabled", d)
		b.add_theme_color_override("font_color", Color(0.08, 0.06, 0.04))
		b.add_theme_color_override("font_hover_color", Color(0.05, 0.04, 0.03))
		b.add_theme_color_override("font_pressed_color", Color(0.05, 0.04, 0.03))
		b.add_theme_color_override("font_focus_color", Color(0.05, 0.04, 0.03))
	b.mouse_entered.connect(func(): if not b.disabled: Sfx.play_ui("ui_hover", -8.0))
	b.pressed.connect(func(): Sfx.play_ui("ui_click"))
	return b


## Keyboard key cap ("E", "LMB", "Shift").
static func keycap(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.92, 0.92, 0.9, 0.95)
	s.set_corner_radius_all(4)
	s.content_margin_left = 7
	s.content_margin_right = 7
	s.content_margin_top = 1
	s.content_margin_bottom = 2
	s.border_color = Color(0, 0, 0, 0.35)
	s.border_width_bottom = 2
	p.add_theme_stylebox_override("panel", s)
	var l := label(text, 14, Color(0.07, 0.07, 0.08), F_BOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.custom_minimum_size.x = 26
	p.add_child(l)
	return p


## True on short screens (a phone held sideways): panels drop padding, category
## filters become one sliding strip and list rows tighten up.
static func compact() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	return tree.root.get_visible_rect().size.y < 800.0


## A list that never scrolls sideways and follows a finger dragged anywhere on its
## rows, buttons included (see TouchScroll).
static func scroll(horizontal := false) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if horizontal else ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	TouchScroll.register(sc)
	return sc


## Category chips. Roomy screens wrap them onto as many lines as they need; compact
## ones keep a single line that slides sideways under the finger, so the list
## below keeps the height.
## items: [[key, label], ...]; the first one starts selected.
static func chip_filter(items: Array, on_pick: Callable) -> Control:
	var group := ButtonGroup.new()
	var holder: Container
	var out: Control
	if compact():
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.set_meta("chip_strip", true)
		TouchScroll.register(sc)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		sc.add_child(h)
		holder = h
		out = sc
	else:
		var f := HFlowContainer.new()
		f.add_theme_constant_override("h_separation", 6)
		f.add_theme_constant_override("v_separation", 6)
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder = f
		out = f
	for i in items.size():
		var b := button(String(items[i][1]))
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == 0
		if compact():
			b.custom_minimum_size.y = 44
		var key: Variant = items[i][0]
		b.pressed.connect(func(): on_pick.call(key))
		holder.add_child(b)
	if out is ScrollContainer:
		# the strip is exactly one chip tall
		out.custom_minimum_size.y = holder.get_combined_minimum_size().y
	return out


static func hsep() -> HSeparator:
	return HSeparator.new()


static func spacer(h := 8) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


static func hspacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


static func money(v: float) -> String:
	var neg := v < 0.0
	var s := "%.2f" % absf(v)
	var parts := s.split(".")
	var whole: String = parts[0]
	var out := ""
	while whole.length() > 3:
		out = "," + whole.substr(whole.length() - 3) + out
		whole = whole.substr(0, whole.length() - 3)
	return ("-" if neg else "") + "$" + whole + out + "." + parts[1]


## Full-screen dimmer + centred panel; returns [root, content VBox].
static func modal(width := 720, height := 0) -> Array:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_to_group(TouchScroll.MODAL_GROUP)
	# phones held sideways have little height to spare: thinner frame, tighter rows
	var pad := 14 if compact() else 26
	var gap := 8 if compact() else 12
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var p := panel(pad)
	center.add_child(p)
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation", gap)
	p.add_child(frame)
	# header row(s) stay fixed above the scrolling content so the close button is
	# always on screen (see header() / top_of())
	var top := VBoxContainer.new()
	top.add_theme_constant_override("separation", gap)
	frame.add_child(top)
	# content scrolls when the screen is smaller than the panel (phones, small windows)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	TouchScroll.register(sc)
	frame.add_child(sc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	v.set_meta("modal_top", top)
	var fit := func():
		if not is_instance_valid(root) or not root.is_inside_tree():
			return
		# the space this modal really has: the HUD keeps it inside the screen's safe
		# area (notch, rounded corners), so measure the root, not the whole viewport
		var space := root.size
		if space.x < 10.0 or space.y < 10.0:
			space = root.get_viewport_rect().size
		var top_h := top.get_combined_minimum_size().y + gap if top.get_child_count() > 0 else 0.0
		var edge := 2.0 * pad + (8.0 if pad < 20 else 24.0)
		var avail := space - Vector2(edge, edge + top_h)
		var need := v.get_combined_minimum_size()
		if need.x > avail.x:
			_wrap_long_labels(v, avail.x)
			need = v.get_combined_minimum_size()
		var w := minf(maxf(width, need.x), avail.x)
		top.custom_minimum_size.x = 0.0
		sc.custom_minimum_size = Vector2(w, minf(maxf(height - top_h, need.y), avail.y))
		# a header wider than the screen (long title + buttons) wraps its title
		if top.get_combined_minimum_size().x > avail.x + 26:
			_wrap_long_labels(top, avail.x)
	v.minimum_size_changed.connect(fit)
	top.minimum_size_changed.connect(fit)
	root.ready.connect(fit)
	root.resized.connect(fit)
	return [root, v]


## Single-line labels wider than half the room become wrapping paragraphs, so a panel
## fits a narrow screen instead of running off its edge.
static func _wrap_long_labels(root: Node, room: float) -> void:
	for l in root.find_children("*", "Label", true, false):
		var lab := l as Label
		if lab.autowrap_mode != TextServer.AUTOWRAP_OFF:
			continue
		if lab.get_minimum_size().x > room * 0.5:
			lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lab.custom_minimum_size.x = minf(lab.custom_minimum_size.x, room * 0.45)
			lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## The fixed (non-scrolling) header area of a modal created by modal().
static func top_of(v: VBoxContainer) -> VBoxContainer:
	return v.get_meta("modal_top") if v.has_meta("modal_top") else v


static func header(v: VBoxContainer, text: String, on_close: Callable) -> void:
	v = top_of(v)
	var h := HBoxContainer.new()
	h.add_child(title(text, 30))
	h.add_child(hspacer())
	if Settings.touch_active():
		var cb := button(TranslationServer.translate("UI_CLOSE"))
		cb.custom_minimum_size = Vector2(120, 52)
		cb.pressed.connect(on_close)
		h.add_child(cb)
		v.add_child(h)
		v.add_child(hsep())
		return
	var esc := HBoxContainer.new()
	esc.add_theme_constant_override("separation", 6)
	esc.add_child(keycap("Esc"))
	var close := label(TranslationServer.translate("UI_CLOSE"), 14, DIM)
	esc.add_child(close)
	esc.mouse_filter = Control.MOUSE_FILTER_STOP
	esc.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: on_close.call())
	h.add_child(esc)
	v.add_child(h)
	v.add_child(hsep())
