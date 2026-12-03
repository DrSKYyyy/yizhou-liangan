// 《一舟两岸》HD-2D 像素风阵营旗帜迎风飘动着色器（兼容船头小旗与岸上明军旌旗）
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded;

uniform sampler2D flag_tex : source_color, filter_nearest, hint_default_white;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float emission_boost : hint_range(0.0, 1.5) = 0.25;
uniform float wind_speed : hint_range(0.5, 12.0) = 3.8;
uniform float wind_amp : hint_range(0.0, 0.18) = 0.045;
uniform float phase_offset = 0.0;

varying float v_wave_shade;

void vertex() {
	// 靠近旗杆一端权重严格为 0，沿旗面远端平滑增大（同时兼容 BoatFlagPole 与 MingBannerFlag）
	float dist_w = smoothstep(0.04, 0.96, clamp(UV.x, 0.0, 1.0));
	float sway_w = pow(dist_w, 1.18);

	// 自动推导垂直于旗面的水平摆动轴：小旗沿 +Z 伸展时沿 X 摆动，旌旗沿 +X 伸展时沿 Z 摆动
	vec2 horiz = VERTEX.xz;
	float h_len = length(horiz);
	vec2 radial = (h_len > 0.002) ? (horiz / h_len) : vec2(1.0, 0.0);
	if (radial.x < -0.5 || (abs(radial.x) <= 0.5 && radial.y < 0.0)) {
		radial = -radial;
	}
	vec2 sway_axis = vec2(-radial.y, radial.x);

	float t = TIME * wind_speed + phase_offset;
	float wave_main = sin(t - UV.x * 5.2 + UV.y * 1.15);
	float wave_gust = sin(t * 1.73 - UV.x * 8.6 + 0.9) * 0.28;
	float disp = (wave_main + wave_gust) * wind_amp * sway_w;

	VERTEX.xz += sway_axis * disp;
	VERTEX.y += cos(t * 1.18 - UV.x * 4.5) * wind_amp * 0.22 * sway_w;

	v_wave_shade = wave_main * sway_w;
}

void fragment() {
	vec4 tex = texture(flag_tex, UV);
	if (tex.a < 0.1) {
		discard;
	}

	// 完整保留像素旗帜图案 + 鲜明阵营染色 + 柔和褶皱明暗 + 俯视高辨识度提亮
	vec3 base_tint = mix(tint_color.rgb, vec3(1.0), 0.24);
	float fold_shade = 1.0 + v_wave_shade * 0.09;
	vec3 col = tex.rgb * base_tint * fold_shade + tint_color.rgb * emission_boost;

	ALBEDO = col;
	ALPHA = tex.a * tint_color.a;
}
