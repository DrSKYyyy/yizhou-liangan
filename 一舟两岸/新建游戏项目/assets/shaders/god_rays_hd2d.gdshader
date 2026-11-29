// 《一舟两岸》HD-2D 柔和丁达尔斜光束着色器（零外部贴图、自动适配任意主光色温）
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 ray_color : source_color = vec4(1.0, 0.90, 0.68, 1.0);
uniform float intensity : hint_range(0.0, 1.5) = 0.22;
uniform float drift_speed : hint_range(0.0, 0.4) = 0.045;

void fragment() {
	// 多重正弦叠加生成丝滑自然的光柱层次，随时间极慢呼吸流动
	float x = UV.x;
	float b1 = sin(x * 13.0 - TIME * drift_speed * 5.0) * 0.5 + 0.5;
	float b2 = sin(x * 23.0 + TIME * drift_speed * 3.1 + 1.4) * 0.5 + 0.5;
	float b3 = sin(x * 7.0 - TIME * drift_speed * 1.8 + 0.6) * 0.5 + 0.5;
	float beams = pow(b1 * 0.45 + b2 * 0.30 + b3 * 0.25, 2.0);

	// 顶部柔和渐入、底部落水前消散、左右边缘无硬切边
	float v_fade = smoothstep(0.0, 0.22, UV.y) * (1.0 - smoothstep(0.28, 0.98, UV.y));
	float h_fade = pow(sin(clamp(UV.x, 0.0, 1.0) * 3.14159265), 1.6);

	// 掠角防穿帮：相机正对薄片侧面时自动淡出
	float view_fade = smoothstep(0.08, 0.45, abs(dot(NORMAL, VIEW)));

	ALBEDO = ray_color.rgb;
	ALPHA = beams * v_fade * h_fade * view_fade * intensity;
}
