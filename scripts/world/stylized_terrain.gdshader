shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D u_ground_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_ground_normal : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec2 u_camp_pos = vec2(-8.0, -5.0);
uniform vec2 u_crash_pos = vec2(0.0, -20.0);
uniform vec2 u_nose_pos = vec2(13.2, -27.0);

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

vec3 sample_triplanar(sampler2D tex, vec3 pos, vec3 blend) {
	vec3 x = texture(tex, pos.yz).rgb;
	vec3 y = texture(tex, pos.xz).rgb;
	vec3 z = texture(tex, pos.xy).rgb;
	return x * blend.x + y * blend.y + z * blend.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec3 wn = abs(v_world_normal);
	vec3 blend = pow(wn, vec3(4.0));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);

	// Macro + mid + subtle micro variation
	float macro = fbm2(wp * 0.032);
	float mid = fbm2(wp * 0.18 + vec2(11.4, -5.2));
	float micro = value_noise(wp * 1.45);

	// Dual-scale rotated triplanar detail sampling (eliminates flat play-doh look AND UV tiling!)
	float s = sin(0.646); // ~37 deg rotation
	float c = cos(0.646);
	vec3 pos_a = v_world_pos * 0.24;
	vec3 pos_b = vec3(
		v_world_pos.x * c - v_world_pos.z * s,
		v_world_pos.y,
		v_world_pos.x * s + v_world_pos.z * c
	) * 0.068;

	vec3 det_a = sample_triplanar(u_ground_albedo, pos_a, blend);
	vec3 det_b = sample_triplanar(u_ground_albedo, pos_b, blend);
	vec3 detail_col = mix(det_a, det_b, 0.42);
	// Soften photographic contrast into painterly stylized brushwork
	vec3 detail_tint = mix(vec3(0.56), detail_col, 0.48) * 1.65;

	vec3 norm_a = sample_triplanar(u_ground_normal, pos_a, blend);
	vec3 norm_b = sample_triplanar(u_ground_normal, pos_b, blend);
	vec3 blended_norm = mix(norm_a, norm_b, 0.35);

	// Stylized Atmospheric Survival biome palette
	vec3 grass_dark = vec3(0.14, 0.21, 0.11);
	vec3 grass_moss = vec3(0.22, 0.29, 0.15);
	vec3 pine_floor = vec3(0.20, 0.17, 0.11);
	vec3 camp_dirt = vec3(0.28, 0.22, 0.15);
	vec3 rock_slate = vec3(0.24, 0.26, 0.27);
	vec3 scorch_earth = vec3(0.10, 0.085, 0.075);

	vec3 base_col = mix(grass_dark, grass_moss, smoothstep(0.26, 0.74, macro * 0.7 + mid * 0.3));
	float pine_patch = smoothstep(0.48, 0.80, fbm2(wp * 0.062 + vec2(-18.2, 9.7)));
	base_col = mix(base_col, pine_floor, pine_patch * 0.44);

	float d_camp = length(wp - u_camp_pos);
	float camp_mask = 1.0 - smoothstep(3.2, 10.5, d_camp + (mid - 0.5) * 3.0);
	base_col = mix(base_col, camp_dirt, camp_mask * 0.72);

	float d_crash = length(wp - u_crash_pos);
	float crash_mask = 1.0 - smoothstep(5.5, 16.5, d_crash + (mid - 0.5) * 4.5);
	base_col = mix(base_col, camp_dirt * 0.80, crash_mask * 0.62);

	float d_nose = length(wp - u_nose_pos);
	float nose_scorch = 1.0 - smoothstep(2.4, 9.0, d_nose + (mid - 0.5) * 2.5);
	base_col = mix(base_col, scorch_earth, nose_scorch * 0.84);

	float slope = clamp(1.0 - v_world_normal.y, 0.0, 1.0);
	float rock_mask = smoothstep(0.11, 0.28, slope);
	base_col = mix(base_col, rock_slate, rock_mask * 0.78);

	// Blend painterly triplanar grass/soil grain softly into biome base
	base_col *= detail_tint;
	base_col *= mix(0.92, 1.08, micro);

	ALBEDO = clamp(base_col, vec3(0.02), vec3(0.88));
	NORMAL_MAP = blended_norm;
	NORMAL_MAP_DEPTH = 0.55;
	ROUGHNESS = mix(0.84, 0.97, micro);
	METALLIC = 0.0;
	SPECULAR = 0.14;
}
