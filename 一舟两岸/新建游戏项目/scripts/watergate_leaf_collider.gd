@tool
extends Node3D
## 同步水门动态门叶碰撞体：将 WaterGateLeafBody (AnimatableBody3D) 跟随视觉模型内的 WaterGateLeaf 升降，
## 使水闸关闭时真实阻挡角色与船只，升起时恢复通行。

@export var initial_leaf_y: float = 1.55:
	set(v):
		initial_leaf_y = v
		if is_inside_tree():
			_apply_initial_leaf_y()

@onready var _leaf_body: AnimatableBody3D = get_node_or_null("WaterGateLeafBody")
var _leaf_mesh: Node3D = null


func _ready() -> void:
	_resolve_leaf_mesh()
	_apply_initial_leaf_y()
	_sync_leaf_transform()


func _resolve_leaf_mesh() -> void:
	var visual := get_node_or_null("VisualModel")
	if visual:
		_leaf_mesh = visual.find_child("WaterGateLeaf", true, false) as Node3D


func _apply_initial_leaf_y() -> void:
	if _leaf_mesh == null:
		_resolve_leaf_mesh()
	if _leaf_mesh:
		_leaf_mesh.position.y = initial_leaf_y
		_sync_leaf_transform()


func _physics_process(_delta: float) -> void:
	if _leaf_mesh == null or not is_instance_valid(_leaf_mesh):
		_resolve_leaf_mesh()
	_sync_leaf_transform()


func _sync_leaf_transform() -> void:
	if _leaf_mesh and _leaf_body:
		var local_xform := global_transform.affine_inverse() * _leaf_mesh.global_transform
		_leaf_body.transform = local_xform
