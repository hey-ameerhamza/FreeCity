shader_type spatial;
#include "common.gdshaderinc"
// UV: x = metres right of the centre line, y = metres along. UV2: (half width, length). COLOR.r = lanes/4, g = highway
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float layer = 12.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line(float x, float at, float w, float px) {
	return 1.0 - smoothstep(w - px, w + px, abs(x - at));
}

void fragment() {
	// Two scales of the same asphalt, softened: no visible repeat, and cracks stay
	// hairlines instead of ink.
	vec3 c = mix(texture(albedo_tex, vec3(wpos.xz / 4.0, layer)).rgb, texture(albedo_tex, vec3(wpos.zx / 9.7 + 0.37, layer)).rgb, 0.40);
	vec3 even = textureLod(albedo_tex, vec3(wpos.xz / 4.0, layer), 7.0).rgb;
	c = max(mix(even, c, 0.72), even * 0.55);
	c *= vec3(1.10, 1.06, 1.0);
	float macro = vnoise(wpos.xz * 0.12);
	c *= mix(0.62, 0.92, macro);
	float half_w = UV2.x, len = UV2.y;
	float x = UV.x, y = UV.y;
	float ax = abs(x);
	float px = max(fwidth(x), 0.004);
	float py = max(fwidth(y), 0.004);
	float lanes = floor(COLOR.r * 4.0 + 0.5);
	bool hw = COLOR.g > 0.5;
	float ends = min(y, len - y);
	// Tyre-polished tracks and an oil line per lane.
	float lx = fract((ax - (hw ? 0.9 : 0.15)) / 3.4);
	c *= 1.0 - 0.13 * (exp(-pow((lx - 0.25) * 9.0, 2.0)) + exp(-pow((lx - 0.75) * 9.0, 2.0))) - 0.08 * exp(-pow((lx - 0.5) * 7.0, 2.0));
	// Repair patches and sealed cracks.
	vec2 patch_id = floor(wpos.xz / vec2(7.0, 5.0));
	if (hash21(patch_id) > 0.93) c *= 0.74;
	float white = 0.0, yellow = 0.0;
	float mid = step(5.2, ends);
	if (hw) yellow = line(ax, 0.55, 0.07, px);
	else if (lanes > 1.5) yellow = (line(ax, 0.11, 0.05, px)) * mid;
	else yellow = line(x, 0.0, 0.06, px) * mid * step(0.45, fract(y / 7.0));
	if (lanes > 1.5) white = line(ax, hw ? 4.3 : 3.55, 0.055, px) * mid * step(0.6, fract(y / 9.0));
	white = max(white, line(ax, half_w - (hw ? 0.9 : 0.35), 0.05, px) * mid * (hw ? 1.0 : 0.0));
	// Zebra crossing, then the stop line on the approach side.
	if (!hw) {
		float z = smoothstep(0.9 - py, 0.9 + py, ends) * (1.0 - smoothstep(3.7 - py, 3.7 + py, ends));
		white = max(white, z * smoothstep(0.5 - px, 0.5 + px, abs(fract(x / 1.0) - 0.5) * 2.0) * step(ax, half_w - 0.3));
	}
	bool approach = (y > len * 0.5) == (x > 0.0);
	if (approach) white = max(white, smoothstep(4.5 - py, 4.5 + py, ends) * (1.0 - smoothstep(4.9 - py, 4.9 + py, ends)) * step(0.2, ax) * step(ax, half_w - 0.3));
	float wear = smoothstep(0.18, 0.5, vnoise(wpos.xz * 2.3) * 0.6 + vnoise(wpos.xz * 9.0) * 0.4);
	c = mix(c, vec3(0.72), white * wear * 0.9);
	c = mix(c, vec3(0.66, 0.44, 0.06), yellow * wear * 0.9);
	float r = 0.88;
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	NORMAL = up;
	if (detail > 0.5) {
		vec3 nm = texture(normal_tex, vec3(wpos.xz / 4.0, layer)).xyz * 2.0 - 1.0;
		NORMAL = normalize((VIEW_MATRIX * vec4(nm.x, max(nm.z, 0.4) * 1.3, -nm.y, 0.0)).xyz);
	}
	float near = 1.0 - smoothstep(3.0, 12.0, -VERTEX.z);
	if (detail > 0.5 && near > 0.01) {
		float fine = dot(texture(albedo_tex, vec3(wpos.xz * 1.17 + 0.2, layer)).rgb, vec3(0.333));
		c *= mix(1.0, clamp(fine / max(dot(even, vec3(0.333)), 0.02), 0.5, 1.6), near * 0.4);
	}
	float gutter = smoothstep(half_w - 1.6, half_w, ax) * 0.18;
	float puddle = smoothstep(0.55, 0.68, vnoise(wpos.xz * 0.21) * 0.65 + vnoise(wpos.xz * 1.3) * 0.35 + gutter) * wetness;
	c *= mix(1.0, 0.52, wetness);
	r = mix(mix(r, 0.36, wetness), 0.04, puddle);
	NORMAL = normalize(mix(NORMAL, up, puddle * 0.92));
	if (snow > 0.01) {
		// Traffic keeps the wheel tracks half clear.
		float track = exp(-pow((lx - 0.25) * 7.0, 2.0)) + exp(-pow((lx - 0.75) * 7.0, 2.0));
		float s = snow_here(wpos.xz, 1.0) * (1.0 - 0.72 * clamp(track, 0.0, 1.0) * step(5.2, ends));
		c = mix(c, vec3(0.74, 0.78, 0.84), s * 0.9);
		r = mix(r, 0.7, s);
	}
	ALBEDO = c;
	ROUGHNESS = r;
	SPECULAR = 0.5;
}
