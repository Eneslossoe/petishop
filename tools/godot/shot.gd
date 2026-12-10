extends SceneTree
## Headless-ish screenshot tool (run under xvfb + lavapipe):
##   godot --path . --script res://tools/godot/shot.gd -- <scene.tscn|glb> <out.png> \
##         [cam_x,cam_y,cam_z] [look_x,look_y,look_z] [frames] [fov]
## Several shots: pass "multi" as 3rd arg and a file of lines "out px,py,pz lx,ly,lz fov".

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var scene_path: String = a[0]
	var root3d: Node
	var res = load(scene_path)
	root3d = res.instantiate()
	root.add_child(root3d)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	var shots: Array = []
	if a.size() > 2 and a[2] == "multi":
		for line in FileAccess.get_file_as_string(a[3]).split("\n"):
			var p := line.strip_edges().split(" ")
			if p.size() >= 3:
				shots.append([p[0], _v(p[1]), _v(p[2]), float(p[3]) if p.size() > 3 else 70.0])
	else:
		shots.append([a[1], _v(a[2]) if a.size() > 2 else Vector3(8, 1.7, 10),
			_v(a[3]) if a.size() > 3 else Vector3(8, 1.5, 0), float(a[5]) if a.size() > 5 else 70.0])
	var frames := int(a[4]) if a.size() > 4 and a[2] != "multi" else 12
	await process_frame
	for s in shots:
		cam.fov = s[3]
		cam.global_position = s[1]
		cam.look_at(s[2])
		for i in frames:
			await process_frame
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(s[0])
		print("saved ", s[0])
	quit()


func _v(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
