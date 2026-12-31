extends Node3D
## Film strips of single clips, seen from the side, to choose and check captures:
## godot --path game res://tests/clips.tscn -- <out.png> <motion.json> <clip>[@yaw] ...
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var first := Human.new("marcus")
	add_child(first)
	Motion.read(first.skel, a[1])
	first.free()
	var e := WorldEnvironment.new()
	e.environment = Environment.new()
	e.environment.background_mode = Environment.BG_COLOR
	e.environment.background_color = Color(.5, .55, .6)
	e.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.environment.ambient_light_color = Color(.6, .62, .65)
	add_child(e)
	var l := DirectionalLight3D.new()
	l.rotation = Vector3(-.9, .5, 0)
	l.shadow_enabled = true
	add_child(l)
	var rows := a.size() - 2
	for r in rows:
		var n := a[r + 2].split("@")
		var c: Motion.Clip = Motion.clips[n[0]]
		var base := Vector3(0, -r * 2.15, 0)
		var fl := MeshInstance3D.new()
		fl.mesh = BoxMesh.new()
		fl.mesh.size = Vector3(20, .02, 1.6)
		fl.position = base + Vector3(0, -.01, 0)
		add_child(fl)
		var t := Label3D.new()
		t.text = n[0]
		t.pixel_size = .006
		t.position = base + Vector3(-8.1, 1.75, .5)
		add_child(t)
		for i in 11:
			var h := Human.new(["marcus", "elena", "kenji"][r % 3])
			h.position = base + Vector3(i * 1.55 - 7.75, 0, 0)
			h.rotation.y = -PI / 2 + (float(n[1]) if n.size() > 1 else 0.0)
			add_child(h)
			h.show_clip(c, i / 10.0 * (c.frames - 1))
	var cam := Camera3D.new()
	add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = rows * 2.15 + .1
	cam.look_at_from_position(Vector3(0, 1.0 - (rows - 1) * 1.075 + 2.0, 20), Vector3(0, 1.0 - (rows - 1) * 1.075, 0))
	for k in 4: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(a[0])
	get_tree().quit()
