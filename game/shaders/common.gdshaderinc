global uniform float night;
global uniform float wetness;
global uniform float detail;
global uniform float snow;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// How much snow lies here: patchy at first, then deep, thinner on slopes.
float snow_here(vec2 at, float up) {
	float n = vnoise(at * 0.35) * 0.6 + vnoise(at * 2.1) * 0.4;
	return smoothstep(0.0, 0.35, snow * 1.35 - n) * smoothstep(0.45, 0.8, up);
}
