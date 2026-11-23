class_name ArenaController
extends Node

## Owns the arena's behaviour. This is a CHILD node, not the room's root script:
## a script override on an instanced inherited-scene root does not bind in Godot
## (the root keeps BaseRoom's script), which is why TestRoom had the same shape.

const ARENA_SCENE: String = "res://scenes/world/Arena.tscn"
const ARENA_SPAWN: String = "default"
const BATTLE_SCENE: String = "res://scenes/battle/BattleScene.tscn"

var _scenarios: Array[ArenaScenario] = []

@onready var _menu: ArenaScenarioMenu = get_parent().get_node("UI/ArenaScenarioMenu")
# Task 15 builds BattleLogWindow and Task 16 adds it to Arena.tscn. Until then
# the node is absent: a hard get_node() would error and abort _ready(), and the
# connect below would fail too. Task 16 tightens this back to a typed lookup.
@onready var _log_window: Node = get_parent().get_node_or_null("UI/BattleLogWindow")
@onready var _player: Player = get_parent().get_node("Player")


func _ready() -> void:
	_scenarios = ArenaScenarios.load_all()
	get_parent().get_node("ScenarioTerminal").activated.connect(_on_scenario_terminal)
	get_parent().get_node("LogTerminal").activated.connect(_on_log_terminal)
	_menu.scenario_chosen.connect(_on_scenario_chosen)
	_menu.cancelled.connect(_on_menu_closed)
	# BattleLogWindow gains its real type in Task 16; until then the Node-typed
	# reference talks to it dynamically. Absent (Task 11–15) or signal-less
	# windows are tolerated: _on_log_terminal() refuses to open either.
	if _log_window != null and _log_window.has_signal("close_requested"):
		_log_window.connect("close_requested", _on_log_window_closed)


func _on_scenario_terminal() -> void:
	if _scenarios.is_empty():
		push_warning("ArenaController: no scenarios in %s" % ArenaScenarios.SCENARIO_DIR)
		return
	_player.set_menu_blocked(true)
	_menu.open(ArenaScenarios.display_names(_scenarios))


func _on_menu_closed() -> void:
	_player.set_menu_blocked(false)


func _on_scenario_chosen(index: int) -> void:
	_player.set_menu_blocked(false)
	launch(_scenarios[index])


func _on_log_terminal() -> void:
	# _log_window is Node-typed until Task 16. A stand-in without open()/the
	# close signal cannot be escaped from, so verify the contract before
	# blocking anything.
	if (_log_window == null
			or not _log_window.has_method("open")
			or not _log_window.has_signal("close_requested")):
		push_warning("ArenaController: BattleLogWindow cannot open/close; leaving input unlocked")
		return
	_log_window.call("open")
	_player.set_menu_blocked(true)


func _on_log_window_closed() -> void:
	_player.set_menu_blocked(false)


## Install the roster and the battle context for `scenario`. Split out from
## launch() so it is testable without a scene change.
##
## `force_reset` overrides the scenario's reset_on_launch. It exists for defeat
## retries: reset_on_launch = false means "carry attrition between won fights",
## but a defeat ends a gauntlet, so a retry must always rebuild the roster.
static func prepare_launch(scenario: ArenaScenario, force_reset: bool = false) -> void:
	PartyManager.load_roster(scenario.party, scenario.reset_on_launch or force_reset)
	BattleContext.configure(scenario.enemies, scenario.background_id,
		ARENA_SCENE, ARENA_SPAWN, true, scenario.id)


func launch(scenario: ArenaScenario) -> void:
	prepare_launch(scenario)
	SceneManager.change_scene(BATTLE_SCENE)
