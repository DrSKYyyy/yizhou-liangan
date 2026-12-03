#!/usr/bin/env python3
"""
《一舟两岸》永昌堡主战场地图生成器（16×16 无岛大河道 + 8°准正交满屏构图 + 几何体占位浙南民居版）
- 保持单格 CELL = 2.50 m 不变（零破坏既有渡船与汤和物理/跳跃/打击判定）；
- 主河道扩大至 16×16 格（40m × 40m），北水闸居中 6 格（col 5..10），4 处内凹 2×3 港湾（row 2..4 & 10..12）；
- 复用既有 scenes/placeables/**/*.tscn，暂无正式美术资产的连续浙南马头墙民居、厚顶北城墙、南岸退台低宅、
  极低平板青石桥与家门口生活细节用规整哑光几何体写入节点树，编辑器内所见即所得可点选/替换；
- 默认取消江心中心岛（保留默认隐藏的 OptionalCentralPier 供一键开关对比），完整保留全部热文件红线节点。
"""
import math
import zlib
from pathlib import Path

SCENE_PATH = Path(r"f:\比赛\一舟两岸\新建游戏项目\scenes\yongchang_battle_map.tscn")

CELL = 2.5
GRID_COLS = 16
GRID_ROWS = 16
ORIGIN_X = -20.0
ORIGIN_Z = -20.0
HALF_W = GRID_COLS * CELL * 0.5   # 20.0 m
HALF_L = GRID_ROWS * CELL * 0.5   # 20.0 m
WATER_Y = 0.0
DECK_Y = 0.48
PIER_TOP_Y = 0.65
BANK_Y = 1.45                      # 略抬高岸台，与 16×16 大格局建筑体量协调
SOUTH_BANK_Y = 0.55                # 南岸贴水老街微沉地基（零遮挡水面）


def uid(key: str) -> int:
    return (zlib.crc32(key.encode("utf-8")) & 0x7FFFFFFF) or 1


def xform_rot_y(deg: float, x: float, y: float, z: float, sx: float = 1.0, sy: float = 1.0, sz: float = 1.0) -> str:
    rad = math.radians(deg)
    c = math.cos(rad)
    s = math.sin(rad)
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


def add_box(lines: list, name: str, parent: str, sx: float, sy: float, sz: float,
            mat_sub: str, x: float, y: float, z: float, rot_y: float = 0.0, cast: int = 1):
    extra = [f'material_override = SubResource("{mat_sub}")', 'mesh = SubResource("BoxMesh_unit")']
    if cast == 0:
        extra.insert(1, "cast_shadow = 0")
    tf = xform_rot_y(rot_y, x, y, z, sx, sy, sz) if abs(rot_y) > 1e-4 else xform_scale(sx, sy, sz, x, y, z)
    add_node(lines, name, parent, "MeshInstance3D", tf, extra)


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
        "light_energy = 1.25",
        "omni_range = 13.5",
        "omni_attenuation = 1.25",
    ]
    if shadow:
        extra.insert(2, "shadow_enabled = true")
        extra.insert(3, "shadow_bias = 0.08")
    add_node(lines, "LanternLight", lp, "OmniLight3D", xform_rot_y(0, 0.46, 1.76, 0), extra)


def add_zhenan_house(lines: list, name: str, parent: str, x: float, y: float, z: float,
                     w: float = 4.6, d: float = 4.0, h: float = 3.2, rot_y: float = 0.0,
                     stories: int = 1, matou: bool = True, open_door: bool = False,
                     warm_wall: bool = True, add_collider: bool = False):
    """生成几何体占位浙南明代民居（青石基座+白粉墙+木构边框+暖光门窗+双坡青瓦顶+温州马头墙）。"""
    hp = f"{parent}/{name}"
    add_node(lines, name, parent, "Node3D", xform_rot_y(rot_y, x, y, z))
    total_h = h * 1.55 if stories == 2 else h
    wall_mat = "Mat_PlasterWarm" if warm_wall else "Mat_PlasterCool"
    roof_mat = "Mat_RoofTile" if warm_wall else "Mat_RoofTileDark"

    # 青石勒脚 + 白粉主体墙
    add_box(lines, "StonePlinth", hp, w + 0.16, 0.50, d + 0.16, "Mat_StoneDark", 0, 0.25, 0)
    add_box(lines, "WallBody", hp, w, total_h, d, wall_mat, 0, 0.50 + total_h * 0.5, 0)

    # 深木边柱与二层腰檐
    px, pz = w * 0.5 - 0.05, d * 0.5 - 0.05
    for idx, (cx, cz) in enumerate([(-px, -pz), (px, -pz), (-px, pz), (px, pz)]):
        add_box(lines, f"Pillar_{idx}", hp, 0.18, total_h, 0.18, "Mat_WoodDark", cx, 0.50 + total_h * 0.5, cz)
    if stories == 2:
        add_box(lines, "MidBeam", hp, w + 0.24, 0.18, d + 0.24, "Mat_WoodDark", 0, 0.50 + h * 0.82, 0)

    # 正面（局部 +Z）亮灯大门或普通门窗
    if open_door:
        add_box(lines, "DoorFrame", hp, 1.75, 2.15, 0.18, "Mat_WoodDark", 0, 0.50 + 1.07, d * 0.5 + 0.03)
        add_box(lines, "DoorGlow", hp, 1.38, 1.92, 0.10, "Mat_DoorGlow", 0, 0.50 + 0.96, d * 0.5 + 0.08, cast=0)
        add_box(lines, "Lintel", hp, 1.95, 0.30, 0.20, "Mat_WoodDark", 0, 0.50 + 2.28, d * 0.5 + 0.10)
    else:
        add_box(lines, "DoorWood", hp, 1.10, 1.85, 0.12, "Mat_WoodDark", -w * 0.18, 0.50 + 0.92, d * 0.5 + 0.03)
        add_box(lines, "WindowFrame", hp, 1.05, 0.90, 0.12, "Mat_WoodDark", w * 0.22, 0.50 + 1.50, d * 0.5 + 0.03)
        add_box(lines, "WindowGlow", hp, 0.84, 0.68, 0.08, "Mat_WindowGlow", w * 0.22, 0.50 + 1.50, d * 0.5 + 0.07, cast=0)

    if stories == 2:
        wy = 0.50 + total_h - 1.05
        for wi, wx in enumerate((-w * 0.24, w * 0.24)):
            add_box(lines, f"UpWinF_{wi}", hp, 1.02, 0.86, 0.12, "Mat_WoodDark", wx, wy, d * 0.5 + 0.03)
            add_box(lines, f"UpWinG_{wi}", hp, 0.82, 0.66, 0.08, "Mat_WindowGlow", wx, wy, d * 0.5 + 0.07, cast=0)

    # 双坡青瓦屋顶（PrismMesh 旋转 90° 让屋脊沿 X 轴延伸）
    eave_y = 0.50 + total_h
    roof_h = min(2.0, d * 0.42)
    roof_w = w + (0.14 if matou else 0.72)
    roof_d = d + 0.82
    add_node(lines, "RoofPrism", hp, "MeshInstance3D",
             xform_rot_y(90.0, 0.0, eave_y + roof_h * 0.5 - 0.04, 0.0, roof_d, roof_h, roof_w), [
                 f'material_override = SubResource("{roof_mat}")',
                 'mesh = SubResource("PrismMesh_unit")',
             ])
    add_box(lines, "RoofRidge", hp, roof_w + 0.12, 0.24, 0.26, "Mat_RidgeWhite", 0, eave_y + roof_h + 0.05, 0)

    # 温州特色阶梯马头墙
    if matou:
        for si, sx in enumerate((-w * 0.5 - 0.08, w * 0.5 + 0.08)):
            for ti, (dw, th, ty) in enumerate([
                (d + 0.42, 0.65, eave_y + 0.30),
                (d * 0.66, 0.72, eave_y + 0.92),
                (d * 0.34, 0.65, eave_y + 1.54),
            ]):
                add_box(lines, f"Matou_{si}_{ti}", hp, 0.24, th, dw, wall_mat, sx, ty, 0)
                add_box(lines, f"MatouCap_{si}_{ti}", hp, 0.32, 0.12, dw + 0.16, "Mat_RoofTileDark", sx, ty + th * 0.5 + 0.05, 0)

    if add_collider:
        add_node(lines, "HouseBody", hp, "StaticBody3D", extra=["collision_mask = 0"])
        add_node(lines, "Col", f"{hp}/HouseBody", "CollisionShape3D",
                 xform_scale(w, total_h + 0.5, d, 0, (total_h + 0.5) * 0.5, 0),
                 ['shape = SubResource("BoxShape3D_unit")'])


def add_tree(lines: list, name: str, parent: str, x: float, y: float, z: float, s: float = 1.0):
    tp = f"{parent}/{name}"
    add_node(lines, name, parent, "Node3D", xform_scale(s, s, s, x, y, z))
    add_box(lines, "Trunk", tp, 0.42, 2.4, 0.42, "Mat_WoodDark", 0, 1.2, 0)
    add_node(lines, "CanopyMain", tp, "MeshInstance3D", xform_scale(2.6, 1.75, 2.5, 0, 2.85, 0), [
        'material_override = SubResource("Mat_Foliage1")', 'mesh = SubResource("SphereMesh_unit")'
    ])
    add_node(lines, "CanopySideA", tp, "MeshInstance3D", xform_scale(1.85, 1.4, 1.85, -0.95, 2.35, 0.45), [
        'material_override = SubResource("Mat_Foliage2")', 'mesh = SubResource("SphereMesh_unit")'
    ])
    add_node(lines, "CanopySideB", tp, "MeshInstance3D", xform_scale(1.9, 1.4, 1.8, 0.95, 2.45, -0.35), [
        'material_override = SubResource("Mat_Foliage1")', 'mesh = SubResource("SphereMesh_unit")'
    ])


def add_yard_props(lines: list, prefix: str, parent: str, x: float, y: float, z: float):
    """家门口生活杂物（木桶、陶缸、柴火、木凳占位几何体）。"""
    pp = f"{parent}/{prefix}"
    add_node(lines, prefix, parent, "Node3D", xform_rot_y(0, x, y, z))
    add_node(lines, "Barrel", pp, "MeshInstance3D", xform_scale(0.55, 0.68, 0.55, 0, 0.34, -0.5), [
        'material_override = SubResource("Mat_WoodWarm")', 'mesh = SubResource("CylinderMesh_unit")'
    ])
    add_node(lines, "ClayJar", pp, "MeshInstance3D", xform_scale(0.52, 0.62, 0.52, 0.15, 0.31, 0.35), [
        'material_override = SubResource("Mat_ClayJar")', 'mesh = SubResource("SphereMesh_unit")'
    ])
    add_box(lines, "Crate", pp, 0.72, 0.52, 0.56, "Mat_WoodWarm", -0.1, 0.26, 1.05)


def add_embankment_line_z(lines: list, prefix: str, parent: str, x: float, z_start: float, z_end: float, face_east: bool):
    idx = 0
    cur = z_start
    while cur < z_end - 0.05:
        rem = round(z_end - cur, 4)
        idx += 1
        y_off = -0.008 if (idx % 2 == 0) else -0.004
        if rem >= 4.95:
            if face_east:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(-90, x, y_off, cur, 1.0, 1.22, 1.0))
            else:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(90, x, y_off, cur + 5.0, 1.0, 1.22, 1.0))
            cur += 5.0
        else:
            for sub in range(2):
                sz = cur + sub * 1.25
                if face_east:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_r", xform_rot_y(-90, x, y_off - 0.004, sz, 1.0, 1.22, 1.0))
                else:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_l", xform_rot_y(90, x, y_off - 0.004, sz + 1.25, 1.0, 1.22, 1.0))
            cur += 2.5


def add_embankment_line_x(lines: list, prefix: str, parent: str, x_start: float, x_end: float, z: float, face_south: bool):
    idx = 0
    cur = x_start
    while cur < x_end - 0.05:
        rem = round(x_end - cur, 4)
        idx += 1
        y_off = -0.006 if (idx % 2 == 0) else -0.003
        if rem >= 4.95:
            if face_south:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(180, cur + 5.0, y_off, z, 1.0, 1.22, 1.0))
            else:
                add_inst(lines, f"{prefix}_{idx}", parent, "mdl_emb_4m", xform_rot_y(0, cur, y_off, z, 1.0, 1.22, 1.0))
            cur += 5.0
        else:
            for sub in range(2):
                sx = cur + sub * 1.25
                if face_south:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_l", xform_rot_y(180, sx + 1.25, y_off - 0.004, z, 1.0, 1.22, 1.0))
                else:
                    add_inst(lines, f"{prefix}_{idx}_{sub}", parent, "mdl_emb_cap_r", xform_rot_y(0, sx, y_off - 0.004, z, 1.0, 1.22, 1.0))
            cur += 2.5


def build_scene() -> str:
    lines: list[str] = []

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
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_straight_4m.tscn', 'mdl_emb_4m'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_end_cap_l.tscn', 'mdl_emb_cap_l'),
        ('PackedScene', None, 'res://scenes/placeables/embankment/embankment_end_cap_r.tscn', 'mdl_emb_cap_r'),
        ('PackedScene', None, 'res://scenes/placeables/ferry/jiajing_ferry_astra.tscn', 'mdl_ferry'),
        ('PackedScene', None, 'res://scenes/placeables/pier/waterfront_pier_4m.tscn', 'mdl_pier_4m'),
        ('PackedScene', None, 'res://scenes/placeables/props/river_piling_cluster.tscn', 'mdl_piling'),
        ('PackedScene', None, 'res://scenes/placeables/watergate/yongchang_watergate.tscn', 'mdl_watergate'),
        ('PackedScene', None, 'res://scenes/placeables/props/watergate_winch.tscn', 'mdl_winch'),
        ('Script', 'uid://djeoi6u2v2bd5', 'res://scripts/yongchang_battle_map.gd', 'script_battle'),
        ('Texture2D', 'uid://b70t8nuck2osf', 'res://assets/materials/mote_soft_dot.tres', 'tex_mote'),
        ('PackedScene', None, 'res://scenes/vfx/impact_frame_overlay.tscn', 'vfx_impact_overlay'),
    ]
    for rtype, ruid, rpath, rid in ext_res:
        if ruid:
            lines.append(f'[ext_resource type="{rtype}" uid="{ruid}" path="{rpath}" id="{rid}"]')
        else:
            lines.append(f'[ext_resource type="{rtype}" path="{rpath}" id="{rid}"]')

    # ─── SubResources（基础几何体 + Art Bible 哑光占位材质） ───
    lines.append("""
[sub_resource type="BoxMesh" id="BoxMesh_unit"]

[sub_resource type="PrismMesh" id="PrismMesh_unit"]
size = Vector3(1, 1, 1)

[sub_resource type="CylinderMesh" id="CylinderMesh_unit"]
top_radius = 0.5
bottom_radius = 0.5
height = 1.0
radial_segments = 10

[sub_resource type="SphereMesh" id="SphereMesh_unit"]
radius = 0.5
height = 1.0
radial_segments = 10
rings = 6

[sub_resource type="BoxShape3D" id="BoxShape3D_unit"]

[sub_resource type="BoxMesh" id="BoxMesh_riverbed"]
size = Vector3(360, 0.3, 360)

[sub_resource type="BoxShape3D" id="BoxShape3D_riverbed"]
size = Vector3(360, 0.3, 360)

[sub_resource type="PlaneMesh" id="PlaneMesh_water"]
size = Vector2(360, 360)
subdivide_width = 160
subdivide_depth = 160

[sub_resource type="StandardMaterial3D" id="Mat_StoneWall"]
albedo_color = Color(0.46, 0.44, 0.39, 1)
roughness = 0.92

[sub_resource type="StandardMaterial3D" id="Mat_StoneDark"]
albedo_color = Color(0.36, 0.35, 0.32, 1)
roughness = 0.94

[sub_resource type="StandardMaterial3D" id="Mat_Flagstone"]
albedo_color = Color(0.42, 0.43, 0.40, 1)
roughness = 0.88

[sub_resource type="StandardMaterial3D" id="Mat_PlasterWarm"]
albedo_color = Color(0.86, 0.82, 0.74, 1)
roughness = 0.94

[sub_resource type="StandardMaterial3D" id="Mat_PlasterCool"]
albedo_color = Color(0.79, 0.78, 0.73, 1)
roughness = 0.94

[sub_resource type="StandardMaterial3D" id="Mat_RoofTile"]
albedo_color = Color(0.22, 0.26, 0.30, 1)
roughness = 0.86

[sub_resource type="StandardMaterial3D" id="Mat_RoofTileDark"]
albedo_color = Color(0.18, 0.21, 0.24, 1)
roughness = 0.88

[sub_resource type="StandardMaterial3D" id="Mat_RidgeWhite"]
albedo_color = Color(0.78, 0.76, 0.70, 1)
roughness = 0.90

[sub_resource type="StandardMaterial3D" id="Mat_WoodWarm"]
albedo_color = Color(0.44, 0.30, 0.19, 1)
roughness = 0.85

[sub_resource type="StandardMaterial3D" id="Mat_WoodDark"]
albedo_color = Color(0.28, 0.19, 0.12, 1)
roughness = 0.88

[sub_resource type="StandardMaterial3D" id="Mat_DoorGlow"]
albedo_color = Color(1.0, 0.86, 0.56, 1)
emission_enabled = true
emission = Color(1.0, 0.66, 0.26, 1)
emission_energy_multiplier = 1.65

[sub_resource type="StandardMaterial3D" id="Mat_WindowGlow"]
albedo_color = Color(0.98, 0.82, 0.50, 1)
emission_enabled = true
emission = Color(1.0, 0.62, 0.22, 1)
emission_energy_multiplier = 1.25

[sub_resource type="StandardMaterial3D" id="Mat_Foliage1"]
albedo_color = Color(0.29, 0.40, 0.27, 1)
roughness = 0.92

[sub_resource type="StandardMaterial3D" id="Mat_Foliage2"]
albedo_color = Color(0.36, 0.47, 0.31, 1)
roughness = 0.92

[sub_resource type="StandardMaterial3D" id="Mat_ClayJar"]
albedo_color = Color(0.55, 0.34, 0.22, 1)
roughness = 0.84

[sub_resource type="StandardMaterial3D" id="Mat_ClothRed"]
albedo_color = Color(0.72, 0.23, 0.18, 1)
roughness = 0.86

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_defense_line"]
transparency = 1
shading_mode = 0
albedo_color = Color(0.96, 0.36, 0.22, 0.55)

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_defense_buoy"]
albedo_color = Color(0.86, 0.28, 0.18, 1)
roughness = 0.65
emission_enabled = true
emission = Color(0.95, 0.44, 0.22, 1)
emission_energy_multiplier = 0.85

[sub_resource type="CylinderMesh" id="CylinderMesh_buoy"]
top_radius = 0.18
bottom_radius = 0.24
height = 0.38
radial_segments = 8

[sub_resource type="QuadMesh" id="QuadMesh_godray"]
size = Vector2(11, 18)

[sub_resource type="ParticleProcessMaterial" id="ParticleProcessMaterial_motes"]
emission_shape = 3
emission_box_extents = Vector3(32, 5.0, 28)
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
size = Vector2(0.12, 0.12)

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

    # ─── Root & Environment & Lighting & 8° 准正交相机 ───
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
directional_shadow_max_distance = 320.0

[node name="SkyFillLight" type="DirectionalLight3D" parent="Lighting" unique_id=124845]
transform = Transform3D(-0.70711, -0.37471, 0.59966, 0, 0.84805, 0.52992, -0.70711, 0.37471, -0.59966, 0, 0, 0)
light_color = Color(0.62, 0.76, 0.92, 1)
light_energy = 0.34

[node name="BattleCamera" type="Camera3D" parent="." unique_id=1958298559]
transform = Transform3D(1, 0, 0, 0, 0.81915, 0.57358, 0, -0.57358, 0.81915, 0, 127.0, 181.8)
attributes = ExtResource("cam_attr")
current = true
fov = 8.0
near = 2.0
far = 750.0""")

    # ─── GameplayInterface (16×16 无岛大河道坐标系与锚点) ───
    add_node(lines, "GameplayInterface", ".", "Node3D")
    add_node(lines, "RiverGridConfig", "GameplayInterface", "Marker3D", xform_rot_y(0, ORIGIN_X, 0, ORIGIN_Z), [
        "metadata/layout_plan = \"A_16x16_NoIsland\"",
        f"metadata/cell_size = {CELL}",
        f"metadata/cols = {GRID_COLS}",
        f"metadata/rows = {GRID_ROWS}",
        "metadata/upstream_rows = PackedInt32Array(-3, -2)",
        "metadata/watergate_row = -1",
        "metadata/watergate_cols = PackedInt32Array(5, 6, 7, 8, 9, 10)",
        "metadata/central_pier_cols = PackedInt32Array()",
        "metadata/central_pier_rows = PackedInt32Array()",
        f"metadata/defense_line_z = {HALF_L:g}",
        f"metadata/water_y = {WATER_Y:g}",
        f"metadata/deck_y = {DECK_Y:g}",
        f"metadata/pier_top_y = {PIER_TOP_Y:g}",
        f"metadata/bank_y = {BANK_Y:g}",
        "metadata/flow_direction = Vector3(0, 0, 1)",
    ])

    add_node(lines, "EnemySpawnPoints", "GameplayInterface", "Node3D")
    for col in (5, 6, 7, 8, 9, 10):
        wx = ORIGIN_X + (col + 0.5) * CELL
        wz = ORIGIN_Z + (-2.5) * CELL
        add_node(lines, f"Spawn_Upstream_Col{col}", "GameplayInterface/EnemySpawnPoints", "Marker3D",
                 xform_rot_y(0, wx, 0, wz), [
                     f"metadata/grid_col = {col}",
                     "metadata/grid_row = -3",
                     "metadata/gated_by = \"NorthWatergate\"",
                 ])

    # 4 个内凹 1×3 港湾小本营锚点（横向缩窄 1 格，让初始 1×2 横向小船船头露出 1 格在主河道）
    add_node(lines, "HarborBases", "GameplayInterface", "Node3D")
    harbors = [
        ("Harbor_NW", -1, -1, 2, 4, -24.0, -11.25, "west"),
        ("Harbor_SW", -1, -1, 10, 12, -24.0, 8.75, "west"),
        ("Harbor_NE", 16, 16, 2, 4, 24.0, -11.25, "east"),
        ("Harbor_SE", 16, 16, 10, 12, 24.0, 8.75, "east"),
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

    add_node(lines, "WatergateControl", "GameplayInterface", "Node3D")
    add_node(lines, "GateTrigger_NorthCenter", "GameplayInterface/WatergateControl", "Marker3D",
             xform_rot_y(0, 0.0, 0.0, -21.25), [
                 "metadata/blocked_cols = PackedInt32Array(5, 6, 7, 8, 9, 10)",
                 "metadata/grid_row = -1",
                 "metadata/linked_gate = \"NorthWatergate\"",
             ])

    add_node(lines, "HomeBaseAnchors", "GameplayInterface", "Node3D")
    add_node(lines, "TangHe_Spawn", "GameplayInterface/HomeBaseAnchors", "Marker3D",
             xform_rot_y(0, -20.0, DECK_Y + 0.08, 8.75), [
                 "metadata/role = \"tanghe_spawn_sw_ferry\"",
             ])
    add_node(lines, "DownstreamDefenseLine", "GameplayInterface/HomeBaseAnchors", "Marker3D",
             xform_rot_y(0, 0.0, 0.0, HALF_L), [
                 f"metadata/exit_z = {HALF_L:g}",
                 f"metadata/exit_row = {GRID_ROWS}",
                 "metadata/defense_hp = 3",
             ])

    # 16×16 河道 + 4 港湾辅助网格线（按 G 开关）
    add_node(lines, "GridSubtleGuides", "GameplayInterface", "Node3D", extra=["visible = false"])
    for c in range(0, GRID_COLS + 1):
        gx = ORIGIN_X + c * CELL
        add_node(lines, f"GridColLine_{c}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                 xform_scale(0.06, 0.01, GRID_ROWS * CELL + 7.5, gx, 0.04, -3.75), [
                     'material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")'
                 ])
    for r in range(-3, GRID_ROWS + 1):
        gz = ORIGIN_Z + r * CELL
        add_node(lines, f"GridRowLine_{r + 3}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                 xform_scale(GRID_COLS * CELL, 0.01, 0.06, 0.0, 0.04, gz), [
                     'material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")'
                 ])
    for hname, c0, c1, r0, r1, _, _, _ in harbors:
        x0, x1 = ORIGIN_X + c0 * CELL, ORIGIN_X + (c1 + 1) * CELL
        z0, z1 = ORIGIN_Z + r0 * CELL, ORIGIN_Z + (r1 + 1) * CELL
        for ci in range(c0, c1 + 2):
            add_node(lines, f"Grid_{hname}_C{ci}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                     xform_scale(0.06, 0.01, z1 - z0, ORIGIN_X + ci * CELL, 0.04, (z0 + z1) * 0.5), [
                         'material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")'
                     ])
        for ri in range(r0, r1 + 2):
            add_node(lines, f"Grid_{hname}_R{ri}", "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
                     xform_scale(x1 - x0, 0.01, 0.06, (x0 + x1) * 0.5, 0.04, ORIGIN_Z + ri * CELL), [
                         'material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")'
                     ])

    # ─── Stage ───
    add_node(lines, "Stage", ".", "Node3D")

    # 1. WaterAndRiverbed（保留热文件红线 RiverBedBody + HD2DRiverWater）
    add_node(lines, "WaterAndRiverbed", "Stage", "Node3D")
    add_node(lines, "RiverBed", "Stage/WaterAndRiverbed", "MeshInstance3D", xform_rot_y(0, 0, -1.25, 0), [
        'material_override = ExtResource("mat_riverbed")', 'mesh = SubResource("BoxMesh_riverbed")'
    ])
    add_node(lines, "RiverBedBody", "Stage/WaterAndRiverbed/RiverBed", "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "CollisionShape3D", "Stage/WaterAndRiverbed/RiverBed/RiverBedBody", "CollisionShape3D",
             extra=['shape = SubResource("BoxShape3D_riverbed")'])
    add_node(lines, "HD2DRiverWater", "Stage/WaterAndRiverbed", "MeshInstance3D", extra=[
        'material_override = ExtResource("mat_water")', "cast_shadow = 0", 'mesh = SubResource("PlaneMesh_water")'
    ])

    # 2. NorthWallAndWatergate（居中 6 格北水闸 col 5..10 + 12.5m 厚顶花岗岩城墙，100% 封死城外防刷怪穿帮）
    nw_p = "Stage/NorthWallAndWatergate"
    add_node(lines, "NorthWallAndWatergate", "Stage", "Node3D")
    # 居中北水闸：净宽 15.0m ([-7.5, +7.5] = 6 格 col 5..10)
    add_inst(lines, "NorthWatergate", nw_p, "mdl_watergate", xform_rot_y(0, 0.0, 0.0, -21.25, sx=3.0, sy=1.12, sz=1.1))
    wall_thick = 12.5
    wall_south_z = -HALF_L
    wall_cz = wall_south_z - wall_thick * 0.5
    wall_h = 5.8
    # 左右超厚花岗岩城墙（从门洞边 ±7.5 延伸至 ±44，顶部马道平齐、绝不露墙外）
    for side, sname in ((-1, "West"), (1, "East")):
        seg_w = 36.5
        cx = side * (7.5 + seg_w * 0.5)
        add_box(lines, f"NorthWallBase_{sname}", nw_p, seg_w, BANK_Y + 1.5, wall_thick + 0.4, "Mat_StoneDark", cx, (BANK_Y - 1.5) * 0.5, wall_cz)
        add_box(lines, f"NorthWallBody_{sname}", nw_p, seg_w, wall_h, wall_thick, "Mat_StoneWall", cx, BANK_Y + wall_h * 0.5, wall_cz)
        add_box(lines, f"NorthWallTop_{sname}", nw_p, seg_w, 0.28, wall_thick + 0.2, "Mat_Flagstone", cx, BANK_Y + wall_h + 0.14, wall_cz)
        add_box(lines, f"NorthWallParapet_{sname}", nw_p, seg_w, 0.58, 0.45, "Mat_StoneDark", cx, BANK_Y + wall_h + 0.45, wall_south_z - 0.24)
        # 敌台凸墩
        bx = side * 15.5
        add_box(lines, f"NorthBastion_{sname}", nw_p, 5.8, wall_h + 0.55, wall_thick + 1.0, "Mat_StoneWall", bx, BANK_Y + (wall_h + 0.55) * 0.5, wall_cz + 0.2)
        # 城墙静态碰撞体
        add_node(lines, f"NorthWallCol_{sname}", nw_p, "StaticBody3D", extra=["collision_mask = 0"])
        add_node(lines, "Col", f"{nw_p}/NorthWallCol_{sname}", "CollisionShape3D",
                 xform_scale(seg_w, wall_h + 2.0, wall_thick, cx, BANK_Y + wall_h * 0.5, wall_cz),
                 ['shape = SubResource("BoxShape3D_unit")'])
    # 水闸上方跨河宽厚石桥顶（与两侧厚城墙马道平齐封死）
    add_box(lines, "NorthGateTopBridge", nw_p, 16.5, 1.5, wall_thick, "Mat_StoneWall", 0.0, BANK_Y + wall_h - 0.65, wall_cz)
    add_box(lines, "NorthGateTopWalk", nw_p, 16.5, 0.28, wall_thick + 0.2, "Mat_Flagstone", 0.0, BANK_Y + wall_h + 0.14, wall_cz)
    add_box(lines, "NorthGatePlaque", nw_p, 6.4, 0.95, 0.30, "Mat_WoodDark", 0.0, BANK_Y + wall_h - 0.45, wall_south_z + 0.12)
    # 上游导流护桩
    add_node(lines, "UpstreamGuidePilings", nw_p, "Node3D")
    for pname, px, pz, rot in [
        ("GuidePiling_NW", -8.0, -23.5, 15), ("GuidePiling_NE", 8.0, -23.5, -22),
    ]:
        add_inst(lines, pname, f"{nw_p}/UpstreamGuidePilings", "mdl_piling", xform_rot_y(rot, px, 0.0, pz))

    # 3 & 4. 东西两岸（WestBankAndFortress / EastBankAndFortress：连续浙南马头墙民居 + 4 处亮灯嵌入港湾）
    for side, bank_name in ((-1, "WestBankAndFortress"), (1, "EastBankAndFortress")):
        bp = f"Stage/{bank_name}"
        add_node(lines, bank_name, "Stage", "Node3D")
        emb_p = f"{bp}/EmbankmentsAndPiers"
        add_node(lines, "EmbankmentsAndPiers", bp, "Node3D")
        res_p = f"{bp}/ResidentialDistrict"
        add_node(lines, "ResidentialDistrict", bp, "Node3D")

        face_east = (side == -1)
        inner_x = side * HALF_W             # ±20.0
        harbor_back_x = side * (HALF_W + 2.5)  # ±22.5（港湾横向深度 1 格 = 2.5m）
        house_rot = 90.0 if side == -1 else -90.0

        # 主河道沿河驳岸（在港湾口 row 2..4 [-15..-7.5] 和 row 10..12 [+5..+12.5] 断开）
        add_embankment_line_z(lines, "MainBank_N", emb_p, inner_x, -20.0, -15.0, face_east)
        add_embankment_line_z(lines, "MainBank_Mid", emb_p, inner_x, -7.5, 5.0, face_east)
        add_embankment_line_z(lines, "MainBank_S", emb_p, inner_x, 12.5, 20.0, face_east)

        # 两个内凹 1×3 港湾内壁 + 后壁河埠石阶
        for htag, z0, z1 in (("NW" if side == -1 else "NE", -15.0, -7.5), ("SW" if side == -1 else "SE", 5.0, 12.5)):
            x0, x1 = (harbor_back_x, inner_x) if side == -1 else (inner_x, harbor_back_x)
            add_embankment_line_x(lines, f"Harbor{htag}_NWall", emb_p, x0, x1, z0, face_south=True)
            add_embankment_line_x(lines, f"Harbor{htag}_SWall", emb_p, x0, x1, z1, face_south=False)
            add_embankment_line_z(lines, f"Harbor{htag}_BackN", emb_p, harbor_back_x, z0, z0 + 2.5, face_east)
            pier_x = harbor_back_x + side * 1.25
            pier_rot = -90.0 if side == -1 else 90.0
            add_inst(lines, f"HarborPier_{htag}", emb_p, "mdl_pier_4m", xform_rot_y(pier_rot, pier_x, 0.0, (z0 + z1) * 0.5))

        # 实心青石岸台与碰撞体（避开两个 1×3 港湾水面）
        bank_h = BANK_Y + 1.6
        bank_cy = (BANK_Y - 1.6) * 0.5
        # 外侧通长主台地 (±22.5..±45.0)
        add_box(lines, "Foundation_Outer", bp, 22.5, bank_h, 48.0, "Mat_Flagstone", side * 33.75, bank_cy, 0.0)
        add_node(lines, "OuterBankCol", bp, "StaticBody3D", extra=["collision_mask = 0"])
        add_node(lines, "Col", f"{bp}/OuterBankCol", "CollisionShape3D",
                 xform_scale(22.5, bank_h, 48.0, side * 33.75, bank_cy, 0.0), ['shape = SubResource("BoxShape3D_unit")'])
        # 三段凸出岸台 (±20.0..±22.5)
        for stag, z0, z1 in (("N", -20.0, -15.0), ("Mid", -7.5, 5.0), ("S", 12.5, 20.0)):
            zc, zl = (z0 + z1) * 0.5, z1 - z0
            add_box(lines, f"Foundation_Spur_{stag}", bp, 2.5, bank_h, zl, "Mat_Flagstone", side * 21.25, bank_cy, zc)
            add_node(lines, f"SpurCol_{stag}", bp, "StaticBody3D", extra=["collision_mask = 0"])
            add_node(lines, "Col", f"{bp}/SpurCol_{stag}", "CollisionShape3D",
                     xform_scale(2.5, bank_h, zl, side * 21.25, bank_cy, zc), ['shape = SubResource("BoxShape3D_unit")'])

        # ── 连续浙南马头墙民居群（按网页定稿高度防遮挡排布） ──
        # (a) 北段临水民居 (Z: -20..-15)
        add_zhenan_house(lines, "House_NorthCorner", res_p, side * 22.9, BANK_Y, -17.5,
                         w=4.4, d=4.0, h=3.4, rot_y=house_rot, stories=2, matou=True, warm_wall=True, add_collider=True)
        add_yard_props(lines, "Props_NorthCorner", res_p, inner_x + side * 0.55, BANK_Y, -17.5)

        # (b) 中段 12.5m 繁华临水街区 (Z: -7.5..+5.0)：北首压低为 1 层不遮挡北港湾船只，中南段错落起 2 层茶楼 + 古榕树
        add_zhenan_house(lines, "House_Mid_1", res_p, side * 23.0, BANK_Y, -5.2,
                         w=4.2, d=3.8, h=2.4, rot_y=house_rot, stories=1, matou=False, warm_wall=True, add_collider=True)
        add_zhenan_house(lines, "House_Mid_2", res_p, side * 23.0, BANK_Y, -1.0,
                         w=4.2, d=4.0, h=3.0, rot_y=house_rot, stories=2, matou=True, warm_wall=False, add_collider=True)
        add_zhenan_house(lines, "House_Mid_3", res_p, side * 23.0, BANK_Y, 3.0,
                         w=3.8, d=3.8, h=2.7, rot_y=house_rot, stories=1, matou=True, warm_wall=True, add_collider=True)
        add_tree(lines, "BanyanTree_Mid", res_p, inner_x + side * 0.72, BANK_Y, 0.8, s=0.78)
        add_yard_props(lines, "Props_Mid", res_p, inner_x + side * 0.55, BANK_Y, -3.5)

        # (c) 南段拐角临水民居 (Z: +12.5..+20.0)：压低檐口不遮挡南港湾船只
        add_zhenan_house(lines, "House_SouthCorner", res_p, side * 23.1, BANK_Y, 16.8,
                         w=5.8, d=3.8, h=2.2, rot_y=house_rot, stories=1, matou=False, warm_wall=True, add_collider=True)
        add_yard_props(lines, "Props_SouthCorner", res_p, inner_x + side * 0.55, BANK_Y, 15.8)

        # (d) 两个嵌入港湾正门民居（亮灯木门派兵入口）+ 左右无缝配房
        for hi, (htag, cz) in enumerate((("NW" if side == -1 else "NE", -11.25), ("SW" if side == -1 else "SE", 8.75))):
            add_zhenan_house(lines, f"HarborHouse_{htag}", res_p, harbor_back_x + side * 3.1, BANK_Y, cz,
                             w=5.6, d=4.2, h=3.2, rot_y=house_rot, stories=2 if hi == 0 else 1,
                             matou=True, open_door=True, warm_wall=True)
            add_yard_props(lines, f"HarborYardProps_{htag}", res_p, harbor_back_x + side * 0.65, BANK_Y, cz - 2.2)

        # (e) 二排纵深民居街区（±33.5，作为弹性微跟随余边缓冲）
        for bi, bz in enumerate((-15.0, -9.0, -3.0, 3.0, 9.0, 15.0)):
            add_zhenan_house(lines, f"BackHouse_{bi}", res_p, side * (33.5 + (bi % 2) * 1.4), BANK_Y + 0.4, bz,
                             w=5.4, d=4.4, h=3.5, rot_y=house_rot, stories=2 if bi % 2 == 0 else 1,
                             matou=True, warm_wall=(bi % 2 == 0))
            if bi % 2 == 0:
                add_tree(lines, f"BackTree_{bi}", res_p, side * 29.8, BANK_Y, bz + 2.6, s=1.05)

    # 5. OptionalCentralPier（默认隐藏且碰撞禁用，供一键开关对比有岛/无岛）
    cp_p = "Stage/OptionalCentralPier"
    add_node(lines, "OptionalCentralPier", "Stage", "Node3D", extra=["visible = false"])
    add_box(lines, "PierBase", cp_p, 4.9, 2.2, 7.4, "Mat_StoneWall", 0.0, PIER_TOP_Y - 1.1, -1.25)
    add_box(lines, "PierTop", cp_p, 5.0, 0.16, 7.5, "Mat_Flagstone", 0.0, PIER_TOP_Y - 0.08, -1.25)
    add_node(lines, "PierCollider", cp_p, "StaticBody3D", extra=["collision_mask = 0"])
    add_node(lines, "Col", f"{cp_p}/PierCollider", "CollisionShape3D",
             xform_scale(5.0, 2.2, 7.5, 0.0, PIER_TOP_Y - 1.1, -1.25),
             ['shape = SubResource("BoxShape3D_unit")', "disabled = true"])

    # 6. SouthDefenseLine（南岸退台贴水低屋檐 + 极低平板青石桥 + 暖红警戒浮标：0 遮挡水面且封死底边）
    sd_p = "Stage/SouthDefenseLine"
    add_node(lines, "SouthDefenseLine", "Stage", "Node3D")
    # 警戒红线与浮标
    add_node(lines, "DefenseLineRibbon", sd_p, "MeshInstance3D",
             xform_scale(GRID_COLS * CELL - 0.6, 0.02, 0.28, 0.0, 0.05, HALF_L - 0.25), [
                 'material_override = SubResource("StandardMaterial3D_defense_line")',
                 "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")'
             ])
    for bi in range(-7, 8):
        bx = bi * 2.6
        add_node(lines, f"DefenseBuoy_{bi + 7}", sd_p, "MeshInstance3D",
                 xform_rot_y(0, bx, 0.14, HALF_L - 0.25), [
                     'material_override = SubResource("StandardMaterial3D_defense_buoy")',
                     'mesh = SubResource("CylinderMesh_buoy")'
                 ])
    # 左右南岸微沉低地基（中间留 15m 水巷）
    s_bank_h = SOUTH_BANK_Y + 1.8
    s_bank_cy = (SOUTH_BANK_Y - 1.8) * 0.5
    for side, sname in ((-1, "West"), (1, "East")):
        add_box(lines, f"SouthBankBase_{sname}", sd_p, 26.0, s_bank_h, 18.0, "Mat_Flagstone", side * 20.5, s_bank_cy, HALF_L + 9.0)
    # 中央极低江南平板青石桥（退后至 Z = +22.0，桥面顶仅 Y=0.95m，零遮挡水面）
    bridge_z = HALF_L + 2.0
    add_box(lines, "SouthFlatBridgeDeck", sd_p, 16.5, 0.32, 2.8, "Mat_Flagstone", 0.0, 0.92, bridge_z)
    add_box(lines, "SouthFlatBridgeCurbN", sd_p, 16.3, 0.24, 0.22, "Mat_StoneWall", 0.0, 1.18, bridge_z - 1.25)
    add_box(lines, "SouthFlatBridgeCurbS", sd_p, 16.3, 0.24, 0.22, "Mat_StoneWall", 0.0, 1.18, bridge_z + 1.25)
    for pi, px in enumerate((-3.8, 3.8)):
        add_box(lines, f"SouthBridgePier_{pi}", sd_p, 0.85, 2.5, 2.9, "Mat_StoneDark", px, -0.35, bridge_z)
    # 退台贴水低矮南岸民居（向南退后 4.8m、檐口压低，零遮挡 row 15 水面且严密封死底边画框）
    for si, (sx, sz, sw, sh, od) in enumerate([
        (-10.5, HALF_L + 4.8, 5.6, 1.95, True),
        (-16.5, HALF_L + 4.8, 5.8, 2.10, True),
        (-22.8, HALF_L + 4.8, 6.0, 2.20, False),
        (10.5,  HALF_L + 4.8, 5.6, 1.95, True),
        (16.5,  HALF_L + 4.8, 5.8, 2.10, True),
        (22.8,  HALF_L + 4.8, 6.0, 2.20, False),
    ]):
        add_zhenan_house(lines, f"SouthFrontHouse_{si}", sd_p, sx, SOUTH_BANK_Y, sz,
                         w=sw, d=4.0, h=sh, rot_y=180.0, stories=1, matou=False, open_door=od, warm_wall=(si % 2 == 0))
    # 更南侧二排大宅封死底端深处水巷
    add_zhenan_house(lines, "SouthDeepHall_Center", sd_p, 0.0, SOUTH_BANK_Y, HALF_L + 13.5,
                     w=13.0, d=4.2, h=3.2, rot_y=180.0, stories=2, matou=True, open_door=True, warm_wall=True)

    # 7. ScaleReferenceUnits（4 港湾静态参考船：半截露在主河道内 + 汤和主角 + 演武靶，保留热文件红线）
    su_p = "Stage/ScaleReferenceUnits"
    add_node(lines, "ScaleReferenceUnits", "Stage", "Node3D")
    add_inst(lines, "RefFerry_HarborNW", su_p, "mdl_ferry", xform_rot_y(-90, -20.0, WATER_Y, -11.25))
    add_inst(lines, "RefFerry_HarborSW", su_p, "mdl_ferry", xform_rot_y(-90, -20.0, WATER_Y, 8.75))
    add_inst(lines, "RefFerry_HarborNE", su_p, "mdl_ferry", xform_rot_y(90, 20.0, WATER_Y, -11.25))
    add_inst(lines, "RefFerry_HarborSE", su_p, "mdl_ferry", xform_rot_y(90, 20.0, WATER_Y, 8.75))
    add_inst(lines, "TangHe_Actor", su_p, "actor_tanghe", xform_rot_y(0, -20.0, DECK_Y + 0.06, 8.75))
    add_inst(lines, "TrainingDummy", su_p, "actor_dummy", xform_rot_y(0, -21.2, BANK_Y, -17.5))

    # 8. AtmosphereFX（GodRays + FloatingMotes + 港湾与防线暖灯）
    lines.append("""
[node name="AtmosphereFX" type="Node3D" parent="." unique_id=569389595]

[node name="GodRays" type="Node3D" parent="AtmosphereFX" unique_id=1833133219]

[node name="GodRay_Watergate" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=606039935]
transform = Transform3D(0.84702235, 0.3771215, -0.37460572, -0.40673557, 0.9135499, 0, 0.34221923, 0.15236697, 0.9271817, 0, 7.5, -17.0)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="GodRay_Center" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=1183018412]
transform = Transform3D(1.0164273, 0.41483122, -0.37460572, -0.48808292, 1.004899, 0, 0.41066328, 0.16760269, 0.9271817, 0.5, 7.8, 0.0)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="FloatingMotes" type="GPUParticles3D" parent="AtmosphereFX" unique_id=34369972]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3.6, 0.0)
amount = 90
lifetime = 8.0
preprocess = 6.0
visibility_aabb = AABB(-36, -4, -34, 72, 12, 68)
process_material = SubResource("ParticleProcessMaterial_motes")
draw_pass_1 = SubResource("QuadMesh_mote")""")

    lt_p = "AtmosphereFX/Lanterns"
    add_node(lines, "Lanterns", "AtmosphereFX", "Node3D")
    add_lantern(lines, "Lantern_HarborNW", lt_p, -22.9, BANK_Y, -11.25, rot_y=0.0)
    add_lantern(lines, "Lantern_HarborSW", lt_p, -22.9, BANK_Y, 8.75, rot_y=0.0, shadow=True)
    add_lantern(lines, "Lantern_HarborNE", lt_p, 22.9, BANK_Y, -11.25, rot_y=180.0)
    add_lantern(lines, "Lantern_HarborSE", lt_p, 22.9, BANK_Y, 8.75, rot_y=180.0)
    add_lantern(lines, "Lantern_GateW", lt_p, -7.8, BANK_Y + 3.2, -19.8, rot_y=0.0)
    add_lantern(lines, "Lantern_GateE", lt_p, 7.8, BANK_Y + 3.2, -19.8, rot_y=180.0)
    add_lantern(lines, "Lantern_SouthBridgeW", lt_p, -7.5, SOUTH_BANK_Y, HALF_L + 1.2, rot_y=0.0)
    add_lantern(lines, "Lantern_SouthBridgeE", lt_p, 7.5, SOUTH_BANK_Y, HALF_L + 1.2, rot_y=180.0)

    # 9. PostProcess, ImpactFrameOverlay & DebugHUD（100% 保留热文件红线）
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
text = "《一舟两岸》1558 永昌堡主战场 · 16×16 无岛格局 (8°准正交+方案A弹性微跟随)"
""")
    return "\n".join(lines) + "\n"


def main():
    content = build_scene()
    SCENE_PATH.write_text(content, encoding="utf-8")
    print(f"[OK] Generated 16x16 No-Island map: {SCENE_PATH} ({len(content.splitlines())} lines)")


if __name__ == "__main__":
    main()
