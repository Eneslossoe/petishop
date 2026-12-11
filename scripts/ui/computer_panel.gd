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
var _compact := false


func setup(_hud: Node, _data: Variant) -> void:
	_compact = UIKit.compact()
	var m := UIKit.modal(1440, 820)
	add_child(m[0])
	var v: VBoxContainer = m[1]
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(UIKit.brand(24 if _compact else 30))
	var title := UIKit.label(tr("PC_TITLE"), 17 if _compact else 20, UIKit.DIM, UIKit.F_SEMI)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	head.add_child(UIKit.hspacer())
	_money_l = UIKit.label(UIKit.money(Game.money), 22, UIKit.TEXT, UIKit.F_SEMI)
	_money_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_money_l)
	var clock := UIKit.label(Game.clock_text(), 20, UIKit.DIM, UIKit.F_MONO)
	clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(clock)
	if Settings.touch_active():
		var cb := UIKit.button(tr("UI_CLOSE"))
		cb.custom_minimum_size = Vector2(110, 46) if _compact else Vector2(120, 52)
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
	root.add_theme_constant_override("separation", 12 if _compact else 18)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6 if _compact else 10)
	root.add_child(left)
	var cats: Array = [["", tr("PC_ALL")]]
	for cat in Catalog.categories:
		cats.append([cat, Catalog.category_name(cat)])
	left.add_child(UIKit.chip_filter(cats, _set_filter))
	left.add_child(_catalog_row(null, true))
	var sc := UIKit.scroll()
	left.add_child(sc)
	_catalog_box = VBoxContainer.new()
	_catalog_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_catalog_box.add_theme_constant_override("separation", 4)
	sc.add_child(_catalog_box)
	_fill_catalog()
	# cart
	var right := UIKit.panel(12 if _compact else 16, Color(0.045, 0.048, 0.055, 1.0))
	right.custom_minimum_size.x = 300 if _compact else 380
	root.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	rv.add_child(UIKit.caption(tr("PC_CART")))
	var csc := UIKit.scroll()
	_cart_box = VBoxContainer.new()
	_cart_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cart_box.add_theme_constant_override("separation", 8)
	csc.add_child(_cart_box)
	rv.add_child(csc)
	rv.add_child(UIKit.hsep())
	_cart_fee = UIKit.label("", 15, UIKit.DIM)
	rv.add_child(_cart_fee)
	_cart_total = UIKit.label("", 22, UIKit.TEXT, UIKit.F_SEMI)
	rv.add_child(_cart_total)
	_order_btn = UIKit.button(tr("PC_PLACE_ORDER"), true)
	_order_btn.custom_minimum_size.y = 48
	_order_btn.pressed.connect(_place_order)
	rv.add_child(_order_btn)
	rv.add_child(UIKit.spacer(2 if _compact else 6))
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
	for sku in Catalog.order:
		var p := Catalog.get_product(sku)
		if _filter != "" and p.category != _filter:
			continue
		var row := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.025)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(6 if _compact else 8)
		row.add_theme_stylebox_override("panel", sb)
		row.add_child(_catalog_row(sku, false, counts))
		_catalog_box.add_child(row)


## Column widths of the supplier list: [thumb, name (min, it takes the rest), per
## box, box price, stock, add]. Only the name column stretches, so a row always
## fits the panel and never needs scrolling sideways.
func _catalog_widths() -> Array:
	return [44, 130, 62, 92, 86, 84] if _compact else [54, 260, 80, 120, 100, 96]


## One supplier row, or the column header for it (sku == null). The header lines
## up with the rows: same widths, plus the row's inner margin.
func _catalog_row(sku: Variant, header: bool, counts := {}) -> HBoxContainer:
	var w := _catalog_widths()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10 if _compact else 14)
	if header:
		var pad := 6 if _compact else 8
		var inner := MarginContainer.new()
		var cols := ["", tr("PC_COL_PRODUCT"), tr("PC_COL_BOX"), tr("PC_COL_COST"), tr("PC_COL_STOCK"), ""]
		for i in cols.size():
			var l := UIKit.caption(cols[i])
			l.custom_minimum_size.x = w[i]
			l.clip_text = true
			if i == 1:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(l)
		inner.add_theme_constant_override("margin_left", pad)
		inner.add_theme_constant_override("margin_right", pad)
		var hb := HBoxContainer.new()
		hb.add_child(inner)
		inner.add_child(h)
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return hb
	var id: String = sku
	var p := Catalog.get_product(id)
	var thumb := TextureRect.new()
	thumb.texture = Catalog.thumbnail(id)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.custom_minimum_size = Vector2(w[0], w[0])
	h.add_child(thumb)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 0)
	nv.custom_minimum_size.x = w[1]
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nl := UIKit.label(Catalog.display_name(id), 16, UIKit.TEXT, UIKit.F_SEMI)
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nv.add_child(nl)
	var sl := UIKit.label(tr("PC_SELLS_FOR") % UIKit.money(Game.price_of(id)) if _compact else
		"%s · %s" % [Catalog.category_name(p.category), tr("PC_SELLS_FOR") % UIKit.money(Game.price_of(id))], 14, UIKit.DIM)
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nv.add_child(sl)
	h.add_child(nv)
	h.add_child(_cell("×%d" % Catalog.per_box(id), w[2]))
	h.add_child(_cell(UIKit.money(Catalog.box_cost(id)), w[3]))
	h.add_child(_cell("%d / %d" % [counts.shelf.get(id, 0), counts.back.get(id, 0)], w[4]))
	var add := UIKit.button(tr("PC_ADD"))
	add.custom_minimum_size = Vector2(w[5], 44)
	add.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add.pressed.connect(_add_to_cart.bind(id, 1))
	h.add_child(add)
	return h


func _cell(text: String, w: int) -> Label:
	var l := UIKit.label(text, 16, UIKit.TEXT, UIKit.F_MONO)
	l.custom_minimum_size.x = w
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	return l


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
		# name on its own line (it used to be cut to a few letters), controls below
		var line := VBoxContainer.new()
		line.add_theme_constant_override("separation", 2)
		var l := UIKit.label(Catalog.display_name(sku), 15)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(l)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		var minus := UIKit.button("−")
		minus.custom_minimum_size = Vector2(48, 40)
		minus.pressed.connect(_add_to_cart.bind(sku, -1))
		h.add_child(minus)
		var n := UIKit.label("%d" % _cart[sku], 17, UIKit.TEXT, UIKit.F_MONO)
		n.custom_minimum_size.x = 34
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(n)
		var plus := UIKit.button("+")
		plus.custom_minimum_size = Vector2(48, 40)
		plus.pressed.connect(_add_to_cart.bind(sku, 1))
		h.add_child(plus)
		var cost: float = Catalog.box_cost(sku) * int(_cart[sku])
		sub += cost
		var cl := UIKit.label(UIKit.money(cost), 16, UIKit.DIM, UIKit.F_MONO)
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(cl)
		line.add_child(h)
		_cart_box.add_child(line)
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
	root.add_theme_constant_override("separation", 6 if _compact else 10)
	var cats: Array = [["", tr("PC_ALL")]]
	for cat in Catalog.furniture_categories:
		for id in Catalog.furniture_order:
			if Catalog.furniture_def(id).get("category", "") == cat:
				cats.append([cat, tr("FURN_CAT_" + String(cat).to_upper())])
				break
	root.add_child(UIKit.chip_filter(cats, func(c: String): _furn_filter = c; _fill_furniture()))
	root.add_child(UIKit.para(tr("PC_FURNITURE_HINT") % Settings.key_label("build"), 14 if _compact else 15, UIKit.DIM))
	var sc := UIKit.scroll()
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
		sb.set_content_margin_all(6 if _compact else 10)
		row.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10 if _compact else 16)
		row.add_child(h)
		var thumb_path := "res://assets/ui/furniture/%s.png" % id
		if ResourceLoader.exists(thumb_path):
			var t := TextureRect.new()
			t.texture = load(thumb_path)
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.custom_minimum_size = Vector2(64, 64) if _compact else Vector2(96, 96)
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
		own_l.custom_minimum_size.x = 84 if _compact else 120
		own_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(own_l)
		var price := _cell(UIKit.money(float(d.price)), 100 if _compact else 120)
		h.add_child(price)
		var buy := UIKit.button(tr("PC_BUY"), true)
		buy.custom_minimum_size = Vector2(110 if _compact else 120, 44)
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
	root.add_theme_constant_override("separation", 6 if _compact else 10)
	var groups: Array = [["", tr("PC_ALL")]]
	for g in Catalog.animal_groups:
		groups.append([g, Catalog.animal_group_name(g)])
	root.add_child(UIKit.chip_filter(groups, func(g: String): _animal_filter = g; _fill_animals()))
	root.add_child(UIKit.para(tr("PC_ANIMALS_HINT"), 14 if _compact else 15, UIKit.DIM))
	var sc := UIKit.scroll()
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
		sb.set_content_margin_all(6 if _compact else 10)
		row.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10 if _compact else 16)
		row.add_child(h)
		var thumb := Catalog.thumbnail("an_" + id)
		if thumb:
			var t := TextureRect.new()
			t.texture = thumb
			t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			t.custom_minimum_size = Vector2(60, 60) if _compact else Vector2(84, 84)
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
		own_l.custom_minimum_size.x = 84 if _compact else 120
		own_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(own_l)
		h.add_child(_cell(UIKit.money(float(sp.cost)), 100 if _compact else 120))
		var buy := UIKit.button(tr("PC_BUY"), true)
		buy.custom_minimum_size = Vector2(130 if _compact else 150, 44)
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
	var sc := UIKit.scroll()
	sc.name = tr("PC_TAB_PRICES")
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	sc.add_child(v)
	# [name (min, stretches), unit cost, market, your price, margin]
	var w := [190, 104, 104, 130, 74] if _compact else [360, 140, 140, 170, 120]
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 12)
	var heads := [tr("PC_COL_PRODUCT"), tr("PRICE_UNIT_COST"), tr("PRICE_MARKET"), tr("PRICE_CURRENT"), tr("PC_COL_MARGIN")]
	for i in heads.size():
		var l := UIKit.caption(heads[i])
		l.custom_minimum_size.x = w[i]
		l.clip_text = true
		if i == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hh.add_child(l)
	v.add_child(hh)
	for sku in Catalog.order:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var n := UIKit.label(Catalog.display_name(sku), 16)
		n.custom_minimum_size.x = w[0]
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(n)
		h.add_child(_cell(UIKit.money(Catalog.unit_cost(sku)), w[1]))
		h.add_child(_cell(UIKit.money(Catalog.market_price(sku)), w[2]))
		var e := LineEdit.new()
		e.text = "%.2f" % Game.price_of(sku)
		e.custom_minimum_size = Vector2(w[3], 44 if _compact else 0)
		e.add_theme_font_override("font", UIKit.F_MONO)
		e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		var margin := _cell("", w[4])
		var upd := func():
			var p := maxf(0.01, e.text.to_float())
			margin.text = "%.0f%%" % ((p - Catalog.unit_cost(sku)) / p * 100.0)
			margin.add_theme_color_override("font_color", UIKit.GOOD if p > Catalog.unit_cost(sku) else UIKit.BAD)
		e.text_changed.connect(func(_t): upd.call())
		e.text_submitted.connect(func(t): Game.set_price(sku, t.to_float()))
		e.focus_exited.connect(func(): Game.set_price(sku, e.text.to_float()))
		upd.call()
		h.add_child(e)
		h.add_child(margin)
		v.add_child(h)


# ------------------------------------------------------------------------- stock
func _build_stock_tab() -> void:
	var sc := UIKit.scroll()
	sc.name = tr("PC_TAB_STOCK")
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	sc.add_child(v)
	var counts := _stock_counts()
	var w := [200, 130, 130, 130] if _compact else [400, 180, 180, 180]
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 12)
	var heads := [tr("PC_COL_PRODUCT"), tr("PC_ON_SHELVES"), tr("PC_IN_STOREROOM"), tr("PC_SOLD_TODAY")]
	for i in heads.size():
		var l := UIKit.caption(heads[i])
		l.custom_minimum_size.x = w[i]
		l.clip_text = true
		if i == 0:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hh.add_child(l)
	v.add_child(hh)
	for sku in Catalog.order:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var n := UIKit.label(Catalog.display_name(sku), 16)
		n.custom_minimum_size.x = w[0]
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h.add_child(n)
		var on_shelf: int = counts.shelf.get(sku, 0)
		var sh := _cell(str(on_shelf), w[1])
		if on_shelf == 0:
			sh.add_theme_color_override("font_color", UIKit.BAD)
		h.add_child(sh)
		h.add_child(_cell(str(counts.back.get(sku, 0)), w[2]))
		h.add_child(_cell(str(Game.stats.best_seller.get(sku, 0)), w[3]))
		v.add_child(h)


# ------------------------------------------------------------------------- finance
func _build_finance_tab() -> void:
	var sc := UIKit.scroll()
	sc.name = tr("PC_TAB_FINANCE")
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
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
