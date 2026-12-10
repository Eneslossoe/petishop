extends Control
## End-of-day report; continuing starts the next morning and autosaves.

signal closed

var _data: Dictionary
var _hud: Node


func setup(hud: Node, data: Variant) -> void:
	_hud = hud
	_data = data
	var m := UIKit.modal(620)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	v.add_child(UIKit.title(tr("SUM_TITLE") % int(_data.day), 36))
	v.add_child(UIKit.hsep())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 80)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(grid)
	var rows := [
		["SUM_REVENUE", UIKit.money(_data.revenue), UIKit.TEXT],
		["SUM_COGS", "-" + UIKit.money(_data.cogs), UIKit.DIM],
		["SUM_BILLS", "-" + UIKit.money(_data.bills), UIKit.DIM],
		["SUM_PROFIT", UIKit.money(_data.profit), UIKit.GOOD if _data.profit >= 0 else UIKit.BAD],
		["SUM_ORDERS", UIKit.money(_data.orders), UIKit.DIM],
		["SUM_CUSTOMERS", "%d / %d" % [int(_data.served), int(_data.customers)], UIKit.TEXT],
		["SUM_ITEMS", str(int(_data.items_sold)), UIKit.TEXT],
		["SUM_LOST", str(int(_data.lost_sales)), UIKit.BAD if int(_data.lost_sales) > 0 else UIKit.DIM],
		["SUM_REPUTATION", "%.0f / 100" % float(_data.reputation), UIKit.TEXT],
		["SUM_BALANCE", UIKit.money(_data.money), UIKit.TEXT],
	]
	for r in rows:
		grid.add_child(UIKit.label(tr(r[0]), 17, UIKit.DIM))
		var l := UIKit.label(r[1], 19, r[2], UIKit.F_MONO)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
	var best: Dictionary = _data.get("best_seller", {})
	if not best.is_empty():
		var top := ""
		var n := 0
		for s in best:
			if best[s] > n:
				n = best[s]
				top = s
		v.add_child(UIKit.spacer(4))
		v.add_child(UIKit.label(tr("SUM_BEST") % [Catalog.display_name(top), n], 16, UIKit.ACCENT))
	v.add_child(UIKit.spacer(8))
	var b := UIKit.button(tr("SUM_NEXT_DAY") % (int(_data.day) + 1), true)
	b.custom_minimum_size.y = 52
	b.pressed.connect(_next)
	v.add_child(b)
	b.grab_focus.call_deferred()


func on_escape() -> void:
	pass


func _next() -> void:
	closed.emit()
	get_tree().call_group("game_world", "start_next_day")
