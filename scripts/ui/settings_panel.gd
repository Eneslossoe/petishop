extends Control
## Settings (shared by the main menu and the pause menu): graphics, audio, controls, language.

signal closed

var _rebinding := ""
var _bind_buttons: Dictionary = {}


func setup(_hud: Node, _data: Variant) -> void:
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var m := UIKit.modal(980, 700)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("SET_TITLE"), _close)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	tabs.add_child(_general())
	tabs.add_child(_graphics())
	tabs.add_child(_audio())
	tabs.add_child(_controls())
	var bh := HBoxContainer.new()
	bh.add_child(UIKit.hspacer())
	var done := UIKit.button(tr("UI_DONE"), true, 180)
	done.pressed.connect(_close)
	bh.add_child(done)
	v.add_child(bh)


func _close() -> void:
	Settings.save_settings()
	closed.emit()


func on_escape() -> void:
	if _rebinding != "":
		_rebinding = ""
		_refresh_binds()
		return
	_close()


func _page(name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = name
	v.add_theme_constant_override("separation", 10)
	return v


func _row(page: VBoxContainer, text: String, ctl: Control) -> void:
	var h := HBoxContainer.new()
	var l := UIKit.label(text, 17)
	l.custom_minimum_size.x = 360
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	page.add_child(h)


func _option(items: Array, selected: int, cb: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.item_selected.connect(cb)
	return o


func _check(on: bool, cb: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = on
	c.toggled.connect(cb)
	return c


func _slider(v: float, lo: float, hi: float, step: float, cb: Callable, fmt := "%d%%", scale := 100.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := UIKit.label(fmt % (v * scale), 16, UIKit.DIM, UIKit.F_MONO)
	l.custom_minimum_size.x = 70
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(x):
		l.text = fmt % (x * scale)
		cb.call(x))
	h.add_child(s)
	h.add_child(l)
	return h


func _general() -> VBoxContainer:
	var p := _page(tr("SET_TAB_GENERAL"))
	_row(p, tr("SET_LANGUAGE"), _option(["English", "Türkçe"], Settings.LANGUAGES.find(Settings.language), func(i):
		Settings.set_language(Settings.LANGUAGES[i])
		build.call_deferred()))
	_row(p, tr("SET_HEAD_BOB"), _check(Settings.head_bob, func(b): Settings.head_bob = b))
	var scales := [0.0, 1.0, 1.25, 1.5, 1.75, 2.0]
	var names := [tr("SET_TOUCH_AUTO"), "100%", "125%", "150%", "175%", "200%"]
	_row(p, tr("SET_UI_SCALE"), _option(names, maxi(0, scales.find(Settings.ui_scale)), func(i):
		Settings.ui_scale = scales[i]
		Settings.apply()
		build.call_deferred()))
	return p


func _graphics() -> VBoxContainer:
	var p := _page(tr("SET_TAB_GRAPHICS"))
	var q := [tr("SET_Q_LOW"), tr("SET_Q_MEDIUM"), tr("SET_Q_HIGH"), tr("SET_Q_ULTRA")]
	_row(p, tr("SET_QUALITY"), _option(q, Settings.QUALITY.find(Settings.quality), func(i):
		Settings.quality = Settings.QUALITY[i]
		Settings.apply()
		get_tree().call_group("quality_listeners", "apply_quality")))
	if not Settings.is_mobile():
		_row(p, tr("SET_FULLSCREEN"), _check(Settings.fullscreen, func(b):
			Settings.fullscreen = b
			Settings.apply()))
		_row(p, tr("SET_VSYNC"), _check(Settings.vsync, func(b):
			Settings.vsync = b
			Settings.apply()))
	_row(p, tr("SET_RENDER_SCALE"), _slider(Settings.render_scale, 0.5, 1.0, 0.05, func(x):
		Settings.render_scale = x
		Settings.apply()))
	_row(p, tr("SET_FOV"), _slider(Settings.fov, 60, 100, 1, func(x):
		Settings.fov = x
		Settings.changed.emit(), "%d°", 1.0))
	var fps := [0, 60, 120, 144, 240]
	_row(p, tr("SET_MAX_FPS"), _option([tr("SET_UNLIMITED"), "60", "120", "144", "240"], maxi(0, fps.find(Settings.max_fps)), func(i):
		Settings.max_fps = fps[i]
		Settings.apply()))
	return p


func _audio() -> VBoxContainer:
	var p := _page(tr("SET_TAB_AUDIO"))
	_row(p, tr("SET_MASTER"), _slider(Settings.master_volume, 0, 1, 0.01, func(x):
		Settings.master_volume = x
		Settings.apply()))
	_row(p, tr("SET_SFX"), _slider(Settings.sfx_volume, 0, 1, 0.01, func(x):
		Settings.sfx_volume = x
		Settings.apply()))
	_row(p, tr("SET_AMBIENCE"), _slider(Settings.ambience_volume, 0, 1, 0.01, func(x):
		Settings.ambience_volume = x
		Settings.apply()))
	return p


func _controls() -> VBoxContainer:
	var p := _page(tr("SET_TAB_CONTROLS"))
	var modes := ["auto", "on", "off"]
	_row(p, tr("SET_TOUCH_CONTROLS"), _option([tr("SET_TOUCH_AUTO"), tr("SET_TOUCH_ON"), tr("SET_TOUCH_OFF")],
		maxi(0, modes.find(Settings.touch_mode)), func(i):
			Settings.set_touch_mode(modes[i])
			build.call_deferred()))
	if Settings.touch_active():
		_row(p, tr("SET_TOUCH_LOOK"), _slider(Settings.touch_look_sensitivity, 0.05, 0.5, 0.01, func(x): Settings.touch_look_sensitivity = x, "%.2f", 1.0))
		_row(p, tr("SET_INVERT_Y"), _check(Settings.invert_y, func(b): Settings.invert_y = b))
		return p
	_row(p, tr("SET_SENSITIVITY"), _slider(Settings.mouse_sensitivity, 0.03, 0.4, 0.005, func(x): Settings.mouse_sensitivity = x, "%.2f", 1.0))
	_row(p, tr("SET_INVERT_Y"), _check(Settings.invert_y, func(b): Settings.invert_y = b))
	var sc := ScrollContainer.new()
	TouchScroll.register(sc)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var g := GridContainer.new()
	g.columns = 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 30)
	sc.add_child(g)
	p.add_child(sc)
	for action in Settings.DEFAULT_BINDINGS:
		if action == "pause":
			continue
		var l := UIKit.label(tr("ACTION_" + action.to_upper()), 16)
		l.custom_minimum_size.x = 330
		g.add_child(l)
		var b := UIKit.button("")
		b.custom_minimum_size.x = 200
		b.pressed.connect(func():
			_rebinding = action
			_refresh_binds())
		g.add_child(b)
		_bind_buttons[action] = b
	var reset := UIKit.button(tr("SET_RESET_KEYS"))
	reset.pressed.connect(func():
		Settings.reset_bindings()
		_refresh_binds())
	p.add_child(reset)
	_refresh_binds()
	return p


func _refresh_binds() -> void:
	for a in _bind_buttons:
		var b: Button = _bind_buttons[a]
		b.text = tr("SET_PRESS_KEY") if a == _rebinding else Settings.key_label(a)


func _input(event: InputEvent) -> void:
	if _rebinding == "":
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed):
		if event is InputEventKey and event.keycode == KEY_ESCAPE:
			_rebinding = ""
		else:
			Settings.rebind(_rebinding, event)
			_rebinding = ""
		_refresh_binds()
		get_viewport().set_input_as_handled()
