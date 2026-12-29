class_name Human
extends Node3D
## Rigged character with procedural animation: gait, posture and gestures are
## computed from speed and mode, so transitions never pop. Faces -Z.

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

func _init(id := "marcus") -> void:
	set_character(id)

func set_character(id: String) -> void:
	who = id
	for c in get_children(): c.queue_free()
	if not _scenes.has(id): _scenes[id] = load("res://assets/characters/%s.glb" % id)
	var root: Node3D = _scenes[id].instantiate()
	root.rotation.y = PI
	add_child(root)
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
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		mi.lod_bias = .7
		if mi.name.begins_with("lashes") or mi.name.begins_with("brows") or mi.name.begins_with("eyes"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 14.0
		if mi.name.begins_with("hair"):
			var m := mi.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.material_override = m

func set_outfit(c: Color, trousers_tone := 1.0) -> void:
	for mi: MeshInstance3D in skel.find_children("suit*", "MeshInstance3D", true, false):
		var m := mi.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		m.albedo_color = Color(c.r * trousers_tone, c.g * trousers_tone, c.b * trousers_tone)
		mi.material_override = m

func set_head_visible(on: bool) -> void:
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

func _j(bone: String, q: Quaternion) -> void:
	var e: Array = _b[bone]
	skel.set_bone_pose_rotation(e[0], e[1] * q * e[2])

static func _rx(a: float) -> Quaternion: return Quaternion(Vector3.RIGHT, a)
static func _ry(a: float) -> Quaternion: return Quaternion(Vector3.UP, a)
static func _rz(a: float) -> Quaternion: return Quaternion(Vector3.BACK, a)

func animate(dt: float) -> void:
	if skel == null: return
	_t += dt
	_s = lerpf(_s, speed, 1.0 - exp(-dt * 9.0))
	var k := 1.0 - exp(-dt * 8.0)
	for m in Mode.values(): _w[m] = lerpf(_w.get(m, 1.0 if m == mode else 0.0), 1.0 if m == mode else 0.0, k)
	var run := smoothstep(2.2, 4.6, absf(_s))
	var amt := smoothstep(.05, .9, absf(_s))
	var cycle := lerpf(lerpf(1.05, 1.62, clampf(absf(_s) / 1.8, 0, 1)), 2.9, run)
	_phase = fposmod(_phase + dt * _s / cycle * TAU, TAU)
	var still: float = _w[Mode.SIT] + _w[Mode.DRIVE]
	var fall: float = _w[Mode.FALL]
	var cower: float = _w[Mode.COWER]
	var g := amt * (1.0 - clampf(still + fall + cower, 0, 1))
	var breathe := sin(_t * 1.7) * .012
	var shift := sin(_t * .45) * (1.0 - g) * (1.0 - still)
	var hips := [0.0, 0.0]
	var knees := [0.0, 0.0]
	for i in 2:
		var p := _phase + PI * i
		var h := (lerpf(.40, .72, run) * cos(p) + lerpf(.04, .16, run)) * g
		var swing := maxf(0.0, sin(p - PI + .42))
		var kn := (lerpf(.10, .28, run) + lerpf(.98, 1.75, run) * pow(swing, 1.4)) * g
		h += 1.42 * still + (.55 if i == 0 else .1) * fall + .9 * cower
		kn += lerpf(1.35, 1.12, _w[Mode.DRIVE]) * still + (.95 if i == 0 else .5) * fall + 1.7 * cower
		hips[i] = h
		knees[i] = kn
		var side := "l" if i == 0 else "r"
		var out := (.05 + .10 * still) * (1.0 if i == 0 else -1.0)
		_j("thigh_" + side, _rz(out * .5 - (.07 * (1.0 - still) if i == 0 else -.07 * (1.0 - still))) * _rx(-h))
		_j("calf_" + side, _rx(kn))
		# Heel strikes toes-up, then pushes off.
		var ankle := (-.22 * maxf(0, cos(p)) + lerpf(.40, .62, run) * maxf(0.0, sin(p - PI * .62)) * (1.0 if p < TAU * 2 else 0.0)) * g
		ankle += h * .30 * g - kn * .12 * g + .5 * fall - .10 * still - .5 * cower
		_j("foot_" + side, _rx(ankle))
	# Pelvis drops so that the longer leg reaches the ground.
	var reach := 0.0
	for i in 2: reach = maxf(reach, _leg.x * cos(hips[i]) + _leg.y * cos(hips[i] - knees[i]))
	var drop := (reach - (_leg.x + _leg.y)) * (1.0 - clampf(still + fall, 0, 1)) + run * g * .05 * absf(sin(_phase))
	skel.set_bone_pose_position(_b.pelvis[0], _pelvis_rest + _pelvis_axis() * drop)
	var twist := sin(_phase + PI * .5) * lerpf(.07, .16, run) * g
	_j("pelvis", _ry(twist) * _rz(-sin(_phase) * .035 * g + shift * .03) * _rx(-.06 * still))
	_j("spine_01", _ry(-twist * .7) * _rx(lerpf(.02, .13, run) * g + breathe - .10 * still + .35 * cower))
	_j("spine_02", _ry(-twist * .9) * _rx(lerpf(.01, .06, run) * g + .30 * cower))
	_j("spine_03", _rz(shift * -.02) * _rx(breathe * .8 + .2 * cower))
	var talk: float = _w[Mode.TALK]
	_j("neck_01", _rx(-.05 * run * g + clampf(-look_pitch, -.5, .5) * .4 + .2 * cower))
	_j("head", _ry(sin(_t * .37) * .16 * (1.0 - g) * (1.0 - _w[Mode.DRIVE])) * _rx(clampf(-look_pitch, -.5, .5) * .4 + sin(_t * 3.1) * .04 * talk))
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		var side := "l" if i == 0 else "r"
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var p := _phase + PI * (1 - i)
		var sw := (lerpf(.34, .85, run) * cos(p) - run * .15) * g
		var el := .10 + lerpf(.16, 1.45, run) * g + maxf(0, cos(p)) * .22 * g
		var raise := .05 * sgn
		if talk > .01:
			var beat := sin(_t * 2.3 + i * 1.9) * .5 + .5
			sw += talk * (.30 + .28 * beat)
			el += talk * (.75 + .55 * sin(_t * 1.7 + i))
		sw += _w[Mode.DRIVE] * (1.02 + steer * .22 * sgn) + _w[Mode.SIT] * .42 + cower * 2.3
		el += _w[Mode.DRIVE] * .55 + _w[Mode.SIT] * .85 + cower * 1.7
		raise += sgn * (.75 * fall + .08 * run)
		_j("clavicle_" + side, _rz(steer * .05 * _w[Mode.DRIVE]))
		_j("upperarm_" + side, _rz(raise) * _rx(-sw) * a)
		_j("lowerarm_" + side, a.inverse() * _rx(-el) * _ry(-sgn * .25 * (g + talk)) * _fore[i] * a)
		_j("hand_" + side, a.inverse() * _rz(-sgn * .05) * a)
		var curl: float = .28 + .55 * run * g + .75 * _w[Mode.DRIVE]
		for f: String in ["index", "middle", "ring", "pinky"]:
			for n in 3: _j("%s_0%d_%s" % [f, n + 1, side], a.inverse() * _rz(-sgn * curl * (.8 if n == 0 else 1.0)) * a)

func _pelvis_axis() -> Vector3:
	var e: Array = _b.pelvis
	return e[1] * Vector3.UP
