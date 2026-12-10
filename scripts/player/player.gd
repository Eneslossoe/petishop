class_name Player
extends CharacterBody3D
## First-person store owner: mouse look, walk / sprint / crouch, head bob and
## footsteps, a centre-screen interaction ray and box carrying.
## Interactables expose  get_prompts(player, part) -> Array[{action, text, enabled, repeat}]
## and do_action(player, action, part) -> bool  on a collider tagged with meta "target"/"part".

signal prompts_changed(prompts: Array, target_name: String)
signal held_changed(box: Node)
signal request_panel(panel: String, data: Variant)

const WALK := 2.7
const SPRINT := 4.6
const CROUCH := 1.4
const ACCEL := 11.0
const DECEL := 14.0
const AIR_ACCEL := 2.5
const JUMP := 3.6
const EYE_STAND := 1.64
const EYE_CROUCH := 1.05
const REACH := 2.5
const WORLD_MASK := 1
const INTERACT_MASK := 1 << 2
const REPEAT_DELAY := 0.28
const REPEAT_RATE := 0.1

var held: ShippingBox = null
var arms: FpArms
var ui_locked := false
var build: BuildMode
var head: Node3D
var camera: Camera3D
var _pitch := 0.0
var _yaw := 0.0
var _eye := EYE_STAND
var _bob_t := 0.0
var _step_dist := 0.0
var _target: Object = null
var _target_part: Variant = null
var _prompts: Array = []
var _prompt_sig := ""
var _repeat_action := ""
var _repeat_timer := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _shape: CollisionShape3D
var _hold_offset := Vector3.ZERO
var _land_kick := 0.0
var _was_on_floor := true
## Co-op host: the stand-in for a friend (their peer id). It has no camera or input of
## its own: the friend's pose and button presses arrive over the network.
var remote_peer := 0
var _net_pos := Vector3.ZERO
var _net_pos_set := false


func _ready() -> void:
	if remote_peer == 0:
		add_to_group("player")
	collision_layer = 1 << 1
	collision_mask = WORLD_MASK | (1 << 3) | (1 << 4)
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50)
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.78
	_shape.shape = cap
	_shape.position.y = 0.89
	add_child(_shape)
	head = Node3D.new()
	head.name = "Head"
	add_child(head)
	head.position.y = EYE_STAND
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.03
	camera.far = 400.0
	head.add_child(camera)
	camera.current = remote_peer == 0
	_yaw = rotation.y
	rotation.y = 0.0
	_apply_fov()
	Settings.changed.connect(_apply_fov)
	get_viewport().size_changed.connect(_apply_fov)
	arms = FpArms.new()
	arms.name = "Arms"
	arms.disabled = remote_peer != 0
	add_child(arms)
	build = BuildMode.new()
	build.name = "BuildMode"
	build.player = self
	add_child(build)


func _unhandled_input(event: InputEvent) -> void:
	if ui_locked or remote_peer != 0:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		var m := event as InputEventMouseMotion
		var s := Settings.mouse_sensitivity
		_yaw -= deg_to_rad(m.relative.x * s)
		_pitch -= deg_to_rad(m.relative.y * s) * (-1.0 if Settings.invert_y else 1.0)
		_pitch = clampf(_pitch, deg_to_rad(-86), deg_to_rad(86))


func _physics_process(delta: float) -> void:
	if remote_peer != 0:
		if _net_pos_set:
			global_position = global_position.lerp(_net_pos, 1.0 - exp(-14.0 * delta))
		_update_head(delta)
		_update_held(delta)
		return
	_move(delta)
	_update_head(delta)
	_update_interaction(delta)
	_update_held(delta)


# ------------------------------------------------------------------------- movement
func _move(delta: float) -> void:
	var input := Vector2.ZERO
	var crouching := false
	var sprinting := false
	if not ui_locked:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		crouching = Input.is_action_pressed("crouch")
		sprinting = Input.is_action_pressed("sprint") and not crouching and input.y < 0.1 and held == null
	var speed := CROUCH if crouching else (SPRINT if sprinting else WALK)
	if held and held.mass > 8.0:
		speed *= 0.8
	var basis_y := Basis(Vector3.UP, _yaw)
	var wish := basis_y * Vector3(input.x, 0, input.y)
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target := wish * speed
	var hv := Vector3(velocity.x, 0, velocity.z)
	var a := (ACCEL if wish.length() > 0.01 else DECEL) if is_on_floor() else AIR_ACCEL
	hv = hv.lerp(target, 1.0 - exp(-a * delta))
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		if not ui_locked and Input.is_action_just_pressed("jump") and not crouching:
			velocity.y = JUMP
	else:
		velocity.y -= _gravity * delta
	move_and_slide()
	# nudge loose boxes instead of being blocked by them
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody3D
		if rb and not rb.freeze:
			rb.apply_central_impulse(-c.get_normal() * 0.6 * hv.length() * delta * 20.0)
	# eye height + capsule for crouch
	var eye_target := EYE_CROUCH if crouching else EYE_STAND
	if not crouching and _eye < EYE_STAND - 0.01 and _blocked_above():
		eye_target = _eye
	_eye = lerpf(_eye, eye_target, 1.0 - exp(-10.0 * delta))
	var cap := _shape.shape as CapsuleShape3D
	cap.height = lerpf(1.2, 1.78, inverse_lerp(EYE_CROUCH, EYE_STAND, _eye))
	_shape.position.y = cap.height * 0.5
	# footsteps / bob
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor and velocity.y <= 0.0:
		_land_kick = 0.05
		Sfx.footstep(global_position, true)
	_was_on_floor = on_floor
	if on_floor:
		var d := hv.length() * delta
		_step_dist += d
		_bob_t += d * 2.1
		var stride := 0.72 if sprinting else (0.5 if crouching else 0.62)
		if _step_dist >= stride:
			_step_dist = 0.0
			Sfx.footstep(global_position, false, sprinting)


func _blocked_above() -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.1, global_position + Vector3.UP * 1.85, WORLD_MASK)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _update_head(delta: float) -> void:
	_land_kick = lerpf(_land_kick, 0.0, 1.0 - exp(-8.0 * delta))
	var speed := Vector2(velocity.x, velocity.z).length()
	var bob := Vector3.ZERO
	if Settings.head_bob and is_on_floor():
		var amp := clampf(speed / WALK, 0.0, 1.6)
		bob = Vector3(sin(_bob_t * PI) * 0.012, absf(cos(_bob_t * PI)) * 0.022 - 0.011, 0) * amp
	head.position = Vector3(bob.x, _eye + bob.y - _land_kick, 0)
	head.basis = Basis(Vector3.UP, _yaw)
	camera.rotation = Vector3(_pitch, 0, -bob.x * 0.6)


## Touch look: screen-space drag in pixels.
func add_look(drag: Vector2) -> void:
	if ui_locked:
		return
	var s := Settings.touch_look_sensitivity
	_yaw -= deg_to_rad(drag.x * s)
	_pitch -= deg_to_rad(drag.y * s) * (-1.0 if Settings.invert_y else 1.0)
	_pitch = clampf(_pitch, deg_to_rad(-86), deg_to_rad(86))


func look_dir() -> Vector3:
	return -camera.global_basis.z


func set_view(yaw: float, pitch: float) -> void:
	_yaw = yaw
	_pitch = pitch


func yaw() -> float:
	return _yaw


func pitch() -> float:
	return _pitch


# ------------------------------------------------------------------------- co-op
## Host: where the friend is and where they look.
func net_pose(pos: Vector3, p_yaw: float, p_pitch: float) -> void:
	_net_pos = pos
	if not _net_pos_set or global_position.distance_to(pos) > 3.0:
		global_position = pos
	_net_pos_set = true
	_yaw = p_yaw
	_pitch = p_pitch


## Host: a friend pressed a button. Their aim is checked here, in the host's world.
func remote_fire(action: String) -> void:
	global_position = _net_pos if _net_pos_set else global_position
	_update_head(0.0)
	head.force_update_transform()
	camera.force_update_transform()
	var hit := _scan()
	_target = hit[0]
	_target_part = hit[1]
	_prompts = _collect_prompts(_target, _target_part)
	_fire(action)


## Friend: the host says which box we carry (null: none).
func net_hold(box: ShippingBox) -> void:
	if box == held:
		return
	if held and is_instance_valid(held):
		held.set_held(false)
		arms.detach()
	held = box
	if box:
		box.set_held(true)
		_hold_offset = Vector3(0.0, -0.56 - box.size.y * 0.25, -0.5 - box.size.z * 0.5)
		arms.attach(box)
		Sfx.play_at("box_pick", box.global_position)
	held_changed.emit(box)


# ------------------------------------------------------------------------- interaction
func _update_interaction(delta: float) -> void:
	if build.active:
		_update_build()
		return
	if not ui_locked and Input.is_action_just_pressed("build"):
		if held:
			Game.notify.emit(tr("NOTIFY_HANDS_FULL"), "warn")
		else:
			request_panel.emit("build", null)
	var tgt: Object = null
	var part: Variant = null
	if not ui_locked:
		var hit := _scan()
		tgt = hit[0]
		part = hit[1]
	_target = tgt
	_target_part = part
	var prompts := _collect_prompts(tgt, part)
	_prompts = prompts
	var sig := str(prompts)
	if sig != _prompt_sig:
		_prompt_sig = sig
		var tname := ""
		if tgt and tgt.has_method("display_name"):
			tname = tgt.display_name()
		prompts_changed.emit(prompts, tname)
	if ui_locked:
		_repeat_action = ""
		return
	# input
	for action in ["primary", "alt", "interact", "secondary", "open_box", "drop"]:
		if Input.is_action_just_pressed(action):
			_fire(action)
			_repeat_action = action
			_repeat_timer = REPEAT_DELAY
	if _repeat_action != "":
		if not Input.is_action_pressed(_repeat_action):
			_repeat_action = ""
		else:
			_repeat_timer -= delta
			if _repeat_timer <= 0.0:
				_repeat_timer = REPEAT_RATE
				var p := _find_prompt(_repeat_action)
				if p.get("repeat", false) and p.get("enabled", true):
					_fire(_repeat_action)


## [target, part] under the crosshair, or [null, null].
func _scan() -> Array:
	var from := camera.global_position
	var to := from + look_dir() * REACH
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, INTERACT_MASK)
	q.collide_with_areas = true
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var col: Object = hit.collider
		if col.has_meta("target"):
			# occlusion: a wall between us and the target cancels it
			var q2 := PhysicsRayQueryParameters3D.create(from, hit.position, WORLD_MASK)
			q2.exclude = [get_rid(), hit.rid]
			var block := space.intersect_ray(q2)
			var ok := block.is_empty() or from.distance_to(block.position) > from.distance_to(hit.position) - 0.35
			if ok:
				return [col.get_meta("target"), col.get_meta("part", null)]
	return [null, null]


func _collect_prompts(tgt: Object, part: Variant) -> Array:
	var prompts: Array = []
	if tgt and is_instance_valid(tgt) and tgt.has_method("get_prompts"):
		prompts = tgt.get_prompts(self, part)
	if held:
		prompts = prompts.duplicate()
		if not _has_action(prompts, "open_box"):
			prompts.append({"action": "open_box", "text": tr("PROMPT_CLOSE_BOX") if held.is_open else tr("PROMPT_OPEN_BOX")})
		prompts.append({"action": "drop", "text": tr("PROMPT_DROP_BOX")})
		if held.count == 0 and not (tgt and tgt.is_in_group("recycle_bins")):
			prompts.append({"action": "", "text": tr("HINT_EMPTY_BOX"), "enabled": false, "info": true})
	return prompts


func _update_build() -> void:
	_target = null
	_target_part = null
	_repeat_action = ""
	var prompts: Array = [] if ui_locked else build.update()
	_prompts = prompts
	var sig := "build" + str(prompts)
	if sig != _prompt_sig:
		_prompt_sig = sig
		prompts_changed.emit(prompts, tr("BUILD_MODE"))
	if ui_locked:
		return
	for action in ["primary", "alt", "interact", "secondary", "open_box", "drop", "build"]:
		if Input.is_action_just_pressed(action):
			var p := _find_prompt(action)
			if action != "alt" and (p.is_empty() or not p.get("enabled", true)):
				if action == "primary" and not p.is_empty():
					build.do_action(action)
				continue
			if action == "build":
				request_panel.emit("build", null)
			else:
				build.do_action(action)


func _has_action(prompts: Array, a: String) -> bool:
	for p in prompts:
		if p.get("action", "") == a:
			return true
	return false


func _find_prompt(a: String) -> Dictionary:
	for p in _prompts:
		if p.get("action", "") == a:
			return p
	return {}


func _fire(action: String) -> void:
	var p := _find_prompt(action)
	if p.is_empty() or not p.get("enabled", true):
		return
	if Net.is_client():
		Net.send_fire(action, self)     # every action runs on the host
		return
	if _target and is_instance_valid(_target) and _target.do_action(self, action, _target_part):
		return
	match action:
		"drop":
			drop()
		"open_box":
			if held:
				held.toggle_open()


# ------------------------------------------------------------------------- carrying
func pick_up(box: ShippingBox) -> void:
	if held:
		return
	held = box
	box.set_held(true)
	_hold_offset = Vector3(0.0, -0.56 - box.size.y * 0.25, -0.5 - box.size.z * 0.5)
	arms.attach(box)
	Sfx.play_at("box_pick", box.global_position)
	held_changed.emit(box)


func drop() -> void:
	if held == null:
		return
	var b := held
	held = null
	arms.detach()
	# keep it in front of the player, not inside a wall
	var from := camera.global_position
	var to := b.global_position
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		b.global_position = hit.position + hit.normal * (b.size.z * 0.6) - Vector3.UP * 0.05
	b.set_held(false)
	b.linear_velocity = Vector3(velocity.x, 0, velocity.z) * 0.6 + look_dir() * 0.6
	Sfx.play_at("box_drop", b.global_position)
	held_changed.emit(null)


func release_held() -> ShippingBox:
	var b := held
	held = null
	arms.detach()
	held_changed.emit(null)
	return b


func _update_held(delta: float) -> void:
	if held == null:
		return
	if not is_instance_valid(held):
		held = null
		arms.detach()
		held_changed.emit(null)
		return
	var yaw_basis := Basis(Vector3.UP, _yaw)
	var pitch_follow := clampf(_pitch, deg_to_rad(-40), deg_to_rad(30)) * 0.4
	var off := _hold_offset
	off.y += sin(pitch_follow) * 0.45
	var target_pos := head.global_position + yaw_basis * off
	var target_basis := yaw_basis * Basis(Vector3.RIGHT, pitch_follow * 0.25)
	var t := held.global_transform
	var w := 1.0 - exp(-18.0 * delta)
	t.origin = t.origin.lerp(target_pos, w)
	t.basis = Basis(t.basis.get_rotation_quaternion().slerp(target_basis.get_rotation_quaternion(), w))
	held.global_transform = t


# ------------------------------------------------------------------------- panels
func open_price_panel(sku: String) -> void:
	request_panel.emit("price", sku)


func open_panel(panel: String, data: Variant = null) -> void:
	request_panel.emit(panel, data)


func save_state() -> Dictionary:
	return {"pos": [global_position.x, global_position.y, global_position.z], "yaw": _yaw, "pitch": _pitch}


func load_state(d: Dictionary) -> void:
	var p: Array = d.get("pos", [])
	if p.size() == 3:
		global_position = Vector3(p[0], p[1], p[2])
	_yaw = float(d.get("yaw", _yaw))
	_pitch = float(d.get("pitch", 0.0))


## The FOV setting is vertical at 16:9. Wider screens (phones are ~2.2:1) keep that
## horizontal view instead of widening it, capped at 100°, so people at the screen
## edges are not stretched.
func _apply_fov() -> void:
	if camera == null:
		return
	var sz := get_viewport().get_visible_rect().size
	var aspect := sz.x / maxf(sz.y, 1.0)
	if aspect <= 16.0 / 9.0 + 0.01:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = Settings.fov
		return
	var h := 2.0 * atan(tan(deg_to_rad(Settings.fov) * 0.5) * 16.0 / 9.0)
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = minf(rad_to_deg(h), 100.0)
