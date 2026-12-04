// 《一舟两岸》HD-2D 统一像素风选中与指引着色器（Godot 4.7 Forward+）
// mode = 0: 贴地像素风古风暗金/青金四角回纹方框（人物/营地/目标落点）
// mode = 1: 头顶紧凑像素倒三角指示标（带 1px 深墨描边与 1px 离散悬浮）
// mode = 2: 贴合船身底格的像素古风暗金浪纹/虚线方框描边（1x2 小船与 2x4 大船自适应等比像素）
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform int mode = 0;
uniform vec4 primary_color : source_color = vec4(0.88, 0.72, 0.30, 0.96);
uniform vec4 secondary_color : source_color = vec4(0.32, 0.88, 0.84, 0.92);
uniform vec4 outline_color : source_color = vec4(0.08, 0.06, 0.05, 0.95);
uniform vec2 world_size = vec2(1.1, 1.1);
uniform float pixel_density = 24.0;
uniform float pulse_speed = 2.6;
uniform float dash_speed = 1.4;
uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;

// ─── Mode 0: 贴地四角回纹方框（返回值: 0=空, 1=暗金主框, 2=青金内衬/虚线） ───
int mode0_sample(vec2 c, vec2 res, float dash_shift) {
	if (c.x < 0.0 || c.y < 0.0 || c.x >= res.x || c.y >= res.y) {
		return 0;
	}
	float dx = min(c.x, res.x - 1.0 - c.x);
	float dy = min(c.y, res.y - 1.0 - c.y);
	float min_dim = min(res.x, res.y);
	float arm = clamp(floor(min_dim * 0.28), 5.0, 11.0);

	// L 形外暗金角框（留出 dx=0 / dy=0 供 1px 深墨外描边）
	bool in_corner_outer = (dx >= 1.0 && dx <= 2.0 && dy >= 1.0 && dy <= arm)
		|| (dy >= 1.0 && dy <= 2.0 && dx >= 1.0 && dx <= arm);
	if (in_corner_outer) {
		// 内侧折角线用青金提亮（参考 tile_move_green.png 角花层次）
		bool inner_trim = (dx == 2.0 && dy >= 2.0 && dy <= arm - 1.0)
			|| (dy == 2.0 && dx >= 2.0 && dx <= arm - 1.0);
		return inner_trim ? 2 : 1;
	}

	// 角内阶梯回纹小方钩（留出 dx=3 / dy=3 为 1px 墨线间隔）
	bool fret_notch = ((dx == 4.0 && dy >= 4.0 && dy <= 5.0) || (dy == 4.0 && dx >= 4.0 && dx <= 5.0))
		&& min_dim >= 16.0;
	if (fret_notch) {
		return 1;
	}

	// 四边中段细虚线（沿边缓慢流动）
	if (dy == 1.0 && dx > arm + 1.0) {
		float seg = mod(c.x + dash_shift, 4.0);
		if (seg < 2.0) {
			return 2;
		}
	}
	if (dx == 1.0 && dy > arm + 1.0) {
		float seg = mod(c.y + dash_shift, 4.0);
		if (seg < 2.0) {
			return 2;
		}
	}

	return 0;
}

// ─── Mode 1: 头顶像素倒三角（▼）核心判定（返回值: 0=空, 1=主金芯, 2=高光, 3=中心点缀） ───
int mode1_sample(vec2 c, vec2 res, float bob_px) {
	if (c.x < 0.0 || c.y < 0.0 || c.x >= res.x || c.y >= res.y) {
		return 0;
	}
	float py = c.y - bob_px;
	float top_y = 2.0;
	float bot_y = res.y - 3.0;
	float span_y = max(bot_y - top_y, 4.0);
	if (py < top_y || py > bot_y) {
		return 0;
	}

	float frac = (py - top_y) / span_y;
	float max_hw = floor((res.x - 4.0) * 0.5);
	float hw = floor(mix(max_hw, 0.0, frac) + 0.25);
	float cx = (res.x - 1.0) * 0.5;
	if (abs(c.x - cx) > hw + 0.01) {
		return 0;
	}

	if (abs(c.x - cx) <= 0.6 && abs(py - (top_y + 2.0)) < 0.5) {
		return 3;
	}
	if (py <= top_y + 0.5 || (c.x < cx - 0.5 && py <= top_y + 1.5)) {
		return 2;
	}
	return 1;
}

// ─── Mode 2: 船身贴格古风浪纹/虚线方框描边（返回值: 0=空, 1=暗金主框, 2=浪纹青金） ───
int mode2_sample(vec2 c, vec2 res, float scroll_px) {
	if (c.x < 0.0 || c.y < 0.0 || c.x >= res.x || c.y >= res.y) {
		return 0;
	}
	float dx = min(c.x, res.x - 1.0 - c.x);
	float dy = min(c.y, res.y - 1.0 - c.y);
	float edge_d = min(dx, dy);

	// 仅绘制外围边框带（edge_d 1..3），中心保持完全镂空
	if (edge_d < 1.0 || edge_d > 5.0) {
		return 0;
	}

	// 四角锁扣（稳固锚定船格四角）
	if (dx <= 7.0 && dy <= 7.0) {
		if ((dx >= 1.0 && dx <= 2.0 && dy >= 1.0 && dy <= 7.0)
			|| (dy >= 1.0 && dy <= 2.0 && dx >= 1.0 && dx <= 7.0)) {
			return 1;
		}
		if (dx >= 4.0 && dx <= 5.0 && dy >= 4.0 && dy <= 5.0) {
			return 2;
		}
		return 0;
	}

	if (edge_d > 3.0) {
		return 0;
	}

	// 顺时针连续周长坐标，驱动浪纹/虚线沿船框四边无缝流动
	float perim = 0.0;
	if (dy <= 3.0 && c.y < res.y * 0.5) {
		perim = c.x;
	} else if (dx <= 3.0 && c.x >= res.x * 0.5) {
		perim = res.x + c.y;
	} else if (dy <= 3.0 && c.y >= res.y * 0.5) {
		perim = res.x + res.y + (res.x - 1.0 - c.x);
	} else {
		perim = 2.0 * res.x + res.y + (res.y - 1.0 - c.y);
	}

	float wave_phase = mod(perim - scroll_px, 8.0);
	if (wave_phase < 5.0) {
		if (edge_d == 1.0) {
			return 1;
		}
		if (edge_d == 2.0 && wave_phase >= 1.0 && wave_phase <= 3.0) {
			return 2;
		}
		if (edge_d == 3.0 && wave_phase >= 1.5 && wave_phase <= 2.5) {
			return 2;
		}
	}

	return 0;
}

void fragment() {
	if (alpha_scale <= 0.005) {
		discard;
	}

	float dens = max(pixel_density, 8.0);
	vec2 min_px = (mode == 1) ? vec2(11.0, 11.0) : vec2(14.0, 14.0);
	vec2 res = max(round(max(world_size, vec2(0.15)) * dens), min_px);
	vec2 c = clamp(floor(UV * res), vec2(0.0), res - vec2(1.0));

	float pulse = 0.5 + 0.5 * sin(TIME * pulse_speed);
	float pulse_alpha = mix(0.84, 1.0, pulse);

	int layer = 0;
	bool outline = false;

	if (mode == 0) {
		float dash_shift = floor(TIME * dash_speed * 2.5);
		layer = mode0_sample(c, res, dash_shift);
		if (layer == 0) {
			int n1 = mode0_sample(c + vec2(-1.0, 0.0), res, dash_shift);
			int n2 = mode0_sample(c + vec2(1.0, 0.0), res, dash_shift);
			int n3 = mode0_sample(c + vec2(0.0, -1.0), res, dash_shift);
			int n4 = mode0_sample(c + vec2(0.0, 1.0), res, dash_shift);
			outline = (n1 + n2 + n3 + n4) > 0;
		}
	} else if (mode == 1) {
		float bob_px = round(sin(TIME * pulse_speed * 1.4) * 0.85);
		layer = mode1_sample(c, res, bob_px);
		if (layer == 0) {
			int n1 = mode1_sample(c + vec2(-1.0, 0.0), res, bob_px);
			int n2 = mode1_sample(c + vec2(1.0, 0.0), res, bob_px);
			int n3 = mode1_sample(c + vec2(0.0, -1.0), res, bob_px);
			int n4 = mode1_sample(c + vec2(0.0, 1.0), res, bob_px);
			outline = (n1 + n2 + n3 + n4) > 0;
		}
	} else {
		float scroll_px = floor(TIME * dash_speed * 6.0);
		layer = mode2_sample(c, res, scroll_px);
		if (layer == 0) {
			int n1 = mode2_sample(c + vec2(-1.0, 0.0), res, scroll_px);
			int n2 = mode2_sample(c + vec2(1.0, 0.0), res, scroll_px);
			int n3 = mode2_sample(c + vec2(0.0, -1.0), res, scroll_px);
			int n4 = mode2_sample(c + vec2(0.0, 1.0), res, scroll_px);
			outline = (n1 + n2 + n3 + n4) > 0;
		}
	}

	// Mode 0 中心可选极淡古风内衬底色（严格 <0.08 透明），Mode 1/2 纯镂空
	if (layer == 0 && !outline) {
		bool faint_fill = false;
		if (mode == 0) {
			float dx = min(c.x, res.x - 1.0 - c.x);
			float dy = min(c.y, res.y - 1.0 - c.y);
			faint_fill = min(dx, dy) >= 2.0 && min(dx, dy) <= 4.0;
		}
		if (faint_fill) {
			ALBEDO = secondary_color.rgb;
			EMISSION = vec3(0.0);
			ALPHA = 0.055 * alpha_scale * pulse_alpha;
		} else {
			discard;
		}
	} else {
		vec3 col = primary_color.rgb;
		float base_a = primary_color.a;

		if (outline) {
			col = outline_color.rgb;
			base_a = outline_color.a;
		} else if (mode == 1) {
			if (layer == 2) {
				col = mix(primary_color.rgb, vec3(1.0, 0.97, 0.84), 0.48);
			} else if (layer == 3) {
				col = secondary_color.rgb;
				base_a = secondary_color.a;
			}
		} else {
			if (layer == 2) {
				col = secondary_color.rgb;
				base_a = secondary_color.a;
			}
		}

		float final_alpha = clamp(base_a * alpha_scale * (outline ? 1.0 : pulse_alpha), 0.0, 1.0);
		if (final_alpha <= 0.01) {
			discard;
		}

		ALBEDO = col;
		EMISSION = outline ? vec3(0.0) : col * mix(0.14, 0.28, pulse);
		ALPHA = final_alpha;
	}
}
