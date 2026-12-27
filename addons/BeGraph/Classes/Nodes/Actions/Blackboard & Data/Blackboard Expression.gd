@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Blackboard Expression"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Evaluates a Godot Expression with all current Blackboard keys and delta exposed as variables, writing the result into {blackboard_key}."

@export var blackboard_key : StringName = &""
@export var expression : String = ""
@export var preserve_type : bool = true

var _expr : Expression = null
var _cached_text : String = ""
var _cached_names : PackedStringArray = PackedStringArray()

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var key : StringName = eval(&"blackboard_key")
	var target_prop : BlackboardVariable = graph.get_blackboard_property(key) if key != &"" else null
	if target_prop == null:
		return abort("blackboard variable '%s' not found" % key)

	var expr_text : String = String(eval(&"expression")).strip_edges()
	if expr_text.is_empty():
		return abort("empty expression")

	var input_names := PackedStringArray(["delta"])
	var input_vals : Array = [delta]
	for v in graph.blackboard:
		if v != null and v.name != &"":
			input_names.append(String(v.name))
			input_vals.append(v.value)

	if _expr == null or _cached_text != expr_text or _cached_names != input_names:
		_expr = Expression.new()
		if _expr.parse(expr_text, input_names) != OK:
			var err_msg : String = _expr.get_error_text()
			_expr = null
			return abort("expression parse error: %s" % err_msg)
		_cached_text = expr_text
		_cached_names = input_names

	var result : Variant = _expr.execute(input_vals, null, false)
	if _expr.has_execute_failed():
		return abort("expression execute error: %s" % _expr.get_error_text())

	if bool(eval(&"preserve_type")):
		var cur_type : int = typeof(target_prop.value)
		if cur_type != TYPE_NIL and typeof(result) != cur_type:
			var converted : Variant = type_convert(result, cur_type)
			if typeof(converted) == cur_type:
				result = converted

	graph.set_blackboard_value(key, result)
	return Status.SUCCESS

func set_instruction() -> String: return "Set {blackboard_key} = {expression}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
