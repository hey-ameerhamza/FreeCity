class_name BuildingBuilder
## Turns a CityLayout.Lot into geometry. Runs on worker threads.
## Local space: front wall on z = 0 facing +Z, building extends towards -Z.

const KIND := {"punched": 0, "curtain": 1, "store": 2, "blank": 3, "strip": 4, "wide": 5}
const TINTS := {
	"brick_red": [Color(1, .92, .88), Color(.86, .78, .75), Color(1.05, .98, .9)],
	"brick_brown": [Color(1, 1, 1), Color(.84, .82, .8), Color(1.1, 1.0, .88)],
	"brick_patch": [Color(1, 1, 1), Color(.95, .88, .8)], "brick_factory": [Color(1, 1, 1), Color(.8, .78, .76)],
	"concrete": [Color(1, 1, 1), Color(.86, .87, .9), Color(1.05, 1, .93)], "panel": [Color(1, 1, 1), Color(.8, .82, .86), Color(.95, .9, .84)],
	"stone": [Color(1, 1, 1), Color(1.08, 1.02, .92), Color(.85, .85, .87)],
	"plaster_white": [Color(1, 1, 1), Color(.98, .92, .84), Color(.80, .88, .92), Color(.92, .82, .78)],
	"plaster_yellow": [Color(1, 1, 1), Color(1.0, .9, .82)], "plaster_grey": [Color(1, 1, 1), Color(.82, .86, .84)],
	"metal": [Color(.62, .68, .74), Color(.66, .42, .34), Color(.55, .62, .56), Color(.85, .85, .84)],
	"glass": [Color(.50, .66, .74), Color(.44, .60, .66), Color(.62, .70, .74)], "glass_dark": [Color(.20, .24, .28), Color(.28, .24, .20), Color(.16, .22, .25)],
}

## Massing: [x0, x1, z0, z1, y0, y1] boxes. Shared by near geometry, the far LOD, collision and occluders.
static func massing(l: CityLayout.Lot) -> Array:
	var h := l.floors * l.floor_h
	var w := l.w * 0.5
	if l.kind == "tower" and l.floors > 13:
		var pod := (3 + l.rng % 3) * l.floor_h
		var i := 2.4 + (l.rng >> 4) % 3
		var out := [[-w, w, -l.d, 0.0, 0.0, pod], [-w + i, w - i, -l.d + i, -i, pod, h]]
		if l.floors > 22:
			var cut := pod + floorf((l.floors * 0.74) - pod / l.floor_h) * l.floor_h
			out[1][5] = cut
			var i2 := i + 2.6
			out.append([-w + i2, w - i2, -l.d + i2, -i2, cut, h])
		return out
	if l.kind == "midrise" and l.floors >= 5 and (l.rng >> 3) % 2 == 0:
		var top := (l.floors - 1) * l.floor_h
		return [[-w, w, -l.d, 0.0, 0.0, top], [-w + 1.8, w - 1.8, -l.d + 1.5, -2.2, top, h]]
	return [[-w, w, -l.d, 0.0, 0.0, h]]

static func xform(l: CityLayout.Lot) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, l.yaw), Vector3(l.pos.x, CityLayout.CURB, l.pos.y))

static func _layer(l: CityLayout.Lot) -> int:
	return Surfaces.id("panel") if l.style.begins_with("glass") else Surfaces.id(l.style)

static func _tint(l: CityLayout.Lot) -> Color:
	var t: Array = TINTS[l.style]
	return t[(l.rng >> 6) % t.size()]

static func _kind(l: CityLayout.Lot) -> int:
	if l.style.begins_with("glass"): return KIND.curtain
	if l.kind == "warehouse": return KIND.strip
	if l.kind == "house": return KIND.punched
	return KIND.wide if (l.rng >> 5) % 4 == 0 else KIND.punched

static func _wall(f: MeshKit, l: CityLayout.Lot, a: Vector3, b: Vector3, y0: float, y1: float, kind: int, tint: Color, fh := -1.0) -> void:
	var w := a.distance_to(b)
	if w < 0.05 or y1 - y0 < 0.05: return
	var target := 3.1
	match kind:
		KIND.curtain: target = 1.7
		KIND.store: target = 3.6
		KIND.strip: target = 5.0
		KIND.wide: target = 4.2
	var bay := w / maxf(1.0, roundf(w / target))
	var h := l.floor_h if fh < 0.0 else fh
	f.quad(Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, y1, b.z), Vector3(a.x, y1, a.z), Vector2(0, y0), Vector2(w, y1),
		Vector2(bay, h), tint, Color(_layer(l), kind, float((l.rng >> 2) % 97) / 97.0, 0))

static func _walls(f: MeshKit, l: CityLayout.Lot, b: Array, y0: float, y1: float, kind: int, tint: Color, sides := 15, fh := -1.0) -> void:
	if sides & 1: _wall(f, l, Vector3(b[0], 0, b[3]), Vector3(b[1], 0, b[3]), y0, y1, kind, tint, fh)
	if sides & 2: _wall(f, l, Vector3(b[1], 0, b[2]), Vector3(b[0], 0, b[2]), y0, y1, kind, tint, fh)
	if sides & 4: _wall(f, l, Vector3(b[1], 0, b[3]), Vector3(b[1], 0, b[2]), y0, y1, kind, tint, fh)
	if sides & 8: _wall(f, l, Vector3(b[0], 0, b[2]), Vector3(b[0], 0, b[3]), y0, y1, kind, tint, fh)

static func storefront(l: CityLayout.Lot) -> bool:
	return l.kind in ["tower", "midrise"]

## Cheap version used for the whole skyline.
static func far(f: MeshKit, s: MeshKit, l: CityLayout.Lot) -> void:
	f.xf = xform(l)
	s.xf = f.xf
	var t := _tint(l)
	var boxes := massing(l)
	for b: Array in boxes:
		_walls(f, l, b, b[4], b[5], _kind(l), t)
		if l.kind != "house":
			_roof_cap(s, b[0], b[1], b[2], b[3], b[5], 0.0, l)
	if l.kind == "house": _gable(f, s, l, t)

static func _roof_cap(s: MeshKit, x0: float, x1: float, z0: float, z1: float, y: float, inset: float, _l: CityLayout.Lot) -> void:
	s.quad(Vector3(x0 + inset, y, z1 - inset), Vector3(x1 - inset, y, z1 - inset), Vector3(x1 - inset, y, z0 + inset), Vector3(x0 + inset, y, z0 + inset),
		Vector2.ZERO, Vector2(x1 - x0, z1 - z0), Vector2(Surfaces.id("roof_flat"), 0), Color(.95, .95, .95))

static func _gable(f: MeshKit, s: MeshKit, l: CityLayout.Lot, tint: Color) -> void:
	var w := l.w * 0.5
	var y := l.floors * l.floor_h
	var rise := l.d * 0.30
	var mid := -l.d * 0.5
	var o := 0.55
	var lay := Vector2(Surfaces.id("roof_clay" if (l.rng >> 3) % 3 else "roof_grey"), 0)
	var c := [Color(.66, .70, .74), Color(.54, .55, .58), Color(.48, .50, .55)][(l.rng >> 7) % 3] as Color
	var slope := Vector2(l.d * 0.5 + o, rise + 0.3).length()
	var ey := y - o * rise / (l.d * 0.5)
	s.quad(Vector3(-w - o, ey, o), Vector3(w + o, ey, o), Vector3(w + o, y + rise, mid), Vector3(-w - o, y + rise, mid), Vector2.ZERO, Vector2(l.w + 2 * o, slope), lay, c)
	s.quad(Vector3(w + o, ey, -l.d - o), Vector3(-w - o, ey, -l.d - o), Vector3(-w - o, y + rise, mid), Vector3(w + o, y + rise, mid), Vector2.ZERO, Vector2(l.w + 2 * o, slope), lay, c)
	# Underside keeps the eaves solid from street level.
	var white := Color(.8, .78, .74)
	var pl := Vector2(Surfaces.id("plaster_white"), 0)
	s.quad(Vector3(w + o, ey - .08, o), Vector3(-w - o, ey - .08, o), Vector3(-w - o, y + rise - .08, mid), Vector3(w + o, y + rise - .08, mid), Vector2.ZERO, Vector2(l.w, slope), pl, white)
	s.quad(Vector3(-w - o, ey - .08, -l.d - o), Vector3(w + o, ey - .08, -l.d - o), Vector3(w + o, y + rise - .08, mid), Vector3(-w - o, y + rise - .08, mid), Vector2.ZERO, Vector2(l.w, slope), pl, white)
	s.box(Vector3(-w - o, ey - .16, o - .02), Vector3(w + o, ey + .02, o + .05), pl.x, white)
	for sx: float in [1.0, -1.0]:
		var a := Vector3(w * sx, y, 0 if sx > 0 else -l.d)
		var b := Vector3(w * sx, y, -l.d if sx > 0 else 0.0)
		s.tri(a, b, Vector3(w * sx, y + rise, mid), Vector2(0, 0), Vector2(l.d, 0), Vector2(l.d * .5, rise), Vector2(_layer(l), 0), tint)

## Full-detail version for blocks around the player.
static func near(f: MeshKit, s: MeshKit, l: CityLayout.Lot) -> void:
	f.xf = xform(l)
	s.xf = f.xf
	var t := _tint(l)
	var kind := _kind(l)
	var boxes := massing(l)
	var trim := Color(.80, .78, .74) if l.style.begins_with("brick") or l.style.begins_with("plaster") else t * 0.9
	trim.a = 1.0
	var tl := Surfaces.id("concrete")
	var store := storefront(l)
	for bi in boxes.size():
		var b: Array = boxes[bi]
		var y0: float = b[4]
		if bi == 0 and l.business != "":
			_walls(f, l, b, 0.0, l.floor_h, KIND.blank, t, 14)
			_shop_front(s, l, t)
			y0 = l.floor_h
		elif bi == 0 and store:
			_walls(f, l, b, 0.0, l.floor_h, KIND.store, t * Color(.62, .62, .64), 1)
			_walls(f, l, b, 0.0, l.floor_h, KIND.blank, t, 14)
			_entrance(s, l)
			y0 = l.floor_h
		_walls(f, l, b, y0, b[5], kind, t)
		if l.kind == "house": continue
		# Parapet: coping, inner faces and roof.
		var ph := 0.95 if bi == boxes.size() - 1 else 0.55
		_parapet(s, l, b, ph, trim, tl, t)
		_roof_cap(s, b[0], b[1], b[2], b[3], b[5] + 0.02, 0.0, l)
	if l.kind == "house":
		_gable(f, s, l, t)
		_house_front(s, l)
		return
	var w := l.w * 0.5
	var b0: Array = boxes[0]
	if store:
		# String course above the shops, and a cornice for older buildings.
		s.box(Vector3(-w - .04, l.floor_h - .28, -.4), Vector3(w + .04, l.floor_h + .06, .22), tl, trim)
		if not l.style.begins_with("glass") and l.kind == "midrise":
			s.box(Vector3(-w - .02, b0[5] - .42, -.3), Vector3(w + .02, b0[5] - .1, .38), tl, trim)
			s.box(Vector3(-w - .02, b0[5] - .1, -.3), Vector3(w + .02, b0[5] + .04, .52), tl, trim)
		if l.business == "" and (l.rng >> 8) % 3 != 0: _awnings(s, l)
		if l.kind == "midrise" and (l.rng >> 9) % 3 == 0: _balconies(s, l, b0[5])
		elif l.kind == "midrise" and l.style.begins_with("brick") and (l.rng >> 10) % 2 == 0: _fire_escape(s, l, b0[5])
	else:
		_dock_doors(s, l)
	_rooftop(s, l, boxes[-1])
	# Downpipes break up long party walls.
	if l.kind != "tower":
		for sx: float in [-1.0, 1.0]:
			s.box(Vector3(sx * (w - .22) - .05, .2, .02), Vector3(sx * (w - .22) + .05, b0[5] - .3, .13), Surfaces.id("plaster_white"), Color(.22, .22, .23), 61)

static func _parapet(s: MeshKit, l: CityLayout.Lot, b: Array, h: float, trim: Color, tl: int, wall: Color) -> void:
	var y: float = b[5]
	var th := 0.28
	var lay := _layer(l)
	var x0: float = b[0]; var x1: float = b[1]; var z0: float = b[2]; var z1: float = b[3]
	for r: Array in [[x0, x1, z1 - th, z1], [x0, x1, z0, z0 + th], [x0, x0 + th, z0, z1], [x1 - th, x1, z0, z1]]:
		s.box(Vector3(r[0], y, r[2]), Vector3(r[1], y + h - .1, r[3]), lay, wall, 15)
		s.box(Vector3(r[0] - .05, y + h - .1, r[2] - .05), Vector3(r[1] + .05, y + h, r[3] + .05), tl, trim)

static func _entrance(s: MeshKit, l: CityLayout.Lot) -> void:
	var x := (float((l.rng >> 11) % 100) / 100.0 - 0.5) * (l.w - 6.0)
	var m := Surfaces.id("plaster_white")
	s.box(Vector3(x - .85, 0, -.02), Vector3(x + .85, 2.7, .10), Surfaces.id("concrete"), Color(.5, .5, .5))
	s.box(Vector3(x - .62, .05, .10), Vector3(x + .62, 2.35, .125), m, [Color(.10, .16, .14), Color(.22, .09, .07), Color(.07, .09, .13), Color(.12, .12, .12)][(l.rng >> 12) % 4], 63, .6)
	s.box(Vector3(x + .42, .95, .125), Vector3(x + .47, 1.25, .18), m, Color(.8, .7, .45), 63, .9)
	s.box(Vector3(x - 1.0, 2.75, 0), Vector3(x + 1.0, 2.87, 1.0), m, Color(.2, .2, .21))

## Real opening with glazing for buildings the player can walk into.
static func _shop_front(s: MeshKit, l: CityLayout.Lot, _t: Color) -> void:
	var w := l.w * 0.5
	var c := Color(.16, .17, .18)
	var m := Surfaces.id("plaster_white")
	var dw := Businesses.door_half(l.business)
	var dh := 3.0 if l.business in ["garage", "dealership"] else 2.5
	var fh := l.floor_h
	s.box(Vector3(-w, 0, -.3), Vector3(-w + .5, fh, 0), m, c)
	s.box(Vector3(w - .5, 0, -.3), Vector3(w, fh, 0), m, c)
	s.box(Vector3(-w + .5, dh, -.3), Vector3(w - .5, fh, 0), m, c)
	for sx: float in [-1.0, 1.0]:
		var x0 := minf(sx * dw, sx * (w - .5))
		var x1 := maxf(sx * dw, sx * (w - .5))
		s.box(Vector3(x0, 0, -.25), Vector3(x1, .42, -.02), Surfaces.id("marble"), Color(.35, .36, .38), 63, .5)
		var k := maxi(1, int((x1 - x0) / 2.4))
		for i in k + 1:
			var x := lerpf(x0, x1, float(i) / k)
			s.box(Vector3(x - .04, .42, -.2), Vector3(x + .04, dh, -.08), m, c)

static func _awnings(s: MeshKit, l: CityLayout.Lot) -> void:
	var w := l.w * .5 - .5
	var c := [Color(.33, .07, .06), Color(.06, .18, .14), Color(.08, .12, .22), Color(.55, .42, .22), Color(.22, .22, .23)][(l.rng >> 13) % 5] as Color
	var n := maxi(1, int(l.w / 5.0))
	for i in n:
		var x0 := -w + (2 * w / n) * i + .2
		var x1 := -w + (2 * w / n) * (i + 1) - .2
		var y := l.floor_h - .5
		var lay := Vector2(Surfaces.id("plaster_white"), 0)
		s.quad(Vector3(x0, y - .55, 1.25), Vector3(x1, y - .55, 1.25), Vector3(x1, y, .1), Vector3(x0, y, .1), Vector2.ZERO, Vector2(x1 - x0, 1.4), lay, c)
		s.quad(Vector3(x1, y - .56, 1.25), Vector3(x0, y - .56, 1.25), Vector3(x0, y - .01, .1), Vector3(x1, y - .01, .1), Vector2.ZERO, Vector2(x1 - x0, 1.4), lay, c * .55)
		s.box(Vector3(x0, y - .75, 1.22), Vector3(x1, y - .53, 1.25), lay.x, c * .9)

static func _balconies(s: MeshKit, l: CityLayout.Lot, top: float) -> void:
	var n := maxi(1, roundi(l.w / 3.1))
	var bay := l.w / n
	var m := Surfaces.id("plaster_white")
	for i in n:
		if (l.rng >> (i % 8)) & 1 and n > 2: continue
		var x := -l.w * .5 + bay * (i + .5)
		var y := l.floor_h
		while y < top - 1.0:
			s.box(Vector3(x - 1.25, y + .1, 0), Vector3(x + 1.25, y + .24, 1.15), Surfaces.id("concrete"), Color(.85, .84, .82))
			s.box(Vector3(x - 1.25, y + 1.12, 1.09), Vector3(x + 1.25, y + 1.18, 1.15), m, Color(.10, .10, .11))
			for k in 13:
				var bx := x - 1.23 + k * .205
				s.box(Vector3(bx - .012, y + .24, 1.11), Vector3(bx + .012, y + 1.12, 1.135), m, Color(.10, .10, .11), 15)
			for sx: float in [-1.24, 1.24]:
				s.box(Vector3(x + sx - .02, y + 1.12, 0), Vector3(x + sx + .02, y + 1.18, 1.12), m, Color(.1, .1, .11))
				s.box(Vector3(x + sx - .02, y + .6, 0), Vector3(x + sx + .02, y + .64, 1.12), m, Color(.1, .1, .11))
			y += l.floor_h

static func _fire_escape(s: MeshKit, l: CityLayout.Lot, top: float) -> void:
	var m := Surfaces.id("plaster_white")
	var c := Color(.13, .12, .12)
	var x := l.w * (.22 if (l.rng >> 14) & 1 else -.22)
	var y := l.floor_h
	var flip := 1.0
	while y < top - 1.0:
		s.box(Vector3(x - 1.7, y + .05, .05), Vector3(x + 1.7, y + .10, 1.1), m, c)
		for r: float in [.55, 1.05]: s.box(Vector3(x - 1.7, y + r, 1.06), Vector3(x + 1.7, y + r + .04, 1.1), m, c)
		for k in 6: s.box(Vector3(x - 1.7 + k * .68 - .02, y + .1, 1.06), Vector3(x - 1.7 + k * .68 + .02, y + 1.08, 1.1), m, c, 15)
		if y + l.floor_h < top - 1.0:
			for z: float in [.35, .85]:
				var a := Vector3(x - 1.3 * flip, y + .1, z)
				var b := Vector3(x + 1.3 * flip, y + l.floor_h + .05, z)
				var u := Vector3(0, .14, 0)
				if flip > 0:
					s.quad(a, b, b + u, a + u, Vector2.ZERO, Vector2(4, .1), Vector2(m, 0), c)
					s.quad(b, a, a + u, b + u, Vector2.ZERO, Vector2(4, .1), Vector2(m, 0), c)
				else:
					s.quad(b, a, a + u, b + u, Vector2.ZERO, Vector2(4, .1), Vector2(m, 0), c)
					s.quad(a, b, b + u, a + u, Vector2.ZERO, Vector2(4, .1), Vector2(m, 0), c)
			for k in 11:
				var q := Vector3(x - 1.3 * flip, y + .1, .35).lerp(Vector3(x + 1.3 * flip, y + l.floor_h, .35), (k + .5) / 11.0)
				s.box(q - Vector3(.11, 0, 0), q + Vector3(.11, .03, .5), m, c, 49)
		flip = -flip
		y += l.floor_h

static func _dock_doors(s: MeshKit, l: CityLayout.Lot) -> void:
	if l.business != "": return
	var n := maxi(1, int(l.w / 9.0))
	for i in n:
		var x := -l.w * .5 + l.w / n * (i + .5)
		s.box(Vector3(x - 2.0, 0, 0), Vector3(x + 2.0, 3.6, .07), Surfaces.id("shutter"), [Color(.8, .82, .85), Color(.55, .66, .72), Color(.75, .5, .35)][(l.rng >> 9) % 3], 61)
		s.box(Vector3(x - 2.2, 3.6, 0), Vector3(x + 2.2, 3.85, .5), Surfaces.id("plaster_white"), Color(.3, .3, .32))
		for sx: float in [-2.12, 2.12]: s.box(Vector3(x + sx - .1, 0, 0), Vector3(x + sx + .1, 3.6, .16), Surfaces.id("concrete"), Color(.75, .62, .15))

static func _rooftop(s: MeshKit, l: CityLayout.Lot, b: Array) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = l.rng
	var y: float = b[5]
	var m := Surfaces.id("plaster_white")
	var sx: float = b[1] - b[0] - 3.0
	var sz: float = b[3] - b[2] - 3.0
	var cx: float = (b[0] + b[1]) * .5
	var cz: float = (b[2] + b[3]) * .5
	if sx < 3.0 or sz < 3.0: return
	var hut := Vector3(cx + sx * .2, y, cz - sz * .1)
	s.box(hut - Vector3(1.4, 0, 1.6), hut + Vector3(1.4, 2.6, 1.6), _layer(l), _tint(l), 31)
	for k in r.randi_range(2, 5):
		var p := Vector3(cx + r.randf_range(-.45, .3) * sx, y, cz + r.randf_range(-.4, .4) * sz)
		var q := Vector3(r.randf_range(.5, 1.1), r.randf_range(.7, 1.3), r.randf_range(.5, 1.2))
		s.box(p + Vector3(-q.x, .2, -q.z), p + Vector3(q.x, .2 + q.y, q.z), m, Color(.72, .73, .74), 31)
		s.box(p + Vector3(-q.x * .7, .2 + q.y, -q.z * .7), p + Vector3(q.x * .7, .28 + q.y, q.z * .7), m, Color(.18, .18, .19), 31)
	if l.style.begins_with("brick") and r.randf() < .45:
		# Timber water tank on legs.
		var p := Vector3(cx - sx * .25, y, cz + sz * .2)
		for lx: float in [-.9, .9]:
			for lz: float in [-.9, .9]: s.box(p + Vector3(lx - .07, 0, lz - .07), p + Vector3(lx + .07, 2.0, lz + .07), m, Color(.2, .19, .18))
		_cylinder(s, p + Vector3(0, 2.0, 0), 1.3, 2.4, Surfaces.id("wood"), Color(.6, .5, .42), 12, .8)
	if l.kind == "tower" and l.floors > 20:
		s.box(Vector3(cx - .12, y, cz - .12), Vector3(cx + .12, y + 11, cz + .12), m, Color(.6, .6, .62), 31)

static func _cylinder(s: MeshKit, p: Vector3, rad: float, h: float, layer: int, c: Color, seg := 12, cone := 0.0) -> void:
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var u := Vector3(cos(a1) * rad, 0, sin(a1) * rad)
		var w := Vector3(cos(a0) * rad, 0, sin(a0) * rad)
		s.quad(p + u, p + w, p + w + Vector3(0, h, 0), p + u + Vector3(0, h, 0), Vector2(rad * a1, 0), Vector2(rad * a0, h), Vector2(layer, 0), c)
		s.tri(p + u * 1.05 + Vector3(0, h, 0), p + w * 1.05 + Vector3(0, h, 0), p + Vector3(0, h + cone, 0), Vector2(0, 0), Vector2(.6, 0), Vector2(.3, rad), Vector2(layer, 0), c)

static func _house_front(s: MeshKit, l: CityLayout.Lot) -> void:
	var con := Surfaces.id("concrete")
	var m := Surfaces.id("plaster_white")
	var white := Color(.86, .85, .82)
	var side := 1.0 if (l.rng >> 4) & 1 else -1.0
	var gx := side * (l.w * .5 - 2.0)
	# Garage door, porch with posts, front door and steps.
	s.box(Vector3(gx - 1.45, 0, 0), Vector3(gx + 1.45, 2.25, .06), Surfaces.id("shutter"), white, 61)
	var px := -side * l.w * .12
	s.box(Vector3(px - 1.5, 0, 0), Vector3(px + 1.5, .22, 1.7), con, white)
	s.box(Vector3(px - .9, 0, 1.7), Vector3(px + .9, .11, 2.05), con, white)
	s.box(Vector3(px - 1.6, 2.55, 0), Vector3(px + 1.6, 2.72, 1.8), con, white)
	for sx: float in [-1.4, 1.4]: s.box(Vector3(px + sx - .07, .22, 1.5), Vector3(px + sx + .07, 2.55, 1.64), con, white)
	s.box(Vector3(px - .58, .22, 0), Vector3(px + .58, 2.42, .05), con, white)
	s.box(Vector3(px - .47, .24, .05), Vector3(px + .47, 2.32, .09), m, [Color(.30, .08, .07), Color(.08, .20, .26), Color(.12, .22, .15), Color(.12, .12, .13)][(l.rng >> 8) % 4], 63, .5)
	var ch := Vector3(-side * l.w * .28, l.floors * l.floor_h, -l.d * .68)
	s.box(ch - Vector3(.4, .5, .35), ch + Vector3(.4, l.d * .30 + .5, .35), Surfaces.id("brick_brown"), Color.WHITE, 31)
	# Driveway and path to the pavement.
	s.box(Vector3(gx - 1.6, -.02, 0), Vector3(gx + 1.6, .03, 6.0), Surfaces.id("plaza"), Color(.9, .9, .9), 31)
	s.box(Vector3(px - .7, -.02, 2.0), Vector3(px + .7, .03, 6.0), Surfaces.id("herringbone"), Color(1, 1, 1), 31)

static func boxes_world(l: CityLayout.Lot) -> Array:
	var out := []
	var x := xform(l)
	for b: Array in massing(l):
		var size := Vector3(b[1] - b[0], b[5] - b[4], b[3] - b[2])
		out.append([x * Transform3D(Basis.IDENTITY, Vector3((b[0] + b[1]) * .5, (b[4] + b[5]) * .5, (b[2] + b[3]) * .5)), size])
	return out
