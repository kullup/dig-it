extends Camera3D

const ORBIT_HOME := Vector2(deg_to_rad(145.0), deg_to_rad(24.0))
const CAB_HOME := Vector2(PI, deg_to_rad(-12.0))

@export var chassis: Node3D
@export var chassis_model: Node3D
@export var upper_body: Node3D
@export var cab_eye := Vector3(0.085, 1.19, 0.045)
@export var orbit_distance := 7.1
@export var mouse_sensitivity := 0.003
@export var cab_attributes: CameraAttributesPractical

var _first_person := false
var _orbit := ORBIT_HOME
var _look := CAB_HOME

@onready var _orbit_attributes := attributes
@onready var _orbit_blur := (_orbit_attributes as CameraAttributesPractical).dof_blur_amount
@onready var _cab_blur := cab_attributes.dof_blur_amount


func _ready() -> void:
	_orbit_attributes = _orbit_attributes.duplicate()
	cab_attributes = cab_attributes.duplicate()
	attributes = _orbit_attributes
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_view()


func set_depth_of_field(strength: float) -> void:
	var orbit := _orbit_attributes as CameraAttributesPractical
	orbit.dof_blur_far_enabled = strength > 0.0
	orbit.dof_blur_amount = _orbit_blur * strength
	cab_attributes.dof_blur_far_enabled = strength > 0.0
	cab_attributes.dof_blur_amount = _cab_blur * strength


func _process(_delta: float) -> void:
	_update_view()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_camera"):
		_first_person = not _first_person
		attributes = cab_attributes if _first_person else _orbit_attributes
	elif event.is_action_pressed(&"recenter_camera"):
		if _first_person:
			_look = CAB_HOME
		else:
			_orbit = ORBIT_HOME
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: Vector2 = event.screen_relative * mouse_sensitivity
		if _first_person:
			_look.x = wrapf(_look.x - motion.x, -PI, PI)
			_look.y = clampf(_look.y - motion.y, deg_to_rad(-82.0), deg_to_rad(82.0))
		else:
			_orbit.x = wrapf(_orbit.x - motion.x, -PI, PI)
			_orbit.y = clampf(_orbit.y + motion.y, deg_to_rad(6.0), deg_to_rad(80.0))


func _update_view() -> void:
	if _first_person:
		var cab_transform := upper_body.get_global_transform_interpolated()
		var look_basis := Basis.from_euler(Vector3(_look.y, _look.x, 0.0))
		global_transform = Transform3D(cab_transform.basis * look_basis, cab_transform * cab_eye)
		fov = 70.0
	else:
		var chassis_transform := chassis.get_global_transform_interpolated()
		var target := chassis_transform * Vector3(0.0, 1.0, 1.25)
		if chassis_model != null:
			var model_transform := chassis_model.get_global_transform_interpolated()
			target.y += model_transform.origin.y - chassis_transform.origin.y
		var offset := Basis.from_euler(Vector3(-_orbit.y, _orbit.x, 0.0)).z * orbit_distance
		global_position = target + chassis_transform.basis * offset
		look_at(target)
		fov = 48.0
