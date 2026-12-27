@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Check Animation Playing"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Checks whether an AnimationPlayer or AnimatedSprite is currently playing an animation (optionally matching a specific animation name)."

@export_node_path("AnimationPlayer", "AnimatedSprite2D", "AnimatedSprite3D") var animator : NodePath = NodePath("")
@export var animation : StringName = &""

var _target : Node = null

func on_start() -> void:
	_target = eval(&"animator", true)

func on_blackboard_property_changed(key: StringName) -> void:
	if key == get_blackboard_key(&"animator"):
		_target = eval(&"animator", true)

func tick(delta: float) -> Status:
	if _target == null or not is_instance_valid(_target):
		return abort("couldn't resolve an animation player or animated sprite")
		
	var playing : bool = false
	var current : String = ""
	
	if _target is AnimationPlayer:
		playing = _target.is_playing()
		current = String(_target.current_animation)
	elif _target is AnimatedSprite2D or _target is AnimatedSprite3D:
		playing = _target.is_playing()
		current = String(_target.animation)
	else:
		return abort("couldn't resolve an animation player or animated sprite")
		
	var wanted : String = String(eval(&"animation"))
	if wanted != "":
		playing = playing and current == wanted
		
	return tick_condition(delta, 0 if playing else 1)

func on_end(_status: Status) -> void:
	_target = null

func set_instruction() -> String: return "Check if {animator} is playing {animation}"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Playing", "Not playing"])
