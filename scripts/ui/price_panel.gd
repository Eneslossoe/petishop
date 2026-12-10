extends Control
## Shelf price editor: shows cost, market price, margin and how shoppers will react.

signal closed

var sku := ""
var _edit: LineEdit
var _margin: Label
var _demand: Label
var _demand_bar: ProgressBar
var _hud: Node


func setup(hud: Node, data: Variant) -> void:
	_hud = hud
	sku = data
	var m := UIKit.modal(560)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	UIKit.header(v, tr("PRICE_TITLE"), func(): closed.emit())
	var p := Catalog.get_product(sku)
	v.add_child(UIKit.label(Catalog.display_name(sku), 21, UIKit.TEXT, UIKit.F_SEMI))
	v.add_child(UIKit.label("%s · %s" % [Catalog.category_name(p.get("category", "")), p.get("size_label", "")], 15, UIKit.DIM))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(UIKit.spacer(4))
	v.add_child(grid)
	for row in [[tr("PRICE_UNIT_COST"), UIKit.money(Catalog.unit_cost(sku))],
			[tr("PRICE_MARKET"), UIKit.money(Catalog.market_price(sku))],
			[tr("PRICE_CURRENT"), UIKit.money(Game.price_of(sku))]]:
		grid.add_child(UIKit.label(row[0], 16, UIKit.DIM))
		grid.add_child(UIKit.label(row[1], 16, UIKit.TEXT, UIKit.F_MONO))
	v.add_child(UIKit.hsep())
	v.add_child(UIKit.caption(tr("PRICE_NEW")))
	var h := HBoxContainer.new()
	v.add_child(h)
	var minus := UIKit.button("−", false, 48)
	minus.pressed.connect(func(): _nudge(-0.1))
	h.add_child(minus)
	_edit = LineEdit.new()
	_edit.text = "%.2f" % Game.price_of(sku)
	_edit.custom_minimum_size = Vector2(180, 0)
	_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edit.add_theme_font_override("font", UIKit.F_MONO)
	_edit.add_theme_font_size_override("font_size", 24)
	_edit.text_changed.connect(func(_t): _update())
	_edit.text_submitted.connect(func(_t): _apply())
	h.add_child(_edit)
	var plus := UIKit.button("+", false, 48)
	plus.pressed.connect(func(): _nudge(0.1))
	h.add_child(plus)
	h.add_child(UIKit.hspacer())
	for preset in [["PRICE_PRESET_MARKET", 1.0], ["−5%", 0.95], ["+5%", 1.05], ["+10%", 1.10]]:
		var b := UIKit.button(tr(preset[0]) if preset[0].begins_with("PRICE") else preset[0])
		var f: float = preset[1]
		b.pressed.connect(func(): _set_value(Catalog.market_price(sku) * f))
		h.add_child(b)
	_margin = UIKit.label("", 15, UIKit.DIM)
	v.add_child(_margin)
	var dh := HBoxContainer.new()
	_demand = UIKit.label("", 15, UIKit.DIM)
	_demand.custom_minimum_size.x = 260
	dh.add_child(_demand)
	_demand_bar = ProgressBar.new()
	_demand_bar.show_percentage = false
	_demand_bar.custom_minimum_size = Vector2(0, 8)
	_demand_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_demand_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_demand_bar.max_value = 1.0
	dh.add_child(_demand_bar)
	v.add_child(dh)
	v.add_child(UIKit.spacer(6))
	var bh := HBoxContainer.new()
	bh.add_child(UIKit.hspacer())
	var cancel := UIKit.button(tr("UI_CANCEL"))
	cancel.pressed.connect(func(): closed.emit())
	bh.add_child(cancel)
	var ok := UIKit.button(tr("PRICE_APPLY"), true, 160)
	ok.pressed.connect(_apply)
	bh.add_child(ok)
	v.add_child(bh)
	_update()
	_edit.grab_focus.call_deferred()
	_edit.select_all.call_deferred()


func _value() -> float:
	return maxf(0.01, _edit.text.replace(",", ".").replace("$", "").to_float())


func _set_value(x: float) -> void:
	_edit.text = "%.2f" % (snappedf(x, 0.01))
	_update()


func _nudge(d: float) -> void:
	_set_value(_value() + d)


func _update() -> void:
	var price := _value()
	var cost := Catalog.unit_cost(sku)
	var margin := (price - cost) / price * 100.0
	_margin.text = tr("PRICE_MARGIN") % [UIKit.money(price - cost), margin]
	_margin.add_theme_color_override("font_color", UIKit.GOOD if price > cost else UIKit.BAD)
	var ratio := price / Catalog.market_price(sku)
	var chance := 1.0 if ratio <= 1.0 else clampf(1.0 - (ratio - 1.0) * 2.4, 0.0, 1.0)
	_demand_bar.value = chance
	var key := "PRICE_DEMAND_HIGH"
	if chance < 0.35:
		key = "PRICE_DEMAND_LOW"
	elif chance < 0.8:
		key = "PRICE_DEMAND_MED"
	_demand.text = tr("PRICE_DEMAND") % tr(key)


func _apply() -> void:
	Game.set_price(sku, _value())
	closed.emit()
