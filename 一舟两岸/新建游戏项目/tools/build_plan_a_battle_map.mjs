import fs from "node:fs";
import path from "node:path";

const SCENE_PATH = "f:\\比赛\\一舟两岸\\新建游戏项目\\scenes\\yongchang_battle_map.tscn";

const CELL = 2.5;
const GRID_COLS = 16;
const GRID_ROWS = 16;
const ORIGIN_X = -20.0;
const ORIGIN_Z = -20.0;
const HALF_W = GRID_COLS * CELL * 0.5;   // 20.0
const HALF_L = GRID_ROWS * CELL * 0.5;   // 20.0
const WATER_Y = 0.0;
const DECK_Y = 0.48;
const PIER_TOP_Y = 0.65;
const BANK_Y = 1.45;
const SOUTH_BANK_Y = 0.55;

function uid(key) {
  let h = 0x811c9dc5;
  for (let i = 0; i < key.length; i++) {
    h ^= key.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return ((h >>> 0) & 0x7fffffff) || 1;
}

const fmtNum = (v) => (Math.abs(v) < 1e-6 ? "0" : String(Number(v.toFixed(5))));

function xformRotY(deg, x, y, z, sx = 1, sy = 1, sz = 1) {
  const rad = (deg * Math.PI) / 180;
  const c = Math.cos(rad), s = Math.sin(rad);
  const vals = [c * sx, 0, s * sz, 0, sy, 0, -s * sx, 0, c * sz, x, y, z];
  return `Transform3D(${vals.map(fmtNum).join(", ")})`;
}

function xformScale(sx, sy, sz, x, y, z) {
  const vals = [sx, 0, 0, 0, sy, 0, 0, 0, sz, x, y, z];
  return `Transform3D(${vals.map(fmtNum).join(", ")})`;
}

function nodeHeader(name, parent, ntype = null, inst = null) {
  const u = uid(`${parent}/${name}`);
  const parts = [`name="${name}"`];
  if (ntype) parts.push(`type="${ntype}"`);
  parts.push(`parent="${parent}"`);
  parts.push(`unique_id=${u}`);
  if (inst) parts.push(`instance=ExtResource("${inst}")`);
  return `[node ${parts.join(" ")}]`;
}

function addInst(lines, name, parent, inst, tf, extra = null) {
  lines.push("", nodeHeader(name, parent, null, inst), `transform = ${tf}`);
  if (extra) lines.push(...extra);
}

function addNode(lines, name, parent, ntype, tf = null, extra = null) {
  lines.push("", nodeHeader(name, parent, ntype));
  if (tf) lines.push(`transform = ${tf}`);
  if (extra) lines.push(...extra);
}

function addBox(lines, name, parent, sx, sy, sz, matSub, x, y, z, rotY = 0, cast = 1) {
  const extra = [`material_override = SubResource("${matSub}")`, 'mesh = SubResource("BoxMesh_unit")'];
  if (cast === 0) extra.splice(1, 0, "cast_shadow = 0");
  const tf = Math.abs(rotY) > 1e-4 ? xformRotY(rotY, x, y, z, sx, sy, sz) : xformScale(sx, sy, sz, x, y, z);
  addNode(lines, name, parent, "MeshInstance3D", tf, extra);
}

function addLantern(lines, name, parent, x, y, z, rotY = 0, shadow = false) {
  const lp = `${parent}/${name}`;
  addNode(lines, name, parent, "Node3D", xformRotY(rotY, x, y, z));
  addNode(lines, "Post", lp, "MeshInstance3D", xformRotY(0, 0, 1.15, 0), ['material_override = ExtResource("mat_lantern_wood")', 'mesh = SubResource("BoxMesh_lantern_post")']);
  addNode(lines, "Arm", lp, "MeshInstance3D", xformRotY(0, 0.24, 2.22, 0), ['material_override = ExtResource("mat_lantern_wood")', 'mesh = SubResource("BoxMesh_lantern_arm")']);
  addNode(lines, "CapTop", lp, "MeshInstance3D", xformRotY(0, 0.46, 2.02, 0), ['material_override = ExtResource("mat_lantern_wood")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_lantern_cap")']);
  addNode(lines, "CapBot", lp, "MeshInstance3D", xformRotY(0, 0.46, 1.58, 0), ['material_override = ExtResource("mat_lantern_wood")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_lantern_cap")']);
  addNode(lines, "LanternCore", lp, "MeshInstance3D", xformRotY(0, 0.46, 1.80, 0), ['material_override = ExtResource("mat_lantern_glow")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_lantern_core")']);
  const extra = ["light_color = Color(1, 0.64, 0.26, 1)", "light_energy = 1.25", "omni_range = 13.5", "omni_attenuation = 1.25"];
  if (shadow) extra.splice(2, 0, "shadow_enabled = true", "shadow_bias = 0.08");
  addNode(lines, "LanternLight", lp, "OmniLight3D", xformRotY(0, 0.46, 1.76, 0), extra);
}

function addZhenanHouse(lines, name, parent, { x, y, z, w = 4.6, d = 4.0, h = 3.2, rotY = 0, stories = 1, matou = true, openDoor = false, warmWall = true, addCollider = false }) {
  const hp = `${parent}/${name}`;
  addNode(lines, name, parent, "Node3D", xformRotY(rotY, x, y, z));
  const totalH = stories === 2 ? h * 1.55 : h;
  const wallMat = warmWall ? "Mat_PlasterWarm" : "Mat_PlasterCool";
  const roofMat = warmWall ? "Mat_RoofTile" : "Mat_RoofTileDark";

  addBox(lines, "StonePlinth", hp, w + 0.16, 0.50, d + 0.16, "Mat_StoneDark", 0, 0.25, 0);
  addBox(lines, "WallBody", hp, w, totalH, d, wallMat, 0, 0.50 + totalH * 0.5, 0);

  const px = w * 0.5 - 0.05, pz = d * 0.5 - 0.05;
  [[-px, -pz], [px, -pz], [-px, pz], [px, pz]].forEach(([cx, cz], idx) => {
    addBox(lines, `Pillar_${idx}`, hp, 0.18, totalH, 0.18, "Mat_WoodDark", cx, 0.50 + totalH * 0.5, cz);
  });
  if (stories === 2) addBox(lines, "MidBeam", hp, w + 0.24, 0.18, d + 0.24, "Mat_WoodDark", 0, 0.50 + h * 0.82, 0);

  if (openDoor) {
    addBox(lines, "DoorFrame", hp, 1.75, 2.15, 0.18, "Mat_WoodDark", 0, 0.50 + 1.07, d * 0.5 + 0.03);
    addBox(lines, "DoorGlow", hp, 1.38, 1.92, 0.10, "Mat_DoorGlow", 0, 0.50 + 0.96, d * 0.5 + 0.08, 0, 0);
    addBox(lines, "Lintel", hp, 1.95, 0.30, 0.20, "Mat_WoodDark", 0, 0.50 + 2.28, d * 0.5 + 0.10);
  } else {
    addBox(lines, "DoorWood", hp, 1.10, 1.85, 0.12, "Mat_WoodDark", -w * 0.18, 0.50 + 0.92, d * 0.5 + 0.03);
    addBox(lines, "WindowFrame", hp, 1.05, 0.90, 0.12, "Mat_WoodDark", w * 0.22, 0.50 + 1.50, d * 0.5 + 0.03);
    addBox(lines, "WindowGlow", hp, 0.84, 0.68, 0.08, "Mat_WindowGlow", w * 0.22, 0.50 + 1.50, d * 0.5 + 0.07, 0, 0);
  }
  if (stories === 2) {
    const wy = 0.50 + totalH - 1.05;
    [-w * 0.24, w * 0.24].forEach((wx, wi) => {
      addBox(lines, `UpWinF_${wi}`, hp, 1.02, 0.86, 0.12, "Mat_WoodDark", wx, wy, d * 0.5 + 0.03);
      addBox(lines, `UpWinG_${wi}`, hp, 0.82, 0.66, 0.08, "Mat_WindowGlow", wx, wy, d * 0.5 + 0.07, 0, 0);
    });
  }

  const eaveY = 0.50 + totalH;
  const roofH = Math.min(2.0, d * 0.42);
  const roofW = w + (matou ? 0.14 : 0.72);
  const roofD = d + 0.82;
  addNode(lines, "RoofPrism", hp, "MeshInstance3D", xformRotY(90, 0, eaveY + roofH * 0.5 - 0.04, 0, roofD, roofH, roofW), [
    `material_override = SubResource("${roofMat}")`, 'mesh = SubResource("PrismMesh_unit")'
  ]);
  addBox(lines, "RoofRidge", hp, roofW + 0.12, 0.24, 0.26, "Mat_RidgeWhite", 0, eaveY + roofH + 0.05, 0);

  if (matou) {
    [-w * 0.5 - 0.08, w * 0.5 + 0.08].forEach((sx, si) => {
      [
        [d + 0.42, 0.65, eaveY + 0.30],
        [d * 0.66, 0.72, eaveY + 0.92],
        [d * 0.34, 0.65, eaveY + 1.54],
      ].forEach(([dw, th, ty], ti) => {
        addBox(lines, `Matou_${si}_${ti}`, hp, 0.24, th, dw, wallMat, sx, ty, 0);
        addBox(lines, `MatouCap_${si}_${ti}`, hp, 0.32, 0.12, dw + 0.16, "Mat_RoofTileDark", sx, ty + th * 0.5 + 0.05, 0);
      });
    });
  }

  if (addCollider) {
    addNode(lines, "HouseBody", hp, "StaticBody3D", null, ["collision_mask = 0"]);
    addNode(lines, "Col", `${hp}/HouseBody`, "CollisionShape3D", xformScale(w, totalH + 0.5, d, 0, (totalH + 0.5) * 0.5, 0), ['shape = SubResource("BoxShape3D_unit")']);
  }
}

function addTree(lines, name, parent, x, y, z, s = 1.0) {
  const tp = `${parent}/${name}`;
  addNode(lines, name, parent, "Node3D", xformScale(s, s, s, x, y, z));
  addBox(lines, "Trunk", tp, 0.42, 2.4, 0.42, "Mat_WoodDark", 0, 1.2, 0);
  addNode(lines, "CanopyMain", tp, "MeshInstance3D", xformScale(2.6, 1.75, 2.5, 0, 2.85, 0), ['material_override = SubResource("Mat_Foliage1")', 'mesh = SubResource("SphereMesh_unit")']);
  addNode(lines, "CanopySideA", tp, "MeshInstance3D", xformScale(1.85, 1.4, 1.85, -0.95, 2.35, 0.45), ['material_override = SubResource("Mat_Foliage2")', 'mesh = SubResource("SphereMesh_unit")']);
  addNode(lines, "CanopySideB", tp, "MeshInstance3D", xformScale(1.9, 1.4, 1.8, 0.95, 2.45, -0.35), ['material_override = SubResource("Mat_Foliage1")', 'mesh = SubResource("SphereMesh_unit")']);
}

function addYardProps(lines, prefix, parent, x, y, z) {
  const pp = `${parent}/${prefix}`;
  addNode(lines, prefix, parent, "Node3D", xformRotY(0, x, y, z));
  addNode(lines, "Barrel", pp, "MeshInstance3D", xformScale(0.55, 0.68, 0.55, 0, 0.34, -0.5), ['material_override = SubResource("Mat_WoodWarm")', 'mesh = SubResource("CylinderMesh_unit")']);
  addNode(lines, "ClayJar", pp, "MeshInstance3D", xformScale(0.52, 0.62, 0.52, 0.15, 0.31, 0.35), ['material_override = SubResource("Mat_ClayJar")', 'mesh = SubResource("SphereMesh_unit")']);
  addBox(lines, "Crate", pp, 0.72, 0.52, 0.56, "Mat_WoodWarm", -0.1, 0.26, 1.05);
}

function addEmbankmentZ(lines, prefix, parent, x, zStart, zEnd, faceEast) {
  let idx = 0, cur = zStart;
  while (cur < zEnd - 0.05) {
    const rem = Number((zEnd - cur).toFixed(4));
    idx++;
    const yOff = idx % 2 === 0 ? -0.008 : -0.004;
    if (rem >= 4.95) {
      if (faceEast) addInst(lines, `${prefix}_${idx}`, parent, "mdl_emb_4m", xformRotY(-90, x, yOff, cur, 1.0, 1.22, 1.0));
      else addInst(lines, `${prefix}_${idx}`, parent, "mdl_emb_4m", xformRotY(90, x, yOff, cur + 5.0, 1.0, 1.22, 1.0));
      cur += 5.0;
    } else {
      for (let sub = 0; sub < 2; sub++) {
        const sz = cur + sub * 1.25;
        if (faceEast) addInst(lines, `${prefix}_${idx}_${sub}`, parent, "mdl_emb_cap_r", xformRotY(-90, x, yOff - 0.004, sz, 1.0, 1.22, 1.0));
        else addInst(lines, `${prefix}_${idx}_${sub}`, parent, "mdl_emb_cap_l", xformRotY(90, x, yOff - 0.004, sz + 1.25, 1.0, 1.22, 1.0));
      }
      cur += 2.5;
    }
  }
}

function addEmbankmentX(lines, prefix, parent, xStart, xEnd, z, faceSouth) {
  let idx = 0, cur = xStart;
  while (cur < xEnd - 0.05) {
    const rem = Number((xEnd - cur).toFixed(4));
    idx++;
    const yOff = idx % 2 === 0 ? -0.006 : -0.003;
    if (rem >= 4.95) {
      if (faceSouth) addInst(lines, `${prefix}_${idx}`, parent, "mdl_emb_4m", xformRotY(180, cur + 5.0, yOff, z, 1.0, 1.22, 1.0));
      else addInst(lines, `${prefix}_${idx}`, parent, "mdl_emb_4m", xformRotY(0, cur, yOff, z, 1.0, 1.22, 1.0));
      cur += 5.0;
    } else {
      for (let sub = 0; sub < 2; sub++) {
        const sx = cur + sub * 1.25;
        if (faceSouth) addInst(lines, `${prefix}_${idx}_${sub}`, parent, "mdl_emb_cap_l", xformRotY(180, sx + 1.25, yOff - 0.004, z, 1.0, 1.22, 1.0));
        else addInst(lines, `${prefix}_${idx}_${sub}`, parent, "mdl_emb_cap_r", xformRotY(0, sx, yOff - 0.004, z, 1.0, 1.22, 1.0));
      }
      cur += 2.5;
    }
  }
}

const lines = [];
lines.push('[gd_scene format=3 uid="uid://26wmxe32peie"]', "");
const extRes = [
  ["PackedScene", null, "res://scenes/actors/training_dummy.tscn", "actor_dummy"],
  ["PackedScene", null, "res://scenes/actors/tanghe_pixel_actor.tscn", "actor_tanghe"],
  ["CameraAttributesPractical", null, "res://assets/materials/battle_camera_attributes.tres", "cam_attr"],
  ["Environment", "uid://c8j6lqjm8ky68", "res://assets/materials/battle_hd2d_environment.tres", "env_battle"],
  ["Material", "uid://c4aeluc1xmnqu", "res://assets/materials/battle_construction_stone.tres", "mat_const_stone"],
  ["Material", null, "res://assets/materials/battle_god_rays.tres", "mat_god_rays"],
  ["Material", null, "res://assets/materials/battle_grid_line.tres", "mat_grid"],
  ["Material", "uid://b63mkub1qphl3", "res://assets/materials/battle_lantern_glow.tres", "mat_lantern_glow"],
  ["Material", null, "res://assets/materials/lantern_wood.tres", "mat_lantern_wood"],
  ["Material", null, "res://assets/materials/battle_hd2d_post.tres", "mat_post"],
  ["Material", null, "res://assets/materials/riverbed_dark.tres", "mat_riverbed"],
  ["Material", null, "res://assets/materials/battle_water_hd2d.tres", "mat_water"],
  ["PackedScene", null, "res://scenes/placeables/embankment/embankment_straight_4m.tscn", "mdl_emb_4m"],
  ["PackedScene", null, "res://scenes/placeables/embankment/embankment_end_cap_l.tscn", "mdl_emb_cap_l"],
  ["PackedScene", null, "res://scenes/placeables/embankment/embankment_end_cap_r.tscn", "mdl_emb_cap_r"],
  ["PackedScene", null, "res://scenes/placeables/ferry/jiajing_ferry_astra.tscn", "mdl_ferry"],
  ["PackedScene", null, "res://scenes/placeables/pier/waterfront_pier_4m.tscn", "mdl_pier_4m"],
  ["PackedScene", null, "res://scenes/placeables/props/river_piling_cluster.tscn", "mdl_piling"],
  ["PackedScene", null, "res://scenes/placeables/watergate/yongchang_watergate.tscn", "mdl_watergate"],
  ["Script", "uid://djeoi6u2v2bd5", "res://scripts/yongchang_battle_map.gd", "script_battle"],
  ["Texture2D", "uid://b70t8nuck2osf", "res://assets/materials/mote_soft_dot.tres", "tex_mote"],
  ["PackedScene", null, "res://scenes/vfx/impact_frame_overlay.tscn", "vfx_impact_overlay"],
];
for (const [rtype, ruid, rpath, rid] of extRes) {
  lines.push(ruid ? `[ext_resource type="${rtype}" uid="${ruid}" path="${rpath}" id="${rid}"]` : `[ext_resource type="${rtype}" path="${rpath}" id="${rid}"]`);
}

lines.push(`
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
corner_radius_bottom_left = 4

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
far = 750.0`);

// GameplayInterface
addNode(lines, "GameplayInterface", ".", "Node3D");
addNode(lines, "RiverGridConfig", "GameplayInterface", "Marker3D", xformRotY(0, ORIGIN_X, 0, ORIGIN_Z), [
  'metadata/layout_plan = "A_16x16_NoIsland"',
  `metadata/cell_size = ${CELL}`,
  `metadata/cols = ${GRID_COLS}`,
  `metadata/rows = ${GRID_ROWS}`,
  "metadata/upstream_rows = PackedInt32Array(-3, -2)",
  "metadata/watergate_row = -1",
  "metadata/watergate_cols = PackedInt32Array(5, 6, 7, 8, 9, 10)",
  "metadata/central_pier_cols = PackedInt32Array()",
  "metadata/central_pier_rows = PackedInt32Array()",
  `metadata/defense_line_z = ${HALF_L}`,
  `metadata/water_y = ${WATER_Y}`,
  `metadata/deck_y = ${DECK_Y}`,
  `metadata/pier_top_y = ${PIER_TOP_Y}`,
  `metadata/bank_y = ${BANK_Y}`,
  "metadata/flow_direction = Vector3(0, 0, 1)",
]);

addNode(lines, "EnemySpawnPoints", "GameplayInterface", "Node3D");
for (const col of [5, 6, 7, 8, 9, 10]) {
  const wx = ORIGIN_X + (col + 0.5) * CELL;
  const wz = ORIGIN_Z + (-2.5) * CELL;
  addNode(lines, `Spawn_Upstream_Col${col}`, "GameplayInterface/EnemySpawnPoints", "Marker3D", xformRotY(0, wx, 0, wz), [
    `metadata/grid_col = ${col}`, "metadata/grid_row = -3", 'metadata/gated_by = "NorthWatergate"'
  ]);
}

addNode(lines, "HarborBases", "GameplayInterface", "Node3D");
const harbors = [
  ["Harbor_NW", -2, -1, 2, 4, -26.5, -11.25, "west"],
  ["Harbor_SW", -2, -1, 10, 12, -26.5, 8.75, "west"],
  ["Harbor_NE", 16, 17, 2, 4, 26.5, -11.25, "east"],
  ["Harbor_SE", 16, 17, 10, 12, 26.5, 8.75, "east"],
];
for (const [hname, c0, c1, r0, r1, dx, dz, side] of harbors) {
  const cx = ORIGIN_X + ((c0 + c1) * 0.5 + 0.5) * CELL;
  const cz = ORIGIN_Z + ((r0 + r1) * 0.5 + 0.5) * CELL;
  addNode(lines, hname, "GameplayInterface/HarborBases", "Marker3D", xformRotY(0, cx, 0, cz), [
    `metadata/col_start = ${c0}`, `metadata/col_end = ${c1}`, `metadata/row_start = ${r0}`, `metadata/row_end = ${r1}`,
    `metadata/side = "${side}"`, `metadata/dispatch_pos = Vector3(${dx}, ${BANK_Y}, ${dz})`
  ]);
}

addNode(lines, "WatergateControl", "GameplayInterface", "Node3D");
addNode(lines, "GateTrigger_NorthCenter", "GameplayInterface/WatergateControl", "Marker3D", xformRotY(0, 0, 0, -21.25), [
  "metadata/blocked_cols = PackedInt32Array(5, 6, 7, 8, 9, 10)", "metadata/grid_row = -1", 'metadata/linked_gate = "NorthWatergate"'
]);

addNode(lines, "HomeBaseAnchors", "GameplayInterface", "Node3D");
addNode(lines, "TangHe_Spawn", "GameplayInterface/HomeBaseAnchors", "Marker3D", xformRotY(0, -22.5, DECK_Y + 0.08, -11.25), ['metadata/role = "tanghe_spawn_nw_ferry"']);
addNode(lines, "DownstreamDefenseLine", "GameplayInterface/HomeBaseAnchors", "Marker3D", xformRotY(0, 0, 0, HALF_L), [
  `metadata/exit_z = ${HALF_L}`, `metadata/exit_row = ${GRID_ROWS}`, "metadata/defense_hp = 3"
]);

addNode(lines, "GridSubtleGuides", "GameplayInterface", "Node3D", null, ["visible = false"]);
for (let c = 0; c <= GRID_COLS; c++) {
  addNode(lines, `GridColLine_${c}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
    xformScale(0.06, 0.01, GRID_ROWS * CELL + 7.5, ORIGIN_X + c * CELL, 0.04, -3.75),
    ['material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
}
for (let r = -3; r <= GRID_ROWS; r++) {
  addNode(lines, `GridRowLine_${r + 3}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
    xformScale(GRID_COLS * CELL, 0.01, 0.06, 0, 0.04, ORIGIN_Z + r * CELL),
    ['material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
}
for (const [hname, c0, c1, r0, r1] of harbors) {
  const x0 = ORIGIN_X + c0 * CELL, x1 = ORIGIN_X + (c1 + 1) * CELL;
  const z0 = ORIGIN_Z + r0 * CELL, z1 = ORIGIN_Z + (r1 + 1) * CELL;
  for (let ci = c0; ci <= c1 + 1; ci++) {
    addNode(lines, `Grid_${hname}_C${ci}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
      xformScale(0.06, 0.01, z1 - z0, ORIGIN_X + ci * CELL, 0.04, (z0 + z1) * 0.5),
      ['material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
  }
  for (let ri = r0; ri <= r1 + 1; ri++) {
    addNode(lines, `Grid_${hname}_R${ri}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
      xformScale(x1 - x0, 0.01, 0.06, (x0 + x1) * 0.5, 0.04, ORIGIN_Z + ri * CELL),
      ['material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
  }
}

// Stage
addNode(lines, "Stage", ".", "Node3D");
addNode(lines, "WaterAndRiverbed", "Stage", "Node3D");
addNode(lines, "RiverBed", "Stage/WaterAndRiverbed", "MeshInstance3D", xformRotY(0, 0, -1.25, 0), ['material_override = ExtResource("mat_riverbed")', 'mesh = SubResource("BoxMesh_riverbed")']);
addNode(lines, "RiverBedBody", "Stage/WaterAndRiverbed/RiverBed", "StaticBody3D", null, ["collision_mask = 0"]);
addNode(lines, "CollisionShape3D", "Stage/WaterAndRiverbed/RiverBed/RiverBedBody", "CollisionShape3D", null, ['shape = SubResource("BoxShape3D_riverbed")']);
addNode(lines, "HD2DRiverWater", "Stage/WaterAndRiverbed", "MeshInstance3D", null, ['material_override = ExtResource("mat_water")', "cast_shadow = 0", 'mesh = SubResource("PlaneMesh_water")']);

// NorthWallAndWatergate
const nwP = "Stage/NorthWallAndWatergate";
addNode(lines, "NorthWallAndWatergate", "Stage", "Node3D");
addInst(lines, "NorthWatergate", nwP, "mdl_watergate", xformRotY(0, 0, 0, -21.25, 3.0, 1.12, 1.1));
const wallThick = 12.5, wallSouthZ = -HALF_L, wallCz = wallSouthZ - wallThick * 0.5, wallH = 5.8;
for (const [side, sname] of [[-1, "West"], [1, "East"]]) {
  const segW = 36.5, cx = side * (7.5 + segW * 0.5);
  addBox(lines, `NorthWallBase_${sname}`, nwP, segW, BANK_Y + 1.5, wallThick + 0.4, "Mat_StoneDark", cx, (BANK_Y - 1.5) * 0.5, wallCz);
  addBox(lines, `NorthWallBody_${sname}`, nwP, segW, wallH, wallThick, "Mat_StoneWall", cx, BANK_Y + wallH * 0.5, wallCz);
  addBox(lines, `NorthWallTop_${sname}`, nwP, segW, 0.28, wallThick + 0.2, "Mat_Flagstone", cx, BANK_Y + wallH + 0.14, wallCz);
  addBox(lines, `NorthWallParapet_${sname}`, nwP, segW, 0.58, 0.45, "Mat_StoneDark", cx, BANK_Y + wallH + 0.45, wallSouthZ - 0.24);
  addBox(lines, `NorthBastion_${sname}`, nwP, 5.8, wallH + 0.55, wallThick + 1.0, "Mat_StoneWall", side * 15.5, BANK_Y + (wallH + 0.55) * 0.5, wallCz + 0.2);
  addNode(lines, `NorthWallCol_${sname}`, nwP, "StaticBody3D", null, ["collision_mask = 0"]);
  addNode(lines, "Col", `${nwP}/NorthWallCol_${sname}`, "CollisionShape3D", xformScale(segW, wallH + 2.0, wallThick, cx, BANK_Y + wallH * 0.5, wallCz), ['shape = SubResource("BoxShape3D_unit")']);
}
addBox(lines, "NorthGateTopBridge", nwP, 16.5, 1.5, wallThick, "Mat_StoneWall", 0, BANK_Y + wallH - 0.65, wallCz);
addBox(lines, "NorthGateTopWalk", nwP, 16.5, 0.28, wallThick + 0.2, "Mat_Flagstone", 0, BANK_Y + wallH + 0.14, wallCz);
addBox(lines, "NorthGatePlaque", nwP, 6.4, 0.95, 0.30, "Mat_WoodDark", 0, BANK_Y + wallH - 0.45, wallSouthZ + 0.12);
addNode(lines, "UpstreamGuidePilings", nwP, "Node3D");
addInst(lines, "GuidePiling_NW", `${nwP}/UpstreamGuidePilings`, "mdl_piling", xformRotY(15, -8.0, 0, -23.5));
addInst(lines, "GuidePiling_NE", `${nwP}/UpstreamGuidePilings`, "mdl_piling", xformRotY(-22, 8.0, 0, -23.5));

// East & West Banks
for (const [side, bankName] of [[-1, "WestBankAndFortress"], [1, "EastBankAndFortress"]]) {
  const bp = `Stage/${bankName}`;
  addNode(lines, bankName, "Stage", "Node3D");
  const embP = `${bp}/EmbankmentsAndPiers`;
  addNode(lines, "EmbankmentsAndPiers", bp, "Node3D");
  const resP = `${bp}/ResidentialDistrict`;
  addNode(lines, "ResidentialDistrict", bp, "Node3D");

  const faceEast = side === -1;
  const innerX = side * HALF_W;
  const harborBackX = side * (HALF_W + 5.0);
  const houseRot = side === -1 ? 90 : -90;

  addEmbankmentZ(lines, "MainBank_N", embP, innerX, -20.0, -15.0, faceEast);
  addEmbankmentZ(lines, "MainBank_Mid", embP, innerX, -7.5, 5.0, faceEast);
  addEmbankmentZ(lines, "MainBank_S", embP, innerX, 12.5, 20.0, faceEast);

  for (const [htag, z0, z1] of [[side === -1 ? "NW" : "NE", -15.0, -7.5], [side === -1 ? "SW" : "SE", 5.0, 12.5]]) {
    const [x0, x1] = side === -1 ? [harborBackX, innerX] : [innerX, harborBackX];
    addEmbankmentX(lines, `Harbor${htag}_NWall`, embP, x0, x1, z0, true);
    addEmbankmentX(lines, `Harbor${htag}_SWall`, embP, x0, x1, z1, false);
    addEmbankmentZ(lines, `Harbor${htag}_BackN`, embP, harborBackX, z0, z0 + 2.5, faceEast);
    addInst(lines, `HarborPier_${htag}`, embP, "mdl_pier_4m", xformRotY(side === -1 ? -90 : 90, harborBackX + side * 1.25, 0, (z0 + z1) * 0.5));
  }

  const bankH = BANK_Y + 1.6, bankCy = (BANK_Y - 1.6) * 0.5;
  addBox(lines, "Foundation_Outer", bp, 20.0, bankH, 48.0, "Mat_Flagstone", side * 35.0, bankCy, 0);
  addNode(lines, "OuterBankCol", bp, "StaticBody3D", null, ["collision_mask = 0"]);
  addNode(lines, "Col", `${bp}/OuterBankCol`, "CollisionShape3D", xformScale(20.0, bankH, 48.0, side * 35.0, bankCy, 0), ['shape = SubResource("BoxShape3D_unit")']);
  for (const [stag, z0, z1] of [["N", -20.0, -15.0], ["Mid", -7.5, 5.0], ["S", 12.5, 20.0]]) {
    const zc = (z0 + z1) * 0.5, zl = z1 - z0;
    addBox(lines, `Foundation_Spur_${stag}`, bp, 5.0, bankH, zl, "Mat_Flagstone", side * 22.5, bankCy, zc);
    addNode(lines, `SpurCol_${stag}`, bp, "StaticBody3D", null, ["collision_mask = 0"]);
    addNode(lines, "Col", `${bp}/SpurCol_${stag}`, "CollisionShape3D", xformScale(5.0, bankH, zl, side * 22.5, bankCy, zc), ['shape = SubResource("BoxShape3D_unit")']);
  }

  addZhenanHouse(lines, "House_NorthCorner", resP, { x: side * 22.9, y: BANK_Y, z: -17.5, w: 4.4, d: 4.0, h: 3.4, rotY: houseRot, stories: 2, matou: true, warmWall: true, addCollider: true });
  addYardProps(lines, "Props_NorthCorner", resP, innerX + side * 0.55, BANK_Y, -17.5);

  addZhenanHouse(lines, "House_Mid_1", resP, { x: side * 23.0, y: BANK_Y, z: -5.2, w: 4.2, d: 3.8, h: 2.4, rotY: houseRot, stories: 1, matou: false, warmWall: true, addCollider: true });
  addZhenanHouse(lines, "House_Mid_2", resP, { x: side * 23.0, y: BANK_Y, z: -1.0, w: 4.2, d: 4.0, h: 3.0, rotY: houseRot, stories: 2, matou: true, warmWall: false, addCollider: true });
  addZhenanHouse(lines, "House_Mid_3", resP, { x: side * 23.0, y: BANK_Y, z: 3.0, w: 3.8, d: 3.8, h: 2.7, rotY: houseRot, stories: 1, matou: true, warmWall: true, addCollider: true });
  addTree(lines, "BanyanTree_Mid", resP, innerX + side * 0.72, BANK_Y, 0.8, 0.78);
  addYardProps(lines, "Props_Mid", resP, innerX + side * 0.55, BANK_Y, -3.5);

  addZhenanHouse(lines, "House_SouthCorner", resP, { x: side * 23.1, y: BANK_Y, z: 16.8, w: 5.8, d: 3.8, h: 2.2, rotY: houseRot, stories: 1, matou: false, warmWall: true, addCollider: true });
  addYardProps(lines, "Props_SouthCorner", resP, innerX + side * 0.55, BANK_Y, 15.8);

  [[side === -1 ? "NW" : "NE", -11.25], [side === -1 ? "SW" : "SE", 8.75]].forEach(([htag, cz], hi) => {
    addZhenanHouse(lines, `HarborHouse_${htag}`, resP, { x: harborBackX + side * 3.1, y: BANK_Y, z: cz, w: 5.6, d: 4.2, h: 3.2, rotY: houseRot, stories: hi === 0 ? 2 : 1, matou: true, openDoor: true, warmWall: true });
    addYardProps(lines, `HarborYardProps_${htag}`, resP, harborBackX + side * 0.65, BANK_Y, cz - 2.2);
  });

  [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0].forEach((bz, bi) => {
    addZhenanHouse(lines, `BackHouse_${bi}`, resP, { x: side * (33.5 + (bi % 2) * 1.4), y: BANK_Y + 0.4, z: bz, w: 5.4, d: 4.4, h: 3.5, rotY: houseRot, stories: bi % 2 === 0 ? 2 : 1, matou: true, warmWall: bi % 2 === 0 });
    if (bi % 2 === 0) addTree(lines, `BackTree_${bi}`, resP, side * 29.8, BANK_Y, bz + 2.6, 1.05);
  });
}

// OptionalCentralPier (hidden by default)
const cpP = "Stage/OptionalCentralPier";
addNode(lines, "OptionalCentralPier", "Stage", "Node3D", null, ["visible = false"]);
addBox(lines, "PierBase", cpP, 4.9, 2.2, 7.4, "Mat_StoneWall", 0, PIER_TOP_Y - 1.1, -1.25);
addBox(lines, "PierTop", cpP, 5.0, 0.16, 7.5, "Mat_Flagstone", 0, PIER_TOP_Y - 0.08, -1.25);
addNode(lines, "PierCollider", cpP, "StaticBody3D", null, ["collision_mask = 0"]);
addNode(lines, "Col", `${cpP}/PierCollider`, "CollisionShape3D", xformScale(5.0, 2.2, 7.5, 0, PIER_TOP_Y - 1.1, -1.25), ['shape = SubResource("BoxShape3D_unit")', "disabled = true"]);

// SouthDefenseLine
const sdP = "Stage/SouthDefenseLine";
addNode(lines, "SouthDefenseLine", "Stage", "Node3D");
addNode(lines, "DefenseLineRibbon", sdP, "MeshInstance3D", xformScale(GRID_COLS * CELL - 0.6, 0.02, 0.28, 0, 0.05, HALF_L - 0.25), ['material_override = SubResource("StandardMaterial3D_defense_line")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
for (let bi = -7; bi <= 7; bi++) {
  addNode(lines, `DefenseBuoy_${bi + 7}`, sdP, "MeshInstance3D", xformRotY(0, bi * 2.6, 0.14, HALF_L - 0.25), ['material_override = SubResource("StandardMaterial3D_defense_buoy")', 'mesh = SubResource("CylinderMesh_buoy")']);
}
const sBankH = SOUTH_BANK_Y + 1.8, sBankCy = (SOUTH_BANK_Y - 1.8) * 0.5;
for (const [side, sname] of [[-1, "West"], [1, "East"]]) {
  addBox(lines, `SouthBankBase_${sname}`, sdP, 26.0, sBankH, 18.0, "Mat_Flagstone", side * 20.5, sBankCy, HALF_L + 9.0);
}
const bridgeZ = HALF_L + 2.0;
addBox(lines, "SouthFlatBridgeDeck", sdP, 16.5, 0.32, 2.8, "Mat_Flagstone", 0, 0.92, bridgeZ);
addBox(lines, "SouthFlatBridgeCurbN", sdP, 16.3, 0.24, 0.22, "Mat_StoneWall", 0, 1.18, bridgeZ - 1.25);
addBox(lines, "SouthFlatBridgeCurbS", sdP, 16.3, 0.24, 0.22, "Mat_StoneWall", 0, 1.18, bridgeZ + 1.25);
[-3.8, 3.8].forEach((px, pi) => addBox(lines, `SouthBridgePier_${pi}`, sdP, 0.85, 2.5, 2.9, "Mat_StoneDark", px, -0.35, bridgeZ));
[
  [-10.5, HALF_L + 4.8, 5.6, 1.95, true],
  [-16.5, HALF_L + 4.8, 5.8, 2.10, true],
  [-22.8, HALF_L + 4.8, 6.0, 2.20, false],
  [10.5,  HALF_L + 4.8, 5.6, 1.95, true],
  [16.5,  HALF_L + 4.8, 5.8, 2.10, true],
  [22.8,  HALF_L + 4.8, 6.0, 2.20, false],
].forEach(([sx, sz, sw, sh, od], si) => {
  addZhenanHouse(lines, `SouthFrontHouse_${si}`, sdP, { x: sx, y: SOUTH_BANK_Y, z: sz, w: sw, d: 4.0, h: sh, rotY: 180, stories: 1, matou: false, openDoor: od, warmWall: si % 2 === 0 });
});
addZhenanHouse(lines, "SouthDeepHall_Center", sdP, { x: 0, y: SOUTH_BANK_Y, z: HALF_L + 13.5, w: 13.0, d: 4.2, h: 3.2, rotY: 180, stories: 2, matou: true, openDoor: true, warmWall: true });

// ScaleReferenceUnits
const suP = "Stage/ScaleReferenceUnits";
addNode(lines, "ScaleReferenceUnits", "Stage", "Node3D");
addInst(lines, "RefFerry_HarborNW", suP, "mdl_ferry", xformRotY(-90, -22.5, WATER_Y, -11.25));
addInst(lines, "RefFerry_HarborSW", suP, "mdl_ferry", xformRotY(-90, -22.5, WATER_Y, 8.75));
addInst(lines, "RefFerry_HarborNE", suP, "mdl_ferry", xformRotY(90, 22.5, WATER_Y, -11.25));
addInst(lines, "RefFerry_HarborSE", suP, "mdl_ferry", xformRotY(90, 22.5, WATER_Y, 8.75));
addInst(lines, "TangHe_Actor", suP, "actor_tanghe", xformRotY(0, -22.5, DECK_Y + 0.06, -11.25));
addInst(lines, "TrainingDummy", suP, "actor_dummy", xformRotY(0, -21.2, BANK_Y, -17.5));

lines.push(`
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
draw_pass_1 = SubResource("QuadMesh_mote")`);

const ltP = "AtmosphereFX/Lanterns";
addNode(lines, "Lanterns", "AtmosphereFX", "Node3D");
addLantern(lines, "Lantern_HarborNW", ltP, -25.4, BANK_Y, -11.25, 0);
addLantern(lines, "Lantern_HarborSW", ltP, -25.4, BANK_Y, 8.75, 0, true);
addLantern(lines, "Lantern_HarborNE", ltP, 25.4, BANK_Y, -11.25, 180);
addLantern(lines, "Lantern_HarborSE", ltP, 25.4, BANK_Y, 8.75, 180);
addLantern(lines, "Lantern_GateW", ltP, -7.8, BANK_Y + 3.2, -19.8, 0);
addLantern(lines, "Lantern_GateE", ltP, 7.8, BANK_Y + 3.2, -19.8, 180);
addLantern(lines, "Lantern_SouthBridgeW", ltP, -7.5, SOUTH_BANK_Y, HALF_L + 1.2, 0);
addLantern(lines, "Lantern_SouthBridgeE", ltP, 7.5, SOUTH_BANK_Y, HALF_L + 1.2, 180);

lines.push(`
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
`);

const content = lines.join("\n") + "\n";
fs.writeFileSync(SCENE_PATH, content, "utf8");
console.log(`[OK] Generated 16x16 No-Island map: ${SCENE_PATH} (${content.split("\n").length} lines)`);
