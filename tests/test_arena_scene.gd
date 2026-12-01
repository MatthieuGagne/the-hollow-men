# tests/test_arena_scene.gd
extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

## The arena is a real, reachable scene (#186). This guards the wiring that the
## map/terminal tests cannot see: the room root resolves its world layer, the
## default spawn satisfies BaseRoom's assertion, and both terminals are on
## distinct cells with the ArenaTerminal script attached.

const ARENA_SCENE: String = "res://scenes/world/Arena.tscn"
const TEST_LOG_DIR: String = "user://arena_test_scene/"

var _saved_pending_position: Variant = null
var _saved_pending_facing: Variant = null
var _saved_pending_spawn: String = ""
var _saved_has_pending_position: bool = false


func _clear_dir(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_navigational = false
	dir.include_hidden = false
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if not dir.current_is_dir():
			dir.remove(entry)
		entry = dir.get_next()
	dir.list_dir_end()


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()
	# Opening the log viewer reads BattleLog; keep it off the developer's real
	# directory. Teardown clears this constant, never the mutable global.
	BattleLog.set_log_dir(TEST_LOG_DIR)


func after_all() -> void:
	PartyManager.restore_state(_party_state)
	_clear_dir(TEST_LOG_DIR)
	BattleLog.reset_log_dir()


func before_each() -> void:
	_saved_pending_position = SceneManager.pending_position
	_saved_pending_facing = SceneManager.pending_facing
	_saved_pending_spawn = SceneManager.pending_spawn_point
	_saved_has_pending_position = SceneManager.has_pending_position
	# Force the default spawn path so the assertion below is actually exercised.
	SceneManager.has_pending_position = false
	SceneManager.pending_spawn_point = ""


func after_each() -> void:
	SceneManager.pending_position = _saved_pending_position
	SceneManager.pending_facing = _saved_pending_facing
	SceneManager.pending_spawn_point = _saved_pending_spawn
	SceneManager.has_pending_position = _saved_has_pending_position
	CellRegistry.clear()


func _spawn_arena() -> BaseRoom:
	var packed: PackedScene = load(ARENA_SCENE)
	assert_not_null(packed, "Arena.tscn must load as a PackedScene")
	var arena := packed.instantiate() as BaseRoom
	add_child_autofree(arena)
	return arena


func test_scene_instantiates_as_base_room_without_a_root_script_override() -> void:
	var arena := _spawn_arena()
	assert_not_null(arena, "Arena.tscn must instantiate as a BaseRoom")
	# A script override on an instanced inherited root does not bind in Godot;
	# behaviour must live on child nodes, so the root keeps BaseRoom's script.
	assert_eq(arena.get_script(), load("res://scripts/world/base_room.gd"))


func test_expected_children_exist() -> void:
	var arena := _spawn_arena()
	for path: String in ["arena", "DefaultSpawn", "ScenarioTerminal", "LogTerminal", "Player"]:
		assert_not_null(arena.get_node_or_null(path), "Arena must have a %s child" % path)


func test_world_layer_path_resolves_to_the_arena_tilemap() -> void:
	var arena := _spawn_arena()
	var layer := arena.get_node_or_null(arena.world_layer_path) as TileMapLayer
	assert_not_null(layer, "world_layer_path must resolve to a TileMapLayer")
	assert_eq(layer.name, "arena")


func test_default_spawn_exists_at_the_room_centre() -> void:
	var arena := _spawn_arena()
	var spawn := arena.get_node_or_null("DefaultSpawn") as SpawnPoint
	assert_not_null(spawn)
	assert_eq(spawn.spawn_id, "default")
	assert_eq(spawn.position, Vector2(160, 112))
	# BaseRoom._resolve_spawn() would have asserted before this point; reaching
	# here with the player snapped to the spawn's tile proves it is satisfied.
	assert_eq(arena.get_node("Player").position,
		Player.snap_to_grid(Vector2(160, 112), 16))


func test_terminals_carry_the_script_on_distinct_cells() -> void:
	var arena := _spawn_arena()
	var scenario := arena.get_node("ScenarioTerminal")
	var log_terminal := arena.get_node("LogTerminal")
	assert_true(scenario is ArenaTerminal, "ScenarioTerminal must use ArenaTerminal")
	assert_true(log_terminal is ArenaTerminal, "LogTerminal must use ArenaTerminal")
	assert_eq(scenario.get_cell(), Vector2i(8, 5))
	assert_eq(log_terminal.get_cell(), Vector2i(12, 5))
	assert_ne(scenario.get_cell(), log_terminal.get_cell())


func test_terminals_are_registered_on_their_cells() -> void:
	var arena := _spawn_arena()
	assert_eq(CellRegistry.get_interactable(Vector2i(8, 5)),
		arena.get_node("ScenarioTerminal"))
	assert_eq(CellRegistry.get_interactable(Vector2i(12, 5)),
		arena.get_node("LogTerminal"))


# --- Scenario menu + controller wiring (#186, Batch 3) ---

func test_ui_layer_holds_the_scenario_menu() -> void:
	var arena := _spawn_arena()
	var ui := arena.get_node_or_null("UI") as CanvasLayer
	assert_not_null(ui, "Arena must have a UI CanvasLayer")
	var menu := arena.get_node_or_null("UI/ArenaScenarioMenu")
	assert_not_null(menu, "Arena must hold the scenario menu under UI")
	assert_true(menu is ArenaScenarioMenu,
		"UI/ArenaScenarioMenu must be an ArenaScenarioMenu instance")


func test_controller_sits_after_the_ui_and_terminals_in_child_order() -> void:
	# @onready lookups resolve against already-entered siblings; a controller
	# declared before UI would see a half-built tree.
	var arena := _spawn_arena()
	var children := arena.get_children()
	var controller_node := arena.get_node_or_null("ArenaController")
	assert_not_null(controller_node, "Arena must have an ArenaController child")
	var controller_idx := children.find(controller_node)
	for path: String in ["UI", "ScenarioTerminal", "LogTerminal"]:
		assert_gt(controller_idx, children.find(arena.get_node(path)),
			"ArenaController must come after %s in child order" % path)


func test_controller_resolves_its_menu_and_player() -> void:
	var arena := _spawn_arena()
	var controller: ArenaController = arena.get_node("ArenaController")
	assert_eq(controller._menu, arena.get_node("UI/ArenaScenarioMenu"),
		"controller must resolve the scenario menu")
	assert_eq(controller._player, arena.get_node("Player"),
		"controller must resolve the player")
	assert_eq(controller._scenarios.size(), 5,
		"all five seed scenarios must load")


func test_ui_holds_the_battle_log_window() -> void:
	var arena := _spawn_arena()
	var window := arena.get_node_or_null("UI/BattleLogWindow")
	assert_not_null(window, "Arena must hold the log viewer under UI")
	assert_true(window is BattleLogWindow,
		"UI/BattleLogWindow must be a BattleLogWindow instance")


func test_battle_log_window_renders_natively_outside_the_pixel_viewport() -> void:
	# An embedded subwindow is drawn inside the 320x180 stretched viewport and
	# scaled down, which defeats the whole reason the viewer is a Window. The
	# property must survive scene instantiation.
	var arena := _spawn_arena()
	var window: BattleLogWindow = arena.get_node("UI/BattleLogWindow")
	assert_true(window.force_native,
		"the log viewer must be a native OS window, not an embedded subwindow")


func test_controller_resolves_the_battle_log_window() -> void:
	var arena := _spawn_arena()
	var controller: ArenaController = arena.get_node("ArenaController")
	assert_true(controller._log_window is BattleLogWindow,
		"controller must resolve the log viewer as its real type")
	assert_eq(controller._log_window, arena.get_node("UI/BattleLogWindow"),
		"controller must resolve UI/BattleLogWindow")


func test_scenario_terminal_interact_opens_the_menu_with_five_rows() -> void:
	var arena := _spawn_arena()
	var menu: ArenaScenarioMenu = arena.get_node("UI/ArenaScenarioMenu")
	var player: Player = arena.get_node("Player")
	assert_false(menu.visible, "precondition: the menu starts hidden")
	arena.get_node("ScenarioTerminal").interact()
	assert_true(menu.visible, "interacting with the scenario terminal opens the menu")
	assert_eq(menu.row_count(), 5, "the menu must list all five seed scenarios")
	var expected := ArenaScenarios.display_names(ArenaScenarios.load_all())
	for i: int in expected.size():
		assert_eq(menu.row_text(i), expected[i],
			"row %d must show the scenario's display name" % i)
	assert_true(player._menu_blocked,
		"the player must not walk while the menu is open")
	# Drain the menu's per-frame cursor coroutines before the node is freed.
	await get_tree().process_frame


func test_cancelling_the_menu_unblocks_the_player() -> void:
	var arena := _spawn_arena()
	var menu: ArenaScenarioMenu = arena.get_node("UI/ArenaScenarioMenu")
	var player: Player = arena.get_node("Player")
	arena.get_node("ScenarioTerminal").interact()
	menu.cancel()
	assert_false(menu.visible, "cancel must hide the menu")
	assert_false(player._menu_blocked, "cancel must release the player")
	await get_tree().process_frame


func test_choosing_a_scenario_prepares_the_launch() -> void:
	var arena := _spawn_arena()
	var menu: ArenaScenarioMenu = arena.get_node("UI/ArenaScenarioMenu")
	var player: Player = arena.get_node("Player")
	# The launch path mutates two autoloads; restore both so a later suite that
	# assumes new-game state is unaffected.
	var saved_battle := {
		"enemies": BattleContext.enemies,
		"background": BattleContext.background_id,
		"scene": BattleContext.return_scene,
		"spawn": BattleContext.return_spawn,
		"log": BattleContext.log_battle,
		"scenario": BattleContext.scenario_id,
	}
	var saved_roster := PartyManager.snapshot_roster()
	var saved_progression := PartyManager.snapshot_progression()
	var saved_runtime := PartyManager.snapshot_party_runtime()
	arena.get_node("ScenarioTerminal").interact()
	menu.confirm()
	# Row 0 is the first display-sorted scenario; confirm() calls the launch
	# path, which fills BattleContext before the scene change. Kill the fade
	# tween so the leaked change_scene coroutine never swaps the runner scene.
	for tween: Tween in get_tree().get_processed_tweens():
		tween.kill()
	assert_eq(BattleContext.enemies, "shade",
		"confirming row 0 must install the first scenario's enemy comp")
	assert_eq(BattleContext.background_id, "alley",
		"the scenario's background must reach BattleContext")
	assert_eq(BattleContext.return_scene, ArenaController.ARENA_SCENE)
	assert_eq(BattleContext.scenario_id, "reid_solo_shade")
	assert_true(BattleContext.log_battle)
	assert_false(player._menu_blocked, "choosing must release the player")
	BattleContext.configure(saved_battle["enemies"], saved_battle["background"],
		saved_battle["scene"], saved_battle["spawn"], saved_battle["log"],
		saved_battle["scenario"])
	PartyManager.restore_progression(saved_progression)
	PartyManager.restore_roster(saved_roster)
	PartyManager.restore_party_runtime(saved_runtime)
	await get_tree().process_frame


func test_log_terminal_opens_the_window_and_blocks_the_player() -> void:
	var arena := _spawn_arena()
	var window: BattleLogWindow = arena.get_node("UI/BattleLogWindow")
	var player: Player = arena.get_node("Player")
	assert_false(window.visible, "precondition: the log viewer starts hidden")
	assert_false(player._menu_blocked, "precondition: the player starts free")
	arena.get_node("LogTerminal").interact()
	assert_true(window.visible, "the log terminal must open the viewer")
	assert_true(player._menu_blocked,
		"the player must not walk while the log viewer is open")
	await get_tree().process_frame


func test_closing_the_log_window_unblocks_the_player() -> void:
	var arena := _spawn_arena()
	var window: BattleLogWindow = arena.get_node("UI/BattleLogWindow")
	var player: Player = arena.get_node("Player")
	arena.get_node("LogTerminal").interact()
	assert_true(player._menu_blocked, "precondition: opening blocks the player")
	window.close_requested.emit()
	assert_false(window.visible, "closing must hide the viewer")
	assert_false(player._menu_blocked, "closing must release the player")
	await get_tree().process_frame
