extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

## The controller is the launch path: scenario in, PartyManager roster +
## BattleContext + scene change out. The scene change itself is not exercised
## here (SceneManager fades and swaps the tree); launch_scenario() stops at
## configuring state, and the scene change is the smoketest's job.

func _scenario() -> ArenaScenario:
	var s := ArenaScenario.new()
	s.id = "t"
	s.display_name = "T"
	var e := ArenaPartyEntry.new()
	e.character_id = "reid"
	e.level = 6
	s.party = [e]
	s.enemies = "shade,security_rookie"
	s.background_id = "alley"
	return s


func before_each() -> void:
	BattleContext.configure()
	PartyManager.reset_to_new_game()


func test_prepare_installs_the_scenario_roster() -> void:
	ArenaController.prepare_launch(_scenario())
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), 1)
	assert_eq(members[0].id, "reid")
	assert_eq(members[0].level, 6)


func test_prepare_configures_the_enemy_comp_and_background() -> void:
	ArenaController.prepare_launch(_scenario())
	assert_eq(BattleContext.enemies, "shade,security_rookie")
	assert_eq(BattleContext.background_id, "alley")


func test_prepare_sets_the_return_scene_to_the_arena() -> void:
	ArenaController.prepare_launch(_scenario())
	assert_eq(BattleContext.return_scene, ArenaController.ARENA_SCENE)
	assert_eq(BattleContext.return_spawn, ArenaController.ARENA_SPAWN)


func test_prepare_turns_battle_logging_on() -> void:
	ArenaController.prepare_launch(_scenario())
	assert_true(BattleContext.log_battle)


func test_prepare_records_the_scenario_id_for_the_log_header() -> void:
	ArenaController.prepare_launch(_scenario())
	assert_eq(BattleContext.scenario_id, "t")


func test_prepare_without_reset_carries_runtime_state() -> void:
	# The gauntlet contract Task 3 established: a normal launch honours
	# reset_on_launch = false and keeps the members' runtime state.
	var s := _scenario()
	s.reset_on_launch = false
	ArenaController.prepare_launch(s)
	PartyManager.get_active_members()[0].current_hp = 1

	ArenaController.prepare_launch(s)

	assert_eq(PartyManager.get_active_members()[0].current_hp, 1,
		"a normal launch must still carry the wounded member forward")


func test_prepare_force_reset_overrides_the_scenarios_carry_over() -> void:
	var s := _scenario()
	s.reset_on_launch = false
	ArenaController.prepare_launch(s)
	PartyManager.get_active_members()[0].current_hp = 1

	ArenaController.prepare_launch(s, true)

	var member: Combatant = PartyManager.get_active_members()[0]
	assert_true(member.is_alive(), "force_reset must rebuild the member")
	assert_eq(member.current_hp, member.max_hp, "force_reset must restore full HP")


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()


func after_all() -> void:
	PartyManager.restore_state(_party_state)
