extends Node3D
## Double entrance doors: swing open when someone approaches (door closers), and the
## OPEN / CLOSED sign that the player flips to start and end trading.

const INTERACT_LAYER := 1 << 2

@export var left_path: NodePath
@export var right_path: NodePath
@export var center := Vector3(8.0, 0.0, 0.0)

var _left: Node3D
var _right: Node3D
var _open := 0.0
var _sign: Label3D
var _sign_back: Label3D
var _was_open := false


func _ready() -> void:
	_left = get_node_or_null(left_path) if not left_path.is_empty() else get_parent().find_child("door_left", true, false)
	_right = get_node_or_null(right_path) if not right_path.is_empty() else get_parent().find_child("door_right", true, false)
	# sign hanging inside the door glass, readable from the street and the shop
	var holder := Node3D.new()
	add_child(holder)
	holder.position = center + Vector3(1.5, 1.5, -0.035)
	var plate := MeshInstance3D.new()
	var q := BoxMesh.new()
	q.size = Vector3(0.42, 0.16, 0.006)
	plate.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.06, 0.065)
	m.roughness = 0.4
	plate.material_override = m
	holder.add_child(plate)
	_sign = _make_label(holder, Vector3(0, 0, -0.0045), PI)    # street side
	_sign_back = _make_label(holder, Vector3(0, 0, 0.0045), 0.0)
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.5, 0.3, 0.1)
	cs.shape = bs
	body.add_child(cs)
	holder.add_child(body)
	body.set_meta("target", self)
	body.set_meta("part", 0)
	Game.store_open_changed.connect(func(_o): _update_sign())
	Settings.language_changed.connect(func(_c): _update_sign())
	_update_sign()


func _make_label(parent: Node3D, pos: Vector3, rot: float) -> Label3D:
	var l := Label3D.new()
	l.font = preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
	l.font_size = 120
	l.pixel_size = 0.0011
	l.outline_size = 0
	l.shaded = false
	l.position = pos
	l.rotation.y = rot
	l.double_sided = false
	parent.add_child(l)
	return l


func _update_sign() -> void:
	var t := tr("SIGN_OPEN") if Game.store_open else tr("SIGN_CLOSED")
	for l in [_sign, _sign_back]:
		l.text = t
		l.modulate = Color(1.0, 0.42, 0.18) * 2.2 if Game.store_open else Color(0.75, 0.75, 0.78)


func display_name() -> String:
	return tr("STORE_SIGN")


func get_prompts(_player: Node, _part: Variant) -> Array:
	if Game.store_open:
		return [{"action": "interact", "text": tr("PROMPT_CLOSE_STORE")}]
	if Game.is_after_closing():
		if get_tree().get_nodes_in_group("customers").is_empty() \
				and get_tree().get_nodes_in_group("customer_puppets").is_empty():
			return [{"action": "interact", "text": tr("PROMPT_END_DAY")}]
		return [{"action": "", "text": tr("PROMPT_WAIT_CUSTOMERS"), "enabled": false}]
	return [{"action": "interact", "text": tr("PROMPT_OPEN_STORE")}]


func do_action(_player: Node, action: String, _part: Variant) -> bool:
	if action == "interact":
		if not Game.store_open and Game.is_after_closing():
			get_tree().call_group("game_world", "end_day")
			return true
		Game.set_store_open(not Game.store_open)
		Sfx.play_at("ui_click", global_transform * (center + Vector3(1.5, 1.5, 0)))
		return true
	return false


func _physics_process(delta: float) -> void:
	var want := false
	var c := global_transform * center
	for n in get_tree().get_nodes_in_group("door_users"):
		var p := (n as Node3D).global_position
		if absf(p.x - c.x) < 1.4 and absf(p.z - c.z) < 1.8:
			want = true
			break
	_open = move_toward(_open, 1.0 if want else 0.0, delta * (1.6 if want else 0.9))
	var a := smoothstep(0.0, 1.0, _open) * deg_to_rad(86.0)
	if _left:
		_left.rotation.y = -a
	if _right:
		_right.rotation.y = a
	if want and not _was_open:
		Sfx.play_at("door_move", c + Vector3.UP, -6.0)
		if Game.store_open:
			Sfx.play_at("door_chime", c + Vector3(0, 2.4, 0.3), -4.0)
	_was_open = want
