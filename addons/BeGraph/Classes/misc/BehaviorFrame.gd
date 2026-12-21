@tool
## Purely visual description of a frame ([GraphFrame]) inside a [BehaviorGraph].
class_name BehaviorFrame
extends Resource

@export var frame_title : String = ""
@export var tint_color : Color = Color(0.28, 0.4, 0.62, 0.7)
## If true the frame shrinks/grows automatically to wrap its attached nodes.
@export var autoshrink : bool = true
@export var position_in_graph : Vector2 = Vector2.ZERO
@export var frame_size : Vector2 = Vector2(600, 400)
## Names of the nodes attached to this frame.
@export var attached_nodes : Array[StringName] = []

## Serializable form of frame, for debug purposes.
func to_debug_info() -> Dictionary:
	var attached : Array[String] = []
	for a in attached_nodes:
		attached.append(String(a))
	return {
		"name": String(resource_name),
		"title": frame_title,
		"tint_color": tint_color,
		"autoshrink": autoshrink,
		"position": position_in_graph,
		"size": frame_size,
		"attached_nodes": attached,
	}
