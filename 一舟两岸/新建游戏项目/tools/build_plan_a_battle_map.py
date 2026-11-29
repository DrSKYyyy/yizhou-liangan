#!/usr/bin/env python3
"""
《一舟两岸》方案 A 永昌堡主战场地图生成器（10×14 扩容版 + 初始船横向入河版）
生成标准 Godot 4.7 .tscn 场景（所有建筑/驳岸/堡墙/港湾/石墩/渡船均直接实例化 res://scenes/placeables/**/*.tscn），
确保在 Godot 编辑器中所见即所得可点选、拖拽与调参，并完整保留热文件红线节点。
"""
import math
import zlib
from pathlib import Path

SCENE_PATH = Path(r"f:\比赛\一舟两岸\新建游戏项目\scenes\yongchang_battle_map.tscn")

CELL = 2.5
GRID_COLS = 10
GRID_ROWS = 14
ORIGIN_X = -12.5
ORIGIN_Z = -17.5
WATER_Y = 0.0
DECK_Y = 0.48
PIER_TOP_Y = 0.56
BANK_Y = 1.15


def uid(key: str) -> int:
    return (zlib.crc32(key.encode("utf-8")) & 0x7FFFFFFF) or 1


def xform_rot_y(deg: float, x: float, y: float, z: float, sx: float = 1.0, sy: float = 1.0, sz: float = 1.0) -> str:
    rad = math.radians(deg)
    c = math.cos(rad)
    s = math.sin(rad)
    # Basis columns: X=(c,0,-s)*sx, Y=(0,1,0)*sy, Z=(s,0,c)*sz
    # Godot Transform3D row-major: xx, xy, xz, yx, yy, yz, zx, zy, zz, ox, oy, oz
    xx = c * sx
    xz = s * sz
    zx = -s * sx
    zz = c * sz
    vals = [xx, 0.0, xz, 0.0, sy, 0.0, zx, 0.0, zz, x, y, z]
    fmt = [f"{0.0 if abs(v) < 1e-6 else round(v, 5):g}" for v in vals]
    return f"Transform3D({', '.join(fmt)})"


def xform_scale(sx: float, sy: float, sz: float, x: float, y: float, z: float) -> str:
    vals = [sx, 0.0, 0.0, 0.0, sy, 0.0, 0.0, 0.0, sz, x, y, z]
    fmt = [f"{0.0 if abs(v) < 1e-6 else round(v, 5):g}" for v in vals]
    return f"Transform3D({', '.join(fmt)})"


def node_header(name: str, parent: str, ntype: str = None, inst: str = None) -> str:
    u = uid(f"{parent}/{name}")
    parts = [f'name="{name}"']
    if ntype:
        parts.append(f'type="{ntype}"')
    parts.append(f'parent="{parent}"')
    parts.append(f"unique_id={u}")
    if inst:
        parts.append(f'instance=ExtResource("{inst}")')
    return f"[node {' '.join(parts)}]"


def add_inst(lines: list, name: str, parent: str, inst: str, tf: str, extra: list = None):
    lines.append("")
    lines.append(node_header(name, parent, inst=inst))
    lines.append(f"transform = {tf}")
    if extra:
        lines.extend(extra)


def add_node(lines: list, name: str, parent: str, ntype: str, tf: str = None, extra: list = None):
    lines.append("")
    lines.append(node_header(name, parent, ntype=ntype))
    if tf:
        lines.append(f"transform = {tf}")
    if extra:
        lines.extend(extra)


def add_lantern(lines: list, name: str, parent: str, x: float, y: float, z: float, rot_y: float = 0.0, shadow: bool = False):
    lp = f"{parent}/{name}"
    add_node(lines, name, parent, "Node3D", xform_rot_y(rot_y, x, y, z))
    add_node(lines, "Post", lp, "MeshInstance3D", xform_rot_y(0, 0, 1.15, 0), [
        'material_override = ExtResource("mat_lantern_wood")',
        'mesh = SubResource("BoxMesh_lantern_post")',
    ])
    add_node(lines, "Arm", lp, "MeshInstance3D", xform_rot_y(0, 0.24, 2.22, 0), [
        'material_override = ExtResource("mat_lantern_wood")',
        'mesh = SubResource("BoxMesh_lantern_arm")',
    ])
    add_node(lines, "CapTop", lp, "MeshInstance3D", xform_rot_y(0, 0.46, 2.02, 0), [
        'material_override = ExtResource("mat_lantern_wood")',
        "cast_shadow = 0",
        'mesh = SubResource("BoxMesh_lantern_cap")',
    ])
    add_node(lines, "CapBot", lp, "MeshInstance3D", xform_rot_y(0, 0.46, 1.58, 0), [
        'material_override = ExtResource("mat_lantern_wood")',
        "cast_shadow = 0",
        'mesh = SubResource("BoxMesh_lantern_cap")',
    ])
    add_node(lines, "LanternCore", lp, "MeshInstance3D", xform_rot_y(0, 0.46, 1.80, 0), [
        'material_override = ExtResource("mat_lantern_glow")',
        "cast_shadow = 0",
        'mesh = SubResource("BoxMesh_lantern_core")',
    ])
    extra = [
        "light_color = Color(1, 0.64, 0.26, 1)",
        "light_energy = 1.15",
        "omni_range = 11.5",
        "omni_attenuation = 1.25",
    ]
    if shadow:
        extra.insert(2, "shadow_enabled = true")
        extra.insert(3, "shadow_bias = 0.08")
    add_node(lines, "LanternLight", lp, "OmniLight3D", xform_rot_y(0, 0.46, 1.76, 0), extra)


def add_embankment_line_z(lines: list, prefix: str, parent: str, x: float, z_start: float, z_end: float, face_east: bool):
    """沿 Z 轴铺设精确驳岸（支持任意 2.5m 整数倍长度），face_east=True 为西岸临东水，False 为东岸临西水。"""
    idx = 0
    cur = z_start
    while cur < z_end - 0.05:
        rem = round(z_end - cur, 4)
        idx += 1
        y_off = -0.008 if (idx % 2 == 0) else -0.004
        if rem >= 4.95:
            if face_east:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(-90, x, y_off, cur))
            else:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(90, x, y_off, cur + 5.0))
            cur += 5.0
        else:
            for sub in range(2):
                sz = cur + sub * 1.25
                if face_east:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_r", xform_rot_y(-90, x, y_off - 0.004, sz))
                else:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_l", xform_rot_y(90, x, y_off - 0.004, sz + 1.25))
            cur += 2.5


def add_embankment_line_x(lines: list, prefix: str, parent: str, x_start: float, x_end: float, z: float, face_south: bool):
    """沿 X 轴铺设精确驳岸（支持任意 2.5m 整数倍长度），face_south=True 为港湾北壁临南水，False 为港湾南壁临北水。"""
    idx = 0
    cur = x_start
    while cur < x_end - 0.05:
        rem = round(x_end - cur, 4)
        idx += 1
        y_off = -0.006 if (idx % 2 == 0) else -0.003
        if rem >= 4.95:
            if face_south:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(180, cur + 5.0, y_off, z))
            else:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(0, cur, y_off, z))
            cur += 5.0
        else:
            for sub in range(2):
                sx = cur + sub * 1.25
                if face_south:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_l", xform_rot_y(180, sx + 1.25, y_off - 0.004, z))
                else:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_r", xform_rot_y(0, sx, y_off - 0.004, z))
            cur += 2.5


def build_scene() -> str:
    lines: list[str] = []

    # ─── Header & ExtResources (100% 复用既有 placeables/*.tscn 与材质) ───
    lines.append('[gd_scene format=3 uid="uid://26wmxe32peie"]')
    lines.append("")
    ext_res = [
        ('PackedScene', None, 'res://scenes/actors/training_dummy.tscn', 'actor_dummy'),
        ('PackedScene', None, 'res://scenes/actors/tanghe_pixel_actor.tscn', 'actor_tanghe'),
        ('CameraAttributesPractical', None, 'res://assets/materials/battle_camera_attributes.tres', 'cam_attr'),
        ('Environment', 'uid://c8j6lqjm8ky68', 'res://assets/materials/battle_hd2d_environment.tres', 'env_battle'),
        ('Material', 'uid://c4aeluc1xmnqu', 'res://assets/materials/battle_construction_stone.tres', 'mat_const_stone'),
        ('Material', None, 'res://assets/materials/battle_distant_roof.tres', 'mat_dist_roof'),
        ('Material', None, 'res://assets/materials/battle_distant_wall.tres', 'mat_dist_wall'),
        ('Material', None, 'res://assets/materials/battle_god_rays.tres', 'mat_god_rays'),
        ('Material', None, 'res://assets/materials/battle_grid_line.tres', 'mat_grid'),
        ('Material', 'uid://qkp85gtoyhkh', 'res://assets/materials/ground_foundation.tres', 'mat_ground'),
        ('Material', 'uid://b63mkub1qphl3', 'res://assets/materials/battle_lantern_glow.tres', 'mat_lantern_glow'),
        ('Material', None, 'res://assets/materials/lantern_wood.tres', 'mat_lantern_wood'),
        ('Material', None, 'res://assets/materials/battle_distant_mountain_far.tres', 'mat_mtn_far'),
        ('Material', None, 'res://assets/materials/battle_distant_mountain.tres', 'mat_mtn_near'),
        ('Material', None, 'res://assets/materials/battle_distant_plain.tres', 'mat_plain'),
        ('Material', None, 'res://assets/materials/battle_hd2d_post.tres', 'mat_post'),
        ('Material', None, 'res://assets/materials/riverbed_dark.tres', 'mat_riverbed'),
        ('Material', 'uid://crp6e238kiyq7', 'res://assets/materials/battle_scaffold_wood.tres', 'mat_scaffold'),
        ('Material', None, 'res://assets/materials/battle_water_hd2d.tres', 'mat_water'),
        ('PackedScene', None, 'res://scenes/placeables/fortress_wall/fort_bastion_4m.tscn', 'mdl_bastion_4m'),
        ('PackedScene', None, 'res://scenes/placeables/props/barricade_chevaux.tscn', 'mdl_chevaux'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_straight_4m.tscn', 'mdl_emb_4m'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_end_cap_l.tscn', 'mdl_emb_cap_l'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_end_cap_r.tscn', 'mdl_emb_cap_r'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_corner_outer.tscn', 'mdl_emb_outer'),
        ('PackedScene', None, 'res://scenes/placeables/props/fence_wood_2m.tscn', 'mdl_fence'),
        ('PackedScene', None, 'res://scenes/placeables/ferry/jiajing_ferry_astra.tscn', 'mdl_ferry'),
        ('PackedScene', None, 'res://scenes/placeables/paving/paving_tile_2x4m.tscn', 'mdl_pave_2x4'),
        ('PackedScene', None, 'res://scenes/placeables/paving/paving_tile_4x4m.tscn', 'mdl_pave_4x4'),
        ('PackedScene', None, 'res://scenes/placeables/buildings/safe_pavilion.tscn', 'mdl_pavilion'),
        ('PackedScene', None, 'res://scenes/placeables/pier/waterfront_pier_4m.tscn', 'mdl_pier_4m'),
        ('PackedScene', None, 'res://scenes/placeables/props/river_piling_cluster.tscn', 'mdl_piling'),
        ('PackedScene', None, 'res://scenes/placeables/props/wall_staircase.tscn', 'mdl_stair'),
        ('PackedScene', None, 'res://scenes/placeables/fortress_wall/fort_wall_straight_6m.tscn', 'mdl_wall_6m'),
        ('PackedScene', None, 'res://scenes/placeables/fortress_wall/fort_wall_corner.tscn', 'mdl_wall_corner'),
        ('PackedScene', None, 'res://scenes/placeables/watergate/yongchang_watergate.tscn', 'mdl_watergate'),
        ('PackedScene', None, 'res://scenes/placeables/props/watergate_winch.tscn', 'mdl_winch'),
        ('Script', 'uid://djeoi6u2v2bd5', 'res://scripts/yongchang_battle_map.gd', 'script_battle'),
        ('Texture2D', 'uid://cr07bd4jtr04', 'res://assets/sprites/placeholder_villager.png', 'spr_villager'),
        ('Texture2D', 'uid://b70t8nuck2osf', 'res://assets/materials/mote_soft_dot.tres', 'tex_mote'),
        ('PackedScene', None, 'res://scenes/vfx/impact_frame_overlay.tscn', 'vfx_impact_overlay'),
    ]
    for rtype, ruid, rpath, rid in ext_res:
        if ruid:
            lines.append(f'[ext_resource type="{rtype}" uid="{ruid}" path="{rpath}" id="{rid}"]')
        else:
            lines.append(f'[ext_resource type="{rtype}" path="{rpath}" id="{rid}"]')

    # ─── SubResources ───
    lines.append("""
[sub_resource type="BoxMesh" id="BoxMesh_unit"]

[sub_resource type="BoxMesh" id="BoxMesh_riverbed"]
size = Vector3(320, 0.3, 320)

[sub_resource type="BoxShape3D" id="BoxShape3D_riverbed"]
size = Vector3(320, 0.3, 320)

[sub_resource type="PlaneMesh" id="PlaneMesh_water"]
size = Vector2(320, 320)
subdivide_width = 160
subdivide_depth = 160

[sub_resource type="BoxMesh" id="BoxMesh_bank_main"]
size = Vector3(7.4, 1.76, 37.4)

[sub_resource type="BoxMesh" id="BoxMesh_bank_spur_n"]
size = Vector3(4.9, 1.76, 9.9)

[sub_resource type="BoxMesh" id="BoxMesh_bank_spur_mid"]
size = Vector3(4.9, 1.76, 7.4)

[sub_resource type="BoxMesh" id="BoxMesh_bank_spur_s"]
size = Vector3(4.9, 1.76, 4.9)

[sub_resource type="BoxMesh" id="BoxMesh_watergate_wing"]
size = Vector3(2.55, 2.25, 2.55)

[sub_resource type="BoxShape3D" id="BoxShape3D_watergate_wing"]
size = Vector3(2.55, 2.5, 2.55)

[sub_resource type="BoxMesh" id="BoxMesh_central_pier_base"]
size = Vector3(4.96, 1.24, 9.96)

[sub_resource type="BoxShape3D" id="BoxShape3D_central_pier"]
size = Vector3(5.0, 1.56, 10.0)

[sub_resource type="BoxShape3D" id="BoxShape3D_stone_stack"]
size = Vector3(2.0, 1.1, 1.8)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_defense_line"]
transparency = 1
shading_mode = 0
albedo_color = Color(0.96, 0.36, 0.22, 0.62)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_defense_buoy"]
albedo_color = Color(0.86, 0.28, 0.18, 1)
roughness = 0.65
emission_enabled = true
emission = Color(0.95, 0.44, 0.22, 1)
emission_energy_multiplier = 0.85

[sub_resource type="CylinderMesh" id="CylinderMesh_buoy"]
top_radius = 0.18
bottom_radius = 0.24
height = 0.42
radial_segments = 8

[sub_resource type="CylinderMesh" id="CylinderMesh_island"]
top_radius = 12.0
bottom_radius = 15.5
radial_segments = 9
rings = 1

[sub_resource type="CylinderMesh" id="CylinderMesh_mtn_cone"]
top_radius = 2.2
bottom_radius = 16.0
height = 20.0
radial_segments = 7
rings = 2

[sub_resource type="PrismMesh" id="PrismMesh_roof"]
size = Vector3(5.2, 1.6, 3.6)

[sub_resource type="QuadMesh" id="QuadMesh_godray"]
size = Vector2(9, 15)

[sub_resource type="ParticleProcessMaterial" id="ParticleProcessMaterial_motes"]
emission_shape = 3
emission_box_extents = Vector3(26, 4.5, 22)
direction = Vector3(0.3, 0.4, 0.15)
spread = 35.0
initial_velocity_min = 0.1
initial_velocity_max = 0.28
gravity = Vector3(0, 0.025, 0)
scale_min = 0.55
scale_max = 1.15

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_mote"]
transparency = 1
blend_mode = 1
shading_mode = 0
albedo_color = Color(1, 0.92, 0.68, 1)
albedo_texture = ExtResource("tex_mote")
billboard_mode = 3
particles_anim_h_frames = 1
particles_anim_v_frames = 1
particles_anim_loop = false

[sub_resource type="QuadMesh" id="QuadMesh_mote"]
material = SubResource("StandardMaterial3D_mote")
size = Vector2(0.1, 0.1)

[sub_resource type="BoxMesh" id="BoxMesh_wall_bracket"]
size = Vector3(0.14, 0.85, 0.16)

[sub_resource type="BoxMesh" id="BoxMesh_lantern_arm"]
size = Vector3(0.56, 0.11, 0.11)

[sub_resource type="BoxMesh" id="BoxMesh_lantern_cap"]
size = Vector3(0.28, 0.08, 0.28)

[sub_resource type="BoxMesh" id="BoxMesh_lantern_core"]
size = Vector3(0.22, 0.36, 0.22)

[sub_resource type="BoxMesh" id="BoxMesh_lantern_post"]
size = Vector3(0.14, 2.3, 0.14)

[sub_resource type="StyleBoxFlat" id="StyleBoxFlat_hud"]
content_margin_left = 12.0
content_margin_top = 8.0
content_margin_right = 12.0
content_margin_bottom = 8.0
bg_color = Color(0.06, 0.09, 0.12, 0.76)
border_width_left = 1
border_width_top = 1
border_width_right = 1
border_width_bottom = 1
border_color = Color(0.75, 0.7, 0.56, 0.45)
corner_radius_top_left = 4
corner_radius_top_right = 4
corner_radius_bottom_right = 4
corner_radius_bottom_left = 4""")

    # ─── Root & Environment & Lighting & Camera ───
    lines.append("""
[node name="YongchangBattleMap" type="Node3D" unique_id=381042254]
script = ExtResource("script_battle")

[node name="HD2DWorldEnvironment" type="WorldEnvironment" parent="." unique_id=238240858]
environment = ExtResource("env_battle")

[node name="Lighting" type="Node3D" parent="." unique_id=862872321]

[node name="WarmSunLight" type="DirectionalLight3D" parent="Lighting" unique_id=760017989]
transform = Transform3D(0.766043, 0.37782186, -0.52002764, 0, 0.80901873, 0.587787, 0.6427864, -0.45027056, 0.61974484, 0, 0, 0)
light_color = Color(1, 0.91, 0.75, 1)
light_energy = 2.38
shadow_enabled = true
shadow_bias = 0.035
shadow_normal_bias = 1.15
shadow_blur = 1.7
directional_shadow_blend_splits = true
directional_shadow_max_distance = 145.0

[node name="SkyFillLight" type="DirectionalLight3D" parent="Lighting" unique_id=124845]
transform = Transform3D(-0.70711, -0.37471, 0.59966, 0, 0.84805, 0.52992, -0.70711, 0.37471, -0.59966, 0, 0, 0)
light_color = Color(0.62, 0.76, 0.92, 1)
light_energy = 0.34

[node name="BattleCamera" type="Camera3D" parent="." unique_id=1958298559]
transform = Transform3D(1, 0, 0, 0, 0.71934, 0.69466, 0, -0.69466, 0.71934, 0, 57.46, 56.99)
attributes = ExtResource("cam_attr")
current = true
fov = 32.0
near = 0.5
far = 420.0""")

    # ─── GameplayInterface (方案 A 10×14 扩容版完整坐标系与查询锚点) ───
    add_node(lines, "GameplayInterface", ".", "Node3D")
    add_node(lines, "RiverGridConfig", "GameplayInterface", "Marker3D", xform_rot_y(0, ORIGIN_X, 0, ORIGIN_Z), [
        "metadata/layout_plan = \"A\"",
        "metadata/cell_size = 2.5",
        f"metadata/cols = {GRID_COLS}",
        f"metadata/rows = {GRID_ROWS}",
        "metadata/upstream_rows = PackedInt32Array(-3, -2)",
        "metadata/watergate_row = -1",
        "metadata/watergate_cols = PackedInt32Array(3, 4, 5, 6)",
        "metadata/central_pier_cols = PackedInt32Array(4, 5)",
        "metadata/central_pier_rows = PackedInt32Array(4, 5, 6, 7)",
        "metadata/defense_line_z = 17.5",
        "metadata/water_y = 0.0",
        "metadata/deck_y = 0.48",
        "metadata/pier_top_y = 0.56",
        "metadata/bank_y = 1.15",
        "metadata/flow_direction = Vector3(0, 0, 1)",
    ])

    # 上游刷怪缓冲水域锚点（北水闸以北 2 行，正对闸门 col 3..6）
    add_node(lines, "EnemySpawnPoints", "GameplayInterface", "Node3D")
    for col in (3, 4, 5, 6):
        wx = ORIGIN_X + (col + 0.5) * CELL
        wz = ORIGIN_Z + (-2.5) * CELL  # row -3 中心 (-23.75)
        add_node(lines, f"Spawn_Upstream_Col{col}", "GameplayInterface/EnemySpawnPoints", "Marker3D",
                 xform_rot_y(0, wx, 0, wz), [
                     f"metadata/grid_col = {col}",
                     "metadata/grid_row = -3",
                     "metadata/gated_by = \"NorthWatergate\"",
                 ])

    # 4 个内凹 2×3 港湾小本营锚点（完全不占主河道 col 0..9）
    add_node(lines, "HarborBases", "GameplayInterface", "Node3D")
    harbors = [
        ("Harbor_NW", -2, -1, 3, 5, -19.5, -6.25, "west"),
        ("Harbor_SW", -2, -1, 9, 11, -19.5, 8.75, "west"),
        ("Harbor_NE", 10, 11, 3, 5, 19.5, -6.25, "east"),
        ("Harbor_SE", 10, 11, 9, 11, 19.5, 8.75, "east"),
    ]
    for hname, c0, c1, r0, r1, dx, dz, side in harbors:
        cx = ORIGIN_X + ((c0 + c1) * 0.5 + 0.5) * CELL
        cz = ORIGIN_Z + ((r0 + r1) * 0.5 + 0.5) * CELL
        add_node(lines, hname, "GameplayInterface/HarborBases", "Marker3D", xform_rot_y(0, cx, 0, cz), [
            f"metadata/col_start = {c0}",
            f"metadata/col_end = {c1}",
            f"metadata/row_start = {r0}",
            f"metadata/row_end = {r1}",
            f"metadata/side = \"{side}\"",
            f"metadata/dispatch_pos = Vector3({dx:g}, {BANK_Y}, {dz:g})",
        ])

    # 北水闸控制锚点
    add_node(lines, "WatergateControl", "GameplayInterface", "Node3D")
    add_node(lines, "GateTrigger_NorthCenter", "GameplayInterface/WatergateControl", "Marker3D",
             xform_rot_y(0, 0.0, 0.0, -18.75), [
                 "metadata/blocked_cols = PackedInt32Array(3, 4, 5, 6)",
                 "metadata/grid_row = -1",
                 "metadata/linked_gate = \"NorthWatergate\"",
             ])
    add_node(lines, "WinchAnchor_NorthWest", "GameplayInterface/WatergateControl", "Marker3D",
             xform_rot_y(0, -15.5, BANK_Y, -16.0), [
                 "metadata/linked_gate = \"NorthWatergate\"",
             ])

    # 江心石墩与防线锚点
    add_node(lines, "HomeBaseAnchors", "GameplayInterface", "Node3D")
    add_node(lines, "CentralPier_Center", "GameplayInterface/HomeBaseAnchors", "Marker3D",
             xform_rot_y(0, 0.0, PIER_TOP_Y, -2.5), [
                 "metadata/col_start = 4",
                 "metadata/col_end = 5",
                 "metadata/row_start = 4",
                 "metadata/row_end = 7",
             ])
    add_node(lines, "TangHe_Spawn", "GameplayInterface/HomeBaseAnchors", "Marker3D",
             xform_rot_y(0, -15.0, BANK_Y, 15.0), [
                 "metadata/role = \"tanghe_spawn_sw_harbor\"",
             ])
    add_node(lines, "DownstreamDefenseLine", "GameplayInterface/HomeBaseAnchors", "Marker3D",
             xform_rot_y(0, 0.0, 0.0, 17.5), [
                 "metadata/exit_z = 17.5",
                 "metadata/exit_row = 14",
                 "metadata/defense_hp = 3",
             ])

    # 网格辅助线（覆盖主河道 10×14 + 上游 2 行 + 水闸 1 行 + 4 个 2×3 港湾）
    add_node(lines, "GridSubtleGuides", "GameplayInterface", "Node3D", extra=["visible = false"])
    # 主河道纵线 col 0..10 (Z: -25.0 .. +17.5, len=42.5, center=-3.75)
    for c in range(0, GRID_COLS + 1):
        gx = ORIGIN_X + c * CELL
        add_node(lines, f"GridColLine_{c}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                 xform_scale(0.06, 0.01, 42.5, gx, 0.04, -3.75), [
                     'material_override = ExtResource("mat_grid")',
                     "cast_shadow = 0",
                     'mesh = SubResource("BoxMesh_unit")',
                 ])
    # 主河道横线 row -3..14 (X: -12.5..+12.5, len=25.0)
    for r in range(-3, GRID_ROWS + 1):
        gz = ORIGIN_Z + r * CELL
        add_node(lines, f"GridRowLine_{r + 3}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                 xform_scale(25.0, 0.01, 0.06, 0.0, 0.04, gz), [
                     'material_override = ExtResource("mat_grid")',
                     "cast_shadow = 0",
                     'mesh = SubResource("BoxMesh_unit")',
                 ])
    # 4 个港湾网格线
    for hname, c0, c1, r0, r1, _, _, _ in harbors:
        x0 = ORIGIN_X + c0 * CELL
        x1 = ORIGIN_X + (c1 + 1) * CELL
        z0 = ORIGIN_Z + r0 * CELL
        z1 = ORIGIN_Z + (r1 + 1) * CELL
        for ci in range(c0, c1 + 2):
            gx = ORIGIN_X + ci * CELL
            add_node(lines, f"Grid_{hname}_C{ci}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                     xform_scale(0.06, 0.01, z1 - z0, gx, 0.04, (z0 + z1) * 0.5), [
                         'material_override = ExtResource("mat_grid")',
                         "cast_shadow = 0",
                         'mesh = SubResource("BoxMesh_unit")',
                     ])
        for ri in range(r0, r1 + 2):
            gz = ORIGIN_Z + ri * CELL
            add_node(lines, f"Grid_{hname}_R{ri}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                     xform_scale(x1 - x0, 0.01, 0.06, (x0 + x1) * 0.5, 0.04, gz), [
                         'material_override = ExtResource("mat_grid")',
                         "cast_shadow = 0",
                         'mesh = SubResource("BoxMesh_unit")',
                     ])

    # ─── Stage ───
    add_node(lines, "Stage", ".", "Node3D")

    # 1. WaterAndRiverbed (保留热文件红线 RiverBedBody + HD2DRiverWater)
    add_node(lines, "WaterAndRiverbed", "Stage", "Node3D")
    add_node(lines, "RiverBed", "Stage/WaterAndRiverbed", "MeshInstance3D", xform_rot_y(0, 0, -0.95, 0), [
        'material_override = ExtResource("mat_riverbed")',
        'mesh = SubResource("BoxMesh_riverbed")',
    ])
    add_node(lines, "RiverBedBody", "Stage/WaterAndRiverbed/RiverBed", "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "CollisionShape3D", "Stage/WaterAndRiverbed/RiverBed/RiverBedBody", "CollisionShape3D",
             extra=['shape = SubResource("BoxShape3D_riverbed")'])
    add_node(lines, "HD2DRiverWater", "Stage/WaterAndRiverbed", "MeshInstance3D", extra=[
        'material_override = ExtResource("mat_water")',
        "cast_shadow = 0",
        'mesh = SubResource("PlaneMesh_water")',
    ])

    # 2. NorthWallAndWatergate (正中 4 格宽北水闸 col 3..6 + 两侧翼墩严格封闭 col 0..2 / 7..9 + 左右收束堡墙)
    nw_p = "Stage/NorthWallAndWatergate"
    add_node(lines, "NorthWallAndWatergate", "Stage", "Node3D")
    # 居中北水闸：scale.x = 2.0 => 总宽 20m ([-10, +10])，门洞净宽 10m ([-5, +5] = 4 格 col 3..6！)
    add_inst(lines, "NorthWatergate", nw_p, "mdl_watergate", xform_rot_y(0, 0.0, 0.0, -18.75, sx=2.0, sy=1.0, sz=1.0))
    # 两侧水闸翼墩（严密封闭 col 0: [-12.5, -10.0] 与 col 9: [+10.0, +12.5] 的 row -1）
    add_node(lines, "WatergateWing_West", nw_p, "MeshInstance3D", xform_rot_y(0, -11.25, 0.28, -18.75), [
        'material_override = ExtResource("mat_const_stone")',
        'mesh = SubResource("BoxMesh_watergate_wing")',
    ])
    add_node(lines, "WatergateWing_East", nw_p, "MeshInstance3D", xform_rot_y(0, 11.25, 0.28, -18.75), [
        'material_override = ExtResource("mat_const_stone")',
        'mesh = SubResource("BoxMesh_watergate_wing")',
    ])
    add_node(lines, "WatergateWingColliders", nw_p, "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "WingCol_W", f"{nw_p}/WatergateWingColliders", "CollisionShape3D",
             xform_rot_y(0, -11.25, 0.4, -18.75), ['shape = SubResource("BoxShape3D_watergate_wing")'])
    add_node(lines, "WingCol_E", f"{nw_p}/WatergateWingColliders", "CollisionShape3D",
             xform_rot_y(0, 11.25, 0.4, -18.75), ['shape = SubResource("BoxShape3D_watergate_wing")'])
    # 北西收束堡墙（从西转角 X=-24.0 衔接到水闸西墩 X=-10.0）
    add_inst(lines, "NorthWestCorner", nw_p, "mdl_wall_corner", xform_rot_y(90, -24.0, BANK_Y, -16.25))
    add_inst(lines, "NorthWall_West_1", nw_p, "mdl_wall_6m", xform_rot_y(0, -22.5, BANK_Y, -18.75))
    add_inst(lines, "NorthWall_West_2", nw_p, "mdl_wall_6m", xform_rot_y(0, -17.5, BANK_Y, -18.75))
    add_inst(lines, "NorthWall_West_Bastion", nw_p, "mdl_bastion_4m", xform_rot_y(0, -13.8, BANK_Y, -18.75))
    # 北东收束堡墙（从水闸东墩 X=+10.0 衔接到东转角 X=+24.0）
    add_inst(lines, "NorthWall_East_Bastion", nw_p, "mdl_bastion_4m", xform_rot_y(0, 9.8, BANK_Y, -18.75))
    add_inst(lines, "NorthWall_East_1", nw_p, "mdl_wall_6m", xform_rot_y(0, 12.5, BANK_Y, -18.75))
    add_inst(lines, "NorthWall_East_2", nw_p, "mdl_wall_6m", xform_rot_y(0, 16.5, BANK_Y, -18.75))
    add_inst(lines, "NorthEastCorner", nw_p, "mdl_wall_corner", xform_rot_y(0, 21.5, BANK_Y, -18.75))
    # 上游闸前导流护桩（位于闸门两侧墩外，不阻挡 col 3..6 通道）
    add_node(lines, "UpstreamGuidePilings", nw_p, "Node3D")
    for pname, px, pz, rot in [
        ("GuidePiling_NW1", -5.45, -20.6, 15),
        ("GuidePiling_NW2", -5.45, -23.0, 58),
        ("GuidePiling_NE1", 5.45, -20.6, -22),
        ("GuidePiling_NE2", 5.45, -23.0, 40),
    ]:
        add_inst(lines, pname, f"{nw_p}/UpstreamGuidePilings", "mdl_piling", xform_rot_y(rot, px, 0.0, pz))

    # 3. WestBankAndFortress (西岸 X=-12.5 + 西北/西南两个内凹 2×3 港湾小本营 + 完整西堡墙 X=-24.0)
    wb_p = "Stage/WestBankAndFortress"
    add_node(lines, "WestBankAndFortress", "Stage", "Node3D")
    w_emb = f"{wb_p}/EmbankmentsAndPiers"
    add_node(lines, "EmbankmentsAndPiers", wb_p, "Node3D")
    # 主河道西岸驳岸（在港湾口处断开：NW Z=-10..-2.5，SW Z=+5.0..+12.5）
    add_embankment_line_z(lines, "WestMain_N", w_emb, -12.5, -20.0, -10.0, face_east=True)
    add_embankment_line_z(lines, "WestMain_Mid", w_emb, -12.5, -2.5, 5.0, face_east=True)
    add_embankment_line_z(lines, "WestMain_S", w_emb, -12.5, 12.5, 17.5, face_east=True)
    # 西北港湾 (X: -17.5..-12.5, Z: -10.0..-2.5) 三面内壁 + 后壁内嵌河埠石阶
    add_embankment_line_x(lines, "WestHarborNW_NorthWall", w_emb, -17.5, -12.5, -10.0, face_south=True)
    add_embankment_line_x(lines, "WestHarborNW_SouthWall", w_emb, -17.5, -12.5, -2.5, face_south=False)
    add_embankment_line_z(lines, "WestHarborNW_BackN", w_emb, -17.5, -10.0, -7.5, face_east=True)
    add_inst(lines, "WestPier_HarborNW", w_emb, "mdl_pier_4m", xform_rot_y(-90, -18.75, 0.0, -5.0))
    # 西南港湾 (X: -17.5..-12.5, Z: +5.0..+12.5) 三面内壁 + 后壁内嵌河埠石阶
    add_embankment_line_x(lines, "WestHarborSW_NorthWall", w_emb, -17.5, -12.5, 5.0, face_south=True)
    add_embankment_line_x(lines, "WestHarborSW_SouthWall", w_emb, -17.5, -12.5, 12.5, face_south=False)
    add_embankment_line_z(lines, "WestHarborSW_BackN", w_emb, -17.5, 5.0, 7.5, face_east=True)
    add_inst(lines, "WestPier_HarborSW", w_emb, "mdl_pier_4m", xform_rot_y(-90, -18.75, 0.0, 10.0))
    # 西岸外侧/北侧/南侧收边驳岸
    add_embankment_line_z(lines, "WestOuter_Line", w_emb, -25.0, -20.0, 17.5, face_east=False)
    add_embankment_line_x(lines, "WestNorth_Edge", w_emb, -25.0, -12.5, -20.0, face_south=False)
    add_embankment_line_x(lines, "WestSouth_Edge", w_emb, -25.0, -12.5, 17.5, face_south=True)

    # 西岸青石板铺装与地基（严格避开 2 个港湾水面 X=-17.5..-12.5）
    w_pave = f"{wb_p}/PavingAndFoundation"
    add_node(lines, "PavingAndFoundation", wb_p, "Node3D")
    # 后排通长岸台 X in [-25.0, -17.5], Z in [-20.0, +17.5] (首段 2.5m + 7 段 5.0m = 37.5m)
    add_inst(lines, "WestPave_BackW_N0", w_pave, "mdl_pave_2x4", xform_rot_y(-90, -25.0, BANK_Y + 0.005, -20.0))
    add_inst(lines, "WestPave_BackE_N0", w_pave, "mdl_pave_2x4", xform_rot_y(-90, -20.0, BANK_Y + 0.003, -20.0))
    for zi, z_top in enumerate([-12.5, -7.5, -2.5, 2.5, 7.5, 12.5, 17.5]):
        dy = 0.006 if (zi % 2 == 0) else 0.002
        add_inst(lines, f"WestPave_BackW_{zi}", w_pave, "mdl_pave_4x4", xform_rot_y(0, -25.0, BANK_Y + dy, z_top))
        in_pier = (z_top in (-2.5, 12.5))
        if not in_pier:
            add_inst(lines, f"WestPave_BackE_{zi}", w_pave, "mdl_pave_2x4", xform_rot_y(0, -20.0, BANK_Y + dy - 0.002, z_top))
    # 港湾之间的伸出岸台（X: -17.5..-12.5）
    # 北段 Z: -20.0..-10.0 (长 10.0m)
    add_inst(lines, "WestSpurPave_N1", w_pave, "mdl_pave_4x4", xform_rot_y(0, -17.5, BANK_Y + 0.004, -15.0))
    add_inst(lines, "WestSpurPave_N2", w_pave, "mdl_pave_4x4", xform_rot_y(0, -17.5, BANK_Y + 0.002, -10.0))
    # 中段隔堤 Z: -2.5..+5.0 (长 7.5m)
    add_inst(lines, "WestSpurPave_Mid1", w_pave, "mdl_pave_4x4", xform_rot_y(0, -17.5, BANK_Y + 0.004, 2.5))
    add_inst(lines, "WestSpurPave_Mid2", w_pave, "mdl_pave_2x4", xform_rot_y(-90, -17.5, BANK_Y + 0.002, 2.5))
    # 南段收口 Z: +12.5..+17.5 (长 5.0m)
    add_inst(lines, "WestSpurPave_S", w_pave, "mdl_pave_4x4", xform_rot_y(0, -17.5, BANK_Y + 0.004, 17.5))
    # 西岸实心地基
    add_node(lines, "WestFoundation_Main", w_pave, "MeshInstance3D", xform_rot_y(0, -21.3, 0.08, -1.25), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_main")',
    ])
    add_node(lines, "WestFoundation_SpurN", w_pave, "MeshInstance3D", xform_rot_y(0, -15.0, 0.08, -15.0), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_n")',
    ])
    add_node(lines, "WestFoundation_SpurMid", w_pave, "MeshInstance3D", xform_rot_y(0, -15.0, 0.08, 1.25), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_mid")',
    ])
    add_node(lines, "WestFoundation_SpurS", w_pave, "MeshInstance3D", xform_rot_y(0, -15.0, 0.08, 15.0), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_s")',
    ])

    # 西堡墙完全围合 (X = -24.0, Z = -16.25..+17.5)
    w_wall = f"{wb_p}/FortressWallAndBastions"
    add_node(lines, "FortressWallAndBastions", wb_p, "Node3D")
    add_inst(lines, "WestWall_01", w_wall, "mdl_wall_6m", xform_rot_y(90, -24.0, BANK_Y, -8.75))
    add_inst(lines, "WestBastion_Mid", w_wall, "mdl_bastion_4m", xform_rot_y(90, -24.0, BANK_Y, -3.75))
    add_inst(lines, "WestWall_02", w_wall, "mdl_wall_6m", xform_rot_y(90, -24.0, BANK_Y, 3.75))
    add_inst(lines, "WestBastion_Mid2", w_wall, "mdl_bastion_4m", xform_rot_y(90, -24.0, BANK_Y, 8.75))
    add_inst(lines, "WestWall_03", w_wall, "mdl_wall_6m", xform_rot_y(90, -24.0, BANK_Y, 15.0))
    add_inst(lines, "WestBastion_S", w_wall, "mdl_bastion_4m", xform_rot_y(90, -24.0, BANK_Y, 17.5))

    # 西岸两座港湾小本营兵站敞亭
    add_inst(lines, "HarborBasePavilion_NW", wb_p, "mdl_pavilion", xform_rot_y(0, -21.1, BANK_Y, -6.25))
    add_node(lines, "PavilionLanternLight", f"{wb_p}/HarborBasePavilion_NW", "OmniLight3D", xform_rot_y(0, 0, 2.0, 0), [
        "light_color = Color(1, 0.66, 0.28, 1)", "light_energy = 1.15",
        "omni_range = 13.0", "omni_attenuation = 1.15",
    ])
    add_inst(lines, "HarborBasePavilion_SW", wb_p, "mdl_pavilion", xform_rot_y(0, -21.1, BANK_Y, 8.75))
    add_node(lines, "PavilionLanternLight", f"{wb_p}/HarborBasePavilion_SW", "OmniLight3D", xform_rot_y(0, 0, 2.0, 0), [
        "light_color = Color(1, 0.66, 0.28, 1)", "light_energy = 1.15",
        "shadow_enabled = true", "shadow_bias = 0.08",
        "omni_range = 13.5", "omni_attenuation = 1.15",
    ])

    # 4. EastBankAndFortress (东岸严格对称 + 东北/东南两个内凹 2×3 港湾小本营 + 完整东堡墙 X=+24.0)
    eb_p = "Stage/EastBankAndFortress"
    add_node(lines, "EastBankAndFortress", "Stage", "Node3D")
    e_emb = f"{eb_p}/EmbankmentsAndPiers"
    add_node(lines, "EmbankmentsAndPiers", eb_p, "Node3D")
    add_embankment_line_z(lines, "EastMain_N", e_emb, 12.5, -20.0, -10.0, face_east=False)
    add_embankment_line_z(lines, "EastMain_Mid", e_emb, 12.5, -2.5, 5.0, face_east=False)
    add_embankment_line_z(lines, "EastMain_S", e_emb, 12.5, 12.5, 17.5, face_east=False)
    # 东北港湾 (X: 12.5..17.5, Z: -10.0..-2.5)
    add_embankment_line_x(lines, "EastHarborNE_NorthWall", e_emb, 12.5, 17.5, -10.0, face_south=True)
    add_embankment_line_x(lines, "EastHarborNE_SouthWall", e_emb, 12.5, 17.5, -2.5, face_south=False)
    add_embankment_line_z(lines, "EastHarborNE_BackN", e_emb, 17.5, -10.0, -7.5, face_east=False)
    add_inst(lines, "EastPier_HarborNE", e_emb, "mdl_pier_4m", xform_rot_y(90, 18.75, 0.0, -5.0))
    # 东南港湾 (X: 12.5..17.5, Z: +5.0..+12.5)
    add_embankment_line_x(lines, "EastHarborSE_NorthWall", e_emb, 12.5, 17.5, 5.0, face_south=True)
    add_embankment_line_x(lines, "EastHarborSE_SouthWall", e_emb, 12.5, 17.5, 12.5, face_south=False)
    add_embankment_line_z(lines, "EastHarborSE_BackN", e_emb, 17.5, 5.0, 7.5, face_east=False)
    add_inst(lines, "EastPier_HarborSE", e_emb, "mdl_pier_4m", xform_rot_y(90, 18.75, 0.0, 10.0))
    # 东岸外侧/北侧/南侧收边驳岸
    add_embankment_line_z(lines, "EastOuter_Line", e_emb, 25.0, -20.0, 17.5, face_east=True)
    add_embankment_line_x(lines, "EastNorth_Edge", e_emb, 12.5, 25.0, -20.0, face_south=False)
    add_embankment_line_x(lines, "EastSouth_Edge", e_emb, 12.5, 25.0, 17.5, face_south=True)

    # 东岸青石板铺装与地基
    e_pave = f"{eb_p}/PavingAndFoundation"
    add_node(lines, "PavingAndFoundation", eb_p, "Node3D")
    add_inst(lines, "EastPave_BackW_N0", e_pave, "mdl_pave_2x4", xform_rot_y(-90, 17.5, BANK_Y + 0.003, -20.0))
    add_inst(lines, "EastPave_BackE_N0", e_pave, "mdl_pave_2x4", xform_rot_y(-90, 20.0, BANK_Y + 0.005, -20.0))
    for zi, z_top in enumerate([-12.5, -7.5, -2.5, 2.5, 7.5, 12.5, 17.5]):
        dy = 0.006 if (zi % 2 == 0) else 0.002
        in_pier = (z_top in (-2.5, 12.5))
        if not in_pier:
            add_inst(lines, f"EastPave_BackW_{zi}", e_pave, "mdl_pave_2x4", xform_rot_y(0, 17.5, BANK_Y + dy - 0.002, z_top))
        add_inst(lines, f"EastPave_BackE_{zi}", e_pave, "mdl_pave_4x4", xform_rot_y(0, 20.0, BANK_Y + dy, z_top))
    add_inst(lines, "EastSpurPave_N1", e_pave, "mdl_pave_4x4", xform_rot_y(0, 12.5, BANK_Y + 0.004, -15.0))
    add_inst(lines, "EastSpurPave_N2", e_pave, "mdl_pave_4x4", xform_rot_y(0, 12.5, BANK_Y + 0.002, -10.0))
    add_inst(lines, "EastSpurPave_Mid1", e_pave, "mdl_pave_4x4", xform_rot_y(0, 12.5, BANK_Y + 0.004, 2.5))
    add_inst(lines, "EastSpurPave_Mid2", e_pave, "mdl_pave_2x4", xform_rot_y(-90, 12.5, BANK_Y + 0.002, 2.5))
    add_inst(lines, "EastSpurPave_S", e_pave, "mdl_pave_4x4", xform_rot_y(0, 12.5, BANK_Y + 0.004, 17.5))
    add_node(lines, "EastFoundation_Main", e_pave, "MeshInstance3D", xform_rot_y(0, 21.3, 0.08, -1.25), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_main")',
    ])
    add_node(lines, "EastFoundation_SpurN", e_pave, "MeshInstance3D", xform_rot_y(0, 15.0, 0.08, -15.0), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_n")',
    ])
    add_node(lines, "EastFoundation_SpurMid", e_pave, "MeshInstance3D", xform_rot_y(0, 15.0, 0.08, 1.25), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_mid")',
    ])
    add_node(lines, "EastFoundation_SpurS", e_pave, "MeshInstance3D", xform_rot_y(0, 15.0, 0.08, 15.0), [
        'material_override = ExtResource("mat_ground")',
        'mesh = SubResource("BoxMesh_bank_spur_s")',
    ])

    # 东堡墙完全围合 (X = +24.0, Z = -16.25..+17.5)
    e_wall = f"{eb_p}/FortressWallAndBastions"
    add_node(lines, "FortressWallAndBastions", eb_p, "Node3D")
    add_inst(lines, "EastWall_01", e_wall, "mdl_wall_6m", xform_rot_y(-90, 24.0, BANK_Y, -16.25))
    add_inst(lines, "EastBastion_Mid", e_wall, "mdl_bastion_4m", xform_rot_y(-90, 24.0, BANK_Y, -8.75))
    add_inst(lines, "EastWall_02", e_wall, "mdl_wall_6m", xform_rot_y(-90, 24.0, BANK_Y, -3.75))
    add_inst(lines, "EastBastion_Mid2", e_wall, "mdl_bastion_4m", xform_rot_y(-90, 24.0, BANK_Y, 3.75))
    add_inst(lines, "EastWall_03", e_wall, "mdl_wall_6m", xform_rot_y(-90, 24.0, BANK_Y, 8.75))
    add_inst(lines, "EastBastion_S", e_wall, "mdl_bastion_4m", xform_rot_y(-90, 24.0, BANK_Y, 12.5))

    # 东岸两座港湾小本营兵站敞亭
    add_inst(lines, "HarborBasePavilion_NE", eb_p, "mdl_pavilion", xform_rot_y(0, 21.1, BANK_Y, -6.25))
    add_node(lines, "PavilionLanternLight", f"{eb_p}/HarborBasePavilion_NE", "OmniLight3D", xform_rot_y(0, 0, 2.0, 0), [
        "light_color = Color(1, 0.66, 0.28, 1)", "light_energy = 1.15",
        "omni_range = 13.0", "omni_attenuation = 1.15",
    ])
    add_inst(lines, "HarborBasePavilion_SE", eb_p, "mdl_pavilion", xform_rot_y(0, 21.1, BANK_Y, 8.75))
    add_node(lines, "PavilionLanternLight", f"{eb_p}/HarborBasePavilion_SE", "OmniLight3D", xform_rot_y(0, 0, 2.0, 0), [
        "light_color = Color(1, 0.66, 0.28, 1)", "light_energy = 1.15",
        "omni_range = 13.0", "omni_attenuation = 1.15",
    ])

    # 5. CentralConstructionPier (江心抢建石墩：2×4 格 col 4..5, row 4..7 => X:-2.5..+2.5, Z:-7.5..+2.5, 顶面 0.56m)
    cp_p = "Stage/CentralConstructionPier"
    add_node(lines, "CentralConstructionPier", "Stage", "Node3D")
    add_node(lines, "PierStoneBase", cp_p, "MeshInstance3D", xform_rot_y(0, 0.0, -0.20, -2.5), [
        'material_override = ExtResource("mat_const_stone")',
        'mesh = SubResource("BoxMesh_central_pier_base")',
    ])
    # 精准静态碰撞体（与 2×4 格精确对齐，顶面 0.56m，不漏脚不穿模）
    add_node(lines, "CentralPierCollider", cp_p, "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "PierBoxShape", f"{cp_p}/CentralPierCollider", "CollisionShape3D",
             xform_rot_y(0, 0.0, PIER_TOP_Y - 0.78, -2.5), [
                 'shape = SubResource("BoxShape3D_central_pier")',
             ])
    # 顶面铺装：2 块 5×5m (Z:-7.5..-2.5 与 Z:-2.5..+2.5) => 精确 5.0m × 10.0m!
    add_inst(lines, "PierTopPave_N", cp_p, "mdl_pave_4x4", xform_rot_y(0, -2.5, PIER_TOP_Y, -2.5))
    add_inst(lines, "PierTopPave_S", cp_p, "mdl_pave_4x4", xform_rot_y(0, -2.5, PIER_TOP_Y - 0.002, 2.5))
    # 抢建中质感细节：四角防撞护桩 + 北缘未砌完条石与轻型脚手架
    for pname, px, pz, rot in [
        ("PierPiling_NW", -2.55, -7.55, 18),
        ("PierPiling_NE", 2.55, -7.55, -35),
        ("PierPiling_SW", -2.55, 2.55, 62),
        ("PierPiling_SE", 2.55, 2.55, -14),
    ]:
        add_inst(lines, pname, cp_p, "mdl_piling", xform_rot_y(rot, px, 0.0, pz))
    add_node(lines, "PierStoneBlock_A", cp_p, "MeshInstance3D", xform_scale(1.15, 0.45, 0.65, -1.55, PIER_TOP_Y + 0.22, -6.75), [
        'material_override = ExtResource("mat_const_stone")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "PierStoneBlock_B", cp_p, "MeshInstance3D", xform_scale(0.85, 0.40, 0.55, 1.65, PIER_TOP_Y + 0.20, -6.80), [
        'material_override = ExtResource("mat_const_stone")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "PierScaf_Post1", cp_p, "MeshInstance3D", xform_scale(0.12, 2.3, 0.12, -2.15, PIER_TOP_Y + 1.15, -7.05), [
        'material_override = ExtResource("mat_scaffold")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "PierScaf_Post2", cp_p, "MeshInstance3D", xform_scale(0.12, 2.3, 0.12, -0.85, PIER_TOP_Y + 1.15, -7.05), [
        'material_override = ExtResource("mat_scaffold")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "PierScaf_Cross", cp_p, "MeshInstance3D", xform_scale(1.6, 0.10, 0.12, -1.50, PIER_TOP_Y + 1.95, -7.05), [
        'material_override = ExtResource("mat_scaffold")', 'mesh = SubResource("BoxMesh_unit")',
    ])

    # 6. SouthDefenseLine (底边 Z = +17.5 全宽 25.0m 敞开出水 + 居民区防线视觉提示，零碰撞阻挡)
    dl_p = "Stage/SouthDefenseLine"
    add_node(lines, "SouthDefenseLine", "Stage", "Node3D")
    add_node(lines, "DefenseLineRibbon", dl_p, "MeshInstance3D", xform_scale(25.0, 0.02, 0.18, 0.0, 0.05, 17.5), [
        'material_override = SubResource("StandardMaterial3D_defense_line")',
        "cast_shadow = 0",
        'mesh = SubResource("BoxMesh_unit")',
    ])
    for bi, bx in enumerate([-10.0, -7.5, -5.0, -2.5, 0.0, 2.5, 5.0, 7.5, 10.0]):
        add_node(lines, f"DefenseBuoy_{bi}", dl_p, "MeshInstance3D", xform_rot_y(0, bx, 0.06, 17.5), [
            'material_override = SubResource("StandardMaterial3D_defense_buoy")',
            "cast_shadow = 0",
            'mesh = SubResource("CylinderMesh_buoy")',
        ])

    # 7. ConstructionAndDefenseProps (绞盘、马道、木栅、石堆碰撞体 —— 保留热文件节点名 StoneStackColliders & Winches)
    pr_p = "Stage/ConstructionAndDefenseProps"
    add_node(lines, "ConstructionAndDefenseProps", "Stage", "Node3D")
    add_node(lines, "Winches", pr_p, "Node3D")
    add_inst(lines, "Winch_NorthWestGate", f"{pr_p}/Winches", "mdl_winch", xform_rot_y(0, -15.1, BANK_Y, -16.1))
    add_inst(lines, "Winch_NorthEastGate", f"{pr_p}/Winches", "mdl_winch", xform_rot_y(180, 15.1, BANK_Y, -16.1))

    add_node(lines, "WallStaircases", pr_p, "Node3D")
    add_inst(lines, "Stair_WestNorth", f"{pr_p}/WallStaircases", "mdl_stair", xform_rot_y(90, -21.7, BANK_Y, -13.3))
    add_inst(lines, "Stair_EastNorth", f"{pr_p}/WallStaircases", "mdl_stair", xform_rot_y(90, 23.1, BANK_Y, -13.3))

    add_node(lines, "BarricadesAndFences", pr_p, "Node3D")
    add_inst(lines, "Fence_WestSouth", f"{pr_p}/BarricadesAndFences", "mdl_fence", xform_rot_y(0, -21.3, BANK_Y, 16.5))
    add_inst(lines, "Chevaux_WestNorth", f"{pr_p}/BarricadesAndFences", "mdl_chevaux", xform_rot_y(18, -19.3, BANK_Y, -14.7))
    add_inst(lines, "Fence_EastSouth", f"{pr_p}/BarricadesAndFences", "mdl_fence", xform_rot_y(0, 18.8, BANK_Y, 16.5))
    add_inst(lines, "Chevaux_EastNorth", f"{pr_p}/BarricadesAndFences", "mdl_chevaux", xform_rot_y(-18, 19.3, BANK_Y, -14.7))

    sb_p = f"{pr_p}/StoneBlocksAndScaffolding"
    add_node(lines, "StoneBlocksAndScaffolding", pr_p, "Node3D")
    add_node(lines, "StoneStack_W1_A", sb_p, "MeshInstance3D", xform_scale(1.4, 0.55, 0.75, -20.7, BANK_Y + 0.28, 1.25), [
        'material_override = ExtResource("mat_const_stone")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "StoneStack_E1_A", sb_p, "MeshInstance3D", xform_scale(1.4, 0.55, 0.75, 20.7, BANK_Y + 0.28, 1.25), [
        'material_override = ExtResource("mat_const_stone")', 'mesh = SubResource("BoxMesh_unit")',
    ])
    add_node(lines, "StoneStackColliders", sb_p, "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "Col_W1", f"{sb_p}/StoneStackColliders", "CollisionShape3D", xform_rot_y(0, -20.7, BANK_Y + 0.45, 1.25), [
        'shape = SubResource("BoxShape3D_stone_stack")',
    ])
    add_node(lines, "Col_E1", f"{sb_p}/StoneStackColliders", "CollisionShape3D", xform_rot_y(0, 20.7, BANK_Y + 0.45, 1.25), [
        'shape = SubResource("BoxShape3D_stone_stack")',
    ])

    # 8. ScaleReferenceUnits (4 个港湾各 1 艘横向初始 2×1 小船 + 汤和 + 4 港湾哨兵)
    sr_p = "Stage/ScaleReferenceUnits"
    add_node(lines, "ScaleReferenceUnits", "Stage", "Node3D")
    # 4 艘初始己方小船横向停放在 4 个内凹 2×3 港湾中间行水面内（占 2×1 格，船头正对主河道，开船即可沿横向轴滑入主河道）
    # jiajing_ferry_astra 本地船头为 -Z：rot_y = -90 => 船头朝 +X（西岸朝东入河）；rot_y = +90 => 船头朝 -X（东岸朝西入河）
    add_inst(lines, "RefFerry_HarborNW", sr_p, "mdl_ferry", xform_rot_y(-90, -15.0, WATER_Y, -6.25))
    add_inst(lines, "RefFerry_HarborSW", sr_p, "mdl_ferry", xform_rot_y(-90, -15.0, WATER_Y, 8.75))
    add_inst(lines, "RefFerry_HarborNE", sr_p, "mdl_ferry", xform_rot_y(90, 15.0, WATER_Y, -6.25))
    add_inst(lines, "RefFerry_HarborSE", sr_p, "mdl_ferry", xform_rot_y(90, 15.0, WATER_Y, 8.75))

    # 汤和初始安全站位：新版西南港湾南口开阔岸台 (X:-17.5..-12.5, Z:+12.5..+17.5)
    add_inst(lines, "TangHe_Actor", sr_p, "actor_tanghe", xform_rot_y(0, -15.0, BANK_Y, 15.0), [
        "player_controlled = true",
    ])

    # 4 个港湾小本营出兵点哨兵标识
    for cname, cx, cz in [
        ("RefActor_CrewNW", -19.3, -8.5),
        ("RefActor_CrewSW", -19.3, 6.5),
        ("RefActor_CrewNE", 19.3, -8.5),
        ("RefActor_CrewSE", 19.3, 6.5),
    ]:
        add_node(lines, cname, sr_p, "Sprite3D", xform_rot_y(0, cx, BANK_Y, cz), [
            "centered = false",
            "offset = Vector2(-8, 0)",
            "pixel_size = 0.06875",
            "billboard = 2",
            "shaded = true",
            "alpha_cut = 2",
            "texture_filter = 0",
            'texture = ExtResource("spr_villager")',
        ])

    # 9. CombatTestTargets (演武测试靶：新版 2×4 江心石墩 2 靶 + 西岸开阔处 2 靶)
    ct_p = "Stage/CombatTestTargets"
    add_node(lines, "CombatTestTargets", "Stage", "Node3D")
    add_inst(lines, "Dummy_PierMinion", ct_p, "actor_dummy", xform_rot_y(0, -0.9, PIER_TOP_Y, -4.2), [
        'display_name = "石墩倭寇"', "max_hp = 3",
    ])
    add_inst(lines, "Dummy_PierElite", ct_p, "actor_dummy", xform_rot_y(0, 0.9, PIER_TOP_Y, -0.8), [
        'display_name = "石墩重甲头目"', "is_elite = true", "max_hp = 5",
    ])
    add_inst(lines, "Dummy_BankMinion", ct_p, "actor_dummy", xform_rot_y(0, -15.0, BANK_Y, 1.25), [
        'display_name = "隔堤倭寇"', "max_hp = 3",
    ])
    add_inst(lines, "Dummy_BankWingman", ct_p, "actor_dummy", xform_rot_y(0, -15.0, BANK_Y, -13.5), [
        'display_name = "北岸护卫"', "max_hp = 3",
    ])

    # 10. DistantLandscape (同步外扩避开 ±25.0m 堡墙与 -20.0m 北墙)
    lines.append("""
[node name="DistantLandscape" type="Node3D" parent="Stage" unique_id=392232213]

[node name="DaluoMountainRange" type="Node3D" parent="Stage/DistantLandscape" unique_id=737759017]

[node name="WestFoothill_North" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=1877977142]
transform = Transform3D(1.18882, 0, 0.57168, 0, 1, 0, -0.38627, 0, 1.75945, -50, -0.25, -26)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="WestFoothill_South" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=703502209]
transform = Transform3D(1.3099, 0, -0.39917, 0, 1, 0, 0.32659, 0, 1.60099, -52, -0.25, 12)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="Peak_Near_NW" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=792168935]
transform = Transform3D(1.10545, 0, 0.34455, 0, 0.98, 0, -0.31698, 0, 1.20158, -46, 7.8, -44)
material_override = ExtResource("mat_mtn_near")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="Peak_Near_W1" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=1585754531]
transform = Transform3D(1.00325, 0, 1.03715, 0, 1.25, 0, -0.90333, 0, 1.15187, -54, 11, -20)
material_override = ExtResource("mat_mtn_near")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="Peak_Near_W2" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=1214551698]
transform = Transform3D(1.11262, 0, -0.50572, 0, 1, 0, 0.44953, 0, 1.2517, -52, 8.5, 12)
material_override = ExtResource("mat_mtn_near")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="Peak_Far_NW" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=1091721357]
transform = Transform3D(1.72175, 0, 0.98589, 0, 1.75, 0, -0.91547, 0, 1.85419, -62, 15, -62)
material_override = ExtResource("mat_mtn_far")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="Peak_Far_W1" type="MeshInstance3D" parent="Stage/DistantLandscape/DaluoMountainRange" unique_id=1351606839]
transform = Transform3D(1.075, 0, 2.03516, 0, 2.1, 0, -1.86195, 0, 1.175, -70, 18.5, -28)
material_override = ExtResource("mat_mtn_far")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="NorthPlainAndOujiang" type="Node3D" parent="Stage/DistantLandscape" unique_id=955736620]

[node name="TangheBank_NW" type="MeshInstance3D" parent="Stage/DistantLandscape/NorthPlainAndOujiang" unique_id=2106065618]
transform = Transform3D(1.05058, 0, 0.42707, 0, 0.9, 0, -0.46775, 0, 0.95922, -29, -0.22, -48)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="TangheBank_NE" type="MeshInstance3D" parent="Stage/DistantLandscape/NorthPlainAndOujiang" unique_id=329839725]
transform = Transform3D(1.18882, 0, -0.35537, 0, 0.9, 0, 0.38627, 0, 1.09371, 31, -0.22, -46)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="OujiangNorthRidge_W" type="MeshInstance3D" parent="Stage/DistantLandscape/NorthPlainAndOujiang" unique_id=1718448603]
transform = Transform3D(2.28254, 0, 0.40172, 0, 0.85, 0, -0.74164, 0, 1.23637, -14, 6.5, -112)
material_override = ExtResource("mat_mtn_far")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="OujiangNorthRidge_M" type="MeshInstance3D" parent="Stage/DistantLandscape/NorthPlainAndOujiang" unique_id=692240161]
transform = Transform3D(2.73881, 0, -0.24949, 0, 0.72, 0, 0.58215, 0, 1.17378, 26, 5.5, -120)
material_override = ExtResource("mat_mtn_far")
cast_shadow = 0
mesh = SubResource("CylinderMesh_mtn_cone")

[node name="EastCoastalPlain" type="Node3D" parent="Stage/DistantLandscape" unique_id=1918010439]

[node name="CoastalLand_E1" type="MeshInstance3D" parent="Stage/DistantLandscape/EastCoastalPlain" unique_id=1454604880]
transform = Transform3D(1.20741, 0, 0.45293, 0, 0.9, 0, -0.32352, 0, 1.69037, 50, -0.22, -6)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="CoastalLand_E2" type="MeshInstance3D" parent="Stage/DistantLandscape/EastCoastalPlain" unique_id=674079596]
transform = Transform3D(0.98668, 0, -0.42753, 0, 0.85, 0, 0.35912, 0, 1.17462, 54, -0.26, 20)
material_override = ExtResource("mat_plain")
cast_shadow = 0
mesh = SubResource("CylinderMesh_island")

[node name="DistantVillageSilhouettes" type="Node3D" parent="Stage/DistantLandscape" unique_id=1271181447]

[node name="DistHouse_NE1" type="Node3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes" unique_id=956467468]
transform = Transform3D(0.97815, 0, 0.20791, 0, 1, 0, -0.20791, 0, 0.97815, 27.5, 0.55, -40)

[node name="Walls" type="MeshInstance3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes/DistHouse_NE1" unique_id=1666984058]
transform = Transform3D(4.6, 0, 0, 0, 2, 0, 0, 0, 3.2, 0, 1, 0)
material_override = ExtResource("mat_dist_wall")
cast_shadow = 0
mesh = SubResource("BoxMesh_unit")

[node name="Roof" type="MeshInstance3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes/DistHouse_NE1" unique_id=131869997]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 2.7, 0)
material_override = ExtResource("mat_dist_roof")
cast_shadow = 0
mesh = SubResource("PrismMesh_roof")

[node name="DistHouse_NW1" type="Node3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes" unique_id=231011519]
transform = Transform3D(0.9703, 0, 0.24192, 0, 1, 0, -0.24192, 0, 0.9703, -27.5, 0.55, -40)

[node name="Walls" type="MeshInstance3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes/DistHouse_NW1" unique_id=945288520]
transform = Transform3D(4.6, 0, 0, 0, 2, 0, 0, 0, 3.2, 0, 1, 0)
material_override = ExtResource("mat_dist_wall")
cast_shadow = 0
mesh = SubResource("BoxMesh_unit")

[node name="Roof" type="MeshInstance3D" parent="Stage/DistantLandscape/DistantVillageSilhouettes/DistHouse_NW1" unique_id=650996839]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 2.7, 0)
material_override = ExtResource("mat_dist_roof")
cast_shadow = 0
mesh = SubResource("PrismMesh_roof")""")

    # ─── AtmosphereFX (GodRays + FloatingMotes + 港湾/石墩/防线灯笼) ───
    lines.append("""
[node name="AtmosphereFX" type="Node3D" parent="." unique_id=569389595]

[node name="GodRays" type="Node3D" parent="AtmosphereFX" unique_id=1833133219]

[node name="GodRay_Watergate" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=606039935]
transform = Transform3D(0.84702235, 0.3771215, -0.37460572, -0.40673557, 0.9135499, 0, 0.34221923, 0.15236697, 0.9271817, 0, 6.5, -15.5)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="GodRay_CentralPier" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=1183018412]
transform = Transform3D(1.0164273, 0.41483122, -0.37460572, -0.48808292, 1.004899, 0, 0.41066328, 0.16760269, 0.9271817, 0.5, 6.8, -2.5)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="GodRay_SouthRiver" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=2536467]
transform = Transform3D(0.84702235, 0.3771215, -0.37460572, -0.40673557, 0.9135499, 0, 0.34221923, 0.15236697, 0.9271817, -5.0, 6.2, 10.5)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="FloatingMotes" type="GPUParticles3D" parent="AtmosphereFX" unique_id=34369972]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3.2, -1.5)
amount = 80
lifetime = 8.0
preprocess = 6.0
visibility_aabb = AABB(-30, -4, -28, 60, 12, 56)
process_material = SubResource("ParticleProcessMaterial_motes")
draw_pass_1 = SubResource("QuadMesh_mote")""")

    lt_p = "AtmosphereFX/Lanterns"
    add_node(lines, "Lanterns", "AtmosphereFX", "Node3D")
    # 4 个港湾小本营各 1 盏标灯 + 江心石墩 1 盏施工灯 + 底边防线左右标灯
    add_lantern(lines, "Lantern_HarborNW", lt_p, -13.3, BANK_Y, -10.5, rot_y=0.0)
    add_lantern(lines, "Lantern_HarborSW", lt_p, -13.3, BANK_Y, 4.5, rot_y=0.0, shadow=True)
    add_lantern(lines, "Lantern_HarborNE", lt_p, 13.3, BANK_Y, -10.5, rot_y=180.0)
    add_lantern(lines, "Lantern_HarborSE", lt_p, 13.3, BANK_Y, 4.5, rot_y=180.0)
    add_lantern(lines, "Lantern_CentralPier", lt_p, 1.9, PIER_TOP_Y, -6.7, rot_y=180.0)
    add_lantern(lines, "Lantern_DefenseW", lt_p, -13.3, BANK_Y, 16.9, rot_y=0.0)
    add_lantern(lines, "Lantern_DefenseE", lt_p, 13.3, BANK_Y, 16.9, rot_y=180.0)

    # ─── PostProcess, ImpactFrameOverlay & DebugHUD (100% 保留热文件红线) ───
    lines.append("""
[node name="HD2DPostProcess" type="CanvasLayer" parent="." unique_id=1969443450]

[node name="PostRect" type="ColorRect" parent="HD2DPostProcess" unique_id=732421190]
material = ExtResource("mat_post")
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
mouse_filter = 2

[node name="ImpactFrameOverlay" parent="." unique_id=1059710692 instance=ExtResource("vfx_impact_overlay")]

[node name="DebugHUD" type="CanvasLayer" parent="." unique_id=1937781642]
layer = 10

[node name="Panel" type="PanelContainer" parent="DebugHUD" unique_id=149099156]
offset_left = 14.0
offset_top = 14.0
offset_right = 14.0
offset_bottom = 14.0
theme_override_styles/panel = SubResource("StyleBoxFlat_hud")

[node name="InfoLabel" type="Label" parent="DebugHUD/Panel" unique_id=723757984]
layout_mode = 2
theme_override_colors/font_color = Color(0.94, 0.95, 0.92, 1)
theme_override_font_sizes/font_size = 14
text = "《一舟两岸》1558 永昌堡主战场 · 方案 A 格局 (10×14)"
""")
    return "\n".join(lines) + "\n"


def main():
    content = build_scene()
    SCENE_PATH.write_text(content, encoding="utf-8")
    print(f"[OK] Generated Plan A (10x14) map: {SCENE_PATH} ({len(content.splitlines())} lines)")


if __name__ == "__main__":
    main()
