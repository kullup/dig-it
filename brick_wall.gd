@tool
extends Node3D

const BONDED_LAYER := 2
const LOOSE_LAYER := 4
const EXCAVATOR_LAYER := 8
const COLUMNS := 12
const COURSES := 20
const BRICK_WIDTH := 0.25
const COURSE_HEIGHT := 0.075
const JOINT := 0.006
const BRICK_DEPTH := 0.12
const BOND_PRESS_SECONDS := 0.12
const CLAY_COLORS := ["a75540", "9a4735", "b36047", "a24e3c", "a95139", "b56a50"]

var _courses: Array[Array] = []
var _material := PhysicsMaterial.new()
var _bond_pressure: Dictionary[RigidBody3D, float] = {}


func _ready() -> void:
	set_physics_process(false)
	_material.friction = 0.85
	var rng := RandomNumberGenerator.new()
	rng.seed = 36785
	var materials: Array[StandardMaterial3D] = []
	for color: String in CLAY_COLORS:
		var clay := StandardMaterial3D.new()
		clay.albedo_color = Color(color)
		clay.roughness = 0.94
		materials.append(clay)
	var full_mesh := BoxMesh.new()
	full_mesh.size = Vector3(BRICK_WIDTH - JOINT, COURSE_HEIGHT - JOINT, BRICK_DEPTH)
	var half_mesh := BoxMesh.new()
	half_mesh.size = Vector3(BRICK_WIDTH * 0.5 - JOINT, full_mesh.size.y, BRICK_DEPTH)
	var full_shape := BoxShape3D.new()
	full_shape.size = full_mesh.size
	var half_shape := BoxShape3D.new()
	half_shape.size = half_mesh.size
	for row in COURSES:
		var course: Array[RigidBody3D] = []
		var staggered := row % 2 == 1
		var left := -COLUMNS * BRICK_WIDTH * 0.5
		for column in COLUMNS + int(staggered):
			var half := staggered and (column == 0 or column == COLUMNS)
			var width := BRICK_WIDTH * (0.5 if half else 1.0)
			var center := Vector3(left + width * 0.5, full_mesh.size.y * 0.5 + row * COURSE_HEIGHT, 0.0)
			var clay := materials[rng.randi_range(0, materials.size() - 1)]
			course.append(_add_brick(center, half_mesh if half else full_mesh,
				half_shape if half else full_shape, clay))
			left += width
		_courses.append(course)


func strike(brick: RigidBody3D, velocity: Vector3) -> void:
	if not brick.freeze:
		return
	_release(brick, velocity.limit_length(3.0) * 0.45)
	set_physics_process(true)


func press(brick: RigidBody3D, velocity: Vector3, delta: float) -> bool:
	if not brick.freeze:
		return false
	var pressure: float = _bond_pressure.get(brick, 0.0) + delta
	if pressure >= BOND_PRESS_SECONDS:
		strike(brick, velocity)
		return false
	_bond_pressure[brick] = pressure
	return true


func _physics_process(_delta: float) -> void:
	# Work upwards so a collapse can continue through every unsupported course.
	for row in range(1, COURSES):
		var lower: Array = _courses[row - 1]
		for column in _courses[row].size():
			var brick: RigidBody3D = _courses[row][column]
			if not brick.freeze:
				continue
			var first := column - row % 2
			var supported := false
			for index in range(maxi(0, first), mini(first + 2, lower.size())):
				supported = supported or lower[index].freeze
			if not supported:
				_release(brick, Vector3.ZERO)
	set_physics_process(false)


func _add_brick(center: Vector3, mesh: BoxMesh, shape: BoxShape3D,
		clay: StandardMaterial3D) -> RigidBody3D:
	var brick := RigidBody3D.new()
	brick.position = center
	brick.freeze = true
	brick.mass = mesh.size.x * mesh.size.y * mesh.size.z * 1750.0
	brick.physics_material_override = _material
	brick.collision_layer = BONDED_LAYER
	brick.collision_mask = 1 | BONDED_LAYER | LOOSE_LAYER | EXCAVATOR_LAYER
	brick.continuous_cd = true
	if not Engine.is_editor_hint():
		var collision := CollisionShape3D.new()
		collision.shape = shape
		brick.add_child(collision)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = clay
	brick.add_child(visual)
	add_child(brick)
	return brick


func _release(brick: RigidBody3D, velocity: Vector3) -> void:
	_bond_pressure.erase(brick)
	brick.collision_layer = LOOSE_LAYER
	brick.freeze = false
	brick.sleeping = false
	brick.linear_velocity = velocity
