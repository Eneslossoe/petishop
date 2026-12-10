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


func xf(x: float, z: float, rot := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(rot)), Vector3(x, 0, z))


func count_items() -> int:
	var n := 0
	for u in get_tree().get_nodes_in_group("displays"):
		for s in u.stocked_skus().values():
			n += s
	return n


func _ready() -> void:
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var player: Player = world.player
	# --- empty shop
	check(get_tree().get_nodes_in_group("displays").is_empty(), "sales floor starts empty")
	check(get_tree().get_nodes_in_group("furniture").is_empty(), "no furniture at start")
	check(is_equal_approx(Game.money, 3000.0), "starting capital 3000")
	var pc: Node = world.store.find_child("OfficePC", true, false)
	check(pc != null and pc.has_method("get_prompts"), "office computer in the storeroom")
	check(world.director.register() == null, "no register before a counter is bought")
	# the entrance is walkable (no wall across the doorway) and the storeroom door is solid
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for h in [0.15, 0.4, 1.0]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(8.0, h, 1.2), Vector3(8.0, h, -1.6), 1)
		var hit := space.intersect_ray(q)
		check(hit.is_empty(), "entrance clear at %.2f m (%s)" % [h, str(hit.get("collider", ""))])
	var sd: Node = world.find_child("StoreroomDoor", true, false)
	check(sd != null and world.find_child("LeafBody", true, false) != null, "storeroom door has a solid leaf")
	var qd := PhysicsRayQueryParameters3D.create(Vector3(14.0, 1.0, 11.0), Vector3(14.0, 1.0, 13.0), 1)
	check(not space.intersect_ray(qd).is_empty(), "closed storeroom door blocks the doorway")
	check(get_tree().get_nodes_in_group("recycle_bins").size() >= 1, "recycling bin in the storeroom")
	# --- buy furniture
	check(Game.buy_furniture("checkout_counter"), "bought checkout counter")
	check(not Game.buy_furniture("checkout_counter"), "second checkout refused (limit 1)")
	check(Game.buy_furniture("gondola_module") and Game.buy_furniture("gondola_module"), "bought 2 gondola modules")
	check(Game.buy_furniture("wall_shelf"), "bought wall shelving")
	check(is_equal_approx(Game.money, 3000.0 - 750.0 - 340.0 * 2 - 260.0), "furniture charged (%.2f)" % Game.money)
	# --- build mode
	var bm := player.build
	bm.enter("checkout_counter")
	check(bm.has_ghost(), "ghost created for the counter")
	check(not bm.try_place(xf(8.0, 1.0)), "doorway refused (%s)" % bm.reason())
	check(not bm.try_place(xf(-0.5, 5.0)), "outside the floor refused")
	check(bm.try_place(xf(11.75, 3.2)), "counter placed")
	check(world.director.register() != null, "register active after placing the counter")
	bm.enter("gondola_module")
	check(bm.try_place(xf(5.1, 5.025, 90)), "gondola 1 placed")
	check(bm.has_ghost(), "next gondola ghost follows automatically")
	check(not bm.try_place(xf(5.1, 5.6, 90)), "overlapping gondola refused")
	check(not bm.try_place(xf(10.0, 3.2, 90)), "blocking the checkout queue refused (%s)" % bm.reason())
	check(bm.try_place(xf(5.1, 6.275, 90)), "gondola 2 placed next to it")
	bm.enter("wall_shelf")
	check(bm.try_place(xf(15.746, 6.4, -90)), "wall shelf placed against the wall")
	bm.exit()
	check(get_tree().get_nodes_in_group("furniture").size() == 4, "4 pieces placed")
	var displays := get_tree().get_nodes_in_group("displays")
	check(displays.size() == 3, "3 merchandise displays (%d)" % displays.size())
	# the snapping keeps a nearly-aligned neighbour flush
	var d := Catalog.furniture_def("gondola_module")
	var snap: Vector3 = bm._snap(d, xf(5.1, 7.62, 90))
	check(absf(snap.z - (-0.095)) < 0.02, "snaps flush to the neighbour (%.3f)" % snap.z)
	while world.nav.is_baking():
		await get_tree().process_frame
	# --- ordering + delivery
	var money0 := Game.money
	check(Game.place_order([{"sku": "eo_beef_can", "boxes": 1}, {"sku": "sw_tuna_can", "boxes": 1}]), "order placed")
	check(Game.money < money0, "order charged (%.2f -> %.2f)" % [money0, Game.money])
	Game.minutes += 60
	Game._check_orders()
	await frames(5)
	var boxes := get_tree().get_nodes_in_group("boxes")
	check(boxes.size() == 2, "delivery spawned 2 cartons")
	# --- restock from the cartons
	for sku in ["eo_beef_can", "sw_tuna_can"]:
		var box: ShippingBox = null
		for b in boxes:
			if b.sku == sku:
				box = b
		player.pick_up(box)
		if sku == "eo_beef_can":
			check(player.arms.available() and player.arms.get_child_count() == 0 and box.find_child("ArmL", true, false) != null,
				"first-person hands grip the carried carton")
		box.set_open(true, false)
		var target = null
		var level := -1
		for u in displays:
			for i in u.levels.size():
				if u.levels[i].sku == "" and u.can_accept(i, sku):
					target = u
					level = i
					break
			if target:
				break
		check(target != null, "found an empty level for %s" % sku)
		var placed := 0
		for k in 12:
			if target.do_action(player, "primary", level):
				placed += 1
		check(placed == 12 and target.level_info(level).count == 12, "placed %d × %s" % [placed, sku])
		if sku == "eo_beef_can":
			target.do_action(player, "alt", level)
			check(target.level_info(level).count == 11, "take-back returns an item to the carton")
		player.drop()
	check(player.held == null, "carton dropped")
	check(player.arms.get_child_count() == 2, "hands released with the carton")
	# --- customer purchase
	Game.minutes = 9 * 60
	Game.set_store_open(true)
	check(Game.store_open, "store opened")
	var director = world.director
	check(director.has_avatars(), "customer characters found (%d)" % Avatar.list("humans").size())
	var c: Customer = Customer.new()
	c.setup(Avatar.list("humans")[0], [{"sku": "eo_beef_can", "qty": 2}, {"sku": "sw_tuna_can", "qty": 1}], director.register(), director)
	c.position = director.point("EntranceOutside") + Vector3(0, 0.05, -0.5)
	add_child(c)
	check(c.avatar.anim != null and c.avatar.resolve("walk") != "", "customer model has its animations")
	check(c.avatar.anim.get_animation(c.avatar.resolve("walk")).loop_mode == Animation.LOOP_LINEAR, "walk cycle loops")
	Engine.time_scale = 6.0
	var t := 0
	var walked := false
	while t < 6000 and c.state != Customer.State.AT_COUNTER:
		await get_tree().physics_frame
		t += 1
		if c.avatar.anim.current_animation.begins_with("walk") and c.velocity.length() > 0.5:
			walked = true
	Engine.time_scale = 1.0
	check(c.state == Customer.State.AT_COUNTER, "customer shopped and reached the counter (state %d, %d frames)" % [c.state, t])
	check(walked, "customer plays the walk cycle while moving")
	check(c.basket.size() > 0, "basket %s" % str(c.basket))
	var reg = director.register()
	await get_tree().create_timer(2.0).timeout
	# scan the way a player does: stand behind the counter, look at it, hold the button
	player.global_position = reg.global_transform * Vector3(12.75, 0.05, 2.9)
	player.velocity = Vector3.ZERO
	await frames(5)
	var n_items: int = reg._items.size()
	var aim: Vector3 = reg.global_transform * Vector3(11.75, 1.03, 3.25) - player.camera.global_position
	player.set_view(atan2(-aim.x, -aim.z), atan2(aim.y, Vector2(aim.x, aim.z).length()))
	await frames(5)
	var hit: Array = player._scan()
	check(hit[0] == reg, "looking at the counter top targets the checkout (%s)" % str(hit))
	var guard := 0
	while not reg._items.is_empty() and guard < 100:
		player._fire("primary")
		await get_tree().create_timer(0.2).timeout
		guard += 1
	check(reg._items.is_empty() and n_items > 0, "scan button cleared the counter (%d items, %d presses)" % [n_items, guard])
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
	# --- save / load (full round trip into a fresh world)
	Game.minutes = 20 * 60 + 5
	c.queue_free()
	await frames(2)
	var items_before := count_items()
	check(SaveSystem.save_game(4), "saved to slot 5")
	var meta := SaveSystem.slot_meta(4)
	check(int(meta.get("day", 0)) == 1, "save meta readable")
	world.queue_free()
	await frames(3)
	check(SaveSystem.prepare_load(4), "save loads")
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	check(get_tree().get_nodes_in_group("furniture").size() == 4, "furniture restored (%d)" % get_tree().get_nodes_in_group("furniture").size())
	check(count_items() == items_before, "shelf stock restored (%d / %d)" % [count_items(), items_before])
	check(world.director.register() != null, "register restored")
	# --- end of day
	var summary := Game.end_day()
	check(summary.has("profit"), "end-of-day summary (profit %.2f)" % summary.profit)
	Game.start_next_day()
	check(Game.day == 2 and Game.tasks.size() > 0, "next day starts with new tasks")
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)
