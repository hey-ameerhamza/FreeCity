class_name UI
## Visual identity: asphalt panels, highway-sign type, one road-paint accent.
const INK := Color("101316")
const PANEL := Color("171b1fF2")
const RAISED := Color("22282d")
const LINE := Color("333b42")
const TEXT := Color("ecebe6")
const MUTED := Color("9aa3a8")
const PAINT := Color("f4b62c")
const GOOD := Color("67b88a")
const BAD := Color("dd6350")
const ROUTE := Color("4fa8e0")
static var _t: Theme

static func font(w := "Regular", cond := false) -> Font:
	return load("res://assets/fonts/%s-%s.ttf" % ["BarlowCondensed" if cond else "Barlow", w])

static func box(c: Color, r := 4, pad := 0.0, border := Color.TRANSPARENT, left := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.set_content_margin_all(pad)
	if border.a > 0:
		s.border_color = border
		if left: s.border_width_left = left
		else: s.set_border_width_all(1)
	return s

static func theme() -> Theme:
	if _t: return _t
	_t = Theme.new()
	_t.default_font = font("Medium")
	_t.default_font_size = 18
	_t.set_color("font_color", "Label", TEXT)
	for k: String in ["Button", "OptionButton"]:
		_t.set_stylebox("normal", k, box(RAISED, 4, 12))
		_t.set_stylebox("hover", k, box(Color("2e363c"), 4, 12))
		_t.set_stylebox("pressed", k, box(PAINT, 4, 12))
		_t.set_stylebox("disabled", k, box(Color("1a1e22"), 4, 12))
		_t.set_stylebox("focus", k, box(Color.TRANSPARENT, 4, 12, PAINT))
		_t.set_color("font_color", k, TEXT)
		_t.set_color("font_hover_color", k, TEXT)
		_t.set_color("font_focus_color", k, TEXT)
		_t.set_color("font_pressed_color", k, INK)
		_t.set_color("font_disabled_color", k, Color(MUTED, .5))
	_t.set_stylebox("normal", "LineEdit", box(Color("0c0e10"), 4, 12, LINE))
	_t.set_stylebox("focus", "LineEdit", box(Color("0c0e10"), 4, 12, PAINT))
	_t.set_color("font_placeholder_color", "LineEdit", Color(MUTED, .7))
	_t.set_stylebox("panel", "PanelContainer", box(PANEL, 6, 22))
	_t.set_stylebox("panel", "PopupMenu", box(RAISED, 4, 8, LINE))
	_t.set_stylebox("slider", "HSlider", box(LINE, 2, 2))
	_t.set_stylebox("grabber_area", "HSlider", box(PAINT, 2, 2))
	_t.set_stylebox("grabber_area_highlight", "HSlider", box(PAINT, 2, 2))
	_t.set_stylebox("scroll", "VScrollBar", box(Color.TRANSPARENT, 2, 3))
	_t.set_stylebox("grabber", "VScrollBar", box(LINE, 2, 3))
	_t.set_stylebox("grabber_highlight", "VScrollBar", box(MUTED, 2, 3))
	_t.set_stylebox("grabber_pressed", "VScrollBar", box(PAINT, 2, 3))
	return _t

static func label(t: String, size := 18, c := TEXT, w := "Medium", cond := false) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", font(w, cond))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l

static func title(t: String, size := 40) -> Label: return label(t, size, TEXT, "SemiBold", true)

static func wrap(l: Label, w := 0.0) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = w
	return l

static func button(t: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = t
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 44
	if primary:
		b.add_theme_stylebox_override("normal", box(PAINT, 4, 12))
		b.add_theme_stylebox_override("hover", box(PAINT.lightened(.15), 4, 12))
		for k: String in ["font_color", "font_hover_color", "font_focus_color"]: b.add_theme_color_override(k, INK)
	b.mouse_entered.connect(func() -> void: if not b.disabled: Sfx.ui("hover", -20))
	b.pressed.connect(func() -> void:
		Sfx.ui("click")
		if cb.is_valid(): cb.call())
	return b

static func vbox(gap := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v

static func hbox(gap := 10) -> HBoxContainer:
	var v := HBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v

static func gap(h := 10.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(h, h)
	return c

static func grow(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c

static func scroll(child: Control, size: Vector2) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.custom_minimum_size = size
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s

static func appear(c: CanvasItem) -> void:
	c.modulate.a = 0
	c.create_tween().tween_property(c, "modulate:a", 1.0, .16)
