extends Node
## Entry point. Starts the dedicated server, or the loading screen, city and menu.

var world: WorldScene
var menu: MainMenu
var _load: CanvasLayer
var _bar: ProgressBar
var _tip: Label
const TIPS := ["Any parked car can be driven. Stand in front of one in traffic and it will stop for you.", "Shops keep hours. Cafés open at six, clothing stores at nine.", "Right-click the city map to set a route.", "Wet roads cut your grip by about a quarter.", "Your flat at Kingsbridge has a bed. Sleeping skips to morning and saves.", "Rear-wheel-drive cars push wide if you're early on the throttle."]

func _ready() -> void:
	if Game.is_server():
		add_child(load("res://net/server.gd").new())
		return
	var want: String = Settings.data.video.renderer
	if want != "" and want != RenderingServer.get_current_rendering_method() and not "--rendering-method" in OS.get_cmdline_args() and not OS.has_feature("editor"):
		OS.set_restart_on_exit(true, ["--rendering-method", want])
		get_tree().quit()
		return
	_loading("Building the city")
	world = WorldScene.new()
	add_child(world)
	await world.build(progress)
	await world.menu(func(v: float) -> void: progress(.6 + v * .4))
	Net.left.connect(_on_left)
	Net.joined.connect(func() -> void: start())
	show_menu()

func _loading(t: String) -> void:
	_load = CanvasLayer.new()
	_load.layer = 50
	var r := Control.new()
	r.theme = UI.theme()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load.add_child(r)
	var bg := ColorRect.new()
	bg.color = UI.INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.add_child(bg)
	# Road centre-line fills as the city loads.
	var v := UI.vbox(16)
	v.add_child(UI.title("FreeCity", 84))
	v.add_child(UI.label(t, 20, UI.MUTED))
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = .001
	_bar.custom_minimum_size = Vector2(520, 6)
	_bar.add_theme_stylebox_override("background", UI.box(UI.LINE, 0))
	_bar.add_theme_stylebox_override("fill", UI.box(UI.PAINT, 0))
	v.add_child(_bar)
	_tip = UI.wrap(UI.label(TIPS.pick_random(), 18, UI.MUTED), 520)
	v.add_child(_tip)
	r.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE)
	v.grow_vertical = Control.GROW_DIRECTION_BEGIN
	v.position += Vector2(90, -80)
	add_child(_load)

func progress(v: float) -> void:
	if _bar: _bar.value = maxf(_bar.value, v)

func _done() -> void:
	if _load == null: return
	var l := _load
	_load = null
	_bar = null
	var t := create_tween()
	t.tween_property(l.get_child(0), "modulate:a", 0.0, .5)
	t.tween_callback(l.queue_free)

func show_menu() -> void:
	if world.player:
		_loading("Leaving the city")
		world.stop()
		await world.menu(progress)
	if menu == null:
		menu = MainMenu.new()
		menu.boot = self
		add_child(menu)
	_done()

func start() -> void:
	if world.player: world.stop()
	if menu:
		menu.queue_free()
		menu = null
	_loading("Entering the city")
	await get_tree().process_frame
	await world.play(progress)
	_done()

func _on_left(why: String) -> void:
	if world.player: await show_menu()
	if menu and why != "": menu.notice(why)
