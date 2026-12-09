// RIFTLINE procedural PBR surface shader.
// One shader drives every hard surface in the port: concrete, asphalt, painted steel,
// corrugated containers and wood. Detail comes from three tiling noise textures sampled
// in world space (triplanar), so no texture files are needed.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 0 = Low, 1 = Medium, 2 = High (set by PortWorld.apply_quality)
global uniform float rl_detail;

// ---- Baked lighting (game/render/render_bake.gd) ------------------------------
// The map's sun shadows and ambient occlusion are rendered once into textures
// when a map loads; afterwards they cost a few texture reads per pixel. Low
// quality (no real-time shadows) gets full sun shadows this way, and Medium /
// High get baked shadows beyond the real-time shadow distance.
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
varying vec3 l_nrm;
varying vec3 v_scale;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	l_nrm = NORMAL;
	v_scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	l_pos = unit_box ? VERTEX * v_scale : VERTEX;
	if (merged) {
		v_scale = CUSTOM0.xyz;
		l_pos = CUSTOM1.xyz;
	}
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(6.0));
	return w / (w.x + w.y + w.z);
}

float tri_tex(sampler2D t, vec3 p, vec3 w, float s) {
	if (rl_detail < 0.5) {
		// Low: one sample from the dominant axis instead of three.
		vec2 uv = w.x > w.y ? (w.x > w.z ? p.zy : p.xy) : (w.y > w.z ? p.xz : p.xy);
		return texture(t, uv * s).r;
	}
	return texture(t, p.zy * s).r * w.x
		+ texture(t, p.xz * s).r * w.y
		+ texture(t, p.xy * s).r * w.z;
}

vec3 tri_normal(vec3 p, vec3 n, vec3 w, float s, float strength) {
	vec2 tx = (texture(noise_normal, p.zy * s).xy * 2.0 - 1.0) * strength;
	vec2 ty = (texture(noise_normal, p.xz * s).xy * 2.0 - 1.0) * strength;
	vec2 tz = (texture(noise_normal, p.xy * s).xy * 2.0 - 1.0) * strength;
	vec3 nx = vec3(0.0, tx.y, tx.x);
	vec3 ny = vec3(ty.x, 0.0, ty.y);
	vec3 nz = vec3(tz.x, tz.y, 0.0);
	return normalize(n + nx * w.x + ny * w.y + nz * w.z);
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

void fragment() {
	int bmode = local_space ? 0 : bake_mode(PROJECTION_MATRIX);
	if (local_space && abs(PROJECTION_MATRIX[3][3] - 1.0) < 0.001 && bake_mode(PROJECTION_MATRIX) > 0) {
		discard;   // viewmodels and characters never go into the bake
	}
	vec3 n = normalize(w_nrm);
	vec3 tw = local_space ? tri_weights(normalize(l_nrm)) : tri_weights(n);
	vec3 p = local_space ? l_pos * local_scale : w_pos;
	float s = tex_scale;

	float fine = tri_tex(noise_fine, p, tw, s * 3.0);
	float mid = tri_tex(noise_fine, p, tw, s * 0.8);
	float macro = tri_tex(noise_macro, p, tw, s * 0.25);
	bool vertical = abs(n.y) < 0.5;
	bool top = n.y > 0.5;

	vec3 col = mix(base_color, base_color_b, smoothstep(0.35, 0.65, macro)) * COLOR.rgb;
	col *= mix(0.86, 1.08, fine);
	if (camo_amount > 0.0) {
		vec3 cp = p * camo_scale;
		if (camo_digital > 0.5) {
			cp = floor(cp * 6.0) / 6.0;
		}
		float ca = tri_tex(noise_macro, cp, tw, 0.9);
		float cb = tri_tex(noise_fine, cp + vec3(3.7, 1.1, 5.3), tw, 0.35);
		vec3 cc = mix(col, camo_a, smoothstep(0.47, 0.5, ca));
		cc = mix(cc, camo_b, smoothstep(0.55, 0.58, cb));
		col = mix(col, cc, camo_amount);
	}
	float rough = roughness_base + (mid - 0.5) * 0.18;
	float metal = metallic_base;
	vec3 nb = n;
	float bump = bump_strength;

	// Distance to the nearest box edge, for chipped/worn edges.
	vec3 ln = normalize(l_nrm);
	vec3 bsize = (unit_box || merged) ? v_scale : fallback_box_size;
	if (merged) {
		// Recover the face axis from how close we are to each box face.
		vec3 dd = v_scale * 0.5 - abs(l_pos);
		ln = dd.x < dd.y ? (dd.x < dd.z ? vec3(1, 0, 0) : vec3(0, 0, 1)) : (dd.y < dd.z ? vec3(0, 1, 0) : vec3(0, 0, 1));
	}
	float edge = 0.0;
	if (bsize.x > 0.0) {
		vec3 d = bsize * 0.5 - abs(l_pos);
		vec3 aln = abs(ln);
		float e = 100.0;
		if (aln.x < 0.5) { e = min(e, d.x); }
		if (aln.y < 0.5) { e = min(e, d.y); }
		if (aln.z < 0.5) { e = min(e, d.z); }
		edge = 1.0 - smoothstep(0.0, edge_width, e);
	}

	if (surface_type == 0) {
		// Concrete: hairline cracks, water stains, slab joints.
		float crack = 1.0 - smoothstep(0.0, 0.010, abs(macro - 0.5));
		crack *= step(0.52, mid);
		col *= 1.0 - crack * 0.5;
		col = mix(col, col * 0.72, smoothstep(0.58, 0.82, mid) * 0.6);
		if (slab_size > 0.0 && top) {
			vec2 f = fract(p.xz / slab_size);
			vec2 dj = min(f, 1.0 - f) * slab_size;
			float joint = 1.0 - smoothstep(0.012, 0.03, min(dj.x, dj.y));
			col *= 1.0 - joint * 0.55;
		}
	} else if (surface_type == 1) {
		// Asphalt: aggregate speckles, oil/tyre stains, worn lane paint.
		float speck = smoothstep(0.70, 0.80, fine);
		col = mix(col, col * 1.5, speck * 0.35);
		float oil = rl_detail < 0.5 ? 0.0 : smoothstep(0.62, 0.78, tri_tex(noise_macro, p + vec3(37.0, 0.0, 11.0), tw, s * 0.7));
		col *= 1.0 - oil * 0.4;
		rough -= oil * 0.25;
		if (paint_lines > 0.0 && top) {
			float lx = abs(fract(p.x / 13.0 + 0.5) - 0.5) * 13.0;
			float lz = abs(fract(p.z / 26.0 + 0.5) - 0.5) * 26.0;
			float dashed = (1.0 - smoothstep(0.07, 0.09, lx)) * step(0.45, fract(p.z / 3.0));
			float solid = 1.0 - smoothstep(0.08, 0.10, lz);
			float worn = smoothstep(0.32, 0.55, fine * 0.5 + mid * 0.5);
			float paint = max(dashed, solid) * worn * paint_lines;
			col = mix(col, paint_color * mix(0.8, 1.05, fine), paint);
			rough = mix(rough, 0.6, paint);
		}
	} else if (surface_type == 3) {
		// Corrugated steel: vertical trapezoid ridges on the side walls.
		if (abs(ln.y) < 0.5) {
			bool x_face = abs(ln.x) > 0.5;
			float coord = x_face ? l_pos.z : l_pos.x;
			float ph = coord * corrugation_freq * TAU;
			// fade ridges out where they get smaller than a pixel (prevents moire)
			float ridge_fade = 1.0 - smoothstep(0.8, 2.0, fwidth(ph));
			float slope = clamp(cos(ph) * 2.2, -1.0, 1.0) * corrugation_depth * ridge_fade;
			vec3 t_local = x_face ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
			vec3 t_world = merged ? t_local : normalize((MODEL_MATRIX * vec4(t_local, 0.0)).xyz);
			nb = normalize(nb - t_world * slope);
			col *= 1.0 - (0.06 - 0.06 * sin(ph)) * ridge_fade;
		}
	} else if (surface_type == 4) {
		// Wood: stretched grain.
		float grain = tri_tex(noise_fine, p * vec3(0.12, 1.0, 1.0), tw, s * 6.0);
		col *= mix(0.72, 1.12, grain);
	} else if (surface_type == 5) {
		// Terrain: grass with dry patches, dirt and small clumps.
		if (top) {
			float dry = smoothstep(0.45, 0.7, macro);
			vec3 grass = mix(base_color, base_color_b, dry);
			float dirt = smoothstep(0.62, 0.74, tri_tex(noise_macro, p + vec3(19.0, 0.0, 7.0), tw, s * 0.6));
			grass = mix(grass, dirt_color * 1.9, dirt * 0.85);
			float clump = smoothstep(0.55, 0.8, fine);
			col = grass * mix(0.78, 1.12, fine) * mix(1.0, 0.82, clump * (1.0 - dirt));
			rough = 0.95;
			bump = bump_strength * 1.4;
		}
	} else if (surface_type == 6) {
		// Brick: running bond with mortar joints on walls.
		if (vertical) {
			vec2 uv = abs(n.x) > abs(n.z) ? p.zy : p.xy;
			float row = floor(uv.y / 0.075);
			float off = mod(row, 2.0) * 0.5;
			vec2 f = vec2(fract(uv.x / 0.22 + off), fract(uv.y / 0.075));
			float mortar = 1.0 - smoothstep(0.04, 0.09, min(min(f.x, 1.0 - f.x) * 2.9, min(f.y, 1.0 - f.y)));
			float brick_tone = fract(sin(dot(vec2(floor(uv.x / 0.22 + off), row), vec2(12.9898, 78.233))) * 43758.5453);
			vec3 bc = mix(base_color, base_color_b, brick_tone) * mix(0.85, 1.1, fine);
			col = mix(bc, wear_color, mortar);
			nb = normalize(nb + n * 0.0 - vec3(0.0, mortar * 0.15, 0.0));
			rough = mix(0.9, 0.97, mortar);
		}
	} else if (surface_type == 7) {
		// Plaster / stucco: soft blotches and peeling to brick near the ground.
		col *= mix(0.9, 1.05, mid);
		float peel = smoothstep(0.66, 0.72, macro) * step(0.5, fine);
		col = mix(col, wear_color * mix(0.8, 1.1, fine), peel * 0.8);
		bump = bump_strength * 0.6;
	} else if (surface_type == 8) {
		// Roof tiles / sheet roofing: rows across the slope.
		float rows = fract(p.z / 0.32 + p.x * 0.0);
		float ridge = smoothstep(0.0, 0.2, rows) * (1.0 - smoothstep(0.75, 1.0, rows));
		col *= mix(0.7, 1.05, ridge) * mix(0.88, 1.06, fine);
		rough = 0.85;
	}

	// Rust: blotches, vertical run-off streaks, more at edges and near the ground.
	if (rust_amount > 0.0) {
		float streak = rl_detail < 0.5 ? mid : tri_tex(noise_fine, p * vec3(1.0, 0.07, 1.0), tw, s * 2.5);
		float rmask = macro * 0.55 + streak * 0.45 + edge * 0.3;
		if (vertical) {
			rmask += (1.0 - smoothstep(0.0, 1.4, p.y - ground_level)) * 0.18;
		}
		float lo = 1.0 - rust_amount;
		float r = smoothstep(lo, lo + 0.12, rmask);
		col = mix(col, rust_color * mix(0.65, 1.25, fine), r);
		rough = mix(rough, 0.92, r);
		metal = mix(metal, 0.15, r);
	}

	// Worn edges: chipped paint shows the material underneath.
	if (edge_wear > 0.0 && edge > 0.0) {
		float w = edge * step(0.5 - edge_wear * 0.35, fine * 0.6 + mid * 0.4);
		col = mix(col, wear_color * mix(0.8, 1.15, fine), w);
		metal = mix(metal, wear_metallic, w);
		rough = mix(rough, 0.5, w * wear_metallic);
	}

	// Grime and contact darkening near the ground, dust on top faces.
	if (vertical && dirt_amount > 0.0) {
		float h = p.y - ground_level;
		float g = 1.0 - smoothstep(0.0, 0.9 + mid * 0.7, h);
		col = mix(col, dirt_color, g * dirt_amount);
		col *= mix(0.6, 1.0, smoothstep(0.0, 0.35, h));
		// rain streaks running down from the top
		float rain = rl_detail < 0.5 ? 0.0 : tri_tex(noise_fine, p * vec3(1.0, 0.04, 1.0) + vec3(5.0, 0.0, 9.0), tw, s * 4.0);
		col *= 1.0 - smoothstep(0.6, 0.85, rain) * dirt_amount * 0.35;
	} else if (top && surface_type != 1) {
		col = mix(col, dirt_color * 1.7, smoothstep(0.5, 0.85, macro) * dirt_amount * 0.55);
	}

	// Puddles on flat ground.
	if (puddle_amount > 0.0 && n.y > 0.9) {
		float pm = texture(noise_macro, p.xz * 0.014).r;
		float lo = 1.0 - puddle_amount;
		float wet = smoothstep(lo - 0.12, lo + 0.01, pm);
		float puddle = smoothstep(lo + 0.01, lo + 0.09, pm);
		col *= mix(1.0, 0.6, wet);
		rough = mix(rough, 0.45, wet);
		rough = mix(rough, 0.05, puddle);
		metal = mix(metal, 0.0, puddle);
		bump *= 1.0 - puddle;
	}

	if (rl_detail > 0.5 && bump > 0.0 && !local_space) {
		float nscale = rl_detail > 1.5 ? 1.0 : 0.8;
		nb = tri_normal(p, nb, tw, s * 1.5, bump * nscale);
	}

	float spec = 0.5;
	if (rl_bake_on > 0.5 && !local_space && bmode == 0 && rl_bake_cheap > 0.5) {
		// Low: one filtered read of the pre-shaded top-down mask. Ground and
		// roofs get sun shadow + AO; walls get a softer share near the ground.
		vec2 muv = vec2((w_pos.x + n.x * 0.35 - rl_bake_h_o.x) / rl_bake_h_dim.x + 0.5, (w_pos.z + n.z * 0.35 - rl_bake_h_o.z) / rl_bake_h_dim.x + 0.5);
		vec4 mk = texture(rl_bake_mask, muv);
		float shade = mk.b > 0.5 ? mk.r : 1.0;
		float k = n.y > 0.5 ? 1.0 : (n.y < -0.5 ? 0.0 : 0.55 * (1.0 - smoothstep(0.5, 3.0, w_pos.y - rl_bake_h_dim.y - 4.0)));
		shade = mix(1.0, shade, k);
		col *= shade;
		spec *= shade;
	} else if (rl_bake_on > 0.5 && !local_space && bmode == 0) {
		vec2 bl = bake_light(w_pos, n);
		float fade = 1.0;
		if (rl_bake_fade > 0.0) {
			fade = smoothstep(rl_bake_fade * 0.7, rl_bake_fade, length(w_pos - CAMERA_POSITION_WORLD));
		}
		float shade = mix(1.0, mix(rl_bake_dark, 1.0, bl.x), fade);
		shade *= mix(1.0, bl.y, rl_bake_ao);
		col *= shade;
		spec *= mix(0.3, 1.0, bl.x * fade + (1.0 - fade));
	}

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(nb, 0.0)).xyz);
	if (bmode == 1) {
		float d = clamp(dot(w_pos - rl_bake_sun_o, rl_bake_sun_f) / BAKE_SUN_RANGE, 0.0, 0.9999);
		float v = d * BAKE_ES;
		float hi = (BAKE_E0 + floor(v)) / 255.0;
		float lo = (BAKE_E0 + floor(fract(v) * BAKE_ES)) / 255.0;
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = bake_out(vec3(hi, lo, 1.0));
	} else if (bmode == 2) {
		float h = clamp((w_pos.y - rl_bake_h_dim.y) / rl_bake_h_dim.z, 0.0, 1.0);
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = bake_out(vec3((BAKE_E0 + floor(h * BAKE_ES + 0.5)) / 255.0, 0.0, 1.0));
	} else if (bmode == 3) {
		// Shade mask: the full baked lighting for the top surface seen from above.
		vec2 bl = bake_light(w_pos, vec3(0.0, 1.0, 0.0));
		float shade = mix(rl_bake_dark, 1.0, bl.x) * mix(1.0, bl.y, rl_bake_ao);
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = bake_out(vec3(shade, 0.0, 1.0));
	}
}
