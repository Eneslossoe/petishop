extends Node
## Walks the player from the sales floor through the storeroom door and back,
## printing what it bumps into:  godot --headless res://tools/godot/test_door.tscn

var world: Node


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func walk(player: Player, yaw: float, n: int, label: String) -> void:
	player._yaw = yaw
	Input.action_press("move_forward")
	var hits := {}
	for i in n:
		await get_tree().physics_frame
		for k in player.get_slide_collision_count():
			var c := player.get_slide_collision(k)
			var col: Object = c.get_collider()
			if col and absf(c.get_normal().y) < 0.7:
				hits[str(col.get_path()) if col is Node else str(col)] = c.get_position()
	Input.action_release("move_forward")
	print("%s -> %s  hits=%s" % [label, str(player.global_position), str(hits)])


func _ready() -> void:
	SaveSystem.start_new_game(4)
	world = load("res://scenes/game/game.tscn").instantiate()
	add_child(world)
	await frames(30)
	var player: Player = world.player
	for x in [13.7, 14.0, 14.3]:
		player.global_position = Vector3(x, 0.05, 10.6)
		player.velocity = Vector3.ZERO
		await frames(10)
		await walk(player, PI, 150, "in  x=%.1f" % x)
		await walk(player, 0.0, 150, "out x=%.1f" % x)
	get_tree().quit()
