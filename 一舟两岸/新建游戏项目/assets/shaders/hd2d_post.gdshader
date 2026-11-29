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

uniform float contrast_boost : hint_range(0.85, 1.3) = 1.05;
uniform float grain_amount : hint_range(0.0, 0.08) = 0.014;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec3 col = texture(screen_texture, SCREEN_UV).rgb;
	if (!post_enabled) {
		COLOR = vec4(col, 1.0);
	} else {
		// 1. 极其柔和的胶片 S 曲线微对比
		col = clamp((col - 0.5) * contrast_boost + 0.5, 0.0, 1.0);

		// 2. 参数化冷影 / 暖高光轻润色（随昼/暮/夜预设自动协同）
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		float shadow_w = pow(clamp(1.0 - luma, 0.0, 1.0), 2.2);
		float hi_w = pow(clamp(luma, 0.0, 1.0), 2.0);
		col = mix(col, col + shadow_tint.rgb * 0.22, shadow_w * split_tone_strength);
		col = mix(col, col * highlight_tint.rgb, hi_w * split_tone_strength * 0.85);

		// 3. 经典 HD-2D 舞台暗角（突出中央微缩模型焦点）
		vec2 centered = (SCREEN_UV - vec2(0.5)) * vec2(1.18, 1.02);
		float dist = length(centered);
		float vig = smoothstep(0.82, 0.82 - vignette_softness, dist);
		vig = mix(1.0 - vignette_intensity, 1.0, vig);
		col = mix(vignette_color.rgb, col, clamp(vig, 0.0, 1.0));

		// 4. 极细微静态胶片纸质质感（不随时间高频乱跳，杜绝静止背景雪花闪烁）
		float grain = (hash12(floor(FRAGCOORD.xy)) - 0.5) * (grain_amount * 0.35);
		col = clamp(col + grain, 0.0, 1.0);

		COLOR = vec4(col, 1.0);
	}
}
