# tests/test_arena_scenarios.gd
extends GutTest

## The scan is split: select_valid() is pure (in-memory array in, filtered array
## out) and carries all the policy; load_all() is the thin filesystem wrapper.

func _scenario(id: String, display_name: String) -> ArenaScenario:
	var s := ArenaScenario.new()
	s.id = id
	s.display_name = display_name
	var e := ArenaPartyEntry.new()
	e.character_id = "reid"
	e.level = 1
	s.party = [e]
	s.enemies = "shade"
	return s


func test_select_valid_keeps_a_valid_scenario() -> void:
	var out := ArenaScenarios.select_valid([_scenario("a", "Alpha")])
	assert_eq(out.size(), 1)
	assert_eq(out[0].id, "a")


func test_select_valid_drops_an_invalid_scenario() -> void:
	var bad := _scenario("b", "Bravo")
	bad.enemies = "no_such_enemy"
	assert_eq(ArenaScenarios.select_valid([bad]).size(), 0)


func test_select_valid_drops_a_duplicate_id_keeping_the_first() -> void:
	var first := _scenario("dup", "First")
	var second := _scenario("dup", "Second")
	var out := ArenaScenarios.select_valid([first, second])
	assert_eq(out.size(), 1)
	assert_eq(out[0].display_name, "First")


func test_select_valid_drops_nulls() -> void:
	assert_eq(ArenaScenarios.select_valid([null, _scenario("a", "Alpha")]).size(), 1)


func test_select_valid_sorts_by_display_name() -> void:
	var out := ArenaScenarios.select_valid([
		_scenario("c", "Charlie"), _scenario("a", "Alpha"), _scenario("b", "Bravo")])
	assert_eq(out[0].display_name, "Alpha")
	assert_eq(out[1].display_name, "Bravo")
	assert_eq(out[2].display_name, "Charlie")


func test_display_names_maps_to_a_string_list() -> void:
	var out := ArenaScenarios.display_names(ArenaScenarios.select_valid([
		_scenario("a", "Alpha"), _scenario("b", "Bravo")]))
	assert_eq(out, PackedStringArray(["Alpha", "Bravo"]))


func test_load_all_on_a_missing_directory_returns_empty() -> void:
	assert_eq(ArenaScenarios.load_all("res://arena/no_such_dir/").size(), 0)
