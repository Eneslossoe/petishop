extends Control
## Furniture inventory: pieces bought at the office computer that are waiting to be
## placed. Picking one starts build mode with that piece as a ghost.

signal closed

const THUMB := "res://assets/ui/furniture/%s.png"

var _hud: Node


func setup(hud: Node, _data: Variant) -> void:
	_hud = hud
	var m := UIKit.modal(980)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("BUILD_TITLE"), func(): closed.emit())
	v.add_child(UIKit.label(tr("BUILD_HINT"), 15, UIKit.DIM))
	v.add_child(UIKit.spacer(4))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var any := false
	for id in Catalog.furniture_order:
		var n := int(Game.furniture_owned.get(id, 0))
		if n <= 0:
			continue
		any = true
		grid.add_child(_card(id, n))
	if any:
		var sc := ScrollContainer.new()
		TouchScroll.register(sc)
		sc.custom_minimum_size.y = 420
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.add_child(grid)
		v.add_child(sc)
	else:
		var p := UIKit.panel(18, Color(1, 1, 1, 0.03))
		p.add_child(UIKit.label(tr("BUILD_EMPTY"), 16, UIKit.DIM))
		v.add_child(p)
	v.add_child(UIKit.spacer(6))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var arrange := UIKit.button(tr("BUILD_ARRANGE"))
	arrange.custom_minimum_size.y = 46
	arrange.pressed.connect(_choose.bind(""))
	h.add_child(arrange)
	h.add_child(UIKit.hspacer())
	var close := UIKit.button(tr("UI_CLOSE"))
	close.custom_minimum_size.y = 46
	close.pressed.connect(func(): closed.emit())
	h.add_child(close)
	v.add_child(h)


func _card(id: String, count: int) -> Control:
	var d := Catalog.furniture_def(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(300, 150)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(_choose.bind(id))
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -12
	h.offset_top = 10
	h.offset_bottom = -10
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 12)
	b.add_child(h)
	if ResourceLoader.exists(THUMB % id):
		var t := TextureRect.new()
		t.texture = load(THUMB % id)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.custom_minimum_size = Vector2(110, 110)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(t)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	var nm := UIKit.label(Catalog.furniture_name(id), 17, UIKit.TEXT, UIKit.F_SEMI)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(nm)
	var sz: Array = d.size
	v.add_child(UIKit.label("%.2f × %.2f m" % [sz[0], sz[2]], 14, UIKit.DIM, UIKit.F_MONO))
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(gap)
	v.add_child(UIKit.label(tr("BUILD_IN_STOCK") % count, 15, UIKit.ACCENT, UIKit.F_SEMI))
	for c in v.get_children():
		if c is Control:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _choose(id: String) -> void:
	var p: Player = _hud.player
	closed.emit()
	p.build.enter(id)


func on_escape() -> void:
	closed.emit()
