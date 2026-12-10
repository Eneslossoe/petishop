class_name CustomerPuppet
extends Node3D
## A customer as a co-op friend sees it: the same character, moved and animated by
## the host's stream. No navigation or shopping logic runs here.

var _avatar: Avatar
var _bubble: Label3D
var _target := Vector3.ZERO
var _target_yaw := 0.0
var _clip := ""


func setup(path: String) -> void:
	_avatar = Avatar.new()
	add_child(_avatar)
	_avatar.setup(path)


func _ready() -> void:
	add_to_group("door_users")
	add_to_group("customer_puppets")
	_bubble = Label3D.new()
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.font = preload("res://assets/fonts/Inter_600SemiBold.ttf")
	_bubble.font_size = 40
	_bubble.pixel_size = 0.0022
	_bubble.outline_size = 10
	_bubble.outline_modulate = Color(0, 0, 0, 0.75)
	_bubble.modulate = Color(0.96, 0.95, 0.92)
	_bubble.position = Vector3(0, 2.05, 0)
	_bubble.visible = false
	add_child(_bubble)
	_target = global_position


func net_update(pos: Vector3, yaw: float, clip: String, speed: float, bubble: String) -> void:
	_target = pos
	_target_yaw = yaw
	if clip != "" and _avatar and _avatar.anim and _avatar.anim.has_animation(clip):
		if clip != _clip or not _avatar.anim.is_playing():
			_clip = clip
			_avatar.anim.play(clip, 0.25)
		_avatar.anim.speed_scale = speed
	_bubble.visible = bubble != ""
	if bubble != "":
		_bubble.text = bubble


func _process(delta: float) -> void:
	var w := 1.0 - exp(-12.0 * delta)
	if global_position.distance_to(_target) > 4.0:
		global_position = _target
	else:
		global_position = global_position.lerp(_target, w)
	rotation.y = lerp_angle(rotation.y, _target_yaw, w)
