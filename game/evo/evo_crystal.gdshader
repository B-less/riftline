shader_type spatial;
// Evo kit crystals: glassy, faceted, glowing from inside. `flare` spikes
// during Evo reloads, inspects and kills.
render_mode specular_schlick_ggx;

uniform vec4 col : source_color = vec4(0.3, 0.7, 1.0, 1.0);
uniform float energy = 1.0;
uniform float flare = 0.0;

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float pulse = 0.75 + 0.25 * sin(TIME * 2.6 + dot(wp, vec3(9.0, 13.0, 7.0)));
	ALBEDO = col.rgb * 0.2;
	METALLIC = 0.3;
	ROUGHNESS = 0.06;
	EMISSION = col.rgb * (energy * (0.55 + fres * 1.8) * pulse + flare * 2.5);
}
