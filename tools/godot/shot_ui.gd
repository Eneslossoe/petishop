extends Node
## Screenshots of the store computer at a phone's canvas, for checking the layout:
##   xvfb-run -s "-screen 0 1200x540x24" godot --path . res://tools/godot/shot_ui.tscn -- <out_dir> [w h scale]
## The canvas is 1080 px tall divided by the UI scale whatever the window size, so a
## 1200x540 window at scale 1.8 lays out exactly like a 2400x1080 phone at 1.8.

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://ui_shots"
	var win := Vector2i(int(args[1]), int(args[2])) if args.size() > 2 else Vector2i(1200, 540)
	DirAccess.make_dir_recursive_absolute(out)
	Settings.quality = "low"
	Settings.touch_mode = "on"
	Settings.fullscreen = false
	Settings.language = "tr"
	Settings.ui_scale = float(args[3]) if args.size() > 3 else 1.8
	Settings.apply()
	get_window().size = win
	SaveSystem.start_new_game(4)
	var world: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	for i in 20:
		await get_tree().process_frame
	var hud: Node = world.hud
	hud.open_panel("computer", null)
	for i in 6:
		await get_tree().process_frame
	var p: Node = hud._panel
	for sku in ["eo_beef_can", "sw_kitten_2kg", "tf_ball"]:
		p._add_to_cart(sku, 2)
	var tabs: TabContainer = p._tabs
	for t in tabs.get_tab_count():
		tabs.current_tab = t
		for i in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/pc_%d.png" % [out, t])
		print("SHOT ", t)
	SaveSystem.delete_slot(4)
	get_tree().quit()
