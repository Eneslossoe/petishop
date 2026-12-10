extends Node3D
## Merchandise on one shelving fixture. Child of the fixture (shares its transform).
## Shelf levels come from a *.shelves.json produced by the Blender tools:
##   {"shelves": [{"id", "pos": [x, y, z] (centre of the usable area, fixture space),
##                 "size": [x extent, z extent], "clear": free height, "facing": [x, 0, z]}]}
## Each level holds one SKU. Items are drawn with a MultiMesh in a packed, upright
## (or lying, for bags on low shelves) arrangement computed from the product mesh bounds.
## Interaction targets: one StaticBody3D per level on the "interactable" layer.

const INTERACT_LAYER := 1 << 2
const GAP := 0.008
const FRONT_MARGIN := 0.012
const STEP := {"bowl": 0.016}      # nested stacking step instead of full height

@export var shelves_json := ""
@export var unit_id := ""
@export var max_level := 99
@export var facing_override := Vector3.ZERO
@export var label_side := 0.0       # price tag offset along the shelf (-0.5..0.5 of width)

var persist_id := ""
var levels: Array[Dictionary] = []


func _ready() -> void:
	persist_id = "shelf:" + unit_id
	add_to_group("persist")
	add_to_group("displays")
	var f := FileAccess.open(shelves_json, FileAccess.READ)
	if f == null:
		push_warning("shelf json missing: " + shelves_json)
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var i := 0
	for s: Dictionary in data.get("shelves", []):
		if i >= max_level:
			break
		if float(s.get("clear", 0.0)) < 0.12:
			continue
		_make_level(s, i)
		i += 1
	Game.price_changed.connect(_on_price_changed)
	Settings.language_changed.connect(func(_c): _refresh_all_tags())


func _make_level(s: Dictionary, idx: int) -> void:
	var p: Array = s.pos
	var sz: Array = s.size
	var fc: Array = s.get("facing", [0, 0, 1])
	var fwd := Vector3(fc[0], 0, fc[2]).normalized()
	if facing_override != Vector3.ZERO:
		fwd = facing_override.normalized()
	var right := Vector3(fwd.z, 0, -fwd.x)
	var w := absf(right.x) * float(sz[0]) + absf(right.z) * float(sz[1])
	var d := absf(fwd.x) * float(sz[0]) + absf(fwd.z) * float(sz[1])
	var lv := {
		"id": s.get("id", str(idx)), "origin": Vector3(p[0], p[1], p[2]), "fwd": fwd, "right": right,
		"width": w, "depth": d, "clear": float(s.clear), "sku": "", "count": 0, "layout": [],
	}
	# interaction volume
	var body := StaticBody3D.new()
	body.name = "Level%d" % idx
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(w, minf(float(s.clear), 0.5), d)
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	body.transform = Transform3D(Basis(right, Vector3.UP, fwd), lv.origin + Vector3.UP * box.size.y * 0.5)
	body.set_meta("target", self)
	body.set_meta("part", idx)
	lv.body = body
	# items
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Items%d" % idx
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mmi.multimesh = mm
	add_child(mmi)
	lv.mmi = mmi
	# price tag on the shelf edge
	lv.tag = _make_tag(lv)
	levels.append(lv)


func _make_tag(lv: Dictionary) -> Node3D:
	var tag := Node3D.new()
	add_child(tag)
	var front: Vector3 = lv.origin + lv.fwd * (lv.depth * 0.5 + 0.006) + lv.right * (label_side * lv.width) - Vector3.UP * 0.028
	tag.transform = Transform3D(Basis(lv.right, Vector3.UP, lv.fwd), front)
	var card := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.088, 0.046)
	card.mesh = q
	card.material_override = _tag_material()
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tag.add_child(card)
	var price := Label3D.new()
	price.name = "Price"
	price.font = preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
	price.font_size = 64
	price.pixel_size = 0.00042
	price.position = Vector3(0.014, -0.004, 0.0012)
	price.modulate = Color(0.08, 0.08, 0.09)
	price.outline_size = 0
	price.shaded = true
	price.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.width = 300
	price.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag.add_child(price)
	var name_l := Label3D.new()
	name_l.name = "Name"
	name_l.font = preload("res://assets/fonts/Inter_600SemiBold.ttf")
	name_l.font_size = 22
	name_l.pixel_size = 0.00042
	name_l.position = Vector3(-0.041, 0.015, 0.0012)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	name_l.modulate = Color(0.16, 0.16, 0.18)
	name_l.outline_size = 0
	name_l.shaded = true
	name_l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.width = 190
	name_l.offset = Vector2(95, 0)
	tag.add_child(name_l)
	var stripe := MeshInstance3D.new()
	var sq := QuadMesh.new()
	sq.size = Vector2(0.088, 0.006)
	stripe.mesh = sq
	stripe.position = Vector3(0, -0.02, 0.0006)
	stripe.material_override = _stripe_material()
	tag.add_child(stripe)
	tag.visible = false
	return tag


static var _tag_mat: StandardMaterial3D
static var _stripe_mat: StandardMaterial3D


func _tag_material() -> Material:
	if _tag_mat == null:
		_tag_mat = StandardMaterial3D.new()
		_tag_mat.albedo_color = Color(0.93, 0.92, 0.88)
		_tag_mat.roughness = 0.55
	return _tag_mat


func _stripe_material() -> Material:
	if _stripe_mat == null:
		_stripe_mat = StandardMaterial3D.new()
		_stripe_mat.albedo_color = Color(0.78, 0.42, 0.12)
		_stripe_mat.roughness = 0.6
	return _stripe_mat


# ------------------------------------------------------------------------- layout
## Returns {basis, cols, rows, layers, step, capacity, slot: Vector3 size in frame, offset}
func _compute_layout(lv: Dictionary, sku: String) -> Dictionary:
	var aabb := Catalog.get_aabb(sku)
	var options: Array[Basis] = [Basis(lv.right, Vector3.UP, lv.fwd)]
	if Catalog.can_lie_flat(sku):
		options.append(Basis(lv.right, -lv.fwd, Vector3.UP))
		options.append(Basis(lv.fwd, lv.right, Vector3.UP))
	var best := {}
	for i in options.size():
		var b: Basis = options[i]
		var L := _layout_for(lv, sku, aabb, b, i > 0)
		if L.capacity <= 0:
			continue
		# upright is preferred whenever it fits at all
		if best.is_empty() or (i > 0 and best.get("lying", false) and L.capacity > best.capacity):
			best = L
		if i == 0:
			break
	return best if not best.is_empty() else {"capacity": 0}


func _layout_for(lv: Dictionary, sku: String, aabb: AABB, b: Basis, lying: bool) -> Dictionary:
	# extents of the rotated product box in level frame (r, up, f)
	var frame := Basis(lv.right, Vector3.UP, lv.fwd)
	var inv := frame.inverse()
	var lo := Vector3.ONE * 1e9
	var hi := -Vector3.ONE * 1e9
	for k in 8:
		var c := inv * (b * aabb.get_endpoint(k))
		lo = lo.min(c)
		hi = hi.max(c)
	var ext := hi - lo
	var cols := int(floor((lv.width + GAP) / (ext.x + GAP)))
	var rows := int(floor((lv.depth - FRONT_MARGIN + GAP) / (ext.z + GAP)))
	var step: float = STEP.get(Catalog.mesh_type(sku), ext.y)
	var max_layers: int = 5 if lying else Catalog.stack_layers(sku)
	var layers := 0
	while layers < max_layers and ext.y + layers * step <= lv.clear - 0.01:
		layers += 1
	return {"basis": b, "lo": lo, "hi": hi, "ext": ext, "cols": cols, "rows": rows, "layers": layers,
		"step": step, "capacity": maxi(0, cols * rows * layers), "lying": lying}


func _slot_transform(lv: Dictionary, L: Dictionary, i: int) -> Transform3D:
	var cols: int = L.cols
	var per_layer: int = cols * int(L.rows)
	var layer: int = i / per_layer
	var rem: int = i % per_layer
	var row: int = rem / cols
	var col: int = rem % cols
	var ext: Vector3 = L.ext
	var used_w: float = cols * ext.x + (cols - 1) * GAP
	var cr: float = -used_w * 0.5 + ext.x * 0.5 + col * (ext.x + GAP)
	var cf: float = lv.depth * 0.5 - FRONT_MARGIN - ext.z * 0.5 - row * (ext.z + GAP)
	var cu: float = layer * L.step + 0.002
	# deterministic jitter so packed rows do not look machine-perfect
	var h := hash(Vector2i(i, lv.id.hash()))
	var jy := ((h & 255) / 255.0 - 0.5) * deg_to_rad(3.0) * (0.0 if L.lying else 1.0)
	var jx := (((h >> 8) & 255) / 255.0 - 0.5) * 0.004
	var frame := Basis(lv.right, Vector3.UP, lv.fwd)
	var lo: Vector3 = L.lo
	var hi: Vector3 = L.hi
	var centre_offset := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	var target: Vector3 = lv.origin + frame * Vector3(cr + jx, cu, cf)
	var basis: Basis = Basis(Vector3.UP, jy) * L.basis
	return Transform3D(basis, target - frame * centre_offset)


func _rebuild(idx: int) -> void:
	var lv := levels[idx]
	var mm: MultiMesh = lv.mmi.multimesh
	if lv.sku == "":
		mm.instance_count = 0
		lv.tag.visible = false
		lv.erase("L")
		return
	if not lv.has("L") or lv.L.get("sku", "") != lv.sku:
		var L := _compute_layout(lv, lv.sku)
		L["sku"] = lv.sku
		lv.L = L
		mm.instance_count = 0
		mm.mesh = Catalog.get_mesh(lv.sku)
		mm.instance_count = L.capacity
		for i in L.capacity:
			mm.set_instance_transform(i, _slot_transform(lv, L, i))
		lv.mmi.material_override = Catalog.get_material(lv.sku)
	mm.visible_instance_count = lv.count
	_refresh_tag(idx)


func _refresh_tag(idx: int) -> void:
	var lv := levels[idx]
	lv.tag.visible = lv.sku != ""
	if lv.sku == "":
		return
	(lv.tag.get_node("Price") as Label3D).text = "$%.2f" % Game.price_of(lv.sku)
	var p := Catalog.get_product(lv.sku)
	(lv.tag.get_node("Name") as Label3D).text = "%s %s\n%s" % [p.get("brand", ""), p.get("line", "").capitalize(), p.get("size_label", "")]


func _refresh_all_tags() -> void:
	for i in levels.size():
		_refresh_tag(i)


func _on_price_changed(sku: String, _p: float) -> void:
	for i in levels.size():
		if levels[i].sku == sku:
			_refresh_tag(i)


# ------------------------------------------------------------------------- stock API
func capacity_for(idx: int, sku: String) -> int:
	var lv := levels[idx]
	if lv.sku == sku and lv.has("L"):
		return lv.L.capacity
	return _compute_layout(lv, sku).capacity


func can_accept(idx: int, sku: String) -> bool:
	if Catalog.is_peg(sku):
		return false
	var lv := levels[idx]
	if lv.sku != "" and lv.sku != sku:
		return false
	return lv.count < capacity_for(idx, sku)


func add_item(idx: int, sku: String) -> bool:
	if not can_accept(idx, sku):
		return false
	var lv := levels[idx]
	lv.sku = sku
	lv.count += 1
	_rebuild(idx)
	return true


func remove_item(idx: int) -> String:
	var lv := levels[idx]
	if lv.count <= 0:
		return ""
	var sku: String = lv.sku
	lv.count -= 1
	if lv.count == 0:
		lv.sku = ""
	_rebuild(idx)
	return sku


func set_stock(idx: int, sku: String, count: int) -> void:
	var lv := levels[idx]
	lv.sku = sku if count > 0 else ""
	lv.count = 0
	if count > 0:
		lv.count = mini(count, capacity_for(idx, sku))
	_rebuild(idx)


## Global transform of the last visible item (customers reach for it, items fly from it).
func item_global_transform(idx: int) -> Transform3D:
	var lv := levels[idx]
	if lv.count <= 0 or not lv.has("L"):
		return global_transform * Transform3D(Basis(), lv.origin)
	return global_transform * lv.mmi.multimesh.get_instance_transform(lv.count - 1)


func level_info(idx: int) -> Dictionary:
	var lv := levels[idx]
	return {"sku": lv.sku, "count": lv.count, "capacity": lv.L.capacity if lv.has("L") else 0}


## Levels with stock of this SKU.
func find_stock(sku: String) -> Array[int]:
	var out: Array[int] = []
	for i in levels.size():
		if levels[i].sku == sku and levels[i].count > 0:
			out.append(i)
	return out


func stocked_skus() -> Dictionary:
	var d := {}
	for lv in levels:
		if lv.sku != "" and lv.count > 0:
			d[lv.sku] = d.get(lv.sku, 0) + lv.count
	return d


## Where a customer stands to take from this level (global, on the floor).
func pick_point(idx: int) -> Vector3:
	var lv := levels[idx]
	var p: Vector3 = lv.origin + lv.fwd * (lv.depth * 0.5 + 0.5)
	var g := global_transform * p
	g.y = global_position.y
	return g


func look_point(idx: int) -> Vector3:
	return global_transform * (levels[idx].origin as Vector3)


# ------------------------------------------------------------------------- interaction
func get_prompts(player: Node, part: Variant) -> Array:
	var idx: int = part
	var lv := levels[idx]
	var out: Array = []
	var box = player.held if player.get("held") else null
	if box and box.has_method("is_box"):
		if not box.is_open:
			out.append({"action": "open_box", "text": tr("PROMPT_OPEN_BOX")})
		else:
			if box.count > 0:
				if Catalog.is_peg(box.sku):
					out.append({"action": "", "text": tr("PROMPT_NEEDS_PEGBOARD"), "enabled": false})
				elif lv.sku != "" and lv.sku != box.sku:
					out.append({"action": "", "text": tr("PROMPT_SHELF_OTHER") % Catalog.display_name(lv.sku), "enabled": false})
				else:
					var cap := capacity_for(idx, box.sku)
					if cap <= 0:
						out.append({"action": "", "text": tr("PROMPT_DOES_NOT_FIT"), "enabled": false})
					else:
						out.append({"action": "primary", "text": tr("PROMPT_PLACE_ITEM") % [lv.count, cap],
							"enabled": lv.count < cap, "repeat": true})
			if lv.count > 0 and (box.count == 0 or box.sku == lv.sku) and box.count < box.capacity_for(lv.sku):
				out.append({"action": "alt", "text": tr("PROMPT_TAKE_ITEM"), "repeat": true})
	elif lv.sku != "":
		out.append({"action": "", "text": "%s  ·  %d / %d" % [Catalog.display_name(lv.sku), lv.count, lv.L.capacity], "enabled": false, "info": true})
	if lv.sku != "":
		out.append({"action": "interact", "text": tr("PROMPT_SET_PRICE") % ("$%.2f" % Game.price_of(lv.sku))})
	return out


func do_action(player: Node, action: String, part: Variant) -> bool:
	var idx: int = part
	var lv := levels[idx]
	var box = player.held if player.get("held") else null
	match action:
		"primary":
			if box and box.has_method("is_box") and box.is_open and box.count > 0 and can_accept(idx, box.sku):
				var sku: String = box.sku
				box.take_one()
				add_item(idx, sku)
				Sfx.play_at("place_" + _sound_kind(sku), item_global_transform(idx).origin)
				Game.report("stock")
				return true
		"alt":
			if box and box.has_method("is_box") and lv.count > 0 and (box.count == 0 or box.sku == lv.sku):
				if box.count < box.capacity_for(lv.sku):
					var at := item_global_transform(idx).origin
					var sku := remove_item(idx)
					box.put_one(sku)
					Sfx.play_at("place_" + _sound_kind(sku), at)
					return true
		"interact":
			if lv.sku != "":
				player.open_price_panel(lv.sku)
				return true
		"open_box":
			if box and box.has_method("is_box"):
				box.toggle_open()
				return true
	return false


static func _sound_kind(sku: String) -> String:
	var t := Catalog.mesh_type(sku)
	if t.begins_with("bag") or t.begins_with("pouch"):
		return "bag"
	if t.begins_with("can") or t == "bowl":
		return "can"
	if t.begins_with("box") or t.begins_with("card"):
		return "box"
	return "soft"


# ------------------------------------------------------------------------- persistence
func save_state() -> Dictionary:
	var out := []
	for lv in levels:
		out.append([lv.sku, lv.count])
	return {"levels": out}


func load_state(d: Dictionary) -> void:
	var arr: Array = d.get("levels", [])
	for i in mini(arr.size(), levels.size()):
		var e: Array = arr[i]
		set_stock(i, str(e[0]), int(e[1]))
