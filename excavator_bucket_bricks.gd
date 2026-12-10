extends RefCounted

const BucketGeometry := preload("res://excavator_bucket_soil.gd")
const BrickWall := preload("res://brick_wall.gd")
const SHELL_THICKNESS := 0.034

var _body := AnimatableBody3D.new()
var _shapes: Array[ConvexPolygonShape3D] = []
var _previous: Transform3D
var _query := PhysicsShapeQueryParameters3D.new()


func _init(bucket: Node3D) -> void:
	_body.name = "BucketBrickCollider"
	_body.sync_to_physics = false
	_body.collision_layer = BrickWall.BUCKET_LAYER
	_body.collision_mask = 0
	var steel := PhysicsMaterial.new()
	steel.friction = 0.85
	_body.physics_material_override = steel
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
		_add_prism(PackedVector2Array([a - overlap, b + overlap, b + overlap + outward,
			a - overlap + outward]), -outside, outside)
	_add_prism(cavity, -outside, -inside)
	_add_prism(cavity, inside, outside)
	bucket.add_child(_body)
	_previous = bucket.global_transform
	_query.collision_mask = BrickWall.BONDED_LAYER
	_query.margin = 0.004


func step(delta: float) -> void:
	var current := _body.global_transform
	if current.is_equal_approx(_previous):
		return
	var space := _body.get_world_3d().direct_space_state
	var struck: Dictionary[RigidBody3D, Vector3] = {}
	var current_inverse := current.affine_inverse()
	for shape in _shapes:
		_query.shape = shape
		_query.transform = current
		for hit in space.intersect_shape(_query, 16):
			var brick := hit.collider as RigidBody3D
			if brick == null or struck.has(brick):
				continue
			var point := brick.global_position
			var velocity := (point - _previous * (current_inverse * point)) / delta
			# Ignore small chassis settling motions and stationary contacts.
			if velocity.length_squared() >= 0.0225:
				struck[brick] = velocity
	for brick: RigidBody3D in struck:
		var wall := brick.get_parent() as BrickWall
		if wall != null:
			wall.strike(brick, struck[brick])
	_previous = current


func _add_prism(section: PackedVector2Array, left: float, right: float) -> void:
	var points := PackedVector3Array()
	for point in section:
		points.append(Vector3(left, point.x, point.y))
		points.append(Vector3(right, point.x, point.y))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	_shapes.append(shape)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	_body.add_child(collision)
