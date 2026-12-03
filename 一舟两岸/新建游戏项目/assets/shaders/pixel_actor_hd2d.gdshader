shader_type spatial;
// 《一舟两岸》HD-2D 像素人物专用受光着色器
// 解决 Sprite3D 默认 shaded 在暮色/寒夜建筑阴影下发黑成剪影、正午强光下过曝发白的问题；
// 同时完整保留 Y 轴广告牌、最近邻无损像素、Alpha 裁切投射真实 3D 阴影，以及吃太阳/灯笼实时动态光色。

render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_disabled;

uniform sampler2D sprite_texture : source_color, filter_nearest, repeat_disable;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
uniform float shadow_floor : hint_range(0.0, 0.5) = 0.22;
uniform float direct_light_scale : hint_range(0.2, 1.5) = 0.68;
uniform float lantern_boost : hint_range(0.5, 2.0) = 1.15;
uniform vec4 flash_color : source_color = vec4(0.58, 0.94, 1.0, 1.0);
uniform float flash_strength : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	// Y 轴固定广告牌（与 Sprite3D billboard = FIXED_Y 一致，同时保留节点 scale 以支持弹性挤压/拉伸，法线保持单位长度防受光闪烁）
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	vec3 cam_right = normalize(cross(vec3(0.0, 1.0, 0.0), MAIN_CAM_INV_VIEW_MATRIX[2].xyz));
	vec3 cam_fwd = normalize(cross(MAIN_CAM_INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0)));
	mat4 unit_mv = VIEW_MATRIX * mat4(
		vec4(cam_right, 0.0),
		vec4(0.0, 1.0, 0.0, 0.0),
		vec4(cam_fwd, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(cam_right * sx, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(cam_fwd * sz, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_NORMAL_MATRIX = mat3(unit_mv);
}

void fragment() {
	vec4 tex = texture(sprite_texture, UV);
	vec3 base_rgb = mix(tex.rgb, flash_color.rgb, flash_strength);
	ALBEDO = base_rgb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	// 保底可读性微提亮：避免人物躲进堡墙/敞亭阴影或寒夜时黑成一团；无敌闪避时叠加青白辉光
	EMISSION = base_rgb * (shadow_floor + flash_strength * 0.95);
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
}

void light() {
	// 半兰伯特柔化受光：平面立牌不再因法线背对低角度夕阳而突然变黑
	float ndl = clamp(dot(NORMAL, LIGHT) * 0.5 + 0.5, 0.25, 1.0);
	float atten = max(ATTENUATION, 0.12);
	float boost = LIGHT_IS_DIRECTIONAL ? direct_light_scale : lantern_boost;
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ndl * atten * boost / PI;
}
