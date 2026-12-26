@tool
## Shared layout, port rendering, connection geometry, and ProjectSettings helpers used by both the editor ([BehaviorGraphEdit] / [BehaviorGraphNodeBase]) and the live debugger ([BehaviorGraphDebugGraph] / [BehaviorGraphDebugNode]).
class_name BehaviorGraphLayout
extends RefCounted

const GRAPH_GRID_STYLE_SETTING := "BeGraph/graph_settings/graph_grid_style"
const GRAPH_CONNECTIONS_STYLE_SETTING := "BeGraph/graph_settings/graph_connections_style"
const GRAPH_ORIENTATION_SETTING := "BeGraph/graph_settings/graph_orientation"
const AUTO_LINK_ON_CREATE_SETTING := "BeGraph/graph_settings/auto_link_variables_on_create"
const AUTO_CONNECT_ON_CREATE_SETTING := "BeGraph/graph_settings/auto_connect_on_create"
const AUTO_CONNECT_ON_SHORTCUT_SETTING := "BeGraph/graph_settings/auto_connect_on_shortcut"
const RUNTIME_OVERLAY_TOGGLE_KEY_SETTING := "BeGraph/hotkeys/runtime_debug_overlay_toggle_key"
const FOCUS_GRAPH_KEY_SETTING := "BeGraph/hotkeys/focus_graph_key"
const TOGGLE_MUTE_KEY_SETTING := "BeGraph/hotkeys/toggle_mute_key"
const TOGGLE_BREAKPOINT_KEY_SETTING := "BeGraph/hotkeys/toggle_breakpoint_key"
const CREATE_COMMENT_KEY_SETTING := "BeGraph/hotkeys/create_comment_key"
const CREATE_PRINT_KEY_SETTING := "BeGraph/hotkeys/create_print_key"
const CREATE_PRINT_STRING_KEY_SETTING := "BeGraph/hotkeys/create_print_string_key"
const CREATE_PUSH_ERROR_KEY_SETTING := "BeGraph/hotkeys/create_push_error_key"
const CREATE_PUSH_WARNING_KEY_SETTING := "BeGraph/hotkeys/create_push_warning_key"
const TOGGLE_FRAME_KEY_SETTING := "BeGraph/hotkeys/toggle_frame_key"
const TOGGLE_INFO_PANEL_KEY_SETTING := "BeGraph/hotkeys/toggle_info_panel_key"
const AUTO_LAYOUT_KEY_SETTING := "BeGraph/hotkeys/auto_layout_key"
const OPEN_NODE_MENU_KEY_SETTING := "BeGraph/hotkeys/open_node_menu_key"
const AUTO_LINK_VARIABLES_KEY_SETTING := "BeGraph/hotkeys/auto_link_variables_key"
const ADD_AND_AUTO_LINK_VARIABLES_KEY_SETTING := "BeGraph/hotkeys/add_and_auto_link_variables_key"
const CLEAR_VARIABLE_LINKS_KEY_SETTING := "BeGraph/hotkeys/clear_variable_links_key"

enum GridStyle { NO_GRID, LINES, DOTS }
enum ConnectionsStyle { SMOOTH, SHARP }
enum Orientation { VERTICAL, HORIZONTAL }

const VERTICAL_PORT_RADIUS := 7.0
const MULTI_PORT_WIDTH := 42.0
const PORT_GRAB_RADIUS := 16.0
const CONDITION_PILL_MIN_ZOOM := 0.25
const CONDITION_PILL_BASE_FONT_SIZE := 14.0
const CONDITION_PILL_PAD := Vector2(10.0, 3.0)

static var _placeholder_regex : RegEx = null
static var _pill_style : StyleBoxFlat = null

#region Settings

static func get_grid_style() -> int:
	return int(ProjectSettings.get_setting(GRAPH_GRID_STYLE_SETTING, GridStyle.LINES))

static func get_connections_style() -> int:
	return int(ProjectSettings.get_setting(GRAPH_CONNECTIONS_STYLE_SETTING, ConnectionsStyle.SMOOTH))

static func get_orientation() -> int:
	return int(ProjectSettings.get_setting(GRAPH_ORIENTATION_SETTING, Orientation.VERTICAL))

static func apply_grid_style(graph_edit: GraphEdit) -> void:
	if graph_edit == null:
		return
	match get_grid_style():
		GridStyle.NO_GRID:
			graph_edit.show_grid = false
			graph_edit.snapping_enabled = false
		GridStyle.LINES:
			graph_edit.show_grid = true
			graph_edit.snapping_enabled = true
			graph_edit.grid_pattern = GraphEdit.GRID_PATTERN_LINES
		GridStyle.DOTS:
			graph_edit.show_grid = true
			graph_edit.snapping_enabled = true
			graph_edit.grid_pattern = GraphEdit.GRID_PATTERN_DOTS

static func redraw_graph(graph_edit: GraphEdit) -> void:
	if graph_edit == null:
		return
	graph_edit.queue_redraw()
	for child in graph_edit.get_children(true):
		if child is GraphNode:
			child.queue_redraw()
		elif child is CanvasItem and child is not GraphElement:
			child.queue_redraw()

static func apply_node_colors(gn: GraphNode, bg: Color, border: Color, include_slots: bool = true) -> void:
	gn.set_indexed("theme_override_styles/panel:bg_color", bg)
	gn.set_indexed("theme_override_styles/panel_selected:bg_color", bg)
	gn.set_indexed("theme_override_styles/titlebar:bg_color", bg)
	gn.set_indexed("theme_override_styles/titlebar_selected:bg_color", bg)
	gn.set_indexed("theme_override_styles/panel_selected:border_color", border)
	gn.set_indexed("theme_override_styles/titlebar_selected:border_color", border)
	if include_slots:
		for slot in gn.get_child_count():
			gn.set("slot/%s/left_color" % slot, border)
			gn.set("slot/%s/right_color" % slot, border)

## Replaces the default label in [param tb] with a flat 18px [LineEdit], a [VSeparator], and a flat [ColorPickerButton]. Returns [code][title_edit, color_button][/code].
static func setup_editable_titlebar(tb: HBoxContainer, title_text: String, placeholder: String, color: Color, on_title: Callable, on_color: Callable) -> Array:
	tb.get_child(0).hide()
	var title_edit := LineEdit.new()
	title_edit.text = title_text
	title_edit.flat = true
	title_edit.placeholder_text = placeholder
	title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_edit.add_theme_font_size_override("font_size", 18)
	title_edit.text_changed.connect(on_title)
	tb.add_child(title_edit)

	tb.add_child(VSeparator.new())

	var color_btn := ColorPickerButton.new()
	color_btn.custom_minimum_size = Vector2(48, 28)
	color_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	color_btn.flat = true
	color_btn.edit_intensity = false
	color_btn.color = color
	color_btn.color_changed.connect(on_color)
	tb.add_child(color_btn)
	return [title_edit, color_btn]

## Creates a full-rect, mouse-ignoring overlay [Control] attached to [param graph_edit] for drawing condition pills and drag previews.
static func create_label_overlay(graph_edit: GraphEdit, draw_cb: Callable) -> Control:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.clip_contents = true
	graph_edit.add_child(overlay)
	overlay.draw.connect(draw_cb)
	return overlay

## Draws lightweight Breakpoint (top-right red dot), Decorator (top-left amber diamond), and Validation (bottom-right amber warning / red error triangle) indicators on [param canvas].
static func draw_node_badges(canvas: Control, bn: BehaviorNode, radius: float = 5.5, validation_severity: int = 0) -> void:
	if bn == null:
		return
	var inset : float = radius + 4.5
	if bn.breakpoint_enabled:
		var dot_pos := Vector2(canvas.size.x - inset, inset)
		canvas.draw_circle(dot_pos, radius, Color(1.0, 0.25, 0.25, 1.0))
		canvas.draw_arc(dot_pos, radius, 0.0, TAU, 16, Color(0.1, 0.1, 0.1, 0.9), 1.4, true)
	if String(bn.decorator.get("type", "none")) != "none":
		var c := Vector2(inset, inset)
		var diamond := PackedVector2Array([c + Vector2(0, -radius), c + Vector2(radius, 0), c + Vector2(0, radius), c + Vector2(-radius, 0)])
		canvas.draw_colored_polygon(diamond, Color(1.0, 0.72, 0.2, 1.0))
	if validation_severity > 0:
		var col : Color = Color(1.0, 0.28, 0.28, 1.0) if validation_severity >= 2 else Color(1.0, 0.78, 0.2, 1.0)
		var tc := Vector2(canvas.size.x - inset, canvas.size.y - inset)
		var r : float = radius + 1.0
		var tri := PackedVector2Array([tc + Vector2(0.0, -r), tc + Vector2(r, r * 0.8), tc + Vector2(-r, r * 0.8)])
		canvas.draw_colored_polygon(tri, col)

#endregion

#region Ports

static func slot_to_port_index(gn: GraphNode, slot_index: int, left: bool) -> int:
	var idx : int = 0
	for s in gn.get_child_count():
		var enabled : bool = gn.is_slot_enabled_left(s) if left else gn.is_slot_enabled_right(s)
		if enabled:
			if s == slot_index:
				return idx
			idx += 1
	return -1

static func get_vertical_io_pos(gn: GraphNode, port_idx: int, is_input: bool) -> Vector2:
	var c : int = gn.get_input_port_count() if is_input else gn.get_output_port_count()
	var count : int = maxi(1, c)
	var x : float = gn.size.x * float(port_idx + 1) / float(count + 1)
	var y : float = 0.0 if is_input else gn.size.y
	return Vector2(x, y)

static func get_port_local_pos(gn: GraphNode, port_idx: int, is_input: bool, orientation: int) -> Vector2:
	if orientation == Orientation.VERTICAL:
		return get_vertical_io_pos(gn, port_idx, is_input)
	return gn.get_input_port_position(port_idx) if is_input else gn.get_output_port_position(port_idx)

static func draw_port(gn: GraphNode, slot_index: int, raw_pos: Vector2i, left: bool, color: Color, is_multi_output: bool, orientation: int) -> void:
	var local_pos : Vector2
	if orientation == Orientation.VERTICAL:
		var port_idx := slot_to_port_index(gn, slot_index, left)
		if port_idx == -1:
			return
		local_pos = get_vertical_io_pos(gn, port_idx, left)
	else:
		local_pos = Vector2(raw_pos)

	if is_multi_output:
		draw_pill_port(gn, local_pos, VERTICAL_PORT_RADIUS, color, orientation == Orientation.HORIZONTAL)
	else:
		gn.draw_circle(local_pos, VERTICAL_PORT_RADIUS, color)

static func draw_pill_port(canvas: CanvasItem, center: Vector2, r: float, color: Color, vertical: bool = false) -> void:
	var half_span : float = _pill_half_span(r)
	var segments : int = 10
	var axis : Vector2 = Vector2(0.0, half_span) if vertical else Vector2(half_span, 0.0)
	var a0 : float = 0.0 if vertical else -PI * 0.5
	var pts := PackedVector2Array()
	for i in range(segments + 1):
		var a : float = a0 + PI * float(i) / segments
		pts.append(center + axis + Vector2(cos(a), sin(a)) * r)
	for i in range(segments + 1):
		var a : float = a0 + PI + PI * float(i) / segments
		pts.append(center - axis + Vector2(cos(a), sin(a)) * r)
	canvas.draw_colored_polygon(pts, color)

static func is_in_port_hotzone(gn: GraphNode, port_idx: int, is_input: bool, is_multi_output: bool, zoom: float, orientation: int) -> bool:
	var port_pos := get_port_local_pos(gn, port_idx, is_input, orientation)
	var radius := maxf(PORT_GRAB_RADIUS / zoom, VERTICAL_PORT_RADIUS * 1.5)
	var mouse := gn.get_local_mouse_position()

	if is_multi_output:
		var half_span := _pill_half_span(VERTICAL_PORT_RADIUS)
		var closest : Vector2
		if orientation == Orientation.HORIZONTAL:
			closest = Vector2(port_pos.x, clampf(mouse.y, port_pos.y - half_span, port_pos.y + half_span))
		else:
			closest = Vector2(clampf(mouse.x, port_pos.x - half_span, port_pos.x + half_span), port_pos.y)
		return mouse.distance_to(closest) <= radius

	return mouse.distance_to(port_pos) <= radius

static func _pill_half_span(r: float) -> float:
	return maxf(0.0, MULTI_PORT_WIDTH * 0.35 - r)

#endregion

#region Connections & navigation

static func build_connection_line(graph_edit: GraphEdit, from_position: Vector2, to_position: Vector2, connections_style: int, orientation: int) -> PackedVector2Array:
	var z : float = graph_edit.zoom
	var curvature : float = graph_edit.connection_lines_curvature
	if orientation == Orientation.HORIZONTAL:
		return _build_line_points(from_position, to_position, z, curvature, connections_style, orientation)
	var start : Vector2 = remap_port_position(graph_edit, from_position, false)
	var end : Vector2 = remap_port_position(graph_edit, to_position, true)
	return _build_line_points(start, end, z, curvature, connections_style, orientation)

static func _build_line_points(p0: Vector2, p3: Vector2, zoom: float, curvature: float, connections_style: int, orientation: int) -> PackedVector2Array:
	var horiz : bool = orientation == Orientation.HORIZONTAL
	if connections_style == ConnectionsStyle.SHARP:
		return _build_orthogonal(p0, p3, zoom, horiz)
	return _build_bezier(p0, p3, zoom, curvature, horiz)

static func sample_polyline_at(pts: PackedVector2Array, t: float) -> Vector2:
	var n : int = pts.size()
	if n == 0:
		return Vector2.ZERO
	if n == 1:
		return pts[0]
	var total : float = 0.0
	for i in range(n - 1):
		total += pts[i].distance_to(pts[i + 1])
	if total <= 0.001:
		return pts[0]
	var target : float = clampf(t, 0.0, 1.0) * total
	var acc : float = 0.0
	for i in range(n - 1):
		var seg : float = pts[i].distance_to(pts[i + 1])
		if acc + seg >= target and seg > 0.0001:
			return pts[i].lerp(pts[i + 1], (target - acc) / seg)
		acc += seg
	return pts[n - 1]

static func get_placeholder_regex() -> RegEx:
	if _placeholder_regex == null:
		_placeholder_regex = RegEx.new()
		_placeholder_regex.compile("\\{(\\w+)\\}")
	return _placeholder_regex

static func format_condition_text(bn: BehaviorNode, raw: String) -> String:
	var out : String = raw
	if bn != null and "{" in raw:
		var matches : Array[RegExMatch] = get_placeholder_regex().search_all(raw)
		for i in range(matches.size() - 1, -1, -1):
			var m : RegExMatch = matches[i]
			var key := StringName(m.get_string(1))
			var replacement : String
			if bn._blackboard_bindings.has(key):
				replacement = "[%s]" % String(bn._blackboard_bindings[key])
			else:
				var val : Variant = bn.get(key)
				replacement = "null" if val == null else str(val)
			out = out.substr(0, m.get_start()) + replacement + out.substr(m.get_end())
	if out.length() > 36:
		return out.left(35) + "…"
	return out

static func _condition_label_for(gn: GraphNode, port_idx: int) -> String:
	if gn is BehaviorGraphNodeBase:
		var bn : BehaviorNode = (gn as BehaviorGraphNodeBase).node
		if bn == null or port_idx < 0 or port_idx >= bn.conditions.size():
			return ""
		return format_condition_text(bn, String(bn.conditions[port_idx].get("text", "")))
	if gn is BehaviorGraphDebugNode:
		var texts : PackedStringArray = (gn as BehaviorGraphDebugNode).condition_texts
		if port_idx < 0 or port_idx >= texts.size():
			return ""
		var s : String = texts[port_idx]
		return (s.left(35) + "…") if s.length() > 36 else s
	return ""

static func _condition_count_for(gn: GraphNode) -> int:
	if gn is BehaviorGraphNodeBase:
		var bn : BehaviorNode = (gn as BehaviorGraphNodeBase).node
		return bn.conditions.size() if bn != null else 0
	if gn is BehaviorGraphDebugNode:
		return (gn as BehaviorGraphDebugNode).condition_texts.size()
	return 0

static func draw_condition_labels(overlay: Control, graph_edit: GraphEdit, connections_style: int, orientation: int, debug_states: Dictionary = {}, fade_duration: float = 1.2) -> void:
	if overlay == null or graph_edit == null or graph_edit.zoom < CONDITION_PILL_MIN_ZOOM:
		return
	var font : Font = overlay.get_theme_default_font()
	if font == null:
		return
	var z : float = graph_edit.zoom
	var font_size : int = maxi(1, int(roundf(CONDITION_PILL_BASE_FONT_SIZE * z)))
	var pad : Vector2 = CONDITION_PILL_PAD * z
	var curvature : float = graph_edit.connection_lines_curvature
	var view_rect := Rect2(Vector2.ZERO, overlay.size).grow(160.0)
	var connected : Dictionary = {}
	var now_msec : int = Time.get_ticks_msec() if not debug_states.is_empty() else 0

	for c in graph_edit.get_connection_list():
		var from_gn := graph_edit.get_node_or_null(NodePath(c["from_node"])) as GraphNode
		var to_gn := graph_edit.get_node_or_null(NodePath(c["to_node"])) as GraphNode
		if from_gn == null or to_gn == null or not from_gn.visible or not to_gn.visible:
			continue
		var from_port : int = int(c["from_port"])
		if from_port < 0 or from_port >= _condition_count_for(from_gn) or from_port >= from_gn.get_output_port_count():
			continue
		connected["%s:%d" % [from_gn.name, from_port]] = true
		var to_port : int = int(c["to_port"])
		if to_port < 0 or to_port >= to_gn.get_input_port_count():
			continue
		var p0 : Vector2 = from_gn.position + get_port_local_pos(from_gn, from_port, false, orientation) * z
		var p3 : Vector2 = to_gn.position + get_port_local_pos(to_gn, to_port, true, orientation) * z
		var pos : Vector2 = _connection_pill_position(p0, p3, z, curvature, connections_style, orientation)
		if not view_rect.has_point(pos):
			continue
		var label : String = _condition_label_for(from_gn, from_port)
		if label.is_empty():
			continue
		var accent : Color = from_gn.get_output_port_color(from_port)
		if not debug_states.is_empty():
			var st : Variant = debug_states.get(StringName(from_gn.name))
			if st is Dictionary and int(st.get("condition", -1)) == from_port:
				var fresh : float = clampf(1.0 - (now_msec - int(st["since"])) / (1000.0 * fade_duration), 0.0, 1.0)
				accent = accent.lerp(Color(0.376, 0.875, 0.439, 1.0), fresh)
		_draw_condition_pill(overlay, pos, label, font, font_size, pad, accent, 1.0)

	for child in graph_edit.get_children():
		var gn := child as GraphNode
		if gn == null or not gn.visible:
			continue
		var cond_count : int = mini(_condition_count_for(gn), gn.get_output_port_count())
		if cond_count == 0:
			continue
		for port_idx in cond_count:
			if connected.has("%s:%d" % [gn.name, port_idx]):
				continue
			var label : String = _condition_label_for(gn, port_idx)
			if label.is_empty():
				continue
			var port_pos : Vector2 = gn.position + get_port_local_pos(gn, port_idx, false, orientation) * z
			var pill_sz : Vector2 = _measure_condition_pill(label, font, font_size, pad)
			var offset : Vector2 = (
				Vector2(0.0, (VERTICAL_PORT_RADIUS + 4.0) * z + pill_sz.y * 0.5)
				if orientation == Orientation.VERTICAL
				else Vector2((VERTICAL_PORT_RADIUS + 6.0) * z + pill_sz.x * 0.5, 0.0)
			)
			var center : Vector2 = port_pos + offset
			if not view_rect.has_point(center):
				continue
			_draw_condition_pill(overlay, center, label, font, font_size, pad, gn.get_output_port_color(port_idx), 0.65)

static func _connection_pill_position(p0: Vector2, p3: Vector2, zoom: float, curvature: float, connections_style: int, orientation: int) -> Vector2:
	if connections_style == ConnectionsStyle.SHARP:
		var stub : float = 24.0 * zoom
		if orientation == Orientation.VERTICAL:
			if p3.y > p0.y:
				var mid_y : float = minf(p0.y + stub, (p0.y + p3.y) * 0.5)
				return Vector2(p3.x, (mid_y + p3.y) * 0.5)
			return Vector2((p0.x + p3.x) * 0.5, (p0.y + p3.y) * 0.5)
		if p3.x > p0.x:
			var mid_x : float = minf(p0.x + stub, (p0.x + p3.x) * 0.5)
			if absf(p3.y - p0.y) >= stub:
				return Vector2(mid_x, (p0.y + p3.y) * 0.5)
			return Vector2((mid_x + p3.x) * 0.5, p3.y)
		var mid_y_h : float = (p0.y + p3.y) * 0.5
		if absf(p3.y - p0.y) * 0.5 >= stub:
			return Vector2(p3.x - stub, (mid_y_h + p3.y) * 0.5)
		return Vector2((p0.x + p3.x) * 0.5, mid_y_h)
	return sample_polyline_at(_build_line_points(p0, p3, zoom, curvature, connections_style, orientation), 0.5)

static func _measure_condition_pill(text: String, font: Font, font_size: int, pad: Vector2) -> Vector2:
	var text_w : float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_h : float = font.get_ascent(font_size) + font.get_descent(font_size)
	return Vector2(text_w, text_h) + pad * 2.0

static func _draw_condition_pill(overlay: Control, center: Vector2, text: String, font: Font, font_size: int, pad: Vector2, accent: Color, alpha: float) -> void:
	if _pill_style == null:
		_pill_style = StyleBoxFlat.new()
		_pill_style.set_border_width_all(0)
		_pill_style.anti_aliasing = true
	var pill_sz : Vector2 = _measure_condition_pill(text, font, font_size, pad)
	var radius : int = int(ceilf(minf(pill_sz.x, pill_sz.y) * 0.5))
	var fill : Color = accent.darkened(0.35)
	fill.a = 0.95 * alpha
	_pill_style.bg_color = fill
	_pill_style.set_corner_radius_all(radius)
	var rect := Rect2(center - pill_sz * 0.5, pill_sz)
	overlay.draw_style_box(_pill_style, rect)
	var text_pos := Vector2(rect.position.x + pad.x, rect.position.y + pad.y + font.get_ascent(font_size))
	overlay.draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1.0, 1.0, 1.0, alpha))

static func remap_port_position(graph_edit: GraphEdit, raw_pos: Vector2, is_input: bool) -> Vector2:
	var z := graph_edit.zoom
	for child in graph_edit.get_children():
		var gn := child as GraphNode
		if gn == null or not gn.visible:
			continue
		var count := gn.get_input_port_count() if is_input else gn.get_output_port_count()
		for p in count:
			var std_local := gn.get_input_port_position(p) if is_input else gn.get_output_port_position(p)
			var vert_local := get_vertical_io_pos(gn, p, is_input)
			var delta_local := vert_local - std_local
			# 1: GraphEdit viewport (with -scroll_offset, e.g. while dragging)
			if (gn.position + std_local * z).distance_squared_to(raw_pos) <= PORT_GRAB_RADIUS:
				return raw_pos + delta_local * z
			# 2: scaled canvas space (without -scroll_offset)
			if ((gn.position_offset + std_local) * z).distance_squared_to(raw_pos) <= PORT_GRAB_RADIUS:
				return raw_pos + delta_local * z
			# 3: non-scaled canvas space
			if (gn.position_offset + std_local).distance_squared_to(raw_pos) <= PORT_GRAB_RADIUS:
				return raw_pos + delta_local
	return raw_pos

static func _build_bezier(p0: Vector2, p3: Vector2, zoom: float, curvature: float, horizontal: bool, steps: int = 24) -> PackedVector2Array:
	var delta : float = (p3.x - p0.x) if horizontal else (p3.y - p0.y)
	var tangent : float = maxf(absf(delta) * curvature, 50.0 * zoom)
	var offset : Vector2 = Vector2(tangent, 0.0) if horizontal else Vector2(0.0, tangent)
	return _sample_cubic_bezier(p0, p0 + offset, p3 - offset, p3, steps)

static func _sample_cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var u := 1.0 - t
		pts[i] = (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3
	return pts

static func _build_orthogonal(p0: Vector2, p3: Vector2, zoom: float, horizontal: bool) -> PackedVector2Array:
	var a : Vector2 = Vector2(p0.y, p0.x) if horizontal else p0
	var b : Vector2 = Vector2(p3.y, p3.x) if horizontal else p3
	var stub : float = 24.0 * zoom
	var waypoints : PackedVector2Array
	if b.y > a.y and absf(b.x - a.x) < 1.0:
		return PackedVector2Array([p0, p3])
	if b.y > a.y:
		var mid_y : float = minf(a.y + stub, (a.y + b.y) * 0.5)
		waypoints = PackedVector2Array([a, Vector2(a.x, mid_y), Vector2(b.x, mid_y), b])
	else:
		var mid_x : float = (a.x + b.x) * 0.5
		waypoints = PackedVector2Array([
			a, Vector2(a.x, a.y + stub), Vector2(mid_x, a.y + stub),
			Vector2(mid_x, b.y - stub), Vector2(b.x, b.y - stub), b,
		])
	if horizontal:
		for i in waypoints.size():
			waypoints[i] = Vector2(waypoints[i].y, waypoints[i].x)
	var corner_radius : float = 8.0 * zoom
	return waypoints if corner_radius <= 0.0 else _round_polyline_corners(waypoints, corner_radius)

static func _round_polyline_corners(waypoints: PackedVector2Array, radius: float, steps: int = 5) -> PackedVector2Array:
	if waypoints.size() < 3:
		return waypoints

	var pts := PackedVector2Array([waypoints[0]])
	for i in range(1, waypoints.size() - 1):
		var prev := waypoints[i - 1]
		var curr := waypoints[i]
		var next := waypoints[i + 1]

		var v_in := curr - prev
		var v_out := next - curr
		var len_in := v_in.length()
		var len_out := v_out.length()
		if len_in < 0.001 or len_out < 0.001:
			continue

		var dir_in := v_in / len_in
		var dir_out := v_out / len_out
		if absf(dir_in.cross(dir_out)) < 0.001:
			pts.append(curr)
			continue

		var d := minf(radius, minf(len_in, len_out) * 0.5)
		var p_before := curr - dir_in * d
		var p_after := curr + dir_out * d

		for s in range(steps + 1):
			var t := float(s) / float(steps)
			var u := 1.0 - t
			pts.append(u * u * p_before + 2.0 * u * t * curr + t * t * p_after)

	pts.append(waypoints[waypoints.size() - 1])
	return pts

## Returns [param event] as an [InputEventKey] if [param graph_edit] is visible, no text/tree/spin editor holds focus, no GUI drag is active, and either the graph has focus or the mouse is over it; returns [code]null[/code] otherwise.
static func get_graph_key_event(graph_edit: GraphEdit, event: InputEvent) -> InputEventKey:
	if graph_edit == null or not graph_edit.is_visible_in_tree():
		return null
	if not (event is InputEventKey and event.pressed and not event.echo):
		return null
	var vp := graph_edit.get_viewport()
	if vp != null and vp.gui_is_dragging():
		return null
	var focus_owner : Control = vp.gui_get_focus_owner() if vp != null else null
	if focus_owner is LineEdit or focus_owner is TextEdit or focus_owner is CodeEdit or focus_owner is SpinBox:
		return null
	if focus_owner is Tree and (focus_owner as Tree).is_editing():
		return null
	var graph_focused : bool = (focus_owner != null and (focus_owner == graph_edit or graph_edit.is_ancestor_of(focus_owner)))
	var mouse_inside : bool = Rect2(Vector2.ZERO, graph_edit.size).has_point(graph_edit.get_local_mouse_position())
	if not graph_focused and not mouse_inside:
		return null
	return event as InputEventKey

## Finds the closest connection wire within [param max_dist] viewport pixels of [param viewport_pos], excluding wires attached to [param exclude_node].
static func find_wire_near_point(graph_edit: GraphEdit, viewport_pos: Vector2, exclude_node: StringName, connections_style: int, orientation: int, max_dist: float = 22.0) -> Dictionary:
	var z : float = graph_edit.zoom
	var curvature : float = graph_edit.connection_lines_curvature
	var best : Dictionary = {}
	var best_d2 : float = max_dist * max_dist
	for c in graph_edit.get_connection_list():
		var fn := StringName(c["from_node"])
		var tn := StringName(c["to_node"])
		if fn == exclude_node or tn == exclude_node:
			continue
		var from_gn := graph_edit.get_node_or_null(NodePath(fn)) as GraphNode
		var to_gn := graph_edit.get_node_or_null(NodePath(tn)) as GraphNode
		if from_gn == null or to_gn == null or not from_gn.visible or not to_gn.visible:
			continue
		var fp : int = int(c["from_port"])
		var tp : int = int(c["to_port"])
		if fp < 0 or fp >= from_gn.get_output_port_count() or tp < 0 or tp >= to_gn.get_input_port_count():
			continue
		var p0 : Vector2 = from_gn.position + get_port_local_pos(from_gn, fp, false, orientation) * z
		var p3 : Vector2 = to_gn.position + get_port_local_pos(to_gn, tp, true, orientation) * z
		var pts : PackedVector2Array = _build_line_points(p0, p3, z, curvature, connections_style, orientation)
		for i in range(pts.size() - 1):
			var closest : Vector2 = Geometry2D.get_closest_point_to_segment(viewport_pos, pts[i], pts[i + 1])
			var d2 : float = viewport_pos.distance_squared_to(closest)
			if d2 < best_d2:
				best_d2 = d2
				best = {"connection": c, "pts": pts}
	return best

## Draws a glowing highlight polyline over a drop-on-wire candidate.
static func draw_wire_highlight(overlay: Control, wire_info: Dictionary) -> void:
	if overlay == null or wire_info.is_empty():
		return
	var pts : PackedVector2Array = wire_info["pts"]
	if pts.size() >= 2:
		overlay.draw_polyline(pts, Color(0.45, 0.85, 1.0, 0.9), 4.0, true)

## Computes an orientation-aware layered BFS layout map ({node_name -> Vector2}) for visible [BehaviorGraphNodeBase] children in [param graph_edit] (optionally restricted to [param only_nodes]).
static func compute_auto_layout(graph_edit: GraphEdit, orientation: int, gap_main: float = 90.0, gap_cross: float = 50.0, only_nodes: Array[StringName] = []) -> Dictionary:
	var gns : Dictionary[StringName, GraphNode] = {}
	var in_deg : Dictionary[StringName, int] = {}
	var adj : Dictionary[StringName, Array] = {}
	for child in graph_edit.get_children():
		var gn := child as BehaviorGraphNodeBase
		if gn == null or not gn.visible:
			continue
		var n := StringName(gn.name)
		if not only_nodes.is_empty() and not only_nodes.has(n):
			continue
		gns[n] = gn
		in_deg[n] = 0
		adj[n] = []
	if gns.is_empty():
		return {}

	for c in graph_edit.get_connection_list():
		var fn := StringName(c["from_node"])
		var tn := StringName(c["to_node"])
		if gns.has(fn) and gns.has(tn) and fn != tn:
			if not (adj[fn] as Array).has(tn):
				(adj[fn] as Array).append(tn)
				in_deg[tn] = in_deg[tn] + 1

	var depth : Dictionary[StringName, int] = {}
	var queue : Array[StringName] = []
	for n in gns:
		var bn : BehaviorNode = (gns[n] as BehaviorGraphNodeBase).node
		if (bn != null and bn.is_starting_node) or in_deg[n] == 0:
			depth[n] = 0
			queue.append(n)
	if queue.is_empty():
		var first_n : StringName = gns.keys()[0]
		depth[first_n] = 0
		queue.append(first_n)

	var head : int = 0
	while head < queue.size():
		var curr : StringName = queue[head]
		head += 1
		var next_d : int = depth[curr] + 1
		for nxt : StringName in adj[curr]:
			if not depth.has(nxt):
				depth[nxt] = next_d
				queue.append(nxt)
	# Include any disconnected cycle components
	for n in gns:
		if not depth.has(n):
			depth[n] = 0

	var layers : Dictionary[int, Array] = {}
	var max_layer : int = 0
	for n in depth:
		var d : int = depth[n]
		max_layer = maxi(max_layer, d)
		if not layers.has(d):
			layers[d] = []
		(layers[d] as Array).append(n)

	var horiz : bool = orientation == Orientation.HORIZONTAL
	var root_layer : Array = layers.get(0, [queue[0]])
	var min_main : float = INF
	var min_cross : float = INF
	var max_cross : float = -INF
	for n : StringName in root_layer:
		var p : Vector2 = gns[n].position_offset
		var s : Vector2 = gns[n].size
		min_main = minf(min_main, p.x if horiz else p.y)
		var c0 : float = p.y if horiz else p.x
		min_cross = minf(min_cross, c0)
		max_cross = maxf(max_cross, c0 + (s.y if horiz else s.x))
	var anchor_cross : float = (min_cross + max_cross) * 0.5
	var result : Dictionary = {}
	var cursor_main : float = min_main
	for d in range(max_layer + 1):
		if not layers.has(d):
			continue
		var layer : Array = layers[d]
		layer.sort_custom(func(a: StringName, b: StringName) -> bool:
			var pa : Vector2 = gns[a].position_offset
			var pb : Vector2 = gns[b].position_offset
			return (pa.y < pb.y) if horiz else (pa.x < pb.x)
		)
		var total_cross : float = 0.0
		var max_main : float = 0.0
		for n : StringName in layer:
			var sz : Vector2 = gns[n].size
			total_cross += (sz.y if horiz else sz.x)
			max_main = maxf(max_main, sz.x if horiz else sz.y)
		total_cross += gap_cross * maxi(0, layer.size() - 1)
		var cursor_cross : float = anchor_cross - total_cross * 0.5
		for n : StringName in layer:
			var sz : Vector2 = gns[n].size
			result[n] = Vector2(cursor_main, cursor_cross) if horiz else Vector2(cursor_cross, cursor_main)
			cursor_cross += (sz.y if horiz else sz.x) + gap_cross
		cursor_main += max_main + gap_main
	return result

## Smoothly centers and zooms [param graph_edit] onto the currently selected [GraphElement]s, or onto all visible [GraphElement]s if none are selected.
static func focus_selection(graph_edit: GraphEdit, duration: float = 0.22) -> void:
	if graph_edit == null:
		return
	var targets : Array[GraphElement] = []
	var all_elements : Array[GraphElement] = []
	for child in graph_edit.get_children():
		var el := child as GraphElement
		if el == null or not el.visible:
			continue
		all_elements.append(el)
		if el.selected:
			targets.append(el)
	if targets.is_empty():
		targets = all_elements
	if targets.is_empty():
		return
	var bounds := Rect2(targets[0].position_offset, targets[0].size)
	for el in targets:
		bounds = bounds.merge(Rect2(el.position_offset, el.size))
	var padded_size : Vector2 = bounds.size + Vector2(120.0, 120.0)
	var fit_zoom : float = minf(graph_edit.size.x / maxf(padded_size.x, 1.0), graph_edit.size.y / maxf(padded_size.y, 1.0))
	var target_zoom : float = clampf(fit_zoom, graph_edit.zoom_min, minf(graph_edit.zoom_max, 1.0))
	var target_center : Vector2 = bounds.get_center()

	if graph_edit.has_meta(&"_focus_tween"):
		var prev_tween := graph_edit.get_meta(&"_focus_tween") as Tween
		if prev_tween != null and prev_tween.is_valid():
			prev_tween.kill()
	if duration <= 0.0 or not graph_edit.is_inside_tree():
		graph_edit.zoom = target_zoom
		graph_edit.scroll_offset = target_center * target_zoom - graph_edit.size * 0.5
		return

	var start_zoom : float = graph_edit.zoom
	var start_center : Vector2 = (graph_edit.scroll_offset + graph_edit.size * 0.5) / start_zoom
	var tween : Tween = graph_edit.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_method(func(t: float):
		var z : float = lerpf(start_zoom, target_zoom, t)
		var c : Vector2 = start_center.lerp(target_center, t)
		graph_edit.zoom = z
		graph_edit.scroll_offset = c * z - graph_edit.size * 0.5
	, 0.0, 1.0, duration)
	graph_edit.set_meta(&"_focus_tween", tween)

#endregion
