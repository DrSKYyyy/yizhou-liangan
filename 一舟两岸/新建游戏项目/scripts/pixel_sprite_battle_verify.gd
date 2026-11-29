extends Node3D
## 非破坏性同屏核验场景：实例化正式主战场 yongchang_battle_map.tscn，
## 同屏摆放汤和正式 64×64 8 向像素精灵全部 6 套动作（idle/run/jump/attack/hurt/death），自动截取全景与特写。

@onready var _battle_map: Node3D = $YongchangBattleMap


func _ready() -> void:
	if "--capture-pixel-verify" in OS.get_cmdline_user_args():
		call_deferred("_run_verify_capture")


func _run_verify_capture() -> void:
	if _battle_map and _battle_map.has_method("set_tanghe_control_mode"):
		_battle_map.call("set_tanghe_control_mode", false)

	var hud := _battle_map.get_node_or_null("DebugHUD")
	if hud:
		hud.visible = false

	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	var shots := [
		{
			"mood": 0,
			"target": Vector3(0.0, 0.8, -1.8),
			"yaw": 0.0, "pitch": 36.0, "dist": 59.5, "fov": 31.0,
			"file": "tanghe_verify_01_主战场全景.png",
		},
		{
			"mood": 0,
			"target": Vector3(-8.4, 0.9, 10.2),
			"yaw": 8.0, "pitch": 30.0, "dist": 12.2, "fov": 30.0,
			"file": "tanghe_verify_02_六动作同屏特写_午后.png",
		},
		{
			"mood": 1,
			"target": Vector3(-8.4, 0.9, 10.2),
			"yaw": 8.0, "pitch": 30.0, "dist": 12.2, "fov": 30.0,
			"file": "tanghe_verify_03_六动作同屏特写_暮色.png",
		},
		{
			"mood": 2,
			"target": Vector3(-8.4, 0.9, 10.2),
			"yaw": 8.0, "pitch": 30.0, "dist": 12.2, "fov": 30.0,
			"file": "tanghe_verify_04_六动作同屏特写_寒夜灯火.png",
		},
	]

	var cam := _battle_map.get_node_or_null("BattleCamera") as Camera3D
	for s in shots:
		_battle_map.set("mood_index", s["mood"])
		if cam:
			var yaw := deg_to_rad(float(s["yaw"]))
			var pitch := deg_to_rad(float(s["pitch"]))
			var dist := float(s["dist"])
			var horiz := dist * cos(pitch)
			var offset := Vector3(sin(yaw) * horiz, dist * sin(pitch), cos(yaw) * horiz)
			cam.fov = float(s["fov"])
			cam.position = (s["target"] as Vector3) + offset
			cam.look_at(s["target"] as Vector3, Vector3.UP)
			var attrs := cam.attributes as CameraAttributesPractical
			if attrs:
				attrs.dof_blur_far_enabled = true
				attrs.dof_blur_near_enabled = true
				attrs.dof_blur_far_distance = dist * 1.18
				attrs.dof_blur_far_transition = maxf(dist * 0.42, 5.0)
				attrs.dof_blur_near_distance = maxf(dist * 0.78, 1.8)
				attrs.dof_blur_near_transition = maxf(dist * 0.28, 3.0)
				attrs.dof_blur_amount = clampf(0.115 + (22.0 / maxf(dist, 12.0)) * 0.022, 0.11, 0.145)
		for _f in range(12):
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var save_path := out_dir.path_join(s["file"])
		img.save_png(save_path)
		print("[TANGHE_VERIFY_SHOT] ", save_path)

	get_tree().quit(0)
