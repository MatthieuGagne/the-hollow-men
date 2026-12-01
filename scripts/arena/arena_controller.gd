class_name ArenaController
extends Node

## Owns the arena's behaviour. This is a CHILD node, not the room's root script:
## a script override on an instanced inherited-scene root does not bind in Godot
## (the root keeps BaseRoom's script), so the arena keeps its behaviour in a child.

const ARENA_SCENE: String = "res://scenes/world/Arena.tscn"
const ARENA_SPAWN: String = "default"
const BATTLE_SCENE: String = "res://scenes/battle/BattleScene.tscn"

var _scenarios: Array[ArenaScenario] = []

@onready var _menu: ArenaScenarioMenu = get_parent().get_node("UI/ArenaScenarioMenu")
@onready var _log_window: BattleLogWindow = get_parent().get_node("UI/BattleLogWindow")
@onready var _player: Player = get_parent().get_node("Player")


func _ready() -> void:
	_scenarios = ArenaScenarios.load_all()
	get_parent().get_node("ScenarioTerminal").activated.connect(_on_scenario_terminal)
	get_parent().get_node("LogTerminal").activated.connect(_on_log_terminal)
	_menu.scenario_chosen.connect(_on_scenario_chosen)
	_menu.cancelled.connect(_on_menu_closed)
	_log_window.close_requested.connect(_on_log_window_closed)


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
	_log_window.open()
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
		ARENA_SCENE, ARENA_SPAWN, true, scenario.id, BattleContext.StartReset.EPHEMERAL)


func launch(scenario: ArenaScenario) -> void:
	prepare_launch(scenario)
	SceneManager.change_scene(BATTLE_SCENE)
