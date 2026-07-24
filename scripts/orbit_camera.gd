extends Camera3D


@export var target: Vector3 = Vector3.ZERO

@export_group("Orbit")
@export var distance: float = 55.0
@export var min_distance: float = 20.0
@export var max_distance: float = 90.0
@export var orbit_speed: float = 0.008
@export var zoom_speed: float = 3.0
## Vertical angle limits
@export var min_pitch_deg: float = 5.0
@export var max_pitch_deg: float = 88.0

@export_group("Position bounds")
@export var min_bounds: Vector3 = Vector3(-40.0, 20.0, -30.0)
@export var max_bounds: Vector3 = Vector3(40.0, 50.0, 40.0)

var _yaw: float = 0.0
var _pitch: float = 0.7
var _dragging: bool = false

func _ready() -> void:
	_update_transform()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				distance = clampf(distance - zoom_speed, min_distance, max_distance)
				_update_transform()
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = clampf(distance + zoom_speed, min_distance, max_distance)
				_update_transform()
	elif event is InputEventMouseMotion and _dragging:
		_yaw -= event.relative.x * orbit_speed
		_pitch = clampf(
			_pitch - event.relative.y * orbit_speed,
			deg_to_rad(min_pitch_deg),
			deg_to_rad(max_pitch_deg)
		)
		_update_transform()

func _update_transform() -> void:
	var cp := cos(_pitch)
	var offset := Vector3(cp * sin(_yaw), sin(_pitch), cp * cos(_yaw)) * distance
	var pos := target + offset

	# clamp the resulting position.
	pos.x = clampf(pos.x, min_bounds.x, max_bounds.x)
	pos.y = clampf(pos.y, min_bounds.y, max_bounds.y)
	pos.z = clampf(pos.z, min_bounds.z, max_bounds.z)

	global_position = pos
	look_at(target, Vector3.UP)
