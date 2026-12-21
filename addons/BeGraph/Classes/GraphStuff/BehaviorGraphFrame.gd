@tool
## Visual [GraphFrame] bound to a [BehaviorFrame]: editable title, tint color picker and delete button in the titlebar. Deleting it never deletes the attached nodes.
class_name BehaviorGraphFrame
extends GraphFrame

var frame : BehaviorFrame
var graph_edit : BehaviorGraphEdit
var _title_edit : LineEdit

## Must be called after the frame has been added to [param edit] and named.
func set_frame(f: BehaviorFrame, edit: BehaviorGraphEdit) -> void:
	frame = f
	graph_edit = edit

	title = f.frame_title
	position_offset = f.position_in_graph
	size = f.frame_size
	tint_color_enabled = true
	tint_color = f.tint_color
	position_offset_changed.connect(func(): frame.position_in_graph = position_offset)
	resized.connect(func(): frame.frame_size = size)

	var tb : HBoxContainer = get_titlebar_hbox()
	var controls : Array = BehaviorGraphLayout.setup_editable_titlebar(
		tb, f.frame_title, "Frame Title", f.tint_color,
		func(t: String): frame.frame_title = t; title = t; graph_edit.graph_modified.emit(),
		func(c: Color): frame.tint_color = c; tint_color = c; graph_edit.graph_modified.emit()
	)
	_title_edit = controls[0] as LineEdit

	var delete_button := Button.new()
	var del_array : Array[StringName] = [StringName(name)]
	delete_button.flat = true
	delete_button.icon = load("res://addons/BeGraph/Icons/close_icon.svg")
	delete_button.pressed.connect(graph_edit._on_delete_nodes_request.bind(del_array))
	tb.add_child(delete_button)

## Makes the frame re-wrap its nodes whenever [param element] changes size.
func track(element: GraphElement) -> void:
	BG.set_signal(element.resized, _refresh_autoshrink, true, CONNECT_DEFERRED)

## Counterpart of [method track]: stops reacting to [param element] and re-wraps the remaining nodes.
func untrack(element: GraphElement) -> void:
	BG.set_signal(element.resized, _refresh_autoshrink, false)
	_refresh_autoshrink.call_deferred()

## Puts the cursor in the title field, ready to type a name.
func focus_title() -> void:
	_title_edit.grab_focus.call_deferred()
	_title_edit.select_all.call_deferred()

func _refresh_autoshrink() -> void:
	if frame == null or not frame.autoshrink:
		return
	autoshrink_enabled = false
	autoshrink_enabled = true
