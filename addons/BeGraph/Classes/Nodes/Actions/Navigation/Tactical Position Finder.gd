@tool
extends BehaviorNode

const DISPLAY_NAME : String = "Tactical Position Finder"
const DISPLAY_ICON : String = "res://addons/BeGraph/Icons/action_node_icon.svg"
const DISPLAY_INFO : String = "Samples reachable NavigationServer points around {node} and selects the best Cover, Flank, Retreat, or High Ground position relative to {target}, storing it in {blackboard_key}."

enum Tactic { COVER, FLANK, RETREAT, HIGH_GROUND }

const GOLDEN_ANGLE : float = 2.39996323

@export var node : NodePath = NodePath("")
@export var target : NodePath = NodePath("")
@export var tactic : Tactic = Tactic.COVER
@export var min_radius : float = 3.0
@export var max_radius : float = 12.0
@export var sample_count : int = 16
@export var los_collision_mask : int = 1
@export var blackboard_key : StringName = &"tactical_pos"

func tick(_delta: float) -> Status:
	var graph := get_graph()
	if graph == null:
		return abort("lost graph reference")
	var out_k : StringName = eval(&"blackboard_key")
	if out_k == &"" or graph.get_blackboard_property(out_k) == null:
		return abort("blackboard variable '%s' not found" % out_k)

	var me : Node = _resolve_agent_body()
	if me == null or not (me is Node2D or me is Node3D):
		return abort("couldn't resolve agent Node2D/Node3D")

	var in_3d : bool = me is Node3D
	var threat_raw : Variant = eval(&"target")
	var threat_node : Node = null
	var threat_pos : Variant = null
	if threat_raw is Vector3 or threat_raw is Vector2:
		threat_pos = threat_raw
	else:
		threat_node = eval(&"target", true)
		if threat_node is Node3D or threat_node is Node2D:
			threat_pos = threat_node.global_position
	if threat_pos == null:
		return abort("couldn't resolve threat node or position")

	var r_min : float = maxf(0.1, float(eval(&"min_radius")))
	var r_max : float = maxf(r_min, float(eval(&"max_radius")))
	var samples : int = maxi(4, int(eval(&"sample_count")))
	var mask : int = int(eval(&"los_collision_mask"))
	var mode : Tactic = eval(&"tactic") as Tactic
	var nav_map : RID = (me as Node3D).get_world_3d().navigation_map if in_3d else (me as Node2D).get_world_2d().navigation_map
	var threat_fwd_3d : Vector3 = -(threat_node as Node3D).global_transform.basis.z.normalized() if (in_3d and threat_node is Node3D) else Vector3.ZERO
	var threat_fwd_2d : Vector2 = (threat_node as Node2D).global_transform.x.normalized() if (not in_3d and threat_node is Node2D) else Vector2.ZERO
	var exclude : Array = [me]
	if threat_node != null:
		exclude.append(threat_node)

	var best_pos : Variant = null
	var best_score : float = -INF

	for i in samples:
		var frac : float = float(i + 1) / float(samples)
		var rad : float = lerpf(r_min, r_max, sqrt(frac))
		var ang : float = float(i) * GOLDEN_ANGLE
		var cand : Variant
		if in_3d:
			var raw3 : Vector3 = (me as Node3D).global_position + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			cand = NavigationServer3D.map_get_closest_point(nav_map, raw3)
		else:
			var raw2 : Vector2 = (me as Node2D).global_position + Vector2(cos(ang), sin(ang)) * rad
			cand = NavigationServer2D.map_get_closest_point(nav_map, raw2)

		var dist_to_me : float = me.global_position.distance_to(cand)
		var dist_to_threat : float = cand.distance_to(threat_pos)
		var visible_to_threat : bool = false
		if mode != Tactic.RETREAT:
			visible_to_threat = _has_line_of_sight(me, cand, threat_pos, mask, exclude, threat_node)

		var score : float = -INF
		match mode:
			Tactic.COVER:
				if not visible_to_threat:
					score = 100.0 - dist_to_me + minf(dist_to_threat, r_max) * 0.25
			Tactic.FLANK:
				if visible_to_threat:
					var flank_dot : float = 0.0
					if in_3d and threat_fwd_3d != Vector3.ZERO:
						flank_dot = -threat_fwd_3d.dot(((cand as Vector3) - (threat_pos as Vector3)).normalized())
					elif not in_3d and threat_fwd_2d != Vector2.ZERO:
						flank_dot = -threat_fwd_2d.dot(((cand as Vector2) - (threat_pos as Vector2)).normalized())
					score = flank_dot * 50.0 - dist_to_me * 0.5
			Tactic.RETREAT:
				score = dist_to_threat - dist_to_me * 0.25
			Tactic.HIGH_GROUND:
				if visible_to_threat:
					var elev : float = ((cand as Vector3).y - (threat_pos as Vector3).y) if in_3d else ((threat_pos as Vector2).y - (cand as Vector2).y)
					score = elev * 10.0 - dist_to_me * 0.3

		if score > best_score:
			best_score = score
			best_pos = cand

	if best_pos == null:
		return Status.FAILURE

	graph.set_blackboard_value(out_k, best_pos)
	return Status.SUCCESS

func _resolve_agent_body() -> Node:
	var raw : Variant = eval(&"node")
	if raw != null and (not (raw is NodePath) or raw != NodePath("")):
		return eval(&"node", true)
	var agent := get_agent()
	return agent.get_parent() if agent != null else null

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
	if target_node != null:
		var col : Object = hit.get("collider", null)
		return col == target_node or (col is Node and target_node.is_ancestor_of(col))
	return false

func set_instruction() -> String: return "Find {tactic} pos vs {target} -> {blackboard_key}"
func set_node_category() -> String: return "action_node"
func set_input() -> bool: return true
func set_output() -> bool: return true
func set_allows_multiple_outputs() -> bool: return false
