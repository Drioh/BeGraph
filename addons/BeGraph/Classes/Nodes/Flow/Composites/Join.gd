@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Join"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Synchronizes multiple incoming branches before continuing: ANY (first branch), ALL (every incoming branch), or THRESHOLD (at least N branches)."

enum Mode { ANY, ALL, THRESHOLD }

@export var mode : Mode = Mode.ALL:
	set(v):
		if mode == v:
			return
		mode = v
		notify_property_list_changed()
@export_range(1, 32, 1) var threshold : int = 2

var _arrived : Dictionary[StringName, bool] = {}
var _unlocked : bool = false
var _completed : bool = false
var _last_tick_id : int = -1
var _last_forwarded_status : Status = Status.RUNNING

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "threshold" and mode != Mode.THRESHOLD:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func _manual_successor_propagation() -> bool:
	return true

func _reset_join() -> void:
	_arrived.clear()
	_unlocked = false
	_completed = false
	_last_tick_id = -1
	_last_forwarded_status = Status.RUNNING

func abort_running(visited: Dictionary = {}) -> void:
	_reset_join()
	super.abort_running(visited)

func _on_abort_running(_visited: Dictionary) -> void:
	_reset_join()

func tick(delta: float) -> Status:
	var agent : BehaviorAgent = get_agent()
	var tick_id : int = agent.current_tick_id if agent != null else -1

	if tick_id != -1 and _last_tick_id == tick_id:
		return _last_forwarded_status

	var total : int = maxi(1, _incoming_count)
	if _completed:
		if _last_caller != &"" and not _arrived.has(_last_caller):
			_arrived[_last_caller] = true
			var cached : Status = _last_forwarded_status
			if _arrived.size() >= total:
				_completed = false
				_arrived.clear()
			return cached
		_reset_join()

	if _last_caller != &"":
		_arrived[_last_caller] = true

	if not _unlocked:
		var required : int = 1
		match eval(&"mode") as Mode:
			Mode.ANY: required = 1
			Mode.ALL: required = total
			Mode.THRESHOLD: required = clampi(int(eval(&"threshold")), 1, total)
		if _arrived.size() < required:
			return Status.RUNNING
		_unlocked = true

	var status : Status = tick_next(delta)
	_last_tick_id = tick_id
	_last_forwarded_status = status

	if status != Status.RUNNING:
		_unlocked = false
		if _arrived.size() >= total:
			_arrived.clear()
			_completed = false
		else:
			_completed = true
	return status

func set_instruction() -> String: return "Join ({mode})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
