extends RefCounted

# Heave, pitch and roll are dynamic. The track motors control planar travel and yaw.
# Inertia is divided by machine mass because every impulse uses the same mass units.
const CENTER_OF_MASS := Vector3(0.0055, 0.60, -0.13)
const INVERSE_INERTIA := Vector3(1.0, 1.0 / 0.55, 1.0 / 0.36)
const SUBSTEPS := 3
const IMPULSE_PASSES := 7
const SKIN := 0.002
const SOIL_SINK := 0.026

var pose := Transform3D.IDENTITY
var track_load := 1.0
var hull_load := 0.0

var _lift := 0.0
var _velocity := Vector3.ZERO # Vertical speed, pitch speed, roll speed.
var _hard_height: Callable
var _soil_depth: Callable
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _jacobians := PackedVector3Array()
var _targets := PackedFloat32Array()
var _impulses := PackedFloat32Array()


func _init(hard_height: Callable, soil_depth: Callable) -> void:
	_hard_height = hard_height
	_soil_depth = soil_depth


func step(delta: float, previous: Transform3D, current: Transform3D, tracks: PackedVector3Array,
		hull: PackedVector3Array, previous_tools: PackedVector3Array, tools: PackedVector3Array) -> void:
	var dt := delta / SUBSTEPS
	var angular_damping := exp(-lerpf(0.65, 3.6, track_load) * dt)
	var track_impulse := 0.0
	var hull_impulse := 0.0
	for substep in SUBSTEPS:
		var fraction := float(substep + 1) / SUBSTEPS
		var frame := previous.interpolate_with(current, fraction) * pose
		_velocity.x -= _gravity * dt
		_velocity.y *= angular_damping
		_velocity.z *= angular_damping
		_jacobians.clear()
		_targets.clear()
		_impulses.clear()
		for point in tracks:
			_add_contact(point, frame, dt, true)
		var track_end := _impulses.size()
		for point in hull:
			_add_contact(point, frame, dt, true)
		var hull_end := _impulses.size()
		for index in tools.size():
			var point := previous_tools[index].lerp(tools[index], fraction)
			_add_contact(point, frame, dt, false)
		_solve_impulses()
		for index in track_end:
			track_impulse += _impulses[index]
		for index in range(track_end, hull_end):
			hull_impulse += _impulses[index]
		_integrate(dt)

	var weight := 1.0 - exp(-10.0 * delta)
	track_load = lerpf(track_load, clampf(track_impulse / (_gravity * delta), 0.0, 1.0), weight)
	hull_load = lerpf(hull_load, clampf(hull_impulse / (_gravity * delta), 0.0, 1.0), weight)


func _add_contact(point: Vector3, frame: Transform3D, dt: float, takes_soil_load: bool) -> void:
	var world_point := frame * point
	var hard := float(_hard_height.call(world_point))
	var soil := float(_soil_depth.call(world_point)) if takes_soil_load else 0.0
	var loose := soil > SOIL_SINK
	var support := hard + maxf(soil - SOIL_SINK, 0.0)
	var gap := world_point.y - support - SKIN
	if gap > 0.07:
		return

	var arm := pose.basis * (point - CENTER_OF_MASS)
	var jacobian := Vector3(1.0, -arm.z, arm.x)
	# Contacts ahead of the track can close their remaining gap this step. Already
	# compressed contacts recover gradually, so crossing a crest cannot snap the hull up.
	var recovery := 0.24 if loose else 0.46
	var target := -gap / dt if gap >= 0.0 else minf(-gap * recovery / dt, 1.0)
	_jacobians.append(jacobian)
	_targets.append(target)
	_impulses.append(0.0)


func _solve_impulses() -> void:
	var count := _impulses.size()
	for iteration in IMPULSE_PASSES:
		# Alternate sweep direction to avoid a persistent lean toward the last track.
		for offset in count:
			var index := offset if iteration % 2 == 0 else count - 1 - offset
			var jacobian := _jacobians[index]
			var response := jacobian * INVERSE_INERTIA
			var correction := (_targets[index] - jacobian.dot(_velocity)) / jacobian.dot(response)
			var applied := maxf(-_impulses[index], correction)
			_impulses[index] += applied
			_velocity += response * applied


func _integrate(dt: float) -> void:
	_lift += _velocity.x * dt
	var angular := Vector3(_velocity.y, 0.0, _velocity.z).limit_length(1.8)
	_velocity.y = angular.x
	_velocity.z = angular.z
	var speed := angular.length()
	if speed > 0.00001:
		var up := Basis(angular / speed, speed * dt) * pose.basis.y
		var forward := Vector3.RIGHT.cross(up).normalized()
		pose.basis = Basis(up.cross(forward), up, forward)
	pose.origin = CENTER_OF_MASS - pose.basis * CENTER_OF_MASS + Vector3.UP * _lift
