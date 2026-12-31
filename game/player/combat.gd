class_name Combat
extends Node
## The player's side of a fight: choosing a weapon, punching, kicking, aiming,
## shooting, reloading, and working out who or what was hit.

const COMBO := ["jab", "cross", "jab", "hook"]
const ACTS := ["", "jab", "cross", "hook", "kick", "kick_b", "swing", "shot", "reload", "fall", "hit_a", "hit_b"]
const BLOW := {"jab": .8, "cross": 1.1, "hook": 1.5, "kick": 1.6, "kick_b": 1.9, "swing": 1.0}
var pl: Player
var id := "fists"
var aiming := false            ## sights up because the player asked
var ready_t := 0.0             ## stays up this long after a shot
var hit_mark := 0.0
var spread := 0.0
var last_act := 0              ## shared with other players
var act_seq := 0
var on_target := false
var _cool := 0.0
var _combo := 0
var _guard_t := 0.0
var _reload := -1.0
var _want := ""                ## a blow asked for while the last one is finishing
var _victim: Pedestrian = null
var _leg := 0
var _held := false

func _ready() -> void:
	pl.human.struck.connect(_landed)
	if DisplayServer.get_name() != "headless": for n: String in ["shot", "boom", "punch", "whoosh"]: Sfx.get_stream(n)
	select(Game.p.weapon, true)

func spec() -> Dictionary: return Weapon.SPECS[id]
func gun() -> bool: return spec().has("rate")
func rounds() -> int: return int(Game.p.mags.get(id, 0))
func spare() -> int: return Game.count(spec().ammo) if gun() else 0
func raised() -> bool: return gun() and (aiming or ready_t > 0.0)
func reloading() -> bool: return _reload >= 0.0

func able() -> bool:
	return pl.vehicle == null and pl.seated == null and pl._alight >= 1.0 and pl.downed <= 0.0

func select(what: String, quiet := false) -> void:
	if not Weapon.SPECS.has(what) or (what == id and not quiet): return
	if what != "fists" and not what in Game.p.weapons: return
	id = what
	Game.p.weapon = what
	_reload = -1.0
	_cool = .35
	ready_t = 0.0
	_guard_t = 0.0
	pl.human.hold(what)
	if not quiet: Sfx.at("rack" if gun() else "click", pl.global_position + Vector3.UP, -12)

func cycle(by: int) -> void:
	var own: Array = Weapon.ORDER.filter(func(w: String) -> bool: return w == "fists" or w in Game.p.weapons)
	select(own[posmod(own.find(id) + by, own.size())])

func input(e: InputEvent) -> bool:
	if not able(): return false
	for i in Weapon.ORDER.size():
		if e.is_action_pressed("weapon_%d" % (i + 1)):
			select(Weapon.ORDER[i])
			return true
	if e.is_action_pressed("weapon_next"): cycle(1)
	elif e.is_action_pressed("weapon_prev"): cycle(-1)
	elif e.is_action_pressed("reload"): reload()
	elif e.is_action_pressed("attack"): attack()
	elif e.is_action_pressed("kick") or e.is_action_pressed("aim") and not gun(): kick()
	else: return false
	return true

func tell(a: String) -> void:
	last_act = ACTS.find(a)
	act_seq = (act_seq + 1) % 256

func _process(dt: float) -> void:
	_cool -= dt
	ready_t -= dt
	_guard_t -= dt
	hit_mark = maxf(0.0, hit_mark - dt * 4.0)
	spread = maxf(0.0, spread - dt * .05)
	var h := pl.human
	if not able():
		aiming = false
		ready_t = 0.0
		h.aiming = false
		h.guard = false
		_want = ""
		_reload = -1.0
		return
	aiming = gun() and pl._held("aim")
	h.aiming = raised()
	h.guard = id == "fists" and _guard_t > 0.0
	if gun():
		var look := _look(400.0)
		h.aim_at = look.at
		on_target = look.who != null
		if pl._held("attack") and _held: _pull()
	if not pl._held("attack"): _held = false
	if _reload >= 0.0:
		_reload -= dt
		if _reload < 0.0: _loaded()
	if _want != "" and (h.act == "" or h._act_t * h._act_rate > h._clip.hit + .10):
		var w := _want
		_want = ""
		_strike(w)

# --- Hand to hand ---------------------------------------------------------------

func attack() -> void:
	if gun():
		_held = true
		_pull()
	elif id == "bat": _blow("swing")
	else:
		if _guard_t <= 0.0: _combo = 0
		_blow(COMBO[_combo % COMBO.size()])

func kick() -> void:
	_leg += 1
	_blow("kick" if _leg % 2 else "kick_b")

func _blow(move: String) -> void:
	if pl.human.act in ["fall", "getup"] or not pl.is_on_floor(): return
	if pl.human.act != "" and pl.human._clip.hit > 0.0: _want = move
	else: _strike(move)

func _strike(move: String) -> void:
	_guard_t = 3.5
	if move in COMBO: _combo += 1
	_victim = _nearest(2.4)
	if _victim: pl.face = atan2(pl.global_position.x - _victim.global_position.x, pl.global_position.z - _victim.global_position.z)
	else: pl.face = pl.yaw
	pl.face_t = .5
	if _victim:
		var gap := _victim.global_position.distance_to(pl.global_position) - .95
		if gap > 0.0: pl.lunge = clampf(gap * 5.0, 0.0, 5.0)
	pl.human.play(move, 1.25 if move != "swing" else 1.35, move.begins_with("kick"), false, .10)
	tell(move)
	Sfx.at("whoosh", pl.global_position + Vector3.UP * 1.3, -10 if move != "swing" else -5, randf_range(.9, 1.2) if move != "swing" else .75)

func _nearest(r: float) -> Pedestrian:
	if World.scene == null: return null
	var best: Pedestrian = null
	var bs := INF
	for a: Pedestrian in World.scene.crowd.all:
		if a.is_down(): continue
		var to := a.global_position - pl.global_position
		if absf(to.y) > 1.2: continue
		to.y = 0
		var d := to.length()
		if d > r: continue
		var off := absf(wrapf(atan2(-to.x, -to.z) - pl.yaw, -PI, PI))
		if off > 1.3 and d > 1.2: continue
		if d + off < bs:
			bs = d + off
			best = a
	return best

func _landed(move: String) -> void:
	if not BLOW.has(move) or not able(): return
	var fwd := -pl.human.global_basis.z
	var s := spec() if move == "swing" else Weapon.SPECS.fists
	var power: float = s.damage * BLOW[move]
	var hit := false
	if World.scene: for a: Pedestrian in World.scene.crowd.all:
		if a.is_down(): continue
		var to := a.global_position - pl.global_position
		if absf(to.y) > 1.2: continue
		to.y = 0
		if to.length() > float(s.reach) + (.25 if move.begins_with("kick") else 0.0) or to.length() > .4 and to.normalized().dot(fwd) < .45: continue
		a.hit(power, fwd, false, pl.global_position, false, move.begins_with("kick") or move == "swing" or move == "hook" and randf() < .5)
		FX.puff(a.global_position + Vector3(0, 1.35, 0) - fwd * .15, fwd * .15, .08, Color(.8, .76, .7, .35), .25)
		hit = true
		if move != "swing": break
	if hit:
		hit_mark = 1.0
		Sfx.at("punch", pl.global_position + fwd + Vector3.UP * 1.3, 2 if move != "jab" else -2, randf_range(.85, 1.1) if move != "swing" else .7)
		pl._shake = maxf(pl._shake, .10)
		return
	var from := pl.global_position + Vector3.UP * 1.1
	var q := PhysicsRayQueryParameters3D.create(from, from + fwd * 1.1, 1 | 4, [pl.get_rid()])
	var r := pl.get_world_3d().direct_space_state.intersect_ray(q)
	if r:
		Sfx.at("thud", r.position, 0, .8)
		if r.collider is Vehicle: r.collider.health = maxf(5.0, r.collider.health - power * .05)

# --- Guns -----------------------------------------------------------------------

func _pull() -> void:
	if not able() or not gun() or _reload >= 0.0: return
	ready_t = 1.4
	if _cool > 0.0 or pl.human._aim < .85 and not pl.first_person: return
	if rounds() <= 0:
		_cool = .4
		if spare() > 0: reload()
		else:
			_held = false
			Sfx.at("click", pl.global_position + Vector3.UP, -6)
			Game.toast.emit("Out of ammunition", "Garages sell more.", "warn")
		return
	_fire()

func _fire() -> void:
	var s := spec()
	_cool = s.rate
	Game.p.mags[id] = rounds() - 1
	Game._dirty = true
	var wild: float = (float(s.spread) + spread) * (.35 if aiming else 1.6) * (1.0 + pl.velocity.length() * .25)
	var look := _look(s.range, wild)
	var from := pl.human.muzzle()
	var big: bool = s.two_handed
	FX.shot(from, look.at, big)
	Sfx.at("boom" if big else "shot", from, 14 if big else 10, randf_range(.95, 1.05))
	var w := pl.human.weapon
	FX.casing(w.global_transform * (s.eject as Vector3), w.global_basis.z, big, pl.global_position.y)
	pl.human.fired()
	tell("shot")
	spread = minf(.05, spread + .012 * float(s.kick))
	var k: float = s.kick
	pl.pitch = clampf(pl.pitch + .012 * k, -1.25, 1.1)
	pl.yaw += randf_range(-.004, .004) * k
	pl._shake = maxf(pl._shake, .05 * k)
	if look.who:
		var a: Pedestrian = look.who
		var dir: Vector3 = (look.at - from).normalized()
		FX.wound(look.at, dir)
		a.hit(s.damage * (3.0 if look.head else 1.0), dir, look.head, pl.global_position, true, big)
		hit_mark = 1.0
		Sfx.at("punch", look.at, -4, .8)
	elif look.solid:
		var metal: bool = look.solid is Vehicle or look.solid is AnimatableBody3D
		FX.impact(look.at, look.normal, metal)
		if look.solid is Vehicle: look.solid.health = maxf(5.0, look.solid.health - float(s.damage) * .12)
	if World.scene: World.scene.crowd.panic(pl.global_position, 45.0)

## What is under the crosshair: {at, normal, solid, who, head}
func _look(far: float, wild := 0.0) -> Dictionary:
	var c := pl.cam.global_transform
	var dir := -c.basis.z
	if wild > 0.0: dir = (dir + c.basis.x * randfn(0, wild) + c.basis.y * randfn(0, wild)).normalized()
	# Start level with the player, so nothing behind them is hit.
	var skip := maxf(0.0, (pl.global_position + Vector3.UP * 1.4 - c.origin).dot(dir) + .3) if not pl.first_person else .1
	var from := c.origin + dir * skip
	var out := {"at": from + dir * far, "normal": -dir, "solid": null, "who": null, "head": false}
	var q := PhysicsRayQueryParameters3D.create(from, out.at, 1 | 4, [pl.get_rid()])
	var r := pl.get_world_3d().direct_space_state.intersect_ray(q)
	var d := far
	if r:
		d = from.distance_to(r.position)
		out.at = r.position
		out.normal = r.normal
		out.solid = r.collider
	if World.scene:
		var p: Dictionary = World.scene.crowd.ray(from, dir, d)
		if p.who:
			out.at = from + dir * float(p.d)
			out.who = p.who
			out.head = p.head
	return out

func reload() -> void:
	if not gun() or _reload >= 0.0 or rounds() >= int(spec().mag) or spare() <= 0: return
	_reload = spec().reload
	pl.human.reload(_reload)
	tell("reload")
	Sfx.at("mag", pl.global_position + Vector3.UP * 1.2, -6)

func _loaded() -> void:
	var n := mini(int(spec().mag) - rounds(), spare())
	Game.p.mags[id] = rounds() + n
	Game.give(spec().ammo, -n)
	Sfx.at("rack", pl.global_position + Vector3.UP * 1.2, -6)
