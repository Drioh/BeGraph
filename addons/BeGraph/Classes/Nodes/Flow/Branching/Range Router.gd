@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Range Router"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Routes execution to one of several dynamic output bands based on where {value} falls relative to ascending {thresholds}."

@export var value : float = 0.0
@export var band_labels : PackedStringArray = PackedStringArray(["Low", "Mid", "High"])
@export var thresholds : PackedFloat32Array = PackedFloat32Array([0.33, 0.66])
@export var inclusive_upper : bool = false

func tick(delta: float) -> Status:
	var count : int = conditions.size()
	if count == 0:
		return Status.FAILURE

	var v : float = float(eval(&"value"))
	var cuts : PackedFloat32Array = eval(&"thresholds")
	var inc : bool = bool(eval(&"inclusive_upper"))
	var idx : int = count - 1
	for i in mini(cuts.size(), count - 1):
		if (v <= cuts[i]) if inc else (v < cuts[i]):
			idx = i
			break
	return tick_condition(delta, idx)

func get_condition_source_property() -> StringName: return &"band_labels"
func set_instruction() -> String: return "Route {value} by ranges"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Low", "Mid", "High"])
