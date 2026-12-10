extends Node3D

const BELT_SHADER := preload("res://excavator_track_belt.gdshader")
const DIRT_SHADER := preload("res://excavator_track_dirt.gdshader")

# Dimensions in undercarriage mesh space, measured from the two rubber belts.
const BELT_PROFILE := Vector4(-0.807, 0.723, 0.189, 0.191)
const BELT_LENGTH := 2.0 * (BELT_PROFILE.y - BELT_PROFILE.x + PI * BELT_PROFILE.w)
const TRACK_CENTERS := Vector2(-0.658, 0.678)
const CONTACT_ENDS := Vector2(-0.75, 0.67)
const CONTACT_CLEARANCE := 0.045
const PRINT_SPACING := 0.115
const PRINT_LIMIT := 4096

var _undercarriage: MeshInstance3D
var _belt_material: ShaderMaterial
var _belt_travel := Vector2.ZERO
var _ground_height: float
var _prints: MultiMesh
var _next_print := 0
var _print_count := 0
var _print_distance := Vector4.ZERO


func configure(undercarriage: MeshInstance3D, ground_height: float) -> void:
	_undercarriage = undercarriage
	_ground_height = ground_height
	for surface in undercarriage.mesh.get_surface_count():
		var rubber := undercarriage.get_active_material(surface) as StandardMaterial3D
		if rubber == null or rubber.resource_name != "Rubber PBR":
			continue
		_belt_material = ShaderMaterial.new()
		_belt_material.shader = BELT_SHADER
		_belt_material.set_shader_parameter(&"loop_profile", BELT_PROFILE)
		_belt_material.set_shader_parameter(&"rubber_color", rubber.albedo_color)
		_belt_material.set_shader_parameter(&"rubber_roughness", rubber.roughness)
		undercarriage.set_surface_override_material(surface, _belt_material)
		break
	if _belt_material == null:
		push_warning("Excavator undercarriage has no Rubber PBR surface to animate.")
		return

	var dirt := ShaderMaterial.new()
	dirt.shader = DIRT_SHADER
	var imprint := PlaneMesh.new()
	imprint.size = Vector2(0.34, 0.16)
	imprint.material = dirt

	_prints = MultiMesh.new()
	_prints.transform_format = MultiMesh.TRANSFORM_3D
	_prints.mesh = imprint
	_prints.instance_count = PRINT_LIMIT
	_prints.visible_instance_count = 0

	var trail := MultiMeshInstance3D.new()
	trail.name = "DirtTrail"
	trail.multimesh = _prints
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.top_level = true
	add_child(trail)
	trail.global_transform = Transform3D.IDENTITY


func advance(previous: Transform3D, current: Transform3D, yaw: float) -> void:
	if _belt_material == null:
		return
	var movement := current.origin - previous.origin
	if movement.is_zero_approx() and is_zero_approx(yaw):
		return

	var forward := (previous.basis.z + current.basis.z).normalized()
	var drive_distance := movement.dot(forward)
	var chassis_to_track := current.affine_inverse() * _undercarriage.global_transform
	for side in 2:
		var track_x := TRACK_CENTERS[side]
		# Rotating about +Y moves the positive-X belt in the -Z direction.
		var travel := drive_distance - yaw * track_x
		_belt_travel[side] = fposmod(_belt_travel[side] + travel, BELT_LENGTH)

		var rear := chassis_to_track * Vector3(track_x, 0.0, CONTACT_ENDS.x)
		var front := chassis_to_track * Vector3(track_x, 0.0, CONTACT_ENDS.y)
		var rear_grounded := (current * rear).y - _ground_height <= CONTACT_CLEARANCE
		var front_grounded := (current * front).y - _ground_height <= CONTACT_CLEARANCE
		var tight_turn := absf(drive_distance) < absf(yaw) * CONTACT_ENDS.length()
		# Stamp at the exits of the contact patch. Both ends can scrub in a tight turn.
		_trace(side * 2, previous, current, rear, rear_grounded and (
			travel >= 0.0 or tight_turn or not front_grounded
		))
		_trace(side * 2 + 1, previous, current, front, front_grounded and (
			travel < 0.0 or tight_turn or not rear_grounded
		))
	_belt_material.set_shader_parameter(&"belt_travel", _belt_travel)


func _trace(index: int, previous: Transform3D, current: Transform3D, point: Vector3,
		grounded: bool) -> void:
	if not grounded:
		_print_distance[index] = 0.0
		return
	var start := previous * point
	var end := current * point
	var distance := Vector2(end.x - start.x, end.z - start.z).length()
	if is_zero_approx(distance):
		return
	var next := PRINT_SPACING - _print_distance[index]
	while next <= distance:
		var fraction := next / distance
		var origin := start.lerp(end, fraction)
		origin.y = _ground_height + 0.004
		var orientation := previous.basis.slerp(current.basis, fraction)
		_prints.set_instance_transform(_next_print, Transform3D(orientation, origin))
		_next_print = (_next_print + 1) % PRINT_LIMIT
		_print_count = mini(_print_count + 1, PRINT_LIMIT)
		next += PRINT_SPACING
	_print_distance[index] = PRINT_SPACING + distance - next
	_prints.visible_instance_count = _print_count
