class_name SkyWeather
extends Node3D
## Day/night cycle, weather and the lighting that follows from them.

signal weather_changed(kind: String)

const KINDS := {  # cover, wetness target, rain, fog density, wind, snow
	"clear": [.18, 0.0, 0.0, .00035, .25], "cloudy": [.55, 0.0, 0.0, .0006, .45],
	"overcast": [.92, 0.05, 0.0, .0011, .6], "rain": [.96, 1.0, 1.0, .0020, .9],
	"storm": [1.0, 1.0, 1.7, .0030, 1.6], "fog": [.8, .15, 0.0, .0110, .1], "snow": [.93, 0.0, 0.0, .0042, .3, 1.0],
}
const DAY_MINUTES := 36.0
var hour := 9.0
var running := true
var kind := "clear"
var sun := DirectionalLight3D.new()
var env := Environment.new()
var night := 0.0
var rain := 0.0
var _cover := .18
var _wet := 0.0
var _fog := .00035
var _wind := .25
var _next := 240.0
var _flash := 0.0
var _sky := ShaderMaterial.new()
var _drops := GPUParticles3D.new()
var _flakes := GPUParticles3D.new()
var snow := 0.0                ## falling
var cover := 0.0               ## lying on the ground
var _hurry := 0.0              ## the player just chose this weather; do not make them wait
var _thunder := -1.0
var _lamps: Array[SpotLight3D] = []
var _lamp_t := 0.0
var city: City
var lamp_count := 6

func _ready() -> void:
	_sky.shader = load("res://shaders/sky.gdshader")
	var nt := NoiseTexture2D.new()
	nt.width = 512
	nt.height = 512
	nt.seamless = true
	nt.noise = FastNoiseLite.new()
	nt.noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nt.noise.frequency = .008
	nt.noise.fractal_octaves = 5
	_sky.set_shader_parameter("noise", nt)
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Sky from above, street bounce from below: surfaces keep their shape in shade.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.04
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.35
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 130.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = .09
	sun.shadow_normal_bias = 2.6
	sun.light_angular_distance = .5
	add_child(sun)
	_setup_rain()
	apply()

func _setup_rain() -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 1, 16)
	pm.direction = Vector3(.08, -1, 0)
	pm.spread = 1.5
	pm.initial_velocity_min = 17.0
	pm.initial_velocity_max = 21.0
	pm.gravity = Vector3.ZERO
	var q := QuadMesh.new()
	q.size = Vector2(.012, .55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(.75, .8, .86, .22)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	q.material = m
	_drops.process_material = pm
	_drops.draw_pass_1 = q
	_drops.amount = 1400
	_drops.lifetime = .8
	_drops.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	_drops.emitting = false
	_drops.visible = false
	add_child(_drops)

	var fm := pm.duplicate() as ParticleProcessMaterial
	fm.emission_box_extents = Vector3(17, 6, 17)
	fm.direction = Vector3(.25, -1, .1)
	fm.spread = 14.0
	fm.initial_velocity_min = 1.1
	fm.initial_velocity_max = 1.9
	fm.turbulence_enabled = true
	fm.turbulence_noise_strength = .7
	fm.turbulence_noise_scale = 3.0
	fm.turbulence_influence_min = .05
	fm.turbulence_influence_max = .14
	fm.scale_min = .6
	fm.scale_max = 1.5
	var fq := QuadMesh.new()
	fq.size = Vector2.ONE * .030
	var f := StandardMaterial3D.new()
	f.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	f.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	f.albedo_texture = FX._soft()
	f.albedo_color = Color(.93, .95, 1.0, .9)
	f.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	f.billboard_keep_scale = true
	fq.material = f
	_flakes.process_material = fm
	_flakes.draw_pass_1 = fq
	_flakes.amount = 2200
	_flakes.lifetime = 7.0
	_flakes.preprocess = 5.0
	_flakes.visibility_aabb = AABB(Vector3(-24, -24, -24), Vector3(48, 48, 48))
	_flakes.emitting = false
	_flakes.visible = false
	add_child(_flakes)

func set_lamp_count(n: int) -> void:
	lamp_count = n
	while _lamps.size() > n: _lamps.pop_back().queue_free()
	while _lamps.size() < n:
		var l := SpotLight3D.new()
		l.rotation.x = -PI / 2
		l.spot_range = 13.0
		l.spot_angle = 64.0
		l.spot_angle_attenuation = .8
		l.spot_attenuation = .9
		l.light_color = Color(1.0, .86, .66)
		l.visible = false
		add_child(l)
		_lamps.append(l)

func set_weather(k: String, instant := false) -> void:
	if not KINDS.has(k): return
	kind = k
	weather_changed.emit(k)
	if instant:
		var t: Array = KINDS[k]
		_cover = t[0]; _wet = t[1]; rain = t[2]; _fog = t[3]; _wind = t[4]
		snow = t[5] if t.size() > 5 else 0.0
		cover = snow
		apply()

## "Automatic" lets the weather change by itself; anything else stays put.
func choose(what: String) -> void:
	if what == "Automatic":
		_next = randf_range(60.0, 160.0)
		return
	set_weather(what.to_lower())
	_hurry = 9.0

func _process(dt: float) -> void:
	var mine := not Game.is_client()   # online, the server keeps the clock
	if running and (Settings.data.world.flow or not mine): hour = fposmod(hour + dt * 24.0 / ((Settings.data.world.day if mine else DAY_MINUTES) * 60.0), 24.0)
	var t: Array = KINDS[kind]
	var fast := 6.0 if _hurry > 0.0 else 1.0
	_hurry -= dt
	var k := 1.0 - exp(-dt * .12 * fast)
	_cover = lerpf(_cover, t[0], k)
	_wet = move_toward(_wet, maxf(t[1], .35 if cover > .1 and t.size() < 6 else 0.0), dt * (.03 if t[1] > _wet else .008) * fast)
	snow = lerpf(snow, t[5] if t.size() > 5 else 0.0, k)
	cover = move_toward(cover, 1.0 if snow > .4 else 0.0, dt * .02 * fast)
	rain = lerpf(rain, t[2], k)
	_fog = lerpf(_fog, t[3], k)
	_wind = lerpf(_wind, t[4], k)
	if kind == "storm" and randf() < dt * .06:
		_flash = 1.0
		_thunder = randf_range(.5, 3.5)
	if _thunder > 0.0:
		_thunder -= dt
		if _thunder <= 0.0: Sfx.ui("thunder", -14.0 if Game.indoors else -3.0)
	_flash = maxf(0.0, _flash - dt * 3.5)
	if running and mine and Settings.data.world.weather == "Automatic":
		_next -= dt
		if _next <= 0.0:
			_next = randf_range(200.0, 420.0)
			set_weather(["clear", "clear", "cloudy", "cloudy", "overcast", "rain", "storm", "fog"].pick_random())
	apply()
	var cam := get_viewport().get_camera_3d()
	if cam:
		var vis := rain > .05 and not Game.indoors
		_drops.visible = vis
		_drops.emitting = vis
		_drops.amount_ratio = clampf(rain / 1.7, .1, 1.0)
		var fl := snow > .05 and not Game.indoors
		_flakes.visible = fl
		_flakes.emitting = fl
		_flakes.amount_ratio = clampf(snow, .1, 1.0) * (.5 if Settings.data.video.preset == "Low" else 1.0)
		_flakes.global_position = cam.global_position + Vector3(0, 3, 0) - cam.global_basis.z * 7.0
		_drops.global_position = cam.global_position + Vector3(0, 9, 0) - cam.global_basis.z * 6.0
	_lamp_t -= dt
	if _lamp_t <= 0.0 and city and cam:
		_lamp_t = .25
		_place_lamps(cam)

func _place_lamps(cam: Camera3D) -> void:
	if night < .25:
		for l in _lamps: l.visible = false
		return
	var c := cam.global_position - cam.global_basis.z * 9.0
	var near := []
	for p in city.lamp_points:
		var d := p.distance_squared_to(c)
		if d < 4200.0: near.append([d, p])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in _lamps.size():
		var on := i < near.size()
		_lamps[i].visible = on
		if on:
			_lamps[i].global_position = near[i][1]
			_lamps[i].light_energy = 11.0 * night * (1.0 - smoothstep(2400.0, 4200.0, near[i][0]))

func apply() -> void:
	# Sun rises 06:00 in the east, sets 19:30 in the west, tilted to the south.
	var a := (hour - 6.0) / 13.5 * PI if hour >= 6.0 and hour <= 19.5 else PI + fposmod(hour - 19.5, 24.0) / 10.5 * PI
	var dir := Vector3(cos(a), sin(a) * .86, sin(a) * .42 + .12).normalized()
	var el := dir.y
	night = 1.0 - smoothstep(-.10, .13, el)
	var day := smoothstep(-.02, .38, el)
	var low := smoothstep(-.16, .03, el) * (1.0 - smoothstep(.06, .42, el))   # golden hour
	var clear := 1.0 - _cover * .88
	var up := el > -.05
	var light_dir := dir if up else -dir
	sun.look_at_from_position(Vector3.ZERO, -light_dir, Vector3.UP if absf(light_dir.y) < .99 else Vector3.RIGHT)
	var warm := Color(1.0, .74, .54).lerp(Color(1.0, .955, .88), smoothstep(.02, .42, el))
	sun.light_color = warm if up else Color(.50, .62, .92)
	sun.light_energy = (smoothstep(-.05, .16, el) * 2.15 * lerpf(.10, 1.0, clear)) if up else .10 * clear * smoothstep(.05, .2, -el)
	sun.shadow_opacity = lerpf(.35, 1.0, clear)
	var zen := Color(.022, .032, .062).lerp(Color(.16, .29, .49), day).lerp(Color(.10, .13, .26), low * .6)
	var hor := Color(.085, .092, .125).lerp(Color(.62, .70, .77), day).lerp(Color(.80, .54, .38), low * .75)
	var grey := (Color(.125, .115, .118).lerp(Color(.50, .54, .58), day)).lerp(Color(.40, .33, .32), low * .5)
	zen = zen.lerp(grey * .72, _cover * .85)
	hor = hor.lerp(grey, _cover * .85)
	_sky.set_shader_parameter("zenith", zen)
	_sky.set_shader_parameter("horizon", hor)
	_sky.set_shader_parameter("sun_dir", dir)
	_sky.set_shader_parameter("sun_tint", Color(warm.r, warm.g, warm.b) * smoothstep(-.14, .05, el) * clear)
	_sky.set_shader_parameter("cloud_light", Color(.030, .034, .048).lerp(Color(.92, .93, .95), day).lerp(Color(.95, .58, .40), low * .8).lerp(grey * 1.15, _cover * .7))
	_sky.set_shader_parameter("cloud_shade", Color(.012, .014, .020).lerp(Color(.50, .55, .62), day).lerp(Color(.36, .25, .30), low * .8).lerp(grey * .62, _cover * .7))
	var bounce := Color(.60, .55, .48) * hor.get_luminance() * 1.05 + Color(warm.r, warm.g, warm.b) * smoothstep(-.02, .4, el) * clear * .13
	_sky.set_shader_parameter("street", bounce.lerp(Color(.115, .095, .075), night))
	_sky.set_shader_parameter("stars", night * clear)
	_sky.set_shader_parameter("cover", _cover)
	_sky.set_shader_parameter("flash", _flash * _flash)
	# Skylight plus bounce from streets and walls, which a sky-only ambient misses.
	env.ambient_light_color = hor.lerp(zen, .35).lerp(Color(.62, .57, .50) * hor.get_luminance() * 1.7, .55)
	env.ambient_light_sky_contribution = lerpf(.35, .62, day)
	env.ambient_light_color = env.ambient_light_color.lerp(Color(.44, .47, .58), night * .8)
	env.ambient_light_energy = lerpf(2.6, 1.6, day) + low * .75
	env.fog_light_color = hor
	env.fog_light_energy = .9
	env.fog_density = _fog
	# Eyes and cameras open up under cloud and at dusk.
	env.tonemap_exposure = lerpf(1.45, 1.16, day) + _cover * .34 * day + low * .30
	World.wetness = _wet
	World.hour = hour
	World.night = night
	RenderingServer.global_shader_parameter_set("night", night)
	RenderingServer.global_shader_parameter_set("wetness", _wet)
	RenderingServer.global_shader_parameter_set("wind", _wind)
	RenderingServer.global_shader_parameter_set("snow", cover)
	if Mats.lamp_glow: Mats.lamp_glow.emission_energy_multiplier = night * 5.0

func clock() -> String:
	return "%02d:%02d" % [int(hour), int(fposmod(hour, 1.0) * 60.0)]
