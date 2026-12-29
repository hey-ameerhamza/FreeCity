extends Node3D
## Measures every vehicle on a flat test pad.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1
func ticks(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _ready() -> void:
	Engine.time_scale = 4.0
	Engine.physics_ticks_per_second = 240
	Engine.max_physics_steps_per_frame = 64
	var g := StaticBody3D.new()
	var c := CollisionShape3D.new()
	c.shape = WorldBoundaryShape3D.new()
	g.add_child(c)
	add_child(g)
	var cars := {}
	var i := 0
	for m: String in ["sedan", "hatch", "suv", "coupe", "van", "pickup"]:
		var v := Vehicle.new().setup(m, Color.RED)
		v.position = Vector3(i * 60 - 150, .6, 900)
		add_child(v)
		v.driver = self
		cars[m] = v
		i += 1
	await ticks(120)
	var t100 := {}
	for m: String in cars:
		var v: Vehicle = cars[m]
		check(v.grounded == 4 and absf(v.linear_velocity.y) < .05 and v.global_basis.y.y > .999, "%s settles level (chassis y %.3f)" % [m, v.position.y])
		v.throttle = 1.0
	for t in 60 * 22:
		await ticks(1)
		for m: String in cars: if not t100.has(m) and cars[m].kmh() >= 100: t100[m] = t / 60.0
	for m: String in cars:
		var v: Vehicle = cars[m]
		check(t100.has(m) and t100[m] > 3.5 and t100[m] < 19, "%s 0-100 in %s s, reaches %.0f km/h, gear %d" % [m, t100.get(m, "-"), v.kmh(), v.gear + 1])
	for m: String in cars: cars[m].position.z = 500.0
	var from := {}
	for m: String in cars:
		cars[m].linear_velocity = -cars[m].global_basis.z * 27.78
		cars[m].throttle = 0
		cars[m].brake = 1
		from[m] = cars[m].position
	var dist := {}
	for t in 60 * 8:
		await ticks(1)
		for m: String in cars: if not dist.has(m) and cars[m].forward_speed() < .4: dist[m] = cars[m].position.distance_to(from[m]); cars[m].brake = 0
	for m: String in cars: check(dist.has(m) and dist[m] > 28 and dist[m] < 62, "%s brakes 100-0 in %.1f m" % [m, dist.get(m, -1)])
	for m: String in cars:
		cars[m].linear_velocity = -cars[m].global_basis.z * 16.0
		cars[m].throttle = .35
		cars[m].steer_in = 1.0
	await ticks(60 * 4)
	for m: String in cars:
		var v: Vehicle = cars[m]
		var ay := absf(v.angular_velocity.y) * v.linear_velocity.length() / 9.8
		check(v.global_basis.y.y > .9 and ay > .3 and ay < 1.3, "%s corners upright at %.2f g, %.0f km/h" % [m, ay, v.kmh()])
	print("RESULT ", "OK" if fails == 0 else "%d FAILED" % fails)
	get_tree().quit(fails)
