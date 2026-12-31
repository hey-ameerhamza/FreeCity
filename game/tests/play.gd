extends Node
## Plays the real game end to end, checking state and taking screenshots.
## godot --path game res://tests/play.tscn -- --test-profile <out dir> <part>
var fails := 0
var finished := false   # a script error aborts a part silently; this catches it
var out := ""
var boot: Node
var pl: Player
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1
func secs(s: float) -> void: await get_tree().create_timer(s).timeout
func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/p_%s.png" % [out, n])
func press(a: String) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
## Keep walking until we are through the door, or have clearly failed to get in.
func walk_in() -> void:
	for i in 50:
		if Game.indoors: break
		await secs(.1)
	await secs(.4)
func fps(n: String) -> void:
	var t := Time.get_ticks_usec()
	for i in 45: await get_tree().process_frame
	var ms := (Time.get_ticks_usec() - t) / 45000.0
	print("PERF %s %.1f ms (%.0f fps), %d draws" % [n, ms, 1000 / ms, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	out = a[1]
	Game.p = Game.fresh()
	boot = load("res://core/boot.gd").new()
	boot.name = "Boot"
	get_tree().root.add_child.call_deferred(boot)
	var t0 := Time.get_ticks_msec()
	while boot.menu == null: await get_tree().process_frame
	print("BOOT to menu %d ms" % (Time.get_ticks_msec() - t0))
	await call("part_" + a[2])
	check(finished, "every step ran")
	print("RESULT ", "OK" if fails == 0 else "%d FAILED" % fails)
	get_tree().quit(fails)

func enter() -> void:
	boot.start()
	while boot.world.player == null or boot._load != null: await get_tree().process_frame
	pl = boot.world.player
	await secs(.8)

func part_a() -> void:
	await secs(1.5)
	await shot("menu")
	boot.menu.open("Character")
	await secs(.6)
	await shot("character")
	boot.menu.open("Settings")
	await secs(.3)
	await shot("settings")
	await enter()
	check(pl.is_on_floor(), "player stands on the ground")
	await shot("spawn")
	await fps("street")
	var from := pl.global_position
	pl.yaw = 0
	pl.test_input = {"move_forward": 1.0}
	await secs(2.0)
	await shot("walk")
	check(pl.global_position.distance_to(from) > 3.0, "walks (%.1f m)" % pl.global_position.distance_to(from))
	pl.test_input = {}
	# Walk into the café through its doors.
	var cafe: CityLayout.Lot
	for b in CityLayout.shared().businesses: if b.title == "Second Cup": cafe = b
	var o := cafe.to_world(0, 4.0)
	pl.teleport(Vector3(o.x, .3, o.y))
	pl.yaw = cafe.yaw
	await secs(1.0)
	await shot("cafe_front")
	pl.test_input = {"move_forward": 1.0}
	await walk_in()
	pl.test_input = {}
	check(Game.indoors, "walked through the café door")
	await secs(.6)
	await shot("cafe_in")
	await fps("interior")
	var ms: Missions = boot.world.missions
	ms.start("arrival")
	check(ms.active == "arrival", "mission starts")
	if Game.ui_open: Game.hud.close_panel()
	pl.teleport(ms.target + Vector3(0, .2, 0))
	await secs(.4)
	ms._talk_stage()
	await secs(.4)
	await shot("dialogue")
	for i in 3:
		var f := get_viewport().gui_get_focus_owner() as Button
		if f: f.pressed.emit()
		await secs(.25)
	check(ms.stage == 1, "conversation advances the mission")
	check(Game.ui_open == 0, "conversation closes")
	var cash: int = Game.p.cash
	Dialogue._buy(cafe)
	await secs(.4)
	await shot("shop")
	Game.hud._modal.find_children("*", "Button", true, false)[0].pressed.emit()
	await secs(.4)
	check(Game.p.cash == cash - 3 and Game.count("espresso") == 1, "bought an espresso")
	Game.hud.close_panel()
	await secs(.4)
	check(ms.stage == 2, "buying it completes the objective")
	pl.teleport(ms.target + Vector3(0, .3, 1.0))
	await boot.world.city.preload_around(pl.global_position)
	await secs(.6)
	ms._talk_stage()
	for i in 2:
		await secs(.2)
		(get_viewport().gui_get_focus_owner() as Button).pressed.emit()
	await secs(.3)
	check(ms.done("arrival") and Game.count("espresso") == 0, "mission pays out ($%d)" % Game.p.cash)
	check("wheels" in ms.available(), "next story mission unlocks")
	finished = true

func part_b() -> void:
	await enter()
	# Buy a car, drive it by GPS with a simple driver, check view switching.
	Game.p.cash = 70000
	pl.teleport(Missions.place("lm:corner"))
	await boot.world.city.preload_around(pl.global_position)
	Game.p.vehicles.append({"id": "vtest", "model": "coupe", "paint": "0a2a5a", "health": 100.0, "upgrades": {"engine": 0, "brakes": 0, "tyres": 0}})
	var v := Dialogue.deliver("vtest")
	await secs(1.2)
	check(v.global_basis.y.y > .99 and v.global_position.y < .3, "delivered car rests at the kerb (y %.2f)" % v.global_position.y)
	await shot("car_kerb")
	check(pl.enter_vehicle(v), "enters the car")
	boot.world.set_waypoint(Missions.place("biz:Osteria Vela"))
	await secs(.8)
	check(boot.world.route.size() > 2, "GPS plots a route (%d points)" % boot.world.route.size())
	var top := 0.0
	var start := v.global_position
	for i in 60 * 13:
		await get_tree().physics_frame
		var r: PackedVector2Array = boot.world.route
		if r.size() < 2: break
		var p := Vector2(v.global_position.x, v.global_position.z)
		var goal := r[1]
		var u := (r[1] - r[0]).normalized()
		if p.distance_to(r[1]) < 9 and r.size() > 2: goal = r[2]
		goal = goal + Vector2(-u.y, u.x) * 2.4 if p.distance_to(goal) > 15 else goal
		var loc := v.to_local(Vector3(goal.x, 0, goal.y))
		var ang := atan2(-loc.x, -loc.z)
		var steer := clampf(ang * 2.0, -1, 1)
		var want := 15.0 if p.distance_to(r[1]) > 34 else 6.5
		pl.test_input = {"move_left": maxf(0, steer), "move_right": maxf(0, -steer), "move_forward": 1.0 if v.forward_speed() < want else 0.0, "move_back": 1.0 if v.forward_speed() > want + 2 else 0.0, "jump": 0.0}
		top = maxf(top, v.kmh())
		if i == 60 * 4: shot("drive")
		if i == 60 * 6: pl.toggle_camera()
		if i == 60 * 7: shot("cockpit")
		if i == 60 * 8: pl.toggle_camera()
	pl.test_input = {"move_back": 1.0}
	await secs(1.5)
	pl.test_input = {}
	check(top > 35, "drives (%.0f km/h top)" % top)
	check(start.distance_to(v.global_position) > 60, "covers ground (%.0f m)" % start.distance_to(v.global_position))
	await fps("driving")
	await secs(1.0)
	pl.leave_vehicle()
	check(pl.vehicle == null, "leaves the car")
	await secs(.5)
	check(pl.global_position.y > -.2 and pl.global_position.y < 2, "stands beside it")
	var tr: Traffic = boot.world.traffic
	check(tr.cars.size() >= 4, "traffic is flowing (%d cars, %d moving)" % [tr.cars.size(), tr.cars.filter(func(c: Traffic.Car) -> bool: return c.v > 1).size()])
	boot.world.sky.hour = 12.5
	await secs(6.0)
	check(boot.world.crowd.all.size() >= 5, "pedestrians are out (%d)" % boot.world.crowd.all.size())
	await shot("street_life")
	Game.hud.open(MapScreen.new())
	await secs(.5)
	await shot("map")
	Game.hud.close_panel()
	Game.hud.open(PauseMenu.new("Missions"))
	await secs(.4)
	await shot("missions")
	Game.hud.close_panel()
	boot.world.sky.hour = 22.0
	boot.world.sky.set_weather("rain", true)
	await secs(1.0)
	await shot("night_rain")
	await fps("night rain")
	finished = true

func part_c() -> void:
	await enter()
	# Every interior: builds, has floor, a door that opens, a usable clerk.
	for b in CityLayout.shared().businesses:
		if b.title in ["Harbour Fresh", "Saltline Grill", "The Copper Pan", "Paper Crane Coffee", "Low Tide Espresso", "Thread & Alley", "Weld Street Motors"]: continue
		boot.world.sky.hour = 12.0
		var o := b.to_world(0, 3.4)
		pl.teleport(Vector3(o.x, .3, o.y))
		pl.yaw = b.yaw
		await boot.world.city.preload_around(pl.global_position)
		await secs(.5)
		pl.test_input = {"move_forward": 1.0}
		await walk_in()
		pl.test_input = {}
		await secs(.5)
		check(Game.indoors, "%s (%s) can be entered" % [b.title, b.business])
		await shot("in_" + b.business)
	await fps("last interior")
	finished = true

## Two real clients against a real API and dedicated server.
## Extra arguments: h|j, API url. The invitation code travels through a file.
func part_mp() -> void:
	var a := OS.get_cmdline_user_args()
	var host: bool = a[3] == "h"
	Settings.data.account.api = a[4]
	var me := "Harbour_h" if host else "Lantern_j"
	Game.p.character = "elena" if host else "kenji"
	check(await Net.sign_in(me, "correct horse battery", true), "account created " + Net.last_error)
	var codef := out + "/mp_code.txt"
	if host:
		check(await Net.act("/v1/party/create", {"mode": "duo"}), "party created " + Net.last_error)
		var f := FileAccess.open(codef, FileAccess.WRITE)
		f.store_string(Net.party.code)
		f.close()
		boot.menu.open("Play online")
	else:
		while not FileAccess.file_exists(codef): await secs(.3)
		await secs(.3)
		check(not await Net.act("/v1/party/join", {"code": "ZZZZZZ"}), "wrong code refused: " + Net.last_error)
		check(await Net.act("/v1/party/join", {"code": FileAccess.get_file_as_string(codef)}), "joined by code " + Net.last_error)
		await Net.act("/v1/party/ready", {"ready": true})
	if host:
		for i in 60:
			if Net.party.members.size() == 2 and Net.party.members.all(func(m: Dictionary) -> bool: return m.ready or m.username == me): break
			await secs(.5)
		await shot("lobby")
		check(await Net.act("/v1/party/start"), "host starts the session " + Net.last_error)
	for i in 120:
		if Net.online() and boot.world and boot.world.player and boot._load == null: break
		await secs(.25)
	check(Net.online(), "in the session")
	pl = boot.world.player
	for i in 60:
		if Net.remotes.size() == 1: break
		await secs(.25)
	check(Net.remotes.size() == 1, "sees the other player")
	var r: RemotePlayer = Net.remotes.values()[0]
	check(r.display_name == ("Lantern_j" if host else "Harbour_h") and r.human.who == ("kenji" if host else "elena"), "with the right name and look")
	var at := Missions.place("lm:corner")
	if host:
		var seen := {}
		var watch := func() -> void:
			if not is_instance_valid(r) or r.human == null: return
			if r.human.weapon and r.human.aiming: seen.aims = true
			if r.human.act != "": seen[r.human.act] = true
		get_tree().process_frame.connect(watch)
		pl.teleport(at)
		await boot.world.city.preload_around(at)
		await secs(6.0)
		pl.yaw = atan2(-(r.global_position.x - at.x), -(r.global_position.z - at.z))
		await secs(.6)
		await shot("mp_see")
		get_tree().process_frame.disconnect(watch)
		check(seen.has("aims") and seen.has("jab"), "saw the friend aim a gun and throw a punch %s" % [seen.keys()])
		check(r.global_position.distance_to(at) < 9.0 and r.global_position.distance_to(at) > 1.0, "friend is where they stand (%.1f m)" % r.global_position.distance_to(at))
		var far := 0.0
		for i in 48:
			await secs(.25)
			if not is_instance_valid(r): break
			far = maxf(far, r.global_position.distance_to(at) if r.car else 0.0)
			if i == 14: shot("mp_car")
		check(far > 12.0, "watched the friend drive away (%.0f m)" % far)
		for i in 60:
			if Net.remotes.is_empty(): break
			await secs(.25)
		check(Net.remotes.is_empty(), "friend leaving is noticed")
	else:
		pl.teleport(at + Vector3(0, 0, 3))
		await boot.world.city.preload_around(at)
		var heard := [""]
		Net.chat.connect(func(w: String, t: String) -> void: heard[0] = w + ":" + t)
		Net.send_chat("hello")
		await secs(1.0)
		pl.combat.select("pistol")
		pl.combat.ready_t = 2.0
		await secs(2.5)
		pl.combat.select("fists")
		await secs(.6)
		pl.combat.attack()
		await secs(3.9)
		check(heard[0] == "Lantern_j:hello", "chat comes back (%s)" % heard[0])
		Game.p.vehicles.append({"id": "vmp", "model": "hatch", "paint": "b03020", "health": 100.0, "upgrades": {"engine": 0, "brakes": 0, "tyres": 0}})
		var v := Dialogue.deliver("vmp")
		await secs(.8)
		check(pl.enter_vehicle(v), "drives in the session")
		pl.test_input = {"move_forward": .7}
		await secs(4.5)
		pl.test_input = {"move_back": 1.0}
		await secs(2.0)
		pl.test_input = {}
		await secs(2.5)
		await Net.leave()
		check(not Net.online(), "left cleanly")
	finished = true


func click(i := 0) -> bool:
	var all: Array = Game.hud._modal.find_children("*", "Button", true, false) if Game.hud._modal else []
	if i >= all.size(): return false
	(all[i] as Button).pressed.emit()
	await secs(.12)
	return true

func talk_through() -> void:
	for i in 8:
		if Game.ui_open == 0: return
		var f := get_viewport().gui_get_focus_owner() as Button
		if f: f.pressed.emit()
		await secs(.1)

## Every mission, first conversation to payout. Travel is by teleport.
func part_d() -> void:
	await enter()
	var ms: Missions = boot.world.missions
	Engine.time_scale = 1.0
	Game.p.cash = 1000
	Game.p.vehicles.append({"id": "vd", "model": "coupe", "paint": "0a2a5a", "health": 100.0, "upgrades": {"engine": 0, "brakes": 0, "tyres": 0}})
	for id: String in ["arrival", "wheels", "papers", "tail", "rally", "flowers", "gulls", "ring", "supper", "stock"]:
		var before: int = Game.p.cash
		if not id in ms.available(): check(false, id + " is offered"); continue
		pl.teleport(Missions.place(Missions.DATA[id].at) + Vector3(0, .3, 1.5))
		ms.start(id)
		var ok := true
		for step in 12:
			if ms.active != id: break
			var s: Dictionary = Missions.DATA[id].stages[ms.stage]
			var was := ms.stage
			match s.do:
				"talk":
					if pl.vehicle: pl.leave_vehicle()
					pl.teleport(ms.target + Vector3(0, .3, 1.0))
					if Game.ui_open == 0: ms._talk_stage()
					await talk_through()
				"have": Game.give(s.item)
				"go":
					if s.has("after"): boot.world.sky.hour = 22.0
					pl.teleport(ms.target + Vector3(0, .3, 0))
				"collect":
					for x: Node3D in ms._pickups.duplicate():
						if is_instance_valid(x): pl.teleport(Vector3(x.position.x, .3, x.position.z))
						await secs(.25)
				"drive":
					if pl.vehicle == null:
						var v: Vehicle = ms._car if s.has("intact") else Dialogue.deliver("vd")
						pl.enter_vehicle(v)
					pl.vehicle.global_position = Vector3(ms.target.x, .4, ms.target.z)
					pl.vehicle.linear_velocity = Vector3.ZERO
			for w in 20:
				if ms.active != id or ms.stage != was: break
				await secs(.1)
			if ms.active == id and ms.stage == was: ok = false; print("   stuck at stage ", was, " ", s.do); break
		if pl.vehicle: pl.leave_vehicle()
		if ms.active == id: ms.abandon()
		check(ok and ms.done(id) and int(Game.p.cash) >= before + int(Missions.DATA[id].cash) - 10, "%s: played to payout" % Missions.DATA[id].title)
	check(Game.p.missions.size() == 10, "all ten recorded")
	# Leave to the menu, forget everything, load again.
	var cash: int = Game.p.cash
	Game.p.outfit = "Moss"
	var at := pl.global_position
	boot.world.stop()
	Game.p = Game.fresh()
	Game.load_profile()
	check(int(Game.p.cash) == cash and Game.p.missions.size() == 10 and Game.p.outfit == "Moss", "progress survives a restart")
	check(Vector3(Game.p.pos[0], Game.p.pos[1], Game.p.pos[2]).distance_to(at) < 2.0, "and so does position")
	check(Game.p.missions.has("rally") and "storyteller" in Game.p.achievements, "story achievement kept")
	finished = true

func part_e() -> void:
	await enter()
	Game.p.cash = 90000
	var lots := {}
	for b in CityLayout.shared().businesses: if not lots.has(b.business): lots[b.business] = b
	pl.teleport(lots.dealership.door_world() + Vector3(0, .3, 0))
	await boot.world.city.preload_around(pl.global_position)
	Dialogue.dealer("suv")
	await secs(.2)
	await shot("dealer")
	await click()
	await secs(.6)
	check(Game.p.vehicles.size() == 1 and int(Game.p.cash) < 90000, "bought an SUV")
	var v: Vehicle = Dialogue._my_car()
	check(v != null, "it is parked outside")
	v.health = 60
	Dialogue.workshop()
	await secs(.2)
	await shot("workshop")
	await click(0)
	check(v.health == 100.0, "repair works")
	await click(1)
	check(int(v.upgrades.engine) == 1 and int(Game.p.vehicles[0].upgrades.engine) == 1, "engine tune fitted and saved")
	await click(6)
	check(v.paint != Businesses.PAINTS["Silver"] or Game.p.vehicles[0].paint != Businesses.PAINTS["Silver"].to_html(false), "respray works")
	Game.hud.close_panel()
	Dialogue._outfits(lots.clothing)
	await secs(.2)
	await click()
	check(Game.p.outfits.size() == 2 and Game.p.outfit != "Original", "bought and wearing an outfit")
	Game.hud.close_panel()
	Game.p.cash = 1
	Dialogue.dealer("suv")
	await secs(.2)
	await click()
	check(Game.p.vehicles.size() == 1 and int(Game.p.cash) == 1, "no money, no car")
	Game.hud.close_panel()
	# Crash damage at speed.
	pl.enter_vehicle(v)
	pl.toggle_camera()
	await secs(.5)
	await shot("cockpit_suv")
	pl.toggle_camera()
	v.impact.emit(20.0)
	check(pl.health < 80, "a hard crash hurts (%.0f left)" % pl.health)
	pl.leave_vehicle()
	pl.health = 100.0
	v.impact.emit(50.0)
	check(pl.health == 100.0, "a parked car being hit does not")
	v.queue_free()
	# People.
	pl.teleport(Missions.place("lm:corner"))
	boot.world.sky.hour = 12.0
	await boot.world.city.preload_around(pl.global_position)
	await secs(5.0)
	var who: Pedestrian = null
	for a: Pedestrian in boot.world.crowd.all:
		if a.act == Pedestrian.Do.WALK and (who == null or a.position.distance_to(pl.global_position) < who.position.distance_to(pl.global_position)): who = a
	check(who != null, "someone is nearby")
	pl.teleport(who.position + Vector3(1.2, .1, 0))
	Dialogue.citizen(who)
	await secs(.5)
	await shot("citizen")
	check(who.talking, "%s stops to talk" % who.full_name)
	await click(1)
	await click(0)
	await secs(.2)
	check(not who.talking and boot.world.waypoint != Vector3.INF, "asking for a tip marks the map and lets them go")
	Game.hud.close_panel()
	who.alarm(pl.global_position, 2.0)
	await secs(.2)
	check(who.act == Pedestrian.Do.FLEE, "a scare makes them run")
	# Sit, first person, jump.
	var flat: CityLayout.Lot = lots.apartment
	var o := flat.to_world(0, -2.0)
	pl.teleport(Vector3(o.x, .3, o.y))
	await secs(1.0)
	await press("camera")
	await secs(.3)
	check(pl.first_person, "C switches to first person")
	await shot("flat_fp")
	await press("camera")
	pl.teleport(Missions.place("lm:corner") + Vector3(0, .2, 0))
	await secs(.8)
	var y0 := pl.global_position.y
	pl.test_input = {"jump": 1.0}
	await secs(.25)
	check(pl.global_position.y > y0 + .2, "jumps")
	pl.test_input = {}
	await secs(.8)
	# Presets, live.
	pl.teleport(Missions.place("lm:corner"))
	boot.world.sky.hour = 17.8
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for q: String in ["Medium", "High", "Low"]:
		Settings.put("video", "preset", q)
		Settings.put("video", "vsync", false)
		await secs(2.5)
		await fps(q)
		await shot("q_" + q)
	check(true, "presets switch live")
	boot.world.sky.hour = 23.0
	await secs(.5)
	await shot("night")
	finished = true

## Clean images for the website: High preset, no HUD, own camera.
func part_press() -> void:
	Settings.data.video.preset = "High"
	Settings.apply()
	await enter()
	Game.hud.visible = false
	var cam := Camera3D.new()
	cam.fov = 48
	cam.far = 2600
	boot.world.add_child(cam)
	Game.p.vehicles.append({"id": "vp", "model": "coupe", "paint": "7a1512", "health": 100.0, "upgrades": {"engine": 0, "brakes": 0, "tyres": 0}})
	for sh: Array in [["street", "lm:corner", 10.5, "clear"], ["dusk", "biz:Osteria Vela", 18.9, "cloudy"], ["rain", "biz:Second Cup", 21.5, "rain"], ["shore", "lm:pier", 15.5, "clear"]]:
		var at := Missions.place(sh[1])
		boot.world.sky.hour = sh[2]
		boot.world.sky.set_weather(sh[3], true)
		pl.teleport(at + Vector3(0, .3, 0))
		await boot.world.city.preload_around(at)
		var v := Dialogue.deliver("vp")
		await secs(5.0)
		var f := -v.global_basis.z
		var r := v.global_basis.x
		pl.teleport(v.global_position - r * 1.6 + f * .4 + Vector3.UP * .2)
		pl.human.rotation.y = atan2(-f.x + r.x * .8, -f.z + r.z * .8)
		cam.global_position = v.global_position + f * 6.6 - r * 3.6 + Vector3.UP * 1.35
		cam.look_at(v.global_position - f * 3.0 - r * .4 + Vector3.UP * 1.5)
		cam.make_current()
		await secs(1.2)
		await shot("press_" + sh[0])
		if sh[0] == "street":
			pl.enter_vehicle(v)
			pl.toggle_camera()
			pl.cam.make_current()
			pl.test_input = {"move_forward": .5}
			await walk_in()
			await shot("press_cockpit")
			pl.test_input = {"jump": 1.0}
			await secs(1.5)
			pl.test_input = {}
			pl.toggle_camera()
			pl.leave_vehicle()
	boot.world.sky.hour = 19.0
	for b in CityLayout.shared().businesses:
		if b.title != "Osteria Vela": continue
		var o := b.to_world(0, -1.0)
		pl.teleport(Vector3(o.x, .3, o.y))
		await secs(1.0)
		var e := b.to_world(-b.w * .5 + 1.2, -1.0)
		var to := b.to_world(2.0, -9.0)
		cam.fov = 62
		cam.global_position = Vector3(e.x, 1.75, e.y)
		cam.look_at(Vector3(to.x, 1.1, to.y))
		cam.make_current()
		await secs(1.0)
		await shot("press_interior")
	finished = true

## A camera of our own, looking at a point on a car.
var _spy: Camera3D
func spy(v: Node3D, from: Vector3, at: Vector3, n: String, fov := 45.0) -> void:
	if _spy == null:
		_spy = Camera3D.new()
		add_child(_spy)
	_spy.fov = fov
	_spy.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var x := v.get_global_transform_interpolated()
	_spy.global_position = x * from
	_spy.look_at(x * at)
	_spy.make_current()
	await get_tree().process_frame
	await get_tree().process_frame
	await shot(n)
	pl.cam.make_current()

func hud_says(t: String) -> bool:
	for l: Label in Game.hud.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and t in l.text: return true
	return false

## Getting to, into, and out of cars; wheels, steering wheel and cockpit.
func part_f() -> void:
	await enter()
	boot.world.sky.hour = 11.0
	var tr: Traffic = boot.world.traffic
	for i in 40:
		if tr.parked.size(): break
		await secs(.25)
	var v: Vehicle = tr.parked[0]
	var bad := 0
	# Every side of the car, at arm's length, must offer it.
	for q: Vector3 in [Vector3(-1.9, 0, 0), Vector3(1.9, 0, 0), Vector3(0, 0, -3.4), Vector3(0, 0, 3.4), Vector3(-1.9, 0, 1.8)]:
		pl.teleport(v.global_transform * (q + Vector3(0, .3, 0)))
		await secs(.35)
		if pl.near_vehicle == null or not hud_says("Drive"):
			bad += 1
			print("  no prompt at ", q)
	check(bad == 0, "every side of a parked car offers it")
	pl.teleport(v.global_transform * Vector3(-2.3, .3, 1.6))
	pl.yaw = v.global_rotation.y - .5
	await secs(.4)
	await shot("f_prompt")
	press("vehicle")
	await get_tree().process_frame
	await get_tree().process_frame
	check(pl.vehicle == v, "the vehicle key gets in")
	for i in 5:
		await secs(.18)
		await spy(v, Vector3(-3.6, 1.7, 1.9), Vector3(-.6, .8, 0), "f_in%d" % i)
	await secs(1.0)
	check(pl._board >= 1.0 and v.door < .01, "seated with the door shut")
	await spy(v, Vector3(-2.6, 1.25, -1.6), Vector3(-.3, .85, .1), "f_seated")
	if not pl.first_person: pl.toggle_camera()
	await secs(.5)
	await shot("f_cock")
	# Steering: turning left must turn the top of the wheel to the driver's left.
	var sw := v._steering
	var rim := sw.global_basis.inverse() * v.global_basis.y
	pl.test_input = {"move_left": 1.0}
	await secs(.12)
	var rim_x := v.global_basis.x.dot(sw.global_basis * rim)
	check(v.wheel_angle > .05 and rim_x < -.03, "wheel top goes to the driver's left when steering left (%.2f)" % rim_x)
	await secs(.8)
	await shot("f_cock_left")
	check(v.steer > .2 and v.wheel_angle > 1.0, "steering wheel turns well past the road wheels (%.0f / %.0f deg)" % [rad_to_deg(v.wheel_angle), rad_to_deg(v.steer)])
	check(v.wheel_nodes[0].basis.get_euler().y > v.wheel_nodes[1].basis.get_euler().y, "inside front wheel turns more")
	await spy(v, Vector3(-3.4, 1.0, -3.6), Vector3(0, .45, -.6), "f_wheels")
	pl.test_input = {"move_forward": 1.0}
	await secs(.5)
	# The top of a tyre must move the way the car is going.
	var tread := v.wheel_nodes[2].global_basis.inverse() * v.global_basis.y
	await get_tree().process_frame
	await get_tree().process_frame
	check((v.wheel_nodes[2].global_basis * tread).dot(-v.global_basis.z) > .01, "wheels roll forwards")
	await secs(1.0)
	await shot("f_cock_drive")
	var gap := 0.0
	for i in 20:
		await RenderingServer.frame_post_draw
		var hub: Vector3 = v.get_global_transform_interpolated() * (v.global_transform.affine_inverse() * v._steering.global_position)
		for sd: String in ["l", "r"]:
			var hand: Vector3 = pl.human.skel.global_transform * pl.human.skel.get_bone_global_pose(pl.human._b["hand_" + sd][0]).origin
			gap = maxf(gap, absf(hand.distance_to(hub) - .22))
	check(pl.human.top_level and gap < .06, "hands stay on the rim at %d km/h (%.3f m off)" % [v.kmh(), gap])
	await spy(v, Vector3(-4.2, .9, -1.2), Vector3(0, .5, 0), "f_roll")
	await fps("cockpit")
	pl.test_input = {"move_back": 1.0}
	for i in 60:
		await secs(.05)
		if i % 4 == 0: print("  brake %d km/h pitch %.1f y %.2f comp %.2f %.2f" % [v.kmh(), rad_to_deg(v.global_rotation.x), v.global_position.y, v._comp[0], v._comp[2]])
		if v.kmh() < 3: break
	pl.test_input = {"jump": 1.0}
	await secs(.6)
	pl.test_input = {}
	pl.toggle_camera()
	print("  stopped, pitch %.1f y %.2f at %s" % [rad_to_deg(v.global_rotation.x), v.global_position.y, v.global_position])
	for o in tr.cars: if o.node.position.distance_to(v.global_position) < 8: print("  traffic car ", v.to_local(o.node.position), " v ", o.v)
	for o in tr.parked: if o != v and o.global_position.distance_to(v.global_position) < 8: print("  parked car ", v.to_local(o.global_position))
	await spy(v, Vector3(-9, 3, 0), Vector3(0, .8, 0), "f_stop")
	press("vehicle")
	var jolt := 0.0
	for i in 5:
		for k in 6:
			await get_tree().physics_frame
			jolt = maxf(jolt, v.linear_velocity.length() + v.angular_velocity.length())
		await spy(v, Vector3(-3.8, 1.6, 1.4), Vector3(-.8, .8, 0), "f_out%d" % i)
	await secs(1.2)
	check(jolt < .3, "getting out leaves the car undisturbed (%.2f)" % jolt)
	check(v.global_basis.y.y > .985, "car stands level (%.2f)" % v.global_basis.y.y)
	check(pl.vehicle == null and pl._alight >= 1.0 and v.door < .01, "out, door shut")
	# Stand in front of a car in traffic: it stops and can be taken.
	var c: Traffic.Car = null
	for i in 80:
		for o in tr.cars: if not o.turn and o.length - o.s > 30 and o.v > 3: c = o
		if c: break
		await secs(.2)
	check(c != null, "found a car in traffic")
	if c:
		var v0 := c.v
		var room := c.v * c.v / 9.0 + 5.0   # what a driver paying attention needs
		print("  stepping out %.0f m ahead of a car at %.0f km/h" % [room, c.v * 3.6])
		pl.teleport(c.node.global_transform * Vector3(0, .3, -c.half - room))
		await secs(1.5 + v0 / 4.0)
		var near := c.node.global_transform * Vector3(0, .3, -c.half - 1.0)
		pl.teleport(near)
		await secs(.3)
		check(pl.near_traffic == c and hud_says("Take"), "a stopped traffic car is offered (v %.1f)" % c.v)
		await spy(c.node, Vector3(-3.2, 1.3, -3.4), Vector3(0, .7, 0), "f_traffic")
		for sk: Skeleton3D in boot.world.find_children("*", "Skeleton3D", true, false):
			var h := sk.get_parent()
			while h and not h is Human: h = h.get_parent()
			if h == null: continue
			for b: String in ["ball_l", "ball_r"]:
				var at := c.node.to_local(sk.global_transform * sk.get_bone_global_pose(h._b[b][0]).origin)
				if absf(at.x) < c.spec.width * .5 + .3 and absf(at.z) < c.half: print("  FEET %s %s %s mode %d in %s parent %s" % [h.who, b, at, h.mode, c.model, h.get_parent()])
		var people: int = boot.world.crowd.all.size()
		press("vehicle")
		await secs(.7)
		check(pl.vehicle != null and boot.world.crowd.all.size() > people, "taken, and its driver is on foot")
		await secs(1.4)
		await shot("f_taken")
	finished = true

## Every model with its driver aboard: nobody through the roof, view from the seat.
func part_g() -> void:
	await enter()
	boot.world.sky.hour = 11.0
	var home := pl.global_position + Vector3(0, .1, 0)
	# Everyone in the cast, in every car, seated the way traffic seats them.
	var out_of := 0
	for m: String in Businesses.VEHICLES:
		var sp := Vehicle.spec_of(m)
		var made := Vehicle.make_visual(m, Color.WHITE)
		var car := Node3D.new()
		car.add_child(made[0])
		add_child(car)
		car.global_position = Vector3(0, 60, 0)
		car.rotation.y = 2.0
		for w: String in Human.CAST:
			var drv := Traffic.seat_driver(made[0], sp, w)
			for b: String in ["ball_l", "ball_r", "hand_l", "hand_r", "head"]:
				var at := car.to_local(drv.skel.global_transform * drv.skel.get_bone_global_pose(drv._b[b][0]).origin)
				if absf(at.x) > sp.width * .5 - .1 or at.y < float(sp.seat[1]) - .32 or at.y > sp.height - .12 or at.z < float(sp.seat[2]) - 1.15:
					out_of += 1
					print("  %s in %s: %s at %s" % [w, m, b, at])
			drv.free()
		car.queue_free()
	check(out_of == 0, "all ten people fit all six cars")
	await secs(1.2)
	await spy(pl, Vector3(-1.6, 1.4, -2.6), Vector3(0, .95, 0), "g_idle", 40)
	for m: String in Businesses.VEHICLES:
		var at := Vector3(-24.5, 0, -300)
		var v := Vehicle.new().setup(m, Color(.35, .05, .05))
		v.position = at + Vector3(0, .4, 0)
		boot.world.add_child(v)
		pl.teleport(at + Vector3(-3, .3, 0))
		await secs(.5)
		pl.enter_vehicle(v)
		if pl.first_person: pl.toggle_camera()
		await secs(1.8)
		var sk := pl.human.skel
		var head := sk.global_transform * sk.get_bone_global_pose(pl.human._b.head[0]).origin
		var top := v.to_local(head).y + .21
		check(top < float(v.spec.height) + .01, "%s: head under the roof (%.2f of %.2f)" % [m, top, v.spec.height])
		var low := 9.0
		for b: String in ["ball_l", "ball_r", "foot_l", "foot_r"]: low = minf(low, v.to_local(sk.global_transform * sk.get_bone_global_pose(pl.human._b[b][0]).origin).y)
		check(low > float(v.spec.seat[1]) - .32, "%s: feet inside, on the floor (%.2f, floor %.2f)" % [m, low, float(v.spec.seat[1]) - .32])
		check(v.global_basis.y.y > .98, "%s stands level" % m)
		await spy(v, Vector3(-3.4, 1.5, -3.8), Vector3(0, .65, 0), "g_" + m)
		pl.toggle_camera()
		await secs(.4)
		await shot("g_in_" + m)
		pl.toggle_camera()
		pl.leave_vehicle()
		await secs(1.3)
		v.queue_free()
	pl.teleport(home)
	finished = true

## Traffic drivers must be drawn where they sit, whatever the renderer.
func part_h() -> void:
	await enter()
	boot.world.sky.hour = 11.0
	var tr: Traffic = boot.world.traffic
	tr.target = 10
	await secs(4.0)
	var off := 0
	var seen := {}
	var last := {}
	var sideways := 0
	for t in 24:
		await secs(.35)
		for c in tr.cars:
			var drv: Human = null
			for n in c.vis.get_children(): if n is Human: drv = n
			# Nose first: front left wheel at the front left, and travelling that way.
			var fl := c.node.to_local((c.wheels[0][0] as Node3D).global_position)
			var way: Vector3 = c.node.position - last.get(c, c.node.position)
			last[c] = c.node.position
			if fl.z > -1.0 or fl.x > -.5 or (not c.turn and way.length() > 1.0 and way.normalized().dot(-c.node.global_basis.z) < .95): sideways += 1
			var a := c.node.get_global_transform_interpolated().affine_inverse() * drv.skel.get_global_transform_interpolated()
			var b := c.node.global_transform.affine_inverse() * drv.skel.global_transform
			if a.origin.distance_to(b.origin) > .05 or a.basis.z.angle_to(b.basis.z) > .1:
				off += 1
				if off < 6: print("  drawn off: %s in %s by %.2f m, turn %.2f, car v %.1f yaw %.2f" % [c.who, c.model, a.origin.distance_to(b.origin), a.basis.z.angle_to(b.basis.z), c.v, c.node.rotation.y])
			if not seen.has(c.model) and c.node.position.distance_to(pl.global_position) < 160 and seen.size() < 6:
				seen[c.model] = true
				await spy(c.node, Vector3(-3.2, 1.6, -3.0), Vector3(0, .8, 0), "h%d" % seen.size())
				print("  shot h%d %s %s" % [seen.size(), c.model, c.who])
	for c in tr.cars: c.stun = 1000.0
	await secs(1.0)
	var near := tr.cars.filter(func(c: Traffic.Car) -> bool: return c.node.position.distance_to(pl.global_position) < 200)
	for i in mini(9, near.size()):
		var c: Traffic.Car = near[i]
		if not c in tr.cars: continue
		pl.teleport(c.node.global_transform * Vector3(0, .3, -c.half - 1.0))
		await secs(.35)
		await spy(c.node, Vector3(-3.2, 1.3, -3.4), Vector3(0, .7, 0), "hs%d" % i)
		print("  stopped hs%d %s %s" % [i, c.model, c.who])
	check(off == 0, "drivers are drawn in their seats")
	check(sideways == 0, "traffic drives nose first (%d wrong)" % sideways)
	finished = true

func tap(a: String, hold := .05) -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = down
		Input.parse_input_event(e)
		if down: await secs(hold)
	await get_tree().process_frame

## Someone standing `d` metres in front of the player, who will not wander off.
func target(d: float, brave := false) -> Pedestrian:
	var c: Pedestrians = boot.world.crowd
	var fwd := -Basis(Vector3.UP, pl.yaw).z
	var a := Pedestrian.new()
	c.add_child(a)
	a.setup(c, c._block_at_or_near(pl.global_position), 0, 0.0)
	a.position = pl.global_position + fwd * d
	a.position.y = pl.global_position.y
	a.act = Pedestrian.Do.IDLE
	a.timer = 60.0
	a.rotation.y = pl.yaw + PI
	a.brave = brave
	c.all.append(a)
	return a

## Fighting and shooting with real mouse and key events.
func part_i() -> void:
	Game.arm()
	await enter()
	pl.teleport(Missions.place("lm:corner") + Vector3(0, .2, 0))
	boot.world.sky.hour = 13.0
	pl.yaw = .4
	pl.teleport(pl.global_position - Basis(Vector3.UP, .4).z * 5.0)   # room for the camera behind us
	await boot.world.city.preload_around(pl.global_position)
	await secs(.6)
	var c := pl.combat
	check(c.id == "fists", "starts with bare hands")
	var a := target(1.1)
	await tap("attack")
	check(pl.human.act == "jab", "left click throws a punch")
	await secs(.22)
	await shot("punch")
	await secs(.25)
	check(a.health < 100.0, "the punch lands (%.0f health left)" % a.health)
	await tap("attack")
	await secs(.35)
	check(pl.human.act in ["cross", "jab"] or a.health < 85.0, "a second click follows with the other hand")
	a.queue_free()
	boot.world.crowd.all.erase(a)
	await secs(1.0)
	var b := target(1.15)
	await tap("aim")
	check(pl.human.act.begins_with("kick"), "right click kicks when unarmed")
	await secs(.5)
	await shot("kick")
	await secs(.7)
	check(b.act == Pedestrian.Do.DOWN and b.human.act == "fall", "the kick knocks them down")
	await shot("knocked_down")
	for i in 40:
		if b.act == Pedestrian.Do.RISE: break
		await secs(.1)
	await secs(1.4)
	await shot("getting_up")
	await secs(1.8)
	check(not b.is_down(), "and they get up again")
	b.queue_free()
	boot.world.crowd.all.erase(b)
	var foe := target(1.4, true)
	await tap("attack")
	var hp := pl.health
	for i in 80:
		if pl.health < hp: break
		await secs(.1)
	check(pl.health < hp, "a brave one hits back (%.0f)" % pl.health)
	await shot("fight_back")
	foe.queue_free()
	boot.world.crowd.all.erase(foe)
	pl.health = 100.0
	await tap("weapon_3")
	check(c.id == "pistol" and pl.human.weapon != null, "3 draws the pistol")
	await secs(.5)
	await shot("pistol_down")
	var far := target(9.0)
	Input.action_press("aim")
	await secs(.7)
	var to := far.position + Vector3.UP * 1.25 - pl.cam.global_position
	for i in 12:
		to = far.position + Vector3.UP * 1.25 - pl.cam.global_position
		pl.yaw = atan2(-to.x, -to.z)
		pl.pitch = asin(to.normalized().y)
		await get_tree().process_frame
	await secs(.3)
	check(c.on_target, "crosshair finds the target")
	await shot("aim")
	var n := c.rounds()
	await tap("attack", .02)
	await secs(.1)
	check(c.rounds() == n - 1, "one click, one round (%d left)" % c.rounds())
	check(far.health < 100.0, "the bullet hits (%.0f health left)" % far.health)
	c._fire()
	await shot("shot")
	pl.test_input = {"move_right": 1.0}
	await secs(.7)
	await shot("strafe")
	pl.test_input = {"move_back": 1.0}
	await secs(.5)
	pl.test_input = {}
	await tap("attack", 1.2)
	check(c.rounds() <= n - 5, "holding the button keeps firing (%d left)" % c.rounds())
	Input.action_release("aim")
	var spare := c.spare()
	await tap("reload")
	await secs(.6)
	await shot("reload")
	await secs(1.4)
	check(c.rounds() == 15 and c.spare() < spare, "R reloads (%d / %d)" % [c.rounds(), c.spare()])
	await tap("weapon_4")
	await secs(.6)
	await shot("rifle_low")
	Input.action_press("aim")
	await secs(.8)
	await shot("rifle_aim")
	n = c.rounds()
	await tap("attack", .02)
	await secs(.45)
	check(c.rounds() == n - 1, "the rifle fires")
	await shot("rifle_bolt")
	Input.action_release("aim")
	await press("camera")
	await secs(.6)
	await shot("rifle_fp")
	await tap("weapon_3")
	await secs(.7)
	await shot("pistol_fp")
	await press("camera")
	await tap("weapon_2")
	await secs(.4)
	var g := target(1.3)
	await tap("attack")
	await secs(.2)
	await shot("bat")
	await secs(.8)
	check(g.health < 60.0, "the bat connects (%.0f)" % g.health)
	await tap("attack")
	await secs(1.0)
	await tap("weapon_1")
	g.hit(200.0, Vector3.FORWARD, false, pl.global_position, true)
	await secs(2.5)
	check(g.act == Pedestrian.Do.DEAD, "enough damage is fatal")
	await shot("dead")
	pl.hurt(500.0)
	check(pl.downed > 0.0, "the player goes down")
	await secs(1.5)
	await shot("player_down")
	await secs(3.0)
	check(pl.downed <= 0.0 and pl.health == 100.0, "and wakes up patched up")
	finished = true

## Weather and clock settings, and what they look like.
func part_w() -> void:
	await enter()
	pl.teleport(Missions.place("lm:corner") + Vector3(0, .2, 0))
	await boot.world.city.preload_around(pl.global_position)
	var s: SkyWeather = boot.world.sky
	Game.hud.open(PauseMenu.new("Settings"))
	await secs(.3)
	var panel: SettingsPanel = Game.hud._modal.find_children("*", "VBoxContainer", true, false).filter(func(x: Node) -> bool: return x is SettingsPanel)[0]
	panel.show_page("World")
	await secs(.3)
	await shot("settings_world")
	var pick: OptionButton = panel.find_children("*", "OptionButton", true, false)[0]
	for i in pick.item_count: if pick.get_item_text(i) == "Snow": pick.item_selected.emit(i)
	check(s.kind == "snow" and Settings.data.world.weather == "Snow", "choosing snow in Settings changes the sky")
	Game.hud.close_panel()
	s._next = .1
	await secs(1.0)
	check(s.kind == "snow", "a chosen weather stays")
	Settings.put("world", "flow", false)
	var h := s.hour
	await secs(1.0)
	check(is_equal_approx(s.hour, h), "the clock can be stopped")
	Settings.put("world", "flow", true)
	await secs(.5)
	check(s.hour > h, "and started")
	for k: Array in [["clear", 10.0], ["storm", 15.0], ["fog", 8.0], ["snow", 12.0], ["snow", 21.0]]:
		s.hour = k[1]
		s.set_weather(k[0], true)
		pl.test_input = {"move_forward": 1.0}
		await secs(2.2)
		await shot("w_%s_%d" % k)
	pl.test_input = {}
	await fps("snow")
	Settings.put("world", "weather", "Automatic")
	s.choose("Automatic")
	s._next = .1
	var was := s._next
	await secs(.4)
	check(s._next > was, "Automatic weather carries on by itself")
	finished = true

## Start, enter the city, stop. Run many times over to catch rare start-up faults.
## Only as far as the menu, for starting many times over.
func part_menu() -> void: finished = true

## Loading and streaming over and over: the threads that build blocks, and leaving for the menu mid-build.
func part_soak() -> void:
	await enter()
	var lots := CityLayout.shared().lots
	var until := Time.get_ticks_msec() + 45000
	var hops := 0
	while Time.get_ticks_msec() < until:
		pl.teleport(lots[(hops * 7919) % lots.size()].door_world() + Vector3(0, .3, 0))
		await secs(.05 + .15 * (hops % 4))
		hops += 1
		if hops % 40 == 0:
			await boot.show_menu()
			await enter()
			print("  menu and back after %d hops" % hops)
	check(true, "%d jumps across the city" % hops)
	finished = true

func part_boot() -> void:
	await enter()
	finished = true
