extends Node3D
## Checkout: customer queue, scanning items on the counter, card / cash payment and
## the POS monitor (live screen + entry point to the store computer).

signal pos_changed

enum Phase { IDLE, UNLOADING, SCANNING, AWAIT_CARD, AWAIT_CASH, DONE }

const INTERACT_LAYER := 1 << 2
const COUNTER_Y := 1.0
const ITEM_X := 11.62
const ITEM_Z0 := 2.35
const ITEM_Z1 := 3.6
const SCAN_POINT := Vector3(11.92, 1.06, 3.05)
const BAG_POINT := Vector3(11.85, 1.0, 1.98)
const MONITOR := Vector3(11.86, 1.0, 3.55)
const QUEUE_HEAD := Vector3(10.9, 0.0, 3.3)
const QUEUE_STEP := Vector3(0.0, 0.0, 0.85)
const MAX_QUEUE := 6
const BEHIND := Rect2(12.05, 1.55, 1.7, 3.3)   # x, z, w, d: cashier side of the counter

var queue: Array = []
var current: Customer = null
var phase := Phase.IDLE
var lines: Dictionary = {}        # sku -> qty for the current sale
var scanned: Dictionary = {}
var total := 0.0
var cash_given := 0.0
var _items: Array[Node3D] = []
var _screen_vp: SubViewport
var _screen_ui: Control
var _iid := 0                     # counter item ids (co-op mirrors follow them)
var _net_serving := false         # co-op mirror: the host is serving someone
var _net_queue := 0
var _zone: StaticBody3D            # the counter top while there are items to scan
var _last_scan := 0
var _slots: Array[Vector3] = []   # walkable checkout-line spots (global)
var _slots_at := -100000


func _ready() -> void:
	add_to_group("register")
	_make_monitor_body()
	_make_counter_zone()
	_make_screen.call_deferred()


# ------------------------------------------------------------------------- queue
func join_queue(c: Customer) -> void:
	if not queue.has(c):
		queue.append(c)


func leave_queue(c: Customer) -> void:
	queue.erase(c)
	if current == c:
		_clear_service()


func is_head(c: Customer) -> bool:
	return not queue.is_empty() and queue[0] == c and current == null


func queue_slot(c: Customer) -> Vector3:
	var i := maxi(0, queue.find(c))
	var slots := _queue_slots()
	if i < slots.size():
		return slots[i]
	# the line got shorter (furniture moved): wait beside the last spot
	return slots[-1] + global_transform.basis * Vector3(-0.75, 0.0, 0.0) * float(i - slots.size() + 1)


## Shoppers only join while the line fits on the floor; the rest browse and wait.
func has_queue_room() -> bool:
	return queue.size() < _queue_slots().size()


## The line runs from the counter along QUEUE_STEP and stops at the first spot that
## is not walkable floor (a wall, a shelf), so nobody queues inside the scenery.
func _queue_slots() -> Array[Vector3]:
	var now := Time.get_ticks_msec()
	if not _slots.is_empty() and now - _slots_at < 1500:
		return _slots
	_slots_at = now
	_slots.clear()
	var map := get_world_3d().navigation_map
	var nav_ready := NavigationServer3D.map_get_iteration_id(map) > 0
	for i in MAX_QUEUE:
		var g := global_transform * (QUEUE_HEAD + QUEUE_STEP * i)
		if nav_ready:
			var s := NavigationServer3D.map_get_closest_point(map, g)
			if Vector2(s.x - g.x, s.z - g.z).length() > 0.25:
				if i == 0:
					_slots.append(g)
				break
			g = Vector3(s.x, g.y, s.z)
		_slots.append(g)
	return _slots


func counter_facing_point() -> Vector3:
	return global_transform * Vector3(12.4, 1.0, 3.0)


# ------------------------------------------------------------------------- service
func begin_service(c: Customer) -> void:
	current = c
	lines = c.basket.duplicate()
	scanned.clear()
	total = 0.0
	cash_given = 0.0
	phase = Phase.UNLOADING
	c.avatar.play("give")
	# items appear on the counter one by one, as if unloaded from a basket
	var all: Array[String] = []
	for sku in lines:
		for k in int(lines[sku]):
			all.append(sku)
	var n := all.size()
	for i in n:
		var t := float(i) / maxf(1.0, n - 1)
		var z := lerpf(ITEM_Z0, ITEM_Z1, t) if n > 1 else (ITEM_Z0 + ITEM_Z1) * 0.5
		var x := ITEM_X + (0.12 if i % 2 == 1 and n > 8 else 0.0)
		_spawn_item(all[i], Vector3(x, COUNTER_Y, z), i * 0.18)
	get_tree().create_timer(n * 0.18 + 0.2).timeout.connect(func(): if phase == Phase.UNLOADING: phase = Phase.SCANNING)
	_update_zone()
	pos_changed.emit()


func _spawn_item(sku: String, at: Vector3, delay: float) -> void:
	var root := Node3D.new()
	add_child(root)
	var mi := MeshInstance3D.new()
	mi.mesh = Catalog.get_mesh(sku)
	mi.material_override = Catalog.get_material(sku)
	root.add_child(mi)
	var aabb := mi.mesh.get_aabb()
	var basis := Basis(Vector3.UP, deg_to_rad(randf_range(70, 110)))
	if Catalog.can_lie_flat(sku) or Catalog.is_peg(sku):
		basis = Basis(Vector3.UP, deg_to_rad(randf_range(80, 100))) * Basis(Vector3.RIGHT, -PI * 0.5)
	mi.transform = Transform3D(basis, Vector3.ZERO)
	var lo := Vector3.ONE * 1e9
	for k in 8:
		lo = lo.min(basis * aabb.get_endpoint(k))
	mi.position.y = -lo.y
	root.position = at
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	var ext := Vector3.ZERO
	var hi := -Vector3.ONE * 1e9
	for k in 8:
		hi = hi.max(basis * aabb.get_endpoint(k))
	ext = hi - lo
	bs.size = ext.max(Vector3.ONE * 0.06)
	cs.shape = bs
	cs.position.y = ext.y * 0.5
	body.add_child(cs)
	root.add_child(body)
	body.set_meta("target", self)
	body.set_meta("part", root)
	root.set_meta("sku", sku)
	_iid += 1
	root.set_meta("iid", _iid)
	_items.append(root)
	root.scale = Vector3.ONE * 0.001
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(root, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): Sfx.play_at("place_" + _kind(sku), global_transform * at, -4.0))


static func _kind(sku: String) -> String:
	var t := Catalog.mesh_type(sku)
	if t.begins_with("bag") or t.begins_with("pouch"):
		return "bag"
	if t.begins_with("can") or t == "bowl":
		return "can"
	return "box"


func _scan(item: Node3D) -> void:
	if phase != Phase.SCANNING or not _items.has(item):
		return
	var sku: String = item.get_meta("sku")
	_items.erase(item)
	scanned[sku] = scanned.get(sku, 0) + 1
	total = snappedf(total + Game.price_of(sku), 0.01)
	Sfx.play_at("scanner_beep", global_transform * SCAN_POINT)
	var body := item.find_children("*", "StaticBody3D", true, false)
	for b in body:
		b.queue_free()
	var tw := create_tween()
	tw.tween_property(item, "position", SCAN_POINT + Vector3(0, 0.03, 0), 0.12)
	tw.tween_property(item, "position", BAG_POINT + Vector3(randf_range(-0.05, 0.05), 0, randf_range(-0.08, 0.08)), 0.22)
	tw.tween_property(item, "scale", Vector3.ONE * 0.001, 0.15).set_delay(0.1)
	tw.tween_callback(item.queue_free)
	if _items.is_empty():
		_ask_payment()
	_update_zone()
	pos_changed.emit()


func _ask_payment() -> void:
	if current == null:
		return
	current.state = Customer.State.PAYING
	if current.pay_with_card:
		phase = Phase.AWAIT_CARD
		current.say(tr("BUBBLE_CARD"), 2.5)
		Sfx.play_at("keypad", global_transform * Vector3(11.55, 1.05, 2.95), -6.0)
	else:
		phase = Phase.AWAIT_CASH
		cash_given = _cash_tendered(total)
		current.say(tr("BUBBLE_CASH") % ("$%.2f" % cash_given), 3.0)
		Sfx.play_at("bills", global_transform * Vector3(11.7, 1.05, 3.3), -4.0)
	current.avatar.play("give")
	pos_changed.emit()


static func _cash_tendered(amount: float) -> float:
	if randf() < 0.15:
		return amount
	for bill in [5.0, 10.0, 20.0, 50.0, 100.0, 200.0]:
		if bill >= amount and randf() < 0.75:
			return bill
	return ceilf(amount / 50.0) * 50.0


func submit_card(amount: float) -> bool:
	if phase != Phase.AWAIT_CARD:
		return false
	if absf(amount - total) > 0.004:
		Sfx.play_ui("notify_warn")
		return false
	if Net.is_client():
		Net.send_register(self, "card", amount)
		return true
	Sfx.play_at("terminal_ok", global_transform * Vector3(11.55, 1.05, 2.95))
	_complete()
	return true


func submit_change(change: float) -> bool:
	if phase != Phase.AWAIT_CASH:
		return false
	if absf(change - (cash_given - total)) > 0.004:
		Sfx.play_ui("notify_warn")
		return false
	if Net.is_client():
		Net.send_register(self, "cash", change)
		return true
	Sfx.play_at("drawer_open", global_transform * MONITOR)
	Sfx.play_at("coins", global_transform * MONITOR, -3.0)
	_complete()
	return true


func change_due() -> float:
	return snappedf(cash_given - total, 0.01)


func _complete() -> void:
	var c := current
	Game.record_sale(scanned.duplicate(), total)
	phase = Phase.DONE
	queue.erase(c)
	_clear_service()
	if is_instance_valid(c):
		c.finish_purchase()
	pos_changed.emit()


func abort_service(c: Customer) -> void:
	if current == c:
		for it in _items:
			it.queue_free()
		_items.clear()
		_clear_service()
	queue.erase(c)
	_update_zone()


func _clear_service() -> void:
	current = null
	phase = Phase.IDLE
	lines.clear()
	scanned.clear()
	total = 0.0
	cash_given = 0.0
	_update_zone()
	pos_changed.emit()


func is_serving() -> bool:
	return current != null or _net_serving


func queue_size() -> int:
	return _net_queue if Net.is_client() else queue.size()


# ------------------------------------------------------------------------- co-op mirror
func net_state() -> Dictionary:
	var items := []
	for it in _items:
		if is_instance_valid(it):
			items.append([int(it.get_meta("iid")), String(it.get_meta("sku")), it.position])
	return {"phase": phase, "total": total, "cash": cash_given, "scanned": scanned, "lines": lines,
		"serving": current != null, "queue": queue.size(), "items": items}


func net_apply(s: Dictionary) -> void:
	phase = int(s.phase) as Phase
	total = float(s.total)
	cash_given = float(s.cash)
	lines = s.lines
	_net_serving = bool(s.serving)
	_net_queue = int(s.queue)
	var want := {}
	for e: Array in s.items:
		want[int(e[0])] = e
	var had := {}
	for it in _items.duplicate():
		var iid := int(it.get_meta("iid"))
		if want.has(iid):
			had[iid] = true
		elif scanned != s.scanned:
			_scan_mirror(it)
		else:
			_items.erase(it)
			it.queue_free()
	scanned = s.scanned
	for iid in want:
		if not had.has(iid):
			var e: Array = want[iid]
			_spawn_item(String(e[1]), e[2], 0.0)
			_items[-1].set_meta("iid", iid)
	_update_zone()
	pos_changed.emit()


## A friend's copy of a scanned item: the same beep and slide into the bag.
func _scan_mirror(item: Node3D) -> void:
	_items.erase(item)
	Sfx.play_at("scanner_beep", global_transform * SCAN_POINT)
	for b in item.find_children("*", "StaticBody3D", true, false):
		b.queue_free()
	var tw := create_tween()
	tw.tween_property(item, "position", SCAN_POINT + Vector3(0, 0.03, 0), 0.12)
	tw.tween_property(item, "position", BAG_POINT, 0.22)
	tw.tween_property(item, "scale", Vector3.ONE * 0.001, 0.15).set_delay(0.1)
	tw.tween_callback(item.queue_free)


func player_behind_counter(player: Node3D) -> bool:
	var p := global_transform.affine_inverse() * player.global_position
	return BEHIND.has_point(Vector2(p.x, p.z))


# ------------------------------------------------------------------------- interaction
func _make_monitor_body() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.12, 0.42, 0.5)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	body.position = MONITOR + Vector3(0.05, 0.28, 0)
	body.set_meta("target", self)
	body.set_meta("part", "monitor")


## The whole counter top answers while items wait to be scanned: looking anywhere at
## it picks the item nearest the crosshair, so small cans need no precise aim.
func _make_counter_zone() -> void:
	_zone = StaticBody3D.new()
	_zone.name = "CounterZone"
	_zone.collision_layer = INTERACT_LAYER
	_zone.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.8, 0.26, ITEM_Z1 - ITEM_Z0 + 0.5)
	cs.shape = bs
	cs.disabled = true
	_zone.add_child(cs)
	add_child(_zone)
	_zone.position = Vector3(ITEM_X + 0.05, COUNTER_Y + 0.13, (ITEM_Z0 + ITEM_Z1) * 0.5 - 0.05)
	_zone.set_meta("target", self)
	_zone.set_meta("part", "counter")


func _update_zone() -> void:
	if _zone == null:
		return
	var on := not _items.is_empty() and phase in [Phase.UNLOADING, Phase.SCANNING]
	for cs in _zone.get_children():
		(cs as CollisionShape3D).set_deferred("disabled", not on)


## The counter item closest to where the player looks.
func _aimed_item(player: Node) -> Node3D:
	var cam: Camera3D = player.get("camera")
	if cam == null:
		return _items[0] if not _items.is_empty() else null
	var from := cam.global_position
	var dir: Vector3 = player.look_dir()
	var best: Node3D = null
	var best_d := INF
	for it in _items:
		if not is_instance_valid(it):
			continue
		var p := it.global_position + Vector3.UP * 0.06
		var t := maxf(0.0, (p - from).dot(dir))
		var d := (from + dir * t).distance_to(p)
		if d < best_d:
			best_d = d
			best = it
	return best


func display_name() -> String:
	return tr("POS_NAME")


func get_prompts(player: Node, part: Variant) -> Array:
	if part is Node3D or (part is String and part == "counter"):   # an item on the counter / the counter top
		if phase == Phase.UNLOADING:
			return [{"action": "", "text": tr("PROMPT_WAIT_UNLOAD"), "enabled": false}]
		if not player_behind_counter(player):
			return [{"action": "", "text": tr("PROMPT_GO_BEHIND_COUNTER"), "enabled": false}]
		var item: Node3D = part if (part is Node3D and _items.has(part)) else _aimed_item(player)
		if item == null:
			return []
		var sku: String = item.get_meta("sku", "")
		var scan := tr("PROMPT_SCAN_ITEM") % ("$%.2f" % Game.price_of(sku))
		return [{"action": "", "text": "%s  ·  %d" % [Catalog.display_name(sku), _items.size()], "enabled": false, "info": true},
			{"action": "primary", "text": scan, "repeat": true},
			{"action": "interact", "text": scan, "repeat": true}]
	# monitor
	match phase:
		Phase.AWAIT_CARD:
			return [{"action": "interact", "text": tr("PROMPT_CARD_PAYMENT") % ("$%.2f" % total)}]
		Phase.AWAIT_CASH:
			return [{"action": "interact", "text": tr("PROMPT_GIVE_CHANGE") % ("$%.2f" % change_due())}]
	return [{"action": "interact", "text": tr("PROMPT_USE_COMPUTER")}]


func do_action(player: Node, action: String, part: Variant) -> bool:
	if part is Node3D or (part is String and part == "counter"):
		if action in ["primary", "interact"] and player_behind_counter(player):
			# held button: one beep at a time, like a real scanner
			if Time.get_ticks_msec() - _last_scan < 160:
				return true
			var item: Node3D = part if (part is Node3D and _items.has(part)) else _aimed_item(player)
			if item:
				_last_scan = Time.get_ticks_msec()
				_scan(item)
			return true
		return false
	if action != "interact":
		return false
	match phase:
		Phase.AWAIT_CARD:
			player.open_panel("card", self)
		Phase.AWAIT_CASH:
			player.open_panel("cash", self)
		_:
			player.open_panel("computer", null)
	return true


# ------------------------------------------------------------------------- POS screen
func _make_screen() -> void:
	var screen := get_parent().get_parent().find_child("PosScreen", true, false) as MeshInstance3D
	if screen == null:
		return
	_screen_vp = SubViewport.new()
	_screen_vp.size = Vector2i(640, 400)
	_screen_vp.transparent_bg = false
	_screen_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_screen_vp)
	_screen_ui = preload("res://scripts/ui/pos_screen.gd").new()
	_screen_ui.register = self
	_screen_vp.add_child(_screen_ui)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission_texture = _screen_vp.get_texture()
	m.emission_energy_multiplier = 1.15
	m.roughness = 0.12
	m.metallic_specular = 0.6
	screen.material_override = m
