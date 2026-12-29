extends Node3D
## Visual check: loads the city, renders named viewpoints, reports frame cost.
## godot --path game res://tests/shot.tscn -- <out dir> <hour> <weather> <x,y,z,tx,ty,tz> ...
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var city := City.new()
	add_child(city)
	var t0 := Time.get_ticks_msec()
	await city.setup()
	print("CITY setup ms ", Time.get_ticks_msec() - t0)
	var sky := SkyWeather.new()
	sky.city = city
	sky.running = false
	add_child(sky)
	sky.set_lamp_count(8)
	var cam := Camera3D.new()
	cam.far = 3000
	cam.near = .1
	cam.fov = 65
	add_child(cam)
	cam.make_current()
	for i in range(1, a.size()):
		# name;hour;weather;(x,y,z,tx,ty,tz | node i,j,di,dj[,side metres] | shop title)
		var q := a[i].split(";")
		sky.hour = float(q[1])
		sky.set_weather(q[2], true)
		var p := q[3].split_floats(",")
		if p.size() == 6: cam.look_at_from_position(Vector3(p[0], p[1], p[2]), Vector3(p[3], p[4], p[5]))
		elif p.size() >= 4:
			var n0: Vector2 = city.layout.nodes[CityLayout.nid(int(p[0]), int(p[1]))]
			var n1: Vector2 = city.layout.nodes[CityLayout.nid(int(p[0] + p[2]), int(p[1] + p[3]))]
			var d := (n1 - n0).normalized()
			var e := n0 + d * 14.0 + Vector2(-d.y, d.x) * (p[4] if p.size() > 4 else 7.0)
			cam.look_at_from_position(Vector3(e.x, 1.75, e.y), Vector3(n1.x, 5.0, n1.y))
		else:
			for l in city.layout.businesses:
				if l.title == q[3]:
					var o := l.to_world(-2.5, 9.0)
					cam.look_at_from_position(Vector3(o.x, 1.8, o.y), Vector3(l.pos.x, 2.2, l.pos.y))
				elif l.title == q[3].trim_prefix("in "):
					var o := l.to_world(-l.w * .5 + 1.2, -1.2)
					var t := l.to_world(l.w * .25, -l.d + 3.0)
					cam.look_at_from_position(Vector3(o.x, 2.2, o.y), Vector3(t.x, 1.1, t.y))
		await city.preload_around(cam.position)
		for k in 20: await get_tree().process_frame
		var t1 := Time.get_ticks_usec()
		for k in 20: await get_tree().process_frame
		var ms := (Time.get_ticks_usec() - t1) / 20000.0
		print("%s  frame %.1f ms  draws %d  tris %d" % [q[0], ms, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [a[0], q[0]])
	get_tree().quit()
