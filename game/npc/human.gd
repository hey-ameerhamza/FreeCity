class_name Human
extends Node3D
## Rigged character. Standing, walking, running and talking come from motion
## capture blended by speed; sitting and driving are posed with arm IK. Faces -Z.

const CAST := ["marcus", "elena", "kenji", "amara", "viktor", "ines", "tomas", "june", "walter", "dara"]
const NAMES := {"marcus": "Marcus", "elena": "Elena", "kenji": "Kenji", "amara": "Amara", "viktor": "Viktor", "ines": "Inès", "tomas": "Tomás", "june": "June", "walter": "Walter", "dara": "Dara"}
const OUTFITS := {"Original": Color(1, 1, 1), "Sand": Color(1.0, .86, .66), "Moss": Color(.62, .78, .55), "Slate": Color(.56, .64, .78), "Brick": Color(.98, .55, .45), "Ink": Color(.36, .37, .42)}
enum Mode { MOVE, SIT, DRIVE, TALK, FALL, WAIT, COWER }

static var _scenes := {}
var mode := Mode.MOVE
var speed := 0.0
var steer := 0.0
var look_pitch := 0.0
var who := ""
var skel: Skeleton3D
var _b := {}
var _phase := randf() * TAU
var _t := randf() * 20.0
var _w := {}                 # mode weights
var _leg := Vector2(.42, .42)
var _hip := 0.0
var _pelvis_rest := Vector3.ZERO
var _arm_l := Quaternion.IDENTITY
var _arm_r := Quaternion.IDENTITY
var _fore := [Quaternion.IDENTITY, Quaternion.IDENTITY]
var _s := 0.0
var wheel: Node3D = null      ## steering wheel to hold while driving
var wheel_base: Node3D = null ## the car, when its motion is smoothed between ticks
var wheel_angle := 0.0
var wheel_radius := .185
var pedal := 0.0              ## 1 throttle .. -1 brake
var body_sway := Vector2.ZERO ## sideways and fore-aft g, from the car
var bob := 0.0                ## pelvis height relative to standing
var _root: Node3D
var _contact: Contact
var _q: Array[Quaternion] = []
var _p: Array[Quaternion] = []
var _bj := []
var _pelvis_y := 1.0
var _ankle_room := .28        ## how far below the hips the ankles can go
var _torso := .87             ## hip to crown
var _reach := 1.0
var _drop := 0.0
var _off := Vector2.ZERO
var _sway := Vector2.ZERO
var _lean := Vector2.ZERO
var _yaw := 0.0
var _curl := -1.0
var _seed := 0.0
var _walk := "walk"
var _idle := "idle"
var _talk := "talk"
var _grip := [1.22, -1.22]
var _moving := [false, false]
var _arm_len := Vector2(.27, .3)
var _dir := []

func _init(id := "marcus") -> void:
	set_character(id)

func set_character(id: String) -> void:
	who = id
	for c in get_children(): c.queue_free()
	if not _scenes.has(id): _scenes[id] = load("res://assets/characters/%s.glb" % id)
	var root: Node3D = _scenes[id].instantiate()
	root.rotation.y = PI
	add_child(root)
	_root = root
	skel = root.find_children("*", "Skeleton3D", true, false)[0]
	_b.clear()
	for i in skel.get_bone_count():
		var p := skel.get_bone_parent(i)
		var gp := skel.get_bone_global_rest(p).basis.get_rotation_quaternion() if p >= 0 else Quaternion.IDENTITY
		_b[skel.get_bone_name(i)] = [i, gp.inverse(), skel.get_bone_global_rest(i).basis.get_rotation_quaternion()]
	var o := func(n: String) -> Vector3: return skel.get_bone_global_rest(_b[n][0]).origin
	_leg = Vector2(o.call("thigh_l").distance_to(o.call("calf_l")), o.call("calf_l").distance_to(o.call("foot_l")))
	_hip = o.call("thigh_l").y
	_pelvis_rest = skel.get_bone_rest(_b.pelvis[0]).origin
	_arm_l = Quaternion((o.call("lowerarm_l") - o.call("upperarm_l")).normalized(), Vector3(.13, -1, .02).normalized())
	_arm_r = Quaternion((o.call("lowerarm_r") - o.call("upperarm_r")).normalized(), Vector3(-.13, -1, .02).normalized())
	# The rest pose has bent elbows; straighten them so idle arms hang.
	for i in 2:
		var sd := "l" if i == 0 else "r"
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var d: Vector3 = (o.call("hand_" + sd) - o.call("lowerarm_" + sd)).normalized()
		_fore[i] = Quaternion(a * d, Vector3(.05 * (1 - 2 * i), -1, .10).normalized())
	_contact = Contact.under(self, .30, .34, .55, .26)
	Motion.ready(skel)
	_q.resize(22)
	_p.resize(22)
	_bj.clear()
	for j: String in Motion.J: _bj.append(_b[j])
	_pelvis_y = o.call("pelvis").y
	_torso = o.call("head").y + .23 - _hip
	_reach = _leg.x + _leg.y
	_arm_len = Vector2(o.call("upperarm_l").distance_to(o.call("lowerarm_l")), o.call("lowerarm_l").distance_to(o.call("hand_l")))
	_dir = []
	for sd: String in ["_l", "_r"]:
		_dir.append([(o.call("lowerarm" + sd) - o.call("upperarm" + sd)).normalized(), (o.call("hand" + sd) - o.call("lowerarm" + sd)).normalized(), (o.call("middle_01" + sd) - o.call("hand" + sd)).normalized()])
	_curl = -1.0
	_seed = randf() * 10.0
	# Everyone keeps their own walk.
	var n := absi(hash(id))
	_walk = ["walk", "walk_b", "walk_c"][n % 3]
	_talk = ["talk", "talk_b"][(n >> 5) % 2]
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		mi.lod_bias = .7
		if mi.name.begins_with("lashes") or mi.name.begins_with("brows") or mi.name.begins_with("eyes"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 14.0
		if mi.name.begins_with("hair"):
			var m := mi.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.material_override = m

## Where to put the body in a car: hips on the cushion, lower if the roof is.
func seat_offset(spec: Dictionary) -> Vector3:
	var drop := minf(0.0, float(spec.height) - .09 - (float(spec.seat[1]) + .02 + _torso * .97))
	# The cushion is .32 above the floor; leave room for the ankle and the shoe.
	_ankle_room = .28 + drop
	return Vector3(0, -_hip + .02 + drop, .04)

func set_outfit(c: Color, trousers_tone := 1.0) -> void:
	for mi: MeshInstance3D in skel.find_children("suit*", "MeshInstance3D", true, false):
		var m := mi.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		m.albedo_color = Color(c.r * trousers_tone, c.g * trousers_tone, c.b * trousers_tone)
		mi.material_override = m

## First person keeps the body, arms and hands in view and folds the head away.
func set_head_visible(on: bool) -> void:
	skel.set_bone_pose_scale(_bj[4][0], Vector3.ONE if on else Vector3.ONE * .001)   # from the neck up
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("hair") or mi.name.begins_with("eyes") or mi.name.begins_with("brows") or mi.name.begins_with("lashes"): mi.visible = on

func _j(bone: String, q: Quaternion) -> void:
	var e: Array = _b[bone]
	skel.set_bone_pose_rotation(e[0], e[1] * q * e[2])

static func _rx(a: float) -> Quaternion: return Quaternion(Vector3.RIGHT, a)
static func _ry(a: float) -> Quaternion: return Quaternion(Vector3.UP, a)
static func _rz(a: float) -> Quaternion: return Quaternion(Vector3.BACK, a)

func animate(dt: float) -> void:
	if skel == null: return
	_t += dt
	var before := _s
	_s = lerpf(_s, speed, 1.0 - exp(-dt * 8.0))
	var k := 1.0 - exp(-dt * 7.0)
	for m in Mode.values(): _w[m] = lerpf(_w.get(m, 1.0 if m == mode else 0.0), 1.0 if m == mode else 0.0, k)
	var proc := clampf(_w[Mode.SIT] + _w[Mode.DRIVE] + _w[Mode.FALL] + _w[Mode.COWER], 0.0, 1.0)
	var y := 0.0
	var off := Vector2.ZERO
	if proc < .995:
		y = _captured(dt)
		off = _off
	if proc > .005:
		_posed()
		if proc >= .995:
			for j in 22: _q[j] = _p[j]
		else: for j in 22: _q[j] = _q[j].slerp(_p[j], proc)
	# Looking about: the camera's pitch, or idle glances.
	var glance: float = sin(_t * .37 + _seed) * sin(_t * .13 + _seed * 2.0) * .35 * (1.0 - _w[Mode.DRIVE] - _w[Mode.FALL]) * (1.0 - smoothstep(.5, 3.0, absf(_s)))
	var nod := clampf(-look_pitch, -.5, .5) * .45
	_q[4] = Quaternion(Vector3.UP, glance * .4) * _rx(nod) * _q[4]
	_q[5] = Quaternion(Vector3.UP, glance * .6) * _rx(nod) * _q[5]
	for j in 22:
		var e: Array = _bj[j]
		skel.set_bone_pose_rotation(e[0], e[1] * _q[j] * e[2])
	var h := lerpf(y, _pelvis_y + _drop, proc)
	bob = h - _pelvis_y
	_contact.visible = _w[Mode.DRIVE] + _w[Mode.SIT] < .4 and proc < .9
	var lift := Vector3(off.x * (1.0 - proc), h - _pelvis_y, off.y * (1.0 - proc))
	skel.set_bone_pose_position(_bj[0][0], _pelvis_rest + (_bj[0][1] as Quaternion) * lift)
	# Lean into turns and accelerations, as a balancing body must.
	if dt > .0005 and is_inside_tree():
		var yaw := global_rotation.y
		var rate := clampf(wrapf(yaw - _yaw, -PI, PI) / dt, -5.0, 5.0)
		_yaw = yaw
		var acc := clampf((_s - before) / dt, -8.0, 8.0)
		var go: float = 1.0 - proc
		_lean = _lean.lerp(Vector2(rate * _s * .026, acc * .020) * go, 1.0 - exp(-dt * 6.0)).limit_length(.24)
		_root.basis = Basis(Vector3.BACK, _lean.x) * Basis(Vector3.RIGHT, -_lean.y) * Basis(Vector3.UP, PI)
	var curl: float = .30 + .35 * smoothstep(2.0, 4.0, _s) + .85 * _w[Mode.DRIVE]
	if absf(curl - _curl) > .02:
		_curl = curl
		for i in 2:
			var a: Quaternion = _arm_l if i == 0 else _arm_r
			for f: String in ["index", "middle", "ring", "pinky"]:
				for n in 3: _j("%s_0%d_%s" % [f, n + 1, "l" if i == 0 else "r"], a.inverse() * _rz((-1.0 if i == 0 else 1.0) * curl * (.8 if n == 0 else 1.0)) * a)
	if wheel and _w[Mode.DRIVE] > .3: _hold_wheel(dt)

## Blends idle, walk, jog and run captures by speed. The phase advances by real
## stride length, so planted feet stay planted. Returns the pelvis height.
func _captured(dt: float) -> float:
	var v := absf(_s)
	var c := Motion.clips
	var idle: Motion.Clip = c[_idle]
	var walk: Motion.Clip = c[_walk]
	var jog: Motion.Clip = c.jog
	var run: Motion.Clip = c.run
	var size := _reach / Motion.leg
	var go := smoothstep(.08, .7, v)
	var j := smoothstep(1.9, 2.9, v)
	var r := smoothstep(3.5, 4.7, v)
	# Slower or faster than captured: change both step length and cadence.
	var stride := lerpf(lerpf(walk.stride, jog.stride, j), run.stride, r) * size
	var natural := lerpf(lerpf(walk.speed, jog.speed, j), run.speed, r) * size
	stride *= clampf(pow(maxf(v, .1) / natural, .45), .55, 1.35)
	_phase = fposmod(_phase + dt * _s / stride * TAU, TAU)
	var talk: float = _w[Mode.TALK]
	# Idle and talk takes are played forwards then backwards, easing at the ends.
	var tt := pingpong(_t * idle.frames / idle.seconds, idle.frames - 1.0)
	var y := _mix(idle, tt, 1.0, false)
	# The captured people fidget with their hands; let arms hang, moved only by the
	# shoulders and breath.
	for i in 2:
		var o := 6 + i * 4
		var sg := 1.0 if i == 0 else -1.0
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var drift := sin(_t * .9 + _seed + i * 1.7) * .025
		_q[o] = _q[o].slerp(Quaternion.IDENTITY, .8)
		_q[o + 1] = _q[o + 1].slerp(_rz(sg * .03) * _rx(-.05 - drift) * a, .93)
		_q[o + 2] = _q[o + 2].slerp(a.inverse() * _rx(-.22 - drift) * _ry(-sg * .2) * _fore[i] * a, .93)
		_q[o + 3] = _q[o + 3].slerp(a.inverse() * _rz(-sg * .05) * a, .9)
	_off = _sway
	if talk > .01:
		var tk: Motion.Clip = c[_talk]
		var ty := _mix(tk, pingpong(_t * tk.frames / tk.seconds, tk.frames - 1.0), talk, false)
		y = lerpf(y, ty, talk)
		_off = _off.lerp(_sway, talk)
	if go > .001:
		var ph := _phase / TAU
		var gy := 0.0
		var goff := Vector2.ZERO
		if j < .999:
			gy = _mix(walk, ph * walk.frames, go, true)
			goff = _sway
			if j > .001: gy = lerpf(gy, _mix(jog, ph * jog.frames, j * go, true), j)
		else:
			gy = _mix(jog, ph * jog.frames, go, true)
			goff = _sway
		if r > .001: gy = lerpf(gy, _mix(run, ph * run.frames, r * go, true), r)
		y = lerpf(y, gy, go)
		_off = _off.lerp(goff * (1.0 - j), go)
	_off *= size
	return y * size

func _mix(c: Motion.Clip, f: float, w: float, loop: bool) -> float:
	var a := int(f) % c.frames
	var b := (a + 1) % c.frames if loop else mini(a + 1, c.frames - 1)
	var t := f - floorf(f)
	var qa: Array = c.q[a]
	var qb: Array = c.q[b]
	if w > .999:
		for i in 22: _q[i] = (qa[i] as Quaternion).slerp(qb[i], t)
	else:
		for i in 22: _q[i] = _q[i].slerp((qa[i] as Quaternion).slerp(qb[i], t), w)
	_sway = c.sway[a].lerp(c.sway[b], t)
	return lerpf(c.y[a], c.y[b], t)

## Seated, driving, falling and cowering poses, written into _p.
func _posed() -> void:
	var still: float = _w[Mode.SIT] + _w[Mode.DRIVE]
	var fall: float = _w[Mode.FALL]
	var cower: float = _w[Mode.COWER]
	var tot := maxf(.001, still + fall + cower)
	still /= tot
	fall /= tot
	cower /= tot
	var drive: float = _w[Mode.DRIVE] / maxf(.001, _w[Mode.SIT] + _w[Mode.DRIVE]) * still
	var breathe := sin(_t * 1.7) * .014
	var reach := 0.0
	# Driving: knees up, shins reaching forward until the feet rest on this car's floor.
	var dh := 1.62 + clampf(.28 - _ankle_room, 0.0, .3) * .8
	var shin := acos(clampf((_ankle_room - _leg.x * cos(dh)) / _leg.y, .05, .98))
	for i in 2:
		var sd := 1.0 if i == 0 else -1.0
		var h := lerpf(1.42, dh, drive) * still + (.55 if i == 0 else .1) * fall + .9 * cower
		var kn := lerpf(1.35, dh - shin, drive) * still + (.95 if i == 0 else .5) * fall + 1.7 * cower
		if drive > .1 and i == 1: kn += .04 - pedal * .05   # right foot works the pedals
		var o := 14 + i * 4
		_p[o] = _rz((.025 + .05 * still) * sd) * _rx(-h)
		_p[o + 1] = _rx(kn)
		_p[o + 2] = _rx(.5 * fall - .10 * still - .5 * cower + ((pedal * .22 if i == 1 else 0.0) + maxf(0.0, shin - .75) * .6) * drive)
		_p[o + 3] = Quaternion.IDENTITY
		reach = maxf(reach, _leg.x * cos(h) + _leg.y * cos(h - kn))
	_drop = (reach - (_leg.x + _leg.y)) * (1.0 - clampf(still + fall, 0, 1))
	var sway := body_sway * drive
	_p[0] = _rx(-.06 * still)
	_p[1] = _rz(-sway.x * .5) * _rx(breathe - .10 * still + .35 * cower + sway.y * .5)
	_p[2] = _rz(-sway.x * .5) * _rx(.30 * cower + sway.y * .3)
	_p[3] = _rx(breathe * .8 + .2 * cower)
	_p[4] = _rz(sway.x * .5) * _rx(.2 * cower - sway.y * .4)
	_p[5] = Quaternion(Vector3.UP, steer * .35 * drive) * _rz(sway.x * .4)
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var flail := sin(_t * 9.0 + i * 2.0) * .25 * fall
		var sw := drive * 1.02 + (still - drive) * .42 + cower * 2.3 + flail
		var el := .10 + drive * .55 + (still - drive) * .85 + cower * 1.7
		var o := 6 + i * 4
		_p[o] = Quaternion.IDENTITY
		_p[o + 1] = _rz(sgn * (.05 + .75 * fall)) * _rx(-sw) * a
		_p[o + 2] = a.inverse() * _rx(-el) * _ry(-sgn * .25 * still) * _fore[i] * a
		_p[o + 3] = a.inverse() * _rz(-sgn * .05) * a

## Two-bone IK keeps both hands on the rim and shuffles them through big turns.
func _hold_wheel(dt: float) -> void:
	var at := wheel.global_transform
	if wheel_base: at = wheel_base.get_global_transform_interpolated() * (wheel_base.global_transform.affine_inverse() * at)
	var to := skel.global_transform.affine_inverse() * at
	var axis := -to.basis.x.normalized()              # towards the driver
	var top := to.basis.y.normalized()
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		var home := sgn * 1.22                          # a little above quarter to three
		var held: float = _grip[i] + wheel_angle
		if absf(wrapf(held - home, -PI, PI)) > 1.05: _moving[i] = true
		if _moving[i]:
			held = lerp_angle(held, home, 1.0 - exp(-dt * 9.0))
			if absf(wrapf(held - home, -PI, PI)) < .08: _moving[i] = false
			_grip[i] = held - wheel_angle
		var out := Quaternion(axis, held) * top
		var lift := .05 if _moving[i] else .0
		var wrist := to.origin + out * (wheel_radius + .035) + axis * (.080 + lift) - Vector3.UP * .020
		_reach_for(6 + i * 4, wrist, Vector3(sgn * .55, -1.0, -.15), i, -axis * .92 - out * .18 + Vector3.UP * .22, -out)

func _reach_for(o: int, target: Vector3, pole: Vector3, i: int, point: Vector3, palm: Vector3) -> void:
	var clav: Array = _bj[o]
	var gc := skel.get_bone_global_pose(clav[0])
	var dp := gc.basis.get_rotation_quaternion() * (clav[2] as Quaternion).inverse()
	var s := gc * (skel.get_bone_pose_position(_bj[o + 1][0]))
	var d := target - s
	var l1: float = _arm_len.x
	var l2: float = _arm_len.y
	var n := clampf(d.length(), .12, (l1 + l2) * .985)
	d = d.normalized()
	var side := (pole - d * pole.dot(d)).normalized()
	var ca := clampf((l1 * l1 + n * n - l2 * l2) / (2.0 * l1 * n), -1, 1)
	var elbow := s + d * (l1 * ca) + side * (l1 * sqrt(1.0 - ca * ca))
	var du := Quaternion(_dir[i][0], (elbow - s).normalized())
	var mid := du * (_dir[i][1] as Vector3)
	var dl := Quaternion(mid.normalized(), (s + d * n - elbow).normalized()) * du
	var hand := dl * (_dir[i][2] as Vector3)
	var dh := Quaternion(hand.normalized(), point.normalized()) * dl
	# Then roll the hand until the palm faces the rim, so the fingers close round it.
	var pt := point.normalized()
	var arm: Quaternion = _arm_l if i == 0 else _arm_r
	var now := dh * (arm.inverse() * Vector3(-1.0 if i == 0 else 1.0, 0, 0))
	now = (now - pt * now.dot(pt)).normalized()
	var aim := (palm - pt * palm.dot(pt)).normalized()
	dh = Quaternion(pt, clampf(now.signed_angle_to(aim, pt), -1.9, 1.9)) * dh
	var qs := [dp.inverse() * du, du.inverse() * dl, dl.inverse() * dh]
	var w: float = smoothstep(.3, .9, _w[Mode.DRIVE])
	for n2 in 3:
		var e: Array = _bj[o + 1 + n2]
		skel.set_bone_pose_rotation(e[0], e[1] * _q[o + 1 + n2].slerp((qs[n2] as Quaternion).normalized(), w) * e[2])
