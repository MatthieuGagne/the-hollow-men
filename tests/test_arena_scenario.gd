# tests/test_arena_scenario.gd
extends GutTest

## ArenaScenario.validation_error() is the single gate that keeps a malformed
## .tres out of the arena menu. It returns "" when the scenario is usable and a
## human-readable reason otherwise.

func _entry(id: String, level: int) -> ArenaPartyEntry:
	var e := ArenaPartyEntry.new()
	e.character_id = id
	e.level = level
	return e


func _valid() -> ArenaScenario:
	var s := ArenaScenario.new()
	s.id = "reid_solo"
	s.display_name = "Reid solo vs Shade"
	s.party = [_entry("reid", 1)]
	s.enemies = "shade"
	return s


func test_game_data_has_definition_true_for_known_id() -> void:
	assert_true(GameData.has_definition("reid"))
	assert_true(GameData.has_definition("shade"))


func test_game_data_has_definition_false_for_unknown_id_without_asserting() -> void:
	assert_false(GameData.has_definition("no_such_combatant"))


func test_valid_scenario_has_no_error() -> void:
	assert_eq(_valid().validation_error(), "")


func test_empty_id_is_an_error() -> void:
	var s := _valid()
	s.id = ""
	assert_string_contains(s.validation_error(), "id")


func test_empty_display_name_is_an_error() -> void:
	var s := _valid()
	s.display_name = ""
	assert_string_contains(s.validation_error(), "display_name")


func test_empty_party_is_an_error() -> void:
	var s := _valid()
	s.party = []
	assert_string_contains(s.validation_error(), "party")


func test_unknown_character_id_is_an_error() -> void:
	var s := _valid()
	s.party = [_entry("gideon", 1)]
	assert_string_contains(s.validation_error(), "gideon")


func test_character_id_that_names_an_enemy_is_an_error() -> void:
	var s := _valid()
	s.party = [_entry("shade", 1)]
	assert_string_contains(s.validation_error(), "shade")


func test_level_below_one_is_an_error() -> void:
	var s := _valid()
	s.party = [_entry("reid", 0)]
	assert_string_contains(s.validation_error(), "level")


func test_empty_enemies_is_an_error() -> void:
	var s := _valid()
	s.enemies = ""
	assert_string_contains(s.validation_error(), "enemies")


func test_unknown_enemy_id_is_an_error() -> void:
	var s := _valid()
	s.enemies = "shade,no_such_enemy"
	assert_string_contains(s.validation_error(), "no_such_enemy")


func test_enemy_id_that_names_a_character_is_an_error() -> void:
	var s := _valid()
	s.enemies = "reid"
	assert_string_contains(s.validation_error(), "reid")


func test_enemy_ids_tolerate_whitespace() -> void:
	var s := _valid()
	s.enemies = "shade , security_rookie"
	assert_eq(s.validation_error(), "")


func test_enemy_ids_returns_trimmed_list() -> void:
	var s := _valid()
	s.enemies = "shade , security_rookie"
	assert_eq(s.enemy_ids(), PackedStringArray(["shade", "security_rookie"]))


func test_reset_on_launch_defaults_true() -> void:
	assert_true(ArenaScenario.new().reset_on_launch)


func test_duplicate_party_character_id_is_an_error() -> void:
	var s := _valid()
	s.party = [_entry("reid", 1), _entry("reid", 2)]
	assert_string_contains(s.validation_error(), "reid")
	assert_string_contains(s.validation_error(), "duplicate")
