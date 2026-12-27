@tool
## Inline editor control for a single [BehaviorNode] variable, shown inside a [BehaviorGraphNode]. Displays either a standard [EditorProperty] for the variable's value, or, when the variable is bound to a blackboard entry, a read-only reference label with an option to unlink it. Also supports drag-and-drop binding of blackboard variables of a compatible type.
class_name BehaviorGraphNodeVariableEditor
extends PanelContainer

## Property usage flags used when instantiating the inline [EditorProperty].
const EDITOR_USAGES = PROPERTY_USAGE_SCRIPT_VARIABLE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_STORAGE
const INLINE_WIDTH_BY_TYPE : Dictionary[int, float] = {
	TYPE_BOOL: 32.0, TYPE_INT: 72.0, TYPE_FLOAT: 82.0,
	TYPE_STRING: 120.0, TYPE_STRING_NAME: 120.0, TYPE_NODE_PATH: 140.0,
	TYPE_COLOR: 56.0, TYPE_VECTOR2: 175.0, TYPE_VECTOR2I: 145.0,
	TYPE_VECTOR3: 245.0, TYPE_VECTOR3I: 195.0, TYPE_VECTOR4: 300.0,
	TYPE_VECTOR4I: 245.0, TYPE_OBJECT: 140.0,
}
const _AXIS_SUFFIXES : Dictionary[int, Array] = {
	TYPE_VECTOR2I: ["x", "y"],
	TYPE_VECTOR3I: ["x", "y", "z"],
	TYPE_VECTOR4I: ["x", "y", "z", "w"],
	TYPE_RECT2I: ["x", "y", "w", "h"],
	TYPE_VECTOR2: ["f | x", "f | y"],
	TYPE_VECTOR3: ["f | x", "f | y", "f | z"],
	TYPE_VECTOR4: ["f | x", "f | y", "f | z", "f | w"],
	TYPE_RECT2: ["f | x", "f | y", "f | w", "f | h"],
}

## Container holding, in order: the inline [EditorProperty] (or blackboard reference label) and the blackboard-link/unlink buttons.
@onready var h_box_container: HBoxContainer = %HBoxContainer
## The [EditorProperty] instantiated for this variable's value, used when the variable is not bound to a blackboard entry.
var var_property_editor: EditorProperty
var _complex_button: Button = null
## True when embedded directly inside a [BehaviorGraphNode] (uses compact per-type widths and collapses complex types).
var inline_mode: bool = false
## Label shown instead of [member var_property_editor] when the variable is bound to a blackboard entry; displays the bound key's name.
@onready var bb_reference: Label = %BBReference
## Button that opens the blackboard-selection popup, used to bind this variable to a local or shared blackboard entry.
@onready var bb_link_button: MenuButton = %BBLinkButton
## Button used to remove an existing blackboard binding, reverting to the plain value editor.
@onready var bb_unlink_button: Button = %BBUnlinkButton
## Overlay panel used to give drag-and-drop visual feedback (valid/invalid drop target) while dragging a blackboard variable over this control.
@onready var fallback_layer: PanelContainer = %FallbackLayer

## Root popup shown by [member bb_link_button], containing the available blackboard variables compatible with [member type].
@onready var popup :PopupMenu= bb_link_button.get_popup()

## The [enum Variant.Type] of the variable being edited.
var type : int = TYPE_NIL
## The name of the [BehaviorNode] property this control edits.
@onready var key : StringName = &""
## The [BehaviorNode] resource that owns the variable being edited.
@onready var node : BehaviorNode

var _editor_signature: Array = []
var _property_info: Dictionary = {}

## The owning BehaviorGraphEdit, used to record undo/redo actions for property edits and
## blackboard (un)links. Set by whoever instantiates this control - BehaviorGraphNode (via its own
## already-exported graph_edit) or BehaviorNodeInfoPanel (via its own graph_edit, set once by
## BeGraphDock). Left null, this control still works, it simply won't record undo/redo steps.
var graph_edit : BehaviorGraphEdit = null

## True while a multi-step edit (e.g. dragging a slider) is in progress: set on the first
## property_changed call of a sequence, cleared once it's committed (changing == false).
var _editing : bool = false
## "Before" snapshot captured at the start of the current edit sequence (see
## BehaviorNode.capture_property_snapshot/apply_property_snapshot).
var _edit_before_snapshot : Dictionary = {}

## The [BlackboardVariable] currently bound to this control, [code]null[/code] if the variable isn't bound to a blackboard entry.
var linked_property : BlackboardVariable = null:
	set(v):
		if linked_property == v:
			return
		_set_linked_signals(linked_property, false)
		linked_property = v
		_set_linked_signals(linked_property, true)

func _set_linked_signals(v: BlackboardVariable, connect_it: bool) -> void:
	if v != null and is_instance_valid(v):
		BG.set_signal(v.name_changed, update_bb_name, connect_it)
		BG.set_signal(v.value_changed, update_bb_value, connect_it)
	var graph : BehaviorGraph = node.get_graph() if node != null else null
	if graph != null:
		BG.set_signal(graph.changed, _on_graph_changed, connect_it and v != null)

func _exit_tree() -> void:
	_set_linked_signals(linked_property, false)
	if node != null and is_instance_valid(node):
		BG.set_signal(node.changed, _on_node_changed, false)
		BG.set_signal(node.blackboard_key_set, sync_blackboard_keys, false)
		BG.set_signal(node.conditions_changed, _on_conditions_changed, false)

func _on_node_changed() -> void:
	if is_instance_valid(var_property_editor):
		var_property_editor.update_property()
	_update_complex_button_text()

func _on_conditions_changed() -> void:
	if is_instance_valid(self) and node != null and is_instance_valid(node):
		refresh_editor(_property_info)

func _on_graph_changed() -> void:
	var graph : BehaviorGraph = node.get_graph() if node != null else null
	if graph != null:
		check_property(graph.blackboard)
			
## Whether blackboard reference or the plain value editor is displayed. Setting this toggles the visibility of those two pairs of controls accordingly, and clears [member linked_property] when switched back off.
@onready var linked : bool = false:
	set(value):
		if !value:
			linked_property = null
		if var_property_editor: 
			var_property_editor.visible = !value
		if _complex_button:
			_complex_button.visible = !value
		bb_link_button.visible = !value
		bb_reference.visible = value
		bb_unlink_button.visible = value
		linked = value

## Initializes this control for editing [param property] on [param n], using [param bb] as the graph's blackboard. Instantiates the matching [EditorProperty] via [method EditorInspector.instantiate_property_editor] and wires up value change propagation in both directions, restoring an existing blackboard binding if [param property] has one saved. Returns [code]false[/code] if no editor could be created for this property's type.
func setup_variable_editor(n : BehaviorNode,property:Dictionary,bb:Array[BlackboardVariable]) -> bool:
	node = n
	
	if fallback_layer:
		fallback_layer.set_drag_forwarding(Callable(), _can_drop_data, _drop_data)
		fallback_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_property_info = property
	refresh_editor(property)

	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if inline_mode else Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	
	BG.set_signal(node.changed, _on_node_changed, true, CONNECT_DEFERRED)
	BG.set_signal(node.blackboard_key_set, sync_blackboard_keys, true)
	BG.set_signal(node.conditions_changed, _on_conditions_changed, true, CONNECT_DEFERRED)
	
	bb_link_button.about_to_popup.connect(_populate_popup, CONNECT_DEFERRED)
	bb_unlink_button.pressed.connect(_on_unlink_pressed)
	
	popup.index_pressed.connect(_on_popup_index_pressed)
	popup.clear()
	
	var saved_key: StringName = node.get_blackboard_key(key)
	if saved_key != &"":
		sync_blackboard_keys(key, saved_key)
		if linked_property == null:
			for v in bb:
				if v != null and v.name == saved_key:
					linked_property = v
					break
	return true

## Rebuilds [member var_property_editor] from scratch using the [param property] info dictionary.[br]
## Used when the underlying property's type/hint changes dynamically, e.g. after [signal BehaviorNode.conditions_changed] fires for an enum-backed value.
func refresh_editor(property: Dictionary) -> void:
	_editing = false
	_edit_before_snapshot = {}

	type = property["type"]
	key = property["name"]
	var type_label : String = type_string(type)
	var type_tip : String = "%s (%s)" % [key, type_label]
	tooltip_text = type_tip
	bb_link_button.tooltip_text = "Link '%s' (%s) to Blackboard" % [key, type_label]
	bb_unlink_button.tooltip_text = "Unlink '%s' from Blackboard" % key
	
	var hint : int = int(property["hint"])
	var hint_string : String = String(property["hint_string"])
	var dynamic_options : PackedStringArray = node.get_dynamic_enum_options(key)
	if not dynamic_options.is_empty():
		hint = PROPERTY_HINT_ENUM
		hint_string = ",".join(dynamic_options)
	
	var new_signature : Array = [type, hint, hint_string, property["usage"], inline_mode]
	
	if new_signature == _editor_signature:
		return #no need for this editor to refresh, its signature hasn't changed
	_editor_signature = new_signature
	
	if var_property_editor:
		var_property_editor.get_parent().remove_child(var_property_editor)
		var_property_editor.queue_free()
		var_property_editor = null
	if _complex_button:
		_complex_button.get_parent().remove_child(_complex_button)
		_complex_button.queue_free()
		_complex_button = null

	if inline_mode and _is_complex_type(type):
		_complex_button = Button.new()
		_complex_button.flat = true
		_complex_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_complex_button.tooltip_text = "%s — Edit in Info Panel" % type_tip
		_complex_button.pressed.connect(func():
			if graph_edit != null:
				graph_edit.selected_node_changed.emit(node)
				graph_edit.inspect_node_requested.emit(node)
		)
		h_box_container.add_child(_complex_button)
		h_box_container.move_child(_complex_button, 0)
		_update_complex_button_text()
		return

	var editor: EditorProperty = EditorInspector.instantiate_property_editor(
		node, 
		type, 
		key, 
		hint, 
		hint_string,
		EDITOR_USAGES | property["usage"], 
		true
	)
	if editor == null:
		return

	editor.set_object_and_property(node, key)
	editor.draw_label = false
	editor.draw_background=false
	editor.selectable = false
	
	h_box_container.add_child(editor)
	h_box_container.move_child(editor, 0)

	var_property_editor = editor
	if inline_mode:
		var_property_editor.custom_minimum_size.x = 110.0 if hint == PROPERTY_HINT_ENUM else INLINE_WIDTH_BY_TYPE.get(type, 110.0)
	var_property_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var_property_editor.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	
	editor.property_changed.connect(_on_property_changed,CONNECT_DEFERRED)
	editor.update_property()
	_decorate_property_editor(editor, type, type_tip)

func _decorate_property_editor(editor: EditorProperty, prop_type: int, type_tip: String) -> void:
	editor.tooltip_text = type_tip
	if prop_type == TYPE_STRING or prop_type == TYPE_STRING_NAME or prop_type == TYPE_NODE_PATH:
		for child in editor.find_children("*", "LineEdit", true, false):
			(child as LineEdit).placeholder_text = type_string(prop_type)
	elif prop_type == TYPE_INT or prop_type == TYPE_FLOAT or _AXIS_SUFFIXES.has(prop_type):
		var spins : Array[Node] = editor.find_children("*", "EditorSpinSlider", true, false)
		var suffixes : Array = _AXIS_SUFFIXES.get(prop_type, [])
		for i in spins.size():
			var spin := spins[i] as EditorSpinSlider
			if spin == null:
				continue
			spin.label = ""
			if prop_type == TYPE_INT:
				spin.suffix = ""
			elif prop_type == TYPE_FLOAT:
				spin.suffix = "f"
			elif i < suffixes.size():
				spin.suffix = String(suffixes[i])
	for child in editor.find_children("*", "Control", true, false):
		var ctrl := child as Control
		if ctrl == null:
			continue
		if ctrl.tooltip_text.is_empty():
			ctrl.tooltip_text = type_tip
		if ctrl is LineEdit or ctrl is EditorSpinSlider:
			ctrl.flat = true
		elif ctrl is Button and not (ctrl is ColorPickerButton):
			ctrl.flat = true

static func _is_complex_type(t: int) -> bool:
	return t == TYPE_ARRAY or t == TYPE_DICTIONARY or (t >= TYPE_PACKED_BYTE_ARRAY and t <= TYPE_PACKED_VECTOR4_ARRAY)

func _update_complex_button_text() -> void:
	if _complex_button == null or node == null:
		return
	var val : Variant = node.get(key)
	var count : int = val.size() if (val != null and _is_complex_type(typeof(val))) else 0
	_complex_button.text = "[%d item%s]" % [count, "" if count == 1 else "s"]

## Callback for [signal EditorProperty.property_changed], forwarded from [member var_property_editor]: applies the new value to [member node].
func change_property(property: StringName, new_value: Variant, field: StringName, changing: bool) -> void:
	if node._set(property, new_value): return
	
	if type == TYPE_PACKED_STRING_ARRAY and property == node.get_condition_source_property():
		var old_value:Variant = node.get(property)
		node.set(property, new_value)
		var previous_size:int = old_value.size()
		if previous_size==0:
			node.set(property,PackedStringArray(["Value 0"])) # if the array gets a 0 size, it gets populated with a single value "Value 0"
		if previous_size<new_value.size():
			node.get(property)[-1]="new enum value" # if the action performed is a new entry creation, initializes it to "new enum value"
		
		var values = node.get(property)
		var old_conditions : Array[Dictionary] = node.conditions.duplicate(true)
		node.conditions.clear()
		for i in values.size():
			var cond : bool = i < old_conditions.size()
			var kept_next = old_conditions[i]["next"] if cond else null
			node.conditions.append({"text": values[i], "next": kept_next})
			
		node.output = false
		node.conditions_changed.emit()
		
		# an element gets added or removed, so that previous size is both valid anddifferent than the old value
		var cond_1 : bool = previous_size != -1 and previous_size != values.size()
		# happens specifically when value gets set via the enter button when editing anentry
		var cond_2 : bool = old_value==node.get(property)
		if cond_1 or cond_2: 
			notify_property_list_changed.call_deferred()
		node.emit_changed()
		return
		
	node.set(property, new_value)
	node.emit_changed()

## Wraps change_property(): captures a full property snapshot at the start of an edit sequence
## (the first call, whether or not it is later followed by more "changing=true" calls, e.g. a
## slider drag), lets change_property() do its usual job unchanged, and commits a single undo/redo
## step only once the sequence finishes (changing == false). This mirrors how Godot's own inspector
## avoids recording one undo step per dragged frame.
func _on_property_changed(property: StringName, new_value: Variant, field: StringName, changing: bool) -> void:
	if not _editing:
		_edit_before_snapshot = node.capture_property_snapshot(property)
		_editing = true

	change_property(property, new_value, field, changing)

	if not changing:
		_commit_property_change(property)

## Commits the undo/redo step for the edit sequence that just finished on [param property].
## No-ops if nothing actually changed (e.g. a click that didn't move a slider).
func _commit_property_change(property: StringName) -> void:
	_editing = false
	var before : Dictionary = _edit_before_snapshot
	_edit_before_snapshot = {}

	if graph_edit == null or graph_edit.undo_redo == null:
		return
	var after : Dictionary = node.capture_property_snapshot(property)
	if after == before:
		return

	var target_node : BehaviorNode = node
	graph_edit._commit_undo(
		"Edit %s" % property,
		[[&"_invoke_on_node", target_node, &"apply_property_snapshot", [property, after]]],
		[[&"_invoke_on_node", target_node, &"apply_property_snapshot", [property, before]]]
	)

## Callback for [signal BehaviorNode.blackboard_key_set]: if the changed property matches [member key], updates [member linked] to reflect whether a blackboard key is now bound ([param bb_key] non-empty) or not.
func sync_blackboard_keys(k : StringName = &"",bb_key : StringName = &""):
	if key != k:
		return
	if bb_key == &"":
		linked = false
		return

	linked = true
	bb_reference.text = String(bb_key)
	bb_reference.tooltip_text = "%s (%s)" % [bb_key, type_string(type)]
	var graph : BehaviorGraph = node.get_graph()
	if graph != null:
		linked_property = graph.get_blackboard_property(bb_key)

## Callback for [signal MenuButton.about_to_popup] on [member bb_link_button]. Repopulates [member popup] with a mutually exclusive quick action (create / auto-link / incompatible warning) followed by every type-compatible variable from the graph's blackboard.
func _populate_popup() -> void:
	popup.clear()
	var graph : BehaviorGraph = node.get_graph()
	if graph == null:
		return
	var theme := EditorInterface.get_editor_theme()
	var exact : BlackboardVariable = graph.get_blackboard_property(key)
	if exact == null:
		popup.add_item("Create variable in blackboard")
		popup.set_item_icon(-1, theme.get_icon("Add", "EditorIcons"))
		popup.set_item_metadata(-1, &"__create__")
		popup.set_item_tooltip(-1, "Click: creates '%s' (%s) with default constructor value and links it.\nShift+Click: promotes current field value to Blackboard and links it." % [key, type_string(type)])
	elif BG.is_type_compatible(typeof(exact.value), type):
		popup.add_item("Auto-link variable")
		popup.set_item_icon(-1, bb_link_button.icon)
		popup.set_item_metadata(-1, &"__autolink__")
		popup.set_item_tooltip(-1, "Links directly to Blackboard variable '%s'." % key)
	else:
		popup.add_item("Blackboard '%s' has incompatible type (%s)" % [key, type_string(typeof(exact.value))])
		popup.set_item_disabled(-1, true)

	var added_sep : bool = false
	for blackboard_property in graph.blackboard:
		if blackboard_property == null:
			continue
		var t: int = typeof(blackboard_property.value)
		if not BG.is_type_compatible(t, type):
			continue
		if not added_sep:
			popup.add_separator()
			added_sep = true
		popup.add_item(blackboard_property.name)
		popup.set_item_icon(-1, theme.get_icon(type_string(t), "EditorIcons"))

## Callback fired when an item is selected from [member popup]. Handles quick create/auto-link actions via [method BehaviorGraphEdit.auto_link_nodes] or binds [member node]'s property to the chosen blackboard key.
func _on_popup_index_pressed(index : int) -> void:
	var meta : Variant = popup.get_item_metadata(index)
	if meta == &"__create__" or meta == &"__autolink__":
		if graph_edit != null:
			var targets : Array[BehaviorNode] = [node]
			graph_edit.auto_link_nodes(targets, meta == &"__create__", key, true, false, meta == &"__create__" and Input.is_key_pressed(KEY_SHIFT))
		return
	var new_key := StringName(popup.get_item_text(index))
	var before_key : StringName = node.get_blackboard_key(key)
	node.set_node_property_blackboard_key(key, new_key)
	_commit_blackboard_binding(before_key, new_key)

## Replaces the direct node.set_node_property_blackboard_key.bind(key) connection used previously,
## so an unlink click also records undo/redo.
func _on_unlink_pressed() -> void:
	var before_key : StringName = node.get_blackboard_key(key)
	node.set_node_property_blackboard_key(key)
	_commit_blackboard_binding(before_key, &"")

func _extract_dragged_bb_var(data: Variant) -> Resource:
	if data is not Dictionary or not data.has("resource"):
		return null
	var res = data["resource"]
	if not (res is Resource):
		return null
	if res is BlackboardVariable or ("value" in res and "name" in res):
		return res
	return null

## Returns [code]true[/code] if [param data] represents a blackboard variable resource with a value type compatible with [member type].
func _can_drop_data(_at_position, data):
	var res := _extract_dragged_bb_var(data)
	return res != null and BG.is_type_compatible(typeof(res.value), type)

## Handles a successful drop of a blackboard variable resource: binds [member node]'s property to the dropped variable's name via [method BehaviorNode.set_node_property_blackboard_key] and updates [member linked_property]/[member bb_reference] accordingly.
func _drop_data(_at_position, data):
	var res := _extract_dragged_bb_var(data)
	if res == null:
		return
	var k : StringName = res.name
	var before_key : StringName = node.get_blackboard_key(key)
	node.set_node_property_blackboard_key(key, k)
	_commit_blackboard_binding(before_key, k)

## Shared undo/redo primitive for every way of linking or unlinking a property (popup, drag&drop,
## unlink button): both do and undo call only node.set_node_property_blackboard_key(), never touch
## this control directly. This is deliberate - the resource (node) survives a delete+undo cycle
## unchanged, but this very control instance does not (a recreated node gets a brand new editor),
## so capturing "self" here would leave stale references in the undo history. Whichever control
## instance is alive when do/undo runs resyncs itself automatically via sync_blackboard_keys(),
## already connected to node.blackboard_key_set in setup_variable_editor().
func _commit_blackboard_binding(before_key: StringName, after_key: StringName) -> void:
	if before_key == after_key:
		return
	if graph_edit == null or graph_edit.undo_redo == null:
		return

	var target_node : BehaviorNode = node
	var target_key : StringName = key
	var action_name : String = ("Link %s" % key) if after_key != &"" else ("Unlink %s" % key)
	graph_edit._commit_undo(
		action_name,
		[[&"_invoke_on_node", target_node, &"set_node_property_blackboard_key", [target_key, after_key]]],
		[[&"_invoke_on_node", target_node, &"set_node_property_blackboard_key", [target_key, before_key]]]
	)

## Callback for [signal BlackboardVariable.name_changed] on [member linked_property]: updates [member bb_reference] and re-binds [member node]'s property to the new name.
func update_bb_name(n:StringName)->void:
	node.set_node_property_blackboard_key(key,n)

## Callback for [signal BlackboardVariable.value_changed] on [member linked_property]: if the new value's type is no longer compatible with [member type], unbinds the property and switches back to the plain value editor.
func update_bb_value(v:Variant)->void:
	if not BG.is_type_compatible(typeof(v), type):
		node.set_node_property_blackboard_key(key)
		linked=false

## Callback for the owning [BehaviorGraph]'s [signal Resource.changed]: unbinds [member linked_property] (reverting to the plain value editor) if it is no longer present in [param blackboard].
func check_property(blackboard:Array[BlackboardVariable])->void:
	if linked_property == null: return
	if linked_property in blackboard: return
	
	node.set_node_property_blackboard_key(key)
	linked = false

## Provides drag-and-drop visual feedback: while a compatible/incompatible blackboard variable resource is being dragged over this control, tints [member fallback_layer] accordingly; clears the tint once the drag ends.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN:
		var vp = get_viewport()
		if vp == null:
			return
		var res := _extract_dragged_bb_var(vp.gui_get_drag_data())
		if res == null:
			return
		
		fallback_layer.mouse_filter = Control.MOUSE_FILTER_STOP
		var compatible : bool = BG.is_type_compatible(typeof(res.value), type)
		var prefix : String = "" if compatible else "not_"
		var bg_color : Color = ProjectSettings.get_setting("BeGraph/colors/graph_editor/%sallowed_variable/background"%prefix)
		var border_color : Color = ProjectSettings.get_setting("BeGraph/colors/graph_editor/%sallowed_variable/border"%prefix)
		var tint_bg : Color = bg_color if bg_color.a < 1.0 else Color(border_color.r, border_color.g, border_color.b, 0.22)
		fallback_layer.set_indexed("theme_override_styles/panel:bg_color", tint_bg)
		fallback_layer.set_indexed("theme_override_styles/panel:border_color", border_color)

	if what == NOTIFICATION_DRAG_END:
		if is_instance_valid(fallback_layer):
			fallback_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fallback_layer.set_indexed("theme_override_styles/panel:bg_color", Color(0.0, 0.0, 0.0, 0.0))
			fallback_layer.set_indexed("theme_override_styles/panel:border_color", Color(0.0, 0.0, 0.0, 0.0))
