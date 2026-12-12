shader_type spatial;
// Themed red-dot reticles, drawn on a small quad inside the sight's lens.
// 0 wolf (dot + ears and jaw outline), 1 dragon (slit eye), 2 viper (fangs),
// 3 phoenix (wings), 4 lava (broken ring).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float style = 0.0;
uniform vec4 col : source_color = vec4(0.3, 0.8, 1.0, 1.0);
uniform float intensity = 1.15;

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float reticle(vec2 p) {
	// p in -1..1, y up.
	float w = 0.085;
	float d = length(p) - 0.09;                       // centre dot
	if (style < 0.5) {
		// Wolf head: two ears, cheeks and a pointed jaw around the dot.
		float e = min(seg(p, vec2(-0.55, 0.25), vec2(-0.42, 0.75)), seg(p, vec2(-0.42, 0.75), vec2(-0.18, 0.4)));
		e = min(e, min(seg(p, vec2(0.55, 0.25), vec2(0.42, 0.75)), seg(p, vec2(0.42, 0.75), vec2(0.18, 0.4))));
		e = min(e, min(seg(p, vec2(-0.55, 0.25), vec2(-0.45, -0.25)), seg(p, vec2(0.55, 0.25), vec2(0.45, -0.25))));
		e = min(e, min(seg(p, vec2(-0.45, -0.25), vec2(0.0, -0.7)), seg(p, vec2(0.45, -0.25), vec2(0.0, -0.7))));
		d = min(d, e - w * 0.6);
	} else if (style < 1.5) {
		// Dragon eye: almond outline with a vertical slit pupil.
		vec2 q = p / vec2(0.75, 0.42);
		float almond = abs(length(vec2(q.x, abs(q.y) + 0.55)) - 1.15);
		float slit = max(abs(p.x) - 0.05, abs(p.y) - 0.32);
		d = min(min(d, almond * 0.42 - w * 0.5), slit);
	} else if (style < 2.5) {
		// Viper fangs: two curved fangs either side, tips pointing down at the dot.
		float f = 9.0;
		for (int i = 0; i < 2; i++) {
			float sx = i == 0 ? -1.0 : 1.0;
			for (int k = 0; k < 6; k++) {
				float t0 = float(k) / 6.0;
				float t1 = float(k + 1) / 6.0;
				vec2 a = vec2(sx * (0.5 - 0.3 * t0 * t0), 0.6 - 0.75 * t0);
				vec2 b = vec2(sx * (0.5 - 0.3 * t1 * t1), 0.6 - 0.75 * t1);
				f = min(f, seg(p, a, b) - w * (1.2 - t0));
			}
		}
		d = min(d, f);
	} else if (style < 3.5) {
		// Phoenix wings: three swept arcs per side.
		float f = 9.0;
		for (int i = 0; i < 2; i++) {
			float sx = i == 0 ? -1.0 : 1.0;
			for (int k = 0; k < 3; k++) {
				float r = 0.3 + float(k) * 0.18;
				float ang0 = radians(10.0 + float(k) * 6.0);
				float ang1 = radians(70.0 - float(k) * 8.0);
				vec2 a = vec2(sx * cos(ang0), sin(ang0)) * r + vec2(0.0, -0.1);
				vec2 m = vec2(sx * cos((ang0 + ang1) * 0.5), sin((ang0 + ang1) * 0.5)) * (r + 0.08) + vec2(0.0, -0.1);
				vec2 b = vec2(sx * cos(ang1), sin(ang1)) * r + vec2(0.0, -0.1);
				f = min(f, min(seg(p, a, m), seg(p, m, b)) - w * 0.6);
			}
		}
		d = min(d, f);
	} else if (style > 4.5 && style < 5.5) {
		// Seraph: a thin halo with four short rays and a crown point above.
		float ring = abs(length(p) - 0.5) - w * 0.45;
		float rays = 9.0;
		for (int k = 0; k < 4; k++) {
			float ang = radians(45.0 + float(k) * 90.0);
			vec2 dd = vec2(cos(ang), sin(ang));
			rays = min(rays, seg(p, dd * 0.62, dd * 0.85) - w * 0.45);
		}
		float crown = seg(p, vec2(0.0, 0.6), vec2(0.0, 0.92)) - w * 0.55;
		d = min(d, min(ring, min(rays, crown)));
	} else if (style > 5.5 && style < 6.5) {
		// Kitsune: chevron ears over the dot and a dashed lower arc (the tails).
		float e = min(seg(p, vec2(-0.5, 0.2), vec2(-0.32, 0.62)), seg(p, vec2(-0.32, 0.62), vec2(-0.12, 0.3)));
		e = min(e, min(seg(p, vec2(0.5, 0.2), vec2(0.32, 0.62)), seg(p, vec2(0.32, 0.62), vec2(0.12, 0.3))));
		float r = abs(length(p) - 0.6) - w * 0.45;
		float a = atan(p.y, p.x);
		float dash = abs(fract(a / 0.2618) - 0.5) - 0.2;
		r = max(r, max(dash * 0.3, p.y + 0.15));
		d = min(d, min(e - w * 0.5, r));
	} else if (style > 6.5) {
		// Reaper: a scythe crescent hooked over the dot, open at the top right.
		float r = abs(length(p - vec2(0.05, 0.0)) - 0.58) - w * 0.55;
		float a = atan(p.y, p.x);
		if (a > 0.9 && a < 1.9) { r = 1.0; }
		float tip = seg(p, vec2(0.36, 0.48), vec2(0.66, 0.2)) - w * 0.45;
		d = min(d, min(r, tip));
	} else {
		// Lava: broken ring with four molten gaps.
		float ring = abs(length(p) - 0.55) - w * 0.7;
		float a = atan(p.y, p.x);
		float gap = abs(fract(a / 1.5708 + 0.125) - 0.5);
		ring = max(ring, 0.12 - gap);
		d = min(d, ring);
	}
	return d;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0);
	float d = reticle(p);
	// Crisp lines and only a faint halo, so the target behind stays easy to see.
	float m = 1.0 - smoothstep(0.0, 0.025, d);
	float halo = (1.0 - smoothstep(0.0, 0.1, d)) * 0.12;
	float flick = 0.95 + 0.05 * sin(TIME * 7.0);
	// Unshaded: the colour goes straight to the screen (added on top of the lens).
	ALBEDO = col.rgb * (m * 1.25 + halo) * intensity * flick;
}
