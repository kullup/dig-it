extends RefCounted

const BucketGeometry := preload("res://excavator_bucket_soil.gd")
const BrickWall := preload("res://brick_wall.gd")
const SHELL_THICKNESS := 0.034
const MIN_STRIKE_SPEED := 0.15
const MIN_PRESS_SPEED := 0.025
const LOADED_JOINT_SPEED := 0.32
const COLLIDER_POSITION_TOLERANCE := 0.0005
const COLLIDER_AXIS_TOLERANCE := 0.00035

var _parts: Array[ContactPart] = []
var _joints: Array[Node3D]
var _steel := PhysicsMaterial.new()
var _query := PhysicsShapeQueryParameters3D.new()


class ContactPart:
	var body: RigidBody3D
	var frame: Node3D
	var shapes: Array[ConvexPolygonShape3D]
	var joint := -1
	var joint_to_body: Transform3D


func _init(boom: Node3D, stick: Node3D, bucket: Node3D, blade: Node3D,
		undercarriage: MeshInstance3D, cab: MeshInstance3D) -> void:
	_joints = [boom, stick, bucket]
	_steel.friction = 0.85
	_query.collision_mask = BrickWall.BONDED_LAYER
	_query.margin = 0.004
	# Split at changes in the arm profiles so the hulls follow the bends.
	_add_arm_contact(0, ^"BoomMesh", "BoomBrickCollider", [0.65, 1.10])
	_add_arm_contact(1, ^"StickMesh", "StickBrickCollider", [-0.22, 0.10])
	_add_contact(bucket, "BucketBrickCollider", _bucket_shell(), 2)

	var blade_mesh := blade.get_node_or_null(^"BladeMesh") as MeshInstance3D
	if blade_mesh != null and blade_mesh.mesh != null:
		# The mounting arms share this mesh. Keep the space behind the blade open.
		var blade_plate := _mesh_sections(blade_mesh.mesh, [], Vector3.AXIS_Z, 0.92)
		_add_contact(blade_mesh, "BladeBrickCollider", blade_plate)
	# Split across the inside edges of the belts to leave clearance under the chassis.
	var chassis_hulls := _mesh_sections(undercarriage.mesh, [-0.48, 0.50], Vector3.AXIS_X)
	_add_contact(undercarriage, "UndercarriageBrickCollider", chassis_hulls)
	_add_contact(cab, "CabBrickCollider", [cab.mesh.create_convex_shape(true)])


func limit_joint_travel(travel: Vector3, delta: float) -> Vector3:
	if travel.is_zero_approx():
		return travel

	var predicted: Array[Transform3D] = []
	var frame := _joints[0].get_parent_node_3d().global_transform
	for index in _joints.size():
		var joint_pose := _joints[index].transform
		joint_pose.basis *= Basis(Vector3.RIGHT, deg_to_rad(travel[index]))
		frame *= joint_pose
		predicted.append(frame)

	var space := _joints[0].get_world_3d().direct_space_state
	var loaded := Vector3.ONE
	var pressing: Dictionary[RigidBody3D, bool] = {}
	for part in _parts:
		if part.joint < 0:
			continue
		var current := part.frame.global_transform
		var target := predicted[part.joint] * part.joint_to_body
		if current.is_equal_approx(target):
			continue
		var target_to_current := current * target.affine_inverse()
		_query.transform = target
		for shape in part.shapes:
			_query.shape = shape
			var hit := space.get_rest_info(_query)
			if hit.is_empty():
				continue
			var point: Vector3 = hit.point
			var normal: Vector3 = hit.normal
			var velocity := (point - target_to_current * point) / delta
			if velocity.dot(normal) >= -MIN_PRESS_SPEED:
				continue
			var brick := instance_from_id(hit.collider_id) as RigidBody3D
			if brick == null:
				continue
			if not pressing.has(brick):
				var wall := brick.get_parent() as BrickWall
				pressing[brick] = wall != null and wall.press(brick, velocity * LOADED_JOINT_SPEED, delta)
			if pressing[brick]:
				for index in part.joint + 1:
					var joint := _joints[index]
					var angular_step := joint.global_basis.x * deg_to_rad(travel[index])
					var joint_speed := angular_step.cross(point - joint.global_position) / delta
					if joint_speed.dot(normal) < -MIN_PRESS_SPEED:
						loaded[index] = LOADED_JOINT_SPEED
	return travel * loaded


func step(delta: float, joints_driven: bool) -> void:
	var space := _parts[0].body.get_world_3d().direct_space_state
	var struck: Dictionary[RigidBody3D, Vector3] = {}
	for part in _parts:
		var current := part.frame.global_transform
		var previous := part.body.global_transform
		# Keep parked contact surfaces static so their debris can sleep.
		if (current.origin.distance_squared_to(previous.origin) < COLLIDER_POSITION_TOLERANCE ** 2
			and current.basis.x.distance_squared_to(previous.basis.x) < COLLIDER_AXIS_TOLERANCE ** 2
			and current.basis.y.distance_squared_to(previous.basis.y) < COLLIDER_AXIS_TOLERANCE ** 2):
			part.body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			continue
		part.body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		part.body.global_transform = current
		# Joint inputs already handle their contacts through the pressure check.
		# A rig carried into the wall by the tracks or cab can still strike it.
		if joints_driven and part.joint >= 0:
			continue
		var current_inverse := current.affine_inverse()
		_query.transform = current
		for shape in part.shapes:
			_query.shape = shape
			for hit in space.intersect_shape(_query, 64):
				var brick := hit.collider as RigidBody3D
				if brick == null:
					continue
				var point := brick.global_position
				var velocity := (point - previous * (current_inverse * point)) / delta
				var prior: Vector3 = struck.get(brick, Vector3.ZERO)
				if velocity.length_squared() >= maxf(MIN_STRIKE_SPEED ** 2, prior.length_squared()):
					struck[brick] = velocity
	for brick: RigidBody3D in struck:
		var wall := brick.get_parent() as BrickWall
		if wall != null:
			wall.strike(brick, struck[brick])


func _add_arm_contact(joint: int, mesh_path: NodePath, body_name: String, splits: Array[float]) -> void:
	var pivot := _joints[joint]
	var mesh := pivot.get_node_or_null(mesh_path) as MeshInstance3D
	if mesh == null or mesh.mesh == null:
		push_warning("Excavator brick contact requires %s/%s." % [pivot.name, mesh_path])
		return
	_add_contact(mesh, body_name, _mesh_sections(mesh.mesh, splits, Vector3.AXIS_Z), joint)


func _add_contact(parent: Node3D, body_name: String, shapes: Array[ConvexPolygonShape3D],
		joint: int = -1) -> void:
	var body := RigidBody3D.new()
	body.name = body_name
	body.freeze = true
	body.top_level = true
	body.collision_layer = BrickWall.EXCAVATOR_LAYER
	body.collision_mask = BrickWall.LOOSE_LAYER
	body.physics_material_override = _steel
	for shape in shapes:
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
	parent.add_child(body)
	body.global_transform = parent.global_transform
	var part := ContactPart.new()
	part.body = body
	part.frame = parent
	part.shapes = shapes
	part.joint = joint
	if joint >= 0:
		part.joint_to_body = _joints[joint].global_transform.affine_inverse() * parent.global_transform
	_parts.append(part)


func _mesh_sections(mesh: Mesh, splits: Array[float], axis: int,
		minimum: float = -INF) -> Array[ConvexPolygonShape3D]:
	var shapes: Array[ConvexPolygonShape3D] = []
	var bounds := mesh.get_aabb()
	var faces := mesh.get_faces()
	var normal := Vector3.ZERO
	normal[axis] = 1.0
	var limits := PackedFloat32Array([maxf(bounds.position[axis], minimum)])
	limits.append_array(PackedFloat32Array(splits))
	limits.append(bounds.end[axis])
	for section in limits.size() - 1:
		var near_plane := Plane(-normal, -limits[section] + 0.004)
		var far_plane := Plane(normal, limits[section + 1] + 0.004)
		var points := PackedVector3Array()
		for index in range(0, faces.size(), 3):
			var triangle := faces.slice(index, index + 3)
			var clipped := Geometry3D.clip_polygon(triangle, near_plane)
			if not clipped.is_empty():
				points.append_array(Geometry3D.clip_polygon(clipped, far_plane))
		var hull := ConvexPolygonShape3D.new()
		hull.points = points
		shapes.append(hull)
	return shapes


func _bucket_shell() -> Array[ConvexPolygonShape3D]:
	var shapes: Array[ConvexPolygonShape3D] = []
	var cavity := PackedVector2Array(BucketGeometry.CAVITY)
	var inside := BucketGeometry.INSIDE_WIDTH * 0.5
	var outside := inside + SHELL_THICKNESS
	# Leave the mouth open. Convex pieces follow the back, floor, lip and cheeks.
	var shell := cavity.slice(1)
	shell.insert(0, Vector2(BucketGeometry.CUTTING_EDGE.y, BucketGeometry.CUTTING_EDGE.z))
	shell.append(cavity[0])
	for index in shell.size() - 1:
		var a := shell[index]
		var b := shell[index + 1]
		var edge := (b - a).normalized()
		var outward := Vector2(-edge.y, edge.x) * SHELL_THICKNESS
		var overlap := edge * 0.006
		shapes.append(_prism(PackedVector2Array([a - overlap, b + overlap, b + overlap + outward,
			a - overlap + outward]), -outside, outside))
	shapes.append(_prism(cavity, -outside, -inside))
	shapes.append(_prism(cavity, inside, outside))
	return shapes


func _prism(section: PackedVector2Array, left: float, right: float) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	for point in section:
		points.append(Vector3(left, point.x, point.y))
		points.append(Vector3(right, point.x, point.y))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape
