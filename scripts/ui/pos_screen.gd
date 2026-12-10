extends Control
## The POS monitor's screen (rendered into a SubViewport on the counter monitor).

var register: Node
var _font: Font = preload("res://assets/fonts/Inter_500Medium.ttf")
var _bold: Font = preload("res://assets/fonts/Inter_700Bold.ttf")
var _mono: Font = preload("res://assets/fonts/JetBrainsMono_500Medium.ttf")
var _cond: Font = preload("res://assets/fonts/BarlowCondensed_700Bold.ttf")
var _mark: Texture2D = load("res://assets/ui/logo_mark.png")

const BG := Color(0.075, 0.08, 0.09)
const PANEL := Color(0.11, 0.12, 0.135)
const TEXT := Color(0.9, 0.91, 0.92)
const DIM := Color(0.55, 0.57, 0.6)
const ACCENT := Color(0.93, 0.55, 0.2)


func _ready() -> void:
	size = Vector2(640, 400)
	register.pos_changed.connect(queue_redraw)
	Game.time_changed.connect(func(_m): queue_redraw())
	Settings.language_changed.connect(func(_c): queue_redraw())


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	draw_rect(Rect2(0, 0, 640, 44), PANEL)
	draw_texture_rect(_mark, Rect2(12, 6, 32, 32), false)
	draw_string(_cond, Vector2(50, 31), "PETISHOP", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, ACCENT)
	draw_string(_font, Vector2(162, 29), tr("POS_TERMINAL"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, DIM)
	draw_string(_mono, Vector2(560, 29), Game.clock_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, TEXT)
	var r = register
	if not r.is_serving():
		draw_string(_bold, Vector2(0, 190), tr("POS_READY"), HORIZONTAL_ALIGNMENT_CENTER, 640, 30, TEXT)
		draw_string(_font, Vector2(0, 228), tr("POS_READY_HINT"), HORIZONTAL_ALIGNMENT_CENTER, 640, 16, DIM)
		var q: int = r.queue_size()
		if q > 0:
			draw_string(_font, Vector2(0, 360), tr("POS_QUEUE") % q, HORIZONTAL_ALIGNMENT_CENTER, 640, 16, ACCENT)
		return
	# receipt
	var y := 78.0
	draw_string(_font, Vector2(24, y), tr("POS_ITEM"), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, DIM)
	draw_string(_font, Vector2(360, y), tr("POS_QTY"), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, DIM)
	draw_string(_font, Vector2(470, y), tr("POS_AMOUNT"), HORIZONTAL_ALIGNMENT_RIGHT, 140, 14, DIM)
	y += 10
	draw_line(Vector2(24, y), Vector2(616, y), Color(1, 1, 1, 0.08), 1.0)
	var rows := 0
	for sku in r.scanned:
		y += 28
		if rows >= 7:
			draw_string(_font, Vector2(24, y), "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, DIM)
			break
		var n: int = r.scanned[sku]
		draw_string(_font, Vector2(24, y), Catalog.display_name(sku), HORIZONTAL_ALIGNMENT_LEFT, 320, 16, TEXT)
		draw_string(_mono, Vector2(360, y), "×%d" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, TEXT)
		draw_string(_mono, Vector2(470, y), "$%.2f" % (Game.price_of(sku) * n), HORIZONTAL_ALIGNMENT_RIGHT, 140, 16, TEXT)
		rows += 1
	draw_rect(Rect2(0, 318, 640, 82), PANEL)
	draw_string(_font, Vector2(24, 350), tr("POS_TOTAL"), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, DIM)
	draw_string(_bold, Vector2(380, 356), "$%.2f" % r.total, HORIZONTAL_ALIGNMENT_RIGHT, 236, 34, TEXT)
	var status := ""
	match r.phase:
		r.Phase.UNLOADING, r.Phase.SCANNING:
			status = tr("POS_SCANNING")
		r.Phase.AWAIT_CARD:
			status = tr("POS_AWAIT_CARD")
		r.Phase.AWAIT_CASH:
			status = tr("POS_AWAIT_CASH") % [r.cash_given, r.change_due()]
	draw_string(_font, Vector2(24, 384), status, HORIZONTAL_ALIGNMENT_LEFT, 600, 15, ACCENT)
