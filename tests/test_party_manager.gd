extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

func before_each() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	PartyManager._progression.clear()
	PartyManager._seed_progression()

func _make_named_combatant(name: String) -> Combatant:
	var d := CombatantDefinition.new()
	d.character_name = name
	return Combatant.from_definition(d)

func test_get_active_members_returns_permanent_and_temporary() -> void:
	var a: Combatant = _make_named_combatant("A")
	var b: Combatant = _make_named_combatant("B")
	PartyManager.add_member(a)
	PartyManager.add_temporary(b)
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 2)
	assert_eq(members[0].character_name, "A")
	assert_eq(members[1].character_name, "B")

func test_add_member_persists_across_calls() -> void:
	var c: Combatant = _make_named_combatant("C")
	PartyManager.add_member(c)
	assert_eq(PartyManager.get_active_members().size(), 1)

func test_add_temporary_appears_in_active_members() -> void:
	var guest: Combatant = _make_named_combatant("Guest")
	PartyManager.add_temporary(guest)
	assert_true(PartyManager.has_member("Guest"))

func test_remove_temporary_members_clears_guests_only() -> void:
	var perm: Combatant = _make_named_combatant("Perm")
	var temp: Combatant = _make_named_combatant("Temp")
	PartyManager.add_member(perm)
	PartyManager.add_temporary(temp)
	PartyManager.remove_temporary_members()
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 1)
	assert_eq(members[0].character_name, "Perm")

func test_has_member_returns_false_when_absent() -> void:
	assert_false(PartyManager.has_member("Nobody"))

func test_has_member_finds_temporary_member() -> void:
	var g: Combatant = _make_named_combatant("Iris")
	PartyManager.add_temporary(g)
	assert_true(PartyManager.has_member("Iris"))

func test_remove_temporary_does_not_affect_permanent() -> void:
	var perm: Combatant = _make_named_combatant("Reid")
	PartyManager.add_member(perm)
	PartyManager.remove_temporary_members()
	assert_true(PartyManager.has_member("Reid"))


func test_seed_progression_defaults_all_characters_level_one() -> void:
	assert_eq(PartyManager.get_level("reid"), 1)
	assert_eq(PartyManager.get_xp("reid"), 0)
	assert_eq(PartyManager.get_level("iris"), 1, "non-party characters are tracked too")


func test_award_xp_to_living_member_levels_up() -> void:
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	PartyManager.add_member(reid)
	var leveled := PartyManager.award_xp([reid], 100)  # exactly the 1->2 threshold
	assert_eq(PartyManager.get_level("reid"), 2)
	assert_eq(reid.level, 2, "the live combatant's level is synced")
	assert_eq(leveled.size(), 1)
	assert_eq(leveled[0]["name"], "Reid")
	assert_eq(leveled[0]["to"], 2)


func test_award_xp_below_threshold_no_levelup() -> void:
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	PartyManager.add_member(reid)
	var leveled := PartyManager.award_xp([reid], 50)
	assert_eq(PartyManager.get_level("reid"), 1)
	assert_eq(PartyManager.get_xp("reid"), 50)
	assert_eq(leveled.size(), 0)


func test_add_member_at_level_seeds_progression_and_syncs_combatant() -> void:
	PartyManager.add_member_at_level("iris", 4)
	assert_eq(PartyManager.get_level("iris"), 4)
	assert_eq(PartyManager.get_xp("iris"), 0)
	assert_true(PartyManager.has_member("Iris"))
	var members := PartyManager.get_active_members()
	assert_eq(members[members.size() - 1].level, 4, "the joined combatant is at the matched level")


func test_snapshot_and_restore_progression_round_trips() -> void:
	PartyManager.set_progression("reid", 5, 42)
	PartyManager.set_progression("iris", 3, 7)
	var snap := PartyManager.snapshot_progression()
	PartyManager._progression.clear()
	PartyManager.restore_progression(snap)
	assert_eq(PartyManager.get_level("reid"), 5)
	assert_eq(PartyManager.get_xp("reid"), 42)
	assert_eq(PartyManager.get_level("iris"), 3)


func test_snapshot_roster_lists_permanent_ids() -> void:
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	PartyManager.add_member(reid)
	assert_eq(PartyManager.snapshot_roster(), ["reid"])


func test_restore_roster_rebuilds_combatants_at_stored_level() -> void:
	PartyManager.set_progression("reid", 3, 0)
	PartyManager.restore_roster(["reid"])
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 1)
	assert_eq(members[0].id, "reid")
	assert_eq(members[0].level, 3, "restored combatant uses stored level")


func test_restore_roster_empty_defaults_to_reid() -> void:
	PartyManager.restore_roster([])
	assert_true(PartyManager.has_member("Reid"), "a legacy/empty roster falls back to Reid")


func test_award_xp_multi_member_only_levelers_reported() -> void:
	# Two members, same XP grant: one crosses the 1->2 threshold (100), one doesn't.
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	var iris: Combatant = Combatant.from_definition(load("res://characters/iris.tres"))
	PartyManager.add_member(reid)
	PartyManager.add_member(iris)
	PartyManager.set_progression("iris", 1, 60)  # iris starts 60 into level 1
	var leveled := PartyManager.award_xp([reid, iris], 50)
	# reid: 0+50 = 50 -> still level 1; iris: 60+50 = 110 -> level 2 (xp 10)
	assert_eq(PartyManager.get_level("reid"), 1)
	assert_eq(PartyManager.get_level("iris"), 2)
	assert_eq(PartyManager.get_xp("iris"), 10)
	assert_eq(leveled.size(), 1, "only the member who leveled up is reported")
	assert_eq(leveled[0]["name"], "Iris")
	assert_eq(leveled[0]["to"], 2)


func test_snapshot_progression_is_isolated_from_later_mutation() -> void:
	PartyManager.set_progression("reid", 4, 20)
	var snap := PartyManager.snapshot_progression()
	# Mutating the store after snapshotting must not change the snapshot (deep copy).
	PartyManager.set_progression("reid", 9, 99)
	assert_eq(snap["reid"]["level"], 4, "snapshot must be isolated from later store mutation")
	assert_eq(snap["reid"]["xp"], 20)


func test_reset_to_new_game_clears_progression_roster_and_reseeds_reid() -> void:
	PartyManager.set_progression("reid", 7, 50)
	PartyManager.add_member_at_level("iris", 7)
	PartyManager.reset_to_new_game()
	# Progression wiped back to Lv1 for everyone.
	assert_eq(PartyManager.get_level("reid"), 1)
	assert_eq(PartyManager.get_xp("reid"), 0)
	assert_eq(PartyManager.get_level("iris"), 1)
	# Roster is Reid only, freshly rebuilt at Lv1.
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 1)
	assert_eq(members[0].id, "reid")
	assert_eq(members[0].level, 1)
	assert_false(PartyManager.has_member("Iris"), "Iris must not survive a new game")


# --- Arena roster loading (#186) ---

func _arena_entry(id: String, level: int) -> ArenaPartyEntry:
	var e := ArenaPartyEntry.new()
	e.character_id = id
	e.level = level
	return e


func test_load_roster_replaces_the_roster_in_order() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("margot", 3), _arena_entry("reid", 7)])
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 2)
	assert_eq(members[0].id, "margot")
	assert_eq(members[1].id, "reid")


func test_load_roster_applies_levels_and_progression() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("reid", 7)])
	assert_eq(PartyManager.get_active_members()[0].level, 7)
	assert_eq(PartyManager.get_level("reid"), 7)
	assert_eq(PartyManager.get_xp("reid"), 0, "level is set directly, no XP progress into it")


func test_load_roster_clears_temporary_members() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.add_temporary(Combatant.from_definition(GameData.get_definition("iris")))
	PartyManager.load_roster([_arena_entry("reid", 1)])
	assert_eq(PartyManager.get_active_members().size(), 1)


func test_load_roster_with_reset_restores_full_hp_and_clears_state() -> void:
	PartyManager.reset_to_new_game()
	var before: Combatant = PartyManager.get_active_members()[0]
	before.take_damage(10)
	before.add_pressure(3)
	PartyManager.load_roster([_arena_entry("reid", 1)], true)
	var after: Combatant = PartyManager.get_active_members()[0]
	assert_eq(after.current_hp, after.max_hp, "reset rebuilds the combatant at full HP")
	assert_eq(after.pressure, 0)
	assert_eq(after.limit_gauge, 0.0)


func test_load_roster_without_reset_keeps_existing_runtime_state() -> void:
	PartyManager.reset_to_new_game()
	var before: Combatant = PartyManager.get_active_members()[0]
	before.take_damage(10)
	var wounded: int = before.current_hp
	PartyManager.load_roster([_arena_entry("reid", 1)], false)
	assert_eq(PartyManager.get_active_members()[0].current_hp, wounded)


func test_load_roster_without_reset_still_adds_missing_members_at_full_hp() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("reid", 1), _arena_entry("iris", 4)], false)
	var iris: Combatant = PartyManager.get_active_members()[1]
	assert_eq(iris.id, "iris")
	assert_eq(iris.current_hp, iris.max_hp)


func test_load_roster_without_reset_drops_members_not_in_the_scenario() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("iris", 1)], false)
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 1)
	assert_eq(members[0].id, "iris")


func test_load_roster_without_reset_rebuilds_a_repeated_id_as_a_distinct_combatant() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("reid", 1), _arena_entry("reid", 2)], false)
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 2)
	assert_ne(members[0], members[1], "a repeated id must not alias one Combatant across slots")
	assert_eq(members[0].level, 1)
	assert_eq(members[1].level, 2)

func test_load_roster_without_reset_clamps_hp_and_pp_on_a_level_down_carry() -> void:
	PartyManager.reset_to_new_game()
	PartyManager.load_roster([_arena_entry("reid", 7)], true)
	PartyManager.load_roster([_arena_entry("reid", 3)], false)
	var reid: Combatant = PartyManager.get_active_members()[0]
	assert_eq(reid.level, 3)
	assert_true(reid.current_hp <= reid.max_hp, "HP must be clamped to the lower level's maximum")
	assert_true(reid.current_pp <= reid.max_pp, "PP must be clamped to the lower level's maximum")


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()


func after_all() -> void:
	PartyManager.restore_state(_party_state)
