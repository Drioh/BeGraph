@tool
## Populates the info panel with everything about the currently selected [BehaviorNode]: its instruction, an extended description read from [member BehaviorNode.info], its input/output/ multiple-outputs flags, its conditions (with their linked successor, if any), and one inline editor per behavior property. Each property editor is an actual [BehaviorGraphNodeVariableEditor] — the same control used inside the graph nodes — so editing here updates the node exactly like editing on the graph, and blackboard variables can be dragged onto it the same way.[br] The visual layout/style lives entirely in [code]BehaviorNodeInfoPanel.tscn[/code] (unique-named nodes); this script only reads those references and writes data into them.
class_name BehaviorNodeInfoPanel
extends PanelContainer

## Scene reused for each property row's inline editor (same one [BehaviorGraphNode] uses).
const BEHAVIOR_GRAPH_NODE_VARIABLE = preload("uid://bup4fdlymdgmo")
const DECORATOR_TYPES : PackedStringArray = ["none", "inverter", "force", "repeater", "time_limit", "cooldown", "delay", "condition"]
const DECORATOR_LABELS : PackedStringArray = ["None", "Inverter", "Force", "Repeater", "Time Limit", "Cooldown", "Delay", "Condition"]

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
## The [BehaviorNode] currently displayed, kept only to manage its signal connections.
var _current_node: BehaviorNode = null
var _parent_graph: BehaviorGraph = null
var _property_signature: Array = []
var _decorator_section: VBoxContainer
var _decorator_type_option: OptionButton
var _decorator_fields: VBoxContainer
var _skip_next_decorator_refresh: bool = false
var _step_up_button: Button
var _step_down_button: Button
var _step_detach_button: Button
var _step_remove_button: Button

func _ready() -> void:
	if inspect_code_button:
		BG.set_signal(inspect_code_button.pressed, _on_inspect_code_pressed, true)
	breakpoint_button.toggled.connect(_on_debug_flag_toggled.bind(&"breakpoint"))
	mute_button.toggled.connect(_on_debug_flag_toggled.bind(&"mute"))
	free_from_frame_button.pressed.connect(_on_free_from_frame_pressed)
	_build_step_action_buttons()
	_build_decorator_section()
	clear()

func _exit_tree() -> void:
	_disconnect_current_node()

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
	BG.set_signal(node.conditions_changed, _on_node_structure_changed, true, CONNECT_DEFERRED)
	BG.set_signal(node.changed, _refresh_action_buttons, true)
	BG.set_signal(node.decorator_changed, _refresh_decorator, true, CONNECT_DEFERRED)
	_parent_graph = node.get_graph()
	if _parent_graph != null:
		BG.set_signal(_parent_graph.changed, _on_parent_graph_changed, true, CONNECT_DEFERRED)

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
	
	_refresh_next_label()
	
	var has_display_info : bool = const_map.has("DISPLAY_INFO")
	info_caption_container.visible = has_display_info
	info_label.visible = has_display_info
	if has_display_info:
		info_label.text = const_map["DISPLAY_INFO"]

	_refresh_properties(true)
	_refresh_conditions()
	_refresh_decorator()

## Refreshes action buttons (Breakpoint, Mute, Free from Frame), successors, and condition targets after graph edits.
func refresh_graph_state() -> void:
	if _current_node == null:
		return
	_refresh_action_buttons()
	_refresh_next_label()
	_refresh_conditions()

func _refresh_next_label() -> void:
	if _current_node == null:
		return
	if not _current_node._next_ref.is_empty():
		next_label.text = "Next(s): %s" % ", ".join(_current_node._next_ref)
	else:
		next_label.text = "This node has no successors"

func _refresh_action_buttons() -> void:
	if _current_node == null:
		node_actions_container.visible = false
		return
	breakpoint_button.visible = _current_node.breakpointable
	breakpoint_button.set_pressed_no_signal(_current_node.breakpoint_enabled)
	mute_button.visible = _current_node.mutable
	mute_button.set_pressed_no_signal(_current_node.mute_enabled)
	var step_owner : Dictionary = graph_edit.find_step_owner(_current_node) if graph_edit != null else {}
	var in_block : bool = not step_owner.is_empty()
	var is_framed : bool = not in_block and graph_edit != null and graph_edit.get_element_frame(_current_node.resource_name) != null
	free_from_frame_button.visible = is_framed
	if _step_up_button != null:
		_step_up_button.visible = in_block
		_step_down_button.visible = in_block
		_step_detach_button.visible = in_block
		_step_remove_button.visible = in_block
		if in_block:
			var idx : int = int(step_owner["index"])
			var count : int = int(step_owner["count"])
			_step_up_button.disabled = idx <= 0
			_step_down_button.disabled = idx >= count - 1
	node_actions_container.visible = breakpoint_button.visible or mute_button.visible or free_from_frame_button.visible or in_block

func _build_step_action_buttons() -> void:
	_step_up_button = _make_step_button("↑", "Move Step Up", func(): _run_step_action(&"up"))
	_step_down_button = _make_step_button("↓", "Move Step Down", func(): _run_step_action(&"down"))
	_step_detach_button = _make_step_button("Detach", "Detach Step into Standalone Node", func(): _run_step_action(&"detach"))
	_step_remove_button = _make_step_button("Remove", "Remove Step from Sequence Block", func(): _run_step_action(&"remove"))

func _make_step_button(text: String, tip: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.tooltip_text = tip
	btn.visible = false
	btn.pressed.connect(cb)
	node_actions_container.add_child(btn)
	return btn

func _run_step_action(action: StringName) -> void:
	if _current_node == null or graph_edit == null:
		return
	var info : Dictionary = graph_edit.find_step_owner(_current_node)
	if info.is_empty():
		return
	var blk_name : StringName = info["block_name"]
	var idx : int = int(info["index"])
	match action:
		&"up":
			BehaviorGraphSequenceBlock.reorder_step(graph_edit, blk_name, idx, idx - 1)
		&"down":
			BehaviorGraphSequenceBlock.reorder_step(graph_edit, blk_name, idx, idx + 1)
		&"detach":
			var blk_gn := graph_edit.get_node_or_null(NodePath(blk_name)) as GraphElement
			var pos : Vector2 = (blk_gn.position_offset + Vector2(blk_gn.size.x + 40.0, 0.0)) if blk_gn != null else Vector2.ZERO
			BehaviorGraphSequenceBlock.detach_step(graph_edit, blk_name, idx, pos)
		&"remove":
			BehaviorGraphSequenceBlock.remove_step(graph_edit, blk_name, idx)
	_refresh_action_buttons()

func _on_debug_flag_toggled(pressed: bool, flag: StringName) -> void:
	if _current_node == null or graph_edit == null:
		return
	graph_edit.set_nodes_debug_flag([_current_node], flag, pressed)
	_refresh_action_buttons()

func _on_free_from_frame_pressed() -> void:
	if _current_node == null or graph_edit == null:
		return
	graph_edit.detach_node_from_frame(_current_node.resource_name)
	_refresh_action_buttons()

## Resets the panel to its "nothing selected" state.
func clear() -> void:
	_disconnect_current_node()
	BG.clear_children(properties_container)
	BG.clear_children(conditions_container)
	if _decorator_section != null:
		_decorator_section.hide()
	instruction_label.text = ""
	title_label.text = ""
	category_label.text=""
	info_label.text = ""
	info_label.remove_theme_color_override("font_color")
	scroll.hide()
	empty_label.text = no_node_text
	empty_label.show()

## Disconnects [member _current_node] and [member _parent_graph] signals, if connected.
func _disconnect_current_node() -> void:
	if _current_node != null:
		BG.set_signal(_current_node.conditions_changed, _on_node_structure_changed, false)
		BG.set_signal(_current_node.changed, _refresh_action_buttons, false)
		BG.set_signal(_current_node.decorator_changed, _refresh_decorator, false)
	if _parent_graph != null:
		BG.set_signal(_parent_graph.changed, _on_parent_graph_changed, false)
	_current_node = null
	_parent_graph = null
	_property_signature.clear()
	_skip_next_decorator_refresh = false

func _on_node_structure_changed() -> void:
	if _current_node == null:
		return
	_refresh_properties(false)
	_refresh_conditions()

func _on_parent_graph_changed() -> void:
	if _current_node == null or _parent_graph == null:
		return
	_blackboard = _parent_graph.blackboard
	_refresh_properties(false)
	if String(_current_node.decorator.get("type", "none")) == "condition":
		_refresh_decorator()

func _refresh_properties(force: bool) -> void:
	if _current_node == null:
		return
	var props : Array[Dictionary] = _current_node.get_behavior_property_list()
	var sig : Array = []
	for p in props:
		sig.append([p["name"], p["type"]])
	if not force and sig == _property_signature:
		return
	_property_signature = sig
	BG.clear_children(properties_container)
	var has_properties : bool = not props.is_empty()
	properties_caption_container.visible = has_properties
	properties_container.visible = has_properties
	for p in props:
		_add_property_row(_current_node, p)

## Rebuilds [member _conditions_container] from [member _current_node]'s [member BehaviorNode.conditions].
func _refresh_conditions() -> void:
	BG.clear_children(conditions_container)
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
	name_label.text = String(property["name"]).trim_prefix("param/")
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

func _build_decorator_section() -> void:
	_decorator_section = VBoxContainer.new()
	_decorator_section.add_theme_constant_override("separation", 4)
	var header := HBoxContainer.new()
	var caption := Label.new()
	caption.text = "DECORATOR"
	caption.label_settings = properties_caption_container.get_child(0).label_settings
	var sep := HSeparator.new()
	sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(caption)
	header.add_child(sep)
	_decorator_section.add_child(header)

	_decorator_type_option = OptionButton.new()
	for lbl in DECORATOR_LABELS:
		_decorator_type_option.add_item(lbl)
	_decorator_type_option.item_selected.connect(_on_decorator_type_selected)
	_decorator_section.add_child(_decorator_type_option)

	_decorator_fields = VBoxContainer.new()
	_decorator_fields.add_theme_constant_override("separation", 4)
	_decorator_section.add_child(_decorator_fields)
	content.add_child(_decorator_section)

func _commit_decorator(next_dec: Dictionary, skip_refresh: bool = false) -> void:
	if _current_node == null:
		return
	var before : Dictionary = _current_node.decorator.duplicate(true)
	if before == next_dec:
		return
	_skip_next_decorator_refresh = skip_refresh
	var target : BehaviorNode = _current_node
	target.apply_decorator_snapshot(next_dec)
	if graph_edit != null:
		graph_edit._commit_undo(
			"Edit Decorator",
			[[&"_invoke_on_node", target, &"apply_decorator_snapshot", [next_dec.duplicate(true)]]],
			[[&"_invoke_on_node", target, &"apply_decorator_snapshot", [before]]]
		)

func _on_decorator_type_selected(idx: int) -> void:
	if _current_node == null:
		return
	var dec_type : String = DECORATOR_TYPES[idx]
	var fresh : Dictionary = {"type": dec_type}
	fresh.merge(BehaviorNode.DECORATOR_DEFAULTS.get(dec_type, {}), true)
	_commit_decorator(fresh)

func _set_decorator_field_undoable(field: String, value: Variant) -> void:
	if _current_node == null:
		return
	var next_dec : Dictionary = _current_node.decorator.duplicate(true)
	next_dec[field] = value
	_commit_decorator(next_dec, field != "variant")

func _refresh_decorator() -> void:
	if _skip_next_decorator_refresh:
		_skip_next_decorator_refresh = false
		return
	if _decorator_section == null:
		return
	if _current_node == null or not _current_node.supports_decorator():
		_decorator_section.hide()
		return
	_decorator_section.show()
	var dec : Dictionary = _current_node.decorator
	var dec_type : String = String(dec.get("type", "none"))
	_decorator_type_option.select(maxi(0, DECORATOR_TYPES.find(dec_type)))
	BG.clear_children(_decorator_fields)

	match dec_type:
		"force":
			_add_dec_option("Result", "variant", ["Success", "Failure"], int(dec.get("variant", 0)))
		"repeater":
			var variant : int = int(dec.get("variant", 0))
			_add_dec_option("Mode", "variant", ["Times", "Until Success", "Until Failure"], variant)
			if variant == 0:
				_add_dec_spin("Count (0=inf)", "count", float(dec.get("count", 3)), true)
			else:
				_add_dec_spin("Timeout (s)", "timeout", float(dec.get("timeout", 0.0)), false)
			_add_dec_spin("Delay (s)", "between_delay", float(dec.get("between_delay", 0.0)), false)
		"time_limit":
			_add_dec_spin("Seconds", "seconds", float(dec.get("seconds", 5.0)), false)
			_add_dec_option("On Timeout", "on_timeout", ["Abort", "Let Run"], int(dec.get("on_timeout", 0)))
		"cooldown":
			_add_dec_spin("Seconds", "seconds", float(dec.get("seconds", 2.0)), false)
			_add_dec_option("Mode", "cooldown_mode", ["Always", "On Success"], int(dec.get("cooldown_mode", 0)))
		"delay":
			_add_dec_spin("Seconds", "seconds", float(dec.get("seconds", 1.0)), false)
			_add_dec_option("Mode", "delay_mode", ["Before", "After"], int(dec.get("delay_mode", 0)))
		"condition":
			var keys : PackedStringArray = ["(none)"]
			for v in _blackboard:
				if v != null and typeof(v.value) == TYPE_BOOL and v.name != &"":
					keys.append(String(v.name))
			var cur_key : String = String(dec.get("blackboard_key", &""))
			var sel : int = maxi(0, keys.find(cur_key))
			var opt := OptionButton.new()
			for k in keys:
				opt.add_item(k)
			opt.select(sel)
			opt.item_selected.connect(func(i: int): _set_decorator_field_undoable("blackboard_key", &"" if i == 0 else StringName(keys[i])))
			_add_dec_row("Variable", opt)
			_add_dec_option("Expected", "condition_expected", ["True", "False"], int(dec.get("condition_expected", 0)))

func _add_dec_row(label_text: String, ctrl: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	row.add_child(ctrl)
	_decorator_fields.add_child(row)

func _add_dec_spin(label_text: String, field: String, value: float, is_int: bool) -> void:
	var spin := SpinBox.new()
	spin.min_value = 0.0
	spin.max_value = 9999.0
	spin.step = 1.0 if is_int else 0.1
	spin.allow_greater = true
	spin.rounded = is_int
	spin.value = value
	spin.value_changed.connect(func(v: float): _set_decorator_field_undoable(field, int(v) if is_int else v))
	_add_dec_row(label_text, spin)

func _add_dec_option(label_text: String, field: String, items: PackedStringArray, selected_idx: int) -> void:
	var opt := OptionButton.new()
	for item in items:
		opt.add_item(item)
	opt.select(clampi(selected_idx, 0, maxi(0, items.size() - 1)))
	opt.item_selected.connect(func(i: int): _set_decorator_field_undoable(field, i))
	_add_dec_row(label_text, opt)
