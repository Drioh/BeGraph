@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Utility Score Selector"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Evaluates a numeric Blackboard score (optionally remapped by a Curve) for each dynamic branch and ticks the highest-scoring branch, applying hysteresis to prevent flickering."

@export var options : PackedStringArray = PackedStringArray(["Option 0", "Option 1"])
@export var score_keys : PackedStringArray = PackedStringArray()
@export var response_curves : Array[Curve] = []
@export var hysteresis : float = 0.1
@export var min_threshold : float = 0.0

var _active_index : int = -1

func on_end(_status: Status) -> void:
	_active_index = -1

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var count : int = conditions.size()
	if count == 0:
		return Status.FAILURE

	var keys : PackedStringArray = eval(&"score_keys")
	var curves : Array = eval(&"response_curves")
	var hyst : float = float(eval(&"hysteresis"))
	var min_thr : float = float(eval(&"min_threshold"))

	var best_idx : int = -1
	var best_score : float = -INF
	for i in count:
		var raw : float = 0.0
		if i < keys.size() and not keys[i].is_empty():
			raw = float(graph.get_blackboard_value(StringName(keys[i]), 0.0))
		var score : float = raw
		if i < curves.size() and curves[i] is Curve:
			score = (curves[i] as Curve).sample_baked(clampf(raw, 0.0, 1.0))
		if i == _active_index:
			score += hyst
		if score > best_score:
			best_score = score
			best_idx = i

	if best_idx < 0 or (best_score - (hyst if best_idx == _active_index else 0.0)) < min_thr:
		_active_index = -1
		return Status.FAILURE

	_active_index = best_idx
	return tick_condition(delta, best_idx)

func get_condition_source_property() -> StringName: return &"options"
func set_instruction() -> String: return "Utility Selector (hysteresis: {hysteresis})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Option 0", "Option 1"])
