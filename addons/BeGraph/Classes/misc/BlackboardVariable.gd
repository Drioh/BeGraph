@tool
class_name BlackboardVariable
extends Resource

signal name_changed(new_name: String)
signal value_changed(new_value: Variant)

@export var name: StringName = &"":
	set(v):
		name = v
		resource_name = String(v)
		name_changed.emit(name)
@export var export_variable : bool = false
@export var share_scope : BG.ShareScope = BG.ShareScope.LOCAL:
	set(v):
		if share_scope == v: return
		share_scope = v
		notify_property_list_changed()
@export var share_channel : StringName = &""

var _value: Variant = null


func _validate_property(property: Dictionary) -> void:
	if property["name"] == "share_channel" and share_scope != BG.ShareScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func _get_property_list() -> Array[Dictionary]:
	var base_usage := PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_SCRIPT_VARIABLE

	return [{
		"name": "value",
		"type": TYPE_NIL, # forced to NIL: keeps the "convert to..." picker available for the other types
		"hint": PROPERTY_HINT_NONE,
		"hint_string": "",
		"usage": base_usage | PROPERTY_USAGE_NIL_IS_VARIANT,
	}]

func _get(property: StringName) -> Variant:
	if property == "value":
		return _value
	return null

func _set(property: StringName, v: Variant) -> bool:
	if property == "value":
		_value = v
		value_changed.emit(_value)
		return true
	return false
