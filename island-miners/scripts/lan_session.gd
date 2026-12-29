class_name LanSession
extends Node
## Multiplayer on a local network: finding games, the lobby and the match link.
##
## The creator's device is the host. It alone runs the rules and the AIs; the
## others send their steering and build requests and show what the host reports.
## Every device must hold this node at the same path, or calls won't arrive.

signal lobby_changed
signal games_changed
signal match_ready(config: Dictionary)
## The session is over: refused, no answer, or the host left.
signal ended(reason: String)

const PORT := 24640
const DISCOVERY_PORT := 24641
## Raise this when devices with the old version could no longer play along.
const PROTOCOL := 6
const QUERY := "island-miners?"
const REPLY := "island-miners!"
const MIN_PLAYERS := 2
const MAX_PLAYERS := 6
const SEND_INTERVAL := 0.05
const LOAD_TIMEOUT := 15.0
const CONNECT_TIMEOUT := 8.0
## x, y, yaw, speed, throttle, steer, resources, total mined
const VALUES_PER_FACTION := 8

enum State { IDLE, SEARCHING, CONNECTING, LOBBY, MATCH }

var state := State.IDLE
var is_host := false
## Number of competitors, people and AIs together. Set by the creator.
var capacity := 4
## Index into Volcano.ACTIVITY_NAMES. Set by the creator.
var volcano_activity := 0
## Names of the people in the lobby; the host is always first.
var names: Array = []
## Games found while searching: address -> {name, players, capacity, seen}.
var games: Dictionary[String, Dictionary] = {}

var game: Game

## Host: peer ids in the same order as `names`.
var _peers: Array[int] = []
var _loaded: Dictionary[int, bool] = {}
## Random per game, so one host seen on two networks is listed once.
var _game_id := ""
var _udp: PacketPeerUDP
var _timer := 0.0
var _query_timer := 0.0
var _load_wait := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_end.bind("Could not reach that game"))
	multiplayer.server_disconnected.connect(_end.bind("The host left the game"))


func is_active() -> bool:
	return state != State.IDLE


# --- Creating and joining ---------------------------------------------------

func create(player_name: String) -> bool:
	close()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	is_host = true
	_game_id = str(randi())
	state = State.LOBBY
	names = [player_name]
	volcano_activity = Settings.volcano_activity
	_peers = [1]
	_udp = PacketPeerUDP.new()
	if _udp.bind(DISCOVERY_PORT) != OK:
		push_warning("Discovery port is taken: others must type the address")
		_udp = null
	else:
		# On Android this also takes the lock needed to receive broadcasts.
		_udp.set_broadcast_enabled(true)
	lobby_changed.emit()
	return true


func search() -> void:
	close()
	state = State.SEARCHING
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	_udp.bind(0)
	_query_timer = 0.0


func join(address: String) -> bool:
	close()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	state = State.CONNECTING
	_timer = CONNECT_TIMEOUT
	return true


func close() -> void:
	state = State.IDLE
	is_host = false
	game = null
	names = []
	games.clear()
	_peers.clear()
	_loaded.clear()
	if _udp:
		_udp.close()
		_udp = null
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null


func set_capacity(count: int) -> void:
	capacity = clampi(count, maxi(MIN_PLAYERS, names.size()), MAX_PLAYERS)
	_share_lobby()


func set_volcano(activity: int) -> void:
	volcano_activity = activity
	_share_lobby()


func rename_host(player_name: String) -> void:
	names[0] = player_name
	_share_lobby()


## Addresses others can type when the game does not show up by itself.
static func local_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or _is_172_private(a):
			out.append(a)
	return out


static func _is_172_private(a: String) -> bool:
	var parts := a.split(".")
	return parts.size() == 4 and parts[0] == "172" and int(parts[1]) >= 16 and int(parts[1]) <= 31


func _process(delta: float) -> void:
	match state:
		State.SEARCHING:
			_search_step(delta)
		State.CONNECTING:
			_timer -= delta
			if _timer <= 0.0:
				_end("Could not reach that game")
		State.LOBBY:
			if is_host and _udp:
				_answer_queries()
		State.MATCH:
			_match_step(delta)


func _search_step(delta: float) -> void:
	_query_timer -= delta
	if _query_timer <= 0.0:
		_query_timer = 1.0
		# Phones can have several networks at once, so aim at each of them too.
		var targets: Array[String] = ["255.255.255.255", "127.0.0.1"]
		for a in local_addresses():
			targets.append(a.substr(0, a.rfind(".")) + ".255")
		for t in targets:
			_udp.set_dest_address(t, DISCOVERY_PORT)
			_udp.put_packet(QUERY.to_utf8_buffer())
	var changed := false
	while _udp.get_available_packet_count() > 0:
		var data := _udp.get_packet()
		var from := _udp.get_packet_ip()
		if data.size() > 512 or not from.is_valid_ip_address():
			continue
		var info: Variant = JSON.parse_string(data.get_string_from_utf8())
		if not (info is Dictionary) or info.get("app") != REPLY or info.get("protocol") != PROTOCOL:
			continue
		games[from] = {
			"id": str(info.get("id")),
			"name": Settings.clean_name(str(info.get("name", ""))),
			"players": int(info.get("players", 0)),
			"capacity": int(info.get("capacity", 0)),
			"seen": Time.get_ticks_msec(),
		}
		changed = true
	for address: String in games.keys():
		var g := games[address]
		# One host can answer on several addresses: show it once.
		var twin := games.keys().any(func(o: String) -> bool: return o < address and games[o].id == g.id)
		if twin or Time.get_ticks_msec() - int(g.seen) > 3500:
			games.erase(address)
			changed = true
	if changed:
		games_changed.emit()


func _answer_queries() -> void:
	while _udp.get_available_packet_count() > 0:
		var data := _udp.get_packet()
		if data.size() != QUERY.length() or data.get_string_from_utf8() != QUERY:
			continue
		_udp.set_dest_address(_udp.get_packet_ip(), _udp.get_packet_port())
		_udp.put_packet(JSON.stringify({
			"app": REPLY, "protocol": PROTOCOL, "id": _game_id,
			"name": names[0], "players": names.size(), "capacity": capacity,
		}).to_utf8_buffer())


func _end(reason: String) -> void:
	if state == State.IDLE:
		return
	state = State.IDLE
	# This often runs inside a network callback, where closing is not safe.
	_finish_end.call_deferred(reason)


func _finish_end(reason: String) -> void:
	# The player may have moved on to something else in the meantime.
	if state == State.IDLE:
		close()
		ended.emit(reason)


# --- Lobby ------------------------------------------------------------------

func _on_connected() -> void:
	_register.rpc_id(1, Settings.player_name, PROTOCOL)


@rpc("any_peer", "call_remote", "reliable")
func _register(player_name: String, protocol: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_host or _peers.has(id):
		return
	var problem := ""
	if protocol != PROTOCOL:
		problem = "The host has another version of the game"
	elif state != State.LOBBY:
		problem = "That game has already started"
	elif names.size() >= capacity:
		problem = "That game is full"
	if problem != "":
		_refuse.rpc_id(id, problem)
		return
	var wanted := Settings.clean_name(player_name)
	var unique := wanted
	var n := 2
	while names.has(unique):
		unique = "%s %d" % [wanted, n]
		n += 1
	names.append(unique)
	_peers.append(id)
	Sound.play(&"join")
	_share_lobby()


@rpc("authority", "call_remote", "reliable")
func _refuse(reason: String) -> void:
	_end(reason)


func _share_lobby() -> void:
	if is_host:
		for id in _peers:
			if id != 1:
				_lobby.rpc_id(id, names, capacity, volcano_activity)
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _lobby(all_names: Array, count: int, volcano: int) -> void:
	volcano_activity = clampi(volcano, 0, Volcano.ACTIVITY_NAMES.size() - 1)
	state = State.LOBBY
	names = all_names
	capacity = count
	lobby_changed.emit()


func _on_peer_disconnected(id: int) -> void:
	var i := _peers.find(id)
	if not is_host or i < 0:
		return
	if state == State.LOBBY:
		_peers.remove_at(i)
		names.remove_at(i)
		_share_lobby()
	elif state == State.MATCH:
		# Keep the order: the index is also the faction number.
		_peers[i] = 0
		_replace_with_ai(i)
		for other in _peers:
			if other > 1:
				_player_left.rpc_id(other, i)


# --- Match ------------------------------------------------------------------

## Host only: fills the open spots with AIs and starts for everyone.
func start_match() -> void:
	if not is_host or state != State.LOBBY:
		return
	var roster := []
	for i in capacity:
		var human := i < names.size()
		roster.append({"name": names[i] if human else Faction.NAMES[i], "human": human})
	var layout := World.make_layout(randi(), capacity)
	state = State.MATCH
	if _udp:
		_udp.close()
		_udp = null
	for i in range(1, _peers.size()):
		_start.rpc_id(_peers[i], {"roster": roster, "layout": layout, "you": i, "volcano": volcano_activity})
	_load_wait = LOAD_TIMEOUT
	match_ready.emit({"roster": roster, "layout": layout, "you": 0, "volcano": volcano_activity})


@rpc("authority", "call_remote", "reliable")
func _start(config: Dictionary) -> void:
	state = State.MATCH
	match_ready.emit(config)
	_report_loaded.rpc_id(1)


## Called by Main once the match exists on this device.
func attach(g: Game) -> void:
	game = g
	_timer = 0.0
	game.is_waiting = true
	if is_host:
		game.built.connect(_on_built)
		game.fired.connect(_on_fired)
		game.eliminated.connect(_on_eliminated)
		game.erupted.connect(_on_erupted)
		game.health_changed.connect(_on_health_changed)
	else:
		game.build_requested.connect(func(type: StringName, spot: Vector2) -> void:
			_request_build.rpc_id(1, type, spot))


@rpc("any_peer", "call_remote", "reliable")
func _report_loaded() -> void:
	_loaded[multiplayer.get_remote_sender_id()] = true


func _match_step(delta: float) -> void:
	if game == null:
		return
	if is_host and game.is_waiting:
		_load_wait -= delta
		if _load_wait <= 0.0 or _peers.all(func(id: int) -> bool: return id <= 1 or _loaded.has(id)):
			game.is_waiting = false
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = SEND_INTERVAL
	if not is_host:
		_steer.rpc_id(1, game.player.vehicle.throttle, game.player.vehicle.steer)
	elif not game.is_waiting:
		var state_now := _pack()
		for id in _peers:
			if id > 1:
				_snapshot.rpc_id(id, state_now)


func _pack() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for f in game.factions:
		var v := f.vehicle
		var p := v.ground_pos()
		out.append_array([p.x, p.y, v.yaw, v.speed, v.throttle, v.steer, f.resources, f.total_mined])
	return out


@rpc("authority", "call_remote", "unreliable_ordered")
func _snapshot(values: PackedFloat32Array) -> void:
	if game == null or values.size() != game.factions.size() * VALUES_PER_FACTION:
		return
	game.is_waiting = false
	for i in game.factions.size():
		var f := game.factions[i]
		var o := i * VALUES_PER_FACTION
		f.vehicle.set_net_target(Vector2(values[o], values[o + 1]), values[o + 2], values[o + 3])
		if not f.is_player:
			f.vehicle.throttle = values[o + 4]
			f.vehicle.steer = values[o + 5]
		f.resources = values[o + 6]
		f.total_mined = values[o + 7]


## The faction of whoever sent the current call, or null.
func _sender() -> Faction:
	var i := _peers.find(multiplayer.get_remote_sender_id())
	return game.factions[i] if is_host and game and i > 0 else null


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _steer(throttle: float, steer: float) -> void:
	var f := _sender()
	if f and is_finite(throttle) and is_finite(steer):
		f.vehicle.throttle = clampf(throttle, -1.0, 1.0)
		f.vehicle.steer = clampf(steer, -1.0, 1.0)


@rpc("any_peer", "call_remote", "reliable")
func _request_build(type: StringName, spot: Vector2) -> void:
	var f := _sender()
	if f == null or game.is_waiting or not BuildingTypes.DATA.has(type) or not spot.is_finite():
		return
	# Their screen can be a moment behind, but not by more than this.
	if spot.distance_to(game.build_spot(f)) > 8.0:
		return
	var problem := game.build_problem(type, f, spot)
	if problem == "":
		game.try_build(type, f, spot)
	else:
		_build_refused.rpc_id(multiplayer.get_remote_sender_id(), problem)


@rpc("authority", "call_remote", "reliable")
func _build_refused(reason: String) -> void:
	if game:
		game.message.emit(reason, UIKit.TEXT)


func _on_built(type: StringName, f: Faction, spot: Vector2, facing: float) -> void:
	for id in _peers:
		if id > 1:
			_built.rpc_id(id, type, f.index, spot, facing)


@rpc("authority", "call_remote", "reliable")
func _built(type: StringName, faction_index: int, spot: Vector2, facing: float) -> void:
	if game:
		game.place_building(type, game.factions[faction_index], spot, facing)


func _on_fired(gun: Building, target: Building) -> void:
	for id in _peers:
		if id > 1:
			_fired.rpc_id(id, gun.id, target.id)


@rpc("authority", "call_remote", "reliable")
func _fired(gun_id: int, target_id: int) -> void:
	if game and game.buildings.has(gun_id) and game.buildings.has(target_id):
		game.fire(game.buildings[gun_id], game.buildings[target_id])


func _on_eliminated(f: Faction) -> void:
	for id in _peers:
		if id > 1:
			_eliminated.rpc_id(id, f.index)


@rpc("authority", "call_remote", "reliable")
func _eliminated(faction_index: int) -> void:
	if game:
		game.eliminate(game.factions[faction_index])


func _on_erupted(target: Building) -> void:
	for id in _peers:
		if id > 1:
			_erupted.rpc_id(id, target.id)


@rpc("authority", "call_remote", "reliable")
func _erupted(target_id: int) -> void:
	if game and game.buildings.has(target_id):
		game.erupt(game.buildings[target_id])


func _on_health_changed(b: Building) -> void:
	for id in _peers:
		if id > 1:
			_health.rpc_id(id, b.id, b.health)


@rpc("authority", "call_remote", "reliable")
func _health(building_id: int, value: float) -> void:
	if game and game.buildings.has(building_id):
		game.set_health(game.buildings[building_id], value)


@rpc("authority", "call_remote", "reliable")
func _player_left(faction_index: int) -> void:
	_replace_with_ai(faction_index)


func _replace_with_ai(faction_index: int) -> void:
	if game:
		var f := game.factions[faction_index]
		game.message.emit("%s left, an AI takes over" % f.name, f.color)
		game.hand_to_ai(f)
