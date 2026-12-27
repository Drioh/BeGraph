@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Squad Broadcast"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Broadcasts a named squad event with an optional payload over a shared Channel or Global scope without coupling NodePaths."

enum BroadcastScope { CHANNEL, GLOBAL }

@export var event : StringName = &""
@export var scope : BroadcastScope = BroadcastScope.CHANNEL:
	set(v):
		if scope == v: return
		scope = v
		notify_property_list_changed()
@export var channel : StringName = &""
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_DEFAULT | PROPERTY_USAGE_NIL_IS_VARIANT) var payload : Variant = null

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "channel" and scope != BroadcastScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func tick(_delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var ev_name : StringName = eval(&"event")
	if ev_name == &"":
		return abort("no event set")

	var main_loop := Engine.get_main_loop()
	if main_loop == null:
		return Status.FAILURE
	var store : Dictionary
	if main_loop.has_meta(&"_begraph_squad_events"):
		store = main_loop.get_meta(&"_begraph_squad_events")
	else:
		store = {}
		main_loop.set_meta(&"_begraph_squad_events", store)

	var agent := get_agent()
	var full_key : String
	if (eval(&"scope") as BroadcastScope) == BroadcastScope.GLOBAL:
		full_key = "global:%s" % ev_name
	else:
		var ch : StringName = eval(&"channel")
		if ch == &"" and agent != null:
			ch = agent.blackboard_channel_override
		full_key = "channel:%s:%s" % [ch, ev_name]

	var prev : Dictionary = store.get(full_key, {})
	var sender_id : int = agent.get_instance_id() if agent != null else graph.get_instance_id()
	store[full_key] = {
		"id": int(prev.get("id", 0)) + 1,
		"sender": sender_id,
		"payload": eval(&"payload"),
		"time": Time.get_ticks_msec() * 0.001,
	}
	return Status.SUCCESS

func set_instruction() -> String: return "Broadcast {event} on {channel} (payload: {payload})"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
