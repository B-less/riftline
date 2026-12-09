shader_type spatial;
// Evo repaint: from level 5 the gun itself is repainted in the theme's livery
// (pearl and silver with gold pinstripes, crimson with gold dragon scales,
// black chrome with emerald scales, white-to-ice with gold feather chevrons).
// Drawn as an overlay on the gun mesh; the glowing Evo skin is its next pass.
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float style = 0.0;      // 0 wolf, 1 dragon, 2 viper, 3 phoenix
uniform float coverage = 1.0;   // 0..1 how much of the gun is repainted
uniform float gun_len = 0.8;
uniform float z_front = -0.4;
uniform float y_mid = 0.0;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

vec3 studio(vec3 r) {
	float y = r.y;
	vec3 c = mix(vec3(0.16, 0.13, 0.1), mix(vec3(0.75), vec3(1.2), smoothstep(0.0, 0.8, y)), smoothstep(-0.12, 0.08, y));
	c += vec3(1.5) * exp(-pow((y - 0.06) * 18.0, 2.0));
	c += vec3(1.0) * exp(-pow((y - 0.55) * 7.0, 2.0)) * smoothstep(0.2, 0.9, abs(r.x));
	return c;
}

void fragment() {
	float L = max(gun_len, 0.01);
	float along = (lp.z - z_front) / L;      // 0 muzzle .. 1 stock
	float h = (lp.y - y_mid) / L;            // height, in gun lengths
	vec3 col;
	float metal = 0.3;
	float rough = 0.3;
	float gold = 0.0;
	if (style < 0.5) {
		// Thunder Wolf: pearl white upper, polished silver lower, gold pinstripes.
		col = mix(vec3(0.75, 0.78, 0.82), vec3(0.84, 0.86, 0.9), smoothstep(-0.06, -0.03, h));
		metal = mix(0.95, 0.15, smoothstep(-0.06, -0.03, h));
		float stripe = 1.0 - smoothstep(0.0, 0.004, abs(h + 0.045));
		stripe += 1.0 - smoothstep(0.0, 0.0025, abs(h - 0.02));
		gold = clamp(stripe, 0.0, 1.0);
	} else if (style < 1.5) {
		// Blaze Dragon: crimson lacquer with gold-edged scales.
		vec2 cell = vec2(along * 34.0, h * 34.0);
		cell.x += 0.5 * mod(floor(cell.y), 2.0);
		vec2 f = fract(cell) - vec2(0.5, 0.2);
		float d = length(f * vec2(1.0, 1.3));
		col = mix(vec3(0.55, 0.05, 0.03), vec3(0.25, 0.02, 0.02), smoothstep(0.1, 0.5, d));
		gold = smoothstep(0.4, 0.46, d) * (1.0 - smoothstep(0.5, 0.56, d));
		metal = 0.6;
		rough = 0.22;
	} else if (style < 2.5) {
		// Venom Viper: black chrome with emerald diamond scales.
		vec2 cell = vec2(along * 40.0 + h * 40.0, along * 40.0 - h * 40.0);
		vec2 f = abs(fract(cell) - 0.5);
		float d = max(f.x, f.y);
		col = mix(vec3(0.02, 0.3, 0.14), vec3(0.03, 0.03, 0.035), smoothstep(0.3, 0.42, d));
		gold = 0.0;
		metal = 0.85;
		rough = 0.15;
	} else {
		// Frost Phoenix: white melting into ice blue, gold feather chevrons.
		col = mix(vec3(0.95, 0.97, 1.0), vec3(0.55, 0.78, 0.95), smoothstep(0.2, 0.95, along));
		float chev = fract(along * 14.0 + abs(h) * 9.0);
		gold = 1.0 - smoothstep(0.0, 0.06, abs(chev - 0.5));
		gold *= step(0.08, along) * step(along, 0.75);
		metal = 0.25;
		rough = 0.25;
	}
	vec3 gold_c = vec3(1.0, 0.78, 0.33);
	col = mix(col, gold_c, gold);
	metal = mix(metal, 1.0, gold);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 env = studio(reflect(-v_world, n_world));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);

	ALBEDO = col * mix(1.0, 0.4, metal);
	METALLIC = metal * 0.5;
	ROUGHNESS = rough;
	EMISSION = mix(env * (0.03 + 0.35 * fres), env * col, metal) * mix(0.3, 0.5, metal);
	ALPHA = clamp(coverage, 0.0, 1.0);
}
