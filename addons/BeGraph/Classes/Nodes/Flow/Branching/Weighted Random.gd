@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Weighted Random"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Picks one of several dynamic branches using numeric weights (optionally overridden by Blackboard keys), with Standard, No-Repeat, or Deck shuffle modes."

enum Mode { STANDARD, NO_REPEAT, DECK }

@export var choices : PackedStringArray = PackedStringArray(["Choice A", "Choice B"])
@export var weights : PackedFloat32Array = PackedFloat32Array([1.0, 1.0])
@export var weight_keys : PackedStringArray = PackedStringArray()
@export var mode : Mode = Mode.NO_REPEAT

var _picked : int = -1
var _last_picked : int = -1
var _deck_used : Dictionary = {}

func on_start() -> void:
	_picked = _pick_index()

func on_end(_status: Status) -> void:
	_picked = -1

func tick(delta: float) -> Status:
	if _picked < 0 or _picked >= conditions.size():
		return Status.FAILURE
	return tick_condition(delta, _picked)

func _pick_index() -> int:
	var count : int = conditions.size()
	if count == 0:
		return -1
	var graph := get_graph()
	var base_w : PackedFloat32Array = eval(&"weights")
	var keys : PackedStringArray = eval(&"weight_keys")
	var m : Mode = eval(&"mode") as Mode

	var effective : Array[float] = []
	for i in count:
		var w : float = base_w[i] if i < base_w.size() else 1.0
		if graph != null and i < keys.size() and not keys[i].is_empty():
			w = float(graph.get_blackboard_value(StringName(keys[i]), w))
		effective.append(maxf(0.0, w))

	var eligible : Array[int] = []
	var total : float = 0.0
	for i in count:
		if effective[i] <= 0.0:
			continue
		if m == Mode.NO_REPEAT and i == _last_picked:
			continue
		if m == Mode.DECK and _deck_used.has(i):
			continue
		eligible.append(i)
		total += effective[i]

	# Refill deck or relax NO_REPEAT when only one option has positive weight.
	if eligible.is_empty():
		if m == Mode.DECK:
			_deck_used.clear()
		for i in count:
			if effective[i] > 0.0:
				eligible.append(i)
				total += effective[i]
	if eligible.is_empty() or total <= 0.0:
		return -1

	var roll : float = randf() * total
	var acc : float = 0.0
	var chosen : int = eligible[-1]
	for idx in eligible:
		acc += effective[idx]
		if roll <= acc:
			chosen = idx
			break

	_last_picked = chosen
	if m == Mode.DECK:
		_deck_used[chosen] = true
	return chosen

func get_condition_source_property() -> StringName: return &"choices"
func set_instruction() -> String: return "Weighted Random ({mode})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Choice A", "Choice B"])
