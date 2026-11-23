# tests/test_arena_scene.gd
extends GutTest

## The arena is a real, reachable scene (#186). This guards the wiring that the
## map/terminal tests cannot see: the room root resolves its world layer, the
## default spawn satisfies BaseRoom's assertion, and both terminals are on
## distinct cells with the ArenaTerminal script attached.

const ARENA_SCENE: String = "res://scenes/world/Arena.tscn"

var _saved_pending_position: Variant = null
var _saved_pending_facing: Variant = null
var _saved_pending_spawn: String = ""
var _saved_has_pending_position: bool = false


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
