extends Node
## Two-process LAN co-op test over 127.0.0.1 (run both at once):
##   godot --headless --path . res://tools/godot/test_coop.tscn -- host <dir>
##   godot --headless --path . res://tools/godot/test_coop.tscn -- client <dir>
## <dir> is an empty scratch folder the two use to say which step they reached.
## The friend buys and places furniture, carries and opens a carton, stocks a shelf,
## sets a price and takes a payment at the checkout; the host checks each action really
## ran in its world, and the day ends and starts again for both.

const SKU := "eo_beef_can"

var role := ""
var dir := ""
var fails := 0
var world: Node


func check(cond: bool, what: String) -> void:
	print("%s %s  %s" % [role.to_upper(), "PASS" if cond else "FAIL", what])
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func wait_until(cond: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await get_tree().physics_frame
	return bool(cond.call())


func mark(step: String, data := "") -> void:
	var f := FileAccess.open(dir + "/" + step, FileAccess.WRITE)
	f.store_string(data)
	f.close()


func marked(step: String) -> bool:
	return FileAccess.file_exists(dir + "/" + step)


func wait_mark(step: String, seconds := 60.0) -> bool:
	var ok := await wait_until(func(): return marked(step), seconds)
	if not ok:
		check(false, "the other side reached '%s'" % step)
	return ok


func xf(x: float, z: float, rot := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(rot)), Vector3(x, 0, z))


func finish() -> void:
	print("%s RESULT: %s (%d failures)" % [role.to_upper(), "OK" if fails == 0 else "FAILED", fails])
	Net.leave()
	await frames(5)
	get_tree().quit(fails)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else "host"
	dir = args[1] if args.size() > 1 else "user://coop_test"
	DirAccess.make_dir_recursive_absolute(dir)
	get_tree().create_timer(300.0).timeout.connect(func():
		check(false, "finished in time")
		finish())
	if role == "host":
		_host()
	else:
		_client()


# ------------------------------------------------------------------------- host
func _host() -> void:
	check(Net.host(), "server opened on port %d" % Net.PORT)
	check(Net.decode(Net.encode("192.168.1.37")) == "192.168.1.37", "join code round trip (%s)" % Net.encode("192.168.1.37"))
	check(Net.decode("oops") == "", "bad code refused")
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var player: Player = world.player
	check(Game.buy_furniture("checkout_counter") and Game.buy_furniture("gondola_module"), "host bought a counter and a gondola")
	var bm := player.build
	bm.enter("checkout_counter")
	check(bm.try_place(xf(11.75, 3.2)), "host placed the counter")
	bm.enter("gondola_module")
	check(bm.try_place(xf(5.1, 5.025, 90)), "host placed the gondola")
	bm.exit()
	var box := ShippingBox.create(SKU, 12)
	box.position = Vector3(8.0, 0.3, 4.2)
	world.add_child(box)
	await frames(60)
	while world.nav.is_baking():
		await get_tree().process_frame
	check(box.net_id != 0, "the carton has a session id (%d)" % box.net_id)
	mark("host_ready", JSON.stringify({"code": Net.encode("127.0.0.1"), "money": Game.money}))
	# a friend arrives
	var joined := await wait_until(func():
		for id in Net.peers:
			if Net.peers[id].ready:
				return true
		return false, 60.0)
	check(joined, "a friend joined")
	if not joined:
		finish()
		return
	var fid: int = Net.peers.keys()[0]
	var proxy: Player = world.get_node_or_null("Friend%d" % fid)
	check(proxy != null and proxy.remote_peer == fid, "the friend has a stand-in in the host's world")
	check(proxy != null and proxy.find_children("*", "", false, false).any(func(n): return n is PeerAvatar), "the friend has a visible body")
	check(proxy != null and not proxy.camera.current, "the stand-in does not take the host's camera")
	# furniture bought and placed by the friend
	if await wait_mark("c_placed"):
		await frames(10)
		var shelves := get_tree().get_nodes_in_group("furniture").filter(func(f): return f.furniture_id == "wall_shelf")
		check(shelves.size() == 1, "the friend's wall shelf stands in the host's store")
		check(not Game.furniture_owned.has("wall_shelf"), "the host's furniture stock is used up")
	if await wait_mark("c_picked"):
		check(proxy.held == box, "the friend carries the carton on the host")
	if await wait_mark("c_stocked"):
		var n := 0
		for u in get_tree().get_nodes_in_group("displays"):
			for l in u.levels:
				if l.sku == SKU:
					n += int(l.count)
		check(n == 6, "the friend stocked 6 cans on the host's shelf (%d)" % n)
		check(box.count == 6 and box.is_open, "the carton opened and emptied on the host (%d left)" % box.count)
	if await wait_mark("c_dropped"):
		check(proxy.held == null and not box.held, "the friend put the carton down")
	if await wait_mark("c_price"):
		await frames(10)
		check(is_equal_approx(Game.price_of(SKU), 4.99), "the friend's price reached the host (%.2f)" % Game.price_of(SKU))
	# a customer at the checkout
	Game.minutes = 9 * 60
	Game.set_store_open(true)
	var reg = world.director.register()
	var c := Customer.new()
	c.setup(Avatar.list("humans")[0], [], reg, world.director)
	c.position = Vector3(10.9, 0.05, 3.3)
	world.add_child(c)
	c.process_mode = Node.PROCESS_MODE_DISABLED    # stands still: only the checkout matters here
	c.basket = {SKU: 2}
	reg.begin_service(c)
	await wait_until(func(): return reg.phase == reg.Phase.SCANNING, 10.0)
	for it in reg._items.duplicate():
		reg._scan(it)
	check(reg.phase == reg.Phase.AWAIT_CARD or reg.phase == reg.Phase.AWAIT_CASH, "the host scanned the basket")
	mark("h_service")
	if await wait_mark("c_paid"):
		check(Game.stats.served == 1, "the friend's payment completed the sale on the host")
	c.queue_free()
	await frames(5)
	Game.minutes = 20 * 60 + 5
	world.end_day()
	check(Game.day_over, "host ended the day")
	check(not get_tree().paused, "a shared store does not pause for the summary")
	mark("h_dayend")
	check(await wait_until(func(): return Game.day == 2, 30.0), "the friend started the next day on the host")
	check(await wait_until(func(): return not world.hud.is_panel_open(), 5.0), "the host's summary closed with the new day")
	check(await wait_until(func(): return Net.peers.is_empty(), 30.0), "the friend left")
	await frames(5)
	check(world.get_node_or_null("Friend%d" % fid) == null, "the stand-in is gone")
	SaveSystem.delete_slot(4)
	finish()


# ------------------------------------------------------------------------- friend
func aim(player: Player, at: Vector3) -> void:
	var eye := player.global_position + Vector3.UP * Player.EYE_STAND
	var d := at - eye
	player.set_view(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))


func _client() -> void:
	# the test runner must outlive the scene change into the host's world
	var holder := Node.new()
	get_tree().root.add_child.call_deferred(holder)
	await get_tree().process_frame
	get_tree().current_scene = holder
	if not await wait_mark("host_ready"):
		finish()
		return
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/host_ready"))
	check(Net.join(info.code), "joining %s" % info.code)
	check(await wait_until(func(): return Net._world != null and is_instance_valid(Net._world), 40.0), "the host's store loaded")
	if Net._world == null:
		finish()
		return
	world = Net._world
	var player: Player = world.player
	check(await wait_until(func(): return get_tree().get_nodes_in_group("furniture").size() == 2, 10.0), "the host's furniture is here")
	check(await wait_until(func(): return get_tree().get_nodes_in_group("boxes").size() == 1, 10.0), "the host's carton is here")
	check(is_equal_approx(Game.money, float(info.money)), "same money as the host (%.2f)" % Game.money)
	check(await wait_until(func(): return Net._avatars.size() == 1, 10.0), "the host is visible")
	check(world.director.process_mode == Node.PROCESS_MODE_DISABLED, "no customers of our own")
	# buy and place a wall shelf
	var money0 := Game.money
	check(Game.buy_furniture("wall_shelf"), "bought a wall shelf")
	check(await wait_until(func(): return int(Game.furniture_owned.get("wall_shelf", 0)) == 1, 10.0), "the purchase came back from the host")
	check(is_equal_approx(Game.money, money0 - 260.0), "charged once (%.2f)" % Game.money)
	var bm := player.build
	bm.enter("wall_shelf")
	check(bm.try_place(xf(15.746, 6.4, -90)), "placed it")
	bm.exit()
	check(await wait_until(func(): return get_tree().get_nodes_in_group("furniture").size() == 3, 10.0), "the shelf appeared from the host")
	check(not Game.furniture_owned.has("wall_shelf"), "no phantom shelf left in stock")
	mark("c_placed")
	# carry the carton
	var box: ShippingBox = get_tree().get_nodes_in_group("boxes")[0]
	await wait_until(func(): return box.global_position.y < 0.1, 5.0)
	player.global_position = box.global_position + Vector3(0, 0.05, -1.2)
	aim(player, box.global_position + Vector3.UP * box.size.y * 0.5)
	await frames(4)
	check(player._find_prompt("interact").size() > 0, "pick-up prompt on the carton")
	player._fire("interact")
	check(await wait_until(func(): return player.held == box, 5.0), "the host handed us the carton")
	mark("c_picked")
	await frames(3)      # the open / drop prompts appear once the carton is in hand
	check(player._find_prompt("open_box").size() > 0, "open-box prompt while carrying")
	player._fire("open_box")
	check(await wait_until(func(): return box.is_open, 5.0), "the carton opened")
	# stock the gondola
	var gondola: Node = null
	for f in get_tree().get_nodes_in_group("furniture"):
		if f.furniture_id == "gondola_module":
			for u in get_tree().get_nodes_in_group("displays"):
				if f == u or f.is_ancestor_of(u):
					gondola = u
	check(gondola != null, "found our copy of the gondola")
	var target_pt := Vector3.ZERO
	var level := -1
	for co in gondola.find_children("*", "CollisionObject3D", true, false):
		if co.get_meta("target", null) == gondola and co.get_meta("part", null) is int:
			for cs in co.find_children("*", "CollisionShape3D", false, false):
				level = co.get_meta("part")
				target_pt = cs.global_position
				break
		if level >= 0:
			break
	check(level >= 0, "found shelf level %d of the gondola" % level)
	var stood := false
	for off in [Vector3(1.1, 0, 0), Vector3(-1.1, 0, 0), Vector3(0, 0, 1.1), Vector3(0, 0, -1.1)]:
		player.global_position = Vector3(target_pt.x, 0.05, target_pt.z) + off
		aim(player, target_pt)
		await frames(3)
		var hit := player._scan()
		if hit[0] == gondola:
			level = hit[1]
			stood = true
			break
	check(stood, "aimed at the gondola")
	await frames(3)
	for k in 6:
		player._fire("primary")
		await frames(3)
	check(await wait_until(func(): return gondola.level_info(level).count == 6, 10.0), "6 cans on our copy of the shelf (%d)" % gondola.level_info(level).count)
	check(await wait_until(func(): return box.count == 6, 5.0), "our copy of the carton emptied by 6 (%d)" % box.count)
	mark("c_stocked")
	player._fire("drop")
	check(await wait_until(func(): return player.held == null, 5.0), "the host took the carton from our hands")
	mark("c_dropped")
	Game.set_price(SKU, 4.99)
	mark("c_price")
	# the checkout
	if await wait_mark("h_service"):
		check(await wait_until(func(): return not Net._puppets.is_empty(), 10.0), "the host's customer is visible")
		var reg = world.director.register()
		check(await wait_until(func(): return reg.phase == reg.Phase.AWAIT_CARD or reg.phase == reg.Phase.AWAIT_CASH, 10.0), "our checkout copy asks for payment")
		check(reg._items.is_empty() and reg.is_serving(), "the scanned items left our counter")
		var paid := false
		if reg.phase == reg.Phase.AWAIT_CARD:
			check(not reg.submit_card(reg.total + 1.0), "wrong card amount refused")
			paid = reg.submit_card(reg.total)
		else:
			check(not reg.submit_change(reg.change_due() + 0.05), "wrong change refused")
			paid = reg.submit_change(reg.change_due())
		check(paid, "paid at the checkout")
		check(await wait_until(func(): return Game.stats.served == 1, 10.0), "the sale shows in our stats")
		mark("c_paid")
	# end of day: the summary comes to us, and we start the next day
	if await wait_mark("h_dayend"):
		check(await wait_until(func(): return Game.day_over and world.hud._panel_name == "summary", 10.0), "the day summary reached us")
		world.start_next_day()
		check(await wait_until(func(): return Game.day == 2, 10.0), "day 2 began")
		check(await wait_until(func(): return not world.hud.is_panel_open(), 5.0), "our summary closed")
	check(not SaveSystem.save_game(), "a friend does not overwrite saves")
	finish()
