// Holographic dome for Evo LV7 kills: a glowing grid hemisphere that expands
// and fades (see EvoFx.dome()). Unshaded, additive, no textures.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 col : source_color = vec4(0.4, 0.9, 1.0, 1.0);
uniform float fade = 1.0;

void fragment() {
	// Grid lines: 32 around, 10 up (UV.y 0..0.5 covers the hemisphere).
	vec2 g = UV * vec2(32.0, 20.0);
	vec2 f = abs(fract(g) - 0.5);
	float line = 1.0 - smoothstep(0.42, 0.48, max(f.x, f.y));
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	float scan = smoothstep(0.96, 1.0, sin(UV.y * 60.0 - TIME * 9.0) * 0.5 + 0.5);
	float a = (line * 0.3 + fres * 0.35 + scan * 0.2) * fade;
	ALBEDO = col.rgb * a;
}
