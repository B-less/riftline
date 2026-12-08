// Harbour water: gentle swell plus two scrolling ripple layers.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.02, 0.07, 0.09);
uniform vec3 shallow_color : source_color = vec3(0.06, 0.15, 0.16);
uniform float wave_height = 0.08;
uniform sampler2D noise_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_macro : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME;
	VERTEX.y += sin(w_pos.x * 0.15 + t * 1.1) * wave_height + sin(w_pos.z * 0.21 + t * 0.8) * wave_height * 0.75;
}

void fragment() {
	vec2 uv1 = w_pos.xz * 0.035 + vec2(TIME * 0.012, TIME * 0.007);
	vec2 uv2 = w_pos.xz * 0.09 + vec2(-TIME * 0.02, TIME * 0.015);
	vec2 n1 = texture(noise_normal, uv1).xy * 2.0 - 1.0;
	vec2 n2 = texture(noise_normal, uv2).xy * 2.0 - 1.0;
	vec2 d = (n1 + n2) * 0.3;
	vec3 nw = normalize(vec3(d.x, 1.0, d.y));
	float m = texture(noise_macro, w_pos.xz * 0.01).r;
	ALBEDO = mix(deep_color, shallow_color, m * 0.6);
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
