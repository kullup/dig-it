extends Node3D

const MIN_ANGLES := Vector3(-32.0, -76.0, -125.0)
const MAX_ANGLES := Vector3(1.5, 0.0, 0.0)

@export var starting_angles_degrees := Vector3(-9.0, -34.0, -53.0)
@export var speed_degrees_per_second := Vector3(26.0, 48.0, 64.0)

@onready var _base: Node3D = $Model/Base
@onready var _boom: Node3D = $Model/Base/Boom
@onready var _stick: Node3D = $Model/Base/Boom/Stick
@onready var _bucket: Node3D = $Model/Base/Boom/Stick/Bucket
@onready var _rocker: Node3D = $Model/Base/Boom/Stick/Rocker
@onready var _rocker_pin: Node3D = $Model/Base/Boom/Stick/Rocker/RockerPin
@onready var _bucket_lug: Node3D = $Model/Base/Boom/Stick/Bucket/BucketLug
@onready var _coupler: Node3D = $Model/Base/Boom/Stick/Rocker/RockerPin/Coupler
@onready var _boom_barrel: Node3D = $Model/Base/BoomBarrel
@onready var _boom_rod: Node3D = $Model/Base/Boom/BoomRod
@onready var _stick_barrel: Node3D = $Model/Base/Boom/StickBarrel
@onready var _stick_rod: Node3D = $Model/Base/Boom/Stick/StickRod
@onready var _bucket_barrel: Node3D = $Model/Base/Boom/Stick/BucketBarrel
@onready var _bucket_rod: Node3D = $Model/Base/Boom/Stick/Rocker/RockerPin/BucketRod
@onready var _hose_skin: Skeleton3D = $Model/Base/HoseSkin/Skeleton3D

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
	_boom_rest = _boom.basis
	_stick_rest = _stick.basis
	_bucket_rest = _bucket.basis
	_rocker_rest = _rocker.basis

	var rocker_arm := _in_hinge_plane(_rocker_rest * _rocker_pin.position)
	var lug_offset := _in_hinge_plane(_stick.to_local(_bucket_lug.global_position) - _rocker.position)
	_rocker_radius = rocker_arm.length()
	_rocker_rest_heading = rocker_arm.angle()
	_link_length = lug_offset.distance_to(rocker_arm)
	_link_branch = signf(lug_offset.cross(rocker_arm))

	var hose_frames := {
		&"HoseBase": _base,
		&"HoseBoom": _boom,
		&"HoseStick": _stick,
		&"HoseBoomBarrel": _boom_barrel,
		&"HoseStickBarrel": _stick_barrel,
	}
	for bone_name: StringName in hose_frames:
		var binding := HoseBinding.new()
		binding.bone_index = _hose_skin.find_bone(bone_name)
		binding.frame = hose_frames[bone_name]
		binding.frame_to_bone = (binding.frame.global_transform.affine_inverse()
			* _hose_skin.global_transform * _hose_skin.get_bone_rest(binding.bone_index))
		_hose_bindings.append(binding)

	_angles = starting_angles_degrees.clamp(MIN_ANGLES, MAX_ANGLES)
	_apply_pose()


func _physics_process(delta: float) -> void:
	var direction := Vector3(
		Input.get_axis(&"boom_raise", &"boom_lower"),
		Input.get_axis(&"stick_extend", &"stick_tuck"),
		Input.get_axis(&"bucket_uncurl", &"bucket_curl")
	)
	var next_angles := (_angles + direction * speed_degrees_per_second * delta).clamp(
		MIN_ANGLES, MAX_ANGLES
	)
	if next_angles != _angles:
		_angles = next_angles
		_apply_pose()


func _apply_pose() -> void:
	_boom.basis = _boom_rest * Basis(Vector3.RIGHT, deg_to_rad(_angles.x))
	_stick.basis = _stick_rest * Basis(Vector3.RIGHT, deg_to_rad(_angles.y))
	_bucket.basis = _bucket_rest * Basis(Vector3.RIGHT, deg_to_rad(_angles.z))

	# Find the pin shared by the rocker and coupler on the authored side of the linkage.
	var lug_offset := _in_hinge_plane(_stick.to_local(_bucket_lug.global_position) - _rocker.position)
	var distance := lug_offset.length()
	var cosine := (distance * distance + _rocker_radius * _rocker_radius
		- _link_length * _link_length) / (2.0 * distance * _rocker_radius)
	var rocker_angle := lug_offset.angle() + _link_branch * acos(clampf(cosine, -1.0, 1.0))
	_rocker.basis = _rocker_rest * Basis(Vector3.RIGHT, rocker_angle - _rocker_rest_heading)
	_aim_at_pin(_coupler, _bucket_lug)

	_aim_at_pin(_boom_barrel, _boom_rod)
	_aim_at_pin(_boom_rod, _boom_barrel)
	_aim_at_pin(_stick_barrel, _stick_rod)
	_aim_at_pin(_stick_rod, _stick_barrel)
	_aim_at_pin(_bucket_barrel, _bucket_rod)
	_aim_at_pin(_bucket_rod, _bucket_barrel)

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
