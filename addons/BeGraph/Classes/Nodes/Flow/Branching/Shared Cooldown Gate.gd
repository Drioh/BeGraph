@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Shared Cooldown Gate"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Guards a branch with a named cooldown that can be shared across nodes or agents (Local, Graph Asset, Channel, or Global)."

enum CooldownScope { LOCAL, GRAPH_ASSET, CHANNEL, GLOBAL }
enum TriggerMode { ON_ENTER, ON_SUCCESS }

static var _cooldowns : Dictionary = {}

@export var key : StringName = &"ability"
@export var duration : float = 5.0
@export var scope : CooldownScope = CooldownScope.CHANNEL:
	set(v):
		if scope == v: return
		scope = v
		notify_property_list_changed()
@export var channel : StringName = &""
@export var trigger_mode : TriggerMode = TriggerMode.ON_SUCCESS

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "channel" and scope != CooldownScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")

	var k : StringName = eval(&"key")
	if k == &"":
		return abort("no key set")

	var full_key : String = _build_key(graph, k)
	var now : float = Time.get_ticks_msec() * 0.001
	if now < float(_cooldowns.get(full_key, -INF)):
		return tick_condition(delta, 1)

	var dur : float = maxf(0.0, float(eval(&"duration")))
	var mode : TriggerMode = eval(&"trigger_mode") as TriggerMode
	if mode == TriggerMode.ON_ENTER:
		_cooldowns[full_key] = now + dur

	var status : Status = tick_condition(delta, 0)
	if mode == TriggerMode.ON_SUCCESS and status == Status.SUCCESS:
		_cooldowns[full_key] = Time.get_ticks_msec() * 0.001 + dur
	return status

func _build_key(graph: BehaviorGraph, k: StringName) -> String:
	match eval(&"scope") as CooldownScope:
		CooldownScope.LOCAL:
			return "local:%d:%s" % [graph.get_instance_id(), k]
		CooldownScope.GRAPH_ASSET:
			var asset_path : String = graph._source_path if not graph._source_path.is_empty() else graph.resource_path
			return "asset:%s:%s" % [asset_path, k]
		CooldownScope.CHANNEL:
			var ch : StringName = eval(&"channel")
			if ch == &"":
				var agent := get_agent()
				ch = agent.blackboard_channel_override if agent != null else &""
			return "channel:%s:%s" % [ch, k]
		_:
			return "global:%s" % k

func set_instruction() -> String: return "Cooldown {key} ({duration}s, {scope})"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Ready", "On Cooldown"])
