class_name Missions
extends Node3D
## Data-driven missions. A mission is a list of stages; the runner knows how to
## place contacts, watch objectives, time runs and pay out.

signal updated
signal stage_changed(text: String)

const DATA := {
	"arrival": {"title": "Off the Coach", "kind": "story", "giver": "elena", "who": "Rosa Lindqvist", "at": "biz:Second Cup", "cash": 250, "xp": 120, "need": [],
		"brief": "Rosa runs half the errands in this city. She said to find her outside Second Cup.",
		"stages": [
			{"do": "talk", "at": "biz:Second Cup", "npc": "elena", "name": "Rosa", "text": "Meet Rosa outside Second Cup", "lines": ["You made it. I had money on you getting lost by the river.", "Right. The city runs on favours, and I'm short of legs today.", "Buy an espresso in there and bring it to my brother Tomás at Ironside Auto. He's no use before caffeine."]},
			{"do": "have", "item": "espresso", "at": "biz:Second Cup", "text": "Buy an espresso"},
			{"do": "talk", "at": "biz:Ironside Auto", "npc": "tomas", "name": "Tomás", "take": "espresso", "text": "Take the coffee to Tomás at Ironside Auto", "lines": ["Is that from Second Cup? You're all right.", "Rosa says you're looking for work. Get yourself some wheels and I'll have plenty."]}]},
	"wheels": {"title": "Borrowed Wheels", "kind": "story", "giver": "tomas", "who": "Tomás Ferreira", "at": "biz:Ironside Auto", "cash": 600, "xp": 180, "need": ["arrival"],
		"brief": "Tomás has a customer's car that needs to be somewhere else.",
		"stages": [
			{"do": "talk", "at": "biz:Ironside Auto", "npc": "tomas", "name": "Tomás", "text": "Speak to Tomás", "lines": ["That silver Meridian out front belongs to a lawyer. She wants it at the Exchange.", "Keep it in one piece. I've already signed for it."], "spawn": "sedan"},
			{"do": "drive", "at": "biz:Meridian Exchange", "text": "Drive the Meridian to the Exchange", "intact": 60.0},
			{"do": "talk", "at": "biz:Meridian Exchange", "npc": "ines", "name": "Inès", "text": "Hand over the keys to Inès", "lines": ["On time and undented. I'd heard those were myths.", "Take my card. I pay for discretion as well as driving."]}]},
	"papers": {"title": "Paper Trail", "kind": "story", "giver": "ines", "who": "Inès Castell", "at": "biz:Meridian Exchange", "cash": 900, "xp": 260, "need": ["wheels"],
		"brief": "Inès lost a set of planning files across the Old Quarter.",
		"stages": [
			{"do": "talk", "at": "biz:Meridian Exchange", "npc": "ines", "name": "Inès", "text": "Meet Inès", "lines": ["A courier dropped a folder from a moving bike. Five envelopes, all over the Old Quarter.", "They show who is buying up Lantern Row. I'd like them before someone else would."]},
			{"do": "collect", "n": 5, "at": "node:4,5", "spread": 85.0, "text": "Recover the envelopes"},
			{"do": "go", "at": "biz:Meridian Exchange", "text": "Return the files", "r": 7.0},
			{"do": "talk", "at": "biz:Meridian Exchange", "npc": "ines", "name": "Inès", "text": "Report to Inès", "lines": ["The same shell company, eleven times. They want the whole street.", "Viktor on the docks signs their deliveries. Watch him, don't spook him."]}]},
	"tail": {"title": "Night Shift", "kind": "story", "giver": "ines", "who": "Inès Castell", "at": "biz:Meridian Exchange", "cash": 1200, "xp": 320, "need": ["papers"],
		"brief": "Something moves through Ironside after dark.",
		"stages": [
			{"do": "go", "at": "lm:docks", "text": "Reach the Ironside gate after 21:00", "r": 14.0, "after": 21.0},
			{"do": "talk", "at": "lm:docks", "npc": "viktor", "name": "Viktor", "text": "Talk to Viktor", "lines": ["You're not from the port authority. They'd have worn worse shoes.", "I sign what I'm told. But my daughter paints on Lantern Row, so take this ledger and go.", "They'll be looking for it in about three minutes."]},
			{"do": "go", "at": "biz:Osteria Vela", "text": "Get the ledger to Osteria Vela", "r": 9.0, "time": 190.0},
			{"do": "talk", "at": "biz:Osteria Vela", "npc": "elena", "name": "Rosa", "text": "Give Rosa the ledger", "lines": ["Every name on the council, with a number next to it.", "Tomorrow we read this out loud. Go and sleep somewhere with a lock."]}]},
	"rally": {"title": "The Long Way Home", "kind": "story", "giver": "elena", "who": "Rosa Lindqvist", "at": "lm:lantern", "cash": 5000, "xp": 800, "need": ["tail"],
		"brief": "Lantern Row votes today, if everyone gets there.",
		"stages": [
			{"do": "talk", "at": "lm:lantern", "npc": "elena", "name": "Rosa", "text": "Find Rosa on Lantern Row", "lines": ["The hearing got moved up to noon. Funny, that.", "Three people need to hear it from you, in person. Then meet me on the bridge."]},
			{"do": "talk", "at": "lm:garden", "npc": "amara", "name": "Amara", "text": "Tell Amara in the Pocket Garden", "lines": ["Noon? I'll bring the whole studio."]},
			{"do": "talk", "at": "biz:Harbour Fresh", "npc": "walter", "name": "Walter", "text": "Tell Walter at Harbour Fresh", "lines": ["I've been voting in this city for fifty years. I'll get my coat."]},
			{"do": "talk", "at": "lm:kingsbridge", "npc": "kenji", "name": "Kenji", "text": "Tell Kenji on Kingsbridge", "lines": ["I'll shut the kitchen. Go, go."]},
			{"do": "go", "at": "lm:meridian", "text": "Meet everyone on Meridian Bridge", "r": 12.0, "time": 240.0},
			{"do": "talk", "at": "lm:meridian", "npc": "elena", "name": "Rosa", "text": "Speak to Rosa", "lines": ["Four hundred and six to nothing. They stopped counting.", "You got off a coach with one bag. Look at it now. That's your city, you know."]}]},
	"flowers": {"title": "Late Delivery", "kind": "side", "giver": "june", "who": "June Amin", "at": "lm:west_green", "cash": 320, "xp": 90, "need": [],
		"brief": "June has an anniversary order and a flat tyre.",
		"stages": [
			{"do": "talk", "at": "lm:west_green", "npc": "june", "name": "June", "text": "Talk to June on Alder Green", "lines": ["Forty roses, one flat tyre, and a man who will sleep on the sofa if these are late.", "Osteria Vela. You've got two and a half minutes of goodwill."]},
			{"do": "go", "at": "biz:Osteria Vela", "text": "Deliver the roses", "r": 7.0, "time": 170.0}]},
	"gulls": {"title": "Gull Census", "kind": "side", "giver": "walter", "who": "Walter Boyd", "at": "lm:pier", "cash": 280, "xp": 110, "need": [],
		"brief": "Walter counts birds. His knees no longer do.",
		"stages": [
			{"do": "talk", "at": "lm:pier", "npc": "walter", "name": "Walter", "text": "Talk to Walter by the shore", "lines": ["Six ringed gulls. I drop a marker where each one roosts, and somebody has to pick the markers up.", "Mind the traffic on Ocean Drive. The gulls don't."]},
			{"do": "collect", "n": 6, "at": "lm:pier", "spread": 120.0, "text": "Pick up the markers"},
			{"do": "talk", "at": "lm:pier", "npc": "walter", "name": "Walter", "text": "Return to Walter", "lines": ["Six for six. The society will be insufferable about it."]}]},
	"ring": {"title": "Ring Road", "kind": "side", "giver": "dara", "who": "Dara Okafor", "at": "lm:eastway", "cash": 1500, "xp": 220, "need": ["wheels"],
		"brief": "Dara times laps of the highway. Bring something quick.",
		"stages": [
			{"do": "talk", "at": "lm:eastway", "npc": "dara", "name": "Dara", "text": "Talk to Dara at the overlook", "lines": ["Eastway, Northway, Westway, Ocean Drive. Four corners, one clock.", "Under two minutes fifty and I'm buying."]},
			{"do": "drive", "at": "node:14,0,0,0", "text": "North-east corner", "r": 22.0, "time": 170.0, "lap": true},
			{"do": "drive", "at": "node:0,0,0,0", "text": "North-west corner", "r": 22.0, "lap": true},
			{"do": "drive", "at": "node:0,13,0,0", "text": "South-west corner", "r": 22.0, "lap": true},
			{"do": "drive", "at": "node:14,13,0,0", "text": "South-east corner", "r": 22.0, "lap": true},
			{"do": "drive", "at": "node:14,3,0,0", "text": "Back to the overlook", "r": 22.0, "lap": true}]},
	"supper": {"title": "Supper Run", "kind": "side", "giver": "kenji", "who": "Kenji Nakamura", "at": "biz:The Copper Pan", "cash": 260, "xp": 80, "need": [], "repeat": true,
		"brief": "The Copper Pan pays couriers by the plate.",
		"stages": [
			{"do": "talk", "at": "biz:The Copper Pan", "npc": "kenji", "name": "Kenji", "text": "Collect an order from Kenji", "lines": ["Table for two, except the table is across town. Keep it level."]},
			{"do": "go", "at": "random", "text": "Deliver supper", "r": 8.0, "time": 150.0}]},
	"stock": {"title": "Empty Shelves", "kind": "side", "giver": "amara", "who": "Amara Hale", "at": "biz:Greengate Market", "cash": 340, "xp": 100, "need": [],
		"brief": "Greengate's sandwich supplier has vanished.",
		"stages": [
			{"do": "talk", "at": "biz:Greengate Market", "npc": "amara", "name": "Amara", "text": "Talk to Amara at Greengate", "lines": ["No croissants, no breakfast crowd. Get me one from any café, I need to show the baker what good looks like."]},
			{"do": "have", "item": "croissant", "at": "biz:Paper Crane Coffee", "text": "Buy a butter croissant"},
			{"do": "talk", "at": "biz:Greengate Market", "npc": "amara", "name": "Amara", "take": "croissant", "text": "Bring it to Amara", "lines": ["Look at those layers. Right, I have a phone call to make."]}]},
}

var active := ""
var stage := 0
var target := Vector3.INF
var timer := -1.0
var got := 0
var _npcs := {}                ## key -> Node3D contact
var _pickups: Array[Node3D] = []
var _beacon: MeshInstance3D
var _car: Vehicle
var _t := 0.0
var _random := ""

func _ready() -> void:
	_beacon = MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.3
	c.bottom_radius = 1.3
	c.height = 5.0
	c.cap_top = false
	c.cap_bottom = false
	_beacon.mesh = c
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(.96, .72, .28, .30)
	var g := GradientTexture2D.new()
	g.fill_from = Vector2(0, 1)
	g.fill_to = Vector2(0, 0)
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	m.albedo_texture = g
	_beacon.material_override = m
	_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beacon.visible = false
	add_child(_beacon)
	if DATA.has(Game.p.active):
		active = Game.p.active
		stage = clampi(Game.p.stage, 0, DATA[active].stages.size() - 1)
		# Timed and vehicle stages restart from the last conversation.
		while stage > 0 and DATA[active].stages[stage].do != "talk": stage -= 1
		_begin.call_deferred()
	_contacts.call_deferred()

static func place(spec: String) -> Vector3:
	return Landmarks.where(Landmarks.LIST[spec.trim_prefix("lm:")][2]) if spec.begins_with("lm:") else Landmarks.where(spec)

func done(id: String) -> bool: return Game.p.missions.has(id)

func available() -> Array:
	var out := []
	for id: String in DATA:
		var m: Dictionary = DATA[id]
		if id == active or (done(id) and not m.get("repeat", false)): continue
		if m.need.all(func(n: String) -> bool: return done(n)): out.append(id)
	return out

func _contact(key: String, who: String, title: String, at: Vector3, cb: Callable) -> void:
	if _npcs.has(key): return
	var n := Node3D.new()
	add_child(n)
	# Stand beside the marker, clear of doorways.
	n.position = at + Vector3(1.9, 0, .4)
	var h := Human.new(who)
	h.mode = Human.Mode.WAIT
	n.add_child(h)
	Interactable.make(n, Vector3(0, 1, 0), "Talk to " + title.get_slice(" ", 0), cb, 2.6)
	_npcs[key] = n

func _contacts() -> void:
	var want := {}
	if active != "":
		var s: Dictionary = DATA[active].stages[stage]
		if s.do == "talk":
			want["stage"] = true
			if _npcs.has("stage"): _drop("stage")
			_contact("stage", s.npc, s.name, target, _talk_stage)
	else:
		for id: String in available():
			want[id] = true
			_contact(id, DATA[id].giver, DATA[id].who, place(DATA[id].at), _offer.bind(id))
	for k: String in _npcs.keys(): if not want.has(k): _drop(k)
	updated.emit()

func _drop(k: String) -> void:
	_npcs[k].queue_free()
	_npcs.erase(k)

func _offer(id: String) -> void:
	var m: Dictionary = DATA[id]
	Dialogue.say(m.who, m.brief, [["Take the job", func() -> void: start(id)], ["Not now", Callable()]])

func start(id: String) -> void:
	active = id
	stage = 0
	Game.toast.emit(DATA[id].title, "Story mission" if DATA[id].kind == "story" else "Side job", "mission")
	_begin()
	# The giver is already standing here, so go straight into the first talk.
	if DATA[id].stages[0].do == "talk" and Game.player.global_position.distance_to(target) < 8.0: _talk_stage()

func abandon() -> void:
	if active == "": return
	Game.toast.emit(DATA[active].title, "Abandoned. You can pick it up again later.", "info")
	_clear()
	active = ""
	Game.p.active = ""
	target = Vector3.INF
	_contacts()

func _clear() -> void:
	for x in _pickups: if is_instance_valid(x): x.queue_free()
	_pickups.clear()
	timer = -1.0

func _begin() -> void:
	var s: Dictionary = DATA[active].stages[stage]
	if not s.get("lap", false) or s.has("time"): _clear()
	Game.p.active = active
	Game.p.stage = stage
	var at: String = s.get("at", "")
	if at == "random":
		var l := CityLayout.shared()
		var r := RandomNumberGenerator.new()
		var from: Vector3 = Game.player.global_position if Game.player else Vector3.ZERO
		var lot: CityLayout.Lot = l.lots[r.randi() % l.lots.size()]
		while lot.pos.distance_to(Vector2(from.x, from.z)) < 260 or lot.pos.distance_to(Vector2(from.x, from.z)) > 560: lot = l.lots[r.randi() % l.lots.size()]
		target = lot.door_world()
	else: target = place(at)
	if s.has("time"): timer = s.time
	if s.do == "collect":
		got = 0
		_scatter(s)
	stage_changed.emit(text())
	_contacts()

func _scatter(s: Dictionary) -> void:
	var l := CityLayout.shared()
	var r := RandomNumberGenerator.new()
	r.seed = hash(active)
	var c := Vector2(target.x, target.z)
	var guard := 0
	while _pickups.size() < int(s.n) and guard < 400:
		guard += 1
		var p := c + Vector2.from_angle(r.randf() * TAU) * r.randf_range(18, s.spread)
		var b: CityLayout.Block = null
		for q in l.blocks: if Geometry2D.is_point_in_polygon(p, q.poly): b = q
		if b == null: continue
		var ring := CityLayout.inset(b.poly, 2.3)
		var best := p
		var bd := INF
		for k in ring.size():
			var q := Geometry2D.get_closest_point_to_segment(p, ring[k], ring[(k + 1) % ring.size()])
			if q.distance_to(p) < bd: bd = q.distance_to(p); best = q
		if _pickups.any(func(n: Node3D) -> bool: return Vector2(n.position.x, n.position.z).distance_to(best) < 14.0): continue
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(.34, .03, .24)
		m.mesh = bm
		m.material_override = Mats.plain(Color(.95, .80, .45), .6, 0.0, .8)
		m.position = Vector3(best.x, 1.0, best.y)
		add_child(m)
		_pickups.append(m)

func text() -> String:
	if active == "": return ""
	var s: Dictionary = DATA[active].stages[stage]
	return "%s  %d / %d" % [s.text, got, s.n] if s.do == "collect" else s.text

func _talk_stage() -> void:
	var s: Dictionary = DATA[active].stages[stage]
	if s.has("take") and Game.count(s.take) < 1:
		Dialogue.say(s.name, "You've come empty-handed. I need the %s." % Businesses.ITEMS[s.take].name.to_lower(), [["I'll fetch it", Callable()]])
		return
	if _npcs.has("stage"): (_npcs.stage.get_child(0) as Human).mode = Human.Mode.TALK
	Dialogue.monologue(s.name, s.lines, func() -> void:
		if s.has("take"): Game.give(s.take, -1)
		if s.has("spawn"): _spawn_car(s.spawn)
		advance())

func _spawn_car(m: String) -> void:
	var l := CityLayout.shared()
	var r := l.snap_to_road(Vector2(target.x, target.z))
	var road: CityLayout.Road = r.road
	var d := (l.nodes[road.b] - l.nodes[road.a]).normalized()
	_car = Vehicle.new().setup(m, Businesses.PAINTS["Silver"])
	var side := signf((Vector2(target.x, target.z) - (r.point as Vector2)).dot(Vector2(-d.y, d.x)))
	var q: Vector2 = r.point + Vector2(-d.y, d.x) * side * (road.width * .5 - 1.4)
	_car.position = Vector3(q.x, .3, q.y)
	_car.rotation.y = atan2(-d.x * side, -d.y * side)
	get_parent().add_child(_car)

func advance() -> void:
	stage += 1
	if stage >= DATA[active].stages.size(): _finish()
	else: _begin()
	Game.save()

func fail(why: String) -> void:
	Game.toast.emit("Not this time", why, "warn")
	while stage > 0 and DATA[active].stages[stage].do != "talk": stage -= 1
	_begin()

func _finish() -> void:
	var id := active
	var m: Dictionary = DATA[id]
	_clear()
	active = ""
	target = Vector3.INF
	Game.p.active = ""
	Game.p.missions[id] = int(Game.p.missions.get(id, 0)) + 1
	Game.p.stats.missions += 1
	Game.earn(m.cash)
	Game.add_xp(m.xp)
	Game.toast.emit("%s complete" % m.title, "$%d and %d reputation" % [m.cash, m.xp], "good")
	Sfx.ui("success")
	Game.unlock("first_steps")
	if id == "rally": Game.unlock("storyteller")
	Net.party_event("%s finished %s" % [Game.p.name, m.title])
	_contacts()

func _process(dt: float) -> void:
	for k: String in _npcs:
		var h := _npcs[k].get_child(0) as Human
		if Game.player and _npcs[k].global_position.distance_to(Game.player.global_position) < 45.0:
			h.animate(dt)
			var d: Vector3 = Game.player.global_position - _npcs[k].global_position
			if d.length() < 7.0: h.rotation.y = lerp_angle(h.rotation.y, atan2(-d.x, -d.z), dt * 3)
	for x in _pickups:
		if is_instance_valid(x):
			x.rotation.y += dt * 1.8
			x.position.y = 1.0 + sin(Time.get_ticks_msec() * .003) * .08
	_t -= dt
	var pl := Game.player as Player
	_beacon.visible = active != "" and target != Vector3.INF and DATA[active].stages[stage].do in ["go", "drive"]
	if _beacon.visible: _beacon.position = target + Vector3(0, 2.4, 0)
	if active == "" or pl == null: return
	if timer > 0.0 and Game.ui_open == 0:
		timer -= dt
		if timer <= 0.0:
			timer = -1.0
			fail("You ran out of time.")
			return
	if _t > 0.0: return
	_t = .15
	check(pl)

func check(pl: Player) -> void:
	var s: Dictionary = DATA[active].stages[stage]
	var at := pl.global_position
	var flat := Vector2(at.x - target.x, at.z - target.z).length()
	match s.do:
		"go":
			if flat < s.get("r", 6.0):
				if s.has("after") and not (World.hour >= s.after or World.hour < 5.0): return
				Sfx.ui("notify")
				advance()
		"drive":
			if s.has("intact") and _car and is_instance_valid(_car) and _car.health < s.intact:
				_car.health = 100
				fail("The car took too much damage.")
				return
			if pl.vehicle and flat < s.get("r", 13.0) and (s.get("lap", false) or pl.vehicle.kmh() < 14.0):
				if s.has("intact") and pl.vehicle != _car: return
				if not s.get("lap", false): pl.leave_vehicle()
				Sfx.ui("notify")
				advance()
		"have":
			if Game.count(s.item) > 0: advance()
		"collect":
			for i in range(_pickups.size() - 1, -1, -1):
				if _pickups[i].position.distance_to(at + Vector3.UP) < 1.7:
					_pickups[i].queue_free()
					_pickups.remove_at(i)
					got += 1
					Sfx.ui("notify")
					stage_changed.emit(text())
			if got >= int(s.n): advance()

func markers() -> Array:
	## [position, kind, label] for the map and minimap.
	var out := []
	if active != "":
		if DATA[active].stages[stage].do == "collect":
			for x in _pickups: if is_instance_valid(x): out.append([x.position, "pickup", "Item"])
		elif target != Vector3.INF: out.append([target, "objective", text()])
	else:
		for id: String in available(): out.append([place(DATA[id].at), DATA[id].kind, DATA[id].title])
	return out
