@tool
extends GraphEdit
## Read-only, runtime/editor-safe visualization of a [BehaviorGraph]'s execution state, colored by [enum BehaviorNode.Status] (green = SUCCESS, red = FAILURE, amber = RUNNING, gray = idle/never ticked), fading back to idle a short while after a node stops being ticked.[br][br]
## Works in two modes:[br]
## - [b]Same-process[/b] ([method set_graph]): points directly at a live [BehaviorGraph] (e.g. [method BehaviorAgent.get_debug_graph]) and polls it every frame. Used by an in-game debug overlay.[br]
## - [b]Data-driven[/b] ([method build_from_data]/[method apply_status_delta]/[method apply_properties_delta]): built from plain dictionaries with no live resource at all. Used by [BehaviorGraphDebuggerPlugin], since the editor and a running game are different processes and can only exchange serializable data through [EngineDebugger].[br][br]
## Its [GraphNode]s are instances of [BehaviorGraphDebugNode] (a dedicated scene, customizable directly in the editor) rather than plain code-built [GraphNode]s: those depend only on this view's own logic, so the view stays read-only by omission, while still being able to show each node's instruction and (togglable) live behavior property values. Structural edits (new nodes, (dis)connections, deletion) are simply never wired up. Panning, zooming and dragging node positions around still work, harmlessly.
class_name BehaviorGraphDebugGraph

## Color shown for each [enum BehaviorNode.Status] value while a node has been recently ticked (see [constant FADE_DURATION]).
const STATUS_COLORS : Dictionary = {
	BehaviorNode.Status.SUCCESS: Color(0.376, 0.875, 0.439, 1.0),
	BehaviorNode.Status.FAILURE: Color(1.0, 0.0, 0.235, 1.0),
	BehaviorNode.Status.RUNNING: Color(1.0, 0.875, 0.439, 1.0),
	BehaviorNode.Status.ERROR: Color(0.85, 0.25, 0.95, 1.0),
}
## Fallback color used for a node category with no matching [ProjectSettings] entry.
const DEFAULT_IDLE_COLOR : Color = Color(0.5, 0.5, 0.5)
## Seconds it takes a node's status color to fade back to its idle category color after its last tick.
const FADE_DURATION : float = 1.2

## Scene instantiated for each node's visual representation; see [BehaviorGraphDebugNode].
const DEBUG_NODE_SCENE : PackedScene = preload("res://addons/BeGraph/Debug/BehaviorGraphDebugNode.tscn")

## node name (StringName) -> the [BehaviorGraphDebugNode] visualizing it.
var _debug_nodes : Dictionary = {}
## node name (StringName) -> {"status": int, "since": int (msec, on whichever clock recorded it), "condition": int, "steps_status": Array, "settled": bool}.
var _node_state : Dictionary = {}

## Same-process mode only: live [BehaviorGraph] polled each frame. Null in data-driven mode.
var _live_graph : BehaviorGraph = null
## Same-process mode only: node name (StringName) -> last [member BehaviorNode.last_tick_time] whose properties were serialized.
var _last_live_prop_tick : Dictionary = {}

## Cached connection line style from [constant BehaviorGraphLayout.GRAPH_CONNECTIONS_STYLE_SETTING].
var _connections_style : int = BehaviorGraphLayout.ConnectionsStyle.SMOOTH
## Cached graph layout orientation from [constant BehaviorGraphLayout.GRAPH_ORIENTATION_SETTING].
var _orientation : int = BehaviorGraphLayout.Orientation.VERTICAL
## Cached focus hotkey resolved from [constant BehaviorGraphLayout.FOCUS_GRAPH_KEY_SETTING].
var _focus_key : Key = KEY_F
var _label_overlay : Control = null

func _ready() -> void:
	# Structural editing signals (connection_request, disconnection_request, popup_request,
	# delete_nodes_request...) are intentionally never connected: GraphEdit doesn't apply any
	# of those changes on its own, so leaving them unconnected is what keeps this view read-only.
	right_disconnects = false
	_label_overlay = BehaviorGraphLayout.create_label_overlay(self, _on_draw_condition_labels)
	scroll_offset_changed.connect(_queue_labels_redraw.unbind(1))
	resized.connect(_queue_labels_redraw)
	_apply_graph_settings()
	BG.set_signal(ProjectSettings.settings_changed, _on_project_settings_changed, true)

func _exit_tree() -> void:
	BG.set_signal(ProjectSettings.settings_changed, _on_project_settings_changed, false)

func get_orientation() -> int:
	return _orientation

func _queue_labels_redraw() -> void:
	if _label_overlay != null:
		_label_overlay.queue_redraw()

func _on_draw_condition_labels() -> void:
	BehaviorGraphLayout.draw_condition_labels(_label_overlay, self, _connections_style, _orientation, _node_state, FADE_DURATION)

func _apply_graph_settings() -> void:
	BehaviorGraphLayout.apply_grid_style(self)
	_connections_style = BehaviorGraphLayout.get_connections_style()
	_orientation = BehaviorGraphLayout.get_orientation()
	for gn : BehaviorGraphDebugNode in _debug_nodes.values():
		if is_instance_valid(gn):
			gn.refresh_condition_slot_heights()
	_focus_key = BG.resolve_keycode_setting(BehaviorGraphLayout.FOCUS_GRAPH_KEY_SETTING, "F", KEY_F)
	BehaviorGraphLayout.redraw_graph(self)

func _on_project_settings_changed() -> void:
	for gn : BehaviorGraphDebugNode in _debug_nodes.values():
		if is_instance_valid(gn):
			_apply_category_color(gn, gn.category)
	_apply_graph_settings()

func focus_selection() -> void:
	BehaviorGraphLayout.focus_selection(self)

func _shortcut_input(event: InputEvent) -> void:
	if _debug_nodes.is_empty():
		return
	var key_event := BehaviorGraphLayout.get_graph_key_event(self, event)
	if key_event == null or key_event.ctrl_pressed or key_event.alt_pressed or key_event.shift_pressed:
		return
	if key_event.keycode == _focus_key:
		focus_selection()
		get_viewport().set_input_as_handled()

func _get_connection_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	_queue_labels_redraw()
	return BehaviorGraphLayout.build_connection_line(self, from_position, to_position, _connections_style, _orientation)

## Same-process mode: loads a live [param graph], polling its nodes' [member BehaviorNode.last_status]/[member BehaviorNode.last_tick_time]/behavior properties every frame. Pass [code]null[/code] to clear.
func set_graph(graph: BehaviorGraph) -> void:
	_clear()
	if graph == null: return
	_live_graph = graph
	
	for behavior_node in graph.nodes.values():
		if behavior_node == null: continue
		_add_debug_node_from_info(behavior_node.to_debug_info())

	for frame_res in graph.frames.values():
		if frame_res == null: continue
		_add_debug_frame_from_info(frame_res.to_debug_info())
	
	_connect_all(graph.connections)
	BehaviorGraphLayout.redraw_graph.call_deferred(self)

## Data-driven mode: rebuilds the view from [param nodes_data] (an Array of the dictionaries described in [method _add_debug_node_from_info]) and [param connections_data] (an Array of [code]{"from_node","from_port","to_node","to_port"}[/code] dictionaries with String node names) - the shapes [BehaviorGraphDebugBridge] sends over [EngineDebugger]. Call with two empty arrays to clear.
func build_from_data(nodes_data: Array, connections_data: Array, frames_data: Array = []) -> void:
	_clear()
	for info in nodes_data:
		_add_debug_node_from_info(info)
	for frame_info in frames_data:
		_add_debug_frame_from_info(frame_info)
	_connect_all(connections_data)
	BehaviorGraphLayout.redraw_graph.call_deferred(self)

func _connect_all(connections_list: Array) -> void:
	for c in connections_list:
		var from_node := StringName(c["from_node"])
		var to_node := StringName(c["to_node"])
		if _debug_nodes.has(from_node) and _debug_nodes.has(to_node):
			connect_node(from_node, c["from_port"], to_node, c["to_port"])

## Data-driven mode: applies a status delta - an Array of [code][node_name:String, status:int][/code] pairs, one entry per node that ticked since the previous update. Anything not listed just keeps fading from wherever it already was. Records "now" ([method Time.get_ticks_msec], read on whichever side calls this) as that node's new freshness reference.
func apply_status_delta(deltas: Array) -> void:
	var now : int = Time.get_ticks_msec()
	for entry in deltas:
		_node_state[StringName(entry[0])] = {
			"status": entry[1],
			"since": now,
			"condition": entry[2] if entry.size() > 2 else -1,
			"steps_status": entry[3] if entry.size() > 3 else [],
			"settled": false,
		}

## Data-driven mode: applies a behavior-properties delta - an Array of [code][node_name:String, properties:Array][/code] pairs (see [method BehaviorGraphDebugBridge._serialize_properties]), one entry per node whose property values changed since the previous update (either because it ticked, or because a blackboard entry it reads from did). Refreshes only the matching [BehaviorGraphDebugNode]'s displayed values.
func apply_properties_delta(deltas: Array) -> void:
	for entry in deltas:
		var gn : BehaviorGraphDebugNode = _debug_nodes.get(StringName(entry[0]))
		if gn:
			gn.update_property_values(entry[1])

func _process(_delta: float) -> void:
	if _live_graph != null:
		for key : StringName in _live_graph.nodes:
			var n : BehaviorNode = _live_graph.nodes[key]
			if n == null:
				continue
			if n.last_tick_time != -1:
				var prev : Variant = _node_state.get(key)
				if prev == null or int(prev["since"]) != n.last_tick_time:
					var step_statuses : Array = (n as BehaviorSequenceBlock).get_steps_debug_status() if n is BehaviorSequenceBlock else []
					_node_state[key] = {"status": n.last_status, "since": n.last_tick_time, "condition": n.last_ticked_condition, "steps_status": step_statuses, "settled": false}
			var gn : BehaviorGraphDebugNode = _debug_nodes.get(key)
			if gn != null and n.has_behavior_properties() and _last_live_prop_tick.get(key, -2) != n.last_tick_time:
				_last_live_prop_tick[key] = n.last_tick_time
				gn.update_property_values(n.serialize_properties())
	
	var any_updated : bool = false
	for key : StringName in _node_state:
		var state : Dictionary = _node_state[key]
		if bool(state.get("settled", false)):
			continue
		if _debug_nodes.has(key):
			_update_status_visual(key, state)
			any_updated = true
	if any_updated:
		_queue_labels_redraw()

#region Building

func _clear() -> void:
	if connections.size() > 0:
		clear_connections()
	for child in get_children().duplicate():
		if child is not GraphElement: continue
		
		remove_child(child)
		child.queue_free()
	_debug_nodes.clear()
	_node_state.clear()
	_live_graph = null
	_last_live_prop_tick.clear()

## Instantiates [constant DEBUG_NODE_SCENE] for [param info] and configures it via [method BehaviorGraphDebugNode.setup] - enough to see the graph's shape, its nodes' instructions/properties, and follow its live state.
func _add_debug_node_from_info(info: Dictionary) -> void:
	var key : StringName = StringName(info["name"])

	var gn : BehaviorGraphDebugNode = DEBUG_NODE_SCENE.instantiate()
	gn.name = String(key)
	add_child(gn)
	gn.setup(info)
	gn.position_offset = info.get("position", Vector2.ZERO)
	
	_apply_category_color(gn, gn.category)
	gn.update_status_text("idle")
	gn.status_label.modulate.a = 0.4
	_debug_nodes[key] = gn
	if _label_overlay != null:
		move_child(_label_overlay, -1)

## Instantiates a read-only visual [GraphFrame] for [param info] and attaches enclosed nodes.
func _add_debug_frame_from_info(info: Dictionary) -> void:
	var frame := GraphFrame.new()
	add_child(frame)
	move_child(frame, 0)
	frame.name = info["name"]
	frame.title = info.get("title", "")
	frame.tint_color = info.get("tint_color", Color(0.28, 0.4, 0.62, 0.7))
	frame.tint_color_enabled = true
	frame.position_offset = info.get("position", Vector2.ZERO)
	frame.size = info.get("size", Vector2(600, 400))

	var autoshrink : bool = bool(info.get("autoshrink", true))
	var attached : Array = info.get("attached_nodes", [])
	for element_name in attached:
		var node_element : BehaviorGraphDebugNode = _debug_nodes.get(StringName(element_name), null)
		if node_element == null:
			continue
		attach_graph_element_to_frame(node_element.name, frame.name)
		if autoshrink:
			node_element.resized.connect(func():
				if is_instance_valid(frame):
					frame.autoshrink_enabled = false
					frame.autoshrink_enabled = true
			, CONNECT_DEFERRED)

	if autoshrink and not attached.is_empty():
		frame.autoshrink_enabled = true

func _get_category_colors(category: String) -> Array[Color]:
	var setting_key := "BeGraph/colors/node_colors/%s" % category
	if ProjectSettings.has_setting("%s/background" % setting_key):
		return [
			ProjectSettings.get_setting("%s/background" % setting_key),
			ProjectSettings.get_setting("%s/border" % setting_key),
		]
	return [DEFAULT_IDLE_COLOR, DEFAULT_IDLE_COLOR]

## Reads the background/border colors from [ProjectSettings] for [param category] and applies them to [param gn].
func _apply_category_color(gn: GraphNode, category: String) -> void:
	var colors : Array[Color] = _get_category_colors(category)
	if gn is BehaviorGraphDebugNode:
		(gn as BehaviorGraphDebugNode).idle_color = colors[1]
	BehaviorGraphLayout.apply_node_colors(gn, colors[0], colors[1])

#endregion

#region Live status

## Recolors [param node_name]'s [GraphNode]/status label from [param state], fading from the matching [constant STATUS_COLORS] entry back to the node's idle category color over [constant FADE_DURATION] seconds.
func _update_status_visual(node_name: StringName, state: Dictionary) -> void:
	var gn : BehaviorGraphDebugNode = _debug_nodes.get(node_name)
	if gn == null: return

	var idle_color : Color = gn.idle_color
	var condition_count : int = gn.condition_count
	var freshness : float = _compute_freshness(state["since"])
	var status_color : Color = STATUS_COLORS.get(state["status"], idle_color)

	_set_slot_color(gn, 0, idle_color.lerp(status_color, freshness))

	if condition_count > 0:
		var taken : int = state.get("condition", -1)
		var traversed_color : Color = STATUS_COLORS[BehaviorNode.Status.SUCCESS]
		var untraversed_color : Color = STATUS_COLORS[BehaviorNode.Status.FAILURE]
		for i in condition_count:
			var target_color : Color = idle_color
			if i == taken:
				target_color = traversed_color
			elif taken != -1:
				target_color = untraversed_color
			_set_slot_color(gn, 2 + i, idle_color.lerp(target_color, freshness))

	gn.update_status_text(_status_text(state["status"]))
	gn.status_label.modulate.a = 0.4 + 0.6 * freshness
	var step_statuses : Array = state.get("steps_status", [])
	if not step_statuses.is_empty():
		gn.update_step_statuses(step_statuses, STATUS_COLORS, idle_color, freshness)
	if freshness <= 0.0:
		state["settled"] = true

func _status_text(status: int) -> String:
	match status:
		BehaviorNode.Status.SUCCESS: return "SUCCESS"
		BehaviorNode.Status.FAILURE: return "FAILURE"
		BehaviorNode.Status.RUNNING: return "RUNNING"
		BehaviorNode.Status.ERROR: return "ERROR"
		_: return "idle"

func _set_slot_color(gn: GraphNode, slot: int, color: Color) -> void:
	gn.set("slot/%s/left_color" % slot, color)
	gn.set("slot/%s/right_color" % slot, color)

func _compute_freshness(since_msec: int) -> float:
	var age : float = (Time.get_ticks_msec() - since_msec) / 1000.0
	return clampf(1.0 - age / FADE_DURATION, 0.0, 1.0)
#endregion
