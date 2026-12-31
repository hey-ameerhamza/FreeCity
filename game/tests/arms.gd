extends Node3D
## Close views of people holding, aiming and reloading weapons:
## godot --path game res://tests/arms.tscn -- <out.png> <front|side|close|melee>
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var e := WorldEnvironment.new()
	e.environment = Environment.new()
	e.environment.background_mode = Environment.BG_COLOR
	e.environment.background_color = Color(.5, .55, .6)
	e.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.environment.ambient_light_color = Color(.6, .62, .65)
	add_child(e)
	var l := DirectionalLight3D.new()
	l.rotation = Vector3(-.8, .7 if a[1] != "side" else -.7, 0)
	add_child(l)
	# weapon, aiming, pitch, speed, move angle, reload progress
	var rows := [["pistol", 0, 0.0, 0.0, 0.0, 1.0], ["pistol", 1, 0.0, 0.0, 0.0, 1.0], ["pistol", 1, .5, 1.8, 1.4, 1.0], ["pistol", 1, 0.0, 0.0, 0.0, .42], ["rifle", 0, 0.0, 0.0, 0.0, 1.0], ["rifle", 1, 0.0, 0.0, 0.0, 1.0], ["rifle", 1, -.4, 1.8, -1.4, 1.0], ["rifle", 0, 0.0, 5.2, 0.0, 1.0], ["bat", 0, 0.0, 1.8, 0.0, 1.0]]
	if a[1] == "close": rows = [rows[1], rows[5], rows[4]]
	if a[1] == "hands": rows = [["fists", 0, 0.0, 0.0, 0.0, 1.0], rows[1], rows[5], ["bat", 0, 0.0, 0.0, 0.0, 1.0]]
	if a[1] == "melee": rows = [["fists", 0, 0.0, 0.0, 0.0, 1.0], ["fists", 0, 0.0, 1.8, 0.0, 1.0], ["bat", 0, 0.0, 0.0, 0.0, 1.0], ["bat", 0, 0.0, 0.0, 0.0, 1.0]]
	var cam := Camera3D.new()
	add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var gap := 1.0 if a[1] in ["close", "hands"] else 1.45
	cam.size = (.9 if a[1] == "close" else 1.3) if a[1] in ["close", "hands"] else (gap * rows.size()) / 16.0 * 9.0
	var dir := Vector3(.25, .12, -1).normalized() if a[1] != "side" else Vector3(1, .12, -.45).normalized()
	for i in rows.size():
		var r: Array = rows[i]
		var h := Human.new(Human.CAST[i % 4])
		var side := Vector3.UP.cross(dir).normalized()
		h.position = side * (i - (rows.size() - 1) * .5) * gap * (.55 if a[1] in ["close", "hands"] else 1.0)
		add_child(h)
		h.hold(r[0])
		h.aiming = r[1] == 1
		h.look_pitch = r[2]
		h.speed = r[3]
		h.move_angle = r[4]
		h.guard = r[0] == "fists"
		for k in 90: h.animate(.016)
		if r[5] < 1.0:
			h.reload(1.0)
			for k in int(r[5] * 60): h.animate(1.0 / 60)
		if a[1] == "melee" and i > 1:
			h.play("swing")
			for k in (13 if i == 2 else 22): h.animate(.016)
		if r[0] == "pistol" and i == 1: print("muzzle ", h.muzzle() - h.global_position)
	var c := Vector3(0, 1.36 if a[1] == "close" else (1.3 if a[1] == "hands" else .95), 0)
	cam.look_at_from_position(c + dir * 12.0, c)
	for k in 4: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(a[0])
	get_tree().quit()
