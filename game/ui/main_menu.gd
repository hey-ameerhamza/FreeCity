class_name MainMenu
extends CanvasLayer
var boot: Node
var _side := UI.vbox(8)
var _page := UI.vbox(14)
var _frame: PanelContainer
var _root := Control.new()
var _cur := ""
var _note: Label
var _mode := "squad"
var _model: Human

func _ready() -> void:
	layer = 10
	_root.theme = UI.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var shade := TextureRect.new()
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.colors = PackedColorArray([Color(UI.INK, .92), Color(UI.INK, 0)])
	shade.texture = g
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 620
	_root.add_child(shade)
	_side.position = Vector2(90, 90)
	_side.custom_minimum_size.x = 270
	_root.add_child(_side)
	_side.add_child(UI.title("FreeCity", 92))
	_side.add_child(UI.gap(26))
	var on: bool = Game.has_save() and Game.p.pos != [0.0, 0.0, 0.0]
	_side.add_child(UI.button("Continue" if on else "Start in the city", boot.start, true))
	if on: _side.add_child(UI.button("New game", func() -> void: open("New game")))
	for t: String in ["Play online", "Character", "Settings", "Credits"]: _side.add_child(UI.button(t, func() -> void: open(t)))
	_side.add_child(UI.button("Quit", func() -> void: get_tree().quit()))
	_note = UI.wrap(UI.label("", 17, UI.BAD), 270)
	_side.add_child(_note)
	_frame = PanelContainer.new()
	_frame.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 6, 30))
	_frame.add_child(_page)
	_frame.visible = false
	_root.add_child(_frame)
	var ver := UI.label("Version %s" % ProjectSettings.get_setting("application/config/version"), 14, UI.MUTED)
	_root.add_child(ver)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	ver.position = Vector2(90, ver.position.y - 44)
	Net.party_changed.connect(func() -> void: if _cur == "Play online": open(_cur))
	Net.account_changed.connect(func() -> void: if _cur == "Play online": open(_cur))
	UI.appear(_root)

func notice(t: String) -> void: _note.text = t

func open(t: String) -> void:
	# Keep typing uninterrupted while the party poll refreshes the page.
	var f := get_viewport().gui_get_focus_owner()
	if t == _cur and f is LineEdit and f.text != "": return
	_cur = t
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	_model = null
	_page.add_child(UI.title(t, 40))
	match t:
		"New game":
			_page.add_child(UI.wrap(UI.label("This replaces your saved game: cash, vehicles and mission progress. Your settings stay.", 18, UI.MUTED), 480))
			var h := UI.hbox()
			h.add_child(UI.button("Erase and start over", func() -> void:
				var who: Array = [Game.p.name, Game.p.character]
				Game.p = Game.fresh()
				Game.p.name = who[0]
				Game.p.character = who[1]
				boot.start(), true))
			h.add_child(UI.button("Keep my game", close))
			_page.add_child(h)
		"Character": _character()
		"Settings": _page.add_child(SettingsPanel.new())
		"Credits": _page.add_child(UI.scroll(UI.wrap(UI.label(FileAccess.get_file_as_string("res://CREDITS.txt"), 16, UI.MUTED), 560), Vector2(600, 440)))
		"Play online": _online()
	if t != "New game": _page.add_child(UI.button("Back", close))
	if not _frame.visible:
		_frame.visible = true
		UI.appear(_frame)
	_place.call_deferred()

func _place() -> void:
	_frame.reset_size()
	_frame.position = Vector2(430, maxf(40, (_root.size.y - _frame.size.y) * .5))

func close() -> void:
	_cur = ""
	_frame.visible = false

func _process(dt: float) -> void: if is_instance_valid(_model) and _model: _model.animate(dt)

func _character() -> void:
	var h := UI.hbox(26)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.custom_minimum_size = Vector2(300, 470)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.transparent_bg = true
	box.add_child(vp)
	h.add_child(box)
	var e := WorldEnvironment.new()
	e.environment = Environment.new()
	e.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.environment.ambient_light_color = Color(.55, .58, .65)
	e.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	vp.add_child(e)
	for l: Array in [[Vector3(-.6, .7, 0), 1.7, Color(1, .92, .8)], [Vector3(-.3, -2.4, 0), 1.1, Color(.6, .75, 1)]]:
		var s := DirectionalLight3D.new()
		s.rotation = l[0]
		s.light_energy = l[1]
		s.light_color = l[2]
		vp.add_child(s)
	var cam := Camera3D.new()
	cam.fov = 30
	cam.position = Vector3(0, .98, -4.0)
	cam.rotation.y = PI
	vp.add_child(cam)
	_model = Human.new(Game.p.character)
	_model.rotation.y = .25
	vp.add_child(_model)
	_model.set_outfit(Human.OUTFITS[Game.p.outfit])
	var v := UI.vbox(8)
	v.custom_minimum_size.x = 300
	v.add_child(UI.label("Your name", 16, UI.MUTED))
	var n := LineEdit.new()
	n.text = Game.p.name
	n.max_length = 20
	n.editable = not Net.signed_in()
	n.text_changed.connect(func(t: String) -> void:
		Game.p.name = t.strip_edges() if t.strip_edges() != "" else "Newcomer"
		Game._dirty = true)
	v.add_child(n)
	v.add_child(UI.label("Who you are", 16, UI.MUTED))
	var grid := GridContainer.new()
	grid.columns = 2
	for c: String in Human.CAST:
		var b := UI.button(Human.NAMES[c], func() -> void:
			Game.p.character = c
			Game._dirty = true
			_cur = ""
			open("Character"), c == Game.p.character)
		b.custom_minimum_size = Vector2(146, 42)
		grid.add_child(b)
	v.add_child(grid)
	h.add_child(v)
	_page.add_child(h)

func _online() -> void:
	if not Net.signed_in():
		_page.add_child(UI.wrap(UI.label("Sign in to keep your progress online, add friends and start a party.", 18, UI.MUTED), 440))
		var u := LineEdit.new()
		u.placeholder_text = "Username"
		u.text = Settings.data.account.name
		u.max_length = 20
		var p := LineEdit.new()
		p.placeholder_text = "Password"
		p.secret = true
		var msg := UI.wrap(UI.label("", 16, UI.BAD), 440)
		var go := func(create: bool) -> void:
			msg.text = "Connecting"
			if not await Net.sign_in(u.text.strip_edges(), p.text, create) and is_instance_valid(msg): msg.text = Net.last_error
		_page.add_child(u)
		_page.add_child(p)
		var h := UI.hbox()
		h.add_child(UI.button("Sign in", func() -> void: go.call(false), true))
		h.add_child(UI.button("Create account", func() -> void: go.call(true)))
		_page.add_child(h)
		_page.add_child(msg)
		return
	var cols := UI.hbox(40)
	var left := UI.vbox(10)
	left.custom_minimum_size.x = 400
	var right := UI.vbox(8)
	right.custom_minimum_size.x = 290
	cols.add_child(left)
	cols.add_child(right)
	_page.add_child(cols)
	if Net.party.is_empty():
		left.add_child(UI.label("Party size", 16, UI.MUTED))
		var modes := UI.hbox(8)
		for m: String in ["solo", "duo", "squad"]:
			modes.add_child(UI.grow(UI.button(m.capitalize(), func() -> void:
				_mode = m
				open(_cur), m == _mode)))
		left.add_child(modes)
		left.add_child(UI.button("Create a private party", func() -> void: _do("/v1/party/create", {"mode": _mode}), true))
		left.add_child(UI.button("Find players" if _mode != "solo" else "Play solo online", func() -> void: _do("/v1/matchmaking/join", {"mode": _mode})))
		left.add_child(UI.gap(6))
		left.add_child(UI.label("Have a code?", 16, UI.MUTED))
		var h := UI.hbox()
		var code := LineEdit.new()
		code.placeholder_text = "Invitation code"
		code.max_length = 6
		h.add_child(UI.grow(code))
		h.add_child(UI.button("Join party", func() -> void:
			var c := code.text.strip_edges().to_upper()
			code.text = ""
			_do("/v1/party/join", {"code": c})))
		left.add_child(h)
		for i: Dictionary in Net.invites:
			left.add_child(UI.button("Join %s's %s" % [i.from, i.mode], func() -> void: _do("/v1/party/join", {"code": i.code}), true))
	else:
		var p := Net.party
		left.add_child(UI.label("Searching for players" if p.searching else "%s party" % str(p.mode).capitalize(), 20))
		var h := UI.hbox(16)
		h.add_child(UI.label(p.code, 58, UI.PAINT, "SemiBold", true))
		var copy := UI.button("Copy code", func() -> void: DisplayServer.clipboard_set(p.code))
		copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(copy)
		left.add_child(h)
		var mine := false
		var ready_all := true
		for m: Dictionary in p.members:
			var r := UI.hbox()
			r.add_child(UI.grow(UI.label(m.username + ("  host" if m.host else ""), 19)))
			r.add_child(UI.label("Ready" if m.ready else "Not ready", 17, UI.GOOD if m.ready else UI.MUTED))
			left.add_child(r)
			if m.username == Net.account.username: mine = m.ready
			ready_all = ready_all and (m.ready or m.host)
		for k in int(p.size) - p.members.size(): left.add_child(UI.label("Open slot", 19, Color(UI.MUTED, .5)))
		var host: bool = p.host == Net.account.username
		if host and not p.searching:
			var b := UI.button("Start session", func() -> void: _do("/v1/party/start"), true)
			b.disabled = not ready_all
			left.add_child(b)
		elif not host: left.add_child(UI.button("Not ready" if mine else "I'm ready", func() -> void: _do("/v1/party/ready", {"ready": not mine}), not mine))
		left.add_child(UI.button("Leave party", func() -> void: _do("/v1/party/leave")))
	right.add_child(UI.label("Friends", 16, UI.MUTED))
	if Net.friends.is_empty(): right.add_child(UI.wrap(UI.label("Add someone by username to see them here.", 16, UI.MUTED), 280))
	for f: Dictionary in Net.friends:
		var r := UI.hbox(8)
		r.add_child(UI.grow(UI.label(f.username, 18, UI.TEXT if f.online else UI.MUTED)))
		if f.status == "incoming": r.add_child(UI.button("Accept", func() -> void: _do("/v1/friends/add", {"username": f.username}), true))
		elif f.status == "outgoing": r.add_child(UI.label("Requested", 16, UI.MUTED))
		elif not Net.party.is_empty() and f.online: r.add_child(UI.button("Invite", func() -> void: _do("/v1/party/invite", {"username": f.username})))
		else: r.add_child(UI.label("Online" if f.online else "Offline", 16, UI.GOOD if f.online else UI.MUTED))
		right.add_child(r)
	var add := UI.hbox(8)
	var who := LineEdit.new()
	who.placeholder_text = "Username"
	add.add_child(UI.grow(who))
	add.add_child(UI.button("Add", func() -> void:
		var n := who.text.strip_edges()
		who.text = ""
		_do("/v1/friends/add", {"username": n})))
	right.add_child(add)
	right.add_child(UI.gap(6))
	right.add_child(UI.button("Sign out", Net.sign_out))

func _do(path: String, body := {}) -> void:
	_note.text = ""
	if not await Net.act(path, body): _note.text = Net.last_error
