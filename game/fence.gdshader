// Chain-link fence: diamond wire pattern cut out with alpha scissor.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 wire_color : source_color = vec3(0.55, 0.56, 0.57);
uniform float cell = 0.065;
uniform float wire = 0.11;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 q = vec2(w_pos.x + w_pos.z, w_pos.y);
	vec2 r = vec2(q.x + q.y, q.x - q.y) / cell;
	vec2 f = abs(fract(r) - 0.5);
	float a = step(0.5 - wire, max(f.x, f.y));
	// Fade the mesh out at distance so it does not shimmer.
	float fw = max(fwidth(r.x), fwidth(r.y));
	a *= 1.0 - smoothstep(0.35, 0.7, fw);
	ALBEDO = wire_color;
	METALLIC = 0.8;
	ROUGHNESS = 0.45;
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
