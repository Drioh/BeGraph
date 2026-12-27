@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Alertness Meter"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Maintains a 0..1 suspicion/alertness meter in {blackboard_key}: rises while {detected} is true, decays after {hold_delay} when false, and branches into Unaware, Suspicious, or Alerted."

@export var blackboard_key : StringName = &"alertness"
@export var detected : bool = false
@export var fill_rate : float = 0.6
@export var decay_rate : float = 0.25
@export var hold_delay : float = 1.5
@export var suspicious_threshold : float = 0.35
@export var alerted_threshold : float = 0.95

var _lost_elapsed : float = 0.0

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var key : StringName = eval(&"blackboard_key")
	if key == &"" or graph.get_blackboard_property(key) == null:
		return abort("blackboard variable '%s' not found" % key)

	var level : float = clampf(float(graph.get_blackboard_value(key, 0.0)), 0.0, 1.0)
	if bool(eval(&"detected")):
		_lost_elapsed = 0.0
		level = clampf(level + maxf(0.0, float(eval(&"fill_rate"))) * delta, 0.0, 1.0)
	else:
		_lost_elapsed += delta
		if _lost_elapsed >= maxf(0.0, float(eval(&"hold_delay"))):
			level = clampf(level - maxf(0.0, float(eval(&"decay_rate"))) * delta, 0.0, 1.0)

	graph.set_blackboard_value(key, level)

	var alerted_thr : float = float(eval(&"alerted_threshold"))
	var susp_thr : float = float(eval(&"suspicious_threshold"))
	if level >= alerted_thr:
		return tick_condition(delta, 2)
	if level >= susp_thr:
		return tick_condition(delta, 1)
	return tick_condition(delta, 0)

func set_instruction() -> String: return "Alertness {blackboard_key} (detected: {detected})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Unaware", "Suspicious", "Alerted"])
