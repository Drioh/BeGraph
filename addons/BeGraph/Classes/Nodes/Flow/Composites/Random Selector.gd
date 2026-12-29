@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Random Selector"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Ticks its successors in a randomized order, stopping at the first that returns SUCCESS or RUNNING."

@export var memory : bool = false

var _order : Array[int] = []
var _position : int = 0
var _last_running_idx : int = -1

func _on_abort_running(_visited: Dictionary) -> void:
	_reset()

func _abort_previous_running(except_idx: int) -> void:
	if _last_running_idx == -1 or _last_running_idx == except_idx or _last_running_idx >= _next_ref.size():
		return
	var graph := get_graph()
	if graph != null:
		var prev_node : BehaviorNode = graph.nodes.get(_next_ref[_last_running_idx], null)
		if prev_node != null:
			prev_node.abort_running()
	_last_running_idx = -1

func tick(delta: float) -> Status:
	var count : int = _next_ref.size()
	if count == 0:
		_abort_previous_running(-1)
		_reset()
		return Status.FAILURE
		
	var use_memory : bool = eval(&"memory") as bool
	if not use_memory or _order.size() != count:
		_start_pass(count)
		
	var i : int = _position
	while i < _order.size():
		var child_idx : int = _order[i]
		var status : Status = tick_next(delta, child_idx)
		match status:
			Status.RUNNING:
				_abort_previous_running(child_idx)
				_last_running_idx = child_idx
				if use_memory: _position = i
				else: _position = 0
				return Status.RUNNING
			Status.SUCCESS, Status.ERROR:
				_abort_previous_running(child_idx)
				_reset()
				return status
		i += 1
		
	_abort_previous_running(-1)
	_reset()
	return Status.FAILURE

func _start_pass(count : int) -> void:
	_order.clear()
	for n in count: _order.append(n)
	_order.shuffle()
	_position = 0

func _reset() -> void:
	_order.clear()
	_position = 0
	_last_running_idx = -1

func set_instruction() -> String: return "Random Selector (memory: {memory})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return true
