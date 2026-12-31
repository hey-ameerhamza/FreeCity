class_name WorldScene
extends Node3D
## The running city: owns every world system and switches between menu and play.

var city := City.new()
var sky := SkyWeather.new()
var signals := Signals.new()
var traffic := Traffic.new()
var crowd := Pedestrians.new()
var missions: Missions
var hud: HUD
var player: Player
var menu_cam := Camera3D.new()
var route := PackedVector2Array()
var waypoint := Vector3.INF
var _route_t := 0.0
var _find_t := 0.0
var _cine := 0.0
var _shot := 0
## Slow camera moves behind the menu: [from, to, look from, look to, hour]
var _shots := []

func build(progress: Callable) -> void:
	World.scene = self
	add_child(city)
	await city.setup(func(v: float) -> void: progress.call(v * .6))
	sky.city = city
	add_child(sky)
	signals.setup(city.layout)
	add_child(signals)
	traffic.name = "Traffic"
	traffic.city = city
	traffic.signals = signals
	add_child(traffic)
	crowd.city = city
	crowd.signals = signals
	add_child(crowd)
	add_child(menu_cam)
	menu_cam.far = 2600
	menu_cam.fov = 42
	MapView.prepare(self)
	Settings.changed.connect(apply_quality)
	apply_quality()
	var l := city.layout
	var n := func(i: int, j: int) -> Vector2: return l.nodes[CityLayout.nid(i, j)]
	var a: Vector2 = n.call(7, 8)
	var b: Vector2 = n.call(5, 8)
	var c: Vector2 = n.call(4, 5)
	_shots = [
		[Vector3(a.x - 46, 3.2, a.y - 9), Vector3(a.x - 70, 3.6, a.y - 9), Vector3(a.x + 20, 16, a.y - 190), Vector3(a.x + 5, 17, a.y - 190), 18.75],
		[Vector3(b.x + 7.0, 1.9, b.y - 6), Vector3(b.x + 7.0, 2.3, b.y - 30), Vector3(b.x - 6, 9, b.y - 160), Vector3(b.x - 6, 10, b.y - 180), 19.1],
		[Vector3(c.x + 9, 1.8, c.y - 6), Vector3(c.x + 9, 1.9, c.y - 22), Vector3(c.x, 5, c.y - 110), Vector3(c.x, 5, c.y - 130), 18.4]]

func apply_quality() -> void:
	var q := Settings.preset()
	city.near_radius = q.near
	sky.set_lamp_count(q.lamps)
	sky.sun.directional_shadow_max_distance = q.shadow_dist
	sky.sun.directional_shadow_mode = q.splits as DirectionalLight3D.ShadowMode
	var e := sky.env
	var fp := RenderingServer.get_current_rendering_method() == "forward_plus"
	e.glow_enabled = q.glow
	e.glow_intensity = .45
	e.glow_bloom = .02
	e.glow_hdr_threshold = 1.4
	e.ssao_enabled = q.ssao and fp
	e.ssao_radius = 1.6
	e.ssr_enabled = q.ssr and fp
	traffic.target = q.traffic
	traffic.parked_max = 6 if q.traffic < 10 else 12
	crowd.target = q.peds

func menu(progress := Callable()) -> void:
	sky.running = false
	_next_shot()
	await city.preload_around(menu_cam.position, progress)

func _next_shot() -> void:
	_cine = 0.0
	var s: Array = _shots[_shot % _shots.size()]
	_shot += 1
	menu_cam.make_current()
	menu_cam.look_at_from_position(s[0], s[2])
	city.focus = s[0]
	sky.hour = s[4]
	sky.set_weather("cloudy", true)

func play(progress := Callable()) -> void:
	sky.running = true
	sky.hour = Game.p.hour
	var w: String = Settings.data.world.weather
	sky.set_weather("clear" if w == "Automatic" or Net.online() else w.to_lower(), true)
	var face := 0.0
	var at := Vector3(Game.p.pos[0], Game.p.pos[1], Game.p.pos[2])
	if at.length() < 1.0:
		# Arrive on the pavement outside Second Cup, looking along the street.
		var cafe: CityLayout.Lot
		for b in city.layout.businesses: if b.title == "Second Cup": cafe = b
		var o := cafe.to_world(7.5, 2.6)
		at = Vector3(o.x, .3, o.y)
		face = cafe.yaw + PI * .5 - .35
	if Net.online(): at = Missions.place("lm:corner") + Vector3(Net.session.get("slot", 0) * 1.4, .2, 0)
	await city.preload_around(at, progress)
	player = Player.new()
	player.position = at + Vector3.UP * .1
	player.yaw = face
	add_child(player)
	Game.player = player
	missions = Missions.new()
	add_child(missions)
	hud = HUD.new()
	Game.hud = hud
	add_child(hud)
	Game.ui_open = 0
	if DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func stop() -> void:
	if player == null: return
	Game.save()
	Net.disconnect_now()
	Game.player = null
	Game.hud = null
	Game.indoors = false
	Game.ui_open = 0
	for n: Node in [player, missions, hud]: n.queue_free()
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"): if v.get_parent() == self: v.queue_free()
	player = null
	missions = null
	hud = null
	route = PackedVector2Array()
	waypoint = Vector3.INF
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func to_menu() -> void:
	get_tree().root.get_node("Boot").show_menu()

func set_waypoint(p: Vector3) -> void:
	waypoint = p
	_route_t = 0.0

func _process(dt: float) -> void:
	var rain := clampf(sky.rain, 0, 1.4)
	Sfx.ambience("rain", rain * (.18 if Game.indoors else .6))
	Sfx.ambience("city", (.16 if Game.indoors else .42) * (1.0 - sky.night * .4))
	Sfx.ambience("wind", .10 + sky._wind * .12)
	if player == null:
		if _shots.is_empty(): return
		_cine += dt / 26.0
		var s: Array = _shots[(_shot - 1) % _shots.size()]
		var k := smoothstep(0.0, 1.0, _cine)
		menu_cam.look_at_from_position((s[0] as Vector3).lerp(s[1], k), (s[2] as Vector3).lerp(s[3], k))
		return
	city.focus = player.global_position
	_route_t -= dt
	if _route_t <= 0.0:
		_route_t = .7
		_update_route()
	_find_t -= dt
	if _find_t <= 0.0:
		_find_t = .5
		_discover()

func _update_route() -> void:
	var to := waypoint
	if to != Vector3.INF and Vector2(to.x - player.global_position.x, to.z - player.global_position.z).length() < 14.0:
		waypoint = Vector3.INF
		to = Vector3.INF
		Sfx.ui("notify")
	if to == Vector3.INF and missions.active != "": to = missions.target
	if to == Vector3.INF:
		route = PackedVector2Array()
		return
	route = city.layout.route(Vector2(player.global_position.x, player.global_position.z), Vector2(to.x, to.z))

## Turn-by-turn text for the dashboard.
func next_turn() -> String:
	if route.size() < 2: return ""
	var at := route[0]
	var d := 0.0
	for i in range(1, route.size()):
		d += at.distance_to(route[i])
		at = route[i]
		if i == route.size() - 1: return "Arrive in %s" % _metres(d)
		var u := (route[i] - route[i - 1]).normalized()
		var v := (route[i + 1] - route[i]).normalized()
		if route[i].distance_to(route[i - 1]) < 1.0 or route[i + 1].distance_to(route[i]) < 1.0: continue
		var c := u.cross(v)
		if absf(c) > .55:
			var r := city.layout.snap_to_road((route[i] + route[i + 1]) * .5)
			return "%s onto %s in %s" % ["Right" if c > 0 else "Left", r.road.name, _metres(d)]
	return ""

static func _metres(d: float) -> String:
	return "%d m" % (roundi(d / 10.0) * 10) if d < 1000 else "%.1f km" % (d / 1000.0)

func _discover() -> void:
	for id: String in Landmarks.LIST:
		if id in Game.p.found: continue
		var q := Missions.place("lm:" + id)
		if Vector2(q.x - player.global_position.x, q.z - player.global_position.z).length() < 26.0:
			Game.p.found.append(id)
			Game.toast.emit(Landmarks.LIST[id][0], Landmarks.LIST[id][1], "award")
			Game.add_xp(40)
			Game.earn(50)
			if Game.p.found.size() >= 8: Game.unlock("explorer")
			if Game.p.found.size() == Landmarks.LIST.size(): Game.unlock("cartographer")
