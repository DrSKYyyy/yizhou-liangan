// 《一舟两岸》HD-2D 像素风地面冲击波环（完美飞踢+斩杀范围震退边界指示）
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float progress : hint_range(0.0, 1.0) = 0.25;
uniform float pixel_grid : hint_range(24.0, 128.0) = 64.0;
uniform vec4 core_color : source_color = vec4(1.0, 0.98, 0.90, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.68, 0.28, 1.0);
uniform vec4 dark_ink : source_color = vec4(0.08, 0.06, 0.08, 1.0);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	vec2 q_uv = (floor(UV * pixel_grid) + 0.5) / pixel_grid;
	vec2 p = (q_uv - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// 极速爆发外扩曲线（ease-out）
	float ease = 1.0 - pow(1.0 - progress, 2.8);
	float outer_r = mix(0.16, 0.98, ease);
	float thickness = mix(0.24, 0.07, progress);
	float inner_r = max(0.0, outer_r - thickness);

	// 带一点漫画锯齿尖刺，凸显冲击力
	float sector = floor(((ang + 3.14159265) / 6.2831853) * 28.0);
	float spike = (hash11(sector) - 0.5) * 0.08 * (1.0 - progress * 0.5);

	float rr = r + spike;
	bool in_ring = (rr >= inner_r && rr <= outer_r);
	// 第二道内侧细副波纹
	float sub_r = outer_r * 0.68;
	bool in_sub = (abs(r - sub_r) < 0.035 && progress < 0.72);

	if (!in_ring && !in_sub) {
		discard;
	}

	float alpha_fade = 1.0 - smoothstep(0.58, 1.0, progress);
	vec3 col = core_color.rgb;
	if (in_ring) {
		float rt = clamp((rr - inner_r) / max(outer_r - inner_r, 0.01), 0.0, 1.0);
		if (rt > 0.86) {
			col = dark_ink.rgb;
		} else if (rt < 0.35) {
			col = rim_color.rgb;
		}
	} else {
		col = rim_color.rgb;
		alpha_fade *= 0.7;
	}

	ALBEDO = col;
	EMISSION = col * 1.45;
	ALPHA = clamp(alpha_fade, 0.0, 0.95);
}
