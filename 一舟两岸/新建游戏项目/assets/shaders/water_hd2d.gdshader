// 《一舟两岸》永昌堡内河 HD-2D 折射碎波水面着色器（Godot 4.7 Forward+）
// 设计要点（彻底告别塑料感与光滑玻璃斑，呈现浙南古镇水乡流动河韵）：
// 1. 屏幕空间防渗边折射 + Beer-Lambert 深度吸收：浅水清透见底（湿石驳岸/木桩/船底阴影），深水沉入温润青黛；
// 2. 四尺度沿河道自北向南（+Z）流动复合波纹：低频缓涌 + 中频流水波 + 高频横向碎涟漪，
//    将日光与岸边暖灯笼倒影自然打散成灵动拉丝的波光涟漪，杜绝整块塑料白膜或圆球反光；
// 3. 浅滩流动焦散光网 + 双层有机岸线/船舷接触水花与轻涌涟漪环；
// 4. 单通道写入准确水面深度，确保前后景深（DOF）与环境雾精准分层。
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.15, 0.33, 0.30, 1.0);
uniform vec4 deep_color : source_color = vec4(0.028, 0.088, 0.115, 1.0);
uniform vec4 foam_color : source_color = vec4(0.86, 0.91, 0.89, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.62, 0.74, 0.80, 1.0);

uniform float depth_fade_distance : hint_range(0.2, 5.0) = 1.65;
uniform float absorption_rate : hint_range(0.3, 4.0) = 1.42;
uniform float refraction_strength : hint_range(0.0, 0.04) = 0.012;
uniform float foam_distance : hint_range(0.05, 1.2) = 0.62;
uniform float flow_speed : hint_range(0.0, 1.0) = 0.24;
uniform float wave_amp : hint_range(0.0, 0.06) = 0.010;
uniform float normal_strength : hint_range(0.0, 1.0) = 0.46;
uniform float caustics_strength : hint_range(0.0, 1.0) = 0.32;
uniform float sparkle_strength : hint_range(0.0, 3.0) = 0.68;
uniform vec4 sparkle_color : source_color = vec4(1.0, 0.93, 0.78, 1.0);

uniform sampler2D depth_texture : hint_depth_texture, filter_linear;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

varying vec3 v_world_pos;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy) * 2.0 - 1.0;
}

float grad_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);

	float a = dot(hash22(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0));
	float b = dot(hash22(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float c = dot(hash22(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float d = dot(hash22(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));

	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 0.5 + 0.5;
}

// 四尺度顺流 (+Z) 河水高度场：大缓涌 + 中水纹 + 高频横向碎涟漪（专用于打散日光/灯笼倒影）
float canal_wave_height(vec2 xz, float t) {
	// 1. 主顺流长波
	vec2 p1 = vec2(xz.x * 0.62 + sin(xz.y * 0.28 + t * 0.4) * 0.16, xz.y * 0.48 - t * flow_speed * 2.3);
	// 2. 斜向交错流水纹
	vec2 p2 = vec2(xz.x * 1.45 - t * flow_speed * 0.48, xz.y * 1.30 - t * flow_speed * 1.85) + vec2(7.3, 13.1);
	// 3. 细腻横向碎涟漪（Z 频率高、X 偏展宽，自然把灯笼和日光拉成水乡横波纹！）
	vec2 p3 = vec2(xz.x * 2.65 + t * flow_speed * 0.35, xz.y * 4.40 - t * flow_speed * 2.60) + vec2(21.7, 5.4);
	// 4. 微细交错细鳞波
	vec2 p4 = vec2(xz.x * 4.80 - t * flow_speed * 0.25, xz.y * 6.90 - t * flow_speed * 1.95) + vec2(37.1, 19.3);

	float n1 = grad_noise(p1);
	float n2 = grad_noise(p2);
	float n3 = grad_noise(p3);
	float n4 = grad_noise(p4);
	return n1 * 0.38 + n2 * 0.30 + n3 * 0.21 + n4 * 0.11;
}

float caustics_pattern(vec2 xz, float t) {
	vec2 uv1 = vec2(xz.x * 1.55, xz.y * 1.35 - t * flow_speed * 1.75);
	vec2 uv2 = vec2(xz.x * 1.95 + t * 0.16, xz.y * 1.70 - t * flow_speed * 1.20) + vec2(11.4, 3.7);
	float a = abs(grad_noise(uv1) - 0.5);
	float b = abs(grad_noise(uv2) - 0.5);
	float ridge = 1.0 - smoothstep(0.0, 0.15, min(a, b));
	return pow(ridge, 1.5);
}

float linearize_scene_dist(vec2 uv, mat4 inv_proj) {
	float depth_raw = texture(depth_texture, uv).r;
	vec3 ndc = vec3(uv * 2.0 - 1.0, depth_raw);
	vec4 view_pos = inv_proj * vec4(ndc, 1.0);
	view_pos.xyz /= view_pos.w;
	return -view_pos.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float flow_t = TIME * (0.45 + flow_speed * 2.8);
	float sway = sin(v_world_pos.z * 0.85 - flow_t) * 0.6
		+ cos(v_world_pos.x * 1.10 + TIME * (0.35 + flow_speed * 1.9)) * 0.4;
	VERTEX.y += sway * wave_amp;
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	// 细腻采样步长，让高频横向涟漪清晰进入法线贴图
	float eps = 0.085;

	float h_c = canal_wave_height(xz, TIME);
	float h_x = canal_wave_height(xz + vec2(eps, 0.0), TIME);
	float h_z = canal_wave_height(xz + vec2(0.0, eps), TIME);

	// 横向略柔和、纵向（顺流）波斜率略强，让日光与暖灯笼在水面拉出自然横向碎波倒影！
	vec2 slope = vec2((h_c - h_x) * 2.25, (h_c - h_z) * 2.95);
	vec3 wave_n = normalize(vec3(slope.x, slope.y, 1.0));
	NORMAL_MAP = wave_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;

	// 1. 视图空间水深重建
	float surface_dist = -VERTEX.z;
	float scene_dist_raw = linearize_scene_dist(SCREEN_UV, INV_PROJECTION_MATRIX);
	float depth_diff = max(scene_dist_raw - surface_dist, 0.0);

	// 2. 防渗边屏幕折射采样
	float refract_fade = smoothstep(0.03, 0.45, depth_diff);
	vec2 refr_uv = clamp(SCREEN_UV + slope * (refraction_strength * 0.55) * refract_fade, vec2(0.002), vec2(0.998));
	float scene_dist_refr = linearize_scene_dist(refr_uv, INV_PROJECTION_MATRIX);
	float refr_depth = scene_dist_refr - surface_dist;
	if (refr_depth <= 0.01) {
		refr_uv = SCREEN_UV;
		refr_depth = depth_diff;
	}
	vec3 underwater_col = texture(screen_texture, refr_uv).rgb;

	// 3. Beer-Lambert 水体深度吸收 + 顺流画意波纹层次
	float optical_depth = max(refr_depth, 0.0);
	float transmittance = clamp(exp(-optical_depth * absorption_rate), 0.05, 0.88);
	float water_t = clamp(optical_depth / depth_fade_distance, 0.0, 1.0);
	vec3 body_col = mix(shallow_color.rgb, deep_color.rgb, pow(water_t, 0.80));

	// 柔和多层流动水纹明暗 + 两尺度顺流（+Z）水流线（远看亦有灵动顺流纹理，保持温润江南水墨调性）
	float ripple_hi = smoothstep(0.46, 0.72, h_c);
	float flow_band = smoothstep(0.54, 0.78, grad_noise(vec2(xz.x * 1.35 + sin(xz.y * 0.22 - TIME * flow_speed * 1.2) * 0.20, xz.y * 0.42 - TIME * flow_speed * 2.4)));
	float flow_thread = smoothstep(0.62, 0.80, grad_noise(vec2(xz.x * 3.85 + 7.4, xz.y * 0.95 - TIME * flow_speed * 3.6)));
	float current_line = clamp(flow_band * 0.52 + flow_thread * 0.72, 0.0, 1.0);
	float current_weight = mix(0.28, 0.36, clamp((flow_speed - 0.24) / 0.34, 0.0, 1.0));
	vec3 streak_col = mix(shallow_color.rgb * 1.18, sky_tint.rgb * 0.72 + shallow_color.rgb * 0.55, flow_thread * 0.55) + vec3(0.015, 0.038, 0.036);
	body_col = mix(body_col * 0.90, body_col * 1.24 + vec3(0.012, 0.028, 0.028), ripple_hi * 0.58);
	body_col = mix(body_col, streak_col, current_line * current_weight);

	// 浅滩柔焦散光网
	float shallow_mask = (1.0 - smoothstep(0.08, 1.45, optical_depth)) * smoothstep(0.01, 0.12, optical_depth);
	float caust = caustics_pattern(xz, TIME) * shallow_mask * caustics_strength;
	vec3 transmitted_underwater = (underwater_col + sparkle_color.rgb * caust * 0.42) * mix(vec3(1.0), shallow_color.rgb * 1.85 + vec3(0.16), 1.0 - transmittance);

	// 4. 分层像素风岸线/水闸柱脚/船舷接触白沫 + 水际湿润压暗带 + 轻涌涟漪环
	float edge_flow = TIME * (0.20 + flow_speed * 1.75);
	vec2 q_xz = floor(xz * 8.0) / 8.0; // 轻度世界空间像素量化，贴合 HD-2D 像素质感
	float edge_noise = grad_noise(vec2(q_xz.x * 2.2 + TIME * (0.06 + flow_speed * 0.42), q_xz.y * 2.2 - edge_flow));
	float wet_rim = 1.0 - smoothstep(0.0, foam_distance * 1.35, depth_diff);
	float contact_core = 1.0 - smoothstep(0.02, foam_distance * (0.36 + edge_noise * 0.30), depth_diff);
	float contact_soft = 1.0 - smoothstep(0.06, foam_distance * 1.45, depth_diff);
	float ripple_ring = smoothstep(0.62, 0.90, sin(depth_diff * 18.0 - TIME * (1.45 + flow_speed * 2.6) + edge_noise * 4.5) * 0.5 + 0.5) * contact_soft;
	float foam_mask = clamp(contact_core * 0.82 * smoothstep(0.22, 0.66, edge_noise + 0.28) + ripple_ring * 0.36, 0.0, 0.84);

	// 5. 物理菲涅耳天光映色（计入碎波扰动，让水波侧面泛出柔和天光）
	vec3 perturbed_view_n = normalize(mix(NORMAL, normalize(NORMAL + vec3(slope.x, 0.0, slope.y) * 0.35), 0.5));
	float ndv = clamp(dot(perturbed_view_n, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 3.8);
	float sky_reflect_w = clamp(fresnel * 0.68, 0.0, 0.54);

	// 水际交界微压暗湿润阴影咬合（消除水面与石基/船壳的硬切感），再叠加青白接触泡沫
	vec3 surface_col = mix(body_col, sky_tint.rgb, sky_reflect_w * 0.62);
	surface_col *= mix(1.0, 0.78, wet_rim * (1.0 - foam_mask));
	surface_col = mix(surface_col, foam_color.rgb, foam_mask);

	float underwater_vis = transmittance * (1.0 - foam_mask * 0.88) * (1.0 - sky_reflect_w * 0.62);

	// 6. 聚拢温润的顺流（+Z）碎金鳞波高光（收紧阈值去零散白点，形成自然流动光带）
	float glint_t1 = TIME * (0.28 + flow_speed * 2.15);
	float glint_t2 = TIME * (0.20 + flow_speed * 1.65);
	float g1 = grad_noise(vec2(xz.x * 3.8, xz.y * 1.85 - glint_t1));
	float g2 = grad_noise(vec2(xz.x * 5.6 + TIME * (0.08 + flow_speed * 0.65), xz.y * 2.55 - glint_t2) + vec2(15.2, 9.8));
	float glint = smoothstep(0.67, 0.86, g1 * g2 * 1.56) * smoothstep(0.52, 0.78, h_c);
	vec3 glint_emit = sparkle_color.rgb * glint * sparkle_strength * 0.95;

	ALBEDO = surface_col * (1.0 - underwater_vis * 0.78);
	EMISSION = transmitted_underwater * underwater_vis + sky_tint.rgb * sky_reflect_w * 0.08 + glint_emit;
	// 细腻清晰的高光配合四尺度碎波法线 -> 日光与暖灯笼拉出灵动波纹倒影而非圆球/塑料白膜！
	ROUGHNESS = mix(0.16, 0.52, foam_mask);
	SPECULAR = mix(0.36, 0.08, foam_mask);
	METALLIC = 0.0;
	ALPHA = 1.0;
}
