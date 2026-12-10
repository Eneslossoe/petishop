shader_type sky;
// Equirectangular HDRI sky that cross-fades day -> night (time of day system).
// HDR panoramas are linear: no source_color hint.

uniform sampler2D day_hdri : filter_linear, repeat_enable;
uniform sampler2D night_hdri : filter_linear, repeat_enable;
uniform float night_blend : hint_range(0.0, 1.0) = 0.0;
uniform float day_energy = 1.0;
uniform float night_energy = 1.0;
uniform float rotation = 0.0; // turns

void sky() {
	vec3 d = normalize(EYEDIR);
	float u = atan(d.x, -d.z) / TAU + 0.5 + rotation;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec2 uv = vec2(fract(u), v);
	// derivative-free sampling avoids the seam line at the wrap.
	vec3 day = textureLod(day_hdri, uv, 0.0).rgb * day_energy;
	vec3 night = textureLod(night_hdri, uv, 0.0).rgb * night_energy;
	COLOR = mix(day, night, night_blend);
}
