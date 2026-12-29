class_name MapView
extends Control
## City map. One texture is drawn once from the layout; the minimap and the full
## map both show it with live markers and the GPS route on top.

const EXT := Rect2(-900, -860, 1800, 1800)
const PX := 2048
static var tex: ViewportTexture
static var _vp: SubViewport
var mini := true
var center := Vector2.ZERO
var zoom := 1.3                ## pixels per metre
var heading := 0.0
var _drag := false
var hover := ""
var _tags := []

class Painter extends Node2D:
	func _draw() -> void:
		var l := CityLayout.shared()
		var k := MapView.PX / MapView.EXT.size.x
		draw_set_transform(-MapView.EXT.position * k, 0, Vector2(k, k))
		draw_rect(MapView.EXT, Color("26332e"))
		var n := l.nodes
		var nx := CityLayout.XS.size()
		var river := PackedVector2Array([Vector2(-900, n[CityLayout.nid(0, 7)].y + 12)])
		for i in nx: river.append(n[CityLayout.nid(i, 7)] + Vector2(0, 12.5))
		river.append(Vector2(900, n[CityLayout.nid(nx - 1, 7)].y + 12))
		river.append(Vector2(900, n[CityLayout.nid(nx - 1, 8)].y - 12))
		for i in range(nx - 1, -1, -1): river.append(n[CityLayout.nid(i, 8)] - Vector2(0, 12.5))
		river.append(Vector2(-900, n[CityLayout.nid(0, 8)].y - 12))
		draw_colored_polygon(river, Color("1d4152"))
		draw_rect(Rect2(-900, 712, 1800, 60), Color("6a6046"))
		draw_rect(Rect2(-900, 752, 1800, 200), Color("1d4152"))
		var D := CityLayout.District
		for b in l.blocks:
			var c := Color("2b3035")
			match b.district:
				D.PARK: c = Color("2f5140")
				D.SUBURB: c = Color("2c3733")
				D.BEACH: c = Color("37362f")
				D.INDUSTRIAL: c = Color("302f34")
			draw_colored_polygon(b.poly, c)
		for pass_i in 2:
			for r in l.roads:
				var w := r.width + (3.0 if pass_i == 0 else -1.0)
				var c := Color("191d21") if pass_i == 0 else (Color("a98a45") if r.highway else (Color("7d868c") if r.lanes > 1 else Color("596268")))
				draw_line(n[r.a], n[r.b], c, w)
				draw_circle(n[r.a], w * .5, c)
				draw_circle(n[r.b], w * .5, c)
		for lot in l.lots:
			var f := CityLayout.footprint(lot)
			draw_colored_polygon(f, Color("454d54") if lot.business == "" else (Businesses.TYPES[lot.business].color as Color).lightened(.25))

static func prepare(parent: Node) -> void:
	if _vp: return
	_vp = SubViewport.new()
	_vp.size = Vector2i(PX, PX)
	_vp.disable_3d = true
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp.add_child(Painter.new())
	parent.add_child(_vp)
	tex = _vp.get_texture()

func _ready() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _process(_dt: float) -> void:
	if not is_visible_in_tree(): return
	var pl := Game.player as Player
	if mini and pl:
		var o := pl.global_position
		center = Vector2(o.x, o.z)
		heading = pl.yaw
		var sp := pl.vehicle.linear_velocity.length() if pl.vehicle else 0.0
		zoom = lerpf(zoom, lerpf(1.55, .85, clampf(sp / 35.0, 0, 1)), .04)
	queue_redraw()

func to_screen(p: Vector2) -> Vector2: return size * .5 + (p - center).rotated(heading if mini else 0.0) * zoom
func to_world(s: Vector2) -> Vector2: return center + (s - size * .5) / zoom

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("26332e"))
	var h := heading if mini else 0.0
	draw_set_transform(size * .5 - center.rotated(h) * zoom, h, Vector2(zoom, zoom))
	if tex: draw_texture_rect(tex, EXT, false)
	var w: Node3D = World.scene
	if w == null: return
	var route: PackedVector2Array = w.route
	if route.size() > 1:
		draw_polyline(route, Color(UI.INK, .7), 8.0 / zoom + 2)
		draw_polyline(route, UI.ROUTE, 5.0 / zoom + 1)
	draw_set_transform(Vector2.ZERO)
	var l := CityLayout.shared()
	var f := UI.font("SemiBold", true)
	if not mini or zoom > 1.0:
		for b in l.businesses:
			var p := to_screen(b.pos)
			if not Rect2(-Vector2(20, 20), size + Vector2(40, 40)).has_point(p): continue
			var t: Dictionary = Businesses.TYPES[b.business]
			draw_circle(p, 9, UI.INK)
			draw_circle(p, 8, (t.color as Color).lightened(.12))
			draw_string(f, p + Vector2(-8, 4.5), t.icon, HORIZONTAL_ALIGNMENT_CENTER, 16, 13, UI.TEXT)
			if not mini and zoom > .85: _tag(f, p + Vector2(13, 5), b.title, 15, UI.TEXT)
	if not mini:
		for id: String in Landmarks.LIST:
			var q := Missions.place("lm:" + id)
			var p := to_screen(Vector2(q.x, q.z))
			var found: bool = id in Game.p.found
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(7, 0), p + Vector2(0, 8), p + Vector2(-7, 0)]), UI.TEXT if found else UI.MUTED.darkened(.4))
			if found and zoom > .75: _tag(f, p + Vector2(11, 5), Landmarks.LIST[id][0], 14, UI.TEXT, 2)
		if zoom > .5:
			for d: Array in [["Meridian", 100, -270], ["Old Quarter", -160, -170], ["Alder Heights", -560, -330], ["Ironside Docks", 545, 120], ["Lantern Row", 60, 370], ["Saltmarsh Beach", -190, 620]]:
				var p := to_screen(Vector2(d[1], d[2]))
				draw_string(f, p - Vector2(150, 0), (d[0] as String).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 300, 26, Color(UI.TEXT, .42))
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		if v.owned_id != "" and v.owned_id != "locked" and v.driver == null: _dot(v.global_position, UI.ROUTE, 5)
	for m: Array in w.missions.markers():
		var c: Color = {"story": UI.PAINT, "side": UI.GOOD, "objective": UI.PAINT, "pickup": UI.PAINT}[m[1]]
		var p := _edge(to_screen(Vector2(m[0].x, m[0].z)))
		if m[1] == "pickup": draw_circle(p, 4.5, c); continue
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, 9), p + Vector2(-8, -4), p + Vector2(8, -4)]), c)
		draw_circle(p + Vector2(0, -6), 8, c)
		draw_circle(p + Vector2(0, -6), 3, UI.INK)
		if not mini: _tag(f, p + Vector2(13, 0), m[2], 16, c, 3)
	if w.waypoint != Vector3.INF:
		var p := _edge(to_screen(Vector2(w.waypoint.x, w.waypoint.z)))
		draw_arc(p, 8, 0, TAU, 24, UI.ROUTE, 3)
	for id: int in Net.remotes:
		var r: Node3D = Net.remotes[id]
		if not is_instance_valid(r): continue
		var p := _edge(to_screen(Vector2(r.global_position.x, r.global_position.z)))
		draw_circle(p, 7, UI.INK)
		draw_circle(p, 5.5, UI.GOOD)
		_tag(f, p + Vector2(10, 5), r.display_name, 15, UI.GOOD, 4)
	_draw_tags()
	var pl := Game.player as Player
	if pl:
		var p := to_screen(Vector2(pl.global_position.x, pl.global_position.z))
		var a := (pl.vehicle.global_rotation.y if pl.vehicle else pl.human.rotation.y)
		draw_set_transform(p, h - a)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -11), Vector2(8, 9), Vector2(0, 5), Vector2(-8, 9)]), UI.INK)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -8), Vector2(5.5, 6.5), Vector2(0, 3.5), Vector2(-5.5, 6.5)]), UI.TEXT)
		draw_set_transform(Vector2.ZERO)

## Queues a label. Higher priority labels win when two would overlap.
func _tag(f: Font, p: Vector2, t: String, s: int, c: Color, rank := 1) -> void:
	_tags.append([rank, f, p, t, s, c])

func _draw_tags() -> void:
	_tags.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var taken: Array[Rect2] = []
	for t: Array in _tags:
		var r := Rect2(t[2] - Vector2(2, t[4]), (t[1] as Font).get_string_size(t[3], HORIZONTAL_ALIGNMENT_LEFT, -1, t[4]) + Vector2(4, 2))
		if taken.any(func(o: Rect2) -> bool: return o.intersects(r)): continue
		taken.append(r)
		_text(t[1], t[2], t[3], t[4], t[5])
	_tags.clear()

func _text(f: Font, p: Vector2, t: String, s: int, c: Color) -> void:
	draw_string_outline(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, 5, UI.INK)
	draw_string(f, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, s, c)

func _dot(q: Vector3, c: Color, r: float) -> void:
	var p := to_screen(Vector2(q.x, q.z))
	draw_circle(p, r + 1.5, UI.INK)
	draw_circle(p, r, c)

func _edge(p: Vector2) -> Vector2:
	return p.clamp(Vector2(13, 17), size - Vector2(13, 13)) if mini else p

func _gui_input(e: InputEvent) -> void:
	if mini: return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed: _zoom(1.18, e.position)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed: _zoom(1 / 1.18, e.position)
		elif e.button_index == MOUSE_BUTTON_LEFT: _drag = e.pressed
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			var w := to_world(e.position)
			World.scene.set_waypoint(Vector3(w.x, 0, w.y))
			Sfx.ui("click")
	elif e is InputEventMouseMotion and _drag: center = (center - e.relative / zoom).clamp(Vector2(-900, -860), Vector2(900, 900))

func _zoom(k: float, at: Vector2) -> void:
	var before := to_world(at)
	zoom = clampf(zoom * k, .38, 5.0)
	center += before - to_world(at)
