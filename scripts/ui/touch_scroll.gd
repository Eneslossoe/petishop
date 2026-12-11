extends Node
## Finger scrolling for every list in the UI (autoload "TouchScroll").
##
## Godot's ScrollContainer only follows a drag that starts on empty space: list
## rows are buttons and panels that swallow the touch, so on a phone a list barely
## moved and the button under the finger fired when it was let go. This node sees
## touches before the GUI does. Once a finger travels past a small threshold inside
## a registered list, it takes the gesture over: it scrolls that list (the deepest
## one that can move in the drag's direction, inside the topmost panel), keeps
## gliding after the finger lets go, and cancels the press of the button the finger
## started on. A touch that never travels stays an ordinary tap.

const GROUP := "touch_scroll"
const MODAL_GROUP := "ui_modal"
const THRESHOLD := 12.0          # logical px before a touch counts as a drag
const FRICTION := 4.0            # glide decay per second
const MIN_GLIDE := 60.0          # px/s

var _down := false
var _dragging := false
var _start := Vector2.ZERO
var _last := Vector2.ZERO
var _last_us := 0
var _vel := Vector2.ZERO
var _target: ScrollContainer
var _axis := Vector2.ZERO
var _pos := Vector2.ZERO
var _glide := Vector2.ZERO


## Makes a ScrollContainer finger-scrollable. Its own touch drag is switched off so
## the two never fight; wheel, scrollbar and keyboard scrolling are untouched.
func register(sc: ScrollContainer) -> void:
	if sc.is_in_group(GROUP):
		return
	sc.add_to_group(GROUP)
	sc.gui_input.connect(func(e: InputEvent):
		if e.device != InputEvent.DEVICE_ID_EMULATION:
			return
		if e is InputEventMouseMotion or (e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
			sc.accept_event())


func is_dragging() -> bool:
	return _dragging


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.index != 0:
			return
		if t.pressed:
			_down = true
			_dragging = false
			_target = null
			_glide = Vector2.ZERO
			_vel = Vector2.ZERO
			_start = t.position
			_last = t.position
			_last_us = Time.get_ticks_usec()
		else:
			var idle := (Time.get_ticks_usec() - _last_us) / 1000000.0
			if _dragging and is_instance_valid(_target) and idle < 0.08 and _vel.length() > MIN_GLIDE:
				_glide = _vel
			_down = false
			_dragging = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index != 0 or not _down:
			return
		var now := Time.get_ticks_usec()
		if not _dragging:
			var off := d.position - _start
			if off.length() < THRESHOLD:
				return
			_target = _pick(_start, off)
			if _target == null:
				_down = false       # not a list gesture: leave it to sliders, the camera...
				return
			_dragging = true
			_axis = Vector2(0, 1) if absf(off.y) >= absf(off.x) else Vector2(1, 0)
			_pos = Vector2(_target.scroll_horizontal, _target.scroll_vertical)
			# buttons under the finger drop their pending press
			_target.propagate_notification(Control.NOTIFICATION_SCROLL_BEGIN)
			_last = d.position
			_last_us = now
			get_viewport().set_input_as_handled()
			return
		if not is_instance_valid(_target) or not _target.is_visible_in_tree():
			_dragging = false
			_down = false
			return
		var step := (d.position - _last) * _target_scale()
		_scroll_by(-step)
		var dt := maxf((now - _last_us) / 1000000.0, 0.001)
		_vel = _vel.lerp(-step / dt, 0.4)
		_last = d.position
		_last_us = now
		get_viewport().set_input_as_handled()
	elif _dragging and event is InputEventMouseMotion and event.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _glide == Vector2.ZERO or _dragging:
		return
	if not is_instance_valid(_target) or not _target.is_visible_in_tree():
		_glide = Vector2.ZERO
		return
	# the list was moved or rebuilt by something else: stop gliding
	if Vector2(_target.scroll_horizontal, _target.scroll_vertical) != _pos.round():
		_glide = Vector2.ZERO
		return
	var moved := _scroll_by(_glide * delta)
	_glide *= exp(-FRICTION * delta)
	if not moved or _glide.length() < 20.0:
		_glide = Vector2.ZERO


## Finger travel is in window units; a list inside a scaled layer moves by its own.
func _target_scale() -> Vector2:
	return _target.get_global_transform_with_canvas().affine_inverse().get_scale()


func _scroll_by(v: Vector2) -> bool:
	var before := Vector2(_target.scroll_horizontal, _target.scroll_vertical)
	_pos += v * _axis
	var hb := _target.get_h_scroll_bar()
	var vb := _target.get_v_scroll_bar()
	_pos.x = clampf(_pos.x, 0.0, maxf(hb.max_value - hb.page, 0.0))
	_pos.y = clampf(_pos.y, 0.0, maxf(vb.max_value - vb.page, 0.0))
	_target.scroll_horizontal = int(round(_pos.x))
	_target.scroll_vertical = int(round(_pos.y))
	return Vector2(_target.scroll_horizontal, _target.scroll_vertical) != before


func _pick(p: Vector2, off: Vector2) -> ScrollContainer:
	var vertical := absf(off.y) >= absf(off.x)
	# only lists in the panel on top: a dialog over the computer screen owns the touch
	var top: Control = null
	for m in get_tree().get_nodes_in_group(MODAL_GROUP):
		var c := m as Control
		if c and c.is_visible_in_tree() and _contains(c, p) and (top == null or c.is_greater_than(top)):
			top = c
	var best: ScrollContainer = null
	for n in get_tree().get_nodes_in_group(GROUP):
		var sc := n as ScrollContainer
		if sc == null or not sc.is_visible_in_tree() or not _contains(sc, p):
			continue
		if top != null and not top.is_ancestor_of(sc):
			continue
		if not _can_scroll(sc, vertical):
			continue
		# later in the tree = nested deeper / drawn on top
		if best == null or sc.is_greater_than(best):
			best = sc
	return best


static func _contains(c: Control, p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, c.size).has_point(c.get_global_transform_with_canvas().affine_inverse() * p)


static func _can_scroll(sc: ScrollContainer, vertical: bool) -> bool:
	if vertical:
		if sc.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			return false
		var vb := sc.get_v_scroll_bar()
		return vb.max_value - vb.page > 1.0
	if sc.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		return false
	var hb := sc.get_h_scroll_bar()
	return hb.max_value - hb.page > 1.0
