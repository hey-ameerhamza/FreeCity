class_name City
extends Node3D
## Owns the rendered city. Skyline boxes for every block are always present;
## blocks near the focus point are swapped for full detail built on worker threads.

signal block_ready(id: int)

const TREES := {"plane": 0, "maple": 1, "palm": 2, "pine": 3, "shrub": 4}
var layout: CityLayout
var focus := Vector3.ZERO
var near_radius := 190.0
var tree_radius := 170.0
var blocks := {}              ## id -> ChunkRec
var lamp_points: PackedVector3Array = []   ## lamps of loaded blocks, for the light pool
var _tree_mesh: Array[Mesh] = []
var _prop := {}
var _tick := 0.0
var _jobs := 0                ## blocks being built, all by one worker (see setup)
var _skyline := false
var _task := -1
var _quit := false

class ChunkRec:
	var far: MeshInstance3D
	var near: Node3D
	var state := 0            ## 0 far, 1 building, 2 near
	var lamps: PackedVector3Array = []
	var interiors: Array = []
	var lots: Array[CityLayout.Lot] = []

func setup(on_progress: Callable = Callable()) -> void:
	layout = CityLayout.shared()
	Mats.setup()
	_load_props()
	for b in layout.blocks: _rec(b.id)
	for l in layout.lots: _rec(l.block).lots.append(l)
	_build_ground()
	if on_progress.is_valid(): on_progress.call(0.15)
	await get_tree().process_frame
	# Skyline LOD for the whole city, built in the background by one worker.
	# Never let two threads run the same script code for the first time together:
	# Godot 4.7 caches each untyped operation by writing its types before its function
	# (OPCODE_OPERATOR in gdscript_vm.cpp), and a thread that reads in between crashes.
	var out := []
	out.resize(layout.blocks.size())
	_task = WorkerThreadPool.add_task(func() -> void:
		for i in out.size():
			if _quit: return
			var f := MeshKit.new(true)
			var s := MeshKit.new()
			_slab(s, layout.blocks[i], false)
			for l in _lots_of(i): BuildingBuilder.far(f, s, l)
			out[i] = [f, s])
	while not WorkerThreadPool.is_task_completed(_task):
		await get_tree().process_frame
	_join()
	for i in out.size():
		var m := ArrayMesh.new()
		(out[i][0] as MeshKit).add_to(m, Mats.facade)
		(out[i][1] as MeshKit).add_to(m, Mats.surface)
		var mi := MeshInstance3D.new()
		mi.mesh = m
		add_child(mi)
		_rec(i).far = mi
	_skyline = true
	if on_progress.is_valid(): on_progress.call(0.55)

func _rec(i: int) -> ChunkRec:
	if not blocks.has(i): blocks[i] = ChunkRec.new()
	return blocks[i]

func _lots_of(i: int) -> Array[CityLayout.Lot]:
	return (blocks[i] as ChunkRec).lots

## Blocks until everything around p is at full detail (loading screens, teleports).
func preload_around(p: Vector3, on_progress: Callable = Callable()) -> void:
	focus = p
	var ids := _wanted()
	while true:
		_stream()
		var done := 0
		for id in ids: if blocks[id].state == 2: done += 1
		if on_progress.is_valid(): on_progress.call(float(done) / maxi(1, ids.size()))
		if done >= ids.size(): break
		await get_tree().process_frame

func _wanted() -> Array:
	var p := Vector2(focus.x, focus.z)
	var out := []
	for b in layout.blocks:
		var d := _dist(b, p)
		if d < near_radius: out.append([d, b.id])
	out.sort()
	return out.map(func(e: Array) -> int: return e[1])

func _dist(b: CityLayout.Block, p: Vector2) -> float:
	if Geometry2D.is_point_in_polygon(p, b.poly): return 0.0
	var d := INF
	for k in b.poly.size():
		d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, b.poly[k], b.poly[(k + 1) % b.poly.size()])))
	return d

func _process(dt: float) -> void:
	_tick += dt
	if _skyline and _tick > 0.2:
		_tick = 0.0
		_stream()

func _stream() -> void:
	var p := Vector2(focus.x, focus.z)
	if _jobs == 0:
		_join()
		var next: Array[int] = []
		for id: int in _wanted():
			if blocks[id].state != 0: continue
			blocks[id].state = 1
			next.append(id)
			if next.size() == 3: break
		_jobs = next.size()
		if _jobs > 0: _task = WorkerThreadPool.add_task(func() -> void:
			for id in next: if not _quit: _build_near(id))
	var changed := false
	for id in blocks:
		var r: ChunkRec = blocks[id]
		if r.state == 2 and _dist(layout.blocks[id], p) > near_radius + 45.0:
			r.near.queue_free()
			r.near = null
			r.far.visible = true
			r.state = 0
			r.lamps.clear()
			changed = true
	if changed: _collect_lamps()

func _join() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1

## A worker still running our script while the engine shuts down would crash it.
func _exit_tree() -> void:
	_quit = true
	_join()

func _build_near(id: int) -> void:
	var b := layout.blocks[id]
	var f := MeshKit.new(true)
	var s := MeshKit.new()
	_slab(s, b, true)
	var place := {}   # kind -> Array[Transform3D]
	var lamps := PackedVector3Array()
	_furnish(b, s, place, lamps)
	for l in _lots_of(id): BuildingBuilder.near(f, s, l)
	var m := ArrayMesh.new()
	f.add_to(m, Mats.facade)
	s.add_to(m, Mats.surface)
	_attach_near.call_deferred(id, m, place, lamps)

func _attach_near(id: int, m: ArrayMesh, place: Dictionary, lamps: PackedVector3Array) -> void:
	_jobs -= 1
	var r: ChunkRec = blocks[id]
	var b := layout.blocks[id]
	var root := Node3D.new()
	root.name = "Block%d" % id
	var mi := MeshInstance3D.new()
	mi.mesh = m
	root.add_child(mi)
	for k: String in place:
		var xs: Array = place[k]
		var meshes: Array = _prop[k]
		for part: Array in meshes:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = part[0]
			mm.instance_count = xs.size()
			for i in xs.size(): mm.set_instance_transform(i, xs[i] * (part[1] as Transform3D))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if not k.begins_with("tree_"):
				mmi.visibility_range_end = 95.0
				mmi.visibility_range_end_margin = 10.0
				if k != "lamp": mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else: mmi.visibility_range_end = 220.0
			root.add_child(mmi)
	root.add_child(_collision(b, r.lots, place))
	var occ := OccluderInstance3D.new()
	occ.occluder = _occluder(r.lots)
	root.add_child(occ)
	for l in r.lots:
		if l.business != "":
			var it := Interior.new()
			it.setup(l)
			root.add_child(it)
	add_child(root)
	r.near = root
	r.far.visible = false
	r.lamps = lamps
	r.state = 2
	_collect_lamps()
	block_ready.emit(id)

func _collect_lamps() -> void:
	lamp_points.clear()
	for id in blocks: lamp_points.append_array(blocks[id].lamps)

func _occluder(lots: Array[CityLayout.Lot]) -> ArrayOccluder3D:
	var vs := PackedVector3Array()
	var ix := PackedInt32Array()
	for l in lots:
		for e: Array in BuildingBuilder.boxes_world(l):
			var x: Transform3D = e[0]
			var h: Vector3 = e[1] * 0.5 - Vector3(.15, 0, .15)
			if l.business != "" :
				# Leave the walk-in ground floor open.
				x.origin.y += l.floor_h * .5
				h.y -= l.floor_h * .5
			var o := vs.size()
			for k in 8: vs.append(x * Vector3(h.x if k & 1 else -h.x, h.y if k & 2 else -h.y, h.z if k & 4 else -h.z))
			for t: int in [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]: ix.append(o + t)
	var a := ArrayOccluder3D.new()
	if vs.size() > 0: a.set_arrays(vs, ix)
	return a

func _collision(b: CityLayout.Block, lots: Array[CityLayout.Lot], place: Dictionary) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var pts := PackedVector3Array()
	for p in b.poly:
		pts.append(Vector3(p.x, CityLayout.CURB, p.y))
		pts.append(Vector3(p.x, -1.0, p.y))
	_shape(body, _convex(pts), Transform3D.IDENTITY)
	for l in lots:
		if l.business != "":
			_open_shell(body, l)
			continue
		for e: Array in BuildingBuilder.boxes_world(l):
			var s := BoxShape3D.new()
			s.size = e[1]
			_shape(body, s, e[0])
	for k: String in place:
		if not k in ["lamp", "tree_plane", "tree_maple", "tree_palm", "tree_pine", "bin", "hydrant", "bench"]: continue
		for x: Transform3D in place[k]:
			var c := CylinderShape3D.new()
			c.radius = 0.14 if k == "lamp" else 0.26
			c.height = 3.0 if k == "lamp" or k.begins_with("tree") else 0.9
			_shape(body, c, Transform3D(Basis.IDENTITY, x.origin + Vector3(0, c.height * .5, 0)))
	return body

func _convex(p: PackedVector3Array) -> ConvexPolygonShape3D:
	var c := ConvexPolygonShape3D.new()
	c.points = p
	return c

func _shape(body: StaticBody3D, s: Shape3D, x: Transform3D) -> void:
	var c := CollisionShape3D.new()
	c.shape = s
	c.transform = x
	body.add_child(c)

func _open_shell(body: StaticBody3D, l: CityLayout.Lot) -> void:
	var x := BuildingBuilder.xform(l)
	var w := l.w * .5
	var fh := l.floor_h
	var dw := Businesses.door_half(l.business)
	var top := l.floors * fh
	for e: Array in [
		[Vector3(-w, 0, -l.d), Vector3(-w + .3, fh, 0)], [Vector3(w - .3, 0, -l.d), Vector3(w, fh, 0)],
		[Vector3(-w, 0, -l.d), Vector3(w, fh, -l.d + .3)], [Vector3(-w, fh - .25, -l.d), Vector3(w, top, 0)],
		[Vector3(-w, 0, -.25), Vector3(-dw, fh, 0)], [Vector3(dw, 0, -.25), Vector3(w, fh, 0)]]:
		var s := BoxShape3D.new()
		s.size = e[1] - e[0]
		_shape(body, s, x * Transform3D(Basis.IDENTITY, (e[0] + e[1]) * .5))

# --- Blocks, pavements, street furniture ------------------------------------

func _slab(s: MeshKit, b: CityLayout.Block, detail: bool) -> void:
	s.xf = Transform3D.IDENTITY
	var y := CityLayout.CURB
	var D := CityLayout.District
	var walk := "sidewalk"
	if b.district in [D.OLD_TOWN, D.ARTS]: walk = "herringbone"
	elif b.district in [D.DOWNTOWN, D.BEACH]: walk = "plaza"
	var park := b.district == D.PARK
	s.floor_poly(b.poly, y, Surfaces.id(walk), Color(.74, .74, .75))
	s.skirt(b.poly, -.05, y, Surfaces.id("concrete"), Color(.78, .78, .77))
	var inner := CityLayout.inset(b.poly, CityLayout.SIDEWALK)
	var yard: Array = ["gravel", Color(.8, .8, .8)]
	match b.district:
		D.SUBURB, D.PARK: yard = ["grass", Color(.35, .50, .32)]
		D.DOWNTOWN: yard = ["plaza", Color(.85, .85, .88)]
		D.INDUSTRIAL: yard = ["asphalt", Color(.9, .9, .9)]
		D.BEACH: yard = ["grass", Color(.46, .54, .38)]
	s.floor_poly(inner, y + (.03 if park else .012), Surfaces.id(yard[0]), yard[1])
	if detail:
		# Granite kerb stones.
		var kerb := CityLayout.inset(b.poly, .28)
		for k in b.poly.size():
			var a := b.poly[k]
			var c := b.poly[(k + 1) % b.poly.size()]
			if kerb.size() != b.poly.size(): break
			var ka := _nearest(kerb, a)
			var kc := _nearest(kerb, c)
			s.quad(Vector3(c.x, y + .012, c.y), Vector3(a.x, y + .012, a.y), Vector3(ka.x, y + .012, ka.y), Vector3(kc.x, y + .012, kc.y),
				Vector2.ZERO, Vector2(a.distance_to(c), .28), Vector2(Surfaces.id("concrete"), 0), Color(.86, .86, .85))
	if park: _park_paths(s, b, inner)

func _nearest(poly: PackedVector2Array, p: Vector2) -> Vector2:
	var best := poly[0]
	for q in poly: if q.distance_squared_to(p) < best.distance_squared_to(p): best = q
	return best

func _park_paths(s: MeshKit, b: CityLayout.Block, inner: PackedVector2Array) -> void:
	var y := CityLayout.CURB + .045
	for k in inner.size():
		if b.cells.size() > 1 and k % 2 == 1: continue
		_strip(s, inner[k], b.center, 3.0, y, "gravel", Color(1.0, .93, .82))
	var ring := PackedVector2Array()
	for k in 24: ring.append(b.center + Vector2.from_angle(TAU * k / 24) * 14.0)
	s.floor_poly(ring, y + .01, Surfaces.id("herringbone"), Color.WHITE)
	# Fountain basin.
	for k in 24:
		var a := Vector2.from_angle(TAU * k / 24)
		var c := Vector2.from_angle(TAU * (k + 1) / 24)
		var o := Vector3(b.center.x, y, b.center.y)
		var st := Vector2(Surfaces.id("marble"), .4)
		var pa := Vector3(a.x, 0, a.y)
		var pc := Vector3(c.x, 0, c.y)
		s.quad(o + pc * 4.2, o + pa * 4.2, o + pa * 4.2 + Vector3(0, .55, 0), o + pc * 4.2 + Vector3(0, .55, 0), Vector2.ZERO, Vector2(1.1, .55), st, Color(.8, .8, .78))
		s.quad(o + pc * 4.2 + Vector3(0, .55, 0), o + pa * 4.2 + Vector3(0, .55, 0), o + pa * 3.8 + Vector3(0, .55, 0), o + pc * 3.8 + Vector3(0, .55, 0), Vector2.ZERO, Vector2(1.1, .4), st, Color(.9, .9, .88))
		s.quad(o + pa * 3.8, o + pc * 3.8, o + pc * 3.8 + Vector3(0, .55, 0), o + pa * 3.8 + Vector3(0, .55, 0), Vector2.ZERO, Vector2(1.1, .55), st, Color(.6, .65, .65))
	var basin := PackedVector2Array()
	for k in 24: basin.append(b.center + Vector2.from_angle(TAU * k / 24) * 3.8)
	s.floor_poly(basin, y + .4, Surfaces.id("tiles"), Color(.10, .20, .22), 1.0)
	s.box(Vector3(b.center.x - .35, y, b.center.y - .35), Vector3(b.center.x + .35, y + 1.9, b.center.y + .35), Surfaces.id("marble"), Color(.85, .85, .83), 31, .4)
	s.box(Vector3(b.center.x - .9, y + 1.9, b.center.y - .9), Vector3(b.center.x + .9, y + 2.05, b.center.y + .9), Surfaces.id("marble"), Color(.85, .85, .83), 63, .4)

func _strip(s: MeshKit, a: Vector2, b: Vector2, w: float, y: float, surf: String, c: Color) -> void:
	var d := (b - a).normalized()
	var r := Vector2(-d.y, d.x) * w * .5
	s.floor_poly(PackedVector2Array([a - r, b - r, b + r, a + r]), y, Surfaces.id(surf), c)

func _put(place: Dictionary, k: String, p: Vector2, y: float, yaw: float, sc := 1.0) -> void:
	if not place.has(k): place[k] = []
	place[k].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(p.x, y, p.y)))

func _furnish(b: CityLayout.Block, _s: MeshKit, place: Dictionary, lamps: PackedVector3Array) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = hash([CityLayout.SEED, "street", b.id])
	var D := CityLayout.District
	var y := CityLayout.CURB
	var doors: Array[Vector2] = []
	for l in _lots_of(b.id):
		if l.business != "": doors.append(l.to_world(0, 3.0))
	var tree: Array = {D.DOWNTOWN: ["tree_plane", 17.0], D.OLD_TOWN: ["tree_maple", 13.0], D.ARTS: ["tree_maple", 15.0],
		D.SUBURB: ["tree_plane", 19.0], D.BEACH: ["tree_palm", 14.0], D.INDUSTRIAL: ["", 40.0], D.PARK: ["tree_plane", 12.0]}[b.district]
	for k in b.poly.size():
		var a := b.poly[k]
		var c := b.poly[(k + 1) % b.poly.size()]
		var d := (c - a).normalized()
		var inw := Vector2(-d.y, d.x)
		var L := a.distance_to(c)
		var yaw := atan2(-inw.x, -inw.y)
		var n := maxi(1, int(L / 27.0))
		for i in n:
			var p := a + d * (L * (i + .5) / n) + inw * .75
			_put(place, "lamp", p, y, yaw)
			lamps.append(Vector3(p.x, y + 6.2, p.y) + Vector3(-inw.x, 0, -inw.y) * 1.5)
		if tree[0] != "":
			n = int((L - 14.0) / tree[1])
			for i in n:
				var p: Vector2 = a + d * (8.0 + tree[1] * (i + .15 + r.randf() * .2)) + inw * 1.25
				if _clear(p, doors, 4.5) and r.randf() > .12: _put(place, tree[0], p, y, r.randf() * TAU, r.randf_range(.8, 1.12))
		if not b.district in [D.SUBURB, D.INDUSTRIAL]:
			for i in int(L / 38.0):
				var p := a + d * (14.0 + 38.0 * i + r.randf() * 8.0) + inw * 1.0
				if not _clear(p, doors, 4.0): continue
				_put(place, "bench", p + inw * .5, y, yaw + PI)
				_put(place, "bin", p + d * 1.8, y, yaw)
				if r.randf() < .5: _put(place, "planter", p - d * 2.4 + inw * .1, y, yaw)
		if r.randf() < .6: _put(place, "hydrant", a + d * (L * .5 + 4.0) + inw * .5, y, yaw)
		if r.randf() < .5: _put(place, "cabinet", a + d * (L * .3) + inw * (CityLayout.SIDEWALK - .5), y, yaw + PI)
	var inner := CityLayout.inset(b.poly, CityLayout.SIDEWALK + 2.0)
	if b.district == D.PARK:
		var box := Rect2(b.center, Vector2.ZERO)
		for p in inner: box = box.expand(p)
		for i in int(box.get_area() / 95.0):
			var p := Vector2(r.randf_range(box.position.x, box.end.x), r.randf_range(box.position.y, box.end.y))
			if not Geometry2D.is_point_in_polygon(p, inner) or p.distance_to(b.center) < 19.0: continue
			var on_path := false
			for q in CityLayout.inset(b.poly, CityLayout.SIDEWALK):
				if p.distance_to(Geometry2D.get_closest_point_to_segment(p, q, b.center)) < 4.0: on_path = true
			if on_path: continue
			_put(place, ["tree_plane", "tree_maple", "tree_pine", "tree_shrub", "tree_shrub"][r.randi() % 5], p, y, r.randf() * TAU, r.randf_range(.8, 1.35))
		for k in 8:
			var a := TAU * k / 8
			_put(place, "bench", b.center + Vector2.from_angle(a) * 11.5, y + .05, -a + PI * 1.5)
			if k % 2 == 0:
				var p := b.center + Vector2.from_angle(a + .4) * 12.8
				_put(place, "lamp", p, y, -a - .4 - PI * .5)
				lamps.append(Vector3(p.x, y + 6.0, p.y))
	else:
		if b.district in [D.DOWNTOWN, D.OLD_TOWN, D.ARTS, D.BEACH]: _courtyard(b, place, r)
		for l in _lots_of(b.id):
			if l.kind == "house":
				for i in 5:
					var x := r.randf_range(-l.w * .5, l.w * .5)
					if absf(absf(x) - l.w * .5 + 2.0) < 2.2 or absf(x) < l.w * .25: continue
					_put(place, "tree_shrub", l.to_world(x, r.randf_range(.8, 1.4)), y, r.randf() * TAU, r.randf_range(.7, 1.2))
				if r.randf() < .5: _put(place, ["tree_maple", "tree_plane", "tree_pine"][r.randi() % 3], l.to_world(r.randf_range(-3, 3), -l.d - 5.0), y, r.randf() * TAU, r.randf_range(.8, 1.1))

## Trees, benches and planters in the space enclosed by the buildings.
func _courtyard(b: CityLayout.Block, place: Dictionary, r: RandomNumberGenerator) -> void:
	var inner := CityLayout.inset(b.poly, CityLayout.SIDEWALK + 5.0)
	var box := Rect2(b.center, Vector2.ZERO)
	for p in inner: box = box.expand(p)
	var step := 8.5
	var y := CityLayout.CURB
	var x := box.position.x
	while x < box.end.x:
		var z := box.position.y
		while z < box.end.y:
			var p := Vector2(x + r.randf_range(-2, 2), z + r.randf_range(-2, 2))
			z += step
			if not Geometry2D.is_point_in_polygon(p, inner): continue
			var free := true
			for l in _lots_of(b.id):
				if Geometry2D.is_point_in_polygon(p, CityLayout.footprint(l, 2.4)): free = false
			if not free: continue
			var roll := r.randf()
			if roll < .42: _put(place, "tree_plane" if b.district != CityLayout.District.BEACH else "tree_palm", p, y, r.randf() * TAU, r.randf_range(.7, 1.1))
			elif roll < .62: _put(place, "tree_shrub", p, y, r.randf() * TAU, r.randf_range(.9, 1.6))
			elif roll < .74: _put(place, "planter", p, y, r.randf() * TAU)
			elif roll < .84: _put(place, "bench", p, y, r.randf() * TAU)
		x += step

func _clear(p: Vector2, pts: Array[Vector2], d: float) -> bool:
	for q in pts: if p.distance_to(q) < d: return false
	return true

func _load_props() -> void:
	var scene: Node = (load("res://assets/trees/trees.glb") as PackedScene).instantiate()
	for pair: Array in [["plane_tree", "tree_plane", Color(1.15, 1.2, 1.0)], ["maple", "tree_maple", Color(1.3, 1.1, .8)], ["palm", "tree_palm", Color(1.2, 1.2, 1.0)], ["pine", "tree_pine", Color(1.1, 1.2, 1.1)], ["shrub", "tree_shrub", Color(1.1, 1.2, 1.0)]]:
		var mi := scene.find_child(pair[0], true, false) as MeshInstance3D
		var m := mi.mesh.duplicate() as Mesh
		for i in m.get_surface_count():
			var src := m.surface_get_material(i) as BaseMaterial3D
			if src.resource_name.begins_with("leaves"):
				var f := ShaderMaterial.new()
				f.shader = load("res://shaders/foliage.gdshader")
				f.set_shader_parameter("tex", src.albedo_texture)
				f.set_shader_parameter("tint", pair[2])
				m.surface_set_material(i, f)
		_prop[pair[1]] = [[m, Transform3D.IDENTITY]]
	scene.free()
	_prop["bench"] = _model("painted_wooden_bench")
	_prop["bin"] = _model("metal_trash_can")
	_prop["planter"] = _model("planter_box_01")
	_prop["cabinet"] = _model("utility_box_01")
	_prop["lamp"] = [[_lamp_mesh(), Transform3D.IDENTITY]]
	_prop["hydrant"] = [[_hydrant_mesh(), Transform3D.IDENTITY]]

static func _model(id: String) -> Array:
	var root: Node = (load("res://assets/models/%s/%s.gltf" % [id, id]) as PackedScene).instantiate()
	var out := []
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var x := Transform3D.IDENTITY
		var q: Node = mi
		while q is Node3D:
			x = (q as Node3D).transform * x
			q = q.get_parent()
		out.append([mi.mesh, x])
	root.free()
	return out

func _lamp_mesh() -> ArrayMesh:
	var pole := MeshKit.new()
	var m := Surfaces.id("plaster_white")
	var c := Color(.16, .17, .18)
	BuildingBuilder._cylinder(pole, Vector3.ZERO, .13, .5, m, c, 8)
	BuildingBuilder._cylinder(pole, Vector3(0, .5, 0), .065, 6.0, m, c, 8)
	pole.box(Vector3(-.04, 6.42, -.05), Vector3(.04, 6.5, 1.35), m, c)
	pole.box(Vector3(-.15, 6.38, 1.0), Vector3(.15, 6.5, 1.85), m, c, 63, .4)
	var head := MeshKit.new()
	head.box(Vector3(-.11, 6.355, 1.08), Vector3(.11, 6.385, 1.78), m, Color.WHITE, 47)
	var a := ArrayMesh.new()
	pole.add_to(a, Mats.surface)
	head.add_to(a, Mats.lamp_glow)
	return a

func _hydrant_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	var m := Surfaces.id("concrete")
	var c := Color(.62, .09, .05)
	BuildingBuilder._cylinder(k, Vector3.ZERO, .17, .06, m, c, 10)
	BuildingBuilder._cylinder(k, Vector3(0, .06, 0), .115, .52, m, c, 10)
	BuildingBuilder._cylinder(k, Vector3(0, .56, 0), .145, .05, m, c, 10, .13)
	k.box(Vector3(-.2, .36, -.05), Vector3(.2, .46, .05), m, c)
	k.box(Vector3(-.06, .34, 0), Vector3(.06, .46, .2), m, Color(.7, .7, .68))
	var a := ArrayMesh.new()
	k.add_to(a, Mats.surface)
	return a

# --- Ground, roads, river, terrain ------------------------------------------

func bank_north(i: int) -> Vector2: return layout.nodes[CityLayout.nid(i, CityLayout.RIVER_ROW)] + Vector2(0, 12.5)
func bank_south(i: int) -> Vector2: return layout.nodes[CityLayout.nid(i, CityLayout.RIVER_ROW + 1)] - Vector2(0, 12.5)

func _build_ground() -> void:
	var n := layout.nodes
	var nx := CityLayout.XS.size()
	var nz := CityLayout.ZS.size()
	var g := MeshKit.new()
	var asphalt := Surfaces.id("asphalt")
	var edge := 11.0
	for part in 2:
		var j0 := 0 if part == 0 else CityLayout.RIVER_ROW + 1
		var j1 := CityLayout.RIVER_ROW if part == 0 else nz - 1
		for j in range(j0, j1):
			for i in nx - 1:
				var q := PackedVector2Array([n[CityLayout.nid(i, j)], n[CityLayout.nid(i + 1, j)], n[CityLayout.nid(i + 1, j + 1)], n[CityLayout.nid(i, j + 1)]])
				if i == 0: q[0].x -= edge; q[3].x -= edge
				if i == nx - 2: q[1].x += edge; q[2].x += edge
				if j == 0: q[0].y -= edge; q[1].y -= edge
				if j == nz - 2: q[2].y += edge; q[3].y += edge
				g.floor_poly(q, 0.0, asphalt, Color(.78, .78, .78))
	# Embankments: strip beyond the riverside road, then a stone wall to the water.
	var stone := Surfaces.id("stone")
	for i in nx - 1:
		for side in 2:
			var a := n[CityLayout.nid(i, CityLayout.RIVER_ROW + side)]
			var b := n[CityLayout.nid(i + 1, CityLayout.RIVER_ROW + side)]
			var c := bank_north(i + 1) if side == 0 else bank_south(i + 1)
			var d := bank_north(i) if side == 0 else bank_south(i)
			if i == 0: a.x -= edge; d.x -= edge
			if i == nx - 2: b.x += edge; c.x += edge
			g.floor_poly(PackedVector2Array([a, b, c, d]), 0.0, asphalt, Color(.78, .78, .78))
			var s := 1.0 if side == 0 else -1.0
			var wa := Vector2(0, -4.0 * s)
			var walk := PackedVector2Array([d + wa, c + wa, c, d])
			g.floor_poly(walk, .14, Surfaces.id("herringbone"), Color(.9, .9, .9))
			var l := c.distance_to(d)
			var p: Array = [d, c] if side == 0 else [c, d]
			g.quad(Vector3(p[0].x, -8, p[0].y), Vector3(p[1].x, -8, p[1].y), Vector3(p[1].x, .14, p[1].y), Vector3(p[0].x, .14, p[0].y), Vector2(0, 0), Vector2(l, 8), Vector2(stone, 0), Color(.72, .70, .66))
			var kp: Array = [walk[0], walk[1]] if side == 0 else [walk[1], walk[0]]
			g.quad(Vector3(kp[1].x, 0, kp[1].y), Vector3(kp[0].x, 0, kp[0].y), Vector3(kp[0].x, .14, kp[0].y), Vector3(kp[1].x, .14, kp[1].y), Vector2.ZERO, Vector2(l, .14), Vector2(Surfaces.id("concrete"), 0), Color(.8, .8, .8))
			if not (i in CityLayout.BRIDGE_COLS and i + 1 in CityLayout.BRIDGE_COLS): _balustrade(g, d, c, i, s)
	_terrain(g)
	var rk := MeshKit.new()
	var bridge_body: Array[Transform3D] = []
	for r in layout.roads: _road_strip(rk, g, r, bridge_body)
	var m := ArrayMesh.new()
	g.add_to(m, Mats.surface)
	rk.add_to(m, Mats.road)
	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var faces := PackedVector3Array()
	for i in g.idx: faces.append(g.v[i])
	var cs := ConcavePolygonShape3D.new()
	cs.backface_collision = true
	cs.set_faces(faces)
	_shape(body, cs, Transform3D.IDENTITY)
	add_child(body)
	var wm := PlaneMesh.new()
	wm.size = Vector2(7000, 5200)
	var w := MeshInstance3D.new()
	w.name = "Water"
	w.mesh = wm
	w.material_override = Mats.water
	w.position = Vector3(0, CityLayout.WATER_Y, 1500)
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(w)

func _balustrade(g: MeshKit, a: Vector2, b: Vector2, i: int, s: float) -> void:
	# Gaps are left where bridges land.
	var d := (b - a).normalized()
	var L := a.distance_to(b)
	var t0 := 10.5 if i in CityLayout.BRIDGE_COLS else 0.0
	var t1 := L - (10.5 if (i + 1) in CityLayout.BRIDGE_COLS else 0.0)
	var c := Color(.80, .78, .73)
	g.xf = Transform3D(Basis(Vector3.UP, atan2(-d.y, d.x)), Vector3(a.x, .14, a.y))
	var z0 := -.45 if s > 0 else .1
	var k := t0
	while k < t1:
		g.box(Vector3(k, 0, z0), Vector3(k + .4, 1.12, z0 + .35), Surfaces.id("concrete"), c, 31)
		k += 4.0
	g.box(Vector3(t0, .85, z0 + .06), Vector3(t1, 1.0, z0 + .29), Surfaces.id("concrete"), c)
	g.box(Vector3(t0, 0, z0 + .1), Vector3(t1, .25, z0 + .25), Surfaces.id("concrete"), c, 31)
	g.box(Vector3(t0, .5, z0 + .15), Vector3(t1, .56, z0 + .2), Surfaces.id("plaster_white"), Color(.15, .15, .15))
	g.xf = Transform3D.IDENTITY

func junction_radius(node: int) -> float:
	var w := 0.0
	for id: int in layout.node_roads[node]: w = maxf(w, layout.roads[id].width)
	return w * .5 + 1.6

func _road_strip(k: MeshKit, g: MeshKit, r: CityLayout.Road, _b: Array) -> void:
	var a := layout.nodes[r.a]
	var b := layout.nodes[r.b]
	var d := (b - a).normalized()
	var t0 := junction_radius(r.a)
	var t1 := r.length - junction_radius(r.b)
	var hw := r.width * .5
	k.xf = Transform3D(Basis(Vector3(-d.y, 0, d.x), Vector3.UP, Vector3(-d.x, 0, -d.y)), Vector3(a.x, .02, a.y))
	var i := k.v.size()
	var L := t1 - t0
	for e: Array in [[-hw, t0], [hw, t0], [hw, t1], [-hw, t1]]:
		k.v.append(k.xf * Vector3(e[0], 0, -e[1]))
		k.n.append(Vector3.UP)
		k.uv.append(Vector2(e[0], e[1] - t0))
		k.uv2.append(Vector2(hw, L))
		k.col.append(Color(r.lanes / 4.0, 1.0 if r.highway else 0.0, 0))
	k.idx.append_array([i, i + 2, i + 1, i, i + 3, i + 2])
	if r.highway:
		# Concrete median barrier.
		g.xf = k.xf
		g.box(Vector3(-.3, 0, -t1), Vector3(.3, .35, -t0), Surfaces.id("concrete"), Color(.8, .8, .78), 31)
		g.box(Vector3(-.14, .35, -t1), Vector3(.14, .85, -t0), Surfaces.id("concrete"), Color(.8, .8, .78), 31)
		g.xf = Transform3D.IDENTITY
	if r.bridge: _bridge(g, r, a, d)

func _bridge(g: MeshKit, r: CityLayout.Road, a: Vector2, d: Vector2) -> void:
	g.xf = Transform3D(Basis(Vector3(-d.y, 0, d.x), Vector3.UP, Vector3(-d.x, 0, -d.y)), Vector3(a.x, 0, a.y))
	var hw := r.width * .5
	var w := hw + 3.0
	var con := Surfaces.id("concrete")
	var met := Surfaces.id("plaster_white")
	var z0 := -8.0
	var z1 := -(r.length - 8.0)
	var i := CityLayout.V_NAMES.find(r.name)
	g.box(Vector3(-w, -1.0, z1), Vector3(w, 0, z0), con, Color(.82, .81, .78))
	for s: float in [-1.0, 1.0]:
		var x0 := minf(s * hw, s * w)
		var x1 := maxf(s * hw, s * w)
		g.box(Vector3(x0, 0, z1), Vector3(x1, .16, z0), Surfaces.id("sidewalk"), Color(.95, .95, .95), 31)
		var rx := s * (w - .12)
		g.box(Vector3(rx - .06, 1.1, z1), Vector3(rx + .06, 1.2, z0), met, Color(.2, .28, .27))
		g.box(Vector3(rx - .03, .62, z1), Vector3(rx + .03, .67, z0), met, Color(.2, .28, .27))
		var z := z0
		while z > z1:
			g.box(Vector3(rx - .06, .16, z - .12), Vector3(rx + .06, 1.12, z), met, Color(.2, .28, .27), 15)
			z -= 2.4
		g.box(Vector3(minf(rx, rx + s * .3), -1.9, z1), Vector3(maxf(rx, rx + s * .3), .1, z0), met, Color(.24, .32, .31))
	for t: float in [.36, .64]:
		var z := -r.length * t
		g.box(Vector3(-w + .8, -9, z - 1.3), Vector3(w - .8, -1.0, z + 1.3), Surfaces.id("stone"), Color(.75, .74, .7), 15)
	if i in [5, 7]:
		# Kingsbridge and Meridian are suspension bridges.
		var h := 19.0
		for t: float in [.28, .72]:
			var z := -r.length * t
			for s: float in [-1.0, 1.0]:
				g.box(Vector3(s * w - .7, -9, z - .9), Vector3(s * w + .7, h, z + .9), Surfaces.id("stone"), Color(.86, .84, .79))
				g.box(Vector3(s * w - .9, h, z - 1.1), Vector3(s * w + .9, h + .6, z + 1.1), con, Color(.86, .84, .8))
			g.box(Vector3(-w, h - 3.2, z - .5), Vector3(w, h - 1.6, z + .5), Surfaces.id("stone"), Color(.86, .84, .79))
			g.box(Vector3(-w, 7.0, z - .4), Vector3(w, 7.8, z + .4), Surfaces.id("stone"), Color(.86, .84, .79))
		for s: float in [-1.0, 1.0]:
			var prev := Vector3.ZERO
			for q in 33:
				var t := q / 32.0
				var y := 0.0
				if t < .28: y = lerpf(1.2, h, pow(t / .28, 1.25))
				elif t > .72: y = lerpf(1.2, h, pow((1.0 - t) / .28, 1.25))
				else: y = 3.0 + (h - 3.0) * pow(absf(t - .5) / .22, 2.0)
				var p := Vector3(s * w, y, -lerpf(6.0, r.length - 6.0, t))
				if q > 0:
					var u := Vector3(0, .13, 0)
					var o := Vector3(.11, 0, 0)
					for f: Array in [[prev - o, p - o], [p + o, prev + o]]:
						g.quad(f[0] - u, f[1] - u, f[1] + u, f[0] + u, Vector2.ZERO, Vector2(3, .2), Vector2(met, 0), Color(.2, .28, .27))
				if y > 1.6: g.box(Vector3(p.x - .03, .1, p.z - .03), Vector3(p.x + .03, y, p.z + .03), met, Color(.2, .28, .27), 15)
				prev = p
	g.xf = Transform3D.IDENTITY

static func terrain_height(p: Vector2, shore: float) -> float:
	var out := maxf(maxf(-771.0 - p.x, p.x - 791.0), -712.0 - p.y)
	var y := -.12
	if out > 0.0:
		var h := smoothstep(6.0, 420.0, out)
		var bumps := sin(p.x * .0071 + 1.3) * cos(p.y * .0063) * .5 + .5
		y += h * (34.0 + 84.0 * bumps + 26.0 * sin(p.x * .017 + p.y * .013))
	# River valley continues past the city, and the south falls to the sea.
	var bank := smoothstep(62.0, 105.0, absf(p.y - 88.0 - sin(p.x * .0036 + .8) * 24.0))
	if absf(p.x) > 740.0: y = lerpf(-9.0, y, bank)
	if p.y > shore: y = lerpf(y, -11.0, smoothstep(0.0, 105.0, p.y - shore) ) if out <= 0.0 else lerpf(y, -11.0, smoothstep(-10.0, 160.0, p.y - shore))
	return y

func _terrain(g: MeshKit) -> void:
	var step := 28.0
	var shore := CityLayout.BEACH_START + 4.0
	var hill := Surfaces.id("hill")
	var sand := Surfaces.id("gravel")
	var x := -1500.0
	while x < 1500.0:
		var z := -1350.0
		while z < 1000.0:
			var inside := x > -745.0 and x + step < 765.0 and z > -690.0 and z + step < 670.0
			if not inside:
				var q := []
				for o: Vector2 in [Vector2(0, step), Vector2(step, step), Vector2(step, 0), Vector2(0, 0)]:
					var p := Vector2(x, z) + o
					q.append(Vector3(p.x, terrain_height(p, shore) - (.35 if p.x > -765 and p.x < 785 and p.y > -705 and p.y < 690 else 0.0), p.y))
				var beach: bool = z > 640.0 or (q[0] as Vector3).y < -.6
				var c := Color(1.65, 1.42, 1.05) if beach else Color(.50, .62, .36)
				var lay := Vector2(sand if beach else hill, 0)
				g.tri(q[0], q[1], q[2], Vector2(x, z + step), Vector2(x + step, z + step), Vector2(x + step, z), lay, c)
				g.tri(q[0], q[2], q[3], Vector2(x, z + step), Vector2(x + step, z), Vector2(x, z), lay, c)
			z += step
		x += step
