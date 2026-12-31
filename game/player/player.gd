class_name Player
extends CharacterBody3D
## Local player: movement, cameras, driving, sitting and interaction.

signal vehicle_changed(v: Vehicle)
const WALK := 1.75
const AIM := 1.6
const JOG := 3.4
const SPRINT := 5.9
var human: Human
var cam := Camera3D.new()
var vehicle: Vehicle = null
var first_person := false
var health := 100.0
var stamina := 100.0
var focus: Interactable = null
var seated: Node3D = null
var near_vehicle: Vehicle = null
var near_traffic: Traffic.Car = null   ## a stopped car in traffic we could take
var yaw := 0.0
var pitch := -.12
var torch := SpotLight3D.new()
var combat := Combat.new()
var face := 0.0                ## heading to hold for a moment while striking
var face_t := 0.0
var lunge := 0.0
var downed := 0.0             ## time left lying on the ground
var flash := 0.0              ## red edge of the screen after being hurt
var test_input := {}            ## automated tests drive the player through this
var _dist := 3.6
var _near := 0.0              ## camera pulled in over the shoulder
var _air := 0.0
var _step := 0.0
var _look_idle := 0.0
var _shake := 0.0
var _scan := 0.0
var _last := Vector3.ZERO
var _cam_pos := Vector3.ZERO
var _board := 1.0             ## 0..1 getting in; 1 = settled
var _alight := 1.0            ## 0..1 getting out
var _from := Transform3D.IDENTITY
var _left: Vehicle = null
var _ghost: Vehicle = null    ## car we just left and must not bump yet
const BOARD_TIME := 1.45
const ALIGHT_TIME := 1.1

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
	combat.pl = self
	add_child(combat)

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
		var s: float = lerpf(.0008, .0055, Settings.data.game.sensitivity) * clampf(cam.fov / float(Settings.data.game.fov), .3, 1.0)
		yaw -= e.relative.x * s
		pitch = clampf(pitch - e.relative.y * s * (-1.0 if Settings.data.game.invert_y else 1.0), -1.25, 1.1)
		_look_idle = 0.0
	elif combat.input(e): return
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
	# While climbing in or out the camera stays outside, so show the whole person.
	human.set_head_visible(not first_person or (vehicle != null and _board < .82))

func interact() -> void:
	if downed > 0.0: return
	if seated: stand()
	elif focus and is_instance_valid(focus) and focus.enabled and focus.action.is_valid(): focus.action.call()
	elif vehicle == null: use_vehicle()   # E works on cars too when nothing else is in reach

func use_vehicle() -> void:
	if downed > 0.0: return
	if vehicle:
		if _board >= 1.0: leave_vehicle()
	elif _alight < 1.0: return
	elif near_vehicle and is_instance_valid(near_vehicle): enter_vehicle(near_vehicle)
	elif near_traffic and World.scene:
		var v: Vehicle = World.scene.traffic.take(near_traffic)
		if v: enter_vehicle(v)

func enter_vehicle(v: Vehicle) -> bool:
	if v.driver != null or seated: return false
	_from = human.global_transform
	_detach(true)
	_board = 0.0
	_alight = 1.0
	vehicle = v
	v.driver = self
	if _ghost and is_instance_valid(_ghost):
		remove_collision_exception_with(_ghost)
		_ghost.remove_collision_exception_with(self)
	_ghost = null
	v.sleeping = false
	v.lights = World.night > .4

	collision_layer = 0
	yaw = v.global_rotation.y
	pitch = -.14
	_apply_view()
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
	var side: Vector3 = v.global_transform * (v.door_spot() + Vector3(-.13, .1, 0))
	var near_door := true
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = SphereShape3D.new()
	q.shape.radius = .3
	q.transform.origin = side + Vector3.UP * .9
	q.collision_mask = 1 | 4
	if get_world_3d().direct_space_state.intersect_shape(q, 1).size() > 0:
		side = v.global_transform * Vector3(v.spec.width * .5 + .55, .1, v.seat().z)
		near_door = false
	v.driver = null
	v.throttle = 0
	v.brake = 0
	v.steer_in = 0
	v.handbrake = false
	vehicle = null
	# Turning solid while the physics engine still has us inside the car would
	# throw the car into the air, so wait until we are well clear of it.
	_ghost = v
	add_collision_exception_with(v)
	v.add_collision_exception_with(self)
	global_position = side
	velocity = Vector3.ZERO
	_detach(false)
	human.transform = Transform3D(Basis(Vector3.UP, v.global_rotation.y), Vector3.ZERO)
	reset_physics_interpolation()
	v.show_dash(false)
	human.wheel = null
	_left = v
	_alight = 0.0 if near_door and v.kmh() < 6.0 else 1.0   # step out properly, or just get clear
	if _alight >= 1.0: human.mode = Human.Mode.MOVE
	else: _detach(true)
	Sfx.at("door", v.global_position, -4)
	_apply_view()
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
	if downed > 0.0: return
	health = maxf(0, health - n)
	Game.p.health = health
	flash = clampf(n / 18.0, .35, 1.0)
	_shake = maxf(_shake, .14)
	if health > 0.0 and vehicle == null and human.act == "" and seated == null:
		var how: String = ["hit_a", "hit_b"].pick_random()
		human.play(how, 1.0, false, false, .06)
		combat.tell(how)
	if health <= 0.0: _collapse()

func _collapse() -> void:
	if vehicle:
		vehicle.linear_velocity = Vector3.ZERO
		leave_vehicle()
	elif seated == null:
		downed = 3.4
		velocity = Vector3.ZERO
		human.play("fall", 1.25, true, true)
		combat.tell("fall")
		if Game.hud: get_tree().create_timer(2.5).timeout.connect(func() -> void: if Game.hud: Game.hud.fade(Callable()))
		return
	_revive()

func _revive() -> void:
	downed = 0.0
	human.stop(.01)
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

func _solidify() -> void:
	if collision_layer == 0 and vehicle == null: collision_layer = 2
	if _ghost == null: return
	if not is_instance_valid(_ghost): _ghost = null
	elif vehicle == null and _alight >= 1.0 and _ghost.distance_to(global_position) > .36:
		remove_collision_exception_with(_ghost)
		_ghost.remove_collision_exception_with(self)
		_ghost = null

func _physics_process(dt: float) -> void:
	_solidify()
	if vehicle:
		_drive(dt)
		return
	if seated or _alight < 1.0: return
	if downed > 0.0:
		downed -= dt
		velocity = Vector3(0, velocity.y - 12.5 * dt, 0)
		move_and_slide()
		if downed <= 0.0: _revive()
		return
	face_t -= dt
	var x := _axis("move_left", "move_right")
	var z := _axis("move_forward", "move_back")
	var wish := Vector2(x, z).limit_length(1.0)
	var dir := Basis(Vector3.UP, yaw) * Vector3(wish.x, 0, wish.y)
	var up := combat.raised()
	var striking := human.act in Combat.BLOW
	var sprinting := _held("sprint") and stamina > 1.0 and wish.length() > .1 and not up
	var top := SPRINT if sprinting else (WALK if Game.indoors or not Settings.data.game.jog else JOG)
	if up: top = AIM
	if striking: top = .9
	stamina = clampf(stamina + dt * (-7.0 if sprinting else 11.0), 0, 100)
	var flat := Vector3(velocity.x, 0, velocity.z)
	# People gather speed over a step or two and stop a little quicker.
	flat = flat.lerp(dir * top, 1.0 - exp(-dt * ((6.5 if wish.length() > .1 else 9.0) if is_on_floor() else 1.6)))
	if lunge > 0.0:
		flat = -human.global_basis.z * lunge
		lunge = maxf(0.0, lunge - dt * 16.0)
	velocity.x = flat.x
	velocity.z = flat.z
	if is_on_floor():
		if _air > .25:
			Sfx.at("step", global_position, 0, .7)
			if human.act == "" and flat.length() < 2.0: human.play("land", 1.9, false, false, .08)
		_air = 0.0
		if _held("jump") and not Game.indoors: velocity.y = 4.3
	else:
		_air += dt
		velocity.y -= 12.5 * dt
	var want := velocity
	move_and_slide()
	_climb(want, dt)
	var heading := atan2(-flat.x, -flat.z)
	if up or first_person: human.rotation.y = lerp_angle(human.rotation.y, yaw, 1.0 - exp(-dt * 14.0))
	elif face_t > 0.0: human.rotation.y = lerp_angle(human.rotation.y, face, 1.0 - exp(-dt * 16.0))
	elif flat.length() > .3: human.rotation.y = lerp_angle(human.rotation.y, heading, 1.0 - exp(-dt * 8.5))
	human.move_angle = wrapf(heading - human.rotation.y, -PI, PI) if (up or first_person or face_t > 0.0) and flat.length() > .3 else 0.0
	human.mode = Human.Mode.FALL if _air > .12 else Human.Mode.MOVE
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
	if _board < .86:
		v.throttle = 0.0
		v.handbrake = true
		global_position = v.global_position
		return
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
		var sit := x * Transform3D(Basis.IDENTITY, vehicle.seat() + human.seat_offset(vehicle.spec))
		if _board < 1.0:
			_getting_in(dt, x, sit)
		else:
			human.mode = Human.Mode.DRIVE
			human.speed = 0.0
			human.global_transform = sit
		if _board > .8: vehicle.pose_driver(human)
	elif _alight < 1.0: _getting_out(dt)
	elif seated: human.position = Vector3(0, -human._hip, 0)
	else: human.position = Vector3.ZERO
	human.look_pitch = pitch
	flash = maxf(0.0, flash - dt * 1.6)
	if vehicle:
		human.first_person = false
		human.animate(dt)
		_camera(dt)
	else:   # hands follow the eyes, so the eyes move first
		_camera(dt)
		human.first_person = first_person and seated == null and _alight >= 1.0
		human.view = cam.global_transform
		human.animate(dt)
	_scan -= dt
	if _scan <= 0.0:
		_scan = .12
		_find_focus()

## Walk to the door, open it, swing in, pull it shut.
func _getting_in(dt: float, x: Transform3D, sit: Transform3D) -> void:
	var was := _board
	var up := _from.origin.y
	var spot := x * vehicle.door_spot()
	spot.y = up
	# From further off, take the time a brisk walk needs instead of skidding there.
	var way := _from.origin.distance_to(spot)
	var pace := clampf(2.4 * .30 * BOARD_TIME / maxf(way, .01), .3, 1.0) if _board < .30 else 1.0
	_board = minf(1.0, _board + dt / BOARD_TIME * pace)
	var stand := Transform3D(Basis(Vector3.UP, x.basis.get_euler().y - .55), spot)
	if _board < .30:
		var u := smoothstep(0.0, .30, _board)
		var p := _from.origin.lerp(spot, u)
		human.mode = Human.Mode.MOVE
		human.speed = way / (.30 * BOARD_TIME) * pace * 6.0 * (_board / .30) * (1.0 - _board / .30)   # as fast as smoothstep moves us
		human.global_transform = Transform3D(Basis(_from.basis.get_rotation_quaternion().slerp(stand.basis.get_rotation_quaternion(), u)), p)
		human.move_angle = wrapf(atan2(_from.origin.x - spot.x, _from.origin.z - spot.z) - human.global_rotation.y, -PI, PI) if way > .3 else 0.0
	else:
		human.move_angle = 0.0
		var u := smoothstep(.36, .82, _board)
		human.speed = 0.0
		human.mode = Human.Mode.DRIVE if _board > .40 else Human.Mode.MOVE
		# In through the opening: hips go sideways first, then down and round.
		var side := smoothstep(.30, .74, _board)
		var p := Vector3(0, lerpf(stand.origin.y, sit.origin.y, u), 0)
		var flat := stand.origin.lerp(sit.origin, side)
		human.global_transform = Transform3D(Basis(stand.basis.get_rotation_quaternion().slerp(sit.basis.get_rotation_quaternion(), u)), Vector3(flat.x, p.y, flat.z))
	if was <= .12 and _board > .12: Sfx.at("door", spot, -8, 1.25)
	if was <= .80 and _board > .80: Sfx.at("door", spot, -4)
	vehicle.door_to = 1.0 if _board > .10 and _board < .74 else 0.0
	if _board >= 1.0: _apply_view()

## In and around cars the body is placed in the world every frame. Left as a child,
## it would also pick up the engine's own smoothing of the player and slide off the wheel.
func _detach(on: bool) -> void:
	human.top_level = on
	human.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if on else Node.PHYSICS_INTERPOLATION_MODE_INHERIT

func _getting_out(dt: float) -> void:
	_alight = minf(1.0, _alight + dt / ALIGHT_TIME)
	if not is_instance_valid(_left):
		_alight = 1.0
	else:
		var x := _left.get_global_transform_interpolated()
		var sit := x * Transform3D(Basis.IDENTITY, _left.seat() + human.seat_offset(_left.spec))
		var end := Transform3D(Basis(Vector3.UP, x.basis.get_euler().y + .5), global_position)
		var u := smoothstep(.18, .72, _alight)
		var q := sit.basis.get_rotation_quaternion().slerp(end.basis.get_rotation_quaternion(), u)
		var flat := sit.origin.lerp(end.origin, smoothstep(.22, .85, _alight))
		human.global_transform = Transform3D(Basis(q), Vector3(flat.x, lerpf(sit.origin.y, end.origin.y, u), flat.z))
		human.mode = Human.Mode.DRIVE if _alight < .30 else Human.Mode.MOVE
		human.speed = 0.0
		_left.door_to = 1.0 if _alight < .80 else 0.0
	if _alight >= 1.0:
		var h := human.global_rotation.y
		human.mode = Human.Mode.MOVE
		_detach(false)
		human.transform = Transform3D(Basis(Vector3.UP, h), Vector3.ZERO)
		human.reset_physics_interpolation()
		if is_instance_valid(_left): Sfx.at("door", _left.global_position, -4)
		_left = null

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
		vehicle.show_dash(first_person and _board >= 1.0)
		if first_person and _board >= .82:
			var rel := wrapf(yaw - x.basis.get_euler().y, -PI, PI)
			cam.global_transform = x * Transform3D(Basis(Vector3.UP, clampf(rel, -2.2, 2.2)) * Basis(Vector3.RIGHT, clampf(pitch + .10, -.8, .6)), vehicle.eye() + jitter)
			return
		var pivot := x.origin + Vector3.UP * (float(vehicle.spec.height) + .25)
		_place(pivot, float(vehicle.spec.length) * 1.05 + 1.3 + sp * .02, dt, jitter, [vehicle.get_rid()])
		return
	var zoom: float = combat.spec().get("zoom", 1.0) if combat.aiming else 1.0
	_near = lerpf(_near, 1.0 if combat.raised() else 0.0, 1.0 - exp(-dt * 9.0))
	cam.fov = lerpf(cam.fov, (base + (5.0 if human.speed > 5.0 else 0.0)) * zoom, 1.0 - exp(-dt * 10))
	var o := get_global_transform_interpolated().origin
	if first_person:
		_hide_body(false)
		var h := (1.63 if not seated else .66) + human.bob * .7 * float(not seated)
		cam.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), o + Vector3.UP * h - Basis(Vector3.UP, yaw).z * .14)
		return
	var shoulder := Basis(Vector3.UP, yaw).x * lerpf(.42 if not Game.indoors else .3, .64 if combat.spec().two_handed else .52, _near)
	_place(o + Vector3.UP * (1.52 if not seated else .75) + shoulder, lerpf(2.1 if Game.indoors else 3.3, 1.55, _near), dt, jitter, [get_rid()])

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
	if vehicle == null: _hide_body(_dist < .85 and _alight >= 1.0)

func _find_focus() -> void:
	focus = null
	near_vehicle = null
	near_traffic = null
	if vehicle or seated or _alight < 1.0 or downed > 0.0 or combat.raised() or human.guard: return   # not mid-fight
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
	# Reach is measured to the bodywork, so long cars work from either end.
	best = 1.9
	for v: Vehicle in get_tree().get_nodes_in_group("vehicles"):
		var d := v.distance_to(global_position)
		if absf(v.global_position.y - global_position.y) > 2.0: continue
		if v.driver == null and not v.remote and d < best:
			best = d
			near_vehicle = v
	if near_vehicle == null and World.scene and World.scene.traffic: near_traffic = World.scene.traffic.within_reach(global_position, 1.9)
