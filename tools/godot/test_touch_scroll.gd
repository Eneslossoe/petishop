extends Node
## Finger scrolling on a phone canvas (TouchScroll): a drag that starts on a row's
## button scrolls the list and does not press the button, a quick swipe keeps
## gliding, a plain tap still presses, and the category strip slides sideways.

var fails := 0


func check(cond: bool, what: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Canvas position of a control's point -> window pixels (what a finger reports).
func screen_of(c: Control, local: Vector2) -> Vector2:
	return get_tree().root.get_final_transform() * (c.get_global_transform_with_canvas() * local)


func touch(pos: Vector2, pressed: bool, over: Control = null) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.position = pos
	t.pressed = pressed
	Input.parse_input_event(t)
	if over:
		over.notification(Control.NOTIFICATION_MOUSE_ENTER)     # no real pointer in headless
	Input.flush_buffered_events()
	await get_tree().process_frame


func drag(from: Vector2, to: Vector2, steps: int) -> void:
	var last := from
	for i in steps:
		var p := from.lerp(to, float(i + 1) / steps)
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = p
		d.relative = p - last
		last = p
		Input.parse_input_event(d)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _ready() -> void:
	Settings.touch_mode = "on"
	get_window().size = Vector2i(2400, 1080)
	Settings.ui_scale = 1.8
	Settings.apply()
	SaveSystem.start_new_game(4)
	var world: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(10)
	world.hud.open_panel("computer", null)
	await frames(6)
	var panel: Node = world.hud._panel
	var list: ScrollContainer = panel._catalog_box.get_parent()
	var row: Control = panel._catalog_box.get_child(1)
	var hb: HBoxContainer = row.get_child(0)
	var add: Button = hb.get_child(hb.get_child_count() - 1)
	var at := screen_of(add, add.size / 2)

	# 1. drag upwards starting on "Add": the list moves, the cart stays empty
	await touch(at, true, add)
	await drag(at, at + Vector2(0, -260), 12)
	var moved := list.scroll_vertical
	await frames(1)
	await touch(at + Vector2(0, -260), false)
	check(moved > 60, "drag on a button scrolls the list (%d px)" % moved)
	check(panel._cart.is_empty(), "the button under the finger was not pressed")
	await frames(20)
	check(list.scroll_vertical > moved, "a swipe keeps gliding after release (%d -> %d)" % [moved, list.scroll_vertical])

	# 2. moving the list from code stops the glide; a plain tap still presses
	list.scroll_vertical = 0
	await frames(3)
	check(list.scroll_vertical == 0, "the glide stops when the list is moved from code")
	at = screen_of(add, add.size / 2)
	await touch(at, true, add)
	await touch(at, false)
	await frames(2)
	check(panel._cart.size() == 1, "a tap on Add puts the item in the cart (%d lines)" % panel._cart.size())

	# 3. the category strip slides sideways and its chips are not toggled by the slide
	var strip: ScrollContainer = null
	for n in panel.find_children("*", "ScrollContainer", true, false):
		if n.has_meta("chip_strip") and (n as Control).is_visible_in_tree():
			strip = n
			break
	check(strip != null, "phone layout uses a single-line category strip")
	if strip:
		var chips: HBoxContainer = strip.get_child(0)
		var chip: Button = chips.get_child(2)
		var cp := screen_of(chip, chip.size / 2)
		await touch(cp, true, chip)
		await drag(cp, cp + Vector2(-500, 0), 10)
		await touch(cp + Vector2(-500, 0), false)
		check(strip.scroll_horizontal > 100, "the strip slides (%d px)" % strip.scroll_horizontal)
		check(panel._filter == "", "sliding did not pick a category")

	world.hud.close_panel()
	SaveSystem.delete_slot(4)
	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	get_tree().quit(fails)
