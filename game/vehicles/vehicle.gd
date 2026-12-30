class_name Vehicle
extends RigidBody3D
## Raycast-suspension car. Nose is -Z. Tyres are friction-circle limited, the
## engine drives through an automatic gearbox, and mass transfer is physical.

signal impact(strength: float)
const GEARS := [3.6, 2.15, 1.45, 1.07, .82, .68]
static var _scenes := {}
static var _specs := {}

var model := "sedan"
var spec: Dictionary
var paint := Color(.48, .50, .52)
var throttle := 0.0
var brake := 0.0
var steer_in := 0.0
var handbrake := false
var lights := false
var health := 100.0
var driver: Node = null
var owned_id := ""
var gear := 0
var rpm := 900.0
var steer := 0.0
var remote := false            ## transform comes from the network
var upgrades := {"engine": 0, "brakes": 0, "tyres": 0}
var body: Node3D
var wheel_nodes: Array[Node3D] = []
var _spin := [0.0, 0.0, 0.0, 0.0]
var _comp := [0.0, 0.0, 0.0, 0.0]
var _was := [0.0, 0.0, 0.0, 0.0]
var _rate := [0.0, 0.0, 0.0, 0.0]
var _load := [0.0, 0.0, 0.0, 0.0]
var slip := 0.0
var grounded := 0
var _mounts: Array[Vector3] = []
var _head: Array[SpotLight3D] = []
var _mats := {}
var _steering: Node3D
var _steer_rest := Basis.IDENTITY
var wheel_angle := 0.0         ## steering wheel, radians
var door := 0.0                ## 0 shut, 1 open
var door_to := 0.0
var _door: Node3D
var _shell: Node3D
var _shell_open: Node3D
var _seen := [0.0, 0.0, 0.0, 0.0]   ## wheel angles as drawn
var _blur: Array[MeshInstance3D] = []
var _g := Vector2.ZERO
var _contact: Contact
var _dash: Dashboard
var _prev_v := Vector3.ZERO
var _engine: AudioStreamPlayer3D
var _tyres: AudioStreamPlayer3D
var horn: AudioStreamPlayer3D

## Wheels turning faster than the eye (or the frame rate) can follow: draw no more
## than part of a spoke gap per frame, so they never seem to run backwards, and
## fade in a blurred disc.
static func seen_step(rate: float, dt: float, spokes: int) -> float:
	var cap := TAU / spokes * .38
	return clampf(rate * dt, -cap, cap)

static func blur_amount(rate: float, spokes: int) -> float:
	return smoothstep(.35, 1.1, absf(rate) / 60.0 / (TAU / spokes))

static var _blur_tex: GradientTexture2D
static func blur_disc(wheel: Node3D, r: float) -> MeshInstance3D:
	if _blur_tex == null:
		_blur_tex = GradientTexture2D.new()
		_blur_tex.width = 128
		_blur_tex.height = 128
		_blur_tex.fill = GradientTexture2D.FILL_RADIAL
		_blur_tex.fill_from = Vector2(.5, .5)
		_blur_tex.fill_to = Vector2(1, .5)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0, .13, .17, .5, .86, .93, .97])
		g.colors = PackedColorArray([Color(.5, .5, .52, 1), Color(.46, .46, .48, 1), Color(.27, .27, .28, .92), Color(.20, .20, .21, .85), Color(.17, .17, .18, .86), Color(.48, .48, .5, 1), Color(.4, .4, .4, 0)])
		_blur_tex.gradient = g
	var m := StandardMaterial3D.new()
	m.albedo_texture = _blur_tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = .45
	m.metallic = .4
	var q := QuadMesh.new()
	q.size = Vector2(r, r) * 1.40
	var d := MeshInstance3D.new()
	d.mesh = q
	d.material_override = m
	d.position.z = .118
	d.visible = false
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wheel.add_child(d)
	return d

static func spec_of(m: String) -> Dictionary:
	if not _specs.has(m):
		_specs[m] = JSON.parse_string(FileAccess.get_file_as_string("res://assets/vehicles/%s.json" % m))
	return _specs[m]

static func make_visual(m: String, color: Color, with_door := false) -> Array:
	## Returns [root, {paint, headlight, taillight materials}].
	if not _scenes.has(m): _scenes[m] = load("res://assets/vehicles/%s.glb" % m)
	var root: Node3D = _scenes[m].instantiate()
	if not with_door:
		for n: String in ["BodyOpen", "DoorL"]: root.find_child(n, true, false).free()
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			var n := src.resource_name
			if n in ["paint", "headlight", "taillight"]:
				if not mats.has(n):
					var c := src.duplicate() as StandardMaterial3D
					if n == "paint":
						c.albedo_color = color
						c.metallic = .45
						c.roughness = .26
						c.clearcoat_enabled = true
						c.clearcoat = .8
						c.clearcoat_roughness = .06
						# Body panels are single skins: paint outside, dark trim inside.
						c.cull_mode = BaseMaterial3D.CULL_BACK
						c.next_pass = _liner()
					else:
						c.emission_enabled = true
						c.emission = Color(1, .95, .84) if n == "headlight" else Color(1, .03, .02)
						c.emission_energy_multiplier = 0.0
					mats[n] = c
				mi.set_surface_override_material(i, mats[n])
			elif n == "glass":
				mi.set_surface_override_material(i, _glass(src))
	return [root, mats]

static var _liner_mat: StandardMaterial3D
static func _liner() -> StandardMaterial3D:
	if _liner_mat == null:
		_liner_mat = StandardMaterial3D.new()
		_liner_mat.albedo_color = Color(.075, .072, .068)
		_liner_mat.roughness = .95
		_liner_mat.metallic_specular = .15
		_liner_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	return _liner_mat

static var _glass_mat: StandardMaterial3D
static func _glass(src: BaseMaterial3D) -> StandardMaterial3D:
	if _glass_mat == null:
		_glass_mat = src.duplicate()
		_glass_mat.albedo_color = Color(.02, .03, .035, .42)
		_glass_mat.metallic_specular = .9
		_glass_mat.roughness = .03
		_glass_mat.cull_mode = BaseMaterial3D.CULL_BACK   # clear view from the seats
	return _glass_mat

func setup(m: String, color: Color) -> Vehicle:
	model = m
	paint = color
	spec = spec_of(m)
	return self

func _ready() -> void:
	add_to_group("vehicles")
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	mass = spec.mass
	can_sleep = true
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = .25
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, spec.radius + .10, -.05)
	var wd: float = spec.width
	var ln: float = spec.length
	var h: float = spec.height
	inertia = Vector3((h * h + ln * ln), (wd * wd + ln * ln), (wd * wd + h * h) * 1.25) * mass / 12.0
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = .25
	physics_material_override.bounce = .05
	_col(Vector3(wd, spec.belt - spec.radius * .75, ln - .1), Vector3(0, (spec.belt + spec.radius * .75) * .5, 0))
	_col(Vector3(wd * .74, h - spec.belt, ln * .42), Vector3(0, (h + spec.belt) * .5, ln * .06))
	var v := make_visual(model, paint, true)
	body = v[0]
	_mats = v[1]
	add_child(body)
	for t: String in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var n := body.find_child(t, true, false) as Node3D
		var hold := Node3D.new()
		add_child(hold)
		var x := _rel(n)
		hold.position = x.origin
		n.get_parent().remove_child(n)
		hold.add_child(n)
		n.owner = null
		n.transform = Transform3D(x.basis, Vector3.ZERO)
		# Drawn every frame from the physics state, so keep the engine's own
		# tick interpolation away from them.
		hold.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		wheel_nodes.append(hold)
		_blur.append(blur_disc(n, spec.radius))
		_mounts.append(x.origin)
	_contact = Contact.under(self, wd * .92, ln * .94, .86, .42)
	_steering = body.find_child("SteeringWheel", true, false)
	if _steering:
		_steer_rest = _steering.transform.basis
		_steering.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_shell = body.find_child("Body", true, false)
	_shell_open = body.find_child("BodyOpen", true, false)
	_door = body.find_child("DoorL", true, false)
	_door.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_shell_open.visible = false
	_door.visible = false
	for s: float in [-1.0, 1.0]:
		var l := SpotLight3D.new()
		l.position = Vector3(s * wd * .36, spec.belt * .72, -ln * .5 + .05)
		l.rotation.x = -.09
		l.spot_range = 42.0
		l.spot_angle = 32.0
		l.light_energy = 9.0
		l.light_color = Color(1, .95, .85)
		l.visible = false
		add_child(l)
		_head.append(l)
	_engine = _snd("engine", -9.0, 28.0)
	_tyres = _snd("skid", -60.0, 30.0)
	horn = _snd("horn", -2.0, 60.0)
	body_entered.connect(func(_n: Node) -> void:
		var hit := (_prev_v - linear_velocity).length()
		if hit > 2.5:
			health = maxf(0, health - (hit - 2.5) * 3.2)
			impact.emit(hit)
			Sfx.at("crash", global_position, clampf(-16 + hit * 1.6, -16, 2)))

func _snd(n: String, db: float, dist: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = Sfx.get_stream(n)
	a.volume_db = db
	a.unit_size = 5.0
	a.max_distance = dist * 2.0
	a.bus = "Effects"
	a.position.y = .8
	add_child(a)
	return a

func _rel(n: Node3D) -> Transform3D:
	var x := Transform3D.IDENTITY
	var q: Node = n
	while q != body and q is Node3D:
		x = (q as Node3D).transform * x
		q = q.get_parent()
	return body.transform * x

func _col(size: Vector3, at: Vector3) -> void:
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	c.shape = b
	c.position = at
	add_child(c)

func set_paint(c: Color) -> void:
	paint = c
	if _mats.has("paint"): _mats.paint.albedo_color = c

func kmh() -> float:
	return linear_velocity.length() * 3.6

func forward_speed() -> float:
	return -global_basis.z.dot(linear_velocity)

func _physics_process(dt: float) -> void:
	if remote: return
	_prev_v = linear_velocity
	var occupied := driver != null
	if occupied: sleeping = false
	elif sleeping: return
	var fwd := forward_speed()
	var top_steer := lerpf(.62, .10, clampf(absf(fwd) / 38.0, 0, 1))
	steer = move_toward(steer, steer_in * top_steer, dt * lerpf(2.6, .9, clampf(absf(fwd) / 30.0, 0, 1)))
	var space := get_world_3d().direct_space_state
	var share := mass / 4.0
	var rest := .30
	var k := share * 88.0           # natural frequency about 1.5 Hz
	var c := share * 9.5
	grounded = 0
	slip = 0.0
	var want_rev := brake > 0.0 and fwd < 1.0 and throttle <= 0.0
	var drive := _drive_force(fwd, dt, want_rev)
	var braking := 0.0 if want_rev else brake
	if throttle > 0.0 and fwd < -1.0: braking = throttle
	var r: float = spec.radius
	for i in 4:
		var top := global_transform * (_mounts[i] + Vector3(0, rest, 0))
		var up := global_basis.y
		var q := PhysicsRayQueryParameters3D.create(top, top - up * (rest * 2.0 + r), 1 | 4, [get_rid()])
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			_comp[i] = lerpf(_comp[i], -.12, .2)
			_load[i] = 0.0
			_spin[i] += fwd / r * dt
			continue
		grounded += 1
		var d: float = top.distance_to(hit.position) - r
		var comp := rest - d
		var at: Vector3 = hit.position - global_position
		var v := linear_velocity + angular_velocity.cross(at - global_basis * center_of_mass)
		var fz := maxf(0.0, k * (comp + share * 9.8 / k) - c * v.dot(up))
		# Anti-roll: share load with the wheel across the axle.
		fz = maxf(0.0, fz + (comp - _comp[i ^ 1]) * k * .45)
		_comp[i] = comp
		_load[i] = fz
		apply_force(hit.normal * fz, at)
		var ang := steer if i < 2 else 0.0
		var dir := (-global_basis.z).rotated(up, ang).slide(hit.normal).normalized()
		var lat := dir.cross(hit.normal).normalized()
		var vf := v.dot(dir)
		var vl := v.dot(lat)
		var mu: float = (1.02 + .08 * upgrades.tyres) * (1.0 - .24 * World.wetness)
		if i >= 2 and handbrake: mu *= .55
		var cap: float = mu * fz
		var fx := drive * (.5 if i >= 2 else 0.0) if model in ["coupe", "pickup", "van"] else drive * (.5 if i < 2 else 0.0)
		var bf: float = braking * cap * (1.0 + .08 * upgrades.brakes) * (1.0 if i < 2 else .72)
		if handbrake and i >= 2: bf = cap
		if not occupied: bf = cap * .8
		if bf > 0.0: fx += -signf(vf) * minf(bf, absf(vf) * share / dt * .6)
		fx -= vf * share * .012
		var fy := -vl * share / dt * .32
		var tot := Vector2(fx, fy).length()
		if tot > cap and tot > 0.0:
			slip = maxf(slip, clampf((tot - cap) / maxf(cap, 1.0) * .5, 0, 1) * clampf(absf(vl) * .45 + (1.0 if handbrake and absf(vf) > 4 else 0.0), 0, 1))
			fx *= cap / tot
			fy *= cap / tot
		# Force enters slightly above the contact patch, which keeps roll believable.
		apply_force(dir * fx + lat * fy, at + up * .16)
		_spin[i] += (0.0 if handbrake and i >= 2 else vf) / r * dt
	var v2 := linear_velocity.length()
	apply_central_force(-linear_velocity * v2 * .42)
	if grounded >= 3: apply_central_force(-global_basis.y * v2 * v2 * (.9 if model == "coupe" else .35))

func _drive_force(fwd: float, dt: float, rev: bool) -> float:
	var alive := health > 0.0 and driver != null
	var r: float = spec.radius
	var final := 3.7
	var red := 6500.0
	var g: float = GEARS[gear]
	var wheel_rpm := absf(fwd) / (TAU * r) * 60.0
	var target := clampf(wheel_rpm * g * final, 900.0, red)
	rpm = lerpf(rpm, target + (throttle * 500.0 if absf(fwd) < 2 else 0.0), 1.0 - exp(-dt * 12.0))
	if rpm > red * .90 and gear < GEARS.size() - 1: gear += 1
	elif gear > 0 and wheel_rpm * GEARS[gear - 1] * final < red * .62: gear -= 1
	if not alive: return 0.0
	var pw: float = spec.power_kw * 1000.0 * (1.0 + .12 * upgrades.engine) * (.45 + .55 * clampf(health / 40.0, 0, 1))
	var curve := .55 + .45 * sin(clampf(rpm / red, 0, 1) * PI * .72)
	if rev: return -minf(pw / 3.0, 5200.0) * brake if fwd > -9.0 else 0.0
	return throttle * minf(pw * curve / maxf(absf(fwd), 4.0), pw / 13.5 + 2600.0)

func _process(dt: float) -> void:
	var fwd := forward_speed()
	var spokes := int(spec.spokes)
	for i in 4:
		if remote: _spin[i] += fwd / spec.radius * dt
		var n := wheel_nodes[i]
		n.position.y = lerpf(n.position.y, _mounts[i].y + clampf(_comp[i], -.14, .12), 1.0 - exp(-dt * 24.0))
		var rate: float = (_spin[i] - _was[i]) / maxf(dt, .001)
		_was[i] = _spin[i]
		_rate[i] = lerpf(_rate[i], rate, 1.0 - exp(-dt * 14.0))
		_seen[i] = fposmod(_seen[i] + seen_step(_rate[i], dt, spokes), TAU)
		# The inside front wheel turns more sharply than the outside one.
		var turn := 0.0
		if i < 2 and absf(steer) > .002:
			var r := float(spec.wheelbase) / tan(steer)
			turn = atan(float(spec.wheelbase) / (r - float(spec.track) * .5 * (1.0 if i == 0 else -1.0)))
		n.basis = Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, -_seen[i])
		var b := blur_amount(_rate[i], spokes)
		_blur[i].visible = b > .02
		if b > .02: (_blur[i].material_override as StandardMaterial3D).albedo_color.a = b
	# Quick near the centre and well past half a turn at full lock, like a real rack.
	wheel_angle = lerpf(wheel_angle, steer * 6.2, 1.0 - exp(-dt * 16.0))
	# The column axis is the wheel's own X and points at the dashboard.
	if _steering: _steering.transform.basis = _steer_rest * Basis(Vector3.LEFT, wheel_angle)
	if door != door_to or _door.visible:
		door = move_toward(door, door_to, dt * 2.9)
		var ajar := door > .001
		_door.visible = ajar
		_shell_open.visible = ajar
		_shell.visible = not ajar
		_door.rotation.y = -1.12 * smoothstep(0.0, 1.0, door)
	_contact.visible = grounded >= 2 or remote or sleeping
	if driver is Player: _feel(dt)
	var on := lights and health > 0
	for l in _head: l.visible = on and driver != null
	if _mats.has("headlight"): _mats.headlight.emission_energy_multiplier = 5.0 if on else 0.0
	if _mats.has("taillight"): _mats.taillight.emission_energy_multiplier = 3.5 if brake > .05 and driver else (1.0 if on else 0.0)
	if driver:
		if not _engine.playing: _engine.play()
		_engine.pitch_scale = lerpf(_engine.pitch_scale, clampf(rpm / 2300.0, .35, 3.0), .2)
		_engine.volume_db = lerpf(-15.0, -6.0, throttle)
	elif _engine.playing: _engine.stop()
	if slip > .08:
		if not _tyres.playing: _tyres.play()
		_tyres.volume_db = linear_to_db(slip) - 8.0
	elif _tyres.playing: _tyres.stop()

## What the driver's body feels: smoothed cornering and braking, in g.
func _feel(dt: float) -> void:
	var a := global_basis.inverse() * ((linear_velocity - _feel_v) / maxf(dt, .004)) / 9.8
	_feel_v = linear_velocity
	_g = _g.lerp(Vector2(clampf(a.x, -1.2, 1.2), clampf(a.z, -1.2, 1.2)), 1.0 - exp(-dt * 5.0))

var _feel_v := Vector3.ZERO

func pose_driver(h: Human) -> void:
	h.wheel = _steering
	h.wheel_base = self
	h.wheel_angle = wheel_angle
	h.steer = clampf(steer * 2.0, -1, 1)
	h.pedal = throttle - brake
	h.body_sway = _g * Vector2(.16, .12)

## Instruments only exist while someone is looking at them.
func show_dash(on: bool) -> void:
	if on and _dash == null:
		_dash = Dashboard.new().setup(self)
		add_child(_dash)
	elif not on and _dash:
		_dash.queue_free()
		_dash = null

## Metres from a point to the outside of the car.
func distance_to(p: Vector3) -> float: return Vehicle.box_distance(global_transform, spec, p)

static func box_distance(x: Transform3D, sp: Dictionary, p: Vector3) -> float:
	var l := x.affine_inverse() * p
	return Vector2(maxf(0, absf(l.x) - float(sp.width) * .5), maxf(0, absf(l.z) - float(sp.length) * .5)).length()

## Standing spot beside the driver's door.
func door_spot() -> Vector3: return Vector3(-float(spec.width) * .5 - .42, 0, seat().z + .12)

func eye() -> Vector3: return Vector3(spec.eye[0], float(spec.eye[1]) - (.05 if float(spec.height) < 1.6 else .015), float(spec.eye[2]) - .13)
func seat() -> Vector3: return Vector3(spec.seat[0], spec.seat[1], spec.seat[2])

func righten() -> void:
	var f := -global_basis.z
	f.y = 0
	global_transform = Transform3D(Basis.looking_at(f.normalized() if f.length() > .1 else Vector3.FORWARD), global_position + Vector3.UP * 1.0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func save_state() -> Dictionary:
	return {"model": model, "paint": paint.to_html(false), "health": health, "upgrades": upgrades, "id": owned_id}
