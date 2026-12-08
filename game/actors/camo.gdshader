// Uniform camo for the soldier body (object-space pattern, follows the skinned mesh).
// Hands/neck/face area (above the collar or beyond the wrist) uses a skin colour.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base : source_color = vec3(0.30, 0.33, 0.22);
uniform vec3 col_a : source_color = vec3(0.18, 0.22, 0.12);
uniform vec3 col_b : source_color = vec3(0.38, 0.30, 0.18);
uniform vec3 skin : source_color = vec3(0.55, 0.40, 0.30);
uniform vec3 team : source_color = vec3(0.2, 0.45, 0.85);
uniform float pattern_scale = 3.0;

varying vec3 o_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	o_pos = VERTEX;
}

void fragment() {
	vec3 p = o_pos * pattern_scale;
	float n1 = vnoise(p) * 0.65 + vnoise(p * 2.1) * 0.35;
	float n2 = vnoise(p * 1.3 + vec3(7.1, 3.3, 1.7));
	vec3 c = base;
	c = mix(c, col_a, smoothstep(0.52, 0.56, n1));
	c = mix(c, col_b, smoothstep(0.6, 0.64, n2));
	// fabric grain
	c *= 0.9 + 0.1 * vnoise(o_pos * 90.0);
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
