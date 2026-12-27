@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Rotate Node"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Rotates a 2D or 3D node towards a target angle, towards a target node (with optional ballistic target leading), towards a world position, or continuously spins."

enum Mode { TO_ANGLE, TOWARDS_NODE, TOWARDS_POSITION, CONTINUOUS_SPIN }
enum SpeedMode { SPEED, DURATION }
enum Direction { CLOCKWISE, COUNTERCLOCKWISE }
enum Axis3D { X, Y, Z }

@export_node_path("Node2D", "Node3D") var node : NodePath = NodePath("")
@export var mode : Mode = Mode.TO_ANGLE:
	set(v):
		if mode == v: return
		mode = v
		notify_property_list_changed()
@export var speed_mode : SpeedMode = SpeedMode.SPEED:
	set(v):
		if speed_mode == v: return
		speed_mode = v
		notify_property_list_changed()
@export var angular_speed : float = 90.0
@export var duration : float = 1.0
@export var target_angle : float = 0.0
@export_node_path("Node2D", "Node3D") var target : NodePath = NodePath("")
@export var target_position : Vector3 = Vector3.ZERO
@export var direction : Direction = Direction.CLOCKWISE
@export var axis_3d : Axis3D = Axis3D.Y
@export var arrival_angle_deg : float = 1.0
@export var recalculate_target_each_frame : bool = true
@export var lead_target : bool = false:
	set(v):
		if lead_target == v: return
		lead_target = v
		notify_property_list_changed()
@export var projectile_speed : float = 20.0
@export var loop : bool = false

var _node_ref : Node
var _target_node_ref : Node
var _target_rot : float = 0.0
var _elapsed : float = 0.0
var _is_3d : bool = false
var _prev_target_pos : Variant = null

func _validate_property(property: Dictionary) -> void:
	match property["name"]:
		"angular_speed":
			if speed_mode != SpeedMode.SPEED and mode != Mode.CONTINUOUS_SPIN:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"duration":
			if speed_mode != SpeedMode.DURATION:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"target_angle":
			if mode != Mode.TO_ANGLE:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"target", "lead_target":
			if mode != Mode.TOWARDS_NODE:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"projectile_speed":
			if mode != Mode.TOWARDS_NODE or not lead_target:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"target_position":
			if mode != Mode.TOWARDS_POSITION:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"direction":
			if mode != Mode.CONTINUOUS_SPIN:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"arrival_angle_deg":
			if mode == Mode.CONTINUOUS_SPIN:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"recalculate_target_each_frame":
			if mode != Mode.TOWARDS_NODE and mode != Mode.TOWARDS_POSITION:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR

func on_start() -> void:
	_elapsed = 0.0
	_prev_target_pos = null
	_node_ref = eval(&"node", true)
	if _node_ref == null:
		abort("couldn't resolve node to rotate")
		return
		
	_is_3d = _node_ref is Node3D
	if (eval(&"mode") as Mode) == Mode.TOWARDS_NODE:
		_target_node_ref = eval(&"target", true)
		if _target_node_ref == null:
			abort("couldn't resolve target node to face")
			return
		if _target_node_ref is Node2D or _target_node_ref is Node3D:
			_prev_target_pos = _target_node_ref.global_position
			
	_target_rot = _calculate_target_rotation(0.0)

func tick(delta: float) -> Status:
	if _node_ref == null or not is_instance_valid(_node_ref):
		return Status.FAILURE
	if (eval(&"mode") as Mode) == Mode.CONTINUOUS_SPIN:
		return _tick_spin(delta)
	return _tick_towards(delta)

func _tick_spin(delta: float) -> Status:
	var turn : float = -1.0 if (eval(&"direction") as Direction) == Direction.COUNTERCLOCKWISE else 1.0
	var is_timed : bool = (eval(&"speed_mode") as SpeedMode) == SpeedMode.DURATION
	var dur : float = eval(&"duration") as float
	var step_delta : float = minf(delta, maxf(0.0, dur - _elapsed)) if (is_timed and not eval(&"loop")) else delta
	_set_rotation(_get_rotation() + deg_to_rad(eval(&"angular_speed") as float) * turn * step_delta)
	
	if is_timed:
		_elapsed += delta
		if _elapsed >= dur and not eval(&"loop"):
			_elapsed = 0.0
			return Status.SUCCESS
			
	return Status.RUNNING

func _tick_towards(delta: float) -> Status:
	_elapsed += delta
	var m : Mode = eval(&"mode") as Mode
	if eval(&"recalculate_target_each_frame") and (m == Mode.TOWARDS_NODE or m == Mode.TOWARDS_POSITION):
		_target_rot = _calculate_target_rotation(delta)
		
	var current : float = _get_rotation()
	var diff : float = wrapf(_target_rot - current, -PI, PI)
	var tol : float = maxf(0.0005, deg_to_rad(maxf(0.0, float(eval(&"arrival_angle_deg")))))
	
	if absf(diff) <= tol:
		_set_rotation(_target_rot)
		return _finish()
		
	var step : float = 0.0
	if (eval(&"speed_mode") as SpeedMode) == SpeedMode.SPEED:
		var max_step : float = deg_to_rad(eval(&"angular_speed") as float) * delta
		step = clampf(diff, -max_step, max_step)
	else:
		var rem_t : float = (eval(&"duration") as float) - _elapsed
		if rem_t <= 0.0:
			_set_rotation(_target_rot)
			return _finish()
		step = (diff / rem_t) * delta
		
	_set_rotation(current + step)
	return Status.RUNNING

func _finish() -> Status:
	_elapsed = 0.0
	if eval(&"loop"):
		return Status.RUNNING
	return Status.SUCCESS

func on_end(_status: Status) -> void:
	_node_ref = null
	_target_node_ref = null
	_prev_target_pos = null
	_elapsed = 0.0

func _calculate_target_rotation(delta: float) -> float:
	match eval(&"mode") as Mode:
		Mode.TO_ANGLE: return deg_to_rad(eval(&"target_angle") as float)
		Mode.TOWARDS_NODE:
			if _target_node_ref == null or not is_instance_valid(_target_node_ref):
				return _get_rotation()
			var aim_pos : Variant = _target_node_ref.global_position
			if bool(eval(&"lead_target")):
				var proj_spd : float = maxf(0.001, float(eval(&"projectile_speed")))
				var vel : Variant = null
				if "velocity" in _target_node_ref:
					vel = _target_node_ref.get(&"velocity")
				elif _prev_target_pos != null and typeof(_prev_target_pos) == typeof(aim_pos) and delta > 0.0001:
					vel = (aim_pos - _prev_target_pos) / delta
				_prev_target_pos = aim_pos
				if vel != null and typeof(vel) == typeof(aim_pos):
					var dist : float = _node_ref.global_position.distance_to(aim_pos)
					aim_pos = aim_pos + vel * (dist / proj_spd)
			return _angle_to_world_pos(aim_pos)
		Mode.TOWARDS_POSITION:
			return _angle_to_world_pos(eval(&"target_position"))
	return _get_rotation()

func _angle_to_world_pos(world_pos: Variant) -> float:
	if not _is_3d:
		var p2 : Vector2 = world_pos if world_pos is Vector2 else Vector2((world_pos as Vector3).x, (world_pos as Vector3).y)
		return (_node_ref as Node2D).global_position.angle_to_point(p2)
	var p3 : Vector3 = world_pos if world_pos is Vector3 else Vector3((world_pos as Vector2).x, 0.0, (world_pos as Vector2).y)
	var d : Vector3 = p3 - (_node_ref as Node3D).global_position
	match eval(&"axis_3d") as int:
		0: return atan2(d.y, d.z)
		2: return atan2(d.y, d.x)
		_: return atan2(d.x, d.z)

func _get_rotation() -> float:
	return _node_ref.rotation[eval(&"axis_3d") as int] if _is_3d else _node_ref.rotation

func _set_rotation(angle: float) -> void:
	if _is_3d:
		var r : Vector3 = _node_ref.rotation
		r[eval(&"axis_3d") as int] = angle
		_node_ref.rotation = r
	else:
		_node_ref.rotation = angle

func set_instruction() -> String: return "Rotate {node} ({mode}, axis {axis_3d})"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
