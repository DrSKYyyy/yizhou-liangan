// 《一舟两岸》HD-2D 面向相机的像素打击十字星芒与爆气闪光
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float progress : hint_range(0.0, 1.0) = 0.2;
uniform float pixel_grid : hint_range(16.0, 64.0) = 32.0;
uniform vec4 core_color : source_color = vec4(1.0, 1.0, 0.96, 1.0);
uniform vec4 outer_color : source_color = vec4(1.0, 0.55, 0.18, 1.0);
uniform vec4 outline_color : source_color = vec4(0.10, 0.05, 0.05, 1.0);

void vertex() {
	// 始终面向相机（Billboard）
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
}

void fragment() {
	vec2 q_uv = (floor(UV * pixel_grid) + 0.5) / pixel_grid;
	vec2 p = (q_uv - vec2(0.5)) * 2.0;
	float r = length(p);

	// 经典漫画四向长芒 + 四向斜短芒
	float scale = mix(0.55, 1.05, 1.0 - pow(1.0 - progress, 2.5));
	vec2 sp = p / max(scale, 0.01);
	float cross_main = max(abs(sp.x) * 4.5 + abs(sp.y) * 0.9, abs(sp.y) * 4.5 + abs(sp.x) * 0.9);
	vec2 rp = vec2(sp.x * 0.707 - sp.y * 0.707, sp.x * 0.707 + sp.y * 0.707);
	float cross_diag = max(abs(rp.x) * 5.2 + abs(rp.y) * 1.45, abs(rp.y) * 5.2 + abs(rp.x) * 1.45);
	float star_d = min(cross_main, cross_diag);

	// 中央冲击白环
	float ring_r = mix(0.15, 0.88, progress);
	float ring = abs(r - ring_r);

	bool hit_star = (star_d < (1.0 - progress * 0.55));
	bool hit_ring = (ring < 0.075 && progress < 0.8);

	if (!hit_star && !hit_ring) {
		discard;
	}

	vec3 col = core_color.rgb;
	if (hit_star && star_d > (0.62 - progress * 0.35)) {
		col = outer_color.rgb;
	}
	if (hit_ring && !hit_star) {
		col = outer_color.rgb;
	}
	if (hit_star && star_d > (0.86 - progress * 0.45)) {
		col = outline_color.rgb;
	}

	float alpha = 1.0 - smoothstep(0.55, 1.0, progress);
	ALBEDO = col;
	EMISSION = col * 1.9;
	ALPHA = clamp(alpha, 0.0, 0.98);
}
