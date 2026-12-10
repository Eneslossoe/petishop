extends Node3D
## Gameplay scene root: loads the store, bakes navigation, spawns the player, HUD and
## customer director, drives time-of-day lighting / ambience, and applies saves.

const STORE := "res://scenes/store/store.tscn"

var store: Node3D
var player: Player
var hud: HUD
var director: Node3D
var deliveries: Node
var furniture_root: Node3D
var nav: NavigationRegion3D
var _sky: ShaderMaterial
var _sun: DirectionalLight3D
var _env: Environment
var _night_lights: Array[Light3D] = []
var _store_lights: Array[Light3D] = []
var _street_amb: AudioStreamPlayer3D
var _env_t := 0.0
var _sky_night := -1.0
var _sky_ms := -100000
var _autosave_t := 0.0
const AUTOSAVE_EVERY := 90.0   # real seconds: "Continue" always has a recent save


func _ready() -> void:
	add_to_group("game_world")
	nav = NavigationRegion3D.new()
	nav.name = "Navigation"
	add_child(nav)
	store = (load(STORE) as PackedScene).instantiate()
	nav.add_child(store)
	deliveries = store.find_child("Deliveries", true, false)
	furniture_root = Node3D.new()
	furniture_root.name = "Furniture"
	store.add_child(furniture_root)
	_add_sign_emblem()
	_setup_environment()
	_setup_navigation()
	director = load("res://scripts/npc/customer_director.gd").new()
	director.name = "Customers"
	director.store = store
	add_child(director)
	if Net.is_client():
		director.process_mode = Node.PROCESS_MODE_DISABLED   # the host's customers are mirrored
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
	Settings.capture_mouse(true)
	_update_environment(true)
	Net.world_ready(self)


## The storefront sign carries the brand emblem beside its letters; the pair is
## re-centred on the fascia.
func _add_sign_emblem() -> void:
	var letters := store.find_child("sign_letters", true, false) as MeshInstance3D
	if letters == null:
		return
	var box := letters.global_transform * letters.get_aabb()
	var h := box.size.y * 1.08
	var gap := h * 0.32
	var shift := (h + gap) * 0.5
	# the sign faces the street (-z): seen from there, +x is on the left
	letters.global_position.x -= shift
	var s := Sprite3D.new()
	s.name = "SignEmblem"
	s.texture = load("res://assets/ui/logo_mark.png")
	s.pixel_size = h / float(s.texture.get_height())
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	store.add_child(s)
	s.global_position = Vector3(box.end.x - shift + gap + h * 0.5, box.get_center().y, box.position.z - 0.004)
	s.rotation.y = PI


func _process(delta: float) -> void:
	_env_t -= delta
	if _env_t <= 0.0:
		_env_t = 0.5
		_update_environment()
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_EVERY and not get_tree().paused and player.held == null:
		_autosave_t = 0.0
		SaveSystem.save_game()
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
	add_to_group("quality_listeners")
	apply_quality()


func apply_quality() -> void:
	var gi := store.find_children("*", "VoxelGI", true, false)
	if _env:
		Settings.apply_environment(_env, gi[0] if not gi.is_empty() else null)
	Settings.apply_light_shadows(store.find_children("*", "Light3D", true, false))


func _update_environment(_force := false) -> void:
	var night := Game.night_factor()
	RenderingServer.global_shader_parameter_set("night_factor", night)
	# sky params change the radiance map: push them only when they moved enough
	var now := Time.get_ticks_msec()
	if _sky and (_force or absf(night - _sky_night) > 0.004 or now - _sky_ms > 3000):
		_sky.set_shader_parameter("night_blend", night)
		_sky.set_shader_parameter("sky_time", now * 0.001)
		_sky_night = night
		_sky_ms = now
	if _sun:
		_sun.light_energy = lerpf(float(_sun.get_meta("base", 2.2)), 0.0, smoothstep(0.0, 0.7, night))
		_sun.visible = _sun.light_energy > 0.01
		# low evening sun: warmer, lower
		_sun.light_color = Color(1.0, 0.96, 0.9).lerp(Color(1.0, 0.72, 0.48), clampf(night * 2.0, 0.0, 1.0))
	if _env:
		_env.background_energy_multiplier = lerpf(1.0, 0.55, night)
		_env.fog_light_color = Color(0.66, 0.74, 0.84).lerp(Color(0.07, 0.065, 0.075), smoothstep(0.0, 0.8, night))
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
	nav.bake_finished.connect(_on_bake_finished)
	nav.bake_navigation_mesh(true)


var _rebake_pending := false


func _on_bake_finished() -> void:
	print("navmesh baked: ", nav.navigation_mesh.get_polygon_count(), " polys")
	if _rebake_pending:
		_rebake_pending = false
		nav.bake_navigation_mesh(true)


## Furniture was placed, moved or removed: customers need a fresh navmesh.
func rebake_navigation() -> void:
	if nav.is_baking():
		_rebake_pending = true
	else:
		nav.bake_navigation_mesh(true)


func add_furniture(f: Furniture, xf: Transform3D) -> void:
	furniture_root.add_child(f)
	f.global_transform = xf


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
	if Net.is_client():
		return      # the host ends the day (the store sign runs there)
	if not get_tree().get_nodes_in_group("customers").is_empty():
		Game.notify.emit(tr("PROMPT_WAIT_CUSTOMERS"), "warn")
		return
	Game.set_store_open(false)
	var summary := Game.end_day()
	hud.open_panel("summary", summary)


func start_next_day() -> void:
	if Net.is_client():
		Net.send_next_day()
		return
	Game.day_over = false
	Game.start_next_day()
	SaveSystem.save_game()
	Game.notify.emit(tr("NOTIFY_NEW_DAY") % Game.day, "info")


func _new_game() -> void:
	# An empty shop: everything is bought with the starting capital at the office computer.
	Game.notify.emit(tr("NOTIFY_WELCOME"), "info")


## Places a piece of furniture from a layout/save entry {id, uid, pos: [x, z], rot}.
func spawn_furniture(e: Dictionary) -> Furniture:
	var f := Furniture.from_entry(e)
	if f:
		furniture_root.add_child(f)
	return f


func _apply_save(d: Dictionary) -> void:
	var dyn: Array = d.get("dynamic", [])
	for s: Dictionary in dyn:
		if s.get("type", "") == "furniture":
			spawn_furniture(s)
	var world: Dictionary = d.get("world", {})
	for n in get_tree().get_nodes_in_group("persist"):
		if world.has(n.persist_id):
			n.load_state(world[n.persist_id])
	for s: Dictionary in dyn:
		if s.get("type", "") == "box":
			var b := ShippingBox.from_state(s)
			add_child(b)
	player.load_state(d.get("player", {}))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		SaveSystem.save_game()
