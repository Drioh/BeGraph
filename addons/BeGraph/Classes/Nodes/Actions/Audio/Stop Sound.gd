@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Stop Sound"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Stops playback on an audio player node."

@export_node_path("AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D") var audio : NodePath = NodePath("")

func tick(_delta: float) -> Status:
	var target := eval(&"audio", true)
	if target == null or not (target is AudioStreamPlayer or target is AudioStreamPlayer2D or target is AudioStreamPlayer3D):
		return abort("couldn't resolve an audio player")
		
	target.stop()
	return Status.SUCCESS

func set_instruction() -> String: return "Stop sound on {audio}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
