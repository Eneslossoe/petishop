class_name PeerAvatar
extends Node3D
## The body of another player in a co-op game: a rigged character that walks or
## idles with the player's movement, and a name tag. On the host it rides on the
## friend's stand-in Player (standalone = false); on a friend's machine it is a
## free node moved by the host's player stream (standalone = true).

var peer_id := 1
var standalone := false
var _avatar: Avatar
var _tag: Label3D
var _target := Vector3.ZERO
var _target_yaw := 0.0
var _have_pose := false
var _last := Vector3.ZERO


func _ready() -> void:
	add_to_group("door_users")
	add_to_group("co_players")
	_avatar = Avatar.new()
	add_child(_avatar)
	var bodies := Avatar.list("humans")
	if not bodies.is_empty():
		# the same friend looks the same on every screen
		_avatar.setup(bodies[(peer_id * 7 + 3) % bodies.size()])
	_avatar.rotation.y = PI          # characters face +z, players look along -z
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.font = preload("res://assets/fonts/Inter_600SemiBold.ttf")
	_tag.font_size = 36
	_tag.pixel_size = 0.0022
	_tag.outline_size = 10
	_tag.outline_modulate = Color(0, 0, 0, 0.75)
	_tag.modulate = Color(0.98, 0.78, 0.45)
	_tag.position = Vector3(0, 2.0, 0)
	_tag.text = tr("COOP_HOST") if peer_id == 1 else tr("COOP_FRIEND")
	_tag.no_depth_test = false
	add_child(_tag)
	_last = global_position
	if _avatar.anim:
		_avatar.play("idle")


func net_pose(pos: Vector3, yaw: float, _pitch: float) -> void:
	_target = pos
	_target_yaw = yaw
	if not _have_pose:
		_have_pose = true
		global_position = pos
		rotation.y = yaw


func _process(delta: float) -> void:
	if standalone and _have_pose:
		var w := 1.0 - exp(-12.0 * delta)
		global_position = global_position.lerp(_target, w)
		rotation.y = lerp_angle(rotation.y, _target_yaw, w)
	elif not standalone:
		# riding on the stand-in: face where the friend looks
		var parent := get_parent() as Node3D
		if parent and parent.has_method("yaw"):
			global_rotation = Vector3(0, parent.yaw(), 0)
	if delta <= 0.0 or _avatar.anim == null:
		return
	var v := (global_position - _last) / delta
	v.y = 0.0
	_last = global_position
	var speed := v.length()
	if speed > 0.25:
		_avatar.play("walk", 0.25, clampf(speed / 1.4, 0.6, 1.8))
	else:
		_avatar.play("idle", 0.3)
