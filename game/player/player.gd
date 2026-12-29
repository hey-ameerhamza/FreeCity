class_name Player
extends CharacterBody3D
## Local player: movement, cameras, driving, sitting and interaction.

signal vehicle_changed(v: Vehicle)
const WALK := 1.75
const JOG := 3.9
const SPRINT := 6.1
var human: Human
var cam := Camera3D.new()
var vehicle: Vehicle = null
var first_person := false
var health := 100.0
var stamina := 100.0
var focus: Interactable = null
var seated: Node3D = null
var near_vehicle: Vehicle = null
var yaw := 0.0
var pitch := -.12
var torch := SpotLight3D.new()
var test_input := {}            ## automated tests drive the player through this
var _dist := 3.6
var _air := 0.0
var _step := 0.0
var _look_idle := 0.0
var _shake := 0.0
var _scan := 0.0
var _last := Vector3.ZERO
var _cam_pos := Vector3.ZERO

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = .35
	floor_max_angle = deg_to_rad(50)
	var c := CollisionShape3D.new()
	c.shape = CapsuleShape3D.new()
	c.shape.radius = .28
	c.shape.height = 1.75
	c.position.y = .875
	add_child(c)
	human = Human.new(Game.p.character)
	add_child(human)
	human.set_outfit(Human.OUTFITS.get(Game.p.outfit, Color.WHITE))
	health = Game.p.health
	cam.far = 2600.0
	cam.near = .06
	cam.top_level = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	cam.make_current()
	torch.light_energy = 5.0
	torch.spot_range = 22.0
	torch.spot_angle = 27.0
	torch.visible = false
	cam.add_child(torch)
	_last = global_position

func locked() -> bool: return Game.ui_open > 0

func _axis(a: String, b: String) -> float:
	if test_input.has(a) or test_input.has(b): return float(test_input.get(b, 0.0)) - float(test_input.get(a, 0.0))
	return 0.0 if locked() else Input.get_axis(a, b)

func _held(a: String) -> bool:
	if test_input.has(a): return test_input[a] > 0.0
	return not locked() and Input.is_action_pressed(a)

func _unhandled_input(e: InputEvent) -> void:
	if locked(): return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s: float = lerpf(.0008, .0055, Settings.data.game.sensitivity)
		yaw -= e.relative.x * s
		pitch = clampf(pitch - e.relative.y * s * (-1.0 if Settings.data.game.invert_y else 1.0), -1.25, 1.1)
		_look_idle = 0.0
	elif e.is_action_pressed("camera"): toggle_camera()
	elif e.is_action_pressed("interact"): interact()
	elif e.is_action_pressed("vehicle"): use_vehicle()
	elif e.is_action_pressed("torch") and Game.count("torch") > 0:
		torch.visible = not torch.visible
		Sfx.ui("click")
	elif vehicle:
		if e.is_action_pressed("headlights"): vehicle.lights = not vehicle.lights
		elif e.is_action_pressed("horn"): vehicle.horn.play()
		elif e.is_action_pressed("reset_vehicle") and vehicle.kmh() < 8: vehicle.righten()

func toggle_camera() -> void:
	first_person = not first_person
	_apply_view()

func _apply_view() -> void:
	human.set_head_visible(not first_person)

func interact() -> void:
	if seated: stand()
	elif focus and is_instance_valid(focus) and focus.enabled and focus.action.is_valid(): focus.action.call()

func use_vehicle() -> void:
	if vehicle: leave_vehicle()
	elif near_vehicle and is_instance_valid(near_vehicle): enter_vehicle(near_vehicle)

func enter_vehicle(v: Vehicle) -> bool:
	if v.driver != null or seated: return false
	if v.owned_id == "locked":
		Game.toast.emit("Locked", "This car belongs to someone else.", "warn")
		return false
	vehicle = v
	v.driver = self
	v.sleeping = false
	v.lights = World.night > .4

	collision_layer = 0
	human.mode = Human.Mode.DRIVE
	yaw = v.global_rotation.y
	pitch = -.14
	Sfx.at("door", v.global_position, -4)
	if not v.impact.is_connected(_on_impact): v.impact.connect(_on_impact)
	vehicle_changed.emit(v)
	return true

func _on_impact(s: float) -> void:
	if vehicle == null: return   # a parked car being hit is not our problem
	_shake = clampf(s * .02, 0, .35)
	if s > 9.0: hurt((s - 9.0) * 2.5)

func leave_vehicle() -> void:
	if vehicle == null: return
	var v := vehicle
	if v.kmh() > 25.0:
		Game.toast.emit("Slow down", "You can't step out at this speed.", "warn")
		return
	var side: Vector3 = v.global_transform * Vector3(-v.spec.width * .5 - .55, .1, v.seat().z)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = SphereShape3D.new()
	q.shape.radius = .3
	q.transform.origin = side + Vector3.UP * .9
	q.collision_mask = 1 | 4
	if get_world_3d().direct_space_state.intersect_shape(q, 1).size() > 0:
		side = v.global_transform * Vector3(v.spec.width * .5 + .55, .1, v.seat().z)
	v.driver = null
	v.throttle = 0
	v.brake = 0
	v.steer_in = 0
	v.handbrake = false
	vehicle = null
	collision_layer = 2
	global_position = side
	velocity = Vector3.ZERO
	human.rotation = Vector3(0, v.global_rotation.y, 0)
	human.position = Vector3.ZERO
	human.mode = Human.Mode.MOVE
	reset_physics_interpolation()
	Sfx.at("door", v.global_position, -4)
	vehicle_changed.emit(null)

func sit(spot: Node3D) -> void:
	seated = spot
	velocity = Vector3.ZERO
	human.mode = Human.Mode.SIT
	global_position = spot.global_position
	human.rotation.y = spot.global_rotation.y
	yaw = spot.global_rotation.y
	reset_physics_interpolation()

func stand() -> void:
	if seated == null: return
	global_position = seated.global_position - Basis(Vector3.UP, human.rotation.y).z * .65 + Vector3.UP * .05
	seated = null
	human.mode = Human.Mode.MOVE
	reset_physics_interpolation()

func hurt(n: float) -> void:
	health = maxf(0, health - n)
	Game.p.health = health
	if health <= 0.0: _collapse()

func _collapse() -> void:
	if vehicle:
		vehicle.linear_velocity = Vector3.ZERO
		leave_vehicle()
	var fee := mini(120, int(Game.p.cash))
	if fee > 0: Game.earn(-fee)
	Game.toast.emit("You blacked out", "Paramedics patched you up for $%d." % fee, "warn")
	health = 100.0
	Game.p.health = 100.0
	var home: CityLayout.Lot = CityLayout.shared().businesses[0]
	var at := home.to_world(0, 4.2)
	teleport(Vector3(at.x, .3, at.y))
	yaw = home.yaw + PI * .5

func teleport(at: Vector3) -> void:
	Game.indoors = false   # the room we land in, if any, sets it again
	seated = null
	global_position = at
	velocity = Vector3.ZERO
	reset_physics_interpolation()

func _physics_process(dt: float) -> void:
	if vehicle:
		_drive(dt)
		return
	if seated: return
	var x := _axis("move_left", "move_right")
	var z := _axis("move_forward", "move_back")
	var wish := Vector2(x, z).limit_length(1.0)
	var dir := Basis(Vector3.UP, yaw) * Vector3(wish.x, 0, wish.y)
	var sprinting := _held("sprint") and stamina > 1.0 and wish.length() > .1
	var top := SPRINT if sprinting else (WALK if Game.indoors else JOG)
	stamina = clampf(stamina + dt * (-7.0 if sprinting else 11.0), 0, 100)
	var flat := Vector3(velocity.x, 0, velocity.z)
	flat = flat.lerp(dir * top, 1.0 - exp(-dt * (10.0 if is_on_floor() else 1.6)))
	velocity.x = flat.x
	velocity.z = flat.z
	if is_on_floor():
		if _air > .25: Sfx.at("step", global_position, 0, .7)
		_air = 0.0
		if _held("jump") and not Game.indoors: velocity.y = 4.3
	else:
		_air += dt
		velocity.y -= 12.5 * dt
	var want := velocity
	move_and_slide()
	_climb(want, dt)
	if flat.length() > .3:
		human.rotation.y = lerp_angle(human.rotation.y, atan2(-flat.x, -flat.z), 1.0 - exp(-dt * 11.0))
	elif first_person: human.rotation.y = lerp_angle(human.rotation.y, yaw, 1.0 - exp(-dt * 8.0))
	human.mode = Human.Mode.FALL if _air > .35 else Human.Mode.MOVE
	human.speed = flat.length()
	Game.p.stats.walked += flat.length() * dt
	_step += flat.length() * dt
	if _step > (1.5 if flat.length() > 3 else .8) and is_on_floor():
		_step = 0.0
		Sfx.at("step", global_position, -14.0, randf_range(.85, 1.2))
	if global_position.y < CityLayout.WATER_Y + .3: _rescue()
	elif global_position.y < -40.0: teleport(Vector3(0, 1, 0))

## Steps up kerbs and thresholds without needing ramps everywhere.
func _climb(want: Vector3, dt: float) -> void:
	if not is_on_wall() or not is_on_floor(): return
	var m := Vector3(want.x, 0, want.z) * dt
	if m.length() < .005: return
	m = m.normalized() * maxf(m.length(), .06)
	var up := global_transform.translated(Vector3.UP * .32)
	if test_move(global_transform, Vector3.UP * .32) or test_move(up, m): return
	var hit := KinematicCollision3D.new()
	if test_move(up.translated(m), Vector3.DOWN * .34, hit): global_position += m + Vector3.UP * (.32 + hit.get_travel().y + .01)

func _rescue() -> void:
	Sfx.at("splash", global_position)
	var l := CityLayout.shared()
	var s := l.snap_to_road(Vector2(global_position.x, global_position.z))
	teleport(Vector3(s.point.x, .3, s.point.y))
	Game.toast.emit("Out of the water", "You swam back to the nearest street.", "info")

func _drive(dt: float) -> void:
	var v := vehicle
	var f := _axis("move_back", "move_forward")
	v.throttle = move_toward(v.throttle, maxf(0, f), dt * 4.0)
	v.brake = move_toward(v.brake, maxf(0, -f), dt * 6.0)
	v.steer_in = -_axis("move_left", "move_right")
	v.handbrake = _held("jump")
	global_position = v.global_position
	Game.p.stats.driven += v.linear_velocity.length() * dt
	if v.kmh() > 200.0: Game.unlock("speed")
	if v.global_position.y < CityLayout.WATER_Y + .2:
		var s := CityLayout.shared().snap_to_road(Vector2(v.global_position.x, v.global_position.z))
		v.global_position = Vector3(s.point.x, 1.0, s.point.y)
		v.righten()
		v.health = maxf(10, v.health - 40)
		Sfx.at("splash", v.global_position)
		Game.toast.emit("Recovered", "A tow truck pulled your car out of the water.", "info")

func _process(dt: float) -> void:
	if vehicle:
		var x := vehicle.get_global_transform_interpolated() if vehicle.is_physics_interpolated() else vehicle.global_transform
		human.global_transform = x * Transform3D(Basis.IDENTITY, vehicle.seat() + Vector3(0, -human._hip + .02, .04))
		human.steer = vehicle.steer * 2.0
	elif seated: human.position = Vector3(0, -human._hip, 0)
	else: human.position = Vector3.ZERO
	human.look_pitch = pitch
	human.animate(dt)
	_camera(dt)
	_scan -= dt
	if _scan <= 0.0:
		_scan = .12
		_find_focus()

func _camera(dt: float) -> void:
	_look_idle += dt
	_shake = move_toward(_shake, 0, dt * .6)
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * .25 if Settings.data.game.camera_shake else Vector3.ZERO
	var base: float = Settings.data.game.fov
	if vehicle:
		var x := vehicle.get_global_transform_interpolated() if vehicle.is_physics_interpolated() else vehicle.global_transform
		var sp := vehicle.linear_velocity.length()
		cam.fov = lerpf(cam.fov, base + clampf(sp * .32, 0, 14), 1.0 - exp(-dt * 4))
		if _look_idle > 1.6 and sp > 2.0:
			var back := 0.0 if vehicle.forward_speed() > -1.5 else PI
			yaw = lerp_angle(yaw, x.basis.get_euler().y + back, 1.0 - exp(-dt * 3.2))
			pitch = lerpf(pitch, -.13, 1.0 - exp(-dt * 2.0))
		if first_person:
			var rel := wrapf(yaw - x.basis.get_euler().y, -PI, PI)
			cam.global_transform = x * Transform3D(Basis(Vector3.UP, clampf(rel, -2.2, 2.2)) * Basis(Vector3.RIGHT, clampf(pitch + .10, -.8, .6)), vehicle.eye() + jitter)
			return
		var pivot := x.origin + Vector3.UP * (float(vehicle.spec.height) + .25)
		_place(pivot, float(vehicle.spec.length) * 1.05 + 1.3 + sp * .02, dt, jitter, [vehicle.get_rid()])
		return
	cam.fov = lerpf(cam.fov, base + (5.0 if human.speed > 5.0 else 0.0), 1.0 - exp(-dt * 5))
	var o := get_global_transform_interpolated().origin
	if first_person:
		var h := (1.63 if not seated else .66) + sin(human._phase * 2.0) * .018 * minf(human.speed, 4.0) * .4
		cam.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), o + Vector3.UP * h - Basis(Vector3.UP, yaw).z * .10)
		return
	var shoulder := Basis(Vector3.UP, yaw).x * (.42 if not Game.indoors else .3)
	_place(o + Vector3.UP * (1.52 if not seated else .75) + shoulder, 2.1 if Game.indoors else 3.3, dt, jitter, [get_rid()])

func _hide_body(hide: bool) -> void:
	# Backed against a wall, the camera would sit inside the character's head.
	if human.visible == hide: human.visible = not hide

func _place(pivot: Vector3, want: float, dt: float, jitter: Vector3, skip: Array[RID]) -> void:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var q := PhysicsRayQueryParameters3D.create(pivot, pivot + b.z * (want + .25), 1, skip)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var d := want if hit.is_empty() else maxf(.35, pivot.distance_to(hit.position) - .25)
	_dist = d if d < _dist else lerpf(_dist, d, 1.0 - exp(-dt * 5.0))
	cam.global_transform = Transform3D(b, pivot + b.z * _dist + b * jitter)
	if vehicle == null: _hide_body(_dist < .85)

func _find_focus() -> void:
	focus = null
	near_vehicle = null
	if vehicle or seated: return
	var best := INF
	var fwd := -Basis(Vector3.UP, yaw).z
	for i: Interactable in get_tree().get_nodes_in_group("interact"):
		if not i.enabled: continue
		var to := i.global_position - (global_position + Vector3.UP)
		if absf(to.y) > 1.8: continue
		to.y = 0
		var d := to.length()
		if d > i.radius: continue
		var s := d - to.normalized().dot(fwd) * .9
		if s < best:
			best = s
			focus = i
	best = 3.4
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var d := v.global_position.distance_to(global_position)
		if v.driver == null and not v.remote and d < best:
			best = d
			near_vehicle = v
