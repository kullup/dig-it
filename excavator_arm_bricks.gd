extends RefCounted

const BucketGeometry := preload("res://excavator_bucket_soil.gd")
const BrickWall := preload("res://brick_wall.gd")
const SHELL_THICKNESS := 0.034
const MIN_STRIKE_SPEED := 0.15

var _parts: Array[ArmContact] = []
var _steel := PhysicsMaterial.new()
var _query := PhysicsShapeQueryParameters3D.new()


class ArmContact:
	var body: AnimatableBody3D
	var shapes: Array[ConvexPolygonShape3D]
	var previous: Transform3D


func _init(boom: Node3D, stick: Node3D, bucket: Node3D) -> void:
	_steel.friction = 0.85
	_query.collision_mask = BrickWall.BONDED_LAYER
	_query.margin = 0.004
	# Split at changes in the arm profiles so the hulls follow the bends.
	_add_arm_contact(boom, ^"BoomMesh", "BoomBrickCollider", [0.65, 1.10])
	_add_arm_contact(stick, ^"StickMesh", "StickBrickCollider", [-0.22, 0.10])
	_add_contact(bucket, "BucketBrickCollider", _bucket_shell())


func step(delta: float) -> void:
	var space := _parts[0].body.get_world_3d().direct_space_state
	var struck: Dictionary[RigidBody3D, Vector3] = {}
	for part in _parts:
		var current := part.body.global_transform
		if current.is_equal_approx(part.previous):
			continue
		var current_inverse := current.affine_inverse()
		_query.transform = current
		for shape in part.shapes:
			_query.shape = shape
			for hit in space.intersect_shape(_query, 16):
				var brick := hit.collider as RigidBody3D
				if brick == null:
					continue
				var point := brick.global_position
				var velocity := (point - part.previous * (current_inverse * point)) / delta
				var prior: Vector3 = struck.get(brick, Vector3.ZERO)
				if velocity.length_squared() >= maxf(MIN_STRIKE_SPEED ** 2, prior.length_squared()):
					struck[brick] = velocity
		part.previous = current
	for brick: RigidBody3D in struck:
		var wall := brick.get_parent() as BrickWall
		if wall != null:
			wall.strike(brick, struck[brick])


func _add_arm_contact(pivot: Node3D, mesh_path: NodePath, body_name: String, splits: Array[float]) -> void:
	var mesh := pivot.get_node_or_null(mesh_path) as MeshInstance3D
	if mesh == null or mesh.mesh == null:
		push_warning("Excavator brick contact requires %s/%s." % [pivot.name, mesh_path])
		return
	_add_contact(mesh, body_name, _arm_sections(mesh.mesh, splits))


func _add_contact(parent: Node3D, body_name: String, shapes: Array[ConvexPolygonShape3D]) -> void:
	var body := AnimatableBody3D.new()
	body.name = body_name
	body.sync_to_physics = false
	body.collision_layer = BrickWall.ARM_LAYER
	body.collision_mask = BrickWall.LOOSE_LAYER
	body.physics_material_override = _steel
	for shape in shapes:
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
	parent.add_child(body)
	var part := ArmContact.new()
	part.body = body
	part.shapes = shapes
	part.previous = body.global_transform
	_parts.append(part)


func _arm_sections(mesh: Mesh, splits: Array[float]) -> Array[ConvexPolygonShape3D]:
	var shapes: Array[ConvexPolygonShape3D] = []
	var bounds := mesh.get_aabb()
	var faces := mesh.get_faces()
	var limits := PackedFloat32Array([bounds.position.z])
	limits.append_array(PackedFloat32Array(splits))
	limits.append(bounds.end.z)
	for section in limits.size() - 1:
		var near_plane := Plane(Vector3.FORWARD, -limits[section] + 0.004)
		var far_plane := Plane(Vector3.BACK, limits[section + 1] + 0.004)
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
