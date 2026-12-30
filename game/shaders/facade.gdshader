shader_type spatial;
render_mode cull_back;
#include "common.gdshaderinc"
// Building walls. Windows are recessed with parallax and show interior-mapped
// rooms, so a flat quad reads as a real facade by day and by night.
// UV metres | UV2 (bay width, floor height) | CUSTOM0 (layer, kind, seed, base glow)
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float tile[32];
varying flat vec4 info;
varying flat vec2 cell;

void vertex() {
	info = CUSTOM0;
	cell = UV2;
}

void fragment() {
	int l = int(info.x + 0.5);
	int kind = int(info.y + 0.5);
	vec3 wall = texture(albedo_tex, vec3(UV / tile[l], float(l))).rgb * mix(COLOR.rgb, vec3(0.62), 0.16) + 0.012;
	if (kind == 3 && dot(COLOR.rgb, vec3(0.333)) < 0.35) {
		// Blank walls of glass towers are clad in stone panels, not painted black.
		vec2 pc = UV / vec2(1.5, 1.05);
		vec2 pf = abs(fract(pc) - 0.5) * vec2(1.5, 1.05);
		vec2 pw = fwidth(UV) + 0.004;
		float joint = max(smoothstep(0.742 - pw.x, 0.75, pf.x), smoothstep(0.517 - pw.y, 0.525, pf.y)) * (1.0 - smoothstep(0.02, 0.12, max(pw.x, pw.y)));
		wall = texture(albedo_tex, vec3(UV / tile[l], float(l))).rgb * mix(COLOR.rgb, vec3(0.52, 0.51, 0.49), 0.62) + 0.045;
		wall *= mix(0.88, 1.08, hash21(floor(pc) + 0.5)) * (1.0 - 0.6 * joint);
	}
	float streak = vnoise(vec2(UV.x * 1.7, UV.y * 0.12));
	wall *= mix(0.84, 1.08, streak);
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 n = normalize(NORMAL);
	vec3 t = normalize(cross(up, n));
	// Splash dirt and lost skylight where the wall meets the pavement.
	wall *= mix(0.62, 1.0, smoothstep(0.0, 1.6, UV.y + streak * 0.5));
	ALBEDO = wall;
	ROUGHNESS = 0.86;
	SPECULAR = 0.4;
	if (detail > 0.5) {
		vec3 nm = texture(normal_tex, vec3(UV / tile[l], float(l))).xyz * 2.0 - 1.0;
		NORMAL = normalize(t * nm.x + up * nm.y + n * max(nm.z, 0.4));
	}
	if (kind != 3) {
		vec2 id = floor(UV / cell);
		vec2 q = UV - id * cell;
		vec2 lo, hi;
		float reveal = 0.17, bar = 0.045;
		if (kind == 0) { lo = vec2(cell.x * 0.24, 0.85); hi = vec2(cell.x * 0.76, cell.y - 0.55); }
		else if (kind == 1) { lo = vec2(0.05, 0.55); hi = vec2(cell.x - 0.05, cell.y - 0.06); reveal = 0.05; bar = 0.03; }
		else if (kind == 2) { lo = vec2(0.22, 0.45); hi = vec2(cell.x - 0.22, cell.y - 0.85); reveal = 0.24; bar = 0.06; }
		else if (kind == 5) { lo = vec2(cell.x * 0.10, 0.75); hi = vec2(cell.x * 0.90, cell.y - 0.6); }
		else { lo = vec2(cell.x * 0.12, cell.y * 0.58); hi = vec2(cell.x * 0.88, cell.y - 0.5); reveal = 0.12; }
		float px = fwidth(UV.x) + fwidth(UV.y);
		// Thin edges between glass panels shrink away once they are sub-pixel.
		if (kind == 1) { float s = 1.0 - smoothstep(0.08, 0.25, px); lo.x *= s; hi.x = mix(cell.x, hi.x, s); }
		vec3 d = -vec3(dot(VIEW, t), dot(VIEW, up), dot(VIEW, n));
		float dz = max(-d.z, 0.06);
		if (q.x > lo.x && q.x < hi.x && q.y > lo.y && q.y < hi.y) {
			float fade = 1.0 - smoothstep(0.10, 0.45, px);
			vec2 p = q + d.xy / dz * reveal * fade;
			float seed = hash21(id + info.z * 17.0);
			if (p.x < lo.x || p.x > hi.x || p.y < lo.y || p.y > hi.y) {
				ALBEDO = wall * (p.y > hi.y ? 0.30 : (p.y < lo.y ? 0.95 : 0.55));
			} else {
				vec2 e = min(p - lo, hi - p);
				float mull = kind == 1 ? 1.0 : abs(p.x - (lo.x + hi.x) * 0.5);
				// Signed distance into the frame, filtered over a pixel so thin bars
				// soften with distance instead of breaking into dashes.
				float fd = max(bar - min(e.x, e.y), bar * 0.6 - mull);
				if (kind == 0) fd = max(fd, bar * 0.5 - abs(p.y - mix(lo.y, hi.y, 0.68)));
				float fw = max(px * 0.6, 0.004);
				float frame = clamp(fd / fw + 0.5, 0.0, 1.0) * min(1.0, bar * 1.4 / fw) * fade;
				{
					vec3 wtone = mix(vec3(0.62, 0.55, 0.45), vec3(0.48, 0.55, 0.58), hash21(id * 1.7 + 3.1));
					vec3 room = wtone * 0.35;
					float lampy = 0.7;
					if (detail > 0.5 && fade > 0.05) {
						float depth = kind == 2 ? 7.0 : 4.2;
						vec3 rd = vec3(d.xy, -dz);
						vec3 far = vec3(rd.x > 0.0 ? cell.x - p.x : -p.x, rd.y > 0.0 ? cell.y - 0.3 - p.y : -p.y, -depth);
						vec3 tt = far / (rd + vec3(1e-5));
						float th = min(tt.x, min(tt.y, tt.z));
						vec3 h = vec3(p, 0.0) + rd * th;
						if (th == tt.z) {
							room = wtone * 0.8;
							// Furniture silhouettes and a picture on the back wall.
							float fh = 0.7 + 1.3 * hash21(vec2(floor(h.x * 1.3), seed * 91.0));
							if (h.y < fh) room *= 0.38;
							else if (abs(h.x - cell.x * 0.5) < 0.45 && abs(h.y - 1.9) < 0.3) room = mix(room, vec3(hash21(id), 0.3, 0.4), 0.5);
						} else if (th == tt.y) {
							room = rd.y > 0.0 ? vec3(0.85) : vec3(0.24, 0.17, 0.11);
							if (rd.y > 0.0 && abs(h.z + depth * 0.45) < 0.35 && abs(h.x - cell.x * 0.5) < 0.5) lampy = 3.0;
						} else room = wtone * 0.6;
						lampy *= mix(1.15, 0.45, clamp(-h.z / depth, 0.0, 1.0));
						// Curtains and blinds hang just behind the glass.
						float drop = hash21(id + 7.7);
						if (kind == 0 && (abs(p.x - (lo.x + hi.x) * 0.5) > (hi.x - lo.x) * mix(0.28, 0.5, seed) || p.y > hi.y - (hi.y - lo.y) * (drop - 0.55))) {
							room = mix(vec3(0.72, 0.68, 0.6), vec3(0.5, 0.42, 0.36), drop) * (0.85 + 0.15 * sin(p.x * 60.0));
							lampy = 0.55;
						}
					}
					float share = kind == 2 ? 0.92 : (kind == 1 ? 0.42 : 0.55);
					float on = step(hash21(id * 3.3 + info.z * 5.0), share) * smoothstep(seed * 0.5, seed * 0.5 + 0.4, night);
					vec3 warm = mix(vec3(1.0, 0.72, 0.42), vec3(0.86, 0.93, 1.0), step(kind == 1 ? 0.35 : 0.82, hash21(id + 1.3)));
					EMISSION = room * warm * lampy * on * (kind == 2 ? 1.7 : 1.15);
					ALBEDO = room * 0.10 + (kind == 1 ? COLOR.rgb * 0.05 : vec3(0.0));
					ROUGHNESS = 0.05;
					SPECULAR = 0.85;
					METALLIC = kind == 1 ? 0.55 : 0.12;
					if (kind == 1) ALBEDO += COLOR.rgb * 0.28;
					NORMAL = normalize(n + (t * (hash21(id + 4.0) - 0.5) + up * (hash21(id + 9.0) - 0.5)) * 0.018);
					ALBEDO = mix(ALBEDO, kind == 0 && info.z > 0.45 ? vec3(0.62) : vec3(0.045), frame);
					ROUGHNESS = mix(ROUGHNESS, 0.45, frame);
					METALLIC *= 1.0 - frame;
					EMISSION *= 1.0 - frame;
				}
			}
		} else if (kind == 0 && q.y > lo.y - 0.12 && q.y <= lo.y && q.x > lo.x - 0.1 && q.x < hi.x + 0.1) {
			ALBEDO = vec3(0.55, 0.53, 0.5) * mix(0.8, 1.0, streak);
			NORMAL = n;
		}
	}
}
