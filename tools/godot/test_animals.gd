extends Node
## Headless integration test of live animals:
##   godot --headless --path . res://tools/godot/test_animals.tscn
## habitats bought and placed, animals bought at the PC and living in them,
## food / water / cleaning, a customer buying an animal at the till, save + load.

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


func habitat(id: String) -> Habitat:
	for h in get_tree().get_nodes_in_group("habitats"):
		if h.habitat_id == id:
			return h
	return null


func _ready() -> void:
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var player: Player = world.player
	Game.money = 20000.0
	check(Catalog.animal_species().size() >= 15, "animal species loaded (%d)" % Catalog.animal_species().size())
	check(Catalog.is_animal("an_budgie") and Catalog.get_mesh("an_budgie") != null, "animals sell in a pet carrier")
	check(not Catalog.order.has("an_budgie"), "animals are not supplier products")
	check(Game.buy_animal("budgie") == "ANIMAL_NEEDS_HABITAT", "no habitat -> refused")
	# --- habitats
	var bm := player.build
	for e in [["checkout_counter", 11.75, 3.2, 0], ["bird_cage", 2.0, 1.2, 0], ["aquarium", 4.0, 1.2, 0],
			["pet_pen", 2.2, 8.0, 90], ["terrarium", 15.5, 9.5, -90]]:
		check(Game.buy_furniture(e[0]), "bought %s" % e[0])
		bm.enter(e[0])
		check(bm.try_place(xf(e[1], e[2], e[3])), "placed %s (%s)" % [e[0], bm.reason()])
	bm.exit()
	await frames(5)
	check(get_tree().get_nodes_in_group("habitats").size() == 4, "4 habitats in the shop")
	var cage := habitat("bird_cage")
	var tank := habitat("aquarium")
	check(cage != null and tank != null, "bird cage and aquarium have habitat logic")
	# --- buying animals
	var m0 := Game.money
	check(Game.buy_animal("budgie") == "" and Game.buy_animal("budgie") == "", "bought 2 budgies")
	check(Game.buy_animal("budgie_green") == "", "green budgie shares the cage (community species)")
	check(cage.count_of("budgie") == 2 and cage.animals.size() == 3, "budgies live in the bird cage")
	check(is_equal_approx(Game.money, m0 - 9.0 * 2 - 8.0), "animals charged (%.2f)" % (m0 - Game.money))
	check(Game.buy_animal("budgie") == "", "4th bird fits (capacity 4)")
	check(Game.buy_animal("budgie") == "ANIMAL_HABITAT_FULL", "5th bird refused: cage full")
	check(Game.buy_animal("african_grey") == "ANIMAL_NEEDS_HABITAT", "parrot needs a parrot cage")
	for i in 3:
		Game.buy_animal("neon_tetra")
	check(Game.buy_animal("goldfish") == "", "goldfish joins the tetras")
	check(tank.animals.size() == 4, "4 fish in the aquarium")
	check(Game.buy_animal("kitten_ginger") == "", "kitten in the pen")
	check(Game.buy_animal("puppy_shiba") == "ANIMAL_HABITAT_OTHER", "puppy does not share the kittens' pen")
	check(Game.buy_animal("ball_python") == "", "python in the terrarium")
	var a: Animal = cage.animals[0]
	check(a._model != null and a._anim != null, "budgie model + animation player")
	check(a._anim != null and a._anim.is_playing(), "budgie animates (%s)" % (a._anim.current_animation if a._anim else "-"))
	var green: Animal = cage.animals[2]
	check(green._model.find_children("*", "MeshInstance3D", true, false)[0].get_surface_override_material(0) is ShaderMaterial,
		"green budgie recoloured from the blue model")
	# --- they live: move around inside their volume
	var p0 := {}
	for h in get_tree().get_nodes_in_group("habitats"):
		for an in h.animals:
			p0[an] = an.position
	Engine.time_scale = 4.0
	await frames(1200)
	Engine.time_scale = 1.0
	var moved := 0
	var inside := true
	for h in get_tree().get_nodes_in_group("habitats"):
		var vol: AABB = h.volume().grow(0.06)
		for an in h.animals:
			if an.position.distance_to(p0[an]) > 0.01:
				moved += 1
			if not vol.has_point(an.position):
				inside = false
				print("   outside: ", an.species.id, " ", an.position, " ", vol)
	check(moved >= 6, "animals move (%d of %d)" % [moved, p0.size()])
	check(inside, "animals stay inside their habitats")
	# --- care
	for i in 400:
		cage._on_minute(0)
	check(cage.food < 0.6 and cage.water < 0.5, "food and water run down (%.2f / %.2f)" % [cage.food, cage.water])
	for i in 600:
		cage._on_minute(0)
	check(cage.food == 0.0 and cage.animals[0].health < 1.0, "unfed animals lose health (%.2f)" % cage.animals[0].health)
	var prompts: Array = cage.get_prompts(player, 0)
	var acts := prompts.map(func(p): return p.get("action", ""))
	check(acts.has("primary") and acts.has("alt") and acts.has("secondary") and acts.has("interact"), "cage prompts %s" % str(acts))
	var m1 := Game.money
	check(cage.do_action(player, "primary", 0) and cage.food == 1.0, "food refilled")
	check(Game.money < m1, "bought feed charged")
	check(cage.do_action(player, "alt", 0) and cage.water == 1.0, "water refilled")
	check(cage.do_action(player, "secondary", 0) and cage.clean == 1.0, "cage cleaned")
	check(not tank.has_water(), "aquarium has no water bowl")
	var food_node := cage.get_parent().find_child("bird_cage_food", true, false)
	check(food_node != null and food_node.visible, "seed cup shows food")
	for i in 60:
		cage._on_minute(0)
	for an in cage.animals:
		an.health = 1.0
	# --- a customer buys a budgie
	Game.minutes = 9 * 60
	Game.set_store_open(true)
	var director = world.director
	var c: Customer = Customer.new()
	c.setup(Avatar.list("humans")[0], [{"sku": "an_budgie", "qty": 1}], director.register(), director)
	c.position = director.point("EntranceOutside") + Vector3(0, 0.05, -0.5)
	add_child(c)
	var birds0 := cage.count_of("budgie")
	Engine.time_scale = 6.0
	var t := 0
	while t < 6000 and c.state != Customer.State.AT_COUNTER:
		await get_tree().physics_frame
		t += 1
	Engine.time_scale = 1.0
	check(c.state == Customer.State.AT_COUNTER, "customer took a budgie to the till (%d frames)" % t)
	check(c.basket.get("an_budgie", 0) == 1 and cage.count_of("budgie") == birds0 - 1, "budgie left the cage")
	var reg = director.register()
	await get_tree().create_timer(1.5).timeout
	for it in reg._items.duplicate():
		reg._scan(it)
	await frames(2)
	var ok := false
	if reg.phase == reg.Phase.AWAIT_CARD:
		ok = reg.submit_card(reg.total)
	elif reg.phase == reg.Phase.AWAIT_CASH:
		ok = reg.submit_change(reg.change_due())
	check(ok and Game.stats.revenue >= 24.99, "budgie paid (revenue %.2f)" % Game.stats.revenue)
	c.queue_free()
	await frames(2)
	# --- save / load
	var count_before := 0
	for h in get_tree().get_nodes_in_group("habitats"):
		count_before += h.animals.size()
	var food_before := cage.food
	check(SaveSystem.save_game(4), "saved")
	world.queue_free()
	await frames(3)
	check(SaveSystem.prepare_load(4), "save loads")
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var count_after := 0
	for h in get_tree().get_nodes_in_group("habitats"):
		count_after += h.animals.size()
	check(count_after == count_before, "animals restored (%d / %d)" % [count_after, count_before])
	check(absf(habitat("bird_cage").food - food_before) < 0.01, "bowl levels restored")
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)
