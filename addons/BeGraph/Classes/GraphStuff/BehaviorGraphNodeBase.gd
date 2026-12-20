@tool
## Base class for every visual [GraphNode] used by [BehaviorGraphEdit]: [BehaviorGraphNode] (generic rendering), [BehaviorGraphComment] and [BehaviorGraphAccessPoint] (dedicated scenes) all extend this class.[br]
## Contains the parts common to every node type: reference to the [BehaviorNode], title/position sync, edit/delete buttons in the titlebar, category color application.
class_name BehaviorGraphNodeBase
extends GraphNode

const BREAKPOINT_COLOR := Color(1.0, 0.25, 0.25, 1.0)
const DECORATOR_COLOR := Color(1.0, 0.72, 0.2, 1.0)
const MUTE_ALPHA := 0.45

## The owning [BehaviorGraphEdit].
@export var graph_edit: BehaviorGraphEdit

## The [BehaviorNode] represented by this visual node.
var node: BehaviorNode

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

## Refreshes lightweight Mute (reduced opacity) and Breakpoint (red border + top-right dot) indicators on this visual node.
func refresh_debug_visual() -> void:
	if node == null:
		return
	modulate.a = MUTE_ALPHA if node.mute_enabled else 1.0
	if node.breakpointable:
		var panel_style := get_theme_stylebox("panel") as StyleBoxFlat
		if panel_style != null:
			panel_style.set_border_width_all(2 if node.breakpoint_enabled else 0)
			if node.breakpoint_enabled:
				panel_style.border_color = BREAKPOINT_COLOR
	tooltip_text = BG.format_decorator_summary(node.decorator)
	queue_redraw()
	if graph_edit != null and not node.conditions.is_empty():
		graph_edit.queue_condition_labels_redraw()

func _draw() -> void:
	if node == null:
		return
	if node.breakpoint_enabled:
		var dot_pos := Vector2(size.x - 10.0, 10.0)
		draw_circle(dot_pos, 5.5, BREAKPOINT_COLOR)
		draw_arc(dot_pos, 5.5, 0.0, TAU, 16, Color(0.1, 0.1, 0.1, 0.9), 1.5, true)
	if String(node.decorator.get("type", "none")) != "none":
		var c := Vector2(10.0, 10.0)
		var r := 5.5
		var diamond := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
		draw_colored_polygon(diamond, DECORATOR_COLOR)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		accept_event()
		if graph_edit:
			graph_edit.show_node_context_menu(self)

func is_multi_output_port(left: bool) -> bool:
	return not left and node != null and node.allows_multiple_outputs and node.conditions.is_empty()

func _draw_port(slot_index: int, pos: Vector2i, left: bool, color: Color) -> void:
	var orientation : int = graph_edit.get_orientation() if graph_edit != null else BehaviorGraphLayout.get_orientation()
	BehaviorGraphLayout.draw_port(self, slot_index, pos, left, color, is_multi_output_port(left), orientation)
