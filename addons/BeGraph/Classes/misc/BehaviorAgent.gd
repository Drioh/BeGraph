@tool
## Runtime node that owns and drives a [BehaviorGraph]: it exposes which [AccessPointNode] to start from (via the dynamically-built [code]starting_point[/code] inspector enum) and ticks the resulting [member starting_node] every frame (or physics frame, or manually, depending on [member graph_process_mode]).
class_name BehaviorAgent
extends Node

## The thread/loop this agent's [BehaviorGraph] gets ticked on.
enum ProcessThread { IDLE, PHYSICS, MANUAL }

## Group every running [BehaviorAgent] adds itself to (outside the editor), used by debugging/visualization tools - e.g. the live graph debugger - to discover agents without needing a direct scene reference.
const DEBUG_GROUP : StringName = &"begraph_agents"

signal behavior_signal(args: Array)

@export_custom(PROPERTY_HINT_NONE,"",PROPERTY_USAGE_EDITOR|PROPERTY_USAGE_STORAGE|PROPERTY_USAGE_READ_ONLY) var bb_props: Dictionary[StringName,Variant]

## If [code]false[/code], disables both [method Node._process] and [method Node._physics_process] ticking for this agent.
@export var enabled: bool = true:
	set(value):
		enabled = value
		_update_process_flags()

## The [BehaviorGraph] this agent executes. Assigning a new value resets the selected starting point back to the graph's first access point.
@export var behavior_graph: BehaviorGraph:
	set(value):
		if behavior_graph == value: return
		if Engine.is_editor_hint() and behavior_graph != null:
			BG.set_signal(behavior_graph.changed, _on_behavior_graph_changed, false)
		behavior_graph = value
		_starting_point_id = &""
		if Engine.is_editor_hint() and behavior_graph != null:
			BG.set_signal(behavior_graph.changed, _on_behavior_graph_changed, true)
		notify_property_list_changed.call_deferred()
## Optional channel override applied to BlackboardVariables with [constant BG.ShareScope.CHANNEL].
@export var blackboard_channel_override: StringName = &""

var _behavior_graph : BehaviorGraph #duplicate

## Which loop drives this agent's ticking. Setting this to [constant ProcessThread.MANUAL] also disables [member enabled], since manual mode expects [method tick] to be called explicitly by user code.
@export var graph_process_mode: ProcessThread = ProcessThread.IDLE:
	set(value):
		graph_process_mode = value
		if graph_process_mode == ProcessThread.MANUAL:
			enabled = false
		_update_process_flags()

## Executes the behavior graph only every [code]n[/code]-th tick attempt (e.g. [code]1[/code] ticks every time, [code]4[/code] ticks only every 4th time).
@export_range(1, 60, 1, "or_greater") var tick_interval: int = 1:
	set(value):
		tick_interval = maxi(1, value)

## Counter tracking how many tick attempts have occurred since the last actual execution.
var _tick_counter: int = 0
## Monotonic ID incremented on every executed tick (used by Join nodes for same-frame deduplication across IDLE/PHYSICS/MANUAL modes).
var current_tick_id: int = 0

## Stable ID ([member Resource.resource_name]) of the selected entry point, saved in the scene instead of a fragile integer index.
var _starting_point_id: StringName = &""
## Maps inspector enum display labels to their corresponding entry-point node IDs.
var _label_to_id: Dictionary[String, StringName] = {}
## The [BehaviorNode] (the chosen access point's entry into the graph) that gets ticked by [method _process] / [method _physics_process] / [method tick].
var starting_node: BehaviorNode = null
## [method Time.get_ticks_msec] timestamp of the last manual [method tick] call resolved with no explicit delta (i.e. called with the default [code]-1[/code]). Used by [method _resolve_delta] to compute a fallback per-tick delta for manual ticking; reset whenever an explicit delta is supplied instead, so switching back to delta-less ticking later doesn't report one huge elapsed gap.
var _manual_tick_time : int = -1

## Enables/disables [method Node._process] and [method Node._physics_process] based on [member enabled] and [member graph_process_mode] (always disabled in the editor).
func _update_process_flags() -> void:
	var active : bool = enabled and not Engine.is_editor_hint()
	set_physics_process(active and graph_process_mode == ProcessThread.PHYSICS)
	set_process(active and graph_process_mode == ProcessThread.IDLE)

func _exit_tree() -> void:
	if Engine.is_editor_hint():
		if behavior_graph != null:
			BG.set_signal(behavior_graph.changed, _on_behavior_graph_changed, false)
	elif is_queued_for_deletion():
		_cleanup_runtime()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not Engine.is_editor_hint():
		_cleanup_runtime()

func _cleanup_runtime() -> void:
	if starting_node != null:
		starting_node.abort_running()
		starting_node = null
	if _behavior_graph != null:
		_behavior_graph.teardown_runtime()
		_behavior_graph = null

func _on_behavior_graph_changed() -> void:
	notify_property_list_changed.call_deferred()

func _validate_property(property: Dictionary) -> void:
	if property["name"] != "blackboard_channel_override":
		return
	var has_channel : bool = behavior_graph != null and behavior_graph.blackboard.any(
		func(v: BlackboardVariable): return v != null and v.share_scope == BG.ShareScope.CHANNEL
	)
	if not has_channel:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

## Exposes the dynamic [code]starting_point[/code] enum property (UI-only label list) backed by the persisted [member _starting_point_id].
func _get_property_list() -> Array[Dictionary]:
	if behavior_graph == null:
		return []

	var ret: Array[Dictionary] = []
	var nodes := behavior_graph.get_nodes_by_category("access_point_node")
	var labels := PackedStringArray()
	_label_to_id.clear()

	for node in nodes:
		var raw_label: Variant = node.get(&"label")
		var lbl: String = String(raw_label) if raw_label != null and String(raw_label) != "" else String(node.resource_name)
		var unique_lbl: String = lbl if not _label_to_id.has(lbl) else "%s (%s)" % [lbl, node.resource_name]
		_label_to_id[unique_lbl] = StringName(node.resource_name)
		labels.append(unique_lbl)

	ret.append({
		"name": "starting_point",
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(labels),
		"usage": PROPERTY_USAGE_EDITOR,
	})
	ret.append({
		"name": "_starting_point_id",
		"type": TYPE_STRING_NAME,
		"usage": PROPERTY_USAGE_STORAGE,
	})
	ret.append_array(get_overridable_property_list())
	return ret

func _get(property: StringName) -> Variant:
	if property == &"starting_point":
		if _starting_point_id != &"":
			for lbl: String in _label_to_id:
				if _label_to_id[lbl] == _starting_point_id:
					return lbl
		if not _label_to_id.is_empty():
			return _label_to_id.keys()[0]
		return ""
	if not property.begins_with(BG.OBP):
		return null

	return bb_props.get(property)

func _set(property: StringName, value: Variant) -> bool:
	if property == &"starting_point":
		var chosen: String = String(value)
		_starting_point_id = _label_to_id.get(chosen, StringName(chosen))
		if _behavior_graph != null:
			_select_starting_node()
		return true

	if not property.begins_with(BG.OBP):
		return false

	bb_props[property] = value
	return true

## At runtime (not in the editor), validates that both [member behavior_graph] and [member starting_node] are set; disables ticking and logs an error otherwise. Also registers this agent in [constant DEBUG_GROUP] so runtime tools (e.g. the live graph debugger) can find it.
func _ready() -> void:
	_update_process_flags()
	if Engine.is_editor_hint():
		return
	if behavior_graph == null:
		push_error("Behavior Graph not set for Behavior Agent %s" % self)
		set_process(false)
		set_physics_process(false)
		return

	_behavior_graph = behavior_graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	_behavior_graph.setup_runtime(self, behavior_graph)
	_select_starting_node()

	if starting_node == null:
		push_error("Starting Node not set for Behavior Agent %s" % self)
		set_process(false)
		set_physics_process(false)
		return

	add_to_group(DEBUG_GROUP)
	for p in bb_props:
		var v = get(p)
		if v == null: continue

		if v is NodePath and not v.is_absolute() and v != ^"":
			var target_node := get_node_or_null(v)
			if target_node != null:
				v = target_node.get_path()
		set_blackboard_property(p, v)
	
## Resolves the delta (in seconds) to forward to [member starting_node] for one [method tick] call, used only by manual ticking ([constant ProcessThread.MANUAL]).[br]
## If [param delta] is anything other than [code]-1[/code], it's trusted and returned as-is: this is the case for an explicit delta passed to [method tick].[br]
## Otherwise (manual ticking with the default [code]-1[/code]), falls back to measuring the real time elapsed since the previous delta-less [method tick] call via [method Time.get_ticks_msec], returning [code]0.0[/code] on the first such call so nodes that accumulate elapsed time (e.g. [Wait], [Move], [Patrol]) start from zero instead of a huge spike.
func _resolve_delta(delta: float) -> float:
	if delta != -1.0:
		_manual_tick_time = -1
		return delta

	var now : int = Time.get_ticks_msec()
	if _manual_tick_time == -1:
		_manual_tick_time = now
		return 0.0

	var elapsed : float = (now - _manual_tick_time) / 1000.0
	_manual_tick_time = now
	return elapsed

## Returns [code]true[/code] only on every [member tick_interval]-th invocation.
func _should_tick() -> bool:
	if tick_interval <= 1:
		_tick_counter = 0
		return true
	_tick_counter += 1
	if _tick_counter >= tick_interval:
		_tick_counter = 0
		return true
	return false

## Ticks [member starting_node] every idle frame when [member graph_process_mode] is [constant ProcessThread.IDLE] (outside the editor).
func _process(_delta: float) -> void:
	_execute_tick(_delta)

## Ticks [member starting_node] every physics frame when [member graph_process_mode] is [constant ProcessThread.PHYSICS] (outside the editor), forwarding the engine's own physics delta directly (bypassing [method _resolve_delta], which only applies to manual ticking).
func _physics_process(_delta: float) -> void:
	_execute_tick(_delta)

## Manually ticks [member starting_node], provided [member enabled] is [code]true[/code]. Intended to be called by user code when [member graph_process_mode] is [constant ProcessThread.MANUAL].[br]
## [param delta] defaults to [code]-1[/code]: in that case [method _resolve_delta] falls back to the pre-existing [method Time.get_ticks_msec]-based system so time-based nodes keep working unattended. Pass an explicit delta (in seconds) to drive ticking with a known, fixed step instead.
func tick(_delta:float=-1.0) -> void: 
	_execute_tick(_resolve_delta(_delta))

func _execute_tick(delta: float) -> void:
	if not enabled or starting_node == null or not _should_tick(): 
		return
	current_tick_id += 1
	starting_node.do_tick(delta)

## Resolves [member starting_node] by [member _starting_point_id] in O(1), falling back to the first entry point if unset or missing.
func _select_starting_node() -> void:
	starting_node = null
	if _behavior_graph == null: return

	if _starting_point_id != &"" and _behavior_graph.nodes.has(_starting_point_id):
		starting_node = _behavior_graph.nodes[_starting_point_id]
		return

	var entries := _behavior_graph.get_nodes_by_category("access_point_node")
	if not entries.is_empty():
		if _starting_point_id != &"":
			push_warning("BehaviorAgent '%s': starting point '%s' not found, falling back to '%s'" % [name, _starting_point_id, entries[0].resource_name])
		starting_node = entries[0]

func get_overridable_property_list()->Array[Dictionary]:
	var base_usage := PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_SCRIPT_VARIABLE | PROPERTY_USAGE_NIL_IS_VARIANT
	var ret : Array[Dictionary]
	for bb_var in behavior_graph.blackboard:
		if bb_var == null or not bb_var.export_variable: continue
		
		var prop_name : StringName = StringName(BG.OBP + "/" + String(bb_var.name))
		if not bb_props.has(prop_name) or typeof(bb_props[prop_name]) != typeof(bb_var.value):
			bb_props[prop_name] = bb_var.value
			
		ret.append({
			"name": String(prop_name),
			"type": typeof(bb_var.value),
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
			"usage": base_usage
		})
	for bb_prop in bb_props.duplicate():
		var bb_var : BlackboardVariable = behavior_graph.get_blackboard_property(StringName(String(bb_prop).get_slice("/", 1)))
		if bb_var == null or not bb_var.export_variable:
			bb_props.erase(bb_prop)
	return ret

func set_blackboard_property(key: StringName, value: Variant) -> bool:
	var graph : BehaviorGraph = _behavior_graph if _behavior_graph != null else behavior_graph
	var clean_key:StringName = BG.clean_key(key)

	if graph == null or graph.get_blackboard_property(clean_key) == null:
		return false
	
	graph.set_blackboard_value(clean_key, value)
	return true

func get_blackboard_property_value(key: StringName, default_value: Variant = null) -> Variant:
	var graph : BehaviorGraph = _behavior_graph if _behavior_graph != null else behavior_graph
	var clean_key:StringName = BG.clean_key(key)
	
	return graph.get_blackboard_value(clean_key, default_value) if graph != null else default_value

## Returns this agent's live, runtime-duplicated [BehaviorGraph] (the one actually being ticked via [method do_tick] each frame), for read-only inspection by external tools such as the live graph debugger. Returns [code]null[/code] before [method _ready] has run (e.g. in the editor, or before the game has started).
func get_debug_graph() -> BehaviorGraph:
	return _behavior_graph

func get_debug_graph_info() -> Dictionary:
	if behavior_graph == null:
		return {"name": "", "path": ""}
	return {
		"name": behavior_graph.resource_name,
		"path": behavior_graph.resource_path,
	}
