class_name Motion
extends RefCounted
## Motion-capture and hand-made clips (see CREDITS.txt) prepared for our rig.
## Every clip becomes a table of parent-relative joint rotations plus the pelvis
## height at which the lowest foot rests on the ground.

const J := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"]
const PARENT := [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 0, 14, 15, 16, 0, 18, 19, 20]
const AIM := {"upperarm": "lowerarm", "lowerarm": "hand", "hand": "middle_01", "thigh": "calf", "calf": "foot"}

class Clip:
	var frames := 0
	var seconds := 1.0
	var stride := 0.0                 ## metres per cycle for the reference rig
	var speed := 0.0
	var q: Array = []                 ## frames x joints of Quaternion
	var y := PackedFloat32Array()     ## pelvis height, metres
	var sway := PackedVector2Array()
	var hit := -1.0                   ## seconds until a strike lands
	var way := 0.0                    ## direction of travel, radians left of straight ahead
	var touch := PackedByteArray()    ## bit 1: left foot planted, bit 2: right

static var clips := {}
static var leg := 1.0                 ## reference leg length

## How much flesh surrounds each joint, so that a lying body rests on the ground.
const BULK := {"pelvis": .115, "spine_03": .12, "head": .09, "upperarm": .06, "lowerarm": .045, "hand": .03, "calf": .055, "foot": .05, "ball": .02}

static func ready(skel: Skeleton3D) -> void:
	if clips.is_empty(): read(skel, "res://assets/motion/motion.json")

static func read(skel: Skeleton3D, path: String) -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var at := func(n: String) -> Vector3: return skel.get_bone_global_rest(skel.find_bone(n)).origin
	leg = (at.call("thigh_l") as Vector3).distance_to(at.call("calf_l")) + (at.call("calf_l") as Vector3).distance_to(at.call("foot_l"))
	# Rotations that carry our rest pose onto the capture's T-pose.
	var align: Array[Quaternion] = []
	for n: String in J:
		var base := n.trim_suffix("_l").trim_suffix("_r")
		if AIM.has(base):
			var side := n.right(2)
			var d: Array = data.dirs[n]
			align.append(Quaternion(((at.call(AIM[base] + side) as Vector3) - at.call(n)).normalized(), Vector3(d[0], d[1], d[2]).normalized()))
		else: align.append(Quaternion.IDENTITY)
	for id: String in data.clips:
		var s: Dictionary = data.clips[id]
		var c := Clip.new()
		c.frames = int(s.frames)
		c.seconds = s.seconds
		c.stride = float(s.stride) * leg
		c.speed = c.stride / c.seconds
		c.hit = float(s.get("hit", -1.0))
		var way: Array = s.get("way", [0.0, 1.0])
		c.way = atan2(way[0], way[1])
		var feet: Array[Vector3] = []              # left, right for every frame: x, height, z
		var free: bool = s.get("free", false)      # the feet leave the ground, or the body lies on it
		var low := PackedFloat32Array()
		var need := PackedFloat32Array()
		for f in c.frames:
			var g: Array[Quaternion] = []
			for j in J.size():
				var r: Array = s.rot[J[j]]
				g.append(Quaternion(r[f * 4], r[f * 4 + 1], r[f * 4 + 2], r[f * 4 + 3]).normalized() * align[j])
			var local: Array[Quaternion] = []
			for j in J.size(): local.append((g[j] if PARENT[j] < 0 else g[PARENT[j]].inverse() * g[j]).normalized())
			c.q.append(local)
			var m := INF
			for side: String in ["_l", "_r"]:
				var t := J.find("thigh" + side)
				var hip: Vector3 = at.call("thigh" + side)
				var knee: Vector3 = at.call("calf" + side)
				var ank: Vector3 = at.call("foot" + side)
				var ball: Vector3 = at.call("ball" + side)
				var p := g[0] * (hip - (at.call("pelvis") as Vector3)) + g[t] * (knee - hip) + g[t + 1] * (ank - knee)
				var heel := g[t + 2] * Vector3(0, -ank.y, -.055)
				var toe := g[t + 2] * Vector3(ball.x - ank.x, -ank.y, ball.z - ank.z)
				m = minf(m, p.y + minf(heel.y, toe.y))
				feet.append(Vector3(p.x, p.y + minf(heel.y, toe.y), p.z))
			low.append(-m)
			if free: need.append(_clearance(skel, g))
			c.sway.append(Vector2(s.sway[f * 2], s.sway[f * 2 + 1]) * leg)
		if free:   # follow the captured hips, touching down at the lowest point
			var off := -INF
			for f in c.frames: if float(s.hips[f]) > .8: off = maxf(off, low[f] - float(s.hips[f]) * leg)
			for f in c.frames: c.y.append(maxf(float(s.hips[f]) * leg + off - .012, need[f]))
		else: c.y = low
		# A foot is planted while it is on the ground and, in a gait, travelling backwards.
		var travel := Vector2(way[0], way[1])
		for i in c.frames:
			var bits := 0
			for side in 2:
				var at0 := feet[i * 2 + side]
				var nx := (i + 1) % c.frames if c.stride > 0.0 else mini(i + 1, c.frames - 1)
				var at1 := feet[nx * 2 + side]
				var go := Vector2(at1.x - at0.x, at1.z - at0.z) / (c.seconds / c.frames)
				if at0.y + c.y[i] > .035: continue
				if go.dot(travel) < -.25 * c.speed if c.stride > 0.0 else go.length() < .35: bits |= 1 << side
			c.touch.append(bits)
		clips[id] = c

## Pelvis height at which no part of the body is below the ground.
static func _clearance(skel: Skeleton3D, g: Array[Quaternion]) -> float:
	var p: Array[Vector3] = []
	var most := 0.0
	for j in J.size():
		var rest := skel.get_bone_global_rest(skel.find_bone(J[j])).origin
		if PARENT[j] < 0: p.append(Vector3.ZERO)
		else: p.append(p[PARENT[j]] + g[PARENT[j]] * (rest - skel.get_bone_global_rest(skel.find_bone(J[PARENT[j]])).origin))
		var bulk: float = BULK.get(J[j].trim_suffix("_l").trim_suffix("_r"), -1.0)
		if bulk > 0.0: most = maxf(most, bulk - p[j].y)
	return most
