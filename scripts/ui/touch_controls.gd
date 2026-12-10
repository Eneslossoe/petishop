class_name TouchControls
extends Control
## Touch layer for phones and tablets (Settings.touch_active()):
##  - left half: floating move stick (appears under the thumb; push to the rim to sprint)
##  - right half: drag to look
##  - right edge: the current interaction prompts as tappable action chips
##  - top right: menu, tasks and furniture buttons; bottom right: crouch
## Chips and buttons send the same InputEventActions the keyboard would, so every
## gameplay script works unchanged with either input method.

const STICK_R := 74.0
const DEAD := 0.12
const SPRINT_PUSH := 1.35
const CHIP := Vector2(236, 60)
const BG := Color(0.063, 0.067, 0.075, 0.62)
const BG_DOWN := Color(0.93, 0.55, 0.2, 0.85)
const BORDER := Color(1, 1, 1, 0.14)

var player: Player
var hud: Node
var _stick_idx := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_idx := -1
var _held_by: Dictionary = {}          # touch index -> button
var _buttons: Array[Control] = []
var _chips: VBoxContainer
var _sys: HBoxContainer
var _crouch: Control
var _crouched := false
var _sprinting := false
var show_stick_hint := true:
	set(v):
		show_stick_hint = v
		queue_redraw()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chips = VBoxContainer.new()
	# action chips stack upward from just above the Crouch button
	_chips.alignment = BoxContainer.ALIGNMENT_END
	_chips.add_theme_constant_override("separation", 10)
	_chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chips.anchor_left = 1.0
	_chips.anchor_right = 1.0
	_chips.anchor_top = 1.0
	_chips.anchor_bottom = 1.0
	_chips.offset_left = -CHIP.x - 28
	_chips.offset_right = -28
	_chips.offset_bottom = -28 - 60 - 16
	_chips.offset_top = _chips.offset_bottom - 5 * (CHIP.y + 10)
	_chips.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_chips)
	_sys = HBoxContainer.new()
	_sys.add_theme_constant_override("separation", 10)
	_sys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sys.anchor_left = 1.0
	_sys.anchor_right = 1.0
	_sys.offset_left = -560
	_sys.offset_right = -28
	_sys.offset_top = 24
	_sys.offset_bottom = 84
	_sys.alignment = BoxContainer.ALIGNMENT_END
	add_child(_sys)
	_sys.add_child(_button(tr("TOUCH_BUILD"), "build", Vector2(130, 56)))
	_sys.add_child(_button(tr("TOUCH_TASKS"), "toggle_tasks", Vector2(130, 56)))
	_sys.add_child(_button(tr("TOUCH_MENU"), "pause", Vector2(110, 56)))
	_crouch = _button(tr("TOUCH_CROUCH"), "crouch", Vector2(150, 60))
	_crouch.anchor_left = 1.0
	_crouch.anchor_right = 1.0
	_crouch.anchor_top = 1.0
	_crouch.anchor_bottom = 1.0
	_crouch.offset_left = -150 - 28
	_crouch.offset_right = -28
	_crouch.offset_top = -60 - 28
	_crouch.offset_bottom = -28
	_crouch.set_meta("toggle", true)
	add_child(_crouch)


# ------------------------------------------------------------------------- widgets
func _button(text: String, action: String, size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", _style(false))
	var l := UIKit.label(text, 18, UIKit.TEXT, UIKit.F_SEMI)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	p.set_meta("action", action)
	p.set_meta("enabled", true)
	_buttons.append(p)
	return p


static func _style(down: bool, enabled := true) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = BG_DOWN if down else BG
	if not enabled:
		s.bg_color = Color(BG.r, BG.g, BG.b, 0.35)
	s.border_color = BORDER
	s.set_border_width_all(1)
	s.set_corner_radius_all(8)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


## Mirrors the player's interaction prompts as chips (called by the HUD).
func set_prompts(prompts: Array) -> void:
	# same buttons, new texts (e.g. the next item to scan): update in place so a held
	# button keeps repeating instead of being released by a rebuild
	var want: Array = []
	for p: Dictionary in prompts:
		var action: String = p.get("action", "")
		if action == "" or action == "build" or want.size() >= 5:
			continue
		want.append(p)
	var live: Array = _chips.get_children().filter(func(c): return not c.is_queued_for_deletion())
	if live.size() == want.size() and not want.is_empty():
		var same := true
		for i in want.size():
			if String(live[i].get_meta("action")) != String(want[i].get("action")):
				same = false
				break
		if same:
			for i in want.size():
				var chip: PanelContainer = live[i]
				var en: bool = want[i].get("enabled", true)
				(chip.get_child(0) as Label).text = want[i].get("text", "")
				if bool(chip.get_meta("enabled", true)) != en:
					chip.set_meta("enabled", en)
					chip.add_theme_stylebox_override("panel", _style(false, en))
					chip.modulate.a = 1.0 if en else 0.6
			return
	for c in _chips.get_children():
		_buttons.erase(c)
		c.queue_free()
	for k in _held_by.keys():
		if not is_instance_valid(_held_by[k]) or (_held_by[k] as Node).get_parent() == _chips:
			_release_button(k)
	var shown := 0
	for p: Dictionary in prompts:
		var action: String = p.get("action", "")
		if action == "" or action == "build" or shown >= 5:
			continue
		shown += 1
		var chip := _button(p.get("text", ""), action, CHIP)
		var en: bool = p.get("enabled", true)
		chip.set_meta("enabled", en)
		chip.add_theme_stylebox_override("panel", _style(false, en))
		if not en:
			chip.modulate.a = 0.6
		_chips.add_child(chip)


# ------------------------------------------------------------------------- input
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var pos := _to_local(t.position)
		if t.pressed:
			var b := _button_at(pos)
			if b:
				_press_button(t.index, b)
			elif pos.x < size.x * 0.42 and _stick_idx < 0:
				_stick_idx = t.index
				_stick_origin = pos
				_stick_pos = pos
			elif _look_idx < 0:
				_look_idx = t.index
			queue_redraw()
		else:
			if _held_by.has(t.index):
				_release_button(t.index)
			if t.index == _stick_idx:
				_stick_idx = -1
				_apply_stick(Vector2.ZERO)
			if t.index == _look_idx:
				_look_idx = -1
			queue_redraw()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_idx:
			_stick_pos = _to_local(d.position)
			var v := (_stick_pos - _stick_origin) / STICK_R
			_apply_stick(v)
			queue_redraw()
		elif d.index == _look_idx and player:
			player.add_look(d.relative)


## Screen (window pixels) -> this control's coordinates (the canvas is scaled for UI).
func _to_local(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p


func _button_at(pos: Vector2) -> Control:
	for b in _buttons:
		if is_instance_valid(b) and b.is_visible_in_tree() and b.get_global_rect().grow(6).has_point(pos):
			return b
	return null


func _press_button(index: int, b: Control) -> void:
	if not bool(b.get_meta("enabled", true)):
		Sfx.play_ui("notify_warn", -10.0)
		return
	var action: String = b.get_meta("action")
	Sfx.play_ui("ui_click", -6.0)
	if action == "pause":
		hud.open_panel("pause")
		return
	if bool(b.get_meta("toggle", false)):
		_crouched = not _crouched
		_send(action, _crouched)
		(b as PanelContainer).add_theme_stylebox_override("panel", _style(_crouched))
		return
	_held_by[index] = b
	(b as PanelContainer).add_theme_stylebox_override("panel", _style(true))
	_send(action, true)


func _release_button(index: int) -> void:
	var b: Control = _held_by.get(index)
	_held_by.erase(index)
	if b == null or not is_instance_valid(b):
		return
	(b as PanelContainer).add_theme_stylebox_override("panel", _style(false, bool(b.get_meta("enabled", true))))
	_send(b.get_meta("action"), false)


func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


func _apply_stick(v: Vector2) -> void:
	var push := v.length()
	if push > 1.0:
		v = v / push
	if v.length() < DEAD:
		v = Vector2.ZERO
	_set_axis("move_left", maxf(0.0, -v.x))
	_set_axis("move_right", maxf(0.0, v.x))
	_set_axis("move_forward", maxf(0.0, -v.y))
	_set_axis("move_back", maxf(0.0, v.y))
	var sprint := push >= SPRINT_PUSH and v.y < -0.5
	if sprint != _sprinting:
		_sprinting = sprint
		if sprint:
			Input.action_press("sprint")
		else:
			Input.action_release("sprint")


func _set_axis(action: String, s: float) -> void:
	if s > 0.0:
		Input.action_press(action, s)
	else:
		Input.action_release(action)


## Lifts every finger (panels opening, app losing focus).
func reset() -> void:
	for k in _held_by.keys():
		_release_button(k)
	_stick_idx = -1
	_look_idx = -1
	_apply_stick(Vector2.ZERO)
	queue_redraw()


# ------------------------------------------------------------------------- drawing
func _draw() -> void:
	if _stick_idx >= 0:
		draw_circle(_stick_origin, STICK_R, Color(0, 0, 0, 0.18))
		draw_arc(_stick_origin, STICK_R, 0, TAU, 64, Color(1, 1, 1, 0.35), 2.0, true)
		var k := _stick_pos - _stick_origin
		if k.length() > STICK_R:
			k = k.normalized() * STICK_R
		var col := BG_DOWN if _sprinting else Color(1, 1, 1, 0.55)
		draw_circle(_stick_origin + k, 30.0, col)
	elif show_stick_hint:
		# resting hint where the thumb usually lands
		var c := Vector2(170, size.y - 170)
		draw_arc(c, STICK_R, 0, TAU, 64, Color(1, 1, 1, 0.12), 2.0, true)
		draw_circle(c, 26.0, Color(1, 1, 1, 0.08))
