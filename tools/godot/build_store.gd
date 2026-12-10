extends Node
## Composes res://scenes/store/store.tscn from the generated assets.
##   godot --headless --path . res://tools/godot/build_store.tscn
## (runs as a scene so the project autoloads exist and gameplay scripts compile)
## The builder is the source of truth for the store layout: edit here, re-run.

const OUT := "res://scenes/store/store.tscn"
const FIX := "res://assets/models/fixtures/%s.glb"
const PH := "res://assets/models/polyhaven/%s.glb"
const STORE := "res://assets/models/store/%s.glb"

var store: Node3D


func _ready() -> void:
	store = Node3D.new()
	store.name = "Store"
	_attach_script(store, "res://scripts/store/store.gd")
	_environment()
	_architecture()
	_lighting()
	_props()
	_exterior()
	_gameplay()
	var ps := PackedScene.new()
	var err := ps.pack(store)
	if err != OK:
		push_error("pack failed %d" % err)
	DirAccess.make_dir_recursive_absolute("res://scenes/store")
	err = ResourceSaver.save(ps, OUT)
	print("saved ", OUT, " err=", err)
	store.free()
	get_tree().quit()


# ------------------------------------------------------------------------------ helpers
func _own(n: Node, parent: Node) -> Node:
	parent.add_child(n)
	n.owner = store
	return n


func _group(name: String, parent: Node = null) -> Node3D:
	var g := Node3D.new()
	g.name = name
	return _own(g, parent if parent else store)


func _inst(path: String, parent: Node, pos: Vector3, rot_y_deg := 0.0, name := "") -> Node3D:
	var scene: PackedScene = load(path)
	var n: Node3D = scene.instantiate()
	if name != "":
		n.name = name
	_own(n, parent)
	n.position = pos
	n.rotation_degrees.y = rot_y_deg
	return n


func _attach_script(n: Node, path: String) -> void:
	if ResourceLoader.exists(path):
		n.set_script(load(path))


func _box_body(parent: Node, name: String, center: Vector3, size: Vector3, layer := 1) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = name
	b.collision_layer = layer
	_own(b, parent)
	b.position = center
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	_own(cs, b)
	return b


# ------------------------------------------------------------------------------ environment
func _environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	# procedural sky (sun, clouds, sunset, stars); the city around the store is real
	# geometry (scenes/city/city.scn), so no photo backdrop
	sm.shader = load("res://shaders/sky_city.gdshader")
	sm.set_shader_parameter("cloud_cover", 0.45)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssr_enabled = true
	env.ssr_max_steps = 56
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.25
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 1.8
	env.ssao_power = 1.4
	env.ssao_light_affect = 0.15
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.9
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.04
	# distance haze: blends the far streets and skyline into the sky colour
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0042
	env.fog_light_color = Color(0.66, 0.74, 0.84)
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.12
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.0
	env.volumetric_fog_enabled = false
	env.volumetric_fog_density = 0.006
	env.volumetric_fog_albedo = Color(0.92, 0.9, 0.86)
	env.volumetric_fog_ambient_inject = 0.0
	we.environment = env
	var ca := CameraAttributesPractical.new()
	ca.auto_exposure_enabled = false
	we.camera_attributes = ca
	_own(we, store)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_energy = 2.2
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = true
	sun.light_angular_distance = 0.6
	sun.directional_shadow_max_distance = 60.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_own(sun, store)
	sun.basis = Basis.looking_at(Vector3(0.35, -0.55, 0.76).normalized(), Vector3.UP)

	# Global illumination for the interior (baked by tools/godot/bake_gi.gd).
	var gi := VoxelGI.new()
	gi.name = "VoxelGI"
	gi.subdiv = VoxelGI.SUBDIV_128
	gi.size = Vector3(16.8, 5.0, 17.0)
	_own(gi, store)
	gi.position = Vector3(8.0, 2.45, 8.1)
	if ResourceLoader.exists("res://scenes/store/store_gi.res"):
		gi.data = load("res://scenes/store/store_gi.res")

	# Box-projected reflections; interior probes also stop sky ambient leaking inside.
	for p in [["ProbeSales", Vector3(8, 2.3, 6), Vector3(16, 4.6, 12)],
			["ProbeStoreroom", Vector3(8, 1.7, 14.25), Vector3(16, 3.4, 4)]]:
		var rp := ReflectionProbe.new()
		rp.name = p[0]
		rp.size = p[2]
		rp.box_projection = true
		rp.interior = true
		rp.enable_shadows = true
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		rp.ambient_color = Color(0.32, 0.3, 0.28)
		rp.ambient_color_energy = 0.35
		rp.max_distance = 30.0
		_own(rp, store)
		rp.position = p[1]


# ------------------------------------------------------------------------------ architecture
func _architecture() -> void:
	var arch := _group("Architecture")
	var shell := _inst(STORE % "store_shell", arch, Vector3.ZERO, 0.0, "Shell")
	_inst(STORE % "ceiling_ducts", arch, Vector3.ZERO, 0.0, "Ducts")
	# the district around the store: streets, buildings, park (tools/godot/build_city.gd)
	_inst("res://scenes/city/city.scn", arch, Vector3.ZERO, 0.0, "City")


# ------------------------------------------------------------------------------ lighting
const WARM := Color(1.0, 0.86, 0.7)
const COOL := Color(0.9, 0.95, 1.0)


func _lighting() -> void:
	var lg := _group("Lighting")
	lg.add_to_group("store_lights")
	var rail_y := 3.86
	var rails := {
		2.4: Vector3(0.35, 1.2, 0.0),     # aquarium wall wash (x target)
		6.9: Vector3(5.1, 0.9, 0.0),      # gondola A
		10.4: Vector3(8.7, 0.9, 0.0),     # gondola B
		14.4: Vector3(15.8, 1.2, 0.0),    # right wall shelving
	}
	var idx := 0
	for rx in rails:
		_inst(FIX % "track_rail", lg, Vector3(rx, rail_y, 1.0), 0.0, "Rail_%d" % int(rx * 10))
		for zi in 6:
			var z := 1.6 + zi * 1.8
			var tgt: Vector3 = rails[rx]
			tgt.z = z + (0.4 if zi % 2 == 0 else -0.4)
			if rx > 5.0 and rx < 12.0 and zi % 2 == 1:
				tgt.x = rx + (rx - tgt.x)   # alternate sides of the aisle
			_track_spot(lg, Vector3(rx, rail_y - 0.036, z), tgt, idx % 2 == 0, "Spot_%d" % idx)
			idx += 1
	# pendants above the checkout
	for z in [2.5, 3.9]:
		var p := _inst(PH % "hanging_industrial_lamp", lg, Vector3(11.75, 4.6 - 1.355 + 0.0, z), 0.0)
		var sl := SpotLight3D.new()
		sl.name = "PendantLight"
		sl.light_color = WARM
		sl.light_energy = 3.0
		sl.spot_range = 5.0
		sl.spot_angle = 55.0
		sl.shadow_enabled = true
		sl.light_size = 0.12
		_own(sl, p)
		sl.position = Vector3(0, 0.12, 0)
		sl.rotation_degrees.x = -90
	# storeroom fluorescent battens
	for x in [3.5, 8.0, 12.5]:
		var f := _inst(PH % "mounted_fluorescent_lights", lg, Vector3(x, 3.4 - 0.036, 14.25), 0.0)
		var ol := OmniLight3D.new()
		ol.light_color = COOL
		ol.light_energy = 1.4
		ol.omni_range = 5.5
		ol.shadow_enabled = x == 8.0
		_own(ol, f)
		ol.position = Vector3(0, -0.2, 0)
	# soft fill bounce from the ceiling (no shadows) keeps the dark deck readable
	for p in [Vector3(4, 3.7, 4), Vector3(12, 3.7, 4), Vector3(4, 3.7, 9.5), Vector3(12, 3.7, 9.5)]:
		var fl := OmniLight3D.new()
		fl.name = "CeilingFill"
		fl.light_color = WARM
		fl.light_energy = 0.35
		fl.omni_range = 7.0
		fl.light_specular = 0.0
		_own(fl, lg)
		fl.position = p


func _track_spot(parent: Node, at: Vector3, target: Vector3, shadow: bool, name: String) -> void:
	var scene: PackedScene = load(FIX % "track_spot")
	var src := scene.instantiate()
	var base_mesh: MeshInstance3D = src.find_child("track_spot_base", true, false)
	var head_mesh: MeshInstance3D = src.find_child("track_spot_head", true, false)
	var base := Node3D.new()
	base.name = name
	_own(base, parent)
	base.position = at
	var d := target - at
	base.rotation.y = atan2(d.x, d.z)
	var bm := MeshInstance3D.new()
	bm.name = "Base"
	bm.mesh = base_mesh.mesh
	_own(bm, base)
	var head := Node3D.new()
	head.name = "Head"
	_own(head, base)
	head.position = Vector3(0, -0.145, 0)
	var horiz := Vector2(d.x, d.z).length()
	head.rotation.x = -atan2(horiz, -d.y)
	var hm := MeshInstance3D.new()
	hm.name = "Can"
	hm.mesh = head_mesh.mesh
	_own(hm, head)
	var sl := SpotLight3D.new()
	sl.name = "Light"
	sl.light_color = WARM
	sl.light_energy = 4.5
	sl.spot_range = 8.0
	sl.spot_angle = 24.0
	sl.spot_angle_attenuation = 1.4
	sl.spot_attenuation = 0.8
	sl.shadow_enabled = shadow
	sl.light_size = 0.03
	sl.light_specular = 0.7
	_own(sl, head)
	sl.position = Vector3(0, -0.118, 0)
	sl.rotation_degrees.x = -90
	src.free()


func _attach_marker(parent: Node3D, script: String, props: Dictionary, name := "Logic") -> void:
	if not ResourceLoader.exists(script):
		return
	var n := Node3D.new()
	n.name = name
	n.set_script(load(script))
	for k in props:
		n.set(k, props[k])
	_own(n, parent)


# ------------------------------------------------------------------------------ props
func _props() -> void:
	var pr := _group("Props")
	_inst(PH % "wall_clock", pr, Vector3(14.0, 2.75, 11.99), 180.0)
	_inst(PH % "security_camera_01", pr, Vector3(15.85, 3.6, 0.4), -135.0)
	_inst(PH % "security_camera_01", pr, Vector3(0.15, 3.6, 11.8), 45.0)
	_inst(PH % "fire_alarm", pr, Vector3(15.99, 1.45, 5.45), -90.0)
	# storeroom
	var sr := _group("Storeroom", pr)
	_inst(PH % "steel_frame_shelves_03", sr, Vector3(9.5, 0, 15.85), 180.0)
	_inst(PH % "steel_frame_shelves_03", sr, Vector3(12.7, 0, 15.85), 180.0)
	_inst(PH % "metal_office_desk", sr, Vector3(15.45, 0, 13.6), -90.0)
	_inst(PH % "office_notepads", sr, Vector3(15.55, 0.79, 14.25), -70.0)
	_inst(PH % "stationery_supplies", sr, Vector3(15.7, 0.79, 12.85), -90.0)
	_inst(PH % "clipboard", sr, Vector3(15.35, 0.79, 14.45), -100.0)
	_inst(PH % "metal_stool_01", sr, Vector3(14.75, 0, 13.45), 25.0, "OfficeStool")
	var pc := Node3D.new()
	pc.name = "OfficePC"
	pc.set_script(load("res://scripts/store/office_pc.gd"))
	_own(pc, sr)
	pc.position = Vector3(15.72, 0.787, 13.6)
	pc.rotation_degrees.y = 90.0
	_inst(PH % "hand_truck", sr, Vector3(6.2, 0, 15.7), 160.0)
	_inst(PH % "plastic_crate_01", sr, Vector3(0.4, 0, 12.7), 5.0)
	_inst(PH % "plastic_crate_01", sr, Vector3(0.42, 0.264, 12.72), -8.0)
	# cardboard recycling: two wheelie bins by the delivery shutter
	for i in 2:
		var bin := _inst("res://assets/models/fixtures/recycling_bin.glb", sr,
				Vector3(0.55, 0, 13.35 + i * 0.85), 90.0, "RecyclingBin%d" % i)
		_attach_marker(bin, "res://scripts/store/recycle_bin.gd", {}, "Recycle")
	_inst(PH % "multi_cleaner_bottle", sr, Vector3(15.3, 0.79, 14.3), 0.0)
	_box_body(sr, "CollisionShelves", Vector3(11.1, 1.15, 15.85), Vector3(5.6, 2.3, 0.72))
	_box_body(sr, "CollisionDesk", Vector3(15.45, 0.4, 13.6), Vector3(0.95, 0.8, 2.0))


# ------------------------------------------------------------------------------ exterior
func _exterior() -> void:
	var ex := _group("Exterior")
	for x in [-1.5, 17.5]:
		var sl := _inst(PH % "street_lamp_01", ex, Vector3(x, 0, -4.6), 0.0, "StreetLamp" + ("L" if x < 8.0 else "R"))
		_glow_bulb(sl)
		var ol := OmniLight3D.new()
		ol.name = "Lamp"
		ol.light_color = Color(1.0, 0.78, 0.5)
		ol.light_energy = 0.0
		ol.set_meta("night_energy", 7.0)
		ol.omni_range = 12.0
		ol.add_to_group("night_lights", true)
		_own(ol, sl)
		ol.position = Vector3(0, 3.55, 0)
	for x in [6.3, 9.7]:
		var wl := _inst(PH % "industrial_wall_lamp", ex, Vector3(x, 2.85, -0.28), 180.0)
		var ol := OmniLight3D.new()
		ol.light_color = WARM
		ol.light_energy = 0.0
		ol.set_meta("night_energy", 3.0)
		ol.omni_range = 5.0
		ol.add_to_group("night_lights", true)
		_own(ol, wl)
		ol.position = Vector3(0, 0.2, -0.15)
	_inst(PH % "utility_box_01", ex, Vector3(-3.5, 0, -0.6), 180.0)
	_inst(PH % "standing_chalkboard_01", ex, Vector3(10.3, 0, -1.6), 160.0, "Chalkboard")
	# (no invisible walls: the city streets around the store are walkable;
	#  its outer edge is closed by buildings)


func _glow_bulb(lamp: Node) -> void:
	var glow: Material = load("res://assets/materials/lamp_glow.tres")
	store.set_editable_instance(lamp, true)     # keep the override in the packed scene
	for mi in lamp.find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		for i in m.get_surface_count():
			var sm := m.surface_get_material(i)
			if sm and sm.resource_name == "street_lamp_01_bulb":
				(mi as MeshInstance3D).set_surface_override_material(i, glow)


# ------------------------------------------------------------------------------ gameplay
func _gameplay() -> void:
	var gp := _group("Gameplay")
	var marks := {
		"PlayerSpawn": Vector3(8.0, 0.05, 2.2),
		"CustomerSpawn": Vector3(-6.0, 0.05, -2.5),
		"CustomerExit": Vector3(24.0, 0.05, -2.5),
		"EntranceOutside": Vector3(8.0, 0.05, -1.2),
		"EntranceInside": Vector3(8.0, 0.05, 1.4),
		"DeliveryZone": Vector3(3.5, 0.05, 14.6),
	}
	for k in marks:
		var m := Marker3D.new()
		m.name = k
		_own(m, gp)
		m.position = marks[k]
	_attach_marker(store, "res://scripts/store/store_door.gd", {"center": Vector3(8.0, 0.0, 0.0)}, "EntranceDoors")
	_attach_marker(store, "res://scripts/store/swing_door.gd", {}, "StoreroomDoor")
	_attach_marker(gp, "res://scripts/store/delivery_zone.gd", {}, "Deliveries")
