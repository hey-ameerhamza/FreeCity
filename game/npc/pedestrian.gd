class_name Pedestrian
extends Node3D
## One citizen. Walks the pavements towards somewhere that suits the hour,
## stops to chat, sits, shelters from rain, and gets out of the way of cars.

enum Do { WALK, CROSS, CHAT, IDLE, FLEE, DOWN, SIT }
var human: Human
var crowd: Pedestrians
var block := 0
var edge := 0
var t := 0.0
var way := 1
var act := Do.WALK
var timer := 0.0
var pace := 1.4
var full_name := ""
var job := ""
var partner: Pedestrian = null
var talking := false
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _off := 0.0
var _side := 0.0
var _acc := 0.0
var _use: Interactable
const FIRST := {"m": ["Owen", "Rafael", "Idris", "Mateus", "Colin", "Yusuf", "Pavel", "Leon", "Hugo", "Samir"], "f": ["Clara", "Noor", "Beatriz", "Hana", "Ruth", "Ifeoma", "Greta", "Lucia", "Maya", "Edith"]}
const LAST := ["Marsh", "Okafor", "Lindqvist", "Ferreira", "Hale", "Nakamura", "Doyle", "Petrov", "Amin", "Castell", "Boyd", "Varga"]
const JOBS := ["nurse", "bus driver", "teacher", "line cook", "architect", "student", "docker", "florist", "retired printer", "paralegal", "session drummer", "electrician"]

func setup(c: Pedestrians, b: int, e: int, at: float) -> void:
	crowd = c
	block = b
	edge = e
	t = at
	way = 1 if randf() < .5 else -1
	pace = randf_range(1.15, 1.65)
	_off = randf_range(.5, 1.5)
	var who: String = Human.CAST.pick_random()
	human = Human.new(who)
	add_child(human)
	human.set_outfit(Human.OUTFITS.values().pick_random())
	var fem := who in ["elena", "amara", "ines", "june"]
	full_name = "%s %s" % [FIRST["f" if fem else "m"].pick_random(), LAST.pick_random()]
	job = JOBS.pick_random()
	add_to_group("hazard")
	position = _spot()
	rotation.y = randf() * TAU
	_use = Interactable.make(self, Vector3(0, 1, 0), "Talk to " + full_name.get_slice(" ", 0), func() -> void: Dialogue.citizen(self), 2.0)

func _spot() -> Vector3:
	var ring: PackedVector2Array = crowd.ring(block)
	var a := ring[edge]
	var b := ring[(edge + 1) % ring.size()]
	var d := (b - a).normalized()
	var p := a.lerp(b, clampf(t, 0, 1)) + Vector2(-d.y, d.x) * (_off + _side)
	return Vector3(p.x, CityLayout.CURB, p.y)

func alarm(from: Vector3, strength: float) -> void:
	if act == Do.DOWN: return
	_end_chat()
	act = Do.FLEE
	timer = 2.5 + strength
	var away := position - from
	_from = Vector2(away.x, away.z).normalized()
	human.mode = Human.Mode.COWER if randf() < .3 else Human.Mode.MOVE

func _end_chat() -> void:
	if partner and is_instance_valid(partner):
		partner.partner = null
		if partner.act == Do.CHAT: partner.act = Do.WALK
	partner = null

func tick(dt: float) -> void:
	_use.enabled = act in [Do.WALK, Do.CHAT, Do.IDLE, Do.SIT] and not talking
	var speed := 0.0
	var face := rotation.y
	if talking:
		human.mode = Human.Mode.TALK
		human.speed = 0
		var d: Vector3 = Game.player.global_position - position
		rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), dt * 6)
		return
	timer -= dt
	match act:
		Do.WALK:
			human.mode = Human.Mode.MOVE
			speed = pace * (1.9 if World.wetness > .6 else 1.0)
			var ring: PackedVector2Array = crowd.ring(block)
			var L := ring[edge].distance_to(ring[(edge + 1) % ring.size()])
			t += way * speed * dt / L
			_side = lerpf(_side, crowd.sidestep(self), dt * 3.0)
			if t > 1.0 or t < 0.0: _corner(ring)
			var np := _spot()
			face = atan2(position.x - np.x, position.z - np.z) if np.distance_to(position) > .003 else face
			position = position.move_toward(np, speed * 1.8 * dt)
			if timer <= 0.0:
				timer = randf_range(9, 30)
				_decide()
		Do.CROSS:
			speed = 1.9
			human.mode = Human.Mode.MOVE
			var goal := Vector3(_to.x, 0, _to.y)
			var d := goal - Vector3(position.x, 0, position.z)
			face = atan2(-d.x, -d.z)
			position += d.limit_length(speed * dt)
			var on_road := Vector2(position.x, position.z).distance_to(_from) > 1.8 and d.length() > 1.8
			position.y = lerpf(position.y, 0.02 if on_road else CityLayout.CURB, dt * 9)
			if d.length() < .15:
				position.y = CityLayout.CURB
				act = Do.WALK
				timer = randf_range(6, 20)
		Do.CHAT:
			human.mode = Human.Mode.TALK if int(World.hour * 400.0 + (0 if partner == null else get_instance_id() % 2 * 3)) % 6 < 3 else Human.Mode.WAIT
			if partner and is_instance_valid(partner):
				var d := partner.position - position
				face = atan2(-d.x, -d.z)
			if timer <= 0.0 or partner == null:
				_end_chat()
				act = Do.WALK
				timer = randf_range(10, 25)
		Do.IDLE:
			human.mode = Human.Mode.WAIT
			if timer <= 0.0:
				act = Do.WALK
				timer = randf_range(8, 25)
		Do.FLEE:
			if human.mode != Human.Mode.COWER:
				speed = 5.0
				var np := position + Vector3(_from.x, 0, _from.y) * speed * dt
				if Geometry2D.is_point_in_polygon(Vector2(np.x, np.z), crowd.ring(block)) and not crowd.blocked(np): position = np
				else: _from = _from.rotated(randf_range(.6, 1.4))
				face = atan2(-_from.x, -_from.y)
			if timer <= 0.0:
				act = Do.WALK
				_rejoin()
				timer = 8.0
		Do.DOWN:
			rotation.x = lerp_angle(rotation.x, -PI * .46 if timer > 1.2 else 0.0, dt * 7.0)
			human.mode = Human.Mode.FALL if timer > 1.2 else Human.Mode.MOVE
			if timer <= 0.0:
				rotation.x = 0.0
				_rejoin()
				act = Do.WALK
				timer = 10
				pace = .9
	human.speed = speed
	rotation.y = lerp_angle(rotation.y, face, 1.0 - exp(-dt * 7.0))

func _rejoin() -> void:
	var ring: PackedVector2Array = crowd.ring(block)
	var best := INF
	var p := Vector2(position.x, position.z)
	for e in ring.size():
		var a := ring[e]
		var b := ring[(e + 1) % ring.size()]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) < best:
			best = q.distance_to(p)
			edge = e
			t = a.distance_to(q) / a.distance_to(b)

func knock(vel: Vector3) -> void:
	if act == Do.DOWN: return
	_end_chat()
	act = Do.DOWN
	timer = 5.0
	position += vel.limit_length(3.0) * .3
	Sfx.at("step", global_position, 4, .5)

func _corner(ring: PackedVector2Array) -> void:
	var c := edge if way < 0 else (edge + 1) % ring.size()
	if randf() < .38:
		var o := crowd.across(block, ring[c])
		if not o.is_empty() and crowd.may_cross(ring[c]):
			_from = ring[c]
			block = o.block
			edge = o.edge
			t = o.t
			var sp := _spot()
			_to = Vector2(sp.x, sp.z)
			act = Do.CROSS
			return
	edge = posmod(edge + way, ring.size())
	t = 0.0 if way > 0 else 1.0

func _decide() -> void:
	if randf() < .35:
		var o := crowd.someone_near(self, 7.0)
		if o:
			partner = o
			o.partner = self
			act = Do.CHAT
			o.act = Do.CHAT
			timer = randf_range(8, 20)
			o.timer = timer
			o.position = o.position.move_toward(position, maxf(0, position.distance_to(o.position) - 1.1))
			return
	if randf() < .25:
		act = Do.IDLE
		timer = randf_range(3, 9)
	elif randf() < .2: way = -way
