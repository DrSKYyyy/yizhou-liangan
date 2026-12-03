// 《一舟两岸》HD-2D 像素风主河道向下（+Z / +V）流动箭头阵列着色器（Godot 4.7 Forward+）
// 用于 RiverCurrentWarningBand：预警期呼吸渐显稳步下移，推进期高对比亮青白箭头快速向下冲刷。
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float alpha_strength : hint_range(0.0, 1.0) = 0.0;
uniform float scroll_offset = 0.0;
uniform float surge_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint_color : source_color = vec4(0.76, 0.96, 1.0, 1.0);
uniform vec4 outline_color : source_color = vec4(0.06, 0.24, 0.32, 0.95);
uniform vec2 band_size = vec2(39.4, 39.4);

// 在 40x40 离散像素单格内绘制锐利阶梯边缘的向下（+Y/+V）双层箭头像素簇（留足水隙，不遮挡船只与人物）
// 返回值：0.0 = 空白，1.0 = 主箭头核心，0.82 = 上部次级引导小箭头
float arrow_core_mask(vec2 local_px) {
	if (local_px.x < 0.0 || local_px.x >= 40.0 || local_px.y < 0.0 || local_px.y >= 40.0) {
		return 0.0;
	}
	float dx = floor(abs(local_px.x - 19.5));
	float py = local_px.y;

	// 主下游大折线箭头（向下 +V 指向，4px 厚度 + 尖端收束）
	if (dx <= 10.0 && py >= 23.0 - dx && py <= 26.0 - dx) {
		return 1.0;
	}
	if (dx <= 1.0 && py == 27.0) {
		return 1.0;
	}

	// 上方伴随小折线箭头（增强连续向下推进的视觉流速感）
	if (dx <= 6.0 && py >= 12.0 - dx && py <= 14.0 - dx) {
		return 0.82;
	}

	return 0.0;
}

void fragment() {
	if (alpha_strength <= 0.005) {
		discard;
	}

	// 按 ~9.14 px/m 量化至整数像素网格，每个 40x40 像素单元对应 ~4.38m，疏密得当、方正锐利
	const float TILE_PX = 40.0;
	vec2 tiles_count = max(round(band_size * 9.14 / TILE_PX), vec2(4.0, 4.0));
	vec2 grid_res = tiles_count * TILE_PX;

	vec2 g_px = floor(UV * grid_res);
	vec2 q_uv = (g_px + 0.5) / grid_res;

	// 两侧驳岸及上下端边缘柔化，使箭头阵列干净嵌于主河道内
	float edge_x = smoothstep(0.0, 0.055, q_uv.x) * smoothstep(1.0, 0.945, q_uv.x);
	float edge_z = smoothstep(0.0, 0.04, q_uv.y) * smoothstep(1.0, 0.96, q_uv.y);
	float bank_mask = edge_x * edge_z;
	if (bank_mask <= 0.01) {
		discard;
	}

	// 奇偶列交错半格，形成水乡阵列排布；沿整数像素步进向下（+V / +Z）滚动，杜绝半像素模糊
	float col_idx = floor(g_px.x / TILE_PX);
	float stagger_px = mod(col_idx, 2.0) * (TILE_PX * 0.5);
	float scroll_px = floor(scroll_offset * TILE_PX);

	vec2 cell_px = vec2(
		mod(g_px.x, TILE_PX),
		mod(g_px.y - scroll_px + stagger_px, TILE_PX)
	);

	float core_val = arrow_core_mask(cell_px);
	bool is_core = core_val > 0.5;

	// 4邻域扩张生成严格 1px 深青墨描边
	bool is_outline = false;
	if (!is_core) {
		float n_l = arrow_core_mask(cell_px + vec2(-1.0, 0.0));
		float n_r = arrow_core_mask(cell_px + vec2(1.0, 0.0));
		float n_u = arrow_core_mask(cell_px + vec2(0.0, -1.0));
		float n_d = arrow_core_mask(cell_px + vec2(0.0, 1.0));
		is_outline = max(max(n_l, n_r), max(n_u, n_d)) > 0.5;
	}

	if (!is_core && !is_outline) {
		discard;
	}

	// 预警期（surge_mix=0）：呼吸脉冲渐显 + 柔和行波；推进期（surge_mix=1）：高亮高对比高速冲刷
	float wave_travel = 0.5 + 0.5 * sin(TIME * 4.4 - q_uv.y * 5.2);
	float warn_pulse = mix(0.46, 0.84, 0.5 + 0.5 * sin(TIME * 4.2)) * mix(0.84, 1.0, wave_travel);
	float surge_pulse = mix(0.88, 1.0, wave_travel);
	float phase_strength = mix(warn_pulse, surge_pulse, surge_mix);

	vec3 warn_core_col = mix(tint_color.rgb, vec3(0.92, 0.99, 1.0), 0.22);
	vec3 surge_core_col = mix(tint_color.rgb, vec3(1.0, 1.0, 1.0), 0.52);
	vec3 core_col = mix(warn_core_col, surge_core_col, surge_mix) * mix(0.86, 1.0, step(0.9, core_val));

	vec3 final_col = is_core ? core_col : outline_color.rgb;
	float base_alpha = is_core
		? mix(0.76, 0.96, surge_mix) * tint_color.a
		: mix(0.68, 0.92, surge_mix) * outline_color.a;

	float final_alpha = clamp(base_alpha * phase_strength * alpha_strength * bank_mask, 0.0, 0.96);
	if (final_alpha <= 0.01) {
		discard;
	}

	ALBEDO = final_col;
	EMISSION = is_core ? final_col * mix(0.18, 0.52, surge_mix) : vec3(0.0);
	ALPHA = final_alpha;
}
