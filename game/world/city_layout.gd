class_name CityLayout
extends RefCounted
## Deterministic description of the whole city.
##
## Everything that needs to know where things are reads this one object: chunk
## geometry, traffic lanes, pedestrian paths, GPS, the maps, missions and the
## dedicated server. Same SEED, same city, on every machine.
##
## Axes: +X east, +Z south, metres. The river runs west-east, the sea is south.

const SEED := 20417
const XS: Array[float] = [-760, -625, -505, -395, -300, -205, -105, 0, 100, 205, 315, 430, 550, 660, 780]
const ZS: Array[float] = [-700, -575, -465, -360, -265, -165, -60, 45, 130, 245, 350, 460, 570, 680]
const RIVER_ROW := 7            ## cell row between ZS[7] and ZS[8]
const BRIDGE_COLS: Array[int] = [0, 2, 5, 7, 10, 14]
const SIDEWALK := 4.2
const LANE := 3.4
const CURB := 0.14
const WATER_Y := -4.5
const BEACH_START := 700.0

enum District { DOWNTOWN, OLD_TOWN, SUBURB, INDUSTRIAL, ARTS, BEACH, PARK, RIVER }
const DISTRICT_NAMES := {
	District.DOWNTOWN: "Meridian", District.OLD_TOWN: "Old Quarter",
	District.SUBURB: "Alder Heights", District.INDUSTRIAL: "Ironside Docks",
	District.ARTS: "Lantern Row", District.BEACH: "Saltmarsh Beach",
	District.PARK: "Fennel Park", District.RIVER: "River Ouse",
}
const V_NAMES := ["Westway", "Cinder St", "Alder Ave", "Hollis St", "Quarry St", "Kingsbridge Rd", "Marlow St", "Meridian Ave", "Tanner St", "Bishop St", "Foundry Rd", "Weld St", "Crane St", "Dock St", "Eastway"]
const H_NAMES := ["Northway", "Summit Rd", "Orchard Rd", "Garland St", "Exchange St", "Assembly St", "Chapel St", "North Embankment", "South Embankment", "Lantern Row", "Mercer St", "Palm Ave", "Tide St", "Ocean Drive"]

## Parks: cell rectangles merged into a single block [i0, j0, i1, j1] inclusive.
const PARKS := [[3, 2, 4, 3], [9, 9, 9, 9], [1, 5, 1, 5]]

class Road:
	var id: int
	var a: int
	var b: int
	var width: float
	var lanes: int          ## per direction
	var highway: bool
	var bridge: bool
	var name: String
	var length: float

class Block:
	var id: int
	var poly: PackedVector2Array   ## slab outline (curb line), clockwise on the map
	var district: int
	var center: Vector2
	var cells: Array

class Lot:
	var id: int
	var block: int
	var pos: Vector2        ## centre of the front wall
	var yaw: float          ## front faces local +Z
	var w: float
	var d: float
	var floors: int
	var floor_h: float
	var style: String
	var kind: String        ## tower midrise shop house warehouse
	var business := ""      ## key in Businesses.TYPES when enterable
	var title := ""
	var rng: int
	func to_world(x: float, z: float) -> Vector2:
		return pos + Vector2(x, z).rotated(-yaw)
	func height() -> float:
		return floors * floor_h + (0.9 if kind != "house" else 0.0)
	func door_world() -> Vector3:
		var p := to_world(0, 1.6)
		return Vector3(p.x, CityLayout.CURB, p.y)

var nodes: PackedVector2Array = []
var roads: Array[Road] = []
var node_roads: Array = []      ## node -> Array[int] road ids
var blocks: Array[Block] = []
var lots: Array[Lot] = []
var businesses: Array[Lot] = []
var astar := AStar2D.new()
var _park_cell := {}
var _road_by_nodes := {}

static var _shared: CityLayout
static func shared() -> CityLayout:
	if _shared == null:
		_shared = CityLayout.new()
		_shared._generate()
	return _shared

static func nid(i: int, j: int) -> int:
	return j * XS.size() + i

func _generate() -> void:
	for pi in PARKS.size():
		var p: Array = PARKS[pi]
		for i in range(p[0], p[2] + 1):
			for j in range(p[1], p[3] + 1):
				_park_cell[Vector2i(i, j)] = pi
	_make_nodes()
	_make_roads()
	_make_blocks()
	_make_lots()
	_assign_businesses()

func _make_nodes() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = SEED
	for j in ZS.size():
		for i in XS.size():
			var p := Vector2(XS[i], ZS[j])
			var edge := i == 0 or j == 0 or i == XS.size() - 1 or j == ZS.size() - 1
			# The whole grid bends gently, then each junction moves a little.
			p.x += sin(p.y * 0.0042) * 26.0
			p.y += sin(p.x * 0.0036 + 0.8) * 24.0 * (0.35 if j == ZS.size() - 1 else 1.0)
			if not edge and j != RIVER_ROW and j != RIVER_ROW + 1:
				p += Vector2(r.randf_range(-7, 7), r.randf_range(-7, 7))
			nodes.append(p)
			node_roads.append([])

func _make_roads() -> void:
	var nx := XS.size()
	var nz := ZS.size()
	for j in nz:
		for i in nx - 1:
			if _inside_park(Vector2i(i, j - 1), Vector2i(i, j)): continue
			_road(nid(i, j), nid(i + 1, j), j == 0 or j == nz - 1, j in [4, 7, 8, 9], false, H_NAMES[j])
	for i in nx:
		for j in nz - 1:
			if _inside_park(Vector2i(i - 1, j), Vector2i(i, j)): continue
			var river := j == RIVER_ROW
			if river and not i in BRIDGE_COLS: continue
			_road(nid(i, j), nid(i, j + 1), i == 0 or i == nx - 1, i in [2, 5, 7, 10], river, V_NAMES[i])
	for n in nodes.size():
		astar.add_point(n, nodes[n])
	for r in roads:
		astar.connect_points(r.a, r.b)

func _inside_park(c1: Vector2i, c2: Vector2i) -> bool:
	return _park_cell.has(c1) and _park_cell.has(c2) and _park_cell[c1] == _park_cell[c2]

func _road(a: int, b: int, highway: bool, avenue: bool, bridge: bool, title: String) -> void:
	var r := Road.new()
	r.id = roads.size()
	r.a = a
	r.b = b
	r.highway = highway
	r.bridge = bridge
	r.lanes = 2 if highway or avenue else 1
	r.width = 19.0 if highway else (15.6 if avenue else 10.4)
	r.name = title
	r.length = nodes[a].distance_to(nodes[b])
	roads.append(r)
	node_roads[a].append(r.id)
	node_roads[b].append(r.id)
	_road_by_nodes[Vector2i(mini(a, b), maxi(a, b))] = r.id

func road_between(a: int, b: int) -> Road:
	var k := Vector2i(mini(a, b), maxi(a, b))
	return roads[_road_by_nodes[k]] if _road_by_nodes.has(k) else null

func district_at_cell(i: int, j: int) -> int:
	if j == RIVER_ROW: return District.RIVER
	if _park_cell.has(Vector2i(i, j)): return District.PARK
	if j >= 11: return District.BEACH if i < 10 else District.INDUSTRIAL
	if i >= 10 and j >= 3: return District.INDUSTRIAL
	if j > RIVER_ROW: return District.ARTS if i >= 3 else District.SUBURB
	if i <= 2 or j <= 1: return District.SUBURB
	if i >= 5 and i <= 8 and j >= 2 and j <= 5: return District.DOWNTOWN
	return District.OLD_TOWN

func district_at(p: Vector2) -> int:
	var best := -1
	for b in blocks:
		if Geometry2D.is_point_in_polygon(p, b.poly): return b.district
	var bd := INF
	for b in blocks:
		var d := b.center.distance_squared_to(p)
		if d < bd:
			bd = d
			best = b.district
	if p.y > ZS[RIVER_ROW] and p.y < ZS[RIVER_ROW + 1]: return District.RIVER
	return best

func _make_blocks() -> void:
	var done := {}
	for j in ZS.size() - 1:
		if j == RIVER_ROW: continue
		for i in XS.size() - 1:
			var c := Vector2i(i, j)
			var ring: Array[int] = []
			var cells := [c]
			if _park_cell.has(c):
				var pi: int = _park_cell[c]
				if done.has(pi): continue
				done[pi] = true
				var p: Array = PARKS[pi]
				cells = []
				for x in range(p[0], p[2] + 1):
					for y in range(p[1], p[3] + 1): cells.append(Vector2i(x, y))
				for x in range(p[0], p[2] + 1): ring.append(nid(x, p[1]))
				for y in range(p[1], p[3] + 1): ring.append(nid(p[2] + 1, y))
				for x in range(p[2] + 1, p[0], -1): ring.append(nid(x, p[3] + 1))
				for y in range(p[3] + 1, p[1], -1): ring.append(nid(p[0], y))
			else:
				ring = [nid(i, j), nid(i + 1, j), nid(i + 1, j + 1), nid(i, j + 1)]
			var b := Block.new()
			b.id = blocks.size()
			b.cells = cells
			b.district = district_at_cell(i, j)
			b.poly = _inset_ring(ring)
			for v in b.poly: b.center += v
			b.center /= b.poly.size()
			blocks.append(b)

## Offsets each edge of the node ring by its own road half-width.
func _inset_ring(ring: Array[int]) -> PackedVector2Array:
	var n := ring.size()
	var out := PackedVector2Array()
	for k in n:
		var p0 := nodes[ring[(k + n - 1) % n]]
		var p1 := nodes[ring[k]]
		var p2 := nodes[ring[(k + 1) % n]]
		var r0 := road_between(ring[(k + n - 1) % n], ring[k])
		var r1 := road_between(ring[k], ring[(k + 1) % n])
		var d0 := (p1 - p0).normalized()
		var d1 := (p2 - p1).normalized()
		var n0 := Vector2(-d0.y, d0.x)     # inward for a clockwise-on-map ring
		var n1 := Vector2(-d1.y, d1.x)
		var a := p1 + n0 * r0.width * 0.5
		var b := p1 + n1 * r1.width * 0.5
		var hit: Variant = Geometry2D.line_intersects_line(a, d0, b, d1)
		out.append(hit if hit != null and absf(d0.cross(d1)) > 0.05 else (a + b) * 0.5)
	return out

static func inset(poly: PackedVector2Array, m: float) -> PackedVector2Array:
	var res := Geometry2D.offset_polygon(poly, -m, Geometry2D.JOIN_MITER)
	return res[0] if res.size() > 0 else poly

func _make_lots() -> void:
	var r := RandomNumberGenerator.new()
	for b in blocks:
		if b.district == District.PARK: continue
		r.seed = hash([SEED, "lots", b.id])
		var buildable := inset(b.poly, SIDEWALK - 0.6)
		var placed: Array[PackedVector2Array] = []
		var q := b.poly
		for e in 4:
			var p0 := q[e]
			var p1 := q[(e + 1) % 4]
			var dir := (p1 - p0).normalized()
			var inward := Vector2(-dir.y, dir.x)
			var depth := _lot_depth(b.district)
			var setback := SIDEWALK + (6.0 if b.district == District.SUBURB else 0.3)
			# Two opposite sides own the corners, the others fit between them.
			var trim := setback + 1.0 if e % 2 == 0 else setback + depth + 3.0
			var t := trim
			var end := p0.distance_to(p1) - trim
			var guard := 0
			while end - t > _min_w(b.district) and guard < 20:
				guard += 1
				var w := _pick_w(b.district, r)
				var remain := end - t
				if remain - w < _min_w(b.district): w = minf(remain, w * 1.45)
				var gap := r.randf_range(4.0, 7.0) if b.district == District.SUBURB else (r.randf_range(3.0, 7.0) if b.district == District.INDUSTRIAL else 0.0)
				var lot := Lot.new()
				lot.id = lots.size()
				lot.block = b.id
				lot.w = w - gap
				lot.d = depth
				lot.pos = p0 + dir * (t + w * 0.5) + inward * setback
				lot.yaw = atan2(-inward.x, -inward.y)
				lot.rng = hash([SEED, lot.id])
				_style(lot, b, r)
				t += w
				var rect := footprint(lot)
				if _fits(rect, buildable, placed):
					placed.append(rect)
					lots.append(lot)

static func footprint(l: Lot, grow := 0.0) -> PackedVector2Array:
	var h := l.w * 0.5 + grow
	return PackedVector2Array([l.to_world(-h, grow), l.to_world(h, grow), l.to_world(h, -l.d - grow), l.to_world(-h, -l.d - grow)])

func _fits(rect: PackedVector2Array, area: PackedVector2Array, placed: Array[PackedVector2Array]) -> bool:
	for v in rect:
		if not Geometry2D.is_point_in_polygon(v, area): return false
	for o in placed:
		for piece in Geometry2D.intersect_polygons(rect, o):
			var a := 0.0
			for k in piece.size(): a += piece[k].cross(piece[(k + 1) % piece.size()])
			if absf(a) > 0.4: return false
	return true

func _lot_depth(d: int) -> float:
	match d:
		District.DOWNTOWN: return 25.0
		District.SUBURB: return 11.0
		District.INDUSTRIAL: return 24.0
		_: return 16.0

func _min_w(d: int) -> float:
	match d:
		District.DOWNTOWN: return 20.0
		District.SUBURB: return 14.0
		District.INDUSTRIAL: return 22.0
		_: return 10.0

func _pick_w(d: int, r: RandomNumberGenerator) -> float:
	match d:
		District.DOWNTOWN: return r.randf_range(22, 36)
		District.SUBURB: return r.randf_range(17, 23)
		District.INDUSTRIAL: return r.randf_range(26, 42)
		_: return r.randf_range(11, 19)

func _style(l: Lot, b: Block, r: RandomNumberGenerator) -> void:
	l.floor_h = 3.4
	match b.district:
		District.DOWNTOWN:
			var core := clampf(1.0 - b.center.distance_to(Vector2(100, -270)) / 330.0, 0.0, 1.0)
			l.floors = int(r.randf_range(6, 13) + pow(core, 1.6) * r.randf_range(8, 34))
			l.kind = "tower"
			l.floor_h = 3.7
			l.style = ["glass", "glass_dark", "concrete", "stone", "panel"][r.randi() % 5]
		District.OLD_TOWN:
			l.floors = r.randi_range(3, 7)
			l.kind = "midrise"
			l.style = ["brick_red", "brick_brown", "stone", "plaster_white", "brick_red", "plaster_grey"][r.randi() % 6]
		District.ARTS:
			l.floors = r.randi_range(2, 5)
			l.kind = "midrise"
			l.style = ["brick_brown", "plaster_yellow", "brick_patch", "plaster_white", "brick_red"][r.randi() % 5]
		District.BEACH:
			l.floors = r.randi_range(2, 6)
			l.kind = "midrise"
			l.style = ["plaster_white", "plaster_yellow", "panel", "plaster_white"][r.randi() % 4]
		District.INDUSTRIAL:
			l.floors = r.randi_range(2, 3)
			l.floor_h = 4.2
			l.kind = "warehouse"
			l.style = ["metal", "brick_factory", "metal", "concrete"][r.randi() % 4]
		_:
			l.floors = r.randi_range(1, 2)
			l.floor_h = 3.0
			l.kind = "house"
			l.style = ["plaster_white", "brick_red", "plaster_yellow", "brick_brown", "plaster_grey"][r.randi() % 5]

func _assign_businesses() -> void:
	# [type, title, preferred district, target point]
	var want := [
		["supermarket", "Greengate Market", District.OLD_TOWN, Vector2(-170, -110)],
		["supermarket", "Harbour Fresh", District.ARTS, Vector2(120, 300)],
		["restaurant", "Osteria Vela", District.OLD_TOWN, Vector2(-60, -10)],
		["restaurant", "The Copper Pan", District.ARTS, Vector2(0, 240)],
		["restaurant", "Saltline Grill", District.BEACH, Vector2(60, 640)],
		["cafe", "Second Cup", District.DOWNTOWN, Vector2(30, -210)],
		["cafe", "Paper Crane Coffee", District.OLD_TOWN, Vector2(-250, -200)],
		["cafe", "Low Tide Espresso", District.BEACH, Vector2(-150, 640)],
		["clothing", "Northfold", District.DOWNTOWN, Vector2(150, -170)],
		["clothing", "Thread & Alley", District.ARTS, Vector2(-80, 280)],
		["office", "Meridian Exchange", District.DOWNTOWN, Vector2(100, -300)],
		["apartment", "Kingsbridge Flats", District.OLD_TOWN, Vector2(-190, -60)],
		["garage", "Ironside Auto", District.INDUSTRIAL, Vector2(440, -60)],
		["garage", "Weld Street Motors", District.INDUSTRIAL, Vector2(440, 350)],
		["dealership", "Calder Motor Co.", District.INDUSTRIAL, Vector2(330, -160)],
	]
	for w in want:
		var best: Lot = null
		var bd := INF
		for l in lots:
			if l.business != "" or blocks[l.block].district != w[2]: continue
			if l.w < (15.0 if w[0] in ["supermarket", "dealership", "garage"] else 11.0): continue
			var d := l.pos.distance_to(w[3])
			if d < bd:
				bd = d
				best = l
		if best:
			best.business = w[0]
			best.title = w[1]
			businesses.append(best)

# --- Queries ---------------------------------------------------------------

func nearest_node(p: Vector2) -> int:
	return astar.get_closest_point(p)

## Point on the road network closest to p: {road, t, point, dist}
func snap_to_road(p: Vector2) -> Dictionary:
	var best := {"dist": INF}
	for r in roads:
		var q := Geometry2D.get_closest_point_to_segment(p, nodes[r.a], nodes[r.b])
		var d := q.distance_to(p)
		if d < best.dist:
			best = {"road": r, "point": q, "dist": d, "t": nodes[r.a].distance_to(q) / r.length}
	return best

## Driving route as a polyline that follows streets from door to door.
func route(from: Vector2, to: Vector2) -> PackedVector2Array:
	var s := snap_to_road(from)
	var e := snap_to_road(to)
	if s.road == e.road: return PackedVector2Array([s.point, e.point])
	var best := PackedVector2Array()
	var bl := INF
	for sn: int in [s.road.a, s.road.b]:
		for en: int in [e.road.a, e.road.b]:
			var ids := astar.get_id_path(sn, en)
			if ids.is_empty(): continue
			var pts := PackedVector2Array([s.point])
			for id in ids: pts.append(nodes[id])
			pts.append(e.point)
			var length := 0.0
			for k in pts.size() - 1: length += pts[k].distance_to(pts[k + 1])
			if length < bl:
				bl = length
				best = pts
	return best

## World position on a driving lane. forward = travelling a -> b. Right-hand traffic.
func lane_point(r: Road, forward: bool, lane: int, t: float) -> Vector2:
	var a := nodes[r.a] if forward else nodes[r.b]
	var b := nodes[r.b] if forward else nodes[r.a]
	var dir := (b - a).normalized()
	var right := Vector2(-dir.y, dir.x)
	return a.lerp(b, t) + right * (LANE * (lane + 0.5) + (0.9 if r.highway else 0.15))

func find_business(type: String) -> Lot:
	for b in businesses:
		if b.business == type: return b
	return null
