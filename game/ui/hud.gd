class_name HUD
extends CanvasLayer
## In-game overlay: minimap, objective, status, prompts, conversations, panels.

var root := Control.new()
var play := Control.new()
var map: MapView
var _obj: Label
var _obj_box: PanelContainer
var _timer: Label
var _cash: Label
var _clock: Label
var _prompt: PanelContainer
var _prompt_t: Label
var _prompt_k: Label
var _speed: Label
var _unit: Label
var _gear: Label
var _car_box: Control
var _hp: ProgressBar
var _st: ProgressBar
var _area: Label
var _toasts: VBoxContainer
var _modal: Control
var _on_close := Callable()
var _shade := ColorRect.new()
var _turn: Label
var _chat_log: VBoxContainer
var _chat: LineEdit
var _fps: Label
var _where := -1
var _arms: Label
var _arms_n: Label
var _arms_box: Control
var _sight: Control
var _hurt := ColorRect.new()

func _ready() -> void:
	layer = 5
	root.theme = UI.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	play.set_anchors_preset(Control.PRESET_FULL_RECT)
	play.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(play)
	_build()
	_shade.color = Color.BLACK
	_shade.modulate.a = 0
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_shade)
	Game.toast.connect(toast)
	Game.cash_changed.connect(func(_a: int, d: int) -> void: _money(d))
	Net.chat.connect(func(who: String, t: String) -> void: _say(who, t))
	_money(0)

func _at(c: Control, preset: int, off: Vector2) -> Control:
	play.add_child(c)
	c.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	c.position += off
	c.grow_horizontal = [Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BOTH][1 if c.anchor_left == 1.0 else (2 if c.anchor_left == .5 else 0)]
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN if c.anchor_top == 1.0 else Control.GROW_DIRECTION_END
	return c

func _bar(c: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, 5)
	b.add_theme_stylebox_override("background", UI.box(Color(UI.INK, .75), 2))
	b.add_theme_stylebox_override("fill", UI.box(c, 2))
	return UI.grow(b)

## Crosshair: opens with spread, turns red on a person, flashes on a hit.
func _draw_sight() -> void:
	var pl := Game.player as Player
	if pl == null: return
	var c := pl.combat
	var at := _sight.size * .5
	if c.hit_mark > 0.0:
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]: _sight.draw_line(at + d * 7.0, at + d * 14.0, Color(1, 1, 1, c.hit_mark), 2.0, true)
	if not c.raised() and not (pl.first_person and c.gun()):
		if c.id == "fists" and not c.pl.human.guard: return
		_sight.draw_circle(at, 1.8, Color(1, 1, 1, .7), true, -1.0, true)
		return
	var col := Color(UI.BAD, .95) if c.on_target else Color(1, 1, 1, .9)
	var gap := 5.0 + c.spread * 420.0 + pl.velocity.length() * 2.0
	_sight.draw_circle(at, 1.6, col, true, -1.0, true)
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_sight.draw_line(at + d * gap, at + d * (gap + 9.0), Color(0, 0, 0, .45), 4.0)
		_sight.draw_line(at + d * gap, at + d * (gap + 9.0), col, 2.0)

func _build() -> void:
	var red := Shader.new()
	red.code = "shader_type canvas_item;\nuniform float amount = 0.0;\nvoid fragment() { vec2 p = UV - 0.5; COLOR = vec4(0.45, 0.02, 0.01, smoothstep(0.32, 0.75, length(p)) * amount); }"
	_hurt.material = ShaderMaterial.new()
	(_hurt.material as ShaderMaterial).shader = red
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	play.add_child(_hurt)
	_sight = Control.new()
	_sight.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sight.draw.connect(_draw_sight)
	play.add_child(_sight)
	var av := UI.vbox(-6)
	_arms_n = UI.label("", 46, UI.TEXT, "SemiBold", true)
	_arms = UI.label("", 19, UI.TEXT)
	for l: Label in [_arms_n, _arms]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color(UI.INK, .6))
		av.add_child(l)
	_arms_box = _at(av, Control.PRESET_BOTTOM_RIGHT, Vector2(-34, -26))
	var v := UI.vbox(6)
	_area = UI.label("", 20, UI.TEXT, "SemiBold", true)
	_area.add_theme_constant_override("outline_size", 6)
	_area.add_theme_color_override("font_outline_color", Color(UI.INK, .7))
	v.add_child(_area)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UI.box(UI.INK, 6, 3))
	map = MapView.new()
	map.custom_minimum_size = Vector2(268, 190)
	frame.add_child(map)
	v.add_child(frame)
	var bars := UI.hbox(4)
	_hp = _bar(UI.GOOD)
	_st = _bar(UI.ROUTE)
	bars.add_child(_hp)
	bars.add_child(_st)
	v.add_child(bars)
	_at(v, Control.PRESET_BOTTOM_LEFT, Vector2(28, -28))

	_obj_box = PanelContainer.new()
	_obj_box.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, .72), 4, 14, UI.PAINT, 4))
	var ov := UI.vbox(2)
	_obj = UI.wrap(UI.label("", 19), 300)
	_timer = UI.label("", 30, UI.PAINT, "SemiBold", true)
	ov.add_child(_obj)
	ov.add_child(_timer)
	_obj_box.add_child(ov)
	_at(_obj_box, Control.PRESET_TOP_LEFT, Vector2(28, 28))

	var tr := UI.vbox(0)
	_cash = UI.label("", 34, UI.TEXT, "SemiBold", true)
	_clock = UI.label("", 19, UI.TEXT)
	for l: Label in [_cash, _clock]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color(UI.INK, .6))
		tr.add_child(l)
	_fps = UI.label("", 14, UI.MUTED)
	_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr.add_child(_fps)
	_at(tr, Control.PRESET_TOP_RIGHT, Vector2(-28, 22))
	_toasts = UI.vbox(8)
	_toasts.custom_minimum_size.x = 330
	_at(_toasts, Control.PRESET_TOP_RIGHT, Vector2(-28, 130))

	_prompt = PanelContainer.new()
	_prompt.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, .8), 4, 9))
	var ph := UI.hbox(10)
	_prompt_k = UI.label("E", 18, UI.INK, "SemiBold")
	_prompt_k.add_theme_stylebox_override("normal", UI.box(UI.TEXT, 3, 6))
	_prompt_t = UI.label("", 19)
	ph.add_child(_prompt_k)
	ph.add_child(_prompt_t)
	_prompt.add_child(ph)
	_at(_prompt, Control.PRESET_CENTER_BOTTOM, Vector2(0, -130))

	var car := UI.vbox(0)
	_turn = UI.label("", 20, UI.TEXT, "SemiBold", true)
	_speed = UI.label("0", 76, UI.TEXT, "SemiBold", true)
	_unit = UI.label("km/h", 19, UI.MUTED)
	_gear = UI.label("", 19, UI.MUTED)
	for l: Label in [_turn, _speed, _unit, _gear]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_constant_override("outline_size", 7)
		l.add_theme_color_override("font_outline_color", Color(UI.INK, .55))
		car.add_child(l)
	_speed.add_theme_constant_override("line_spacing", -10)
	_car_box = _at(car, Control.PRESET_BOTTOM_RIGHT, Vector2(-34, -26))
	var cv := UI.vbox(6)
	cv.custom_minimum_size.x = 380
	_chat_log = UI.vbox(2)
	_chat = LineEdit.new()
	_chat.placeholder_text = "Message your session"
	_chat.max_length = 140
	_chat.visible = false
	_chat.text_submitted.connect(func(t: String) -> void:
		if t.strip_edges() != "": Net.send_chat(t.strip_edges())
		_close_chat())
	cv.add_child(_chat_log)
	cv.add_child(_chat)
	_at(cv, Control.PRESET_BOTTOM_LEFT, Vector2(330, -28))

func _say(who: String, t: String) -> void:
	var l := UI.wrap(UI.label("%s  %s" % [who, t], 17), 380)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color(UI.INK, .8))
	_chat_log.add_child(l)
	if _chat_log.get_child_count() > 7: _chat_log.get_child(0).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(12)
	tw.tween_property(l, "modulate:a", 0.0, 1.0)
	tw.tween_callback(l.queue_free)

func _close_chat() -> void:
	_chat.clear()
	_chat.visible = false
	release()

func hold() -> void:
	Game.ui_open += 1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func release() -> void:
	Game.ui_open = maxi(0, Game.ui_open - 1)
	if Game.ui_open == 0: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _money(d: int) -> void:
	_cash.text = "$%s" % comma(int(Game.p.cash))
	if d != 0:
		_cash.add_theme_color_override("font_color", UI.GOOD if d > 0 else UI.BAD)
		get_tree().create_timer(.9).timeout.connect(func() -> void: _cash.add_theme_color_override("font_color", UI.TEXT))

static func comma(n: int) -> String:
	var s := str(absi(n))
	var i := s.length() - 3
	while i > 0:
		s = s.insert(i, ",")
		i -= 3
	return ("-" if n < 0 else "") + s

func toast(t: String, body: String, kind: String) -> void:
	var c: Color = {"warn": UI.BAD, "good": UI.GOOD, "award": UI.PAINT, "mission": UI.PAINT}.get(kind, UI.ROUTE)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.box(Color(UI.INK, .86), 4, 13, c, 4))
	var v := UI.vbox(1)
	v.add_child(UI.label(t, 21, UI.TEXT, "SemiBold", true))
	if body != "": v.add_child(UI.wrap(UI.label(body, 16, UI.MUTED), 290))
	p.add_child(v)
	_toasts.add_child(p)
	if _toasts.get_child_count() > 4: _toasts.get_child(0).queue_free()
	UI.appear(p)
	if kind == "warn": Sfx.ui("notify", -14)
	var tw := p.create_tween()
	tw.tween_interval(4.6)
	tw.tween_property(p, "modulate:a", 0.0, .3)
	tw.tween_callback(p.queue_free)

func _process(_dt: float) -> void:
	var pl := Game.player as Player
	var w: Node3D = World.scene
	if pl == null or w == null: return
	play.visible = Settings.data.game.hud and _modal == null
	_clock.text = "%s  %s" % [w.sky.clock(), (w.sky.kind as String).capitalize()]
	_fps.text = "%d fps" % Engine.get_frames_per_second() if Engine.get_process_frames() % 20 == 0 else _fps.text
	_hp.value = pl.health
	_st.value = pl.stamina
	var d := CityLayout.shared().district_at(Vector2(pl.global_position.x, pl.global_position.z)) if Engine.get_process_frames() % 30 == 0 else _where
	if d != _where and d >= 0:
		_where = d
		_area.text = CityLayout.DISTRICT_NAMES[d]
	var ms: Missions = w.missions
	_obj_box.visible = ms.active != ""
	if ms.active != "":
		_obj.text = ms.text()
		_timer.visible = ms.timer > 0
		if ms.timer > 0: _timer.text = "%d:%02d" % [int(ms.timer) / 60, int(ms.timer) % 60]
	var key := ""
	var t := ""
	if pl.seated: key = "interact"; t = "Stand up"
	else:
		var ride := ""
		if pl.near_vehicle and is_instance_valid(pl.near_vehicle): ride = "Drive %s" % Businesses.VEHICLES[pl.near_vehicle.model].name
		elif pl.near_traffic: ride = "Take %s" % Businesses.VEHICLES[pl.near_traffic.model].name
		if pl.focus and is_instance_valid(pl.focus):
			key = "interact"
			t = pl.focus.prompt + ("      %s  %s" % [Settings.key_name("vehicle"), ride] if ride != "" else "")
		elif ride != "": key = "vehicle"; t = ride
	_prompt.visible = t != ""
	if t != "":
		_prompt_t.text = t
		_prompt_k.text = Settings.key_name(key)
	_car_box.visible = pl.vehicle != null
	_sight.visible = pl.combat.able()
	if _sight.visible: _sight.queue_redraw()
	_hurt.visible = pl.flash > .01
	(_hurt.material as ShaderMaterial).set_shader_parameter("amount", pl.flash * .8)
	_arms_box.visible = pl.vehicle == null and pl.combat.id != "fists"
	if _arms_box.visible:
		_arms.text = pl.combat.spec().name + ("   reloading" if pl.combat.reloading() else "")
		_arms_n.visible = pl.combat.gun()
		if pl.combat.gun(): _arms_n.text = "%d / %d" % [pl.combat.rounds(), pl.combat.spare()]
	if pl.vehicle:
		var mph: bool = Settings.data.game.units == "mph"
		_speed.text = str(int(pl.vehicle.kmh() * (.6214 if mph else 1.0)))
		_unit.text = "mph" if mph else "km/h"
		_gear.text = "%s  %d%%" % ["R" if pl.vehicle.forward_speed() < -.5 else "Gear %d" % (pl.vehicle.gear + 1), pl.vehicle.health]
		_turn.text = w.next_turn()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause"):
		if _chat.visible: _close_chat()
		elif _modal: close_panel()
		elif Game.ui_open == 0: open(PauseMenu.new())
		get_viewport().set_input_as_handled()
	elif Game.ui_open == 0:
		if e.is_action_pressed("map"): open(MapScreen.new())
		elif e.is_action_pressed("inventory"): open(PauseMenu.new("Inventory"))
		elif e.is_action_pressed("phone"): open(PauseMenu.new("Missions"))
		elif e.is_action_pressed("chat") and Net.online():
			hold()
			_chat.visible = true
			_chat.grab_focus()
			get_viewport().set_input_as_handled()
	elif _modal is MapScreen and e.is_action_pressed("map"): close_panel()

func open(c: Control, closed := Callable()) -> void:
	if _modal: _drop()
	else: hold()
	_modal = c
	_on_close = closed
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(c)
	root.move_child(_shade, -1)
	UI.appear(c)

func _drop() -> void:
	_modal.queue_free()
	_modal = null
	if _on_close.is_valid():
		var f := _on_close
		_on_close = Callable()
		f.call()

func close_panel() -> void:
	if _modal == null: return
	_drop()
	release()

func dialogue(who: String, text: String, options: Array, closed := Callable()) -> void:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.box(UI.PANEL, 6, 26))
	var v := UI.vbox(12)
	v.custom_minimum_size.x = 700
	v.add_child(UI.label(who, 26, UI.PAINT, "SemiBold", true))
	v.add_child(UI.wrap(UI.label(text, 21), 700))
	var row := UI.hbox(10)
	for i in options.size():
		var o: Array = options[i]
		var b := UI.button(o[0], func() -> void:
			var before := _modal
			_on_close = Callable()
			if (o[1] as Callable).is_valid(): o[1].call()
			if _modal == before: close_panel(), i == 0)
		row.add_child(b)
		if i == 0: b.ready.connect(b.grab_focus, CONNECT_DEFERRED)
	v.add_child(row)
	p.add_child(v)
	c.add_child(p)
	open(c, closed)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.position.y -= 60

func list_panel(t: String, sub: String, rows: Array) -> void:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := PanelContainer.new()
	var v := UI.vbox(14)
	var head := UI.hbox()
	var hv := UI.vbox(0)
	hv.add_child(UI.title(t, 34))
	hv.add_child(UI.label(sub, 17, UI.MUTED))
	head.add_child(UI.grow(hv))
	head.add_child(UI.label("$%s" % comma(int(Game.p.cash)), 28, UI.PAINT, "SemiBold", true))
	v.add_child(head)
	var list := UI.vbox(6)
	for r: Dictionary in rows:
		var b := UI.button("", r.cb)
		b.custom_minimum_size.y = 64
		b.disabled = not (r.cb as Callable).is_valid() or (r.price > int(Game.p.cash))
		var h := UI.hbox(14)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14
		h.offset_right = -14
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if r.has("color"):
			var sw := ColorRect.new()
			sw.color = (r.color as Color).lightened(.12)
			sw.custom_minimum_size = Vector2(26, 26)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(sw)
		var tv := UI.vbox(0)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(UI.label(r.title, 19, UI.TEXT, "SemiBold"))
		if r.get("sub", "") != "": tv.add_child(UI.label(r.sub, 15, UI.MUTED))
		h.add_child(UI.grow(tv))
		if r.get("tag", "") != "": h.add_child(UI.label(r.tag, 15, UI.MUTED))
		if r.price >= 0: h.add_child(UI.label("$%s" % comma(r.price), 22, UI.TEXT if r.price <= int(Game.p.cash) else UI.BAD, "SemiBold", true))
		b.add_child(h)
		list.add_child(b)
	v.add_child(UI.scroll(list, Vector2(560, minf(480, rows.size() * 70))))
	v.add_child(UI.button("Close", close_panel))
	p.add_child(v)
	c.add_child(p)
	open(c)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.position.x -= 70

func fade(mid: Callable) -> void:
	var t := create_tween()
	t.tween_property(_shade, "modulate:a", 1.0, .6)
	if mid.is_valid(): t.tween_callback(mid)
	t.tween_interval(.5)
	t.tween_property(_shade, "modulate:a", 0.0, .8)
