@tool
## Visual [GraphNode] for a [BehaviorComment]: sharp-edged colored box with an editable titlebar and body. No slots.
extends BehaviorGraphNodeBase

@onready var comment_edit: TextEdit = %CommentEdit

var title_edit: LineEdit
var color_picker_button: ColorPickerButton

func _on_node_set() -> void:
	var comment : BehaviorComment = node
	comment_edit.text = comment.comment_text
	comment_edit.text_changed.connect(func():
		comment.comment_text = comment_edit.text
		if graph_edit != null: graph_edit.graph_modified.emit())

	resizable = true
	resize_end.connect(func(_s):
		comment.node_size = size
		if graph_edit != null:
			graph_edit.graph_modified.emit())

	var bg_col : Color = ProjectSettings.get_setting(comment.background_color)
	var bd_col : Color = ProjectSettings.get_setting(comment.border_color)
	BehaviorGraphLayout.apply_node_colors(self, bg_col, bd_col, false)

	var tb : HBoxContainer = get_titlebar_hbox()
	tb.custom_maximum_size.y = -1
	var controls : Array = BehaviorGraphLayout.setup_editable_titlebar(
		tb, comment.comment_title, "Comment Title", bg_col,
		func(t: String):
			comment.comment_title = t
			if graph_edit != null:
				graph_edit.graph_modified.emit(),
		func(c: Color): BehaviorGraphLayout.apply_node_colors(self, c, c.lightened(0.35), false)
	)
	title_edit = controls[0] as LineEdit
	color_picker_button = controls[1] as ColorPickerButton

	comment.changed.connect(_sync_from_node, CONNECT_DEFERRED)
	if comment.node_size:
		size = comment.node_size

## Realigns the controls if the resource is modified from the inspector.
func _sync_from_node() -> void:
	var comment : BehaviorComment = node
	if title_edit.text != comment.comment_title:
		title_edit.text = comment.comment_title
	if comment_edit.text != comment.comment_text:
		comment_edit.text = comment.comment_text
	var bg_col : Color = ProjectSettings.get_setting(comment.background_color)
	if color_picker_button.color != bg_col:
		color_picker_button.color = bg_col
		BehaviorGraphLayout.apply_node_colors(self, bg_col, bg_col.lightened(0.35), false)
