@tool
extends BehaviorNode

const DISPLAY_NAME : String = "AI Bark"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Displays a line from {lines} (interpolating {blackboard_key} tokens) on a Label, RichTextLabel, or Label3D for {duration} seconds with automatic fade-out."

enum PickMode { RANDOM_NO_REPEAT, RANDOM, SEQUENTIAL }

@export_node_path("Label", "RichTextLabel", "Label3D") var label : NodePath = NodePath("")
@export var lines : PackedStringArray = PackedStringArray(["Hey!"])
@export var pick_mode : PickMode = PickMode.RANDOM_NO_REPEAT
@export var duration : float = 2.0
@export var fade_out_time : float = 0.35
@export var wait_until_finished : bool = false

static var _placeholder_regex : RegEx = null

var _last_idx : int = -1
var _label_ref : Node = null
var _elapsed : float = 0.0
var _orig_alpha : float = 1.0

func on_start() -> void:
	_elapsed = 0.0
	_label_ref = eval(&"label", true)
	if _label_ref == null or not (_label_ref is Label or _label_ref is RichTextLabel or _label_ref is Label3D):
		abort("couldn't resolve Label, RichTextLabel, or Label3D")
		_label_ref = null
		return

	var pool : PackedStringArray = eval(&"lines")
	if pool.is_empty():
		abort("no lines configured")
		_label_ref = null
		return

	var idx : int = _pick_line(pool.size())
	var raw_text : String = _interpolate(pool[idx])
	_kill_prev_tween(_label_ref)
	_orig_alpha = _get_alpha(_label_ref)
	if _orig_alpha <= 0.01:
		_orig_alpha = 1.0
	_set_alpha(_label_ref, _orig_alpha)
	_label_ref.set(&"text", raw_text)
	_label_ref.set(&"visible", true)

	if not bool(eval(&"wait_until_finished")):
		var hold : float = maxf(0.0, float(eval(&"duration")))
		var fade : float = maxf(0.0, float(eval(&"fade_out_time")))
		var target : Node = _label_ref
		var saved_a : float = _orig_alpha
		var tw : Tween = target.create_tween()
		tw.tween_interval(hold)
		if fade > 0.0:
			tw.tween_method(func(a: float): _set_alpha(target, a), saved_a, 0.0, fade)
		tw.tween_callback(func():
			if is_instance_valid(target):
				target.set(&"visible", false)
				_set_alpha(target, saved_a)
		)
		target.set_meta(&"_begraph_bark_tween", tw)

func tick(delta: float) -> Status:
	if _label_ref == null or not is_instance_valid(_label_ref):
		return Status.FAILURE
	if not bool(eval(&"wait_until_finished")):
		return Status.SUCCESS

	_elapsed += delta
	var hold : float = maxf(0.0, float(eval(&"duration")))
	var fade : float = maxf(0.0, float(eval(&"fade_out_time")))
	if _elapsed < hold:
		return Status.RUNNING
	if fade > 0.0 and _elapsed < hold + fade:
		var t : float = (_elapsed - hold) / fade
		_set_alpha(_label_ref, lerpf(_orig_alpha, 0.0, clampf(t, 0.0, 1.0)))
		return Status.RUNNING

	_label_ref.set(&"visible", false)
	_set_alpha(_label_ref, _orig_alpha)
	return Status.SUCCESS

func on_end(_status: Status) -> void:
	if bool(eval(&"wait_until_finished")) and _label_ref != null and is_instance_valid(_label_ref):
		_label_ref.set(&"visible", false)
		_set_alpha(_label_ref, _orig_alpha)
	_label_ref = null
	_elapsed = 0.0

func _pick_line(count: int) -> int:
	if count <= 1:
		_last_idx = 0
		return 0
	match eval(&"pick_mode") as PickMode:
		PickMode.SEQUENTIAL:
			_last_idx = (_last_idx + 1) % count
		PickMode.RANDOM:
			_last_idx = randi() % count
		PickMode.RANDOM_NO_REPEAT:
			var next_idx : int = randi() % (count - 1)
			if _last_idx >= 0 and next_idx >= _last_idx:
				next_idx += 1
			_last_idx = next_idx
	return _last_idx

func _interpolate(text: String) -> String:
	var graph := get_graph()
	if graph == null or not ("{" in text):
		return text
	if _placeholder_regex == null:
		_placeholder_regex = RegEx.new()
		_placeholder_regex.compile("\\{(\\w+)\\}")
	var out : String = text
	var matches : Array[RegExMatch] = _placeholder_regex.search_all(text)
	for i in range(matches.size() - 1, -1, -1):
		var m : RegExMatch = matches[i]
		var k := StringName(m.get_string(1))
		if graph.get_blackboard_property(k) != null:
			var v : Variant = graph.get_blackboard_value(k)
			out = out.substr(0, m.get_start()) + ("null" if v == null else str(v)) + out.substr(m.get_end())
	return out

static func _kill_prev_tween(target: Node) -> void:
	if target.has_meta(&"_begraph_bark_tween"):
		var prev := target.get_meta(&"_begraph_bark_tween") as Tween
		if prev != null and prev.is_valid():
			prev.kill()
		target.remove_meta(&"_begraph_bark_tween")

static func _get_alpha(target: Node) -> float:
	if target is CanvasItem:
		return (target as CanvasItem).modulate.a
	if target is Label3D:
		return (target as Label3D).modulate.a
	return 1.0

static func _set_alpha(target: Node, a: float) -> void:
	if not is_instance_valid(target):
		return
	if target is CanvasItem:
		(target as CanvasItem).modulate.a = a
	elif target is Label3D:
		(target as Label3D).modulate.a = a

func set_instruction() -> String: return "Bark on {label} ({duration}s)"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
