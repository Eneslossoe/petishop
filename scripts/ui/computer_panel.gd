extends Control
## Store computer: supplier ordering, price list, stock overview and finances.

signal closed

var _cart: Dictionary = {}          # sku -> boxes
var _cart_box: VBoxContainer
var _cart_total: Label
var _cart_fee: Label
var _order_btn: Button
var _deliveries: VBoxContainer
var _filter := ""
var _catalog_box: VBoxContainer
var _tabs: TabContainer
var _price_edits: Dictionary = {}
var _money_l: Label
var _animal_box: VBoxContainer
var _animal_filter := ""


func setup(_hud: Node, _data: Variant) -> void:
	var m := UIKit.modal(1440, 820)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var head := HBoxContainer.new()
	head.add_child(UIKit.label("PETISHOP", 30, UIKit.ACCENT, UIKit.F_COND_B))
	head.add_child(UIKit.label(tr("PC_TITLE"), 20, UIKit.DIM, UIKit.F_SEMI))
	head.add_child(UIKit.hspacer())
	_money_l = UIKit.label(UIKit.money(Game.money), 22, UIKit.TEXT, UIKit.F_SEMI)
	head.add_child(_money_l)
	head.add_child(UIKit.label("  " + Game.clock_text(), 20, UIKit.DIM, UIKit.F_MONO))
	if Settings.touch_active():
		var cb := UIKit.button(tr("UI_CLOSE"))
		cb.custom_minimum_size = Vector2(120, 52)
		cb.pressed.connect(func(): closed.emit())
		head.add_child(cb)
	else:
		var esc := HBoxContainer.new()
		esc.add_child(UIKit.keycap("Esc"))
		head.add_child(esc)
	UIKit.top_of(v).add_child(head)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_build_order_tab()
	_build_furniture_tab()
	_build_animals_tab()
	_build_prices_tab()
	_build_stock_tab()
	_build_finance_tab()
	Game.money_changed.connect(_on_money)


func _on_money(v: float, _d: float) -> void:
	if is_instance_valid(_money_l):
		_money_l.text = UIKit.money(v)
	_fill_furniture()
	_fill_animals()
	if Net.is_client():
		_refresh_cart()      # a friend's order shows up once the host has it


func on_escape() -> void:
	closed.emit()


# ------------------------------------------------------------------------- order
func _build_order_tab() -> void:
	var root := HBoxContainer.new()
	root.name = tr("PC_TAB_ORDER")
	root.add_theme_constant_override("separation", 18)
	_tabs.add_child(root)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(left)
	var fh := _filter_row()
	var all := UIKit.button(tr("PC_ALL"))
	all.toggle_mode = true
	all.button_pressed = true
	var group := ButtonGroup.new()
	all.button_group = group
	all.pressed.connect(func(): _filter = ""; _fill_catalog())
	fh.add_child(all)
	for cat in Catalog.categories:
		var b := UIKit.button(Catalog.category_name(cat))
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(_set_filter.bind(cat))
		fh.add_child(b)
	left.add_child(fh)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	left.add_child(sc)
	_catalog_box = VBoxContainer.new()
	_catalog_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_box.add_theme_constant_override("separation", 4)
	sc.add_child(_catalog_box)
	_fill_catalog()
	# cart
	var right := UIKit.panel(16, Color(0.045, 0.048, 0.055, 1.0))
	right.custom_minimum_size.x = 360
	root.add_child(right)
	var rv := VBoxContainer.new()
	right.add_child(rv)
	rv.add_child(UIKit.caption(tr("PC_CART")))
	var csc := ScrollContainer.new()
	csc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	csc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_cart_box = VBoxContainer.new()
	_cart_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	csc.add_child(_cart_box)
	rv.add_child(csc)
	rv.add_child(UIKit.hsep())
	_cart_fee = UIKit.label("", 15, UIKit.DIM)
	rv.add_child(_cart_fee)
	_cart_total = UIKit.label("", 22, UIKit.TEXT, UIKit.F_SEMI)
	rv.add_child(_cart_total)
	_order_btn = UIKit.button(tr("PC_PLACE_ORDER"), true)
	_order_btn.custom_minimum_size.y = 50
	_order_btn.pressed.connect(_place_order)
	rv.add_child(_order_btn)
	rv.add_child(UIKit.spacer(6))
	rv.add_child(UIKit.caption(tr("PC_DELIVERIES")))
	_deliveries = VBoxContainer.new()
	rv.add_child(_deliveries)
	_refresh_cart()


func _set_filter(cat: String) -> void:
	_filter = cat
	_fill_catalog()


func _stock_counts() -> Dictionary:
	var shelf := {}
	var back := {}
	for u in get_tree().get_nodes_in_group("displays"):
		var d: Dictionary = u.stocked_skus()
		for s in d:
			shelf[s] = shelf.get(s, 0) + d[s]
	for b in get_tree().get_nodes_in_group("boxes"):
		if b.sku != "":
			back[b.sku] = back.get(b.sku, 0) + b.count
	return {"shelf": shelf, "back": back}


func _fill_catalog() -> void:
	for c in _catalog_box.get_children():
		c.queue_free()
	var counts := _stock_counts()
	var head := _row(["", tr("PC_COL_PRODUCT"), tr("PC_COL_BOX"), tr("PC_COL_COST"), tr("PC_COL_STOCK"), ""], true)
	_catalog_box.add_child(head)
	for sku in Catalog.order:
		var p := Catalog.get_product(sku)
		if _filter != "" and p.category != _filter:
			continue
		var row := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.025)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(8)
		row.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var thumb := TextureRect.new()
		thumb.texture = Catalog.thumbnail(sku)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.custom_minimum_size = Vector2(54, 54)
		h.add_child(thumb)
		var nv := VBoxContainer.new()
		nv.add_theme_constant_override("separation", 0)
		nv.custom_minimum_size.x = 330
		var nl := UIKit.label(Catalog.display_name(sku), 16, UIKit.TEXT, UIKit.F_SEMI)
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nv.add_child(nl)
		var sl := UIKit.label("%s · %s" % [Catalog.category_name(p.category), tr("PC_SELLS_FOR") % UIKit.money(Game.price_of(sku))], 14, UIKit.DIM)
		sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nv.add_child(sl)
		h.add_child(nv)
		h.add_child(_cell("×%d" % Catalog.per_box(sku), 90))
		h.add_child(_cell(UIKit.money(Catalog.box_cost(sku)), 120))
		h.add_child(_cell("%d / %d" % [counts.shelf.get(sku, 0), counts.back.get(sku, 0)], 110))
		var add := UIKit.button(tr("PC_ADD"))
		add.pressed.connect(_add_to_cart.bind(sku, 1))
		h.add_child(add)
		_catalog_box.add_child(row)


## Category buttons wrap onto a second line on narrow screens instead of
## widening the panel past the screen edge.
func _filter_row() -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 6)
	f.add_theme_constant_override("v_separation", 6)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return f


func _cell(text: String, w: int) -> Label:
	var l := UIKit.label(text, 16, UIKit.TEXT, UIKit.F_MONO)
	l.custom_minimum_size.x = w
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


func _row(cols: Array, header := false) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var widths := [62, 330, 90, 120, 110, 80]
	for i in cols.size():
		var l := UIKit.caption(cols[i]) if header else UIKit.label(cols[i], 15)
		l.custom_minimum_size.x = widths[i]
		h.add_child(l)
	return h


func _add_to_cart(sku: String, n: int) -> void:
	_cart[sku] = maxi(0, int(_cart.get(sku, 0)) + n)
	if _cart[sku] == 0:
		_cart.erase(sku)
	_refresh_cart()


func _lines() -> Array:
	var out := []
	for sku in _cart:
		out.append({"sku": sku, "boxes": _cart[sku]})
	return out


func _refresh_cart() -> void:
	for c in _cart_box.get_children():
		c.queue_free()
	var sub := 0.0
	for sku in _cart:
		var h := HBoxContainer.new()
		var l := UIKit.label(Catalog.display_name(sku), 15)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		h.add_child(l)
		var minus := UIKit.button("−")
		minus.pressed.connect(_add_to_cart.bind(sku, -1))
		h.add_child(minus)
		h.add_child(UIKit.label("%d" % _cart[sku], 16, UIKit.TEXT, UIKit.F_MONO))
		var plus := UIKit.button("+")
		plus.pressed.connect(_add_to_cart.bind(sku, 1))
		h.add_child(plus)
		var cost: float = Catalog.box_cost(sku) * int(_cart[sku])
		sub += cost
		var cl := UIKit.label(UIKit.money(cost), 15, UIKit.DIM, UIKit.F_MONO)
		cl.custom_minimum_size.x = 90
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(cl)
		_cart_box.add_child(h)
	if _cart.is_empty():
		_cart_box.add_child(UIKit.label(tr("PC_CART_EMPTY"), 15, UIKit.FAINT))
	var fee := Game.delivery_fee(_lines())
	_cart_fee.text = tr("PC_DELIVERY_FEE") % UIKit.money(fee)
	var total := sub + fee
	_cart_total.text = tr("PC_TOTAL") % UIKit.money(total)
	_cart_total.add_theme_color_override("font_color", UIKit.TEXT if Game.can_afford(total) else UIKit.BAD)
	_order_btn.disabled = _cart.is_empty() or not Game.can_afford(total)
	for c in _deliveries.get_children():
		c.queue_free()
	for o: Dictionary in Game.pending_orders:
		var boxes := 0
		for l: Dictionary in o.lines:
			boxes += int(l.boxes)
		_deliveries.add_child(UIKit.label(tr("PC_DELIVERY_LINE") % [o.id, boxes, Game.clock_text(fmod(o.arrive, 1440.0))], 15, UIKit.DIM))
	if Game.pending_orders.is_empty():
		_deliveries.add_child(UIKit.label(tr("PC_NO_DELIVERIES"), 15, UIKit.FAINT))


func _place_order() -> void:
	if Game.place_order(_lines()):
		_cart.clear()
		_refresh_cart()
		_fill_catalog()


# ------------------------------------------------------------------------- furniture
var _furn_box: VBoxContainer
var _furn_filter := ""


func _build_furniture_tab() -> void:
	var root := VBoxContainer.new()
	root.name = tr("PC_TAB_FURNITURE")
	_tabs.add_child(root)
	var fh := _filter_row()
	var group := ButtonGroup.new()
	var all := UIKit.button(tr("PC_ALL"))
	all.toggle_mode = true
	all.button_pressed = true
	all.button_group = group
	all.pressed.connect(func(): _furn_filter = ""; _fill_furniture())
	fh.add_child(all)
	for cat in Catalog.furniture_categories:
		var has_any := false
		for id in Catalog.furniture_order:
			if Catalog.furniture_def(id).get("category", "") == cat:
				has_any = true
		if not has_any:
			continue
		var b := UIKit.button(tr("FURN_CAT_" + String(cat).to_upper()))
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(func(): _furn_filter = cat; _fill_furniture())
		fh.add_child(b)
	root.add_child(fh)
	root.add_child(UIKit.para(tr("PC_FURNITURE_HINT") % Settings.key_label("build"), 15, UIKit.DIM))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(sc)
	_furn_box = VBoxContainer.new()
	_furn_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_furn_box.add_theme_constant_override("separation", 6)
	sc.add_child(_furn_box)
	_fill_furniture()
	Game.furniture_changed.connect(_fill_furniture)


func _fill_furniture() -> void:
	if not is_instance_valid(_furn_box):
		return
	for c in _furn_box.get_children():
		c.queue_free()
	for id in Catalog.furniture_order:
		var d := Catalog.furniture_def(id)
		if _furn_filter != "" and d.get("category", "") != _furn_filter:
			continue
		var row := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.025)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(10)
		row.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		row.add_child(h)
		var thumb_path := "res://assets/ui/furniture/%s.png" % id
		if ResourceLoader.exists(thumb_path):
			var t := TextureRect.new()
			t.texture = load(thumb_path)
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.custom_minimum_size = Vector2(96, 96)
			h.add_child(t)
		var nv := VBoxContainer.new()
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.add_theme_constant_override("separation", 2)
		nv.add_child(UIKit.label(Catalog.furniture_name(id), 18, UIKit.TEXT, UIKit.F_SEMI))
		var desc := UIKit.label(Catalog.furniture_desc(id), 15, UIKit.DIM)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nv.add_child(desc)
		var sz: Array = d.size
		nv.add_child(UIKit.label("%.2f × %.2f m  ·  %s" % [sz[0], sz[2], tr("FURN_CAT_" + String(d.category).to_upper())], 14, UIKit.FAINT, UIKit.F_MONO))
		h.add_child(nv)
		var owned := Game.furniture_total(id)
		var own_l := UIKit.label(tr("PC_OWNED") % owned if owned > 0 else "", 15, UIKit.DIM)
		own_l.custom_minimum_size.x = 120
		own_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(own_l)
		var price := _cell(UIKit.money(float(d.price)), 120)
		h.add_child(price)
		var buy := UIKit.button(tr("PC_BUY"), true)
		buy.custom_minimum_size = Vector2(120, 44)
		buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		buy.disabled = not Game.can_buy_furniture(id) or not Game.can_afford(float(d.price))
		if not Game.can_buy_furniture(id):
			buy.text = tr("PC_LIMIT_REACHED")
		buy.pressed.connect(_buy_furniture.bind(id))
		h.add_child(buy)
		_furn_box.add_child(row)


func _buy_furniture(id: String) -> void:
	if Game.buy_furniture(id):
		_fill_furniture()


# ------------------------------------------------------------------------- animals
func _build_animals_tab() -> void:
	var root := VBoxContainer.new()
	root.name = tr("PC_TAB_ANIMALS")
	_tabs.add_child(root)
	var fh := _filter_row()
	var group := ButtonGroup.new()
	var all := UIKit.button(tr("PC_ALL"))
	all.toggle_mode = true
	all.button_pressed = true
	all.button_group = group
	all.pressed.connect(func(): _animal_filter = ""; _fill_animals())
	fh.add_child(all)
	for g in Catalog.animal_groups:
		var b := UIKit.button(Catalog.animal_group_name(g))
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(func(): _animal_filter = g; _fill_animals())
		fh.add_child(b)
	root.add_child(fh)
	root.add_child(UIKit.para(tr("PC_ANIMALS_HINT"), 15, UIKit.DIM))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(sc)
	_animal_box = VBoxContainer.new()
	_animal_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_animal_box.add_theme_constant_override("separation", 6)
	sc.add_child(_animal_box)
	_fill_animals()


func _fill_animals() -> void:
	if not is_instance_valid(_animal_box):
		return
	for c in _animal_box.get_children():
		c.queue_free()
	for sp: Dictionary in Catalog.animal_species():
		if _animal_filter != "" and sp.get("group", "") != _animal_filter:
			continue
		var id: String = sp.id
		var row := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.025)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(10)
		row.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		row.add_child(h)
		var thumb := Catalog.thumbnail("an_" + id)
		if thumb:
			var t := TextureRect.new()
			t.texture = thumb
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.custom_minimum_size = Vector2(84, 84)
			h.add_child(t)
		var nv := VBoxContainer.new()
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.add_theme_constant_override("separation", 2)
		nv.add_child(UIKit.label(Catalog.display_name("an_" + id), 18, UIKit.TEXT, UIKit.F_SEMI))
		var foods := []
		for f in sp.get("food", []):
			foods.append(Catalog.display_name(f))
		var info := UIKit.para(tr("PC_ANIMAL_INFO") % [Catalog.furniture_name(sp.habitat), ", ".join(foods)], 14, UIKit.DIM)
		info.custom_minimum_size.x = 200
		nv.add_child(info)
		var prices := UIKit.para(tr("PC_ANIMAL_PRICES") % [UIKit.money(Game.price_of("an_" + id)), UIKit.money(float(sp.price))], 14, UIKit.FAINT, UIKit.F_MONO)
		prices.custom_minimum_size.x = 200
		nv.add_child(prices)
		h.add_child(nv)
		var owned := Game.animals_owned(id)
		var own_l := UIKit.label(tr("PC_IN_SHOP") % owned if owned > 0 else "", 15, UIKit.DIM)
		own_l.custom_minimum_size.x = 120
		own_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(own_l)
		h.add_child(_cell(UIKit.money(float(sp.cost)), 120))
		var buy := UIKit.button(tr("PC_BUY"), true)
		buy.custom_minimum_size = Vector2(150, 44)
		buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var why := _animal_block(id)
		buy.disabled = why != "" or not Game.can_afford(float(sp.cost))
		if why != "":
			buy.text = tr(why + "_SHORT")
		buy.pressed.connect(func():
			var r := Game.buy_animal(id)
			if r != "":
				Game.notify.emit(tr(r) % Catalog.furniture_name(sp.habitat) if r == "ANIMAL_NEEDS_HABITAT" else tr(r), "warn")
			_fill_animals())
		h.add_child(buy)
		_animal_box.add_child(row)


## "" when some habitat can take one more of this species, else the reason key.
func _animal_block(id: String) -> String:
	var reason := "ANIMAL_NEEDS_HABITAT"
	for hb in get_tree().get_nodes_in_group("habitats"):
		if not hb.levels.has(id):
			continue
		var r: String = hb.refusal(id)
		if r == "":
			return ""
		reason = r
	return reason


# ------------------------------------------------------------------------- prices
func _build_prices_tab() -> void:
	var sc := ScrollContainer.new()
	sc.name = tr("PC_TAB_PRICES")
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	sc.add_child(v)
	var hh := HBoxContainer.new()
	for c in [[tr("PC_COL_PRODUCT"), 520], [tr("PRICE_UNIT_COST"), 140], [tr("PRICE_MARKET"), 140], [tr("PRICE_CURRENT"), 170], [tr("PC_COL_MARGIN"), 140]]:
		var l := UIKit.caption(c[0])
		l.custom_minimum_size.x = c[1]
		hh.add_child(l)
	v.add_child(hh)
	for sku in Catalog.order:
		var h := HBoxContainer.new()
		var n := UIKit.label(Catalog.display_name(sku), 16)
		n.custom_minimum_size.x = 520
		h.add_child(n)
		h.add_child(_cell(UIKit.money(Catalog.unit_cost(sku)), 140))
		h.add_child(_cell(UIKit.money(Catalog.market_price(sku)), 140))
		var e := LineEdit.new()
		e.text = "%.2f" % Game.price_of(sku)
		e.custom_minimum_size.x = 150
		e.add_theme_font_override("font", UIKit.F_MONO)
		var margin := _cell("", 140)
		var upd := func():
			var p := maxf(0.01, e.text.to_float())
			margin.text = "%.0f%%" % ((p - Catalog.unit_cost(sku)) / p * 100.0)
			margin.add_theme_color_override("font_color", UIKit.GOOD if p > Catalog.unit_cost(sku) else UIKit.BAD)
		e.text_changed.connect(func(_t): upd.call())
		e.text_submitted.connect(func(t): Game.set_price(sku, t.to_float()))
		e.focus_exited.connect(func(): Game.set_price(sku, e.text.to_float()))
		upd.call()
		var spacer := Control.new()
		spacer.custom_minimum_size.x = 20
		h.add_child(e)
		h.add_child(spacer)
		h.add_child(margin)
		v.add_child(h)


# ------------------------------------------------------------------------- stock
func _build_stock_tab() -> void:
	var sc := ScrollContainer.new()
	sc.name = tr("PC_TAB_STOCK")
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var counts := _stock_counts()
	var hh := HBoxContainer.new()
	for c in [[tr("PC_COL_PRODUCT"), 560], [tr("PC_ON_SHELVES"), 180], [tr("PC_IN_STOREROOM"), 180], [tr("PC_SOLD_TODAY"), 180]]:
		var l := UIKit.caption(c[0])
		l.custom_minimum_size.x = c[1]
		hh.add_child(l)
	v.add_child(hh)
	for sku in Catalog.order:
		var h := HBoxContainer.new()
		var n := UIKit.label(Catalog.display_name(sku), 16)
		n.custom_minimum_size.x = 560
		h.add_child(n)
		var on_shelf: int = counts.shelf.get(sku, 0)
		var sh := _cell(str(on_shelf), 180)
		if on_shelf == 0:
			sh.add_theme_color_override("font_color", UIKit.BAD)
		h.add_child(sh)
		h.add_child(_cell(str(counts.back.get(sku, 0)), 180))
		h.add_child(_cell(str(Game.stats.best_seller.get(sku, 0)), 180))
		v.add_child(h)


# ------------------------------------------------------------------------- finance
func _build_finance_tab() -> void:
	var v := VBoxContainer.new()
	v.name = tr("PC_TAB_FINANCE")
	_tabs.add_child(v)
	var s := Game.stats
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 8)
	v.add_child(UIKit.caption(tr("PC_TODAY")))
	v.add_child(grid)
	for row in [[tr("SUM_REVENUE"), UIKit.money(s.revenue)], [tr("SUM_COGS"), UIKit.money(s.cogs)],
			[tr("SUM_ORDERS"), UIKit.money(s.orders)], [tr("SUM_CUSTOMERS"), str(s.served)],
			[tr("SUM_ITEMS"), str(s.items_sold)], [tr("SUM_LOST"), str(s.lost_sales)],
			[tr("SUM_REPUTATION"), "%.0f / 100" % Game.reputation]]:
		grid.add_child(UIKit.label(row[0], 17, UIKit.DIM))
		grid.add_child(UIKit.label(row[1], 18, UIKit.TEXT, UIKit.F_MONO))
	v.add_child(UIKit.spacer(10))
	v.add_child(UIKit.caption(tr("PC_HISTORY")))
	var hv := VBoxContainer.new()
	v.add_child(hv)
	var hist := Game.history.slice(maxi(0, Game.history.size() - 10))
	if hist.is_empty():
		hv.add_child(UIKit.label(tr("PC_NO_HISTORY"), 15, UIKit.FAINT))
	for d: Dictionary in hist:
		hv.add_child(UIKit.label(tr("PC_HISTORY_LINE") % [int(d.day), UIKit.money(d.revenue), UIKit.money(d.profit), int(d.served)], 16, UIKit.TEXT, UIKit.F_MONO))
