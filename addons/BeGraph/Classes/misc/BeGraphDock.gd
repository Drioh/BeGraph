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
## True while [member loaded_graph] has unsaved changes.
var is_dirty : bool = false:
	set(v):
		if is_dirty == v: return
		is_dirty = v
		refresh_label()

## Connects [member edit_button] to [method edit_graph].
func _ready() -> void:
	edit_button.pressed.connect(edit_graph)
	info_button.pressed.connect(func(): info_panel.visible = info_button.button_pressed)
	graph_edit.selected_node_changed.connect(_on_selected_node_changed)
	graph_edit.inspect_node_requested.connect(func(_n): info_button.button_pressed = true; info_panel.visible = true)
	graph_edit.frame_attachments_changed.connect(info_panel.refresh_frame_state)
	graph_edit.graph_modified.connect(_mark_dirty)
	info_panel.graph_edit = graph_edit
	if Engine.is_editor_hint():
		EditorInterface.get_inspector().property_edited.connect(_on_inspector_property_edited)
	graph_container.visible = false
	intro_container.visible = true

func _exit_tree() -> void:
	if loaded_graph != null and loaded_graph.changed.is_connected(_mark_dirty):
		loaded_graph.changed.disconnect(_mark_dirty)
	if Engine.is_editor_hint():
		var inspector := EditorInterface.get_inspector()
		if inspector.property_edited.is_connected(_on_inspector_property_edited):
			inspector.property_edited.disconnect(_on_inspector_property_edited)

func _on_inspector_property_edited(_property: String) -> void:
	var edited := EditorInterface.get_inspector().get_edited_object()
	if loaded_graph != null and (edited == loaded_graph or (edited is BlackboardVariable and loaded_graph.blackboard.has(edited))):
		is_dirty = true

func _mark_dirty() -> void:
	is_dirty = loaded_graph != null

## Opens [member loaded_graph] (the isolated working copy) in the main editor's inspector.
func edit_graph() -> void:
	if loaded_graph != null:
		EditorInterface.edit_resource(loaded_graph)

## Loads an isolated working copy of [param source] into the dock without mutating the on-disk resource. Passing [code]null[/code] unloads the current graph and returns to the intro view.
func load_graph(source: BehaviorGraph) -> void:
	if loaded_graph != null and loaded_graph.changed.is_connected(_mark_dirty):
		loaded_graph.changed.disconnect(_mark_dirty)

	loaded_source_path = source.resource_path if source != null else ""
	loaded_graph = source.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as BehaviorGraph if source != null else null
	if loaded_graph != null:
		loaded_graph.resource_name = source.resource_name
		loaded_graph.changed.connect(_mark_dirty)
	graph_edit.set_graph(loaded_graph)
	is_dirty = false
	refresh_label()
	EditorInterface.edit_resource(loaded_graph)
	graph_container.visible = loaded_graph != null
	intro_container.visible = loaded_graph == null

func refresh_label() -> void:
	if loaded_graph == null:
		graph_label.text = "Loaded Behavior Graph:"
		return
	var graph_info : String = loaded_graph.resource_name if loaded_graph.resource_name != "" else (loaded_source_path if loaded_source_path != "" else "(unsaved)")
	graph_label.text = "Loaded Behavior Graph: %s%s" % [graph_info, " *" if is_dirty else ""]

## Forwards the selected node (and the loaded graph's blackboard) to the info panel.
func _on_selected_node_changed(node: BehaviorNode) -> void:
	var blackboard : Array[BlackboardVariable] = []
	if loaded_graph != null:
		blackboard = loaded_graph.blackboard
	info_panel.show_node(node, blackboard)
