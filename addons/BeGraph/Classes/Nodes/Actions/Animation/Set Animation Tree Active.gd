@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Set Animation Tree Active"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Sets the active state of an AnimationTree (On, Off, or Toggle)."

enum Mode { ON, OFF, TOGGLE }

@export_node_path("AnimationTree") var anim_tree : NodePath = NodePath("")
@export var mode : Mode = Mode.ON

func tick(_delta: float) -> Status:
	var target := eval(&"anim_tree", true) as AnimationTree
	if target == null:
		return abort("couldn't resolve AnimationTree")
		
	match eval(&"mode") as Mode:
		Mode.ON: target.active = true
		Mode.OFF: target.active = false
		Mode.TOGGLE: target.active = not target.active
		
	return Status.SUCCESS

func set_instruction() -> String: return "Set {anim_tree}'s tree: {mode}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
