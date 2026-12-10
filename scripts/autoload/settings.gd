extends Node
## Player settings (user://settings.cfg): language, graphics, audio, controls.
## Also owns the input map so key bindings can be rebound and persisted.

signal changed
signal language_changed(code: String)

const PATH := "user://settings.cfg"
const LANGUAGES := ["en", "tr"]
const QUALITY := ["low", "medium", "high", "ultra"]

## action -> default events (keys as Key enum, mouse buttons as negative MouseButton ids)
const DEFAULT_BINDINGS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"crouch": [KEY_CTRL, KEY_C],
	"jump": [KEY_SPACE],
	"interact": [KEY_E],
	"secondary": [KEY_F],
	"primary": [-MOUSE_BUTTON_LEFT],
	"alt": [-MOUSE_BUTTON_RIGHT],
	"drop": [KEY_Q],
	"open_box": [KEY_R],
	"toggle_tasks": [KEY_TAB],
	"build": [KEY_B],
	"pause": [KEY_ESCAPE],
	"quicksave": [KEY_F5],
}

var language := "en"
var mouse_sensitivity := 0.12      # degrees per pixel
var invert_y := false
var fov := 75.0
var head_bob := true
var master_volume := 0.9
var sfx_volume := 0.9
var ambience_volume := 0.7
var music_volume := 0.5
var quality := "high"
var fullscreen := true
var vsync := true
var render_scale := 1.0
var max_fps := 0
var bindings: Dictionary = {}       # action -> Array[int]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	bindings = DEFAULT_BINDINGS.duplicate(true)
	var first_run := not FileAccess.file_exists(PATH)
	load_settings()
	if first_run:
		language = "tr" if OS.get_locale_language() == "tr" else "en"
	_apply_bindings()
	apply()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	language = cfg.get_value("general", "language", language)
	mouse_sensitivity = cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity)
	invert_y = cfg.get_value("controls", "invert_y", invert_y)
	head_bob = cfg.get_value("controls", "head_bob", head_bob)
	fov = cfg.get_value("graphics", "fov", fov)
	quality = cfg.get_value("graphics", "quality", quality)
	fullscreen = cfg.get_value("graphics", "fullscreen", fullscreen)
	vsync = cfg.get_value("graphics", "vsync", vsync)
	render_scale = cfg.get_value("graphics", "render_scale", render_scale)
	max_fps = cfg.get_value("graphics", "max_fps", max_fps)
	master_volume = cfg.get_value("audio", "master", master_volume)
	sfx_volume = cfg.get_value("audio", "sfx", sfx_volume)
	ambience_volume = cfg.get_value("audio", "ambience", ambience_volume)
	music_volume = cfg.get_value("audio", "music", music_volume)
	var saved: Dictionary = cfg.get_value("controls", "bindings", {})
	for a in saved:
		if bindings.has(a):
			bindings[a] = saved[a]


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "language", language)
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "head_bob", head_bob)
	cfg.set_value("controls", "bindings", bindings)
	cfg.set_value("graphics", "fov", fov)
	cfg.set_value("graphics", "quality", quality)
	cfg.set_value("graphics", "fullscreen", fullscreen)
	cfg.set_value("graphics", "vsync", vsync)
	cfg.set_value("graphics", "render_scale", render_scale)
	cfg.set_value("graphics", "max_fps", max_fps)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "ambience", ambience_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.save(PATH)


func set_language(code: String) -> void:
	if code not in LANGUAGES:
		return
	language = code
	TranslationServer.set_locale(code)
	language_changed.emit(code)
	changed.emit()


func apply() -> void:
	TranslationServer.set_locale(language)
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps
	get_viewport().scaling_3d_scale = render_scale
	get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if render_scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	_apply_audio()
	changed.emit()


func _apply_audio() -> void:
	_set_bus("Master", master_volume)
	_set_bus("SFX", sfx_volume)
	_set_bus("Ambience", ambience_volume)
	_set_bus("Music", music_volume)


func _set_bus(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
		AudioServer.set_bus_mute(i, v <= 0.001)


## Rendering features per quality tier; the store scene calls this on its WorldEnvironment.
func apply_environment(env: Environment, gi: VoxelGI = null) -> void:
	var q := QUALITY.find(quality)
	env.ssao_enabled = q >= 1
	env.ssil_enabled = q >= 2
	env.ssr_enabled = q >= 2
	env.glow_enabled = true
	env.sdfgi_enabled = false
	if gi:
		gi.visible = q >= 1
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096, 8192][q], true)
	get_viewport().positional_shadow_atlas_size = [2048, 4096, 8192, 8192][q]
	get_viewport().use_taa = q >= 1
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if q >= 1 else Viewport.MSAA_2X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 0 else Viewport.SCREEN_SPACE_AA_DISABLED


# ------------------------------------------------------------------------- input map
func _apply_bindings() -> void:
	for action in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		for code in bindings[action]:
			InputMap.action_add_event(action, _make_event(int(code)))


func _make_event(code: int) -> InputEvent:
	if code < 0:
		var mb := InputEventMouseButton.new()
		mb.button_index = -code as MouseButton
		return mb
	var k := InputEventKey.new()
	k.physical_keycode = code as Key
	return k


func rebind(action: String, event: InputEvent) -> void:
	var code := 0
	if event is InputEventKey:
		code = (event as InputEventKey).physical_keycode
		if code == 0:
			code = (event as InputEventKey).keycode
	elif event is InputEventMouseButton:
		code = -int((event as InputEventMouseButton).button_index)
	if code == 0:
		return
	var list: Array = bindings.get(action, []).duplicate()
	if list.is_empty():
		list.append(code)
	else:
		list[0] = code
	bindings[action] = list
	_apply_bindings()
	changed.emit()


func reset_bindings() -> void:
	bindings = DEFAULT_BINDINGS.duplicate(true)
	_apply_bindings()
	changed.emit()


## Human-readable label of the first binding of an action ("E", "LMB", "Shift" ...).
func key_label(action: String) -> String:
	var list: Array = bindings.get(action, [])
	if list.is_empty():
		return "-"
	var code := int(list[0])
	if code < 0:
		return {MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB"}.get(-code, "M%d" % -code)
	return OS.get_keycode_string(code as Key)
