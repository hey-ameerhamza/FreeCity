shader_type sky;
// Analytic sky driven by the day cycle: gradient, sun, moon, stars, layered cloud.
uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 sun_tint : source_color;
uniform vec3 cloud_light : source_color;
uniform vec3 cloud_shade : source_color;
uniform vec3 sun_dir;
uniform float stars = 0.0;
uniform float cover = 0.35;
uniform float flash = 0.0;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;

float h(vec3 p) {
	return fract(sin(dot(p, vec3(12.98, 78.23, 37.72))) * 43758.5453);
}

void sky() {
	vec3 d = EYEDIR;
	float y = max(d.y, 0.0);
	vec3 c = mix(horizon, zenith, 1.0 - pow(1.0 - y, 3.2));
	float sd = max(dot(d, sun_dir), 0.0);
	c += sun_tint * (pow(sd, 6.0) * 0.16 + pow(sd, 48.0) * 0.30) * (1.0 - cover * 0.6);
	float veil = 0.0;
	if (d.y > 0.015) {
		vec2 uv = d.xz / (d.y + 0.12);
		float n = texture(noise, uv * 0.055 + TIME * 0.0006).r * 0.60 + texture(noise, uv * 0.17 - TIME * 0.0009).r * 0.28 + texture(noise, uv * 0.47).r * 0.12;
		float lo = mix(0.66, 0.20, cover);
		veil = smoothstep(lo, lo + 0.20, n) * smoothstep(0.015, 0.20, d.y);
		float thick = smoothstep(lo + 0.03, lo + 0.34, n);
		vec3 cl = mix(cloud_light, cloud_shade, thick) + sun_tint * pow(sd, 10.0) * 0.35 * (1.0 - thick);
		if (stars > 0.01 && !AT_CUBEMAP_PASS) {
			vec3 g = floor(d * 210.0);
			float s = h(g);
			c += vec3(step(0.9977, s) * stars * smoothstep(0.02, 0.35, d.y) * (0.35 + 0.65 * h(g + 1.0))) * (1.0 - veil);
			float md = dot(d, -sun_dir);
			c += vec3(0.85, 0.88, 0.95) * smoothstep(0.99972, 0.99982, md) * stars + vec3(0.10, 0.12, 0.16) * pow(max(md, 0.0), 90.0) * stars;
		}
		c = mix(c, cl, veil * 0.94);
	}
	if (!AT_CUBEMAP_PASS) c += sun_tint * smoothstep(0.99955, 0.99978, dot(d, sun_dir)) * 14.0 * (1.0 - veil);
	c += vec3(0.6, 0.65, 0.8) * flash;
	COLOR = c;
}
