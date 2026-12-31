shader_type spatial;
render_mode cull_back;
#include "common.gdshaderinc"
// Every opaque tiling surface in the city. UV is in metres, UV2.x picks the layer.
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float tile[32];
uniform float base_roughness = 0.88;
uniform bool indoors = false;
uniform int plaster = -1;
varying flat float layer;
varying flat float gloss;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	layer = UV2.x;
	gloss = UV2.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	int l = int(layer + 0.5);
	vec2 uv = UV / tile[l];
	vec3 c = texture(albedo_tex, vec3(uv, float(l))).rgb;
	// Painted interior walls are far cleaner than street-side render.
	if (indoors && l == plaster) c = mix(textureLod(albedo_tex, vec3(uv, float(l)), 8.0).rgb * 1.2, c, 0.25);
	// Large-scale tone variation hides tiling.
	float macro = vnoise(wpos.xz * 0.011) * 0.35 + vnoise(wpos.xz * 0.09 + wpos.y * 0.07) * 0.4 + vnoise(wpos.xz * 0.61 + wpos.y * 0.3) * 0.25;
	c *= COLOR.rgb * (indoors ? 1.0 : mix(0.72, 1.22, macro));
	float r = mix(base_roughness, 0.16, gloss);
	// A finer copy of the same texture keeps surfaces crisp right in front of you.
	float near = (1.0 - smoothstep(3.0, 11.0, -VERTEX.z)) * (1.0 - gloss);
	if (detail > 0.5 && near > 0.01) {
		float fine = dot(texture(albedo_tex, vec3(uv * 4.7 + 0.31, float(l))).rgb, vec3(0.333));
		float even = dot(textureLod(albedo_tex, vec3(uv, float(l)), 9.0).rgb, vec3(0.333));
		float k = clamp(fine / max(even, 0.02), 0.5, 1.6);
		c *= mix(1.0, k, near * 0.45);
		r = clamp(r + (1.0 - k) * 0.12 * near, 0.05, 1.0);
	}
	if (detail > 0.5) {
		vec3 n = texture(normal_tex, vec3(uv, float(l))).xyz * 2.0 - 1.0;
		vec3 dpx = dFdx(VERTEX), dpy = dFdy(VERTEX);
		vec2 dux = dFdx(UV), duy = dFdy(UV);
		vec3 t = dpx * duy.y - dpy * dux.y;
		vec3 b = dpy * dux.x - dpx * duy.x;
		float m = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-12));
		float s = sign(dux.x * duy.y - duy.x * dux.y);
		NORMAL = normalize(t * m * n.x * s * 0.8 + b * m * n.y * s * 0.8 + NORMAL * max(n.z, 0.35));
	}
	if (!indoors && wetness > 0.01 && wnrm.y > 0.6) {
		float puddle = smoothstep(0.52, 0.66, vnoise(wpos.xz * 0.23) * 0.65 + vnoise(wpos.xz * 1.1) * 0.35) * wetness;
		c *= mix(1.0, 0.58, wetness);
		r = mix(mix(r, 0.42, wetness), 0.05, puddle);
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, puddle * 0.9));
	}
	if (!indoors && snow > 0.01) {
		float s = snow_here(wpos.xz, wnrm.y);
		c = mix(c, vec3(0.80, 0.84, 0.90) * mix(0.90, 1.0, vnoise(wpos.xz * 0.7)), s * 0.94);
		r = mix(r, 0.75, s);
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, s * 0.6));
	}
	ALBEDO = c;
	ROUGHNESS = r;
	SPECULAR = 0.45;
}
