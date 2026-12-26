@tool
## Main [EditorPlugin] script for the BeGraph addon: registers the bottom dock used to edit [BehaviorGraph] resources, keeps a set of [ProjectSettings] (node category colors, blackboard-binding colors, node script path) in sync, wires up the dock's save/save-as/close buttons, and registers the live graph debugger ([BehaviorGraphDebuggerPlugin] + the [BehaviorGraphDebugBridge] autoload).[br]
## The dock is added once, right away in [method _enter_tree], and stays available for the whole editor session: a [BehaviorGraph] becomes editable only through the dock's own "New"/"Load" buttons, never automatically because it (or a resource embedding it) was selected/inspected elsewhere.
extends EditorPlugin

## The dock container added to the editor via [method EditorPlugin.add_dock].
var dock : EditorDock
## The root [Control] instantiated from [code]BeGraphDock.tscn[/code], containing the actual graph editor UI.
var begraph_dock : Control

var _pending_graph : BehaviorGraph = null
var _pending_breadcrumbs : Array[String] = []

var _confirm_dialog : ConfirmationDialog

## The editor-side half of the live graph debugger, added to the Debugger bottom panel while this plugin is active.
var _debugger_plugin : BehaviorGraphDebuggerPlugin
var _inspector_guard : _DiskGraphGuardPlugin

class _DiskGraphGuardPlugin extends EditorInspectorPlugin:
	var get_working_graph : Callable
	var open_graph : Callable

	func _can_handle(object: Object) -> bool:
		return object is BehaviorGraph and object != get_working_graph.call()

	func _parse_begin(object: Object) -> void:
		var btn := Button.new()
		btn.text = "Open in BeGraph Editor"
		btn.pressed.connect(open_graph.bind(object))
		add_custom_control(btn)

	func _parse_property(object: Object, _type: Variant.Type, _name: String, _hint: PropertyHint, _hint_str: String, _usage: int, _wide: bool) -> bool:
		return _can_handle(object)

const SETTINGS : Dictionary[String,Variant]={
	"BeGraph/colors/null_variable_color": Color(1.0, 0.0, 0.235, 1.0),
	"BeGraph/colors/node_colors/action_node/background": Color(0.161, 0.161, 0.161, 1.0),
	"BeGraph/colors/node_colors/action_node/border":Color(0.824, 0.784, 0.745, 1.0),
	"BeGraph/colors/node_colors/access_point_node/background": Color(0.075, 0.161, 0.157, 1.0),
	"BeGraph/colors/node_colors/access_point_node/border": Color(0.467, 1.0, 0.6, 1.0),
	"BeGraph/colors/node_colors/control_flow_node/background": Color(0.224, 0.196, 0.31, 1.0),
	"BeGraph/colors/node_colors/control_flow_node/border":Color(0.706, 0.58, 0.953, 1.0),
	"BeGraph/colors/node_colors/comment_node/background": Color(0.56, 0.43, 0.235, 0.784),
	"BeGraph/colors/node_colors/comment_node/border":Color(0.79, 0.564, 0.269, 1.0),
	"BeGraph/colors/node_colors/run_subgraph_node/background": Color(0.176, 0.118, 0.118, 1.0),
	"BeGraph/colors/node_colors/run_subgraph_node/border": Color(0.58, 0.161, 0.169, 1.0),
	"BeGraph/colors/graph_editor/allowed_variable/background":Color(0.149, 0.176, 0.145, 1.0),
	"BeGraph/colors/graph_editor/allowed_variable/border":Color(0.267, 0.475, 0.239, 1.0),
	"BeGraph/colors/graph_editor/not_allowed_variable/background":Color(0.176, 0.118, 0.118, 1.0),
	"BeGraph/colors/graph_editor/not_allowed_variable/border":Color(0.58, 0.161, 0.169, 1.0),
	"BeGraph/general_settings/custom_categories": [] as PackedStringArray,
	"BeGraph/general_settings/custom_nodes_paths":[] as PackedStringArray,
	"BeGraph/general_settings/runtime_debug_overlay_enabled": false,
	"BeGraph/hotkeys/runtime_debug_overlay_toggle_key": "F3",
	"BeGraph/hotkeys/focus_graph_key": "F",
	"BeGraph/hotkeys/toggle_mute_key": "M",
	"BeGraph/hotkeys/toggle_breakpoint_key": "B",
	"BeGraph/hotkeys/create_comment_key": "C",
	"BeGraph/hotkeys/create_print_key": "P",
	"BeGraph/hotkeys/create_print_string_key": "S",
	"BeGraph/hotkeys/create_push_error_key": "E",
	"BeGraph/hotkeys/create_push_warning_key": "W",
	"BeGraph/hotkeys/toggle_frame_key": "G",
	"BeGraph/hotkeys/toggle_info_panel_key": "I",
	"BeGraph/hotkeys/auto_layout_key": "L",
	"BeGraph/hotkeys/open_node_menu_key": "Space",
	"BeGraph/hotkeys/auto_link_variables_key": "Alt+K",
	"BeGraph/hotkeys/add_and_auto_link_variables_key": "Alt+Shift+K",
	"BeGraph/hotkeys/clear_variable_links_key": "Alt+U",
	"BeGraph/graph_settings/graph_grid_style": 1,
	"BeGraph/graph_settings/graph_connections_style": 0,
	"BeGraph/graph_settings/graph_orientation": 0,
	"BeGraph/graph_settings/auto_link_variables_on_create": 1,
	"BeGraph/graph_settings/auto_connect_on_create": false,
	"BeGraph/graph_settings/auto_connect_on_shortcut": true,
}

const ENUM_SETTING_HINTS : Dictionary[String, String] = {
	"BeGraph/graph_settings/graph_grid_style": "No Grid,Lines,Dots",
	"BeGraph/graph_settings/graph_connections_style": "Smooth,Sharp",
	"BeGraph/graph_settings/graph_orientation": "Vertical,Horizontal",
	"BeGraph/graph_settings/auto_link_variables_on_create": "Off,Auto-link Existing,Add & Auto-link",
}

const NODE_COLORS_PREFIX :String= "BeGraph/colors/node_colors"

## Autoload name under which [constant DEBUG_BRIDGE_SCRIPT_PATH] is registered while this plugin is active.
const DEBUG_BRIDGE_AUTOLOAD_NAME :String= "BeGraphDebugBridge"
## Script driving the runtime side of the live graph debugger; auto-registered as an autoload so agents get streamed to the editor with no manual setup.
const DEBUG_BRIDGE_SCRIPT_PATH :String= "res://addons/BeGraph/Debug/BehaviorGraphDebugBridge.gd"

# Instantiates the dock scene, adds it to the editor immediately (so it's available for the whole
# session, independent of any graph being edited), configures it as a bottom, horizontally- or
# floating-dockable panel, listens for resource deletions in the filesystem dock (to unload a graph
# being edited if its file gets removed), syncs the addon's [ProjectSettings], and registers the
# live graph debugger.
func _enter_tree():
	begraph_dock = preload("res://addons/BeGraph/UI/BeGraphDock.tscn").instantiate()
	dock = EditorDock.new()
	dock.add_child(begraph_dock)
	dock.title = "Behavior Graph"
	dock.default_slot = EditorDock.DOCK_SLOT_BOTTOM
	dock.available_layouts = EditorDock.DOCK_LAYOUT_HORIZONTAL | EditorDock.DOCK_LAYOUT_FLOATING

	_confirm_dialog = ConfirmationDialog.new()
	_confirm_dialog.dialog_text = "Abandon current Behavior Graph without saving changes?"
	_confirm_dialog.ok_button_text = "Save changes and open a new graph"
	_confirm_dialog.cancel_button_text = "Cancel"
	_confirm_dialog.add_button("Do not save changes and open a new graph",true,&"unsave and load")
	_confirm_dialog.custom_action.connect(func(a):
		if a == &"unsave and load": _on_abandon_canceled()
		)
	_confirm_dialog.confirmed.connect(_on_abandon_confirmed)

	EditorInterface.get_base_control().add_child(_confirm_dialog)

	var fs_dock = get_editor_interface().get_file_system_dock()
	fs_dock.files_moved.connect(_on_files_moved)
	var efs := EditorInterface.get_resource_filesystem()
	if efs:
		BG.set_signal(efs.filesystem_changed, _on_filesystem_changed, true)
	BG.set_signal(resource_saved, _on_resource_saved, true)
	_sync_settings()

	_debugger_plugin = BehaviorGraphDebuggerPlugin.new()
	add_debugger_plugin(_debugger_plugin)
	_inspector_guard = _DiskGraphGuardPlugin.new()
	_inspector_guard.get_working_graph = func(): return begraph_dock.loaded_graph
	_inspector_guard.open_graph = func(graph: BehaviorGraph):
		_request_open_graph(graph)
		dock.make_visible()
	add_inspector_plugin(_inspector_guard)
	add_autoload_singleton(DEBUG_BRIDGE_AUTOLOAD_NAME, DEBUG_BRIDGE_SCRIPT_PATH)

	begraph_dock.ready.connect(_connect_dock_buttons, CONNECT_ONE_SHOT)

	# The dock is no longer added/removed depending on what's being edited/selected (see the
	# removed _handles()/_edit()/_make_visible() below): it's simply always present from the
	# moment the plugin is active. A BehaviorGraph only becomes editable here through the dock's
	# own "New"/"Load" buttons.
	add_dock(dock)
	dock.make_visible()

# Removes every [ProjectSettings] entry written by this addon, removes the dock, unregisters the live graph debugger, and disconnects the filesystem-dock signal.
func _exit_tree():
	remove_dock(dock)
	var fs_dock = get_editor_interface().get_file_system_dock()
	fs_dock.files_moved.disconnect(_on_files_moved)
	var efs := EditorInterface.get_resource_filesystem()
	if efs:
		BG.set_signal(efs.filesystem_changed, _on_filesystem_changed, false)
	BG.set_signal(resource_saved, _on_resource_saved, false)
	_confirm_dialog.queue_free()
	dock.queue_free()

	remove_autoload_singleton(DEBUG_BRIDGE_AUTOLOAD_NAME)
	remove_inspector_plugin(_inspector_guard)
	_inspector_guard = null
	remove_debugger_plugin(_debugger_plugin)
	_debugger_plugin = null

func _handles(object: Object) -> bool:
	return object is BehaviorGraph and begraph_dock.loaded_graph != null \
		and object != begraph_dock.loaded_graph and object.resource_path != "" \
		and object.resource_path == begraph_dock.loaded_source_path

func _edit(_object: Object) -> void:
	EditorInterface.edit_resource.call_deferred(begraph_dock.loaded_graph)

func _save_external_data() -> void:
	if begraph_dock.is_dirty and begraph_dock.loaded_source_path != "":
		_save_working_to(begraph_dock.loaded_source_path)

func _connect_dock_buttons() -> void:
	begraph_dock.save_button.pressed.connect(_on_save_pressed)
	begraph_dock.save_as_button.pressed.connect(_save_loaded_graph.bind(Callable(), true))
	begraph_dock.new_button.pressed.connect(_on_new_pressed)
	begraph_dock.intro_new_button.pressed.connect(_on_new_pressed)
	begraph_dock.load_button.pressed.connect(_on_load_pressed)
	begraph_dock.intro_load_button.pressed.connect(_on_load_pressed)
	begraph_dock.embed_button.pressed.connect(_on_embed_pressed)
	begraph_dock.graph_edit.save_requested.connect(_on_save_requested)
	begraph_dock.graph_edit.open_subgraph_requested.connect(_on_open_subgraph_requested)
	begraph_dock.breadcrumb_clicked.connect(_on_breadcrumb_clicked)

## Callback for [signal EditorFileSystem.filesystem_changed]: unloads the currently edited graph if its file no longer exists on disk.
func _on_filesystem_changed() -> void:
	if begraph_dock.loaded_source_path != "" and not FileAccess.file_exists(begraph_dock.loaded_source_path):
		begraph_dock.load_graph(null)

func _on_resource_saved(resource: Resource) -> void:
	if resource is GDScript and resource.resource_path != "" and begraph_dock != null and begraph_dock.graph_edit != null:
		begraph_dock.graph_edit.invalidate_node_script(resource.resource_path)

func _on_files_moved(old_file: String, new_file: String) -> void:
	if begraph_dock.loaded_source_path == old_file:
		begraph_dock.loaded_source_path = new_file
		begraph_dock.refresh_label()

func _on_embed_pressed() -> void:
	if begraph_dock.loaded_graph == null:
		push_error("Open a Behavior Graph before embedding another one into it")
		return
	_open_file_dialog(EditorFileDialog.FILE_MODE_OPEN_FILE, func(path: String, opts: Dictionary):
		var res := load(path)
		if res is BehaviorGraph:
			begraph_dock.graph_edit.embed_graph(
				res,
				false,
				bool(opts.get("Link matching blackboard variables", true)),
				bool(opts.get("Inject missing blackboard variables", true))
			)
		else:
			push_error("\"%s\" is not a valid Behavior Graph" % path)
	, [
		["Link matching blackboard variables", 1],
		["Inject missing blackboard variables", 1],
	])

#region Graph opening / saving

func _request_open_graph(new_graph: BehaviorGraph, force_reload: bool = false, breadcrumbs: Array[String] = []) -> void:
	if begraph_dock.loaded_graph == null or new_graph == null:
		_apply_open_graph(new_graph, breadcrumbs)
		return

	var same_graph : bool = (new_graph == begraph_dock.loaded_graph) \
		or (new_graph.resource_path != "" and new_graph.resource_path == begraph_dock.loaded_source_path)
	if same_graph:
		if force_reload:
			_apply_open_graph(new_graph, breadcrumbs)
		else:
			begraph_dock.edit_graph()
		return

	if not begraph_dock.is_dirty:
		_apply_open_graph(new_graph, breadcrumbs)
		return

	_pending_graph = new_graph
	_pending_breadcrumbs = breadcrumbs.duplicate()
	_confirm_dialog.popup_centered()

func _apply_open_graph(graph: BehaviorGraph, breadcrumbs: Array[String]) -> void:
	begraph_dock.load_graph(graph)
	var target_crumbs : Array[String] = []
	if graph != null:
		target_crumbs = breadcrumbs
	begraph_dock.set_breadcrumbs(target_crumbs)

func _on_abandon_confirmed() -> void:
	var graph : BehaviorGraph = _pending_graph
	var crumbs : Array[String] = _pending_breadcrumbs
	_pending_graph = null
	_pending_breadcrumbs = []
	_save_loaded_graph(func(): _apply_open_graph(graph, crumbs))

func _on_abandon_canceled() -> void:
	var graph : BehaviorGraph = _pending_graph
	var crumbs : Array[String] = _pending_breadcrumbs
	_pending_graph = null
	_pending_breadcrumbs = []
	_apply_open_graph(graph, crumbs)
	_confirm_dialog.hide()

func _on_open_subgraph_requested(sub_path: String) -> void:
	var res := load(sub_path)
	if res is not BehaviorGraph:
		push_error("\"%s\" is not a valid Behavior Graph" % sub_path)
		return
	var next_crumbs : Array[String] = begraph_dock.get_breadcrumbs()
	if begraph_dock.loaded_source_path != "":
		next_crumbs.append(begraph_dock.loaded_source_path)
	_request_open_graph(res as BehaviorGraph, false, next_crumbs)

func _on_breadcrumb_clicked(index: int) -> void:
	var crumbs : Array[String] = begraph_dock.get_breadcrumbs()
	if index < 0 or index >= crumbs.size():
		return
	var res := load(crumbs[index])
	if res is BehaviorGraph:
		var next_crumbs : Array[String] = []
		for i in index:
			next_crumbs.append(crumbs[i])
		_request_open_graph(res as BehaviorGraph, false, next_crumbs)

func _on_save_requested(save_as: bool) -> void:
	if save_as:
		_save_loaded_graph(Callable(), true)
	else:
		_on_save_pressed()

func _save_loaded_graph(on_saved: Callable = Callable(), force_dialog: bool = false) -> void:
	if begraph_dock.loaded_graph == null:
		return
	var path : String = begraph_dock.loaded_source_path
	if not force_dialog and path != "" and ResourceLoader.exists(path):
		if _save_working_to(path) and on_saved.is_valid():
			on_saved.call()
		return
	_open_file_dialog(EditorFileDialog.FILE_MODE_SAVE_FILE, func(chosen: String):
		if _save_working_to(chosen) and on_saved.is_valid():
			on_saved.call()
	)

func _on_save_pressed() -> void:
	_save_loaded_graph(func(): print("saved %s" % begraph_dock.loaded_source_path))

func _on_new_pressed() -> void:
	_open_file_dialog(EditorFileDialog.FILE_MODE_SAVE_FILE, func(path: String):
		if BG.save_working_copy(BehaviorGraph.new(), null, path) == OK:
			EditorInterface.get_resource_filesystem().scan()
			var created := ResourceLoader.load(path) as BehaviorGraph
			if created != null:
				_request_open_graph(created, true)
	)

func _on_load_pressed() -> void:
	_open_file_dialog(EditorFileDialog.FILE_MODE_OPEN_FILE, func(path: String):
		var res := load(path)
		if res is BehaviorGraph:
			_request_open_graph(res)
		else:
			push_error("\"%s\" is not a valid Behavior Graph" % path)
	)

## Creates an EditorFileDialog (.tres), shows it (with optional checkbox [param options] as [code][label, default_idx][/code] pairs) and frees it automatically when closed.
func _open_file_dialog(mode: EditorFileDialog.FileMode, on_selected: Callable, options: Array = []) -> void:
	var d := EditorFileDialog.new()
	d.file_mode = mode
	d.access = EditorFileDialog.ACCESS_RESOURCES
	d.add_filter("*.tres", "Behavior Graph")
	if mode == EditorFileDialog.FILE_MODE_SAVE_FILE:
		d.current_file = "NewBehaviorGraph.tres"
	for opt in options:
		d.add_option(String(opt[0]), PackedStringArray(), int(opt[1]))
	d.file_selected.connect(func(path: String):
		if options.is_empty():
			on_selected.call(path)
		else:
			on_selected.call(path, d.get_selected_options())
		d.queue_free()
	)
	d.canceled.connect(d.queue_free)
	EditorInterface.get_base_control().add_child(d)
	d.popup_centered_ratio()

## Saves the dock's working copy to [param path], updates tracking/dirty state, and scans the filesystem.
func _save_working_to(path: String) -> bool:
	var err : Error = BG.save_working_copy(begraph_dock.loaded_graph, begraph_dock.graph_edit, path)
	if err != OK:
		push_error("Couldn't save BehaviorGraph to %s (error %d)" % [path, err])
		return false
	begraph_dock.loaded_source_path = path
	begraph_dock.is_dirty = false
	begraph_dock.refresh_label()
	EditorInterface.get_resource_filesystem().scan()
	return true

#endregion
#region SETTINGS

## Writes every [ProjectSettings] entry owned by this addon: the node-scripts path, the null-variable color, the custom-categories list, the blackboard drag/drop colors, and the background/border colors for every base and custom node category. [br]
## Clears settings in the process if [param remove_all] is [code]true[/code]).
func _sync_settings() -> void:
	for key in SETTINGS:
		var has_enum : bool = ENUM_SETTING_HINTS.has(key)
		_write_setting(
			key,
			SETTINGS[key],
			PROPERTY_HINT_ENUM if has_enum else PROPERTY_HINT_NONE,
			ENUM_SETTING_HINTS[key] if has_enum else ""
		)
	
	for key in ProjectSettings.get_setting("BeGraph/general_settings/custom_categories"):
		if !ProjectSettings.has_setting(key):
			_write_setting(NODE_COLORS_PREFIX+"/"+key+"/background",Color(1.0, 1.0, 1.0, 1.0))
			_write_setting(NODE_COLORS_PREFIX+"/"+key+"/border",Color(0.0, 0.0, 0.0, 1.0))

## Sets [param key] to [param default_value] in [ProjectSettings] (unless it already exists and [param overwrite] is [code]false[/code]), registers its initial value and property info (with the given [param hint] and [param hint_string]), and marks it as a "basic" setting so it's visible without enabling advanced settings.
func _write_setting(key: String, default_value, hint: int = PROPERTY_HINT_NONE, hint_string: String = "", overwrite: bool = false) -> void:
	if overwrite or not ProjectSettings.has_setting(key):
		ProjectSettings.set_setting(key, default_value)
	ProjectSettings.set_initial_value(key, default_value)
	ProjectSettings.add_property_info({
		"name": key,
		"type": typeof(default_value),
		"hint": hint,
		"hint_string": hint_string,
	})
	ProjectSettings.set_as_basic(key, true)

#endregion
