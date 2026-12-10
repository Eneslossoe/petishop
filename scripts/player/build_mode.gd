class_name BuildMode
extends Node
## Furniture placement for the player: a tinted ghost follows the view on the floor,
## snaps flush to walls and neighbouring furniture, rotates in 90° steps and turns red
## where it would block walls, doors, other furniture or their customer clearances.
## Without a ghost, aiming at placed furniture offers Move / Store away.
## The player forwards prompts and actions here while `active`.

signal changed

const FLOOR := Rect2(0.0, 0.0, 16.0, 12.0)
## Keep-out zones: entrance doors (they swing inward) and the storeroom door.
const NO_GO: Array[Rect2] = [Rect2(6.5, 0.0, 3.0, 2.2), Rect2(13.1, 10.9, 1.8, 1.1)]
const SNAP := 0.32
const GRID := 0.05
const REACH := 7.0
const TOL := 0.01
const PHYS_MASK := 1 | (1 << 1) | (1 << 3) | (1 << 4)   # world, player, boxes, customers

var player: Player
var active := false
var ghost_id := ""
var moving: Furniture = null
var yaw := 0.0
var valid := false
var hover: Furniture = null
var _ghost: Node3D
var _ghost_meshes: Array[GeometryInstance3D] = []
var _decals: Array[MeshInstance3D] = []
var _xf := Transform3D.IDENTITY
var _mat_ok: StandardMaterial3D
var _mat_bad: StandardMaterial3D
var _mat_floor_ok: StandardMaterial3D
var _mat_floor_bad: StandardMaterial3D
var _reason := ""


func _ready() -> void:
	_mat_ok = _tint(Color(0.38, 0.86, 0.52, 0.42))
	_mat_bad = _tint(Color(0.95, 0.32, 0.26, 0.42))
	_mat_floor_ok = _tint(Color(0.38, 0.86, 0.52, 0.16), true)
	_mat_floor_bad = _tint(Color(0.95, 0.32, 0.26, 0.2), true)


static func _tint(c: Color, flat := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = Color(c.r, c.g, c.b) * 0.35
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED if flat else BaseMaterial3D.CULL_BACK
	if flat:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = false
		m.render_priority = 1
	return m


# ------------------------------------------------------------------------- mode
func enter(id := "") -> void:
	active = true
	if id != "":
		start_place(id)
	changed.emit()


func exit() -> void:
	cancel_ghost()
	active = false
	hover = null
	changed.emit()


func start_place(id: String) -> void:
	cancel_ghost()
	if not Game.take_furniture(id):
		return
	ghost_id = id
	moving = null
	_make_ghost(id)
	changed.emit()


func start_move(f: Furniture) -> void:
	if f.is_busy():
		Game.notify.emit(tr("NOTIFY_CHECKOUT_BUSY"), "warn")
		return
	cancel_ghost()
	moving = f
	ghost_id = f.furniture_id
	yaw = snappedf(f.rotation_degrees.y, 90.0)
	f.set_moving(true)
	_make_ghost(ghost_id)
	changed.emit()


func cancel_ghost() -> void:
	if _ghost == null:
		return
	if moving and is_instance_valid(moving):
		moving.set_moving(false)
	elif ghost_id != "":
		Game.return_furniture(ghost_id)
	moving = null
	_free_ghost()


func _free_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
	_ghost = null
	_ghost_meshes.clear()
	_decals.clear()
	ghost_id = ""


func has_ghost() -> bool:
	return _ghost != null


func _make_ghost(id: String) -> void:
	var d := Catalog.furniture_def(id)
	_ghost = Node3D.new()
	_ghost.name = "BuildGhost"
	var m := (load(d.model) as PackedScene).instantiate() as Node3D
	m.rotation_degrees.y = float(d.get("model_rot", 0.0))
	_ghost.add_child(m)
	for gi in m.find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost_meshes.append(g)
	for co in m.find_children("*", "CollisionObject3D", true, false):
		(co as CollisionObject3D).collision_layer = 0
	# floor decals: footprint and customer clearances
	var rects: Array = [[d.get("center", [0, 0, 0])[0], d.get("center", [0, 0, 0])[2], d.size[0], d.size[2]]]
	rects.append_array(d.get("clearance", []))
	for r: Array in rects:
		var q := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(r[2], r[3])
		q.mesh = pm
		q.position = Vector3(r[0], 0.012, r[1])
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(q)
		_decals.append(q)
	player.get_parent().add_child(_ghost)


# ------------------------------------------------------------------------- per frame
func update() -> Array:
	if _ghost:
		_update_ghost()
		var name := Catalog.furniture_name(ghost_id)
		var place_text := (tr("PROMPT_PLACE_FURNITURE") % name) if valid else _reason
		return [
			{"action": "primary", "text": place_text, "enabled": valid},
			{"action": "open_box", "text": tr("PROMPT_ROTATE")},
			{"action": "drop", "text": tr("PROMPT_CANCEL")},
		]
	hover = _pick_furniture()
	var out: Array = []
	if hover:
		var nm := Catalog.furniture_name(hover.furniture_id)
		out.append({"action": "", "text": nm, "enabled": false, "info": true})
		out.append({"action": "interact", "text": tr("PROMPT_MOVE_FURNITURE")})
		var can_store := hover.item_count() == 0 and not hover.is_busy()
		out.append({"action": "secondary", "text": tr("PROMPT_STORE_FURNITURE") if can_store else tr("PROMPT_EMPTY_FIRST"), "enabled": can_store})
	out.append({"action": "build", "text": tr("PROMPT_FURNITURE_LIST")})
	out.append({"action": "drop", "text": tr("PROMPT_EXIT_BUILD")})
	return out


func do_action(action: String) -> bool:
	match action:
		"primary":
			if _ghost and valid:
				_place()
			elif _ghost:
				Sfx.play_ui("notify_warn", -8.0)
			return true
		"open_box":
			if _ghost:
				yaw = fposmod(yaw + 90.0, 360.0)
				Sfx.play_ui("ui_click", -6.0)
			return true
		"alt":
			if _ghost:
				yaw = fposmod(yaw - 90.0, 360.0)
				Sfx.play_ui("ui_click", -6.0)
			return true
		"drop":
			if _ghost:
				cancel_ghost()
				changed.emit()
			else:
				exit()
			return true
		"interact":
			if hover and not _ghost:
				start_move(hover)
			return true
		"secondary":
			if hover and not _ghost and hover.item_count() == 0 and not hover.is_busy():
				store_away(hover)
			return true
	return false


func _pick_furniture() -> Furniture:
	var cam := player.camera
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + player.look_dir() * 4.0, 1)
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var c: Object = hit.collider
	if c.has_meta("furniture"):
		return c.get_meta("furniture") as Furniture
	return null


func _update_ghost() -> void:
	var d := Catalog.furniture_def(ghost_id)
	var cam := player.camera
	var from := cam.global_position
	var dir := player.look_dir()
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	var dist := 3.0
	if dir.y < -0.05:
		dist = clampf(-from.y / dir.y * Vector2(dir.x, dir.z).length(), 0.0, REACH)
	var sz: Array = d.size
	var half_diag := Vector2(sz[0], sz[2]).length() * 0.5
	dist = maxf(dist, half_diag + 0.55)
	var basis := Basis(Vector3.UP, deg_to_rad(yaw))
	var c: Array = d.get("center", [0, 0, 0])
	var center_off := basis * Vector3(c[0], 0, c[2])
	var p := player.global_position + flat * dist - center_off
	p = Vector3(snappedf(p.x, GRID), 0.0, snappedf(p.z, GRID))
	_xf = Transform3D(basis, p)
	_xf.origin += _snap(d, _xf)
	_xf.origin.y = 0.0
	valid = _check(d, _xf)
	_ghost.global_transform = _xf
	for g in _ghost_meshes:
		g.material_override = _mat_ok if valid else _mat_bad
	for q in _decals:
		q.material_override = _mat_floor_ok if valid else _mat_floor_bad


# ------------------------------------------------------------------------- snapping
func _others() -> Array:
	var out := []
	for f in player.get_tree().get_nodes_in_group("furniture"):
		if f != moving and is_instance_valid(f) and not f.is_queued_for_deletion():
			out.append(f)
	return out


func _snap(d: Dictionary, xf: Transform3D) -> Vector3:
	var r := Furniture.rect_for(d, xf)
	var best_gap := SNAP
	var shift := Vector2.ZERO
	var axis_set := Vector2.ZERO
	for f: Furniture in _others():
		var o := f.world_rect()
		# side by side along x (overlapping in z), then along z (overlapping in x)
		for ax in 2:
			var r0 := r.position.x if ax == 0 else r.position.y
			var r1 := r.end.x if ax == 0 else r.end.y
			var o0 := o.position.x if ax == 0 else o.position.y
			var o1 := o.end.x if ax == 0 else o.end.y
			var overlap := minf(r.end.y, o.end.y) - maxf(r.position.y, o.position.y) if ax == 0 \
				else minf(r.end.x, o.end.x) - maxf(r.position.x, o.position.x)
			if overlap < 0.05:
				continue
			for gap in [o0 - r1, o1 - r0]:
				if absf(gap) < best_gap:
					best_gap = absf(gap)
					# align the other axis (edges or centres) when nearly aligned
					var b0 := r.position.y if ax == 0 else r.position.x
					var b1 := r.end.y if ax == 0 else r.end.x
					var p0 := o.position.y if ax == 0 else o.position.x
					var p1 := o.end.y if ax == 0 else o.end.x
					var align := 0.0
					var best_al := 0.22
					for a in [p0 - b0, p1 - b1, (p0 + p1) * 0.5 - (b0 + b1) * 0.5]:
						if absf(a) < best_al:
							best_al = absf(a)
							align = a
					shift = Vector2(gap, align) if ax == 0 else Vector2(align, gap)
					axis_set = Vector2(1, 1)
	# walls: flush against any wall that is within reach on an axis not set by a neighbour
	var rr := Rect2(r.position + shift, r.size)
	if axis_set.x == 0.0:
		if rr.position.x - FLOOR.position.x < SNAP:
			shift.x += FLOOR.position.x + 0.004 - rr.position.x
		elif FLOOR.end.x - rr.end.x < SNAP:
			shift.x += FLOOR.end.x - 0.004 - rr.end.x
	if axis_set.y == 0.0:
		if FLOOR.end.y - rr.end.y < SNAP:
			shift.y += FLOOR.end.y - 0.004 - rr.end.y
		elif rr.position.y - FLOOR.position.y < SNAP:
			shift.y += FLOOR.position.y + 0.004 - rr.position.y
	return Vector3(shift.x, 0, shift.y)


# ------------------------------------------------------------------------- validity
func _check(d: Dictionary, xf: Transform3D) -> bool:
	var r := Furniture.rect_for(d, xf)
	var inner := r.grow(-TOL)
	_reason = tr("PROMPT_BLOCKED")
	if not FLOOR.grow(TOL).encloses(r):
		_reason = tr("PROMPT_OUTSIDE_FLOOR")
		return false
	for z in NO_GO:
		if inner.intersects(z):
			_reason = tr("PROMPT_KEEP_DOOR_CLEAR")
			return false
	var clear := Furniture.clearance_rects_for(d, xf)
	for c in clear:
		if not FLOOR.grow(TOL).encloses(c.grow(-0.05)):
			_reason = tr("PROMPT_NEEDS_ACCESS")
			return false
	for f: Furniture in _others():
		var o := f.world_rect()
		if inner.intersects(o.grow(-TOL)):
			return false
		for oc in Furniture.clearance_rects_for(f.def, f.global_transform):
			if inner.intersects(oc.grow(-TOL)):
				_reason = tr("PROMPT_BLOCKS_ACCESS")
				return false
		for c in clear:
			if c.grow(-TOL).intersects(o.grow(-TOL)):
				_reason = tr("PROMPT_NEEDS_ACCESS")
				return false
	if bool(d.get("wall", false)) and not _against_wall(d, xf):
		_reason = tr("PROMPT_NEEDS_WALL")
		return false
	# physics: walls, columns, boxes on the floor, the player, customers
	var sz: Array = d.size
	var c0: Array = d.get("center", [0, 0, 0])
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(0.02, float(sz[0]) - 0.04), maxf(0.1, float(sz[1]) - 0.08), maxf(0.02, float(sz[2]) - 0.04))
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(xf.basis, xf * Vector3(c0[0], 0.06 + box.size.y * 0.5, c0[2]))
	q.collision_mask = PHYS_MASK
	var excl: Array[RID] = []
	if moving:
		excl.append(moving.body.get_rid())
	q.exclude = excl
	var hits := player.get_world_3d().direct_space_state.intersect_shape(q, 4)
	if not hits.is_empty():
		var who: Object = hits[0].collider
		_reason = tr("PROMPT_PLAYER_IN_WAY") if who == player else tr("PROMPT_BLOCKED")
		return false
	return true


func _against_wall(d: Dictionary, xf: Transform3D) -> bool:
	var sz: Array = d.size
	var c: Array = d.get("center", [0, 0, 0])
	var back := xf * Vector3(c[0], 0, float(c[2]) - float(sz[2]) * 0.5)
	var bdir := -xf.basis.z
	if bdir.x < -0.5:
		return absf(back.x - FLOOR.position.x) < 0.03
	if bdir.x > 0.5:
		return absf(back.x - FLOOR.end.x) < 0.03
	if bdir.z > 0.5:
		return absf(back.z - FLOOR.end.y) < 0.03
	return false   # the storefront is glass


## Places the current ghost at an exact transform if the spot is valid (tests, tools).
func try_place(xf: Transform3D) -> bool:
	if _ghost == null:
		return false
	if not _check(Catalog.furniture_def(ghost_id), xf):
		return false
	_xf = xf
	_place()
	return true


func reason() -> String:
	return _reason


# ------------------------------------------------------------------------- commit
func _place() -> void:
	var world := player.get_tree().get_first_node_in_group("game_world")
	var id := ghost_id
	var placed_pos := _xf.origin
	if Net.is_client():
		# the host places it; our copy appears with the next update
		if moving:
			Net.send_place(id, moving.uid, _xf)
			moving.global_transform = _xf
			moving.set_moving(false)
			moving = null
		else:
			Net.send_place(id, "", _xf)
			Game.release_reserved(id)
		_free_ghost()
		Sfx.play_at("place_box_1", placed_pos + Vector3.UP * 0.3, -2.0)
		if int(Game.furniture_owned.get(id, 0)) > 0:
			start_place(id)
		changed.emit()
		return
	if moving:
		moving.global_transform = _xf
		moving.set_moving(false)
		moving = null
		_free_ghost()
	else:
		var f := Furniture.create(id, Game.next_uid())
		world.add_furniture(f, _xf)
		_free_ghost()
		Game.report("place_furniture")
	Sfx.play_at("place_box_1", placed_pos + Vector3.UP * 0.3, -2.0)
	world.rebake_navigation()
	if int(Game.furniture_owned.get(id, 0)) > 0:
		start_place(id)
	changed.emit()


func store_away(f: Furniture) -> void:
	if Net.is_client():
		Net.send_store_away(f.uid)
		hover = null
		Sfx.play_at("box_pick", f.global_position + Vector3.UP * 0.5)
		changed.emit()
		return
	var world := player.get_tree().get_first_node_in_group("game_world")
	Game.return_furniture(f.furniture_id)
	hover = null
	f.remove_from_group("furniture")
	f.queue_free()
	Sfx.play_at("box_pick", f.global_position + Vector3.UP * 0.5)
	world.rebake_navigation.call_deferred()
	changed.emit()
