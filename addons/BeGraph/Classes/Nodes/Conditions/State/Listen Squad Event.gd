@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Listen Squad Event"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Checks for a fresh named event on the shared squad Channel or Global scope, optionally copying its payload into {blackboard_key}."

enum ListenScope { CHANNEL, GLOBAL }

@export var event : StringName = &""
@export var scope : ListenScope = ListenScope.CHANNEL:
	set(v):
		if scope == v: return
		scope = v
		notify_property_list_changed()
@export var channel : StringName = &""
@export var blackboard_key : StringName = &""
@export var ignore_self : bool = true
@export var max_age_seconds : float = 2.0

var _last_seen_id : int = 0

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "channel" and scope != ListenScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var ev_name : StringName = eval(&"event")
	if ev_name == &"":
		return abort("no event set")

	var main_loop := Engine.get_main_loop()
	if main_loop == null or not main_loop.has_meta(&"_begraph_squad_events"):
		return tick_condition(delta, 1)
	var store : Dictionary = main_loop.get_meta(&"_begraph_squad_events")

	var agent := get_agent()
	var full_key : String
	if (eval(&"scope") as ListenScope) == ListenScope.GLOBAL:
		full_key = "global:%s" % ev_name
	else:
		var ch : StringName = eval(&"channel")
		if ch == &"" and agent != null:
			ch = agent.blackboard_channel_override
		full_key = "channel:%s:%s" % [ch, ev_name]

	var ev : Dictionary = store.get(full_key, {})
	if ev.is_empty():
		return tick_condition(delta, 1)

	var ev_id : int = int(ev.get("id", 0))
	if ev_id <= _last_seen_id:
		return tick_condition(delta, 1)

	var self_id : int = agent.get_instance_id() if agent != null else graph.get_instance_id()
	if bool(eval(&"ignore_self")) and int(ev.get("sender", -1)) == self_id:
		_last_seen_id = ev_id
		return tick_condition(delta, 1)

	var max_age : float = float(eval(&"max_age_seconds"))
	var age : float = Time.get_ticks_msec() * 0.001 - float(ev.get("time", 0.0))
	if max_age > 0.0 and age > max_age:
		_last_seen_id = ev_id
		return tick_condition(delta, 1)

	_last_seen_id = ev_id
	var out_key : StringName = eval(&"blackboard_key")
	if out_key != &"" and graph.get_blackboard_property(out_key) != null:
		graph.set_blackboard_value(out_key, ev.get("payload", null))
	return tick_condition(delta, 0)

func set_instruction() -> String: return "On squad event {event} ({channel}) -> {blackboard_key}"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Received", "Idle"])
