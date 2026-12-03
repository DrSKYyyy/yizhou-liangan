// 《一舟两岸》HD-2D 电影级轻量化全屏后期着色器
// 遵循“80% 靠真实 3D 光源、后期仅做 20% 镜头收口”原则，完全不写死昼夜颜色：
// - 柔和舞台暗角（Vignette）：将视觉聚拢至中央微缩盒景焦区；
// - 克制冷暗影/暖高光分离润色（由当前氛围预设动态驱动）；
// - 极轻微手工胶片微粒，消除冰冷数码感。
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

uniform bool post_enabled = true;
uniform float vignette_intensity : hint_range(0.0, 1.0) = 0.54;
uniform float vignette_softness : hint_range(0.1, 1.2) = 0.62;
uniform vec4 vignette_color : source_color = vec4(0.03, 0.04, 0.06, 1.0);

uniform float split_tone_strength : hint_range(0.0, 0.6) = 0.18;
uniform vec4 shadow_tint : source_color = vec4(0.16, 0.24, 0.38, 1.0);
uniform vec4 highlight_tint : source_color = vec4(1.0, 0.93, 0.80, 1.0);

uniform float contrast_boost : hint_range(0.85, 1.3) = 1.07;
uniform float grain_amount : hint_range(0.0, 0.08) = 0.012;
uniform float aberration_amount : hint_range(0.0, 0.006) = 0.0018;

// 经典 HD-2D 移轴微缩景深（非对称保护带：保护中景河道与北城墙倒计时战旗，柔和虚化最顶远景与最底近景）
uniform bool tilt_shift_enabled = true;
uniform float tilt_top_focus_y : hint_range(0.0, 0.45) = 0.095;
uniform float tilt_bottom_focus_y : hint_range(0.55, 1.0) = 0.78;
uniform float tilt_falloff : hint_range(0.05, 0.45) = 0.18;
uniform float tilt_blur_strength : hint_range(0.0, 4.5) = 2.4;

vec3 sample_tilt_blur(vec2 uv, float lod) {
	if (lod <= 0.02) {
		return texture(screen_texture, uv).rgb;
	}
	vec2 texel = 1.0 / vec2(textureSize(screen_texture, 0));
	vec2 spread = texel * (1.2 + exp2(lod) * 0.65);
	vec3 c = textureLod(screen_texture, uv, lod).rgb * 0.36;
	c += textureLod(screen_texture, uv + vec2(spread.x, spread.y), lod).rgb * 0.16;
	c += textureLod(screen_texture, uv + vec2(-spread.x, spread.y), lod).rgb * 0.16;
	c += textureLod(screen_texture, uv + vec2(spread.x, -spread.y), lod).rgb * 0.16;
	c += textureLod(screen_texture, uv + vec2(-spread.x, -spread.y), lod).rgb * 0.16;
	return c;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 from_center = uv - vec2(0.5);
	float edge_r = length(from_center * vec2(1.15, 1.0));

	// 1. 计算上下边缘移轴模糊权重（中景 0.14..0.77 保持 100% 锐利）
	float tilt_lod = 0.0;
	if (post_enabled && tilt_shift_enabled) {
		float top_d = max(tilt_top_focus_y - uv.y, 0.0);
		float bot_d = max(uv.y - tilt_bottom_focus_y, 0.0);
		float d = max(top_d * 1.15, bot_d);
		tilt_lod = smoothstep(0.0, tilt_falloff, d) * tilt_blur_strength;
	}

	vec3 col;
	if (post_enabled && aberration_amount > 0.00005 && edge_r > 0.24) {
		// 仅屏幕最外圈施加极克制的移轴镜头微色差，主战场中心 100% 锐利零偏移
		vec2 shift = from_center * (aberration_amount * smoothstep(0.24, 0.72, edge_r));
		col.r = sample_tilt_blur(uv + shift, tilt_lod).r;
		col.g = sample_tilt_blur(uv, tilt_lod).g;
		col.b = sample_tilt_blur(uv - shift, tilt_lod).b;
	} else {
		col = sample_tilt_blur(uv, tilt_lod);
	}
	if (!post_enabled) {
		COLOR = vec4(col, 1.0);
	} else {
		// 1. 极其柔和的胶片 S 曲线微对比
		col = clamp((col - 0.5) * contrast_boost + 0.5, 0.0, 1.0);

		// 2. 参数化冷影 / 暖高光轻润色（随昼/暮/夜预设自动协同）
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		float shadow_w = pow(clamp(1.0 - luma, 0.0, 1.0), 2.1);
		float hi_w = pow(clamp(luma, 0.0, 1.0), 1.9);
		col = mix(col, col + shadow_tint.rgb * 0.25, shadow_w * split_tone_strength);
		col = mix(col, col * highlight_tint.rgb, hi_w * split_tone_strength * 0.88);

		// 3. 经典 HD-2D 舞台暗角（突出中央微缩模型焦点）
		vec2 centered = from_center * vec2(1.18, 1.02);
		float dist = length(centered);
		float vig = smoothstep(0.84, 0.84 - vignette_softness, dist);
		vig = mix(1.0 - vignette_intensity, 1.0, vig);
		col = mix(vignette_color.rgb, col, clamp(vig, 0.0, 1.0));

		// 4. 极细微静态胶片纸质质感（不随时间高频乱跳，杜绝静止背景雪花闪烁）
		float grain = (hash12(floor(FRAGCOORD.xy)) - 0.5) * (grain_amount * 0.35);
		col = clamp(col + grain, 0.0, 1.0);

		COLOR = vec4(col, 1.0);
	}
}
