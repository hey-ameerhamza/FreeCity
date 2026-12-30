extends Node3D
## Film strips of the character animation: godot res://tests/pose.tscn -- <out dir>
func _ready() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var e := WorldEnvironment.new()
	e.environment = Environment.new()
	e.environment.background_mode = Environment.BG_COLOR
	e.environment.background_color = Color(.5, .55, .6)
	e.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.environment.ambient_light_color = Color(.6, .62, .65)
	add_child(e)
	var l := DirectionalLight3D.new()
	l.rotation = Vector3(-.8, .6, 0)
	l.shadow_enabled = true
	add_child(l)
	var fl := MeshInstance3D.new()
	fl.mesh = PlaneMesh.new()
	fl.mesh.size = Vector2(60, 60)
	add_child(fl)
	var rows := [["marcus", 0, 0.0], ["elena", 0, 1.4], ["kenji", 0, 3.4], ["amara", 0, 5.4], ["june", 3, 0.0]]
	for r in rows.size():
		for i in 8:
			var h := Human.new(rows[r][0])
			h.position = Vector3(i * 1.25 - 4.4, 0, r * 2.6 - 6.5)
			h.rotation.y = -PI / 2
			add_child(h)
			h.mode = rows[r][1]
			h.speed = rows[r][2]
			h._t = 0
			for k in 90: h.animate(.016)
			h._phase = TAU * i / 8.0
			h._t = i * 1.1
			h.animate(.0001)
			# Measured, not judged by eye: how far below or above the floor the feet are.
			var low := INF
			for b: String in ["ball_l", "ball_r"]: low = minf(low, (h.skel.global_transform * h.skel.get_bone_global_pose(h.skel.find_bone(b))).origin.y)
			if i == 0: print(rows[r][0], " speed ", rows[r][2], " ball heights:")
			printraw(" %.3f" % low)
		print("")
	var c := Camera3D.new()
	add_child(c)
	c.fov = 32
	c.look_at_from_position(Vector3(0, 9.0, 17), Vector3(0, .4, -1.6))
	for k in 5: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out + "/pose.png")
	get_tree().quit()
