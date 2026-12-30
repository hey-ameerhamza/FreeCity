class_name Dashboard
extends Node3D
## Working instruments for the car being driven: speed, revs, gear and a moving
## map on the centre screen. Two small viewports, drawn only in first person.

var car: Vehicle
var _dial: SubViewport
var _face: Face

class Face extends Control:
	var car: Vehicle
	func _process(_dt: float) -> void: queue_redraw()
	func _dial(c: Vector2, r: float, v: float, top: float, step: float, label: String) -> void:
		var a0 := PI * .75
		var a1 := PI * 2.25
		draw_arc(c, r, a0, a1, 48, Color(.35, .38, .40), 2.0, true)
		var f := UI.font("SemiBold", true)
		var n := int(top / step)
		for i in n * 2 + 1:
			var a := lerpf(a0, a1, i / (n * 2.0))
			var d := Vector2.from_angle(a)
			draw_line(c + d * (r - (12 if i % 2 == 0 else 7)), c + d * r, Color(.9, .9, .86), 2.5 if i % 2 == 0 else 1.5, true)
			if i % 2 == 0: draw_string(f, c + d * (r - 27) + Vector2(-20, 6), str(int(i / 2 * step)), HORIZONTAL_ALIGNMENT_CENTER, 40, 17, Color(.85, .86, .83))
		var d := Vector2.from_angle(lerpf(a0, a1, clampf(v / top, 0, 1)))
		draw_line(c - d * 10, c + d * (r - 12), UI.PAINT, 4.0, true)
		draw_circle(c, 8, Color(.12, .13, .14))
		draw_string(f, c + Vector2(-50, r * .66), label, HORIZONTAL_ALIGNMENT_CENTER, 100, 15, Color(.6, .62, .62))
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(.012, .014, .016))
		var mph: bool = Settings.data.game.units == "mph"
		_dial(Vector2(112, 72), 64, car.rpm / 1000.0, 7, 1, "x1000")
		_dial(Vector2(400, 72), 64, car.kmh() * (.6214 if mph else 1.0), 160 if mph else 240, 40, "mph" if mph else "km/h")
		var f := UI.font("SemiBold", true)
		draw_string(f, Vector2(206, 74), "R" if car.forward_speed() < -.5 else str(car.gear + 1), HORIZONTAL_ALIGNMENT_CENTER, 100, 46, Color(.95, .95, .92))
		draw_string(f, Vector2(206, 104), World.scene.sky.clock() if World.scene else "", HORIZONTAL_ALIGNMENT_CENTER, 100, 19, Color(.6, .62, .62))
		if car.handbrake: draw_string(f, Vector2(206, 26), "BRAKE", HORIZONTAL_ALIGNMENT_CENTER, 100, 17, Color(.95, .25, .18))
		if car.health < 35: draw_string(f, Vector2(206, 128), "ENGINE", HORIZONTAL_ALIGNMENT_CENTER, 100, 17, UI.PAINT)

func setup(v: Vehicle) -> Dashboard:
	car = v
	return self

func _ready() -> void:
	_face = Face.new()
	_face.car = car
	_screen(_face, Vector2i(512, 134), Vector2(.285, .0746), car.spec.gauge)
	var m := MapView.new()
	m.mini = true
	_screen(m, Vector2i(320, 184), Vector2(.245, .141), car.spec.tablet)

func _screen(c: Control, px: Vector2i, size: Vector2, at: Array) -> void:
	var vp := SubViewport.new()
	vp.size = px
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	c.size = px
	vp.add_child(c)
	add_child(vp)
	var q := QuadMesh.new()
	q.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.roughness = .25
	m.emission_enabled = true
	m.emission_texture = vp.get_texture()
	m.emission_energy_multiplier = .9
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.position = Vector3(at[0], at[1], float(at[2]) + .004)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
