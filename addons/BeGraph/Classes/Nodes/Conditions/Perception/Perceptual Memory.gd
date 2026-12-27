@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Perceptual Memory"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Tracks {target}'s last known position (and optional velocity) in Blackboard while {detected} is true, extrapolating briefly after losing sight until {duration} expires."

@export var target : NodePath = NodePath("")
@export var detected : bool = false
@export var duration : float = 6.0
@export var extrapolate_seconds : float = 0.5
@export var pos_key : StringName = &"last_known_pos"
@export var vel_key : StringName = &""

var _has_memory : bool = false
var _time_since_seen : float = 0.0
var _last_pos : Variant = null
var _last_vel : Variant = null

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")

	var out_pos_k : StringName = eval(&"pos_key")
	var out_vel_k : StringName = eval(&"vel_key")

	if bool(eval(&"detected")):
		var t_node : Node = eval(&"target", true)
		if t_node != null and is_instance_valid(t_node) and (t_node is Node2D or t_node is Node3D):
			var cur_pos : Variant = t_node.global_position
			var cur_vel : Variant = Vector3.ZERO if t_node is Node3D else Vector2.ZERO
			if "velocity" in t_node:
				cur_vel = t_node.get(&"velocity")
			elif _has_memory and _last_pos != null and typeof(_last_pos) == typeof(cur_pos) and delta > 0.0001:
				cur_vel = (cur_pos - _last_pos) / delta

			_has_memory = true
			_time_since_seen = 0.0
			_last_pos = cur_pos
			_last_vel = cur_vel

			if out_pos_k != &"" and graph.get_blackboard_property(out_pos_k) != null:
				graph.set_blackboard_value(out_pos_k, cur_pos)
			if out_vel_k != &"" and graph.get_blackboard_property(out_vel_k) != null:
				graph.set_blackboard_value(out_vel_k, cur_vel)
			return tick_condition(delta, 0)

	if _has_memory:
		_time_since_seen += delta
		var dur : float = maxf(0.0, float(eval(&"duration")))
		if _time_since_seen < dur:
			var ext : float = maxf(0.0, float(eval(&"extrapolate_seconds")))
			var est_pos : Variant = _last_pos
			if ext > 0.0 and _last_vel != null and typeof(_last_pos) == typeof(_last_vel):
				est_pos = _last_pos + _last_vel * minf(_time_since_seen, ext)
			if out_pos_k != &"" and graph.get_blackboard_property(out_pos_k) != null:
				graph.set_blackboard_value(out_pos_k, est_pos)
			return tick_condition(delta, 1)
		_has_memory = false
		_last_pos = null
		_last_vel = null

	return tick_condition(delta, 2)

func set_instruction() -> String: return "Remember {target} for {duration}s -> {pos_key}"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Fresh", "Stale", "Forgotten"])
