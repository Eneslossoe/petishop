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
var touch_mode := "auto"           # auto (on phones/tablets) / on / off
var touch_look_sensitivity := 0.16 # degrees per screen pixel
var ui_scale := 0.0                # 0 = automatic (larger on phones)
var bindings: Dictionary = {}       # action -> Array[int]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	bindings = DEFAULT_BINDINGS.duplicate(true)
	var first_run := not FileAccess.file_exists(PATH)
	if first_run and is_mobile():
		quality = "medium"
		render_scale = 0.8
		max_fps = 60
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
	touch_mode = cfg.get_value("controls", "touch_mode", touch_mode)
	touch_look_sensitivity = cfg.get_value("controls", "touch_look_sensitivity", touch_look_sensitivity)
	ui_scale = cfg.get_value("graphics", "ui_scale", ui_scale)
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
	cfg.set_value("controls", "touch_mode", touch_mode)
	cfg.set_value("controls", "touch_look_sensitivity", touch_look_sensitivity)
	cfg.set_value("graphics", "ui_scale", ui_scale)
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


# ------------------------------------------------------------------------- platform
func is_mobile() -> bool:
	return OS.has_feature("mobile")


## Touch controls (virtual stick, drag-to-look, tap prompts) instead of mouse & keyboard.
func touch_active() -> bool:
	return touch_mode == "on" or (touch_mode == "auto" and is_mobile())


func set_touch_mode(m: String) -> void:
	touch_mode = m
	_apply_bindings()
	changed.emit()


func is_mobile_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() != "forward_plus"


func effective_ui_scale() -> float:
	if ui_scale > 0.0:
		return ui_scale
	if not is_mobile():
		return 1.0
	# Phones: the UI is laid out for 1080p with ~16 px body text and the canvas stretch
	# already scales it by the window size, so pick the extra factor that puts body
	# text at about 11 sp on this screen, keeping at least 600 px of logical height.
	var win := Vector2(DisplayServer.window_get_size())
	var stretch := minf(win.x / 1920.0, win.y / 1080.0)
	var dpi := float(DisplayServer.screen_get_dpi())
	if dpi <= 0.0 or stretch <= 0.0:
		return 1.5
	var s := (11.0 * dpi / 160.0) / (16.0 * stretch)
	s = minf(s, win.y / (stretch * 600.0))
	return clampf(s, 1.0, 2.0)


## Mouse capture is a desktop concept; touch play never captures.
func capture_mouse(on: bool) -> void:
	if touch_active():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func apply() -> void:
	TranslationServer.set_locale(language)
	if is_inside_tree() and get_window():
		get_window().content_scale_factor = effective_ui_scale()
	if DisplayServer.get_name() != "headless" and not is_mobile():
		var mode := DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	elif is_mobile() and DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
		# Android: fullscreen = immersive (status and navigation bars hidden)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	Engine.max_fps = max_fps
	get_viewport().scaling_3d_scale = render_scale
	var upscale := Viewport.SCALING_3D_MODE_FSR if is_mobile_renderer() else Viewport.SCALING_3D_MODE_FSR2
	get_viewport().scaling_3d_mode = upscale if render_scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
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
	var mobile := is_mobile_renderer()
	env.ssao_enabled = q >= 1 and not mobile
	env.ssil_enabled = q >= 2 and not mobile
	env.ssr_enabled = q >= 2 and not mobile
	env.glow_enabled = q >= 1 or not mobile
	env.sdfgi_enabled = false
	if gi:
		gi.visible = q >= 1 and not mobile
	if mobile:
		RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048, 4096][q], true)
		get_viewport().positional_shadow_atlas_size = [1024, 2048, 2048, 4096][q]
		get_viewport().use_taa = false
		get_viewport().msaa_3d = Viewport.MSAA_2X if q >= 2 else Viewport.MSAA_DISABLED
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q < 2 else Viewport.SCREEN_SPACE_AA_DISABLED
		return
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096, 8192][q], true)
	get_viewport().positional_shadow_atlas_size = [2048, 4096, 8192, 8192][q]
	get_viewport().use_taa = q >= 1
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED if q >= 1 else Viewport.MSAA_2X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 0 else Viewport.SCREEN_SPACE_AA_DISABLED


## Positional (spot / omni) shadows are the most expensive part of the lit store:
## low keeps none, medium keeps half (every other light), high and ultra keep all.
func apply_light_shadows(lights: Array) -> void:
	var q := QUALITY.find(quality)
	var i := 0
	for l in lights:
		var light := l as Light3D
		if light == null or light is DirectionalLight3D:
			continue
		if not light.has_meta("shadow_default"):
			light.set_meta("shadow_default", light.shadow_enabled)
		var want: bool = light.get_meta("shadow_default")
		if want:
			light.shadow_enabled = q >= 2 or (q == 1 and i % 2 == 0)
			i += 1


# ------------------------------------------------------------------------- input map
func _apply_bindings() -> void:
	var touch := touch_active()
	for action in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		for code in bindings[action]:
			# touch taps arrive as emulated left clicks: never let them fire "primary"/"alt"
			if touch and int(code) < 0:
				continue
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
