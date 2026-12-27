@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Smart Target Selector"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/control_flow_node_icon.svg"
const DISPLAY_INFO : String = "Scans a SceneTree group (or Area2D/3D) for valid candidates, filters by distance and optional line of sight, ranks them by {criterion}, and writes the winner into {blackboard_key}."

enum Criterion { NEAREST, FARTHEST, MOST_IN_FRONT, LOWEST_PROPERTY, HIGHEST_PROPERTY, RANDOM }

@export var node : NodePath = NodePath("")
@export var group : StringName = &"enemies"
@export_node_path("Area2D", "Area3D") var area : NodePath = NodePath("")
@export var criterion : Criterion = Criterion.NEAREST:
	set(v):
		if criterion == v: return
		criterion = v
		notify_property_list_changed()
@export var compare_property : StringName = &"hp"
@export var max_distance : float = 0.0
@export var require_los : bool = false:
	set(v):
		if require_los == v: return
		require_los = v
		notify_property_list_changed()
@export var los_collision_mask : int = 1
@export var exclude_self : bool = true
@export var blackboard_key : StringName = &"target"

func _validate_property(property: Dictionary) -> void:
	match property["name"]:
		"compare_property":
			if criterion != Criterion.LOWEST_PROPERTY and criterion != Criterion.HIGHEST_PROPERTY:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR
		"los_collision_mask":
			if not require_los:
				property["usage"] &= ~PROPERTY_USAGE_EDITOR

func tick(delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")

	var origin : Node = _resolve_origin()
	if origin == null or not (origin is Node2D or origin is Node3D):
		return abort("couldn't resolve origin Node2D/Node3D")

	var grp : StringName = eval(&"group")
	var area_val : Variant = eval(&"area")
	var candidates : Array = []
	if area_val != null and (not (area_val is NodePath) or area_val != NodePath("")):
		var area_node : Node = eval(&"area", true)
		if area_node is Area2D or area_node is Area3D:
			for b in area_node.get_overlapping_bodies():
				if grp == &"" or b.is_in_group(grp):
					candidates.append(b)
			for a in area_node.get_overlapping_areas():
				if (grp == &"" or a.is_in_group(grp)) and not candidates.has(a):
					candidates.append(a)
	elif grp != &"" and origin.get_tree() != null:
		candidates = origin.get_tree().get_nodes_in_group(grp)

	var in_3d : bool = origin is Node3D
	var max_dist : float = float(eval(&"max_distance"))
	var max_dist_sq : float = max_dist * max_dist
	var check_los : bool = bool(eval(&"require_los"))
	var mask : int = int(eval(&"los_collision_mask"))
	var skip_self : bool = bool(eval(&"exclude_self"))
	var agent : BehaviorAgent = get_agent()
	var self_parent : Node = agent.get_parent() if agent != null else null

	var valid : Array[Node] = []
	for c in candidates:
		var cand := c as Node
		if cand == null or not is_instance_valid(cand):
			continue
		if in_3d and cand is not Node3D:
			continue
		if not in_3d and cand is not Node2D:
			continue
		if skip_self and (cand == origin or cand == agent or cand == self_parent):
			continue
		var dist_sq : float = origin.global_position.distance_squared_to(cand.global_position)
		if max_dist > 0.0 and dist_sq > max_dist_sq:
			continue
		if check_los and not _has_line_of_sight(origin, origin.global_position, cand.global_position, mask, [origin, self_parent], cand):
			continue
		valid.append(cand)

	var winner : Node = _pick_winner(origin, in_3d, valid)
	var out_k : StringName = eval(&"blackboard_key")
	if out_k != &"" and graph.get_blackboard_property(out_k) != null:
		graph.set_blackboard_value(out_k, winner)

	return tick_condition(delta, 0 if winner != null else 1)

func _resolve_origin() -> Node:
	var raw : Variant = eval(&"node")
	if raw != null and (not (raw is NodePath) or raw != NodePath("")):
		return eval(&"node", true)
	var agent := get_agent()
	return agent.get_parent() if agent != null else null

func _pick_winner(origin: Node, in_3d: bool, valid: Array[Node]) -> Node:
	if valid.is_empty():
		return null
	var crit : Criterion = eval(&"criterion") as Criterion
	if crit == Criterion.RANDOM:
		return valid[randi() % valid.size()]

	var prop : StringName = eval(&"compare_property")
	var best : Node = null
	var best_score : float = -INF
	var fwd_3d : Vector3 = -(origin as Node3D).global_transform.basis.z.normalized() if in_3d else Vector3.ZERO
	var fwd_2d : Vector2 = (origin as Node2D).global_transform.x.normalized() if not in_3d else Vector2.ZERO

	for cand in valid:
		var score : float = 0.0
		match crit:
			Criterion.NEAREST:
				score = -origin.global_position.distance_squared_to(cand.global_position)
			Criterion.FARTHEST:
				score = origin.global_position.distance_squared_to(cand.global_position)
			Criterion.MOST_IN_FRONT:
				if in_3d:
					var d3 : Vector3 = ((cand as Node3D).global_position - (origin as Node3D).global_position).normalized()
					score = fwd_3d.dot(d3)
				else:
					var d2 : Vector2 = ((cand as Node2D).global_position - (origin as Node2D).global_position).normalized()
					score = fwd_2d.dot(d2)
			Criterion.LOWEST_PROPERTY:
				if not (String(prop) in cand):
					continue
				score = -float(cand.get(prop))
			Criterion.HIGHEST_PROPERTY:
				if not (String(prop) in cand):
					continue
				score = float(cand.get(prop))
		if best == null or score > best_score:
			best_score = score
			best = cand
	return best

func _has_line_of_sight(space_owner: Node, from_pos: Variant, to_pos: Variant, mask: int, exclude_nodes: Array, target_node: Node) -> bool:
	var exclude_rids : Array[RID] = []
	for n in exclude_nodes:
		if n is CollisionObject2D or n is CollisionObject3D:
			exclude_rids.append(n.get_rid())
	var hit : Dictionary
	if space_owner is Node3D:
		hit = (space_owner as Node3D).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from_pos as Vector3, to_pos as Vector3, mask, exclude_rids))
	elif space_owner is Node2D:
		hit = (space_owner as Node2D).get_world_2d().direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(from_pos as Vector2, to_pos as Vector2, mask, exclude_rids))
	else:
		return true
	if hit.is_empty():
		return true
	var col : Object = hit.get("collider", null)
	return col == target_node or (col is Node and target_node.is_ancestor_of(col))

func set_instruction() -> String: return "Find {criterion} in {group} -> {blackboard_key}"
func set_node_category() -> String: return "control_flow_node"
func set_input() -> bool: return true
func set_output() -> bool: return false
func set_allows_multiple_outputs() -> bool: return false
func set_conditions() -> PackedStringArray: return PackedStringArray(["Found", "None"])
