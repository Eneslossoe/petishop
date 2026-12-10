class_name Furniture
extends Node3D
## A purchasable piece of store furniture, built at runtime from data/furniture.json
## (Catalog.furniture). Local frame: +z is the customer-facing front, origin on the floor.
## Owns a footprint collider (world layer), optional clearance areas that keep customer
## access free, and the merchandising logic (shelf levels / peg hooks / checkout).

const FOOT_LAYER := 1
const CLEAR_LAYER := 1 << 5
const COUNTER_PIVOT := Vector3(11.75, 0.0, 3.2)   # checkout: register.gd works in these coords

var furniture_id := ""
var uid := ""
var def: Dictionary = {}
var model: Node3D
var body: StaticBody3D
var clearance: Area3D
var _saved_layers: Dictionary = {}


static func create(id: String, p_uid: String) -> Furniture:
	var f := Furniture.new()
	f.furniture_id = id
	f.uid = p_uid
	f.name = "F_" + p_uid
	f.def = Catalog.furniture_def(id)
	f._build()
	return f


## Layout/save entry {id, uid, pos: [x, z], rot} -> furniture with its local transform set
## (the furniture container sits at the store origin).
static func from_entry(e: Dictionary) -> Furniture:
	if Catalog.furniture_def(e.get("id", "")).is_empty():
		return null
	var f := create(e.id, String(e.get("uid", "")))
	var p: Array = e.get("pos", [0, 0])
	f.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(e.get("rot", 0)))), Vector3(p[0], 0, p[1]))
	return f


static func load_layout(path: String) -> Array:
	var fl := FileAccess.open(path, FileAccess.READ)
	if fl == null:
		return []
	var d: Dictionary = JSON.parse_string(fl.get_as_text())
	return d.get("furniture", [])


## Fills every display in the tree from data/planogram.json (backdrop, tests).
static func stock_from_planogram(tree: SceneTree, fill_min: float, fill_max: float, seed := 2207) -> void:
	var fl := FileAccess.open("res://data/planogram.json", FileAccess.READ)
	var plan: Dictionary = JSON.parse_string(fl.get_as_text()) if fl else {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for u in tree.get_nodes_in_group("displays"):
		var key: String = u.persist_id.get_slice(":", 1)
		var levels: Array = plan.get("units", {}).get(key, [])
		for i in mini(levels.size(), u.levels.size()):
			var sku: String = levels[i]
			if sku == "" or not Catalog.products.has(sku):
				continue
			var cap: int = u.capacity_for(i, sku)
			if cap > 0:
				u.set_stock(i, sku, int(round(cap * rng.randf_range(fill_min, fill_max))))


func _ready() -> void:
	add_to_group("furniture")
	add_to_group("persist_dynamic")


func _build() -> void:
	model = (load(def.model) as PackedScene).instantiate()
	model.name = "Model"
	model.rotation_degrees.y = float(def.get("model_rot", 0.0))
	add_child(model)
	_build_footprint()
	_build_clearance()
	var mi := 0
	for m: Dictionary in def.get("merch", []):
		var n := Node3D.new()
		n.name = "Merch%d" % mi
		n.set_script(load("res://scripts/store/shelf_unit.gd"))
		n.set("shelves_json", m.shelves_json)
		n.set("unit_id", uid if mi == 0 else "%s_%d" % [uid, mi])
		n.set("max_level", int(m.get("max_level", 99)))
		var fo: Array = m.get("facing_override", [])
		if fo.size() == 3:
			n.set("facing_override", Vector3(fo[0], fo[1], fo[2]))
		model.add_child(n)
		mi += 1
	for p: Dictionary in def.get("pegs", []):
		var n := Node3D.new()
		n.name = "Pegs"
		n.set_script(load("res://scripts/store/peg_display.gd"))
		n.set("hooks_json", p.hooks_json)
		n.set("display_id", uid)
		model.add_child(n)
	if def.has("habitat"):
		# live animals: child of the furniture so animals share its local frame
		add_child(Habitat.create(furniture_id, uid, def.habitat))
	if def.get("special", "") == "checkout":
		_build_checkout()


func _build_footprint() -> void:
	body = StaticBody3D.new()
	body.name = "Footprint"
	body.collision_layer = FOOT_LAYER
	body.collision_mask = 0
	body.set_meta("furniture", self)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	var sz := footprint_size()
	bs.size = sz
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	cs.position = footprint_center() + Vector3.UP * sz.y * 0.5


func _build_clearance() -> void:
	var boxes: Array = def.get("clearance", [])
	if boxes.is_empty():
		return
	clearance = Area3D.new()
	clearance.name = "Clearance"
	clearance.collision_layer = CLEAR_LAYER
	clearance.collision_mask = 0
	clearance.monitoring = false
	clearance.monitorable = true
	for c: Array in boxes:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(c[2], 1.0, c[3])
		cs.shape = bs
		cs.position = Vector3(c[0], 0.6, c[1])
		clearance.add_child(cs)
	add_child(clearance)


func _build_checkout() -> void:
	var content := Node3D.new()
	content.name = "Content"
	content.position = -COUNTER_PIVOT
	add_child(content)
	var src: Node = (load("res://assets/models/fixtures/pos_set.glb") as PackedScene).instantiate()
	var pos := Node3D.new()
	pos.name = "POS"
	content.add_child(pos)
	for piece: Array in [["pos_monitor", Vector3(11.86, 1.0, 3.55), -90.0], ["pos_screen", Vector3(11.86, 1.0, 3.55), -90.0],
			["pos_card_terminal", Vector3(11.55, 1.0, 2.95), 90.0], ["pos_scanner", Vector3(11.9, 1.0, 3.05), -60.0],
			["pos_printer", Vector3(11.85, 1.0, 4.2), -90.0]]:
		var mi := src.find_child(piece[0], true, false) as MeshInstance3D
		if mi == null:
			continue
		var n := MeshInstance3D.new()
		n.name = String(piece[0]).capitalize().replace(" ", "")
		n.mesh = mi.mesh
		pos.add_child(n)
		n.position = piece[1]
		n.rotation_degrees.y = piece[2]
	src.free()
	var stool: PackedScene = load("res://assets/models/polyhaven/metal_stool_01.glb")
	var st := stool.instantiate() as Node3D
	st.name = "Stool"
	content.add_child(st)
	st.position = Vector3(12.85, 0, 3.6)
	st.rotation_degrees.y = 20.0
	var reg := Node3D.new()
	reg.name = "Register"
	reg.set_script(load("res://scripts/store/register.gd"))
	content.add_child(reg)


# ------------------------------------------------------------------------- geometry
func footprint_size() -> Vector3:
	var s: Array = def.get("size", [1, 1, 1])
	return Vector3(s[0], s[1], s[2])


func footprint_center() -> Vector3:
	var c: Array = def.get("center", [0, 0, 0])
	return Vector3(c[0], 0.0, c[2])


## World-space footprint rectangle (x, z) for a transform whose yaw is a multiple of 90°.
static func rect_for(d: Dictionary, xf: Transform3D) -> Rect2:
	var s: Array = d.get("size", [1, 1, 1])
	var c: Array = d.get("center", [0, 0, 0])
	return _rect(xf, Vector3(c[0], 0, c[2]), Vector2(s[0], s[2]))


static func clearance_rects_for(d: Dictionary, xf: Transform3D) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c: Array in d.get("clearance", []):
		out.append(_rect(xf, Vector3(c[0], 0, c[1]), Vector2(c[2], c[3])))
	return out


static func _rect(xf: Transform3D, center: Vector3, size: Vector2) -> Rect2:
	var p := xf * center
	var ax := xf.basis.x * size.x * 0.5
	var az := xf.basis.z * size.y * 0.5
	var hx := absf(ax.x) + absf(az.x)
	var hz := absf(ax.z) + absf(az.z)
	return Rect2(p.x - hx, p.z - hz, hx * 2.0, hz * 2.0)


func world_rect() -> Rect2:
	return rect_for(def, global_transform)


# ------------------------------------------------------------------------- state
func displays() -> Array:
	var out := []
	for n in find_children("*", "Node3D", true, false):
		if n.is_in_group("displays"):
			out.append(n)
	return out


func item_count() -> int:
	var n := 0
	for d in displays():
		var s: Dictionary = d.stocked_skus()
		for k in s:
			n += int(s[k])
	return n


func is_busy() -> bool:
	## The checkout cannot be moved while a sale is in progress.
	var reg := find_child("Register", true, false)
	return reg != null and (reg.current != null or not reg.queue.is_empty())


## Moving: keep the node but take it out of physics so the ghost can test the space.
func set_moving(on: bool) -> void:
	visible = not on
	for co in find_children("*", "CollisionObject3D", true, false):
		var o := co as CollisionObject3D
		if on:
			_saved_layers[o.get_instance_id()] = o.collision_layer
			o.collision_layer = 0
		elif _saved_layers.has(o.get_instance_id()):
			o.collision_layer = _saved_layers[o.get_instance_id()]
	if not on:
		_saved_layers.clear()


func save_state() -> Dictionary:
	return {"type": "furniture", "id": furniture_id, "uid": uid,
		"pos": [snappedf(position.x, 0.001), snappedf(position.z, 0.001)], "rot": roundi(rotation_degrees.y)}
