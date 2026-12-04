// 《一舟两岸》动漫级黑白闪冲击帧全屏后期着色器（Impact Frame）
// 结合亮度二值剪影 + Sobel 墨线描边 + 黑白双帧反转 + 命中点极坐标漫画集中线
// + 径向缩放冲击 + RGB 色差分离 + 可选点睛猩红保留。
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap, repeat_disable;

uniform float effect_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float invert_mode : hint_range(0.0, 1.0) = 0.0; // 0=白底黑墨, 1=黑底白墨
uniform vec2 impact_center = vec2(0.5, 0.5);

uniform float luma_threshold : hint_range(0.05, 0.95) = 0.38;
uniform float edge_softness : hint_range(0.001, 0.25) = 0.04;
uniform float outline_strength : hint_range(0.0, 2.0) = 0.95;
uniform float outline_thickness : hint_range(0.5, 4.0) = 1.6;

uniform float ray_density : hint_range(12.0, 220.0) = 132.0;
uniform float ray_strength : hint_range(0.0, 1.0) = 0.90;
uniform float center_clear_radius : hint_range(0.04, 0.55) = 0.19;

uniform float chromatic_strength : hint_range(0.0, 0.05) = 0.016;
uniform float radial_zoom_strength : hint_range(0.0, 0.15) = 0.045;

uniform float accent_red_strength : hint_range(0.0, 1.0) = 0.45;
uniform vec4 accent_red_color : source_color = vec4(0.92, 0.14, 0.12, 1.0);
uniform vec4 ink_dark_color : source_color = vec4(0.03, 0.03, 0.05, 1.0);
uniform vec4 ink_light_color : source_color = vec4(0.97, 0.96, 0.93, 1.0);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float value_noise_1d(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), u);
}

float get_luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	if (effect_intensity <= 0.001) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 to_center = uv - impact_center;
		// 修正屏幕宽高比，让集中线与冲击波呈标准正圆放射
		float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 1e-6);
		vec2 aspect_vec = vec2(to_center.x * aspect, to_center.y);
		float dist = length(aspect_vec);
		vec2 dir = dist > 1e-5 ? (to_center / max(length(to_center), 1e-5)) : vec2(0.0);

		// 1. 径向冲击缩放（命中瞬间拉扯透视）
		float zoom_pulse = radial_zoom_strength * effect_intensity * (1.0 - progress * 0.5);
		vec2 zoomed_uv = clamp(impact_center + to_center * (1.0 - zoom_pulse * clamp(dist * 1.4, 0.0, 1.0)), vec2(0.001), vec2(0.999));

		// 2. 径向 RGB 色差采样
		float ca_amt = chromatic_strength * effect_intensity * clamp(dist * 1.8, 0.0, 1.2);
		vec3 raw_col;
		raw_col.r = texture(screen_texture, clamp(zoomed_uv + dir * ca_amt, vec2(0.001), vec2(0.999))).r;
		raw_col.g = texture(screen_texture, zoomed_uv).g;
		raw_col.b = texture(screen_texture, clamp(zoomed_uv - dir * ca_amt, vec2(0.001), vec2(0.999))).b;

		// 3. Sobel 3x3 轮廓墨线检测
		vec2 px = SCREEN_PIXEL_SIZE * outline_thickness;
		float tl = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2(-px.x, -px.y), vec2(0.001), vec2(0.999))).rgb);
		float tc = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2(0.0,   -px.y), vec2(0.001), vec2(0.999))).rgb);
		float tr = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2( px.x, -px.y), vec2(0.001), vec2(0.999))).rgb);
		float ml = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2(-px.x,  0.0 ), vec2(0.001), vec2(0.999))).rgb);
		float mr = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2( px.x,  0.0 ), vec2(0.001), vec2(0.999))).rgb);
		float bl = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2(-px.x,  px.y), vec2(0.001), vec2(0.999))).rgb);
		float bc = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2(0.0,    px.y), vec2(0.001), vec2(0.999))).rgb);
		float br = get_luma(texture(screen_texture, clamp(zoomed_uv + vec2( px.x,  px.y), vec2(0.001), vec2(0.999))).rgb);

		float gx = -tl - 2.0 * ml - bl + tr + 2.0 * mr + br;
		float gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;
		float edge = clamp(sqrt(gx * gx + gy * gy) * 2.2 * outline_strength, 0.0, 1.0);
		float crisp_edge = smoothstep(0.24, 0.48, edge);

		// 4. 高对比黑白阶梯剪影 + 黑白帧反转
		float luma = get_luma(raw_col);
		float bw = smoothstep(luma_threshold - edge_softness, luma_threshold + edge_softness, luma);
		// 在白底上加黑墨描边，在黑底反转时变成白底/黑底强烈互换
		float inked = clamp(bw - crisp_edge * 0.95, 0.0, 1.0);
		float flipped = mix(inked, 1.0 - inked, invert_mode);
		vec3 impact_col = mix(ink_dark_color.rgb, ink_light_color.rgb, flipped);

		// 5. 可选点睛猩红（保留高纯度红披风/刀光/血花，水墨武侠质感）
		if (accent_red_strength > 0.01) {
			float redness = raw_col.r - max(raw_col.g, raw_col.b);
			float red_mask = smoothstep(0.18, 0.34, redness) * smoothstep(0.25, 0.45, raw_col.r);
			impact_col = mix(impact_col, accent_red_color.rgb, red_mask * accent_red_strength);
		}

		// 6. 极坐标漫画放射集中线（锐利细针刺主层 + 稀疏重笔强刺层）
		if (ray_strength > 0.01) {
			float angle = atan(aspect_vec.y, aspect_vec.x);
			float norm_ang = (angle + 3.14159265) / 6.2831853;
			float seed_shift = floor(progress * 6.0) * 19.7;

			// 细密高频针刺线
			float n_fine = value_noise_1d(norm_ang * ray_density + seed_shift);
			float n_sharp = pow(n_fine, 2.1);
			// 稀疏粗重漫画冲击刺
			float n_bold = pow(value_noise_1d(norm_ang * (ray_density * 0.26) - seed_shift * 0.6), 2.8);

			// 越靠近屏幕外缘越长越密，中心命中焦点保持清晰
			float radial_mask = smoothstep(center_clear_radius, center_clear_radius + 0.42, dist);
			float fine_cut = step(0.84 - radial_mask * 0.54, n_sharp);
			float bold_cut = step(0.90 - radial_mask * 0.46, n_bold);
			float line_cut = clamp(fine_cut + bold_cut, 0.0, 1.0);

			// 集中线颜色与当前底色强反差（黑底出白针刺，白底出黑针刺）
			vec3 ray_col = mix(ink_dark_color.rgb, ink_light_color.rgb, invert_mode);
			impact_col = mix(impact_col, ray_col, line_cut * ray_strength * radial_mask);
		}

		// 7. 从命中点极速向外扩散的白色冲击波闪环
		float wave_r = mix(0.03, 0.62, progress);
		float wave_band = 1.0 - smoothstep(0.0, 0.022, abs(dist - wave_r));
		vec3 wave_col = mix(ink_light_color.rgb, ink_dark_color.rgb, 1.0 - invert_mode);
		impact_col = mix(impact_col, wave_col, wave_band * (1.0 - progress) * 0.85);

		// 8. 收尾阶段（最后 22%）：保留少许色差与原画面顺滑融合
		float bw_blend = effect_intensity * (1.0 - smoothstep(0.78, 1.0, progress));
		vec3 out_rgb = mix(raw_col, impact_col, bw_blend);
		COLOR = vec4(out_rgb, effect_intensity);
	}
}
