extends Node
## LAN co-op (up to 4 players on the same Wi-Fi / network).
##
## The host runs the whole store: clock, customers, deliveries, money. A friend joins
## with an 8-character code that encodes the host's local IPv4 address. A friend's
## world is a mirror: the host streams the state of every saved object (shelves,
## habitats...), furniture, boxes, customers, the checkout and the other players, and
## every action a friend takes (carrying, stocking, building, buying, checkout) runs on
## the host for them through a remote stand-in Player, so the rules live in one place.

signal state_changed               # mode, peers or status changed
signal joined                      # client: the host's world arrived, the game scene is loading

enum Mode { OFFLINE, HOST, CLIENT }

const PORT := 24865
const MAX_FRIENDS := 3
const FAST := 0.1                  # s: players, moving boxes, customers (unreliable)
const SLOW := 0.3                  # s: game state, saved objects, furniture, box list, checkout
const CODE_CHARS := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"   # Crockford base32: no I, L, O, U
const PEER_SCRIPT := preload("res://scripts/net/peer_avatar.gd")
const PUPPET_SCRIPT := preload("res://scripts/net/customer_puppet.gd")

var mode := Mode.OFFLINE
var code := ""
var status := ""                   # last status / error key for the lobby UI
var acting_peer := 0               # host: the friend whose action is running right now
var peers: Dictionary = {}         # peer id -> {"name": String, "ready": bool}

var _world: Node = null
var _proxies: Dictionary = {}      # host: peer id -> Player stand-in
var _avatars: Dictionary = {}      # peer id -> PeerAvatar (other players' bodies)
var _boxes: Dictionary = {}        # net id -> ShippingBox
var _box_targets: Dictionary = {}  # client: net id -> Transform3D from the host
var _puppets: Dictionary = {}      # client: customer id -> CustomerPuppet
var _seq := 0
var _fast_t := 0.0
var _slow_t := 0.0
var _hash: Dictionary = {}         # host: key -> hash of the last broadcast
var _sent_xf: Dictionary = {}      # host: box net id -> last sent transform
var _cust_ids: Dictionary = {}     # host: customer instance id -> customer net id
var _my_held := 0                  # client: net id of the box the host says we carry


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)
	Game.notify.connect(_on_game_notify)
	Game.day_summary.connect(_on_day_summary)


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


func is_online() -> bool:
	return mode != Mode.OFFLINE


func friend_count() -> int:
	return peers.size()


func new_id() -> int:
	_seq += 1
	return _seq


# ------------------------------------------------------------------------- codes
## The host's best LAN address (192.168.x / 10.x / 172.16-31.x), else loopback.
static func local_ipv4() -> String:
	var best := ""
	var rank := 99
	for a: String in IP.get_local_addresses():
		var p := a.split(".")
		if p.size() != 4 or not a.is_valid_ip_address():
			continue
		var r := 99
		if a.begins_with("192.168."):
			r = 0
		elif a.begins_with("10."):
			r = 1
		elif p[0] == "172" and int(p[1]) >= 16 and int(p[1]) <= 31:
			r = 2
		if r < rank:
			rank = r
			best = a
	return best if best != "" else "127.0.0.1"


static func encode(ip: String) -> String:
	var p := ip.split(".")
	var v := (int(p[0]) << 24) | (int(p[1]) << 16) | (int(p[2]) << 8) | int(p[3])
	var s := ""
	for i in 7:
		s = CODE_CHARS[v & 31] + s
		v >>= 5
	return s.substr(0, 4) + "-" + s.substr(4)


## "" when the code is not valid.
static func decode(c: String) -> String:
	c = c.strip_edges().to_upper().replace("-", "").replace(" ", "")
	c = c.replace("O", "0").replace("I", "1").replace("L", "1")
	if c.length() != 7:
		return ""
	var v := 0
	for ch in c:
		var k := CODE_CHARS.find(ch)
		if k < 0:
			return ""
		v = (v << 5) | k
	if v >> 32 != 0:
		return ""
	return "%d.%d.%d.%d" % [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]


# ------------------------------------------------------------------------- sessions
func host() -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_FRIENDS)
	if err != OK:
		status = "COOP_ERR_HOST"
		state_changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	code = encode(local_ipv4())
	status = ""
	state_changed.emit()
	return true


func join(p_code: String) -> bool:
	var ip := decode(p_code)
	if ip == "":
		status = "COOP_ERR_CODE"
		state_changed.emit()
		return false
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, PORT)
	if err != OK:
		status = "COOP_ERR_CONNECT"
		state_changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	code = p_code.strip_edges().to_upper()
	status = "COOP_CONNECTING"
	state_changed.emit()
	# ENet keeps retrying quietly: give up after a while with a clear message
	get_tree().create_timer(12.0).timeout.connect(func():
		if mode == Mode.CLIENT and status == "COOP_CONNECTING":
			leave()
			status = "COOP_ERR_TIMEOUT"
			state_changed.emit())
	return true


func leave() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in _proxies.keys():
		_drop_proxy(id)
	for id in _avatars.keys():
		_drop_avatar(id)
	for id in _puppets.keys():
		if is_instance_valid(_puppets[id]):
			_puppets[id].queue_free()
	_puppets.clear()
	peers.clear()
	_boxes.clear()
	_box_targets.clear()
	_hash.clear()
	_sent_xf.clear()
	_cust_ids.clear()
	_my_held = 0
	mode = Mode.OFFLINE
	code = ""
	state_changed.emit()


func _on_peer_connected(id: int) -> void:
	if is_host():
		peers[id] = {"name": "", "ready": false}
		state_changed.emit()


func _on_peer_disconnected(id: int) -> void:
	if is_host():
		peers.erase(id)
		_drop_proxy(id)
		_drop_avatar(id)
		Game.notify.emit(tr("NOTIFY_FRIEND_LEFT"), "info")
		state_changed.emit()
	elif is_client():
		_drop_avatar(id)


func _on_connected() -> void:
	status = "COOP_LOADING"
	state_changed.emit()
	_c_hello.rpc_id(1, "")


func _on_connection_failed() -> void:
	leave()
	status = "COOP_ERR_CONNECT"
	state_changed.emit()


func _on_server_lost() -> void:
	var in_game := _world != null
	leave()
	status = "COOP_ERR_LOST"
	state_changed.emit()
	if in_game:
		get_tree().paused = false
		Game.clock_running = false
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


# ------------------------------------------------------------------------- world hooks
## Called by the game world once it is ready (host and client).
func world_ready(world: Node) -> void:
	_world = world
	world.tree_exiting.connect(func():
		if _world == world:
			_world = null)
	if is_client():
		for b in get_tree().get_nodes_in_group("boxes"):
			if b.net_id != 0:
				_boxes[b.net_id] = b
		_c_ready.rpc_id(1)
	elif is_host():
		for id in peers:
			if peers[id].ready:
				_make_proxy(id)


## Host: every box gets a fresh session id (ids in an old save mean nothing now).
func register_box(b: Node) -> void:
	b.net_id = new_id()
	_boxes[b.net_id] = b


func _process(delta: float) -> void:
	if mode == Mode.OFFLINE or _world == null or not is_instance_valid(_world):
		return
	_fast_t -= delta
	_slow_t -= delta
	if is_host():
		if _fast_t <= 0.0:
			_fast_t = FAST
			if not peers.is_empty():
				_h_fast.rpc(_fast_packet())
		if _slow_t <= 0.0:
			_slow_t = SLOW
			if not peers.is_empty():
				var s := _slow_packet(false)
				if not s.is_empty():
					_h_slow.rpc(s)
	else:
		if _fast_t <= 0.0:
			_fast_t = FAST
			var p: Player = _world.player
			if p:
				_c_pose.rpc_id(1, p.global_position, p.yaw(), p.pitch())
		_smooth_boxes(delta)


# ------------------------------------------------------------------------- host: packets
func _fast_packet() -> Array:
	var players := []
	var me: Player = _world.player
	if me:
		players.append([1, me.global_position, me.yaw(), me.pitch(), _held_id(me)])
	for id in _proxies:
		var px: Player = _proxies[id]
		players.append([id, px.global_position, px.yaw(), px.pitch(), _held_id(px)])
	var boxes := []
	for nid in _boxes.keys():
		var b = _boxes[nid]
		if not is_instance_valid(b) or not b.is_inside_tree():
			_boxes.erase(nid)
			continue
		var t: Transform3D = b.global_transform
		var last = _sent_xf.get(nid)
		if last == null or not (last as Transform3D).is_equal_approx(t):
			_sent_xf[nid] = t
			boxes.append([nid, t])
	var custs := []
	for c in get_tree().get_nodes_in_group("customers"):
		var cid := _customer_id(c)
		var clip := ""
		var speed := 1.0
		if c.avatar and c.avatar.anim:
			clip = c.avatar.anim.current_animation
			speed = c.avatar.anim.speed_scale
		var bubble := ""
		if c._bubble and c._bubble.visible:
			bubble = c._bubble.text
		custs.append([cid, c.avatar.path if c.avatar else "", c.global_position, c.rotation.y, clip, speed, bubble])
	return [players, boxes, custs]


func _customer_id(c: Node) -> int:
	var k := c.get_instance_id()
	if not _cust_ids.has(k):
		_cust_ids[k] = new_id()
	return _cust_ids[k]


func _held_id(p: Player) -> int:
	return p.held.net_id if p.held and is_instance_valid(p.held) else 0


## Changed state since the last broadcast (everything when `full`).
func _slow_packet(full: bool) -> Dictionary:
	var out := {}
	var g := Game.to_dict()
	g.erase("minutes")
	g["day_over"] = Game.day_over
	var hist: Array = g["history"]
	g.erase("history")
	if _changed("game", g, full):
		out["game"] = g
	if _changed("history", hist.size(), full):
		out["history"] = hist
	out["minutes"] = Game.minutes
	var persist := {}
	for n in get_tree().get_nodes_in_group("persist"):
		if n.has_method("save_state") and n.get("persist_id"):
			var s: Dictionary = n.save_state()
			if _changed("p:" + n.persist_id, s, full):
				persist[n.persist_id] = s
	if not persist.is_empty():
		out["persist"] = persist
	var furn := []
	for f in get_tree().get_nodes_in_group("furniture"):
		if f.has_method("save_state"):
			furn.append(f.save_state())
	if _changed("furniture", furn, full):
		out["furniture"] = furn
	var boxes := {}
	for nid in _boxes:
		var b = _boxes[nid]
		if is_instance_valid(b) and b.is_inside_tree():
			boxes[nid] = [b.sku, b.count, b.is_open, b.sealed, b.held]
	if _changed("boxes", boxes, full):
		out["boxes"] = boxes
	var regs := {}
	for r in get_tree().get_nodes_in_group("register"):
		var s: Dictionary = r.net_state()
		var path := String(_world.get_path_to(r))
		if _changed("r:" + path, s, full):
			regs[path] = s
	if not regs.is_empty():
		out["registers"] = regs
	return out


func _changed(key: String, value: Variant, full: bool) -> bool:
	var h := var_to_str(value).hash()
	if full:
		_hash[key] = h
		return true
	if _hash.get(key, -1) == h:
		return false
	_hash[key] = h
	return true


# ------------------------------------------------------------------------- host: friends
@rpc("any_peer", "reliable")
func _c_hello(friend_name: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	peers[id] = {"name": friend_name, "ready": false}
	var data := SaveSystem.snapshot()
	# boxes and customers carry their session ids so the mirror can follow them
	var bytes := var_to_bytes(data).compress(FileAccess.COMPRESSION_ZSTD)
	_h_welcome.rpc_id(id, bytes, var_to_bytes(data).size(), id)
	state_changed.emit()


@rpc("any_peer", "reliable")
func _c_ready() -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if not peers.has(id):
		return
	peers[id].ready = true
	if _world:
		_make_proxy(id)
		Game.notify.emit(tr("NOTIFY_FRIEND_JOINED"), "good")
		# everything once, so a late joiner is in step
		var saved := _hash.duplicate()
		var s := _slow_packet(true)
		_hash = saved
		_h_slow.rpc_id(id, s)
	state_changed.emit()


func _make_proxy(id: int) -> void:
	if _proxies.has(id) or _world == null:
		return
	var px := Player.new()
	px.remote_peer = id
	px.name = "Friend%d" % id
	_world.add_child(px)
	var spawn: Vector3 = _world.player.global_position if _world.player else Vector3(8, 0.1, 2)
	px.global_position = spawn
	px.request_panel.connect(func(panel: String, data: Variant): _send_panel(id, panel, data))
	_proxies[id] = px
	var av := PEER_SCRIPT.new()
	av.peer_id = id
	px.add_child(av)


func _drop_proxy(id: int) -> void:
	if not _proxies.has(id):
		return
	var px: Player = _proxies[id]
	_proxies.erase(id)
	if is_instance_valid(px):
		if px.held and is_instance_valid(px.held):
			px.drop()
		px.queue_free()


func _drop_avatar(id: int) -> void:
	if _avatars.has(id):
		if is_instance_valid(_avatars[id]):
			_avatars[id].queue_free()
		_avatars.erase(id)


func _send_panel(id: int, panel: String, data: Variant) -> void:
	var d: Variant = data
	if data is Node:
		d = {"__node": String(_world.get_path_to(data))}
	_h_panel.rpc_id(id, panel, d)


@rpc("any_peer", "unreliable_ordered")
func _c_pose(pos: Vector3, p_yaw: float, p_pitch: float) -> void:
	var px: Player = _proxies.get(multiplayer.get_remote_sender_id())
	if px:
		px.net_pose(pos, p_yaw, p_pitch)


@rpc("any_peer", "reliable")
func _c_fire(action: String, pos: Vector3, p_yaw: float, p_pitch: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	var px: Player = _proxies.get(id)
	if px == null:
		return
	px.net_pose(pos, p_yaw, p_pitch)
	acting_peer = id
	px.remote_fire(action)
	acting_peer = 0


const GAME_CALLS := ["set_price", "place_order", "buy_animal", "buy_furniture", "set_store_open"]


@rpc("any_peer", "reliable")
func _c_game(method: String, args: Array) -> void:
	if not is_host() or not method in GAME_CALLS:
		return
	acting_peer = multiplayer.get_remote_sender_id()
	var r: Variant = Game.callv(method, args)
	# buy_animal reports its refusal as a key instead of a notification
	if method == "buy_animal" and r is String and r != "":
		Game.notify.emit(tr(r), "warn")
	acting_peer = 0


@rpc("any_peer", "reliable")
func _c_next_day() -> void:
	if is_host() and _world and Game.day_over:
		_world.start_next_day()


@rpc("any_peer", "reliable")
func _c_place(id: String, moving_uid: String, xf: Transform3D) -> void:
	if not is_host() or _world == null:
		return
	acting_peer = multiplayer.get_remote_sender_id()
	if moving_uid != "":
		var f := _world.furniture_root.get_node_or_null("F_" + moving_uid) as Furniture
		if f and not f.is_busy():
			f.global_transform = xf
			f.set_moving(false)
	elif Game.take_furniture(id):
		var f := Furniture.create(id, Game.next_uid())
		_world.add_furniture(f, xf)
		Game.report("place_furniture")
	Sfx.play_at("place_box_1", xf.origin + Vector3.UP * 0.3, -2.0)
	_world.rebake_navigation()
	acting_peer = 0
	_hash.erase("furniture")     # resend: the friend's copy may have guessed wrong
	_hash.erase("game")


@rpc("any_peer", "reliable")
func _c_store_away(uid: String) -> void:
	if not is_host() or _world == null:
		return
	var f := _world.furniture_root.get_node_or_null("F_" + uid) as Furniture
	_hash.erase("furniture")
	if f == null or f.item_count() > 0 or f.is_busy():
		return
	Game.return_furniture(f.furniture_id)
	f.remove_from_group("furniture")
	f.queue_free()
	_world.rebake_navigation.call_deferred()


@rpc("any_peer", "reliable")
func _c_register(path: String, kind: String, amount: float) -> void:
	if not is_host() or _world == null:
		return
	var r := _world.get_node_or_null(path)
	if r == null:
		return
	acting_peer = multiplayer.get_remote_sender_id()
	if kind == "card":
		r.submit_card(amount)
	else:
		r.submit_change(amount)
	acting_peer = 0


func _on_game_notify(text: String, kind: String) -> void:
	if not is_host() or peers.is_empty():
		return
	if acting_peer != 0:
		if peers.has(acting_peer):
			_h_notify.rpc_id(acting_peer, text, kind)
	else:
		_h_notify.rpc(text, kind)


func _on_day_summary(summary: Dictionary) -> void:
	if is_host() and not peers.is_empty():
		_h_summary.rpc(summary)


# ------------------------------------------------------------------------- client: requests
## Client side of a Game call: true when it was sent to the host (the caller stops).
func forward(method: String, args: Array) -> bool:
	if not is_client():
		return false
	_c_game.rpc_id(1, method, args)
	return true


func send_fire(action: String, p: Player) -> void:
	_c_fire.rpc_id(1, action, p.global_position, p.yaw(), p.pitch())


func send_place(id: String, moving_uid: String, xf: Transform3D) -> void:
	_c_place.rpc_id(1, id, moving_uid, xf)


func send_store_away(uid: String) -> void:
	_c_store_away.rpc_id(1, uid)


func send_next_day() -> void:
	_c_next_day.rpc_id(1)


## Card / cash at a mirrored checkout (already checked against the mirror): runs on the host.
func send_register(reg: Node, kind: String, amount: float) -> void:
	_c_register.rpc_id(1, String(_world.get_path_to(reg)), kind, amount)


# ------------------------------------------------------------------------- client: receiving
@rpc("authority", "reliable")
func _h_welcome(bytes: PackedByteArray, raw_size: int, _my_id: int) -> void:
	var data = bytes_to_var(bytes.decompress(raw_size, FileAccess.COMPRESSION_ZSTD))
	if not data is Dictionary:
		leave()
		status = "COOP_ERR_LOST"
		state_changed.emit()
		return
	status = ""
	# start next to the host, a little to the side
	var pl: Dictionary = data.get("player", {})
	var pos: Array = pl.get("pos", [8.0, 0.1, 2.0])
	pl["pos"] = [float(pos[0]) + 0.7, float(pos[1]) + 0.05, float(pos[2]) + 0.5]
	data["player"] = pl
	SaveSystem.prepare_snapshot(data)
	Game.clock_running = false
	joined.emit()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/game/game.tscn")


@rpc("authority", "reliable")
func _h_panel(panel: String, data: Variant) -> void:
	if _world == null:
		return
	var d: Variant = data
	if data is Dictionary and data.has("__node"):
		d = _world.get_node_or_null(NodePath(data["__node"]))
		if d == null:
			return
	_world.hud.open_panel(panel, d)


@rpc("authority", "reliable")
func _h_notify(text: String, kind: String) -> void:
	if _world:
		_world.hud.toast(text, kind)


@rpc("authority", "reliable")
func _h_summary(summary: Dictionary) -> void:
	if _world:
		Game.day_over = true
		_world.hud.open_panel("summary", summary)


@rpc("authority", "unreliable_ordered")
func _h_fast(data: Array) -> void:
	if _world == null:
		return
	var me := multiplayer.get_unique_id()
	# players
	var seen := {}
	for e: Array in data[0]:
		var id: int = e[0]
		seen[id] = true
		if id == me:
			_follow_my_held(int(e[4]))
			continue
		var av = _avatars.get(id)
		if av == null or not is_instance_valid(av):
			av = PEER_SCRIPT.new()
			av.peer_id = id
			av.standalone = true
			_world.add_child(av)
			_avatars[id] = av
		av.net_pose(e[1], e[2], e[3])
	for id in _avatars.keys():
		if not seen.has(id):
			_drop_avatar(id)
	# boxes
	for e: Array in data[1]:
		_box_targets[int(e[0])] = e[1]
	# customers
	var live := {}
	for e: Array in data[2]:
		var cid: int = e[0]
		live[cid] = true
		var p = _puppets.get(cid)
		if p == null or not is_instance_valid(p):
			p = PUPPET_SCRIPT.new()
			p.setup(e[1])
			_world.add_child(p)
			p.global_position = e[2]
			_puppets[cid] = p
		p.net_update(e[2], e[3], e[4], e[5], e[6])
	for cid in _puppets.keys():
		if not live.has(cid):
			if is_instance_valid(_puppets[cid]):
				_puppets[cid].queue_free()
			_puppets.erase(cid)


@rpc("authority", "reliable")
func _h_slow(data: Dictionary) -> void:
	if _world == null:
		return
	if data.has("game"):
		var g: Dictionary = data["game"]
		if data.has("history"):
			g["history"] = data["history"]
		Game.net_apply(g)
	elif data.has("history"):
		Game.history = data["history"]
	if data.has("minutes"):
		Game.net_minutes(float(data["minutes"]))
	if data.has("furniture"):
		_apply_furniture(data["furniture"])
	if data.has("persist"):
		var states: Dictionary = data["persist"]
		for n in get_tree().get_nodes_in_group("persist"):
			if states.has(n.persist_id):
				if n.has_method("net_apply"):
					n.net_apply(states[n.persist_id])
				else:
					n.load_state(states[n.persist_id])
	if data.has("boxes"):
		_apply_boxes(data["boxes"])
	if data.has("registers"):
		var regs: Dictionary = data["registers"]
		for path in regs:
			var r := _world.get_node_or_null(NodePath(path))
			if r:
				r.net_apply(regs[path])


func _apply_furniture(list: Array) -> void:
	var want := {}
	for e: Dictionary in list:
		want[String(e.uid)] = e
	for f in get_tree().get_nodes_in_group("furniture"):
		if not want.has(f.uid):
			f.remove_from_group("furniture")
			f.queue_free()
			continue
		var e: Dictionary = want[f.uid]
		want.erase(f.uid)
		var p: Array = e.pos
		var target := Vector3(float(p[0]), f.position.y, float(p[1]))
		if f.position.distance_to(target) > 0.002 or absf(f.rotation_degrees.y - float(e.rot)) > 0.5:
			f.position = target
			f.rotation_degrees.y = float(e.rot)
			f.set_moving(false)
	for uid in want:
		_world.spawn_furniture(want[uid])
	_world.rebake_navigation()


func _apply_boxes(list: Dictionary) -> void:
	for nid in _boxes.keys():
		if not list.has(nid):
			var b = _boxes[nid]
			_boxes.erase(nid)
			_box_targets.erase(nid)
			if is_instance_valid(b):
				if _world.player and _world.player.held == b:
					_world.player.net_hold(null)
				b.queue_free()
	for nid in list:
		var e: Array = list[nid]
		var b = _boxes.get(nid)
		if b == null or not is_instance_valid(b):
			b = ShippingBox.create(e[0], int(e[1]))
			b.net_id = int(nid)
			b.is_open = bool(e[2])
			b.sealed = bool(e[3])
			var t = _box_targets.get(nid)
			if t != null:
				b.transform = t
			_world.add_child(b)
			_boxes[nid] = b
			if bool(e[4]):
				b.set_held(true)
		elif not (_world.player and _world.player.held == b):
			b.net_apply(String(e[0]), int(e[1]), bool(e[2]), bool(e[3]), bool(e[4]))
		else:
			b.net_apply(String(e[0]), int(e[1]), bool(e[2]), bool(e[3]), true)
	if _my_held != 0:
		_follow_my_held(_my_held)


func _follow_my_held(nid: int) -> void:
	var p: Player = _world.player
	if p == null:
		return
	_my_held = nid
	var b = _boxes.get(nid) if nid != 0 else null
	if b != null and not is_instance_valid(b):
		b = null
	if p.held != b:
		p.net_hold(b)


func _smooth_boxes(delta: float) -> void:
	var w := 1.0 - exp(-14.0 * delta)
	var mine = _world.player.held if _world.player else null
	for nid in _box_targets:
		var b = _boxes.get(nid)
		if b == null or not is_instance_valid(b) or b == mine:
			continue
		var t: Transform3D = _box_targets[nid]
		var c: Transform3D = b.global_transform
		if c.origin.distance_to(t.origin) > 3.0:
			b.global_transform = t
			continue
		c.origin = c.origin.lerp(t.origin, w)
		c.basis = Basis(c.basis.get_rotation_quaternion().slerp(t.basis.get_rotation_quaternion(), w))
		b.global_transform = c
