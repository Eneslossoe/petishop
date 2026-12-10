extends Node3D
## Spawns shoppers while the store is open. Traffic follows the time of day
## (late-morning and after-work peaks) and the store's reputation.

const MAX_CUSTOMERS := 10
const BASE_PER_HOUR := 9.0

var store: Node3D
var _avatars := PackedStringArray()
var _acc := 0.0
var _warned_no_register := false


func _ready() -> void:
	_avatars = Avatar.list("humans")


func has_avatars() -> bool:
	return not _avatars.is_empty()


## The checkout is bought furniture: no counter, no shoppers.
func register() -> Node:
	return get_tree().get_first_node_in_group("register")


## Decor (plants, cat tree...) makes the store more inviting: up to +25 % traffic.
func appeal_factor() -> float:
	var a := 0.0
	for f in get_tree().get_nodes_in_group("furniture"):
		a += float(f.def.get("appeal", 0.0))
	return 1.0 + minf(a * 0.04, 0.25)


func point(name: String) -> Vector3:
	var m := store.find_child(name, true, false) as Node3D
	return m.global_position if m else Vector3.ZERO


func traffic_per_hour() -> float:
	var h := Game.minutes / 60.0
	# two soft peaks: 11:00-13:30 and 16:30-19:00
	var curve := 0.55 + 0.6 * exp(-pow((h - 12.2) / 1.3, 2)) + 0.75 * exp(-pow((h - 17.8) / 1.2, 2))
	var rep := 0.45 + Game.reputation / 90.0
	var growth := 1.0 + minf(Game.day - 1, 20) * 0.04
	return BASE_PER_HOUR * curve * rep * growth * appeal_factor()


func _process(delta: float) -> void:
	if not Game.store_open:
		_warned_no_register = false
	if not Game.store_open or Game.is_after_closing() or _avatars.is_empty() or not Game.clock_running:
		return
	if register() == null:
		# open, but nobody can pay: say so once per opening instead of staying silent
		if not _warned_no_register:
			_warned_no_register = true
			Game.notify.emit(tr("NOTIFY_NEED_CHECKOUT"), "warn")
		return
	_warned_no_register = false
	if get_tree().get_nodes_in_group("customers").size() >= MAX_CUSTOMERS:
		return
	_acc += delta * Game.MINUTES_PER_SECOND * traffic_per_hour() / 60.0
	if _acc >= 1.0 or randf() < _acc * delta * 0.5:
		_acc = maxf(0.0, _acc - 1.0)
		spawn()


func spawn() -> Customer:
	var c := Customer.new()
	c.setup(_avatars[randi() % _avatars.size()], make_plan(), register(), self)
	var p := point("CustomerSpawn") if randf() < 0.5 else point("CustomerExit")
	c.position = p + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.8, 0.8))
	get_tree().current_scene.add_child(c)
	Game.stats.customers += 1
	return c


## 1-4 products; most intents match what is on the shelves, some do not.
func make_plan() -> Array:
	var stocked := {}
	for u in get_tree().get_nodes_in_group("displays"):
		for sku in u.stocked_skus():
			stocked[sku] = true
	var n := 1 + int(randf() < 0.55) + int(randf() < 0.3) + int(randf() < 0.12)
	var plan: Array = []
	var used := {}
	for i in n:
		var pool: Array = stocked.keys() if (randf() < 0.82 and not stocked.is_empty()) else Catalog.order
		var sku := _weighted(pool, used)
		if sku == "":
			continue
		used[sku] = true
		plan.append({"sku": sku, "qty": _qty(sku)})
	return plan


func _weighted(pool: Array, used: Dictionary) -> String:
	var total := 0.0
	for s in pool:
		if not used.has(s):
			total += Catalog.demand_weight(s)
	if total <= 0.0:
		return ""
	var r := randf() * total
	for s in pool:
		if used.has(s):
			continue
		r -= Catalog.demand_weight(s)
		if r <= 0.0:
			return s
	return ""


func _qty(sku: String) -> int:
	match Catalog.mesh_type(sku):
		"can", "can_small":
			return [1, 2, 3, 4, 6][randi() % 5]
		"pouch_standup", "box_carton", "ball":
			return 1 + int(randf() < 0.35)
	return 1


## Nearest display level holding this SKU: [unit, level] or [].
func find_display(sku: String, from: Vector3) -> Array:
	var best: Array = []
	var best_d := INF
	for u in get_tree().get_nodes_in_group("displays"):
		for lvl in u.find_stock(sku):
			var d := from.distance_squared_to(u.pick_point(lvl))
			if d < best_d:
				best_d = d
				best = [u, lvl]
	return best
