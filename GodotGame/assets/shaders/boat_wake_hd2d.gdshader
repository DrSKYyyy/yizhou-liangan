// 《一舟两岸》HD-2D 像素风船体破浪 V 字尾迹着色器（Godot 4.7 Forward+）
// UV.y = 0 为行进船头端，UV.y = 1 为船尾尾迹延伸端；UV.x = 0.5 为船体中轴线。
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float wake_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float scroll_phase = 0.0;
uniform vec4 foam_color : source_color = vec4(0.88, 0.96, 0.99, 1.0);
uniform vec4 sub_color : source_color = vec4(0.55, 0.84, 0.92, 1.0);
uniform vec2 pixel_res = vec2(48.0, 72.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise_px(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void fragment() {
	if (wake_intensity <= 0.005) {
		discard;
	}

	// HD-2D 像素网格量化 UV，保持锐利颗粒感
	vec2 res = max(pixel_res, vec2(8.0, 8.0));
	vec2 cell = floor(UV * res);
	vec2 q_uv = (cell + 0.5) / res;

	float y = q_uv.y;
	float x = abs(q_uv.x - 0.5) * 2.0;

	// 顺流向后滚动（泡沫从船头 y=0 产生并向船尾 y=1 漂移）
	float scroll_y = y - scroll_phase * 0.55;
	float n_flow = value_noise_px(vec2(q_uv.x * 11.0, scroll_y * 14.0));
	float n_speck = hash21(vec2(cell.x, floor(cell.y - scroll_phase * res.y * 0.55)));
	float n_wave = sin(scroll_y * 28.0 - x * 6.5) * 0.5 + 0.5;

	// 1. 对称 V 字外翼主破浪白沫带
	float arm_center = mix(0.10, 0.82, pow(clamp(y, 0.0, 1.0), 0.80));
	float arm_dist = abs(x - arm_center);
	float arm_width = mix(0.068, 0.135, sin(clamp(y, 0.0, 1.0) * 2.55)) * mix(1.0, 0.78, y);
	float arm_jitter = (n_flow - 0.5) * 0.075;
	float outer_v_core = 1.0 - smoothstep(arm_width * 0.25, arm_width, arm_dist + arm_jitter);
	// 像素断续感，尾段自然打散成碎浪
	float breakup = smoothstep(mix(0.14, 0.56, y), mix(0.42, 0.82, y), n_flow * 0.72 + n_wave * 0.28);
	float v_foam = outer_v_core * breakup;

	// 2. 内侧青白次级水纹（贴紧主浪翼内缘，增强立体层次）
	float inner_arm_center = arm_center * 0.66;
	float inner_dist = abs(x - inner_arm_center);
	float inner_band = (1.0 - smoothstep(0.025, 0.095, inner_dist + (n_flow - 0.5) * 0.05))
		* smoothstep(0.16, 0.34, y) * smoothstep(0.32, 0.76, n_wave * 0.55 + n_flow * 0.45);

	// 3. 船头尖端破水浪冠
	float bow_crest = (1.0 - smoothstep(0.02, 0.24, x))
		* smoothstep(0.02, 0.08, y) * (1.0 - smoothstep(0.12, 0.24, y))
		* smoothstep(0.28, 0.68, n_flow + 0.22);

	// 4. 船尾中心翻涌碎沫点与柔和航迹拖带
	float stern_zone = smoothstep(0.30, 0.54, y) * (1.0 - smoothstep(0.84, 0.98, y));
	float center_mask = 1.0 - smoothstep(0.06, mix(0.22, 0.40, y), x);
	float stern_trail = stern_zone * center_mask * (0.45 + 0.55 * n_flow) * 0.55;
	float stern_flecks = stern_zone * center_mask * step(0.76, n_speck * 0.70 + n_flow * 0.30);

	// 四边柔化衰减，绝不露出矩形面片边框
	float edge_front = smoothstep(0.015, 0.085, y);
	float edge_back = 1.0 - smoothstep(0.56, 0.96, y);
	float edge_side = 1.0 - smoothstep(0.74, 0.96, x);
	float envelope = edge_front * edge_back * edge_side;

	float white_mask = clamp(v_foam * 0.95 + bow_crest * 0.92 + stern_flecks * 0.78, 0.0, 1.0);
	float sub_mask = clamp(inner_band * 0.62 + stern_trail * 0.75 + outer_v_core * 0.28, 0.0, 1.0);

	float combined = clamp(max(white_mask, sub_mask * 0.78) * envelope * wake_intensity, 0.0, 1.0);
	if (combined < 0.045) {
		discard;
	}

	// 阶梯化色阶，契合 HD-2D 像素质感
	float foam_mix = smoothstep(0.22, 0.62, white_mask);
	vec3 col = mix(sub_color.rgb, foam_color.rgb, foam_mix);
	float alpha_step = floor(combined * 6.0 + 0.5) / 6.0;
	float final_alpha = clamp(mix(combined, alpha_step, 0.55) * mix(sub_color.a, foam_color.a, foam_mix) * 0.88, 0.0, 0.90);

	ALBEDO = col;
	EMISSION = col * 0.06;
	ALPHA = final_alpha;
}
