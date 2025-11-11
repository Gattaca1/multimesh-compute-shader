extends CharacterBody3D

signal dig_hit(hit_position)

# Always swimming fish controller (no gravity, permanently in water)
@export var swim_speed: float = 6.0
@export var swim_sprint_multiplier: float = 1.6
@export var swim_accel: float = 10.0
@export var swim_decel: float = 6.0
@export var turn_bank_strength: float = 0.35 # how much to roll when turning
@export var enable_banking: bool = true
@export var vertical_swim_speed: float = 4.0
@export var vertical_swim_sprint_multiplier: float = 1.2
@export var drag_linear: float = 2.5
@export var drag_quadratic: float = 0.15 # extra damping scaling with speed^2 for more natural water feel
@export var max_pitch_deg: float = 50.0 # pitch clamp so fish doesn't flip
@export var auto_level_speed: float = 1.2 # how quickly unused pitch drifts toward level (degrees/sec)
@export var sprint_accel_multiplier: float = 1.25 # increases acceleration while sprint key held
@export var sprint_drag_scale: float = 0.85 # reduce drag while sprinting (<1 means less drag)

var swim_sprinting: bool = false
var _input_dir: Vector2
var yaw: float = 0.0
var pitch: float = 0.0
var bank_angle: float = 0.0
@export var mouse_sensitivity: float = 0.1
@export var invert_y: bool = false
@export var capture_mouse_on_ready: bool = true

## Dig stuff
@export var dig_max_distance : float = 200.0
## Physics layers mask to consider for shooting (0 means use default). Leave at 0 to hit everything.
@export var dig_collision_mask : int = 0
## Optional group name to restrict what counts as "terrain" for emitting shot_hit. Leave empty to emit on any collider.
@export var terrain_group_name : String = ""

@export var CAMERA : Camera3D

var _fish_shader

func _ready() -> void:
	if capture_mouse_on_ready:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _unhandled_input(event: InputEvent) -> void:
	# Basic digging via left mouse or mapped action (temporary implementation)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		dig()
	elif event.is_action_pressed("dig") and event.is_pressed(): # If user maps a custom action named "dig"
		dig()
		
	if event is InputEventMouseMotion:
		_yaw_pitch_from_mouse(event.relative)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _yaw_pitch_from_mouse(rel: Vector2) -> void:
	yaw -= rel.x * mouse_sensitivity * 0.01
	var dy := rel.y * mouse_sensitivity * 0.01
	pitch += (dy if invert_y else -dy)
	var max_p := deg_to_rad(max_pitch_deg)
	pitch = clamp(pitch, -max_p, max_p)

func _physics_process(delta: float) -> void:
	_process_swim(delta)
	move_and_slide()

func _process_swim(delta: float) -> void:
	# Hold-to-sprint: only swim_sprint action considered (configure in Input Map)
	swim_sprinting = Input.is_action_pressed("swim_sprint")
	
	# Godot's get_vector returns (negative, positive, negative, positive). We map so Y positive means forward.
	# If forward/backward felt inverted, swapping the last two parameters fixes it.
	_input_dir = Input.get_vector("move_left", "move_right", "move_backward", "move_forward")
	var ascend := Input.is_action_pressed("swim_up")
	var descend := Input.is_action_pressed("swim_down")

	if ascend and descend:
		ascend = false
		descend = false

	# Build orientation from yaw/pitch, ignoring camera (camera can be child that inherits transform)
	var base_rot := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var forward := -base_rot.z.normalized()
	var right := base_rot.x.normalized()
	var up := base_rot.y.normalized()

	# Raw directional desire
	var planar := (right * _input_dir.x + forward * _input_dir.y)
	var vertical := Vector3.ZERO
	if ascend:
		vertical += up
	if descend:
		vertical -= up
	var desired := (planar + vertical).normalized()

	# Compute target speeds (horizontal & vertical) based on sprint state
	var base_speed := swim_speed * (swim_sprint_multiplier if swim_sprinting else 1.0)
	var v_speed := vertical_swim_speed * (vertical_swim_sprint_multiplier if swim_sprinting else 1.0)
	var effective_accel := swim_accel * (sprint_accel_multiplier if swim_sprinting else 1.0)

	# Apply drag (linear + quadratic)
	var speed := velocity.length()
	if speed > 0.0001:
		var drag_scale := (sprint_drag_scale if swim_sprinting else 1.0)
		var damping := (drag_linear * drag_scale) + drag_quadratic * speed * drag_scale
		velocity -= velocity * min(1.0, damping * delta)

	if desired.length() > 0.001:
		# Separate vertical component for independent cap
		var vert_component := desired.dot(up)
		var horiz_vec := desired - up * vert_component
		if horiz_vec.length() > 0.001:
			_apply_directional_velocity(horiz_vec.normalized(), base_speed, effective_accel, delta)
		if abs(vert_component) > 0.001:
			_apply_vertical_velocity(sign(vert_component), v_speed, effective_accel, delta)
	else:
		# Decelerate smoothly to rest
		velocity = velocity.move_toward(Vector3.ZERO, swim_decel * delta)

	_update_transform_from_look(forward, right, up, delta)

	if _fish_shader:
		_fish_shader.set_shader_parameter("_AutomaticSwimSpeed", effective_accel/50)

func _apply_directional_velocity(direction: Vector3, target_speed: float, accel: float, delta: float) -> void:
	var current_dir_speed := Vector3(velocity.x, 0, velocity.z).dot(direction)
	var desired_speed := target_speed
	var diff := desired_speed - current_dir_speed
	var step: float = clamp(diff, -accel * delta, accel * delta)
	velocity += direction * step
	# Ensure horizontal component does not exceed target
	var horiz := Vector3(velocity.x, 0, velocity.z)
	var horiz_speed := horiz.length()
	if horiz_speed > target_speed:
		velocity.x = horiz.normalized().x * target_speed
		velocity.z = horiz.normalized().z * target_speed

func _apply_vertical_velocity(sign_dir: float, target_speed: float, accel: float, delta: float) -> void:
	var desired := sign_dir * target_speed
	var diff := desired - velocity.y
	var step: float = clamp(diff, -accel * delta, accel * delta)
	velocity.y += step
	if abs(velocity.y) > target_speed:
		velocity.y = sign(velocity.y) * target_speed

func _update_transform_from_look(forward: Vector3, right: Vector3, up: Vector3, delta: float) -> void:
	# Banking uses horizontal input (strafe) rather than velocity for predictable lean.
	var target_bank := 0.0
	if enable_banking and _input_dir.x != 0.0:
		# Positive _input_dir.x means strafe right; we want right strafe to roll right (right side down),
		# so bank_angle should be positive when input_dir.x > 0. Inverted earlier, now corrected.
		target_bank = _input_dir.x * turn_bank_strength
	bank_angle = lerp(bank_angle, target_bank, clamp(5.0 * delta, 0.0, 1.0))
	var newBasis := Basis(right, up, -forward)
	if enable_banking:
		basis = basis.rotated(forward, bank_angle)
	global_transform.basis = newBasis.orthonormalized()

## Casts a ray forward from the camera to simulate an instant hit-scan bullet.
func dig():
	if not CAMERA:
		push_warning("Cannot shoot: CAMERA reference not set.")
		return

	var origin : Vector3 = CAMERA.global_position
	# In Godot, the camera's local -Z axis points forward.
	var direction : Vector3 = -CAMERA.global_transform.basis.z.normalized()
	var to : Vector3 = origin + direction * dig_max_distance

	var space_state : PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var params := PhysicsRayQueryParameters3D.create(origin, to)
	if dig_collision_mask != 0:
		params.collision_mask = dig_collision_mask
	# Exclude the player so we don't immediately hit ourselves.
	params.exclude = [self]

	var result : Dictionary = space_state.intersect_ray(params)
	if result.is_empty():
		return # Nothing hit

	var collider = result.get("collider")
	if terrain_group_name != "":
		if collider and collider.is_in_group(terrain_group_name):
			emit_signal("dig_hit", result.get("position"))
	else:
		# Emit for any collider when no terrain group restriction is set.
		emit_signal("dig_hit", result.get("position"))
