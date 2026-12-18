# meta-name: Custom Behavior Node
# meta-description: Minimal BeGraph node template with @export auto-discovery
# meta-default: true
@tool
extends _BASE_

const DISPLAY_NAME : String = "_CLASS_"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Describe what this node does."

# Exported properties are discovered automatically by BeGraph (use eval(&"name") at runtime).
# @export var example_value : float = 1.0


func on_start() -> void:
	pass


func tick(_delta : float) -> Status:
	return Status.SUCCESS


func set_instruction() -> String:
	return "_CLASS_"


func set_allows_multiple_outputs() -> bool:
	return false
