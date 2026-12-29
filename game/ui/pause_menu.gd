class_name PauseMenu
extends Control
var _tab := "Overview"
var _nav := UI.vbox(6)
var _body := UI.vbox(12)

func _init(tab := "Overview") -> void: _tab = tab

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color(UI.INK, .93)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s: String in ["left", "right"]: m.add_theme_constant_override("margin_" + s, 90)
	for s: String in ["top", "bottom"]: m.add_theme_constant_override("margin_" + s, 64)
	add_child(m)
	var h := UI.hbox(70)
	m.add_child(h)
	_nav.custom_minimum_size.x = 230
	_nav.add_child(UI.title("Paused" if not Net.online() else "FreeCity", 46))
	_nav.add_child(UI.gap(14))
	_nav.add_child(UI.button("Resume", Game.hud.close_panel, true))
	for t: String in ["Overview", "Missions", "Inventory", "Vehicles", "Awards", "Settings"]: _nav.add_child(UI.button(t, func() -> void: _show(t)))
	_nav.add_child(UI.gap(14))
	_nav.add_child(UI.button("Leave session" if Net.online() else "Save and exit to menu", func() -> void:
		Game.save()
		World.scene.to_menu()))
	_nav.add_child(UI.button("Quit to Windows", func() -> void:
		Game.save()
		get_tree().quit()))
	h.add_child(_nav)
	h.add_child(UI.scroll(_body, Vector2(760, 0)))
	_show(_tab)

func _show(t: String) -> void:
	_tab = t
	for b in _nav.get_children(): if b is Button and b.text != "Resume": b.add_theme_color_override("font_color", UI.PAINT if b.text == t else UI.TEXT)
	for c in _body.get_children(): c.queue_free()
	_body.add_child(UI.title(t, 40))
	var p := Game.p
	match t:
		"Overview":
			_stat("Name", p.name)
			_stat("Reputation", "Level %d, %d%% to the next" % [Game.level(), Game.level_progress() * 100])
			_stat("Cash", "$" + HUD.comma(p.cash))
			_stat("Missions finished", str(int(p.stats.missions)))
			_stat("Landmarks found", "%d of %d" % [p.found.size(), Landmarks.LIST.size()])
			_stat("Walked", "%.1f km" % (p.stats.walked / 1000.0))
			_stat("Driven", "%.1f km" % (p.stats.driven / 1000.0))
			_stat("Earned", "$" + HUD.comma(int(p.stats.earned)))
		"Missions":
			var ms: Missions = World.scene.missions
			if ms.active != "":
				var d: Dictionary = Missions.DATA[ms.active]
				_card(d.title, ms.text(), "In progress", UI.PAINT)
				_body.add_child(UI.button("Abandon mission", func() -> void:
					ms.abandon()
					_show("Missions")))
			for id: String in ms.available():
				var d: Dictionary = Missions.DATA[id]
				_card(d.title, d.brief, "$%s" % HUD.comma(d.cash), UI.PAINT if d.kind == "story" else UI.GOOD, func() -> void:
					World.scene.set_waypoint(Missions.place(d.at))
					Game.hud.close_panel())
			for id: String in Missions.DATA: if ms.done(id): _card(Missions.DATA[id].title, "Finished", "", UI.LINE)
		"Inventory":
			if p.inventory.is_empty(): _body.add_child(UI.label("Your pockets are empty. Supermarkets and cafés sell food, drink and tools.", 18, UI.MUTED))
			for id: String in p.inventory:
				var it: Dictionary = Businesses.ITEMS[id]
				_card(it.name, "Quantity %d" % p.inventory[id], "" if it.has("tool") else "Use", UI.ROUTE, Callable() if it.has("tool") else func() -> void:
					_consume(id)
					_show("Inventory"))
		"Vehicles":
			if p.vehicles.is_empty(): _body.add_child(UI.wrap(UI.label("You don't own a vehicle yet. Unlocked cars at the kerb can be borrowed; Calder Motor Co. sells new ones.", 18, UI.MUTED), 700))
			for v: Dictionary in p.vehicles: _card(Businesses.VEHICLES[v.model].name, "Condition %d%%. Engine %d, brakes %d, tyres %d" % [v.health, v.upgrades.engine, v.upgrades.brakes, v.upgrades.tyres], "Garages deliver", Color.html(v.paint).lightened(.2))
		"Awards":
			for a: String in Game.ACHIEVEMENTS:
				var d: Array = Game.ACHIEVEMENTS[a]
				_card(d[0], d[1], "Earned" if a in p.achievements else "%d rep" % d[2], UI.PAINT if a in p.achievements else UI.LINE)
		"Settings": _body.add_child(SettingsPanel.new())

func _consume(id: String) -> void:
	var it: Dictionary = Businesses.ITEMS[id]
	var pl := Game.player as Player
	if it.has("repair"):
		if pl.vehicle == null:
			Game.toast.emit("Nothing to repair", "Sit in the car you want to fix.", "warn")
			return
		pl.vehicle.health = minf(100, pl.vehicle.health + it.repair)
	pl.health = minf(100, pl.health + it.get("health", 0))
	pl.stamina = minf(100, pl.stamina + it.get("stamina", 0))
	Game.p.health = pl.health
	Game.give(id, -1)
	Sfx.ui("notify")

func _stat(k: String, v: String) -> void:
	var h := UI.hbox()
	h.add_child(UI.grow(UI.label(k, 19, UI.MUTED)))
	h.add_child(UI.label(v, 21, UI.TEXT, "SemiBold"))
	_body.add_child(h)
	var l := ColorRect.new()
	l.color = UI.LINE
	l.custom_minimum_size.y = 1
	_body.add_child(l)

func _card(t: String, sub: String, right: String, c: Color, cb := Callable()) -> void:
	var b := UI.button("", cb)
	b.custom_minimum_size.y = 74
	b.add_theme_stylebox_override("normal", UI.box(UI.RAISED, 4, 12, c, 4))
	b.add_theme_stylebox_override("hover", UI.box(Color("2e363c") if cb.is_valid() else UI.RAISED, 4, 12, c, 4))
	var h := UI.hbox(14)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 20
	h.offset_right = -18
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UI.vbox(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UI.label(t, 21, UI.TEXT, "SemiBold"))
	v.add_child(UI.label(sub, 16, UI.MUTED))
	h.add_child(UI.grow(v))
	h.add_child(UI.label(right, 18, UI.TEXT))
	b.add_child(h)
	_body.add_child(b)
