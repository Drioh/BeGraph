@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Set Modulate"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Sets the modulate or self_modulate color of a CanvasItem node."

enum Target { MODULATE, SELF_MODULATE }

@export_node_path("CanvasItem") var node : NodePath = NodePath("")
@export var mode : Target = Target.MODULATE
@export var color : Color = Color.WHITE

func tick(_delta: float) -> Status:
	var target :CanvasItem= eval(&"node", true) as CanvasItem
	if target == null:
		return abort("couldn't resolve CanvasItem")
		
	var c : Color = eval(&"color") as Color
	if (eval(&"mode") as Target) == Target.SELF_MODULATE:
		target.self_modulate = c
	else:
		target.modulate = c
		
	return Status.SUCCESS

func set_instruction() -> String: return "Set {node}'s {mode} to {color}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
