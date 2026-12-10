extends Node3D
## Spawns delivered cartons on the storeroom floor (DeliveryZone marker) when an
## order arrives, stacking them on a small grid so they never interpenetrate.

const COLS := 4
const SPACING := Vector2(0.72, 0.6)

var _slot := 0


func _ready() -> void:
	Game.delivery_arrived.connect(_on_delivery)


func zone_origin() -> Vector3:
	var m := get_parent().get_node_or_null("DeliveryZone") as Node3D
	return m.global_position if m else global_position


func _on_delivery(order: Dictionary) -> void:
	var i := 0
	for l: Dictionary in order.get("lines", []):
		for k in int(l.boxes):
			spawn_box(l.sku, Catalog.per_box(l.sku), i * 0.12)
			i += 1
	Sfx.play_at("box_drop", zone_origin(), 4.0)


func spawn_box(sku: String, count: int, delay := 0.0) -> ShippingBox:
	var b := ShippingBox.create(sku, count)
	var col := _slot % COLS
	var row := (_slot / COLS) % 3
	var layer := _slot / (COLS * 3)
	_slot += 1
	var o := zone_origin()
	# grid runs along +x from the marker, rows toward the sales floor (-z)
	b.position = o + Vector3(col * SPACING.x - (COLS - 1) * SPACING.x * 0.5, 0.02 + layer * 0.5, -row * SPACING.y)
	b.rotation.y = randf_range(-0.08, 0.08)
	get_tree().current_scene.add_child(b)
	if delay > 0.0:
		b.freeze = true
		get_tree().create_timer(delay).timeout.connect(func(): if is_instance_valid(b): b.freeze = false)
	return b


## Free slots for the next delivery once the floor has been cleared.
func _process(_d: float) -> void:
	if _slot > 0 and Engine.get_process_frames() % 120 == 0:
		var o := zone_origin()
		for b in get_tree().get_nodes_in_group("boxes"):
			if (b as Node3D).global_position.distance_to(o) < 2.0:
				return
		_slot = 0
