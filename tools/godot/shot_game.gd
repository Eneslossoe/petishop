extends Node
## Gameplay screenshots with HUD for look-dev / QA:
##   xvfb-run godot --path . res://tools/godot/shot_game.tscn --resolution 1600x900 -- <out_dir> [shot ...]
## Shots: entrance aisle carton checkout computer price night
## Modifiers (anywhere in the shot list): "touch" forces the touch HUD,
## "stocked" places the showcase furniture and fills it before shooting.

const SHOTS := {
	"entrance": [Vector3(8.0, 0.05, 1.6), 180.0, -4.0, ""],
	"aisle": [Vector3(6.9, 0.05, 4.2), 170.0, -6.0, ""],
	"carton": [Vector3(7.75, 0.05, 6.6), 90.0, -24.0, "carton"],
	"carry": [Vector3(6.0, 0.05, 13.2), -60.0, -4.0, "carry"],
	"customers": [Vector3(13.2, 0.05, 1.4), 145.0, -8.0, "customers"],
	"checkout": [Vector3(12.75, 0.05, 3.4), 90.0, -22.0, ""],
	"computer": [Vector3(12.6, 0.05, 3.5), 90.0, -12.0, "computer"],
	"price": [Vector3(7.75, 0.05, 6.6), 90.0, -14.0, "price"],
	"aquatics": [Vector3(3.2, 0.05, 3.0), -30.0, -6.0, ""],
	"storeroom": [Vector3(6.0, 0.05, 13.2), -60.0, -14.0, ""],
	"night": [Vector3(8.0, 0.05, -3.6), 0.0, 2.0, "night"],
	"street": [Vector3(8.0, 0.05, -3.6), 0.0, 2.0, ""],
	"storefront": [Vector3(9.0, 0.05, -16.2), 180.0, 9.0, ""],
	"storefront_night": [Vector3(9.0, 0.05, -16.2), 180.0, 9.0, "night"],
	"street_west": [Vector3(1.0, 0.05, -3.8), 90.0, 1.0, ""],
	"street_east": [Vector3(16.0, 0.05, -9.5), -90.0, 1.0, ""],
	"street_west_night": [Vector3(1.0, 0.05, -3.8), 90.0, 1.0, "night"],
	"park": [Vector3(8.0, 0.05, -19.5), 0.0, -3.0, ""],
}

var world: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://shots"
	var names: Array = Array(args.slice(1)) if args.size() > 1 else SHOTS.keys()
	var touch := names.has("touch")
	var stocked := names.has("stocked")
	names.erase("touch")
	names.erase("stocked")
	DirAccess.make_dir_recursive_absolute(out)
	Settings.quality = "high"
	if touch:
		Settings.touch_mode = "on"
		# Phone UI scale; SHOT_UI_SCALE overrides (1.5 = the Android default).
		Settings.ui_scale = float(OS.get_environment("SHOT_UI_SCALE")) if OS.has_environment("SHOT_UI_SCALE") else 1.5
		Settings.apply()
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	if stocked:
		for e: Dictionary in Furniture.load_layout("res://data/showcase_layout.json"):
			world.spawn_furniture(e)
		await get_tree().process_frame
		Furniture.stock_from_planogram(get_tree(), 0.85, 0.95)
		world.rebake_navigation()
	for i in 20:
		await get_tree().process_frame
	Game.minutes = 10 * 60 + 25
	Game.clock_running = false
	for n in names:
		var s: Array = SHOTS[n]
		var p: Player = world.player
		if world.hud.is_panel_open():
			world.hud.close_panel()
		if p.held:
			var b := p.release_held()
			b.queue_free()
		Game.minutes = 21 * 60 + 30 if s[3] == "night" else 10 * 60 + 25
		world._update_environment(true)
		Game.time_changed.emit(Game.minutes)
		p.global_position = s[0]
		p.velocity = Vector3.ZERO
		p.set_view(deg_to_rad(s[1]), deg_to_rad(s[2]))
		match s[3]:
			"carton":
				var b := ShippingBox.create("sw_kitten_2kg", 8)
				world.add_child(b)
				b.global_position = p.global_position + Vector3(0, 1, 0)
				b.set_open(true, false)
				p.pick_up(b)
			"carry":
				var b := ShippingBox.create("sw_kitten_2kg", 8)
				world.add_child(b)
				b.global_position = p.global_position + Vector3(0, 1, 0)
				p.pick_up(b)
			"customers":
				Game.minutes = 11 * 60
				Game.set_store_open(true)
				var spots := [Vector3(8.0, 0.05, 2.5), Vector3(6.6, 0.05, 5.0), Vector3(9.6, 0.05, 6.8), Vector3(5.2, 0.05, 8.2), Vector3(10.5, 0.05, 3.6)]
				for i in spots.size():
					var c: Customer = world.director.spawn()
					if c:
						c.global_position = spots[i]
				for i in 90:
					await get_tree().physics_frame
			"computer":
				world.hud.open_panel("computer")
			"price":
				world.hud.open_panel("price", "sw_kitten_2kg")
		for i in (40 if p.global_position.z < 0.0 else 12):
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(out.path_join(n + ".png"))
		print("shot ", n)
	SaveSystem.delete_slot(4)
	get_tree().quit()
