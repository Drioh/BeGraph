@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Fire Animation Tree One Shot"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Requests a one-shot animation on an AnimationTree (Fire, Abort, or FadeOut)."

enum Mode { FIRE, ABORT, FADE_OUT }

@export_node_path("AnimationTree") var anim_tree : NodePath = NodePath("")
@export var one_shot : StringName = &""
@export var mode : Mode = Mode.FIRE

func tick(_delta: float) -> Status:
	var target := eval(&"anim_tree", true) as AnimationTree
	if target == null:
		return abort("couldn't resolve AnimationTree")
		
	var req : int
	match eval(&"mode") as Mode:
		Mode.FIRE: req = AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE
		Mode.ABORT: req = AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT
		_: req = AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT
		
	target.set("parameters/%s/request" % eval(&"one_shot"), req)
	return Status.SUCCESS

func set_instruction() -> String: return "{mode} one shot {one_shot} on {anim_tree}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
