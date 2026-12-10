extends SceneTree
func _init():
	var s = load("res://assets/models/store/store_shell.glb").instantiate()
	root.add_child(s)
	var seen = {}
	for mi in s.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(i)
			seen[str(m.resource_path if m else "null") + " " + (m.resource_name if m else "")] = true
	for k in seen: print(k)
	for c in s.find_children("*", "StaticBody3D", true, false): print("body ", c.name)
	quit()
