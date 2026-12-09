shader_type spatial;
// Evo kit crystals: faceted gem glow with internal plasma shimmer + reactive firing/streak heat.
render_mode specular_schlick_ggx;

uniform vec4 col : source_color = vec4(0.3, 0.7, 1.0, 1.0);
uniform float energy = 1.0;
uniform float flare = 0.0;
uniform float heat = 0.0;
uniform float streak = 0.0;

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.85);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float spd = 2.6 + streak * 2.5 + heat * 3.0;
	float pulse = 0.75 + 0.25 * sin(TIME * spd + dot(wp, vec3(11.0, 15.0, 9.0)));
	ALBEDO = col.rgb * 0.16;
	METALLIC = 0.4;
	ROUGHNESS = 0.04;
	float boost = energy * (0.6 + fres * 2.0) * pulse * (1.0 + streak * 0.65 + heat * 0.55) + flare * 2.8;
	EMISSION = mix(col.rgb, vec3(1.0), clamp(flare * 0.4 + heat * 0.2, 0.0, 0.5)) * boost;
}
