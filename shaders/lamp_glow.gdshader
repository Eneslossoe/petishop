shader_type spatial;
// Street-lamp bulb / lantern glass: dim by day, glowing at night (global `night_factor`).
render_mode unshaded, cull_disabled;
global uniform float night_factor;
uniform vec3 colour : source_color = vec3(1.0, 0.8, 0.55);
uniform float energy = 6.0;

void fragment() {
	float on = smoothstep(0.3, 0.7, night_factor);
	ALBEDO = mix(vec3(0.75, 0.74, 0.7) * 0.6, colour * energy, on);
}
