@tool
## Root script of [code]BehaviorGraphDebuggerSessionTab.tscn[/code]: the "BeGraph" tab shown in the editor's Debugger panel for one running game session (see [BehaviorGraphDebuggerPlugin]). Kept as a scene rather than built in code so its layout can be tweaked directly in the editor; this script only exposes its controls via unique names, exactly like [code]BeGraphDock.gd[/code] does for the main dock.
class_name BehaviorGraphDebuggerSessionTab
extends VBoxContainer

## Lets the person pick which running [BehaviorAgent] to inspect.
@onready var agent_option : OptionButton = %AgentOption
@onready var graph_label: Label = %GraphLabel
@onready var running_label: Label = %RunningLabel
## Renders the selected agent's graph, live.
@onready var debug_view : BehaviorGraphDebugGraph = %DebugView

## Shows/hides [member blackboard_panel].
@onready var blackboard_toggle : Button = %BlackboardToggle
## Toggleable side panel listing the selected agent's blackboard variables.
@onready var blackboard_panel : PanelContainer = %BlackboardPanel
## Table of blackboard variables: column 0 is the value's type (as an icon), column 1 its name, column 2 its current value.
@onready var blackboard_tree : Tree = %BlackboardTree

## Variable name (String) -> the row ([TreeItem]) showing it in [member blackboard_tree], so [method apply_blackboard_delta] can update a row in place instead of rebuilding the whole tree.
var _blackboard_rows : Dictionary = {}

func _ready() -> void:
	BG.setup_blackboard_panel(blackboard_tree, blackboard_toggle, blackboard_panel)

## Fully rebuilds [member blackboard_tree] from [param blackboard] - a [code]{variable name (String): [type:int, value]}[/code] Dictionary, the shape [BehaviorGraphDebuggerPlugin] caches per agent. Called whenever the selected agent changes (or its graph gets (re)announced).
func set_blackboard(blackboard: Dictionary) -> void:
	_blackboard_rows.clear()
	blackboard_tree.clear()
	blackboard_tree.create_item()
	for var_name in blackboard:
		var entry : Array = blackboard[var_name]
		var icon := EditorInterface.get_editor_theme().get_icon(type_string(entry[0]), "EditorIcons")
		var tag : String = String(entry[2]) if entry.size() > 2 else ""
		BG.upsert_blackboard_row(blackboard_tree, _blackboard_rows, var_name, entry[0], entry[1], icon, tag)

## Applies a partial update - an Array of [code][name:String, type:int, value, scope_tag:String][/code] entries - without rebuilding unaffected rows.
func apply_blackboard_delta(deltas: Array) -> void:
	for entry in deltas:
		var icon := EditorInterface.get_editor_theme().get_icon(type_string(entry[1]), "EditorIcons")
		var tag : String = String(entry[3]) if entry.size() > 3 else ""
		BG.upsert_blackboard_row(blackboard_tree, _blackboard_rows, String(entry[0]), entry[1], entry[2], icon, tag)
