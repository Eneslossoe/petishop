shader_type spatial;
// Window glass with a fake room behind it ("interior mapping"): the view ray is
// intersected with a box room (walls / floor / ceiling / back wall) starting at the
// glass plane, so every window shows a different furnished, lit room with real
// parallax - no textures, no photographs. The glass itself reflects the sky through
// the engine's specular (Fresnel). `night_factor` (global, 0 day .. 1 night) is set
// by scripts/game_world.gd; at night some rooms switch their lights on.
render_mode cull_back;

global uniform float night_factor;
uniform float room_width = 3.0;        // room cell along the facade (m)
uniform float floor_height = 3.0;      // storey height (m)
uniform float room_depth = 4.0;        // glass -> back wall (m)
uniform float y_offset = 0.0;          // storey grid origin
uniform float shop = 0.0;              // 1 = shop interior (bright, shelves)
uniform float lit_chance = 0.42;       // share of rooms lit at night
uniform float day_light = 0.22;        // interior brightness seen from outside by day

varying vec3 w_pos;
varying vec3 w_nrm;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 palette(float h) {
	// believable wall paints: warm white, beige, pale grey, sage, dusty blue, ochre
	vec3 c[6] = vec3[](vec3(0.86, 0.84, 0.79), vec3(0.80, 0.72, 0.60), vec3(0.70, 0.71, 0.72),
		vec3(0.62, 0.68, 0.58), vec3(0.58, 0.64, 0.72), vec3(0.82, 0.66, 0.42));
	return c[int(h * 5.999)];
}

// muted retail packaging: kraft, cream, red, teal, navy, green, mustard, white
vec3 packaging(float h) {
	vec3 c[8] = vec3[](vec3(0.62, 0.48, 0.32), vec3(0.86, 0.82, 0.70), vec3(0.66, 0.20, 0.16),
		vec3(0.18, 0.46, 0.48), vec3(0.16, 0.22, 0.38), vec3(0.30, 0.48, 0.26), vec3(0.80, 0.62, 0.22),
		vec3(0.90, 0.90, 0.88));
	return mix(c[int(h * 7.999)], vec3(0.55), 0.22);
}

// a run of shelving seen in a shop: boards, rows of products of varied height in
// facings of alike packs, a few gaps, the shadow under each board
vec3 shelving(vec3 wall, float x, float y, float cols, float seed) {
	if (y < 0.05 || y > 0.74) {
		return wall;
	}
	float row = floor(y * 6.0);
	float f = fract(y * 6.0);
	vec3 col = wall * 0.5;                                   // shelving back panel
	float cx = x * cols;
	float ci = floor(cx);
	float cf = fract(cx);
	float facing = floor(ci / 3.0);
	float item_h = 0.38 + 0.4 * hash13(vec3(facing, row, seed));
	float gap = step(0.07, cf) * step(cf, 0.95);
	float present = step(0.1, hash13(vec3(ci, row, seed + 3.1)));
	float item = step(f, item_h) * step(0.03, f) * gap * present;
	vec3 pk = packaging(hash13(vec3(facing, row, seed + 7.7)));
	float band = step(0.35, f / item_h) * step(f / item_h, 0.62) * step(0.5, hash13(vec3(facing, row, seed + 1.3)));
	pk = mix(pk, vec3(0.9, 0.89, 0.86), band * 0.6);         // label band
	pk *= 0.78 + 0.22 * smoothstep(0.0, 0.5, cf);            // rounded side shading
	col = mix(col, pk, item);
	col = mix(col, vec3(0.74, 0.74, 0.72), step(0.88, f));   // the board above
	col *= 0.62 + 0.38 * smoothstep(0.88, 0.45, f);          // its shadow
	return col;
}

void fragment() {
	// facade frame: outward normal n, tangent t (horizontal), up
	vec3 n = abs(w_nrm.x) > abs(w_nrm.z) ? vec3(sign(w_nrm.x), 0.0, 0.0) : vec3(0.0, 0.0, sign(w_nrm.z));
	vec3 t = vec3(-n.z, 0.0, n.x);
	vec3 rd = normalize(w_pos - CAMERA_POSITION_WORLD);
	float along = dot(w_pos, t);
	float cell_u = floor(along / room_width);
	float cell_v = floor((w_pos.y - y_offset) / floor_height);
	float plane = dot(w_pos, n);
	vec3 id = vec3(cell_u, cell_v, floor(plane * 2.0) + n.x * 17.0 + n.z * 31.0);
	float h1 = hash13(id + 0.37);
	float h2 = hash13(id * 1.7 + 4.1);
	float h3 = hash13(id * 2.3 + 9.7);
	float rw = room_width * (shop > 0.5 ? 2.0 : 1.0);

	// ray in room space: u in [0,1] across, v in [0,1] up, w in [0,1] deep
	vec3 o = vec3(fract(along / rw), fract((w_pos.y - y_offset) / floor_height), 0.0);
	vec3 d = vec3(dot(rd, t) / rw, rd.y / floor_height, dot(rd, -n) / room_depth);
	d.z = max(d.z, 1e-3);
	vec3 tt;
	tt.x = ((d.x > 0.0 ? 1.0 : 0.0) - o.x) / (abs(d.x) < 1e-5 ? 1e-5 : d.x);
	tt.y = ((d.y > 0.0 ? 1.0 : 0.0) - o.y) / (abs(d.y) < 1e-5 ? 1e-5 : d.y);
	tt.z = (1.0 - o.z) / d.z;
	float k = min(min(tt.x, tt.y), tt.z);
	vec3 p = o + d * k;

	vec3 wall = palette(h1);
	vec3 col;
	float depth = p.z;
	if (k == tt.z) {
		// back wall: picture frame / shelving / doorway
		col = wall * 0.92;
		if (shop > 0.5) {
			col = shelving(col, p.x, p.y, 34.0, h2);
		} else {
			float sofa = step(p.y, 0.26) * step(0.2 + h2 * 0.2, p.x) * step(p.x, 0.65 + h2 * 0.2);
			col = mix(col, mix(vec3(0.25, 0.22, 0.2), vec3(0.35, 0.18, 0.12), h3), sofa);
			float pic = step(0.45, p.y) * step(p.y, 0.68) * step(0.35, p.x) * step(p.x, 0.55);
			col = mix(col, vec3(0.3, 0.35, 0.4) * (0.6 + h3), pic * step(0.4, h3));
			float door = step(0.78, p.x) * step(p.x, 0.95) * step(p.y, 0.72) * step(0.5, h2);
			col = mix(col, wall * 0.35, door);
		}
	} else if (k == tt.y) {
		if (d.y < 0.0) {
			// floor: wood planks or carpet
			float plank = fract(p.x * rw / 0.18);
			vec3 wood = mix(vec3(0.42, 0.28, 0.17), vec3(0.55, 0.39, 0.24), hash13(vec3(floor(p.x * rw / 0.18), floor(p.z * 3.0), h1)));
			wood *= 0.85 + 0.15 * smoothstep(0.0, 0.06, plank);
			col = mix(wood, vec3(0.45, 0.42, 0.4), step(0.65, h3));
		} else {
			col = vec3(0.9, 0.9, 0.88);          // ceiling
		}
	} else {
		col = wall;                               // side walls
		if (shop > 0.5) {
			col = shelving(col, p.z, p.y, 26.0, h3 + 5.0);
		}
	}
	// curtains / blinds just behind the glass (per room)
	float curt = 0.0;
	if (shop < 0.5) {
		float side = h2 * 0.32;
		curt = step(o.x, side) + step(1.0 - side * 0.8, o.x);
		curt = clamp(curt, 0.0, 1.0) * step(0.25, h3);
		float folds = 0.75 + 0.25 * sin(o.x * rw * 40.0);
		vec3 cc = mix(vec3(0.85, 0.83, 0.78), vec3(0.55, 0.45, 0.4), step(0.7, h1));
		col = mix(col, cc * folds, curt * 0.92);
		float blind = step(0.86 - h1 * 0.4, o.y) * step(h3, 0.25);
		col = mix(col, vec3(0.8, 0.79, 0.76) * (0.85 + 0.15 * step(0.5, fract(o.y * floor_height * 12.0))), blind);
		curt = max(curt, blind);
	}

	// lighting: daylight from the window falls off with depth; lamps at night
	float day = mix(1.0, 0.35, depth) * day_light * (shop > 0.5 ? 1.8 : 1.0);
	bool lit = h3 < lit_chance || shop > 0.5;
	vec3 lamp = vec3(1.0, 0.82, 0.58) * (shop > 0.5 ? vec3(0.95, 0.98, 1.05) : vec3(1.0));
	float spot = 1.0 - smoothstep(0.0, 0.75, length(vec2(p.x - 0.5, (p.z - 0.45) * 1.4)));
	float night_l = lit ? (0.55 + 0.6 * spot * (1.0 - step(0.999, p.y))) * (shop > 0.5 ? 1.6 : 1.0) : 0.015;
	vec3 light = mix(vec3(day), lamp * night_l, night_factor);
	if (curt > 0.5) {
		light = mix(vec3(day * 1.6), lamp * (lit ? 0.7 : 0.012), night_factor);
	}
	ALBEDO = vec3(0.0);
	EMISSION = col * light;
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.5;
}
