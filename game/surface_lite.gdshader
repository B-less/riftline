// RIFTLINE "lite" surface shader for the Low preset (weak mobile GPUs such as
// the PowerVR GE8300). Same look and the same parameters as surface.gdshader,
// built the way low-end mobile shooters do it: no physically based lighting,
// two noise reads, the pre-baked shade mask for shadows and ambient occlusion,
// and simple sun + ambient light worked out per vertex.
// PortWorld swaps every surface material to this shader on Low (and back).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back;

global uniform float rl_detail;
global uniform float rl_bake_on;
global uniform sampler2D rl_bake_mask;
global uniform vec3 rl_bake_h_o;
global uniform vec4 rl_bake_h_dim;
global uniform float rl_bake_dark;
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
