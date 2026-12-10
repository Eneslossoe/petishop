extends Node3D
## Double-acting swing door (sales floor <-> storeroom). The leaf is solid while
## closed and swings away from whoever walks up to it, so it never pushes the
## player back. Works the same with the touch stick and the keyboard.

@export var leaf_name := "backdoor_leaf"
## Hinge position and the leaf's width / height (store coordinates).
@export var hinge := Vector3(13.41, 0.0, 12.1)
@export var width := 1.18
@export var height := 2.18
@export var reach := 1.5

var _leaf: Node3D
var _pivot: Node3D
var _body: AnimatableBody3D
var _cs: CollisionShape3D
var _open := 0.0          # -1 .. 1 (sign = swing side)
var _target := 0.0
var _was := false


func _ready() -> void:
	add_to_group("doors")
	_leaf = get_parent().find_child(leaf_name, true, false) as Node3D
	if _leaf == null:
		push_warning("swing_door: leaf %s not found" % leaf_name)
		return
	# solid leaf: an animatable body that follows the leaf (moves the player out of
	# its way smoothly instead of teleporting through it). It is a sibling, not a
	# child, of the leaf: an AnimatableBody only syncs its own local transform, so
	# parented to the rotating leaf its collision would stay shut.
	_body = AnimatableBody3D.new()
	_body.name = "LeafBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	_body.sync_to_physics = true
	var cs := CollisionShape3D.new()
	_cs = cs
	var bs := BoxShape3D.new()
	bs.size = Vector3(width, height, 0.06)
	cs.shape = bs
	cs.position = Vector3(width * 0.5, height * 0.5, 0.0)
	_body.add_child(cs)
	add_child(_body)
	_body.top_level = true
	_body.global_transform = _leaf.global_transform


func _physics_process(delta: float) -> void:
	if _leaf == null:
		return
	var c := hinge + Vector3(width * 0.5, 0, 0)
	var want := 0.0
	for n in get_tree().get_nodes_in_group("player") + get_tree().get_nodes_in_group("co_players"):
		var p := (n as Node3D).global_position
		var d := p - c
		if absf(d.x) < width * 0.5 + 0.45 and absf(d.z) < reach:
			# open away from the person: standing on the sales floor (z < c) -> swing +z
			want = 1.0 if d.z < 0.0 else -1.0
			if _target != 0.0 and signf(_target) != signf(want) and absf(_open) > 0.15:
				want = _target   # already swinging the other way: keep it until clear
			break
	_target = want
	var speed := 2.4 if absf(want) > absf(_open) else 1.3
	_open = move_toward(_open, _target, delta * speed)
	_leaf.rotation.y = -smoothstep(0.0, 1.0, absf(_open)) * deg_to_rad(95.0) * signf(_open)
	_body.global_transform = _leaf.global_transform
	# solid only at rest (shut or wide open): a swinging leaf never shoves anyone
	_cs.disabled = absf(_open) > 0.04 and absf(_open) < 0.97
	var moving := absf(_target) > 0.0
	if moving and not _was:
		Sfx.play_at("door_move", c + Vector3.UP, -8.0)
	_was = moving
