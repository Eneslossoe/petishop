shader_type spatial;
// Painted shop fascia that is backlit after dark (global `night_factor`).
global uniform float night_factor;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform float glow = 1.4;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	ALBEDO = c;
	ROUGHNESS = 0.42;
	SPECULAR = 0.45;
	EMISSION = c * glow * smoothstep(0.25, 0.75, night_factor);
}
