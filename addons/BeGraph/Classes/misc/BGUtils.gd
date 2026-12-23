class_name BG extends RefCounted

const OBP : String = "overridable_blackboard_properties"

enum ShareScope {
	LOCAL,       ## Private to each BehaviorAgent.
	GRAPH_ASSET, ## Shared across agents running the same .tres graph.
	CHANNEL,     ## Shared across agents on the same share_channel (e.g. &"squad_alpha").
	GLOBAL,      ## Shared globally by variable name.
}

## Runtime registry for shared BlackboardVariables (never mutates cached .tres resources).
class SharedBlackboard:
	static var _store : Dictionary[String, BlackboardVariable] = {}

	static func resolve(src: BlackboardVariable, graph_path: String, channel_override: StringName = &"") -> BlackboardVariable:
		if src.share_scope == ShareScope.LOCAL:
			return src.duplicate() as BlackboardVariable
		var key : String
		match src.share_scope:
			ShareScope.GRAPH_ASSET:
				key = "asset:%s:%s" % [graph_path, src.name]
			ShareScope.CHANNEL:
				var ch : StringName = channel_override if channel_override != &"" else src.share_channel
				key = "channel:%s:%s" % [ch, src.name]
			ShareScope.GLOBAL:
				key = "global:%s" % src.name
		if not _store.has(key):
			_store[key] = src.duplicate() as BlackboardVariable
		return _store[key]

	static func clear_all() -> void:
		_store.clear()

	static func clear_channel(channel: StringName) -> void:
		var prefix : String = "channel:%s:" % channel
		for k in _store.keys():
			if k.begins_with(prefix):
				_store.erase(k)

## Returns a compact display tag for [param v]'s [enum ShareScope] (empty for LOCAL).
static func format_share_scope_tag(v: BlackboardVariable) -> String:
	if v == null:
		return ""
	match v.share_scope:
		ShareScope.GRAPH_ASSET: return "[ASSET]"
		ShareScope.CHANNEL: return "[CH:%s]" % (String(v.share_channel) if v.share_channel != &"" else "default")
		ShareScope.GLOBAL: return "[GLOBAL]"
		_: return ""

## Messages exchanged via EngineDebugger between game (Bridge) and editor (Plugin).
## Formerly its own class (BeGraphProtocol, Debug/BehaviorGraphProtocol.gd), folded in here
## so every addon-wide constant lives in a single place.
class Protocol:
	const PREFIX : String = "begraph"
	const GRAPH : String = "begraph:graph"
	const STATUS : String = "begraph:status"
	const PROPERTIES : String = "begraph:properties"
	const BLACKBOARD : String = "begraph:blackboard"
	const REMOVED : String = "begraph:removed"

	static func safe_value(value: Variant) -> Variant:
		return str(value) if value is Object else value

static func clean_key(key:String)->StringName:
	return key.get_slice("/", 1) if key.begins_with(BG.OBP) else key

static func is_type_compatible(source_type: int, target_type: int) -> bool:
	return source_type == target_type or source_type == TYPE_NIL or target_type == TYPE_NIL or source_type in CONVERSION_DICT.get(target_type, [])

## Returns the standard constructor default value for [param type] ([code]null[/code] for [constant TYPE_NIL] and [constant TYPE_OBJECT]).
static func default_value_for_type(type: int) -> Variant:
	return null if type == TYPE_NIL or type == TYPE_OBJECT else type_convert(null, type)

## Removes and frees every child of [param parent].
static func clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

## Idempotently connects or disconnects [param cb] on [param sig].
static func set_signal(sig: Signal, cb: Callable, enable: bool, flags: int = 0) -> void:
	if enable:
		if not sig.is_connected(cb):
			sig.connect(cb, flags)
	elif sig.is_connected(cb):
		sig.disconnect(cb)

## Reads a key name (optionally prefixed with Ctrl+/Alt+/Shift+/Meta+) from [ProjectSettings] at [param setting_path] and converts it to a [enum Key] bitmask, falling back to [param fallback] with a warning if invalid.
static func resolve_keycode_setting(setting_path: String, default_name: String, fallback: Key) -> Key:
	var raw : String = String(ProjectSettings.get_setting(setting_path, default_name)).strip_edges()
	if raw.is_empty():
		return fallback
	var mask : int = 0
	var parts : PackedStringArray = raw.split("+", false)
	var key_part : String = parts[-1].strip_edges() if not parts.is_empty() else ""
	for i in range(parts.size() - 1):
		match parts[i].strip_edges().to_lower():
			"ctrl", "control": mask |= KEY_MASK_CTRL
			"alt": mask |= KEY_MASK_ALT
			"shift": mask |= KEY_MASK_SHIFT
			"meta", "cmd", "command": mask |= KEY_MASK_META
	var code : Key = OS.find_keycode_from_string(key_part)
	if code == KEY_NONE:
		push_warning("BeGraph: \"%s\" is not a valid key name for %s; using %s." % [raw, setting_path, default_name])
		return fallback
	return (code | mask) as Key

## Configures a two-column [Tree] and optionally wires a show/hide [Button] to its container [Control].
static func setup_blackboard_panel(tree: Tree, toggle: Button = null, panel: Control = null, key_title: String = "Name") -> void:
	tree.clear()
	tree.columns = 2
	tree.hide_root = true
	tree.column_titles_visible = true
	tree.set_column_title(0, key_title)
	tree.set_column_title(1, "Value")
	tree.set_column_expand(0, true)
	tree.set_column_expand(1, true)
	tree.set_column_expand_ratio(0, 1)
	tree.set_column_expand_ratio(1, 3)
	tree.set_column_custom_minimum_width(0, 28)
	tree.create_item()
	if toggle != null and panel != null:
		toggle.toggled.connect(func(pressed: bool):
			panel.visible = pressed
			toggle.text = "Hide Blackboard" if pressed else "Show Blackboard"
		)
		panel.visible = toggle.button_pressed

## Creates or updates a single row in-place inside a two-column blackboard [Tree] tracked by [param rows].
static func upsert_blackboard_row(tree: Tree, rows: Dictionary, var_name: String, type: int, value: Variant, icon: Texture2D = null, scope_tag: String = "") -> TreeItem:
	var root := tree.get_root()
	if root == null:
		root = tree.create_item()
	var item : TreeItem = rows.get(var_name)
	if item == null:
		item = tree.create_item(root)
		rows[var_name] = item
	item.set_text(0, "%s %s" % [var_name, scope_tag] if not scope_tag.is_empty() else var_name)
	if icon != null:
		item.set_icon(0, icon)
	item.set_tooltip_text(0, type_string(type) if scope_tag.is_empty() else "%s %s" % [type_string(type), scope_tag])
	item.set_text(1, str(value))
	return item

## Syncs visual positions/frames/connections from [param graph_edit] and saves an isolated copy of [param working] to [param target_path].
## If a [BehaviorGraph] is already cached at [param target_path], it is updated in-place so open [BehaviorAgent]s refresh automatically.
static func save_working_copy(working: BehaviorGraph, graph_edit: GraphEdit, target_path: String) -> Error:
	if working == null or target_path.is_empty():
		return ERR_INVALID_PARAMETER

	if graph_edit != null:
		for child in graph_edit.get_children():
			if child is GraphNode and "node" in child and child.node != null:
				child.node.position_in_graph = child.position_offset
			elif child is GraphFrame and "frame" in child and child.frame != null:
				child.frame.position_in_graph = child.position_offset
				child.frame.frame_size = child.size
				child.frame.attached_nodes.assign(graph_edit.get_attached_nodes_of_frame(child.name))

	var snapshot : BehaviorGraph = working.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as BehaviorGraph
	for key in snapshot.nodes.keys():
		var bn : BehaviorNode = snapshot.nodes[key]
		if bn == null:
			snapshot.nodes.erase(key)
		else:
			for cond in bn.conditions:
				cond["next"] = null

	for key in snapshot.frames.keys():
		if snapshot.frames[key] == null:
			snapshot.frames.erase(key)

	var clean_connections : Array[Dictionary] = []
	for c in (graph_edit.get_connection_list() if graph_edit != null else snapshot.connections):
		var from_n := StringName(c.get("from_node", &""))
		var to_n := StringName(c.get("to_node", &""))
		if snapshot.nodes.has(from_n) and snapshot.nodes.has(to_n):
			clean_connections.append({"from_node": from_n, "from_port": int(c.get("from_port", 0)), "to_node": to_n, "to_port": int(c.get("to_port", 0)), "keep_alive": false})

	var target : BehaviorGraph = ResourceLoader.load(target_path) as BehaviorGraph if ResourceLoader.has_cached(target_path) else null
	if target == null:
		target = snapshot
	else:
		target.resource_name = snapshot.resource_name
		target.next_node_id = snapshot.next_node_id
		target.blackboard = snapshot.blackboard
		target.nodes = snapshot.nodes
		target.frames = snapshot.frames
	target.connections = clean_connections
	if target.resource_path != target_path:
		target.take_over_path(target_path)

	var err : Error = ResourceSaver.save(target, target_path)
	if err == OK:
		target.emit_changed()
	return err

static func format_decorator_summary(decorator: Dictionary, prefix: String = "Decorator: ") -> String:
	match String(decorator.get("type", "none")):
		"none", "":
			return ""
		"inverter":
			return "%sInverter" % prefix
		"force":
			var variant : int = int(decorator.get("variant", 0))
			return "%sForce %s" % [prefix, "Success" if variant == 0 else "Failure"]
		"repeater":
			var variant : int = int(decorator.get("variant", 0))
			var between : float = decorator.get("between_delay", 0.0)
			var detail : String
			match variant:
				0:
					var count : int = int(decorator.get("count", 3))
					detail = "Times (%s)" % (str(count) if count > 0 else "infinite")
				1:
					var timeout : float = decorator.get("timeout", 0.0)
					detail = "Until Success (timeout %ss)" % (str(timeout) if timeout > 0.0 else "none")
				_:
					var timeout2 : float = decorator.get("timeout", 0.0)
					detail = "Until Failure (timeout %ss)" % (str(timeout2) if timeout2 > 0.0 else "none")
			return "%sRepeater - %s, delay %ss" % [prefix, detail, str(between)]
		"time_limit":
			var on_timeout : int = int(decorator.get("on_timeout", 0))
			return "%sTime Limit %ss (on timeout: %s)" % [prefix, str(decorator.get("seconds", 5.0)), "Abort" if on_timeout == 0 else "Let Run"]
		"cooldown":
			var mode : int = int(decorator.get("cooldown_mode", 0))
			return "%sCooldown %ss (%s)" % [prefix, str(decorator.get("seconds", 2.0)), "Always" if mode == 0 else "On Success"]
		"delay":
			var delay_mode : int = int(decorator.get("delay_mode", 0))
			return "%sDelay %ss (%s)" % [prefix, str(decorator.get("seconds", 1.0)), "Before" if delay_mode == 0 else "After"]
		"condition":
			var key : String = String(decorator.get("blackboard_key", &""))
			var exp_str : String = "True" if int(decorator.get("condition_expected", 0)) == 0 else "False"
			return "%sCondition (%s == %s)" % [prefix, key if key != "" else "(unbound)", exp_str]
		var other:
			return "%s%s" % [prefix, other]

## Maps each [enum Variant.Type] to the other [enum Variant.Type] values considered compatible with it (same-type and TYPE_NIL matches are handled directly in [method is_type_compatible]).
const CONVERSION_DICT: Dictionary = {
	TYPE_BOOL: [TYPE_INT, TYPE_FLOAT],
	TYPE_INT: [TYPE_FLOAT, TYPE_BOOL, TYPE_STRING],
	TYPE_FLOAT: [TYPE_INT, TYPE_BOOL, TYPE_STRING],
	TYPE_STRING: [TYPE_STRING_NAME, TYPE_NODE_PATH],
	TYPE_VECTOR2: [TYPE_VECTOR2I],
	TYPE_VECTOR2I: [TYPE_VECTOR2],
	TYPE_RECT2: [TYPE_RECT2I],
	TYPE_RECT2I: [TYPE_RECT2],
	TYPE_VECTOR3: [TYPE_VECTOR3I],
	TYPE_VECTOR3I: [TYPE_VECTOR3],
	TYPE_VECTOR4: [TYPE_VECTOR4I],
	TYPE_VECTOR4I: [TYPE_VECTOR4],
	TYPE_PLANE: [TYPE_VECTOR3],
	TYPE_QUATERNION: [TYPE_BASIS],
	TYPE_BASIS: [TYPE_QUATERNION],
	TYPE_TRANSFORM3D: [TYPE_PROJECTION],
	TYPE_PROJECTION: [TYPE_TRANSFORM3D],
	TYPE_COLOR: [TYPE_STRING],
	TYPE_STRING_NAME: [TYPE_STRING],
	TYPE_NODE_PATH: [TYPE_STRING],
	TYPE_PACKED_BYTE_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_INT32_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_INT64_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_FLOAT32_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_FLOAT64_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_STRING_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_VECTOR2_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_VECTOR3_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_COLOR_ARRAY: [TYPE_ARRAY],
	TYPE_PACKED_VECTOR4_ARRAY: [TYPE_ARRAY],
}
