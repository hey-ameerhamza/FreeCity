class_name FX
## Short-lived combat effects: muzzle flash, tracers, dust, sparks, bullet holes, casings.

static var _puff: GradientTexture2D
static var _mats := {}
static var _holes: Array[Node3D] = []

static func _soft() -> GradientTexture2D:
	if _puff == null:
		_puff = GradientTexture2D.new()
		_puff.width = 64
		_puff.height = 64
		_puff.fill = GradientTexture2D.FILL_RADIAL
		_puff.fill_from = Vector2(.5, .5)
		_puff.fill_to = Vector2(1, .5)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0, .35, 1])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, .55), Color(1, 1, 1, 0)])
		_puff.gradient = g
	return _puff

static func _spot(c: Color, glow: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _soft()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if glow:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m

static func _sprite(at: Vector3, size: float, c: Color, glow := false) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	var i := MeshInstance3D.new()
	i.mesh = q
	var m := _spot(c, glow)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	i.material_override = m
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	i.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	World.scene.add_child(i)
	i.global_position = at
	return i

## A cloud that drifts, swells and thins out.
static func puff(at: Vector3, dir: Vector3, size: float, c: Color, life := .7) -> void:
	if World.scene == null: return
	var i := _sprite(at, size, c)
	var t := i.create_tween().set_parallel()
	t.tween_property(i, "global_position", at + dir, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(i, "scale", Vector3.ONE * 3.2, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(i.material_override, "albedo_color:a", 0.0, life)
	t.chain().tween_callback(i.queue_free)

static func shot(from: Vector3, to: Vector3, big: bool) -> void:
	if World.scene == null: return
	var dir := (to - from).normalized()
	for k in 3:
		var f := _sprite(from + dir * (.04 + .07 * k), (.26 - .06 * k) * (1.5 if big else 1.0), Color(1.0, .78 - .1 * k, .42 - .1 * k), true)
		f.create_tween().tween_callback(f.queue_free).set_delay(.045)
	var l := OmniLight3D.new()
	l.light_color = Color(1, .74, .42)
	l.light_energy = 3.5
	l.omni_range = 8.0
	World.scene.add_child(l)
	l.global_position = from + dir * .2
	l.create_tween().tween_callback(l.queue_free).set_delay(.05)
	puff(from + dir * .1, dir * .5 + Vector3.UP * .25, .12, Color(.75, .74, .72, .30), .8)
	var d := from.distance_to(to)
	if d < 6.0: return
	var s := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(.018, .018, minf(7.0, d * .4))
	s.mesh = b
	s.material_override = Mats.plain(Color(1.0, .82, .5), .5, 0.0, 3.0)
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	s.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	World.scene.add_child(s)
	s.look_at_from_position(from + dir * 2.5, to, Vector3.UP if absf(dir.y) < .98 else Vector3.RIGHT)
	var t := s.create_tween()
	t.tween_property(s, "global_position", to - dir * minf(3.0, d * .3), d / 420.0)
	t.tween_callback(s.queue_free)

static func impact(at: Vector3, n: Vector3, metal: bool) -> void:
	if World.scene == null: return
	Sfx.at("ping" if metal else "thud", at, -4, randf_range(.85, 1.2))
	puff(at + n * .03, n * .45 + Vector3.UP * .12, .10, Color(.42, .40, .38, .55) if metal else Color(.66, .62, .56, .75), .75)
	for k in (7 if metal else 4):
		var g := _sprite(at + n * .02, .035 if metal else .03, Color(1, .8, .4) if metal else Color(.4, .37, .33), metal)
		var to := at + (n + Vector3(randf_range(-1, 1), randf_range(-.4, 1), randf_range(-1, 1)) * .8) * randf_range(.2, .7)
		var t := g.create_tween()
		t.tween_property(g, "global_position", to, .12)
		t.tween_property(g, "global_position", to + Vector3(0, -.35, 0), .16)
		t.tween_callback(g.queue_free)
	if metal: return
	var h := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * .10
	h.mesh = q
	if not _mats.has("hole"):
		_mats.hole = _spot(Color(.02, .02, .02, .95), false)
		_mats.hole.render_priority = 1
	h.material_override = _mats.hole
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	h.visibility_range_end = 40.0
	World.scene.add_child(h)
	h.look_at_from_position(at + n * .012, at - n, Vector3.UP if absf(n.y) < .9 else Vector3.RIGHT)
	_holes.append(h)
	if _holes.size() > 40:
		var old: Variant = _holes.pop_front()
		if is_instance_valid(old): old.queue_free()

static func wound(at: Vector3, dir: Vector3) -> void:
	puff(at, dir * .5, .10, Color(.28, .015, .01, .75), .45)
	puff(at, dir * .25 + Vector3.DOWN * .15, .07, Color(.22, .01, .01, .8), .55)

## A spent case: tumbles out, bounces once, lies there for a while.
static func casing(at: Vector3, side: Vector3, big: bool, floor_y: float) -> void:
	if World.scene == null: return
	var c := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = .0055
	m.bottom_radius = .006
	m.height = .055 if big else .020
	m.radial_segments = 8
	c.mesh = m
	c.material_override = Mats.plain(Color(.78, .56, .22), .3, .9)
	c.visibility_range_end = 15.0
	c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	World.scene.add_child(c)
	c.global_position = at
	var a := at + side * randf_range(.5, .8)
	a.y = floor_y + .008
	var b := a + side * .25
	var spin := Vector3(randf_range(6, 14), randf_range(3, 9), PI * .5)
	var t := c.create_tween()
	t.tween_property(c, "global_position", at.lerp(a, .4) + Vector3.UP * .22, .14).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(c, "rotation", spin * .4, .14)
	t.tween_property(c, "global_position", a, .34).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	t.parallel().tween_property(c, "rotation", spin, .34)
	t.tween_callback(func() -> void: Sfx.at("tink", a, -16, randf_range(.9, 1.15)))
	t.tween_property(c, "global_position", a.lerp(b, .5) + Vector3.UP * .06, .09)
	t.tween_property(c, "global_position", b, .10)
	t.tween_interval(12.0)
	t.tween_callback(c.queue_free)
