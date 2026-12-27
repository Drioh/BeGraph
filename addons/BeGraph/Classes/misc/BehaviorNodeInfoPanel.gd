@tool
## Populates the info panel with everything about the currently selected [BehaviorNode]: its instruction, an extended description read from [member BehaviorNode.info], its input/output/ multiple-outputs flags, its conditions (with their linked successor, if any), and one inline editor per behavior property. Each property editor is an actual [BehaviorGraphNodeVariableEditor] — the same control used inside the graph nodes — so editing here updates the node exactly like editing on the graph, and blackboard variables can be dragged onto it the same way.[br] The visual layout/style lives entirely in [code]BehaviorNodeInfoPanel.tscn[/code] (unique-named nodes); this script only reads those references and writes data into them.
class_name BehaviorNodeInfoPanel
extends PanelContainer

## Scene reused for each property row's inline editor (same one [BehaviorGraphNode] uses).
const BEHAVIOR_GRAPH_NODE_VARIABLE = preload("uid://bup4fdlymdgmo")
const DECORATOR_TYPES : PackedStringArray = ["none", "inverter", "force", "repeater", "time_limit", "cooldown", "delay", "condition"]
const EXPANDED_MIN_SIZE := Vector2(260.0, 180.0)
const COLLAPSED_MIN_SIZE := Vector2(180.0, 0.0)
const DEFAULT_EXPANDED_SIZE := Vector2(360.0, 440.0)

## Text shown when nothing is selected.
var no_node_text: String = "No node selected."
## Suffix shown on a condition row whose successor slot isn't connected.
var not_connected_text: String = "(not connected)"

## Set once by BeGraphDock right after instancing this panel, so inline property editors built
## here (exactly like BehaviorGraphNode's own) can record undo/redo for property edits and
## blackboard (un)links in the same graph history.
var graph_edit : BehaviorGraphEdit = null

@onready var drag_bar: HBoxContainer = %DragBar
@onready var close_button: Button = %CloseButton
@onready var resize_handle: Control = %ResizeHandle
@onready var empty_label: Label = %EmptyLabel
@onready var scroll: ScrollContainer = %ScrollContainer
@onready var info_label: RichTextLabel = %InfoLabel
@onready var properties_container: VBoxContainer = %PropertiesContainer

@onready var title_label: Label = %TitleLabel
@onready var category_button: Button = %CategoryButton
@onready var node_actions_container: HBoxContainer = %NodeActionsContainer
@onready var breakpoint_button: Button = %BreakpointButton
@onready var mute_button: Button = %MuteButton
@onready var free_from_frame_button: Button = %FreeFromFrameButton

@onready var decorator_section: VBoxContainer = %DecoratorSection
@onready var decorator_type_option: OptionButton = %DecoratorTypeOption
@onready var decorator_fields: VBoxContainer = %DecoratorFields
@onready var force_variant_option: OptionButton = %ForceVariantOption
@onready var repeater_variant_option: OptionButton = %RepeaterVariantOption
@onready var repeater_count_row: HBoxContainer = %RepeaterCountRow
@onready var repeater_count_spin: SpinBox = %RepeaterCountSpin
@onready var repeater_timeout_row: HBoxContainer = %RepeaterTimeoutRow
@onready var repeater_timeout_spin: SpinBox = %RepeaterTimeoutSpin
@onready var repeater_delay_spin: SpinBox = %RepeaterDelaySpin
@onready var time_limit_seconds_spin: SpinBox = %TimeLimitSecondsSpin
@onready var time_limit_on_timeout_option: OptionButton = %TimeLimitOnTimeoutOption
@onready var cooldown_seconds_spin: SpinBox = %CooldownSecondsSpin
@onready var cooldown_mode_option: OptionButton = %CooldownModeOption
@onready var delay_seconds_spin: SpinBox = %DelaySecondsSpin
@onready var delay_mode_option: OptionButton = %DelayModeOption
@onready var condition_key_option: OptionButton = %ConditionKeyOption
@onready var condition_expected_option: OptionButton = %ConditionExpectedOption

## Blackboard of the currently loaded graph, forwarded to every property editor.
var _blackboard: Array[BlackboardVariable] = []
## The [BehaviorNode] currently displayed, kept only to manage its signal connections.
var _current_node: BehaviorNode = null
var _parent_graph: BehaviorGraph = null
var _property_signature: Array = []
var _step_up_button: Button
var _step_down_button: Button
var _step_detach_button: Button
var _step_remove_button: Button
var _expanded: bool = false
var _expanded_size: Vector2 = DEFAULT_EXPANDED_SIZE
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO
var _resizing: bool = false
var _resize_start_mouse: Vector2 = Vector2.ZERO
var _resize_start_size: Vector2 = Vector2.ZERO
var _positioned: bool = false

func _ready() -> void:
	category_button.pressed.connect(_on_inspect_code_pressed)
	breakpoint_button.toggled.connect(_on_debug_flag_toggled.bind(&"breakpoint"))
	mute_button.toggled.connect(_on_debug_flag_toggled.bind(&"mute"))
	free_from_frame_button.pressed.connect(_on_free_from_frame_pressed)
	close_button.toggled.connect(set_expanded)
	drag_bar.gui_input.connect(_on_drag_bar_input)
	resize_handle.gui_input.connect(_on_resize_handle_input)
	resize_handle.draw.connect(_on_draw_resize_handle)
	visibility_changed.connect(_on_visibility_changed)
	var parent_ctrl := get_parent_control()
	if parent_ctrl != null:
		BG.set_signal(parent_ctrl.resized, _place_or_clamp, true)
	_connect_decorator_controls()
	_build_step_action_buttons()
	clear()
	set_expanded(false)

func _exit_tree() -> void:
	var parent_ctrl := get_parent_control()
	if parent_ctrl != null:
		BG.set_signal(parent_ctrl.resized, _place_or_clamp, false)
	_disconnect_current_node()

func toggle_expanded() -> void:
	set_expanded(not _expanded)

func set_expanded(expanded: bool) -> void:
	if _expanded and not expanded:
		_expanded_size = size
	_expanded = expanded
	close_button.set_pressed_no_signal(expanded)
	resize_handle.visible = expanded
	_sync_body_visibility()
	var right_edge : float = position.x + size.x
	if expanded:
		custom_minimum_size = EXPANDED_MIN_SIZE
		size = _expanded_size
		close_button.offset_transform_scale.y = -1.35
	else:
		custom_minimum_size = COLLAPSED_MIN_SIZE
		size = Vector2(COLLAPSED_MIN_SIZE.x, get_combined_minimum_size().y)
		close_button.offset_transform_scale.y = 1.35
	if _positioned:
		position.x = right_edge - size.x
	_clamp_to_parent()

func _sync_body_visibility() -> void:
	scroll.visible = _expanded and _current_node != null
	empty_label.visible = _expanded and _current_node == null

func _on_visibility_changed() -> void:
	if not visible:
		_dragging = false
		_resizing = false
		return
	_place_or_clamp()

func _place_or_clamp() -> void:
	var parent_ctrl := get_parent_control()
	if parent_ctrl == null or parent_ctrl.size.x <= 0.0 or parent_ctrl.size.y <= 0.0:
		return
	if not _positioned:
		if _expanded:
			size = Vector2(minf(_expanded_size.x, parent_ctrl.size.x - 24.0), minf(_expanded_size.y, parent_ctrl.size.y - 24.0))
		position = Vector2(parent_ctrl.size.x - size.x - 12.0, 12.0)
		_positioned = true
	_clamp_to_parent()

func _on_drag_bar_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if _dragging:
			_drag_offset = get_global_mouse_position() - global_position
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		global_position = get_global_mouse_position() - _drag_offset
		_clamp_to_parent()
		accept_event()

func _on_resize_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_resizing = event.pressed
		if _resizing:
			_resize_start_mouse = get_global_mouse_position()
			_resize_start_size = size
		accept_event()
	elif event is InputEventMouseMotion and _resizing:
		size = _resize_start_size + (get_global_mouse_position() - _resize_start_mouse)
		_clamp_to_parent()
		_expanded_size = size
		accept_event()

func _on_draw_resize_handle() -> void:
	var s : Vector2 = resize_handle.size
	var col := Color(0.65, 0.68, 0.74, 0.55)
	resize_handle.draw_line(Vector2(s.x - 10.0, s.y - 2.0), Vector2(s.x - 2.0, s.y - 10.0), col, 1.5, true)
	resize_handle.draw_line(Vector2(s.x - 5.0, s.y - 2.0), Vector2(s.x - 2.0, s.y - 5.0), col, 1.5, true)

func _clamp_to_parent() -> void:
	var parent_ctrl := get_parent_control()
	if parent_ctrl == null or parent_ctrl.size.x <= 0.0 or parent_ctrl.size.y <= 0.0:
		return
	var min_sz : Vector2 = custom_minimum_size
	var max_sz : Vector2 = parent_ctrl.size
	size = Vector2(clampf(size.x, minf(min_sz.x, max_sz.x), max_sz.x), clampf(size.y, minf(min_sz.y, max_sz.y), max_sz.y))
	position = Vector2(clampf(position.x, 0.0, maxf(0.0, max_sz.x - size.x)), clampf(position.y, 0.0, maxf(0.0, max_sz.y - size.y)))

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

	_sync_body_visibility()
	_refresh_action_buttons()
	
	var const_map = node.get_script().get_script_constant_map()
	title_label.text = "%s (%s)"%[const_map["DISPLAY_NAME"],node.resource_name] if const_map.has("DISPLAY_NAME") else node.resource_name
	
	category_button.text = node.node_category
	
	var has_display_info : bool = const_map.has("DISPLAY_INFO")
	info_label.visible = has_display_info
	if has_display_info:
		info_label.text = const_map["DISPLAY_INFO"]

	_refresh_properties(true)
	_refresh_decorator()

## Refreshes action buttons (Breakpoint, Mute, Free from Frame), successors, and condition targets after graph edits.
func refresh_graph_state() -> void:
	if _current_node == null:
		return
	_refresh_action_buttons()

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
	decorator_section.hide()
	title_label.text = ""
	category_button.text = ""
	info_label.text = ""
	info_label.remove_theme_color_override("font_color")
	empty_label.text = no_node_text
	_sync_body_visibility()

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

func _on_node_structure_changed() -> void:
	if _current_node == null:
		return
	_refresh_properties(false)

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
	properties_container.visible = has_properties
	for p in props:
		_add_property_row(_current_node, p)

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

func _connect_decorator_controls() -> void:
	decorator_type_option.item_selected.connect(_on_decorator_type_selected)
	force_variant_option.item_selected.connect(_set_decorator_field_undoable.bind("variant"))
	repeater_variant_option.item_selected.connect(_set_decorator_field_undoable.bind("variant"))
	repeater_count_spin.value_changed.connect(func(v: float): _set_decorator_field_undoable(int(v), "count"))
	repeater_timeout_spin.value_changed.connect(_set_decorator_field_undoable.bind("timeout"))
	repeater_delay_spin.value_changed.connect(_set_decorator_field_undoable.bind("between_delay"))
	time_limit_seconds_spin.value_changed.connect(_set_decorator_field_undoable.bind("seconds"))
	time_limit_on_timeout_option.item_selected.connect(_set_decorator_field_undoable.bind("on_timeout"))
	cooldown_seconds_spin.value_changed.connect(_set_decorator_field_undoable.bind("seconds"))
	cooldown_mode_option.item_selected.connect(_set_decorator_field_undoable.bind("cooldown_mode"))
	delay_seconds_spin.value_changed.connect(_set_decorator_field_undoable.bind("seconds"))
	delay_mode_option.item_selected.connect(_set_decorator_field_undoable.bind("delay_mode"))
	condition_key_option.item_selected.connect(_on_condition_key_selected)
	condition_expected_option.item_selected.connect(_set_decorator_field_undoable.bind("condition_expected"))

func _commit_decorator(next_dec: Dictionary) -> void:
	if _current_node == null:
		return
	var before : Dictionary = _current_node.decorator.duplicate(true)
	if before == next_dec:
		return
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

func _on_condition_key_selected(idx: int) -> void:
	_set_decorator_field_undoable(&"" if idx <= 0 else StringName(condition_key_option.get_item_text(idx)), "blackboard_key")

func _set_decorator_field_undoable(value: Variant, field: String) -> void:
	if _current_node == null:
		return
	var next_dec : Dictionary = _current_node.decorator.duplicate(true)
	next_dec[field] = value
	_commit_decorator(next_dec)

func _sync_spin(spin: SpinBox, val: float) -> void:
	if not is_equal_approx(spin.value, val):
		spin.set_value_no_signal(val)

func _refresh_decorator() -> void:
	if _current_node == null or not _current_node.supports_decorator():
		decorator_section.hide()
		return
	decorator_section.show()
	var dec : Dictionary = _current_node.decorator
	var dec_type : String = String(dec.get("type", "none"))
	decorator_type_option.select(maxi(0, DECORATOR_TYPES.find(dec_type)))
	for child in decorator_fields.get_children():
		child.visible = child.name.to_snake_case() == dec_type + "_fields"

	match dec_type:
		"force":
			force_variant_option.select(clampi(int(dec.get("variant", 0)), 0, force_variant_option.item_count - 1))
		"repeater":
			var variant : int = clampi(int(dec.get("variant", 0)), 0, repeater_variant_option.item_count - 1)
			repeater_variant_option.select(variant)
			repeater_count_row.visible = variant == 0
			repeater_timeout_row.visible = variant != 0
			_sync_spin(repeater_count_spin, float(dec.get("count", 3)))
			_sync_spin(repeater_timeout_spin, float(dec.get("timeout", 0.0)))
			_sync_spin(repeater_delay_spin, float(dec.get("between_delay", 0.0)))
		"time_limit":
			_sync_spin(time_limit_seconds_spin, float(dec.get("seconds", 5.0)))
			time_limit_on_timeout_option.select(clampi(int(dec.get("on_timeout", 0)), 0, time_limit_on_timeout_option.item_count - 1))
		"cooldown":
			_sync_spin(cooldown_seconds_spin, float(dec.get("seconds", 2.0)))
			cooldown_mode_option.select(clampi(int(dec.get("cooldown_mode", 0)), 0, cooldown_mode_option.item_count - 1))
		"delay":
			_sync_spin(delay_seconds_spin, float(dec.get("seconds", 1.0)))
			delay_mode_option.select(clampi(int(dec.get("delay_mode", 0)), 0, delay_mode_option.item_count - 1))
		"condition":
			condition_key_option.clear()
			condition_key_option.add_item("(none)")
			var cur_key : String = String(dec.get("blackboard_key", &""))
			var sel : int = 0
			for v in _blackboard:
				if v != null and typeof(v.value) == TYPE_BOOL and v.name != &"":
					var key_name : String = String(v.name)
					condition_key_option.add_item(key_name)
					if key_name == cur_key:
						sel = condition_key_option.item_count - 1
			condition_key_option.select(sel)
			condition_expected_option.select(clampi(int(dec.get("condition_expected", 0)), 0, condition_expected_option.item_count - 1))
