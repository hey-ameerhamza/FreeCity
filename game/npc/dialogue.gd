extends Node
## Conversations and shop counters. Decides what is said; the HUD draws it.

func say(who: String, text: String, options: Array, closed := Callable()) -> void:
	if Game.hud: Game.hud.dialogue(who, text, options, closed)

func monologue(who: String, lines: Array, then: Callable, i := 0) -> void:
	say(who, lines[i], [["Continue" if i < lines.size() - 1 else "Got it", func() -> void:
		if i < lines.size() - 1: monologue(who, lines, then, i + 1)
		else: then.call()]])

func shop(room: Interior) -> void:
	var b := room.lot
	if not Businesses.is_open(b.business, World.hour):
		say(b.title, "We're closed. Come back after %02d:00." % Businesses.TYPES[b.business].hours[0], [["All right", Callable()]])
		return
	room.clerk.mode = Human.Mode.TALK
	get_tree().create_timer(6.0).timeout.connect(func() -> void: if is_instance_valid(room) and room.clerk: room.clerk.mode = Human.Mode.WAIT)
	var hello: String = {"supermarket": "Morning. Baskets are by the door, bags are free.", "restaurant": "Welcome. Kitchen's on form today.", "cafe": "What can I get started for you?",
		"clothing": "Everything on this rail is new in.", "office": "Meridian Exchange. Do you have an appointment?", "garage": "Drive it in, or tell me what's rattling.", "dealership": "Take your time. The coupe is as quick as it looks."}.get(b.business, "Hello.")
	var opts := []
	match b.business:
		"supermarket", "restaurant", "cafe": opts.append(["Show me what you have", func() -> void: _buy(b)])
		"clothing": opts.append(["Browse outfits", func() -> void: _outfits(b)])
		"garage":
			opts.append(["Buy parts", func() -> void: _buy(b)])
			opts.append(["Work on my car", workshop])
			opts.append(["Fetch one of my cars", garage])
		"dealership": opts.append(["Show me the range", func() -> void: dealer("")])
		"office": opts.append(["Any courier work going?", func() -> void: say(b.title, "Ask for Inès outside, or try The Copper Pan. They always need legs.", [["Thanks", Callable()]])])
	opts.append(["Just looking", Callable()])
	say(b.title, hello, opts)

func _buy(b: CityLayout.Lot) -> void:
	var rows := []
	for id: String in Businesses.STOCK[b.business]:
		var it: Dictionary = Businesses.ITEMS[id]
		var sub := []
		if it.get("health", 0): sub.append("+%d health" % it.health)
		if it.get("stamina", 0): sub.append("+%d energy" % it.stamina)
		if it.has("repair"): sub.append("Restores %d%% condition" % it.repair)
		if it.has("pack"): sub.append("Loads with %s" % Settings.key_name("reload"))
		elif it.has("tool"): sub.append("Press %s to switch on" % Settings.key_name("torch"))
		rows.append({"title": it.name, "sub": ", ".join(sub), "price": it.price, "tag": "Own %d" % Game.count(id) if Game.count(id) else "", "cb": func() -> void:
			if Game.pay(it.price):
				Game.give(id, it.get("pack", 1))
				Game.note_shop(b.title)
				_buy(b)})
	Game.hud.list_panel(b.title, Businesses.TYPES[b.business].label, rows)

func _outfits(b: CityLayout.Lot) -> void:
	var rows := []
	for o: String in Human.OUTFITS:
		if o in Game.p.outfits: continue
		var price: int = {"Sand": 60, "Moss": 75, "Slate": 90, "Brick": 95, "Ink": 140}[o]
		rows.append({"title": o, "sub": "Seasonal dye, fits your current clothes", "price": price, "color": Human.OUTFITS[o], "cb": func() -> void:
			if Game.pay(price):
				Game.p.outfits.append(o)
				Game.note_shop(b.title)
				_wear(o)
				_outfits(b)})
	if rows.is_empty(): rows.append({"title": "You own the whole collection", "sub": "Change at any wardrobe or mirror", "price": -1, "cb": Callable()})
	Game.hud.list_panel(b.title, "Outfits", rows)

func _wear(o: String) -> void:
	Game.p.outfit = o
	(Game.player as Player).human.set_outfit(Human.OUTFITS[o])
	Net.send_identity()

func wardrobe() -> void:
	var rows := []
	for o: String in Game.p.outfits:
		rows.append({"title": o, "sub": "Wearing now" if o == Game.p.outfit else "Owned", "price": -1, "color": Human.OUTFITS[o], "cb": func() -> void:
			_wear(o)
			wardrobe()})
	Game.hud.list_panel("Wardrobe", "Your outfits", rows)

func sleep() -> void:
	Game.hud.fade(func() -> void:
		var w := World.scene
		if not Net.online(): w.sky.hour = 7.0
		var pl := Game.player as Player
		pl.health = 100.0
		pl.stamina = 100.0
		Game.p.health = 100.0
		Game.save()
		Game.toast.emit("Rested", "It's %s. Progress saved." % w.sky.clock(), "good"))

func dealer(focus: String) -> void:
	var rows := []
	var keys: Array = Businesses.VEHICLES.keys()
	if focus != "": keys = [focus]
	for m: String in keys:
		var v: Dictionary = Businesses.VEHICLES[m]
		var s := Vehicle.spec_of(m)
		rows.append({"title": v.name, "sub": "%s  %d kW, %d kg, %d seats" % [v.blurb, s.power_kw, s.mass, s.seats], "price": v.price, "cb": func() -> void:
			if Game.pay(v.price):
				var id := "v%d_%d" % [Time.get_unix_time_from_system() as int, randi() % 10000]
				Game.p.vehicles.append({"id": id, "model": m, "paint": Businesses.PAINTS["Silver"].to_html(false), "health": 100.0, "upgrades": {"engine": 0, "brakes": 0, "tyres": 0}})
				Game.unlock("owner")
				Game.hud.close_panel()
				deliver(id)
				Game.save()})
	Game.hud.list_panel("Calder Motor Co.", "New vehicles", rows)

func garage() -> void:
	var rows := []
	for v: Dictionary in Game.p.vehicles:
		rows.append({"title": Businesses.VEHICLES[v.model].name, "sub": "Condition %d%%" % v.health, "price": -1, "color": Color.html(v.paint), "cb": func() -> void:
			Game.hud.close_panel()
			deliver(v.id)})
	if rows.is_empty(): rows.append({"title": "No vehicles yet", "sub": "Calder Motor Co. on Exchange Street sells new ones", "price": -1, "cb": Callable()})
	Game.hud.list_panel("Your garage", "Choose a car to bring round", rows)

## Brings an owned car to the nearest kerb.
func deliver(id: String) -> Vehicle:
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"): if v.owned_id == id: v.queue_free()
	for d: Dictionary in Game.p.vehicles:
		if d.id != id: continue
		var l := CityLayout.shared()
		var at: Vector3 = Game.player.global_position
		var s := l.snap_to_road(Vector2(at.x, at.z))
		var r: CityLayout.Road = s.road
		var dir := (l.nodes[r.b] - l.nodes[r.a]).normalized()
		var side := signf((Vector2(at.x, at.z) - (s.point as Vector2)).dot(Vector2(-dir.y, dir.x)))
		if side == 0.0: side = 1.0
		var q: Vector2 = s.point + Vector2(-dir.y, dir.x) * side * (r.width * .5 - 1.3)
		var v := Vehicle.new().setup(d.model, Color.html(d.paint))
		v.owned_id = id
		v.health = d.health
		v.upgrades = d.upgrades.duplicate()
		v.position = Vector3(q.x, .35, q.y)
		v.rotation.y = atan2(-dir.x * side, -dir.y * side)
		World.scene.add_child(v)
		Game.toast.emit("Your car is outside", Businesses.VEHICLES[d.model].name, "good")
		return v
	return null

func _my_car() -> Vehicle:
	var pl := Game.player as Player
	if pl.vehicle: return pl.vehicle
	var best: Vehicle = null
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if v.global_position.distance_to(pl.global_position) < 25.0 and v.owned_id != "" and v.owned_id != "locked": best = v
	return best

func workshop() -> void:
	var v := _my_car()
	if v == null:
		say("Mechanic", "I can't see a car of yours out there. Park it within sight.", [["Fair enough", Callable()], ["Fetch one of my cars", garage]])
		return
	var rows := []
	var cost := int((100.0 - v.health) * 6.0)
	rows.append({"title": "Full repair", "sub": "Condition %d%%" % v.health, "price": cost, "cb": func() -> void:
		if v.health < 100 and Game.pay(cost):
			v.health = 100
			_store(v)
			workshop()})
	for u: Array in [["engine", "Engine tune", 1800], ["brakes", "Brake upgrade", 900], ["tyres", "Performance tyres", 1100]]:
		var lv: int = v.upgrades[u[0]]
		rows.append({"title": u[1], "sub": "Stage %d of 3" % lv, "price": u[2] * (lv + 1) if lv < 3 else -1, "cb": func() -> void:
			if lv < 3 and Game.pay(u[2] * (lv + 1)):
				v.upgrades[u[0]] = lv + 1
				_store(v)
				workshop()})
	for c: String in Businesses.PAINTS:
		rows.append({"title": c, "sub": "Respray", "price": 350, "color": Businesses.PAINTS[c], "cb": func() -> void:
			if Game.pay(350):
				v.set_paint(Businesses.PAINTS[c])
				_store(v)
				workshop()})
	Game.hud.list_panel("Workshop", Businesses.VEHICLES[v.model].name, rows)

func _store(v: Vehicle) -> void:
	for d: Dictionary in Game.p.vehicles:
		if d.id == v.owned_id:
			d.health = v.health
			d.paint = v.paint.to_html(false)
			d.upgrades = v.upgrades.duplicate()
	Game.save()

func citizen(a: Pedestrian) -> void:
	a.talking = true
	var release := func() -> void: if is_instance_valid(a): a.talking = false
	var first := a.full_name.get_slice(" ", 0)
	var l := CityLayout.shared()
	var here: String = CityLayout.DISTRICT_NAMES[l.district_at(Vector2(a.position.x, a.position.z))]
	var h := World.hour
	var mood := "Evening." if h > 18 else ("Morning." if h < 12 else "Hello there.")
	if World.wetness > .6: mood = "Lovely weather for ducks."
	elif h < 5: mood = "Bit late to be out, isn't it?"
	say(a.full_name, mood + " Do I know you?", [
		["What do you do?", func() -> void: say(a.full_name, "I'm a %s. Been in %s six years now, and the rent has noticed." % [a.job, here], [["Take care", release]])],
		["Know anywhere good?", func() -> void:
			var best: CityLayout.Lot = null
			for b in l.businesses:
				if b.business in ["cafe", "restaurant", "clothing"] and (best == null or b.pos.distance_to(Vector2(a.position.x, a.position.z)) < best.pos.distance_to(Vector2(a.position.x, a.position.z))): best = b
			say(a.full_name, "%s, not far. Tell them %s sent you. They won't care, but tell them." % [best.title, first], [["Mark it on my map", func() -> void:
				release.call()
				World.scene.set_waypoint(best.door_world())], ["Thanks", release]])],
		["Sorry, wrong person", release]], release)
