@tool
## Visual [GraphNode] for a generic [BehaviorNode]: renders the instruction as text mixed with inline editors (replacing [code]{placeholder}[/code] tokens) and creates lightweight output slots for conditions (whose labels are drawn on the connection overlay).
class_name BehaviorGraphNode
extends BehaviorGraphNodeBase

## Scene instantiated as the inline editor for a single variable (see [method _add_inline_control]).
const BEHAVIOR_GRAPH_NODE_VARIABLE = preload("uid://bup4fdlymdgmo")

@onready var h_flow_container: HFlowContainer = %HFlowContainer

func _on_node_set() -> void:
	tooltip_text = node.instruction
	render_instruction_placeholders(node, graph_edit, h_flow_container, node.instruction)
	
	if node.conditions.size() > 0:
		set_conditions()

	node.conditions_changed.connect(_on_conditions_changed)
	set_node_color("BeGraph/colors/node_colors/%s" % node.node_category)
	h_flow_container.minimum_size_changed.connect(_fit_size, CONNECT_DEFERRED)
	_fit_size.call_deferred()

func _fit_size() -> void:
	var min_sz : Vector2 = get_combined_minimum_size()
	if not is_equal_approx(size.x, min_sz.x) or not is_equal_approx(size.y, min_sz.y):
		reset_size()
		if graph_edit != null:
			BehaviorGraphLayout.redraw_graph.call_deferred(graph_edit)

func _condition_slot_height() -> float:
	var ori : int = graph_edit.get_orientation() if graph_edit != null else BehaviorGraphLayout.get_orientation()
	return 20.0 if ori == BehaviorGraphLayout.Orientation.HORIZONTAL else 0.0

func set_conditions() -> void:
	var slot_h : float = _condition_slot_height()
	for _condition in node.conditions:
		var slot := Control.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.custom_minimum_size = Vector2(0.0, slot_h)
		add_child(slot)
		set_slot_enabled_right(get_child_count() - 1, true)

func refresh_condition_slot_heights() -> void:
	if node == null or node.conditions.is_empty():
		return
	var slot_h : float = _condition_slot_height()
	for child in get_children():
		if child is Control and child != h_flow_container:
			(child as Control).custom_minimum_size.y = slot_h
	_fit_size.call_deferred()

func _on_conditions_changed() -> void:
	_clear_condition_rows()
	set_conditions()
	set_node_color("BeGraph/colors/node_colors/%s" % node.node_category)
	if graph_edit != null:
		graph_edit.prune_invalid_connections_from(self)
		graph_edit.queue_condition_labels_redraw()
	_fit_size.call_deferred()

func _clear_condition_rows() -> void:
	for i in range(get_child_count() - 1, 0, -1):
		var child := get_child(i)
		if child is not Control or child == h_flow_container:
			continue
		clear_slot(i)
		remove_child(child)
		child.queue_free()

## Renders [param text] into [param container] as plain [Label]s mixed with inline [BehaviorGraphNodeVariableEditor]s for each [code]{placeholder}[/code] token. Shared by [BehaviorGraphNode] and [BehaviorGraphSequenceBlock].
static func render_instruction_placeholders(bn: BehaviorNode, edit: BehaviorGraphEdit, container: HFlowContainer, text: String) -> void:
	BG.clear_children(container)

	var last_end : int = 0
	for m in BehaviorGraphLayout.get_placeholder_regex().search_all(text):
		var start : int = m.get_start()
		var key : String = m.get_string(1)
		if start > last_end:
			_add_label(text.substr(last_end, start - last_end), container)
		_add_placeholder_value(bn, edit, key, m.get_string(0), container)
		last_end = m.get_end()

	if last_end < text.length():
		_add_label(text.substr(last_end, text.length() - last_end), container)

static func _add_placeholder_value(bn: BehaviorNode, edit: BehaviorGraphEdit, key: String, raw_match: String, container: HFlowContainer) -> void:
	var prop_info : Variant = bn.get_node_property_info(key)
	var variable : Variant = bn.get(key)
	var allows_null : bool = prop_info is Dictionary and (
		int(prop_info["type"]) == TYPE_OBJECT
		or (int(prop_info["usage"]) & PROPERTY_USAGE_NIL_IS_VARIANT) != 0
	)
	if prop_info == null or (variable == null and not allows_null):
		push_warning("Value for key \"%s\" is null or property does not exist in node" % key)
		_add_label(raw_match, container, true)
		return

	_add_inline_control(bn, edit, key, variable, prop_info as Dictionary, container)

static func _add_label(segment: String, container: HFlowContainer, is_null: bool = false) -> void:
	if segment.is_empty(): return
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)

	if is_null:
		l.text = "null"
		l.set("theme_override_colors/font_color", ProjectSettings.get_setting("BeGraph/colors/null_variable_color"))
	else:
		l.text = segment

	container.add_child(l)

static func _add_inline_control(bn: BehaviorNode, edit: BehaviorGraphEdit, key: String, value: Variant, associated_property: Dictionary, container: HFlowContainer) -> void:
	var control: BehaviorGraphNodeVariableEditor = BEHAVIOR_GRAPH_NODE_VARIABLE.instantiate()
	control.inline_mode = true
	container.add_child(control)
	control.graph_edit = edit

	var bb : Array[BlackboardVariable] = edit.current_graph.blackboard if (edit != null and edit.current_graph != null) else [] as Array[BlackboardVariable]
	if not control.setup_variable_editor(bn, associated_property, bb):
		push_warning("No available editor for \"%s\" (type %s)" % [key, typeof(value)])
		_add_label("{%s}" % key, container)
		control.queue_free()
