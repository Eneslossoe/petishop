extends Node
## Headless integration test of the core loop (no rendering needed):
##   godot --headless res://tools/godot/test_gameplay.tscn
## stocking from a carton, ordering + delivery, a customer purchase (logic only,
## invisible avatar), card / cash payment, save + load.

var world: Node
var fails := 0


func check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _ready() -> void:
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var displays := get_tree().get_nodes_in_group("displays")
	var stocked := 0
	for u in displays:
		for s in u.stocked_skus().values():
			stocked += s
	check(displays.size() >= 30, "displays registered (%d)" % displays.size())
	check(stocked > 300, "starter stock on shelves (%d items)" % stocked)
	var boxes := get_tree().get_nodes_in_group("boxes")
	check(boxes.size() == 6, "starter cartons in storeroom (%d)" % boxes.size())
	# --- restock from a carton
	var player: Player = world.player
	var box: ShippingBox = null
	for b in boxes:
		if b.sku == "eo_beef_can":
			box = b
	player.pick_up(box)
	check(player.held == box, "player picks up carton")
	box.set_open(true, false)
	var target = null
	var level := -1
	for u in displays:
		for i in u.levels.size():
			if u.levels[i].sku == "eo_beef_can" and u.can_accept(i, "eo_beef_can"):
				target = u
				level = i
				break
		if target:
			break
	check(target != null, "found a shelf level for the carton's product")
	var before: int = target.level_info(level).count
	var placed := 0
	for k in 10:
		if target.do_action(player, "primary", level):
			placed += 1
	check(placed > 0 and target.level_info(level).count == before + placed, "placed %d cans on the shelf" % placed)
	check(box.count == 24 - placed, "carton count decreased (%d)" % box.count)
	target.do_action(player, "alt", level)
	check(box.count == 24 - placed + 1, "take-back returns an item to the carton")
	var prompts: Array = target.get_prompts(player, level)
	check(prompts.size() >= 2, "shelf prompts while holding an open carton (%d)" % prompts.size())
	player.drop()
	check(player.held == null, "carton dropped")
	# --- ordering + delivery
	var money0 := Game.money
	check(Game.place_order([{"sku": "sw_indoor_2kg", "boxes": 2}]), "order placed")
	check(Game.money < money0, "order charged (%.2f -> %.2f)" % [money0, Game.money])
	var n_boxes := get_tree().get_nodes_in_group("boxes").size()
	Game.minutes += 60
	Game._check_orders()
	await frames(5)
	check(get_tree().get_nodes_in_group("boxes").size() == n_boxes + 2, "delivery spawned 2 cartons")
	# --- customer purchase
	Game.minutes = 9 * 60
	Game.set_store_open(true)
	check(Game.store_open, "store opened")
	var director = world.director
	var c: Customer = Customer.new()
	c.setup("", [{"sku": "eo_beef_can", "qty": 2}, {"sku": "sw_tuna_can", "qty": 1}], world.register, director)
	c.position = director.point("EntranceOutside") + Vector3(0, 0.05, -0.5)
	add_child(c)
	Engine.time_scale = 6.0
	var t := 0
	while t < 6000 and c.state != Customer.State.AT_COUNTER:
		await get_tree().physics_frame
		t += 1
	Engine.time_scale = 1.0
	check(c.state == Customer.State.AT_COUNTER, "customer shopped and reached the counter (state %d, %d frames)" % [c.state, t])
	check(c.basket.size() > 0, "basket %s" % str(c.basket))
	var reg = world.register
	await get_tree().create_timer(2.0).timeout
	for it in reg._items.duplicate():
		reg._scan(it)
	await frames(2)
	var rev0: float = Game.stats.revenue
	var ok := false
	if reg.phase == reg.Phase.AWAIT_CARD:
		check(not reg.submit_card(reg.total + 1.0), "wrong card amount rejected")
		ok = reg.submit_card(reg.total)
	elif reg.phase == reg.Phase.AWAIT_CASH:
		check(not reg.submit_change(reg.change_due() + 0.05), "wrong change rejected")
		ok = reg.submit_change(reg.change_due())
	check(ok, "payment accepted")
	check(Game.stats.served == 1 and Game.stats.revenue > rev0, "sale recorded (revenue %.2f)" % Game.stats.revenue)
	check(c.state == Customer.State.LEAVING, "customer leaves")
	# --- save / load
	check(SaveSystem.save_game(4), "saved to slot 5")
	var meta := SaveSystem.slot_meta(4)
	check(int(meta.get("day", 0)) == 1, "save meta readable")
	check(SaveSystem.prepare_load(4), "save loads")
	check(SaveSystem.pending.world.size() >= 30, "world state saved (%d units)" % SaveSystem.pending.world.size())
	# --- end of day
	Game.minutes = 20 * 60 + 5
	c.queue_free()
	await frames(2)
	var summary := Game.end_day()
	check(summary.has("profit"), "end-of-day summary (profit %.2f)" % summary.profit)
	Game.start_next_day()
	check(Game.day == 2 and Game.tasks.size() > 0, "next day starts with new tasks")
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)
