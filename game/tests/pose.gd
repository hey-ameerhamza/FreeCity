extends Node3D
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
	fl.mesh.size = Vector2(40, 40)
	add_child(fl)
	var set := [["marcus", 0, 0.0, 0.0], ["elena", 0, 1.4, 0.0], ["kenji", 0, 1.4, .5], ["amara", 0, 5.5, 0.0], ["june", 0, 5.5, .5], ["viktor", 3, 0.0, 0.0], ["ines", 1, 0.0, 0.0], ["tomas", 2, 0.0, 0.0], ["walter", 6, 0.0, 0.0], ["dara", 4, 0.0, 0.0]]
	for i in set.size():
		var h := Human.new(set[i][0])
		h.position = Vector3((i % 5) * 1.6 - 3.2, 0, -3.0 if i < 5 else 0.0)
		h.rotation.y = -PI / 2 + .35
		add_child(h)
		h.mode = set[i][1]
		h.speed = set[i][2]
		for k in 90: h.animate(.016)
		h._phase = .4 + set[i][3] * TAU
		h.animate(.0001)
	var c := Camera3D.new()
	add_child(c)
	c.fov = 45
	c.look_at_from_position(Vector3(0, 2.6, 7.2), Vector3(0, .7, -1.2))
	for k in 5: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out + "/pose.png")
	get_tree().quit()
