extends Node3D

const MIN_ANGLES := Vector3(-32.0, -84.0, -125.0)
const MAX_ANGLES := Vector3(20.0, 0.0, 0.0)
const BASE_PATH := ^"Model/Undercarriage/Base"
const UNDERCARRIAGE_PATH := ^"Model/Undercarriage/UndercarriageMesh"
const BLADE_PATH := ^"Model/Undercarriage/Blade"
const BLADE_EDGE := Vector3(0.0, -0.2538, 1.1153)
const BLADE_WIDTH := 1.59
const BLADE_LIMITS := Vector2(-26.0, 9.0)
const SoilPile := preload("res://soil_pile.gd")
const BucketSoil := preload("res://excavator_bucket_soil.gd")
const BrickContact := preload("res://excavator_brick_contact.gd")
const Parcours := preload("res://parcours.gd")
const Tracks := preload("res://excavator_tracks.gd")
const GroundContact := preload("res://excavator_contact.gd")

@export var starting_angles_degrees := Vector3(-9.0, -34.0, -53.0)
@export var speed_degrees_per_second := Vector3(26.0, 48.0, 64.0)
@export var starting_blade_degrees := -7.0
@export var blade_speed_degrees_per_second := 28.0
@export var drive_speed := 2.0
@export var drive_acceleration := 3.2
@export var drive_braking := 6.5
@export var track_turn_speed_degrees := 55.0
@export var cab_turn_speed_degrees := 50.0
@export var drive_limit := 71.0
@export var ground_height := 0.0
@export var soil_pile: SoilPile
@export var parcours: Parcours

@onready var upper_body: Node3D = get_node_or_null(BASE_PATH)
@onready var _model: Node3D = $Model
@onready var _tracks: Tracks = $Tracks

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
var _undercarriage: MeshInstance3D
var _cab_mesh: MeshInstance3D
var _bucket_mesh: MeshInstance3D
var _blade: Node3D
var _blade_barrel: Node3D
var _blade_rod: Node3D
var _blade_rest: Basis
var _blade_barrel_rest: Basis
var _blade_rod_rest: Basis
var _blade_cylinder_heading: float
var _blade_angle := 0.0
var _plow_resistance := 0.0
var _blade_support := PackedVector3Array()
var _cab_support := PackedVector3Array()
var _bucket_support := PackedVector3Array()
var _ground_support := PackedVector3Array()
var _track_contacts := PackedVector3Array()
var _contact: GroundContact
var _drive_velocity := 0.0
var _turn_input := 0.0
var _bucket_soil: BucketSoil
var _brick_contact: BrickContact


class HoseBinding:
	var bone_index: int
	var frame: Node3D
	var frame_to_bone: Transform3D


func _ready() -> void:
	set_physics_process(false)
	if (not _resolve_rig() or not _configure_bucket_linkage() or not _bind_hoses()
		or not _configure_blade() or not _cache_ground_support()):
		return

	var initial_angles := starting_angles_degrees.clamp(MIN_ANGLES, MAX_ANGLES)
	if _apply_pose(initial_angles):
		_update_blade(starting_blade_degrees)
		_contact = GroundContact.new(_hard_surface, _loose_depth)
		var tools := _tool_contacts()
		_solve_contact(1.0 / 60.0, global_transform, tools, tools)
		_brick_contact = BrickContact.new(_boom, _stick, _bucket, _blade, _undercarriage, _cab_mesh)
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


func _configure_blade() -> bool:
	_blade = get_node_or_null(BLADE_PATH) as Node3D
	_blade_barrel = get_node_or_null(^"Model/Undercarriage/BladeBarrel") as Node3D
	_blade_rod = get_node_or_null(^"Model/Undercarriage/Blade/BladeRod") as Node3D
	if _blade == null or _blade_barrel == null or _blade_rod == null:
		push_error("Excavator rig requires the blade pivot and both cylinder ends.")
		return false
	_blade_rest = _blade.basis
	_blade_barrel_rest = _blade_barrel.basis
	_blade_rod_rest = _blade_rod.basis
	_blade_cylinder_heading = _blade_cylinder_angle()
	return true


func _blade_cylinder_angle() -> float:
	return _in_hinge_plane(_blade.transform * _blade_rod.position - _blade_barrel.position).angle()


func _update_blade(angle: float) -> void:
	_blade_angle = clampf(angle, BLADE_LIMITS.x, BLADE_LIMITS.y)
	var pitch := deg_to_rad(_blade_angle)
	_blade.basis = _blade_rest * Basis(Vector3.RIGHT, pitch)
	var offset := _blade_cylinder_angle() - _blade_cylinder_heading
	_blade_barrel.basis = Basis(Vector3.RIGHT, offset) * _blade_barrel_rest
	_blade_rod.basis = Basis(Vector3.RIGHT, offset - pitch) * _blade_rod_rest


func _physics_process(delta: float) -> void:
	# Check the modifier independently so Shift can switch an already-held key.
	var driving := Input.is_key_pressed(KEY_SHIFT)
	var previous := global_transform
	var previous_tracks := _undercarriage.global_transform
	var previous_tools := _tool_contacts()
	var previous_blade := _blade.global_transform
	var yaw := _drive(delta, driving)
	var direction := Vector3.ZERO
	if not driving:
		direction = Vector3(
			Input.get_axis(&"boom_raise", &"boom_lower"),
			Input.get_axis(&"stick_extend", &"stick_tuck"),
			Input.get_axis(&"bucket_uncurl", &"bucket_curl")
		)
		if _bucket_soil != null:
			direction -= direction.max(Vector3.ZERO) * _bucket_soil.resistance
	var next_angles := (_angles + direction * speed_degrees_per_second * delta).clamp(MIN_ANGLES, MAX_ANGLES)
	next_angles = _angles + _brick_contact.limit_joint_travel(next_angles - _angles, delta)
	var arm_moved := next_angles != _angles
	if arm_moved and not _apply_pose(next_angles):
		set_physics_process(false)
		return
	var blade_input := Input.get_axis(&"blade_raise", &"blade_lower")
	if not is_zero_approx(blade_input):
		_update_blade(_blade_angle + blade_input * blade_speed_degrees_per_second * delta)
	_solve_contact(delta, previous, previous_tools, _tool_contacts())
	_brick_contact.step(delta, arm_moved)
	var movement := global_position - previous.origin
	var forward := (previous.basis.z + global_basis.z).normalized()
	var belt_distance := movement.dot(forward) / maxf(_contact.pose.basis.z.slide(Vector3.UP).length(), 0.75)
	if _bucket_soil != null:
		var cutting := direction.x > 0.0 or direction.y > 0.0 or direction.z > 0.0
		_bucket_soil.step(cutting or absf(belt_distance) > 0.001, delta)
		_work_soil(previous_blade, blade_input, belt_distance, yaw, delta)
	_tracks.advance(previous_tracks, belt_distance, yaw)


func _drive(delta: float, driving: bool) -> float:
	var throttle := 0.0
	var steering := 0.0
	if driving:
		throttle = Input.get_axis(&"stick_tuck", &"stick_extend")
		steering = Input.get_axis(&"bucket_curl", &"boom_lower")
		var slew := Input.get_axis(&"bucket_uncurl", &"boom_raise")
		if not is_zero_approx(slew):
			upper_body.rotate_y(slew * deg_to_rad(cab_turn_speed_degrees) * delta)

	var ground_basis := _contact.pose.basis
	var grade := ground_basis.z.y * throttle
	var slope_factor := clampf(1.0 - 1.15 * maxf(grade, 0.0) - 0.35 * absf(ground_basis.x.y), 0.35, 1.0)
	var grip := lerpf(0.38, 1.0, sqrt(_contact.track_load))
	var resistance := maxf(_plow_resistance, _contact.hull_load * 0.64)
	var target_speed := throttle * drive_speed * slope_factor * grip * (1.0 - resistance)
	var braking := is_zero_approx(throttle) or throttle * _drive_velocity < 0.0
	var acceleration := drive_braking if braking else drive_acceleration
	_drive_velocity = move_toward(_drive_velocity, target_speed, acceleration * delta)
	_turn_input = move_toward(_turn_input, steering, 7.0 * delta)
	var speed_ratio := absf(_drive_velocity) / maxf(drive_speed, 0.01)
	var steering_factor := lerpf(1.0, 0.62, clampf(speed_ratio, 0.0, 1.0))
	var yaw := _turn_input * steering_factor * grip * deg_to_rad(track_turn_speed_degrees) * delta
	rotate_y(yaw)

	# The excavator faces +Z. Constrain travel to the playable ground.
	var next_position := position + basis.z * _drive_velocity * delta
	position.x = clampf(next_position.x, -drive_limit, drive_limit)
	position.z = clampf(next_position.z, -drive_limit, drive_limit)
	return yaw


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


func _cache_ground_support() -> bool:
	_undercarriage = get_node_or_null(UNDERCARRIAGE_PATH) as MeshInstance3D
	_cab_mesh = upper_body.get_node_or_null(^"BaseMesh") as MeshInstance3D
	_bucket_mesh = _bucket.get_node_or_null(^"BucketMesh") as MeshInstance3D
	if _undercarriage == null or _cab_mesh == null or _bucket_mesh == null:
		push_error("Excavator ground contact requires the undercarriage, cab and bucket meshes.")
		return false

	_model_rest = _model.transform
	var undercarriage_frame := _chassis_frame(_undercarriage)
	var lower_hull := _hull_samples(_undercarriage, 0.13, 0.30)
	_bucket_support = _hull_samples(_bucket_mesh, 0.11, INF)
	_cab_support = _hull_samples(_cab_mesh, 0.23, 0.88)
	if lower_hull.is_empty() or _bucket_support.is_empty() or _cab_support.is_empty():
		push_error("Excavator could not build the ground contact hulls.")
		return false
	for point in lower_hull:
		var offset := Vector2(point.x, point.x) - Tracks.TRACK_CENTERS
		if minf(absf(offset.x), absf(offset.y)) < 0.172:
			_track_contacts.append(undercarriage_frame * point)
		else:
			_ground_support.append(undercarriage_frame * point)

	# The rolling ends sit above the flat belt so they meet a ramp before its toe
	# reaches the main contact patch.
	for center in [Tracks.TRACK_CENTERS.x, Tracks.TRACK_CENTERS.y]:
		for x in [center - 0.13, center + 0.13]:
			for z in [-0.75, -0.51, -0.27, -0.04, 0.20, 0.44, 0.67]:
				_track_contacts.append(undercarriage_frame * Vector3(x, 0.0, z))
			_track_contacts.append(undercarriage_frame * Vector3(x, 0.035, -0.91))
			_track_contacts.append(undercarriage_frame * Vector3(x, 0.035, 0.83))
	# Keep underside contact distributed over the belly, including its center.
	for x in [-0.43, 0.0, 0.43]:
		for z in [-0.72, -0.36, 0.0, 0.36, 0.72]:
			_ground_support.append(undercarriage_frame * Vector3(x, 0.128, z))
	for index in 11:
		_blade_support.append(BLADE_EDGE + Vector3.RIGHT * lerpf(-0.805, 0.805, index / 10.0))
	_tracks.configure(_undercarriage, _surface_height)
	return true


func _hull_samples(mesh: MeshInstance3D, spacing: float, ceiling: float) -> PackedVector3Array:
	if mesh.mesh == null:
		return PackedVector3Array()
	var shape := mesh.mesh.create_convex_shape(true)
	if shape == null:
		return PackedVector3Array()
	var mesh_to_chassis := _chassis_frame(mesh)
	var cells := {}
	for point in shape.points:
		var elevation := (mesh_to_chassis * point).y
		if elevation > ceiling:
			continue
		var cell := Vector3i((point / spacing).floor())
		if not cells.has(cell) or elevation < (mesh_to_chassis * cells[cell]).y:
			cells[cell] = point
	return PackedVector3Array(cells.values())


func _chassis_frame(part: Node3D) -> Transform3D:
	return _model_rest * _model.global_transform.affine_inverse() * part.global_transform


func _tool_contacts() -> PackedVector3Array:
	var tools := _chassis_frame(_blade) * _blade_support
	tools.append_array(_chassis_frame(_bucket_mesh) * _bucket_support)
	return tools


func _solve_contact(delta: float, previous: Transform3D, previous_tools: PackedVector3Array,
		tools: PackedVector3Array) -> void:
	var hull := _ground_support.duplicate()
	hull.append_array(_chassis_frame(_cab_mesh) * _cab_support)
	_contact.step(delta, previous, global_transform, _track_contacts, hull, previous_tools, tools)
	_model.transform = _contact.pose * _model_rest


func _work_soil(previous_blade: Transform3D, blade_input: float, travel: float, yaw: float,
		delta: float) -> void:
	var moved_soil := 0.0
	if travel > 0.0005 or blade_input > 0.0:
		var before := Transform3D(previous_blade.basis, previous_blade * BLADE_EDGE)
		var now := Transform3D(_blade.global_basis, _blade.to_global(BLADE_EDGE))
		moved_soil = soil_pile.cut_edge(before, now, BLADE_WIDTH, 0.0, true)
	var load := clampf(moved_soil / (delta * 0.13), 0.0, 0.75)
	_plow_resistance = lerpf(_plow_resistance, load, 1.0 - exp(-10.0 * delta))
	var frame := _undercarriage.global_transform
	for x in [Tracks.TRACK_CENTERS.x, Tracks.TRACK_CENTERS.y]:
		var track_travel := absf(travel - yaw * x)
		var patch := Transform3D(frame.basis, frame * Vector3(x, 0.0, -0.04))
		soil_pile.press_patch(patch, Vector2(0.31, 1.42), track_travel)
	if _contact.hull_load > 0.05:
		var belly := Transform3D(frame.basis, frame * Vector3(0.0, 0.128, 0.0))
		soil_pile.press_patch(belly, Vector2(0.89, 1.49), absf(travel) + absf(yaw) * 0.5)


func _hard_surface(point: Vector3) -> float:
	return ground_height + (parcours.height_above_ground(point) if parcours != null else 0.0)


func _loose_depth(point: Vector3) -> float:
	return soil_pile.loose_depth_at(point) if soil_pile != null else 0.0


func _surface_height(point: Vector3) -> float:
	return _hard_surface(point) + _loose_depth(point)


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
