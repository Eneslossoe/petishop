extends Node
## Every HUD panel must fit the screen at phone sizes: the panel itself and every
## visible button stay inside the visible area (lists may scroll vertically).

var fails := 0
var world: Node


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	Settings.touch_mode = "on"
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(10)
	var hud: Node = world.hud
	var reg := Node3D.new()      # card / cash panels only read totals from it
	var summary := {"day": 1, "revenue": 1234.5, "cogs": 600.0, "bills": 120.0, "profit": 514.5,
		"customers": 42, "served": 38, "walkouts": 2, "lost_sales": 3, "reputation": 55.0,
		"orders": 300.0, "items_sold": 57, "money": 3514.5, "best_seller": {"sw_kitten_2kg": 9}, "tasks": []}
	# [window px, UI scale]: wide phones at the largest automatic scale, a 16:9 phone,
	# a tablet and a desktop window
	for cfg: Array in [[Vector2i(2400, 1080), 1.8], [Vector2i(2340, 1080), 1.5], [Vector2i(1920, 1080), 1.8],
			[Vector2i(2048, 1536), 1.5], [Vector2i(1600, 900), 1.0]]:
		get_window().size = cfg[0]
		Settings.ui_scale = cfg[1]
		Settings.apply()
		await frames(3)
		var screen := get_viewport().get_visible_rect()
		var tag := "%dx%d@%.1f" % [cfg[0].x, cfg[0].y, cfg[1]]
		for name: String in ["computer", "price", "pause", "summary", "build"]:
			var data: Variant = null
			match name:
				"price":
					data = "sw_kitten_2kg"
				"summary":
					data = summary
			hud.open_panel(name, data)
			await frames(4)
			if name == "computer":
				var tabs: TabContainer = hud._panel._tabs
				for i in tabs.get_tab_count():
					tabs.current_tab = i
					await frames(4)
					_check_panel(hud._panel, screen, "%s computer/%s" % [tag, tabs.get_tab_title(i)])
					if i == 0:
						# the supplier list keeps most of the height (filters used to eat it)
						var list: Control = hud._panel._catalog_box.get_parent()
						check(list.size.y >= screen.size.y * 0.5, "%s supplier list height %.0f of %.0f" % [tag, list.size.y, screen.size.y])
			else:
				_check_panel(hud._panel, screen, "%s %s" % [tag, name])
			hud.close_panel()
			get_tree().paused = false
			await frames(2)
		var sp: Control = load("res://scripts/ui/settings_panel.gd").new()
		sp.set_anchors_preset(Control.PRESET_FULL_RECT)
		hud._modal_layer.add_child(sp)
		sp.build()
		await frames(4)
		_check_panel(sp, screen, "%s settings" % tag)
		sp.queue_free()
		await frames(2)
	reg.free()
	# main menu overlays (load, co-op, settings, credits) on the smallest phone canvas
	world.queue_free()
	await frames(3)
	get_window().size = Vector2i(1920, 1080)
	Settings.ui_scale = 1.8
	Settings.apply()
	var menu: Node = load("res://scenes/ui/main_menu.tscn").instantiate()
	add_child(menu)
	await frames(10)
	var scr := get_viewport().get_visible_rect()
	for fn in ["_show_load", "_show_coop", "_show_settings", "_show_credits"]:
		menu.call(fn)
		await frames(4)
		var ov: Control = menu._overlay
		_check_panel(ov, scr, "main menu %s" % fn)
		menu._close_overlay()
		await frames(2)
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)


func _check_panel(root: Control, screen: Rect2, what: String) -> void:
	if root == null:
		check(false, what + ": panel opened")
		return
	var box: Control = null
	for c in root.find_children("*", "PanelContainer", true, false):
		if (c as Control).is_visible_in_tree():
			box = c
			break
	if box == null:
		check(false, what + ": panel box found")
		return
	var r := box.get_global_rect()
	var inside := r.position.x >= screen.position.x - 1 and r.end.x <= screen.end.x + 1 \
		and r.position.y >= screen.position.y - 1 and r.end.y <= screen.end.y + 1
	var off: Array = []
	for b in root.find_children("*", "BaseButton", true, false):
		var btn := b as Control
		if not btn.is_visible_in_tree() or _in_chip_strip(btn):
			continue
		var br := btn.get_global_rect()
		if br.end.x > r.end.x + 1 or br.position.x < r.position.x - 1:
			# inside a list that scrolls sideways is still on screen if its row fits
			off.append(btn.get("text") if btn.get("text") else btn.name)
	check(inside and off.is_empty(), "%s fits (%.0fx%.0f in %.0fx%.0f)%s" % [what, r.size.x, r.size.y,
		screen.size.x, screen.size.y, "" if off.is_empty() else " off-screen: " + str(off.slice(0, 5))])
	# nothing may need scrolling sideways (category strips slide on purpose)
	var wide: Array = []
	for n in root.find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if not sc.is_visible_in_tree() or sc.has_meta("chip_strip"):
			continue
		var hb := sc.get_h_scroll_bar()
		if hb.max_value - hb.page > 2.0:
			wide.append("%s +%.0fpx" % [sc.get_parent().name, hb.max_value - hb.page])
	check(wide.is_empty(), "%s no sideways scrolling%s" % [what, "" if wide.is_empty() else ": " + str(wide)])


func _in_chip_strip(c: Node) -> bool:
	var n := c.get_parent()
	while n:
		if n.has_meta("chip_strip"):
			return true
		n = n.get_parent()
	return false
