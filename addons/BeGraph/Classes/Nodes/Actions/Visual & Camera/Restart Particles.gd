@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Restart Particles"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Restarts particle emission on a particle system node."

@export_node_path("GPUParticles2D", "GPUParticles3D", "CPUParticles2D", "CPUParticles3D") var particles : NodePath = NodePath("")

func tick(_delta: float) -> Status:
	var target := eval(&"particles", true)
	if target == null or not _is_particle_emitter(target):
		return abort("couldn't resolve particle emitter")
		
	target.restart()
	return Status.SUCCESS

func _is_particle_emitter(n: Node) -> bool:
	return n is GPUParticles2D or n is GPUParticles3D or n is CPUParticles2D or n is CPUParticles3D

func set_instruction() -> String: return "Restart particles {particles}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
