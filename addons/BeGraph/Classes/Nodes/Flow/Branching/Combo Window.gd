@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Combo Window"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Opens a timed window after an action; triggers Follow-Up if {condition} becomes true or the optional signal fires before {duration} elapses, otherwise branches to Recover."

@export var duration : float = 0.6
@export var min_delay : float = 0.0
@export var condition : bool = false
@export var node : NodePath = NodePath("")
@export var signal_name : StringName = &""

var _elapsed : float = 0.0
var _sig_fired : bool = false
var _sig_obj : Object = null
var _sig_name : StringName = &""
var _sig_cb : Callable = Callable()
var _chosen : int = -1

func on_start() -> void:
	_elapsed = 0.0
	_sig_fired = false
	_chosen = -1
	_disconnect_signal()

	_sig_name = eval(&"signal_name")
	if _sig_name != &"":
		_sig_obj = eval(&"node", true)
		if _sig_obj != null and is_instance_valid(_sig_obj) and _sig_obj.has_signal(_sig_name):
			var argc : int = 0
			for s in _sig_obj.get_signal_list():
				if StringName(s["name"]) == _sig_name:
					argc = (s["args"] as Array).size()
					break
			_sig_cb = _on_signal_fired.unbind(argc) if argc > 0 else _on_signal_fired
			_sig_obj.connect(_sig_name, _sig_cb, CONNECT_ONE_SHOT)

func _on_signal_fired() -> void:
	_sig_fired = true

func _disconnect_signal() -> void:
	if _sig_obj != null and is_instance_valid(_sig_obj) and _sig_cb.is_valid() and _sig_obj.is_connected(_sig_name, _sig_cb):
		_sig_obj.disconnect(_sig_name, _sig_cb)
	_sig_obj = null
	_sig_cb = Callable()

func tick(delta: float) -> Status:
	if _chosen != -1:
		return tick_condition(delta, _chosen)

	_elapsed += delta
	var min_d : float = maxf(0.0, float(eval(&"min_delay")))
	var win : float = maxf(0.0, float(eval(&"duration")))
	if _elapsed >= min_d and (_sig_fired or bool(eval(&"condition"))):
		_chosen = 0
		_disconnect_signal()
		return tick_condition(delta, 0)
	if _elapsed >= win:
		_chosen = 1
		_disconnect_signal()
		return tick_condition(delta, 1)
	return Status.RUNNING

func on_end(_status: Status) -> void:
	_disconnect_signal()
	_elapsed = 0.0
	_sig_fired = false
	_chosen = -1

func set_instruction() -> String: return "Combo window {duration}s if {condition}"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Follow-Up", "Recover"])
