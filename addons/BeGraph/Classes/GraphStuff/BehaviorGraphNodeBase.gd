@tool
## Base class for every visual [GraphNode] used by [BehaviorGraphEdit]: [BehaviorGraphNode] (generic rendering), [BehaviorGraphComment] and [BehaviorGraphAccessPoint] (dedicated scenes) all extend this class.[br]
## Contains the parts common to every node type: reference to the [BehaviorNode], title/position sync, edit/delete buttons in the titlebar, category color application.
class_name BehaviorGraphNodeBase
extends GraphNode

const VERTICAL_PORT_RADIUS := 7.0
const MULTI_PORT_WIDTH := 42.0
## The owning [BehaviorGraphEdit].o.
@export var graph_edit: BehaviorGraphEdit
## Titlebar button that removes this node from its frame. Visible only while the node is inside one (see [method set_framed]).
var free_from_frame_button: Button
## Titlebar badge showing the 1-based execution order when this node is inside a Sequence Frame.
var sequence_badge_label: Label
## Titlebar button that deletes this node.
var delete_button: Button
var breakpoint_button: Button
var mute_button: Button

## The [BehaviorNode] represented by this visual node.
var node: BehaviorNode
## Assigns [param n], configures slot/title/position and the edit/delete buttons in the titlebar, then calls [method _on_node_set] so subclasses can build their own specific body/behavior.
func set_node(n: BehaviorNode) -> void:
	node = n
	set_slot_enabled_right(0, node.output)
	set_slot_enabled_left(0, node.input)

	title = self.name.validate_node_name()
	node.resource_name = title
	position_offset_changed.connect(func(): node.position_in_graph = position_offset)

	get_titlebar_hbox().custom_maximum_size.y=0

	
	_on_node_set()

## Override to build this node's body / wire up its specific controls, once [member node] is available.
func _on_node_set() -> void:
	pass

## Applies the background/border/titlebar colors saved in [ProjectSettings] under [param category] ... to the panel, titlebar and every slot.
func set_node_color(category: String) -> void:
	var background_color: Color = ProjectSettings.get_setting("%s/background" % category)
	var selection_color: Color = ProjectSettings.get_setting("%s/border" % category)
	set_indexed("theme_override_styles/panel:bg_color", background_color)
	set_indexed("theme_override_styles/panel_selected:bg_color", background_color)
	set_indexed("theme_override_styles/titlebar:bg_color", background_color)
	set_indexed("theme_override_styles/titlebar_selected:bg_color", background_color)

	set_indexed("theme_override_styles/panel_selected:border_color", selection_color)
	set_indexed("theme_override_styles/titlebar_selected:border_color", selection_color)
	for slot in get_child_count():
		set("slot/%s/left_color" % slot, selection_color)
		set("slot/%s/right_color" % slot, selection_color)

## Shows or hides the "free from frame" button. Called by [BehaviorGraphEdit] whenever frame attachments change.
func set_framed(framed: bool) -> void:
	if free_from_frame_button:
		free_from_frame_button.visible = framed

## Shows or hides the 1-based execution order badge (#1, #2, ...) when inside a Sequence Frame.
func set_sequence_index(index: int) -> void:
	if sequence_badge_label == null:
		return
	if index > 0:
		sequence_badge_label.text = " #%d " % index
		sequence_badge_label.tooltip_text = "Sequence Frame execution step #%d" % index
		sequence_badge_label.visible = true
	else:
		sequence_badge_label.visible = false

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		accept_event()
		if graph_edit:
			graph_edit.show_node_context_menu(self)

func get_vertical_io_pos(port_idx:int, input: bool) -> Vector2:
	var c: int = get_input_port_count() if input else get_output_port_count()
	var count : int = maxi(1,c)
	
	var x : float = size.x * float(port_idx + 1) / float(count + 1)
	var y : float = 0.0 if input else size.y
	
	return Vector2(x, y)

func _draw_port(slot_index: int, _pos: Vector2i, left: bool, color: Color) -> void:
	var port_idx := _slot_to_port_index(slot_index, left)
	if port_idx == -1:
		return
	var local_pos := get_vertical_io_pos(port_idx, left)
	var cond : bool = not left and node != null and node.allows_multiple_outputs and node.conditions.is_empty()

	if cond:
		_draw_pill_port(local_pos, VERTICAL_PORT_RADIUS, color)
	else:
		draw_circle(local_pos, VERTICAL_PORT_RADIUS, color)

func _draw_pill_port(center: Vector2, r:float, color: Color) -> void:
	var half_span : float = maxf(0.0, MULTI_PORT_WIDTH * 0.35 - r)
	var left_center :Vector2= center + Vector2(-half_span, 0.0)
	var right_center :Vector2= center + Vector2(half_span, 0.0)
	var segments : int = 10

	var pts := PackedVector2Array()
	
	for i in range(segments + 1):
		var a := lerpf(-PI * 0.5, PI * 0.5, float(i) / segments)
		pts.append(right_center + Vector2(cos(a), sin(a)) * r)
	for i in range(segments + 1):
		var a := lerpf(PI * 0.5, PI * 1.5, float(i) / segments)
		pts.append(left_center + Vector2(cos(a), sin(a)) * r)

	draw_colored_polygon(pts, color)

func _slot_to_port_index(slot_index: int, left: bool) -> int:
	var idx : int = 0
	for s in get_child_count():
		var enabled : bool = is_slot_enabled_left(s) if left else is_slot_enabled_right(s)
		if enabled:
			if s == slot_index:
				return idx
			idx += 1
	return -1
