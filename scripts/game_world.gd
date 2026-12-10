extends Node3D
## Gameplay scene root: loads the store, bakes navigation, spawns the player, HUD and
## customer director, drives time-of-day lighting / ambience, and applies saves.

const STORE := "res://scenes/store/store.tscn"
const PLANOGRAM := "res://data/planogram.json"

var store: Node3D
var player: Player
var hud: HUD
var director: Node3D
var register: Node
var deliveries: Node
var nav: NavigationRegion3D
var _sky: ShaderMaterial
var _sun: DirectionalLight3D
var _env: Environment
var _night_lights: Array[Light3D] = []
var _store_lights: Array[Light3D] = []
var _street_amb: AudioStreamPlayer3D
var _env_t := 0.0


func _ready() -> void:
	add_to_group("game_world")
	nav = NavigationRegion3D.new()
	nav.name = "Navigation"
	add_child(nav)
	store = (load(STORE) as PackedScene).instantiate()
	nav.add_child(store)
	register = store.find_child("Register", true, false)
	deliveries = store.find_child("Deliveries", true, false)
	_setup_environment()
	_setup_navigation()
	director = load("res://scripts/npc/customer_director.gd").new()
	director.name = "Customers"
	director.store = store
	director.register = register
	add_child(director)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	var spawn := store.find_child("PlayerSpawn", true, false) as Node3D
	player.global_position = spawn.global_position if spawn else Vector3(8, 0.1, 2)
	player.set_view(PI, -0.05)   # face into the store (+z)
	player.add_to_group("door_users")
	hud = HUD.new()
	hud.name = "HUD"
	hud.world = self
	add_child(hud)
	hud.bind_player(player)
	_setup_ambience()
	if SaveSystem.new_game or SaveSystem.pending.is_empty():
		_new_game()
	else:
		_apply_save(SaveSystem.pending)
	SaveSystem.pending = {}
	Game.closing_time.connect(_on_closing_time)
	Game.clock_running = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_environment(true)


func _process(delta: float) -> void:
	_env_t -= delta
	if _env_t <= 0.0:
		_env_t = 0.5
		_update_environment()
	if Input.is_action_just_pressed("quicksave") and not hud.is_panel_open():
		if SaveSystem.save_game():
			Game.notify.emit(tr("NOTIFY_SAVED"), "good")


# ------------------------------------------------------------------------- environment
func _setup_environment() -> void:
	var we := store.find_children("*", "WorldEnvironment", true, false)
	if not we.is_empty():
		_env = (we[0] as WorldEnvironment).environment
		if _env.sky and _env.sky.sky_material is ShaderMaterial:
			_sky = _env.sky.sky_material
	var suns := store.find_children("*", "DirectionalLight3D", true, false)
	if not suns.is_empty():
		_sun = suns[0]
		_sun.set_meta("base", _sun.light_energy)
	for l in get_tree().get_nodes_in_group("night_lights"):
		_night_lights.append(l)
	var gi := store.find_children("*", "VoxelGI", true, false)
	if _env:
		Settings.apply_environment(_env, gi[0] if not gi.is_empty() else null)
	add_to_group("quality_listeners")


func apply_quality() -> void:
	var gi := store.find_children("*", "VoxelGI", true, false)
	if _env:
		Settings.apply_environment(_env, gi[0] if not gi.is_empty() else null)


func _update_environment(_force := false) -> void:
	var night := Game.night_factor()
	if _sky:
		_sky.set_shader_parameter("night_blend", night)
	if _sun:
		_sun.light_energy = lerpf(float(_sun.get_meta("base", 2.2)), 0.0, smoothstep(0.0, 0.7, night))
		_sun.visible = _sun.light_energy > 0.01
		# low evening sun: warmer, lower
		_sun.light_color = Color(1.0, 0.96, 0.9).lerp(Color(1.0, 0.72, 0.48), clampf(night * 2.0, 0.0, 1.0))
	if _env:
		_env.background_energy_multiplier = lerpf(1.0, 0.55, night)
	for l in _night_lights:
		if is_instance_valid(l):
			l.light_energy = smoothstep(0.3, 0.8, night) * float(l.get_meta("night_energy", 6.0))


# ------------------------------------------------------------------------- navigation
func _setup_navigation() -> void:
	var map := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map, 0.1)
	NavigationServer3D.map_set_cell_height(map, 0.1)
	var nm := NavigationMesh.new()
	nm.cell_size = 0.1
	nm.cell_height = 0.1
	nm.agent_radius = 0.3
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.2
	nm.agent_max_slope = 30.0
	nm.region_min_size = 4.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.filter_baking_aabb = AABB(Vector3(-14, -0.5, -5.3), Vector3(44, 3.0, 21.8))
	nav.navigation_mesh = nm
	nav.bake_finished.connect(func(): print("navmesh baked: ", nm.get_polygon_count(), " polys"))
	nav.bake_navigation_mesh(true)


# ------------------------------------------------------------------------- audio
func _setup_ambience() -> void:
	var room := AudioStreamPlayer.new()
	room.stream = Sfx.loop_stream("amb_room")
	room.bus = &"Ambience"
	room.volume_db = -14.0
	room.autoplay = true
	add_child(room)
	_street_amb = AudioStreamPlayer3D.new()
	_street_amb.stream = Sfx.loop_stream("amb_street")
	_street_amb.bus = &"Ambience"
	_street_amb.unit_size = 9.0
	_street_amb.max_db = 0.0
	_street_amb.volume_db = -6.0
	_street_amb.autoplay = true
	_street_amb.position = Vector3(8.0, 2.0, -3.0)
	add_child(_street_amb)
	var aq := AudioStreamPlayer3D.new()
	aq.stream = Sfx.loop_stream("amb_aquarium")
	aq.bus = &"Ambience"
	aq.unit_size = 2.0
	aq.volume_db = -10.0
	aq.autoplay = true
	aq.position = Vector3(0.6, 1.0, 6.5)
	add_child(aq)


# ------------------------------------------------------------------------- game flow
func _on_closing_time() -> void:
	pass


func end_day() -> void:
	if not get_tree().get_nodes_in_group("customers").is_empty():
		Game.notify.emit(tr("PROMPT_WAIT_CUSTOMERS"), "warn")
		return
	Game.set_store_open(false)
	var summary := Game.end_day()
	hud.open_panel("summary", summary)


func start_next_day() -> void:
	Game.start_next_day()
	SaveSystem.save_game()
	Game.notify.emit(tr("NOTIFY_NEW_DAY") % Game.day, "info")


func _new_game() -> void:
	# The store comes partly stocked from the previous owner, with a few cartons in the back.
	var f := FileAccess.open(PLANOGRAM, FileAccess.READ)
	var plan: Dictionary = JSON.parse_string(f.get_as_text()) if f else {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 2207
	for u in get_tree().get_nodes_in_group("displays"):
		var key: String = u.persist_id.get_slice(":", 1)
		var levels: Array = plan.get("units", {}).get(key, [])
		for i in mini(levels.size(), u.levels.size()):
			var sku: String = levels[i]
			if sku == "" or not Catalog.products.has(sku):
				continue
			var cap: int = u.capacity_for(i, sku)
			if cap <= 0:
				continue
			var fill := rng.randf_range(0.25, 0.85)
			if rng.randf() < 0.18:
				fill = 0.0      # a few empty facings to restock
			u.set_stock(i, sku, int(round(cap * fill)))
	if deliveries:
		for b: Array in plan.get("starter_boxes", []):
			deliveries.spawn_box(b[0], int(b[1]))
	Game.notify.emit(tr("NOTIFY_WELCOME"), "info")


func _apply_save(d: Dictionary) -> void:
	var world: Dictionary = d.get("world", {})
	for n in get_tree().get_nodes_in_group("persist"):
		if world.has(n.persist_id):
			n.load_state(world[n.persist_id])
	for s: Dictionary in d.get("dynamic", []):
		if s.get("type", "") == "box":
			var b := ShippingBox.from_state(s)
			add_child(b)
	player.load_state(d.get("player", {}))
