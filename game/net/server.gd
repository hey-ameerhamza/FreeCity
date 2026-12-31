extends Node
## Dedicated server. One process hosts many private sessions. Players present a
## ticket signed by the API; the server checks it, then relays validated state
## to the other members of the same session. Run with:
##   FreeCity.exe --headless -- --server --port 24680
## Environment: FREECITY_TICKET_SECRET (shared with the API)

const TICK := 1.0 / 20.0
const LIMITS := {"solo": 1, "duo": 2, "squad": 4, "free": 16}
var players := {}       ## peer -> {session, name, uid, who, state, at, chat}
var sessions := {}      ## id -> {mode, hour, weather, next, members, sig}
var _secret := PackedByteArray()
var _t := 0.0
var _w := 0.0
var _crypto := Crypto.new()

func _ready() -> void:
	Net.server = self
	var a := OS.get_cmdline_user_args()
	var port := int(a[a.find("--port") + 1]) if "--port" in a else 24680
	_secret = OS.get_environment("FREECITY_TICKET_SECRET").to_utf8_buffer()
	if _secret.size() < 16:
		printerr("FREECITY_TICKET_SECRET must be set (16 or more characters).")
		get_tree().quit(2)
		return
	Engine.max_fps = 60
	var p := ENetMultiplayerPeer.new()
	if p.create_server(port, 128) != OK:
		printerr("Port %d is in use." % port)
		get_tree().quit(3)
		return
	multiplayer.multiplayer_peer = p
	multiplayer.peer_connected.connect(func(id: int) -> void:
		get_tree().create_timer(6.0).timeout.connect(func() -> void: if not players.has(id) and id in multiplayer.get_peers(): p.disconnect_peer(id)))
	multiplayer.peer_disconnected.connect(_gone)
	print("SERVER listening on ", port)

## Ticket: base64url(JSON payload) + "." + hex HMAC-SHA256
func verify(ticket: String) -> Dictionary:
	var parts := ticket.split(".")
	if parts.size() != 2 or ticket.length() > 2048: return {}
	var mac := _crypto.hmac_digest(HashingContext.HASH_SHA256, _secret, parts[0].to_utf8_buffer())
	if not _crypto.constant_time_compare(mac, parts[1].hex_decode()): return {}
	var b := parts[0].replace("-", "+").replace("_", "/")
	while b.length() % 4: b += "="
	var d: Variant = JSON.parse_string(Marshalls.base64_to_utf8(b))
	if not d is Dictionary or float(d.get("exp", 0)) < Time.get_unix_time_from_system(): return {}
	return d

func on_hello(id: int, ticket: String, protocol: int, who: Dictionary) -> void:
	if players.has(id): return
	if protocol != Net.PROTOCOL: return _refuse(id, "Your game is out of date. Update to play online.")
	var t := verify(ticket)
	if t.is_empty(): return _refuse(id, "That invitation has expired.")
	var sid := str(t.session)
	if not sessions.has(sid): sessions[sid] = {"mode": str(t.mode), "hour": 9.0, "weather": "clear", "next": 240.0, "members": [], "sig": 0.0}
	var s: Dictionary = sessions[sid]
	for m: int in s.members:
		if players[m].uid == str(t.uid): return _refuse(id, "You are already in this session.")
	if s.members.size() >= LIMITS.get(s.mode, 4): return _refuse(id, "This session is full.")
	var me := {"session": sid, "name": str(t.name).left(20), "uid": str(t.uid), "who": _clean(who, str(t.name)), "state": [], "at": 0.0, "chat": 0.0, "strikes": 0}
	var people := {}
	for m: int in s.members: people[m] = players[m].who
	players[id] = me
	s.members.append(id)
	Net._welcome.rpc_id(id, {"id": sid, "mode": s.mode, "slot": s.members.size() - 1}, people)
	for m: int in s.members: if m != id: Net._enter.rpc_id(m, id, me.who)
	print("JOIN ", me.name, " session ", sid, " (", s.members.size(), ")")

func _clean(w: Dictionary, n: String) -> Dictionary:
	var c := str(w.get("character", ""))
	var o := str(w.get("outfit", ""))
	return {"name": n.left(20), "character": c if c in Human.CAST else "marcus", "outfit": o if Human.OUTFITS.has(o) else "Original"}

func _refuse(id: int, why: String) -> void:
	Net._refused.rpc_id(id, why)
	get_tree().create_timer(.5).timeout.connect(func() -> void: if id in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(id))

func valid(s: Array) -> bool:
	if s.size() < 6 or not s[0] is int or not s[1] is Vector3 or not (s[1] as Vector3).is_finite(): return false
	if s[0] == 1: return s.size() == 10 and s[2] is Quaternion and (s[2] as Quaternion).is_finite() and (s[2] as Quaternion).is_normalized() and s[3] is Vector3 and (s[3] as Vector3).is_finite() and s[4] is String and Businesses.VEHICLES.has(s[4]) and s[5] is Color and s[6] is float and is_finite(s[6]) and s[7] is bool and s[8] is bool and s[9] is float and is_finite(s[9])
	return s[0] == 0 and s.size() == 11 and s[6] is float and is_finite(s[6]) and s[7] is int and s[7] >= 0 and s[7] < Weapon.ORDER.size() and s[8] is bool and s[9] is int and s[9] >= 0 and s[9] < Combat.ACTS.size() and s[10] is int and s[2] is float and is_finite(s[2]) and s[3] is float and is_finite(s[3]) and s[4] is int and s[4] >= 0 and s[4] < Human.Mode.size() and s[5] is float and is_finite(s[5])

func on_state(id: int, s: Array) -> void:
	if not players.has(id) or not valid(s): return
	var p: Dictionary = players[id]
	var now := Time.get_ticks_msec() / 1000.0
	if not p.state.is_empty():
		# Faster than any car can travel: hold the old position. Real teleports
		# (respawns, tow truck) persist, so accept once the claim is stable.
		var d: float = (p.state[1] as Vector3).distance_to(s[1])
		if d > 12.0 + 110.0 * (now - p.at):
			p.strikes += 1
			if p.strikes < 10: return
	p.strikes = 0
	p.state = s
	p.at = now

func on_identity(id: int, who: Dictionary) -> void:
	if not players.has(id): return
	players[id].who = _clean(who, players[id].name)
	for m: int in _peers(id): Net._who.rpc_id(m, id, players[id].who)

func on_chat(id: int, t: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not players.has(id) or now - players[id].chat < .7: return
	players[id].chat = now
	var c := t.strip_edges().left(140)
	if c == "": return
	for m: int in sessions[players[id].session].members: Net._chat_down.rpc_id(m, players[id].name, c)

func on_event(id: int, t: String) -> void:
	if players.has(id): for m: int in _peers(id): Net._event_down.rpc_id(m, t.left(80))

func _peers(id: int) -> Array:
	return sessions[players[id].session].members.filter(func(m: int) -> bool: return m != id)

func _gone(id: int) -> void:
	if not players.has(id): return
	var s: Dictionary = sessions[players[id].session]
	for m: int in _peers(id): Net._exit.rpc_id(m, id)
	s.members.erase(id)
	print("LEAVE ", players[id].name)
	if s.members.is_empty(): sessions.erase(players[id].session)
	players.erase(id)

func _process(dt: float) -> void:
	for s: Dictionary in sessions.values():
		s.hour = fposmod(s.hour + dt * 24.0 / (SkyWeather.DAY_MINUTES * 60.0), 24.0)
		s.sig = fposmod(s.sig + dt, Signals.CYCLE * 4.0)
		s.next -= dt
		if s.next <= 0:
			s.next = randf_range(200, 420)
			s.weather = ["clear", "clear", "cloudy", "cloudy", "overcast", "rain", "storm", "fog"].pick_random()
	_t += dt
	_w += dt
	if _t >= TICK:
		_t = 0.0
		for s: Dictionary in sessions.values():
			for m: int in s.members:
				var all := {}
				for o: int in s.members: if o != m and not players[o].state.is_empty(): all[o] = players[o].state
				if not all.is_empty(): Net._snapshot.rpc_id(m, all)
	if _w >= 2.0:
		_w = 0.0
		for s: Dictionary in sessions.values():
			for m: int in s.members: Net._world.rpc_id(m, s.hour, s.weather, s.sig)
