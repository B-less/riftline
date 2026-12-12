shader_type spatial;
// Blood Strike–style realistic Evo livery repaint (LV5+).
// Combines directional brushed anodized metal, forged carbon-fiber weave,
// recessed panel seams, and theme-specific metallic scales/chevrons.
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float style = 0.0;      // 0 wolf, 1 dragon, 2 viper, 3 phoenix, 4 imperial seraph, 5 cyber kitsune, 6 plasma reaper
uniform float coverage = 1.0;   // 0..1 how much of the gun is repainted
uniform float gun_len = 0.8;
uniform float z_front = -0.4;
uniform float y_mid = 0.0;
uniform float heat = 0.0;
uniform float streak = 0.0;

varying vec3 lp;
varying vec3 ln;

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
}

vec3 studio(vec3 r) {
	float y = r.y;
	vec3 sky = mix(vec3(0.14, 0.16, 0.2), mix(vec3(0.85, 0.9, 1.0), vec3(1.35), smoothstep(0.0, 0.8, y)), smoothstep(-0.1, 0.1, y));
	vec3 c = mix(vec3(0.12, 0.1, 0.09), sky, smoothstep(-0.18, 0.08, y));
	c += vec3(1.8) * exp(-pow((y - 0.05) * 20.0, 2.0));
	c += vec3(1.1) * exp(-pow((y - 0.52) * 7.5, 2.0)) * smoothstep(0.15, 0.9, abs(r.x));
	return c;
}

void fragment() {
	float L = max(gun_len, 0.01);
	float along = (lp.z - z_front) / L;      // 0 muzzle .. 1 stock
	float h = (lp.y - y_mid) / L;            // height in gun lengths
	vec3 p = lp / L;

	// Directional brushed metal + forged carbon-fiber weave micro-detail.
	float brush = sin(p.z * 260.0 + sin(p.y * 90.0) * 1.5) * 0.5 + 0.5;
	vec2 cf_uv = vec2(p.z + p.y, p.z - p.y) * 95.0;
	float cf_a = step(0.5, fract(cf_uv.x)) * (0.4 + 0.6 * sin(cf_uv.y * 6.2831));
	float cf_b = step(0.5, fract(cf_uv.y)) * (0.4 + 0.6 * sin(cf_uv.x * 6.2831));
	float carbon = mix(0.68, 1.08, max(cf_a, cf_b));

	// Machined panel seams along the receiver.
	float seam_z = 1.0 - smoothstep(0.0, 0.004, abs(fract(along * 4.5 + 0.2) - 0.5));
	float seam_h = 1.0 - smoothstep(0.0, 0.0035, abs(h + 0.032));
	float seam = clamp(max(seam_z * step(0.15, along), seam_h), 0.0, 1.0);

	vec3 col;
	float metal = 0.4;
	float rough = 0.28;
	float gold = 0.0;
	vec3 accent = vec3(0.3, 0.7, 1.0);
	float holy = 0.0;   // glowing lines (Seraph gold, Kitsune neon, Reaper plasma)
	vec3 holy_col = vec3(1.0, 0.74, 0.3);

	if (style < 0.5) {
		// Thunder Wolf: satin pearl-ceramic upper, dark forged carbon lower, brushed gold inlays.
		float upper = smoothstep(-0.055, -0.025, h);
		vec3 dark_titanium = vec3(0.11, 0.13, 0.16) * carbon;
		vec3 pearl_ceramic = vec3(0.86, 0.89, 0.94) * mix(0.95, 1.04, brush);
		col = mix(dark_titanium, pearl_ceramic, upper);
		metal = mix(0.82, 0.22, upper);
		rough = mix(0.24, 0.3, upper);
		float stripe = 1.0 - smoothstep(0.0, 0.0045, abs(h + 0.04));
		stripe += (1.0 - smoothstep(0.0, 0.0028, abs(h - 0.018))) * step(0.12, along);
		gold = clamp(stripe, 0.0, 1.0);
		accent = vec3(0.3, 0.75, 1.0);
	} else if (style < 1.5) {
		// Blaze Dragon: obsidian carbon base + metallic crimson dragon scales + forged gold rims.
		vec2 cell = vec2(along * 32.0, h * 32.0);
		cell.x += 0.5 * mod(floor(cell.y), 2.0);
		vec2 f = fract(cell) - vec2(0.5, 0.22);
		float d = length(f * vec2(1.0, 1.28));
		vec3 scale_c = mix(vec3(0.62, 0.06, 0.04), vec3(0.14, 0.02, 0.02), smoothstep(0.1, 0.5, d));
		float lower = smoothstep(-0.07, -0.02, h);
		col = mix(vec3(0.08, 0.07, 0.075) * carbon, scale_c * mix(0.92, 1.08, brush), lower);
		gold = smoothstep(0.42, 0.48, d) * (1.0 - smoothstep(0.51, 0.57, d)) * lower;
		metal = mix(0.45, 0.72, lower);
		rough = mix(0.34, 0.2, lower);
		accent = vec3(1.0, 0.4, 0.08);
	} else if (style < 2.5) {
		// Venom Viper: satin gunmetal carbon + hexagonal emerald anodized scales.
		vec2 cell = vec2(along * 38.0 + h * 38.0, along * 38.0 - h * 38.0);
		vec2 f = abs(fract(cell) - 0.5);
		float d = max(f.x, f.y);
		float scale_mask = 1.0 - smoothstep(0.28, 0.42, d);
		col = mix(vec3(0.045, 0.055, 0.06) * carbon, vec3(0.04, 0.36, 0.16) * mix(0.9, 1.1, brush), scale_mask);
		gold = (1.0 - smoothstep(0.0, 0.003, abs(h + 0.035))) * 0.7;
		metal = mix(0.7, 0.9, scale_mask);
		rough = mix(0.28, 0.16, scale_mask);
		accent = vec3(0.35, 1.0, 0.25);
	} else if (style < 3.5) {
		// Frost Phoenix: frosted titanium & glacier pearl with gold feather chevrons.
		float grad = smoothstep(0.12, 0.92, along);
		col = mix(vec3(0.94, 0.97, 1.0), vec3(0.42, 0.7, 0.92), grad) * mix(0.94, 1.05, brush);
		float chev = fract(along * 13.0 + abs(h) * 8.5);
		gold = (1.0 - smoothstep(0.0, 0.055, abs(chev - 0.5))) * step(0.08, along) * step(along, 0.78);
		metal = mix(0.28, 0.65, grad);
		rough = mix(0.26, 0.18, grad);
		accent = vec3(0.45, 0.88, 1.0);
	} else if (style < 4.5) {
		// Imperial Seraph: glazed pearl armour with molten gold light flowing
		// through it, and polished black underneath (day and night).
		float lower = 1.0 - smoothstep(-0.05, -0.035, h);
		vec3 pearl = vec3(0.97, 0.95, 0.9) * mix(0.97, 1.03, brush);
		col = mix(pearl, vec3(0.06, 0.055, 0.06) * carbon, lower);
		// Thin wavy gold lines flowing from the stock toward the muzzle.
		float w1 = h * 26.0 + sin(along * 14.0 - TIME * 0.8) * 0.35 + sin(along * 37.0) * 0.08;
		float w2 = h * 41.0 - sin(along * 11.0 + 1.7 - TIME * 0.6) * 0.45;
		float l1 = 1.0 - smoothstep(0.015, 0.05, abs(fract(w1) - 0.5));
		float l2 = (1.0 - smoothstep(0.01, 0.035, abs(fract(w2) - 0.5))) * 0.8;
		float pulse_v = 0.65 + 0.35 * smoothstep(0.6, 1.0, sin(along * 9.0 + TIME * 2.0) * 0.5 + 0.5);
		float vein = max(l1, l2) * pulse_v;
		float band = (1.0 - smoothstep(0.0, 0.003, abs(h + 0.03))) + (1.0 - smoothstep(0.0, 0.002, abs(h + 0.042)));
		gold = clamp(vein * (1.0 - lower) + band, 0.0, 1.0);
		holy = vein * (1.0 - lower) * (0.75 + 0.25 * sin(TIME * 2.2 + along * 12.0));
		metal = mix(0.1, 0.85, lower);
		rough = mix(0.18, 0.14, lower);
		accent = vec3(1.0, 0.8, 0.35);
	} else if (style < 5.5) {
		// Cyber Kitsune: pearl shell over matte black, with neon circuit
		// traces that light up in pulses racing toward the muzzle.
		float lower = 1.0 - smoothstep(-0.045, -0.03, h);
		col = mix(vec3(0.93, 0.94, 0.96) * mix(0.97, 1.03, brush), vec3(0.05, 0.05, 0.06) * carbon, lower);
		vec2 g = vec2(along * 20.0, h * 26.0);
		vec2 cell = floor(g);
		float rnd = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		vec2 fg = fract(g);
		float trace = rnd > 0.5 ? 1.0 - smoothstep(0.02, 0.05, abs(fg.y - 0.5)) : 1.0 - smoothstep(0.02, 0.05, abs(fg.x - 0.5));
		trace *= step(0.55, rnd);
		float pad = 1.0 - smoothstep(0.12, 0.2, length(fg - 0.5));
		trace = max(trace, pad * step(0.85, rnd));
		float run = smoothstep(0.7, 1.0, sin(along * 18.0 - TIME * 6.0 + h * 10.0) * 0.5 + 0.5);
		holy = trace * (0.35 + 0.65 * run);
		holy_col = mix(vec3(1.0, 0.45, 0.1), vec3(0.3, 0.95, 1.0), lower);
		col = mix(col, holy_col, trace * 0.8);
		metal = mix(0.15, 0.6, lower);
		rough = mix(0.22, 0.4, lower);
		accent = vec3(1.0, 0.5, 0.15);
	} else {
		// Plasma Reaper: black gunmetal with plasma veins that breathe, and a
		// bright scan band sweeping down the gun.
		col = vec3(0.05, 0.05, 0.055) * carbon * mix(0.9, 1.1, brush);
		float v1 = abs(fract(along * 9.0 + sin(h * 45.0 + along * 7.0) * 0.35) - 0.5);
		float v2 = abs(fract(h * 30.0 + sin(along * 21.0) * 0.4) - 0.5);
		float vein = max(1.0 - smoothstep(0.012, 0.035, v1), (1.0 - smoothstep(0.01, 0.03, v2)) * 0.6);
		float breathe = 0.5 + 0.5 * sin(TIME * 1.6);
		float scan = 1.0 - smoothstep(0.0, 0.03, abs(fract(along * 0.6 - TIME * 0.35) - 0.5));
		holy = vein * (0.2 + 0.35 * breathe) + scan * 0.35;
		holy_col = mix(vec3(0.5, 1.0, 0.3), vec3(0.7, 0.3, 1.0), smoothstep(-0.05, 0.05, h));
		col = mix(col, holy_col * 0.4, vein * 0.35);
		metal = 0.9;
		rough = 0.25;
		accent = vec3(0.55, 1.0, 0.35);
	}

	vec3 gold_c = vec3(1.0, 0.8, 0.36) * mix(0.9, 1.1, brush);
	col = mix(col, gold_c, gold);
	metal = mix(metal, 1.0, gold);
	rough = mix(rough, 0.16, gold);
	// Darken recessed panel seams.
	col *= mix(1.0, 0.42, seam);
	rough = mix(rough, 0.7, seam);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 env = studio(reflect(-v_world, n_world));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);

	// Muzzle heat tint when firing rapidly.
	float muzzle_heat = heat * (1.0 - smoothstep(0.0, 0.35, along));

	ALBEDO = col * mix(1.0, 0.38, metal);
	METALLIC = metal * 0.65;
	ROUGHNESS = rough;
	EMISSION = mix(env * (0.04 + 0.42 * fres), env * col, metal) * mix(0.32, 0.62, metal)
		+ accent * (muzzle_heat * 0.55 + streak * fres * 0.35)
		+ holy_col * holy * (0.9 + streak * 0.6);
	ALPHA = clamp(coverage, 0.0, 1.0);
}
