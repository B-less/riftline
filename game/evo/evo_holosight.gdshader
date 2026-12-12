shader_type spatial;
// Kitsune holographic sight: a projected ring with faint scan lines and a
// soft edge glow. No glass: the middle stays almost fully clear.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 col : source_color = vec4(0.2, 0.9, 1.0, 1.0);
uniform vec4 col2 : source_color = vec4(1.0, 0.45, 0.1, 1.0);
uniform float surge = 0.0;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float edge = 1.0 - smoothstep(0.0, 0.045, abs(r - 0.9));
	float inner = 1.0 - smoothstep(0.0, 0.02, abs(r - 0.82));
	float a = atan(p.y, p.x);
	// Rotating segment marks on the ring.
	float ticks = step(0.75, fract(a / 0.3927 + TIME * 0.25)) * (1.0 - smoothstep(0.0, 0.03, abs(r - 0.86)));
	float scan = (0.5 + 0.5 * sin((p.y + TIME * 0.35) * 70.0)) * (1.0 - smoothstep(0.75, 0.9, r)) * 0.035;
	float flick = 0.92 + 0.08 * sin(TIME * 23.0);
	vec3 c = col.rgb * (edge * 1.1 + inner * 0.35 + scan) + col2.rgb * ticks * 0.9;
	ALBEDO = c * flick * (1.0 + surge * 0.6) * step(r, 1.0);
}
