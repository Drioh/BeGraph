@tool
## Visual [GraphNode] for a [BehaviorSequenceBlock]: renders stacked linear [BehaviorNode] steps with native drag-and-drop reordering/detaching, plus static vertical snap detection, preview drawing, and atomic Undo/Redo block operations.
class_name BehaviorGraphSequenceBlock
extends BehaviorGraphNodeBase

const SNAP_MARGIN : float = 32.0
const MIN_X_OVERLAP : float = 0.30
const SNAP_LINE_COLOR := Color(0.45, 0.82, 1.0, 0.95)

var _root_vbox : VBoxContainer
var _mem_badge : Label
var _cont_badge : Label
var _steps_vbox : VBoxContainer
var _drop_insert_idx : int = -1

class StepRow extends PanelContainer:
	var block_gn : BehaviorGraphSequenceBlock
	var step : BehaviorNode
	var is_selected_step : bool = false
	var _style : StyleBoxFlat

	func setup(owner_block: BehaviorGraphSequenceBlock, bn: BehaviorNode, idx: int) -> void:
		block_gn = owner_block
		step = bn
		mouse_filter = Control.MOUSE_FILTER_PASS

		_style = BehaviorGraphSequenceBlock._make_style(Color(0.16, 0.16, 0.19, 0.85), 5, Vector2(8.0, 4.0))
		add_theme_stylebox_override("panel", _style)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(row)

		var handle := Label.new()
		handle.text = "⋮⋮"
		handle.mouse_filter = Control.MOUSE_FILTER_STOP
		handle.mouse_default_cursor_shape = Control.CURSOR_DRAG
		handle.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65, 0.85))
		handle.set_drag_forwarding(_get_step_drag_data, Callable(), Callable())
		row.add_child(handle)

		var badge := Label.new()
		badge.text = "#%d" % (idx + 1)
		badge.custom_minimum_size.x = 12.0
		badge.mouse_filter = Control.MOUSE_FILTER_PASS
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_color", Color(0.7, 0.72, 0.82, 0.9))
		row.add_child(badge)

		var flow := HFlowContainer.new()
		flow.custom_minimum_size = Vector2(380.0, 0.0)
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(flow)
		BehaviorGraphNode.render_instruction_placeholders(step, block_gn.graph_edit, flow, step.instruction)

		if not step.changed.is_connected(_refresh_visual):
			step.changed.connect(_refresh_visual)
		_refresh_visual()

	func _exit_tree() -> void:
		if step != null and is_instance_valid(step) and step.changed.is_connected(_refresh_visual):
			step.changed.disconnect(_refresh_visual)

	func set_selected_step(sel: bool) -> void:
		if is_selected_step != sel:
			is_selected_step = sel
			_refresh_visual()

	func _refresh_visual() -> void:
		if step == null:
			return
		modulate.a = BehaviorGraphNodeBase.MUTE_ALPHA if step.mute_enabled else 1.0
		tooltip_text = BG.format_decorator_summary(step.decorator)
		_style.set_border_width_all(2 if step.breakpoint_enabled else 1)
		if step.breakpoint_enabled:
			_style.border_color = BehaviorGraphNodeBase.BREAKPOINT_COLOR
		elif is_selected_step:
			_style.border_color = Color(0.75, 0.65, 1.0, 0.95)
		else:
			_style.border_color = Color(1.0, 1.0, 1.0, 0.08)
		queue_redraw()

	func _draw() -> void:
		BehaviorGraphLayout.draw_node_badges(self, step, 4.5)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and block_gn.graph_edit != null:
			if event.button_index == MOUSE_BUTTON_LEFT:
				block_gn.graph_edit.select_sequence_step(block_gn, step)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				accept_event()
				block_gn.graph_edit.select_sequence_step(block_gn, step)
				block_gn.graph_edit.show_node_context_menu(block_gn)

	func _get_step_drag_data(_at_position: Vector2) -> Variant:
		var preview := PanelContainer.new()
		var lbl := Label.new()
		lbl.text = "#%d  %s" % [get_index() + 1, step.instruction if not step.instruction.is_empty() else String(step.resource_name)]
		preview.add_child(lbl)
		set_drag_preview(preview)
		return {"type": &"begraph_step", "block": StringName(block_gn.name), "index": get_index()}

static func _make_style(bg: Color, radius: int, pad: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if pad != Vector2.ZERO:
		s.content_margin_left = pad.x
		s.content_margin_right = pad.x
		s.content_margin_top = pad.y
		s.content_margin_bottom = pad.y
	return s

static func _draw_indicator_bar(canvas: CanvasItem, x0: float, x1: float, y: float, dot_r: float = 4.0) -> void:
	var p0 := Vector2(x0, y)
	var p1 := Vector2(x1, y)
	canvas.draw_line(p0, p1, SNAP_LINE_COLOR, 3.0, true)
	canvas.draw_circle(p0, dot_r, SNAP_LINE_COLOR)
	canvas.draw_circle(p1, dot_r, SNAP_LINE_COLOR)

func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var panel := _make_style(Color(0.118, 0.118, 0.118, 1.0), 8, Vector2(10.0, 8.0))
	add_theme_stylebox_override("panel", panel)
	var panel_sel := panel.duplicate() as StyleBoxFlat
	panel_sel.set_border_width_all(2)
	panel_sel.set_expand_margin_all(2.0)
	panel_sel.anti_aliasing = false
	add_theme_stylebox_override("panel_selected", panel_sel)
	add_theme_stylebox_override("titlebar", StyleBoxEmpty.new())
	add_theme_stylebox_override("titlebar_selected", StyleBoxEmpty.new())

	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", 6)
	add_child(_root_vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_PASS
	header.gui_input.connect(_on_header_gui_input)
	_root_vbox.add_child(header)

	var title_lbl := Label.new()
	title_lbl.text = "Sequence"
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_lbl.add_theme_color_override("font_color", Color(0.85, 0.82, 0.96, 0.95))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_lbl)

	_mem_badge = _make_badge("MEM", Color(0.22, 0.58, 0.42, 0.9))
	header.add_child(_mem_badge)
	_cont_badge = _make_badge("CONT", Color(0.62, 0.46, 0.2, 0.9))
	header.add_child(_cont_badge)

	_steps_vbox = VBoxContainer.new()
	_steps_vbox.add_theme_constant_override("separation", 4)
	_root_vbox.add_child(_steps_vbox)

func _make_badge(text: String, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = " %s " % text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_stylebox_override("normal", _make_style(color, 4))
	lbl.visible = false
	return lbl

## Returns the local Y coordinates of every insertion edge (top, between rows, bottom).
func _row_edges_y() -> PackedFloat32Array:
	var rows : Array[Node] = _steps_vbox.get_children()
	var steps_top : float = _root_vbox.position.y + _steps_vbox.position.y
	var edges := PackedFloat32Array([steps_top])
	for i in range(1, rows.size()):
		edges.append(steps_top + (rows[i] as Control).position.y - 2.0)
	if not rows.is_empty():
		var last := rows[rows.size() - 1] as Control
		edges.append(steps_top + last.position.y + last.size.y + 2.0)
	return edges

func _compute_drop_insert_idx(local_pos: Vector2) -> int:
	var rows : Array[Node] = _steps_vbox.get_children()
	var steps_top : float = _root_vbox.position.y + _steps_vbox.position.y
	for i in rows.size():
		var r := rows[i] as Control
		if r != null and local_pos.y < steps_top + r.position.y + r.size.y * 0.5:
			return i
	return rows.size()

func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and data.get("type") == &"begraph_step"):
		return false
	var idx : int = _compute_drop_insert_idx(at_position)
	if _drop_insert_idx != idx:
		_drop_insert_idx = idx
		queue_redraw()
	return true

func _drop_data(at_position: Vector2, data: Variant) -> void:
	_clear_drop_preview()
	if not (data is Dictionary and data.get("type") == &"begraph_step") or graph_edit == null:
		return
	var src_block : StringName = StringName(data["block"])
	var src_idx : int = int(data["index"])
	var dst_block : StringName = StringName(name)
	var insert_idx : int = _compute_drop_insert_idx(at_position)
	if src_block == dst_block:
		var target_idx : int = insert_idx - 1 if insert_idx > src_idx else insert_idx
		if target_idx != src_idx:
			BehaviorGraphSequenceBlock.reorder_step(graph_edit, dst_block, src_idx, target_idx)
	else:
		BehaviorGraphSequenceBlock.move_step_between_blocks(graph_edit, src_block, src_idx, dst_block, insert_idx)

func _clear_drop_preview() -> void:
	if _drop_insert_idx != -1:
		_drop_insert_idx = -1
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END or what == NOTIFICATION_MOUSE_EXIT:
		_clear_drop_preview()

func _draw() -> void:
	super._draw()
	if _drop_insert_idx == -1:
		return
	var edges : PackedFloat32Array = _row_edges_y()
	var y : float = edges[clampi(_drop_insert_idx, 0, edges.size() - 1)]
	_draw_indicator_bar(self, _root_vbox.position.x, _root_vbox.position.x + _root_vbox.size.x, y)

func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and graph_edit != null:
		graph_edit.select_sequence_step(self, null)

func _on_node_set() -> void:
	set_node_color("BeGraph/colors/node_colors/%s" % node.node_category)
	_root_vbox.minimum_size_changed.connect(_fit_size, CONNECT_DEFERRED)
	rebuild_steps()

func refresh_debug_visual() -> void:
	super.refresh_debug_visual()
	var block := node as BehaviorSequenceBlock
	if block != null and _mem_badge != null and _cont_badge != null:
		_mem_badge.visible = block.memory
		_cont_badge.visible = not block.stop_on_failure

func rebuild_steps() -> void:
	BG.clear_children(_steps_vbox)
	var block := node as BehaviorSequenceBlock
	if block == null:
		return
	for i in block.steps.size():
		var step : BehaviorNode = block.steps[i]
		if step == null:
			continue
		if graph_edit != null and graph_edit.current_graph != null:
			step._graph_ref = weakref(graph_edit.current_graph)
		var row := StepRow.new()
		_steps_vbox.add_child(row)
		row.setup(self, step, i)
	refresh_debug_visual()
	_fit_size.call_deferred()

func highlight_step(step: BehaviorNode) -> void:
	for child in _steps_vbox.get_children():
		if child is StepRow:
			(child as StepRow).set_selected_step(step != null and (child as StepRow).step == step)

func _fit_size() -> void:
	var min_sz : Vector2 = get_combined_minimum_size()
	if not is_equal_approx(size.x, min_sz.x) or not is_equal_approx(size.y, min_sz.y):
		reset_size()
		if graph_edit != null:
			BehaviorGraphLayout.redraw_graph.call_deferred(graph_edit)

#region Static Snap Detection & Preview

## Finds the closest vertical snap target for [param dragged] (a single linear node) in [constant BehaviorGraphLayout.Orientation.VERTICAL].
static func find_snap_target(edit: BehaviorGraphEdit, dragged: BehaviorGraphNodeBase) -> Dictionary:
	if edit == null or dragged == null or dragged.node == null:
		return {}
	if edit.get_orientation() != BehaviorGraphLayout.Orientation.VERTICAL or not dragged.node.is_stackable_linear_node():
		return {}

	var d_rect := Rect2(dragged.position_offset, dragged.size)
	var d_center_y : float = d_rect.get_center().y
	var best : Dictionary = {}
	var best_dist : float = SNAP_MARGIN

	for child in edit.get_children():
		var other := child as BehaviorGraphNodeBase
		if other == null or other == dragged or not other.visible or other.node == null:
			continue
		var o_rect := Rect2(other.position_offset, other.size)
		var overlap_x : float = minf(d_rect.end.x, o_rect.end.x) - maxf(d_rect.position.x, o_rect.position.x)
		if overlap_x < minf(d_rect.size.x, o_rect.size.x) * MIN_X_OVERLAP:
			continue

		if other is BehaviorGraphSequenceBlock:
			var blk_gn := other as BehaviorGraphSequenceBlock
			var edges_y : PackedFloat32Array = blk_gn._row_edges_y()
			for idx in edges_y.size():
				var ey : float = o_rect.position.y + edges_y[idx]
				var dist : float = minf(absf(d_center_y - ey), minf(absf(d_rect.position.y - ey), absf(d_rect.end.y - ey)))
				if dist < best_dist:
					best_dist = dist
					best = {"mode": &"insert", "target": blk_gn, "index": idx, "line_y": ey, "line_x0": o_rect.position.x, "line_x1": o_rect.end.x}
		elif other.node.is_stackable_linear_node():
			for before in [true, false]:
				var ey : float = o_rect.position.y if before else o_rect.end.y
				var dist : float = absf((d_rect.end.y if before else d_rect.position.y) - ey)
				if dist < best_dist:
					best_dist = dist
					best = {"mode": &"merge", "target": other, "insert_before": before, "line_y": ey, "line_x0": o_rect.position.x, "line_x1": o_rect.end.x}

	return best

## Draws the horizontal snap preview bar onto [param overlay] (in GraphEdit viewport space).
static func draw_snap_preview(overlay: Control, edit: GraphEdit, snap: Dictionary) -> void:
	if overlay == null or edit == null or snap.is_empty():
		return
	var z : float = edit.zoom
	_draw_indicator_bar(
		overlay,
		float(snap["line_x0"]) * z - edit.scroll_offset.x,
		float(snap["line_x1"]) * z - edit.scroll_offset.x,
		float(snap["line_y"]) * z - edit.scroll_offset.y,
		4.5
	)

#endregion

#region Static Atomic Undo/Redo Operations

## Merges two or more linear [BehaviorGraphNodeBase] nodes (in execution order) into a new [BehaviorSequenceBlock].
static func merge_linear_nodes(edit: BehaviorGraphEdit, ordered_gns: Array[BehaviorGraphNodeBase]) -> BehaviorGraphSequenceBlock:
	if edit == null or edit.current_graph == null or ordered_gns.size() < 2:
		return null

	var steps : Array[BehaviorNode] = []
	var member_set : Dictionary = {}
	for gn in ordered_gns:
		if gn != null and gn.node != null and gn.node.is_stackable_linear_node():
			steps.append(gn.node)
			member_set[StringName(gn.name)] = true
	if steps.size() < 2:
		return null

	var first_name : StringName = StringName(ordered_gns[0].name)
	var last_name : StringName = StringName(ordered_gns[ordered_gns.size() - 1].name)

	var block := BehaviorSequenceBlock.new()
	block.resource_name = edit._generate_unique_node_name()
	block.position_in_graph = ordered_gns[0].position_offset
	block.steps = steps

	var old_conns : Array[Dictionary] = []
	var new_conns : Array[Dictionary] = []
	for c in edit.get_connection_list():
		var fn := StringName(c["from_node"])
		var tn := StringName(c["to_node"])
		if not member_set.has(fn) and not member_set.has(tn):
			continue
		old_conns.append(c)
		if tn == first_name and not member_set.has(fn):
			new_conns.append(edit._make_connection(fn, int(c["from_port"]), block.resource_name, 0))
		elif fn == last_name and not member_set.has(tn):
			new_conns.append(edit._make_connection(block.resource_name, 0, tn, int(c["to_port"])))

	var add_nodes : Array[BehaviorNode] = [block]
	edit._do_swap_graph_batch(steps, old_conns, add_nodes, new_conns)
	edit._commit_undo(
		"Merge into Sequence Block",
		[[&"_do_swap_graph_batch", steps, old_conns, add_nodes, new_conns]],
		[[&"_do_swap_graph_batch", add_nodes, new_conns, steps, old_conns]]
	)
	return edit.get_node_or_null(NodePath(block.resource_name)) as BehaviorGraphSequenceBlock

## Inserts a standalone linear [param dragged_gn] into an existing [param block_gn] at [param insert_idx].
static func insert_into_block(edit: BehaviorGraphEdit, dragged_gn: BehaviorGraphNodeBase, block_gn: BehaviorGraphSequenceBlock, insert_idx: int) -> void:
	if edit == null or dragged_gn == null or block_gn == null or dragged_gn.node == null or block_gn.node is not BehaviorSequenceBlock:
		return
	var block := block_gn.node as BehaviorSequenceBlock
	var dragged_name : StringName = StringName(dragged_gn.name)
	var old_conns : Array[Dictionary] = []
	for c in edit.get_connection_list():
		if StringName(c["from_node"]) == dragged_name or StringName(c["to_node"]) == dragged_name:
			old_conns.append(c)

	var before_steps : Array[BehaviorNode] = block.steps.duplicate()
	var after_steps : Array[BehaviorNode] = block.steps.duplicate()
	after_steps.insert(clampi(insert_idx, 0, after_steps.size()), dragged_gn.node)

	var rem_nodes : Array[BehaviorNode] = [dragged_gn.node]
	var empty_n : Array[BehaviorNode] = []
	var empty_c : Array[Dictionary] = []
	var block_name : StringName = StringName(block_gn.name)

	edit._do_swap_graph_batch(rem_nodes, old_conns, empty_n, empty_c)
	edit._do_set_block_steps(block_name, after_steps)
	edit._commit_undo(
		"Insert into Sequence Block",
		[[&"_do_swap_graph_batch", rem_nodes, old_conns, empty_n, empty_c], [&"_do_set_block_steps", block_name, after_steps]],
		[[&"_do_set_block_steps", block_name, before_steps], [&"_do_swap_graph_batch", empty_n, empty_c, rem_nodes, old_conns]]
	)

## Reorders a step inside the same [BehaviorSequenceBlock].
static func reorder_step(edit: BehaviorGraphEdit, block_name: StringName, from_idx: int, to_idx: int) -> void:
	var block_gn := edit.get_node_or_null(NodePath(block_name)) as BehaviorGraphSequenceBlock
	if block_gn == null or block_gn.node is not BehaviorSequenceBlock:
		return
	var block := block_gn.node as BehaviorSequenceBlock
	if from_idx < 0 or from_idx >= block.steps.size():
		return
	var clamped_to : int = clampi(to_idx, 0, block.steps.size() - 1)
	if from_idx == clamped_to:
		return
	var before_steps : Array[BehaviorNode] = block.steps.duplicate()
	var after_steps : Array[BehaviorNode] = block.steps.duplicate()
	var item : BehaviorNode = after_steps[from_idx]
	after_steps.remove_at(from_idx)
	after_steps.insert(clamped_to, item)

	edit._do_set_block_steps(block_name, after_steps)
	edit._commit_undo("Reorder Sequence Step", [[&"_do_set_block_steps", block_name, after_steps]], [[&"_do_set_block_steps", block_name, before_steps]])

static func move_step_between_blocks(edit: BehaviorGraphEdit, src_name: StringName, src_idx: int, dst_name: StringName, dst_idx: int) -> void:
	_extract_step(edit, src_name, src_idx, "Move Sequence Step", false, Vector2.ZERO, dst_name, dst_idx)

static func detach_step(edit: BehaviorGraphEdit, block_name: StringName, step_idx: int, drop_graph_pos: Vector2) -> void:
	_extract_step(edit, block_name, step_idx, "Detach Sequence Step", true, drop_graph_pos)

static func remove_step(edit: BehaviorGraphEdit, block_name: StringName, step_idx: int) -> void:
	_extract_step(edit, block_name, step_idx, "Remove Sequence Step")

## Unified Undo/Redo primitive for removing, detaching, or moving a step out of [param src_name] (auto-dissolving if 1 step remains).
static func _extract_step(edit: BehaviorGraphEdit, src_name: StringName, src_idx: int, action_name: String, detach: bool = false, detach_pos: Vector2 = Vector2.ZERO, dst_name: StringName = &"", dst_idx: int = -1) -> void:
	var src_gn := edit.get_node_or_null(NodePath(src_name)) as BehaviorGraphSequenceBlock
	if src_gn == null or src_gn.node is not BehaviorSequenceBlock:
		return
	var src_blk := src_gn.node as BehaviorSequenceBlock
	if src_idx < 0 or src_idx >= src_blk.steps.size():
		return

	var dst_blk : BehaviorSequenceBlock = null
	if dst_name != &"":
		var dst_gn := edit.get_node_or_null(NodePath(dst_name)) as BehaviorGraphSequenceBlock
		if dst_gn == null or dst_gn.node is not BehaviorSequenceBlock:
			return
		dst_blk = dst_gn.node as BehaviorSequenceBlock

	var step : BehaviorNode = src_blk.steps[src_idx]
	var src_before : Array[BehaviorNode] = src_blk.steps.duplicate()
	var src_after : Array[BehaviorNode] = src_blk.steps.duplicate()
	src_after.remove_at(src_idx)

	if detach:
		step.position_in_graph = detach_pos
		if step.resource_name == &"" or edit.current_graph.nodes.has(StringName(step.resource_name)):
			step.resource_name = edit._generate_unique_node_name()

	var do_steps : Array = []
	var undo_steps : Array = []

	if src_after.size() == 1:
		var remaining : BehaviorNode = src_after[0]
		remaining.position_in_graph = src_gn.position_offset
		if remaining.resource_name == &"" or edit.current_graph.nodes.has(StringName(remaining.resource_name)):
			remaining.resource_name = edit._generate_unique_node_name()
		var rem_name : StringName = StringName(remaining.resource_name)
		var old_conns : Array[Dictionary] = []
		var new_conns : Array[Dictionary] = []
		for c in edit.get_connection_list():
			var fn := StringName(c["from_node"])
			var tn := StringName(c["to_node"])
			if fn != src_name and tn != src_name:
				continue
			old_conns.append(c)
			new_conns.append(edit._make_connection(
				rem_name if fn == src_name else fn, int(c["from_port"]),
				rem_name if tn == src_name else tn, int(c["to_port"])
			))
		var rem_nodes : Array[BehaviorNode] = [src_blk]
		var add_nodes : Array[BehaviorNode] = [remaining]
		if detach:
			add_nodes.append(step)
		edit._do_swap_graph_batch(rem_nodes, old_conns, add_nodes, new_conns)
		do_steps.append([&"_do_swap_graph_batch", rem_nodes, old_conns, add_nodes, new_conns])
		undo_steps.append([&"_do_swap_graph_batch", add_nodes, new_conns, rem_nodes, old_conns])
		undo_steps.append([&"_do_set_block_steps", src_name, src_before])
	else:
		edit._do_set_block_steps(src_name, src_after)
		do_steps.append([&"_do_set_block_steps", src_name, src_after])
		undo_steps.append([&"_do_set_block_steps", src_name, src_before])
		if detach:
			var add_only : Array[BehaviorNode] = [step]
			var empty_n : Array[BehaviorNode] = []
			var empty_c : Array[Dictionary] = []
			edit._do_swap_graph_batch(empty_n, empty_c, add_only, empty_c)
			do_steps.append([&"_do_swap_graph_batch", empty_n, empty_c, add_only, empty_c])
			undo_steps.push_front([&"_do_swap_graph_batch", add_only, empty_c, empty_n, empty_c])

	if dst_blk != null:
		var dst_before : Array[BehaviorNode] = dst_blk.steps.duplicate()
		var dst_after : Array[BehaviorNode] = dst_blk.steps.duplicate()
		dst_after.insert(clampi(dst_idx, 0, dst_after.size()), step)
		edit._do_set_block_steps(dst_name, dst_after)
		do_steps.append([&"_do_set_block_steps", dst_name, dst_after])
		undo_steps.push_front([&"_do_set_block_steps", dst_name, dst_before])

	edit._commit_undo(action_name, do_steps, undo_steps)

#endregion
