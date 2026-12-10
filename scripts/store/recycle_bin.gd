extends Node3D
## Cardboard recycling: empty cartons are flattened and disposed of here.

const INTERACT_LAYER := 1 << 2


func _ready() -> void:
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
		b.queue_free()
		Game.report("recycle")
		return true
	return false
