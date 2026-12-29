class_name MapScreen
extends Control
func _ready() -> void:
	var m := MapView.new()
	m.mini = false
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	if Game.player: m.center = Vector2(Game.player.global_position.x, Game.player.global_position.z)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 6, 18))
	var v := UI.vbox(8)
	v.add_child(UI.title("City map", 30))
	v.add_child(UI.label("%d of %d landmarks found" % [Game.p.found.size(), Landmarks.LIST.size()], 16, UI.MUTED))
	v.add_child(UI.gap(4))
	for t: String in Businesses.TYPES:
		var b: Dictionary = Businesses.TYPES[t]
		v.add_child(UI.button(b.label, func() -> void:
			var best: CityLayout.Lot = null
			var o := Vector2(Game.player.global_position.x, Game.player.global_position.z)
			for l in CityLayout.shared().businesses: if l.business == t and (best == null or l.pos.distance_to(o) < best.pos.distance_to(o)): best = l
			World.scene.set_waypoint(best.door_world())
			m.center = best.pos
			m.zoom = maxf(m.zoom, 1.2)))
	v.add_child(UI.gap(4))
	v.add_child(UI.button("Clear route", func() -> void: World.scene.set_waypoint(Vector3.INF)))
	v.add_child(UI.wrap(UI.label("Right-click sets a destination. Scroll to zoom, drag to move.", 15, UI.MUTED), 200))
	p.add_child(v)
	add_child(p)
	p.position = Vector2(28, 28)
