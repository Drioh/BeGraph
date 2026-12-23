@tool
extends PanelContainer
## Root control of the BeGraph bottom dock: hosts the toolbar (edit/save/save-as/close buttons) and the [BehaviorGraphEdit] used to visually edit the currently loaded [BehaviorGraph].

## Label showing the name/path of the currently loaded [member loaded_graph].
@onready var graph_label: Label = %GraphLabel
## Button that opens [member loaded_graph] in the main editor inspector.
@onready var edit_button: Button = %EditButton

## Button that creates a new Behavior Graph
@onready var new_button: Button = %NewButton
## Button that loads a Behavior Graph
@onready var load_button: Button = %LoadButton

@onready var embed_button: Button = %EmbedButton

@onready var graph_container: VBoxContainer = %GraphContainer
@onready var intro_container: VBoxContainer = %IntroContainer
@onready var intro_new_button: Button = %IntroNewButton
@onready var intro_load_button: Button = %IntroLoadButton

## Button that saves [member loaded_graph] to its existing resource path.
@onready var save_button: Button = %SaveButton
## Button that opens a file dialog to save [member loaded_graph] to a new path.
@onready var save_as_button: Button = %SaveAsButton

@onready var info_button: Button = %InfoButton
## The [BehaviorGraphEdit] instance used to visually edit [member loaded_graph].
@onready var graph_edit: BehaviorGraphEdit = %GraphEdit

@onready var info_panel: PanelContainer = %InfoPanel
## Working copy of the [BehaviorGraph] currently being edited, or [code]null[/code] if none is loaded.
var loaded_graph : BehaviorGraph = null
## Disk path of the source [BehaviorGraph] (since the working copy has an empty [member Resource.resource_path]).
var loaded_source_path : String = ""
signal breadcrumb_clicked(index: int)

## True while [member loaded_graph] has unsaved changes.
var is_dirty : bool = false:
	set(v):
		if is_dirty == v: return
		is_dirty = v
		refresh_label()

var _breadcrumb_stack : Array[String] = []
var _breadcrumb_bar : HBoxContainer = null

## Connects [member edit_button] to [method edit_graph].
func _ready() -> void:
	edit_button.pressed.connect(edit_graph)
	info_button.pressed.connect(func(): info_panel.visible = info_button.button_pressed)
	graph_edit.selected_node_changed.connect(_on_selected_node_changed)
	graph_edit.inspect_node_requested.connect(func(_n): info_button.button_pressed = true; info_panel.visible = true)
	graph_edit.toggle_info_panel_requested.connect(func(): info_button.button_pressed = not info_button.button_pressed; info_panel.visible = info_button.button_pressed)
	graph_edit.graph_modified.connect(_mark_dirty)
	graph_edit.graph_modified.connect(info_panel.refresh_graph_state)
	info_panel.graph_edit = graph_edit
	_breadcrumb_bar = HBoxContainer.new()
	_breadcrumb_bar.add_theme_constant_override("separation", 4)
	_breadcrumb_bar.visible = false
	graph_container.add_child(_breadcrumb_bar)
	graph_container.move_child(_breadcrumb_bar, 1)
	graph_container.visible = false
	intro_container.visible = true

func _exit_tree() -> void:
	if loaded_graph != null:
		BG.set_signal(loaded_graph.changed, _mark_dirty, false)

func _mark_dirty() -> void:
	is_dirty = loaded_graph != null

## Opens [member loaded_graph] (the isolated working copy) in the main editor's inspector.
func edit_graph() -> void:
	if loaded_graph != null:
		EditorInterface.edit_resource(loaded_graph)

## Loads an isolated working copy of [param source] into the dock without mutating the on-disk resource. Passing [code]null[/code] unloads the current graph and returns to the intro view.
func load_graph(source: BehaviorGraph) -> void:
	if loaded_graph != null:
		BG.set_signal(loaded_graph.changed, _mark_dirty, false)

	loaded_source_path = source.resource_path if source != null else ""
	loaded_graph = source.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as BehaviorGraph if source != null else null
	if loaded_graph != null:
		loaded_graph.resource_name = source.resource_name
		loaded_graph.blackboard = loaded_graph.blackboard # wires BlackboardVariable.changed -> loaded_graph.changed
		BG.set_signal(loaded_graph.changed, _mark_dirty, true)
	graph_edit.set_graph(loaded_graph)
	is_dirty = false
	refresh_label()
	EditorInterface.edit_resource(loaded_graph)
	graph_container.visible = loaded_graph != null
	intro_container.visible = loaded_graph == null
	if loaded_graph == null and _breadcrumb_bar != null:
		_breadcrumb_stack.clear()
		_breadcrumb_bar.visible = false

func refresh_label() -> void:
	if loaded_graph == null:
		graph_label.text = "Loaded Behavior Graph:"
		return
	var graph_info : String = loaded_graph.resource_name if loaded_graph.resource_name != "" else (loaded_source_path if loaded_source_path != "" else "(unsaved)")
	graph_label.text = "Loaded Behavior Graph: %s%s" % [graph_info, " *" if is_dirty else ""]

func get_breadcrumbs() -> Array[String]:
	return _breadcrumb_stack.duplicate()

func set_breadcrumbs(parents: Array[String]) -> void:
	_breadcrumb_stack = parents.duplicate()
	if _breadcrumb_bar == null:
		return
	BG.clear_children(_breadcrumb_bar)
	if _breadcrumb_stack.is_empty() or loaded_graph == null:
		_breadcrumb_bar.visible = false
		return
	_breadcrumb_bar.visible = true
	for i in _breadcrumb_stack.size():
		var btn := Button.new()
		btn.flat = true
		btn.text = _breadcrumb_stack[i].get_file().get_basename()
		btn.tooltip_text = _breadcrumb_stack[i]
		btn.pressed.connect(breadcrumb_clicked.emit.bind(i))
		_breadcrumb_bar.add_child(btn)
		var sep := Label.new()
		sep.text = "›"
		_breadcrumb_bar.add_child(sep)
	var curr := Label.new()
	curr.text = loaded_graph.resource_name if loaded_graph.resource_name != "" else loaded_source_path.get_file().get_basename()
	_breadcrumb_bar.add_child(curr)

## Forwards the selected node (and the loaded graph's blackboard) to the info panel.
func _on_selected_node_changed(node: BehaviorNode) -> void:
	var blackboard : Array[BlackboardVariable] = []
	if loaded_graph != null:
		blackboard = loaded_graph.blackboard
	info_panel.show_node(node, blackboard)
