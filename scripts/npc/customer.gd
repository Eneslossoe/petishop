class_name Customer
extends CharacterBody3D
## Shopper AI: walks in, visits displays for each item on its list (judging the
## price), queues at the checkout, pays (card or cash) and walks out.

enum State { ENTERING, SHOPPING, TO_SHELF, AT_SHELF, TO_QUEUE, QUEUED, AT_COUNTER, PAYING, LEAVING, DONE, WAITING }

const WALK_SPEED := 1.3
const BROWSE_SPEED := 1.05
const TURN_RATE := 7.0
const NPC_LAYER := 1 << 4

var state := State.ENTERING
var plan: Array = []          # [{sku, qty}]
var basket: Dictionary = {}   # sku -> qty
var register: Node
var director: Node
var avatar: Avatar
var patience := 1.0
var pay_with_card := true
var _agent: NavigationAgent3D
var _route: Array[Vector3] = []
var _target_unit: Node
var _target_level := -1
var _timer := 0.0
var _speed := WALK_SPEED
var _bubble: Label3D
var _bubble_t := 0.0
var _gravity := 9.8
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _step_d := 0.0
var _stuck_n := 0             # recoveries tried for the current destination
var _force_arrive := false    # close enough after being blocked: count it as arrived
var _moving := false


func setup(avatar_path: String, p_plan: Array, p_register: Node, p_director: Node) -> void:
	plan = p_plan
	register = p_register
	director = p_director
	avatar = Avatar.new()
	add_child(avatar)
	avatar.setup(avatar_path)
	pay_with_card = randf() < 0.65
	patience = randf_range(0.85, 1.25) * (0.8 + Game.reputation / 250.0)


func _ready() -> void:
	add_to_group("customers")
	add_to_group("door_users")
	collision_layer = NPC_LAYER
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.26
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	add_child(cs)
	_agent = NavigationAgent3D.new()
	_agent.path_desired_distance = 0.35
	_agent.target_desired_distance = 0.3
	_agent.radius = 0.32
	_agent.height = 1.7
	_agent.avoidance_enabled = true
	_agent.max_speed = WALK_SPEED
	_agent.neighbor_distance = 3.0
	_agent.time_horizon_agents = 1.2
	_agent.velocity_computed.connect(_on_velocity)
	add_child(_agent)
	_bubble = Label3D.new()
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.font = preload("res://assets/fonts/Inter_600SemiBold.ttf")
	_bubble.font_size = 40
	_bubble.pixel_size = 0.0022
	_bubble.outline_size = 10
	_bubble.outline_modulate = Color(0, 0, 0, 0.75)
	_bubble.modulate = Color(0.96, 0.95, 0.92)
	_bubble.position = Vector3(0, 2.05, 0)
	_bubble.visible = false
	add_child(_bubble)
	_route = [director.point("EntranceOutside"), director.point("EntranceInside")]
	_go(_route.pop_front())


## Where this shopper is headed (its feet, once there).
func destination() -> Vector3:
	return _agent.target_position if _agent else global_position


func say(text: String, seconds := 3.0) -> void:
	_bubble.text = text
	_bubble.visible = true
	_bubble_t = seconds


func _go(p: Vector3, speed := WALK_SPEED) -> void:
	_speed = speed
	_agent.max_speed = speed
	_agent.target_position = p
	_stuck_t = 0.0
	_stuck_n = 0
	_force_arrive = false


func _arrived() -> bool:
	if _force_arrive or _agent.is_navigation_finished():
		return true
	var t := _agent.target_position
	return Vector2(t.x - global_position.x, t.z - global_position.z).length() < 0.3


func _physics_process(delta: float) -> void:
	# the store went away under us (back to the menu): nothing left to do
	if not is_instance_valid(director) or not director.is_inside_tree():
		queue_free()
		return
	# the checkout was stored away mid-visit: nobody can pay, so head out
	if (not is_instance_valid(register) or not register.is_inside_tree()) and state not in [State.LEAVING, State.DONE]:
		register = null
		basket.clear()
		state = State.LEAVING
		_route = [director.point("EntranceInside"), director.point("EntranceOutside"), director.point("CustomerExit")]
		_go(_route.pop_front())
	if _bubble_t > 0.0:
		_bubble_t -= delta
		if _bubble_t <= 0.0:
			_bubble.visible = false
	match state:
		State.ENTERING:
			if _arrived():
				if _route.is_empty():
					state = State.SHOPPING
				else:
					_go(_route.pop_front())
		State.SHOPPING:
			_next_item()
		State.TO_SHELF:
			if _arrived():
				state = State.AT_SHELF
				_timer = 0.0
				var lp: Vector3 = _target_unit.look_point(_target_level)
				var h := lp.y - global_position.y
				_timer = avatar.play("reach_low" if h < 0.55 else ("reach_high" if h > 1.45 else "reach_mid"))
				_timer = maxf(_timer, 1.4)
		State.AT_SHELF:
			_face(_target_unit.look_point(_target_level), delta)
			_timer -= delta
			if _timer <= 0.0:
				_take_from_shelf()
		State.TO_QUEUE, State.QUEUED:
			var slot: Vector3 = register.queue_slot(self)
			if _agent.target_position.distance_to(slot) > 0.2:
				_go(slot)
			if _arrived():
				state = State.QUEUED
				_face(slot + Vector3(1, 0, 0), delta)
				patience -= delta / 120.0
				if register.is_head(self):
					state = State.AT_COUNTER
					register.begin_service(self)
				elif patience <= 0.0:
					_walk_out(tr("BUBBLE_TOO_SLOW"))
		State.AT_COUNTER, State.PAYING:
			_face(register.counter_facing_point(), delta)
			patience -= delta / 240.0
			if patience <= -0.4 and state == State.AT_COUNTER:
				register.abort_service(self)
				_walk_out(tr("BUBBLE_TOO_SLOW"))
		State.WAITING:
			patience -= delta / 180.0
			if register.has_queue_room():
				state = State.TO_QUEUE
				register.join_queue(self)
			elif patience <= 0.0:
				_walk_out(tr("BUBBLE_TOO_SLOW"))
			elif _arrived():
				_timer -= delta
				if _timer <= 0.0:
					_wait_for_queue()
		State.LEAVING:
			if _arrived():
				if _route.is_empty():
					state = State.DONE
					queue_free()
				else:
					_go(_route.pop_front())
	_move(delta)


func _move(delta: float) -> void:
	var moving := not _arrived() and state in [State.ENTERING, State.TO_SHELF, State.TO_QUEUE, State.QUEUED, State.WAITING, State.LEAVING]
	_moving = moving
	var desired := Vector3.ZERO
	if moving:
		var next := _agent.get_next_path_position()
		desired = next - global_position
		desired.y = 0.0
		desired = desired.normalized() * _speed if desired.length() > 0.01 else Vector3.ZERO
	# Standing shoppers still report (zero) velocity and outrank walkers, so the
	# walkers steer round them instead of pushing into them.
	_agent.avoidance_priority = 0.5 if moving else 1.0
	_agent.velocity = desired
	if not moving:
		_on_velocity(Vector3.ZERO, true)
	# animation
	var hs := Vector2(velocity.x, velocity.z).length()
	if state != State.AT_SHELF:
		if hs > 0.15:
			avatar.play("walk_slow" if _speed < WALK_SPEED else "walk", 0.3, clampf(hs / _speed, 0.6, 1.2))
			# a footfall every half stride (the walk clips cover 1.3 m per cycle)
			_step_d += hs * delta
			if _step_d >= 0.65:
				_step_d = 0.0
				Sfx.footstep(global_position, false, false, -7.0)
		else:
			avatar.play("idle")
	# stuck recovery: blocked for 2 s means try again, then give up on the spot
	if moving:
		var prog := Vector2(global_position.x - _last_pos.x, global_position.z - _last_pos.z).length()
		if prog < _speed * 0.2 * delta:
			_stuck_t += delta
		else:
			_stuck_t = maxf(0.0, _stuck_t - delta)
		if _stuck_t > 2.0:
			_unstick()
	_last_pos = global_position


func _unstick() -> void:
	_stuck_t = 0.0
	_stuck_n += 1
	var t := _agent.target_position
	var d := Vector2(t.x - global_position.x, t.z - global_position.z).length()
	if d < 1.1:
		_force_arrive = true     # someone stands on the exact spot: near enough
		return
	if _stuck_n <= 2:
		# fresh path, plus a small side step if the floor there is walkable
		var map := get_world_3d().navigation_map
		var side := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * 0.35
		var p := NavigationServer3D.map_get_closest_point(map, global_position + side)
		if Vector2(p.x - global_position.x, p.z - global_position.z).length() < 0.5:
			global_position = Vector3(p.x, global_position.y, p.z)
		_agent.target_position = t
		return
	# still blocked: give up on this destination
	match state:
		State.TO_SHELF:
			if not plan.is_empty():
				plan.pop_front()
			state = State.SHOPPING
		State.WAITING:
			_force_arrive = true
		_:
			# entrance, exit or checkout line: hop to the spot (last resort)
			var map := get_world_3d().navigation_map
			var p := NavigationServer3D.map_get_closest_point(map, t)
			global_position = Vector3(p.x, t.y, p.z) if p != Vector3.ZERO else t
			_force_arrive = true
	_stuck_n = 0


func _on_velocity(v: Vector3, direct := false) -> void:
	if not direct and not _moving:
		return
	velocity.x = v.x
	velocity.z = v.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - _gravity * get_physics_process_delta_time()
	move_and_slide()
	var hv := Vector3(velocity.x, 0, velocity.z)
	if hv.length() > 0.12:
		var target_yaw := atan2(hv.x, hv.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-TURN_RATE * get_physics_process_delta_time()))


func _face(p: Vector3, delta: float) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(d.x, d.z), 1.0 - exp(-TURN_RATE * delta))


# ------------------------------------------------------------------------- shopping
func _next_item() -> void:
	while not plan.is_empty():
		var item: Dictionary = plan[0]
		var found: Array = director.find_display(item.sku, global_position)
		if found.is_empty():
			plan.pop_front()
			Game.stats.lost_sales += int(item.qty)
			Game.change_reputation(-0.25)
			say(tr("BUBBLE_OUT_OF_STOCK") % Catalog.display_name(item.sku))
			continue
		_target_unit = found[0]
		_target_level = found[1]
		state = State.TO_SHELF
		_go(director.pick_spot(self, _target_unit, _target_level), BROWSE_SPEED)
		return
	# list finished
	if basket.is_empty():
		_walk_out("")
	elif register.has_queue_room() or register.queue.has(self):
		state = State.TO_QUEUE
		register.join_queue(self)
	else:
		_wait_for_queue()


## The checkout line is full: browse near the shelves until there is room.
func _wait_for_queue() -> void:
	state = State.WAITING
	_timer = randf_range(2.5, 5.0)
	_go(director.wander_spot(self), BROWSE_SPEED)


func _take_from_shelf() -> void:
	var item: Dictionary = plan.pop_front()
	var sku: String = item.sku
	if randf() > Game.buy_chance(sku):
		Game.stats.lost_sales += int(item.qty)
		Game.change_reputation(-0.15)
		say(tr("BUBBLE_TOO_EXPENSIVE"))
		state = State.SHOPPING
		return
	var got := 0
	for k in int(item.qty):
		if _target_unit.find_stock(sku).has(_target_level) and _target_unit.remove_item(_target_level) == sku:
			got += 1
		else:
			break
	if got > 0:
		basket[sku] = basket.get(sku, 0) + got
	if got < int(item.qty):
		# try another display for the rest
		item.qty = int(item.qty) - got
		if not director.find_display(sku, global_position).is_empty():
			plan.push_front(item)
	state = State.SHOPPING


func _walk_out(text: String) -> void:
	if text != "":
		say(text)
		Game.stats.walkouts += 1
		Game.change_reputation(-1.5)
	if is_instance_valid(register):
		register.leave_queue(self)
	state = State.LEAVING
	_route = [director.point("EntranceInside"), director.point("EntranceOutside"), director.point("CustomerExit")]
	_go(_route.pop_front())


## Called by the register when the sale is complete.
func finish_purchase() -> void:
	state = State.LEAVING
	say(tr("BUBBLE_THANKS"), 2.0)
	_route = [director.point("EntranceInside"), director.point("EntranceOutside"), director.point("CustomerExit")]
	_go(_route.pop_front())


func basket_total() -> float:
	var t := 0.0
	for sku in basket:
		t += Game.price_of(sku) * basket[sku]
	return snappedf(t, 0.01)
