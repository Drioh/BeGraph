@tool
## Populates the info panel with everything about the currently selected [BehaviorNode]: its instruction, an extended description read from [member BehaviorNode.info], its input/output/ multiple-outputs flags, its conditions (with their linked successor, if any), and one inline editor per behavior property. Each property editor is an actual [BehaviorGraphNodeVariableEditor] — the same control used inside the graph nodes — so editing here updates the node exactly like editing on the graph, and blackboard variables can be dragged onto it the same way.[br] The visual layout/style lives entirely in [code]BehaviorNodeInfoPanel.tscn[/code] (unique-named nodes); this script only reads those references and writes data into them.
class_name BehaviorNodeInfoPanel
extends PanelContainer

## Scene reused for each property row's inline editor (same one [BehaviorGraphNode] uses).
const BEHAVIOR_GRAPH_NODE_VARIABLE = preload("uid://bup4fdlymdgmo")

## Text shown when nothing is selected.
var no_node_text: String = "No node selected."
## Suffix shown on a condition row whose successor slot isn't connected.
var not_connected_text: String = "(not connected)"

## Set once by BeGraphDock right after instancing this panel, so inline property editors built
## here (exactly like BehaviorGraphNode's own) can record undo/redo for property edits and
## blackboard (un)links in the same graph history.
var graph_edit : BehaviorGraphEdit = null

@onready var empty_label: Label = %EmptyLabel
@onready var scroll: ScrollContainer = %ScrollContainer
@onready var content: VBoxContainer = %Content
@onready var next_label: RichTextLabel = %NextLabel
@onready var instruction_caption_container: HBoxContainer = %InstructionCaptionContainer
@onready var instruction_label: RichTextLabel = %InstructionLabel
@onready var info_caption_container: HBoxContainer = %InfoCaptionContainer
@onready var info_label: RichTextLabel = %InfoLabel
@onready var conditions_caption_container: HBoxContainer = %ConditionsCaptionContainer
@onready var conditions_container: VBoxContainer = %ConditionsContainer
@onready var properties_caption_container: HBoxContainer = %PropertiesCaptionContainer
@onready var properties_container: VBoxContainer = %PropertiesContainer

@onready var title_bar_color: ColorRect = %TitleBarColor
@onready var title_label: Label = %TitleLabel
@onready var category_label: Label = %CategoryLabel
@onready var inspect_code_button: Button = %InspectCodeButton
@onready var node_actions_container: HBoxContainer = %NodeActionsContainer
@onready var breakpoint_button: Button = %BreakpointButton
@onready var mute_button: Button = %MuteButton
@onready var free_from_frame_button: Button = %FreeFromFrameButton

## Blackboard of the currently loaded graph, forwarded to every property editor.
var _blackboard: Array[BlackboardVariable] = []
## The [BehaviorNode] currently displayed, kept only to manage the [signal BehaviorNode.conditions_changed] connection.
var _current_node: BehaviorNode = null

func _ready() -> void:
	if inspect_code_button and not inspect_code_button.pressed.is_connected(_on_inspect_code_pressed):
		inspect_code_button.pressed.connect(_on_inspect_code_pressed)
	breakpoint_button.toggled.connect(_on_breakpoint_toggled)
	mute_button.toggled.connect(_on_mute_toggled)
	free_from_frame_button.pressed.connect(_on_free_from_frame_pressed)
	clear()

func _on_inspect_code_pressed() -> void:
	if _current_node == null or not Engine.is_editor_hint():
		return
	var scr := _current_node.get_script() as Script
	if scr == null:
		return
	EditorInterface.set_main_screen_editor("Script")
	EditorInterface.edit_script(scr)

## Displays [param node]'s instruction, info text, flags, conditions and behavior properties, binding each property's inline editor to [param blackboard]. Pass [code]null[/code] to clear (see [method clear]).
func show_node(node: BehaviorNode, blackboard: Array[BlackboardVariable]) -> void:
	_blackboard = blackboard
	_disconnect_current_node()

	if node == null:
		clear()
		return

	_current_node = node
	if not node.conditions_changed.is_connected(_refresh_conditions):
		node.conditions_changed.connect(_refresh_conditions)
	if not node.changed.is_connected(_refresh_action_buttons):
		node.changed.connect(_refresh_action_buttons)

	empty_label.hide()
	scroll.show()
	_refresh_action_buttons()
	
	var const_map = node.get_script().get_script_constant_map()
	title_label.text = "%s (%s)"%[const_map["DISPLAY_NAME"],node.resource_name] if const_map.has("DISPLAY_NAME") else node.resource_name
	
	var color_str : String = "BeGraph/colors/node_colors/%s/border" % node.node_category
	title_bar_color.color= ProjectSettings.get_setting(color_str)
	
	category_label.text = node.node_category
	
	var has_instruction : bool = node.instruction !=""
	instruction_caption_container.visible = has_instruction
	instruction_label.visible = has_instruction
	if has_instruction:
		instruction_label.text = node.instruction
		instruction_label.reset_size.call_deferred()
	
	if not node._next_ref.is_empty():
		var nexts: String = ", ".join(node._next_ref)
		next_label.text = "Next(s): %s"%nexts
	else:
		next_label.text = "This node has no successors"
	
	var has_display_info : bool = const_map.has("DISPLAY_INFO")
	info_caption_container.visible = has_display_info
	info_label.visible = has_display_info
	if has_display_info:
		info_label.text = const_map["DISPLAY_INFO"]

	_clear_container(properties_container)
	var has_properties : bool = node.has_behavior_properties()
	properties_caption_container.visible = has_properties
	properties_container.visible = has_properties
	for p in node.get_behavior_property_list():
		_add_property_row(node,p)

	_refresh_conditions()

## Refreshes action buttons (Breakpoint, Mute, Free from Frame) for [member _current_node].
func refresh_frame_state() -> void:
	_refresh_action_buttons()

func _refresh_action_buttons() -> void:
	if _current_node == null:
		node_actions_container.visible = false
		return
	breakpoint_button.visible = _current_node.breakpointable
	breakpoint_button.set_pressed_no_signal(_current_node.breakpoint_enabled)
	mute_button.visible = _current_node.mutable
	mute_button.set_pressed_no_signal(_current_node.mute_enabled)
	var is_framed : bool = graph_edit != null and graph_edit.get_element_frame(_current_node.resource_name) != null
	free_from_frame_button.visible = is_framed
	node_actions_container.visible = breakpoint_button.visible or mute_button.visible or free_from_frame_button.visible

func _on_breakpoint_toggled(pressed: bool) -> void:
	if _current_node == null:
		return
	if graph_edit != null:
		graph_edit.set_nodes_debug_flag([_current_node], &"breakpoint", pressed)
	else:
		_current_node.breakpoint_enabled = pressed
		if pressed:
			_current_node.mute_enabled = false
		_current_node.emit_changed()
	_refresh_action_buttons()

func _on_mute_toggled(pressed: bool) -> void:
	if _current_node == null:
		return
	if graph_edit != null:
		graph_edit.set_nodes_debug_flag([_current_node], &"mute", pressed)
	else:
		_current_node.mute_enabled = pressed
		if pressed:
			_current_node.breakpoint_enabled = false
		_current_node.emit_changed()
	_refresh_action_buttons()

func _on_free_from_frame_pressed() -> void:
	if _current_node == null or graph_edit == null:
		return
	graph_edit.detach_node_from_frame(_current_node.resource_name)
	_refresh_action_buttons()

## Resets the panel to its "nothing selected" state.
func clear() -> void:
	_disconnect_current_node()
	_clear_container(properties_container)
	_clear_container(conditions_container)
	instruction_label.text = ""
	title_label.text = ""
	category_label.text=""
	info_label.text = ""
	info_label.remove_theme_color_override("font_color")
	scroll.hide()
	empty_label.text = no_node_text
	empty_label.show()

## Disconnects [member _current_node]'s signals, if connected.
func _disconnect_current_node() -> void:
	if _current_node != null:
		if _current_node.conditions_changed.is_connected(_refresh_conditions):
			_current_node.conditions_changed.disconnect(_refresh_conditions)
		if _current_node.changed.is_connected(_refresh_action_buttons):
			_current_node.changed.disconnect(_refresh_action_buttons)
	_current_node = null

## Rebuilds [member _conditions_container] from [member _current_node]'s [member BehaviorNode.conditions].
func _refresh_conditions() -> void:
	_clear_container(conditions_container)
	if _current_node == null:
		return
	
	conditions_caption_container.visible = !_current_node.conditions.is_empty()
	conditions_container.visible = !_current_node.conditions.is_empty()

	for condition in _current_node.conditions:
		_add_condition_row(condition)

## Appends one row for [param condition] (its raw text plus the name of the node it's linked to, or a placeholder if unlinked) to [member _conditions_container].
func _add_condition_row(condition: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	conditions_container.add_child(row)

	var text_label := Label.new()
	text_label.text = String(condition["text"])
	text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	row.add_child(text_label)

	var next: StringName = condition["next"] if condition["next"] else &""
	var next_label := Label.new()
	next_label.text = "-> %s" % next if next != &"" else not_connected_text
	row.add_child(next_label)

## Appends one row (property name + inline [BehaviorGraphNodeVariableEditor]) for [param property], belonging to [param node], to [member _properties_container].
func _add_property_row(node: BehaviorNode, property: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	properties_container.add_child(row)
	

	var name_label := Label.new()
	name_label.text = String(property["name"])
	name_label.custom_minimum_size = Vector2(110, 0)
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_stretch_ratio=1
	row.add_child(name_label)

	var editor: BehaviorGraphNodeVariableEditor = BEHAVIOR_GRAPH_NODE_VARIABLE.instantiate()
	row.add_child(editor)
	editor.graph_edit = graph_edit
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.size_flags_stretch_ratio=2

	if not editor.setup_variable_editor(node, property, _blackboard):
		push_warning("No available editor for \"%s\"" % property["name"])
		editor.queue_free()
		var fallback := Label.new()
		fallback.text = "{%s}" % property["name"]
		row.add_child(fallback)
		return
	editor.var_property_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL

## Removes every child from [param container].
func _clear_container(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
