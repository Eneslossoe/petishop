extends Node
## Session state: money, clock and day cycle, store open/closed, prices, orders,
## daily tasks and statistics. World objects (shelves, boxes...) persist themselves
## through the "persist" group (see SaveSystem).

signal money_changed(value: float, delta: float)
signal time_changed(minutes: float)
signal day_started(day: int)
signal store_open_changed(open: bool)
signal closing_time
signal day_summary(summary: Dictionary)
signal tasks_changed
signal notify(text: String, kind: String)
signal price_changed(sku: String, price: float)
signal order_placed(order: Dictionary)
signal delivery_arrived(order: Dictionary)
signal reputation_changed(value: float)
signal furniture_changed

const START_MONEY := 3000.0
const DAY_START := 7 * 60 + 30     # 07:30 - prepare the store
const OPEN_TIME := 8 * 60          # doors may open
const CLOSE_TIME := 20 * 60        # no new customers after this
const MINUTES_PER_SECOND := 1.0    # 12 h opening day = 12 real minutes
const RENT := 140.0
const UTILITIES_PER_HOUR := 4.5

var money := START_MONEY
var day := 1
var minutes := float(DAY_START)
var store_open := false
var clock_running := false          # the game world starts it
var reputation := 50.0              # 0..100, drives customer flow
var prices: Dictionary = {}         # sku -> shelf price set by the player
var pending_orders: Array = []      # [{id, lines: [{sku, boxes}], arrive: abs minutes, total}]
var stats := {}                     # today
var history: Array = []             # past day summaries
var tasks: Array = []               # [{id, key, goal, progress, reward, done}]
var tutorial_done := false
var furniture_owned: Dictionary = {}   # furniture id -> pieces bought but not placed
var day_over := false               # the day summary is up, waiting for the next day
var _reserved: Dictionary = {}      # co-op friend: pieces taken out for a build-mode ghost
var _uid_seq := 0
var _order_seq := 0
var _closing_announced := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	reset()


func reset() -> void:
	money = START_MONEY
	day = 1
	minutes = DAY_START
	store_open = false
	reputation = 50.0
	prices.clear()
	pending_orders.clear()
	history.clear()
	tutorial_done = false
	furniture_owned.clear()
	_reserved.clear()
	day_over = false
	_uid_seq = 0
	_order_seq = 0
	_new_day_stats()
	_make_tasks()


func _process(delta: float) -> void:
	if not clock_running:
		return
	var before := minutes
	minutes += delta * MINUTES_PER_SECOND
	if Net.is_client():
		# a friend's clock only runs between the host's updates
		minutes = minf(minutes, 24 * 60 - 1)
		if int(before) != int(minutes):
			time_changed.emit(minutes)
		return
	if int(before) != int(minutes):
		time_changed.emit(minutes)
		_check_orders()
	if store_open and minutes >= CLOSE_TIME and not _closing_announced:
		_closing_announced = true
		closing_time.emit()
		notify.emit(tr("NOTIFY_CLOSING_TIME"), "info")
	if minutes >= 24 * 60 - 1:
		minutes = 24 * 60 - 1   # the day ends when the player ends it


# ------------------------------------------------------------------------- clock
func clock_text(m := -1.0) -> String:
	var t := minutes if m < 0 else m
	return "%02d:%02d" % [int(t / 60) % 24, int(t) % 60]


func absolute_minutes() -> float:
	return (day - 1) * 1440.0 + minutes


func is_after_closing() -> bool:
	return minutes >= CLOSE_TIME


## 0 at day, 1 at night: the store scene blends the sky and street lights with it.
func night_factor() -> float:
	return clampf((minutes - 17.5 * 60) / 180.0, 0.0, 1.0)


func set_store_open(open: bool) -> void:
	if open == store_open:
		return
	if Net.forward("set_store_open", [open]):
		return
	if open and minutes < OPEN_TIME:
		notify.emit(tr("NOTIFY_TOO_EARLY") % clock_text(OPEN_TIME), "warn")
		return
	if open and minutes >= CLOSE_TIME:
		notify.emit(tr("NOTIFY_TOO_LATE"), "warn")
		return
	store_open = open
	store_open_changed.emit(open)
	if open:
		report("open_store")


func end_day() -> Dictionary:
	var hours := maxf(0.0, (minutes - DAY_START) / 60.0)
	var bills := RENT + hours * UTILITIES_PER_HOUR
	add_money(-bills, "bills")
	stats["bills"] = bills
	var summary := stats.duplicate(true)
	summary["day"] = day
	summary["money"] = money
	summary["reputation"] = reputation
	summary["profit"] = stats.revenue - stats.cogs - stats.bills
	history.append(summary)
	day_over = true
	day_summary.emit(summary)
	return summary


func start_next_day() -> void:
	day_over = false
	day += 1
	minutes = DAY_START
	store_open = false
	_closing_announced = false
	_new_day_stats()
	_make_tasks()
	store_open_changed.emit(false)
	day_started.emit(day)
	time_changed.emit(minutes)


func _new_day_stats() -> void:
	stats = {"revenue": 0.0, "cogs": 0.0, "orders": 0.0, "bills": 0.0, "customers": 0, "served": 0,
		"items_sold": 0, "lost_sales": 0, "walkouts": 0, "best_seller": {}}


# ------------------------------------------------------------------------- money & prices
func add_money(amount: float, reason := "") -> void:
	money = snappedf(money + amount, 0.01)
	money_changed.emit(money, amount)


func can_afford(amount: float) -> bool:
	return money + 0.001 >= amount


func price_of(sku: String) -> float:
	return float(prices.get(sku, Catalog.market_price(sku)))


func set_price(sku: String, value: float) -> void:
	value = clampf(snappedf(value, 0.01), 0.01, 9999.0)
	if Net.forward("set_price", [sku, value]):
		prices[sku] = value          # shown at once; the host confirms
		price_changed.emit(sku, value)
		return
	prices[sku] = value
	price_changed.emit(sku, value)
	report("set_price")


## Purchase likelihood for one unit at the current shelf price (customer price sensitivity).
func buy_chance(sku: String) -> float:
	var ratio := price_of(sku) / maxf(Catalog.market_price(sku), 0.01)
	if ratio <= 1.0:
		return 1.0
	return clampf(1.0 - (ratio - 1.0) * 2.4, 0.0, 1.0)


func record_sale(lines: Dictionary, total: float) -> void:
	stats.revenue += total
	stats.served += 1
	for sku in lines:
		var n: int = lines[sku]
		stats.items_sold += n
		stats.cogs += Catalog.unit_cost(sku) * n
		stats.best_seller[sku] = stats.best_seller.get(sku, 0) + n
	add_money(total, "sale")
	change_reputation(0.6)
	report("serve")
	report("revenue", total)


func change_reputation(d: float) -> void:
	reputation = clampf(reputation + d, 0.0, 100.0)
	reputation_changed.emit(reputation)


# ------------------------------------------------------------------------- ordering
func place_order(lines: Array) -> bool:
	var total := 0.0
	for l: Dictionary in lines:
		total += Catalog.box_cost(l.sku) * int(l.boxes)
	total = snappedf(total + delivery_fee(lines), 0.01)
	if lines.is_empty() or not can_afford(total):
		notify.emit(tr("NOTIFY_CANNOT_AFFORD"), "warn")
		return false
	if Net.forward("place_order", [lines]):
		return true
	_order_seq += 1
	var o := {"id": _order_seq, "lines": lines.duplicate(true), "total": total,
		"arrive": absolute_minutes() + randf_range(20.0, 40.0)}
	pending_orders.append(o)
	add_money(-total, "order")
	stats.orders += total
	order_placed.emit(o)
	notify.emit(tr("NOTIFY_ORDER_PLACED") % [o.id, clock_text(fmod(o.arrive, 1440.0))], "info")
	report("order")
	return true


# ------------------------------------------------------------------------- live animals
## Buys an animal from the breeder; it moves straight into the first habitat of its
## kind with room. Returns "" on success, else the translation key of the reason.
func buy_animal(species_id: String) -> String:
	var sp := Catalog.animal(species_id)
	if sp.is_empty():
		return "ANIMAL_NEEDS_HABITAT"
	var cost := float(sp.get("cost", 0.0))
	if not can_afford(cost):
		return "NOTIFY_CANNOT_AFFORD"
	if Net.forward("buy_animal", [species_id]):
		return ""
	var target: Node = null
	var reason := "ANIMAL_NEEDS_HABITAT"
	for h in get_tree().get_nodes_in_group("habitats"):
		if not h.levels.has(species_id):
			continue
		var r: String = h.refusal(species_id)
		if r == "":
			target = h
			break
		reason = r
	if target == null:
		return reason
	add_money(-cost, "animals")
	stats.orders += cost
	target.add_animal(species_id)
	notify.emit(tr("NOTIFY_ANIMAL_ARRIVED") % [Catalog.display_name("an_" + species_id),
		Catalog.furniture_name(target.habitat_id)], "good")
	report("animal_buy")
	return ""


## How many of a species live in the shop.
func animals_owned(species_id: String) -> int:
	var n := 0
	for h in get_tree().get_nodes_in_group("habitats"):
		n += h.count_of(species_id)
	return n


# ------------------------------------------------------------------------- furniture
func furniture_placed(id: String) -> int:
	var n := 0
	for f in get_tree().get_nodes_in_group("furniture"):
		if f.furniture_id == id:
			n += 1
	return n


func furniture_total(id: String) -> int:
	return furniture_placed(id) + int(furniture_owned.get(id, 0))


func can_buy_furniture(id: String) -> bool:
	var d := Catalog.furniture_def(id)
	if d.is_empty():
		return false
	var limit := int(d.get("limit", 0))
	return limit <= 0 or furniture_total(id) < limit


func buy_furniture(id: String) -> bool:
	var d := Catalog.furniture_def(id)
	if not can_buy_furniture(id):
		notify.emit(tr("NOTIFY_FURNITURE_LIMIT"), "warn")
		return false
	var price := float(d.get("price", 0))
	if not can_afford(price):
		notify.emit(tr("NOTIFY_CANNOT_AFFORD"), "warn")
		return false
	if Net.forward("buy_furniture", [id]):
		return true
	add_money(-price, "furniture")
	stats.furniture = float(stats.get("furniture", 0.0)) + price
	furniture_owned[id] = int(furniture_owned.get(id, 0)) + 1
	furniture_changed.emit()
	notify.emit(tr("NOTIFY_FURNITURE_BOUGHT") % [Catalog.furniture_name(id), Settings.key_label("build")], "good")
	report("buy_furniture")
	report("buy_" + id)
	return true


## Takes one piece out of the unplaced inventory (build mode is about to place it).
func take_furniture(id: String) -> bool:
	if int(furniture_owned.get(id, 0)) <= 0:
		return false
	furniture_owned[id] = int(furniture_owned[id]) - 1
	if furniture_owned[id] <= 0:
		furniture_owned.erase(id)
	if Net.is_client():
		_reserved[id] = int(_reserved.get(id, 0)) + 1
	furniture_changed.emit()
	return true


func return_furniture(id: String) -> void:
	furniture_owned[id] = int(furniture_owned.get(id, 0)) + 1
	if Net.is_client() and int(_reserved.get(id, 0)) > 0:
		_reserved[id] = int(_reserved[id]) - 1
	furniture_changed.emit()


## Co-op friend: a reserved piece was sent to the host to place.
func release_reserved(id: String) -> void:
	if int(_reserved.get(id, 0)) > 0:
		_reserved[id] = int(_reserved[id]) - 1


func next_uid() -> String:
	_uid_seq += 1
	return "f%d" % _uid_seq


func delivery_fee(lines: Array) -> float:
	var boxes := 0
	for l: Dictionary in lines:
		boxes += int(l.boxes)
	return 0.0 if boxes == 0 else 6.0 + 0.5 * boxes


func _check_orders() -> void:
	var now := absolute_minutes()
	for o in pending_orders.duplicate():
		if now >= float(o.arrive):
			pending_orders.erase(o)
			delivery_arrived.emit(o)
			notify.emit(tr("NOTIFY_DELIVERY") % o.id, "good")


# ------------------------------------------------------------------------- tasks
func _make_tasks() -> void:
	tasks.clear()
	var serve_goal := 6 + day * 2
	var revenue_goal := 150.0 + day * 75.0
	if day == 1:
		# empty store: buy and set up the basics with the starting capital
		_task("buy_checkout_counter", "TASK_BUY_CHECKOUT", 1)
		_task("place_furniture", "TASK_PLACE_FURNITURE", 3)
		_task("order", "TASK_ORDER_STOCK", 1)
		_task("stock", "TASK_STOCK_ITEMS", 24)
		_task("open_store", "TASK_OPEN_STORE", 1)
		_task("serve", "TASK_SERVE_CUSTOMERS", 4)
	else:
		_task("open_store", "TASK_OPEN_STORE", 1)
		_task("stock", "TASK_STOCK_ITEMS", 30 + day * 6)
		_task("serve", "TASK_SERVE_CUSTOMERS", serve_goal)
		_task("revenue", "TASK_REVENUE", revenue_goal)
		if day % 2 == 0:
			_task("place_furniture", "TASK_EXPAND_STORE", 1)
	tasks_changed.emit()


func _task(id: String, key: String, goal: float) -> void:
	tasks.append({"id": id, "key": key, "goal": goal, "progress": 0.0, "done": false})


func report(event: String, amount := 1.0) -> void:
	if Net.is_client():
		return      # tasks are counted on the host
	var changed := false
	for t: Dictionary in tasks:
		if t.id == event and not t.done:
			t.progress = minf(t.goal, t.progress + amount)
			if t.progress >= t.goal - 0.001:
				t.done = true
				notify.emit(tr("NOTIFY_TASK_DONE") % task_text(t), "good")
			changed = true
	if changed:
		tasks_changed.emit()


func task_text(t: Dictionary) -> String:
	var s := tr(t.key)
	if "%" in s:
		return s % (("$%.0f" % t.goal) if t.id == "revenue" else str(int(t.goal)))
	return s


func task_progress_text(t: Dictionary) -> String:
	if t.goal <= 1.0:
		return ""
	if t.id == "revenue":
		return "$%.0f / $%.0f" % [t.progress, t.goal]
	return "%d / %d" % [int(t.progress), int(t.goal)]


# ------------------------------------------------------------------------- persistence
func to_dict() -> Dictionary:
	return {"money": money, "day": day, "minutes": minutes, "store_open": store_open, "reputation": reputation,
		"prices": prices, "pending_orders": pending_orders, "stats": stats, "history": history, "tasks": tasks,
		"order_seq": _order_seq, "tutorial_done": tutorial_done, "furniture_owned": furniture_owned, "uid_seq": _uid_seq}


## Co-op friend: the host's game state (all but the clock). Emits only what changed.
func net_apply(d: Dictionary) -> void:
	var old_money := money
	var old_open := store_open
	var old_day := day
	var old_rep := reputation
	var old_prices := prices.duplicate()
	var old_tasks := var_to_str(tasks)
	var old_furn := var_to_str(furniture_owned)
	money = float(d.get("money", money))
	day = int(d.get("day", day))
	store_open = bool(d.get("store_open", store_open))
	reputation = float(d.get("reputation", reputation))
	prices = d.get("prices", prices)
	pending_orders = d.get("pending_orders", pending_orders)
	stats = d.get("stats", stats)
	if d.has("history"):
		history = d["history"]
	tasks = d.get("tasks", tasks)
	_order_seq = int(d.get("order_seq", _order_seq))
	tutorial_done = bool(d.get("tutorial_done", tutorial_done))
	_uid_seq = int(d.get("uid_seq", _uid_seq))
	furniture_owned = (d.get("furniture_owned", furniture_owned) as Dictionary).duplicate()
	for id in _reserved:
		var n := int(furniture_owned.get(id, 0)) - int(_reserved[id])
		if n > 0:
			furniture_owned[id] = n
		else:
			furniture_owned.erase(id)
	day_over = bool(d.get("day_over", day_over))
	if day != old_day:
		_closing_announced = false
		day_started.emit(day)
	if not is_equal_approx(money, old_money):
		money_changed.emit(money, money - old_money)
	if store_open != old_open:
		store_open_changed.emit(store_open)
	if not is_equal_approx(reputation, old_rep):
		reputation_changed.emit(reputation)
	for sku in prices:
		if not old_prices.has(sku) or not is_equal_approx(float(old_prices[sku]), float(prices[sku])):
			price_changed.emit(sku, float(prices[sku]))
	if var_to_str(tasks) != old_tasks:
		tasks_changed.emit()
	if var_to_str(furniture_owned) != old_furn:
		furniture_changed.emit()


## Co-op friend: the host's clock.
func net_minutes(m: float) -> void:
	var before := minutes
	minutes = m
	if int(before) != int(minutes):
		time_changed.emit(minutes)


func from_dict(d: Dictionary) -> void:
	money = float(d.get("money", START_MONEY))
	day = int(d.get("day", 1))
	minutes = float(d.get("minutes", DAY_START))
	store_open = bool(d.get("store_open", false))
	reputation = float(d.get("reputation", 50.0))
	prices = d.get("prices", {})
	pending_orders = d.get("pending_orders", [])
	stats = d.get("stats", stats)
	history = d.get("history", [])
	tasks = d.get("tasks", tasks)
	_order_seq = int(d.get("order_seq", 0))
	tutorial_done = bool(d.get("tutorial_done", false))
	furniture_owned = d.get("furniture_owned", {})
	_uid_seq = int(d.get("uid_seq", 0))
	_closing_announced = minutes >= CLOSE_TIME
	money_changed.emit(money, 0.0)
	time_changed.emit(minutes)
	store_open_changed.emit(store_open)
	tasks_changed.emit()
