extends Node
## Runtime bridge that streams live BeGraph execution state to the editor's "BeGraph" debugger tab (see [BehaviorGraphDebuggerPlugin]) via [EngineDebugger]. Auto-registered as an autoload by the BeGraph plugin ([method EditorPlugin.add_autoload_singleton]); does nothing (and disables itself) when no debugger is attached, e.g. an exported build launched normally with no [code]--remote-debug[/code].[br]
## Discovers running [BehaviorAgent]s through [constant BehaviorAgent.DEBUG_GROUP], and for each one: sends its graph's structure (nodes, connections and blackboard) once, then periodically sends only what changed since the last send - ticked nodes' status, changed behavior-property values, and changed blackboard entries - to keep message traffic light regardless of graph size or agent count.
class_name BehaviorGraphDebugBridge

## How often (seconds) agents are scanned and status/property/blackboard deltas are sent.
@export var broadcast_interval : float = 0.5

const RUNTIME_OVERLAY_SCENE : PackedScene = preload("res://addons/BeGraph/Debug/BehaviorGraphRuntimeOverlay.tscn")

## agent path (String) -> {"tick_times": Dictionary, "props": Dictionary, "bb": Dictionary} once announced.
var _agent_state : Dictionary[String, Dictionary] = {}

func _ready() -> void:
	_maybe_add_runtime_overlay()
	if not EngineDebugger.is_active():
		return

	var timer := Timer.new()
	timer.wait_time = broadcast_interval
	timer.autostart = true
	timer.timeout.connect(_broadcast)
	add_child(timer)

func _maybe_add_runtime_overlay() -> void:
	if not ProjectSettings.get_setting("BeGraph/general_settings/runtime_debug_overlay_enabled", false):
		return
	add_child(RUNTIME_OVERLAY_SCENE.instantiate())

func _broadcast() -> void:
	var seen_paths : Dictionary = {}
	for agent in get_tree().get_nodes_in_group(BehaviorAgent.DEBUG_GROUP):
		if not agent is BehaviorAgent:
			continue
		var graph : BehaviorGraph = agent.get_debug_graph()
		if graph == null:
			continue

		var path : String = String(agent.get_path())
		seen_paths[path] = true

		if not _agent_state.has(path):
			var info : Dictionary = agent.get_debug_graph_info()
			var graph_name : String = String(info["path"]) if String(info["path"]) != "" else String(info["name"])
			_send_graph_structure(path, graph, graph_name)
			_agent_state[path] = {
				"tick_times": {},
				"props": {},
				"bb": _blackboard_snapshot(graph),
			}

		var state : Dictionary = _agent_state[path]
		_send_status_delta(path, graph, state["tick_times"])
		_send_properties_delta(path, graph, state["props"])
		state["bb"] = _send_blackboard_delta(path, graph, state["bb"])

	for path in _agent_state.keys().duplicate():
		if not seen_paths.has(path):
			EngineDebugger.send_message(BG.Protocol.REMOVED, [path])
			_agent_state.erase(path)

## Sends [param graph]'s full structure (once per agent): every node's name/category/display name/input-output flags/graph position/condition texts/instruction/behavior properties, the connection list, and the full blackboard snapshot. Matches the dictionary shape [method BehaviorGraphDebugView._add_debug_node_from_info] expects.
func _send_graph_structure(path: String, graph: BehaviorGraph, graph_name : String) -> void:
	var nodes_data : Array = graph.nodes.values().map(func(n: BehaviorNode): return n.to_debug_info())
	var frames_data : Array = graph.frames.values().map(func(f: BehaviorFrame): return f.to_debug_info())
	var connections_data : Array = graph.connections.map(func(c: Dictionary): return {
		"from_node": String(c["from_node"]), "from_port": c["from_port"],
		"to_node": String(c["to_node"]), "to_port": c["to_port"],
	})

	EngineDebugger.send_message(BG.Protocol.GRAPH,
		[path, nodes_data, connections_data, _blackboard_snapshot(graph), graph_name, frames_data])

## Sends only the nodes whose [member BehaviorNode.last_tick_time] changed since the previous broadcast for this agent, as [code][node_name:String, status:int, condition:int, (optional) step_statuses:Array][/code] entries.
func _send_status_delta(path: String, graph: BehaviorGraph, last: Dictionary) -> void:
	var deltas : Array = []
	for node in graph.nodes.values():
		if node.last_tick_time == -1:
			continue
		var key : StringName = node.resource_name
		if last.get(key, -1) != node.last_tick_time:
			if node is BehaviorSequenceBlock:
				deltas.append([String(key), node.last_status, -1, (node as BehaviorSequenceBlock).get_steps_debug_status()])
			else:
				deltas.append([String(key), node.last_status, node.last_ticked_condition])
			last[key] = node.last_tick_time

	if deltas.size() > 0:
		EngineDebugger.send_message(BG.Protocol.STATUS, [path, deltas])

## Sends only the nodes whose current behavior-property values differ from the previous broadcast for this agent, as [code][node_name:String, properties:Array][/code] pairs - [param properties] has the shape built by [method _serialize_properties]. Covers both a node ticking with new values and a node's blackboard-bound property changing because some other node wrote to that blackboard entry.
func _send_properties_delta(path: String, graph: BehaviorGraph, last: Dictionary) -> void:
	var deltas : Array = []
	for node : BehaviorNode in graph.nodes.values():
		if node._blackboard_bindings.is_empty():
			continue
		var current : Array = node.serialize_properties()
		var key : StringName = node.resource_name
		if last.get(key) != current:
			deltas.append([String(key), current])
			last[key] = current
	if deltas.size() > 0:
		EngineDebugger.send_message(BG.Protocol.PROPERTIES, [path, deltas])

## Sends only the blackboard entries whose value changed since the previous broadcast for this agent, as [code][name:String, type:int, value][/code] triples.
func _send_blackboard_delta(path: String, graph: BehaviorGraph, last: Dictionary) -> Dictionary:
	var current : Dictionary = _blackboard_snapshot(graph)
	var deltas : Array = []
	for key in current:
		if last.get(key) != current[key]:
			deltas.append([key, current[key][0], current[key][1]])
	if deltas.size() > 0:
		EngineDebugger.send_message(BG.Protocol.BLACKBOARD, [path, deltas])
	return current

## Builds a [code]{variable name (StringName): [type:int, value]}[/code] snapshot of [param graph]'s blackboard, used to seed [member _last_sent_blackboard] right after the full structure (with its own, independently-built blackboard array) has been sent, so the next delta only reports genuinely new changes.
func _blackboard_snapshot(graph: BehaviorGraph) -> Dictionary:
	var ret : Dictionary = {}
	for variable in graph.blackboard:
		ret[String(variable.name)] = [typeof(variable.value), BG.Protocol.safe_value(variable.value)]
	return ret
