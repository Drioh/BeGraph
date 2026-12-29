@tool
## Compact composite [BehaviorNode] that executes a stack of linear [BehaviorNode] steps sequentially as a single visual block.
class_name BehaviorSequenceBlock
extends BehaviorNode

const DISPLAY_NAME : String = "Sequence Block"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Executes stacked linear actions sequentially in order. Supports Memory (resume from the RUNNING step) and Stop On Failure."

@export var steps : Array[BehaviorNode] = []
## When true, resumes directly from the previously RUNNING step instead of re-evaluating earlier steps each tick.
@export var memory : bool = false
## When true, stops and returns FAILURE on the first failing step; when false, continues executing subsequent steps.
@export var stop_on_failure : bool = true

var _position : int = 0
var _last_running_idx : int = -1

func on_start() -> void:
	if not bool(eval(&"memory")):
		_position = 0

func on_end(_status: Status) -> void:
	if not bool(eval(&"memory")):
		_position = 0

func _on_abort_running(visited: Dictionary) -> void:
	_position = 0
	if _last_running_idx >= 0 and _last_running_idx < steps.size():
		var prev : BehaviorNode = steps[_last_running_idx]
		_last_running_idx = -1
		if prev != null:
			prev.abort_running(visited)
	else:
		_last_running_idx = -1

func reset_runtime_state() -> void:
	super.reset_runtime_state()
	for step in steps:
		if step != null:
			step.reset_runtime_state()

func _abort_previous_running(except_idx: int) -> void:
	if _last_running_idx != -1 and _last_running_idx != except_idx and _last_running_idx < steps.size():
		var prev : BehaviorNode = steps[_last_running_idx]
		if prev != null:
			prev.abort_running()
	_last_running_idx = -1

func tick(delta: float) -> Status:
	var count : int = steps.size()
	if count == 0:
		return Status.SUCCESS

	var use_memory : bool = bool(eval(&"memory"))
	var halt_on_fail : bool = bool(eval(&"stop_on_failure"))
	if not use_memory or _position >= count:
		_position = 0

	var i : int = _position
	while i < count:
		var step : BehaviorNode = steps[i]
		if step == null:
			i += 1
			continue
		var status : Status = step.do_tick(delta, false)
		match status:
			Status.RUNNING:
				_abort_previous_running(i)
				_last_running_idx = i
				_position = i if use_memory else 0
				return Status.RUNNING
			Status.ERROR:
				_abort_previous_running(i)
				_position = 0
				return Status.ERROR
			Status.FAILURE:
				if _last_running_idx == i:
					_last_running_idx = -1
				if halt_on_fail:
					_abort_previous_running(i)
					_position = 0
					return Status.FAILURE
			Status.SUCCESS:
				if _last_running_idx == i:
					_last_running_idx = -1
		i += 1

	_last_running_idx = -1
	_position = 0
	return Status.SUCCESS

func get_excluded_properties() -> PackedStringArray:
	return PackedStringArray(["steps"])

func set_instruction() -> String: return ""
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false

func to_debug_info() -> Dictionary:
	var info : Dictionary = super.to_debug_info()
	info["is_sequence_block"] = true
	info["memory"] = memory
	info["stop_on_failure"] = stop_on_failure
	var steps_info : Array[Dictionary] = []
	for step in steps:
		if step == null:
			continue
		var consts : Dictionary = step.get_script().get_script_constant_map() if step.get_script() else {}
		steps_info.append({
			"name": String(step.resource_name),
			"display_name": String(consts.get("DISPLAY_NAME", step.node_category)),
			"instruction": step.instruction,
			"mute_enabled": step.mute_enabled,
			"breakpoint_enabled": step.breakpoint_enabled,
			"decorator": step.decorator.duplicate(),
		})
	info["steps"] = steps_info
	return info

## Compact per-step runtime status list ([enum BehaviorNode.Status] per step, or -1 if null/never ticked).
func get_steps_debug_status() -> Array[int]:
	var out : Array[int] = []
	for step in steps:
		out.append(step.last_status if step != null else -1)
	return out
