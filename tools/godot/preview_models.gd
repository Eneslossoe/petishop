extends SceneTree
## Look-dev turntable for models (run under xvfb + lavapipe, Forward+):
##   xvfb-run godot --path . --script res://tools/godot/preview_models.gd -- <out.png> <model.glb> [model.glb ...]
## Lays the models out in a row on a neutral floor, lit by a soft key light and the street HDRI,
## and frames them from a customer's eye height. Extra args: "cam=x,y,z" "look=x,y,z" "fov=f" "gap=m".

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0]
	var models: Array[String] = []
	var cam_pos := Vector3.INF
	var look := Vector3.INF
	var fov := 50.0
	var gap := 0.4
	for s in a.slice(1):
		if s.begins_with("cam="):
			cam_pos = _v(s.substr(4))
		elif s.begins_with("look="):
			look = _v(s.substr(5))
		elif s.begins_with("fov="):
			fov = float(s.substr(4))
		elif s.begins_with("gap="):
			gap = float(s.substr(4))
		else:
			models.append(s)

	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var mat := PanoramaSkyMaterial.new()
	mat.panorama = load("res://assets/hdri/urban_street_01_2k.hdr")
	sky.sky_material = mat
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.16, 0.17)
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.ssao_enabled = true
	env.environment = e
	world.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, 30, 0)
	key.light_energy = 1.6
	key.shadow_enabled = true
	world.add_child(key)
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 2.6, 2.0)
	fill.omni_range = 8.0
	fill.light_energy = 1.2
	world.add_child(fill)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor.mesh = pm
	floor.material_override = load("res://assets/materials/floor_concrete.tres")
	world.add_child(floor)

	await process_frame
	var x := 0.0
	var widths: Array[float] = []
	var nodes: Array[Node3D] = []
	for p in models:
		var n: Node3D = (load(p) as PackedScene).instantiate()
		world.add_child(n)
		var aabb := _aabb(n)
		widths.append(aabb.size.x)
		nodes.append(n)
	var total := 0.0
	for w in widths:
		total += w
	total += gap * maxf(0, widths.size() - 1)
	x = -total * 0.5
	var height := 0.0
	for i in nodes.size():
		var aabb := _aabb(nodes[i])
		nodes[i].position.x = x - aabb.position.x
		x += widths[i] + gap
		height = maxf(height, aabb.end.y)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.fov = fov
	if look == Vector3.INF:
		look = Vector3(0, height * 0.55, 0)
	if cam_pos == Vector3.INF:
		var d := maxf(total, height) * 0.5 / tan(deg_to_rad(fov * 0.5)) + 0.6
		cam_pos = Vector3(0, 1.6, d)
	cam.look_at_from_position(cam_pos, look)
	for i in 16:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()


func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _v(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
