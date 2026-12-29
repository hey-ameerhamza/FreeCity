class_name Interior
extends Node3D
## A walk-in business. The room is furnished when the player comes near and
## released when they leave, so a whole street of shops costs nothing.

var lot: CityLayout.Lot
var W := 10.0
var D := 12.0
var H := 3.2
var clerk: Human
var built := false
var _k: MeshKit
var _root: Node3D
var _doors: Array[Node3D] = []
var _open := 0.0
var _door_solid: Array[CollisionShape3D] = []
var _body: StaticBody3D
var _rng := RandomNumberGenerator.new()
static var _models := {}

func setup(l: CityLayout.Lot) -> void:
	lot = l
	transform = BuildingBuilder.xform(l)
	W = l.w - .6
	D = minf(l.d - .6, 15.0)
	H = l.floor_h - .3
	if l.business == "apartment":
		W = minf(W, 11.0)
		D = minf(D, 10.0)
	name = "Interior_" + l.title.validate_node_name()

func _ready() -> void:
	_sign()

func _process(dt: float) -> void:
	if Game.player == null: return
	var lp: Vector3 = to_local(Game.player.global_position)
	var d := Vector2(maxf(0, absf(lp.x) - W * .5), maxf(0, maxf(lp.z, -D - lp.z))).length()
	if d < 38.0 and not built: build()
	elif d > 55.0 and built: clear()
	if not built: return
	var inside := absf(lp.x) < W * .5 and lp.z < -.1 and lp.z > -D and lp.y < H + .5
	if inside: Game.indoors = true
	elif Game.indoors and d < 6.0: Game.indoors = false
	var open_now := Businesses.is_open(lot.business, World.hour) or inside
	var want := 1.0 if absf(lp.x) < 2.6 and absf(lp.z) < 2.4 and open_now else 0.0
	if want == 1.0 and _open < .02: Sfx.at("door", global_position, -12.0)
	_open = move_toward(_open, want, dt * 2.4)
	for i in _doors.size():
		_doors[i].position.x = (_doors[i].get_meta("x") as float) + (1.0 if i == 1 else -1.0) * _open * Businesses.door_half(lot.business) * .94
	for s in _door_solid: s.disabled = _open > .4
	if clerk:
		clerk.animate(dt)
		var to := clerk.global_position - Game.player.global_position
		if to.length() < 6.0:
			var face := atan2(to.x, to.z) - global_rotation.y
			clerk.rotation.y = lerp_angle(clerk.rotation.y, face, dt * 3.0)

func _sign() -> void:
	var info: Dictionary = Businesses.TYPES[lot.business]
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(minf(lot.w - 1.2, 1.4 + lot.title.length() * .36), .72, .10)
	board.mesh = bm
	board.material_override = Mats.plain(info.color * .55, .45)
	board.position = Vector3(0, lot.floor_h - .42, .28)
	add_child(board)
	var t := Label3D.new()
	t.text = lot.title
	t.font = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
	t.font_size = 96
	t.pixel_size = .0052
	t.outline_size = 0
	t.shaded = false
	t.modulate = Color(1, .96, .88)
	t.position = board.position + Vector3(0, 0, .06)
	t.visibility_range_end = 90.0
	add_child(t)

# --- Construction helpers ---------------------------------------------------

func _box(c: Vector3, size: Vector3, surf: String, tint := Color.WHITE, solid := false, gloss := 0.0) -> void:
	_k.box(c - size * .5, c + size * .5, Surfaces.id(surf), tint, 63, gloss)
	if solid: _solid(c, size)

func _solid(c: Vector3, size: Vector3) -> CollisionShape3D:
	var s := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	s.shape = b
	s.position = c
	_body.add_child(s)
	return s

func _prop(id: String, at: Vector3, yaw := 0.0, sc := 1.0, solid := Vector3.ZERO) -> Node3D:
	if not _models.has(id): _models[id] = load("res://assets/models/%s/%s.gltf" % [id, id])
	var n: Node3D = _models[id].instantiate()
	n.position = at
	n.rotation.y = yaw
	n.scale = Vector3.ONE * sc
	_root.add_child(n)
	if solid != Vector3.ZERO: _solid(at + Vector3(0, solid.y * .5, 0), solid)
	return n

func _use(at: Vector3, text: String, cb: Callable, r := 1.8) -> Interactable:
	return Interactable.make(_root, at, text, cb, r)

func _seat(at: Vector3, yaw: float) -> void:
	var s := Node3D.new()
	s.position = at
	s.rotation.y = yaw
	_root.add_child(s)
	_use(at + Vector3(0, .3, 0), "Sit down", func() -> void: Game.player.sit(s), 1.25)

func _light(at: Vector3, c := Color(1, .86, .68), e := 1.6, r := 8.0) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = c
	l.light_energy = e
	l.omni_range = r
	l.omni_attenuation = .8
	l.light_specular = .4
	_root.add_child(l)

func _person(id: String, at: Vector3, yaw: float) -> Human:
	var h := Human.new(id)
	h.position = at
	h.rotation.y = yaw
	_root.add_child(h)
	_solid(at + Vector3.UP * .9, Vector3(.5, 1.8, .4))
	return h

func clear() -> void:
	built = false
	clerk = null
	_doors.clear()
	_door_solid.clear()
	_root.queue_free()

func build() -> void:
	built = true
	_rng.seed = lot.rng
	_root = Node3D.new()
	add_child(_root)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_root.add_child(_body)
	_k = MeshKit.new()
	var look: Array = {  # floor, wall, wall tint, ceiling lamp colour
		"supermarket": ["tiles", "plaster_white", Color(.95, .96, .94), Color(.95, .98, 1)], "restaurant": ["wood", "brick_brown", Color(1, .95, .9), Color(1, .74, .46)],
		"cafe": ["wood", "plaster_white", Color(.80, .72, .62), Color(1, .80, .56)], "clothing": ["wood", "plaster_white", Color(.92, .91, .89), Color(1, .95, .88)],
		"office": ["plaster_white", "panel", Color(.9, .92, .95), Color(.92, .97, 1)], "apartment": ["wood", "plaster_white", Color(.86, .83, .77), Color(1, .82, .6)],
		"garage": ["plaster_white", "concrete", Color(.92, .92, .92), Color(.94, .97, 1)], "dealership": ["plaster_white", "plaster_white", Color(.9, .9, .92), Color(.98, .99, 1)]}[lot.business]
	var x := W * .5
	var wl := Vector2(Surfaces.id(look[1]), 0)
	var fl := Vector2(Surfaces.id(look[0]), .55 if look[0] in ["plaster_white", "tiles"] else .15)
	var ft: Color = {"garage": Color(.42, .43, .44), "office": Color(.62, .62, .61), "dealership": Color(.74, .74, .75), "clothing": Color(.85, .82, .78)}.get(lot.business, Color(.9, .9, .9))
	_k.quad(Vector3(-x, .02, 0), Vector3(x, .02, 0), Vector3(x, .02, -D), Vector3(-x, .02, -D), Vector2.ZERO, Vector2(W, D), fl, ft)
	_k.quad(Vector3(-x, H, -D), Vector3(x, H, -D), Vector3(x, H, 0), Vector3(-x, H, 0), Vector2.ZERO, Vector2(W, D), Vector2(Surfaces.id("plaster_white"), 0), Color(.86, .86, .85))
	_k.quad(Vector3(-x, 0, -D), Vector3(x, 0, -D), Vector3(x, H, -D), Vector3(-x, H, -D), Vector2.ZERO, Vector2(W, H), wl, look[2])
	_k.quad(Vector3(-x, 0, 0), Vector3(-x, 0, -D), Vector3(-x, H, -D), Vector3(-x, H, 0), Vector2.ZERO, Vector2(D, H), wl, look[2])
	_k.quad(Vector3(x, 0, -D), Vector3(x, 0, 0), Vector3(x, H, 0), Vector3(x, H, -D), Vector2.ZERO, Vector2(D, H), wl, look[2])
	if D < lot.d - .7: _solid(Vector3(0, H * .5, -D - .1), Vector3(W, H, .2))
	if W < lot.w - 1.0:
		# The room is narrower than the shopfront: side walls, and drawn curtains behind the spare glass.
		var gap := lot.w * .5 - x - .3
		for sx: float in [-1.0, 1.0]:
			_solid(Vector3(sx * (x + .06), H * .5, -D * .5), Vector3(.12, H, D))
			for i in int(gap / .16): _box(Vector3(sx * (x + .08 + i * .16), H * .5, -.42 - .04 * (i % 2)), Vector3(.16, H, .03), "plaster_white", Color(.80, .76, .68) * (1.0 if i % 2 else .86))
	for sx: float in [-1.0, 1.0]: _box(Vector3(sx * (x - .02), .08, -D * .5), Vector3(.04, .14, D), "wood", Color(.35, .3, .26))
	_box(Vector3(0, .08, -D + .02), Vector3(W, .14, .04), "wood", Color(.35, .3, .26))
	# Ceiling fixtures: a grid of panels, a couple of real lights.
	var lamps := MeshKit.new()
	var nx := maxi(1, int(W / 4.0))
	var nz := maxi(1, int(D / 4.0))
	for i in nx:
		for j in nz: lamps.box(Vector3(-x + W * (i + .5) / nx - .6, H - .05, -D * (j + .5) / nz - .15), Vector3(-x + W * (i + .5) / nx + .6, H - .02, -D * (j + .5) / nz + .15), Surfaces.id("plaster_white"), Color.WHITE)
	var lm := ArrayMesh.new()
	lamps.add_to(lm, Mats.plain(look[3], .5, 0.0, 1.6))
	var li := MeshInstance3D.new()
	li.mesh = lm
	li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(li)
	_light(Vector3(-W * .22, H - .5, -D * .28), look[3], 1.5, 9.0)
	_light(Vector3(W * .22, H - .5, -D * .72), look[3], 1.5, 9.0)
	_glazing()
	call("_fit_" + lot.business)
	var m := ArrayMesh.new()
	_k.add_to(m, Mats.indoor)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(mi)

func _glazing() -> void:
	var dw := Businesses.door_half(lot.business)
	var dh := 3.0 if dw > 2 else 2.5
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var q := QuadMesh.new()
		q.size = Vector2(lot.w * .5 - .5 - dw, dh - .42)
		var g := MeshInstance3D.new()
		g.mesh = q
		g.material_override = Mats.glass
		g.position = Vector3(s * (dw + q.size.x * .5), .42 + q.size.y * .5, -.14)
		_root.add_child(g)
		var d := Node3D.new()
		d.position = Vector3(s * dw * .5, 0, -.14)
		d.set_meta("x", s * dw * .5)
		_root.add_child(d)
		var pane := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(dw - .02, dh - .05, .025)
		pane.mesh = bm
		pane.material_override = Mats.glass
		pane.position.y = dh * .5
		d.add_child(pane)
		for e: Array in [[Vector3(0, .1, 0), Vector3(dw, .2, .05)], [Vector3(0, dh - .06, 0), Vector3(dw, .1, .05)], [Vector3(-dw * .5 + .03, dh * .5, 0), Vector3(.05, dh, .05)], [Vector3(dw * .5 - .03, dh * .5, 0), Vector3(.05, dh, .05)], [Vector3(-s * (dw * .5 - .14), 1.1, .05), Vector3(.03, .5, .03)]]:
			var f := MeshInstance3D.new()
			var fb := BoxMesh.new()
			fb.size = e[1]
			f.mesh = fb
			f.position = e[0]
			f.material_override = Mats.plain(Color(.09, .095, .10), .4, .6)
			d.add_child(f)
		_doors.append(d)
	_door_solid.append(_solid(Vector3(0, dh * .5, -.14), Vector3(dw * 2, dh, .08)))
	_use(Vector3(0, 1, .4), "%s, open %02d:00 to %02d:00" % [lot.title, Businesses.TYPES[lot.business].hours[0], Businesses.TYPES[lot.business].hours[1]], Callable(), 1.6).enabled = not Businesses.is_open(lot.business, World.hour)

func _clerk(at: Vector3, yaw: float, who: String, text: String) -> void:
	clerk = _person(who, at, yaw)
	clerk.set_outfit([Color(.9, .95, .9), Color(1, .9, .8), Color(.8, .85, 1)][_rng.randi() % 3])
	_use(at + Basis(Vector3.UP, yaw) * Vector3(0, 1.1, -.75), text, func() -> void: Dialogue.shop(self), 2.0)

func _counter(c: Vector3, size: Vector3, tint := Color(.75, .62, .5)) -> void:
	_box(c + Vector3(0, size.y * .5, 0), size, "wood", tint, true)
	_box(c + Vector3(0, size.y + .025, 0), Vector3(size.x + .08, .05, size.z + .08), "marble", Color(.85, .84, .82), false, .7)

func _goods(c: Vector3, n: int, span: float, r: RandomNumberGenerator) -> void:
	# Packaged goods: small boxes, bottles and cartons in varied brand colours.
	var x := -span * .5
	while x < span * .5 - .1:
		var kind := r.randi() % 3
		var col := Color.from_hsv([.0, .02, .07, .11, .14, .30, .38, .55, .60][r.randi() % 9], r.randf_range(.15, .85), r.randf_range(.45, .9))
		var w := [.07, .11, .16][kind] as float
		var h := [.24, .19, .28][kind] as float
		for j in r.randi_range(2, n):
			if x > span * .5 - .1: break
			for zz: float in [-.10, .06]:
				_k.box(c + Vector3(x, 0, zz - .05), c + Vector3(x + w * .92, h, zz + .07), Surfaces.id("plaster_white"), col, 21)
				_k.box(c + Vector3(x + w * .15, h * .3, zz + .068), c + Vector3(x + w * .78, h * .7, zz + .073), Surfaces.id("plaster_white"), Color(.92, .91, .86), 1)
			x += w
		x += .03

func _aisle(c: Vector3, length: float) -> void:
	_box(c + Vector3(0, .08, 0), Vector3(length, .16, .95), "plaster_white", Color(.35, .36, .38))
	_box(c + Vector3(0, .95, 0), Vector3(length, 1.7, .04), "plaster_white", Color(.8, .8, .8))
	for s: float in [-1.0, 1.0]:
		for y: float in [.18, .62, 1.06, 1.5]:
			_box(c + Vector3(0, y, s * .24), Vector3(length, .03, .44), "plaster_white", Color(.75, .76, .78))
			var sub := MeshKit.new()
			var keep := _k
			_k = sub
			_goods(Vector3.ZERO, 6, length - .1, _rng)
			_k = keep
			var o := _k.v.size()
			for i in sub.v.size():
				var v := sub.v[i]
				var nn := sub.n[i]
				_k.v.append(c + Vector3(v.x * s, v.y + y + .015, v.z * s + s * .24))
				_k.n.append(Vector3(nn.x * s, nn.y, nn.z * s))
			_k.uv.append_array(sub.uv)
			_k.uv2.append_array(sub.uv2)
			_k.col.append_array(sub.col)
			for i in sub.idx: _k.idx.append(o + i)
	_solid(c + Vector3(0, .9, 0), Vector3(length, 1.8, .95))

func _fit_supermarket() -> void:
	var rows := maxi(1, int((D - 6.5) / 2.6))
	var len := W - 5.0
	for i in rows: _aisle(Vector3(-.4, 0, -5.4 - i * 2.6), len)
	# Chilled wall at the back and produce bins by the window.
	for i in int(W / 2.2):
		var cx := -W * .5 + 1.3 + i * 2.2
		_box(Vector3(cx, 1.05, -D + .4), Vector3(2.1, 2.1, .7), "plaster_white", Color(.16, .17, .19), true)
		_box(Vector3(cx, 1.15, -D + .77), Vector3(1.9, 1.7, .03), "plaster_white", Color(.55, .66, .7), false, .9)
	for i in 3:
		var c := Vector3(W * .5 - 1.0, 0, -4.2 - i * 1.9)
		_box(c + Vector3(0, .4, 0), Vector3(1.3, .8, 1.5), "wood", Color(.8, .65, .48), true)
		for a in 26:
			var s := Vector3(_rng.randf_range(-.55, .5), .83, _rng.randf_range(-.65, .6))
			_k.box(c + s, c + s + Vector3(.1, .09, .1), Surfaces.id("plaster_white"), [Color(.75, .1, .06), Color(.85, .45, .05), Color(.3, .5, .1)][i], 31, .5)
	_counter(Vector3(-W * .25, 0, -2.6), Vector3(2.4, .92, .75), Color(.35, .5, .4))
	_prop("CashRegister_01", Vector3(-W * .25 + .6, .97, -2.65), PI, .9)
	_clerk(Vector3(-W * .25, 0, -3.35), PI, "elena", "Talk to the cashier")

func _table(at: Vector3, chairs: int) -> void:
	_prop("round_wooden_table_01", at, 0, .85, Vector3(.8, .75, .8))
	for i in chairs:
		var a := TAU * i / chairs + .4
		var p := at + Vector3(sin(a), 0, cos(a)) * .88
		_chair(p, a)

func _chair(p: Vector3, yaw: float, tint := Color(.30, .22, .16)) -> void:
	# yaw is the direction the backrest faces away from the table.
	var keep := _k.xf
	_k.xf = Transform3D(Basis(Vector3.UP, yaw), p)
	for sx: float in [-.19, .19]:
		for sz: float in [-.18, .18]: _box(Vector3(sx, .22, sz), Vector3(.035, .44, .035), "wood", tint)
		_box(Vector3(sx, .68, .2), Vector3(.035, .5, .03), "wood", tint)
	_box(Vector3(0, .46, 0), Vector3(.44, .04, .42), "wood", tint * 1.25)
	for y: float in [.66, .82]: _box(Vector3(0, y, .2), Vector3(.4, .08, .02), "wood", tint * 1.15)
	_k.xf = keep
	_seat(p + Vector3(0, .50, 0), yaw)

func _fit_restaurant() -> void:
	for ix in int((W - 2.0) / 2.9):
		for iz in 2: _table(Vector3(-W * .5 + 1.8 + ix * 2.9, .02, -3.2 - iz * 3.0), 4 if iz else 2)
	_counter(Vector3(0, 0, -D + 3.4), Vector3(W * .55, 1.05, .6), Color(.42, .26, .18))
	for i in 9: _k.box(Vector3(-2 + i * .45, 1.55, -D + .15), Vector3(-1.92 + i * .45, 1.55 + .28, -D + .23), Surfaces.id("tiles"), Color.from_hsv(_rng.randf(), .5, .3), 63, .8)
	_box(Vector3(0, 1.52, -D + .2), Vector3(W * .6, .04, .3), "wood", Color(.5, .36, .25))
	for i in 2: _prop("electric_stove", Vector3(-1.2 + i * 2.0, .02, -D + .5), 0, 1.0, Vector3(.7, .9, .7))
	for ix in int(W / 3.0): _light(Vector3(-W * .5 + 1.8 + ix * 2.9, 1.9, -3.2), Color(1, .62, .32), .5, 3.0)
	_pictures()
	_clerk(Vector3(0, 0, -D + 2.6), PI, "viktor", "Order something")

func _mirror(c: Vector3) -> void:
	_box(c, Vector3(.05, 2.0, 1.0), "wood", Color(.20, .15, .12))
	var g := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(.07, 1.9, .9)
	g.mesh = b
	g.position = c
	g.material_override = Mats.plain(Color(.62, .66, .68), .08, .9)
	_root.add_child(g)

func _pictures() -> void:
	# Framed prints along the side walls.
	for s: float in [-1.0, 1.0]:
		for i in int(D / 3.2):
			var c := Vector3(s * (W * .5 - .03), 1.7, -1.8 - i * 3.0)
			var tall := _rng.randf_range(.6, 1.0)
			_box(c, Vector3(.04, tall, .8), "wood", Color(.12, .10, .09))
			_box(c - Vector3(s * .022, 0, 0), Vector3(.01, tall - .08, .72), "plaster_white", Color(.92, .90, .85))
			var hue := _rng.randf()
			for j in 3: _box(c - Vector3(s * (.028 + j * .001), (j - 1) * tall * .2, _rng.randf_range(-.1, .1)), Vector3(.004, tall * .16, _rng.randf_range(.2, .45)), "plaster_white", Color.from_hsv(fposmod(hue + j * .09, 1), .5, .6))

func _fit_cafe() -> void:
	_counter(Vector3(W * .18, 0, -D * .55), Vector3(W * .5, 1.05, .65), Color(.30, .36, .32))
	_box(Vector3(W * .18 - 1.1, 1.3, -D * .55), Vector3(.62, .42, .45), "plaster_white", Color(.55, .56, .58), false, .8)
	for i in 4: _prop("croissant", Vector3(W * .18 + .5 + (i % 2) * .22, 1.12, -D * .55 - .1 + (i / 2) * .2), i * 1.1, 1.0)
	_box(Vector3(W * .18, 1.9, -D + .3), Vector3(W * .45, .04, .28), "wood", Color(.6, .45, .32))
	for i in 12: _k.box(Vector3(W * .18 - 1.6 + i * .27, 1.92, -D + .24), Vector3(W * .18 - 1.5 + i * .27, 2.04, -D + .36), Surfaces.id("tiles"), Color(.85, .82, .76), 63, .6)
	# Tables fill the floor either side of a clear path from the door.
	var cols := int((W - 1.4) / 3.0)
	for ix in cols:
		var tx := -W * .5 + .7 + (W - 1.4) * (ix + .5) / cols
		if absf(tx) < 1.9: continue
		for iz in maxi(1, int((D * .55 - 2.6) / 2.7)):
			if absf(tx) + iz * 3.0 < 9.5 + iz * 2.0: _table(Vector3(tx, .02, -2.0 - iz * 2.7), 2 + (ix + iz) % 2)
		_box(Vector3(tx, H - .55, -2.0), Vector3(.02, 1.1, .02), "plaster_white", Color(.08, .08, .08))
		_box(Vector3(tx, H - 1.18, -2.0), Vector3(.30, .18, .30), "plaster_white", Color(.13, .20, .18))
	_pictures()
	_prop("potted_plant_04", Vector3(W * .5 - .6, .02, -.9), 0, 1.6)
	_prop("potted_plant_04", Vector3(-W * .5 + .5, .02, -D + .6), 0, 1.4)
	_clerk(Vector3(W * .18, 0, -D * .55 - .85), PI, "june", "Order something")

func _rack(c: Vector3, length: float) -> void:
	_box(c + Vector3(0, 1.45, 0), Vector3(length, .03, .03), "plaster_white", Color(.2, .2, .2), false, .5)
	for s: float in [-.5, .5]: _box(c + Vector3(s * length, .73, 0), Vector3(.03, 1.45, .4), "plaster_white", Color(.2, .2, .2))
	var hue := _rng.randf()
	var x := -length * .5 + .1
	while x < length * .5 - .1:
		var col := Color.from_hsv(fposmod(hue + _rng.randf_range(-.06, .06), 1), _rng.randf_range(.1, .55), _rng.randf_range(.2, .8))
		_box(c + Vector3(x, 1.02, 0), Vector3(.045, .78, .44), "plaster_white", col)
		x += .085
	_solid(c + Vector3(0, .75, 0), Vector3(length, 1.5, .5))

func _fit_clothing() -> void:
	var cols := maxi(1, int((W * .5 - 1.6) / 3.4))
	for s: float in [-1.0, 1.0]:
		for ix in cols:
			for i in 3: _rack(Vector3(s * (3.2 + ix * 3.4), .02, -3.4 - i * 2.2), 2.3)
	for i in 2:   # folded knitwear on low tables down the middle
		var c := Vector3(0, 0, -4.4 - i * 2.8)
		_counter(c, Vector3(1.5, .70, .9), Color(.72, .60, .46))
		for ix in 4:
			for iy in 4: _box(c + Vector3(-.54 + ix * .36, .79 + iy * .065, 0), Vector3(.29, .055, .38), "plaster_white", Color.from_hsv(fposmod(.06 + ix * .16 + i * .3, 1), .35, .35 + .1 * iy))
	_pictures()
	for s: float in [-1.0, 1.0]:
		var m := _person("dara" if s < 0 else "amara", Vector3(s * (W * .5 - .9), .25, -1.1), PI)
		m.animate(.01)
		_box(Vector3(s * (W * .5 - .9), .13, -1.1), Vector3(1.0, .24, 1.0), "plaster_white", Color(.9, .9, .9))
	_mirror(Vector3(-W * .5 + .05, 1.15, -6.3))
	_use(Vector3(-W * .5 + .7, 1, -6.3), "Change clothes", func() -> void: Dialogue.wardrobe(), 1.8)
	_counter(Vector3(W * .2, 0, -D + 2.4), Vector3(2.4, 1.0, .6), Color(.8, .78, .74))
	_prop("CashRegister_01", Vector3(W * .2 + .6, 1.05, -D + 2.4), PI, .9)
	_clerk(Vector3(W * .2, 0, -D + 1.6), PI, "ines", "Browse the collection")

func _fit_office() -> void:
	_counter(Vector3(0, 0, -4.2), Vector3(3.2, 1.08, .7), Color(.34, .30, .27))
	_prop("classic_laptop", Vector3(.8, 1.13, -4.2), PI, .55)
	for s: float in [-1.0, 1.0]:
		_prop("sofa_02", Vector3(s * (W * .5 - 1.0), .02, -2.6), -s * PI * .5, 1.0, Vector3(.9, .5, 2.0))
		_seat(Vector3(s * (W * .5 - 1.0), .48, -2.6), s * PI * .5)
		_prop("potted_plant_04", Vector3(s * (W * .5 - .6), .02, -.8), 0, 1.6)
	for ix in int((W - 1.5) / 2.6):
		for iz in maxi(1, int((D - 7.5) / 2.8)):
			var c := Vector3(-W * .5 + 1.7 + ix * 2.6, .02, -7.4 - iz * 2.8)
			_prop("metal_office_desk", c, 0, 1.0, Vector3(1.6, .75, .8))
			_box(c + Vector3(0, 1.02, -.15), Vector3(.62, .37, .03), "plaster_white", Color(.05, .06, .08), false, .9)
			_box(c + Vector3(0, .80, -.15), Vector3(.05, .14, .05), "plaster_white", Color(.1, .1, .1))
			_chair(c + Vector3(0, 0, .85), 0, Color(.12, .12, .13))
	_clerk(Vector3(0, 0, -5.0), PI, "kenji", "Talk to reception")

func _fit_apartment() -> void:
	# One open-plan flat: living, kitchen, bed.
	_prop("sofa_02", Vector3(-W * .5 + 1.1, .02, -3.2), PI * .5, 1.0, Vector3(.9, .5, 2.0))
	_seat(Vector3(-W * .5 + 1.15, .48, -3.2), -PI * .5)
	_prop("modern_coffee_table_01", Vector3(-W * .5 + 2.6, .02, -3.2), PI * .5, 1.0, Vector3(.7, .4, 1.1))
	_prop("modern_arm_chair_01", Vector3(-W * .5 + 2.8, .02, -5.3), PI, 1.0, Vector3(.8, .5, .8))
	var tv := MeshInstance3D.new()
	var tm := QuadMesh.new()
	tm.size = Vector2(1.45, .82)
	tv.mesh = tm
	tv.position = Vector3(-W * .5 + 4.3, 1.25, -3.2)
	tv.rotation.y = -PI * .5
	tv.material_override = Mats.plain(Color(.01, .01, .012), .1)
	_root.add_child(tv)
	_box(Vector3(-W * .5 + 4.36, 1.25, -3.2), Vector3(.05, .9, 1.55), "plaster_white", Color(.03, .03, .03), false, .6)
	_box(Vector3(-W * .5 + 4.4, .3, -3.2), Vector3(.4, .55, 1.8), "wood", Color(.55, .4, .3), true)
	_box(Vector3(-W * .5 + 2.6, .03, -3.4), Vector3(2.6, .02, 3.4), "plaster_white", Color(.46, .24, .18))
	_box(Vector3(-W * .5 + 2.6, .035, -3.4), Vector3(2.2, .02, 3.0), "plaster_white", Color(.70, .62, .50))
	_pictures()
	_use(Vector3(-W * .5 + 3.9, 1, -3.2), "Television", func() -> void:
		var on: bool = not tv.get_meta("on", false)
		tv.set_meta("on", on)
		tv.material_override = Mats.plain(Color(.35, .55, .75), .2, 0, 1.4) if on else Mats.plain(Color(.01, .01, .012), .1)
		Sfx.ui("click"))
	_counter(Vector3(W * .5 - 1.8, 0, -D + .5), Vector3(3.2, .92, .65), Color(.42, .48, .46))
	_prop("electric_stove", Vector3(W * .5 - 3.9, .02, -D + .5), 0, 1.0, Vector3(.7, .9, .7))
	_box(Vector3(W * .5 - .6, 1.95, -D + .3), Vector3(1.0, .8, .4), "wood", Color(.6, .5, .4))
	_table(Vector3(W * .5 - 2.2, .02, -D + 3.0), 3)
	var bed := Vector3(-W * .5 + 1.5, 0, -D + 1.5)
	_box(bed + Vector3(0, .22, 0), Vector3(1.7, .3, 2.1), "wood", Color(.4, .28, .2), true)
	_box(bed + Vector3(0, .46, 0), Vector3(1.6, .22, 2.0), "plaster_white", Color(.85, .84, .8))
	_box(bed + Vector3(0, .53, .35), Vector3(1.66, .14, 1.35), "plaster_white", Color(.24, .33, .38))
	for s: float in [-.4, .4]: _box(bed + Vector3(s, .62, -.75), Vector3(.62, .13, .38), "plaster_white", Color(.95, .94, .9))
	_box(bed + Vector3(0, .7, -1.05), Vector3(1.75, 1.0, .08), "wood", Color(.4, .28, .2))
	_use(bed + Vector3(1.1, .8, .2), "Sleep until morning", func() -> void: Dialogue.sleep(), 1.8)
	_prop("side_table_01", bed + Vector3(1.2, .02, -.8))
	_prop("potted_plant_04", Vector3(W * .5 - .6, .02, -1.2), 0, 1.6)
	_mirror(Vector3(W * .5 - .05, 1.15, -3.3))
	_use(Vector3(W * .5 - .7, 1, -3.3), "Wardrobe", func() -> void: Dialogue.wardrobe(), 1.7)

func _fit_garage() -> void:
	_box(Vector3(0, .05, -D * .5), Vector3(3.6, .06, 6.0), "plaster_white", Color(.55, .5, .12))
	for s: float in [-1.0, 1.0]: _box(Vector3(s * 1.9, 1.4, -D * .5), Vector3(.28, 2.8, .35), "plaster_white", Color(.55, .10, .06), true)
	if W > 14.0:   # a second bay with a customer's car up on the lift
		for s: float in [-1.0, 1.0]:
			var b := Vector3(s * W * .33, 0, -D * .52)
			for t: float in [-1.0, 1.0]: _box(b + Vector3(t * 1.35, 1.4, 0), Vector3(.24, 2.8, .32), "plaster_white", Color(.10, .22, .42), true)
			for t: float in [-1.0, 1.0]: _box(b + Vector3(t * .75, .86, 0), Vector3(1.0, .08, .14), "plaster_white", Color(.12, .12, .13))
			var car := Vehicle.make_visual("hatch" if s < 0 else "pickup", Businesses.PAINTS.values()[3 if s < 0 else 6])
			(car[0] as Node3D).position = b + Vector3(0, .72, 0)
			_root.add_child(car[0])
			_solid(b + Vector3(0, 1.4, 0), Vector3(1.9, 1.3, 4.4))
			for j in 5: _box(b + Vector3(2.1, .22 + j * .17, 2.0), Vector3(.7, .155, .48), "plaster_white", Color(.62, .07, .05) if j < 4 else Color(.1, .1, .1), false, .6)
			_solid(b + Vector3(2.1, .5, 2.0), Vector3(.7, 1.0, .5))
	for i in 3: _prop("old_tyre", Vector3(W * .5 - .8, .05 + i * .0, -2.0 - i * .9), i, 1.2)
	_counter(Vector3(-W * .5 + .55, 0, -D * .6), Vector3(.75, .95, 4.0), Color(.4, .42, .45))
	_prop("steel_frame_shelves_01", Vector3(W * .5 - .5, .02, -D * .6), -PI * .5, 1.0, Vector3(.6, 1.8, 1.2))
	for i in 7: _box(Vector3(-W * .5 + .06, 1.6 + (i % 2) * .25, -D * .6 - 1.5 + i * .5), Vector3(.03, .32, .06), "plaster_white", Color(.5, .5, .52), false, .6)
	_clerk(Vector3(-W * .5 + 1.6, 0, -3.0), PI, "tomas", "Talk to the mechanic")
	_use(Vector3(0, 1, -D * .5 + 3.3), "Vehicle workshop", func() -> void: Dialogue.workshop(), 3.0)

func _fit_dealership() -> void:
	var i := 0
	for m: String in ["coupe", "suv", "hatch", "sedan"]:
		var c := Vector3(-W * .5 + W * (.27 if i % 2 == 0 else .73), .16, -4.0 - (i / 2) * 5.8)
		i += 1
		if -c.z + 2.4 > D: break
		_box(c - Vector3(0, .07, 0), Vector3(W * .40, .14, 5.0), "plaster_white", Color(.24, .25, .27), false, .4)
		var v := Vehicle.make_visual(m, Businesses.PAINTS.values()[(i * 3) % 8])
		(v[0] as Node3D).position = c
		(v[0] as Node3D).rotation.y = PI + (.35 if i % 2 else -.35)
		_root.add_child(v[0])
		_solid(c + Vector3(0, .7, 0), Vector3(2.2, 1.4, 4.4))
		_use(c + Vector3(1.6 if i % 2 else -1.6, .9, 0), Businesses.VEHICLES[m].name, func() -> void: Dialogue.dealer(m), 2.4)
	_counter(Vector3(0, 0, -D + 1.8), Vector3(2.6, 1.0, .7), Color(.2, .22, .25))
	_clerk(Vector3(0, 0, -D + 1.0), PI, "walter", "Talk to sales")
