extends Node3D
## Back-office computer on the storeroom desk: the always-available entry point to the
## store management software (suppliers, furniture, prices, stock, finances).
## Its monitor shows a live desktop rendered through a SubViewport.

const INTERACT_LAYER := 1 << 2

var _vp: SubViewport
var _ui: Control
var _money: Label
var _clock: Label
var _info: Label


func _ready() -> void:
	var src: Node = (load("res://assets/models/fixtures/pos_set.glb") as PackedScene).instantiate()
	var screen: MeshInstance3D = null
	for piece in ["pos_monitor", "pos_screen"]:
		var mi := src.find_child(piece, true, false) as MeshInstance3D
		if mi == null:
			continue
		var n := MeshInstance3D.new()
		n.name = String(piece).capitalize().replace(" ", "")
		n.mesh = mi.mesh
		add_child(n)
		if piece == "pos_screen":
			screen = n
	src.free()
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.56, 0.42, 0.14)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	body.position = Vector3(0, 0.3, 0)
	body.set_meta("target", self)
	body.set_meta("part", "pc")
	if screen:
		_make_screen(screen)


func display_name() -> String:
	return tr("OFFICE_PC_NAME")


func get_prompts(_player: Node, _part: Variant) -> Array:
	return [{"action": "interact", "text": tr("PROMPT_USE_COMPUTER")}]


func do_action(player: Node, action: String, _part: Variant) -> bool:
	if action != "interact":
		return false
	player.open_panel("computer", null)
	return true


# ------------------------------------------------------------------------- desktop
func _make_screen(screen: MeshInstance3D) -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(640, 400)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_vp)
	_ui = Control.new()
	_ui.size = Vector2(640, 400)
	_vp.add_child(_ui)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.06, 0.068)
	bg.size = Vector2(640, 400)
	_ui.add_child(bg)
	var bar := ColorRect.new()
	bar.color = Color(0.09, 0.095, 0.105)
	bar.size = Vector2(640, 52)
	_ui.add_child(bar)
	var logo := UIKit.label("PETISHOP", 30, UIKit.ACCENT, UIKit.F_COND_B)
	logo.position = Vector2(22, 7)
	_ui.add_child(logo)
	var sub := UIKit.label("Store Manager", 18, UIKit.DIM, UIKit.F_SEMI)
	sub.position = Vector2(150, 15)
	_ui.add_child(sub)
	_clock = UIKit.label("", 20, UIKit.TEXT, UIKit.F_MONO)
	_clock.position = Vector2(540, 13)
	_ui.add_child(_clock)
	_money = UIKit.label("", 40, UIKit.TEXT, UIKit.F_SEMI)
	_money.position = Vector2(22, 86)
	_ui.add_child(_money)
	_info = UIKit.label("", 19, UIKit.DIM)
	_info.position = Vector2(22, 160)
	_ui.add_child(_info)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission_texture = _vp.get_texture()
	m.emission_energy_multiplier = 1.1
	m.roughness = 0.12
	m.metallic_specular = 0.6
	screen.material_override = m
	Game.time_changed.connect(func(_m): _refresh())
	Game.money_changed.connect(func(_v, _d): _refresh())
	Game.furniture_changed.connect(_refresh)
	Settings.language_changed.connect(func(_c): _refresh())
	_refresh()


func _refresh() -> void:
	if _vp == null:
		return
	_clock.text = Game.clock_text()
	_money.text = UIKit.money(Game.money)
	var lines := PackedStringArray()
	lines.append(tr("PC_SCREEN_DAY") % Game.day)
	lines.append(tr("PC_SCREEN_DELIVERIES") % Game.pending_orders.size())
	var owned := 0
	for k in Game.furniture_owned:
		owned += int(Game.furniture_owned[k])
	if owned > 0:
		lines.append(tr("PC_SCREEN_FURNITURE") % owned)
	_info.text = "\n".join(lines)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
