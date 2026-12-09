shader_type spatial;
// Evo kit metals and enamels with a built-in studio reflection, so gold and
// chrome look polished on every phone even where the level has no reflection
// probe. The reflection is a stylised sky / horizon / floor gradient with a
// bright highlight band, rotated with the world so it shifts as the gun moves.
render_mode specular_schlick_ggx, cull_back;

uniform vec4 base_color : source_color = vec4(1.0, 0.8, 0.36, 1.0);
uniform float metal = 1.0;          // 1 polished metal, 0 enamel / lacquer
uniform float rough = 0.18;
uniform float shine = 1.0;          // strength of the fake reflection
uniform vec4 tint_sky : source_color = vec4(1.0, 0.97, 0.9, 1.0);
uniform vec4 tint_floor : source_color = vec4(0.18, 0.14, 0.1, 1.0);
uniform vec4 glow : source_color = vec4(0.0, 0.0, 0.0, 1.0);   // emissive veins colour
uniform float veins = 0.0;          // animated energy lines on the surface
uniform float flare = 0.0;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

vec3 studio(vec3 r) {
	// r: world-space reflection direction.
	float y = r.y;
	vec3 sky = mix(tint_sky.rgb * 0.75, tint_sky.rgb * 1.25, smoothstep(0.0, 0.8, y));
	vec3 floor_c = tint_floor.rgb;
	vec3 c = mix(floor_c, sky, smoothstep(-0.12, 0.08, y));
	// Hard horizon line + two soft-box highlights: the classic "chrome" look.
	c += vec3(1.6) * exp(-pow((y - 0.06) * 18.0, 2.0));
	c += vec3(1.2) * exp(-pow((y - 0.55) * 7.0, 2.0)) * smoothstep(0.2, 0.9, abs(r.x));
	return c;
}

void fragment() {
	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 r = reflect(-v_world, n_world);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 env = studio(r);

	vec3 base = base_color.rgb;
	// Metal reflects its own colour; enamel reflects white, mostly at grazing angles.
	vec3 refl = mix(env * mix(0.06, 0.04 + 0.5 * fres, 1.0), env * base, metal);
	ALBEDO = base * mix(1.0, 0.35, metal);
	METALLIC = metal * 0.6;
	ROUGHNESS = rough;

	vec3 e = refl * shine * mix(0.35, 0.55, metal);
	if (veins > 0.0) {
		float t = TIME;
		// Flowing energy veins (wavy lines along the gun), pulsing toward the muzzle.
		float w = sin(lp.y * 260.0 + sin(lp.z * 90.0 + lp.x * 40.0) * 2.2);
		float line = 1.0 - smoothstep(0.0, 0.16, abs(w));
		line *= smoothstep(0.2, 0.8, sin(lp.z * 35.0 + lp.y * 50.0) * 0.5 + 0.5);
		float pulse = 0.5 + 0.5 * sin(t * 3.0 + lp.z * 40.0);
		e += glow.rgb * line * veins * (0.6 + pulse);
	}
	e += glow.rgb * flare * (0.5 + fres * 2.0);
	EMISSION = e;
}
