extends Node
## Crowd soak test: a fully stocked showcase store, ten shoppers at once and an
## automatic cashier. Fails if a shopper stays frozen while it should be walking,
## if standing shoppers pile onto one spot, or if the line leaves the walkable floor.

var fails := 0
var world: Node


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func _ready() -> void:
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	for i in 10:
		await get_tree().process_frame
	for e: Dictionary in Furniture.load_layout("res://data/showcase_layout.json"):
		world.spawn_furniture(e)
	await get_tree().process_frame
	Furniture.stock_from_planogram(get_tree(), 0.85, 0.95)
	world.rebake_navigation()
	var t0 := Time.get_ticks_msec()
	while world.nav.is_baking() and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	for i in 30:
		await get_tree().physics_frame
	var director = world.director
	var reg = director.register()
	check(reg != null, "checkout placed")
	# the line stays on walkable floor and never runs into a wall
	var slots: Array = reg._queue_slots()
	var map: RID = world.get_world_3d().navigation_map
	var on_floor := true
	for s: Vector3 in slots:
		var c := NavigationServer3D.map_get_closest_point(map, s)
		if Vector2(c.x - s.x, c.z - s.z).length() > 0.05:
			on_floor = false
	check(slots.size() >= 2 and on_floor, "checkout line: %d walkable spots" % slots.size())
	Game.minutes = 11 * 60
	Game.set_store_open(true)
	Game.clock_running = false      # spawn only our shoppers
	var crowd: Array[Customer] = []
	for i in 10:
		var c: Customer = director.spawn()
		if c:
			crowd.append(c)
	check(crowd.size() == 10, "10 shoppers spawned")
	Engine.time_scale = 3.0
	var frozen := {}            # customer -> seconds without moving while it should walk
	var worst := 0.0
	var worst_state := -1
	var last := {}
	var pile_frames := 0
	var served0: int = Game.stats.served
	var frame := 0
	var max_queue := 0
	var saw_wait := false
	while frame < 60 * 240:
		await get_tree().physics_frame
		frame += 1
		var dt := get_physics_process_delta_time()
		var alive: Array[Customer] = []
		for c in crowd:
			if is_instance_valid(c):
				alive.append(c)
		if alive.is_empty():
			break
		for c in alive:
			var walking: bool = c._moving
			var p := c.global_position
			var moved: float = p.distance_to(last.get(c, p))
			last[c] = p
			if walking and moved < 0.002:
				frozen[c] = frozen.get(c, 0.0) + dt
				if frozen[c] > worst:
					worst = frozen[c]
					worst_state = c.state
			else:
				frozen[c] = 0.0
		# two standing shoppers sharing one spot
		var piled := false
		for i in alive.size():
			for j in range(i + 1, alive.size()):
				var a := alive[i]
				var b := alive[j]
				if a._moving or b._moving:
					continue
				var d := Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()
				if d < 0.3:
					piled = true
		if piled:
			pile_frames += 1
		max_queue = maxi(max_queue, reg.queue.size())
		for c in alive:
			if c.state == Customer.State.WAITING:
				saw_wait = true
		# automatic cashier: slow at first so the line fills up and overflows
		if frame % (240 if frame < 60 * 60 else 20) == 0 and reg.current != null:
			for it in reg._items.duplicate():
				reg._scan(it)
			if reg.phase == reg.Phase.AWAIT_CARD:
				reg.submit_card(reg.total)
			elif reg.phase == reg.Phase.AWAIT_CASH:
				reg.submit_change(reg.change_due())
		if frame % 600 == 0:
			var states := []
			for c in alive:
				states.append(c.state)
			print("  t=%ds alive=%d queue=%d states=%s served=%d" % [frame / 60, alive.size(), reg.queue.size(), str(states), Game.stats.served - served0])
	Engine.time_scale = 1.0
	var left := 0
	for c in crowd:
		if is_instance_valid(c):
			left += 1
	check(left == 0, "every shopper finished and left (%d still inside)" % left)
	check(worst < 3.0, "no shopper frozen while walking (worst %.1f s in state %d)" % [worst, worst_state])
	check(pile_frames < 120, "standing shoppers keep their distance (%d frames piled)" % pile_frames)
	check(max_queue <= slots.size(), "line never longer than the floor allows (max %d)" % max_queue)
	print("  (overflow shoppers browsed while waiting: %s)" % saw_wait)
	check(Game.stats.served - served0 >= 7, "served %d shoppers" % (Game.stats.served - served0))
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)
