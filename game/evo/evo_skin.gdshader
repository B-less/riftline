shader_type spatial;
// Evo gun skin. Drawn as a material_overlay on top of the gun's normal
// materials (camo, metal) and adds animated light: flowing energy bands along
// the barrel, a network of glowing circuit lines, a rim glow, and a full-body
// pulse at max level. `surge` flashes it during inspects and kills.
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled;

uniform vec4 col_a : source_color = vec4(0.25, 0.65, 1.0, 1.0);
uniform vec4 col_b : source_color = vec4(0.75, 0.95, 1.0, 1.0);
uniform float level = 1.0;      // 1..7
uniform float surge = 0.0;      // 0..1, decays after inspect / kill
uniform float gun_len = 0.8;    // longest side of the gun mesh, keeps patterns the same size on every gun
uniform float z_front = -0.4;   // muzzle end of the mesh along z
uniform float style = 0.0;      // 0 lightning, 1 fire, 2 venom, 3 frost

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float t = TIME;
	vec3 p = lp / max(gun_len, 0.01);
	float along = (lp.z - z_front) / max(gun_len, 0.01);   // 0 at muzzle .. 1 at stock

	// Energy pulses running from the stock to the muzzle.
	float band = fract(along * 3.0 + t * (0.55 + 0.1 * style));
	float flow = smoothstep(0.0, 0.05, band) * (1.0 - smoothstep(0.05, 0.3, band));

	// Circuit / vein lines on the surface (object space so they stick to the gun).
	vec3 g = abs(fract(p * vec3(14.0, 14.0, 9.0)) - 0.5);
	float line_w = 0.035 + 0.015 * sin(t * 2.0 + along * 12.0);
	float lines = 1.0 - smoothstep(0.0, line_w, min(g.x, min(g.y, g.z)));
	// Break the grid up so it reads as veins rather than graph paper.
	vec2 cell = floor(p.yz * vec2(14.0, 9.0));
	lines *= step(0.35, hash(cell));

	// Theme flicker: lightning crackle, fire flicker, venom drip, frost shimmer.
	float flick = 1.0;
	if (style < 0.5) {
		flick = 0.6 + 0.8 * step(0.82, hash(vec2(floor(t * 14.0), floor(along * 8.0))));
	} else if (style < 1.5) {
		flick = 0.75 + 0.25 * sin(t * 9.0 + along * 20.0) * sin(t * 5.3 + p.y * 30.0);
	} else if (style < 2.5) {
		flick = 0.7 + 0.3 * sin(t * 3.0 - p.y * 25.0);
	} else {
		flick = 0.8 + 0.2 * sin(t * 1.5 + along * 6.0);
	}

	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float lv = clamp(level / 7.0, 0.0, 1.0);

	float k = lines * (0.35 + 0.9 * flow) * flick * (0.4 + 0.6 * lv);
	k += rim * (0.12 + 0.55 * lv);
	k += flow * 0.25 * lv;
	// Max level: the whole gun breathes with light.
	k += step(6.5, level) * (0.05 + 0.04 * sin(t * 3.0 + along * 9.0));
	k += surge * (0.6 + rim * 1.5 + lines);

	vec3 c = mix(col_a.rgb, col_b.rgb, 0.5 + 0.5 * sin(along * 10.0 - t * 2.5));
	ALBEDO = c * k;
}
