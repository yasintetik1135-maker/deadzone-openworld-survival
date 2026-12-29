shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D u_bark_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 u_base_color : source_color = vec4(0.32, 0.20, 0.13, 1.0);
uniform float u_contrast = 0.65;
uniform vec2 u_uv_scale = vec2(0.75, 0.42);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Ultra-fast 1-fetch dominant horizontal axis bark mapping (no UVs needed on Quaternius trees)
	vec2 uv = (abs(v_world_normal.x) > abs(v_world_normal.z)) ? v_world_pos.zy : v_world_pos.xy;
	uv *= u_uv_scale;
	vec3 tex = texture(u_bark_albedo, uv).rgb;
	float luma = dot(tex, vec3(0.299, 0.587, 0.114));
	vec3 col = u_base_color.rgb * mix(1.0 - u_contrast * 0.55, 1.0 + u_contrast * 0.85, clamp(luma * 1.45, 0.0, 1.0));

	ALBEDO = clamp(col, vec3(0.03), vec3(0.92));
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
	SPECULAR = 0.10;
}
