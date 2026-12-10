class_name FpArms
extends Node3D
## The player's own forearms and hands, gripping the side faces of a carried box.
## fp_arms.glb (tools/blender/build_fp_arms.py) holds ArmL / ArmR with their origin on
## the palm, palm facing the box, fingers pointing along the model's +Z. Each arm is
## parented to the held box so the hands stay glued to it while it sways.

const SCENE := "res://assets/characters/fp_arms.glb"

var _holders: Array[Node3D] = []
var _box: Node3D


func _ready() -> void:
	if not ResourceLoader.exists(SCENE):
		return
	var inst := (load(SCENE) as PackedScene).instantiate()
	for side in ["ArmL", "ArmR"]:
		var arm := inst.find_child(side, true, false) as Node3D
		if arm == null:
			continue
		arm.get_parent().remove_child(arm)
		arm.owner = null
		var h := Node3D.new()
		h.name = side
		h.add_child(arm)
		# model fingers +Z -> box forward (-Z); this also brings ArmL to the player's left
		arm.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
		for mi in arm.find_children("*", "MeshInstance3D", true, false) + [arm]:
			if mi is GeometryInstance3D:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.visible = false
		add_child(h)
		_holders.append(h)
	inst.free()


## Off for a co-op friend's stand-in: their body shows instead.
var disabled := false


func available() -> bool:
	return not disabled and _holders.size() == 2


## Grip the box: palms on its left / right faces, high enough to be in view.
func attach(box: ShippingBox) -> void:
	if not available():
		return
	detach()
	_box = box
	var s := box.size
	var grip_y := clampf(s.y - 0.075, s.y * 0.45, s.y)
	var grip_z := s.z * 0.5 - clampf(s.z * 0.4, 0.06, 0.14)
	for i in 2:
		var h := _holders[i]
		var side := -1.0 if i == 0 else 1.0
		h.get_parent().remove_child(h)
		box.add_child(h)
		h.transform = Transform3D(Basis.IDENTITY, Vector3(side * s.x * 0.5, grip_y, grip_z))
		h.visible = true


func detach() -> void:
	for i in range(_holders.size() - 1, -1, -1):
		if not is_instance_valid(_holders[i]):
			_holders.clear()   # freed together with a box: rebuild
			_ready()
			return
	for h in _holders:
		if h.get_parent() != self:
			h.get_parent().remove_child(h)
			add_child(h)
		h.visible = false
	_box = null
