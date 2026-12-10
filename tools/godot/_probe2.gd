extends Node3D
func _ready():
	var c = load("res://scenes/city/city.scn").instantiate()
	add_child(c)
	var col = c.get_node("Collision")
	for b in col.get_children():
		print("body ", b.name, " layer ", b.collision_layer, " pos ", b.global_position)
		for cs in b.get_children():
			print("  shape ", cs.shape, " faces ", (cs.shape as ConcavePolygonShape3D).get_faces().size() / 3 if cs.shape is ConcavePolygonShape3D else -1, " disabled ", cs.disabled, " xf ", cs.transform)
			if cs.shape is ConcavePolygonShape3D:
				print("  backface ", cs.shape.backface_collision)
	for i in 4:
		await get_tree().physics_frame
	var q := PhysicsRayQueryParameters3D.create(Vector3(8, 5, -3.6), Vector3(8, -5, -3.6))
	print("ray: ", get_world_3d().direct_space_state.intersect_ray(q))
	q = PhysicsRayQueryParameters3D.create(Vector3(9, 5, -16.2), Vector3(9, -5, -16.2))
	print("ray2: ", get_world_3d().direct_space_state.intersect_ray(q))
	get_tree().quit()
