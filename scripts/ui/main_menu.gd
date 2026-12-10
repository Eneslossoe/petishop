extends Node3D
## Title screen over a slow camera move through the real store.

const GAME := "res://scenes/game/game.tscn"
const SHOTS := [
	[Vector3(13.6, 1.65, 10.6), Vector3(5.0, 1.2, 3.0), Vector3(11.2, 1.6, 10.9), Vector3(4.0, 1.1, 2.6)],
	[Vector3(1.6, 1.5, 2.2), Vector3(8.0, 1.0, 9.0), Vector3(2.6, 1.55, 3.6), Vector3(9.5, 1.0, 9.5)],
	[Vector3(9.6, 1.7, -3.6), Vector3(8.0, 1.6, 4.0), Vector3(6.4, 1.7, -3.4), Vector3(8.0, 1.5, 5.0)],
]

var _cam: Camera3D
var _shot := 0
var _t := 0.0
var _ui: Control
var _menu: VBoxContainer
var _menu_root: Control
var _fit := Callable()
var _overlay: Control = null
var _fade: ColorRect


func _ready() -> void:
	get_tree().paused = false
	Game.clock_running = false
	if Net.is_online():
		Net.leave()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var store: Node3D = (load("res://scenes/store/store.tscn") as PackedScene).instantiate()
	add_child(store)
	for n in store.find_children("Logic", "", true, false):
		n.process_mode = Node.PROCESS_MODE_DISABLED
	var we := store.find_children("*", "WorldEnvironment", true, false)
	if not we.is_empty():
		Settings.apply_environment((we[0] as WorldEnvironment).environment)
	Settings.apply_light_shadows(store.find_children("*", "Light3D", true, false))
	_cam = Camera3D.new()
	_cam.fov = 58.0
	add_child(_cam)
	_cam.current = true
	_dress_store(store)
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_ui)
	_build()
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 1.2)
	Settings.language_changed.connect(func(_c): _build())
	if Net.status.begins_with("COOP_ERR"):
		_show_coop.call_deferred()      # e.g. the host left: say so
	var amb := AudioStreamPlayer.new()
	amb.stream = Sfx.loop_stream("amb_room")
	amb.bus = &"Ambience"
	amb.volume_db = -16.0
	amb.autoplay = true
	add_child(amb)


## The backdrop shows a fully fitted-out store: showcase furniture, shelves filled.
func _dress_store(store: Node3D) -> void:
	var root := Node3D.new()
	root.name = "Furniture"
	store.add_child(root)
	for e: Dictionary in Furniture.load_layout("res://data/showcase_layout.json"):
		var f := Furniture.from_entry(e)
		if f:
			root.add_child(f)
	await get_tree().process_frame
	Furniture.stock_from_planogram(get_tree(), 0.85, 0.95)


func _process(delta: float) -> void:
	_t += delta / 22.0
	if _t >= 1.0:
		_t = 0.0
		_shot = (_shot + 1) % SHOTS.size()
	var s: Array = SHOTS[_shot]
	var k := smoothstep(0.0, 1.0, _t)
	var pos: Vector3 = (s[0] as Vector3).lerp(s[2], k)
	var look: Vector3 = (s[1] as Vector3).lerp(s[3], k)
	_cam.global_position = pos
	_cam.look_at(look)


func _build() -> void:
	for c in _ui.get_children():
		c.queue_free()
	var grad := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.032, 0.036, 0.92))
	g.set_color(1, Color(0.03, 0.032, 0.036, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	gt.width = 512
	gt.height = 8
	grad.texture = gt
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	grad.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	grad.custom_minimum_size.x = 900
	grad.size.x = 900
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(grad)
	# the menu column scrolls and centres itself, so it fits a phone held sideways too
	var touch := Settings.touch_active()
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ui.add_child(scroll)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64 if touch else 130)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 90)
	scroll.add_child(margin)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 440
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 6 if touch else 10)
	margin.add_child(v)
	if _fit.is_valid() and _ui.resized.is_connected(_fit):
		_ui.resized.disconnect(_fit)
	_fit = func():
		if is_instance_valid(v):
			v.custom_minimum_size.y = maxf(0.0, _ui.size.y - 24 - 90)
	_ui.resized.connect(_fit)
	_fit.call()
	v.add_child(UIKit.label("PETISHOP", 72 if touch else 96, Color(0.96, 0.95, 0.92), UIKit.F_COND_B))
	var sub := UIKit.label(tr("MENU_SUBTITLE").to_upper(), 18, UIKit.ACCENT, UIKit.F_SEMI)
	v.add_child(sub)
	v.add_child(UIKit.spacer(16 if touch else 36))
	_menu = v
	var latest := SaveSystem.latest_slot()
	if latest >= 0:
		var meta := SaveSystem.slot_meta(latest)
		var b := _item(tr("MENU_CONTINUE"), true)
		b.tooltip_text = ""
		b.pressed.connect(func(): _load(latest))
		v.add_child(b)
		var info := UIKit.label(tr("MENU_SAVE_INFO") % [int(meta.get("day", 1)), meta.get("time", ""), UIKit.money(float(meta.get("money", 0)))], 14, UIKit.DIM)
		v.add_child(info)
		v.add_child(UIKit.spacer(4))
	var ng := _item(tr("MENU_NEW_GAME"), latest < 0)
	ng.pressed.connect(_new_game)
	v.add_child(ng)
	var lg := _item(tr("MENU_LOAD_GAME"))
	lg.disabled = latest < 0
	lg.pressed.connect(_show_load)
	v.add_child(lg)
	var co := _item(tr("MENU_COOP"))
	co.pressed.connect(_show_coop)
	v.add_child(co)
	var st := _item(tr("MENU_SETTINGS"))
	st.pressed.connect(_show_settings)
	v.add_child(st)
	var cr := _item(tr("MENU_CREDITS"))
	cr.pressed.connect(_show_credits)
	v.add_child(cr)
	var q := _item(tr("MENU_QUIT"))
	q.pressed.connect(func(): get_tree().quit())
	v.add_child(q)
	_menu_root = scroll
	# footer: language + version
	var foot := HBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.position = Vector2(64 if touch else 130, -70)
	foot.add_theme_constant_override("separation", 6)
	_ui.add_child(foot)
	for code in Settings.LANGUAGES:
		var lb := UIKit.button(code.to_upper())
		lb.toggle_mode = true
		lb.button_pressed = Settings.language == code
		lb.pressed.connect(func():
			Settings.set_language(code)
			Settings.save_settings())
		foot.add_child(lb)
	foot.add_child(UIKit.label("    v" + str(ProjectSettings.get_setting("application/config/version")), 14, UIKit.FAINT))


func _item(text: String, primary := false) -> Button:
	var b := UIKit.button(text, primary)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(380, 48 if Settings.touch_active() else 54)
	b.add_theme_font_size_override("font_size", 19)
	if not primary:
		var n := StyleBoxFlat.new()
		n.bg_color = Color(0, 0, 0, 0)
		n.content_margin_left = 18
		var h := StyleBoxFlat.new()
		h.bg_color = Color(1, 1, 1, 0.06)
		h.set_corner_radius_all(5)
		h.border_color = UIKit.ACCENT
		h.border_width_left = 3
		h.content_margin_left = 22
		b.add_theme_stylebox_override("normal", n)
		b.add_theme_stylebox_override("hover", h)
		b.add_theme_stylebox_override("focus", h)
		b.add_theme_stylebox_override("pressed", h)
		b.add_theme_stylebox_override("disabled", n)
	return b


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null
	_menu_root.visible = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _overlay:
		if _overlay.has_method("on_escape"):
			_overlay.on_escape()
		else:
			_close_overlay()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _overlay:
		if _overlay.has_method("on_escape"):
			_overlay.on_escape()
		else:
			_close_overlay()
		get_viewport().set_input_as_handled()


func _show_settings() -> void:
	var s: Control = load("res://scripts/ui/settings_panel.gd").new()
	s.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(s)
	s.build()
	s.closed.connect(_close_overlay)
	_overlay = s
	_menu_root.visible = false


func _show_credits() -> void:
	var m := UIKit.modal(760)
	var root: Control = m[0]
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("MENU_CREDITS"), _close_overlay)
	var f := FileAccess.open("res://CREDITS.md", FileAccess.READ)
	var r := RichTextLabel.new()
	r.fit_content = true
	r.custom_minimum_size = Vector2(700, 420)
	r.scroll_active = true
	r.text = f.get_as_text() if f else ""
	v.add_child(r)
	_ui.add_child(root)
	_overlay = root
	_menu_root.visible = false


func _show_load() -> void:
	var m := UIKit.modal(760)
	var root: Control = m[0]
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("MENU_LOAD_GAME"), _close_overlay)
	for s in SaveSystem.SLOTS:
		var meta := SaveSystem.slot_meta(s)
		var h := HBoxContainer.new()
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(UIKit.label(tr("MENU_SLOT") % (s + 1), 18, UIKit.TEXT, UIKit.F_SEMI))
		if meta.is_empty():
			info.add_child(UIKit.label(tr("MENU_SLOT_EMPTY"), 14, UIKit.FAINT))
		else:
			info.add_child(UIKit.label(tr("MENU_SAVE_INFO") % [int(meta.day), meta.time, UIKit.money(float(meta.money))] + "  ·  " + str(meta.get("saved_at", "")), 14, UIKit.DIM))
		h.add_child(info)
		if not meta.is_empty():
			var del := UIKit.button(tr("MENU_DELETE"))
			del.pressed.connect(func():
				SaveSystem.delete_slot(s)
				_close_overlay()
				_build()
				_show_load())
			h.add_child(del)
			var ld := UIKit.button(tr("MENU_LOAD"), true)
			ld.pressed.connect(func(): _load(s))
			h.add_child(ld)
		v.add_child(h)
		v.add_child(UIKit.hsep())
	_ui.add_child(root)
	_overlay = root
	_menu_root.visible = false


# ------------------------------------------------------------------------- co-op
func _show_coop() -> void:
	if _overlay:
		_close_overlay()
	var m := UIKit.modal(720)
	var root: Control = m[0]
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("COOP_TITLE"), func():
		if Net.is_client():
			Net.leave()
		Net.status = ""
		_close_overlay())
	var intro := UIKit.label(tr("COOP_INTRO"), 15, UIKit.DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 640
	v.add_child(intro)
	v.add_child(UIKit.spacer(8))
	v.add_child(UIKit.label(tr("COOP_HOST_TITLE"), 19, UIKit.TEXT, UIKit.F_SEMI))
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 10)
	v.add_child(hh)
	var latest := SaveSystem.latest_slot()
	if latest >= 0:
		var hc := UIKit.button(tr("COOP_HOST_CONTINUE"), true)
		hc.custom_minimum_size.y = 50
		hc.pressed.connect(func(): _host(latest))
		hh.add_child(hc)
	var hn := UIKit.button(tr("COOP_HOST_NEW"), latest < 0)
	hn.custom_minimum_size.y = 50
	hn.pressed.connect(func(): _host(-1))
	hh.add_child(hn)
	v.add_child(UIKit.spacer(6))
	v.add_child(UIKit.hsep())
	v.add_child(UIKit.label(tr("COOP_JOIN_TITLE"), 19, UIKit.TEXT, UIKit.F_SEMI))
	var jh := HBoxContainer.new()
	jh.add_theme_constant_override("separation", 10)
	v.add_child(jh)
	var e := LineEdit.new()
	e.placeholder_text = tr("COOP_CODE_HINT")
	e.custom_minimum_size = Vector2(300, 50)
	e.max_length = 9
	e.add_theme_font_override("font", UIKit.F_MONO)
	e.add_theme_font_size_override("font_size", 22)
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	jh.add_child(e)
	var jb := UIKit.button(tr("COOP_JOIN"), true)
	jb.custom_minimum_size = Vector2(150, 50)
	jh.add_child(jb)
	var st := UIKit.label("", 15, UIKit.ACCENT, UIKit.F_SEMI)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.custom_minimum_size.x = 640
	v.add_child(st)
	var refresh := func():
		if not is_instance_valid(st):
			return
		st.text = tr(Net.status) if Net.status != "" else ""
		st.add_theme_color_override("font_color", UIKit.BAD if Net.status.begins_with("COOP_ERR") else UIKit.ACCENT)
		var busy := Net.is_client()
		jb.disabled = busy
		e.editable = not busy
	Net.state_changed.connect(refresh)
	root.tree_exiting.connect(func(): Net.state_changed.disconnect(refresh))
	var join := func(_t := ""):
		Net.join(e.text)
	jb.pressed.connect(join)
	e.text_submitted.connect(join)
	refresh.call()
	_ui.add_child(root)
	_overlay = root
	_menu_root.visible = false


## Opens the store for friends: a saved one (slot) or a new one (-1).
func _host(slot: int) -> void:
	if not Net.host():
		_show_coop()
		return
	if slot >= 0:
		_load(slot)
	else:
		_new_game()


func _new_game() -> void:
	SaveSystem.start_new_game(SaveSystem.first_free_slot())
	_go()


func _load(slot: int) -> void:
	if SaveSystem.prepare_load(slot):
		_go()


func _go() -> void:
	set_process_unhandled_input(false)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.5)
	tw.tween_callback(func(): get_tree().change_scene_to_file(GAME))
