class_name RemotePlayer
extends Node3D
## Another player, drawn a tenth of a second in the past between two snapshots.
const DELAY := .10
var display_name := ""
var human: Human
var car: Vehicle
var buf: Array = []
var _tag: Label3D
var _seq := -1

func _ready() -> void:
	_tag = Label3D.new()
	_tag.font = load("res://assets/fonts/Barlow-SemiBold.ttf")
	_tag.font_size = 40
	_tag.pixel_size = .004
	_tag.outline_size = 10
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position.y = 2.1
	_tag.visibility_range_end = 60.0
	add_child(_tag)
	add_to_group("hazard")

func apply_identity(w: Dictionary) -> void:
	display_name = w.name
	_tag.text = w.name
	if human == null:
		human = Human.new(w.character)
		add_child(human)
	elif human.who != w.character: human.set_character(w.character)
	human.set_outfit(Human.OUTFITS.get(w.outfit, Color.WHITE))

func push(s: Array) -> void:
	buf.append([Time.get_ticks_msec() / 1000.0, s])
	if buf.size() > 12: buf.pop_front()

func _process(dt: float) -> void:
	if buf.is_empty() or human == null: return
	var now := Time.get_ticks_msec() / 1000.0 - DELAY
	while buf.size() > 2 and buf[1][0] <= now: buf.pop_front()
	var a: Array = buf[0]
	var b: Array = buf[mini(1, buf.size() - 1)]
	var span: float = b[0] - a[0]
	var k := clampf((now - a[0]) / span, 0.0, 1.35) if span > .001 else 1.0
	var s: Array = b[1]
	var o: Array = a[1] if a[1][0] == s[0] else s
	if (o[1] as Vector3).distance_to(s[1]) > 30.0: o = s
	var p := (o[1] as Vector3).lerp(s[1], k)
	if s[0] == 1:
		if car == null or car.model != s[4]:
			if car: car.queue_free()
			car = Vehicle.new().setup(s[4], s[5])
			car.remote = true
			car.freeze = true
			car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			World.scene.add_child(car)
			car.driver = self
		var q := (o[2] as Quaternion).slerp(s[2], minf(k, 1.0))
		car.global_transform = Transform3D(Basis(q), p)
		car.linear_velocity = s[3]
		car.steer = s[6]
		car.brake = 1.0 if s[7] else 0.0
		car.lights = s[8]
		car.rpm = s[9]
		car.set_paint(s[5])
		global_position = p
		human.global_transform = car.global_transform * Transform3D(Basis.IDENTITY, car.seat() + human.seat_offset(car.spec))
		human.mode = Human.Mode.DRIVE
		car.pose_driver(human)
	else:
		if car:
			car.queue_free()
			car = null
			human.wheel = null
		global_position = p
		human.transform = Transform3D(Basis(Vector3.UP, lerp_angle(o[2], s[2], minf(k, 1.0))), Vector3(0, -human._hip if s[4] == Human.Mode.SIT else 0.0, 0))
		human.speed = s[3]
		human.mode = s[4]
		human.look_pitch = s[5]
		human.move_angle = s[6]
		human.hold(Weapon.ORDER[s[7]])
		human.guard = s[8] and s[7] == 0
		human.aiming = s[8] and s[7] > 0
		if _seq != s[10]:
			if _seq >= 0: _perform(Combat.ACTS[s[9]])
			_seq = s[10]
		elif human.act == "fall" and s[9] != Combat.ACTS.find("fall"): human.stop()
	human.animate(dt)

func _perform(what: String) -> void:
	match what:
		"": return
		"shot":
			if human.weapon == null or not human.weapon.spec.has("rate"): return
			var big: bool = human.weapon.spec.two_handed
			var from := human.muzzle()
			FX.shot(from, from + human.weapon.global_basis.x * 60.0, big)
			Sfx.at("boom" if big else "shot", from, 14 if big else 10)
			human.fired()
		"reload": human.reload(human.weapon.spec.reload if human.weapon and human.weapon.spec.has("rate") else 1.0)
		"fall":
			human.play("fall", 1.25, true, true)
			get_tree().create_timer(3.4).timeout.connect(func() -> void: if human.act == "fall": human.stop(.01))
		_: human.play(what, 1.25, what.begins_with("kick"))

func _exit_tree() -> void:
	if car and is_instance_valid(car): car.queue_free()
