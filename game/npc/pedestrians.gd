class_name Pedestrians
extends Node3D
## Keeps the pavements around the player populated according to district and hour.

var city: City
var signals: Signals
var target := 16
var all: Array[Pedestrian] = []
var _rings := {}
var _t := 0.0
var _frame := 0

func ring(b: int) -> PackedVector2Array:
	if not _rings.has(b): _rings[b] = CityLayout.inset(city.layout.blocks[b].poly, 1.1)
	return _rings[b]

## Crowd size through the day: commuters at 8 and 17, lunch, quiet nights.
static func busy(hour: float, district: int) -> float:
	var h := .10 + .75 * exp(-pow((hour - 8.5) / 1.5, 2)) + .7 * exp(-pow((hour - 12.8) / 1.8, 2)) + .9 * exp(-pow((hour - 17.8) / 2.2, 2))
	if district in [CityLayout.District.ARTS, CityLayout.District.BEACH, CityLayout.District.OLD_TOWN]: h += .6 * exp(-pow((hour - 21.0) / 2.2, 2))
	if district == CityLayout.District.INDUSTRIAL: h *= .45
	if district == CityLayout.District.SUBURB: h *= .6
	return clampf(h, .1, 1.0)

func _process(dt: float) -> void:
	if city == null or city.layout == null: return
	_frame += 1
	_t -= dt
	if _t <= 0.0:
		_t = .5
		_population()
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	for i in all.size():
		var a := all[i]
		var d := a.position.distance_to(cam.global_position)
		var every := 1 if d < 26 else (2 if d < 55 else 5)
		a._acc += dt
		if (_frame + i) % every: continue
		a.human.ik = d < 24.0
		a.tick(a._acc)
		if d < 90.0 and (a.human.act != "" or cam.is_position_in_frustum(a.position + Vector3.UP)): a.human.animate(a._acc)
		a._acc = 0.0
	_danger()

func _population() -> void:
	var p := Vector2(city.focus.x, city.focus.z)
	var here := city.layout.district_at(p)
	var want := int(target * busy(World.hour, here) * (1.0 - .45 * World.wetness))
	for i in range(all.size() - 1, -1, -1):
		var d := Vector2(all[i].position.x, all[i].position.z).distance_to(p)
		if (d > 125.0 or all.size() > want + 3 and d > 60.0) and not all[i].talking:
			all[i]._end_chat()
			all[i].queue_free()
			all.remove_at(i)
		elif all[i].act == Pedestrian.Do.DEAD and all[i].timer < 0.0:
			var c := get_viewport().get_camera_3d()
			if all[i].timer < -40.0 or c == null or not c.is_position_in_frustum(all[i].position):
				all[i].queue_free()
				all.remove_at(i)
	var tries := 0
	while all.size() < want and tries < 4:
		tries += 1
		var near := []
		for b in city.layout.blocks: if b.center.distance_to(p) < 150.0: near.append(b.id)
		if near.is_empty(): return
		var id: int = near.pick_random()
		var a := Pedestrian.new()
		add_child(a)
		a.setup(self, id, randi() % ring(id).size(), randf())
		var d := Vector2(a.position.x, a.position.z).distance_to(p)
		var cam := get_viewport().get_camera_3d()
		if d > 110.0 or d < 14.0 or (cam and d < 60.0 and cam.is_position_in_frustum(a.position + Vector3.UP) and all.size() > 3):
			a.free()
			continue
		all.append(a)

func _danger() -> void:
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var s := v.linear_velocity.length()
		if s < 3.0: continue
		var dir := v.linear_velocity / s
		for a in all:
			var to := a.position - v.global_position
			var d := to.length()
			if d > 16.0: continue
			var side := absf(to.cross(dir).y)
			var ahead := to.dot(dir)
			if d < 2.6 and side < 1.25 and absf(ahead) < 2.9: a.knock(v.linear_velocity)
			elif ahead > 0.0 and ahead < s * 1.1 and side < 2.6 and a.act not in [Pedestrian.Do.FLEE, Pedestrian.Do.FIGHT] and _off_road(v): a.alarm(v.global_position, s * .1)

func _off_road(v: Vehicle) -> bool:
	var s := city.layout.snap_to_road(Vector2(v.global_position.x, v.global_position.z))
	return s.dist > s.road.width * .5 - .6

func panic(at: Vector3, r: float) -> void:
	for a in all: if a.position.distance_to(at) < r: a.alarm(at, 2.0)

## First person along a line of fire, nearer than `far`: {who, d, head}
func ray(from: Vector3, dir: Vector3, far: float) -> Dictionary:
	var out := {"who": null, "d": far, "head": false}
	var flat := Vector2(dir.x, dir.z)
	var ff := maxf(flat.length_squared(), .0001)
	for a in all:
		if a.is_down(): continue
		var o := a.global_position - from
		var t := Vector2(o.x, o.z).dot(flat) / ff
		if t < 0.0 or t > float(out.d) + .3: continue
		var p := dir * t - o                       # where the line passes them, from their feet
		var side := Vector2(p.x, p.z).length()
		var top: float = a.human._hip + a.human._torso
		var head := p.y > top - .27 and p.y < top and side < .13
		if not head and (p.y < .05 or p.y > top - .22 or side > (.25 if p.y > .85 else .20)): continue
		out.who = a
		out.d = maxf(0.0, t - .12)
		out.head = head
	return out

func someone_near(me: Pedestrian, r: float) -> Pedestrian:
	for a in all: if a != me and a.act == Pedestrian.Do.WALK and not a.talking and a.position.distance_to(me.position) < r: return a
	return null

## How others nearby bend someone's path: keep apart, and pass oncoming people on the right.
func push(me: Pedestrian) -> Vector2:
	var out := Vector2.ZERO
	var at := Vector2(me.position.x, me.position.z)
	var fwd := me.vel.normalized()
	for a in all:
		if a != me and a != me.partner and not a.is_down(): out += _apart(at, fwd, Vector2(a.position.x, a.position.z), a.vel)
	var p := Game.player as Player
	if p and p.vehicle == null: out += _apart(at, fwd, Vector2(p.global_position.x, p.global_position.z), Vector2(p.velocity.x, p.velocity.z))
	return out

static func _apart(at: Vector2, fwd: Vector2, o: Vector2, ov: Vector2) -> Vector2:
	var d := at - o
	var n := d.length()
	if n > 3.0: return Vector2.ZERO
	var out := d / maxf(n, .05) * maxf(0.0, .95 - n) * 2.6
	if fwd != Vector2.ZERO and -d.dot(fwd) > .3 and ov.dot(fwd) < .4:   # ahead, and not walking our way
		var right := Vector2(-fwd.y, fwd.x)
		var lat := d.dot(right)
		if absf(lat) < .75: out += right * (1.0 if lat > -.2 else -1.0) * (1.0 - n / 3.0) * 1.1
	return out

func on_pavement(p: Vector3, a: int, b: int) -> bool:
	var q := Vector2(p.x, p.z)
	return Geometry2D.is_point_in_polygon(q, city.layout.blocks[a].poly) or a != b and Geometry2D.is_point_in_polygon(q, city.layout.blocks[b].poly)

func blocked(p: Vector3) -> bool:
	for l in city._lots_of(_block_at(p)):
		if Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), CityLayout.footprint(l, .4)): return true
	return false

func _block_at(p: Vector3) -> int:
	for b in city.layout.blocks: if Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), b.poly): return b.id
	return 0

func across(b: int, corner: Vector2) -> Dictionary:
	var best := {}
	var bd := 26.0
	for o in city.layout.blocks:
		if o.id == b or o.center.distance_to(corner) > 260.0: continue
		var r := ring(o.id)
		for e in r.size():
			var d := r[e].distance_to(corner)
			# Only cross one street at a time, never the diagonal.
			if d < bd and d > 6.0:
				bd = d
				best = {"block": o.id, "edge": e, "t": 0.02}
	return best

func may_cross(c: Vector2) -> bool:
	for k: Traffic.Car in (get_parent().get_node("Traffic") as Traffic).cars:
		if Vector2(k.node.position.x, k.node.position.z).distance_to(c) < 13.0 and k.v > 1.5: return false
	return true

## Someone turned out of their car: hurries to the pavement and carries on.
func evict(who: String, at: Vector3, from: Vector3) -> void:
	var a := Pedestrian.new()
	add_child(a)
	a.setup(self, _block_at_or_near(at), 0, 0.0)
	a.human.set_character(who)
	a.position = Vector3(at.x, CityLayout.CURB, at.z)
	a._rejoin()
	a.alarm(from, 1.0)
	a.human.mode = Human.Mode.MOVE
	all.append(a)

func _block_at_or_near(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for b in city.layout.blocks:
		var d := b.center.distance_to(Vector2(p.x, p.z))
		if d < bd:
			bd = d
			best = b.id
	return best
