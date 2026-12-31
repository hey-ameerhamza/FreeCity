class_name Human
extends Node3D
## Rigged character. Standing, walking and running in any direction, sitting and
## talking come from captured motion, blended by speed and heading. On top of that
## play one-shot actions (punches, kicks, falls). Then IK keeps planted feet where
## they are and holds steering wheels and weapons. Faces -Z.

signal struck(move: String)    ## the moment a blow in the current action lands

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
var _curls := [-1.0, -1.0]
var _index := [-1.0, -1.0]
var _spin := 0.0
var _seed := 0.0
var _walk := "walk"
var gesture := ""              ## looping upper-body clip over standing or sitting: talk_c, phone, arms
var _gest := ""
var _gest_w := 0.0
var watch := Vector3.INF       ## point in the world the eyes follow
var _watch := Vector3.ZERO     ## yaw, pitch and weight of that look
var _was := Mode.MOVE
var _seat := 0                 ## 0 standing, 1 sitting down, 2 seated, 3 standing up
var _seat_t := 0.0
var ik := true                 ## plant the feet; switched off for people far away
var ground := Vector2.ZERO     ## height of the ground under each foot relative to our origin
var _ground := Vector2.ZERO
var _touch := 0                ## feet planted in the current pose (bits, left and right)
var _on := [false, false]
var _spent := [false, false]
var _step := [0.0, 0.0]
var _lock := [Vector3.ZERO, Vector3.ZERO]
var _lock_yaw := [0.0, 0.0]
var _slip := [Vector3.ZERO, Vector3.ZERO]
var _slip_yaw := [0.0, 0.0]
var _ik_at := Vector3.INF
var _ankle_y := .09
const SEAT := Vector3(0, .60, .36)   ## hips on a chair, relative to where we stood before it
const STEP := .30                    ## seconds for a small step on the spot
var _grip := [1.22, -1.22]
var _moving := [false, false]
var _arm_len := Vector2(.27, .3)
var _dir := []
var _palm := [Vector3.LEFT, Vector3.RIGHT]   ## which way the palms face, in the rest pose
var _flex := [Vector3.BACK, Vector3.BACK]    ## axis the knuckles bend round
var _thumb := [Vector3.BACK, Vector3.BACK]
var move_angle := 0.0          ## direction of travel relative to where we face
var guard := false             ## fists up
var act := ""                  ## one-shot action being played
var _clip: Motion.Clip
var _act_t := 0.0
var _act_rate := 1.0
var _act_full := false         ## the legs take part even on the move
var _act_hold := false         ## stay in the last frame
var _guard := 0.0
var _go := 0.0                 ## 0 standing .. 1 walking or faster
var _heading := 0.0
var _a: Array[Quaternion] = []
var _last: Array[Quaternion] = []
var _last_h := 1.0
var _last_off := Vector2.ZERO
var _gap: Array[Quaternion] = []
var _gap_h := 0.0
var _gap_off := Vector2.ZERO
var _ease := 0.0               ## transition time left
var _ease_len := .001
var _mark := false
var weapon: Weapon
var aiming := false
var aim_at := Vector3.INF      ## point in the world the barrel follows
var view := Transform3D.IDENTITY   ## the player's eyes, when looking through them
var first_person := false
var _aim := 0.0
var _hold := 0.0
var _recoil := 0.0
var _bolt := 1.0
var _reload := 1.0
var _reload_len := 1.0

func _init(id := "marcus") -> void:
	set_character(id)

func set_character(id: String) -> void:
	who = id
	var held := weapon.id if weapon else ""
	weapon = null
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
	_a.resize(22)
	_last.resize(22)
	_gap.resize(22)
	_ease = 0.0
	act = ""
	_bj.clear()
	for j: String in Motion.J: _bj.append(_b[j])
	_pelvis_y = o.call("pelvis").y
	_ankle_y = o.call("foot_l").y
	_on = [false, false]
	_ik_at = Vector3.INF
	_torso = o.call("head").y + .23 - _hip
	_reach = _leg.x + _leg.y
	_arm_len = Vector2(o.call("upperarm_l").distance_to(o.call("lowerarm_l")), o.call("lowerarm_l").distance_to(o.call("hand_l")))
	_dir = []
	for sd: String in ["_l", "_r"]:
		_dir.append([(o.call("lowerarm" + sd) - o.call("upperarm" + sd)).normalized(), (o.call("hand" + sd) - o.call("lowerarm" + sd)).normalized(), (o.call("middle_01" + sd) - o.call("hand" + sd)).normalized()])
	for i in 2:
		var sd := "_l" if i == 0 else "_r"
		var along: Vector3 = _dir[i][2]
		var bend: Vector3 = ((o.call("middle_03" + sd) as Vector3) - o.call("middle_01" + sd)).normalized()
		var n: Vector3 = along.cross((o.call("index_01" + sd) as Vector3) - o.call("pinky_01" + sd)).normalized()
		_palm[i] = n * signf(n.dot(bend - along))
		_flex[i] = along.cross(_palm[i]).normalized()
		_thumb[i] = ((o.call("thumb_03" + sd) as Vector3) - o.call("thumb_02" + sd)).cross(_palm[i] * .5 + ((o.call("pinky_01" + sd) as Vector3) - o.call("index_01" + sd)).normalized() * .8).normalized()
	_curls = [-1.0, -1.0]
	_index = [-1.0, -1.0]
	_seed = randf() * 10.0
	# Everyone keeps their own walk.
	var n := absi(hash(id))
	_walk = ["walk", "walk_b", "walk_c"][n % 3]
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		mi.lod_bias = .7
		if mi.name.begins_with("lashes") or mi.name.begins_with("brows") or mi.name.begins_with("eyes"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 14.0
		if mi.name.begins_with("hair"):
			var m := mi.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.material_override = m
	_dress()
	if held != "": hold(held)

## Cloth, leather and skin should not all shine alike.
func _dress() -> void:
	for mi: MeshInstance3D in skel.find_children("*", "MeshInstance3D", true, false):
		var m := mi.mesh.surface_get_material(0) as BaseMaterial3D
		if m == null or m.has_meta("dressed"): continue
		m.set_meta("dressed", true)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if mi.name.begins_with("suit"):
			m.roughness = .92
			m.metallic_specular = .25
			m.normal_scale = 1.25
			m.rim_enabled = true      # the soft edge light of woven fabric
			m.rim = .16
			m.rim_tint = .8
		elif mi.name.begins_with("shoes"):
			m.roughness = .5
			m.metallic_specular = .45
		elif mi.name.begins_with("hair"):
			m.roughness = .55
			m.metallic_specular = .4
		elif mi.name.begins_with("eyes"):
			m.roughness = .08
			m.metallic_specular = .7
		elif not mi.name.begins_with("lashes") and not mi.name.begins_with("brows"):
			m.roughness = .56
			m.metallic_specular = .42

# --- Actions ------------------------------------------------------------------

## Plays a one-shot clip over whatever the body is doing.
func play(id: String, rate := 1.0, full := false, stay := false, blend := .14) -> void:
	act = id
	_clip = Motion.clips[id]
	_act_t = 0.0
	_act_rate = rate
	_act_full = full
	_act_hold = stay
	_smooth(blend)

func stop(blend := .25) -> void:
	if act == "": return
	act = ""
	_smooth(blend)

func act_left() -> float:
	return 0.0 if act == "" else maxf(0.0, _clip.seconds / _act_rate - _act_t)

## Carries the body from its current pose into whatever comes next without a jump.
func _smooth(t: float) -> void:
	_ease = t
	_ease_len = maxf(t, .001)
	_mark = true

## A fall carries the hips away from our origin. Returns that distance in the
## parent's space, so that the owner can move there and we can stand up in place.
func settle() -> Vector3:
	var o := basis * Vector3(-_last_off.x, 0, -_last_off.y)
	_last_off = Vector2.ZERO
	return o

func _ease_in(dt: float, h: float, off: Vector2) -> Array:
	if _mark:
		_mark = false
		for j in 22: _gap[j] = (_last[j] * _q[j].inverse()).normalized()
		_gap_h = _last_h - h
		_gap_off = _last_off - off
	if _ease > 0.0:
		var w := smoothstep(0.0, 1.0, _ease / _ease_len)
		for j in 22: _q[j] = Quaternion.IDENTITY.slerp(_gap[j], w) * _q[j]
		h += _gap_h * w
		off += _gap_off * w
		_ease -= dt
	for j in 22: _last[j] = _q[j]
	_last_h = h
	_last_off = off
	return [h, off]

## Blends a clip over the current pose, legs and upper body by separate amounts.
## The upper body keeps its attitude in space, whatever the hips are doing.
func _layer(c: Motion.Clip, f: float, legs: float, body: float, h: float, loop := false) -> float:
	var torso := _q[0] * _q[1]
	for j in 22: _a[j] = _q[j]
	var y := _mix(c, clampf(f, 0.0, c.frames - 1.0) if not loop else f, 1.0, loop)
	var to := _q[0] * _q[1]
	_q[0] = _a[0].slerp(_q[0], legs)
	_q[1] = _q[0].inverse() * torso.slerp(to, body)
	for j in range(2, 14): _q[j] = _a[j].slerp(_q[j], body)
	for j in range(14, 22): _q[j] = _a[j].slerp(_q[j], legs)
	return lerpf(h, y * _reach / Motion.leg, legs)

## Legs follow the direction of travel while the chest keeps facing ahead.
func _turn_hips(a: float) -> void:
	if absf(a) < .01: return
	var torso := _q[0] * _q[1]
	_q[0] = _ry(a) * _q[0]
	_q[1] = _q[0].inverse() * _ry(a * .3) * torso

# --- Weapons ------------------------------------------------------------------

func hold(id: String) -> void:
	if weapon and weapon.id == id: return
	if weapon: weapon.queue_free()
	weapon = null
	_reload = 1.0
	_bolt = 1.0
	_hold = 0.0
	if id == "" or id == "fists": return
	weapon = Weapon.new(id)
	skel.add_child(weapon)

func fired() -> void:
	_recoil = 1.0
	_bolt = 0.0
	if weapon: weapon.cycle()

func reload(t: float) -> void:
	_reload = 0.0
	_reload_len = t

func muzzle() -> Vector3:
	return weapon.global_transform * (weapon.spec.muzzle as Vector3) if weapon else global_position + Vector3.UP * 1.4

func _delta(j: int) -> Quaternion:
	return skel.get_bone_global_pose(_bj[j][0]).basis.get_rotation_quaternion() * (_bj[j][2] as Quaternion).inverse()

static func _frame(point: Vector3, palm: Vector3) -> Basis:
	var p := point.normalized()
	var m := (palm - p * palm.dot(p)).normalized()
	return Basis(p, m, p.cross(m))

## Shoulders and head for shooting. Runs before the hands are placed.
func _shooting_stance(pitch: float) -> void:
	var w: float = _aim * (1.0 - _w[Mode.DRIVE])
	if weapon == null or not weapon.spec.has("rate") or w < .005: return
	var blade: float = weapon.spec.blade
	var torso := _q[0] * _q[1]
	var steady := torso.slerp(_ry(blade * .6) * _rx(.06 - pitch * .35), .75 * w)
	_q[1] = _q[0].inverse() * steady
	_q[2] = _q[2].slerp(_rx(-pitch * .2), w)
	_q[3] = _q[3].slerp(_ry(blade * .4) * _rx(-pitch * .15), w)
	var chest := steady * _q[2] * _q[3]
	var face := _rz(-.10 if blade != 0.0 else 0.0) * _rx(-pitch * .9 + .05)
	_q[4] = _q[4].slerp(Quaternion.IDENTITY.slerp(chest.inverse() * face, .4), w)
	_q[5] = _q[5].slerp((chest * _q[4]).inverse() * face, w)

func _hold_weapon(dt: float) -> void:
	_recoil = _recoil * exp(-dt * 11.0)
	_bolt = minf(1.0, _bolt + dt / 1.05)
	_reload = minf(1.0, _reload + dt / _reload_len)
	_hold = move_toward(_hold, 1.0, dt * 5.0)
	var s := weapon.spec
	var free: float = clampf(1.0 - _w[Mode.DRIVE] - (1.0 if _seat > 0 else 0.0) - _w[Mode.FALL] * .5, 0.0, 1.0)
	weapon.visible = free > .5
	if act in ["fall", "getup"]: free = 0.0
	var gun: bool = s.has("rate")
	var two: bool = s.two_handed
	if gun:
		var inv := skel.global_transform.affine_inverse()
		var sl := skel.get_bone_global_pose(_bj[7][0]).origin
		var sr := skel.get_bone_global_pose(_bj[11][0]).origin
		var mid := (sl + sr) * .5
		var f := Vector3(0, sin(look_pitch), cos(look_pitch))
		if aim_at != Vector3.INF: f = (inv * aim_at - mid).normalized()
		f = Vector3(clampf(f.x, -.9, .9), f.y, maxf(f.z, .15)).normalized()
		var r := f.cross(Vector3.UP).normalized()
		var u := r.cross(f)
		var at := mid + f * .45 + u * .10 + r * .05
		if two: at = sr + f * .60 + u * .08 - r * .055
		if first_person:
			var v := inv * view
			f = -v.basis.z.normalized()
			u = v.basis.y.normalized()
			r = v.basis.x.normalized()
			var ads := smoothstep(.5, 1.0, _aim) if aiming else 0.0
			at = v.origin + (v.basis.orthonormalized() * (s.hip as Vector3).lerp(s.sight, ads))
		var tr := Transform3D(Basis(f, u, r), at)
		if two:
			# Low ready: across the body, muzzle down and to the left.
			var chest := _delta(3)
			var cf := (chest * Vector3(.76, -.32, .56)).normalized()
			var cr := cf.cross(Vector3.UP).normalized()
			var low := Transform3D(Basis(cf, cr.cross(cf), cr), mid + chest * Vector3(.185, -.375, .365))
			tr = low.interpolate_with(tr, smoothstep(0.0, 1.0, _aim))
		# Reloading: bring the gun in and tip it towards the free hand.
		var tip := sin(_reload * PI) if _reload < 1.0 else 0.0
		tr = tr * Transform3D(Basis(Vector3.BACK, .10 * _recoil * float(s.kick) + .30 * tip) * Basis(Vector3.RIGHT, -.35 * tip), Vector3(-.045 * _recoil * float(s.kick) - .08 * tip, -.03 * tip, 0))
		var w := free * _hold * (1.0 if two else maxf(smoothstep(0.0, 1.0, _aim), minf(1.0, tip * 4.0)))
		if w > .01:
			_place_hands(tr, w, s, mid)
		if two and w > .5:
			weapon.transform = tr
			return
	# One-handed, or lowered: the weapon goes wherever the hand goes.
	var d := _delta(13)
	var now := _frame(d * (_dir[1][2] as Vector3), d * (_palm[1] as Vector3))
	var own := now * _frame(s.r_point, s.r_palm).transposed()
	weapon.transform = Transform3D(own, skel.get_bone_global_pose(_bj[13][0]).origin - own * (s.r_wrist as Vector3))

func _place_hands(tr: Transform3D, w: float, s: Dictionary, mid: Vector3) -> void:
	var b := tr.basis
	var rw := tr * (s.r_wrist as Vector3)
	var lw := tr * (s.l_wrist as Vector3)
	var hip := skel.get_bone_global_pose(_bj[0][0]).origin
	var lp := b * (s.l_point as Vector3)
	var rp := b * (s.r_point as Vector3)
	if s.two_handed:
		# Right hand works the bolt after a shot, and feeds rounds while reloading.
		var k := smoothstep(.22, .38, _bolt) * (1.0 - smoothstep(.80, .98, _bolt))
		var open := smoothstep(.38, .52, _bolt) * (1.0 - smoothstep(.62, .78, _bolt))
		if _reload < 1.0:
			var u := _reload
			k = smoothstep(.02, .14, u) * (1.0 - smoothstep(.90, 1.0, u))
			open = smoothstep(.12, .22, u) * (1.0 - smoothstep(.80, .90, u))
			var belt := smoothstep(.24, .36, u) * (1.0 - smoothstep(.44, .60, u))
			rw = rw.lerp(tr * Vector3(-.30 - .07 * open, .09, .07), k).lerp(hip + Vector3(-.20, .06, .10), belt)
		else: rw = rw.lerp(tr * Vector3(-.30 - .07 * open, .06, .09), k)
		weapon.open_bolt(open)
	elif _reload < 1.0:
		var u := _reload
		var base := tr * Vector3(-.03, -.17, 0) - lp * .07
		lw = lw.lerp(base, smoothstep(.04, .16, u)).lerp(hip + Vector3(.20, .02, .08), smoothstep(.20, .38, u) * (1.0 - smoothstep(.46, .64, u)))
		lw = lw.lerp(tr * (s.l_wrist as Vector3), smoothstep(.72, .90, u))
		weapon.show_magazine(u < .18 or u > .62)
	_reach_for(10, rw, Vector3(-.55, -1.0, -.25), 1, rp, b * (s.r_palm as Vector3), w, .5)
	_reach_for(6, lw, Vector3(.45, -1.0, -.1), 0, lp, b * (s.l_palm as Vector3), w, .5)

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
	_s = lerpf(_s, speed, 1.0 - exp(-dt * 9.0))
	var k := 1.0 - exp(-dt * 7.0)
	for m in Mode.values(): _w[m] = lerpf(_w.get(m, 1.0 if m == mode else 0.0), 1.0 if m == mode else 0.0, k)
	var captured_seat := Motion.clips.has("sit") and Motion.clips.has("sit_down") and Motion.clips.has("stand_up")
	var proc: float = _w[Mode.DRIVE] if captured_seat else clampf(_w[Mode.DRIVE] + _w[Mode.SIT], 0.0, 1.0)
	_take_seat(dt)
	var y := 0.0
	var off := Vector2.ZERO
	_touch = 0
	if proc < .995:
		if _seat > 0 and captured_seat:
			y = _seated()
			_go = 0.0
		else: y = _captured(dt)
		off = _off
	else: _go = 0.0
	if proc > .005:
		_posed()
		if proc >= .995:
			for j in 22: _q[j] = _p[j]
		else: for j in 22: _q[j] = _q[j].slerp(_p[j], proc)
	var h := lerpf(y, _pelvis_y + _drop, proc)
	off *= 1.0 - proc
	h = _gesture(dt, h)
	var cower: float = _w[Mode.COWER]
	if cower > .01: h = _cower(cower, h)
	var air: float = _w[Mode.FALL]
	if air > .01: h = _layer(Motion.clips.air, pingpong(_t * 20.0, 15.0), air, air, h)
	_guard = move_toward(_guard, 1.0 if guard and proc < .5 else 0.0, dt * 5.0)
	if _guard > .01:
		var g: Motion.Clip = Motion.clips.guard
		var gw := smoothstep(0.0, 1.0, _guard)
		h = _layer(g, pingpong(_t * g.frames / g.seconds * .6, g.frames - 1.0), gw * (1.0 - _go), gw * lerpf(1.0, .8, _go), h)
	if act != "":
		var was := _act_t
		_act_t += dt
		var at := _act_t * _act_rate
		var legs := 1.0 if _act_full else 1.0 - _go
		h = _layer(_clip, at * (_clip.frames - 1) / _clip.seconds, legs, 1.0, h)
		if legs > .5: _touch = _clip.touch[clampi(int(at * (_clip.frames - 1) / _clip.seconds), 0, _clip.frames - 1)]
		off = off.lerp(_sway * _reach / Motion.leg, legs)
		if _clip.hit >= 0.0 and was * _act_rate < _clip.hit and at >= _clip.hit: struck.emit(act)
		if at >= _clip.seconds and not _act_hold: stop()
	var eased := _ease_in(dt, h, off)
	h = eased[0]
	off = eased[1]
	_aim = move_toward(_aim, 1.0 if aiming or first_person and weapon else 0.0, dt * 6.5)
	_shooting_stance(clampf(look_pitch, -1.0, 1.0))
	# Looking about: the camera's pitch, or idle glances.
	var calm := (1.0 - _aim) * (0.0 if act != "" else 1.0)
	var glance: float = sin(_t * .37 + _seed) * sin(_t * .13 + _seed * 2.0) * .35 * (1.0 - _w[Mode.DRIVE] - _w[Mode.FALL]) * (1.0 - smoothstep(.5, 3.0, absf(_s))) * calm
	var nod := clampf(-look_pitch, -.5, .5) * .45 * calm
	_q[4] = Quaternion(Vector3.UP, glance * .4) * _rx(nod) * _q[4]
	_q[5] = Quaternion(Vector3.UP, glance * .6) * _rx(nod) * _q[5]
	_look(dt)
	_write()
	# On uneven ground the hips sink so that the lower foot still reaches it.
	_ground = _ground.lerp(ground if air < .1 and _seat == 0 else Vector2.ZERO, 1.0 - exp(-dt * 12.0))
	h += minf(0.0, minf(_ground.x, _ground.y))
	bob = h - _pelvis_y
	_contact.visible = proc < .4 and _seat == 0 and h > _pelvis_y * .6
	skel.set_bone_pose_position(_bj[0][0], _pelvis_rest + (_bj[0][1] as Quaternion) * Vector3(off.x, h - _pelvis_y, off.y))
	# Lean into turns and accelerations, as a balancing body must.
	if dt > .0005 and is_inside_tree():
		var yaw := global_rotation.y
		var rate := clampf(wrapf(yaw - _yaw, -PI, PI) / dt, -5.0, 5.0)
		_yaw = yaw
		_spin = lerpf(_spin, absf(rate), 1.0 - exp(-dt * 8.0))
		var acc := clampf((_s - before) / dt, -8.0, 8.0)
		var go: float = (1.0 - proc) * (0.0 if _act_full and act != "" or top_level else 1.0) * (1.0 - _aim)   # top_level: at a car door
		_lean = _lean.lerp(Vector2(rate * _s * .024, acc * .018) * go, 1.0 - exp(-dt * 6.0)).limit_length(.22)
		_root.basis = Basis(Vector3.BACK, _lean.x) * Basis(Vector3.RIGHT, -_lean.y) * Basis(Vector3.UP, PI)
	if ik and proc < .01 and air < .05 and is_inside_tree(): _plant(dt)
	else: _ik_at = Vector3.INF
	_fingers()
	if wheel and _w[Mode.DRIVE] > .3: _hold_wheel(dt)
	elif weapon: _hold_weapon(dt)

## Relaxed hands, half-closed when running, fists in a fight, wrapped round a grip.
func _fingers() -> void:
	var ease: float = .16 + .60 * smoothstep(2.0, 4.0, _s) + .85 * _w[Mode.DRIVE]
	var fist := _guard if act not in ["jab", "cross", "hook", "kick", "kick_b"] else 1.0
	for i in 2:
		var curl := lerpf(ease, 1.45, fist)
		var index := curl
		if weapon and _w[Mode.DRIVE] < .5:
			if i == 1:
				curl = weapon.spec.curl
				index = weapon.spec.index
			elif weapon.spec.two_handed or _aim > .5:
				curl = .95
				index = .85
		if absf(curl - _curls[i]) + absf(index - _index[i]) < .02: continue
		_curls[i] = curl
		_index[i] = index
		var sd := "_l" if i == 0 else "_r"
		for f: String in ["index", "middle", "ring", "pinky"]:
			var c: float = index if f == "index" else curl
			for n in 3: _j("%s_0%d%s" % [f, n + 1, sd], Quaternion(_flex[i], c * [.80, 1.05, .75][n]))
		var grip := smoothstep(.6, 1.2, curl)
		for n in 3: _j("thumb_0%d%s" % [n + 1, sd], Quaternion(_thumb[i], grip * [.35, .60, .70][n]))

## Blends standing and moving captures by speed and direction of travel. The phase
## advances by real stride length, so feet keep pace with the ground. Every gait
## starts its cycle with the same foot. Returns the pelvis height.
func _captured(dt: float) -> float:
	var v := absf(_s)
	var c := Motion.clips
	var size := _reach / Motion.leg
	var go := smoothstep(.06, .6, v)
	_go = go
	if v > .15: _heading = lerp_angle(_heading, move_angle, 1.0 - exp(-dt * 9.0))
	elif go < .01: _heading = move_angle
	var idle: Motion.Clip = c.get("idle_c", c.idle)
	var f := pingpong((_t + _seed * 7.0) * (idle.frames - 1) / idle.seconds, idle.frames - 1.0)
	var y := _mix(idle, f, 1.0, false)
	_off = _sway
	_touch = 3
	if go > .001:
		var a := absf(_heading)
		var side := smoothstep(.75, 1.15, a) * (1.0 - smoothstep(1.95, 2.35, a))
		var back := smoothstep(1.95, 2.35, a)
		var ahead := 1.0 - side - back
		var left := _heading > 0.0
		# Clip and share, slowest first.
		var use := []
		if ahead > .001:
			var slow := 1.0 - smoothstep(.75, 1.2, v)
			var n := smoothstep(1.5, 1.95, v)
			var j := smoothstep(2.05, 2.9, v)
			var r := smoothstep(3.6, 4.8, v)
			use.append([c.get("stroll", c.walk), ahead * slow])
			use.append([c[_walk], ahead * (1.0 - slow) * (1.0 - n)])
			use.append([c.brisk, ahead * n * (1.0 - j)])
			use.append([c.get("trot", c.jog), ahead * j * (1.0 - r)])
			use.append([c.run, ahead * r])
		if side > .001:
			var quick := smoothstep(.9, 1.7, v)
			use.append([c.get("left", c.walk) if left else c.get("right", c.walk), side * (1.0 - quick)])
			use.append([c.get("left_run", c.run) if left else c.get("right_run", c.run), side * quick])
		if back > .001: use.append([c.get("back", c.walk), back])
		var stride := 0.0
		var natural := 0.0
		var turn := 0.0
		for e: Array in use:
			var k: Motion.Clip = e[0]
			stride += k.stride * float(e[1])
			natural += k.speed * float(e[1])
			if e[1] > .001:
				var direction := wrapf(_heading + PI, -PI, PI) if back > .5 and not c.has("back") else _heading
				turn += wrapf(direction - k.way, -PI, PI) * float(e[1])
		# Slower or faster than captured: change both step length and cadence.
		stride *= size * clampf(pow(maxf(v, .1) / (natural * size), .45), .55, 1.5)
		var phase_direction := -1.0 if back > .5 and not c.has("back") else 1.0
		_phase = fposmod(_phase + dt * v / stride * TAU * phase_direction, TAU)
		var ph := _phase / TAU
		var stand := y
		var was := _off
		var got := 0.0
		var top := 0.0
		for j in 22: _a[j] = _q[j]
		var gy := 0.0
		var goff := Vector2.ZERO
		for e: Array in use:
			var w: float = e[1]
			if w <= .001: continue
			var k: Motion.Clip = e[0]
			got += w
			gy = lerpf(gy, _mix(k, ph * k.frames, w / got, true), w / got)
			goff = goff.lerp(_sway, w / got)
			if w > top:
				top = w
				_touch = k.touch[int(ph * k.frames) % k.frames]
		_turn_hips(clampf(turn, -.9, .9))
		if go < .999: for j in 22: _q[j] = _a[j].slerp(_q[j], go)
		y = lerpf(stand, gy, go)
		_off = was.lerp(goff * (1.0 - smoothstep(2.0, 2.9, v)), go)
		if go < .35: _touch = 3
	_off *= size
	return y * size

## Talking, phoning or folded arms: the upper body only, over standing or sitting.
func _gesture(dt: float, h: float) -> float:
	var want := gesture
	if mode == Mode.TALK and want == "": want = "talk_c"
	if act != "" or guard or weapon != null and _aim > .1 or _seat in [1, 3]: want = ""
	if want != _gest and _gest_w <= .01: _gest = want
	_gest_w = move_toward(_gest_w, 1.0 if want != "" and want == _gest else 0.0, dt * 2.6)
	if _gest == "" or _gest_w <= .01: return h
	var id := "sit_talk" if _seat == 2 and _gest == "talk_c" else _gest
	var c: Motion.Clip = Motion.clips.get(id, Motion.clips.get("talk", Motion.clips.idle))
	# People emphasise some words and let the hands rest for others.
	var much := smoothstep(0.0, 1.0, _gest_w)
	if _gest == "talk_c": much *= .35 + .65 * smoothstep(-.35, .45, sin(_t * .83 + _seed * 3.0) + .4 * sin(_t * 1.9 + _seed))
	return _layer(c, pingpong(_t * .9 * (c.frames - 1) / c.seconds, c.frames - 1.0), 0.0, much, h)

func _cower(w: float, h: float) -> float:
	if Motion.clips.has("crouch"):
		var c: Motion.Clip = Motion.clips.crouch
		h = _layer(c, pingpong(_t * (c.frames - 1) / c.seconds, c.frames - 1.0), w, w, h)
	else:
		for i in 2:
			var o := 14 + i * 4
			_q[o] = _q[o].slerp(_rz((.025 + .05 * w) * (1.0 if i == 0 else -1.0)) * _rx(-.9), w)
			_q[o + 1] = _q[o + 1].slerp(_rx(1.7), w)
			_q[o + 2] = _q[o + 2].slerp(_rx(-.5), w)
		h = lerpf(h, _pelvis_y * .82, w)
	for i in 2:   # hands over the head
		var sgn := 1.0 if i == 0 else -1.0
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var o := 6 + i * 4
		_q[o + 1] = _q[o + 1].slerp(_rz(sgn * .05) * _rx(-2.3) * a, w)
		_q[o + 2] = _q[o + 2].slerp(a.inverse() * _rx(-1.8) * _fore[i] * a, w)
	_touch = 3
	return h

# --- Sitting ------------------------------------------------------------------

## True while getting down onto a seat or up from it.
func rising() -> bool: return _seat in [1, 3]

func _take_seat(dt: float) -> void:
	if mode == Mode.SIT and _was != Mode.SIT:
		_seat = 1
		_seat_t = 0.0
		_smooth(.25)
	elif _was == Mode.SIT and mode != Mode.SIT:
		_seat = 3 if mode != Mode.DRIVE and is_inside_tree() else 0
		_seat_t = 0.0
		_smooth(.2)
	_was = mode
	if _seat == 0: return
	_seat_t += dt
	var down_time := (Motion.clips.sit_down as Motion.Clip).seconds if Motion.clips.has("sit_down") else .55
	var up_time := (Motion.clips.stand_up as Motion.Clip).seconds if Motion.clips.has("stand_up") else .5
	if _seat == 1 and _seat_t >= down_time:
		_seat = 2
		_smooth(.3)
	elif _seat == 3 and _seat_t >= up_time:
		_seat = 0
		_smooth(.3)

## The captured hips travel from standing to a chair; stretch that path to end on ours.
func _seated() -> float:
	if not Motion.clips.has("sit") or not Motion.clips.has("sit_down") or not Motion.clips.has("stand_up"):
		return _pelvis_y + _drop
	var c: Motion.Clip = Motion.clips.sit
	var k := 1.0
	var down := 1.0
	if _seat == 2: _mix(c, pingpong(_t * .5 * (c.frames - 1) / c.seconds, c.frames - 1.0), 1.0, false)
	else:
		c = Motion.clips.sit_down if _seat == 1 else Motion.clips.stand_up
		var y := _mix(c, minf(_seat_t / c.seconds, 1.0) * (c.frames - 1), 1.0, false)
		var hi := c.y[0] if _seat == 1 else c.y[-1]
		var lo := c.y[-1] if _seat == 1 else c.y[0]
		down = clampf((hi - y) / (hi - lo), 0.0, 1.0)
		var z0 := c.sway[0].y
		var z1 := c.sway[-1].y
		k = clampf((_sway.y - z0) / (z1 - z0) if absf(z1 - z0) > .02 else down, 0.0, 1.0)
		if _seat == 3: k = 1.0 - k
	_off = Vector2(0, -SEAT.z * k)
	_touch = 3
	return lerpf(_pelvis_y, SEAT.y, down)

# --- Looking ------------------------------------------------------------------

## Head and shoulders turn towards `watch`, as far as a neck comfortably goes.
func _look(dt: float) -> void:
	var want := Vector3(_watch.x, _watch.y, 0)
	if watch != Vector3.INF and is_inside_tree() and act == "" and _w[Mode.DRIVE] < .5:
		var d := global_transform.affine_inverse() * watch - Vector3(0, _hip + _torso - .13, 0)
		var yaw := atan2(-d.x, -d.z)
		if absf(yaw) < 1.9: want = Vector3(clampf(yaw, -1.1, 1.1), clampf(atan2(d.y, Vector2(d.x, d.z).length()), -.5, .4), 1.0)
	_watch = _watch.lerp(want, 1.0 - exp(-dt * 5.0))
	var w := _watch.z * (1.0 - _aim)
	if w < .01: return
	var yw := _watch.x * w
	var pt := -_watch.y * w
	_q[3] = _ry(yw * .18) * _q[3]
	_q[4] = _ry(yw * .30) * _rx(pt * .3) * _q[4]
	_q[5] = _ry(yw * .45) * _rx(pt * .6) * _q[5]

# --- Feet ---------------------------------------------------------------------

## Keeps a planted foot where it landed while the body moves over it. Standing still,
## a foot left too far behind takes a small step instead of sliding round.
func _plant(dt: float) -> void:
	var xf := (skel.get_global_transform_interpolated() if is_physics_interpolated_and_enabled() else skel.global_transform)
	if _ik_at == Vector3.INF or xf.origin.distance_to(_ik_at) > maxf(.6, dt * 12.0):
		for i in 2:
			_on[i] = false
			_step[i] = 0.0
			_slip[i] = Vector3.ZERO
			_slip_yaw[i] = 0.0
	_ik_at = xf.origin
	var inv := xf.affine_inverse()
	var still := _go < .35 and act == ""
	for i in 2:
		var o := 14 + i * 4
		var gf := skel.get_bone_global_pose(_bj[o + 2][0])
		var at := xf * gf.origin
		var toe := xf.basis * (skel.get_bone_global_pose(_bj[o + 3][0]).origin - gf.origin)
		var yaw := atan2(toe.x, toe.z)
		var down := (_touch >> i) & 1 == 1
		if not down: _spent[i] = false
		_step[i] = maxf(0.0, _step[i] - dt)
		if down and not _on[i] and not _spent[i] and _step[i] <= 0.0:
			_on[i] = true
			_lock[i] = at + _slip[i]
			_lock_yaw[i] = yaw + _slip_yaw[i]
		if _on[i]:
			var d: Vector3 = _lock[i] - at
			d.y = 0.0
			var dy := wrapf(_lock_yaw[i] - yaw, -PI, PI)
			var lim := .45 if _seat > 0 else (.11 if still else .20)
			if still and _step[1 - i] > 0.0: lim *= 2.2   # one foot at a time
			if not down: _on[i] = false
			elif d.length() > lim or absf(dy) > (lim * 4.5 if _seat == 0 else 9.0):
				_on[i] = false
				if still: _step[i] = STEP
				else: _spent[i] = true
			else:
				_slip[i] = d
				_slip_yaw[i] = dy
		if not _on[i]:
			var fade := exp(-dt * (13.0 if _step[i] > 0.0 else 10.0))
			_slip[i] *= fade
			_slip_yaw[i] *= fade
		var up: float = _ground[i] - minf(0.0, minf(_ground.x, _ground.y))
		if _step[i] > 0.0: up += sin(PI * _step[i] / STEP) * clampf((_slip[i] as Vector3).length() * .5, .02, .06)
		if _seat > 0: up = xf.origin.y + _ankle_y - at.y   # soles on the floor in front of the chair
		if (_slip[i] as Vector3).length_squared() + up * up + absf(_slip_yaw[i]) * .01 < .000002: continue
		_leg_to(o, inv * (at + (_slip[i] as Vector3) + Vector3.UP * up), _slip_yaw[i], gf)

## Two-bone IK for a leg; the knee stays in the plane it was in.
func _leg_to(o: int, to: Vector3, turn: float, gf: Transform3D) -> void:
	var gt := skel.get_bone_global_pose(_bj[o][0])
	var gc := skel.get_bone_global_pose(_bj[o + 1][0])
	var d := to - gt.origin
	var n := clampf(d.length(), .25, (_leg.x + _leg.y) * .999)
	d = d.normalized()
	var k := gc.origin - gt.origin
	var pole := k - d * k.dot(d)
	var front := Vector3(0, 0, 1) - d * d.z
	pole = (pole + front * .02).normalized()
	var ca := clampf((_leg.x * _leg.x + n * n - _leg.y * _leg.y) / (2.0 * _leg.x * n), -1.0, 1.0)
	var knee := gt.origin + d * (_leg.x * ca) + pole * (_leg.x * sqrt(1.0 - ca * ca))
	var end := gt.origin + d * n
	var qt := Quaternion(k.normalized(), (knee - gt.origin).normalized()) * gt.basis.get_rotation_quaternion()
	var qc := Quaternion((gf.origin - gc.origin).normalized(), (end - knee).normalized()) * gc.basis.get_rotation_quaternion()
	var qf := _ry(turn) * gf.basis.get_rotation_quaternion()
	var gp := skel.get_bone_global_pose(skel.get_bone_parent(_bj[o][0])).basis.get_rotation_quaternion()
	skel.set_bone_pose_rotation(_bj[o][0], (gp.inverse() * qt).normalized())
	skel.set_bone_pose_rotation(_bj[o + 1][0], (qt.inverse() * qc).normalized())
	skel.set_bone_pose_rotation(_bj[o + 2][0], (qc.inverse() * qf).normalized())

## One frame of one clip, exactly as captured. For the clip viewer.
func show_clip(c: Motion.Clip, f: float) -> void:
	var y := _mix(c, f, 1.0, false)
	_write()
	skel.set_bone_pose_position(_bj[0][0], _pelvis_rest + (_bj[0][1] as Quaternion) * Vector3(_sway.x, y - _pelvis_y, _sway.y))

func _write() -> void:
	for j in 22:
		var e: Array = _bj[j]
		skel.set_bone_pose_rotation(e[0], e[1] * _q[j] * e[2])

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

## The driving pose, written into _p.
func _posed() -> void:
	var breathe := sin(_t * 1.7) * .014
	var captured_seat := Motion.clips.has("sit") and Motion.clips.has("sit_down") and Motion.clips.has("stand_up")
	var still: float = _w[Mode.DRIVE] if captured_seat else _w[Mode.SIT] + _w[Mode.DRIVE]
	var drive: float = _w[Mode.DRIVE] / maxf(.001, _w[Mode.SIT] + _w[Mode.DRIVE]) * still
	var reach := 0.0
	# Knees up, shins reaching forward until the feet rest on this car's floor.
	var h := 1.62 + clampf(.28 - _ankle_room, 0.0, .3) * .8
	var shin := acos(clampf((_ankle_room - _leg.x * cos(h)) / _leg.y, .05, .98))
	for i in 2:
		var sd := 1.0 if i == 0 else -1.0
		var thigh := lerpf(1.42, h, drive) * still
		var knee := lerpf(1.35, h - shin, drive) * still
		if drive > .1 and i == 1: knee += .04 - pedal * .05   # right foot works the pedals
		var o := 14 + i * 4
		_p[o] = _rz((.025 + .05 * still) * sd) * _rx(-thigh)
		_p[o + 1] = _rx(knee)
		_p[o + 2] = _rx(-.10 * still + (pedal * .22 if i == 1 else 0.0) * drive + maxf(0.0, shin - .75) * .6 * drive)
		_p[o + 3] = Quaternion.IDENTITY
		reach = maxf(reach, _leg.x * cos(thigh) + _leg.y * cos(thigh - knee))
	_drop = 0.0
	if not captured_seat:
		_drop = (reach - (_leg.x + _leg.y)) * (1.0 - clampf(still, 0.0, 1.0))
	_p[0] = _rx(-.06)
	var sway := body_sway * drive
	_p[1] = _rz(-sway.x * .5) * _rx(breathe - .10 * still + sway.y * .5)
	_p[2] = _rz(-sway.x * .5) * _rx(sway.y * .3)
	_p[3] = _rx(breathe * .8)
	_p[4] = _rz(sway.x * .5) * _rx(-sway.y * .4)
	_p[5] = Quaternion(Vector3.UP, steer * .35 * drive) * _rz(sway.x * .4)
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		var a: Quaternion = _arm_l if i == 0 else _arm_r
		var o := 6 + i * 4
		_p[o] = Quaternion.IDENTITY
		var shoulder := drive * 1.02 + (still - drive) * .42
		var elbow := .10 + drive * .55 + (still - drive) * .85
		_p[o + 1] = _rz(sgn * .05) * _rx(-shoulder) * a
		_p[o + 2] = a.inverse() * _rx(-elbow) * _ry(-sgn * .25 * still) * _fore[i] * a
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
		_reach_for(6 + i * 4, wrist, Vector3(sgn * .55, -1.0, -.15), i, -axis * .92 - out * .18 + Vector3.UP * .22, -out, smoothstep(.3, .9, _w[Mode.DRIVE]))

func _reach_for(o: int, target: Vector3, pole: Vector3, i: int, point: Vector3, palm: Vector3, w: float, share := 0.0) -> void:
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
	var mid0: Vector3 = _dir[i][1]
	var hand := dl * (_dir[i][2] as Vector3)
	var dh := Quaternion(hand.normalized(), point.normalized()) * dl
	# Then roll the hand until the palm faces the rim, so the fingers close round it.
	var pt := point.normalized()
	var now := dh * (_palm[i] as Vector3)
	now = (now - pt * now.dot(pt)).normalized()
	var aim := (palm - pt * palm.dot(pt)).normalized()
	var roll := clampf(now.signed_angle_to(aim, pt), -1.9, 1.9)
	dh = Quaternion(pt, roll) * dh
	# The forearm turns with the wrist, as real ones do.
	if share > 0.0: dl = Quaternion((dl * mid0).normalized(), roll * share) * dl
	var qs := [dp.inverse() * du, du.inverse() * dl, dl.inverse() * dh]
	for n2 in 3:
		var e: Array = _bj[o + 1 + n2]
		skel.set_bone_pose_rotation(e[0], e[1] * _q[o + 1 + n2].slerp((qs[n2] as Quaternion).normalized(), w) * e[2])
