@tool
## Base class for every visual [GraphNode] used by [BehaviorGraphEdit]: [BehaviorGraphNode] (generic rendering), [BehaviorGraphComment] and [BehaviorGraphAccessPoint] (dedicated scenes) all extend this class.[br]
## Contains the parts common to every node type: reference to the [BehaviorNode], title/position sync, edit/delete buttons in the titlebar, category color application.
class_name BehaviorGraphNodeBase
extends GraphNode

const BREAKPOINT_COLOR := Color(1.0, 0.25, 0.25, 1.0)
const MUTE_ALPHA := 0.45

## The owning [BehaviorGraphEdit].
@export var graph_edit: BehaviorGraphEdit

## The [BehaviorNode] represented by this visual node.
var node: BehaviorNode
var _validation_severity: int = 0
var _validation_message: String = ""
var _is_unreachable: bool = false

## Assigns [param n], configures slot/title/position and debug visuals, then calls [method _on_node_set] so subclasses can build their own specific body/behavior.
func set_node(n: BehaviorNode) -> void:
	node = n
	set_slot_enabled_right(0, node.output)
	set_slot_enabled_left(0, node.input)

	title = self.name.validate_node_name()
	node.resource_name = title
	position_offset_changed.connect(func():
		node.position_in_graph = position_offset
		if graph_edit != null and not node.conditions.is_empty():
			graph_edit.queue_condition_labels_redraw()
	)

	get_titlebar_hbox().custom_maximum_size.y = 0

	if not node.changed.is_connected(refresh_debug_visual):
		node.changed.connect(refresh_debug_visual)

	_on_node_set()
	refresh_debug_visual()

## Override to build this node's body / wire up its specific controls, once [member node] is available.
func _on_node_set() -> void:
	pass

## Applies the background/border/titlebar colors saved in [ProjectSettings] under [param category] ... to the panel, titlebar and every slot.
func set_node_color(category: String) -> void:
	var background_color : Color = ProjectSettings.get_setting("%s/background" % category)
	var selection_color : Color = ProjectSettings.get_setting("%s/border" % category)
	BehaviorGraphLayout.apply_node_colors(self, background_color, selection_color)

## Refreshes lightweight Mute (reduced opacity), Breakpoint (red border + top-right dot), Unreachable dimming, and Validation indicators on this visual node.
func refresh_debug_visual() -> void:
	if node == null:
		return
	modulate.a = MUTE_ALPHA if node.mute_enabled else (0.65 if _is_unreachable else 1.0)
	if node.breakpointable:
		var panel_style := get_theme_stylebox("panel") as StyleBoxFlat
		if panel_style != null:
			panel_style.set_border_width_all(2 if node.breakpoint_enabled else 0)
			if node.breakpoint_enabled:
				panel_style.border_color = BREAKPOINT_COLOR
	var tips : PackedStringArray = PackedStringArray()
	var dec_tip : String = BG.format_decorator_summary(node.decorator)
	if not dec_tip.is_empty():
		tips.append(dec_tip)
	if not _validation_message.is_empty():
		tips.append(_validation_message)
	if _is_unreachable:
		tips.append("Unreachable from any entry point")
	tooltip_text = "\n".join(tips)
	queue_redraw()
	if graph_edit != null and not node.conditions.is_empty():
		graph_edit.queue_condition_labels_redraw()

## Updates this node's live validation status (0 = ok, 1 = warning, 2 = error) and reachability flag.
func apply_validation(severity: int, message: String, unreachable: bool) -> void:
	if _validation_severity == severity and _validation_message == message and _is_unreachable == unreachable:
		return
	_validation_severity = severity
	_validation_message = message
	_is_unreachable = unreachable
	refresh_debug_visual()

func _draw() -> void:
	BehaviorGraphLayout.draw_node_badges(self, node, 5.5, _validation_severity)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()
			if graph_edit:
				graph_edit.show_node_context_menu(self)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.double_click and graph_edit != null and node != null:
			var sub : Variant = node.get(&"subgraph")
			if sub is BehaviorGraph and (sub as BehaviorGraph).resource_path != "":
				accept_event()
				graph_edit.open_subgraph_requested.emit((sub as BehaviorGraph).resource_path)

func is_multi_output_port(left: bool) -> bool:
	return not left and node != null and node.allows_multiple_outputs and node.conditions.is_empty()

func _draw_port(slot_index: int, pos: Vector2i, left: bool, color: Color) -> void:
	var orientation : int = graph_edit.get_orientation() if graph_edit != null else BehaviorGraphLayout.get_orientation()
	BehaviorGraphLayout.draw_port(self, slot_index, pos, left, color, is_multi_output_port(left), orientation)
