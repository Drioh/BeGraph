@tool
class_name BlackboardVariable
extends Resource

signal name_changed(new_name: String)
signal value_changed(new_value: Variant)

@export var name: StringName = &"":
	set(v):
		if name == v: return
		name = v
		resource_name = String(v)
		name_changed.emit(name)
		emit_changed()
@export var export_variable : bool = false:
	set(v):
		if export_variable == v: return
		export_variable = v
		emit_changed()
@export var share_scope : BG.ShareScope = BG.ShareScope.LOCAL:
	set(v):
		if share_scope == v: return
		share_scope = v
		notify_property_list_changed()
		emit_changed()
@export var share_channel : StringName = &"":
	set(v):
		if share_channel == v: return
		share_channel = v
		emit_changed()
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_DEFAULT | PROPERTY_USAGE_NIL_IS_VARIANT)
var value: Variant = null:
	set(v):
		if typeof(value) == typeof(v) and value == v: return
		value = v
		value_changed.emit(value)
		emit_changed()

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "share_channel" and share_scope != BG.ShareScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR
