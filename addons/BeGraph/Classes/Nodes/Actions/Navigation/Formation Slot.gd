@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Formation Slot"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Coordinates multi-agent spacing around {target} using shared Channel or Global slots (Surround Ring, Wedge, Line, or Grid) and writes this agent's reserved position into {blackboard_key}."

enum Formation { SURROUND_RING, WEDGE, LINE, GRID }
enum SlotScope { CHANNEL, GLOBAL }

const SLOT_TTL_SECONDS : float = 1.5

static var _slot_groups : Dictionary = {}

@export var target : NodePath = NodePath("")
@export var formation : Formation = Formation.SURROUND_RING
@export var radius : float = 3.5
@export var max_slots : int = 6
@export var scope : SlotScope = SlotScope.CHANNEL:
	set(v):
		if scope == v: return
		scope = v
		notify_property_list_changed()
@export var channel : StringName = &""
@export var snap_to_navmesh : bool = true
@export var blackboard_key : StringName = &"slot_pos"

var _reserved_group_key : String = ""
var _reserved_slot : int = -1

func _validate_property(property: Dictionary) -> void:
	if property["name"] == "channel" and scope != SlotScope.CHANNEL:
		property["usage"] &= ~PROPERTY_USAGE_EDITOR

func tick(_delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var out_k : StringName = eval(&"blackboard_key")
	if out_k == &"" or graph.get_blackboard_property(out_k) == null:
		return abort("blackboard variable '%s' not found" % out_k)

	var anchor_node : Node = eval(&"target", true)
	if anchor_node == null or not is_instance_valid(anchor_node) or not (anchor_node is Node2D or anchor_node is Node3D):
		return abort("couldn't resolve anchor Node2D/Node3D")

	var agent := get_agent()
	var me : Node = agent.get_parent() if agent != null else null
	var self_id : int = agent.get_instance_id() if agent != null else graph.get_instance_id()

	var anchor_id : int = anchor_node.get_instance_id()
	var group_key : String
	if (eval(&"scope") as SlotScope) == SlotScope.GLOBAL:
		group_key = "global:%d" % anchor_id
	else:
		var ch : StringName = eval(&"channel")
		if ch == &"" and agent != null:
			ch = agent.blackboard_channel_override
		group_key = "channel:%s:%d" % [ch, anchor_id]

	if _reserved_group_key != group_key:
		_release_slot()

	var now : float = Time.get_ticks_msec() * 0.001
	for gk in _slot_groups.keys():
		var grp : Dictionary = _slot_groups[gk]
		for idx in grp.keys():
			if now - float((grp[idx] as Dictionary).get("time", 0.0)) > SLOT_TTL_SECONDS:
				grp.erase(idx)
		if grp.is_empty() and gk != group_key:
			_slot_groups.erase(gk)
	if not _slot_groups.has(group_key):
		_slot_groups[group_key] = {}
	var slots : Dictionary = _slot_groups[group_key]

	var count : int = maxi(1, int(eval(&"max_slots")))
	var form : Formation = eval(&"formation") as Formation
	var spacing : float = maxf(0.1, float(eval(&"radius")))
	var chosen_idx : int = -1

	if _reserved_slot >= 0 and _reserved_slot < count and int(slots.get(_reserved_slot, {}).get("owner", -1)) == self_id:
		chosen_idx = _reserved_slot
	else:
		var best_dist : float = INF
		for i in count:
			if slots.has(i) and int(slots[i].get("owner", -1)) != self_id:
				continue
			var pos_i : Variant = _slot_world_pos(anchor_node, form, i, count, spacing)
			var d : float = me.global_position.distance_squared_to(pos_i) if (me is Node2D or me is Node3D) else float(i)
			if d < best_dist:
				best_dist = d
				chosen_idx = i
		if chosen_idx < 0:
			chosen_idx = self_id % count

	slots[chosen_idx] = {"owner": self_id, "time": now}
	_reserved_group_key = group_key
	_reserved_slot = chosen_idx

	var target_pos : Variant = _slot_world_pos(anchor_node, form, chosen_idx, count, spacing)
	if bool(eval(&"snap_to_navmesh")):
		if anchor_node is Node3D:
			target_pos = NavigationServer3D.map_get_closest_point((anchor_node as Node3D).get_world_3d().navigation_map, target_pos as Vector3)
		else:
			target_pos = NavigationServer2D.map_get_closest_point((anchor_node as Node2D).get_world_2d().navigation_map, target_pos as Vector2)

	graph.set_blackboard_value(out_k, target_pos)
	return Status.SUCCESS

func _on_abort_running(_visited: Dictionary) -> void:
	_release_slot()

func _release_slot() -> void:
	if _reserved_slot >= 0 and _slot_groups.has(_reserved_group_key):
		var slots : Dictionary = _slot_groups[_reserved_group_key]
		var agent := get_agent()
		var graph := get_graph()
		var self_id : int = agent.get_instance_id() if agent != null else (graph.get_instance_id() if graph != null else -1)
		if int(slots.get(_reserved_slot, {}).get("owner", -2)) == self_id:
			slots.erase(_reserved_slot)
		if slots.is_empty():
			_slot_groups.erase(_reserved_group_key)
	_reserved_slot = -1
	_reserved_group_key = ""

func _slot_world_pos(anchor_node: Node, form: Formation, idx: int, count: int, spacing: float) -> Variant:
	var local_x : float = 0.0
	var local_back : float = 0.0
	match form:
		Formation.SURROUND_RING:
			var ang : float = TAU * float(idx) / float(count)
			if anchor_node is Node3D:
				return (anchor_node as Node3D).global_position + Vector3(cos(ang) * spacing, 0.0, sin(ang) * spacing)
			return (anchor_node as Node2D).global_position + Vector2(cos(ang), sin(ang)) * spacing
		Formation.WEDGE:
			var rank : int = (idx / 2) + 1
			var side : float = 1.0 if (idx % 2 == 0) else -1.0
			local_x = side * float(rank) * spacing
			local_back = float(rank) * spacing
		Formation.LINE:
			var center_offset : float = float(idx) - float(count - 1) * 0.5
			local_x = center_offset * spacing
			local_back = spacing
		Formation.GRID:
			var cols : int = maxi(1, int(ceil(sqrt(float(count)))))
			var col : int = idx % cols
			var row : int = (idx / cols) + 1
			local_x = (float(col) - float(cols - 1) * 0.5) * spacing
			local_back = float(row) * spacing

	if anchor_node is Node3D:
		var t3 : Transform3D = (anchor_node as Node3D).global_transform
		var right3 : Vector3 = t3.basis.x.normalized()
		var back3 : Vector3 = t3.basis.z.normalized()
		return t3.origin + right3 * local_x + back3 * local_back
	var t2 : Transform2D = (anchor_node as Node2D).global_transform
	var fwd2 : Vector2 = t2.x.normalized()
	var right2 : Vector2 = Vector2(-fwd2.y, fwd2.x)
	return t2.origin + right2 * local_x - fwd2 * local_back

func set_instruction() -> String: return "Reserve {formation} slot around {target} -> {blackboard_key}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
