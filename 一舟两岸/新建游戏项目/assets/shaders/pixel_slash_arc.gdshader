// 《一舟两岸》HD-2D 3D 立体曲面斜劈像素刀光着色器（两段式：极速出刃 + 持久拉丝残影渐隐）
// UV 约定：
//   UV.x (u) ∈ [0..1]：沿挥砍弧线方向（0 = 右肩起刀点，1 = 左前下收剑点）
//   UV.y (v) ∈ [0..1]：横向截面（主弧面：0 = 剑柄贴手内缘，1 = 剑尖外刃；副厚度翼面：中脊 0.95、上下缘 0.15）
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float progress : hint_range(0.0, 1.0) = 0.25;
uniform float pixel_grid_u : hint_range(16.0, 96.0) = 52.0;
uniform float pixel_grid_v : hint_range(8.0, 48.0) = 18.0;

uniform vec4 core_color : source_color = vec4(1.0, 0.99, 0.92, 1.0);   // 炽白锋刃高光
uniform vec4 mid_color : source_color = vec4(1.0, 0.78, 0.34, 1.0);    // 暖金剑气主色
uniform vec4 tail_color : source_color = vec4(0.86, 0.20, 0.14, 1.0);  // 朱砂红残影余韵
uniform vec4 edge_ink : source_color = vec4(0.24, 0.06, 0.06, 1.0);    // 微暗勾边增强明背景可读性

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	// 按弧线像素网格量化，保持硬朗 HD-2D 像素风且曲面顺滑不断裂
	vec2 q_uv = vec2(
		(floor(UV.x * pixel_grid_u) + 0.5) / pixel_grid_u,
		(floor(UV.y * pixel_grid_v) + 0.5) / pixel_grid_v
	);
	float u = q_uv.x;
	float v = q_uv.y;

	// 两段式非对称时间曲线：
	//   阶段 1 (progress 0.00 -> 0.24)：极速划满整道剑弧（干脆利落）
	//   阶段 2 (progress 0.24 -> 1.00)：持久残影从尾端向剑尖柔和拉丝淡出（余韵十足）
	float head = clamp(progress / 0.24, 0.0, 1.12);
	float tail_t = clamp((progress - 0.14) / 0.86, 0.0, 1.0);
	float tail = tail_t * tail_t * 0.92 + tail_t * 0.16;

	// 沿弧线的高速拉丝剑纹（平行速度丝带，类似《Hades》与像素武侠残影）
	float lane = floor(v * 10.0);
	float streak_seed = hash11(lane * 13.7 + 3.1);
	float streak_wave = sin((u * 9.0 - progress * 5.0) + streak_seed * 6.28318);
	float streak_mask = 0.62 + 0.38 * step(0.15, streak_wave);

	// 弧线首尾自然收尖，避免方头方尾
	float arc_envelope = sin(clamp(u, 0.0, 1.0) * 3.14159265);
	float v_cutoff = mix(0.68, 0.08, pow(arc_envelope, 0.42));

	// 拖尾处随时间拉丝收细（残影逐渐变薄并往剑锋聚拢消散）
	float erode_v = v_cutoff + tail_t * 0.36;
	if (u > head || u < tail || v < erode_v) {
		discard;
	}

	// 沿弧的局部生命周期 [0=刚刚划过的尾端, 1=最前端剑锋]
	float u_life = clamp((u - tail) / max(head - tail, 0.08), 0.0, 1.0);
	// 全局柔和渐隐曲线（前 35% 饱满高亮，后 65% 平滑如残影般淡去）
	float global_fade = 1.0 - smoothstep(0.28, 1.0, progress);

	// 像素点化拉丝溶解（仅在残影后半段柔和剥落，不突兀闪断）
	float px_noise = hash21(floor(UV * vec2(pixel_grid_u, pixel_grid_v)));
	float dissolve_strength = clamp(u_life * (0.45 + 0.55 * global_fade) * (0.55 + 0.45 * v) * streak_mask, 0.0, 1.0);
	if (dissolve_strength < px_noise * (0.18 + 0.52 * tail_t)) {
		discard;
	}

	// 色彩随时间从“炽白剑锋 -> 暖金 -> 朱红残影”自然演变
	float hotness = clamp(v * 0.72 + u_life * 0.45 - progress * 0.55, 0.0, 1.0);
	vec3 col = tail_color.rgb;
	if (hotness > 0.68) {
		col = core_color.rgb;
	} else if (hotness > 0.34) {
		col = mid_color.rgb;
	} else if (v < erode_v + 0.08) {
		col = mix(tail_color.rgb, edge_ink.rgb, 0.45);
	}

	// 外锋边缘一点微亮高光，保证明/暗背景都清晰锐利
	float rim_boost = (v > 0.86 && global_fade > 0.25) ? 1.55 : 0.85;
	float alpha = clamp((0.28 + 0.72 * global_fade) * smoothstep(0.0, 0.25, u_life) * smoothstep(erode_v, erode_v + 0.14, v), 0.0, 0.94);

	ALBEDO = col;
	EMISSION = col * (rim_boost * (0.35 + 0.65 * global_fade));
	ALPHA = alpha;
}
