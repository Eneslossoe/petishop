extends Node
## Save slots in user://saves/slot_<n>.json.
## A save holds Game.to_dict() plus the state of every node in the "persist" group
## (keyed by its persist_id), and the list of dynamic objects (delivery boxes...).

signal saved(slot: int)

const DIR := "user://saves"
const SLOTS := 5
const VERSION := 2

var current_slot := 0
var pending: Dictionary = {}     # data to apply when the game world is ready
var new_game := true


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


func slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [DIR, slot]


func has_slot(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))


func slot_meta(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {}
	var d := _read(slot)
	return d.get("meta", {})


func latest_slot() -> int:
	var best := -1
	var best_t := 0
	for s in SLOTS:
		if has_slot(s):
			var t := FileAccess.get_modified_time(slot_path(s))
			if t > best_t:
				best_t = t
				best = s
	return best


func first_free_slot() -> int:
	for s in SLOTS:
		if not has_slot(s):
			return s
	# all used: overwrite the oldest
	var oldest := 0
	var oldest_t := 1 << 62
	for s in SLOTS:
		var t := FileAccess.get_modified_time(slot_path(s))
		if t < oldest_t:
			oldest_t = t
			oldest = s
	return oldest


func start_new_game(slot: int) -> void:
	current_slot = slot
	new_game = true
	pending = {}
	Game.reset()


func prepare_load(slot: int) -> bool:
	var d := _read(slot)
	if d.is_empty():
		return false
	current_slot = slot
	new_game = false
	pending = d
	Game.from_dict(d.get("game", {}))
	return true


func delete_slot(slot: int) -> void:
	if has_slot(slot):
		DirAccess.remove_absolute(slot_path(slot))


## A co-op friend starts from the host's world as it is right now.
func prepare_snapshot(data: Dictionary) -> void:
	new_game = false
	pending = data
	Game.from_dict(data.get("game", {}))


func save_game(slot := -1) -> bool:
	if Net.is_client():
		return false      # the host keeps the save
	if slot >= 0:
		current_slot = slot
	var data := snapshot()
	var f := FileAccess.open(slot_path(current_slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	saved.emit(current_slot)
	return true


## Everything a save holds, as a dictionary.
func snapshot() -> Dictionary:
	var tree := get_tree()
	var world := {}
	for n in tree.get_nodes_in_group("persist"):
		if n.has_method("save_state") and n.get("persist_id"):
			world[n.persist_id] = n.save_state()
	var dynamic: Array = []
	for n in tree.get_nodes_in_group("persist_dynamic"):
		if n.has_method("save_state"):
			dynamic.append(n.save_state())
	var player: Node3D = tree.get_first_node_in_group("player")
	var data := {
		"meta": {"version": VERSION, "day": Game.day, "time": Game.clock_text(), "money": Game.money,
			"saved_at": Time.get_datetime_string_from_system(false, true)},
		"game": Game.to_dict(),
		"world": world,
		"dynamic": dynamic,
		"player": player.save_state() if player and player.has_method("save_state") else {},
	}
	return data


func _read(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {}
	var f := FileAccess.open(slot_path(slot), FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}
