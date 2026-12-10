extends Node3D
## Pegboard merchandising: hanging header-card products (leashes, collars) on peg hooks.
## Same stock API as shelf_unit.gd so customers and the player treat both alike.

const INTERACT_LAYER := 1 << 2
const PER_HOOK := 6
const HOOK_MESH := "res://assets/models/fixtures/peg_hook.glb"

@export var hooks_json := ""
@export var display_id := ""

var persist_id := ""
var levels: Array[Dictionary] = []   # one per hook


func _ready() -> void:
	persist_id = "peg:" + display_id
	add_to_group("persist")
	add_to_group("displays")
	var f := FileAccess.open(hooks_json, FileAccess.READ)
	if f == null:
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var hook_scene: PackedScene = load(HOOK_MESH)
	var i := 0
	for h: Dictionary in data.get("hooks", []):
		var p: Array = h.pos
		var origin := Vector3(p[0], p[1], p[2])
		var hook := hook_scene.instantiate() as Node3D
		add_child(hook)
		hook.position = origin
		var body := StaticBody3D.new()
		body.collision_layer = INTERACT_LAYER
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.14, 0.3, 0.24)
		cs.shape = bs
		body.add_child(cs)
		add_child(body)
		body.position = origin + Vector3(0, -0.13, 0.12)
		body.set_meta("target", self)
		body.set_meta("part", i)
		var items := Node3D.new()
		add_child(items)
		var tag := Label3D.new()
		tag.font = preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
		tag.font_size = 48
		tag.pixel_size = 0.00045
		tag.modulate = Color(0.08, 0.08, 0.09)
		tag.outline_size = 0
		tag.shaded = true
		tag.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		add_child(tag)
		tag.position = origin + Vector3(0, 0.035, 0.2255)
		tag.visible = false
		levels.append({"origin": origin, "sku": "", "count": 0, "items": items, "tag": tag, "body": body})
		i += 1
	Game.price_changed.connect(func(sku, _p): for k in levels.size(): if levels[k].sku == sku: _refresh(k))


func _refresh(idx: int) -> void:
	var lv := levels[idx]
	var items: Node3D = lv.items
	for c in items.get_children():
		c.queue_free()
	lv.tag.visible = lv.sku != ""
	if lv.sku == "":
		return
	lv.tag.text = "$%.2f" % Game.price_of(lv.sku)
	var mesh := Catalog.get_mesh(lv.sku)
	var mat := Catalog.get_material(lv.sku)
	for k in lv.count:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		items.add_child(mi)
		# front card last; slight swing so the stack is not perfectly aligned
		var z: float = 0.185 - (int(lv.count) - 1 - k) * 0.026
		mi.position = lv.origin + Vector3(0, -0.002, z)
		mi.rotation = Vector3(deg_to_rad(randf_range(-2.0, 1.0)), 0, deg_to_rad(randf_range(-1.5, 1.5)))


func capacity_for(_idx: int, sku: String) -> int:
	return PER_HOOK if Catalog.is_peg(sku) else 0


func can_accept(idx: int, sku: String) -> bool:
	var lv := levels[idx]
	return Catalog.is_peg(sku) and (lv.sku == "" or lv.sku == sku) and lv.count < PER_HOOK


func add_item(idx: int, sku: String) -> bool:
	if not can_accept(idx, sku):
		return false
	levels[idx].sku = sku
	levels[idx].count += 1
	_refresh(idx)
	return true


func remove_item(idx: int) -> String:
	var lv := levels[idx]
	if lv.count <= 0:
		return ""
	var sku: String = lv.sku
	lv.count -= 1
	if lv.count == 0:
		lv.sku = ""
	_refresh(idx)
	return sku


func set_stock(idx: int, sku: String, count: int) -> void:
	levels[idx].sku = sku if count > 0 else ""
	levels[idx].count = clampi(count, 0, PER_HOOK)
	_refresh(idx)


func item_global_transform(idx: int) -> Transform3D:
	var lv := levels[idx]
	return global_transform * Transform3D(Basis(), (lv.origin as Vector3) + Vector3(0, -0.12, 0.185))


func level_info(idx: int) -> Dictionary:
	var lv := levels[idx]
	return {"sku": lv.sku, "count": lv.count, "capacity": PER_HOOK}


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


func pick_point(idx: int) -> Vector3:
	var g: Vector3 = global_transform * ((levels[idx].origin as Vector3) + Vector3(0, 0, 0.65))
	g.y = global_position.y
	return g


func look_point(idx: int) -> Vector3:
	return global_transform * (levels[idx].origin as Vector3)


func get_prompts(player: Node, part: Variant) -> Array:
	var idx: int = part
	var lv := levels[idx]
	var out: Array = []
	var box = player.held if player.get("held") else null
	if box and box.has_method("is_box"):
		if not box.is_open:
			out.append({"action": "open_box", "text": tr("PROMPT_OPEN_BOX")})
		elif box.count > 0:
			if not Catalog.is_peg(box.sku):
				out.append({"action": "", "text": tr("PROMPT_NEEDS_SHELF"), "enabled": false})
			elif lv.sku != "" and lv.sku != box.sku:
				out.append({"action": "", "text": tr("PROMPT_SHELF_OTHER") % Catalog.display_name(lv.sku), "enabled": false})
			else:
				out.append({"action": "primary", "text": tr("PROMPT_PLACE_ITEM") % [lv.count, PER_HOOK],
					"enabled": lv.count < PER_HOOK, "repeat": true})
		if box.is_open and lv.count > 0 and (box.count == 0 or box.sku == lv.sku) and box.count < box.capacity_for(lv.sku):
			out.append({"action": "alt", "text": tr("PROMPT_TAKE_ITEM"), "repeat": true})
	elif lv.sku != "":
		out.append({"action": "", "text": "%s  ·  %d / %d" % [Catalog.display_name(lv.sku), lv.count, PER_HOOK], "enabled": false, "info": true})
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
				Sfx.play_at("place_box", item_global_transform(idx).origin)
				Game.report("stock")
				return true
		"alt":
			if box and box.has_method("is_box") and box.is_open and lv.count > 0 and (box.count == 0 or box.sku == lv.sku):
				var sku := remove_item(idx)
				box.put_one(sku)
				Sfx.play_at("place_box", item_global_transform(idx).origin)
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


func save_state() -> Dictionary:
	var out := []
	for lv in levels:
		out.append([lv.sku, lv.count])
	return {"levels": out}


func load_state(d: Dictionary) -> void:
	var arr: Array = d.get("levels", [])
	for i in mini(arr.size(), levels.size()):
		set_stock(i, str(arr[i][0]), int(arr[i][1]))
