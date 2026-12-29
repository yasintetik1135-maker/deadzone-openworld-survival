shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec2 u_camp_pos = vec2(-8.0, -5.0);
uniform vec2 u_crash_pos = vec2(0.0, -20.0);
uniform vec2 u_nose_pos = vec2(12.5, -26.5);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = 0.0;
	v += 0.65 * value_noise(p);
	v += 0.35 * value_noise(p * 2.13 + vec2(7.1, 3.4));
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp = v_world_pos.xz;

	// Macro + mid + subtle micro variation to eliminate UV tiling completely
	float macro = fbm2(wp * 0.032);
	float mid = fbm2(wp * 0.19 + vec2(11.4, -5.2));
	float micro = value_noise(wp * 1.35);

	// Cohesive Stylized Atmospheric Survival forest palette
	vec3 grass_dark = vec3(0.13, 0.20, 0.11);
	vec3 grass_moss = vec3(0.20, 0.27, 0.14);
	vec3 pine_floor = vec3(0.18, 0.16, 0.11);
	vec3 camp_dirt = vec3(0.25, 0.20, 0.14);
	vec3 rock_slate = vec3(0.22, 0.24, 0.25);
	vec3 scorch_earth = vec3(0.10, 0.085, 0.075);

	vec3 base_col = mix(grass_dark, grass_moss, smoothstep(0.28, 0.72, macro * 0.7 + mid * 0.3));
	// Soft pine needle floor variation
	float pine_patch = smoothstep(0.50, 0.80, fbm2(wp * 0.065 + vec2(-18.2, 9.7)));
	base_col = mix(base_col, pine_floor, pine_patch * 0.42);

	// Camp clearing dirt blend
	float d_camp = length(wp - u_camp_pos);
	float camp_mask = 1.0 - smoothstep(3.0, 10.5, d_camp + (mid - 0.5) * 3.0);
	base_col = mix(base_col, camp_dirt, camp_mask * 0.72);

	// Crash clearing disturbed soil blend
	float d_crash = length(wp - u_crash_pos);
	float crash_mask = 1.0 - smoothstep(5.5, 16.0, d_crash + (mid - 0.5) * 4.5);
	base_col = mix(base_col, camp_dirt * 0.82, crash_mask * 0.58);

	// Dark scorched earth impact scar right around the airliner nose
	float d_nose = length(wp - u_nose_pos);
	float nose_scorch = 1.0 - smoothstep(2.2, 8.8, d_nose + (mid - 0.5) * 2.5);
	base_col = mix(base_col, scorch_earth, nose_scorch * 0.82);

	// Gentle rocky-slate shading on steeper slopes
	float slope = clamp(1.0 - v_world_normal.y, 0.0, 1.0);
	float rock_mask = smoothstep(0.11, 0.28, slope);
	base_col = mix(base_col, rock_slate, rock_mask * 0.78);

	// Subtle micro grain (keeps surface velvety and matte without noisy photo contrast)
	base_col *= mix(0.92, 1.08, micro);

	ALBEDO = base_col;
	ROUGHNESS = mix(0.88, 0.98, micro);
	METALLIC = 0.0;
	SPECULAR = 0.12;
}
