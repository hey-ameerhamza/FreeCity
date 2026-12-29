extends Node
## All sound effects are synthesised at start-up, so nothing needs licensing.

const RATE := 22050
var _cache := {}
var _loops := {}

func get_stream(n: String) -> AudioStream:
	if not _cache.has(n): _cache[n] = _make(n)
	return _cache[n]

func at(n: String, p: Vector3, db := 0.0, pitch := 1.0) -> void:
	if DisplayServer.get_name() == "headless": return
	var a := AudioStreamPlayer3D.new()
	a.stream = get_stream(n)
	a.volume_db = db
	a.pitch_scale = pitch
	a.unit_size = 6.0
	a.bus = "Effects"
	add_child(a)
	a.global_position = p
	a.finished.connect(a.queue_free)
	a.play()

func ui(n: String, db := -8.0) -> void:
	if DisplayServer.get_name() == "headless": return
	var a := AudioStreamPlayer.new()
	a.stream = get_stream(n)
	a.volume_db = db
	a.bus = "Effects"
	add_child(a)
	a.finished.connect(a.queue_free)
	a.play()

## Fades a named background loop (rain, city, wind) towards a level.
func ambience(n: String, level: float) -> void:
	if DisplayServer.get_name() == "headless": return
	if not _loops.has(n):
		var a := AudioStreamPlayer.new()
		a.stream = get_stream(n)
		a.bus = "Ambience"
		a.volume_db = -60
		add_child(a)
		a.play()
		_loops[n] = a
	var p: AudioStreamPlayer = _loops[n]
	p.volume_db = lerpf(p.volume_db, linear_to_db(maxf(level, .001)), .05)

func _make(n: String) -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = hash(n)
	var s := PackedFloat32Array()
	var loop := false
	match n:
		"engine":
			loop = true
			s.resize(RATE)
			var ph := []
			for h in 14: ph.append(r.randf() * TAU)
			for i in s.size():
				var t := float(i) / RATE
				var x := 0.0
				for h in 14: x += sin(TAU * 38.0 * (h + 1) * .5 * t * 1.0 + ph[h]) * [.5, 1, .35, .7, .3, .42, .16, .3, .1, .16, .08, .1, .05, .06][h]
				s[i] = tanh(x * .55) * .55
		"skid":
			loop = true
			s.resize(RATE)
			var lp := 0.0
			for i in s.size():
				lp = lerpf(lp, r.randf_range(-1, 1), .35)
				s[i] = (lp * .5 + sin(TAU * 830 * i / RATE + sin(TAU * 31 * i / RATE) * 2.0) * .22) * .7
		"horn":
			s.resize(int(RATE * .55))
			for i in s.size():
				var t := float(i) / RATE
				var e := minf(1, t * 60) * minf(1, (.55 - t) * 30)
				s[i] = tanh((sin(TAU * 415 * t) + sin(TAU * 523 * t) + .4 * sin(TAU * 1246 * t)) * 1.3) * .5 * e
		"crash":
			s.resize(int(RATE * .8))
			var lp := 0.0
			for i in s.size():
				var t := float(i) / RATE
				lp = lerpf(lp, r.randf_range(-1, 1), .5 * exp(-t * 5) + .05)
				s[i] = (lp * exp(-t * 6) * 1.6 + sin(TAU * 71 * t) * exp(-t * 14) + (sin(TAU * 1870 * t) + sin(TAU * 2710 * t)) * .1 * exp(-t * 9))
		"step":
			s.resize(int(RATE * .11))
			var lp := 0.0
			for i in s.size():
				var t := float(i) / RATE
				lp = lerpf(lp, r.randf_range(-1, 1), .22)
				s[i] = lp * exp(-t * 46) * 1.1 + sin(TAU * 92 * t) * exp(-t * 60) * .4
		"rain", "wind", "city":
			loop = true
			s.resize(RATE * 4)
			var a := 0.0
			var b := 0.0
			var f: float = {"rain": .55, "wind": .02, "city": .035}[n]
			for i in s.size():
				a = lerpf(a, r.randf_range(-1, 1), f)
				b = lerpf(b, a, f * 1.5)
				var mod := .75 + .25 * sin(TAU * i / s.size()) if n != "rain" else 1.0
				s[i] = (a * .32 if n == "rain" else b * 5.0) * mod
			for i in 2000:   # crossfade the seam
				var w := i / 2000.0
				s[i] = s[i] * w + s[s.size() - 2000 + i] * (1 - w)
			s.resize(s.size() - 2000)
		"click", "hover", "cash", "notify", "success", "door", "splash":
			var notes: Array = {"click": [[660, 0]], "hover": [[440, 0]], "cash": [[1568, 0], [2093, .07]], "notify": [[659, 0], [880, .09]], "success": [[523, 0], [659, .1], [784, .2], [1046, .32]], "door": [[95, 0], [70, .06]], "splash": [[60, 0]]}[n]
			s.resize(int(RATE * (float(notes[-1][1]) + .45)))
			for k: Array in notes:
				for i in range(int(k[1] * RATE), s.size()):
					var t := float(i) / RATE - float(k[1])
					var e := minf(1, t * 220) * exp(-t * (34.0 if n in ["click", "hover"] else 11.0))
					s[i] += (sin(TAU * k[0] * t) + .22 * sin(TAU * k[0] * 2.01 * t)) * e * (.12 if n == "hover" else .30)
			if n in ["door", "splash"]:
				var lp := 0.0
				for i in s.size():
					lp = lerpf(lp, r.randf_range(-1, 1), .25)
					s[i] += lp * exp(-float(i) / RATE * (22.0 if n == "door" else 6.0)) * .8
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	var bytes := PackedByteArray()
	bytes.resize(s.size() * 2)
	for i in s.size(): bytes.encode_s16(i * 2, int(clampf(s[i], -1, 1) * 32000))
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = s.size()
	return w
