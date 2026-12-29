shader_type spatial;
render_mode depth_draw_opaque;
#include "common.gdshaderinc"
uniform sampler2D waves : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.012, 0.045, 0.055);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	vec3 a = texture(waves, p / 17.0 + TIME * vec2(0.012, 0.007)).xyz * 2.0 - 1.0;
	vec3 b = texture(waves, p.yx / 6.3 + TIME * vec2(-0.021, 0.016)).xyz * 2.0 - 1.0;
	float far = clamp(length(VERTEX) / 420.0, 0.0, 1.0);
	vec2 n = (a.xy + b.xy) * mix(0.32, 0.05, far) * (1.0 + wetness);
	NORMAL = normalize((VIEW_MATRIX * vec4(n.x, 1.0, n.y, 0.0)).xyz);
	ALBEDO = deep;
	ROUGHNESS = mix(0.05, 0.16, far);
	SPECULAR = 0.6;
	METALLIC = 0.0;
}
