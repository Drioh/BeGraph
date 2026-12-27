@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Blackboard Checkpoint"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Saves, restores, or clears a runtime snapshot of selected (or all local) Blackboard variables under {slot}."

enum Action { SAVE, RESTORE, CLEAR }

@export var action : Action = Action.SAVE
@export var slot : StringName = &"default"
@export var keys : PackedStringArray = PackedStringArray()

func tick(_delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var slot_id : StringName = eval(&"slot")
	if slot_id == &"":
		return abort("no slot set")

	var checkpoints : Dictionary
	if graph.has_meta(&"_begraph_checkpoints"):
		checkpoints = graph.get_meta(&"_begraph_checkpoints")
	else:
		checkpoints = {}
		graph.set_meta(&"_begraph_checkpoints", checkpoints)

	match eval(&"action") as Action:
		Action.SAVE:
			var snap : Dictionary = {}
			var filter : PackedStringArray = eval(&"keys")
			if filter.is_empty():
				for v in graph.blackboard:
					if v != null and int(v.share_scope) == 0:
						snap[v.name] = _clone_val(v.value)
			else:
				for k_str in filter:
					var k := StringName(k_str)
					var prop : BlackboardVariable = graph.get_blackboard_property(k)
					if prop != null:
						snap[k] = _clone_val(prop.value)
			checkpoints[slot_id] = snap
			return Status.SUCCESS

		Action.RESTORE:
			if not checkpoints.has(slot_id):
				return Status.FAILURE
			var snap : Dictionary = checkpoints[slot_id]
			for k : StringName in snap:
				if graph.get_blackboard_property(k) != null:
					graph.set_blackboard_value(k, _clone_val(snap[k]))
			return Status.SUCCESS

		Action.CLEAR:
			checkpoints.erase(slot_id)
			return Status.SUCCESS

	return Status.FAILURE

static func _clone_val(v: Variant) -> Variant:
	if v is Array or v is Dictionary:
		return v.duplicate(true)
	return v

func set_instruction() -> String: return "{action} Blackboard checkpoint {slot}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
