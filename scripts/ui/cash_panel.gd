extends Control
## Cash payment: count the change out of the drawer.

signal closed

const DENOMS := [100.0, 50.0, 20.0, 10.0, 5.0, 1.0, 0.25, 0.10, 0.05, 0.01]

var register: Node
var _given: Array[float] = []
var _given_l: Label
var _msg: Label
var _list: Label


func setup(_hud: Node, data: Variant) -> void:
	register = data
	Sfx.play_ui("ui_click")
	var m := UIKit.modal(640)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("CASH_TITLE"), func(): closed.emit())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	for row in [[tr("POS_TOTAL"), UIKit.money(register.total)], [tr("CASH_RECEIVED"), UIKit.money(register.cash_given)],
			[tr("CASH_CHANGE_DUE"), UIKit.money(register.change_due())]]:
		grid.add_child(UIKit.label(row[0], 17, UIKit.DIM))
		grid.add_child(UIKit.label(row[1], 20, UIKit.TEXT, UIKit.F_MONO))
	v.add_child(grid)
	v.add_child(UIKit.hsep())
	v.add_child(UIKit.caption(tr("CASH_DRAWER")))
	var bills := HBoxContainer.new()
	var coins := HBoxContainer.new()
	for d: float in DENOMS:
		var b := UIKit.button(("$%d" % int(d)) if d >= 1.0 else ("%d¢" % int(round(d * 100))))
		b.custom_minimum_size = Vector2(104 if d >= 1.0 else 84, 64 if d >= 1.0 else 56)
		b.add_theme_font_override("font", UIKit.F_MONO)
		b.add_theme_font_size_override("font_size", 19)
		b.pressed.connect(_add.bind(d))
		(bills if d >= 1.0 else coins).add_child(b)
	v.add_child(bills)
	v.add_child(coins)
	var h := HBoxContainer.new()
	h.add_child(UIKit.label(tr("CASH_GIVEN"), 17, UIKit.DIM))
	_given_l = UIKit.label("$0.00", 24, UIKit.TEXT, UIKit.F_MONO)
	h.add_child(_given_l)
	h.add_child(UIKit.hspacer())
	var undo := UIKit.button(tr("CASH_UNDO"))
	undo.pressed.connect(func(): if not _given.is_empty(): _given.pop_back(); _refresh())
	h.add_child(undo)
	var clear := UIKit.button(tr("CASH_CLEAR"))
	clear.pressed.connect(func(): _given.clear(); _refresh())
	h.add_child(clear)
	v.add_child(h)
	_list = UIKit.label("", 14, UIKit.FAINT, UIKit.F_MONO)
	_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_list)
	_msg = UIKit.label("", 14, UIKit.BAD)
	v.add_child(_msg)
	var ok := UIKit.button(tr("CASH_CONFIRM"), true)
	ok.custom_minimum_size.y = 50
	ok.pressed.connect(_confirm)
	v.add_child(ok)
	_refresh()


func _add(d: float) -> void:
	_given.append(d)
	Sfx.play_ui("coins" if d < 1.0 else "bills", -6.0)
	_refresh()


func _sum() -> float:
	var s := 0.0
	for d in _given:
		s += d
	return snappedf(s, 0.01)


func _refresh() -> void:
	_given_l.text = UIKit.money(_sum())
	var parts: PackedStringArray = []
	for d in _given:
		parts.append(("$%d" % int(d)) if d >= 1.0 else ("%d¢" % int(round(d * 100))))
	_list.text = "  ".join(parts)
	_msg.text = ""


func _confirm() -> void:
	if register.submit_change(_sum()):
		closed.emit()
	else:
		var diff: float = _sum() - float(register.change_due())
		_msg.text = tr("CASH_WRONG_OVER") % UIKit.money(diff) if diff > 0 else tr("CASH_WRONG_UNDER") % UIKit.money(-diff)
