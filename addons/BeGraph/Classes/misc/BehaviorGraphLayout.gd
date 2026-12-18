@tool
## Shared layout, port rendering, connection geometry, and ProjectSettings helpers used by both the editor ([BehaviorGraphEdit] / [BehaviorGraphNodeBase]) and the live debugger ([BehaviorGraphDebugGraph] / [BehaviorGraphDebugNode]).
class_name BehaviorGraphLayout
extends RefCounted

const GRAPH_GRID_STYLE_SETTING := "BeGraph/graph_settings/graph_grid_style"
const GRAPH_CONNECTIONS_STYLE_SETTING := "BeGraph/graph_settings/graph_connections_style"
const GRAPH_ORIENTATION_SETTING := "BeGraph/graph_settings/graph_orientation"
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

enum GridStyle { NO_GRID, LINES, DOTS }
enum ConnectionsStyle { SMOOTH, SHARP }
enum Orientation { VERTICAL, HORIZONTAL }

const VERTICAL_PORT_RADIUS := 7.0
const MULTI_PORT_WIDTH := 42.0
const PORT_GRAB_RADIUS := 16.0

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
	var pts := PackedVector2Array()

	if vertical:
		var top_center : Vector2 = center + Vector2(0.0, -half_span)
		var bottom_center : Vector2 = center + Vector2(0.0, half_span)
		for i in range(segments + 1):
			var a := lerpf(0.0, PI, float(i) / segments)
			pts.append(bottom_center + Vector2(cos(a), sin(a)) * r)
		for i in range(segments + 1):
			var a := lerpf(PI, TAU, float(i) / segments)
			pts.append(top_center + Vector2(cos(a), sin(a)) * r)
	else:
		var left_center : Vector2 = center + Vector2(-half_span, 0.0)
		var right_center : Vector2 = center + Vector2(half_span, 0.0)
		for i in range(segments + 1):
			var a := lerpf(-PI * 0.5, PI * 0.5, float(i) / segments)
			pts.append(right_center + Vector2(cos(a), sin(a)) * r)
		for i in range(segments + 1):
			var a := lerpf(PI * 0.5, PI * 1.5, float(i) / segments)
			pts.append(left_center + Vector2(cos(a), sin(a)) * r)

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
	var z := graph_edit.zoom
	var curvature := graph_edit.connection_lines_curvature

	if orientation == Orientation.HORIZONTAL:
		if connections_style == ConnectionsStyle.SHARP:
			return _build_orthogonal_horizontal(from_position, to_position, z)
		return _build_horizontal_bezier(from_position, to_position, z, curvature)

	var start := remap_port_position(graph_edit, from_position, false)
	var end := remap_port_position(graph_edit, to_position, true)
	if connections_style == ConnectionsStyle.SHARP:
		return _build_orthogonal_vertical(start, end, z)
	return _build_vertical_bezier(start, end, z, curvature)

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

static func _build_vertical_bezier(p0: Vector2, p3: Vector2, zoom: float, curvature: float = 0.5, steps: int = 24) -> PackedVector2Array:
	var dy := p3.y - p0.y
	var tangent := maxf(absf(dy) * curvature, 50.0 * zoom)
	var p1 := p0 + Vector2(0.0, tangent)
	var p2 := p3 + Vector2(0.0, -tangent)
	return _sample_cubic_bezier(p0, p1, p2, p3, steps)

static func _build_horizontal_bezier(p0: Vector2, p3: Vector2, zoom: float, curvature: float = 0.5, steps: int = 24) -> PackedVector2Array:
	var dx := p3.x - p0.x
	var tangent := maxf(absf(dx) * curvature, 50.0 * zoom)
	var p1 := p0 + Vector2(tangent, 0.0)
	var p2 := p3 + Vector2(-tangent, 0.0)
	return _sample_cubic_bezier(p0, p1, p2, p3, steps)

static func _sample_cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var u := 1.0 - t
		pts[i] = (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3
	return pts

static func _build_orthogonal_vertical(p0: Vector2, p3: Vector2, zoom: float) -> PackedVector2Array:
	var stub := 24.0 * zoom
	var corner_radius := 8.0 * zoom

	if p3.y > p0.y and absf(p3.x - p0.x) < 1.0:
		return PackedVector2Array([p0, p3])

	var waypoints := PackedVector2Array()
	if p3.y > p0.y:
		var mid_y := minf(p0.y + stub, (p0.y + p3.y) * 0.5)
		waypoints = PackedVector2Array([
			p0,
			Vector2(p0.x, mid_y),
			Vector2(p3.x, mid_y),
			p3,
		])
	else:
		var mid_x := (p0.x + p3.x) * 0.5
		waypoints = PackedVector2Array([
			p0,
			Vector2(p0.x, p0.y + stub),
			Vector2(mid_x, p0.y + stub),
			Vector2(mid_x, p3.y - stub),
			Vector2(p3.x, p3.y - stub),
			p3,
		])

	if corner_radius <= 0.0:
		return waypoints
	return _round_polyline_corners(waypoints, corner_radius)

static func _build_orthogonal_horizontal(p0: Vector2, p3: Vector2, zoom: float) -> PackedVector2Array:
	var stub := 24.0 * zoom
	var corner_radius := 8.0 * zoom

	if p3.x > p0.x and absf(p3.y - p0.y) < 1.0:
		return PackedVector2Array([p0, p3])

	var waypoints := PackedVector2Array()
	if p3.x > p0.x:
		var mid_x := minf(p0.x + stub, (p0.x + p3.x) * 0.5)
		waypoints = PackedVector2Array([
			p0,
			Vector2(mid_x, p0.y),
			Vector2(mid_x, p3.y),
			p3,
		])
	else:
		var mid_y := (p0.y + p3.y) * 0.5
		waypoints = PackedVector2Array([
			p0,
			Vector2(p0.x + stub, p0.y),
			Vector2(p0.x + stub, mid_y),
			Vector2(p3.x - stub, mid_y),
			Vector2(p3.x - stub, p3.y),
			p3,
		])

	if corner_radius <= 0.0:
		return waypoints
	return _round_polyline_corners(waypoints, corner_radius)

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

## Returns [param event] as an [InputEventKey] if [param graph_edit] is visible, no text field holds focus, and either the graph has focus or the mouse is over it; returns [code]null[/code] otherwise.
static func get_graph_key_event(graph_edit: GraphEdit, event: InputEvent) -> InputEventKey:
	if graph_edit == null or not graph_edit.is_visible_in_tree():
		return null
	if not (event is InputEventKey and event.pressed and not event.echo):
		return null
	var vp := graph_edit.get_viewport()
	var focus_owner : Control = vp.gui_get_focus_owner() if vp != null else null
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return null
	var graph_focused : bool = (focus_owner != null and (focus_owner == graph_edit or graph_edit.is_ancestor_of(focus_owner)))
	var mouse_inside : bool = Rect2(Vector2.ZERO, graph_edit.size).has_point(graph_edit.get_local_mouse_position())
	if not graph_focused and not mouse_inside:
		return null
	return event as InputEventKey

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
