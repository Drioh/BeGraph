@tool
## Resource describing a full behavior graph: the collection of [BehaviorNode]s it contains, the connections between them, and its own local [BlackboardVariable] list. Instantiated and edited through [BehaviorGraphEdit] and executed at runtime by one or more [BehaviorAgent]s.
class_name BehaviorGraph
extends Resource

signal blackboard_value_changed(key: StringName, value: Variant)

##Blackboard with values that don't get shared between different instances of this graph
@export var blackboard: Array[BlackboardVariable]:
	set(v):
		if Engine.is_editor_hint():
			for old_var in blackboard:
				if old_var != null:
					BG.set_signal(old_var.changed, emit_changed, false)
		if v != null:
			blackboard = v
		if Engine.is_editor_hint():
			for bb_var in blackboard:
				if bb_var != null:
					BG.set_signal(bb_var.changed, emit_changed, true)
		changed.emit()

@export_tool_button("Prune Unused Variables", "Clear")
var prune_unused_variables : Callable = prune_unused_blackboard_variables

@export_group("Graph Properties")

##BehaviorNodes contained in this graph
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY) 
var nodes : Dictionary[StringName,BehaviorNode]:
	set(v):
		nodes=v
		for n in nodes.values():
			if n: n._graph_ref=weakref(self)
##Purely visual BehaviorFrames contained in this graph
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY)
var frames : Dictionary[StringName, BehaviorFrame] = {}
##Used for saving purposes, this variable contains a copy of [param connections] from the graph edit. This value gets its value when a graph gets saved
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY) 
var connections : Array[Dictionary]

## Monotonic counter used to allocate stable, unique node IDs (e.g. "n_1", "n_2").
@export_storage var next_node_id : int = 1

##The agent running this graph (runtime only, never serialized).
var _agent_ref : WeakRef = weakref(null)

## O(1) runtime cache mapping absolute NodePath -> WeakRef(Node) for _resolve_node().
var _resolved_nodes_cache : Dictionary[NodePath, WeakRef] = {}
## Original .tres path preserved on runtime duplicates created via duplicate_deep().
var _source_path : String = ""
## Set transiently when [method BehaviorNode.do_tick] breaks a synchronous cycle so callers do not enter forwarding mode.
var _cycle_hit : bool = false

## Creates the graph's first [AccessPointNode] if [member nodes] is empty, guaranteeing every new [BehaviorGraph] has at least one valid entry point.
func _init() -> void:
	if not nodes.is_empty(): return
	
	var first_node = AccessPointNode.new()
	first_node.resource_name = allocate_node_id()
	add_node(first_node)

## Returns the next unused monotonic node ID with [param prefix] and advances [member next_node_id].
func allocate_node_id(prefix : String = "n_") -> StringName:
	if next_node_id < 1:
		next_node_id = 1
	var candidate := StringName("%s%d" % [prefix, next_node_id])
	next_node_id += 1
	while nodes.has(candidate) or frames.has(candidate):
		candidate = StringName("%s%d" % [prefix, next_node_id])
		next_node_id += 1
	return candidate


#region Node methods

## Appends [param node] to [member nodes] and points its [member BehaviorNode._graph_ref] back to this graph.
func add_node(node: BehaviorNode) -> void:
	if node == null: return
	
	node._graph_ref = weakref(self)
	nodes[StringName(node.resource_name)] = node

## Removes [param node] from [member nodes].
func remove_node(node: BehaviorNode) -> void:
	if node == null: return
	
	nodes.erase(StringName(node.resource_name))

## Registers a visual [BehaviorFrame] in [member frames].
func add_frame(frame: BehaviorFrame) -> void:
	if frame == null: return
	frames[StringName(frame.resource_name)] = frame

## Removes [param frame] from [member frames].
func remove_frame(frame: BehaviorFrame) -> void:
	if frame == null: return
	frames.erase(StringName(frame.resource_name))

func _connection_matches(a: Dictionary, b: Dictionary) -> bool:
	return (
		StringName(a.get("from_node", &"")) == StringName(b.get("from_node", &""))
		and int(a.get("from_port", 0)) == int(b.get("from_port", 0))
		and StringName(a.get("to_node", &"")) == StringName(b.get("to_node", &""))
		and int(a.get("to_port", 0)) == int(b.get("to_port", 0))
	)

## Returns [code]true[/code] if a connection with the same endpoints and ports exists in [member connections].
func has_connection(connection: Dictionary) -> bool:
	for c in connections:
		if _connection_matches(c, connection):
			return true
	return false

## Appends [param connection] (a [code]{from_node, from_port, to_node, to_port}[/code] [Dictionary]) to [member connections].
func add_connection(connection: Dictionary) -> void:
	if not has_connection(connection):
		connections.append(connection)

## Removes [param connection] from [member connections], matching by endpoints and ports regardless of extra keys (e.g. [code]keep_alive[/code]).
func remove_connection(connection: Dictionary) -> void:
	for i in range(connections.size() - 1, -1, -1):
		if _connection_matches(connections[i], connection):
			connections.remove_at(i)

## Returns the [BehaviorNode] in [member nodes] whose [member Resource.resource_name] matches [param name], or [code]null[/code] (logging an error) if none is found.
func get_node(name:StringName)->BehaviorNode:
	var n = nodes.get(name, null)
	if n == null:
		push_error("BehaviorGraph: Node '%s' not found" % name)
	return n

## Returns every [BehaviorNode] in [member nodes] whose [member BehaviorNode.node_category] matches [param category], or an empty array if none matches.
func get_nodes_by_category(category : String) -> Array[BehaviorNode]:
	var ret : Array[BehaviorNode] = []
	for node in nodes.values():
		if node == null or node.node_category != category: continue
		
		ret.append(node)
	return ret

#endregion

#region Blackboard Methods
## Returns the [BlackboardVariable] in [member blackboard] named [param key], or [code]null[/code] if none is found.
func get_blackboard_property(key: StringName) -> BlackboardVariable:
	for variable in blackboard:
		if variable != null and variable.name == key:
			return variable
	return null

func get_blackboard_value(key: StringName, default_value: Variant = null) -> Variant:
	var prop :BlackboardVariable = get_blackboard_property(key)
	return prop.value if prop != null else default_value 

func set_blackboard_value(key: StringName, value: Variant) -> void:
	var prop := get_blackboard_property(key)
	if prop == null:
		push_error("BehaviorGraph: key '%s' not found inside blackboard" % key)
		return
	if typeof(prop.value) != typeof(value) or prop.value != value:
		prop.value = value
		if not prop.value_changed.is_connected(_on_bb_value_changed.bind(prop.name)):
			blackboard_value_changed.emit(key, value)

## Forwards [signal BlackboardVariable.value_changed] from [param variable] (including shared ones) to [signal blackboard_value_changed].
func bind_blackboard_variable(variable: BlackboardVariable) -> void:
	if variable == null:
		return
	var cb := _on_bb_value_changed.bind(variable.name)
	if not variable.value_changed.is_connected(cb):
		variable.value_changed.connect(cb)

func _on_bb_value_changed(new_value: Variant, key: StringName) -> void:
	blackboard_value_changed.emit(key, new_value)

## Removes local, non-exported [BlackboardVariable]s not referenced by any node, sequence step, or condition decorator.
func prune_unused_blackboard_variables() -> void:
	var used : Dictionary = {}
	var collect := func(bn: BehaviorNode) -> void:
		for k in bn._blackboard_bindings.values():
			used[StringName(k)] = true
		if String(bn.decorator.get("type", "none")) == "condition":
			var dk := StringName(bn.decorator.get("blackboard_key", &""))
			if dk != &"":
				used[dk] = true
	for bn in nodes.values():
		if bn == null:
			continue
		collect.call(bn)
		if bn is BehaviorSequenceBlock:
			for step in (bn as BehaviorSequenceBlock).steps:
				if step != null:
					collect.call(step)

	var before : Array[BlackboardVariable] = []
	before.assign(blackboard)
	var kept : Array[BlackboardVariable] = []
	for v in before:
		if v != null and (used.has(v.name) or v.export_variable or v.share_scope != BG.ShareScope.LOCAL):
			kept.append(v)

	var removed : int = before.size() - kept.size()
	if removed <= 0:
		print("BeGraph: no unused blackboard variables found")
		return

	if Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		var ur = Engine.get_singleton(&"EditorInterface").call(&"get_editor_undo_redo")
		ur.create_action("Prune Unused Blackboard Variables", UndoRedo.MERGE_DISABLE, self)
		ur.add_do_property(self, &"blackboard", kept)
		ur.add_undo_property(self, &"blackboard", before)
		ur.commit_action()
	else:
		blackboard = kept
	print("BeGraph: pruned %d unused blackboard variable(s)" % removed)
#endregion

func set_agent(n: Node) -> void:
	_agent_ref = weakref(n)

func get_agent_node() -> BehaviorAgent:
	return _agent_ref.get_ref() as BehaviorAgent

## Clears successor links on every node, drops connections referencing missing nodes, and rebuilds [member BehaviorNode._next_ref] / [member BehaviorNode.conditions] from [member connections]. Returns the normalized valid connections list.
func rebuild_links() -> Array[Dictionary]:
	for node in nodes.values():
		if node == null:
			continue
		node._next_ref.clear()
		node._incoming_count = 0
		for cond in node.conditions:
			cond["next"] = null

	var valid : Array[Dictionary] = []
	for c in connections:
		var from_name := StringName(c.get("from_node", &""))
		var to_name := StringName(c.get("to_node", &""))
		if not nodes.has(from_name) or not nodes.has(to_name):
			continue
		var from_node : BehaviorNode = nodes[from_name]
		var to_node : BehaviorNode = nodes[to_name]
		if from_node == null or to_node == null:
			continue
		var normalized : Dictionary = {
			"from_node": from_name,
			"from_port": int(c.get("from_port", 0)),
			"to_node": to_name,
			"to_port": int(c.get("to_port", 0)),
			"keep_alive": false,
		}
		valid.append(normalized)
		from_node.add_next(to_node, normalized["from_port"])
		to_node._incoming_count += 1
	connections = valid
	return valid

## Prepares a freshly duplicated graph for execution: binds it to [param agent], rebuilds successor links from [member connections] and points every node back to this graph.
func setup_runtime(agent: Node, source_graph: BehaviorGraph = null) -> void:
	_source_path = source_graph.resource_path if source_graph != null else resource_path
	var channel : StringName = agent.blackboard_channel_override if agent is BehaviorAgent else &""
	var sources : Array[BlackboardVariable] = source_graph.blackboard if source_graph != null else blackboard
	for i in mini(blackboard.size(), sources.size()):
		var src_var : BlackboardVariable = sources[i]
		if src_var == null:
			continue
		if src_var.share_scope != BG.ShareScope.LOCAL:
			blackboard[i] = BG.SharedBlackboard.resolve(src_var, _source_path, channel)
		bind_blackboard_variable(blackboard[i])
	set_agent(agent)
	_resolved_nodes_cache.clear()
	rebuild_links()
	
	for node in nodes.values():
		if node == null:
			continue
		node._graph_ref = weakref(self)
		if not node._blackboard_bindings.is_empty() and node.has_method(&"on_blackboard_property_changed"):
			node._connect_blackboard_signals()
		if node is BehaviorSequenceBlock:
			for step in (node as BehaviorSequenceBlock).steps:
				if step == null:
					continue
				step._graph_ref = weakref(self)
				if not step._blackboard_bindings.is_empty() and step.has_method(&"on_blackboard_property_changed"):
					step._connect_blackboard_signals()

## Disconnects runtime blackboard listeners and clears runtime caches so this duplicated graph can be freed even when bound to shared [BlackboardVariable]s.
func teardown_runtime() -> void:
	for node in nodes.values():
		if node != null and node.has_method(&"teardown_runtime"):
			node.call(&"teardown_runtime")
	for variable in blackboard:
		if variable != null:
			BG.set_signal(variable.value_changed, _on_bb_value_changed.bind(variable.name), false)
	_resolved_nodes_cache.clear()
	_agent_ref = weakref(null)
