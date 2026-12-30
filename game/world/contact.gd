class_name Contact
extends MeshInstance3D
## Soft occlusion where something meets the ground. The sun's shadow disappears in
## shade and on Low settings is coarse; without this, cars and people look as if they float.

static var _shader: Shader
static var _mats := {}

static func under(parent: Node3D, width: float, length: float, strength := .75, soft := .5) -> Contact:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = """shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, depth_draw_never;
uniform vec2 size;
uniform float strength;
uniform float soft;
void fragment() {
	vec2 p = abs(UV - 0.5) * (size + soft * 2.0);
	float r = min(size.x, size.y) * 0.35;
	vec2 q = p - size * 0.5 + r;
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	float a = 1.0 - smoothstep(-soft, soft, d);
	ALBEDO = vec3(0.012, 0.011, 0.010);
	ALPHA = a * a * strength;
}"""
	var k := [width, length, strength, soft]
	if not _mats.has(k):
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("size", Vector2(width, length))
		m.set_shader_parameter("strength", strength)
		m.set_shader_parameter("soft", soft)
		m.render_priority = -2
		_mats[k] = m
	var c := Contact.new()
	var q := PlaneMesh.new()
	q.size = Vector2(width + soft * 2.0, length + soft * 2.0)
	c.mesh = q
	c.material_override = _mats[k]
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.visibility_range_end = 70.0
	c.position.y = .025
	parent.add_child(c)
	return c
