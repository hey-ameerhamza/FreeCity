class_name Signals
extends Node3D
## Traffic lights. State is a pure function of junction and time, so traffic,
## pedestrians, and every client agree without messages.

const CYCLE := 26.0
var layout: CityLayout
var junctions: Array[int] = []
var _set := {}
var _mats := {}          ## [group, axis, colour] -> material
static var clock := 0.0

func setup(l: CityLayout) -> void:
	layout = l
	for n in l.nodes.size():
		var rs: Array = l.node_roads[n]
		var big := false
		var hw := false
		for r: int in rs:
			if l.roads[r].lanes > 1: big = true
			if l.roads[r].highway: hw = true
		if rs.size() >= 3 and big and not hw:
			junctions.append(n)
			_set[n] = true
	var poles := []
	var heads := {}
	for n in junctions:
		for r: int in l.node_roads[n]:
			var road := l.roads[r]
			var o := l.nodes[road.b if road.a == n else road.a]
			var d := (o - l.nodes[n]).normalized()          # pointing away from the junction
			var right := Vector2(-d.y, d.x)
			# Far-right corner for drivers arriving along -d.
			var p := l.nodes[n] - d * (_radius(n) + .2) - right * (road.width * .5 + .7)
			var yaw := atan2(d.x, d.y)
			var x := Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, CityLayout.CURB, p.y))
			poles.append(x)
			var k := [n % 4, axis_of(road)]
			if not heads.has(k): heads[k] = []
			heads[k].append(x)
	_multi(_pole(), poles)
	for k: Array in heads:
		for c in 3:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(.02, .02, .02)
			m.emission_enabled = true
			m.emission = [Color(1, .04, .02), Color(1, .55, .03), Color(.05, 1, .35)][c]
			_mats[[k[0], k[1], c]] = m
			var s := SphereMesh.new()
			s.radius = .10
			s.height = .2
			s.radial_segments = 10
			s.rings = 5
			s.material = m
			var xs := []
			for x: Transform3D in heads[k]:
				xs.append(x * Transform3D(Basis.IDENTITY, Vector3(0, 3.62 - c * .27, .17)))
				xs.append(x * Transform3D(Basis.IDENTITY, Vector3(2.9, 5.62 - c * .27, .17)))
			_multi(s, xs)

func _radius(n: int) -> float:
	var w := 0.0
	for id: int in layout.node_roads[n]: w = maxf(w, layout.roads[id].width)
	return w * .5 + 1.0

func _multi(mesh: Mesh, xs: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xs.size()
	for i in xs.size(): mm.set_instance_transform(i, xs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _pole() -> ArrayMesh:
	var k := MeshKit.new()
	var c := Color(.14, .15, .15)
	var m := Surfaces.id("plaster_white")
	BuildingBuilder._cylinder(k, Vector3.ZERO, .075, 5.9, m, c, 7)
	k.box(Vector3(0, 5.75, -.04), Vector3(3.0, 5.83, .04), m, c)
	for p: Vector3 in [Vector3(0, 3.35, .05), Vector3(2.9, 5.35, .05)]:
		k.box(p + Vector3(-.17, -.42, -.05), p + Vector3(.17, .44, .1), m, Color(.05, .055, .05))
	k.box(Vector3(-.13, 2.3, .05), Vector3(.13, 2.75, .2), m, Color(.05, .055, .05))
	var a := ArrayMesh.new()
	k.add_to(a, Mats.surface)
	return a

func _process(dt: float) -> void:
	clock = fposmod(clock + dt, CYCLE * 4.0)
	for k: Array in _mats:
		var s := phase(k[0], k[1])
		(_mats[k] as StandardMaterial3D).emission_energy_multiplier = 3.2 if s == k[2] else 0.0

func has_signal_at(n: int) -> bool: return _set.has(n)

static func axis_of(r: CityLayout.Road) -> int:
	return 0 if r.name in CityLayout.H_NAMES else 1

## 0 red, 1 amber, 2 green
static func phase(group: int, axis: int) -> int:
	var t := fposmod(clock + group * 6.5 + (CYCLE * .5 if axis == 1 else 0.0), CYCLE)
	if t < 9.5: return 2
	if t < 11.5: return 1
	return 0

func state(n: int, r: CityLayout.Road) -> int:
	return phase(n % 4, axis_of(r)) if _set.has(n) else 2
