extends SceneTree
## Structural checks on the generated city. Run: godot --headless --path game -s tests/test_layout.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var c := CityLayout.shared()
	print("generated in %d ms: %d nodes, %d roads, %d blocks, %d lots" % [Time.get_ticks_msec() - t0, c.nodes.size(), c.roads.size(), c.blocks.size(), c.lots.size()])
	var d := {}
	for l in c.lots:
		var n: String = CityLayout.DISTRICT_NAMES[c.blocks[l.block].district]
		d[n] = d.get(n, 0) + 1
	print(d)
	check(c.businesses.size() == 15, "all 15 businesses placed (%d)" % c.businesses.size())
	var outside := 0
	for l in c.lots:
		var poly := c.blocks[l.block].poly
		for k: Vector2 in [Vector2(-l.w / 2, 0), Vector2(l.w / 2, 0), Vector2(-l.w / 2, -l.d), Vector2(l.w / 2, -l.d)]:
			if not Geometry2D.is_point_in_polygon(l.to_world(k.x, k.y), poly):
				outside += 1
				break
	check(outside == 0, "every lot stays inside its block (%d outside)" % outside)
	var overlap := 0
	for i in c.lots.size():
		for j in range(i + 1, c.lots.size()):
			var a := c.lots[i]
			var b := c.lots[j]
			if a.block != b.block: break
			var inter := Geometry2D.intersect_polygons(CityLayout.footprint(a), CityLayout.footprint(b))
			var area := 0.0
			for p in inter:
				for k in p.size(): area += p[k].cross(p[(k + 1) % p.size()]) * 0.5
			if absf(area) > 1.0: overlap += 1
	check(overlap == 0, "no buildings overlap (%d pairs)" % overlap)
	var unreachable := 0
	for n in c.nodes.size():
		if c.node_roads[n].size() > 0 and c.astar.get_id_path(0, n).is_empty(): unreachable += 1
	check(unreachable == 0, "road network fully connected")
	var worst := 0.0
	for b in c.businesses: worst = maxf(worst, c.snap_to_road(b.pos).dist)
	check(worst < 20.0, "businesses front a street (worst %.1f m)" % worst)
	var r := c.route(Vector2(-600, -500), Vector2(500, 600))
	check(r.size() > 5, "cross-river route found (%d points)" % r.size())
	var c2 := CityLayout.new()
	c2._generate()
	check(c2.lots.size() == c.lots.size() and c2.lots[-1].pos == c.lots[-1].pos, "generation is deterministic")
	quit(1 if fails else 0)
