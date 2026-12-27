@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Set Animation Tree Parameter"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Sets a parameter on an AnimationTree."

@export_node_path("AnimationTree") var anim_tree : NodePath = NodePath("")
@export var parameter : String = ""
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_DEFAULT | PROPERTY_USAGE_NIL_IS_VARIANT) var value : Variant = null

func tick(_delta: float) -> Status:
	var target := eval(&"anim_tree", true) as AnimationTree
	if target == null:
		return abort("couldn't resolve AnimationTree")
		
	target.set(eval(&"parameter"), eval(&"value"))
	return Status.SUCCESS

func set_instruction() -> String: return "Set {anim_tree}'s {parameter} to {value}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
