extends Node3D

const MIN_ANGLES := Vector3(-32.0, -76.0, -125.0)
const MAX_ANGLES := Vector3(1.5, 0.0, 0.0)
const BASE_PATH := ^"Model/Undercarriage/Base"

@export var starting_angles_degrees := Vector3(-9.0, -34.0, -53.0)
@export var speed_degrees_per_second := Vector3(26.0, 48.0, 64.0)
@export var drive_speed := 2.0
@export var track_turn_speed_degrees := 55.0
@export var cab_turn_speed_degrees := 50.0
@export var drive_limit := 71.0

@onready var upper_body: Node3D = get_node_or_null(BASE_PATH)

var _boom: Node3D
var _stick: Node3D
var _bucket: Node3D
var _rocker: Node3D
var _rocker_pin: Node3D
var _bucket_lug: Node3D
var _coupler: Node3D
var _boom_barrel: Node3D
var _boom_rod: Node3D
var _stick_barrel: Node3D
var _stick_rod: Node3D
var _bucket_barrel: Node3D
var _bucket_rod: Node3D
var _hose_skin: Skeleton3D
var _missing_nodes := PackedStringArray()

var _angles := Vector3.ZERO
var _boom_rest: Basis
var _stick_rest: Basis
var _bucket_rest: Basis
var _rocker_rest: Basis
var _rocker_radius: float
var _rocker_rest_heading: float
var _link_length: float
var _link_branch: float
var _hose_bindings: Array[HoseBinding] = []


class HoseBinding:
	var bone_index: int
	var frame: Node3D
	var frame_to_bone: Transform3D


func _ready() -> void:
	set_physics_process(false)
	if not _resolve_rig() or not _configure_bucket_linkage() or not _bind_hoses():
		return

	var initial_angles := starting_angles_degrees.clamp(MIN_ANGLES, MAX_ANGLES)
	if _apply_pose(initial_angles):
		set_physics_process(true)


func _resolve_rig() -> bool:
	if upper_body == null:
		push_error("Excavator rig requires the upper body pivot at %s." % BASE_PATH)
		return false
	_boom = _require_node_3d(^"Boom")
	_stick = _require_node_3d(^"Boom/Stick")
	_bucket = _require_node_3d(^"Boom/Stick/Bucket")
	_rocker = _require_node_3d(^"Boom/Stick/Rocker")
	_rocker_pin = _require_node_3d(^"Boom/Stick/Rocker/RockerPin")
	_bucket_lug = _require_node_3d(^"Boom/Stick/Bucket/BucketLug")
	_coupler = _require_node_3d(^"Boom/Stick/Rocker/RockerPin/Coupler")
	_boom_barrel = _require_node_3d(^"BoomBarrel")
	_boom_rod = _require_node_3d(^"Boom/BoomRod")
	_stick_barrel = _require_node_3d(^"Boom/StickBarrel")
	_stick_rod = _require_node_3d(^"Boom/Stick/StickRod")
	_bucket_barrel = _require_node_3d(^"Boom/Stick/BucketBarrel")
	_bucket_rod = _require_node_3d(^"Boom/Stick/Rocker/RockerPin/BucketRod")
	var hose_path := ^"HoseSkin/Skeleton3D"
	_hose_skin = upper_body.get_node_or_null(hose_path) as Skeleton3D
	if _hose_skin == null:
		_missing_nodes.append("%s (Skeleton3D)" % hose_path)
	if not _missing_nodes.is_empty():
		push_error("Excavator rig requires these nodes: %s" % ", ".join(_missing_nodes))
		return false

	_boom_rest = _boom.basis
	_stick_rest = _stick.basis
	_bucket_rest = _bucket.basis
	return true


func _require_node_3d(path: NodePath) -> Node3D:
	var node := upper_body.get_node_or_null(path) as Node3D
	if node == null:
		_missing_nodes.append("%s (Node3D)" % path)
	return node


func _configure_bucket_linkage() -> bool:
	_rocker_rest = _rocker.basis
	var rocker_arm := _in_hinge_plane(_rocker_rest * _rocker_pin.position)
	var lug_offset := _bucket_lug_offset(_bucket_rest)
	_rocker_radius = rocker_arm.length()
	_rocker_rest_heading = rocker_arm.angle()
	_link_length = lug_offset.distance_to(rocker_arm)
	var branch := lug_offset.cross(rocker_arm)
	_link_branch = signf(branch)
	if (not rocker_arm.is_finite() or not lug_offset.is_finite()
		or is_zero_approx(_rocker_radius) or is_zero_approx(_link_length) or is_zero_approx(branch)):
		push_error("Excavator rig has degenerate bucket linkage dimensions at rest.")
		return false
	return true


func _bind_hoses() -> bool:
	var hose_frames := {
		&"HoseBase": upper_body,
		&"HoseBoom": _boom,
		&"HoseStick": _stick,
		&"HoseBoomBarrel": _boom_barrel,
		&"HoseStickBarrel": _stick_barrel,
	}
	for bone_name: StringName in hose_frames:
		var bone_index := _hose_skin.find_bone(bone_name)
		if bone_index == -1 or _hose_skin.get_bone_parent(bone_index) != -1:
			push_error("Excavator rig requires a root hose bone named %s." % bone_name)
			return false
		var binding := HoseBinding.new()
		binding.bone_index = bone_index
		binding.frame = hose_frames[bone_name]
		binding.frame_to_bone = (binding.frame.global_transform.affine_inverse()
			* _hose_skin.global_transform * _hose_skin.get_bone_rest(binding.bone_index))
		_hose_bindings.append(binding)
	return true


func _physics_process(delta: float) -> void:
	# Check the modifier independently so Shift can switch an already-held key.
	if Input.is_key_pressed(KEY_SHIFT):
		_drive(delta)
		return

	var direction := Vector3(
		Input.get_axis(&"boom_raise", &"boom_lower"),
		Input.get_axis(&"stick_extend", &"stick_tuck"),
		Input.get_axis(&"bucket_uncurl", &"bucket_curl")
	)
	var next_angles := (_angles + direction * speed_degrees_per_second * delta).clamp(
		MIN_ANGLES, MAX_ANGLES
	)
	if next_angles != _angles and not _apply_pose(next_angles):
		set_physics_process(false)


func _drive(delta: float) -> void:
	var throttle := Input.get_axis(&"stick_tuck", &"stick_extend")
	var steering := Input.get_axis(&"bucket_curl", &"boom_lower")
	var slew := Input.get_axis(&"bucket_uncurl", &"boom_raise")
	rotate_y(steering * deg_to_rad(track_turn_speed_degrees) * delta)
	upper_body.rotate_y(slew * deg_to_rad(cab_turn_speed_degrees) * delta)

	# The excavator faces +Z. Constrain travel to the playable ground.
	var next_position := position + basis.z * throttle * drive_speed * delta
	position.x = clampf(next_position.x, -drive_limit, drive_limit)
	position.z = clampf(next_position.z, -drive_limit, drive_limit)


func _apply_pose(angles: Vector3) -> bool:
	var bucket_basis := _bucket_rest * Basis(Vector3.RIGHT, deg_to_rad(angles.z))
	var rocker_angle := _solve_rocker_angle(bucket_basis)
	if not is_finite(rocker_angle):
		push_error("Excavator bucket linkage cannot reach %.2f degrees from rest." % angles.z)
		return false

	_angles = angles
	_apply_joint_rotations(angles, bucket_basis)
	_apply_bucket_linkage(rocker_angle)
	_update_cylinders()
	_update_hoses()
	return true


func _apply_joint_rotations(angles: Vector3, bucket_basis: Basis) -> void:
	_boom.basis = _boom_rest * Basis(Vector3.RIGHT, deg_to_rad(angles.x))
	_stick.basis = _stick_rest * Basis(Vector3.RIGHT, deg_to_rad(angles.y))
	_bucket.basis = bucket_basis


func _solve_rocker_angle(bucket_basis: Basis) -> float:
	# Find the pin shared by the rocker and coupler on the authored side of the linkage.
	var lug_offset := _bucket_lug_offset(bucket_basis)
	var distance := lug_offset.length()
	if is_zero_approx(distance):
		return NAN
	var cosine := (distance * distance + _rocker_radius * _rocker_radius
		- _link_length * _link_length) / (2.0 * distance * _rocker_radius)
	if absf(cosine) > 1.0 and not is_equal_approx(absf(cosine), 1.0):
		return NAN
	return lug_offset.angle() + _link_branch * acos(clampf(cosine, -1.0, 1.0))


func _bucket_lug_offset(bucket_basis: Basis) -> Vector2:
	return _in_hinge_plane(_bucket.position + bucket_basis * _bucket_lug.position - _rocker.position)


func _apply_bucket_linkage(rocker_angle: float) -> void:
	_rocker.basis = _rocker_rest * Basis(Vector3.RIGHT, rocker_angle - _rocker_rest_heading)
	_aim_at_pin(_coupler, _bucket_lug)


func _update_cylinders() -> void:
	_aim_at_pin(_boom_barrel, _boom_rod)
	_aim_at_pin(_boom_rod, _boom_barrel)
	_aim_at_pin(_stick_barrel, _stick_rod)
	_aim_at_pin(_stick_rod, _stick_barrel)
	_aim_at_pin(_bucket_barrel, _bucket_rod)
	_aim_at_pin(_bucket_rod, _bucket_barrel)


func _update_hoses() -> void:
	# Keep the hose weights attached to the same rigid frames as in Blender.
	var world_to_skin := _hose_skin.global_transform.affine_inverse()
	for binding in _hose_bindings:
		var pose := world_to_skin * binding.frame.global_transform * binding.frame_to_bone
		_hose_skin.set_bone_pose(binding.bone_index, pose)


func _in_hinge_plane(point: Vector3) -> Vector2:
	return Vector2(-point.z, point.y)


func _aim_at_pin(part: Node3D, target: Node3D) -> void:
	var parent := part.get_parent() as Node3D
	var direction := _in_hinge_plane(parent.to_local(target.global_position) - part.position)
	# Each piece was authored with local -Z pointing toward its opposite pin.
	part.basis = Basis(Vector3.RIGHT, direction.angle())
