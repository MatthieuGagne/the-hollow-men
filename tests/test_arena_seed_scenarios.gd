# tests/test_arena_seed_scenarios.gd
extends GutTest

## Guards the authored seed scenarios: every .tres on disk must survive
## validation, so a typo in an id fails the suite instead of silently vanishing
## from the arena menu.

func test_every_seed_scenario_is_valid() -> void:
	var loaded := ArenaScenarios.load_all()
	assert_eq(loaded.size(), 5, "all five seed scenarios must load and validate")


func test_seed_ids_are_the_expected_set() -> void:
	var ids: Array[String] = []
	for s: ArenaScenario in ArenaScenarios.load_all():
		ids.append(s.id)
	ids.sort()
	assert_eq(ids, ["boss_captain", "enforcer_summon", "full_party_mixed",
		"reid_solo_shade", "rookie_pair"] as Array[String])


func test_seeds_are_sorted_by_display_name() -> void:
	var names := ArenaScenarios.display_names(ArenaScenarios.load_all())
	var sorted_names := PackedStringArray(names)
	sorted_names.sort()
	assert_eq(names, sorted_names)
