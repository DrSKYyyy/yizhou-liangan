// 《一舟两岸》HD-2D 像素风同心水波扩散环（桨入水/船体晃动/沉船/P2指令共用）
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ring_color : source_color = vec4(0.84, 0.95, 1.0, 0.85);
uniform float pixel_grid : hint_range(16.0, 96.0) = 36.0;
uniform float double_ring : hint_range(0.0, 1.0) = 1.0;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void fragment() {
	float pg = max(pixel_grid, 16.0);
	vec2 q_uv = (floor(UV * pg) + 0.5) / pg;
	vec2 p = (q_uv - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 0.98) {
		discard;
	}

	float ang = atan(p.y, p.x);
	float sector = floor(((ang + 3.14159265) / 6.2831853) * 24.0);
	float n_ang = hash11(sector + 7.13);
	float n_ang2 = hash11(sector * 1.7 + 19.4);

	// 缓出扩散曲线
	float t = clamp(progress, 0.0, 1.0);
	float ease = 1.0 - pow(1.0 - t, 2.35);

	// 外圈主水波环（带轻微像素锯齿与断点感）
	float outer_r = mix(0.14, 0.93, ease);
	float outer_w = mix(0.105, 0.042, t);
	float jitter = (n_ang - 0.5) * 0.045 * (1.0 - t * 0.35);
	float d_outer = abs((r + jitter) - outer_r);
	float outer_hit = 1.0 - smoothstep(outer_w * 0.35, outer_w, d_outer);
	// 末段按扇区微噪点打断，模拟涟漪自然消散
	float outer_break = smoothstep(t * 0.62 - 0.15, t * 0.62 + 0.12, n_ang2 + 0.18);
	float outer_mask = outer_hit * outer_break;

	// 内圈次级水波环（double_ring > 0.5 时启用）
	float inner_mask = 0.0;
	if (double_ring > 0.5) {
		float t2 = clamp(t * 1.12 - 0.10, 0.0, 1.0);
		float ease2 = 1.0 - pow(1.0 - t2, 2.10);
		float inner_r = mix(0.08, 0.64, ease2);
		float inner_w = mix(0.075, 0.032, t);
		float d_inner = abs((r - jitter * 0.7) - inner_r);
		float inner_hit = 1.0 - smoothstep(inner_w * 0.30, inner_w, d_inner);
		float inner_vis = smoothstep(0.06, 0.18, t) * (1.0 - smoothstep(0.68, 0.96, t));
		float inner_break = smoothstep(t * 0.55 - 0.18, t * 0.55 + 0.12, n_ang + 0.22);
		inner_mask = inner_hit * inner_vis * inner_break * 0.72;
	}

	float mask = max(outer_mask, inner_mask);
	if (mask < 0.08) {
		discard;
	}

	float fade = mix(0.82, 1.0, smoothstep(0.0, 0.08, t)) * (1.0 - smoothstep(0.46, 1.0, t));
	vec3 col = mix(ring_color.rgb * 0.88, min(ring_color.rgb * 1.08, vec3(1.0)), outer_mask);
	float alpha = clamp(mask * fade * ring_color.a, 0.0, 0.95);
	if (alpha < 0.03) {
		discard;
	}

	ALBEDO = col;
	EMISSION = col * 0.08;
	ALPHA = alpha;
}
