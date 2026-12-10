class_name HUD
extends CanvasLayer
## In-game HUD (clock, money, tasks, prompts, held item, notifications) and the
## owner of modal panels (pricing, computer, payment, pause, summary...).

signal panel_opened(name: String)
signal panel_closed(name: String)

const PANELS := {
	"price": "res://scripts/ui/price_panel.gd",
	"computer": "res://scripts/ui/computer_panel.gd",
	"card": "res://scripts/ui/card_panel.gd",
	"cash": "res://scripts/ui/cash_panel.gd",
	"pause": "res://scripts/ui/pause_menu.gd",
	"summary": "res://scripts/ui/day_summary.gd",
	"build": "res://scripts/ui/build_panel.gd",
}

var player: Player
var world: Node
var _root: Control
var _time: Label
var _day: Label
var _money: Label
var _money_delta: Label
var _status: Label
var _status_dot: ColorRect
var _tasks_box: VBoxContainer
var _tasks_panel: PanelContainer
var _prompts: VBoxContainer
var _target_name: Label
var _held_panel: PanelContainer
var _held_name: Label
var _held_info: Label
var _toasts: VBoxContainer
var _cross: Control
var _modal_layer: Control
var _panel: Control = null
var _panel_name := ""
var _has_target := false
var _touch: TouchControls = null
var _coop: Label


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_status()
	_build_tasks()
	_build_prompts()
	_build_held()
	_build_toasts()
	_build_crosshair()
	if Settings.touch_active():
		_touch = TouchControls.new()
		_touch.name = "Touch"
		_touch.hud = self
		add_child(_touch)
		# touch layout: the right edge belongs to the buttons (menu row on top, action
		# chips stacked above Crouch), so the carried box and the task list (hidden until
		# asked for) go down the left side under the clock
		_tasks_panel.visible = false
		_tasks_panel.custom_minimum_size.x = 360
		_tasks_panel.grow_horizontal = Control.GROW_DIRECTION_END
		_place(_held_panel, Vector2(0, 0), Vector2(0, 0), Rect2(32, 150, 340, 88))
		_held_panel.grow_vertical = Control.GROW_DIRECTION_END
		_tasks_panel.visibility_changed.connect(_layout_touch)
		_held_panel.visibility_changed.connect(_layout_touch)
		_layout_touch()
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area.call_deferred()
	_modal_layer = Control.new()
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_layer)
	Game.money_changed.connect(_on_money)
	Game.time_changed.connect(func(_m): _refresh_clock())
	Game.store_open_changed.connect(func(_o): _refresh_status())
	Game.tasks_changed.connect(_refresh_tasks)
	Game.notify.connect(_on_notify)
	Game.day_started.connect(func(_d):
		_refresh_clock()
		if _panel_name == "summary":
			close_panel())       # in co-op someone else may have started the day
	Net.state_changed.connect(_refresh_coop)
	Settings.language_changed.connect(func(_c): _refresh_all())
	_refresh_all()


## Touch: stack the left column (status, carried box, tasks) without overlaps.
func _layout_touch() -> void:
	if _touch == null:
		return
	var y := 150.0
	if _held_panel.visible:
		y += 100.0
	_place(_tasks_panel, Vector2(0, 0), Vector2(0, 0), Rect2(32, y, 360, 0))
	_touch.show_stick_hint = not _tasks_panel.visible


## Keep the HUD inside the display's safe area (camera cut-outs, rounded corners).
func _apply_safe_area() -> void:
	if not Settings.is_mobile():
		return
	var win := Vector2(DisplayServer.window_get_size())
	if win.x <= 0.0:
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var k := get_viewport().get_visible_rect().size.x / win.x
	var l := maxf(safe.position.x, 0.0) * k
	var t := maxf(safe.position.y, 0.0) * k
	var r := maxf(win.x - safe.end.x, 0.0) * k
	var b := maxf(win.y - safe.end.y, 0.0) * k
	for c: Control in [_root, _touch, _modal_layer]:
		if c:
			c.offset_left = l
			c.offset_top = t
			c.offset_right = -r
			c.offset_bottom = -b


func bind_player(p: Player) -> void:
	player = p
	if _touch:
		_touch.player = p
	p.prompts_changed.connect(_on_prompts)
	p.held_changed.connect(_on_held)
	p.request_panel.connect(open_panel)


## Anchor a control and set its offsets (rect relative to the anchor point).
static func _place(c: Control, a0: Vector2, a1: Vector2, r: Rect2) -> void:
	c.anchor_left = a0.x
	c.anchor_top = a0.y
	c.anchor_right = a1.x
	c.anchor_bottom = a1.y
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.position.x + r.size.x
	c.offset_bottom = r.position.y + r.size.y


func _refresh_all() -> void:
	_on_money(Game.money, 0.0)
	_refresh_clock()
	_refresh_status()
	_refresh_tasks()
	_refresh_coop()


# ------------------------------------------------------------------------- status
func _build_status() -> void:
	var p := UIKit.panel(16, Color(0.063, 0.067, 0.075, 0.82))
	p.position = Vector2(32, 28)
	_root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	_time = UIKit.label("08:00", 40, UIKit.TEXT, UIKit.F_COND_B)
	row.add_child(_time)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", -2)
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	_day = UIKit.label("", 15, UIKit.DIM, UIKit.F_SEMI)
	dv.add_child(_day)
	var st := HBoxContainer.new()
	st.add_theme_constant_override("separation", 6)
	_status_dot = ColorRect.new()
	_status_dot.custom_minimum_size = Vector2(8, 8)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	st.add_child(_status_dot)
	_status = UIKit.label("", 14, UIKit.DIM, UIKit.F_SEMI)
	st.add_child(_status)
	dv.add_child(st)
	row.add_child(dv)
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 10)
	v.add_child(mrow)
	_money = UIKit.label("$0.00", 24, UIKit.TEXT, UIKit.F_SEMI)
	mrow.add_child(_money)
	_money_delta = UIKit.label("", 17, UIKit.GOOD, UIKit.F_SEMI)
	_money_delta.size_flags_vertical = Control.SIZE_SHRINK_END
	_money_delta.modulate.a = 0.0
	mrow.add_child(_money_delta)
	_coop = UIKit.label("", 13, UIKit.ACCENT, UIKit.F_SEMI)
	_coop.visible = false
	v.add_child(_coop)


## Co-op: the join code and who is in.
func _refresh_coop() -> void:
	if _coop == null:
		return
	_coop.visible = Net.is_online()
	if Net.is_host():
		_coop.text = tr("HUD_COOP_HOST") % [Net.code, Net.friend_count() + 1]
	elif Net.is_client():
		_coop.text = tr("HUD_COOP_CLIENT") % Net.code


## A friend's action on the host is reported to that friend, not here.
func _on_notify(text: String, kind: String) -> void:
	if Net.acting_peer != 0:
		return
	toast(text, kind)


func _refresh_clock() -> void:
	_time.text = Game.clock_text()
	_day.text = tr("HUD_DAY") % Game.day


func _refresh_status() -> void:
	_status.text = tr("HUD_OPEN") if Game.store_open else tr("HUD_CLOSED")
	_status_dot.color = UIKit.GOOD if Game.store_open else UIKit.BAD


func _on_money(v: float, delta: float) -> void:
	_money.text = UIKit.money(v)
	if absf(delta) > 0.001:
		_money_delta.text = ("+" if delta > 0 else "") + UIKit.money(delta)
		_money_delta.add_theme_color_override("font_color", UIKit.GOOD if delta > 0 else UIKit.BAD)
		var tw := create_tween()
		_money_delta.modulate.a = 1.0
		tw.tween_interval(1.6)
		tw.tween_property(_money_delta, "modulate:a", 0.0, 0.6)


# ------------------------------------------------------------------------- tasks
func _build_tasks() -> void:
	_tasks_panel = UIKit.panel(16, Color(0.063, 0.067, 0.075, 0.78))
	_tasks_panel.custom_minimum_size.x = 380
	_place(_tasks_panel, Vector2(1, 0), Vector2(1, 0), Rect2(-412, 28, 380, 0))
	_tasks_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_tasks_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_tasks_panel.add_child(v)
	var h := HBoxContainer.new()
	h.add_child(UIKit.caption(tr("HUD_TASKS")))
	h.add_child(UIKit.hspacer())
	if not Settings.touch_active():
		h.add_child(UIKit.keycap(Settings.key_label("toggle_tasks")))
	v.add_child(h)
	_tasks_box = VBoxContainer.new()
	_tasks_box.add_theme_constant_override("separation", 7)
	v.add_child(_tasks_box)


func _refresh_tasks() -> void:
	if _tasks_box == null:
		return
	(_tasks_panel.get_child(0).get_child(0).get_child(0) as Label).text = tr("HUD_TASKS").to_upper()
	for c in _tasks_box.get_children():
		c.queue_free()
	for t: Dictionary in Game.tasks:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var box := Panel.new()
		box.custom_minimum_size = Vector2(14, 14)
		box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(3)
		sb.bg_color = UIKit.ACCENT if t.done else Color(0, 0, 0, 0)
		sb.border_color = UIKit.ACCENT if t.done else Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		box.add_theme_stylebox_override("panel", sb)
		row.add_child(box)
		var l := UIKit.label(Game.task_text(t), 16, UIKit.FAINT if t.done else UIKit.TEXT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(l)
		var pt := Game.task_progress_text(t)
		if pt != "":
			row.add_child(UIKit.label(pt, 14, UIKit.DIM, UIKit.F_MONO))
		_tasks_box.add_child(row)


# ------------------------------------------------------------------------- prompts
func _build_prompts() -> void:
	var holder := VBoxContainer.new()
	holder.custom_minimum_size.x = 600
	_place(holder, Vector2(0.5, 0.5), Vector2(0.5, 0.5), Rect2(-300, 70, 600, 0))
	holder.alignment = BoxContainer.ALIGNMENT_BEGIN
	holder.add_theme_constant_override("separation", 6)
	_root.add_child(holder)
	_target_name = UIKit.label("", 15, Color(0.82, 0.82, 0.8), UIKit.F_SEMI)
	_target_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_name.add_theme_constant_override("outline_size", 6)
	_target_name.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	holder.add_child(_target_name)
	_prompts = VBoxContainer.new()
	_prompts.add_theme_constant_override("separation", 5)
	holder.add_child(_prompts)


func _on_prompts(prompts: Array, target_name: String) -> void:
	for c in _prompts.get_children():
		c.queue_free()
	_target_name.text = target_name
	_has_target = false
	if _touch:
		_touch.set_prompts(prompts)
	for p: Dictionary in prompts:
		if _touch and p.get("action", "") != "":
			# actions are tappable chips on touch screens; keep only the info lines here
			if p.get("action", "") not in ["drop", "open_box", "build"]:
				_has_target = true
			continue
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 8)
		var enabled: bool = p.get("enabled", true)
		var action: String = p.get("action", "")
		if action != "":
			var kc := UIKit.keycap(Settings.key_label(action))
			if not enabled:
				kc.modulate.a = 0.35
			row.add_child(kc)
			if action != "drop" and action != "open_box":
				_has_target = true
		var l := UIKit.label(p.get("text", ""), 17, UIKit.TEXT if enabled else UIKit.DIM, UIKit.F_SEMI)
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
		row.add_child(l)
		_prompts.add_child(row)
	_cross.queue_redraw()


# ------------------------------------------------------------------------- held
func _build_held() -> void:
	_held_panel = UIKit.panel(16, Color(0.063, 0.067, 0.075, 0.82))
	_held_panel.custom_minimum_size = Vector2(340, 0)
	_place(_held_panel, Vector2(0, 1), Vector2(0, 1), Rect2(32, -120, 340, 88))
	_held_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_held_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	_held_panel.add_child(v)
	v.add_child(UIKit.caption(tr("HUD_HOLDING")))
	_held_name = UIKit.label("", 18, UIKit.TEXT, UIKit.F_SEMI)
	_held_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_held_name.custom_minimum_size.x = 308
	v.add_child(_held_name)
	_held_info = UIKit.label("", 15, UIKit.DIM)
	v.add_child(_held_info)
	_held_panel.visible = false


func _on_held(box: Node) -> void:
	_held_panel.visible = box != null
	(_held_panel.get_child(0).get_child(0) as Label).text = tr("HUD_HOLDING").to_upper()


func _process(_d: float) -> void:
	if player and player.held and is_instance_valid(player.held):
		var b: ShippingBox = player.held
		_held_name.text = Catalog.display_name(b.sku) if b.sku != "" and b.count > 0 else tr("BOX_EMPTY")
		var cap := Catalog.per_box(b.sku) if b.sku != "" else 0
		_held_info.text = "%d / %d  ·  %s" % [b.count, cap, tr("BOX_OPEN") if b.is_open else (tr("BOX_SEALED") if b.sealed else tr("BOX_CLOSED"))]
	if Input.is_action_just_pressed("toggle_tasks") and _panel == null:
		_tasks_panel.visible = not _tasks_panel.visible


# ------------------------------------------------------------------------- toasts
func _build_toasts() -> void:
	_toasts = VBoxContainer.new()
	_toasts.custom_minimum_size.x = 520
	_place(_toasts, Vector2(0.5, 0), Vector2(0.5, 0), Rect2(-260, 28, 520, 0))
	_toasts.add_theme_constant_override("separation", 8)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toasts)


func toast(text: String, kind := "info") -> void:
	var p := UIKit.panel(12, Color(0.063, 0.067, 0.075, 0.9))
	var h := HBoxContainer.new()
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 0)
	bar.color = {"good": UIKit.GOOD, "warn": UIKit.BAD}.get(kind, UIKit.ACCENT)
	h.add_child(bar)
	var l := UIKit.label(text, 16, UIKit.TEXT, UIKit.F_MED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	p.add_child(h)
	_toasts.add_child(p)
	if _toasts.get_child_count() > 4:
		_toasts.get_child(0).queue_free()
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	tw.tween_interval(4.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)
	if kind == "good":
		Sfx.play_ui("notify_good", -4.0)
	elif kind == "warn":
		Sfx.play_ui("notify_warn", -6.0)


# ------------------------------------------------------------------------- crosshair
func _build_crosshair() -> void:
	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.draw.connect(_draw_cross)
	_root.add_child(_cross)


func _draw_cross() -> void:
	if _panel != null:
		return
	if _has_target:
		_cross.draw_arc(Vector2.ZERO, 9.0, 0, TAU, 32, Color(1, 1, 1, 0.85), 1.6, true)
		_cross.draw_circle(Vector2.ZERO, 2.0, Color(1, 1, 1, 0.95))
	else:
		_cross.draw_circle(Vector2.ZERO, 2.6, Color(0, 0, 0, 0.35))
		_cross.draw_circle(Vector2.ZERO, 1.8, Color(1, 1, 1, 0.9))


# ------------------------------------------------------------------------- panels
func is_panel_open() -> bool:
	return _panel != null


func open_panel(name: String, data: Variant = null) -> void:
	if _panel != null:
		close_panel()
	if not PANELS.has(name):
		return
	var p: Control = load(PANELS[name]).new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel = p
	_panel_name = name
	_modal_layer.add_child(p)
	if p.has_method("setup"):
		p.setup(self, data)
	if p.has_signal("closed"):
		p.closed.connect(close_panel)
	if player:
		player.ui_locked = true
	if _touch:
		_touch.reset()
		_touch.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = name in ["card", "cash"]
	_prompts.get_parent().visible = false
	if (name == "pause" or name == "summary") and not Net.is_online():
		get_tree().paused = true     # a shared store keeps running
	panel_opened.emit(name)
	_cross.queue_redraw()


func close_panel() -> void:
	if _panel == null:
		return
	var n := _panel_name
	_panel.queue_free()
	_panel = null
	_panel_name = ""
	get_tree().paused = false
	_root.visible = true
	_prompts.get_parent().visible = true
	if player:
		player.ui_locked = false
	if _touch:
		_touch.visible = true
	Settings.capture_mouse(true)
	panel_closed.emit(n)
	_cross.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if _panel != null:
			if _panel.has_method("on_escape"):
				_panel.on_escape()
			else:
				close_panel()
		else:
			open_panel("pause")
	elif event is InputEventMouseButton and event.pressed and _panel == null and not Settings.touch_active() \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Settings.capture_mouse(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _panel == null and is_inside_tree():
		open_panel("pause")
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree():
		# Android back button: close the open panel, otherwise pause
		if _panel != null:
			if _panel.has_method("on_escape"):
				_panel.on_escape()
			else:
				close_panel()
		else:
			open_panel("pause")
	if what == NOTIFICATION_APPLICATION_PAUSED and is_inside_tree():
		# phones may kill a backgrounded app: keep the session safe
		SaveSystem.save_game()
