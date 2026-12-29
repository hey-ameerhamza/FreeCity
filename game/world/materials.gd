class_name Mats
## Shared materials. Created once, on the main thread, before any chunk builds.

static var facade: ShaderMaterial
static var surface: ShaderMaterial
static var indoor: ShaderMaterial
static var road: ShaderMaterial
static var water: ShaderMaterial
static var glass: StandardMaterial3D
static var lamp_glow: StandardMaterial3D
static var _std := {}

static func setup() -> void:
	if facade: return
	var alb: Texture2DArray = load("res://assets/surfaces_albedo.res")
	var nrm: Texture2DArray = load("res://assets/surfaces_normal.res")
	var tile := PackedFloat32Array()
	tile.resize(32)
	tile.fill(2.0)
	for i in Surfaces.LIST.size(): tile[i] = Surfaces.scale(i)
	facade = _shader("facade", alb, nrm, tile)
	surface = _shader("surface", alb, nrm, tile)
	indoor = _shader("surface", alb, nrm, tile)
	indoor.set_shader_parameter("indoors", true)
	indoor.set_shader_parameter("base_roughness", 0.7)
	indoor.set_shader_parameter("plaster", Surfaces.id("plaster_white"))
	road = _shader("road", alb, nrm, tile)
	water = ShaderMaterial.new()
	water.shader = load("res://shaders/water.gdshader")
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.as_normal_map = true
	nt.bump_strength = 6.0
	nt.noise = FastNoiseLite.new()
	nt.noise.frequency = 0.022
	water.set_shader_parameter("waves", nt)
	glass = StandardMaterial3D.new()
	glass.albedo_color = Color(0.55, 0.66, 0.68, 0.16)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.04
	glass.metallic_specular = 0.8
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	lamp_glow = StandardMaterial3D.new()
	lamp_glow.albedo_color = Color(0.9, 0.88, 0.8)
	lamp_glow.emission_enabled = true
	lamp_glow.emission = Color(1.0, 0.80, 0.52)
	lamp_glow.emission_energy_multiplier = 0.0

static func _shader(name: String, alb: Texture2DArray, nrm: Texture2DArray, tile: PackedFloat32Array) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % name)
	m.set_shader_parameter("albedo_tex", alb)
	m.set_shader_parameter("normal_tex", nrm)
	m.set_shader_parameter("tile", tile)
	return m

## Plain painted / metal / plastic material, cached by its parameters.
static func plain(c: Color, rough := 0.6, metal := 0.0, glow := 0.0) -> StandardMaterial3D:
	var k := [c, rough, metal, glow]
	if not _std.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metal
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = glow
		_std[k] = m
	return _std[k]
