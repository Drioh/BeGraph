@tool
## Visual [GraphNode] used by [BehaviorGraphDebugView] to render one [BehaviorNode]'s live debugging state.[br]
## Unlike the rest of [BehaviorGraphDebugView] (which builds its [GraphNode]s entirely in code, since it also has to run outside the editor for the in-game debug overlay), this node is defined in its own scene ([code]BehaviorGraphDebugNode.tscn[/code]) so its look can be tweaked directly in the editor; only the parts that depend on how many conditions/properties a node has (condition rows, property rows) are still built at runtime, from the [param info] dictionary passed to [method setup].[br]
## Shows the node's category/status (as before) plus its instruction text, its breakpoint/mute flags, a summary of its active decorator (if any) and, toggled via [member properties_toggle], a read-only list of its behavior properties - each row showing its current value and, via a link icon, whether that value is fixed or comes from the graph's blackboard.
class_name BehaviorGraphDebugNode
extends GraphNode

## Icon shown on a property row when its value is bound to a blackboard entry (reuses the same icon [BehaviorGraphNodeVariableEditor] uses for its link button).
const LINKED_ICON: Texture2D = preload("res://addons/BeGraph/Icons/link_icon.svg")

## Row containing [member subtitle_label] and [member instruction_label]. Occupies slot row 0, alongside this node's input/output slot - kept as a single child so condition rows (added dynamically in [method setup]) keep starting at row 2, matching [BehaviorGraphEdit]'s port numbering.
@onready var main_row: VBoxContainer = %MainRow
## Category/display name text.
@onready var subtitle_label: Label = %Subtitle
## The node's raw instruction text (with [code]{placeholder}[/code] tokens as authored, not resolved).
@onready var instruction_label: Label = %InstructionLabel

## Row holding [member breakpoint_label]/[member mute_label]; hidden state badges shown next to the subtitle.
@onready var flags_row: HBoxContainer = %FlagsRow
## Shown when the node's [member BehaviorNode.breakpoint_enabled] is true.
@onready var breakpoint_label: Label = %BreakpointLabel
## Shown when the node's [member BehaviorNode.mute_enabled] is true.
@onready var mute_label: Label = %MuteLabel
## Short human-readable summary of the node's active decorator (see [member BehaviorNode.decorator]); hidden when the decorator is "none".
@onready var decorator_label: Label = %DecoratorLabel

## Row containing [member status_label] and [member properties_toggle]. Occupies slot row 1, for the same reason as [member main_row].
@onready var status_row: HBoxContainer = %StatusRow
## Live status text ("idle"/"SUCCESS"/"FAILURE"/"RUNNING"), refreshed by [BehaviorGraphDebugView].
@onready var status_label: Label = %StatusLabel
## Shows/hides [member properties_container]. Hidden entirely when the node has no behavior properties.
@onready var properties_toggle: Button
@onready var properties_tree: Tree = %PropertiesTree

var _allows_multiple_outputs: bool = false
var _has_conditions: bool = false
var category: String = ""
var condition_count: int = 0
var condition_texts: PackedStringArray = PackedStringArray()
var idle_color: Color = Color(0.5, 0.5, 0.5)
var _step_dots: Array[ColorRect] = []
var _condition_slots: Array[Control] = []

func _ready() -> void:
	properties_toggle = Button.new()
	properties_toggle.toggle_mode=true
	properties_toggle.flat=true
	properties_toggle.icon=load("res://addons/BeGraph/Icons/info_icon.svg")
	get_titlebar_hbox().add_child(properties_toggle)
	properties_toggle.toggled.connect(func(pressed: bool): 
		properties_tree.visible = pressed
		reset_size.call_deferred()
		)
	resized.connect(_on_resized, CONNECT_DEFERRED)

func _on_resized() -> void:
	var parent_graph := get_parent() as GraphEdit
	if parent_graph != null:
		BehaviorGraphLayout.redraw_graph(parent_graph)

func is_multi_output_port(left: bool) -> bool:
	return not left and _allows_multiple_outputs and not _has_conditions

func _draw_port(slot_index: int, pos: Vector2i, left: bool, color: Color) -> void:
	var parent_graph := get_parent() as BehaviorGraphDebugGraph
	var orientation : int = parent_graph.get_orientation() if parent_graph != null else BehaviorGraphLayout.get_orientation()
	BehaviorGraphLayout.draw_port(self, slot_index, pos, left, color, is_multi_output_port(left), orientation)

## Configures every part of this node from [param info] (the same dictionary shape built by [method BehaviorGraphDebugView._info_from_node] / sent by [method BehaviorGraphDebugBridge._send_graph_structure]): title, subtitle, instruction, breakpoint/mute flags, decorator summary, input/output/condition slots, sequence block steps, and the (initially hidden) properties list.
func setup(info: Dictionary) -> void:
	name = info["name"]
	title = info["name"]
	var sub_text : String = String(info.get("display_name", info.get("category", "")))
	if bool(info.get("is_sequence_block", false)):
		var tags : PackedStringArray = PackedStringArray()
		if bool(info.get("memory", false)):
			tags.append("MEM")
		if not bool(info.get("stop_on_failure", true)):
			tags.append("CONT")
		if not tags.is_empty():
			sub_text += " [%s]" % ", ".join(tags)
	subtitle_label.text = sub_text

	var instruction: String = info.get("instruction", "")
	instruction_label.visible = instruction != ""
	instruction_label.text = instruction

	breakpoint_label.visible = info.get("breakpoint_enabled", false)
	mute_label.visible = info.get("mute_enabled", false)
	_set_decorator_info(info.get("decorator", {}))

	set_slot_enabled_left(0, info.get("input", false))
	var conditions: Array = info.get("conditions", [])
	category = String(info.get("category", ""))
	condition_count = conditions.size()
	condition_texts.clear()
	_condition_slots.clear()
	_allows_multiple_outputs = bool(info.get("allows_multiple_outputs", false))
	_has_conditions = not conditions.is_empty()
	set_slot_enabled_right(0, info.get("output", false) and conditions.is_empty())

	# Conditions must be added directly after row 1 (status_row) - pull properties_tree
	# out first so it doesn't shift their slot indices, then re-append it last.
	var slot_h : float = _condition_slot_height()
	remove_child(properties_tree)
	for cond_text in conditions:
		condition_texts.append(String(cond_text))
		var slot := Control.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.custom_minimum_size = Vector2(0.0, slot_h)
		add_child(slot)
		set_slot_enabled_right(get_child_count() - 1, true)
		_condition_slots.append(slot)
	add_child(properties_tree)

	var properties: Array = info.get("behavior_properties", [])
	properties_toggle.visible = not properties.is_empty()
	_build_properties(properties)
	if bool(info.get("is_sequence_block", false)):
		_build_sequence_steps(info.get("steps", []))

func _condition_slot_height() -> float:
	var parent_graph := get_parent() as BehaviorGraphDebugGraph
	var ori : int = parent_graph.get_orientation() if parent_graph != null else BehaviorGraphLayout.get_orientation()
	return 20.0 if ori == BehaviorGraphLayout.Orientation.HORIZONTAL else 0.0

func refresh_condition_slot_heights() -> void:
	if _condition_slots.is_empty():
		return
	var slot_h : float = _condition_slot_height()
	for slot in _condition_slots:
		if is_instance_valid(slot):
			slot.custom_minimum_size.y = slot_h
	reset_size.call_deferred()

func _build_sequence_steps(steps_info: Array) -> void:
	_step_dots.clear()
	if steps_info.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	main_row.add_child(box)
	for i in steps_info.size():
		var s : Dictionary = steps_info[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		if bool(s.get("mute_enabled", false)):
			row.modulate.a = 0.45
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(8.0, 8.0)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.color = Color(0.45, 0.45, 0.45, 0.8)
		row.add_child(dot)
		_step_dots.append(dot)
		var lbl := Label.new()
		var text : String = String(s.get("instruction", ""))
		if text.is_empty():
			text = String(s.get("display_name", s.get("name", "")))
		var prefix : String = "#%d " % (i + 1)
		if bool(s.get("breakpoint_enabled", false)):
			prefix += "[BP] "
		lbl.text = prefix + text
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.clip_text = true
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var dec_summary : String = BG.format_decorator_summary(s.get("decorator", {}))
		if not dec_summary.is_empty():
			lbl.tooltip_text = dec_summary
		row.add_child(lbl)
		box.add_child(row)
	reset_size.call_deferred()

## Updates the per-step live status dots for a [BehaviorSequenceBlock].
func update_step_statuses(step_statuses: Array, status_colors: Dictionary, idle: Color, freshness: float) -> void:
	var n : int = mini(_step_dots.size(), step_statuses.size())
	for i in n:
		var st : int = int(step_statuses[i])
		var target : Color = status_colors.get(st, idle)
		_step_dots[i].color = idle.lerp(target, freshness) if st != -1 else Color(0.45, 0.45, 0.45, 0.8)

## Shows a short human-readable summary of [param decorator] in [member decorator_label], or hides it when no decorator is active.
func _set_decorator_info(decorator: Dictionary) -> void:
	var text : String = BG.format_decorator_summary(decorator)
	decorator_label.visible = text != ""
	decorator_label.text = text
	decorator_label.tooltip_text = text
	reset_size.call_deferred()

## Rebuilds [member properties_container] from scratch using [param properties] (an Array of [code]{"name","value","blackboard_key"}[/code] dictionaries).
func _build_properties(properties: Array) -> void:
	BG.setup_blackboard_panel(properties_tree, null, null, "Key")
	properties_tree.hide()
	for property in properties:
		_add_property_row(property)
	
## Appends one row for [param property] to [member properties_tree]: a link icon (when bound to a blackboard entry), its name, and its current value.
func _add_property_row(property: Dictionary) -> void:
	var item : TreeItem = properties_tree.create_item(properties_tree.get_root())
	item.set_text(0, property["name"])
	if Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		var theme := Engine.get_singleton(&"EditorInterface").call(&"get_editor_theme") as Theme
		if theme != null:
			item.set_icon(0, theme.get_icon(type_string(property["type"]), "EditorIcons"))
	_write_property_value(item, property)
	reset_size.call_deferred()

func _write_property_value(item: TreeItem, property: Dictionary) -> void:
	var bb_key : String = String(property.get("blackboard_key", ""))
	if bb_key != "":
		item.set_text(1, bb_key)
		item.set_tooltip_text(1, "Bound to blackboard variable \"%s\"\nCurrent value: %s" % [bb_key, str(property.get("value"))])
		item.set_icon(1, LINKED_ICON)
	else:
		item.set_text(1, str(property.get("value")))
		item.set_tooltip_text(1, "")
		item.set_icon(1, null)

## Sets [member status_label]'s text (color is handled separately by [BehaviorGraphDebugView], via this node's slot colors).
func update_status_text(text: String) -> void:
	status_label.text = text

## Refreshes only the displayed values (not the link icon/name) of an already-built properties list, in the same order [method setup] built them in.
func update_property_values(properties: Array) -> void:
	var root := properties_tree.get_root()
	if root == null:
		return
	var item : TreeItem = root.get_child(0) if root.get_child_count() > 0 else null
	for i in properties.size():
		if item == null:
			break
		_write_property_value(item, properties[i])
		item = item.get_next()
