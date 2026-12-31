class_name SettingsPanel
extends VBoxContainer
var _body := UI.vbox(10)
var _tabs := UI.hbox(8)
var _wait := ""
var _page := "Graphics"

func _ready() -> void:
	add_theme_constant_override("separation", 16)
	for t: String in ["Graphics", "World", "Audio", "Controls", "Gameplay"]: _tabs.add_child(UI.button(t, func() -> void: show_page(t)))
	add_child(_tabs)
	add_child(UI.scroll(_body, Vector2(640, 430)))
	show_page("Graphics")

func _row(name: String, c: Control) -> void:
	var h := UI.hbox(16)
	var l := UI.label(name, 18)
	h.add_child(UI.grow(l))
	c.custom_minimum_size.x = 260
	h.add_child(c)
	_body.add_child(h)

func _pick(name: String, opts: Array, cur: Variant, cb: Callable) -> void:
	var o := OptionButton.new()
	for i in opts.size():
		o.add_item(str(opts[i]))
		if str(opts[i]) == str(cur): o.select(i)
	o.item_selected.connect(func(i: int) -> void:
		Sfx.ui("click")
		cb.call(opts[i]))
	_row(name, o)

func _slide(name: String, a: float, b: float, cur: float, cb: Callable, fmt := "%d%%", mul := 100.0) -> void:
	var h := UI.hbox(12)
	var s := HSlider.new()
	s.min_value = a
	s.max_value = b
	s.step = (b - a) / 40.0
	s.value = cur
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := UI.label(fmt % (cur * mul), 16, UI.MUTED)
	l.custom_minimum_size.x = 52
	s.value_changed.connect(func(x: float) -> void:
		l.text = fmt % (x * mul)
		cb.call(x))
	h.add_child(UI.grow(s))
	h.add_child(l)
	_row(name, h)

func show_page(p: String) -> void:
	_page = p
	for i in _tabs.get_child_count():
		var b := _tabs.get_child(i) as Button
		b.add_theme_color_override("font_color", UI.PAINT if b.text == p else UI.TEXT)
	for c in _body.get_children(): c.queue_free()
	var d := Settings.data
	match p:
		"Graphics":
			_pick("Quality preset", ["Low", "Medium", "High"], d.video.preset, func(v: String) -> void: Settings.put("video", "preset", v))
			_pick("Resolution", ["1280x720", "1366x768", "1600x900", "1920x1080", "2560x1440", "3840x2160"], d.video.resolution, func(v: String) -> void: Settings.put("video", "resolution", v))
			_pick("Display", ["Windowed", "Fullscreen"], "Fullscreen" if d.video.fullscreen else "Windowed", func(v: String) -> void: Settings.put("video", "fullscreen", v == "Fullscreen"))
			_pick("Frame limit", ["Unlimited", "30", "60", "90", "120", "144"], "Unlimited" if d.video.fps_limit == 0 else str(d.video.fps_limit), func(v: String) -> void: Settings.put("video", "fps_limit", int(v)))
			_pick("Vertical sync", ["On", "Off"], "On" if d.video.vsync else "Off", func(v: String) -> void: Settings.put("video", "vsync", v == "On"))
			_slide("Render scale", .5, 1.0, d.video.scale, func(v: float) -> void: Settings.put("video", "scale", v))
			var cur := RenderingServer.get_current_rendering_method()
			var names := {"mobile": "Standard (Vulkan)", "forward_plus": "Advanced (Vulkan)", "gl_compatibility": "Compatible (OpenGL)"}
			_pick("Renderer, restarts the game", names.values(), names[cur], func(v: String) -> void:
				var m: String = names.find_key(v)
				if m == cur: return
				Settings.put("video", "renderer", m)
				Game.save()
				OS.set_restart_on_exit(true, ["--rendering-method", m])
				get_tree().quit())
		"World":
			var w: SkyWeather = World.scene.sky if World.scene else null
			var here: bool = World.scene != null and World.scene.player != null
			if Net.online(): _body.add_child(UI.wrap(UI.label("In an online session everyone shares the server's weather and clock. Your own choices apply again when you leave.", 17, UI.MUTED), 600))
			_pick("Weather", ["Automatic"] + SkyWeather.KINDS.keys().map(func(k: String) -> String: return k.capitalize()), d.world.weather, func(v: String) -> void:
				Settings.put("world", "weather", v)
				if here and not Net.online(): w.choose(v))
			if here and not Net.online(): _slide("Time of day", 0, 23.75, w.hour, func(v: float) -> void:
				w.hour = v
				w.apply(), "%.1f h", 1.0)
			_pick("Time passes", ["On", "Off"], "On" if d.world.flow else "Off", func(v: String) -> void: Settings.put("world", "flow", v == "On"))
			var days := {"12 minutes": 12.0, "24 minutes": 24.0, "36 minutes": 36.0, "1 hour": 60.0, "2 hours": 120.0}
			_pick("Length of a day", days.keys(), days.find_key(d.world.day), func(v: String) -> void: Settings.put("world", "day", days[v]))
		"Audio":
			for k: String in ["master", "effects", "ambience", "music"]: _slide(k.capitalize(), 0, 1, d.audio[k], func(v: float) -> void: Settings.put("audio", k, v))
		"Controls":
			_slide("Mouse sensitivity", .05, 1, d.game.sensitivity, func(v: float) -> void: Settings.put("game", "sensitivity", v))
			_pick("Invert vertical look", ["Off", "On"], "On" if d.game.invert_y else "Off", func(v: String) -> void: Settings.put("game", "invert_y", v == "On"))
			for m: Array in [["Attack / shoot", "Left mouse button"], ["Aim, or kick when unarmed", "Right mouse button"], ["Next weapon", "Mouse wheel"]]:
				var b := Button.new()
				b.text = m[1]
				b.disabled = true
				_row(m[0], b)
			for a: String in Settings.ACTIONS:
				var b := Button.new()
				b.text = Settings.key_name(a)
				b.pressed.connect(func() -> void:
					_wait = a
					b.text = "Press a key")
				_row(Settings.ACTION_LABELS[a], b)
		"Gameplay":
			_slide("Field of view", 55, 95, d.game.fov, func(v: float) -> void: Settings.put("game", "fov", v), "%d°", 1.0)
			_pick("Pace on foot", ["Walk", "Jog"], "Jog" if d.game.jog else "Walk", func(v: String) -> void: Settings.put("game", "jog", v == "Jog"))
			_pick("Speed units", ["km/h", "mph"], d.game.units, func(v: String) -> void: Settings.put("game", "units", v))
			_pick("Heads-up display", ["On", "Off"], "On" if d.game.hud else "Off", func(v: String) -> void: Settings.put("game", "hud", v == "On"))
			_pick("Camera shake", ["On", "Off"], "On" if d.game.camera_shake else "Off", func(v: String) -> void: Settings.put("game", "camera_shake", v == "On"))

func _input(e: InputEvent) -> void:
	if _wait != "" and e is InputEventKey and e.pressed:
		if e.physical_keycode != KEY_ESCAPE: Settings.rebind(_wait, e.physical_keycode)
		_wait = ""
		show_page("Controls")
		get_viewport().set_input_as_handled()
