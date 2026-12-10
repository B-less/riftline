// RIFTLINE "lite" surface shader for the Low preset (weak mobile GPUs such as
// the PowerVR GE8300). Same look and the same parameters as surface.gdshader,
// built the way low-end mobile shooters do it: no physically based lighting,
// two noise reads, the pre-baked shade mask for shadows and ambient occlusion,
// and simple sun + ambient light worked out per vertex.
// PortWorld swaps every surface material to this shader on Low (and back).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back;

global uniform float rl_detail;
// ---- Baked lighting: same globals and bake encoding as surface.gdshader, so the
// map bake works while Low uses this shader (swapping a material back to
// another shader at runtime does not take effect in the Compatibility renderer).
global uniform float rl_bake_on;
global uniform float rl_bake_dark;     // how dark baked sun shadow is (0..1 multiplier)
global uniform float rl_bake_ao;       // ambient occlusion strength
global uniform float rl_bake_fade;     // real-time shadow distance (0 = none: baked everywhere)
global uniform sampler2D rl_bake_sun;
global uniform vec3 rl_bake_sun_o;
global uniform vec3 rl_bake_sun_r;
global uniform vec3 rl_bake_sun_u;
global uniform vec3 rl_bake_sun_f;
global uniform vec4 rl_bake_sun_dim;   // width m, height m, width px, height px
global uniform sampler2D rl_bake_height;
global uniform vec3 rl_bake_h_o;
global uniform vec4 rl_bake_h_dim;     // size m, min y, y range, px
global uniform sampler2D rl_bake_lut;  // undoes any colour curve the GPU put on the bake
global uniform float rl_bake_srgb;     // 1 when the bake target stores sRGB (Vulkan renderer)
global uniform float rl_bake_lut_on;   // 0 when the GPU stores values exactly (skip the LUT reads)
global uniform float rl_bake_cheap;    // 1 on Low: read the pre-shaded top-down mask (one texture read)
global uniform sampler2D rl_bake_mask; // top-down shade (sun shadow x AO), baked from the full path
const float BAKE_SUN_RANGE = 700.95;   // sun bake camera far - near
const float BAKE_H_RANGE = 502.95;     // height bake camera far - near
const float BAKE_M_RANGE = 402.95;     // shade-mask bake camera far - near
// Values are stored as bytes 32..255 (the low end can be squeezed by GPUs).
const float BAKE_E0 = 32.0;
const float BAKE_ES = 223.0;

global uniform vec3 rl_lite_sun_dir;   // direction the sunlight travels
global uniform vec4 rl_lite_sun_col;   // colour x energy
global uniform vec4 rl_lite_amb;       // ambient colour x energy

// 0 concrete, 1 asphalt, 2 painted steel, 3 corrugated container metal, 4 wood
uniform int surface_type = 0;

uniform vec3 base_color : source_color = vec3(0.58, 0.57, 0.54);
uniform vec3 base_color_b : source_color = vec3(0.50, 0.49, 0.46);
uniform vec3 wear_color : source_color = vec3(0.40, 0.40, 0.39);
uniform vec3 dirt_color : source_color = vec3(0.17, 0.14, 0.11);
uniform vec3 rust_color : source_color = vec3(0.33, 0.14, 0.06);
uniform vec3 paint_color : source_color = vec3(0.80, 0.62, 0.14);

uniform float tex_scale = 0.35;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.85;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float wear_metallic : hint_range(0.0, 1.0) = 0.0;
uniform float bump_strength = 0.6;
uniform float dirt_amount : hint_range(0.0, 1.0) = 0.35;
uniform float rust_amount : hint_range(0.0, 1.0) = 0.0;
uniform float edge_wear : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width = 0.08;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.0;
uniform float paint_lines : hint_range(0.0, 1.0) = 0.0;
uniform float slab_size = 0.0;
uniform float corrugation_freq = 3.2;
uniform float corrugation_depth = 0.55;
uniform float ground_level = 0.0;
uniform vec3 fallback_box_size = vec3(0.0);
// Viewmodel parts sample noise in object space so details stay glued to the gun.
uniform bool local_space = false;
// Weapon camo (skins): two-colour pattern blended over the base colour.
uniform float camo_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 camo_a : source_color = vec3(0.2, 0.25, 0.15);
uniform vec3 camo_b : source_color = vec3(0.4, 0.35, 0.2);
uniform float camo_scale = 1.0;
uniform float camo_digital = 0.0;
uniform float local_scale = 6.0;

// Boxes are a shared 1 m cube scaled per object; the size comes from the model matrix.
uniform bool unit_box = false;
// Static map boxes merged into one mesh per material: box size in CUSTOM0,
// box-local position (metres) in CUSTOM1.
uniform bool merged = false;

uniform sampler2D noise_fine : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_macro : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_normal : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 w_pos;
varying vec3 w_nrm;
varying vec3 l_pos;
varying float v_sun;

vec3 bake_out(vec3 v) {
	// Pre-undo the sRGB encode so the stored bytes equal v.
	if (rl_bake_srgb > 0.5) {
		return mix(v / 12.92, pow((v + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), v));
	}
	return v;
}

float bake_byte(float raw) {
	if (rl_bake_lut_on < 0.5) {
		return floor(raw * 255.0 + 0.5);
	}
	return texelFetch(rl_bake_lut, ivec2(clamp(int(raw * 255.0 + 0.5), 0, 255), 0), 0).r * 255.0;
}

// 1 = sun depth bake camera, 2 = height bake camera, 0 = normal rendering.
// The bake cameras are orthographic with unique far planes.
int bake_mode(mat4 pm) {
	if (abs(pm[3][3] - 1.0) > 0.001) {
		return 0;
	}
	float a = abs(pm[2][2]);
	if (a < 1e-7) {
		return 0;
	}
	float r1 = 2.0 / a;
	float r2 = 1.0 / a;
	if (abs(r1 - BAKE_SUN_RANGE) < 0.5 || abs(r2 - BAKE_SUN_RANGE) < 0.5) {
		return 1;
	}
	if (abs(r1 - BAKE_H_RANGE) < 0.5 || abs(r2 - BAKE_H_RANGE) < 0.5) {
		return 2;
	}
	if (abs(r1 - BAKE_M_RANGE) < 0.5 || abs(r2 - BAKE_M_RANGE) < 0.5) {
		return 3;
	}
	return 0;
}

float bake_occ(ivec2 c, float self_d) {
	ivec2 res = ivec2(rl_bake_sun_dim.zw);
	if (c.x < 0 || c.y < 0 || c.x >= res.x || c.y >= res.y) {
		return 1.0;
	}
	vec4 t = texelFetch(rl_bake_sun, c, 0);
	if (t.b < 0.5) {
		return 1.0;
	}
	float d = ((bake_byte(t.r) - BAKE_E0) + (bake_byte(t.g) - BAKE_E0) / BAKE_ES) / BAKE_ES;
	return step(self_d, d);
}

float bake_height(vec2 xz) {
	vec2 uv = vec2((xz.x - rl_bake_h_o.x) / rl_bake_h_dim.x + 0.5, (xz.y - rl_bake_h_o.z) / rl_bake_h_dim.x + 0.5);
	vec4 t = texture(rl_bake_height, uv);
	if (t.b < 0.5 || uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return -1000.0;
	}
	return rl_bake_h_dim.y + (bake_byte(t.r) - BAKE_E0) / BAKE_ES * rl_bake_h_dim.z;
}

// Baked sun visibility (1 lit, 0 shadow) and ambient occlusion for a world point.
vec2 bake_light(vec3 wp, vec3 n) {
	float lit = 1.0;
	float ndl = dot(n, -rl_bake_sun_f);
	if (ndl > 0.0) {
		vec3 rel = wp + n * 0.1 - rl_bake_sun_o;
		vec2 px = vec2(dot(rel, rl_bake_sun_r) / rl_bake_sun_dim.x + 0.5, 0.5 - dot(rel, rl_bake_sun_u) / rl_bake_sun_dim.y) * rl_bake_sun_dim.zw - 0.5;
		float self_d = dot(rel, rl_bake_sun_f) / BAKE_SUN_RANGE - 0.18 / BAKE_SUN_RANGE;
		if (rl_bake_cheap > 0.5) {
			lit = bake_occ(ivec2(floor(px + 0.5)), self_d);
		} else {
			ivec2 i0 = ivec2(floor(px));
			vec2 f = fract(px);
			float s00 = bake_occ(i0, self_d);
			float s10 = bake_occ(i0 + ivec2(1, 0), self_d);
			float s01 = bake_occ(i0 + ivec2(0, 1), self_d);
			float s11 = bake_occ(i0 + ivec2(1, 1), self_d);
			lit = mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
		}
		lit = mix(1.0, lit, smoothstep(0.0, 0.12, ndl));
	}
	// Ambient occlusion from the height map: things taller than this point
	// close by (walls, containers, kerbs) darken it.
	vec2 c = wp.xz + n.xz * 0.3;
	float occ = 0.0;
	int taps = rl_bake_cheap > 0.5 ? 2 : 8;   // Low: two samples
	for (int i = 0; i < taps; i++) {
		float ang = float(i) * 6.283185 / float(taps) + 0.4;
		vec2 d = vec2(cos(ang), sin(ang));
		float r = (i % 2 == 0) ? 0.8 : 2.0;
		float h = bake_height(c + d * r);
		float facing = clamp(dot(d, n.xz) + 1.0, 0.0, 1.0);
		occ += clamp((h - wp.y) / (r * 1.6), 0.0, 1.0) * facing;
	}
	occ /= float(taps);
	float ao = 1.0 - occ * (n.y > 0.5 ? 0.75 : 0.45);
	return vec2(lit, ao);
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	l_pos = VERTEX;
	if (unit_box) {
		l_pos = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	}
	if (merged) {
		l_pos = CUSTOM1.xyz;
	}
	vec3 ln = local_space ? normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz) : w_nrm;
	v_sun = max(dot(ln, -rl_lite_sun_dir), 0.0);
}

void fragment() {
	int bmode = local_space ? 0 : bake_mode(PROJECTION_MATRIX);
	if (bmode == 1) {
		float d = clamp(dot(w_pos - rl_bake_sun_o, rl_bake_sun_f) / BAKE_SUN_RANGE, 0.0, 0.9999);
		float v = d * BAKE_ES;
		ALBEDO = bake_out(vec3((BAKE_E0 + floor(v)) / 255.0, (BAKE_E0 + floor(fract(v) * BAKE_ES)) / 255.0, 1.0));
	} else if (bmode == 2) {
		float h = clamp((w_pos.y - rl_bake_h_dim.y) / rl_bake_h_dim.z, 0.0, 1.0);
		ALBEDO = bake_out(vec3((BAKE_E0 + floor(h * BAKE_ES + 0.5)) / 255.0, 0.0, 1.0));
	} else if (bmode == 3) {
		vec2 bl = bake_light(w_pos, vec3(0.0, 1.0, 0.0));
		float shade_m = mix(rl_bake_dark, 1.0, bl.x) * mix(1.0, bl.y, rl_bake_ao);
		ALBEDO = bake_out(vec3(shade_m, 0.0, 1.0));
	} else {
		vec3 n = w_nrm;
		vec3 an = abs(n);
		vec3 p = local_space ? l_pos * local_scale : w_pos;
		// One planar projection (the face's main axis) instead of three.
		vec2 uv = an.y > 0.57 ? p.xz : (an.x > an.z ? p.zy : p.xy);
		float macro = texture(noise_macro, uv * tex_scale * 0.25).r;
		float fine = texture(noise_fine, uv * tex_scale * 3.0).r;
		bool vertical = an.y < 0.5;
		bool top = n.y > 0.5;
		vec3 col = mix(base_color, base_color_b, smoothstep(0.35, 0.65, macro)) * COLOR.rgb;
		col *= mix(0.86, 1.08, fine);
		if (camo_amount > 0.0) {
			vec3 cc = mix(col, camo_a, smoothstep(0.47, 0.5, macro));
			cc = mix(cc, camo_b, smoothstep(0.55, 0.58, fine));
			col = mix(col, cc, camo_amount);
		}
		if (surface_type == 0 && slab_size > 0.0 && top) {
			vec2 f = fract(p.xz / slab_size);
			vec2 dj = min(f, 1.0 - f) * slab_size;
			col *= 1.0 - (1.0 - smoothstep(0.012, 0.03, min(dj.x, dj.y))) * 0.55;
		} else if (surface_type == 1 && paint_lines > 0.0 && top) {
			float lx = abs(fract(p.x / 13.0 + 0.5) - 0.5) * 13.0;
			float lz = abs(fract(p.z / 26.0 + 0.5) - 0.5) * 26.0;
			float dashed = (1.0 - smoothstep(0.07, 0.09, lx)) * step(0.45, fract(p.z / 3.0));
			float solid = 1.0 - smoothstep(0.08, 0.10, lz);
			col = mix(col, paint_color, max(dashed, solid) * paint_lines * smoothstep(0.3, 0.5, fine));
		} else if (surface_type == 6 && vertical) {
			vec2 bu = an.x > an.z ? p.zy : p.xy;
			float row = floor(bu.y / 0.075);
			float off = mod(row, 2.0) * 0.5;
			vec2 f = vec2(fract(bu.x / 0.22 + off), fract(bu.y / 0.075));
			float mortar = 1.0 - smoothstep(0.04, 0.09, min(min(f.x, 1.0 - f.x) * 2.9, min(f.y, 1.0 - f.y)));
			col = mix(col, wear_color, mortar);
		} else if (surface_type == 7) {
			col = mix(col, wear_color, smoothstep(0.66, 0.72, macro) * step(0.5, fine) * 0.8);
		} else if (surface_type == 8) {
			float rows = fract(p.z / 0.32);
			col *= mix(0.7, 1.05, smoothstep(0.0, 0.2, rows) * (1.0 - smoothstep(0.75, 1.0, rows)));
		} else if (surface_type == 3 && vertical) {
			float coord = an.x > an.z ? l_pos.z : l_pos.x;
			col *= 0.94 + 0.06 * sin(coord * corrugation_freq * 6.2831);
		}
		if (rust_amount > 0.0) {
			float r = smoothstep(1.0 - rust_amount, 1.12 - rust_amount, macro * 0.6 + fine * 0.4);
			col = mix(col, rust_color, r);
		}
		if (vertical && dirt_amount > 0.0 && !local_space) {
			float h = p.y - ground_level;
			col = mix(col, dirt_color, (1.0 - smoothstep(0.0, 1.2, h)) * dirt_amount);
		}
		// Baked shade (sun shadow x ambient occlusion), one read.
		float shade = 1.0;
		if (rl_bake_on > 0.5 && !local_space) {
			vec2 muv = vec2((w_pos.x + n.x * 0.35 - rl_bake_h_o.x) / rl_bake_h_dim.x + 0.5, (w_pos.z + n.z * 0.35 - rl_bake_h_o.z) / rl_bake_h_dim.x + 0.5);
			vec4 mk = texture(rl_bake_mask, muv);
			float m = mk.b > 0.5 ? mk.r : 1.0;
			float k = top ? 1.0 : (n.y < -0.5 ? 0.0 : 0.55 * (1.0 - smoothstep(0.5, 3.0, w_pos.y - rl_bake_h_dim.y - 4.0)));
			shade = mix(1.0, m, k);
		}
		// The mask holds shadow darkness x AO: undo the darkness to get how much
		// sun reaches this point; ambient keeps the soft contact darkening.
		float sun_vis = clamp((shade - rl_bake_dark) / max(0.01, 1.0 - rl_bake_dark), 0.0, 1.0);
		vec3 light = rl_lite_amb.rgb * (0.6 + 0.4 * shade) + rl_lite_sun_col.rgb * v_sun * sun_vis;
		ALBEDO = col * light;
	}
}
