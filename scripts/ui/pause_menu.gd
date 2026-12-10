extends Control
## Esc menu: resume, save, settings, main menu, quit.

signal closed

var _hud: Node
var _box: Control


func setup(hud: Node, _data: Variant) -> void:
	_hud = hud
	_build()


func _build() -> void:
	for c in get_children():
		c.queue_free()
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.025, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var p := UIKit.panel(30)
	p.custom_minimum_size = Vector2(420, 0)
	p.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	p.position = Vector2(120, -260)
	root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var logo := UIKit.logo(84)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(logo)
	v.add_child(UIKit.label(tr("HUD_DAY") % Game.day + "  ·  " + Game.clock_text() + "  ·  " + UIKit.money(Game.money), 16, UIKit.DIM))
	if Net.is_host():
		v.add_child(UIKit.label(tr("PAUSE_COOP_CODE") % Net.code, 18, UIKit.ACCENT, UIKit.F_SEMI))
		v.add_child(UIKit.label(tr("PAUSE_COOP_HINT"), 14, UIKit.FAINT))
	elif Net.is_client():
		v.add_child(UIKit.label(tr("PAUSE_COOP_GUEST"), 14, UIKit.FAINT))
	v.add_child(UIKit.spacer(10))
	var items := [["PAUSE_RESUME", _resume, true], ["PAUSE_SAVE", _save, false], ["PAUSE_SETTINGS", _settings, false],
			["PAUSE_MAIN_MENU", _main_menu, false], ["PAUSE_QUIT", _quit, false]]
	if Net.is_client():
		items.remove_at(1)      # the host keeps the save
	for item in items:
		var b := UIKit.button(tr(item[0]), item[2])
		b.custom_minimum_size.y = 50
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(item[1])
		v.add_child(b)
		if item[0] == "PAUSE_RESUME":
			b.grab_focus.call_deferred()
	_box = v


func on_escape() -> void:
	if get_node_or_null("Settings"):
		get_node("Settings").on_escape()
		return
	_resume()


func _resume() -> void:
	closed.emit()


func _save() -> void:
	if SaveSystem.save_game():
		Game.notify.emit(tr("NOTIFY_SAVED"), "good")
	_resume()


func _settings() -> void:
	var s: Control = load("res://scripts/ui/settings_panel.gd").new()
	s.name = "Settings"
	s.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(s)
	s.build()
	s.closed.connect(func():
		s.queue_free()
		_build())


func _main_menu() -> void:
	SaveSystem.save_game()
	Net.leave()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.clock_running = false
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _quit() -> void:
	SaveSystem.save_game()
	Net.leave()
	get_tree().quit()
