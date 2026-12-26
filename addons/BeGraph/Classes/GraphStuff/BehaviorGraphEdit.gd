@tool
## A [GraphEdit] that visually builds and edits a [BehaviorGraph]: creates nodes from a categorized popup (built from [constant NODE_PATH]), handles connecting/disconnecting them, and keeps the underlying [BehaviorNode] resources in sync with the visual graph.
class_name BehaviorGraphEdit
extends GraphEdit

#region Constants

## Root directory scanned for node scripts to populate the creation popup. Subdirectories become submenus.
const NODE_PATH = "res://addons/BeGraph/Classes/Nodes/"
## ProjectSettings key holding additional node directories (PackedStringArray) to scan.
const CUSTOM_NODES_PATHS_SETTING = "BeGraph/general_settings/custom_nodes_paths"
## Scene instantiated for each new [BehaviorGraphNode].
const NODE = preload("res://addons/BeGraph/UI/BehaviorGraphNode.tscn")
## Offset (graph coordinates) applied to duplicated nodes so they don't land exactly on top of the originals.
const DUPLICATE_OFFSET :Vector2= Vector2(40, 40)
## Quick-create node hotkeys: [setting_path, default_key_name, fallback_key, node_script_path].
const QUICK_CREATE_HOTKEYS : Array = [
	[BehaviorGraphLayout.CREATE_COMMENT_KEY_SETTING, "C", KEY_C, "res://addons/BeGraph/Classes/Nodes/CommentNode.gd"],
	[BehaviorGraphLayout.CREATE_PRINT_KEY_SETTING, "P", KEY_P, "res://addons/BeGraph/Classes/Nodes/Actions/Debug/Print.gd"],
	[BehaviorGraphLayout.CREATE_PRINT_STRING_KEY_SETTING, "S", KEY_S, "res://addons/BeGraph/Classes/Nodes/Actions/Debug/Print String.gd"],
	[BehaviorGraphLayout.CREATE_PUSH_ERROR_KEY_SETTING, "E", KEY_E, "res://addons/BeGraph/Classes/Nodes/Actions/Debug/Push Error.gd"],
	[BehaviorGraphLayout.CREATE_PUSH_WARNING_KEY_SETTING, "W", KEY_W, "res://addons/BeGraph/Classes/Nodes/Actions/Debug/Push Warning.gd"],
]

## Snapshot taken by [method copy_selected_nodes]: [code]{"nodes": Array[BehaviorNode], "connections": Array[Dictionary]}[/code].[br]
## It only holds [BehaviorNode] resources (never visual [GraphNode]s), detached from any graph.
var _clipboard : Dictionary = {}

#endregion

#region State

## The [BehaviorGraph] currently being edited.
var current_graph: BehaviorGraph

var undo_redo: EditorUndoRedoManager

## Root popup shown for node creation, rebuilt from [constant NODE_PATH] on each request.
var _node_popup: PopupMenu

## Node that gets update when connection_to_empty gets fired
var _pending_connection_from: Dictionary = {}

## Local graph coordinates where the last right-click popup was opened.
var _last_popup_local_pos: Vector2 = Vector2.ZERO
## Cached script metadata for node creation popup: path -> Dictionary.
var _script_metadata_cache: Dictionary[String, Dictionary] = {}
## True when the persistent node-creation PopupMenu needs to be rebuilt.
var _node_popup_dirty: bool = true
## Compact signature of .gd paths under NODE_PATH + custom_nodes_paths, used to ignore unrelated filesystem_changed events (e.g. Ctrl+S on .tres).
var _node_catalog_signature: String = ""
## [PopupMenu, item_index] pairs for items with has_input == false, toggled on connection_to_empty without rebuilding the popup.
var _no_input_popup_items: Array = []
## Index of the "Paste" item on the root _node_popup.
var _paste_item_idx: int = -1
## Cached connection line style from [constant BehaviorGraphLayout.GRAPH_CONNECTIONS_STYLE_SETTING].
var _connections_style: int = BehaviorGraphLayout.ConnectionsStyle.SMOOTH
## Cached graph layout orientation from [constant BehaviorGraphLayout.GRAPH_ORIENTATION_SETTING].
var _orientation: int = BehaviorGraphLayout.Orientation.VERTICAL
var _auto_link_on_create: int = 1
var _auto_connect_on_create: bool = false
var _auto_connect_on_shortcut: bool = true
## Cached hotkeys resolved from [ProjectSettings].
var _focus_key: Key = KEY_F
var _mute_key: Key = KEY_M
var _breakpoint_key: Key = KEY_B
var _toggle_frame_key: Key = KEY_G
var _toggle_info_key: Key = KEY_I
var _auto_layout_key: Key = KEY_L
var _open_menu_key: Key = KEY_SPACE
var _auto_link_key: Key = (KEY_MASK_ALT | KEY_K) as Key
var _add_auto_link_key: Key = (KEY_MASK_ALT | KEY_MASK_SHIFT | KEY_K) as Key
var _clear_links_key: Key = (KEY_MASK_ALT | KEY_U) as Key
var _quick_create_hotkeys: Dictionary[Key, String] = {}
## Lightweight viewport overlay drawing condition pills on wires and unconnected condition ports.
var _label_overlay: Control = null
## Currently selected inner step inside a [BehaviorSequenceBlock] (null when a top-level node or nothing is selected).
var _selected_step: BehaviorNode = null
var _selected_step_block: StringName = &""
## Active vertical snap / drop-on-wire state while dragging a single linear node.
var _snap_dragged: BehaviorGraphNodeBase = null
var _snap_target: Dictionary = {}
var _wire_drop_target: Dictionary = {}
#endregion

## Emitted whenever the selection changes to a single [BehaviorGraphNodeBase]; carries its
## underlying [BehaviorNode], or [code]null[/code] when nothing is selected.
signal selected_node_changed(node: BehaviorNode)
## Emitted whenever an undoable edit modifies the current graph.
signal graph_modified
## Emitted when the user presses Ctrl+S (save_as = false) or Ctrl+Shift+S (save_as = true).
signal save_requested(save_as: bool)
## Emitted when a compact inline button requests opening the node info panel for [param node].
signal inspect_node_requested(node: BehaviorNode)
## Emitted when the user presses the Info Panel toggle hotkey (default I).
signal toggle_info_panel_requested
## Emitted when the user double-clicks a [Run Subgraph] node with a valid subgraph path.
signal open_subgraph_requested(path: String)

#region Lifecycle

## Connects [GraphEdit]'s node/connection/popup signals to their handlers.
func _ready() -> void:
	delete_nodes_request.connect(_on_delete_nodes_request)
	connection_request.connect(connect_nodes)
	connection_to_empty.connect(_on_connection_to_empty)
	disconnection_request.connect(disconnect_nodes)
	popup_request.connect(_on_popup_request)
	node_selected.connect(_on_node_selected)
	node_deselected.connect(_on_node_deselected)
	
	copy_nodes_request.connect(copy_selected_nodes)
	cut_nodes_request.connect(_on_cut_nodes_request)
	paste_nodes_request.connect(_on_paste_nodes_request)
	duplicate_nodes_request.connect(duplicate_selected_nodes)
	
	graph_elements_linked_to_frame_request.connect(_on_elements_linked_to_frame)
	end_node_move.connect(_sync_frame_attachments)
	begin_node_move.connect(_on_begin_node_move)
	end_node_move.connect(_on_end_node_move)

	_label_overlay = BehaviorGraphLayout.create_label_overlay(self, _on_draw_condition_labels)
	scroll_offset_changed.connect(queue_condition_labels_redraw.unbind(1))
	resized.connect(queue_condition_labels_redraw)
	graph_modified.connect(queue_condition_labels_redraw)
	graph_modified.connect(_refresh_validation, CONNECT_DEFERRED)

	_apply_graph_settings()
	BG.set_signal(ProjectSettings.settings_changed, _apply_graph_settings, true)

	if !Engine.is_editor_hint(): return
		
	undo_redo = EditorInterface.get_editor_undo_redo()
	var fs := EditorInterface.get_resource_filesystem()
	if fs != null:
		BG.set_signal(fs.filesystem_changed, _on_filesystem_changed, true)
		if not fs.is_scanning():
			_ensure_node_popup.call_deferred()

func _exit_tree() -> void:
	if current_graph != null:
		BG.set_signal(current_graph.changed, _refresh_validation, false)
	BG.set_signal(ProjectSettings.settings_changed, _apply_graph_settings, false)
	if Engine.is_editor_hint():
		var fs := EditorInterface.get_resource_filesystem()
		if fs != null:
			BG.set_signal(fs.filesystem_changed, _on_filesystem_changed, false)

func get_orientation() -> int:
	return _orientation

func queue_condition_labels_redraw() -> void:
	if _label_overlay != null:
		_label_overlay.queue_redraw()

func _on_draw_condition_labels() -> void:
	BehaviorGraphLayout.draw_condition_labels(_label_overlay, self, _connections_style, _orientation)
	if not _snap_target.is_empty():
		BehaviorGraphSequenceBlock.draw_snap_preview(_label_overlay, self, _snap_target)
	elif not _wire_drop_target.is_empty():
		BehaviorGraphLayout.draw_wire_highlight(_label_overlay, _wire_drop_target)

func _apply_graph_settings() -> void:
	BehaviorGraphLayout.apply_grid_style(self)
	_connections_style = BehaviorGraphLayout.get_connections_style()
	_orientation = BehaviorGraphLayout.get_orientation()
	_auto_link_on_create = int(ProjectSettings.get_setting(BehaviorGraphLayout.AUTO_LINK_ON_CREATE_SETTING, 1))
	_auto_connect_on_create = bool(ProjectSettings.get_setting(BehaviorGraphLayout.AUTO_CONNECT_ON_CREATE_SETTING, false))
	_auto_connect_on_shortcut = bool(ProjectSettings.get_setting(BehaviorGraphLayout.AUTO_CONNECT_ON_SHORTCUT_SETTING, true))
	for child in get_children():
		if child is BehaviorGraphNode:
			(child as BehaviorGraphNode).refresh_condition_slot_heights()
	_focus_key = BG.resolve_keycode_setting(BehaviorGraphLayout.FOCUS_GRAPH_KEY_SETTING, "F", KEY_F)
	_mute_key = BG.resolve_keycode_setting(BehaviorGraphLayout.TOGGLE_MUTE_KEY_SETTING, "M", KEY_M)
	_breakpoint_key = BG.resolve_keycode_setting(BehaviorGraphLayout.TOGGLE_BREAKPOINT_KEY_SETTING, "B", KEY_B)
	_toggle_frame_key = BG.resolve_keycode_setting(BehaviorGraphLayout.TOGGLE_FRAME_KEY_SETTING, "G", KEY_G)
	_toggle_info_key = BG.resolve_keycode_setting(BehaviorGraphLayout.TOGGLE_INFO_PANEL_KEY_SETTING, "I", KEY_I)
	_auto_layout_key = BG.resolve_keycode_setting(BehaviorGraphLayout.AUTO_LAYOUT_KEY_SETTING, "L", KEY_L)
	_open_menu_key = BG.resolve_keycode_setting(BehaviorGraphLayout.OPEN_NODE_MENU_KEY_SETTING, "Space", KEY_SPACE)
	_auto_link_key = BG.resolve_keycode_setting(BehaviorGraphLayout.AUTO_LINK_VARIABLES_KEY_SETTING, "Alt+K", (KEY_MASK_ALT | KEY_K) as Key)
	_add_auto_link_key = BG.resolve_keycode_setting(BehaviorGraphLayout.ADD_AND_AUTO_LINK_VARIABLES_KEY_SETTING, "Alt+Shift+K", (KEY_MASK_ALT | KEY_MASK_SHIFT | KEY_K) as Key)
	_clear_links_key = BG.resolve_keycode_setting(BehaviorGraphLayout.CLEAR_VARIABLE_LINKS_KEY_SETTING, "Alt+U", (KEY_MASK_ALT | KEY_U) as Key)
	_quick_create_hotkeys.clear()
	for entry in QUICK_CREATE_HOTKEYS:
		var k : Key = BG.resolve_keycode_setting(entry[0], entry[1], entry[2])
		_quick_create_hotkeys[k] = entry[3]
	if Engine.is_editor_hint():
		_on_filesystem_changed()
	BehaviorGraphLayout.redraw_graph(self)

func _on_filesystem_changed() -> void:
	var sig : String = _compute_node_catalog_signature()
	if sig != _node_catalog_signature:
		_node_catalog_signature = sig
		_node_popup_dirty = true

## Invalidates cached metadata for a single node script when it is saved in the editor.
func invalidate_node_script(script_path: String) -> void:
	if _script_metadata_cache.erase(script_path):
		_node_popup_dirty = true

func _shortcut_input(event: InputEvent) -> void:
	if current_graph == null or (_node_popup != null and _node_popup.visible):
		return
	var key_event := BehaviorGraphLayout.get_graph_key_event(self, event)
	if key_event == null:
		return

	var combo : Key = key_event.get_keycode_with_modifiers()
	var handled : bool = true
	if combo == _open_menu_key:
		var mouse_pos : Vector2 = get_local_mouse_position()
		_last_popup_local_pos = mouse_pos if Rect2(Vector2.ZERO, size).has_point(mouse_pos) else size * 0.5
		_pending_connection_from = {}
		_show_node_creation_popup()
	elif combo == _auto_link_key:
		auto_link_nodes(_get_shortcut_target_nodes(), false)
	elif combo == _add_auto_link_key:
		auto_link_nodes(_get_shortcut_target_nodes(), true)
	elif combo == _clear_links_key:
		clear_node_variable_links(_get_shortcut_target_nodes())
	elif not key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		if key_event.keycode == _focus_key:
			BehaviorGraphLayout.focus_selection(self)
		elif key_event.keycode == _mute_key:
			toggle_selected_nodes_debug_flag(&"mute")
		elif key_event.keycode == _breakpoint_key:
			toggle_selected_nodes_debug_flag(&"breakpoint")
		elif key_event.keycode == _toggle_frame_key:
			toggle_frame_on_selection()
		elif key_event.keycode == _toggle_info_key:
			toggle_info_panel_requested.emit()
		elif key_event.keycode == _auto_layout_key:
			auto_layout_graph()
		elif _quick_create_hotkeys.has(key_event.keycode):
			_quick_create_node(_quick_create_hotkeys[key_event.keycode], false)
		else:
			handled = false
	elif key_event.shift_pressed and not key_event.ctrl_pressed and not key_event.alt_pressed and _quick_create_hotkeys.has(key_event.keycode):
		_quick_create_node(_quick_create_hotkeys[key_event.keycode], true)
	elif key_event.ctrl_pressed and not key_event.alt_pressed and not key_event.shift_pressed:
		match key_event.keycode:
			KEY_A: _select_all()
			KEY_C: copy_selected_nodes()
			KEY_X: _on_cut_nodes_request()
			KEY_V: _on_paste_nodes_request()
			KEY_D: duplicate_selected_nodes()
			KEY_S: save_requested.emit(false)
			_: handled = false
	elif key_event.ctrl_pressed and key_event.shift_pressed and not key_event.alt_pressed and key_event.keycode == KEY_S:
		save_requested.emit(true)
	elif key_event.alt_pressed and not key_event.ctrl_pressed and not key_event.shift_pressed and (key_event.keycode == KEY_DELETE or key_event.keycode == KEY_BACKSPACE):
		bypass_delete_selected_node()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

func _select_all() -> void:
	for child in get_children():
		if child is GraphElement:
			(child as GraphElement).selected = true

## Arranges visible nodes (all, or those in [param only_nodes]) into an orientation-aware layered tree layout as a single undoable action.
func auto_layout_graph(only_nodes: Array[StringName] = []) -> void:
	var target_pos : Dictionary = BehaviorGraphLayout.compute_auto_layout(self, _orientation, 90.0, 50.0, only_nodes)
	if target_pos.is_empty():
		return
	var prev_pos : Dictionary = {}
	var moved : bool = false
	for n in target_pos:
		var el := get_node_or_null(NodePath(n)) as GraphElement
		if el != null:
			prev_pos[n] = el.position_offset
			if not (target_pos[n] as Vector2).is_equal_approx(el.position_offset):
				moved = true
	if not moved:
		return
	_apply_positions(target_pos)
	_commit_undo("Auto Layout Frame" if not only_nodes.is_empty() else "Auto Layout", [[&"_apply_positions", target_pos]], [[&"_apply_positions", prev_pos]])

## Removes a single selected linear node while bridging its incoming connections directly to its outgoing connections (Alt+Delete).
func bypass_delete_selected_node() -> void:
	var selected := _get_selected_nodes()
	if selected.size() != 1:
		return
	var gn : BehaviorGraphNodeBase = selected[0]
	if gn.node == null or not gn.node.input or not gn.node.output or not gn.node.conditions.is_empty() or gn.node.is_starting_node:
		return
	var node_name : StringName = StringName(gn.name)
	var touched : Array[Dictionary] = []
	var in_conns : Array[Dictionary] = []
	var out_conns : Array[Dictionary] = []
	for c in get_connection_list():
		var fn := StringName(c["from_node"])
		var tn := StringName(c["to_node"])
		if fn != node_name and tn != node_name:
			continue
		touched.append(c)
		if tn == node_name:
			in_conns.append(c)
		elif fn == node_name:
			out_conns.append(c)

	var bridges : Array[Dictionary] = []
	for ic in in_conns:
		for oc in out_conns:
			var fn := StringName(ic["from_node"])
			var tn := StringName(oc["to_node"])
			if fn != tn:
				bridges.append(_make_connection(fn, int(ic["from_port"]), tn, int(oc["to_port"])))

	var rem_nodes : Array[BehaviorNode] = [gn.node]
	var empty_n : Array[BehaviorNode] = []
	_do_swap_graph_batch(rem_nodes, touched, empty_n, bridges)
	_commit_undo(
		"Bypass Delete",
		[[&"_do_swap_graph_batch", rem_nodes, touched, empty_n, bridges]],
		[[&"_do_swap_graph_batch", empty_n, bridges, rem_nodes, touched]]
	)

func _commit_undo(action_name: String, do_steps: Array, undo_steps: Array) -> void:
	graph_modified.emit()
	if undo_redo == null:
		return
	undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE, self)
	for step in do_steps:
		_register_undo_step(true, step)
	for step in undo_steps:
		_register_undo_step(false, step)
	undo_redo.commit_action(false)

func _invoke_on_node(target: BehaviorNode, method: StringName, args: Array) -> void:
	if target != null and is_instance_valid(target):
		target.callv(method, args)

func _do_apply_blackboard_changes(bb_snapshot: Variant, bindings: Array) -> void:
	if current_graph != null and bb_snapshot is Array:
		var next_bb : Array[BlackboardVariable] = []
		next_bb.assign(bb_snapshot)
		current_graph.blackboard = next_bb
	for entry in bindings:
		var bn := entry[0] as BehaviorNode
		if bn != null and is_instance_valid(bn):
			bn.set_node_property_blackboard_key(entry[1], entry[2])

func _expand_target_nodes(raw_targets: Array[BehaviorNode], include_sequence_steps: bool = true) -> Array[BehaviorNode]:
	var out : Array[BehaviorNode] = []
	for bn in raw_targets:
		if bn == null:
			continue
		if bn is BehaviorSequenceBlock and include_sequence_steps:
			for step in (bn as BehaviorSequenceBlock).steps:
				if step != null and not out.has(step):
					out.append(step)
		elif not out.has(bn):
			out.append(bn)
	return out

## Links unbound properties of [param targets] to matching Blackboard variables (optionally creating missing ones).
## Returns [code]true[/code] if at least one binding or Blackboard variable changed.
func auto_link_nodes(targets: Array[BehaviorNode], create_missing: bool = false, only_property: StringName = &"", record_undo: bool = true, include_sequence_steps: bool = true, use_current_value: bool = false) -> bool:
	if current_graph == null:
		return false
	var nodes : Array[BehaviorNode] = _expand_target_nodes(targets, include_sequence_steps and only_property == &"")
	if nodes.is_empty():
		return false

	var before_bb : Array = current_graph.blackboard.duplicate()
	var after_bb : Array = current_graph.blackboard.duplicate()
	var bb_by_name : Dictionary = {}
	for v in after_bb:
		if v != null:
			bb_by_name[v.name] = v

	var do_bindings : Array = []
	var undo_bindings : Array = []
	var bb_changed : bool = false

	for bn in nodes:
		var cond_prop : StringName = bn.get_condition_source_property()
		for p in bn.get_behavior_property_list():
			var prop_name := StringName(p["name"])
			if only_property != &"" and prop_name != only_property:
				continue
			if only_property == &"" and prop_name == cond_prop:
				continue
			var prev_key : StringName = bn.get_blackboard_key(prop_name)
			if prev_key != &"":
				continue
			var prop_type : int = int(p["type"])
			var existing : BlackboardVariable = bb_by_name.get(prop_name, null) as BlackboardVariable
			if existing != null:
				if not BG.is_type_compatible(typeof(existing.value), prop_type):
					continue
			elif create_missing:
				existing = BlackboardVariable.new()
				existing.name = prop_name
				var cur_val : Variant = bn.get(prop_name) if use_current_value else null
				if use_current_value and (cur_val != null or prop_type == TYPE_OBJECT or prop_type == TYPE_NIL):
					existing.value = cur_val.duplicate(true) if (cur_val is Array or cur_val is Dictionary) else cur_val
				else:
					existing.value = BG.default_value_for_type(prop_type)
				after_bb.append(existing)
				bb_by_name[prop_name] = existing
				bb_changed = true
			else:
				continue
			do_bindings.append([bn, prop_name, existing.name])
			undo_bindings.append([bn, prop_name, prev_key])

	if do_bindings.is_empty() and not bb_changed:
		return false

	var do_bb : Variant = after_bb if bb_changed else null
	var undo_bb : Variant = before_bb if bb_changed else null
	_do_apply_blackboard_changes(do_bb, do_bindings)
	if record_undo:
		var verb : String = "Add & Auto-link" if create_missing else "Auto-link"
		var label : String = "%s %s" % [verb, only_property] if only_property != &"" else "%s Variables" % verb
		_commit_undo(
			label,
			[[&"_do_apply_blackboard_changes", do_bb, do_bindings]],
			[[&"_do_apply_blackboard_changes", undo_bb, undo_bindings]]
		)
	return true

## Unbinds every inline blackboard-linked property on [param targets] as a single undoable action.
func clear_node_variable_links(targets: Array[BehaviorNode], include_sequence_steps: bool = true) -> void:
	if current_graph == null:
		return
	var do_bindings : Array = []
	var undo_bindings : Array = []
	for bn in _expand_target_nodes(targets, include_sequence_steps):
		for prop_name : StringName in bn._blackboard_bindings.keys():
			var prev_key : StringName = bn._blackboard_bindings[prop_name]
			if prev_key == &"":
				continue
			do_bindings.append([bn, prop_name, &""])
			undo_bindings.append([bn, prop_name, prev_key])
	if do_bindings.is_empty():
		return
	_do_apply_blackboard_changes(null, do_bindings)
	_commit_undo(
		"Clear Variable Links",
		[[&"_do_apply_blackboard_changes", null, do_bindings]],
		[[&"_do_apply_blackboard_changes", null, undo_bindings]]
	)

func _register_undo_step(is_do: bool, step: Array) -> void:
	var m : StringName = step[0]
	var reg : Callable = undo_redo.add_do_method if is_do else undo_redo.add_undo_method
	match step.size():
		1: reg.call(self, m)
		2: reg.call(self, m, step[1])
		3: reg.call(self, m, step[1], step[2])
		4: reg.call(self, m, step[1], step[2], step[3])
		5: reg.call(self, m, step[1], step[2], step[3], step[4])

## Group-toggles [param flag] ([code]&"mute"[/code] or [code]&"breakpoint"[/code]) on every eligible selected node.
func toggle_selected_nodes_debug_flag(flag: StringName) -> void:
	_toggle_debug_flag_on_nodes(_get_shortcut_target_nodes(), flag)

func _toggle_debug_flag_on_nodes(raw_targets: Array[BehaviorNode], flag: StringName) -> void:
	var targets : Array[BehaviorNode] = []
	for bn in raw_targets:
		if bn == null:
			continue
		if (flag == &"mute" and bn.mutable) or (flag == &"breakpoint" and bn.breakpointable):
			targets.append(bn)
	if targets.is_empty():
		return
	var enable : bool = false
	for bn in targets:
		var is_enabled : bool = bn.mute_enabled if flag == &"mute" else bn.breakpoint_enabled
		if not is_enabled:
			enable = true
			break
	set_nodes_debug_flag(targets, flag, enable)

func _get_frame_behavior_nodes(frame: BehaviorGraphFrame) -> Array[BehaviorNode]:
	var out : Array[BehaviorNode] = []
	if frame == null:
		return out
	for el_name in get_attached_nodes_of_frame(frame.name):
		var gn := get_node_or_null(NodePath(el_name)) as BehaviorGraphNodeBase
		if gn != null and gn.node != null and not out.has(gn.node):
			out.append(gn.node)
	return out

## Resolves the active shortcut targets: selected step -> selected nodes -> nodes attached to selected frames.
func _get_shortcut_target_nodes() -> Array[BehaviorNode]:
	var out : Array[BehaviorNode] = []
	if _selected_step != null and is_instance_valid(_selected_step):
		out.append(_selected_step)
		return out
	for gn in _get_selected_nodes():
		if gn.node != null and not out.has(gn.node):
			out.append(gn.node)
	if not out.is_empty():
		return out
	for child in get_children():
		var frame := child as BehaviorGraphFrame
		if frame != null and frame.selected:
			for bn in _get_frame_behavior_nodes(frame):
				if not out.has(bn):
					out.append(bn)
	return out

## Sets [param flag] ([code]&"mute"[/code] or [code]&"breakpoint"[/code]) to [param enabled] on [param nodes]
## as a single undoable action, enforcing mutual exclusion between Mute and Breakpoint.
func set_nodes_debug_flag(nodes: Array, flag: StringName, enabled: bool) -> void:
	var before : Dictionary = {}
	var after : Dictionary = {}
	for n in nodes:
		var bn := n as BehaviorNode
		if bn == null:
			continue
		if (flag == &"mute" and not bn.mutable) or (flag == &"breakpoint" and not bn.breakpointable):
			continue
		var prev_state := [bn.mute_enabled, bn.breakpoint_enabled]
		var next_mute : bool = enabled if flag == &"mute" else (false if enabled else bn.mute_enabled)
		var next_bp : bool = enabled if flag == &"breakpoint" else (false if enabled else bn.breakpoint_enabled)
		var next_state := [next_mute, next_bp]
		if prev_state == next_state:
			continue
		before[bn] = prev_state
		after[bn] = next_state
	if before.is_empty():
		return

	_apply_debug_flags(after)
	var verb : String = "Mute" if flag == &"mute" else "Breakpoint"
	_commit_undo(
		"%s %s" % ["Enable" if enabled else "Disable", verb],
		[[&"_apply_debug_flags", after]],
		[[&"_apply_debug_flags", before]]
	)

func _apply_debug_flags(states: Dictionary) -> void:
	for bn in states:
		if bn is not BehaviorNode:
			continue
		var pair : Array = states[bn]
		bn.mute_enabled = pair[0]
		bn.breakpoint_enabled = pair[1]
		bn.emit_changed()

func _quick_create_node(script_path: String, invert_auto_link: bool = false) -> void:
	var mouse_pos : Vector2 = get_local_mouse_position()
	_last_popup_local_pos = mouse_pos if Rect2(Vector2.ZERO, size).has_point(mouse_pos) else size * 0.5
	add_node(script_path, invert_auto_link, true)

## If at least one selected node is inside a frame, detaches every framed node in the selection; otherwise wraps the selection in a new frame.
func toggle_frame_on_selection() -> void:
	if current_graph == null:
		return
	var selected := _get_selected_nodes()
	if selected.is_empty():
		return
	for gn in selected:
		if get_element_frame(gn.name) != null:
			detach_selected_nodes_from_frame()
			return
	create_frame_from_selection()
#endregion


#region Graph loading

## Clears the current visual graph (connections and [BehaviorGraphNode] children), loads [param graph] as [member current_graph], and rebuilds it via [method load_nodes] and [method load_connections].
func set_graph(graph: BehaviorGraph) -> void:
	if current_graph != null:
		BG.set_signal(current_graph.changed, _refresh_validation, false)
	current_graph = null
	_selected_step = null
	_selected_step_block = &""
	selected_node_changed.emit(null)

	if connections.size() > 0:
		clear_connections()

	for child in get_children().duplicate():
		if child is not BehaviorGraphNodeBase and child is not BehaviorGraphFrame: continue
		remove_child(child)
		child.free()
	current_graph = graph
	if current_graph == null:
		queue_condition_labels_redraw()
		return

	BG.set_signal(current_graph.changed, _refresh_validation, true, CONNECT_DEFERRED)
	for node_to_load in current_graph.nodes.values():
		if node_to_load != null:
			load_node(node_to_load)

	for c in current_graph.rebuild_links():
		connect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])

	for frame_node in current_graph.frames.values():
		if frame_node != null:
			load_frame(frame_node)
	queue_condition_labels_redraw()
	_refresh_validation.call_deferred()

## Instantiates the visual node for [param node_to_load], restoring its name and position.[br]
## If [param register_in_graph] is [code]true[/code] the [BehaviorNode] is also added to [member current_graph] (used when creating nodes at runtime, e.g. paste/duplicate); when loading an existing graph it is already there.[br]
## Returns the created visual node.
func load_node(node_to_load : BehaviorNode, register_in_graph : bool = false) -> BehaviorGraphNodeBase:
	# Must be set before set_node(): inline editors of blackboard-bound properties read it while being built.
	node_to_load._graph_ref = weakref(current_graph)
	if register_in_graph:
		current_graph.add_node(node_to_load)

	var node: BehaviorGraphNodeBase = BehaviorGraphSequenceBlock.new() if node_to_load is BehaviorSequenceBlock else _scene_for(node_to_load).instantiate()
	add_child(node)
	node.name = node_to_load.resource_name
	node.graph_edit = self
	node.set_node(node_to_load)
	node.position_offset = node_to_load.position_in_graph
	if _label_overlay != null:
		move_child(_label_overlay, -1)
	queue_condition_labels_redraw()
	return node
#endregion

#region Node management

## Adds a new [BehaviorGraphNode], optionally auto-linking its properties to the Blackboard and auto-connecting it from currently selected node(s), as a single undoable action.
func add_node(script_path: String = "", invert_auto_link: bool = false, from_shortcut: bool = false) -> BehaviorGraphNodeBase:
	if script_path == "":
		push_error("Script path not valid")
		return null

	var bn : BehaviorNode = load(script_path).new()
	var prev_selected : Array[BehaviorGraphNodeBase] = _get_selected_nodes()
	var should_auto_connect : bool = _pending_connection_from.is_empty() and bn.input \
		and not prev_selected.is_empty() \
		and (_auto_connect_on_shortcut if from_shortcut else _auto_connect_on_create)

	var position : Vector2 = (_last_popup_local_pos + scroll_offset) / zoom
	if from_shortcut and should_auto_connect and prev_selected.size() == 1:
		var prev_gn : BehaviorGraphNodeBase = prev_selected[0]
		var mouse_pos : Vector2 = get_local_mouse_position()
		if not Rect2(Vector2.ZERO, size).has_point(mouse_pos) or _get_graph_node_at(mouse_pos) != null:
			if _orientation == BehaviorGraphLayout.Orientation.HORIZONTAL:
				position = Vector2(prev_gn.position_offset.x + prev_gn.size.x + 60.0, prev_gn.position_offset.y)
			else:
				position = Vector2(prev_gn.position_offset.x, prev_gn.position_offset.y + prev_gn.size.y + 40.0)

	var before_bb : Array = current_graph.blackboard.duplicate() if current_graph != null else []
	var effective_mode : int = _auto_link_on_create
	if invert_auto_link:
		effective_mode = 0 if _auto_link_on_create > 0 else 1
	var bb_changed : bool = false
	if effective_mode > 0 and current_graph != null:
		var create_missing : bool = effective_mode == 2
		var single_bn : Array[BehaviorNode] = [bn]
		auto_link_nodes(single_bn, create_missing, &"", false)
		bb_changed = create_missing and current_graph.blackboard.size() != before_bb.size()

	var node_name : StringName = _generate_unique_node_name()
	var node : BehaviorGraphNodeBase = _instantiate_node(bn, position, node_name)
	var created : Array[BehaviorNode] = [bn]

	var auto_conns : Array[Dictionary] = []
	if should_auto_connect:
		for prev_gn in prev_selected:
			if prev_gn.node == null:
				continue
			var out_port : int = -1
			if prev_gn.node.output:
				if prev_gn.node.allows_multiple_outputs or prev_gn.node._next_ref.is_empty():
					out_port = 0
			elif not prev_gn.node.conditions.is_empty():
				for ci in prev_gn.node.conditions.size():
					var cn : Variant = prev_gn.node.conditions[ci].get("next", null)
					if cn == null or StringName(cn) == &"":
						out_port = ci
						break
			if out_port >= 0:
				auto_conns.append(_make_connection(StringName(prev_gn.name), out_port, node_name, 0))
		if not auto_conns.is_empty():
			_do_connect_many(auto_conns)
			_deselect_all()
			node.selected = true
			selected_node_changed.emit(bn)

	var do_steps : Array = [[&"_do_load_nodes", created]]
	var undo_steps : Array = [[&"_do_remove_nodes", created]]
	if bb_changed:
		var after_bb : Array = current_graph.blackboard.duplicate()
		do_steps.push_front([&"_do_apply_blackboard_changes", after_bb, []])
		undo_steps.append([&"_do_apply_blackboard_changes", before_bb, []])
	if not auto_conns.is_empty():
		do_steps.append([&"_do_connect_many", auto_conns])
		undo_steps.push_front([&"_do_disconnect_many", auto_conns])
	_commit_undo("Create %s" % node_name, do_steps, undo_steps)
	return node

## Shared instantiation step: builds the visual node for [param behavior_node] at [param position],
## optionally forcing its name to [param forced_name].
func _instantiate_node(behavior_node: BehaviorNode, position: Vector2, forced_name: StringName = &"") -> BehaviorGraphNodeBase:
	behavior_node.resource_name = forced_name if forced_name != &"" else _generate_unique_node_name()
	behavior_node.position_in_graph = position
	return load_node(behavior_node, true)

## Undo half of [method add_node] (also reused by delete/paste/embed to remove a single node).
func _do_remove_node(node_name: StringName, behavior_node: BehaviorNode) -> void:
	current_graph.remove_node(behavior_node)
	var el := get_node_or_null(NodePath(node_name))
	if el:
		remove_child(el)
		el.queue_free()
	queue_condition_labels_redraw()

## Disconnects any outgoing connection from [param graph_node] whose port no longer exists after its condition count changed.
func prune_invalid_connections_from(graph_node: BehaviorGraphNodeBase) -> void:
	var n := graph_node.node.conditions.size()
	var max_valid_port : int = (n - 1) if n > 0 else 0
	for c in get_connection_list_from_node(graph_node.name):
		if c["from_node"] != graph_node.name: continue
		var port : int = int(c["from_port"])
		if port >= 0 and port <= max_valid_port: continue
		
		disconnect_nodes(c["from_node"], c["from_port"], c["to_node"], c["to_port"])

## Deletes the given nodes/frames as a single undoable action: refuses to delete a graph's last
## remaining starting point, severs every connection touching a deleted node (both directions, and
## only once even if both endpoints are deleted together), and - for a frame - detaches whatever it
## still has attached before removing it. Undo restores everything: the resources themselves are
## kept alive by the arguments below (never duplicated), so identity/data is exact.
func _on_delete_nodes_request(nodes: Array[StringName], action_verb: String = "Delete") -> void:
	if action_verb == "Delete" and _selected_step != null and _selected_step_block != &"" and nodes.size() == 1 and nodes[0] == _selected_step_block:
		var owner_info : Dictionary = find_step_owner(_selected_step)
		if not owner_info.is_empty():
			BehaviorGraphSequenceBlock.remove_step(self, _selected_step_block, int(owner_info["index"]))
			return

	var to_delete : Array[StringName] = []
	for n in nodes:
		var element := get_node_or_null(NodePath(n))
		if element is BehaviorGraphFrame:
			to_delete.append(n)
			continue

		var nod := element as BehaviorGraphNodeBase
		if nod == null: continue

		if nod.node.is_starting_node and current_graph.get_nodes_by_category("access_point_node").size() <= 1:
			push_error("Node %s cannot be deleted. There must be at least one access point" % n)
			continue

		to_delete.append(n)

	if to_delete.is_empty(): return

	var deleted_set : Dictionary = {}
	for n in to_delete:
		deleted_set[n] = true

	# Every connection touching at least one deleted (non-frame) node, collected once so a
	# connection between two co-deleted nodes is severed/restored exactly one time.
	var touched_connections : Array[Dictionary] = []
	for c in get_connection_list():
		if not deleted_set.has(c["from_node"]) and not deleted_set.has(c["to_node"]): continue
		touched_connections.append(c)

	var deleted_frames : Array[BehaviorFrame] = []
	var frame_attached : Dictionary = {} # BehaviorFrame -> Array[StringName]
	var deleted_nodes : Array[BehaviorNode] = []

	for n in to_delete:
		var element := get_node_or_null(NodePath(n))
		if element is BehaviorGraphFrame:
			var f_res : BehaviorFrame = (element as BehaviorGraphFrame).frame
			deleted_frames.append(f_res)
			frame_attached[f_res] = get_attached_nodes_of_frame(element.name).duplicate()
		elif element is BehaviorGraphNodeBase:
			deleted_nodes.append((element as BehaviorGraphNodeBase).node)

	_do_delete_batch(deleted_nodes, deleted_frames, touched_connections)
	var action_name : String = "%s Node" % action_verb if to_delete.size() == 1 else "%s %d Nodes" % [action_verb, to_delete.size()]
	_commit_undo(
		action_name,
		[[&"_do_delete_batch", deleted_nodes, deleted_frames, touched_connections]],
		[[&"_do_restore_batch", deleted_nodes, deleted_frames, frame_attached, touched_connections]]
	)

func _do_delete_batch(nodes_to_remove: Array[BehaviorNode], frames_to_remove: Array[BehaviorFrame], conns: Array[Dictionary]) -> void:
	_do_disconnect_many(conns)
	for f in frames_to_remove:
		_do_remove_frame(f)
	_do_remove_nodes(nodes_to_remove)
	_sync_frame_attachments()
	selected_node_changed.emit(null)

func _do_restore_batch(nodes_to_add: Array[BehaviorNode], frames_to_add: Array[BehaviorFrame], frame_attached: Dictionary, conns: Array[Dictionary]) -> void:
	_do_load_nodes(nodes_to_add)
	for f in frames_to_add:
		if frame_attached.has(f):
			f.attached_nodes = (frame_attached[f] as Array).duplicate()
		_do_add_frame(f)
	_do_connect_many(conns)
	_sync_frame_attachments()
	selected_node_changed.emit(null)

func _do_add_frame(frame_node: BehaviorFrame) -> BehaviorGraphFrame:
	var existing := get_node_or_null(NodePath(frame_node.resource_name)) as BehaviorGraphFrame
	if existing != null:
		return existing
	current_graph.add_frame(frame_node)
	return load_frame(frame_node)

func _do_remove_frame(frame_node: BehaviorFrame) -> void:
	var fname := StringName(frame_node.resource_name)
	for element_name in get_attached_nodes_of_frame(fname).duplicate():
		detach_graph_element_from_frame(element_name)
	current_graph.remove_frame(frame_node)
	var el := get_node_or_null(NodePath(fname))
	if el != null:
		remove_child(el)
		el.queue_free()

## Shared atomic Undo/Redo primitive for SequenceBlock merge, insert, detach and dissolve operations.
func _do_swap_graph_batch(remove_nodes: Array[BehaviorNode], remove_conns: Array[Dictionary], add_nodes: Array[BehaviorNode], add_conns: Array[Dictionary]) -> void:
	_do_disconnect_many(remove_conns)
	_do_remove_nodes(remove_nodes)
	_do_load_nodes(add_nodes)
	_do_connect_many(add_conns)
	_sync_frame_attachments()
	_clear_step_selection()
	selected_node_changed.emit(null)

## Shared atomic Undo/Redo primitive updating a [BehaviorSequenceBlock]'s step list and rebuilding its visual rows.
func _do_set_block_steps(block_name: StringName, new_steps: Array[BehaviorNode]) -> void:
	var blk_gn := get_node_or_null(NodePath(block_name)) as BehaviorGraphSequenceBlock
	if blk_gn == null or blk_gn.node is not BehaviorSequenceBlock:
		return
	var blk := blk_gn.node as BehaviorSequenceBlock
	blk.steps = new_steps.duplicate()
	blk_gn.rebuild_steps()
	if _selected_step != null and not blk.steps.has(_selected_step):
		_clear_step_selection()
		selected_node_changed.emit(blk)
	else:
		blk_gn.highlight_step(_selected_step)

func _clear_step_selection() -> void:
	if _selected_step_block != &"":
		var prev_blk := get_node_or_null(NodePath(_selected_step_block)) as BehaviorGraphSequenceBlock
		if prev_blk != null:
			prev_blk.highlight_step(null)
	_selected_step = null
	_selected_step_block = &""

## Selects an inner [param step] of [param block_gn] (or [param block_gn] itself when [param step] is null) and forwards it to the info panel.
func select_sequence_step(block_gn: BehaviorGraphSequenceBlock, step: BehaviorNode) -> void:
	_clear_step_selection()
	if not block_gn.selected:
		_deselect_all()
		block_gn.selected = true
	if step != null:
		_selected_step = step
		_selected_step_block = StringName(block_gn.name)
		block_gn.highlight_step(step)
		selected_node_changed.emit(step)
	else:
		selected_node_changed.emit(block_gn.node)

## Returns {"block_name", "index", "count"} if [param step] belongs to a [BehaviorSequenceBlock] in the current graph, or {} otherwise.
func find_step_owner(step: BehaviorNode) -> Dictionary:
	if step == null:
		return {}
	for child in get_children():
		if child is BehaviorGraphSequenceBlock and child.node is BehaviorSequenceBlock:
			var blk := child.node as BehaviorSequenceBlock
			var idx : int = blk.steps.find(step)
			if idx != -1:
				return {"block_name": StringName(child.name), "index": idx, "count": blk.steps.size()}
	return {}
	
## Callback for [signal GraphEdit.node_selected]: forwards the selected node's [BehaviorNode].
func _on_node_selected(node: Node) -> void:
	if node is not BehaviorGraphNodeBase: return
	if node is BehaviorGraphSequenceBlock and _selected_step_block == StringName(node.name) and _selected_step != null:
		return
	_clear_step_selection()
	selected_node_changed.emit(node.node)

## Callback for [signal GraphEdit.node_deselected]: nothing is selected anymore.
func _on_node_deselected(_node: Node) -> void:
	_clear_step_selection()
	selected_node_changed.emit(null)
#endregion


#region Connections

## Validates and applies a new connection: no self-connections, one connection per condition, and respects [member BehaviorNode.allows_multiple_outputs]. [br] 
## Updates [member BehaviorNode._next_ref]/[member BehaviorNode.conditions] via [method BehaviorNode.add_next], [member BehaviorGraph.connections], and the visual connection.
func connect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if from_node == to_node:
		push_error("Cannot connect a node to itself")
		return

	var f_node: BehaviorGraphNodeBase = get_node(NodePath(from_node))
	var t_node: BehaviorGraphNodeBase = get_node(NodePath(to_node))
	var has_conditions : bool = f_node.node.conditions.size() > 0

	if has_conditions and is_connection_from_node_from_port_enabled(from_node, from_port):
		push_error("Output %d of node %s is a condition and already has a connection" % [from_port, from_node])
		return

	if not has_conditions and not f_node.node.allows_multiple_outputs and get_connection_list_from_node(from_node).any(func(c): return c["from_node"] == from_node):
		push_error("Node %s does not allow multiple outputs" % from_node)
		return

	var c: Dictionary = _make_connection(
		StringName(from_node.validate_node_name()), from_port,
		StringName(to_node.validate_node_name()), to_port
	)

	_do_connect(c)
	_commit_undo("Connect %s -> %s" % [from_node, to_node], [[&"_do_connect", c]], [[&"_do_disconnect", c]])

## Removes a connection: updates the source [BehaviorNode] via [method BehaviorNode.remove_next], [member BehaviorGraph.connections], and the visual connection.
func disconnect_nodes(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var c: Dictionary = _make_connection(from_node, from_port, to_node, to_port)
	_do_disconnect(c)
	_commit_undo("Disconnect %s -> %s" % [from_node, to_node], [[&"_do_disconnect", c]], [[&"_do_connect", c]])

## Shared do/undo primitive for a single connection. Reused by connect/disconnect themselves and
## by delete/paste/embed, so there is one source of truth for what "connecting" actually means.
func _do_connect(c: Dictionary) -> void:
	var f_node: BehaviorGraphNodeBase = get_node_or_null(NodePath(c["from_node"]))
	var t_node: BehaviorGraphNodeBase = get_node_or_null(NodePath(c["to_node"]))
	if f_node == null or t_node == null: return
	
	f_node.node.add_next(t_node.node, c["from_port"])
	current_graph.add_connection(c)
		
	connect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	queue_condition_labels_redraw()

func _do_disconnect(c: Dictionary) -> void:
	var f_node: BehaviorGraphNodeBase = get_node_or_null(NodePath(c["from_node"]))
	var t_node: BehaviorGraphNodeBase = get_node_or_null(NodePath(c["to_node"]))
	if f_node == null or t_node == null: return
	
	f_node.node.remove_next(t_node.node, c["from_port"])
	current_graph.remove_connection(c)
	disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	queue_condition_labels_redraw()

## Batched variants of _do_connect/_do_disconnect, used wherever several connections must be
## (re)created or severed as part of the same undo/redo step (delete, paste, embed) - one
## add_do_method/add_undo_method call instead of one per connection.
func _do_connect_many(conns: Array[Dictionary]) -> void:
	for c in conns:
		_do_connect(c)

func _do_disconnect_many(conns: Array[Dictionary]) -> void:
	for c in conns:
		_do_disconnect(c)

func _make_connection(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> Dictionary:
	return {
		"from_node": from_node,
		"from_port": from_port,
		"to_node": to_node,
		"to_port": to_port,
		"keep_alive": false,
	}

## Returns [code]true[/code] if [param from_node] already has a connection from [param from_port].
func is_connection_from_node_from_port_enabled(from_node: StringName, from_port: int) -> bool:
	for c in get_connection_list_from_node(from_node):
		if c["from_node"] != from_node or c["from_port"] != from_port: continue
		
		return true
	return false

func _on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2)->void:
	_pending_connection_from = {"from_node": from_node, "from_port": from_port}
	_last_popup_local_pos = release_position
	_show_node_creation_popup()

func _complete_pending_connection(new_node: BehaviorGraphNodeBase) -> void:
	if _pending_connection_from.is_empty(): return

	var from_node: StringName = _pending_connection_from["from_node"]
	var from_port: int = _pending_connection_from["from_port"]
	_pending_connection_from = {}

	if new_node == null or not new_node.node.input: return

	connect_nodes(from_node, from_port, new_node.name, 0)
#endregion

#region Node-creation & Context popups
## Builds and opens the node context menu, frame context menu, or node-creation popup depending on what was right-clicked.
func _on_popup_request(at_position: Vector2) -> void:
	_pending_connection_from = {}
	_last_popup_local_pos = at_position
	var clicked_node := _get_graph_node_at(at_position)
	if clicked_node != null:
		show_node_context_menu(clicked_node)
		return
	var clicked_frame := _get_graph_frame_at(at_position)
	if clicked_frame != null:
		show_frame_context_menu(clicked_frame)
		return
	_show_node_creation_popup()

## Returns the topmost [BehaviorGraphNodeBase] whose bounding rect in local coordinates contains [param local_pos], or [code]null[/code].
func _get_graph_node_at(local_pos: Vector2) -> BehaviorGraphNodeBase:
	var children := get_children()
	for i in range(children.size() - 1, -1, -1):
		var graph_node := children[i] as BehaviorGraphNodeBase
		if graph_node == null or not graph_node.visible:
			continue
		if Rect2(graph_node.position, graph_node.size * zoom).has_point(local_pos):
			return graph_node
	return null

## Returns the topmost [BehaviorGraphFrame] whose bounding rect in local coordinates contains [param local_pos], or [code]null[/code].
func _get_graph_frame_at(local_pos: Vector2) -> BehaviorGraphFrame:
	var children := get_children()
	for i in range(children.size() - 1, -1, -1):
		var frame := children[i] as BehaviorGraphFrame
		if frame == null or not frame.visible:
			continue
		if Rect2(frame.position, frame.size * zoom).has_point(local_pos):
			return frame
	return null

func _add_bb_menu_items(menu: PopupMenu, targets: Array[BehaviorNode], scope_suffix: String, base_id: int, include_steps: bool = true, show_accels: bool = true) -> bool:
	var expanded : Array[BehaviorNode] = _expand_target_nodes(targets, include_steps)
	var has_props : bool = false
	var has_links : bool = false
	for bn in expanded:
		if bn.has_behavior_properties():
			has_props = true
		if not bn._blackboard_bindings.is_empty():
			has_links = true
	if not has_props:
		return false
	var scope_desc : String = scope_suffix.strip_edges().to_lower()
	var on_desc : String = (" on %s" % scope_desc) if not scope_desc.is_empty() else ""
	menu.add_item("Clear Variable Links%s" % scope_suffix, base_id, _clear_links_key if show_accels else KEY_NONE)
	menu.set_item_disabled(-1, not has_links)
	menu.set_item_tooltip(-1, "Removes blackboard bindings from all inline variables%s, restoring local values." % on_desc)
	menu.add_item("Auto-link Variables%s" % scope_suffix, base_id + 1, _auto_link_key if show_accels else KEY_NONE)
	menu.set_item_tooltip(-1, "Binds every unbound variable%s whose name matches an existing type-compatible Blackboard variable." % on_desc)
	menu.add_item("Add & Auto-link Variables%s" % scope_suffix, base_id + 2, _add_auto_link_key if show_accels else KEY_NONE)
	menu.set_item_tooltip(-1, "Binds matching Blackboard variables and creates missing ones initialized to their type's default constructor value%s." % on_desc)
	return true

func _handle_bb_menu_action(action_offset: int, targets: Array[BehaviorNode], include_steps: bool = true) -> void:
	match action_offset:
		0: clear_node_variable_links(targets, include_steps)
		1: auto_link_nodes(targets, false, &"", true, include_steps)
		2: auto_link_nodes(targets, true, &"", true, include_steps)

## Opens the context menu for [param clicked_node] and the current selection without opening the graph creation popup.
func show_node_context_menu(clicked_node: BehaviorGraphNodeBase) -> void:
	if current_graph == null or clicked_node == null:
		return
	if not clicked_node.selected:
		_deselect_all()
		clicked_node.selected = true
		selected_node_changed.emit(clicked_node.node)

	var selected := _get_selected_nodes()
	var has_framed : bool = false
	var stackable : Array[BehaviorGraphNodeBase] = []
	var selected_bns : Array[BehaviorNode] = []
	for gn in selected:
		if get_element_frame(gn.name) != null:
			has_framed = true
		if gn.node != null:
			selected_bns.append(gn.node)
			if gn.node.is_stackable_linear_node():
				stackable.append(gn)

	var step_selected : bool = _selected_step != null and StringName(clicked_node.name) == _selected_step_block
	var single_seq_block : bool = selected.size() == 1 and clicked_node.node is BehaviorSequenceBlock

	var menu := PopupMenu.new()
	menu.add_item("Copy", 0, (KEY_MASK_CTRL | KEY_C) as Key)
	menu.add_item("Cut", 1, (KEY_MASK_CTRL | KEY_X) as Key)
	menu.add_separator()
	if stackable.size() >= 2:
		menu.add_item("Merge into Sequence Block", 5)
	menu.add_item("Frame", 2, _toggle_frame_key if not has_framed else KEY_NONE)
	if has_framed:
		menu.add_item("Free from Frame", 3, _toggle_frame_key)

	var primary_targets : Array[BehaviorNode] = []
	if step_selected:
		primary_targets.append(_selected_step)
	else:
		primary_targets = selected_bns
	var primary_suffix : String = " (Step)" if step_selected else (" (All Block Steps)" if single_seq_block else (" (Selected Nodes)" if selected.size() > 1 else ""))
	var sep_idx : int = menu.item_count
	menu.add_separator()
	var added_bb : bool = _add_bb_menu_items(menu, primary_targets, primary_suffix, 7, true, true)
	if single_seq_block:
		var block_targets : Array[BehaviorNode] = [clicked_node.node]
		var alt_sub := PopupMenu.new()
		var alt_include_steps : bool = step_selected
		var alt_label : String = "All Block Steps" if step_selected else "Block Properties Only"
		if _add_bb_menu_items(alt_sub, block_targets, "", 10, alt_include_steps, false):
			alt_sub.id_pressed.connect(func(sid: int): _handle_bb_menu_action(sid - 10, block_targets, alt_include_steps))
			menu.add_submenu_node_item(alt_label, alt_sub)
			added_bb = true
		else:
			alt_sub.queue_free()
	if not added_bb:
		menu.remove_item(sep_idx)

	menu.add_separator()
	menu.add_item("Delete Step" if step_selected else "Delete", 4, KEY_DELETE)
	if step_selected:
		menu.add_item("Delete Sequence Block", 6)

	menu.id_pressed.connect(func(id: int):
		if id >= 7 and id <= 9:
			_handle_bb_menu_action(id - 7, primary_targets, true)
			return
		match id:
			0: copy_selected_nodes()
			1: _on_cut_nodes_request()
			2: create_frame_from_selection()
			3: detach_selected_nodes_from_frame()
			4:
				var names : Array[StringName] = _get_selected_node_names()
				if not names.is_empty():
					_on_delete_nodes_request(names)
			5:
				stackable.sort_custom(func(a: BehaviorGraphNodeBase, b: BehaviorGraphNodeBase) -> bool:
					if _orientation == BehaviorGraphLayout.Orientation.HORIZONTAL:
						return a.position_offset.x < b.position_offset.x
					return a.position_offset.y < b.position_offset.y
				)
				BehaviorGraphSequenceBlock.merge_linear_nodes(self, stackable)
			6:
				_clear_step_selection()
				var names : Array[StringName] = _get_selected_node_names()
				if not names.is_empty():
					_on_delete_nodes_request(names)
	)
	_popup_ephemeral_menu(menu)

## Opens the context menu for a standard visual [BehaviorGraphFrame], exposing batch actions on its attached nodes.
func show_frame_context_menu(clicked_frame: BehaviorGraphFrame) -> void:
	if current_graph == null or clicked_frame == null:
		return
	if not clicked_frame.selected:
		_deselect_all()
		clicked_frame.selected = true
		selected_node_changed.emit(null)

	var frame_nodes : Array[BehaviorNode] = _get_frame_behavior_nodes(clicked_frame)
	var frame_node_names : Array[StringName] = []
	for bn in frame_nodes:
		frame_node_names.append(StringName(bn.resource_name))

	var menu := PopupMenu.new()
	menu.add_item("Add Node Here...", 0, _open_menu_key)
	menu.add_item("Select All Frame Nodes", 1)
	menu.set_item_disabled(-1, frame_nodes.is_empty())

	if not frame_nodes.is_empty():
		var sep_idx : int = menu.item_count
		menu.add_separator()
		if not _add_bb_menu_items(menu, frame_nodes, " (All Frame Nodes)", 7, true, true):
			menu.remove_item(sep_idx)
		menu.add_separator()
		menu.add_item("Toggle Mute (All Frame Nodes)", 2, _mute_key)
		menu.add_item("Toggle Breakpoint (All Frame Nodes)", 3, _breakpoint_key)
		menu.add_item("Auto-Layout Frame", 4, _auto_layout_key)

	menu.add_separator()
	menu.add_item("Delete Frame", 5, KEY_DELETE)

	menu.id_pressed.connect(func(id: int):
		if id >= 7 and id <= 9:
			_handle_bb_menu_action(id - 7, frame_nodes, true)
			return
		match id:
			0: _show_node_creation_popup()
			1:
				_deselect_all()
				_do_select_nodes(frame_node_names)
			2: _toggle_debug_flag_on_nodes(frame_nodes, &"mute")
			3: _toggle_debug_flag_on_nodes(frame_nodes, &"breakpoint")
			4: auto_layout_graph(frame_node_names)
			5:
				var del_frame : Array[StringName] = [StringName(clicked_frame.name)]
				_on_delete_nodes_request(del_frame)
	)
	_popup_ephemeral_menu(menu)

func _popup_ephemeral_menu(menu: PopupMenu) -> void:
	menu.popup_hide.connect(func():
		if is_instance_valid(menu):
			menu.queue_free()
	, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	add_child(menu)
	menu.position = DisplayServer.mouse_get_position()
	menu.popup()

func _show_node_creation_popup() -> void:
	_ensure_node_popup()
	if _node_popup == null:
		return
	var require_input : bool = not _pending_connection_from.is_empty()
	if _paste_item_idx >= 0:
		var has_clipboard : bool = not _clipboard.get("nodes", []).is_empty()
		_node_popup.set_item_disabled(_paste_item_idx, require_input or not has_clipboard)
	for entry in _no_input_popup_items:
		var sub : PopupMenu = entry[0] as PopupMenu
		if is_instance_valid(sub):
			sub.set_item_disabled(int(entry[1]), require_input)

	_node_popup.position = DisplayServer.mouse_get_position()
	_node_popup.popup()
	_focus_popup_search_bar.call_deferred(_node_popup)

func _ensure_node_popup() -> void:
	if _node_popup != null and is_instance_valid(_node_popup) and not _node_popup_dirty:
		return
	if _node_popup != null and is_instance_valid(_node_popup):
		remove_child(_node_popup)
		_node_popup.queue_free()
		_node_popup = null

	_no_input_popup_items.clear()
	_paste_item_idx = -1
	_node_catalog_signature = _compute_node_catalog_signature()
	_node_popup_dirty = false

	_node_popup = _build_node_popup(NODE_PATH, true)
	if _node_popup == null:
		_node_popup = PopupMenu.new()
		_node_popup.allow_search = true
		_node_popup.search_bar_enabled = true
		_node_popup.id_pressed.connect(_on_node_popup_id_pressed.bind(_node_popup))

	_append_custom_node_paths(_node_popup)
	_node_popup.popup_hide.connect(func(): _pending_connection_from = {}, CONNECT_DEFERRED)
	add_child(_node_popup)

func _focus_popup_search_bar(popup: PopupMenu) -> void:
	if not is_instance_valid(popup):
		return
	for child in popup.find_children("*", "LineEdit", true, false):
		var le := child as LineEdit
		if le != null and le.is_visible_in_tree():
			if not le.text.is_empty():
				le.clear()
			le.grab_focus()
			break

## Appends custom node paths defined in ProjectSettings ([constant CUSTOM_NODES_PATHS_SETTING])
## as top-level macro-items named after each pointed folder.
func _append_custom_node_paths(root_popup: PopupMenu) -> void:
	var paths : PackedStringArray = PackedStringArray(ProjectSettings.get_setting(CUSTOM_NODES_PATHS_SETTING, PackedStringArray()))

	for custom_path in paths:
		var trimmed := custom_path.strip_edges()
		if trimmed.is_empty(): continue
		if not DirAccess.dir_exists_absolute(trimmed):
			push_warning("Custom node path does not exist: %s" % trimmed)
			continue

		var folder_name := trimmed.trim_suffix("/").get_file()
		if folder_name.is_empty():
			folder_name = trimmed

		var custom_sub := _build_node_popup(trimmed)
		_add_folder_submenu(root_popup, folder_name, custom_sub)

func _add_folder_submenu(parent: PopupMenu, label: String, sub: PopupMenu) -> void:
	if sub == null:
		return
	if sub.item_count == 0:
		sub.queue_free()
		return
	sub.name = label
	parent.add_submenu_node_item(label, sub)
	if Engine.is_editor_hint():
		var theme := EditorInterface.get_editor_theme()
		if theme and theme.has_icon("Folder", "EditorIcons"):
			parent.set_item_icon(parent.item_count - 1, theme.get_icon("Folder", "EditorIcons"))

## Computes a fast, in-RAM signature of all .gd files under NODE_PATH and custom_nodes_paths using EditorFileSystemDirectory (falls back to DirAccess outside the editor).
func _compute_node_catalog_signature() -> String:
	var roots : PackedStringArray = PackedStringArray([NODE_PATH])
	roots.append_array(PackedStringArray(ProjectSettings.get_setting(CUSTOM_NODES_PATHS_SETTING, PackedStringArray())))
	var parts : Array[String] = []
	for root in roots:
		var trimmed : String = root.strip_edges()
		if trimmed.is_empty():
			continue
		parts.append(trimmed)
		_collect_gd_paths(trimmed, parts)
	return "\n".join(parts)

func _collect_gd_paths(path: String, out: Array[String]) -> void:
	var listing : Dictionary = _list_directory(path)
	var dirs : PackedStringArray = listing["dirs"]
	var files : PackedStringArray = listing["files"]
	for f in files:
		if f.ends_with(".gd"):
			out.append(path.path_join(f))
	for d in dirs:
		_collect_gd_paths(path.path_join(d), out)

## Reads sorted child folders and .gd filenames from EditorFileSystemDirectory in RAM when available, falling back to DirAccess.
func _list_directory(path: String) -> Dictionary:
	var dirs : PackedStringArray = PackedStringArray()
	var files : PackedStringArray = PackedStringArray()
	var fs_dir : EditorFileSystemDirectory = null
	if Engine.is_editor_hint():
		var efs := EditorInterface.get_resource_filesystem()
		if efs != null:
			fs_dir = efs.get_filesystem_path(path.trim_suffix("/"))
	if fs_dir != null:
		for i in fs_dir.get_subdir_count():
			dirs.append(fs_dir.get_subdir(i).get_name())
		for i in fs_dir.get_file_count():
			var fname : String = fs_dir.get_file(i)
			if fname.ends_with(".gd"):
				files.append(fname)
	elif DirAccess.dir_exists_absolute(path):
		dirs = DirAccess.get_directories_at(path)
		files = DirAccess.get_files_at(path)
	else:
		return {"valid": false, "dirs": dirs, "files": files}
	dirs.sort()
	files.sort()
	return {"valid": true, "dirs": dirs, "files": files}

## Recursively mirrors [param path]'s folder structure into a [PopupMenu]: subfolders become submenus (dropped if empty), [code].gd[/code] files become items labeled via [method _script_metadata]. Returns [code]null[/code] if [param path] doesn't exist.
func _build_node_popup(path: String, is_root: bool = false) -> PopupMenu:
	var listing : Dictionary = _list_directory(path)
	if not bool(listing["valid"]):
		push_error("Path not valid: %s" % path)
		return null
	var dirs : PackedStringArray = listing["dirs"]
	var files : PackedStringArray = listing["files"]
	
	var popup := PopupMenu.new()
	popup.allow_search = true
	popup.search_bar_enabled = true

	if is_root:
		var paste_id : int = popup.item_count
		popup.add_item("Paste", paste_id)
		_paste_item_idx = popup.get_item_index(paste_id)
		popup.set_item_metadata(_paste_item_idx, "__paste__")
		popup.add_separator()
	
	for dir_name in dirs:
		_add_folder_submenu(popup, dir_name, _build_node_popup(path.path_join(dir_name)))

	for file_name in files:
		if not file_name.ends_with(".gd"): continue
		
		var full_path := path.path_join(file_name)
		var script_metadata : Dictionary = _script_metadata(full_path)
		if script_metadata.is_empty():
			continue

		var id := popup.item_count
		popup.add_item(script_metadata["label"], id)
		var item_idx := popup.get_item_index(id)
		
		if script_metadata["icon"] != null:
			popup.set_item_icon(item_idx, script_metadata["icon"])
		popup.set_item_tooltip(item_idx, script_metadata["info"])
		popup.set_item_metadata(item_idx, full_path)
		if not bool(script_metadata.get("has_input", true)):
			_no_input_popup_items.append([popup, item_idx])

	popup.id_pressed.connect(_on_node_popup_id_pressed.bind(popup))
	return popup

## Creates a node from the script path stored in the selected item's metadata (or pastes when Paste is selected).
func _on_node_popup_id_pressed(id: int, popup: PopupMenu) -> void:
	var idx : int = popup.get_item_index(id)
	if idx < 0: return
	var script_path = popup.get_item_metadata(idx)
	if script_path == null: return
	if script_path == "__paste__":
		var offset : Vector2 = (_last_popup_local_pos + scroll_offset) / zoom - _snapshot_origin(_clipboard)
		_paste_snapshot(_clipboard, offset)
		return
	
	_complete_pending_connection(add_node(script_path, Input.is_key_pressed(KEY_SHIFT), false))

## Checks if a [BehaviorNode] script disables its input port without instantiating scripts that don't override [method BehaviorNode.set_input] to return [code]false[/code].
func _script_has_input(scr: GDScript) -> bool:
	var cur : Script = scr
	while cur != null and cur != BehaviorNode:
		var src : String = cur.source_code
		if src.contains("set_input") and src.contains("false"):
			var temp_instance : Variant = scr.new()
			return (temp_instance as BehaviorNode).input if temp_instance is BehaviorNode else true
		cur = cur.get_base_script()
	return true

## Reads (and caches) a script's [code]DISPLAY_NAME[/code] and [code]DISPLAY_ICON[/code] constants and whether it has an input port, falling back to its filename and no icon.
func _script_metadata(path: String) -> Dictionary:
	if _script_metadata_cache.has(path):
		return _script_metadata_cache[path]

	var scr := load(path) as GDScript
	if scr == null:
		return {"label": path.get_file().get_basename(), "icon": null, "info": "No info has been provided for this node", "has_input": true}
	if scr.is_abstract() or not scr.can_instantiate():
		_script_metadata_cache[path] = {}
		return {}
	
	var consts : Dictionary = scr.get_script_constant_map()
	var meta : Dictionary = {
		"label": consts.get("DISPLAY_NAME", path.get_file().get_basename()),
		"icon": load(consts["DISPLAY_ICON"]) if consts.has("DISPLAY_ICON") else null,
		"info": consts.get("DISPLAY_INFO", "No info has been provided for this node"),
		"has_input": _script_has_input(scr),
	}
	_script_metadata_cache[path] = meta
	return meta

func _scene_for(n: BehaviorNode) -> PackedScene:
	var consts: Dictionary = n.get_script().get_script_constant_map()
	if !consts.has("DISPLAY_SCENE"): return NODE
	
	return load(consts["DISPLAY_SCENE"])

#region Copy / Paste / Duplicate

## Stores a snapshot of the selected nodes (and of the connections between them) in the clipboard.
func copy_selected_nodes() -> void:	
	var snapshot : Dictionary = _capture_selection()
	if current_graph==null or snapshot["nodes"].is_empty(): return
	
	_clipboard = snapshot

## Copies the selected nodes, then deletes them.
func _on_cut_nodes_request() -> void:
	copy_selected_nodes()
	var names : Array[StringName] = _get_selected_node_names()
	if names.is_empty(): return
	
	_on_delete_nodes_request(names, "Cut")

## Pastes the clipboard with its top-left corner at the mouse (or slightly offset from the originals if the mouse is outside the graph).
func _on_paste_nodes_request() -> void:
	var offset : Vector2 = DUPLICATE_OFFSET
	var mouse : Vector2 = get_local_mouse_position()
	if Rect2(Vector2.ZERO, size).has_point(mouse):
		offset = (mouse + scroll_offset) / zoom - _snapshot_origin(_clipboard)
	_paste_snapshot(_clipboard, offset)

## Duplicates the selected nodes in place (shifted by [constant DUPLICATE_OFFSET]) without touching the clipboard.
func duplicate_selected_nodes() -> void:
	if current_graph == null: return
	_paste_snapshot(_capture_selection(), DUPLICATE_OFFSET)

## Builds a snapshot from the current selection: cloned [BehaviorNode]s plus the connections whose both ends are selected.
func _capture_selection() -> Dictionary:
	var nodes : Array[BehaviorNode] = []
	var names : Dictionary = {}
	for graph_node in _get_selected_nodes():
		nodes.append(_clone_behavior_node(graph_node.node))
		names[StringName(graph_node.node.resource_name)] = true

	var connections : Array[Dictionary] = []
	for c in current_graph.connections:
		if !names.has(StringName(c["from_node"])) or !names.has(StringName(c["to_node"])): continue
		
		connections.append(c.duplicate())
	return {"nodes": nodes, "connections": connections}

## Recreates a snapshot inside [member current_graph], as a single undoable action: every node
## gets a fresh unique name; connections between them are rebuilt from scratch. The new nodes end
## up selected.
func _paste_snapshot(snapshot : Dictionary, offset : Vector2) -> void:
	var nodes : Array = snapshot.get("nodes", [])
	if current_graph == null or nodes.is_empty(): return

	_deselect_all()

	var valid_bb_keys : Array[StringName] = []
	for v in current_graph.blackboard:
		if v != null:
			valid_bb_keys.append(StringName(v.name))

	var cloned : Dictionary = _clone_nodes_and_connections(nodes, snapshot["connections"], offset, valid_bb_keys)
	var copies : Array[BehaviorNode] = cloned["copies"]
	var new_connections : Array[Dictionary] = cloned["connections"]

	var pasted_names : Array[StringName] = []
	for copy in copies:
		pasted_names.append(StringName(copy.resource_name))

	_do_load_nodes(copies)
	_do_connect_many(new_connections)
	_do_select_nodes(pasted_names)

	var action_name : String = "Paste Node" if copies.size() == 1 else "Paste %d Nodes" % copies.size()
	_commit_undo(
		action_name,
		[[&"_do_load_nodes", copies], [&"_do_connect_many", new_connections], [&"_do_select_nodes", pasted_names]],
		[[&"_do_disconnect_many", new_connections], [&"_do_remove_nodes", copies]]
	)

## Loads every not-yet-present node in [param copies] (shared by paste/duplicate's redo and by
## embed_graph's redo: on first commit the nodes are already loaded live by the caller, so this
## only matters on a later redo).
func _do_load_nodes(copies: Array[BehaviorNode]) -> void:
	for copy in copies:
		if has_node(NodePath(copy.resource_name)): continue
		
		load_node(copy, true)

## Undo counterpart of _do_load_nodes.
func _do_remove_nodes(copies: Array[BehaviorNode]) -> void:
	for copy in copies:
		_do_remove_node(StringName(copy.resource_name), copy)

## Selects every named element (used after a paste/duplicate so the result starts selected).
func _do_select_nodes(names: Array[StringName]) -> void:
	for n in names:
		var el := get_node_or_null(NodePath(n))
		if el == null: continue
		
		el.selected = true

## Returns a unique, monotonic node name scoped to [member current_graph].
func _generate_unique_node_name(prefix : String = "n_") -> StringName:
	if current_graph != null:
		var candidate : StringName = current_graph.allocate_node_id(prefix)
		while has_node(NodePath(candidate)):
			candidate = current_graph.allocate_node_id(prefix)
		return candidate
	var fallback := StringName("%s%d" % [prefix, randi_range(10000, 99999)])
	while has_node(NodePath(fallback)):
		fallback = StringName("%s%d" % [prefix, randi_range(10000, 99999)])
	return fallback

## Deep-copies [param source] and strips everything tied to the graph it belonged to (successors), so the copy can be wired up from scratch.
func _clone_behavior_node(source : BehaviorNode) -> BehaviorNode:
	var copy : BehaviorNode = source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as BehaviorNode
	copy._next_ref.clear()
	for condition in copy.conditions:
		condition["next"] = null
	if copy is BehaviorSequenceBlock:
		for step in (copy as BehaviorSequenceBlock).steps:
			if step != null:
				step._next_ref.clear()
	return copy

func _clone_nodes_and_connections(sources: Array, source_connections: Array, offset: Vector2, valid_bb_keys: Array[StringName] = [], key_aliases: Dictionary = {}) -> Dictionary:
	var name_map : Dictionary = {} # old name -> new name
	var copy_by_name : Dictionary = {} # new name -> BehaviorNode
	var copies : Array[BehaviorNode] = []
	for src : BehaviorNode in sources:
		var copy : BehaviorNode = _clone_behavior_node(src)
		var new_name : StringName = _generate_unique_node_name()
		while name_map.values().has(new_name):
			new_name = _generate_unique_node_name()
		var orig_name := StringName(src.resource_name)
		name_map[orig_name] = new_name
		if key_aliases.has(src):
			name_map[StringName(key_aliases[src])] = new_name
		copy.resource_name = new_name
		copy.position_in_graph = src.position_in_graph + offset
		_unbind_blackboard_properties(copy, valid_bb_keys)
		copy_by_name[new_name] = copy
		copies.append(copy)

	var new_connections : Array[Dictionary] = []
	var added_conn_keys : Dictionary = {}
	var append_remapped_connection := func(from_new: StringName, from_port: int, to_new: StringName, to_port: int) -> void:
		var sig := "%s:%d->%s:%d" % [from_new, from_port, to_new, to_port]
		if added_conn_keys.has(sig):
			return
		added_conn_keys[sig] = true
		new_connections.append(_make_connection(from_new, from_port, to_new, to_port))
		var from_copy : BehaviorNode = copy_by_name.get(from_new, null)
		var to_copy : BehaviorNode = copy_by_name.get(to_new, null)
		if from_copy != null and to_copy != null:
			from_copy.add_next(to_copy, from_port)

	for c in source_connections:
		var from_orig := StringName(c["from_node"])
		var to_orig := StringName(c["to_node"])
		if not name_map.has(from_orig) or not name_map.has(to_orig):
			continue
		append_remapped_connection.call(name_map[from_orig], int(c["from_port"]), name_map[to_orig], int(c["to_port"]))

	return {"copies": copies, "connections": new_connections}

## Top-left corner (graph coordinates) of the bounding box of the snapshot's nodes.
func _snapshot_origin(snapshot : Dictionary) -> Vector2:
	var origin := Vector2(INF, INF)
	for n : BehaviorNode in snapshot.get("nodes", []):
		origin.x = minf(origin.x, n.position_in_graph.x)
		origin.y = minf(origin.y, n.position_in_graph.y)
	return origin if origin.is_finite() else Vector2.ZERO

func _get_selected_nodes() -> Array[BehaviorGraphNodeBase]:
	var ret : Array[BehaviorGraphNodeBase] = []
	for child in get_children():
		var graph_node := child as BehaviorGraphNodeBase
		if graph_node == null or !graph_node.selected: continue
		
		ret.append(graph_node)
	return ret

func _get_selected_node_names() -> Array[StringName]:
	var ret : Array[StringName] = []
	for graph_node in _get_selected_nodes():
		ret.append(StringName(graph_node.name))
	return ret

func _deselect_all() -> void:
	for child in get_children():
		var element := child as GraphElement
		if element == null: continue
		
		element.selected = false

#endregion

#region Frames & embedding

## Padding (graph coordinates) between the top-left corner of the embedded nodes and the frame.
const FRAME_PADDING :Vector2= Vector2(40, 60)

## Copies every node of [param source] (and the connections between them) into [member current_graph], wrapped in a new frame titled after [param source], as a single undoable action. [param source] is never modified.[br]
## When [param inject_missing] is true, blackboard variables from [param source] absent in the host graph are duplicated into [member current_graph]. When [param link_matching] is true, compatible bindings to host blackboard variables are preserved and unbound properties with matching names are auto-linked.[br]
## Access points are skipped unless [param include_access_points] is true; frames nested in [param source] are flattened.
func embed_graph(source: BehaviorGraph, include_access_points: bool = false, link_matching: bool = true, inject_missing: bool = true) -> BehaviorGraphFrame:
	if current_graph == null or source == null:
		return null

	var sources : Array[BehaviorNode] = []
	var key_aliases : Dictionary = {}
	for n_key in source.nodes:
		var src : BehaviorNode = source.nodes[n_key]
		if src == null: continue
		if src.node_category == "access_point_node" and not include_access_points: continue
		
		key_aliases[src] = StringName(n_key)
		sources.append(src)
	
	if sources.is_empty():
		push_warning("Graph \"%s\" has no nodes to embed" % _graph_display_name(source))
		return null

	# Center the copy in the visible area of the graph.
	var bounds := Rect2(sources[0].position_in_graph, Vector2.ZERO)
	for src in sources:
		bounds = bounds.expand(src.position_in_graph)
	var offset : Vector2 = (scroll_offset + size * 0.5) / zoom - bounds.get_center()

	var before_bb : Array = current_graph.blackboard.duplicate()
	var after_bb : Array = before_bb.duplicate()
	var valid_bb_keys : Array[StringName] = []
	var existing_names : Dictionary = {}
	for v in before_bb:
		if v == null:
			continue
		existing_names[v.name] = true
		if link_matching:
			valid_bb_keys.append(v.name)

	var bb_changed : bool = false
	if inject_missing:
		for src_var in source.blackboard:
			if src_var == null or existing_names.has(src_var.name):
				continue
			var dup := src_var.duplicate() as BlackboardVariable
			after_bb.append(dup)
			existing_names[dup.name] = true
			valid_bb_keys.append(dup.name)
			bb_changed = true
		if bb_changed:
			_do_apply_blackboard_changes(after_bb, [])

	var cloned : Dictionary = _clone_nodes_and_connections(sources, source.connections, offset, valid_bb_keys, key_aliases)
	var copies : Array[BehaviorNode] = cloned["copies"]
	var new_connections : Array[Dictionary] = cloned["connections"]
	if link_matching:
		auto_link_nodes(copies, false, &"", false)

	var attached_names : Array[StringName] = []
	for copy in copies:
		attached_names.append(StringName(copy.resource_name))
	var frame_node : BehaviorFrame = _make_frame_resource(_graph_display_name(source), bounds.position + offset - FRAME_PADDING, bounds.size + Vector2(500, 300), attached_names)

	_do_load_nodes(copies)
	_do_connect_many(new_connections)
	var frame : BehaviorGraphFrame = _do_add_frame(frame_node)

	var do_steps : Array = [[&"_do_load_nodes", copies], [&"_do_connect_many", new_connections], [&"_do_add_frame", frame_node]]
	var undo_steps : Array = [[&"_do_remove_frame", frame_node], [&"_do_disconnect_many", new_connections], [&"_do_remove_nodes", copies]]
	if bb_changed:
		do_steps.push_front([&"_do_apply_blackboard_changes", after_bb, []])
		undo_steps.append([&"_do_apply_blackboard_changes", before_bb, []])

	_commit_undo("Embed %s" % _graph_display_name(source), do_steps, undo_steps)

	return frame

## Creates the visual frame for [param frame_node] (already registered in [member current_graph]) and attaches the nodes it lists.
func load_frame(frame_node: BehaviorFrame) -> BehaviorGraphFrame:
	var frame := BehaviorGraphFrame.new()
	add_child(frame)
	move_child(frame, 0) # keep it behind the nodes
	frame.name = frame_node.resource_name
	frame.set_frame(frame_node, self)

	for element_name in frame_node.attached_nodes:
		var element := get_node_or_null(NodePath(element_name)) as BehaviorGraphNodeBase
		if element == null: continue
		
		attach_graph_element_to_frame(element.name, frame.name)
		frame.track(element)
	if frame_node.autoshrink and not frame_node.attached_nodes.is_empty():
		frame.autoshrink_enabled = true
	return frame

## GraphEdit only emits this signal: attaching is up to us.
func _on_elements_linked_to_frame(elements: Array, frame_name: StringName) -> void:
	var frame := get_node_or_null(NodePath(frame_name)) as BehaviorGraphFrame
	if frame == null: return

	var previous_frame_of : Dictionary = {}
	var next_frame_of : Dictionary = {}
	for element_name in elements:
		var element := get_node_or_null(NodePath(element_name)) as BehaviorGraphNodeBase
		if element == null: continue
		var n := StringName(element.name)
		var old_frame := get_element_frame(n) as BehaviorGraphFrame
		previous_frame_of[n] = StringName(old_frame.name) if old_frame != null else &""
		next_frame_of[n] = frame_name

	if next_frame_of.is_empty(): return

	_apply_frame_assignments(next_frame_of)
	_commit_undo("Attach to Frame", [[&"_apply_frame_assignments", next_frame_of]], [[&"_apply_frame_assignments", previous_frame_of]])

## Applies a {node_name -> target_frame_name} map (&"" detaches from the current frame).
func _apply_frame_assignments(assignments: Dictionary) -> void:
	for n in assignments:
		var element := get_node_or_null(NodePath(n)) as GraphElement
		if element == null:
			continue
		var target_name := StringName(assignments[n])
		var current_frame := get_element_frame(n) as BehaviorGraphFrame
		if target_name == &"":
			if current_frame != null:
				detach_graph_element_from_frame(n)
				current_frame.untrack(element)
			continue
		var target_frame := get_node_or_null(NodePath(target_name)) as BehaviorGraphFrame
		if target_frame == null:
			continue
		if current_frame != null and current_frame != target_frame:
			detach_graph_element_from_frame(n)
			current_frame.untrack(element)
		attach_graph_element_to_frame(n, target_name)
		target_frame.track(element)
	_sync_frame_attachments()

## Writes the live attachments of every frame back into its [BehaviorFrame], so they get saved with the graph.
func _sync_frame_attachments() -> void:
	for child in get_children():
		var frame := child as BehaviorGraphFrame
		if frame == null or frame.frame == null: continue
		
		var attached : Array[StringName] = []
		for element_name in get_attached_nodes_of_frame(frame.name):
			attached.append(element_name)
		frame.frame.attached_nodes = attached

func _unbind_blackboard_properties(node: BehaviorNode, keep_if_in: Array[StringName] = []) -> void:
	for prop in node._blackboard_bindings.keys().duplicate():
		var bb_key := StringName(node._blackboard_bindings[prop])
		if keep_if_in.has(bb_key):
			var bb_var : BlackboardVariable = current_graph.get_blackboard_property(bb_key) if current_graph != null else null
			var p_type : Variant = node.get_node_property_info(prop, "type")
			if bb_var != null and (p_type == null or BG.is_type_compatible(typeof(bb_var.value), int(p_type))):
				continue
		node.set_node_property_blackboard_key(prop)
	if node.decorator.has("blackboard_key"):
		var dec_key := StringName(node.decorator.get("blackboard_key", &""))
		if dec_key != &"":
			var dec_var : BlackboardVariable = current_graph.get_blackboard_property(dec_key) if (current_graph != null and keep_if_in.has(dec_key)) else null
			if dec_var == null or not BG.is_type_compatible(typeof(dec_var.value), TYPE_BOOL):
				node.decorator["blackboard_key"] = &""
	if node is BehaviorSequenceBlock:
		for step in (node as BehaviorSequenceBlock).steps:
			if step != null:
				_unbind_blackboard_properties(step, keep_if_in)

func _graph_display_name(graph: BehaviorGraph) -> String:
	if graph.resource_name != "": return graph.resource_name
	if graph.resource_path != "": return graph.resource_path.get_file().get_basename()
	
	return "Embedded Graph"

func _make_frame_resource(frame_title: String, pos: Vector2, frame_sz: Vector2, attached: Array[StringName] = []) -> BehaviorFrame:
	var f := BehaviorFrame.new()
	f.resource_name = _generate_unique_node_name("_GraphFrame_")
	f.frame_title = frame_title
	f.position_in_graph = pos
	f.frame_size = frame_sz
	f.attached_nodes = attached
	return f

## Creates a new frame around the currently selected nodes, as a single undoable action. Nodes
## that already belong to another frame are moved to the new one (an element can only be in one
## frame). Returns the new frame, or [code]null[/code] if nothing is selected.
func create_frame_from_selection(frame_title: String = "Frame") -> BehaviorGraphFrame:
	if current_graph == null: return null
	
	var selected : Array[BehaviorGraphNodeBase] = _get_selected_nodes()
	if selected.is_empty():
		push_warning("Select at least one node to create a frame")
		return null

	# Bounding box of the real on-screen rectangles of the selected nodes.
	var bounds := Rect2(selected[0].position_offset, selected[0].size)
	for graph_node in selected:
		bounds = bounds.merge(Rect2(graph_node.position_offset, graph_node.size))

	var previous_frame_of : Dictionary = {}
	var detach_map : Dictionary = {}
	var attached : Array[StringName] = []
	for graph_node in selected:
		var n := StringName(graph_node.name)
		var old_frame := get_element_frame(n) as BehaviorGraphFrame
		previous_frame_of[n] = StringName(old_frame.name) if old_frame != null else &""
		detach_map[n] = &""
		attached.append(n)
	var frame_node : BehaviorFrame = _make_frame_resource(frame_title, bounds.position - FRAME_PADDING, bounds.size + FRAME_PADDING * 2.0, attached)

	_apply_frame_assignments(detach_map)
	var frame : BehaviorGraphFrame = _do_add_frame(frame_node)
	_sync_frame_attachments()
	frame.focus_title()

	_commit_undo(
		"Create Frame",
		[[&"_apply_frame_assignments", detach_map], [&"_do_add_frame", frame_node], [&"_sync_frame_attachments"]],
		[[&"_do_remove_frame", frame_node], [&"_apply_frame_assignments", previous_frame_of]]
	)

	return frame

## Detaches every selected node from the frame it belongs to, as a single undoable action.
func detach_selected_nodes_from_frame() -> void:
	if current_graph == null: return
	_detach_names_from_frame(_get_selected_node_names())

## Detaches a single node from its frame (used by the info panel's "Free from Frame" button).
func detach_node_from_frame(element_name: StringName) -> void:
	if current_graph == null: return
	_detach_names_from_frame([StringName(element_name)])

func _detach_names_from_frame(names: Array[StringName]) -> void:
	var previous_frame_of : Dictionary = {}
	var detach_map : Dictionary = {}
	for n in names:
		var frame := get_element_frame(n) as BehaviorGraphFrame
		if frame == null: continue
		previous_frame_of[n] = StringName(frame.name)
		detach_map[n] = &""
	
	if previous_frame_of.is_empty(): return

	_apply_frame_assignments(detach_map)
	_commit_undo("Detach From Frame", [[&"_apply_frame_assignments", detach_map]], [[&"_apply_frame_assignments", previous_frame_of]])

#endregion

#region Move tracking

## Positions of every selected element (name -> position_offset) captured at the start of a drag,
## used by _on_end_node_move to build a single undoable "move" action.
var _move_start_positions : Dictionary = {}

func _on_begin_node_move() -> void:
	_move_start_positions.clear()
	_clear_snap_tracking()
	var selected_single : BehaviorGraphNodeBase = null
	for child in get_children():
		var element := child as GraphElement
		if element == null or !element.selected: continue
		_move_start_positions[StringName(element.name)] = element.position_offset
		if element is BehaviorGraphNodeBase:
			selected_single = element as BehaviorGraphNodeBase
	if _move_start_positions.size() == 1 and selected_single != null and selected_single.node != null \
			and selected_single.node.input and selected_single.node.output and selected_single.node.conditions.is_empty() and not selected_single.node.is_starting_node:
		_snap_dragged = selected_single
		BG.set_signal(_snap_dragged.position_offset_changed, _on_dragged_node_moved, true)

func _on_dragged_node_moved() -> void:
	if _snap_dragged == null or not is_instance_valid(_snap_dragged):
		return
	_snap_target = BehaviorGraphSequenceBlock.find_snap_target(self, _snap_dragged)
	if _snap_target.is_empty() and get_connection_list_from_node(_snap_dragged.name).is_empty():
		var center_vp : Vector2 = _snap_dragged.position + _snap_dragged.size * 0.5 * zoom
		_wire_drop_target = BehaviorGraphLayout.find_wire_near_point(self, center_vp, StringName(_snap_dragged.name), _connections_style, _orientation)
	else:
		_wire_drop_target.clear()
	queue_condition_labels_redraw()

func _clear_snap_tracking() -> void:
	if _snap_dragged != null and is_instance_valid(_snap_dragged):
		BG.set_signal(_snap_dragged.position_offset_changed, _on_dragged_node_moved, false)
	_snap_dragged = null
	var had_preview : bool = not _snap_target.is_empty() or not _wire_drop_target.is_empty()
	_snap_target.clear()
	_wire_drop_target.clear()
	if had_preview:
		queue_condition_labels_redraw()

func _on_end_node_move() -> void:
	var start : Dictionary = _move_start_positions
	_move_start_positions = {}
	var dragged : BehaviorGraphNodeBase = _snap_dragged
	var snap : Dictionary = _snap_target.duplicate()
	var wire_drop : Dictionary = _wire_drop_target.duplicate()
	_clear_snap_tracking()

	if not snap.is_empty() and dragged != null and is_instance_valid(dragged) and start.has(StringName(dragged.name)):
		# Restore pre-drag position on the resource so Undo returns the node to where the drag started.
		dragged.node.position_in_graph = start[StringName(dragged.name)]
		var target := snap["target"] as BehaviorGraphNodeBase
		if target != null and is_instance_valid(target):
			if snap["mode"] == &"merge":
				var ordered : Array[BehaviorGraphNodeBase] = []
				if bool(snap["insert_before"]):
					ordered = [dragged, target]
				else:
					ordered = [target, dragged]
				BehaviorGraphSequenceBlock.merge_linear_nodes(self, ordered)
				return
			elif snap["mode"] == &"insert" and target is BehaviorGraphSequenceBlock:
				BehaviorGraphSequenceBlock.insert_into_block(self, dragged, target as BehaviorGraphSequenceBlock, int(snap["index"]))
				return

	if not wire_drop.is_empty() and dragged != null and is_instance_valid(dragged) and start.has(StringName(dragged.name)):
		var orig : Dictionary = wire_drop["connection"]
		var dragged_name : StringName = StringName(dragged.name)
		var split_conns : Array[Dictionary] = [
			_make_connection(StringName(orig["from_node"]), int(orig["from_port"]), dragged_name, 0),
			_make_connection(dragged_name, 0, StringName(orig["to_node"]), int(orig["to_port"])),
		]
		var end_map : Dictionary = {dragged_name: dragged.position_offset}
		_do_disconnect(orig)
		_do_connect_many(split_conns)
		_commit_undo(
			"Insert on Wire",
			[[&"_apply_positions", end_map], [&"_do_disconnect", orig], [&"_do_connect_many", split_conns]],
			[[&"_do_disconnect_many", split_conns], [&"_do_connect", orig], [&"_apply_positions", start]]
		)
		return

	if start.is_empty(): return

	var end : Dictionary = {}
	var moved : bool = false
	for n in start:
		var element := get_node_or_null(NodePath(n)) as GraphElement
		if element == null: continue
		
		end[n] = element.position_offset
		if (end[n] as Vector2).is_equal_approx(start[n]): continue
		moved = true
	if not moved: return

	_commit_undo("Move", [[&"_apply_positions", end]], [[&"_apply_positions", start]])

## Recomputes live reachability (BFS from entry points) and per-node error/warning badges without any _process() polling.
func _refresh_validation() -> void:
	if current_graph == null:
		return
	var reachable : Dictionary = {}
	var queue : Array[StringName] = []
	for key : StringName in current_graph.nodes:
		var bn : BehaviorNode = current_graph.nodes[key]
		if bn != null and bn.is_starting_node:
			reachable[key] = true
			queue.append(key)
	var head : int = 0
	while head < queue.size():
		var curr : BehaviorNode = current_graph.nodes.get(queue[head], null)
		head += 1
		if curr == null:
			continue
		for nxt : StringName in curr._next_ref:
			if nxt != &"" and not reachable.has(nxt):
				reachable[nxt] = true
				queue.append(nxt)
		for cond in curr.conditions:
			var cn : StringName = StringName(cond["next"]) if cond["next"] else &""
			if cn != &"" and not reachable.has(cn):
				reachable[cn] = true
				queue.append(cn)

	for child in get_children():
		var gn := child as BehaviorGraphNodeBase
		if gn == null or gn.node == null:
			continue
		var issues : Array = _collect_node_validation(gn.node)
		var unreachable : bool = not reachable.has(StringName(gn.name)) and gn.node.node_category != "comment_node"
		gn.apply_validation(int(issues[0]), String(issues[1]), unreachable)

## Returns [severity:int (0=ok, 1=warning, 2=error), message:String] for [param bn] (recursing into SequenceBlock steps).
func _collect_node_validation(bn: BehaviorNode) -> Array:
	var severity : int = 0
	var msgs : PackedStringArray = PackedStringArray()

	for prop_name : StringName in bn._blackboard_bindings:
		var bb_key : StringName = bn._blackboard_bindings[prop_name]
		var bb_var : BlackboardVariable = current_graph.get_blackboard_property(bb_key)
		if bb_var == null:
			severity = 2
			msgs.append("Error: missing blackboard key '%s' on '%s'" % [bb_key, prop_name])
		else:
			var p_type : Variant = bn.get_node_property_info(prop_name, "type")
			if p_type != null and not BG.is_type_compatible(typeof(bb_var.value), int(p_type)):
				severity = 2
				msgs.append("Error: blackboard key '%s' has incompatible type for '%s'" % [bb_key, prop_name])

	if String(bn.decorator.get("type", "none")) == "condition":
		var dec_key := StringName(bn.decorator.get("blackboard_key", &""))
		if dec_key != &"":
			var dec_var : BlackboardVariable = current_graph.get_blackboard_property(dec_key)
			if dec_var == null or typeof(dec_var.value) != TYPE_BOOL:
				severity = 2
				msgs.append("Error: decorator condition key '%s' missing or not bool" % dec_key)

	if "subgraph" in bn and bn.get(&"subgraph") == null:
		severity = 2
		msgs.append("Error: no subgraph assigned")

	for p in bn.get_behavior_property_list():
		if int(p["type"]) == TYPE_NODE_PATH:
			var pname := StringName(p["name"])
			if not bn._blackboard_bindings.has(pname):
				var val : Variant = bn.get(pname)
				if val == null or (val is NodePath and val == NodePath("")):
					severity = maxi(severity, 1)
					msgs.append("Warning: empty NodePath '%s'" % pname)

	if bn is BehaviorSequenceBlock:
		for i in (bn as BehaviorSequenceBlock).steps.size():
			var step : BehaviorNode = (bn as BehaviorSequenceBlock).steps[i]
			if step == null:
				continue
			var sub : Array = _collect_node_validation(step)
			if int(sub[0]) > 0:
				severity = maxi(severity, int(sub[0]))
				msgs.append("Step #%d — %s" % [i + 1, String(sub[1])])

	return [severity, "\n".join(msgs)]

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type") == &"begraph_step"

func _drop_data(at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(at_position, data):
		return
	var drop_pos : Vector2 = (at_position + scroll_offset) / zoom
	BehaviorGraphSequenceBlock.detach_step(self, StringName(data["block"]), int(data["index"]), drop_pos)

## Applies a name -> position_offset map. Relies on position_offset_changed (already connected in
## BehaviorGraphNodeBase/BehaviorGraphFrame) to keep node.position_in_graph / frame.position_in_graph
## in sync - nothing else needs touching here.
func _apply_positions(positions: Dictionary) -> void:
	for n in positions:
		var element := get_node_or_null(NodePath(n)) as GraphElement
		if element == null: continue
		element.position_offset = positions[n]

#endregion

func _is_in_input_hotzone(in_node: Object, in_port: int, _mouse_position: Vector2) -> bool:
	var gn := in_node as BehaviorGraphNodeBase
	if gn == null:
		return false
	return BehaviorGraphLayout.is_in_port_hotzone(gn, in_port, true, false, zoom, _orientation)

func _is_in_output_hotzone(in_node: Object, in_port: int, _mouse_position: Vector2) -> bool:
	var gn := in_node as BehaviorGraphNodeBase
	if gn == null:
		return false
	return BehaviorGraphLayout.is_in_port_hotzone(gn, in_port, false, gn.is_multi_output_port(false), zoom, _orientation)

func _get_connection_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	queue_condition_labels_redraw()
	return BehaviorGraphLayout.build_connection_line(self, from_position, to_position, _connections_style, _orientation)
