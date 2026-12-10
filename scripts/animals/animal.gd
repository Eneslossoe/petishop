class_name Animal
extends Node3D
## One live animal in a Habitat (data/animals.json species). Loads its model
## (assets/characters/animals/<id>.glb, facing +z, origin at the feet), plays its
## clips and moves inside the habitat by its species' behaviour:
##   swim    - fish cruise through the water volume (tetras school), rise to food
##   perch   - birds sit on perches, hop between them, visit the seed cup
##   scurry / hop / walk / crawl / slither - ground animals wander the floor between
##             pauses (rabbits hop; snakes and spiders rarely move) and visit the bowl
## Coordinates are the habitat's local frame (the furniture's).

const MODEL := "res://assets/characters/animals/%s.glb"
const HUE_SHADER := preload("res://shaders/hue_shift.gdshader")
const SPEED := {"swim": 1.3, "scurry": 1.2, "hop": 1.4, "walk": 0.9, "crawl": 0.25, "slither": 0.12}
const VOICE_GAP := {"budgie": Vector2(6, 16), "parrot": Vector2(14, 40), "guinea_pig": Vector2(18, 45),
	"kitten_meow": Vector2(16, 40), "puppy_bark": Vector2(18, 50), "snake_hiss": Vector2(60, 140)}

var species: Dictionary = {}
var habitat: Habitat
var health := 1.0
var behaviour := "walk"
var _model: Node3D
var _anim: AnimationPlayer
var _clips: PackedStringArray = []
var _size := 0.1
var _vel := Vector3.ZERO
var _target := Vector3.ZERO
var _state := "pause"
var _t := 0.0
var _voice_t := 0.0
var _hop_from := Vector3.ZERO
var _hop_to := Vector3.ZERO
var _hop_len := 0.4
var _school_off := Vector3.ZERO
var _rng := RandomNumberGenerator.new()


static func create(p_species: Dictionary, p_habitat: Habitat, p_health := 1.0) -> Animal:
	var a := Animal.new()
	a.species = p_species
	a.habitat = p_habitat
	a.health = p_health
	a.name = "Animal_" + String(p_species.get("id", "x"))
	return a


func _ready() -> void:
	_rng.randomize()
	behaviour = species.get("behaviour", "walk")
	_size = float(species.get("size", 0.1))
	var model_id: String = species.get("model", species.get("id", ""))
	if ResourceLoader.exists(MODEL % model_id):
		_model = (load(MODEL % model_id) as PackedScene).instantiate()
	else:
		_model = Node3D.new()
	add_child(_model)
	_tint(_model)
	var aps := _model.find_children("*", "AnimationPlayer", true, false)
	if not aps.is_empty():
		_anim = aps[0]
		_clips = _anim.get_animation_list()
		for c in _clips:
			var an := _anim.get_animation(c)
			if c in ["idle", "swim", "walk", "run", "fly", "sleep", "sit"]:
				an.loop_mode = Animation.LOOP_LINEAR
		_anim.speed_scale = _rng.randf_range(0.85, 1.15)
	for gi in _model.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
				if _size < 0.12 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_school_off = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.5, 0.5), _rng.randf_range(-1, 1)) * 0.06
	_voice_t = _rng.randf_range(3.0, 20.0)
	position = _random_spot()
	rotation.y = _rng.randf_range(-PI, PI)
	_play("swim" if behaviour == "swim" else "idle")
	_pause(_rng.randf_range(0.5, 3.0))


## Colour variety (e.g. a green budgie from the blue model): "hue" rotates the
## albedo hue (shader), "tint" multiplies the albedo colour.
func _tint(root: Node) -> void:
	var t: Array = species.get("tint", [])
	var hue := float(species.get("hue", 0.0))
	if t.size() != 3 and hue == 0.0:
		return
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m == null:
				continue
			if hue != 0.0 and m.albedo_texture:
				var sm := ShaderMaterial.new()
				sm.shader = HUE_SHADER
				sm.set_shader_parameter("albedo_tex", m.albedo_texture)
				sm.set_shader_parameter("albedo_color", m.albedo_color)
				sm.set_shader_parameter("hue_shift", hue)
				sm.set_shader_parameter("roughness", m.roughness)
				if m.normal_enabled and m.normal_texture:
					sm.set_shader_parameter("use_normal", true)
					sm.set_shader_parameter("normal_tex", m.normal_texture)
				mi.set_surface_override_material(i, sm)
			elif t.size() == 3:
				var d := m.duplicate() as BaseMaterial3D
				d.albedo_color = d.albedo_color * Color(t[0], t[1], t[2])
				mi.set_surface_override_material(i, d)


func _play(clip: String, blend := 0.3) -> float:
	if _anim == null:
		return 1.0
	var pick := clip
	if not _clips.has(pick):
		pick = "swim" if behaviour == "swim" and _clips.has("swim") else "idle"
	if not _clips.has(pick):
		return 1.0
	if _anim.current_animation != pick:
		_anim.play(pick, blend)
	return _anim.get_animation(pick).length / maxf(_anim.speed_scale, 0.01)


# ------------------------------------------------------------------------- places
func _floor_y() -> float:
	return habitat.volume().position.y


func _inner() -> AABB:
	var v := habitat.volume()
	var m := clampf(_size * 0.55, 0.02, 0.25)
	var g := v.grow(-m)
	if g.size.x <= 0.0 or g.size.z <= 0.0:
		g = AABB(v.get_center(), Vector3.ZERO)
	return g


func _random_spot() -> Vector3:
	var v := _inner()
	if behaviour == "perch":
		var ps := habitat.perches()
		if not ps.is_empty():
			return _perch_point(ps[_rng.randi() % ps.size()])
	for i in 12:
		var p := Vector3(_rng.randf_range(v.position.x, v.end.x), 0.0, _rng.randf_range(v.position.z, v.end.z))
		p.y = _rng.randf_range(v.position.y + _size * 0.3, v.end.y - _size * 0.3) if behaviour == "swim" else _floor_y()
		if not _is_blocked(p):
			return p
	return Vector3(v.get_center().x, _floor_y() if behaviour != "swim" else v.get_center().y, v.get_center().z)


func _is_blocked(p: Vector3) -> bool:
	for r: Rect2 in habitat.blocked():
		if r.grow(_size * 0.3).has_point(Vector2(p.x, p.z)):
			return true
	return false


func _perch_point(seg: Array) -> Vector3:
	var a: Vector3 = seg[0]
	var b: Vector3 = seg[1]
	var m := clampf(_size * 0.5 / maxf(a.distance_to(b), 0.01), 0.05, 0.45)
	return a.lerp(b, _rng.randf_range(m, 1.0 - m)) + Vector3.UP * 0.008


# ------------------------------------------------------------------------- behaviour
func _pause(t: float) -> void:
	_state = "pause"
	_t = t
	_vel = Vector3.ZERO
	if behaviour != "swim":
		var r := _rng.randf()
		if r < 0.25:
			_t = maxf(_t, _play("look"))
		elif r < 0.33 and _clips.has("sit"):
			_play("sit")
			_t *= 2.0
		elif r < 0.38 and _clips.has("sleep") and Game.night_factor() > 0.3:
			_play("sleep")
			_t *= 4.0
		else:
			_play("idle")


func _go(p: Vector3) -> void:
	_target = p
	_state = "move"
	if behaviour == "perch" or (behaviour == "hop" and position.distance_to(p) > 0.02):
		_begin_hop(p)
		return
	_play("swim" if behaviour == "swim" else ("walk" if _clips.has("walk") else "idle"))


func _begin_hop(p: Vector3) -> void:
	_state = "hop"
	_hop_from = position
	_hop_to = p if behaviour == "perch" else position + (p - position).limit_length(maxf(_size * 1.2, 0.08))
	_hop_len = clampf(_hop_from.distance_to(_hop_to) * 2.2, 0.25, 0.7)
	_t = 0.0
	_play("fly" if behaviour == "perch" and _clips.has("fly") else "idle", 0.1)


## Called when the bowl is filled: hungry animals head for it.
func on_fed() -> void:
	if behaviour == "swim":
		var v := habitat.volume()
		_go(Vector3(_rng.randf_range(v.position.x, v.end.x) * 0.6, v.end.y - _size, _rng.randf_range(v.position.z, v.end.z) * 0.6))
		return
	var f: Variant = habitat.feeder("food")
	if f != null and _rng.randf() < 0.8:
		var p: Vector3 = f
		if behaviour == "perch":
			_go(p + Vector3(0, 0.01, -0.03))
		else:
			_go(Vector3(p.x, _floor_y(), p.z - _size * 0.5).lerp(position, 0.15))


func _process(delta: float) -> void:
	if habitat == null:
		return
	_voice(delta)
	match _state:
		"pause":
			_t -= delta
			if behaviour == "swim":
				# hover: drift and fin in place
				position += Vector3(sin(Time.get_ticks_msec() * 0.0013 + _school_off.x * 50.0), 0, 0) * _size * 0.05 * delta
			if _t <= 0.0:
				_next()
		"move":
			_step(delta)
		"hop":
			_t += delta / _hop_len
			var k := clampf(_t, 0.0, 1.0)
			var arc := 4.0 * k * (1.0 - k) * (0.06 if behaviour == "perch" else _size * 0.35)
			position = _hop_from.lerp(_hop_to, k) + Vector3.UP * arc
			_face((_hop_to - _hop_from), delta, 14.0)
			if k >= 1.0:
				if behaviour == "hop" and position.distance_to(_target) > 0.03:
					_begin_hop(_target)
				else:
					_arrived()


func _next() -> void:
	var stay := {"swim": 0.15, "perch": 0.45, "crawl": 0.55, "slither": 0.75}.get(behaviour, 0.35)
	if _rng.randf() < stay:
		_pause(_rng.randf_range(2.0, 7.0))
		return
	if behaviour == "swim" and species.get("school", false):
		_go(_school_target())
	else:
		_go(_random_spot())


func _school_target() -> Vector3:
	# the whole school heads for a slowly wandering shared point
	var v := _inner()
	var t := Time.get_ticks_msec() * 0.00008 + float(species.id.hash() % 100)
	var c := v.get_center() + Vector3(sin(t * 3.1) * v.size.x * 0.4, sin(t * 2.3) * v.size.y * 0.3, cos(t * 2.7) * v.size.z * 0.35)
	return (c + _school_off).clamp(v.position, v.end)


func _step(delta: float) -> void:
	var speed: float = SPEED.get(behaviour, 1.0) * maxf(_size, 0.05) * (0.6 + 0.4 * health)
	var to := _target - position
	if behaviour != "swim":
		to.y = 0.0
	var d := to.length()
	if d < maxf(_size * 0.15, 0.01):
		_arrived()
		return
	var want := to / d * speed
	_vel = _vel.lerp(want, 1.0 - exp(-3.0 * delta))
	position += _vel * delta
	if behaviour != "swim":
		position.y = _floor_y()
	_face(_vel, delta, 5.0)
	if behaviour == "swim":
		_model.rotation.x = lerpf(_model.rotation.x, clampf(-_vel.y / maxf(speed, 0.001), -0.5, 0.5), 1.0 - exp(-3.0 * delta))


func _face(dir: Vector3, delta: float, rate: float) -> void:
	if Vector2(dir.x, dir.z).length() < 0.0005:
		return
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), 1.0 - exp(-rate * delta))


func _arrived() -> void:
	var f: Variant = habitat.feeder("food")
	if f != null and position.distance_to(f) < maxf(_size * 1.5, 0.12) and habitat.food > 0.0:
		_state = "pause"
		_t = maxf(_play("eat"), 2.5)
		return
	_pause(_rng.randf_range(1.5, 6.0))
	if behaviour == "perch":
		rotation.y = _rng.randf_range(-0.7, 0.7)       # birds mostly face the room


func _voice(delta: float) -> void:
	var v: String = species.get("voice", "")
	if v == "":
		return
	_voice_t -= delta
	if _voice_t > 0.0:
		return
	var gap: Vector2 = VOICE_GAP.get(v, Vector2(20, 60))
	_voice_t = _rng.randf_range(gap.x, gap.y) * (1.6 if Game.night_factor() > 0.5 else 1.0)
	var snd: String = {"budgie": "budgie_chirp", "parrot": "parrot_squawk"}.get(v, v)
	Sfx.play_at(snd, global_position + Vector3.UP * _size * 0.5, -9.0 if _size < 0.3 else -6.0, 0.1)
