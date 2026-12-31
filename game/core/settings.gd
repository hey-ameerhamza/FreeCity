extends Node
## Player settings: persisted to user://settings.cfg and applied live.

signal changed
var PATH := "user://test_settings.cfg" if "--test-profile" in OS.get_cmdline_user_args() else "user://settings.cfg"
const ACTIONS := {
	"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D, "sprint": KEY_SHIFT, "jump": KEY_SPACE,
	"interact": KEY_E, "vehicle": KEY_F, "camera": KEY_C, "map": KEY_M, "inventory": KEY_I, "phone": KEY_TAB, "headlights": KEY_L,
	"horn": KEY_H, "torch": KEY_T, "chat": KEY_ENTER, "pause": KEY_ESCAPE, "reset_vehicle": KEY_R,
	"reload": KEY_R, "kick": KEY_Q, "weapon_1": KEY_1, "weapon_2": KEY_2, "weapon_3": KEY_3, "weapon_4": KEY_4,
}
const MOUSE := {"attack": MOUSE_BUTTON_LEFT, "aim": MOUSE_BUTTON_RIGHT, "weapon_next": MOUSE_BUTTON_WHEEL_DOWN, "weapon_prev": MOUSE_BUTTON_WHEEL_UP}
const ACTION_LABELS := {
	"move_forward": "Move forward / accelerate", "move_back": "Move back / brake", "move_left": "Left", "move_right": "Right",
	"sprint": "Sprint", "jump": "Jump / handbrake", "interact": "Interact", "vehicle": "Enter / exit vehicle", "camera": "Switch camera",
	"map": "City map", "inventory": "Inventory", "phone": "Missions", "headlights": "Headlights", "horn": "Horn", "torch": "Torch",
	"chat": "Chat", "pause": "Pause", "reset_vehicle": "Right vehicle",
	"reload": "Reload", "kick": "Kick", "weapon_1": "Fists", "weapon_2": "Baseball bat", "weapon_3": "Pistol", "weapon_4": "Rifle",
}
const PRESETS := {
	"Low": {"scale": .75, "detail": 0, "shadow": 1024, "shadow_dist": 55.0, "splits": 0, "near": 120.0, "lamps": 3, "msaa": 0, "traffic": 8, "peds": 10, "glow": false, "ssao": false, "ssr": false},
	"Medium": {"scale": 1.0, "detail": 1, "shadow": 2048, "shadow_dist": 110.0, "splits": 1, "near": 170.0, "lamps": 6, "msaa": 0, "traffic": 14, "peds": 18, "glow": true, "ssao": false, "ssr": false},
	"High": {"scale": 1.0, "detail": 1, "shadow": 4096, "shadow_dist": 190.0, "splits": 2, "near": 260.0, "lamps": 14, "msaa": 2, "traffic": 26, "peds": 34, "glow": true, "ssao": true, "ssr": true},
}
var data := {
	"video": {"preset": "", "fullscreen": false, "resolution": "1600x900", "vsync": true, "fps_limit": 0, "scale": 1.0, "renderer": ""},
	"audio": {"master": .8, "effects": .9, "ambience": .7, "music": .6},
	"game": {"sensitivity": .5, "invert_y": false, "fov": 68, "units": "km/h", "hud": true, "camera_shake": true, "jog": false},
	"world": {"weather": "Automatic", "flow": true, "day": 36.0},
	"keys": {}, "account": {"name": "", "api": "http://127.0.0.1:8080"},
}

func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for s in cfg.get_sections():
			for k in cfg.get_section_keys(s):
				if data.has(s): data[s][k] = cfg.get_value(s, k)
	if not PRESETS.has(data.video.preset):
		data.video.preset = "Low" if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU else "High"
	_bind()
	for b: String in ["Effects", "Ambience", "Music"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	if DisplayServer.get_name() != "headless": apply()

func _bind() -> void:
	for a: String in ACTIONS:
		if not InputMap.has_action(a): InputMap.add_action(a, .2)
		InputMap.action_erase_events(a)
		var e := InputEventKey.new()
		e.physical_keycode = data.keys.get(a, ACTIONS[a])
		InputMap.action_add_event(a, e)
	for a: String in MOUSE:
		if not InputMap.has_action(a): InputMap.add_action(a, .4)
		InputMap.action_erase_events(a)
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE[a]
		InputMap.action_add_event(a, e)
	for j: Array in [["attack", JOY_AXIS_TRIGGER_RIGHT, 1.0], ["aim", JOY_AXIS_TRIGGER_LEFT, 1.0], ["move_left", JOY_AXIS_LEFT_X, -1.0], ["move_right", JOY_AXIS_LEFT_X, 1.0], ["move_forward", JOY_AXIS_LEFT_Y, -1.0], ["move_back", JOY_AXIS_LEFT_Y, 1.0]]:
		var e := InputEventJoypadMotion.new()
		e.axis = j[1]
		e.axis_value = j[2]
		InputMap.action_add_event(j[0], e)
	for j: Array in [["interact", JOY_BUTTON_X], ["vehicle", JOY_BUTTON_Y], ["jump", JOY_BUTTON_A], ["sprint", JOY_BUTTON_LEFT_STICK], ["camera", JOY_BUTTON_RIGHT_STICK], ["map", JOY_BUTTON_BACK], ["reload", JOY_BUTTON_B], ["weapon_next", JOY_BUTTON_DPAD_RIGHT], ["weapon_prev", JOY_BUTTON_DPAD_LEFT], ["kick", JOY_BUTTON_RIGHT_SHOULDER]]:
		var e := InputEventJoypadButton.new()
		e.button_index = j[1]
		InputMap.action_add_event(j[0], e)

func rebind(action: String, key: int) -> void:
	data.keys[action] = key
	_bind()
	save()

func key_name(action: String) -> String:
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(data.keys.get(action, ACTIONS[action]))) if DisplayServer.get_name() != "headless" else ""

func put(section: String, key: String, value: Variant) -> void:
	data[section][key] = value
	save()
	apply()

func save() -> void:
	var cfg := ConfigFile.new()
	for s: String in data:
		for k: String in data[s]: cfg.set_value(s, k, data[s][k])
	cfg.save(PATH)

func preset() -> Dictionary:
	return PRESETS[data.video.preset]

func apply() -> void:
	var v: Dictionary = data.video
	var p := preset()
	var win := get_window()
	var full: bool = v.fullscreen
	var mode := Window.MODE_FULLSCREEN if full else Window.MODE_WINDOWED
	if win.mode != mode and not OS.has_feature("editor_runtime"): win.mode = mode
	if not full and not "--resolution" in OS.get_cmdline_args():
		var r: PackedStringArray = v.resolution.split("x")
		var size := Vector2i(int(r[0]), int(r[1]))
		if win.size != size:
			win.size = size
			win.move_to_center()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v.vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = v.fps_limit
	var vp := get_viewport()
	vp.scaling_3d_scale = clampf(p.scale * v.scale, .4, 1.0)
	vp.msaa_3d = p.msaa
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if p.msaa == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.positional_shadow_atlas_size = 1024 if p.shadow < 4096 else 2048
	RenderingServer.directional_shadow_atlas_set_size(p.shadow, true)
	RenderingServer.global_shader_parameter_set("detail", float(p.detail))
	for b: String in ["Master", "Effects", "Ambience", "Music"]:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(b), linear_to_db(maxf(.0001, data.audio[b.to_lower()])))
	changed.emit()
