shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
global uniform float wind;
global uniform float wetness;
global uniform float snow;
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform float cutoff = 0.42;
varying float tone;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float s = COLOR.a * wind;
	VERTEX.x += (sin(TIME * 1.3 + w.x * 0.35 + w.z * 0.2) * 0.12 + sin(TIME * 3.7 + w.x * 1.9 + w.y) * 0.035) * s;
	VERTEX.z += (cos(TIME * 1.1 + w.z * 0.31) * 0.10 + sin(TIME * 4.1 + w.z * 2.1 + w.y) * 0.03) * s;
	vec3 o = MODEL_MATRIX[3].xyz;
	tone = 0.82 + 0.36 * fract(sin(dot(o.xz, vec2(12.98, 78.23))) * 43758.5);
}

void fragment() {
	vec4 c = texture(tex, UV);
	if (c.a < cutoff) discard;
	if (!FRONT_FACING) NORMAL = -NORMAL;
	// The inside of a crown gets little skylight.
	AO = mix(0.55, 1.0, COLOR.r);
	ALBEDO = c.rgb * tint * tone * mix(vec3(1.0), COLOR.rgb, 0.75) * 1.45;
	ALBEDO = mix(ALBEDO, vec3(0.78, 0.82, 0.88), smoothstep(0.35, 0.9, snow) * COLOR.r * 0.75);
	ROUGHNESS = mix(0.85, 0.5, wetness);
	SPECULAR = 0.2;
	BACKLIGHT = c.rgb * tint * vec3(0.95, 1.0, 0.45) * 0.75;
}
