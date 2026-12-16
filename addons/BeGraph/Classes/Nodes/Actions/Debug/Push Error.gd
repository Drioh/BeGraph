@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Push Error"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Pushes an error message to the Godot debugger console."

@export_custom(BG.HINT_NONE, BG.PROPERTY) var message : String = ""

func tick(_delta: float) -> Status:
	push_error(str(eval(&"message")))
	return Status.SUCCESS

func set_instruction() -> String: return "Push Error: {message}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
