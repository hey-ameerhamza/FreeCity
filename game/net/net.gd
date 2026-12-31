extends Node
## Online play. Talks to the FreeCity API over HTTPS for accounts, friends,
## parties and matchmaking, then joins a dedicated server over ENet.

signal chat(who: String, text: String)
signal account_changed
signal party_changed
signal joined
signal left(reason: String)

const RATE := 1.0 / 20.0
const PROTOCOL := 2
var token := ""
var account := {}
var party := {}
var friends: Array = []
var invites: Array = []
var remotes := {}
var session := {}
var last_error := ""
var _peer: ENetMultiplayerPeer
var _t := 0.0
var _poll := 0.0
var _started := ""
var _push_t := 0.0
var _pending_profile := {}
var _ticket := ""
var _polling := false

func _ready() -> void:
	multiplayer.connected_to_server.connect(func() -> void: _hello.rpc_id(1, _ticket, PROTOCOL, identity()))
	multiplayer.connection_failed.connect(func() -> void: disconnect_now("The game server could not be reached."))
	multiplayer.server_disconnected.connect(func() -> void: disconnect_now("The session ended."))

func online() -> bool: return not session.is_empty()
func signed_in() -> bool: return token != ""

# --- HTTP API ---------------------------------------------------------------

func api(method: int, path: String, body: Variant = null) -> Dictionary:
	var h := HTTPRequest.new()
	h.timeout = 8.0
	add_child(h)
	var head := PackedStringArray(["Content-Type: application/json", "User-Agent: FreeCity-Client"])
	if token != "": head.append("Authorization: Bearer " + token)
	var err := h.request(str(Settings.data.account.api) + path, head, method, "" if body == null else JSON.stringify(body))
	if err != OK:
		h.queue_free()
		last_error = "Couldn't start the request."
		return {"ok": false}
	var r: Array = await h.request_completed
	h.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		last_error = "Online services can't be reached right now."
		return {"ok": false, "status": 0}
	var d: Variant = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	var out: Dictionary = d if d is Dictionary else {}
	out.ok = r[1] >= 200 and r[1] < 300
	out.status = r[1]
	if not out.ok:
		last_error = str(out.get("error", "Something went wrong (%d)." % r[1]))
		if r[1] == 401: sign_out()
	return out

func sign_in(user: String, password: String, create: bool) -> bool:
	var r := await api(HTTPClient.METHOD_POST, "/v1/auth/register" if create else "/v1/auth/login", {"username": user, "password": password})
	if not r.ok: return false
	token = r.token
	account = r.user
	Settings.put("account", "name", user)
	if r.get("profile") is Dictionary and not (r.profile as Dictionary).is_empty(): Game.merge(r.profile)
	else: push_profile(Game.p)
	Game.p.name = account.username
	account_changed.emit()
	await refresh()
	return true

func sign_out() -> void:
	token = ""
	account = {}
	party = {}
	friends = []
	account_changed.emit()

func push_profile(p: Dictionary) -> void:
	if signed_in(): _pending_profile = p.duplicate(true)

func refresh() -> void:
	if not signed_in() or _polling: return
	_polling = true
	var r := await api(HTTPClient.METHOD_GET, "/v1/state")
	_polling = false
	if not r.ok: return
	friends = r.friends
	invites = r.invites
	party = r.party if r.party is Dictionary else {}
	party_changed.emit()
	if party.get("match") is Dictionary and not online():
		var m: Dictionary = party["match"]
		if _started != m.id:
			_started = m.id
			join(m.host, int(m.port), m.ticket)

func act(path: String, body := {}) -> bool:
	var r := await api(HTTPClient.METHOD_POST, path, body)
	await refresh()
	return r.ok

# --- Session ----------------------------------------------------------------

func identity() -> Dictionary:
	return {"character": Game.p.character, "outfit": Game.p.outfit}

func join(host: String, port: int, ticket: String) -> void:
	_ticket = ticket
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_client(host, port) != OK:
		last_error = "The game server could not be reached."
		left.emit(last_error)
		return
	multiplayer.multiplayer_peer = _peer

func disconnect_now(why := "") -> void:
	var was := online()
	session = {}
	for id: int in remotes: if is_instance_valid(remotes[id]): remotes[id].queue_free()
	remotes.clear()
	if _peer: _peer.close()
	_peer = null
	multiplayer.multiplayer_peer = null
	if was or why != "": left.emit(why)

func leave() -> void:
	disconnect_now()
	if signed_in() and not party.is_empty(): await act("/v1/party/leave")

func _process(dt: float) -> void:
	if Game.is_server(): return
	_poll -= dt
	if signed_in() and _poll <= 0.0:
		_poll = 2.0 if not party.is_empty() and not online() else 12.0
		refresh()
	_push_t -= dt
	if not _pending_profile.is_empty() and _push_t <= 0.0:
		_push_t = 10.0
		var p := _pending_profile
		_pending_profile = {}
		api(HTTPClient.METHOD_PUT, "/v1/profile", p)
	if not online() or Game.player == null: return
	_t += dt
	if _t >= RATE:
		_t = 0.0
		_state.rpc_id(1, _pack())

func _pack() -> Array:
	var pl := Game.player as Player
	if pl.vehicle:
		var v := pl.vehicle
		return [1, v.global_position, v.global_basis.get_rotation_quaternion(), v.linear_velocity, v.model, v.paint, v.steer, v.brake > .05, v.lights, v.rpm]
	return [0, pl.global_position, pl.human.rotation.y, pl.human.speed, pl.human.mode, pl.pitch, pl.human.move_angle, Weapon.ORDER.find(pl.combat.id), pl.human.aiming or pl.human.guard, pl.combat.last_act, pl.combat.act_seq]

func send_identity() -> void: if online(): _identity.rpc_id(1, identity())
func send_chat(t: String) -> void:
	if online(): _chat_up.rpc_id(1, t)
	else: chat.emit(Game.p.name, t)
func party_event(t: String) -> void: if online(): _event_up.rpc_id(1, t)

# Client -> server. Bodies live in server.gd; the client side is a stub.
@rpc("any_peer", "reliable") func _hello(ticket: String, protocol: int, who: Dictionary) -> void: _srv("on_hello", [ticket, protocol, who])
@rpc("any_peer", "unreliable_ordered", "call_remote", 1) func _state(s: Array) -> void: _srv("on_state", [s])
@rpc("any_peer", "reliable") func _identity(who: Dictionary) -> void: _srv("on_identity", [who])
@rpc("any_peer", "reliable") func _chat_up(t: String) -> void: _srv("on_chat", [t])
@rpc("any_peer", "reliable") func _event_up(t: String) -> void: _srv("on_event", [t])

func _srv(fn: String, args: Array) -> void:
	if server: server.callv(fn, [multiplayer.get_remote_sender_id()] + args)
var server: Node = null

# Server -> client.
@rpc("authority", "reliable") func _welcome(info: Dictionary, people: Dictionary) -> void:
	session = info
	for id: int in people: _add(id, people[id])
	joined.emit()

@rpc("authority", "reliable") func _refused(why: String) -> void: disconnect_now(why)
@rpc("authority", "reliable") func _enter(id: int, who: Dictionary) -> void:
	_add(id, who)
	Game.toast.emit("%s joined" % who.name, "", "info")
@rpc("authority", "reliable") func _exit(id: int) -> void:
	if remotes.has(id):
		Game.toast.emit("%s left" % remotes[id].display_name, "", "info")
		remotes[id].queue_free()
		remotes.erase(id)
@rpc("authority", "reliable") func _who(id: int, who: Dictionary) -> void: if remotes.has(id): remotes[id].apply_identity(who)
@rpc("authority", "unreliable_ordered", "call_remote", 1) func _snapshot(all: Dictionary) -> void:
	for id: int in all: if remotes.has(id): remotes[id].push(all[id])
@rpc("authority", "reliable") func _chat_down(who: String, t: String) -> void: chat.emit(who, t)
@rpc("authority", "reliable") func _event_down(t: String) -> void: Game.toast.emit(t, "", "good")
@rpc("authority", "unreliable_ordered", "call_remote", 2) func _world(hour: float, weather: String, sig: float) -> void:
	if World.scene == null: return
	var s: SkyWeather = World.scene.sky
	if absf(wrapf(hour - s.hour, -12, 12)) > .05: s.hour = hour
	if s.kind != weather: s.set_weather(weather)
	Signals.clock = sig

func _add(id: int, who: Dictionary) -> void:
	if id == multiplayer.get_unique_id() or remotes.has(id) or World.scene == null: return
	var r := RemotePlayer.new()
	World.scene.add_child(r)
	r.apply_identity(who)
	remotes[id] = r
