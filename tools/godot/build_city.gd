extends Node
## Composes res://scenes/city/city.scn: the walkable district around the store,
## from the Blender city build (python3 tools/blender/build_city.py):
##   godot --headless --path . res://tools/godot/build_city.tscn
## Facade kit pieces and repeated street props become MultiMeshes (geometry stored
## once, one draw call per piece type and city region) so the district runs on
## phones. Meshes are copied into the scene, so the source .glb files are only
## needed at build time.

const OUT := "res://scenes/city/city.scn"
const CITY := "res://assets/models/city/%s.glb"
const PH := "res://assets/models/polyhaven/%s.glb"
const PROP := "res://assets/models/city/props/%s.glb"
const MAT := "res://assets/materials/%s.tres"
const STORE_DOOR := Vector3(8.0, 0.0, -1.0)

var root: Node3D
var layout: Dictionary
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4242
	root = Node3D.new()
	root.name = "City"
	layout = JSON.parse_string(FileAccess.get_file_as_string("res://assets/models/city/city_layout.json"))
	_copy_scene("Ground", CITY % "city_ground", true)
	_copy_scene("Buildings", CITY % "city_buildings", true)
	_copy_scene("Skyline", CITY % "city_skyline", false)
	_copy_scene("Collision", CITY % "city_collision", false)
	_kit()
	_props()
	_lights()
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err != OK:
		push_error("pack failed %d" % err)
	DirAccess.make_dir_recursive_absolute("res://scenes/city")
	err = ResourceSaver.save(ps, OUT, ResourceSaver.FLAG_COMPRESS)
	print("saved ", OUT, " err=", err)
	root.free()
	get_tree().quit()


# ------------------------------------------------------------------------------ helpers
func _own(n: Node, parent: Node) -> Node:
	parent.add_child(n)
	n.owner = root
	return n


func _group(n: String, parent: Node = null) -> Node3D:
	var g := Node3D.new()
	g.name = n
	return _own(g, parent if parent else root)


## transform of `n` relative to `top` (scene not in the tree)
func _rel(n: Node, top: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c := n
	while c and c != top:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


## Copy the meshes and colliders of an imported scene as plain nodes.
func _copy_scene(n: String, path: String, shadows: bool) -> Node3D:
	var g := _group(n)
	var src: Node = (load(path) as PackedScene).instantiate()
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		var m := MeshInstance3D.new()
		m.name = mi.name
		m.mesh = (mi as MeshInstance3D).mesh.duplicate()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_own(m, g)
		m.transform = _rel(mi, src)
	for cs in src.find_children("*", "CollisionShape3D", true, false):
		var body := StaticBody3D.new()
		body.name = cs.get_parent().name
		body.collision_layer = 1
		body.collision_mask = 0
		_own(body, g)
		body.transform = _rel(cs.get_parent(), src)
		var c := CollisionShape3D.new()
		c.name = "Shape"
		c.shape = (cs as CollisionShape3D).shape
		_own(c, body)
		c.transform = (cs as CollisionShape3D).transform
	src.free()
	return g


func _region(p: Vector3) -> String:
	return ("W" if p.x < -37.0 else "E" if p.x > 53.0 else "C") + ("n" if p.z > -9.5 else "s")


func _xf(a: Array) -> Transform3D:
	return Transform3D(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]),
			Vector3(a[6], a[7], a[8]), Vector3(a[9], a[10], a[11]))


func _multi(parent: Node, n: String, mesh: Mesh, xfs: Array, shadows: bool, vis_end := 0.0) -> void:
	if xfs.is_empty():
		return
	var mmi := InstancedMesh.new()
	mmi.name = n
	mmi.mesh = mesh
	mmi.rows = InstancedMesh.pack(xfs)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mmi.visibility_range_end = vis_end
		mmi.visibility_range_end_margin = 8.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	_own(mmi, parent)


# ------------------------------------------------------------------------------ facade kit
func _kit() -> void:
	var g := _group("FacadeKit")
	var src: Node = (load(CITY % "facade_kit") as PackedScene).instantiate()
	var parts := {}
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		parts[String(mi.name)] = (mi as MeshInstance3D).mesh
	src.free()
	var inst: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://assets/models/city/city_kit_instances.json"))
	var variants := {}          # "part|wall" -> mesh with the wall plaster swapped
	var n_inst := 0
	for region in inst:
		var rg := _group("Kit_" + region, g)
		for key in inst[region]:
			var bits: PackedStringArray = String(key).split("|")
			var part := bits[0]
			var wall := bits[1] if bits.size() > 1 else ""
			if not parts.has(part):
				push_warning("kit part missing: " + part)
				continue
			if not variants.has(key):
				variants[key] = _wall_variant(parts[part], wall)
			var xfs := []
			for a in inst[region][key]:
				xfs.append(_xf(a))
			n_inst += xfs.size()
			_multi(rg, (part + "_" + wall) if wall != "" else part, variants[key], xfs, false)
	print("kit: ", n_inst, " instances, ", variants.size(), " piece variants")


func _wall_variant(mesh: Mesh, wall: String) -> Mesh:
	if wall == "" or not ResourceLoader.exists(MAT % wall):
		return mesh
	var m: Mesh = mesh.duplicate()
	var wm: Material = load(MAT % wall)
	for i in m.get_surface_count():
		var sm := m.surface_get_material(i)
		if sm and sm.resource_path.ends_with("/kit_plaster.tres"):
			m.surface_set_material(i, wm)
	return m


# ------------------------------------------------------------------------------ props
## Meshes of a prop scene (optionally only nodes whose name matches `only`),
## re-centred on x/z when `centre` is set. Returns [[mesh, local_xform], ...].
func _prop_parts(path: String, only := "", centre := false, overrides := {}) -> Array:
	var src: Node = (load(path) as PackedScene).instantiate()
	var re: RegEx = null
	if only != "":
		re = RegEx.create_from_string(only)
	var out := []
	var box := AABB()
	var first := true
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		if re and re.search(String(mi.name)) == null:
			continue
		var t := _rel(mi, src)
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if not overrides.is_empty():
			mesh = mesh.duplicate()
			for i in mesh.get_surface_count():
				var sm := mesh.surface_get_material(i)
				if sm and overrides.has(sm.resource_name):
					mesh.surface_set_material(i, overrides[sm.resource_name])
		out.append([mesh, t])
		var b := t * mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	src.free()
	if centre and not out.is_empty():
		var off := Vector3(-box.get_center().x, 0.0, -box.get_center().z)
		for p in out:
			p[1] = Transform3D(Basis.IDENTITY, off) * p[1]
	return out


## Place a prop at every transform with MultiMeshes split by city region.
func _place(parent: Node, n: String, parts: Array, xfs: Array, shadows: bool, vis_end := 0.0) -> void:
	var by_region := {}
	for x in xfs:
		by_region.get_or_add(_region((x as Transform3D).origin), []).append(x)
	for region in by_region:
		for k in parts.size():
			var local: Transform3D = parts[k][1]
			var world := []
			for x in by_region[region]:
				world.append((x as Transform3D) * local)
			_multi(parent, "%s_%s_%d" % [n, region, k], parts[k][0], world, shadows, vis_end)


func _mat(c: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func _at(e: Dictionary, extra_rot := 0.0, scale := 1.0) -> Transform3D:
	var p: Array = e["pos"]
	var rot := deg_to_rad(float(e.get("rot", 0.0)) + extra_rot)
	return Transform3D(Basis(Vector3.UP, rot).scaled(Vector3.ONE * scale), Vector3(p[0], p[1], p[2]))


func _body(parent: Node, n: String, xf: Transform3D, shape: Shape3D, offset: Vector3) -> void:
	var b := StaticBody3D.new()
	b.name = n
	b.collision_layer = 1
	b.collision_mask = 0
	_own(b, parent)
	b.transform = Transform3D(Basis(Vector3.UP, xf.basis.get_euler().y), xf.origin)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	_own(cs, b)
	cs.position = offset


func _cyl(r: float, h: float) -> CylinderShape3D:
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	return c


func _box(s: Vector3) -> BoxShape3D:
	var b := BoxShape3D.new()
	b.size = s
	return b


func _props() -> void:
	var g := _group("Props")
	var col := _group("PropColliders")
	var glow: Material = load(MAT % "lamp_glow")

	# street lamps (bulb glows after dark; OmniLights only near the store)
	var lamps := []
	for e in layout["lamps"]:
		lamps.append(_at(e))
	_place(g, "Lamp", _prop_parts(PH % "street_lamp_01", "", false, {"street_lamp_01_bulb": glow}),
			lamps, true, 160.0)
	var lamp_shape := _cyl(0.12, 3.8)
	for i in lamps.size():
		_body(col, "Lamp%d" % i, lamps[i], lamp_shape, Vector3(0, 1.9, 0))

	# trees
	var by_kind := {}
	for e in layout["trees"]:
		by_kind.get_or_add(e["kind"], []).append(_at(e, 0.0, float(e.get("scale", 1.0))))
	var trunk := _cyl(0.22, 3.0)
	for kind in by_kind:
		_place(g, kind, _prop_parts(PROP % kind), by_kind[kind], true, 220.0)
		for i in by_kind[kind].size():
			_body(col, "%s%d" % [kind, i], by_kind[kind][i], trunk, Vector3(0, 1.5, 0))

	# parked cars: SUVs come in a few factory paints (one MultiMesh set per paint)
	var cars := {}
	var paints := [Color(0.02, 0.02, 0.022), Color(0.52, 0.54, 0.56), Color(0.82, 0.82, 0.8),
			Color(0.05, 0.09, 0.2), Color(0.32, 0.03, 0.03), Color(0.14, 0.15, 0.16), Color(0.18, 0.22, 0.2)]
	var car_i := 0
	for e in layout["cars"]:
		var key: String = e["kind"]
		if key == "suv_parked":
			key += ":%d" % (car_i % paints.size())
			car_i += 3          # a stride of 3 spreads the paints along a street
		cars.get_or_add(key, []).append(_at(e))
	var interior := _mat(Color(0.07, 0.07, 0.075), 0.0, 0.8)
	var glass := _mat(Color(0.03, 0.035, 0.04, 0.82), 0.0, 0.04)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lens := _mat(Color(0.9, 0.88, 0.82), 0.0, 0.1)
	lens.emission_enabled = true
	lens.emission = Color(1.0, 0.95, 0.85)
	lens.emission_energy_multiplier = 0.15
	for key in cars:
		var kind: String = String(key).get_slice(":", 0)
		var parts: Array
		if kind == "suv_parked":
			var paint := _mat(paints[int(String(key).get_slice(":", 1))], 0.55, 0.22)
			paint.clearcoat_enabled = true
			paint.clearcoat = 0.8
			paint.clearcoat_roughness = 0.08
			parts = _prop_parts(PROP % kind, "", true, {"Team3_Sanchez_CarBody": paint, "lambert1": interior,
					"Team_Sanchez_Window": glass, "Team3_Sanchez_Light": lens})
		else:
			parts = _prop_parts(PH % kind, "", true)
		_place(g, String(key).replace(":", "_"), parts, cars[key], true, 180.0)
		for i in cars[key].size():
			_body(col, "%s%d" % [String(key).replace(":", "_"), i], cars[key][i], _box(Vector3(1.9, 1.5, 4.6)),
					Vector3(0, 0.75, 0))

	# benches, bins, hydrants
	var benches := []
	for e in layout["benches"]:
		benches.append(_at(e))
	_place(g, "Bench", _prop_parts(PH % "painted_wooden_bench"), benches, true, 90.0)
	for i in benches.size():
		_body(col, "Bench%d" % i, benches[i], _box(Vector3(1.2, 0.9, 0.5)), Vector3(0, 0.45, 0))
	var bins := []
	for e in layout["bins"]:
		bins.append(_at(e))
	_place(g, "Bin", _prop_parts(PH % "metal_trash_can", "^metal_trash_can(_handle_left|_handle_right)?$", true),
			bins, true, 90.0)
	for i in bins.size():
		_body(col, "Bin%d" % i, bins[i], _cyl(0.3, 0.9), Vector3(0, 0.45, 0))
	var hyd := []
	for e in layout["hydrants"]:
		hyd.append(_at(e, _rng.randf_range(0, 360)))
	_place(g, "Hydrant", _prop_parts(PH % "fire_hydrant", "^fire_hydrant(_cap_0\\d|_chain)?$", true), hyd, true, 70.0)
	for i in hyd.size():
		_body(col, "Hydrant%d" % i, hyd[i], _cyl(0.16, 0.8), Vector3(0, 0.4, 0))

	# park shrubs (shrub_03 holds four plants side by side: pick one each)
	var shrubs := {}
	for e in layout["planters"]:
		var kind: String = e["kind"]
		if kind == "shrub_03":
			kind += "_" + "abcd"[_rng.randi_range(0, 3)]
		shrubs.get_or_add(kind, []).append(_at(e, 0.0, _rng.randf_range(1.6, 2.4)))
	for kind in shrubs:
		var parts := _prop_parts(PH % "shrub_04", "", true) if kind == "shrub_04" \
				else _prop_parts(PH % "shrub_03", "^%s$" % kind, true)
		_place(g, kind, parts, shrubs[kind], false, 80.0)

	# wall air-conditioning units (front faces +z in the model)
	var ac := {"a": [], "b": []}
	var face_rot := {"+z": 0.0, "-z": 180.0, "+x": 90.0, "-x": -90.0}
	for e in layout["ac_units"]:
		var p: Array = e["pos"]
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(face_rot[e["facing"]])), Vector3(p[0], p[1], p[2]))
		ac["a" if _rng.randf() < 0.7 else "b"].append(xf)
	_place(g, "AC_a", _prop_parts(PH % "exterior_aircon_unit", "^exterior_aircon_unit$", true), ac["a"], false, 90.0)
	_place(g, "AC_b", _prop_parts(PH % "exterior_aircon_unit", "^exterior_aircon_unit_rusted$", true), ac["b"], false, 90.0)

	# fountain basin collider
	var f: Array = layout["fountain"]
	_body(col, "Fountain", Transform3D(Basis.IDENTITY, Vector3(f[0], 0.0, f[2])), _cyl(2.4, 0.6), Vector3(0, 0.3, 0))


# ------------------------------------------------------------------------------ lights
func _lights() -> void:
	# real lights only on the lamps around the store; further lamps just glow
	var g := _group("NightLights")
	var near := []
	for e in layout["lamps"]:
		var p := Vector3(e["pos"][0], e["pos"][1], e["pos"][2])
		var d := Vector2(p.x - STORE_DOOR.x, p.z - STORE_DOOR.z).length()
		if d < 34.0:
			near.append([d, p])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(near.size(), 6):
		var ol := OmniLight3D.new()
		ol.name = "LampLight%d" % i
		ol.light_color = Color(1.0, 0.78, 0.5)
		ol.light_energy = 0.0
		ol.set_meta("night_energy", 6.0)
		ol.omni_range = 13.0
		ol.omni_attenuation = 1.4
		ol.shadow_enabled = false
		ol.add_to_group("night_lights", true)
		_own(ol, g)
		ol.position = near[i][1] + Vector3(0, 3.55, 0)
