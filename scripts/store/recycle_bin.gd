extends Node3D
## Cardboard recycling: empty cartons are flattened and disposed of here.

const INTERACT_LAYER := 1 << 2


func _ready() -> void:
	add_to_group("recycle_bins")
	# moulded label on the front of the bin (model front = +z)
	var l := Label3D.new()
	l.font = preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
	l.font_size = 96
	l.pixel_size = 0.0009
	l.outline_size = 0
	l.modulate = Color(0.92, 0.94, 0.96)
	l.position = Vector3(0, 0.72, 0.345)
	l.rotation.x = -deg_to_rad(4.5)
	l.double_sided = false
	l.text = tr("BIN_LABEL")
	add_child(l)
	Settings.language_changed.connect(func(_c): l.text = tr("BIN_LABEL"))
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.8, 1.0, 0.7)
	cs.shape = bs
	cs.position.y = 0.5
	body.add_child(cs)
	add_child(body)
	body.set_meta("target", self)
	body.set_meta("part", 0)


func display_name() -> String:
	return tr("RECYCLING_BIN")


func get_prompts(player: Node, _part: Variant) -> Array:
	var box = player.held
	if box == null:
		return [{"action": "", "text": tr("RECYCLING_BIN"), "enabled": false, "info": true}]
	if box.count > 0:
		return [{"action": "", "text": tr("PROMPT_BOX_NOT_EMPTY"), "enabled": false}]
	return [{"action": "interact", "text": tr("PROMPT_RECYCLE_BOX")}]


func do_action(player: Node, action: String, _part: Variant) -> bool:
	if action == "interact" and player.held and player.held.count == 0:
		var b: Node = player.release_held()
		Sfx.play_at("box_flap", global_position)
		Sfx.play_at("bin_lid", global_position + Vector3.UP, -4.0)
		b.queue_free()
		Game.report("recycle")
		return true
	return false
