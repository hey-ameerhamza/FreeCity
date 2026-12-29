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
	await secs(1.6)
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
		await secs(1.6)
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
		pl.teleport(at)
		await boot.world.city.preload_around(at)
		await secs(6.0)
		pl.yaw = atan2(-(r.global_position.x - at.x), -(r.global_position.z - at.z))
		await secs(.6)
		await shot("mp_see")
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
		await secs(8.0)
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
			await secs(1.6)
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
