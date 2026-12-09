shader_type spatial;
// Molten lava skin: plates of cooled black basalt split by glowing cracks of
// flowing magma. The cracks pulse and the magma drifts toward the muzzle;
// some plates are still half-molten with heat glowing through their surface.
// Drawn as an opaque overlay on the gun mesh (object-space, so it sticks).
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float gun_len = 0.8;
uniform float z_front = -0.4;
uniform float heat = 1.0;          // overall glow strength
uniform float flare = 0.0;         // extra glow while firing / inspecting
uniform vec4 hot : source_color = vec4(1.0, 0.85, 0.35, 1.0);
uniform vec4 warm : source_color = vec4(1.0, 0.32, 0.04, 1.0);
uniform vec4 cool : source_color = vec4(0.35, 0.03, 0.01, 1.0);

varying vec3 lp;
varying vec3 ln;

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
}

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash2(i).x;
	float b = hash2(i + vec2(1.0, 0.0)).x;
	float c = hash2(i + vec2(0.0, 1.0)).x;
	float d = hash2(i + vec2(1.0, 1.0)).x;
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Voronoi: x = distance to the nearest cell edge, y = random id of the cell.
vec2 voronoi(vec2 p) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	vec2 mg;
	vec2 mr;
	float md = 8.0;
	float id = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				mr = r;
				mg = g;
				id = o.x;
			}
		}
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = mg + vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			vec2 r = g + o - f;
			if (dot(mr - r, mr - r) > 0.00001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}
	return vec2(md, id);
}

vec3 studio(vec3 r) {
	float y = r.y;
	vec3 c = mix(vec3(0.1, 0.08, 0.07), mix(vec3(0.5), vec3(0.9), smoothstep(0.0, 0.8, y)), smoothstep(-0.12, 0.08, y));
	c += vec3(1.0) * exp(-pow((y - 0.06) * 18.0, 2.0));
	return c;
}

void fragment() {
	float L = max(gun_len, 0.01);
	vec3 p = lp / L;
	float t = TIME;
	// Pick the projection that suits this face (sides use z/y, top and bottom z/x).
	vec3 an = abs(normalize(ln));
	vec2 uv = an.y > 0.7 ? p.zx : p.zy;
	uv *= 9.0;
	// Slow flow toward the muzzle and a gentle warp so the cracks look organic.
	vec2 flow = uv + vec2(t * 0.06, 0.0);
	vec2 warp = vec2(noise(flow * 1.7 + 3.1), noise(flow * 1.7 - 7.3)) - 0.5;
	vec2 v = voronoi(uv + warp * 0.55);
	float edge = v.x;
	float cell = v.y;

	// Crack glow: white-hot core, orange body, red falloff.
	float core = 1.0 - smoothstep(0.0, 0.035, edge);
	float body = 1.0 - smoothstep(0.0, 0.1, edge);
	float halo = 1.0 - smoothstep(0.0, 0.22, edge);
	float pulse = 0.75 + 0.25 * sin(t * 2.2 + cell * 30.0 + uv.x * 0.8);
	float magma = noise(flow * 3.0 + vec2(0.0, t * 0.15));
	// About one plate in five is still molten underneath.
	float molten = smoothstep(0.82, 0.95, cell) * (0.5 + 0.5 * magma);

	vec3 glow = hot.rgb * core * 2.2 + warm.rgb * body * 1.4 + cool.rgb * halo * 0.8;
	glow += mix(cool.rgb, warm.rgb, magma) * molten * 1.2;
	glow *= pulse * heat * (1.0 + flare * 1.5);

	// Basalt crust: near-black, slightly glossy where it cooled smooth.
	float grain = noise(uv * 6.0) * 0.5 + noise(uv * 17.0) * 0.25;
	vec3 crust = vec3(0.045, 0.04, 0.038) + vec3(0.03, 0.025, 0.02) * grain;
	float ridge = smoothstep(0.1, 0.3, edge);   // plates are raised from the cracks
	crust *= mix(0.55, 1.0, ridge);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 env = studio(reflect(-v_world, n_world)) * (0.05 + 0.4 * fres) * ridge * (1.0 - molten);

	ALBEDO = crust * (1.0 - body);
	ROUGHNESS = mix(0.35, 0.8, grain);
	METALLIC = 0.2;
	EMISSION = glow + env;
	ALPHA = 1.0;
}
