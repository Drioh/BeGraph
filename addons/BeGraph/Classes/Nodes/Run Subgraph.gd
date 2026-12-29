@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Run Subgraph"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/run_subgraph_node_icon.svg"
const DISPLAY_INFO : String = "Runs another Behavior Graph ({subgraph}) inside this one."

const MAX_DEPTH : int = 16
const DEPTH_META : StringName = &"begraph_subgraph_depth"
const PARAM_PREFIX : String = "param/"

@export var subgraph : BehaviorGraph = null:
	set(v):
		if subgraph == v: return
		subgraph = v
		_invalidate_params()
@export var access_point : StringName = &""
@export var share_blackboard : bool = true:
	set(v):
		if share_blackboard == v: return
		share_blackboard = v
		_invalidate_params()

## Constant overrides for exposed subgraph blackboard variables (keyed by "param/<name>").
@export_storage var _param_overrides : Dictionary[StringName, Variant] = {}

var _cache_key : Array = [] # [subgraph_resource, access_point_wanted]
var _cached_runtime : BehaviorGraph = null
var _runtime_graph : BehaviorGraph = null
var _entry : BehaviorNode = null

func on_start() -> void:
	if not _build_runtime_graph():
		abort("couldn't build runtime subgraph")

func tick(delta: float) -> Status:
	if _entry == null:
		return Status.FAILURE
		
	var status : Status = _entry.tick_next(delta)
	if status == Status.RUNNING:
		return Status.RUNNING
		
	return status

func on_end(_status: Status) -> void:
	_release_runtime_graph()

func _on_abort_running(visited: Dictionary) -> void:
	if _entry != null:
		_entry.abort_running(visited)
	_release_runtime_graph()

func _build_runtime_graph() -> bool:
	var parent : BehaviorGraph = get_graph()
	if parent == null:
		return false
	var agent : Node = get_agent()
	if agent == null:
		return false

	var source : BehaviorGraph = eval(&"subgraph") as BehaviorGraph
	if source == null:
		return false

	var depth : int = int(parent.get_meta(DEPTH_META, 0)) + 1
	if depth > MAX_DEPTH:
		return false

	var wanted : String = String(eval(&"access_point"))
	var auto_share : bool = eval(&"share_blackboard") == true
	var key : Array = [source, wanted, auto_share]

	var runtime : BehaviorGraph
	if _cache_key == key and _cached_runtime != null:
		runtime = _cached_runtime
		# Reset node states as if it was the first execution
		for n : BehaviorNode in runtime.nodes.values():
			if n != null:
				n.reset_runtime_state()
	else:
		if _cached_runtime != null:
			_cached_runtime.teardown_runtime()
		runtime = source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as BehaviorGraph
		runtime.setup_runtime(agent, source)
		_cached_runtime = runtime
		_cache_key = key

	runtime.set_meta(DEPTH_META, depth)

	var entry : BehaviorNode = _find_entry(runtime, wanted)
	if entry == null:
		return false

	_share_blackboard(parent, runtime)

	_runtime_graph = runtime
	_entry = entry
	return true

func _release_runtime_graph() -> void:
	_runtime_graph = null
	_entry = null
	# _cached_runtime is retained for subsequent cycles

func teardown_runtime() -> void:
	_release_runtime_graph()
	if _cached_runtime != null:
		_cached_runtime.teardown_runtime()
		_cached_runtime = null
		_cache_key.clear()

func _find_entry(graph : BehaviorGraph, wanted : String) -> BehaviorNode:
	for n in graph.get_nodes_by_category("access_point_node"):
		if n == null or not n.is_starting_node: continue
		var raw_label : Variant = n.get(&"label")
		var entry_label : String = String(raw_label) if raw_label != null else ""
		if wanted == "" or entry_label == wanted or String(n.resource_name) == wanted:
			return n
	return null

func _invalidate_params() -> void:
	notify_property_list_changed.call_deferred()
	conditions_changed.emit()

func _find_subgraph_var(param_key: StringName) -> BlackboardVariable:
	if subgraph == null:
		return null
	return subgraph.get_blackboard_property(StringName(String(param_key).trim_prefix(PARAM_PREFIX)))

func _build_param_properties() -> Array[Dictionary]:
	var ret : Array[Dictionary] = []
	if subgraph == null:
		return ret
	var parent_graph : BehaviorGraph = get_graph()
	for bb_var in subgraph.blackboard:
		if bb_var == null or not bb_var.export_variable or bb_var.name == &"":
			continue
		if share_blackboard and parent_graph != null and parent_graph.get_blackboard_property(bb_var.name) != null:
			continue
		var val_type : int = typeof(bb_var.value)
		var usage : int = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_SCRIPT_VARIABLE
		if val_type == TYPE_NIL:
			usage |= PROPERTY_USAGE_NIL_IS_VARIANT
		ret.append({
			"name": PARAM_PREFIX + String(bb_var.name),
			"type": val_type,
			"hint": PROPERTY_HINT_NONE,
			"hint_string": "",
			"usage": usage,
		})
	return ret

func get_behavior_property_list() -> Array[Dictionary]:
	var props : Array[Dictionary] = super.get_behavior_property_list().duplicate()
	props.append_array(_build_param_properties())
	return props

func _get_property_list() -> Array[Dictionary]:
	return _build_param_properties()

func _get(property: StringName) -> Variant:
	if String(property).begins_with(PARAM_PREFIX):
		if get_blackboard_key(property) != &"":
			return super(property)
		if _param_overrides.has(property):
			return _param_overrides[property]
		var bb_var := _find_subgraph_var(property)
		return bb_var.value if bb_var != null else null
	return super(property)

func _set(property: StringName, value: Variant) -> bool:
	if String(property).begins_with(PARAM_PREFIX):
		if super(property, value):
			return true
		_param_overrides[property] = value
		emit_changed()
		return true
	return super(property, value)

func _share_blackboard(parent : BehaviorGraph, sub : BehaviorGraph) -> void:
	var auto_share : bool = eval(&"share_blackboard") == true
	for i in sub.blackboard.size():
		var sub_var : BlackboardVariable = sub.blackboard[i]
		if sub_var == null:
			continue
		if auto_share:
			var same_name_var : BlackboardVariable = parent.get_blackboard_property(sub_var.name)
			if same_name_var != null:
				sub.blackboard[i] = same_name_var
				sub.bind_blackboard_variable(same_name_var)
				continue
		if not sub_var.export_variable:
			continue
		var param_key := StringName(PARAM_PREFIX + String(sub_var.name))
		var bound_key : StringName = get_blackboard_key(param_key)
		if bound_key != &"":
			var parent_var : BlackboardVariable = parent.get_blackboard_property(bound_key)
			if parent_var != null:
				sub.blackboard[i] = parent_var
				sub.bind_blackboard_variable(parent_var)
		elif _param_overrides.has(param_key):
			sub_var.value = _param_overrides[param_key]

func set_instruction() -> String: return "Run subgraph {subgraph} from {access_point} (share blackboard: {share_blackboard})"
func set_node_category() -> String: return "run_subgraph_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
