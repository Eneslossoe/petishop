class_name ShippingBox
extends RigidBody3D
## Delivery carton holding one SKU. Picked up, opened and emptied onto displays by
## the player; disposed of in the recycling bin when empty.

const CARTON := {
	"bag_large": "xl", "bag_medium": "l", "bag_litter": "xl", "pouch_standup": "m", "can": "m",
	"can_small": "flat", "box_carton": "l", "canister": "m", "bottle": "s", "ball": "m",
	"rope_toy": "m", "card_leash": "m", "card_collar": "m", "bowl": "s", "box_cage": "cage",
}
const SIZES := {"s": Vector3(0.32, 0.22, 0.26), "m": Vector3(0.42, 0.28, 0.32), "l": Vector3(0.56, 0.34, 0.42),
	"xl": Vector3(0.64, 0.42, 0.44), "flat": Vector3(0.40, 0.14, 0.32), "cage": Vector3(0.6, 0.4, 0.6)}
const WALL := 0.004
const INTERACT_LAYER := 1 << 2
const ITEMS_LAYER := 1 << 3

var sku := ""
var count := 0
var is_open := false
var sealed := true
var held := false
var carton := "m"
var size := Vector3.ONE * 0.3
var net_id := 0               # co-op: the id the host streams this box under

var _model: Node3D
var _flaps: Dictionary = {}
var _tape: Node3D
var _contents: MultiMeshInstance3D
var _layout: Array[Transform3D] = []
var _tween: Tween


static func create(p_sku: String, p_count: int) -> ShippingBox:
	var b := ShippingBox.new()
	b.sku = p_sku
	b.count = p_count
	return b


func is_box() -> bool:
	return true


func _ready() -> void:
	add_to_group("persist_dynamic")
	add_to_group("boxes")
	carton = CARTON.get(Catalog.mesh_type(sku), "m") if sku != "" else carton
	size = SIZES[carton]
	collision_layer = 1 | INTERACT_LAYER | ITEMS_LAYER
	collision_mask = 1 | ITEMS_LAYER
	continuous_cd = true
	can_sleep = true
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.9
	physics_material_override.bounce = 0.05
	set_meta("target", self)
	set_meta("part", 0)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position.y = size.y * 0.5
	add_child(cs)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, size.y * 0.4, 0)
	_model = (load("res://assets/models/props/carton_%s.glb" % carton) as PackedScene).instantiate()
	add_child(_model)
	for k in ["front", "back", "left", "right"]:
		_flaps[k] = _model.find_child("flap_" + k, true, false)
	_tape = _model.find_child("tape", true, false)
	_contents = MultiMeshInstance3D.new()
	_contents.multimesh = MultiMesh.new()
	_contents.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	add_child(_contents)
	_make_stickers()
	_apply_flaps(is_open, false)
	_tape.visible = sealed and not is_open
	_build_contents()
	_update_mass()
	if Net.is_host():
		Net.register_box(self)
	elif Net.is_client():
		# a friend's copy only follows the host: no physics of its own
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true


func _make_stickers() -> void:
	if sku == "":
		return
	var p := Catalog.get_product(sku)
	for side in [0, 1]:
		var holder := Node3D.new()
		add_child(holder)
		if side == 0:
			holder.position = Vector3(size.x * 0.18, size.y * 0.52, size.z * 0.5 + 0.0015)
		else:
			holder.position = Vector3(size.x * 0.5 + 0.0015, size.y * 0.52, 0)
			holder.rotation.y = PI * 0.5
		var quad := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.15, 0.1)
		quad.mesh = q
		quad.material_override = _sticker_mat()
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(quad)
		var l := Label3D.new()
		l.font = preload("res://assets/fonts/Inter_600SemiBold.ttf")
		l.font_size = 26
		l.pixel_size = 0.0004
		l.modulate = Color(0.1, 0.1, 0.11)
		l.outline_size = 0
		l.shaded = true
		l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.width = 340
		l.position = Vector3(0, 0.008, 0.0008)
		l.text = "%s\n%s %s" % [p.get("brand", "").to_upper(), p.get("line", ""), p.get("size_label", "")]
		holder.add_child(l)
		var q2 := Label3D.new()
		q2.font = preload("res://assets/fonts/JetBrainsMono_500Medium.ttf")
		q2.font_size = 30
		q2.pixel_size = 0.0004
		q2.modulate = Color(0.1, 0.1, 0.11)
		q2.outline_size = 0
		q2.shaded = true
		q2.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		q2.position = Vector3(0, -0.032, 0.0008)
		q2.text = "QTY %d   %s" % [Catalog.per_box(sku), sku.to_upper()]
		holder.add_child(q2)


static var _smat: StandardMaterial3D


func _sticker_mat() -> Material:
	if _smat == null:
		_smat = StandardMaterial3D.new()
		_smat.albedo_color = Color(0.92, 0.91, 0.87)
		_smat.roughness = 0.7
	return _smat


# ------------------------------------------------------------------------- flaps
func toggle_open() -> void:
	set_open(not is_open)


func set_open(open: bool, animate := true) -> void:
	if open == is_open:
		return
	is_open = open
	if open and sealed:
		sealed = false
		Sfx.play_at("tape_cut", global_position)
	else:
		Sfx.play_at("box_flap", global_position)
	_apply_flaps(open, animate)


func _apply_flaps(open: bool, animate: bool) -> void:
	# rotation (radians) per flap: closed folds inwards, open folds outwards
	var target := {
		"front": Vector3(deg_to_rad(115.0 if open else -89.0), 0, 0),
		"back": Vector3(deg_to_rad(-115.0 if open else 89.0), 0, 0),
		"left": Vector3(0, 0, deg_to_rad(112.0 if open else -90.0)),
		"right": Vector3(0, 0, deg_to_rad(-112.0 if open else 90.0)),
	}
	if _tween:
		_tween.kill()
	if animate:
		_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for k in _flaps:
		var f: Node3D = _flaps[k]
		if f == null:
			continue
		if animate:
			# minor flaps lead when opening, trail when closing
			var minor: bool = k in ["left", "right"]
			var delay := (0.0 if minor else 0.08) if open else (0.0 if not minor else 0.1)
			_tween.tween_property(f, "rotation", target[k], 0.32).set_delay(delay)
		else:
			f.rotation = target[k]
	_tape.visible = sealed and not open
	_contents.visible = open


# ------------------------------------------------------------------------- contents
func capacity_for(p_sku: String) -> int:
	return Catalog.per_box(p_sku) if (p_sku == sku or sku == "" or count == 0) else 0


func take_one() -> bool:
	if count <= 0:
		return false
	count -= 1
	_refresh_contents()
	return true


func put_one(p_sku: String) -> bool:
	if count > 0 and p_sku != sku:
		return false
	if count == 0 and p_sku != sku:
		sku = p_sku
		_layout.clear()
		_build_contents()
	if count >= Catalog.per_box(sku):
		return false
	count += 1
	_refresh_contents()
	return true


func _build_contents() -> void:
	var mm := _contents.multimesh
	mm.instance_count = 0
	if sku == "":
		return
	mm.mesh = Catalog.get_mesh(sku)
	_contents.material_override = Catalog.get_material(sku)
	_layout = _fit_inside()
	mm.instance_count = _layout.size()
	for i in _layout.size():
		mm.set_instance_transform(i, _layout[i])
	_refresh_contents()


func _refresh_contents() -> void:
	var n := mini(count, _layout.size())
	# the visible top layer empties first: show the last n slots of a bottom-up fill
	_contents.multimesh.visible_instance_count = n
	_update_mass()


func _update_mass() -> void:
	var unit := 0.3
	match Catalog.mesh_type(sku):
		"bag_large": unit = 12.0
		"bag_medium": unit = 2.5
		"bag_litter": unit = 6.0
		"can": unit = 0.45
		"can_small": unit = 0.1
		"box_carton": unit = 1.0
		"box_cage": unit = 4.5
	mass = 0.6 + unit * count


func _fit_inside() -> Array[Transform3D]:
	var inner := size - Vector3(WALL * 2 + 0.01, WALL + 0.012, WALL * 2 + 0.01)
	var aabb := Catalog.get_aabb(sku)
	var options: Array[Basis] = [Basis(), Basis(Vector3.RIGHT, -PI * 0.5), Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)]
	if Catalog.is_peg(sku):
		options = [Basis(Vector3.RIGHT, -PI * 0.5)]
	var best: Array[Transform3D] = []
	for b in options:
		var lo := Vector3.ONE * 1e9
		var hi := -Vector3.ONE * 1e9
		for k in 8:
			var c := b * aabb.get_endpoint(k)
			lo = lo.min(c)
			hi = hi.max(c)
		var e := hi - lo
		var nx := int(floor(inner.x / (e.x + 0.004)))
		var nz := int(floor(inner.z / (e.z + 0.004)))
		var ny := int(floor(inner.y / e.y))
		if Catalog.is_peg(sku):
			ny = int(floor(inner.y / 0.012))
			e.y = 0.012
		if nx * ny * nz <= best.size():
			continue
		var out: Array[Transform3D] = []
		var ox := -(nx * (e.x + 0.004)) * 0.5 + e.x * 0.5
		var oz := -(nz * (e.z + 0.004)) * 0.5 + e.z * 0.5
		var centre := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
		for y in ny:
			for z in nz:
				for x in nx:
					var p := Vector3(ox + x * (e.x + 0.004), WALL + 0.002 + y * e.y, oz + z * (e.z + 0.004))
					out.append(Transform3D(b, p - centre))
		best = out
	return best


# ------------------------------------------------------------------------- holding
func set_held(h: bool) -> void:
	held = h
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = h or Net.is_client()
	collision_layer = 0 if h else (1 | INTERACT_LAYER | ITEMS_LAYER)
	collision_mask = 0 if h else (1 | ITEMS_LAYER)
	if not h:
		sleeping = false


func display_name() -> String:
	if sku == "" or count == 0:
		return tr("BOX_EMPTY")
	return "%s  ×%d" % [Catalog.display_name(sku), count]


# ------------------------------------------------------------------------- interaction
func get_prompts(player: Node, _part: Variant) -> Array:
	if held:
		return []
	var out: Array = [{"action": "", "text": display_name(), "enabled": false, "info": true}]
	if player.held == null:
		out.append({"action": "interact", "text": tr("PROMPT_PICK_UP")})
	return out


func do_action(player: Node, action: String, _part: Variant) -> bool:
	if action == "interact" and player.held == null and not held:
		player.pick_up(self)
		return true
	return false


## Co-op mirror: the host's view of this box.
func net_apply(p_sku: String, p_count: int, open: bool, p_sealed: bool, p_held: bool) -> void:
	if p_sku != sku:
		sku = p_sku
		_layout.clear()
		_build_contents()
	if p_count != count:
		count = p_count
		_refresh_contents()
	if open != is_open:
		set_open(open)
	if p_sealed != sealed:
		sealed = p_sealed
		_tape.visible = sealed and not is_open
	if p_held != held:
		set_held(p_held)


# ------------------------------------------------------------------------- persistence
func save_state() -> Dictionary:
	var t := global_transform
	return {"type": "box", "sku": sku, "count": count, "open": is_open, "sealed": sealed, "nid": net_id,
		"pos": [t.origin.x, t.origin.y, t.origin.z], "rot": [t.basis.get_euler().x, t.basis.get_euler().y, t.basis.get_euler().z]}


static func from_state(d: Dictionary) -> ShippingBox:
	var b := ShippingBox.create(d.get("sku", ""), int(d.get("count", 0)))
	b.is_open = d.get("open", false)
	b.sealed = d.get("sealed", true)
	b.net_id = int(d.get("nid", 0))
	var p: Array = d.get("pos", [0, 0, 0])
	var r: Array = d.get("rot", [0, 0, 0])
	b.transform = Transform3D(Basis.from_euler(Vector3(r[0], r[1], r[2])), Vector3(p[0], p[1], p[2]))
	return b
