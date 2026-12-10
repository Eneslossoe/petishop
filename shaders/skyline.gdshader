shader_type spatial;
// Distant tower blocks: procedural facade (window grid, floor bands, per-building
// tint/seed from UV, constant per block) that reads correctly at 150-300 m through the fog.
// By night a random share of windows is lit (global `night_factor`).
render_mode cull_back;

global uniform float night_factor;
varying vec3 w_pos;
varying vec3 w_nrm;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float tint = UV.x;
	float seed = UV.y * 97.0;
	vec3 base = mix(vec3(0.62, 0.6, 0.57), vec3(0.78, 0.72, 0.64), tint);
	base = mix(base, vec3(0.45, 0.5, 0.56), step(0.75, tint));     // a few glass towers
	if (w_nrm.y > 0.5) {
		ALBEDO = base * 0.55;
		ROUGHNESS = 0.95;
	} else {
		float u = abs(w_nrm.x) > 0.5 ? w_pos.z : w_pos.x;
		float col_w = mix(2.4, 3.2, fract(seed));
		vec2 cell = vec2(floor(u / col_w), floor(w_pos.y / 3.1));
		vec2 f = vec2(fract(u / col_w), fract(w_pos.y / 3.1));
		float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.3, f.y) * step(f.y, 0.86);
		win *= step(1.0, cell.y);                                        // no windows at street level
		float r = hash12(cell + seed);
		vec3 glass = vec3(0.16, 0.19, 0.23) * (0.7 + 0.5 * r);
		ALBEDO = mix(base * (0.85 + 0.1 * step(0.94, f.y)), glass, win);
		ROUGHNESS = mix(0.9, 0.2, win);
		float lit = win * step(r, 0.38) * night_factor;
		EMISSION = vec3(1.0, 0.78, 0.5) * lit * (0.6 + 0.8 * hash12(cell * 1.7 + seed));
	}
}
