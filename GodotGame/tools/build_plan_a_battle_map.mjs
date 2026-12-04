import fs from "node:fs";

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
const CORRIDOR_Y = 0.52;
const PIER_TOP_Y = 0.65;
const BANK_Y = 1.45;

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
  // Core actors, environment, materials & VFX
  ["PackedScene", null, "res://scenes/actors/training_dummy.tscn", "actor_dummy"],
  ["PackedScene", null, "res://scenes/actors/tanghe_pixel_actor.tscn", "actor_tanghe"],
  ["CameraAttributesPractical", null, "res://assets/materials/battle_camera_attributes.tres", "cam_attr"],
  ["Environment", "uid://c8j6lqjm8ky68", "res://assets/materials/battle_hd2d_environment.tres", "env_battle"],
  ["Material", null, "res://assets/materials/battle_god_rays.tres", "mat_god_rays"],
  ["Material", null, "res://assets/materials/battle_grid_line.tres", "mat_grid"],
  ["Material", null, "res://assets/materials/battle_hd2d_post.tres", "mat_post"],
  ["Material", null, "res://assets/materials/riverbed_dark.tres", "mat_riverbed"],
  ["Material", null, "res://assets/materials/battle_water_hd2d.tres", "mat_water"],
  ["Texture2D", "uid://cp685d0m3gsla", "res://assets/textures/normals/px_stone_pave_nrm.png", "nrm_stone_pave"],
  ["Script", "uid://djeoi6u2v2bd5", "res://scripts/yongchang_battle_map.gd", "script_battle"],
  ["Texture2D", "uid://b70t8nuck2osf", "res://assets/materials/mote_soft_dot.tres", "tex_mote"],
  ["PackedScene", null, "res://scenes/vfx/impact_frame_overlay.tscn", "vfx_impact_overlay"],

  // Existing validated placeables (embankment, ferry, paving, winch, pilings)
  ["PackedScene", null, "res://scenes/placeables/embankment/embankment_straight_4m.tscn", "mdl_emb_4m"],
  ["PackedScene", null, "res://scenes/placeables/ferry/jiajing_ferry_astra.tscn", "mdl_ferry"],
  ["PackedScene", null, "res://scenes/placeables/paving/paving_tile_4x4m.tscn", "mdl_pave_4x4"],
  ["PackedScene", null, "res://scenes/placeables/props/river_piling_cluster.tscn", "mdl_piling"],
  ["PackedScene", null, "res://scenes/placeables/props/watergate_winch.tscn", "mdl_winch"],

  // Batch 2 battle_env architecture (15 assets)
  ["PackedScene", null, "res://scenes/placeables/battle_env/north_watergate_6cell.tscn", "env_watergate_6cell"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/north_wall_thick_seg.tscn", "env_north_wall_seg"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/north_bastion_thick.tscn", "env_north_bastion"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/north_gate_bridge_plaque.tscn", "env_north_bridge_plaque"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/zhenan_house_2f_a.tscn", "env_house_2f_a"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/zhenan_house_2f_b.tscn", "env_house_2f_b"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/zhenan_house_1f_a.tscn", "env_house_1f_a"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/zhenan_house_1f_b.tscn", "env_house_1f_b"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/zhenan_house_low_corner.tscn", "env_house_low_corner"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/harbor_house_2f.tscn", "env_harbor_house_2f"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/harbor_house_1f.tscn", "env_harbor_house_1f"],
  ["PackedScene", null, "res://scenes/placeables/battle_env/defense_buoy.tscn", "env_defense_buoy"],

  // Batch 2 battle_props (vegetation, props, lanterns, banners, braziers)
  ["PackedScene", null, "res://scenes/placeables/battle_props/banyan_tree_mid.tscn", "prop_banyan_mid"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/banyan_tree_large.tscn", "prop_banyan_large"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/yard_props_cluster.tscn", "prop_yard_cluster"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/bamboo_basket_fish.tscn", "prop_basket_fish"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/wood_barrel.tscn", "prop_wood_barrel"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/clay_jar.tscn", "prop_clay_jar"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/cargo_crate_sacks.tscn", "prop_cargo_sacks"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/shore_shrub.tscn", "prop_shore_shrub"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/reed_cluster.tscn", "prop_reed_cluster"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/mooring_bollard.tscn", "prop_bollard"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/brazier_fire.tscn", "prop_brazier_fire"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/ming_banner_flag.tscn", "prop_ming_banner"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/lantern_post.tscn", "prop_lantern_post"],
  ["PackedScene", null, "res://scenes/placeables/battle_props/lantern_wall.tscn", "prop_lantern_wall"],
];

for (const [rtype, ruid, rpath, rid] of extRes) {
  lines.push(ruid ? `[ext_resource type="${rtype}" uid="${ruid}" path="${rpath}" id="${rid}"]` : `[ext_resource type="${rtype}" path="${rpath}" id="${rid}"]`);
}

lines.push(`
[sub_resource type="BoxMesh" id="BoxMesh_unit"]

[sub_resource type="BoxShape3D" id="BoxShape3D_unit"]

[sub_resource type="BoxShape3D" id="BoxShape3D_outer_bank"]
size = Vector3(23, 3.05, 56)

[sub_resource type="BoxShape3D" id="BoxShape3D_spur_n"]
size = Vector3(3, 3.05, 9.75)

[sub_resource type="BoxShape3D" id="BoxShape3D_spur_s"]
size = Vector3(3, 3.05, 19.75)

[sub_resource type="BoxShape3D" id="BoxShape3D_corridor_floor"]
size = Vector3(3, 2, 20)

[sub_resource type="BoxShape3D" id="BoxShape3D_corridor_outer_wall"]
size = Vector3(0.4, 3.08, 20.2)

[sub_resource type="BoxShape3D" id="BoxShape3D_corridor_end_wall"]
size = Vector3(3.6, 3.08, 0.3)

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
normal_enabled = true
normal_scale = 0.55
normal_texture = ExtResource("nrm_stone_pave")
uv1_scale = Vector3(0.32, 0.32, 0.32)
uv1_triplanar = true
texture_filter = 5

[sub_resource type="StandardMaterial3D" id="Mat_Flagstone"]
albedo_color = Color(0.43, 0.44, 0.41, 1)
roughness = 0.88
normal_enabled = true
normal_scale = 0.65
normal_texture = ExtResource("nrm_stone_pave")
uv1_scale = Vector3(0.35, 0.35, 0.35)
uv1_triplanar = true
texture_filter = 5

[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_defense_line"]
transparency = 1
shading_mode = 0
albedo_color = Color(0.96, 0.36, 0.22, 0.55)
texture_filter = 5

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
albedo_color = Color(1, 0.84, 0.56, 0.42)
albedo_texture = ExtResource("tex_mote")
billboard_mode = 3
particles_anim_h_frames = 1
particles_anim_v_frames = 1
particles_anim_loop = false

[sub_resource type="QuadMesh" id="QuadMesh_mote"]
material = SubResource("StandardMaterial3D_mote")
size = Vector2(0.095, 0.095)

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
mood_index = 0

[node name="HD2DWorldEnvironment" type="WorldEnvironment" parent="." unique_id=238240858]
environment = ExtResource("env_battle")

[node name="Lighting" type="Node3D" parent="." unique_id=862872321]

[node name="WarmSunLight" type="DirectionalLight3D" parent="Lighting" unique_id=760017989]
transform = Transform3D(0.7660444, 0.3778211, -0.5200261, 0, 0.809017, 0.5877853, 0.6427876, -0.4502696, 0.619743, 0, 0, 0)
light_color = Color(1, 0.91, 0.75, 1)
light_energy = 2.38
shadow_enabled = true
shadow_bias = 0.045
shadow_normal_bias = 1.25
shadow_blur = 1.7
directional_shadow_blend_splits = true
directional_shadow_max_distance = 180.0

[node name="SkyFillLight" type="DirectionalLight3D" parent="Lighting" unique_id=124845]
transform = Transform3D(-0.70711, -0.37471, 0.59966, 0, 0.84805, 0.52992, -0.70711, 0.37471, -0.59966, 0, 0, 0)
light_color = Color(0.46, 0.48, 0.76, 1)
light_energy = 0.28

[node name="BattleCamera" type="Camera3D" parent="." unique_id=1958298559]
transform = Transform3D(1, 0, 0, 0, 0.81915, 0.57358, 0, -0.57358, 0.81915, 0, 127.0, 181.8)
attributes = ExtResource("cam_attr")
current = true
fov = 8.0
near = 5.0
far = 350.0`);

// GameplayInterface (aligned with centered dual naval camps + waterfront corridors)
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
  `metadata/corridor_y = ${CORRIDOR_Y}`,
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
const camps = [
  ["Camp_West", -1, -1, 4, 11, -21.5, 0.0, "west"],
  ["Camp_East", 16, 16, 4, 11, 21.5, 0.0, "east"],
];
for (const [cname, c0, c1, r0, r1, dx, dz, side] of camps) {
  const cx = ORIGIN_X + ((c0 + c1) * 0.5 + 0.5) * CELL;
  const cz = ORIGIN_Z + ((r0 + r1) * 0.5 + 0.5) * CELL;
  addNode(lines, cname, "GameplayInterface/HarborBases", "Marker3D", xformRotY(0, cx, CORRIDOR_Y, cz), [
    `metadata/col_start = ${c0}`, `metadata/col_end = ${c1}`, `metadata/row_start = ${r0}`, `metadata/row_end = ${r1}`,
    `metadata/side = "${side}"`, `metadata/dispatch_pos = Vector3(${dx}, ${CORRIDOR_Y}, ${dz})`
  ]);
}

addNode(lines, "WatergateControl", "GameplayInterface", "Node3D");
addNode(lines, "GateTrigger_NorthCenter", "GameplayInterface/WatergateControl", "Marker3D", xformRotY(0, 0, 0, -21.25), [
  "metadata/blocked_cols = PackedInt32Array(5, 6, 7, 8, 9, 10)", "metadata/grid_row = -1", 'metadata/linked_gate = "NorthWatergate"'
]);

addNode(lines, "HomeBaseAnchors", "GameplayInterface", "Node3D");
addNode(lines, "TangHe_Spawn", "GameplayInterface/HomeBaseAnchors", "Marker3D", xformRotY(0, -17.5, DECK_Y + 0.08, -1.25), ['metadata/role = "tanghe_spawn_west_ferry"']);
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
for (const [cname, c0, c1, r0, r1] of camps) {
  const x0 = ORIGIN_X + c0 * CELL, x1 = ORIGIN_X + (c1 + 1) * CELL;
  const z0 = ORIGIN_Z + r0 * CELL, z1 = ORIGIN_Z + (r1 + 1) * CELL;
  for (let ci = c0; ci <= c1 + 1; ci++) {
    addNode(lines, `Grid_${cname}_C${ci}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
      xformScale(0.06, 0.01, z1 - z0, ORIGIN_X + ci * CELL, CORRIDOR_Y + 0.03, (z0 + z1) * 0.5),
      ['material_override = ExtResource("mat_grid")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
  }
  for (let ri = r0; ri <= r1 + 1; ri++) {
    addNode(lines, `Grid_${cname}_R${ri}`, "GameplayInterface/GridSubtleGuides", "MeshInstance3D",
      xformScale(x1 - x0, 0.01, 0.06, (x0 + x1) * 0.5, CORRIDOR_Y + 0.03, ORIGIN_Z + ri * CELL),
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

// 1. NorthWallAndWatergate (All replaced with formal Batch 2 .tscn assets)
const nwP = "Stage/NorthWallAndWatergate";
addNode(lines, "NorthWallAndWatergate", "Stage", "Node3D");
const wallThick = 12.5;
const wallSouthZ = -HALF_L;              // -20.0
const wallCz = wallSouthZ - wallThick * 0.5; // -26.25

// 6-cell North Watergate (slightly scaled up to 1.14x W / 1.12x H / 1.02x D so big ships pass through cleanly without clipping)
addInst(lines, "NorthWatergate", nwP, "env_watergate_6cell", xformRotY(0, 0, 0, wallCz, 1.14, 1.12, 1.02));

// Thick North Wall segments (5 segments of 7.5m each side = 37.5m coverage, ±7.5 to ±45.0)
for (const [side, sname] of [[-1, "West"], [1, "East"]]) {
  for (let i = 0; i < 5; i++) {
    const cx = side * (7.5 + (i + 0.5) * 7.5);
    addInst(lines, `NorthWallSeg_${sname}_${i}`, nwP, "env_north_wall_seg", xformRotY(0, cx, 0, wallCz));
  }
  // Bastions flanking watergate + rooftop brazier & Ming banner flag
  addInst(lines, `NorthBastion_${sname}`, nwP, "env_north_bastion", xformRotY(0, side * 15.5, 0, wallCz + 0.2));
  addInst(lines, `BastionBrazier_${sname}`, nwP, "prop_brazier_fire", xformRotY(0, side * 14.4, 7.82, -21.8));
  addInst(lines, `BastionBanner_${sname}`, nwP, "prop_ming_banner", xformRotY(side === -1 ? 18 : -18, side * 15.2, 7.82, -23.5));
}

// Top bridge & golden plaque ("永昌堡" facing +Z main river) + dual watergate winches (synced to scaled watergate)
addInst(lines, "NorthGateBridgePlaque", nwP, "env_north_bridge_plaque", xformRotY(0, 0, 6.32, wallCz, 1.14, 1.12, 1.02));
addInst(lines, "GateWinch_West", nwP, "mdl_winch", xformRotY(0, -5.6, 7.98, -23.6));
addInst(lines, "GateWinch_East", nwP, "mdl_winch", xformRotY(0, 5.6, 7.98, -23.6));

addNode(lines, "UpstreamGuidePilings", nwP, "Node3D");
addInst(lines, "GuidePiling_NW", `${nwP}/UpstreamGuidePilings`, "mdl_piling", xformRotY(15, -8.0, 0, -23.5));
addInst(lines, "GuidePiling_NE", `${nwP}/UpstreamGuidePilings`, "mdl_piling", xformRotY(-22, 8.0, 0, -23.5));

// 2. East & West Banks (Straightened shoreline at X=±20.0, centered naval camps + waterfront stone corridors)
for (const [side, bankName] of [[-1, "WestBankAndFortress"], [1, "EastBankAndFortress"]]) {
  const bp = `Stage/${bankName}`;
  addNode(lines, bankName, "Stage", "Node3D");
  const embP = `${bp}/EmbankmentsAndPiers`;
  addNode(lines, "EmbankmentsAndPiers", bp, "Node3D");
  const corP = `${bp}/WaterfrontCorridor`;
  addNode(lines, "WaterfrontCorridor", bp, "Node3D");
  const paveP = `${bp}/PavingSurface`;
  addNode(lines, "PavingSurface", bp, "Node3D");
  const resP = `${bp}/ResidentialDistrict`;
  addNode(lines, "ResidentialDistrict", bp, "Node3D");
  const propP = `${bp}/ShorePropsAndFoliage`;
  addNode(lines, "ShorePropsAndFoliage", bp, "Node3D");

  const faceEast = side === -1;
  const innerX = side * HALF_W;            // ±20.0
  const houseRot = side === -1 ? 90 : -90;

  // Straightened north & south high-bank embankments (Z: -20..-10 and +10..+30; extended south for open-water camera framing)
  addEmbankmentZ(lines, "MainBank_N", embP, innerX, -20.0, -10.0, faceEast);
  addEmbankmentZ(lines, "MainBank_S", embP, innerX, 10.0, 30.0, faceEast);

  // High-bank outer foundation behind X=±23.06 (top at 1.370m -> 60mm below mortar core 1.430m; extends Z: -24..+32)
  const bankH = 2.97, bankCy = -0.115;
  addBox(lines, "Foundation_Outer", bp, 22.94, bankH, 56.0, "Mat_Flagstone", side * 34.53, bankCy, 4.0);
  addNode(lines, "OuterBankCol", bp, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
  addNode(lines, "Col", `${bp}/OuterBankCol`, "CollisionShape3D", xformRotY(0, side * 34.5, BANK_Y - 1.525, 4.0), ['shape = SubResource("BoxShape3D_outer_bank")']);

  // North & south spur foundations (pulled back to Z = ±10.25 to avoid 0mm coplanar overlap with CorridorEndStone in [±10.00, ±10.24])
  const spurH = BANK_Y + 1.60, spurCy = BANK_Y - spurH * 0.5;
  for (const [stag, z0, z1] of [["N", -20.0, -10.25], ["S", 10.25, 30.0]]) {
    const zc = (z0 + z1) * 0.5, zl = z1 - z0;
    addBox(lines, `Foundation_Spur_${stag}`, bp, 3.0, spurH, zl, "Mat_Flagstone", side * 21.5, spurCy, zc);
    addNode(lines, `SpurCol_${stag}`, bp, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
    addNode(lines, "Col", `${bp}/SpurCol_${stag}`, "CollisionShape3D", xformRotY(0, side * 21.5, BANK_Y - 1.525, zc), [`shape = SubResource("BoxShape3D_spur_${stag.toLowerCase()}")`]);
  }

  // Centered waterfront flagstone corridor (rows 4..11, Z ∈ [-10.0, +10.0], X ∈ [±20.0, ±23.0], top Y = 0.52m)
  // 1) Solid underwater stone base recessed cleanly below paving mortar core (top at 0.42m < 0.46m -> zero Z-fighting)
  addBox(lines, "CorridorBase", corP, 2.98, 1.86, 20.0, "Mat_Flagstone", side * 21.51, -0.51, 0.0);
  // 2) Low waterfront stone coping shifted outward & recessed (X=±19.95, sx=0.14, top at 0.48m -> 40mm below 0.52m, zero seam poke)
  addBox(lines, "CorridorWaterEdgeCurb", corP, 0.14, 1.88, 20.0, "Mat_StoneWall", side * 19.95, -0.46, 0.0);
  // 3) Neat 1:1 micro-pixel paving tiles flush at Y = CORRIDOR_Y (0.52m); outer 2m tucks cleanly under high-bank retaining wall
  const corPaveX = side === -1 ? -25.0 : 20.0;
  for (let ci = 0; ci < 4; ci++) {
    const pz = -5.0 + ci * 5.0; // covers Z: -10..+10 (local tile spans x:0..5, z:-5..0, top y=0)
    addInst(lines, `CorridorPave_${ci}`, corP, "mdl_pave_4x4", xformRotY(0, corPaveX, CORRIDOR_Y, pz));
  }
  // 4) Tiered stone retaining wall rising from corridor (0.52m) to high bank (1.45m) at X = ±23.0; overhanging cap at Y∈[1.39, 1.51], X∈[±22.98, ±23.48], Z∈[-10.22, +10.22]
  addBox(lines, "CorridorRetainingWall", corP, 0.45, 1.19, 20.4, "Mat_StoneWall", side * 23.225, 0.795, 0.0);
  addBox(lines, "CorridorRetainingCap", corP, 0.50, 0.12, 20.44, "Mat_Flagstone", side * 23.23, 1.45, 0.0);
  // 5) North & south stone cheek walls closing the step up to high banks:
  //    Offset corridor-facing face 60mm proud of MainBank_N/S end-caps (Z = ±10.00) -> Z ∈ [±9.94, ±10.24],
  //    X ∈ [±19.96, ±22.96] (20mm clear of RetainingCap at ±22.98), bottom Y = 0.50 (20mm above WaterEdgeCurb 0.48),
  //    eliminating all coplanar Z-fighting & exposed embankment hollow end-caps on the step side.
  addBox(lines, "CorridorEndStone_N", corP, 3.00, 0.99, 0.30, "Mat_StoneWall", side * 21.46, 0.995, -10.09);
  addBox(lines, "CorridorEndStone_S", corP, 3.00, 0.99, 0.30, "Mat_StoneWall", side * 21.46, 0.995, 10.09);

  // 6) Exact Layer-1 physics walkable floor & formal map hard-boundary walls
  addNode(lines, "CorridorFloorCol", corP, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
  addNode(lines, "Col", `${corP}/CorridorFloorCol`, "CollisionShape3D", xformRotY(0, side * 21.5, CORRIDOR_Y - 1.0, 0.0), ['shape = SubResource("BoxShape3D_corridor_floor")']);

  addNode(lines, "CorridorOuterWallCol", corP, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
  addNode(lines, "Col", `${corP}/CorridorOuterWallCol`, "CollisionShape3D", xformRotY(0, side * 22.85, 2.06, 0.0), ['shape = SubResource("BoxShape3D_corridor_outer_wall")']);

  addNode(lines, "CorridorNorthEndCol", corP, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
  addNode(lines, "Col", `${corP}/CorridorNorthEndCol`, "CollisionShape3D", xformRotY(0, side * 21.5, 2.06, -10.20), ['shape = SubResource("BoxShape3D_corridor_end_wall")']);

  addNode(lines, "CorridorSouthEndCol", corP, "StaticBody3D", null, ["collision_layer = 1", "collision_mask = 0"]);
  addNode(lines, "Col", `${corP}/CorridorSouthEndCol`, "CollisionShape3D", xformRotY(0, side * 21.5, 2.06, 10.20), ['shape = SubResource("BoxShape3D_corridor_end_wall")']);

  // Formal 5x5m micro-pixel stone paving tiles along raised high-bank terrace (offset 20mm behind X = ±23.0 to eliminate vertical coplanar overlap, extended south to Z = +30.0)
  const paveX = side === -1 ? -28.02 : 23.02;
  for (let pi = 0; pi < 10; pi++) {
    const pz = -15.0 + pi * 5.0; // covers Z: -20..+30
    addInst(lines, `PaveTile_HighTerrace_${pi}`, paveP, "mdl_pave_4x4", xformRotY(0, paveX, BANK_Y + 0.005, pz));
  }

  // Centered naval garrison camp houses (recessed cleanly behind X=±23.0 terrace to eliminate 21° oblique occlusion)
  addInst(lines, "CampHouse_Main", resP, "env_harbor_house_2f", xformRotY(houseRot, side * 26.8, BANK_Y, 0.0));
  addInst(lines, "CampHouse_North", resP, "env_harbor_house_1f", xformRotY(houseRot, side * 27.2, BANK_Y, -6.2));
  addInst(lines, "CampHouse_South", resP, "env_harbor_house_1f", xformRotY(houseRot, side * 27.2, BANK_Y, 6.2));

  // North & south bank corner houses (recessed & low at south so mid corridor stays 100% unobstructed)
  addInst(lines, "House_NorthCorner", resP, "env_house_2f_a", xformRotY(houseRot, side * 25.6, BANK_Y, -16.8));
  addInst(lines, "House_SouthCorner", resP, "env_house_low_corner", xformRotY(houseRot, side * 25.8, BANK_Y, 15.8));

  // Back-row houses & large banyan trees for layered Zhenan town perimeter (zero void exposure)
  const backHouseOrder = ["env_house_2f_a", "env_house_1f_a", "env_house_2f_b", "env_house_1f_b", "env_house_2f_a", "env_house_1f_b"];
  [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0].forEach((bz, bi) => {
    addInst(lines, `BackHouse_${bi}`, resP, backHouseOrder[bi], xformRotY(houseRot, side * (35.0 + (bi % 2) * 1.4), BANK_Y + 0.4, bz));
    if (bi % 2 === 0) {
      addInst(lines, `BackTree_${bi}`, propP, "prop_banyan_large", xformRotY((bi * 47) % 360, side * 31.8, BANK_Y, bz + 2.6));
    }
  });

  // Naval camp Ming banners flanking garrison terrace (X = ±23.3, Z = ±4.6 seated cleanly on retaining cap Y = 1.51m)
  addInst(lines, "CampBanner_North", propP, "prop_ming_banner", xformRotY(side === -1 ? 12 : -12, side * 23.3, 1.51, -4.6));
  addInst(lines, "CampBanner_South", propP, "prop_ming_banner", xformRotY(side === -1 ? -12 : 12, side * 23.3, 1.51, 4.6));

  // Mooring bollards strictly at extreme north/south ends of corridor (middle 18m+ 100% clear)
  addInst(lines, "MooringBollard_N", propP, "prop_bollard", xformRotY(0, side * 20.35, CORRIDOR_Y, -9.55));
  addInst(lines, "MooringBollard_S", propP, "prop_bollard", xformRotY(0, side * 20.35, CORRIDOR_Y, 9.55));

  // North high-bank ancient banyan tree & lively shore props (Z ∈ [-20.0, -10.0])
  addInst(lines, "BanyanTree_North", propP, "prop_banyan_mid", xformRotY(side === -1 ? 25 : -140, side * 21.8, BANK_Y, -12.6));
  addInst(lines, "Props_NorthCorner", propP, "prop_yard_cluster", xformRotY(houseRot, side * 21.3, BANK_Y, -17.4));
  addInst(lines, "Props_North_Crates", propP, "prop_cargo_sacks", xformRotY(houseRot + 15, side * 21.2, BANK_Y, -15.4));
  addInst(lines, "Props_North_Fish", propP, "prop_basket_fish", xformRotY(houseRot - 20, side * 21.1, BANK_Y, -14.2));

  // South high-bank small props (low profile, Z ∈ [+10.0, +20.0])
  addInst(lines, "Props_South_Barrel", propP, "prop_wood_barrel", xformRotY(12, side * 21.1, BANK_Y, 14.8));
  addInst(lines, "Props_South_Jar", propP, "prop_clay_jar", xformRotY(0, side * 21.1, BANK_Y, 15.8));

  // Shore shrubs, reeds & subtle low curb along north/south high-bank segments & southern extension (never intruding into corridor or river)
  addInst(lines, "ShoreShrub_N", propP, "prop_shore_shrub", xformRotY(15, side * 21.1, BANK_Y, -18.8));
  addInst(lines, "ShoreShrub_S", propP, "prop_shore_shrub", xformRotY(130, side * 21.1, BANK_Y, 13.6));
  addInst(lines, "ShoreShrub_S_Ext1", propP, "prop_shore_shrub", xformRotY(48, side * 21.3, BANK_Y, 21.8));
  addInst(lines, "ShoreShrub_S_Ext2", propP, "prop_shore_shrub", xformRotY(215, side * 22.1, BANK_Y, 25.4));
  addBox(lines, "SouthBankCurb_Ext", propP, 0.20, 0.10, 19.4, "Mat_StoneWall", side * 22.87, 1.51, 20.1);
  addInst(lines, "ReedCluster_N", propP, "prop_reed_cluster", xformRotY(25, innerX - side * 0.12, WATER_Y - 0.05, -16.4));
  addInst(lines, "ReedCluster_S", propP, "prop_reed_cluster", xformRotY(110, innerX - side * 0.12, WATER_Y - 0.05, 17.5));
  addInst(lines, "ReedCluster_S_Ext", propP, "prop_reed_cluster", xformRotY(65, innerX - side * 0.12, WATER_Y - 0.05, 22.6));
}

// OptionalCentralPier (hidden by default, preserved for reference)
const cpP = "Stage/OptionalCentralPier";
addNode(lines, "OptionalCentralPier", "Stage", "Node3D", null, ["visible = false"]);
addBox(lines, "PierBase", cpP, 4.9, 2.2, 7.4, "Mat_StoneWall", 0, PIER_TOP_Y - 1.1, -1.25);
addBox(lines, "PierTop", cpP, 5.0, 0.16, 7.5, "Mat_Flagstone", 0, PIER_TOP_Y - 0.08, -1.25);
addNode(lines, "PierCollider", cpP, "StaticBody3D", null, ["collision_mask = 0"]);
addNode(lines, "Col", `${cpP}/PierCollider`, "CollisionShape3D", xformScale(5.0, 2.2, 7.5, 0, PIER_TOP_Y - 1.1, -1.25), ['shape = SubResource("BoxShape3D_unit")', "disabled = true"]);

// 3. SouthDefenseLine (Open-water downstream defense buoys & warning ribbon; south bank houses & stone bridge removed)
const sdP = "Stage/SouthDefenseLine";
addNode(lines, "SouthDefenseLine", "Stage", "Node3D");
const buoyZ = HALF_L - 1.35;
addNode(lines, "DefenseLineRibbon", sdP, "MeshInstance3D", xformScale(GRID_COLS * CELL - 0.6, 0.02, 0.28, 0, 0.05, buoyZ), ['material_override = SubResource("StandardMaterial3D_defense_line")', "cast_shadow = 0", 'mesh = SubResource("BoxMesh_unit")']);
for (let bi = -7; bi <= 7; bi++) {
  addInst(lines, `DefenseBuoy_${bi + 7}`, sdP, "env_defense_buoy", xformRotY((bi * 23) % 360, bi * 2.6, WATER_Y, buoyZ));
}

// ScaleReferenceUnits (2 centered ferries docked along corridors at row 7 + TangHe + TrainingDummy)
const suP = "Stage/ScaleReferenceUnits";
addNode(lines, "ScaleReferenceUnits", "Stage", "Node3D");
addInst(lines, "RefFerry_CampWest", suP, "mdl_ferry", xformRotY(-90, -17.5, WATER_Y, -1.25));
addInst(lines, "RefFerry_CampEast", suP, "mdl_ferry", xformRotY(90, 17.5, WATER_Y, -1.25));
addInst(lines, "TangHe_Actor", suP, "actor_tanghe", xformRotY(0, -17.5, DECK_Y + 0.06, -1.25), [
  "floor_snap_length = 0.22",
  "platform_on_leave = 2",
  "platform_floor_layers = 4294967293",
]);
addInst(lines, "TrainingDummy", suP, "actor_dummy", xformRotY(0, -21.2, BANK_Y, -17.5));

// AtmosphereFX (GodRays & FloatingMotes preserved with mood_index=1 dusk values; Lanterns synced to centered camps)
lines.push(`
[node name="AtmosphereFX" type="Node3D" parent="." unique_id=569389595]

[node name="GodRays" type="Node3D" parent="AtmosphereFX" unique_id=1833133219]

[node name="GodRay_Watergate" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=606039935]
transform = Transform3D(0.7935322, 0.353306, -0.49545753, -0.40673554, 0.9135499, 0, 0.4526228, 0.20152219, 0.86862946, 0, 7.5, -17.0)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="GodRay_Center" type="MeshInstance3D" parent="AtmosphereFX/GodRays" unique_id=1183018412]
transform = Transform3D(0.95223916, 0.38863432, -0.49545753, -0.48808292, 1.004899, 0, 0.5431477, 0.22167312, 0.86862946, 0.5, 7.8, 0.0)
material_override = ExtResource("mat_god_rays")
cast_shadow = 0
mesh = SubResource("QuadMesh_godray")

[node name="FloatingMotes" type="GPUParticles3D" parent="AtmosphereFX" unique_id=34369972]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3.6, 0.0)
amount = 64
lifetime = 8.0
preprocess = 6.0
visibility_aabb = AABB(-36, -4, -34, 72, 12, 68)
process_material = SubResource("ParticleProcessMaterial_motes")
draw_pass_1 = SubResource("QuadMesh_mote")`);

// 4. Formal Lanterns (lantern_post arm extends -Z; lantern_wall bracket extends -Z)
const ltP = "AtmosphereFX/Lanterns";
addNode(lines, "Lanterns", "AtmosphereFX", "Node3D");
addInst(lines, "Lantern_CampW_N", ltP, "prop_lantern_post", xformRotY(-90, -22.8, CORRIDOR_Y, -2.8));
addInst(lines, "Lantern_CampW_S", ltP, "prop_lantern_post", xformRotY(-90, -22.8, CORRIDOR_Y, 2.8));
addInst(lines, "Lantern_CampE_N", ltP, "prop_lantern_post", xformRotY(90, 22.8, CORRIDOR_Y, -2.8));
addInst(lines, "Lantern_CampE_S", ltP, "prop_lantern_post", xformRotY(90, 22.8, CORRIDOR_Y, 2.8));
addInst(lines, "Lantern_GateW", ltP, "prop_lantern_wall", xformRotY(180, -9.0, BANK_Y + 3.4, -19.82));
addInst(lines, "Lantern_GateE", ltP, "prop_lantern_wall", xformRotY(180, 9.0, BANK_Y + 3.4, -19.82));
addInst(lines, "Lantern_SouthBridgeW", ltP, "prop_lantern_post", xformRotY(-90, -20.45, BANK_Y, 18.2));
addInst(lines, "Lantern_SouthBridgeE", ltP, "prop_lantern_post", xformRotY(90, 20.45, BANK_Y, 18.2));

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
console.log(`[OK] Generated 16x16 No-Island map (Batch 2 full 3D assets): ${SCENE_PATH} (${content.split("\n").length} lines)`);
