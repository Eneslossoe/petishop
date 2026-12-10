class_name Habitat
extends Node3D
## Live-animal enclosure logic for a habitat furniture piece (data/furniture.json
## "habitat" block): the animals living in it, their food / water / cleanliness,
## the player's care actions and, as a member of the "displays" group, the same
## stock API shelves offer customers. One "level" per species that may live here;
## a live animal's SKU is "an_<species id>" (Catalog registers them).
## Child of the Furniture node, so local coordinates are the furniture frame.

const INTERACT_LAYER := 1 << 2
## Share of a full bowl used per game minute with the habitat full (scaled by load).
const DRAIN := {"food": 1.0 / 600.0, "water": 1.0 / 480.0, "clean": 1.0 / 900.0}
const OVERNIGHT := {"food": 0.45, "water": 0.5, "clean": 0.3}

signal changed

var persist_id := ""
var habitat_id := ""
var unit_id := ""
var def: Dictionary = {}
var levels: Array[String] = []         # level index -> species id allowed here
var animals: Array[Animal] = []
var food := 1.0
var water := 1.0
var clean := 1.0
var _fill_nodes := {}                   # "food"/"water" -> Array[Node3D]
var _price_cursor := 0
var _ambient: AudioStreamPlayer3D


static func create(p_habitat_id: String, p_unit_id: String, p_def: Dictionary) -> Habitat:
	var h := Habitat.new()
	h.name = "Habitat"
	h.habitat_id = p_habitat_id
	h.unit_id = p_unit_id
	h.def = p_def
	return h


func _ready() -> void:
	persist_id = "habitat:" + unit_id
	add_to_group("persist")
	add_to_group("displays")
	add_to_group("habitats")
	for sp: Dictionary in Catalog.animal_species():
		if sp.get("habitat", "") == habitat_id:
			levels.append(String(sp.id))
	_make_interaction()
	for kind in ["food", "water"]:
		_fill_nodes[kind] = []
		for n in get_parent().find_children("*_" + kind, "Node3D", true, false):
			_fill_nodes[kind].append(n)
	if def.get("kind", "") == "water":
		_ambient = AudioStreamPlayer3D.new()
		_ambient.stream = Sfx.loop_stream("amb_aquarium")
		_ambient.volume_db = -16.0
		_ambient.unit_size = 1.2
		_ambient.max_distance = 7.0
		_ambient.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
		add_child(_ambient)
		_ambient.position = _centre()
		if _ambient.stream:
			_ambient.play()
	Game.time_changed.connect(_on_minute)
	Game.day_started.connect(_on_new_day)
	Game.price_changed.connect(func(_s, _p): changed.emit())
	_refresh_fill()


# ------------------------------------------------------------------------- geometry
func volume() -> AABB:
	var v: Array = def.get("volume", [-0.2, 0.5, -0.2, 0.2, 0.9, 0.2])
	return AABB(Vector3(v[0], v[1], v[2]), Vector3(v[3] - v[0], v[4] - v[1], v[5] - v[2]))


func _centre() -> Vector3:
	return volume().get_center()


func _make_interaction() -> void:
	var fd := Catalog.furniture_def(habitat_id)
	var sz: Array = fd.get("size", [1, 1, 1])
	var c: Array = fd.get("center", [0, 0, 0])
	var body := StaticBody3D.new()
	body.name = "HabitatTarget"
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	body.set_meta("target", self)
	body.set_meta("part", 0)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(sz[0] + 0.04, sz[1] + 0.02, sz[2] + 0.04)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	body.position = Vector3(c[0], float(sz[1]) * 0.5, c[2])


# ------------------------------------------------------------------------- animals
func used_space() -> int:
	var n := 0
	for a in animals:
		n += int(a.species.get("space", 1))
	return n


func capacity() -> int:
	return int(def.get("capacity", 4))


func count_of(species_id: String) -> int:
	var n := 0
	for a in animals:
		if a.species.id == species_id:
			n += 1
	return n


## Why this species cannot move in ("" = it can).
func refusal(species_id: String) -> String:
	if not levels.has(species_id):
		return "ANIMAL_WRONG_HABITAT"
	var sp := Catalog.animal(species_id)
	if used_space() + int(sp.get("space", 1)) > capacity():
		return "ANIMAL_HABITAT_FULL"
	if sp.has("max_per_habitat") and count_of(species_id) >= int(sp.max_per_habitat):
		return "ANIMAL_HABITAT_FULL"
	for a in animals:
		if a.species.id == species_id:
			continue
		# only community species share (fish, budgies); everything else lives with its own kind
		if not (a.species.get("mix", false) and sp.get("mix", false)):
			return "ANIMAL_HABITAT_OTHER"
	return ""


func add_animal(species_id: String, health := 1.0) -> Animal:
	var a := Animal.create(Catalog.animal(species_id), self, health)
	add_child(a)
	animals.append(a)
	changed.emit()
	return a


func remove_animal(a: Animal) -> void:
	animals.erase(a)
	if is_instance_valid(a):
		a.queue_free()
	changed.emit()


## Bowl / cup positions (local) for animals that walk over to eat or drink.
func feeder(kind: String) -> Variant:
	var p: Array = def.get(kind, [])
	return Vector3(p[0], p[1], p[2]) if p.size() == 3 else null


func perches() -> Array:
	var out := []
	for seg: Array in def.get("perches", []):
		out.append([Vector3(seg[0][0], seg[0][1], seg[0][2]), Vector3(seg[1][0], seg[1][1], seg[1][2])])
	return out


func blocked() -> Array:
	var out := []
	for r: Array in def.get("blocked", []):
		out.append(Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1]))
	return out


# ------------------------------------------------------------------------- care
func has_water() -> bool:
	return def.get("water", []).size() == 3 or def.get("drinker", false)


func _load_factor() -> float:
	if animals.is_empty():
		return 0.0
	return 0.35 + 0.65 * clampf(float(used_space()) / float(capacity()), 0.0, 1.0)


func _on_minute(_m: float) -> void:
	if animals.is_empty() or Net.is_client():
		return
	var k := _load_factor()
	food = maxf(food - DRAIN.food * k, 0.0)
	if has_water():
		water = maxf(water - DRAIN.water * k, 0.0)
	clean = maxf(clean - DRAIN.clean * k, 0.0)
	var ok := food > 0.0 and (water > 0.0 or not has_water()) and clean > 0.15
	for a in animals:
		a.health = clampf(a.health + (0.004 if ok else -0.006), 0.0, 1.0)
	_refresh_fill()


func _on_new_day(_d: int) -> void:
	if animals.is_empty() or Net.is_client():
		return
	var k := _load_factor()
	food = maxf(food - OVERNIGHT.food * k, 0.0)
	if has_water():
		water = maxf(water - OVERNIGHT.water * k, 0.0)
	clean = maxf(clean - OVERNIGHT.clean * k, 0.0)
	_refresh_fill()
	if food < 0.3 or (has_water() and water < 0.3):
		Game.notify.emit(tr("NOTIFY_HABITAT_HUNGRY") % Catalog.furniture_name(habitat_id), "warn")


func _refresh_fill() -> void:
	for n: Node3D in _fill_nodes.get("food", []):
		n.visible = food > 0.03
	for n: Node3D in _fill_nodes.get("water", []):
		n.visible = water > 0.03
	changed.emit()


func accepted_foods() -> Array:
	var out := []
	for id in levels:
		for f in Catalog.animal(id).get("food", []):
			if not out.has(f):
				out.append(f)
	return out


func feed_cost() -> float:
	return float(def.get("feed_cost", 2.0))


## Food from the held open box when it is a matching food, else bought supplies.
func fill_food(player: Node) -> bool:
	var box = player.held if player.get("held") else null
	if box and box.has_method("is_box") and box.is_open and box.count > 0 and accepted_foods().has(box.sku):
		box.take_one()
	else:
		if not Game.can_afford(feed_cost()):
			Game.notify.emit(tr("NOTIFY_NO_MONEY"), "warn")
			return false
		Game.add_money(-feed_cost(), "supplies")
	food = 1.0
	Sfx.play_at("pellets_pour", global_transform * (feeder("food") if feeder("food") != null else _centre()), -6.0)
	for a in animals:
		a.on_fed()
	_refresh_fill()
	Game.report("animal_care")
	return true


func fill_water() -> void:
	water = 1.0
	Sfx.play_at("water_pour", global_transform * (feeder("water") if feeder("water") != null else _centre()), -6.0)
	_refresh_fill()
	Game.report("animal_care")


func do_clean() -> void:
	clean = 1.0
	Sfx.play_at("water_pour" if def.get("kind", "") == "water" else "place_soft", global_transform * _centre(), -8.0)
	changed.emit()
	Game.report("animal_care")


func status_text() -> String:
	var parts := [tr("HAB_FOOD") % int(round(food * 100.0))]
	if has_water():
		parts.append(tr("HAB_WATER") % int(round(water * 100.0)))
	parts.append(tr("HAB_CLEAN") % int(round(clean * 100.0)))
	return "  ·  ".join(parts)


func _species_present() -> Array[String]:
	var out: Array[String] = []
	for a in animals:
		if not out.has(String(a.species.id)):
			out.append(String(a.species.id))
	return out


# ------------------------------------------------------------------------- interaction
func display_name() -> String:
	return Catalog.furniture_name(habitat_id)


func get_prompts(player: Node, _part: Variant) -> Array:
	var out: Array = []
	var present := _species_present()
	if present.is_empty():
		out.append({"action": "", "text": tr("HAB_EMPTY"), "enabled": false, "info": true})
	else:
		var names := []
		for id in present:
			names.append("%s ×%d" % [Catalog.display_name("an_" + id), count_of(id)])
		out.append({"action": "", "text": "%s  ·  %d / %d" % [", ".join(names), used_space(), capacity()], "enabled": false, "info": true})
		out.append({"action": "", "text": status_text() + "  ·  " + _mood_text(), "enabled": false, "info": true})
	var box = player.held if player.get("held") else null
	var from_box: bool = box != null and box.has_method("is_box") and box.is_open and box.count > 0 and accepted_foods().has(box.sku)
	out.append({"action": "primary", "text": tr("HAB_FILL_FOOD_BOX") if from_box else tr("HAB_FILL_FOOD") % UIKit.money(feed_cost()),
		"enabled": food < 0.97})
	if has_water():
		out.append({"action": "alt", "text": tr("HAB_FILL_WATER"), "enabled": water < 0.97})
	out.append({"action": "secondary", "text": tr("HAB_CLEAN_TANK") if def.get("kind", "") == "water" else tr("HAB_CLEAN_CAGE"),
		"enabled": clean < 0.97})
	if not present.is_empty():
		var id: String = present[_price_cursor % present.size()]
		out.append({"action": "interact", "text": tr("PROMPT_SET_PRICE") % ("%s %s" % [Catalog.display_name("an_" + id), UIKit.money(Game.price_of("an_" + id))])})
	return out


func _mood_text() -> String:
	var h := 0.0
	for a in animals:
		h += a.health
	h /= maxf(animals.size(), 1)
	if h > 0.75:
		return tr("HAB_MOOD_GOOD")
	if h > 0.4:
		return tr("HAB_MOOD_OK")
	return tr("HAB_MOOD_BAD")


func do_action(player: Node, action: String, _part: Variant) -> bool:
	match action:
		"primary":
			return fill_food(player)
		"alt":
			if has_water():
				fill_water()
				return true
		"secondary":
			do_clean()
			return true
		"interact":
			var present := _species_present()
			if present.is_empty():
				return false
			var id: String = present[_price_cursor % present.size()]
			_price_cursor += 1
			player.open_price_panel("an_" + id)
			return true
	return false


# ------------------------------------------------------------------------- customer stock API
func find_stock(sku: String) -> Array[int]:
	var out: Array[int] = []
	if not sku.begins_with("an_"):
		return out
	var idx := levels.find(sku.substr(3))
	if idx >= 0 and _sellable(levels[idx]) != null:
		out.append(idx)
	return out


func stocked_skus() -> Dictionary:
	var d := {}
	for a in animals:
		d["an_" + a.species.id] = d.get("an_" + a.species.id, 0) + 1
	return d


func _sellable(species_id: String) -> Animal:
	for a in animals:
		if a.species.id == species_id and a.health >= 0.3:
			return a
	return null


func pick_point(_idx: int) -> Vector3:
	var fd := Catalog.furniture_def(habitat_id)
	var sz: Array = fd.get("size", [1, 1, 1])
	var g := global_transform * Vector3(0, 0, float(sz[2]) * 0.5 + 0.55)
	g.y = global_position.y
	return g


func look_point(_idx: int) -> Vector3:
	return global_transform * _centre()


## A customer takes one animal of this level's species (it leaves in a carrier).
func remove_item(idx: int) -> String:
	if idx < 0 or idx >= levels.size():
		return ""
	var a := _sellable(levels[idx])
	if a == null:
		return ""
	var sku := "an_" + String(a.species.id)
	remove_animal(a)
	return sku


func capacity_for(_idx: int, _sku: String) -> int:
	return 0


func can_accept(_idx: int, _sku: String) -> bool:
	return false


## Healthy, well-kept animals sell more easily (used by Game.buy_chance callers).
func appeal() -> float:
	var h := 0.0
	for a in animals:
		h += a.health
	return (h / maxf(animals.size(), 1)) * (0.7 + 0.3 * clean)


# ------------------------------------------------------------------------- persistence
func save_state() -> Dictionary:
	var list := []
	for a in animals:
		list.append([a.species.id, snappedf(a.health, 0.01)])
	return {"animals": list, "food": snappedf(food, 0.001), "water": snappedf(water, 0.001), "clean": snappedf(clean, 0.001)}


## Co-op mirror: only the animals that came or went change; the rest keep roaming.
func net_apply(d: Dictionary) -> void:
	var want := {}
	var list: Array = d.get("animals", [])
	for e: Array in list:
		want[String(e[0])] = int(want.get(String(e[0]), 0)) + 1
	for a in animals.duplicate():
		var id: String = a.species.id
		if int(want.get(id, 0)) > 0:
			want[id] = int(want[id]) - 1
		else:
			remove_animal(a)
	for id in want:
		for k in int(want[id]):
			if not Catalog.animal(id).is_empty():
				add_animal(id)
	for i in mini(list.size(), animals.size()):
		for a in animals:
			if a.species.id == String(list[i][0]):
				a.health = float(list[i][1])
				break
	food = float(d.get("food", food))
	water = float(d.get("water", water))
	clean = float(d.get("clean", clean))
	_refresh_fill()
	changed.emit()


func load_state(d: Dictionary) -> void:
	for a in animals.duplicate():
		remove_animal(a)
	for e: Array in d.get("animals", []):
		if not Catalog.animal(String(e[0])).is_empty():
			add_animal(String(e[0]), float(e[1]))
	food = float(d.get("food", 1.0))
	water = float(d.get("water", 1.0))
	clean = float(d.get("clean", 1.0))
	_refresh_fill()
