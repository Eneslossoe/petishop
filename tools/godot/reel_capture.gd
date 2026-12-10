extends Node
## Footage for the vertical promo reel, recorded with Godot's Movie Maker:
##   REEL_FPS=24 xvfb-run godot --path . --write-movie <dir>/f.png --fixed-fps 24 \
##       res://tools/godot/reel_capture.tscn -- [shot ...]
## Sets up a stocked store with an animal corner and shoppers, then flies a
## camera through each shot. Prints "REEL_SHOT <name> <first frame> <frames>"
## so tools/reel/compose.py can cut the frame sequence. Each shot has PRE frames
## before and POST frames after its usable part (TAA settles, cuts stay clean).

var FPS := int(OS.get_environment("REEL_FPS")) if OS.has_environment("REEL_FPS") else 30
const PRE := 8
const POST := 4

var world: Node
var cam: Camera3D
var frame := 0
var reg: Node
var _scan_customer: Customer

# name: [seconds, from, to, look from, look to, vertical fov, time of day, hook]
var SHOTS := {
	"hook": [2.4, Vector3(6.9, 1.05, 1.6), Vector3(6.9, 1.3, 4.1), Vector3(6.9, 0.85, 9.0), Vector3(6.95, 0.95, 10.0), 74.0, "day", "aisle_shoppers"],
	"storefront": [2.4, Vector3(9.4, 1.55, -12.0), Vector3(8.7, 1.75, -8.2), Vector3(8.4, 2.9, 0.0), Vector3(8.2, 2.95, 0.0), 66.0, "day", ""],
	"aisle": [2.4, Vector3(7.25, 1.35, 4.9), Vector3(7.25, 1.2, 7.4), Vector3(9.0, 1.0, 5.6), Vector3(9.0, 0.95, 8.1), 64.0, "day", ""],
	"kittens": [2.4, Vector3(2.78, 1.2, 2.9), Vector3(2.5, 1.0, 2.5), Vector3(2.66, 0.25, 1.05), Vector3(2.58, 0.25, 1.05), 68.0, "day", "pens"],
	"birds": [2.4, Vector3(2.0, 1.45, 4.15), Vector3(1.85, 1.5, 5.55), Vector3(0.35, 1.25, 4.75), Vector3(0.4, 1.3, 5.5), 62.0, "day", ""],
	"aquarium": [2.4, Vector3(1.45, 1.0, 2.85), Vector3(1.3, 1.0, 3.85), Vector3(0.35, 0.95, 3.3), Vector3(0.35, 0.95, 3.5), 58.0, "day", ""],
	"customers": [2.4, Vector3(3.4, 3.0, 0.9), Vector3(4.3, 3.0, 1.3), Vector3(8.2, 0.5, 7.2), Vector3(8.9, 0.5, 7.6), 70.0, "day", "customers"],
	"checkout": [3.6, Vector3(12.85, 1.66, 3.05), Vector3(12.65, 1.6, 3.0), Vector3(11.7, 0.95, 2.95), Vector3(11.7, 0.95, 2.95), 66.0, "day", "checkout"],
	"night": [3.6, Vector3(8.6, 1.5, -10.5), Vector3(8.3, 1.7, -6.8), Vector3(8.3, 2.7, 0.0), Vector3(8.2, 2.8, 0.0), 66.0, "night", ""],
}


func xf(x: float, z: float, rot := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(rot)), Vector3(x, 0, z))


func step() -> void:
	await get_tree().process_frame
	frame += 1


func _ready() -> void:
	Settings.quality = OS.get_environment("REEL_Q") if OS.has_environment("REEL_Q") else "medium"
	Settings.language = "tr"
	Settings.apply()
	var args := OS.get_cmdline_user_args()
	var names: Array = Array(args) if not args.is_empty() else SHOTS.keys()
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	world.hud.visible = false
	cam = Camera3D.new()
	cam.near = 0.03
	cam.far = 400.0
	world.add_child(cam)
	cam.current = true
	_park()
	await step()
	await _build_store()
	# the player stays out of sight in the storeroom
	world.player.global_position = Vector3(3.0, 0.1, 14.0)
	for n: String in names:
		await _shoot(n)
	print("REEL_DONE ", frame)
	SaveSystem.delete_slot(4)
	get_tree().quit()


func _build_store() -> void:
	Game.money = 99999.0
	for e: Dictionary in Furniture.load_layout("res://data/showcase_layout.json"):
		if e.id in ["pallet", "display_plinths"]:
			continue
		world.spawn_furniture(e)
	await step()
	Furniture.stock_from_planogram(get_tree(), 0.88, 0.97)
	var bm = world.player.build
	for c: Array in [["pet_pen", 1.75, 1.05, 0], ["pet_pen", 3.5, 1.05, 0], ["aquarium", 0.35, 3.4, 90],
			["bird_cage", 0.32, 4.6, 90], ["parrot_cage", 0.45, 5.6, 90], ["small_cage", 0.4, 6.75, 90],
			["terrarium", 0.35, 7.9, 90]]:
		Game.buy_furniture(c[0])
		bm.enter(c[0])
		var ok: bool = bm.try_place(xf(c[1], c[2], c[3]))
		print("REEL_PLACE ", c[0], " ", ok)
		bm.exit()
		await step()
	for sp: String in ["puppy_shiba", "puppy_shiba", "kitten_ginger", "kitten_ginger", "kitten_ginger",
			"budgie", "budgie", "budgie_green", "budgie_green", "african_grey", "guinea_pig", "guinea_pig",
			"chameleon", "goldfish", "goldfish", "angelfish", "neon_tetra", "neon_tetra", "neon_tetra",
			"neon_tetra"]:
		var r := Game.buy_animal(sp)
		if r != "":
			print("REEL_ANIMAL ", sp, " ", r)
	world.rebake_navigation()
	while world.nav.is_baking():
		await step()
	reg = world.director.register()
	Game.minutes = 10 * 60 + 30
	Game.set_store_open(true)
	Game.clock_running = false      # we place the shoppers ourselves
	for i in 30:
		await step()


func _time(t: String) -> void:
	Game.minutes = 21 * 60 + 40 if t == "night" else 10 * 60 + 30
	world._update_environment(true)
	Game.time_changed.emit(Game.minutes)


func _shopper(at: Vector3) -> Customer:
	var c: Customer = world.director.spawn()
	if c == null:
		return null
	c.global_position = at
	c._route.clear()
	c.state = Customer.State.SHOPPING
	return c


func _hook(h: String) -> void:
	match h:
		"aisle_shoppers":
			for p in [Vector3(6.75, 0.05, 6.4), Vector3(7.1, 0.05, 8.6)]:
				_shopper(p)
		"customers":
			for p in [Vector3(6.9, 0.05, 5.2), Vector3(6.6, 0.05, 7.9), Vector3(10.3, 0.05, 6.0),
					Vector3(10.6, 0.05, 8.9), Vector3(2.4, 0.05, 4.6), Vector3(14.2, 0.05, 8.0)]:
				_shopper(p)
		"checkout":
			_start_checkout()
		"pens":
			_pose_pen_animals()


## The pups wander the whole pen; for the close-up they settle on the sides of
## the two pens that face the camera, looking towards it.
func _pose_pen_animals() -> void:
	var eye := Vector3(2.6, 1.1, 2.7)
	for h: Habitat in get_tree().get_nodes_in_group("habitats"):
		if h.habitat_id != "pet_pen":
			continue
		var left := h.global_position.x < eye.x
		var spots := [Vector2(0.45, -0.12), Vector2(0.17, 0.1)] if left else [Vector2(-0.5, -0.14), Vector2(-0.3, 0.12)]
		for i in mini(h.animals.size(), spots.size()):
			var a: Animal = h.animals[i]
			var sp: Vector2 = spots[i]
			a.position = Vector3(sp.x, a._floor_y(), sp.y)
			var d := h.to_local(eye) - a.position
			a.rotation.y = atan2(d.x, d.z) + (0.45 if i == 1 else 0.0) * (1.0 if left else -1.0)
			a._vel = Vector3.ZERO
			a._state = "pause"
			a._t = 60.0
			a._play("sit" if i == 1 and a._clips.has("sit") else "idle", 0.0)


func _start_checkout() -> void:
	if reg == null:
		return
	if reg.current != null:
		reg.abort_service(reg.current)
	var c: Customer = world.director.spawn()
	if c == null:
		return
	c.global_position = reg.queue_slot(c)
	c._route.clear()
	c.plan.clear()
	c.basket = {"sw_kitten_2kg": 1, "eo_beef_can": 2, "tf_ball": 1, "sw_treats": 1}
	c.state = Customer.State.AT_COUNTER
	reg.queue.push_front(c)
	reg.begin_service(c)
	_scan_customer = c


func _shoot(n: String) -> void:
	var s: Array = SHOTS[n]
	_time(s[6])
	if s[7] != "":
		_hook(s[7])
	var core := int(round(float(s[0]) * FPS))
	var total := PRE + core + POST
	if OS.has_environment("REEL_PREVIEW"):
		core = 2
		total = 3 + core
	# the checkout counter needs its items before the camera rolls
	var lead := 45 if s[7] == "checkout" else 0
	cam.fov = s[5]
	for i in lead:
		_park()
		await step()
	print("REEL_SHOT %s %d %d" % [n, frame + PRE, core])
	var next_scan := 0.6     # on the music's beats (100 BPM)
	for i in total:
		var pre := 3 if OS.has_environment("REEL_PREVIEW") else PRE
		var k := clampf(float(i - pre) / float(core - 1), 0.0, 1.0)
		_place(s, k)
		if s[7] == "checkout" and i >= PRE:
			var t := float(i - PRE) / FPS
			if t >= next_scan and reg.current != null and not reg._items.is_empty():
				reg._scan(reg._items[0])
				print("REEL_SCAN ", frame)
				next_scan += 0.6
		await step()


## Off-camera frames (setup, waiting) look at empty sky below the world: nothing
## to light or shade, so they render fast.
func _park() -> void:
	cam.global_position = Vector3(8, -60, 6)
	cam.look_at(Vector3(8, -70, 6.01))


func _place(s: Array, k: float) -> void:
	# gentle ease: mostly linear travel, softened at both ends
	var e := lerpf(k, k * k * (3.0 - 2.0 * k), 0.6)
	cam.global_position = (s[1] as Vector3).lerp(s[2], e)
	cam.look_at((s[3] as Vector3).lerp(s[4], e))
