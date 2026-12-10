shader_type sky;
// Procedural city sky (no photographs): physically-inspired day gradient, sun disc
// and Mie glow from the scene's DirectionalLight, sunset tint, drifting fbm clouds,
// stars + orange light-pollution glow at night. `night_blend` (0 day .. 1 night) is
// driven by the time-of-day system (scripts/game_world.gd).

uniform float night_blend : hint_range(0.0, 1.0) = 0.0;
uniform vec3 zenith_day : source_color = vec3(0.18, 0.36, 0.70);
uniform vec3 horizon_day : source_color = vec3(0.66, 0.77, 0.88);
uniform vec3 zenith_night : source_color = vec3(0.004, 0.007, 0.02);
uniform vec3 horizon_night : source_color = vec3(0.05, 0.045, 0.06);
uniform vec3 city_glow : source_color = vec3(0.55, 0.32, 0.16);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.5, 0.24);
uniform vec3 ground_color : source_color = vec3(0.22, 0.21, 0.2);
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_speed = 0.0025;
// set by game_world every few seconds (TIME would force a sky radiance update every frame)
uniform float sky_time = 0.0;
uniform float day_energy = 1.0;
uniform float night_energy = 1.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 r = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = r * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

vec4 clouds(vec3 d, vec3 sun_dir, float t) {
	// project the view ray onto a cloud layer; flatter near the horizon
	vec2 uv = d.xz / (d.y + 0.12) * 0.55;
	vec2 wind = vec2(t * cloud_speed, t * cloud_speed * 0.4);
	float base = fbm(uv * 1.3 + wind);
	float detail = fbm(uv * 4.1 - wind * 2.0);
	float n = base * 0.78 + detail * 0.32;
	float cov = mix(0.72, 0.38, cloud_cover);
	float dens = smoothstep(cov, cov + 0.28, n);
	// light from the sun side: sample the density a bit toward the sun
	float toward = fbm((uv + sun_dir.xz * 0.06) * 1.3 + wind) * 0.78 + detail * 0.32;
	float shade = clamp(1.0 - (toward - n) * 4.0, 0.35, 1.15);
	float horizon_fade = smoothstep(0.0, 0.18, d.y);
	return vec4(vec3(shade), dens * horizon_fade);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sun = LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(0.3, 0.5, -0.8));
	float sun_h = sun.y;
	float night = night_blend;
	float h = d.y;

	// --- clear-sky gradient
	float up = clamp(h, 0.0, 1.0);
	vec3 day = mix(horizon_day, zenith_day, pow(up, 0.45));
	// sunset: warm band near the horizon, strongest toward the sun's azimuth
	float low_sun = 1.0 - smoothstep(0.05, 0.45, sun_h);
	float az = max(dot(normalize(vec3(d.x, 0.0, d.z) + 1e-4), normalize(vec3(sun.x, 0.0, sun.z) + 1e-4)), 0.0);
	float band = exp(-up * 7.0) * (0.35 + 0.65 * az * az);
	day = mix(day, sunset_color * 1.1, band * low_sun * 0.75);
	vec3 nite = mix(horizon_night, zenith_night, pow(up, 0.35));
	nite += city_glow * exp(-up * 9.0) * 0.12;          // light pollution
	vec3 col = mix(day * day_energy, nite * night_energy, night);

	// --- sun disc + Mie glow (day only)
	float cos_a = dot(d, sun);
	if (LIGHT0_ENABLED) {
		vec3 sun_col = LIGHT0_COLOR * LIGHT0_ENERGY;
		float glow = pow(max(cos_a, 0.0), 12.0) * 0.18 + pow(max(cos_a, 0.0), 220.0) * 0.6;
		col += sun_col * glow * (1.0 - night);
		if (!AT_CUBEMAP_PASS) {
			float disc = smoothstep(0.99985, 0.99993, cos_a);
			col += sun_col * disc * 18.0 * (1.0 - night);
		}
	}

	// --- clouds
	if (h > 0.0) {
		vec4 cl = clouds(d, sun, sky_time);
		vec3 lit_day = mix(vec3(0.78, 0.8, 0.84), vec3(1.05, 1.03, 1.0), cl.r) ;
		lit_day = mix(lit_day, sunset_color * 1.2, low_sun * 0.55 * cl.r);
		lit_day *= day_energy * mix(1.0, 0.6, cloud_cover);
		vec3 lit_night = vec3(0.035, 0.03, 0.035) * night_energy + city_glow * 0.05;
		vec3 ccol = mix(lit_day, lit_night, night);
		col = mix(col, ccol, cl.a * 0.92);
		// --- stars (hidden behind clouds and by day)
		if (!AT_CUBEMAP_PASS && night > 0.2) {
			vec2 sp = vec2(atan(d.x, d.z), acos(clamp(d.y, -1.0, 1.0))) * 160.0;
			vec2 cell = floor(sp);
			float star = hash12(cell);
			vec2 off = fract(sp) - vec2(hash12(cell + 3.1), hash12(cell + 7.7)) * 0.6 - 0.2;
			float s = step(0.985, star) * smoothstep(0.12, 0.0, length(off));
			float tw = 0.7 + 0.3 * sin(sky_time * 2.0 + star * 60.0);
			col += vec3(s * tw * 0.9) * smoothstep(0.2, 0.9, night) * (1.0 - cl.a) * smoothstep(0.05, 0.3, h);
		}
	} else {
		// below the horizon (only seen in reflections / radiance): urban ground bounce
		vec3 g = ground_color * mix(day_energy * 0.9, night_energy * 0.15, night);
		col = mix(col, g, smoothstep(0.0, -0.08, h));
	}
	COLOR = col;
}
