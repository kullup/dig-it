extends Node3D

const MIN_ANGLES := Vector3(-32.0, -84.0, -125.0)
const MAX_ANGLES := Vector3(20.0, 0.0, 0.0)
const BASE_PATH := ^"Model/Undercarriage/Base"
const UNDERCARRIAGE_PATH := ^"Model/Undercarriage/UndercarriageMesh"
const MAX_CHASSIS_TIP := deg_to_rad(18.0)
const CONTACT_SOLVE_STEPS := 14
const BUCKET_CLEARANCE := 0.0001
const TERRAIN_CHECK_REACH := 5.0
const SoilPile := preload("res://soil_pile.gd")
const BucketSoil := preload("res://excavator_bucket_soil.gd")
const Parcours := preload("res://parcours.gd")
const Tracks := preload("res://excavator_tracks.gd")

@export var starting_angles_degrees := Vector3(-9.0, -34.0, -53.0)
@export var speed_degrees_per_second := Vector3(26.0, 48.0, 64.0)
@export var drive_speed := 2.0
@export var track_turn_speed_degrees := 55.0
@export var cab_turn_speed_degrees := 50.0
@export var drive_limit := 71.0
@export var ground_height := 0.0
@export var soil_pile: SoilPile
@export var parcours: Parcours

@onready var upper_body: Node3D = get_node_or_null(BASE_PATH)
@onready var _model: Node3D = $Model
@onready var _tracks: Node3D = $Tracks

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
var _model_rest: Transform3D
var _bucket_mesh: MeshInstance3D
var _bucket_support := PackedVector3Array()
var _ground_support := PackedVector3Array()
var _track_corners := PackedVector3Array()
var _course_elevation := 0.0
var _bucket_soil: BucketSoil


class HoseBinding:
	var bone_index: int
	var frame: Node3D
	var frame_to_bone: Transform3D


func _ready() -> void:
	set_physics_process(false)
	if (not _resolve_rig() or not _configure_bucket_linkage() or not _bind_hoses()
		or not _cache_ground_support()):
		return

	var initial_angles := starting_angles_degrees.clamp(MIN_ANGLES, MAX_ANGLES)
	if _apply_pose(initial_angles):
		if soil_pile != null:
			_bucket_soil = BucketSoil.new(_bucket, soil_pile)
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
		if _bucket_soil != null:
			_bucket_soil.step(false, delta)
		return

	var direction := Vector3(
		Input.get_axis(&"boom_raise", &"boom_lower"),
		Input.get_axis(&"stick_extend", &"stick_tuck"),
		Input.get_axis(&"bucket_uncurl", &"bucket_curl")
	)
	if _bucket_soil != null:
		direction -= direction.max(Vector3.ZERO) * _bucket_soil.resistance
	var next_angles := (_angles + direction * speed_degrees_per_second * delta).clamp(
		MIN_ANGLES, MAX_ANGLES
	)
	if next_angles != _angles and not _apply_pose(next_angles):
		set_physics_process(false)
		return
	if _bucket_soil != null:
		var cutting := direction.x > 0.0 or direction.y > 0.0 or direction.z > 0.0
		_bucket_soil.step(cutting, delta)


func _drive(delta: float) -> void:
	var throttle := Input.get_axis(&"stick_tuck", &"stick_extend")
	var steering := Input.get_axis(&"bucket_curl", &"boom_lower")
	var slew := Input.get_axis(&"bucket_uncurl", &"boom_raise")
	var previous := global_transform
	var yaw := steering * deg_to_rad(track_turn_speed_degrees) * delta
	rotate_y(yaw)
	if not is_zero_approx(slew):
		upper_body.rotate_y(slew * deg_to_rad(cab_turn_speed_degrees) * delta)

	# The excavator faces +Z. Constrain travel to the playable ground.
	var next_position := position + basis.z * throttle * drive_speed * delta
	position.x = clampf(next_position.x, -drive_limit, drive_limit)
	position.z = clampf(next_position.z, -drive_limit, drive_limit)
	if parcours != null:
		var elevation := parcours.height_above_ground(global_position)
		global_position.y += elevation - _course_elevation
		_course_elevation = elevation
	if previous != global_transform or not is_zero_approx(slew):
		_solve_ground_contact()
	_tracks.advance(previous, global_transform, yaw)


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
	_solve_ground_contact()
	return true


func _cache_ground_support() -> bool:
	var undercarriage := get_node_or_null(UNDERCARRIAGE_PATH) as MeshInstance3D
	_bucket_mesh = _bucket.get_node_or_null(^"BucketMesh") as MeshInstance3D
	if (undercarriage == null or undercarriage.mesh == null
		or _bucket_mesh == null or _bucket_mesh.mesh == null):
		push_error("Excavator ground contact requires the undercarriage and bucket meshes.")
		return false

	var chassis_hull := undercarriage.mesh.create_convex_shape(true)
	var bucket_hull := _bucket_mesh.mesh.create_convex_shape(true)
	if chassis_hull == null or bucket_hull == null:
		push_error("Excavator could not build ground contact hulls.")
		return false

	_model_rest = _model.transform
	var mesh_to_chassis := global_transform.affine_inverse() * undercarriage.global_transform
	_ground_support = mesh_to_chassis * chassis_hull.points
	_bucket_support = bucket_hull.points
	for track_x in [Tracks.TRACK_CENTERS.x, Tracks.TRACK_CENTERS.y]:
		for track_z in [Tracks.CONTACT_ENDS.x, Tracks.CONTACT_ENDS.y]:
			_track_corners.append(mesh_to_chassis * Vector3(track_x, 0.0, track_z))
		# A crest can pass between the two ends of a track.
		_ground_support.append(mesh_to_chassis * Vector3(track_x, 0.0, 0.0))
	_tracks.configure(undercarriage, ground_height)
	return true


func _solve_ground_contact() -> void:
	# Work in the level chassis frame so the previous tick's lift cannot affect contact.
	var bucket_to_chassis := (_model_rest * _model.global_transform.affine_inverse()
		* _bucket_mesh.global_transform)
	var near_course := parcours != null and parcours.is_near(global_position, TERRAIN_CHECK_REACH)
	var ground_basis := _track_ground_basis() if near_course else Basis.IDENTITY
	var contact_basis := ground_basis
	var clearance := _support_clearance(contact_basis, bucket_to_chassis, near_course)
	if clearance.y < clearance.x:
		var reach := bucket_to_chassis.origin
		reach.y = 0.0
		var tip_axis := reach.normalized().cross(Vector3.UP)
		if not tip_axis.is_zero_approx():
			# Tip away from the bucket until the bucket and tracks share the load.
			var low := 0.0
			var high := MAX_CHASSIS_TIP
			for step in CONTACT_SOLVE_STEPS:
				var angle := (low + high) * 0.5
				var candidate := ground_basis * Basis(tip_axis, angle)
				var gap := _support_clearance(candidate, bucket_to_chassis, near_course)
				if gap.y < gap.x:
					low = angle
				else:
					high = angle
			contact_basis = ground_basis * Basis(tip_axis, high)
			clearance = _support_clearance(contact_basis, bucket_to_chassis, near_course)

	var lift := -minf(clearance.x, clearance.y)
	_model.transform = Transform3D(contact_basis, Vector3.UP * lift) * _model_rest


func _track_ground_basis() -> Basis:
	var contacts := PackedVector3Array()
	for corner in _track_corners:
		var point := to_global(corner)
		point.y = ground_height + parcours.height_above_ground(point)
		contacts.append(to_local(point))
	var across := (contacts[2] + contacts[3]) - (contacts[0] + contacts[1])
	var forward := (contacts[1] + contacts[3]) - (contacts[0] + contacts[2])
	var up := forward.cross(across).normalized()
	var heading := Vector3.RIGHT.cross(up).normalized()
	return Basis(up.cross(heading), up, heading)


func _support_clearance(pose: Basis, bucket_to_chassis: Transform3D, near_course: bool) -> Vector2:
	if near_course:
		var world_pose := global_transform * Transform3D(pose, Vector3.ZERO)
		return Vector2(
			_course_clearance(_ground_support, world_pose),
			_course_clearance(_bucket_support, world_pose * bucket_to_chassis) - BUCKET_CLEARANCE
		)

	var up := pose.transposed() * Vector3.UP
	var floor_offset := global_position.y - ground_height
	return Vector2(
		_lowest_projection(_ground_support, up) + floor_offset,
		up.dot(bucket_to_chassis.origin) + floor_offset - BUCKET_CLEARANCE
			+ _lowest_projection(_bucket_support, bucket_to_chassis.basis.transposed() * up)
	)


func _course_clearance(points: PackedVector3Array, world_pose: Transform3D) -> float:
	var lowest := INF
	for point in points:
		var world_point := world_pose * point
		var surface := ground_height + parcours.height_above_ground(world_point)
		lowest = minf(lowest, world_point.y - surface)
	return lowest


func _lowest_projection(points: PackedVector3Array, direction: Vector3) -> float:
	var lowest := INF
	for point in points:
		lowest = minf(lowest, direction.dot(point))
	return lowest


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
