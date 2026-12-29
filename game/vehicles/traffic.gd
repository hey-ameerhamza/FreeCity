class_name Traffic
extends Node3D
## Ambient traffic and parked cars. Cars follow lanes, keep their distance, obey
## signals, give way at junctions and brake for people.

class Car:
	var node: AnimatableBody3D
	var vis: Node3D
	var mats: Dictionary
	var model: String
	var road: CityLayout.Road
	var fwd: bool
	var lane := 0
	var s := 0.0                 ## metres along the current path
	var path := PackedVector2Array()
	var length := 0.0
	var turn := false
	var next_road: CityLayout.Road
	var next_fwd: bool
	var v := 0.0
	var wheels: Array = []
	var spin := 0.0
	var stopped := 0.0
	var half := 2.3
	var stun := 0.0
	var brake := false
	var honk := 0.0

var city: City
var signals: Signals
var target := 12
var parked_max := 10
var cars: Array[Car] = []
var parked: Array[Vehicle] = []
var _t := 0.0
var _slots := {}
const MIX := ["sedan", "sedan", "hatch", "hatch", "suv", "suv", "van", "pickup", "coupe", "sedan"]

func _physics_process(dt: float) -> void:
	if city == null or city.layout == null: return
	_t -= dt
	if _t <= 0.0:
		_t = .4
		_population()
	var people := []
	for g: Node3D in get_tree().get_nodes_in_group("hazard"): people.append(g.global_position)
	var player := Game.player as Player
	if player and player.vehicle == null: people.append(player.global_position)
	for c in cars: _step(c, dt, people)

func _population() -> void:
	var f := city.focus
	var p := Vector2(f.x, f.z)
	for i in range(cars.size() - 1, -1, -1):
		var c := cars[i]
		var d := Vector2(c.node.position.x, c.node.position.z).distance_to(p)
		if d > 230.0 or (c.stopped > 40.0 and d > 70.0) or cars.size() > target + 2 and d > 90.0:
			c.node.queue_free()
			cars.remove_at(i)
	var tries := 0
	while cars.size() < target and tries < 6:
		tries += 1
		_spawn(p)
	_park(p)

func _spawn(p: Vector2) -> void:
	var l := city.layout
	var r: CityLayout.Road = l.roads[randi() % l.roads.size()]
	var mid := (l.nodes[r.a] + l.nodes[r.b]) * .5
	var d := mid.distance_to(p)
	if d > 200.0 or d < 60.0: return
	var c := Car.new()
	c.road = r
	c.fwd = randf() < .5
	c.lane = randi() % r.lanes
	c.model = MIX.pick_random()
	c.s = randf_range(4, 20)
	_make_path(c)
	var at := _at(c, c.s)
	for o in cars:
		if Vector2(o.node.position.x, o.node.position.z).distance_to(at) < 14.0: return
	var cam := get_viewport().get_camera_3d()
	if cam and d < 120.0 and cam.is_position_in_frustum(Vector3(at.x, 1, at.y)): return
	var col: Color = Businesses.PAINTS.values().pick_random()
	var made := Vehicle.make_visual(c.model, col)
	var spec := Vehicle.spec_of(c.model)
	c.half = spec.length * .5
	c.node = AnimatableBody3D.new()
	c.node.sync_to_physics = false
	c.node.collision_layer = 4
	c.node.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(spec.width, spec.height * .8, spec.length)
	cs.position.y = spec.height * .5
	c.node.add_child(cs)
	c.vis = made[0]
	c.mats = made[1]
	c.node.add_child(c.vis)
	for t: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var w := c.vis.find_child(t, true, false) as Node3D
		c.wheels.append([w, w.transform.basis])
	var drv := Human.new(Human.CAST.pick_random())
	drv.mode = Human.Mode.DRIVE
	c.node.add_child(drv)
	for k in 6: drv.animate(.2)
	drv.position = Vector3(spec.seat[0], spec.seat[1] - drv._hip + .02, spec.seat[2] + .04)
	for m: MeshInstance3D in drv.skel.find_children("*", "MeshInstance3D", true, false):
		m.visibility_range_end = 40.0
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.v = 7.0
	add_child(c.node)
	c.node.position = Vector3(at.x, .02, at.y)
	c.node.reset_physics_interpolation()
	cars.append(c)

func _make_path(c: Car) -> void:
	## Straight along the lane, then a curve through the junction into the next road.
	var l := city.layout
	c.turn = false
	c.next_road = null
	var n := c.road.b if c.fwd else c.road.a
	var opts := []
	for id: int in l.node_roads[n]:
		var r := l.roads[id]
		if r != c.road: opts.append(r)
	if opts.is_empty(): opts = [c.road]
	c.next_road = opts.pick_random()
	c.next_fwd = c.next_road.a == n
	var rad := _junction(n)
	var start := _junction(c.road.a if c.fwd else c.road.b)
	var a := l.lane_point(c.road, c.fwd, c.lane, start / c.road.length)
	var b := l.lane_point(c.road, c.fwd, c.lane, 1.0 - rad / c.road.length)
	c.path = PackedVector2Array([a, b])
	c.length = a.distance_to(b)

func _enter_turn(c: Car) -> void:
	var l := city.layout
	var n := c.next_road.a if c.next_fwd else c.next_road.b
	var b := c.path[-1]
	var din := (c.path[-1] - c.path[-2]).normalized()
	var lane := mini(c.lane, c.next_road.lanes - 1)
	var e := l.lane_point(c.next_road, c.next_fwd, lane, _junction(n) / c.next_road.length)
	var dout := (l.nodes[c.next_road.b if c.next_fwd else c.next_road.a] - l.nodes[n]).normalized()
	var k := b.distance_to(e) * .42
	var pts := PackedVector2Array()
	for i in 11: pts.append(b.bezier_interpolate(b + din * k, e - dout * k, e, i / 10.0))
	c.path = pts
	c.length = 0.0
	for i in 10: c.length += pts[i].distance_to(pts[i + 1])
	c.turn = true
	c.lane = lane

func _junction(n: int) -> float:
	var w := 0.0
	for id: int in city.layout.node_roads[n]: w = maxf(w, city.layout.roads[id].width)
	return w * .5 + 6.4

func _at(c: Car, s: float) -> Vector2:
	for i in c.path.size() - 1:
		var d := c.path[i].distance_to(c.path[i + 1])
		if s <= d or i == c.path.size() - 2: return c.path[i] + (c.path[i + 1] - c.path[i]).normalized() * s
		s -= d
	return c.path[-1]

func _step(c: Car, dt: float, people: Array) -> void:
	if c.stun > 0.0:
		c.stun -= dt
		c.v = 0.0
		return
	var limit := 24.0 if c.road.highway else (13.5 if c.road.lanes > 1 else 10.5)
	if c.turn: limit = 6.0
	limit *= 1.0 - .22 * World.wetness
	var left := c.length - c.s
	var gap := 90.0
	var pos := Vector2(c.node.position.x, c.node.position.z)
	var ahead := (_at(c, c.s + 2.0) - _at(c, c.s)).normalized()
	if not c.turn:
		# Slow for the bend, stop for red or for a junction someone else is using.
		limit = minf(limit, sqrt(36.0 + 2.0 * 2.6 * maxf(0, left)))
		var n := c.road.b if c.fwd else c.road.a
		var st := signals.state(n, c.road)
		if st == 0 or (st == 1 and left > 9.0): gap = minf(gap, left - c.half * .2)
		elif left < 10.0 and _busy(n, c): gap = minf(gap, left)
	# Obstacles: cars, the player's car, people.
	for o in cars:
		if o != c: gap = minf(gap, _gap(pos, ahead, o.node.position, c.half + o.half, 1.7))
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if v.global_position.distance_squared_to(c.node.position) < 2500.0:
			gap = minf(gap, _gap(pos, ahead, v.global_position, c.half + 2.3, 1.8))
	for q: Vector3 in people: gap = minf(gap, _gap(pos, ahead, q, c.half + .8, 1.75))
	var safe := sqrt(maxf(0.0, 2.0 * 4.5 * (gap - 1.8)))
	var want := minf(limit, safe)
	var before := c.v
	c.v = move_toward(c.v, want, dt * (2.4 if want > c.v else (9.0 if gap < 7.0 else 5.0)))
	c.brake = c.v < before - .01 or c.v < .2
	c.stopped = c.stopped + dt if c.v < .2 else 0.0
	if c.stopped > 9.0 and gap < 3.0 and c.honk <= 0.0:
		c.honk = randf_range(8, 16)
		Sfx.at("horn", c.node.global_position, -10.0, randf_range(.9, 1.15))
	c.honk -= dt
	c.s += c.v * dt
	if c.s >= c.length:
		c.s -= c.length
		if c.turn:
			c.road = c.next_road
			c.fwd = c.next_fwd
			if c.road.lanes > 1: c.lane = clampi(c.lane, 0, c.road.lanes - 1)
			_make_path(c)
		else: _enter_turn(c)
	var p := _at(c, c.s)
	var d := _at(c, minf(c.s + 1.5, c.length)) - _at(c, maxf(0, c.s - 1.5))
	var yaw := atan2(-d.x, -d.y)
	c.node.position = Vector3(p.x, .02, p.y)
	var turn := wrapf(yaw - c.node.rotation.y, -PI, PI)
	c.node.rotation.y = lerp_angle(c.node.rotation.y, yaw, 1.0 - exp(-dt * 10.0)) if c.v > .1 or absf(turn) > 1 else c.node.rotation.y
	c.spin += c.v * dt / .34
	for i in 4:
		var w: Array = c.wheels[i]
		(w[0] as Node3D).transform.basis = Basis(Vector3.UP, clampf(turn * 3.0, -.5, .5) if i < 2 else 0.0) * Basis(Vector3.RIGHT, -fposmod(c.spin, TAU)) * (w[1] as Basis)
	c.mats.taillight.emission_energy_multiplier = 3.5 if c.brake else (1.0 if World.night > .3 else 0.0)
	c.mats.headlight.emission_energy_multiplier = 5.0 if World.night > .3 or World.wetness > .5 else 0.0

func _busy(n: int, me: Car) -> bool:
	if signals.has_signal_at(n):
		for o in cars: if o != me and o.turn and o.v < 1.0 and _node_of(o) == n: return true
		return false
	for o in cars: if o != me and o.turn and _node_of(o) == n: return true
	return false

func _node_of(c: Car) -> int:
	return c.next_road.a if c.next_fwd else c.next_road.b

static func _gap(p: Vector2, dir: Vector2, o: Vector3, size: float, wide: float) -> float:
	var to := Vector2(o.x, o.z) - p
	var f := to.dot(dir)
	if f <= 0.0 or f > 60.0 or absf(to.cross(dir)) > wide: return 90.0
	return f - size

func _park(p: Vector2) -> void:
	## Kerbside spaces on quiet streets are decided by the road itself, not by chance.
	for i in range(parked.size() - 1, -1, -1):
		var v := parked[i]
		if not is_instance_valid(v): parked.remove_at(i); continue
		if v.driver == null and Vector2(v.global_position.x, v.global_position.z).distance_to(p) > 150.0 and v.owned_id in ["", "locked"]:
			_slots.erase(v.get_meta("slot"))
			v.queue_free()
			parked.remove_at(i)
	if parked.size() >= parked_max: return
	for r in city.layout.roads:
		if r.lanes > 1 or r.bridge: continue
		var a := city.layout.nodes[r.a]
		var b := city.layout.nodes[r.b]
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) > 110.0: continue
		for k in 4:
			var key := r.id * 10 + k
			var h := hash([CityLayout.SEED, "park", key])
			if _slots.has(key) or h % 3 == 0: continue
			var side := 1.0 if k % 2 else -1.0
			var d := (b - a).normalized()
			var q := a.lerp(b, .24 + .5 * (k / 3.0)) + Vector2(-d.y, d.x) * side * (r.width * .5 + .55)
			var dist := q.distance_to(p)
			if dist > 120.0 or dist < 25.0 and _slots.size() > 0 and city.focus != Vector3.ZERO and Game.player: continue
			_slots[key] = true
			var v := Vehicle.new().setup(MIX[(h >> 4) % 10], Businesses.PAINTS.values()[(h >> 8) % 8])
			v.position = Vector3(q.x, .30, q.y)
			v.rotation.y = atan2(-d.x * side, -d.y * side)
			v.owned_id = "locked" if (h >> 12) % 3 else ""
			v.set_meta("slot", key)
			add_child(v)
			parked.append(v)
			if parked.size() >= parked_max: return
