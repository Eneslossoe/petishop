extends Node
## Sound playback: pooled positional one-shots, UI sounds and looping ambience.
## Sounds live in res://assets/audio: recorded CC0 effects (.ogg, tools/audio/fetch_freesound.py)
## and synthesised UI tones (.wav, tools/audio/gen_sfx.py).
## A name without a variant suffix picks a random "<name>_<n>" variant if present.

const DIRS := ["res://assets/audio/%s.ogg", "res://assets/audio/%s.wav"]
const POOL := 24
## Wooden floor zones of the sales floor (x0, z0, x1, z1) for footstep surfaces.
const WOOD_ZONES := [Rect2(0.0, 1.6, 3.4, 10.4), Rect2(12.6, 5.6, 3.4, 6.4)]

var _cache: Dictionary = {}
var _variants: Dictionary = {}
var _pool: Array[AudioStreamPlayer3D] = []
var _ui: AudioStreamPlayer
var _next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.unit_size = 3.0
		p.max_distance = 30.0
		p.attenuation_filter_cutoff_hz = 9000.0
		p.attenuation_filter_db = -12.0
		add_child(p)
		_pool.append(p)
	_ui = AudioStreamPlayer.new()
	_ui.bus = &"UI"
	_ui.max_polyphony = 4
	add_child(_ui)


static func path_of(name: String) -> String:
	for d in DIRS:
		if ResourceLoader.exists(d % name):
			return d % name
	return ""


func get_stream(name: String) -> AudioStream:
	if not _variants.has(name):
		var list: Array[String] = []
		var p := path_of(name)
		if p != "":
			list.append(p)
		else:
			var i := 1
			while path_of("%s_%d" % [name, i]) != "":
				list.append(path_of("%s_%d" % [name, i]))
				i += 1
		_variants[name] = list
	var l: Array = _variants[name]
	if l.is_empty():
		return null
	var pick: String = l[randi() % l.size()]
	if not _cache.has(pick):
		_cache[pick] = load(pick)
	return _cache[pick]


func play_at(name: String, pos: Vector3, volume_db := 0.0, pitch_var := 0.06) -> void:
	var s := get_stream(name)
	if s == null or not is_inside_tree():
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.global_position = pos
	p.play()


func play_ui(name: String, volume_db := 0.0) -> void:
	var s := get_stream(name)
	if s == null:
		return
	_ui.stream = s
	_ui.volume_db = volume_db
	_ui.play()


func footstep(pos: Vector3, landing := false, sprint := false, gain_db := 0.0) -> void:
	var surface := "concrete"
	for r: Rect2 in WOOD_ZONES:
		if r.has_point(Vector2(pos.x, pos.z)):
			surface = "wood"
	play_at("step_" + surface, pos + Vector3.UP * 0.05, (2.0 if landing else (-1.0 if sprint else -4.0)) + gain_db, 0.08)


## Looping stream for ambience emitters.
func loop_stream(name: String) -> AudioStream:
	var p := path_of(name)
	if p == "":
		return null
	var s: AudioStream = load(p).duplicate()
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = w.data.size() / 2
	return s
