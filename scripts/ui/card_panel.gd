extends Control
## Card payment: the cashier keys the sale amount into the terminal.

signal closed

var register: Node
var _display: Label
var _msg: Label
var _entry := ""


func setup(_hud: Node, data: Variant) -> void:
	register = data
	var m := UIKit.modal(440)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("CARD_TITLE"), func(): closed.emit())
	var h := HBoxContainer.new()
	h.add_child(UIKit.label(tr("POS_TOTAL"), 17, UIKit.DIM))
	h.add_child(UIKit.hspacer())
	h.add_child(UIKit.label(UIKit.money(register.total), 22, UIKit.TEXT, UIKit.F_MONO))
	v.add_child(h)
	var screen := UIKit.panel(14, Color(0.03, 0.05, 0.045, 1.0))
	_display = UIKit.label("$0.00", 34, Color(0.6, 0.95, 0.75), UIKit.F_MONO)
	_display.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	screen.add_child(_display)
	v.add_child(screen)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for k in ["7", "8", "9", "4", "5", "6", "1", "2", "3", "C", "0", "⌫"]:
		var b := UIKit.button(k)
		b.custom_minimum_size = Vector2(120, 54)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_key.bind(k))
		grid.add_child(b)
	var c := CenterContainer.new()
	c.add_child(grid)
	v.add_child(c)
	_msg = UIKit.label(tr("CARD_HINT"), 14, UIKit.DIM)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_msg)
	var ok := UIKit.button(tr("CARD_CONFIRM"), true)
	ok.custom_minimum_size.y = 50
	ok.pressed.connect(_confirm)
	v.add_child(ok)
	_refresh()


## Digits are entered like on a real terminal: cents first (1, 2, 5 -> $1.25).
func _key(k: String) -> void:
	Sfx.play_ui("keypad")
	match k:
		"C":
			_entry = ""
		"⌫":
			_entry = _entry.left(-1)
		_:
			if _entry.length() < 7:
				_entry += k
	_refresh()


func _value() -> float:
	return (_entry.to_int() if _entry != "" else 0) / 100.0


func _refresh() -> void:
	_display.text = UIKit.money(_value())


func _confirm() -> void:
	if register.submit_card(_value()):
		closed.emit()
	else:
		_msg.text = tr("CARD_WRONG")
		_msg.add_theme_color_override("font_color", UIKit.BAD)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if k.keycode >= KEY_0 and k.keycode <= KEY_9:
		_key(str(k.keycode - KEY_0))
	elif k.keycode >= KEY_KP_0 and k.keycode <= KEY_KP_9:
		_key(str(k.keycode - KEY_KP_0))
	elif k.keycode == KEY_BACKSPACE:
		_key("⌫")
	elif k.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		_confirm()
	else:
		return
	get_viewport().set_input_as_handled()
