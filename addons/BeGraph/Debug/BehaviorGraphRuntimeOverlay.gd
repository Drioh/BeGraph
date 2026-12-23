extends CanvasLayer
## Debug overlay usable directly in-game (outside the editor): allows choosing which of the
## currently running BehaviorAgents (BehaviorAgent.DEBUG_GROUP) to inspect, and shows its
## live graph (via BehaviorGraphDebugGraph.set_graph(), "same-process" mode) plus a
## panel of its blackboard.[br]
## To use it: add this scene to the main scene (or register it as an autoload) and press the
## toggle key (default F3, customizable via toggle_action) to show it.[br]
## Note: BehaviorAgent.DEBUG_GROUP is only populated when the game is running (Engine.is_editor_hint()
## is false in that _ready() branch), so this overlay shows nothing while editing
## in the editor: it must be tested by pressing Play.

## Input Map action used to show/hide the overlay. If the action does not yet exist
## in the project, it is created automatically at the first _ready() with the F3 key as default.
@export var toggle_action : StringName = &"begraph_debug_toggle"
## Interval, in seconds, at which the agent list is rechecked (to notice
## new or destroyed agents, for example an enemy dying while being inspected).
@export var agent_refresh_interval : float = 1.0
## Interval, in seconds, at which the selected agent's blackboard is redrawn.
@export var blackboard_refresh_interval : float = 0.25

@onready var root_panel : Control = %RootPanel
@onready var agent_option : OptionButton = %AgentOption
@onready var no_agent_label : Label = %NoAgentLabel
@onready var blackboard_toggle : Button = %BlackboardToggle
@onready var graph_label : Label = %GraphLabel
@onready var running_label : Label = %RunningLabel
@onready var graph_panel : PanelContainer = %GraphPanel
@onready var debug_view : BehaviorGraphDebugGraph = %DebugView
@onready var blackboard_panel : PanelContainer = %BlackboardPanel
@onready var blackboard_tree : Tree = %BlackboardTree

## The currently inspected agent, or null if none is selected/available.
var _current_agent : BehaviorAgent = null
## The live [BehaviorGraph] whose [signal BehaviorGraph.blackboard_value_changed] we are currently observing.
var _observed_graph : BehaviorGraph = null
## Variable name (String) -> the row ([TreeItem]) showing it in [member blackboard_tree], updated in place so scroll and selection are preserved.
var _blackboard_rows : Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # stays usable even when the game is paused
	root_panel.visible = false

	_ensure_toggle_action()
	BG.setup_blackboard_panel(blackboard_tree, blackboard_toggle, blackboard_panel)
	agent_option.item_selected.connect(_on_agent_selected)

	var agent_timer := Timer.new()
	agent_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	agent_timer.wait_time = agent_refresh_interval
	agent_timer.autostart = true
	agent_timer.timeout.connect(_refresh_agent_list)
	add_child(agent_timer)

	var running_timer := Timer.new()
	running_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	running_timer.wait_time = blackboard_refresh_interval
	running_timer.autostart = true
	running_timer.timeout.connect(_refresh_running_only)
	add_child(running_timer)

func _exit_tree() -> void:
	_unbind_observed_graph()

func _unbind_observed_graph() -> void:
	if _observed_graph != null and is_instance_valid(_observed_graph) and _observed_graph.blackboard_value_changed.is_connected(_on_bb_value_changed):
		_observed_graph.blackboard_value_changed.disconnect(_on_bb_value_changed)
	_observed_graph = null

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(toggle_action):
		root_panel.visible = not root_panel.visible
		if root_panel.visible:
			_refresh_agent_list()
		get_viewport().set_input_as_handled()

## Creates begraph_debug_toggle with F3 as default if the project doesn't already define it, so
## the overlay works "out of the box" without manual configuration of the Input Map.
func _ensure_toggle_action() -> void:
	if InputMap.has_action(toggle_action):
		return
	InputMap.add_action(toggle_action)
	var ev := InputEventKey.new()
	ev.keycode = BG.resolve_keycode_setting(BehaviorGraphLayout.RUNTIME_OVERLAY_TOGGLE_KEY_SETTING, "F3", KEY_F3)
	InputMap.action_add_event(toggle_action, ev)

## Rebuilds agent_option starting from BehaviorAgent.DEBUG_GROUP, discarding instances that are no longer
## valid. Calls _select_agent() (which rebuilds the entire graph view) ONLY when the
## selection actually changes, not at every periodic refresh, to avoid losing the view's pan/zoom
## every second.
func _refresh_agent_list() -> void:
	if not root_panel.visible:
		return

	var agents : Array[BehaviorAgent] = []
	for n in get_tree().get_nodes_in_group(BehaviorAgent.DEBUG_GROUP):
		if is_instance_valid(n) and n is BehaviorAgent:
			agents.append(n)

	agent_option.clear()

	if agents.is_empty():
		no_agent_label.visible = true
		graph_panel.visible = false
		if _current_agent != null:
			_select_agent(null)
		return

	no_agent_label.visible = false
	graph_panel.visible = true

	var reselect_index : int = -1
	for i in agents.size():
		var agent := agents[i]
		agent_option.add_item(_agent_label(agent), i)
		agent_option.set_item_metadata(i, agent)
		if agent == _current_agent:
			reselect_index = i

	if reselect_index != -1:
		agent_option.select(reselect_index) # doesn't emit item_selected: no useless rebuild
	else:
		agent_option.select(0)
		_select_agent(agents[0])

func _agent_label(agent: BehaviorAgent) -> String:
	var info : Dictionary = agent.get_debug_graph_info()
	var graph_name : String = String(info.get("name", ""))
	return "%s (%s)" % [agent.get_path(), graph_name] if graph_name != "" else str(agent.get_path())

func _on_agent_selected(index: int) -> void:
	_select_agent(agent_option.get_item_metadata(index))

func _select_agent(agent: BehaviorAgent) -> void:
	_unbind_observed_graph()
	_current_agent = agent
	_blackboard_rows.clear()
	blackboard_tree.clear()
	blackboard_tree.create_item()
	if agent == null or not is_instance_valid(agent) or agent.get_debug_graph() == null:
		debug_view.set_graph(null)
		graph_label.text = "Graph: Waiting for a Behavior Agent..."
		running_label.text = "Running: Waiting for a Behavior Agent..."
		return
	var info : Dictionary = agent.get_debug_graph_info()
	var graph_name : String = String(info.get("path", ""))
	if graph_name.is_empty():
		graph_name = String(info.get("name", ""))
	graph_label.text = "Graph: %s" % graph_name if graph_name != "" else "Graph: (unnamed)"
	var graph : BehaviorGraph = agent.get_debug_graph()
	debug_view.set_graph(graph)
	_observed_graph = graph
	graph.blackboard_value_changed.connect(_on_bb_value_changed)
	for variable : BlackboardVariable in graph.blackboard:
		if variable != null:
			BG.upsert_blackboard_row(blackboard_tree, _blackboard_rows, String(variable.name), typeof(variable.value), variable.value, null, BG.format_share_scope_tag(variable))
	_refresh_running_label(graph)

func _on_bb_value_changed(key: StringName, value: Variant) -> void:
	var v : BlackboardVariable = _observed_graph.get_blackboard_property(key) if _observed_graph != null else null
	BG.upsert_blackboard_row(blackboard_tree, _blackboard_rows, String(key), typeof(value), value, null, BG.format_share_scope_tag(v))

func _refresh_running_only() -> void:
	if not root_panel.visible or _observed_graph == null:
		return
	_refresh_running_label(_observed_graph)

func _refresh_running_label(graph: BehaviorGraph) -> void:
	var running : Array[String] = []
	for node in graph.nodes.values():
		if node == null:
			continue
		if node.last_status == BehaviorNode.Status.RUNNING:
			running.append(String(node.resource_name))
	running_label.text = "Running: %s" % [running] if not running.is_empty() else "Running: none"
