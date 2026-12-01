# tests/test_battle_scene_arena_retry.gd
extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

## #186 AC5: losing an arena fight and choosing Try Again must re-enter the same
## scenario with a fresh roster (full HP/PP, no statuses, no Pressure). Story
## battles keep the plain reload — rebuilding the story party is issue #160 and
## out of scope here. The branch is keyed on BattleContext.scenario_id, which
## ArenaController.prepare_launch() sets and story battles leave "".

const BATTLE_SCENE_PATH: String = "res://scenes/battle/BattleScene.tscn"

var _saved_battle: Dictionary = {}
var _saved_roster: Array[String] = []
var _saved_progression: Dictionary = {}
var _saved_runtime: Array = []
var _scene: BattleScene


func before_each() -> void:
	_saved_battle = {
		"enemies": BattleContext.enemies,
		"background": BattleContext.background_id,
		"scene": BattleContext.return_scene,
		"spawn": BattleContext.return_spawn,
		"log": BattleContext.log_battle,
		"scenario": BattleContext.scenario_id,
	}
	_saved_roster = PartyManager.snapshot_roster()
	_saved_progression = PartyManager.snapshot_progression()
	_saved_runtime = PartyManager.snapshot_party_runtime()
	PartyManager.reset_to_new_game()
	BattleContext.configure()
	_scene = load(BATTLE_SCENE_PATH).instantiate()
	add_child_autofree(_scene)


func after_each() -> void:
	# The retry handler calls SceneManager.change_scene(), whose fade coroutine
	# would otherwise swap the runner scene mid-suite. Killing the tween leaves
	# the leaked coroutine parked on an await that never resumes.
	for tween: Tween in get_tree().get_processed_tweens():
		tween.kill()
	BattleContext.configure(_saved_battle["enemies"], _saved_battle["background"],
		_saved_battle["scene"], _saved_battle["spawn"], _saved_battle["log"],
		_saved_battle["scenario"])
	PartyManager.restore_progression(_saved_progression)
	PartyManager.restore_roster(_saved_roster)
	PartyManager.restore_party_runtime(_saved_runtime)


func _kill_party() -> Array[Combatant]:
	var members := PartyManager.get_active_members()
	for m: Combatant in members:
		m.current_hp = 0
	return members


# --- find_by_id ---

func test_find_by_id_returns_the_matching_scenario() -> void:
	var scenario := ArenaScenarios.find_by_id("reid_solo_shade")
	assert_not_null(scenario, "the seed scenario must be discoverable by id")
	assert_eq(scenario.id, "reid_solo_shade")
	assert_eq(scenario.enemies, "shade")


func test_find_by_id_returns_null_for_an_unknown_id() -> void:
	assert_null(ArenaScenarios.find_by_id("no_such_scenario"))


func test_find_by_id_returns_null_for_an_empty_id() -> void:
	assert_null(ArenaScenarios.find_by_id(""))


# --- Retry with a valid arena scenario ---

func test_retry_with_a_valid_arena_scenario_rebuilds_a_full_health_party() -> void:
	var scenario := ArenaScenarios.find_by_id("reid_solo_shade")
	assert_not_null(scenario, "seed scenario must exist for this test")
	ArenaController.prepare_launch(scenario)
	_kill_party()

	_scene._on_retry_requested()

	var members := PartyManager.get_active_members()
	assert_gt(members.size(), 0, "a retried arena fight needs a party")
	for m: Combatant in members:
		assert_true(m.is_alive(), "%s must be alive after an arena retry" % m.id)
		assert_eq(m.current_hp, m.max_hp, "%s must be at full HP" % m.id)
		assert_eq(m.current_pp, m.max_pp, "%s must be at full PP" % m.id)
		assert_eq(m.limit_gauge, 0.0, "%s must start with an empty limit gauge" % m.id)


func _scenario_without_reset() -> ArenaScenario:
	# reset_on_launch = false exists so a gauntlet can carry attrition between
	# WON fights. A defeat ends the gauntlet, so a retry must still rebuild.
	var s := ArenaScenario.new()
	s.id = "gauntlet_no_reset"
	s.display_name = "Gauntlet"
	s.reset_on_launch = false
	var e := ArenaPartyEntry.new()
	e.character_id = "reid"
	e.level = 1
	s.party = [e]
	s.enemies = "shade"
	return s


func test_retry_after_defeat_resets_even_when_the_scenario_opts_out() -> void:
	var scenario := _scenario_without_reset()
	ArenaController.prepare_launch(scenario)  # normal launch: carry-over allowed
	var dead := _kill_party()
	assert_false(dead[0].is_alive(), "precondition: the party is dead")

	_scene._restart_scenario(scenario)  # the retry branch

	for m: Combatant in PartyManager.get_active_members():
		assert_true(m.is_alive(),
			"%s must be revived after a defeat retry, whatever reset_on_launch says" % m.id)
		assert_eq(m.current_hp, m.max_hp, "%s must be at full HP" % m.id)


func test_the_defeat_menu_retry_signal_rebuilds_the_arena_party() -> void:
	# The shipping path is the signal, not a direct handler call: prove the
	# wiring in _ready() reaches the arena branch.
	var scenario := ArenaScenarios.find_by_id("full_party_mixed")
	assert_not_null(scenario, "seed scenario must exist for this test")
	ArenaController.prepare_launch(scenario)
	var dead := _kill_party()

	_scene._defeat_menu.retry_requested.emit()

	var members := PartyManager.get_active_members()
	assert_eq(members.size(), dead.size(), "the scenario's party size must be restored")
	for m: Combatant in members:
		assert_true(m.is_alive(), "%s must be alive after choosing Try Again" % m.id)


func test_retry_with_a_valid_arena_scenario_reinstalls_the_same_scenario_context() -> void:
	var scenario := ArenaScenarios.find_by_id("reid_solo_shade")
	assert_not_null(scenario, "seed scenario must exist for this test")
	ArenaController.prepare_launch(scenario)
	# Corrupt the context as a failed run's aftermath would not, proving the
	# retry re-applies the scenario rather than trusting stale values.
	BattleContext.enemies = "security_rookie"
	BattleContext.background_id = "rooftop"

	_scene._on_retry_requested()

	assert_eq(BattleContext.scenario_id, "reid_solo_shade")
	assert_eq(BattleContext.enemies, "shade",
		"the retry must restore the scenario's enemy comp")
	assert_eq(BattleContext.background_id, "alley")
	assert_eq(BattleContext.return_scene, ArenaController.ARENA_SCENE)
	assert_eq(BattleContext.return_spawn, ArenaController.ARENA_SPAWN)
	assert_true(BattleContext.log_battle)


# --- Retry outside the arena (story battles, #160 remains open) ---

func test_retry_with_an_empty_scenario_id_leaves_the_roster_untouched() -> void:
	assert_eq(BattleContext.scenario_id, "", "story battles leave scenario_id empty")
	var dead := _kill_party()

	_scene._on_retry_requested()

	var members := PartyManager.get_active_members()
	assert_eq(members.size(), dead.size())
	for i in range(members.size()):
		assert_same(members[i], dead[i],
			"a story retry must reload with the same dead Combatant, unchanged (#160)")
		assert_eq(members[i].current_hp, 0, "a story retry must not heal")


func test_retry_with_an_empty_scenario_id_does_not_configure_the_arena() -> void:
	var dead := _kill_party()

	_scene._on_retry_requested()

	assert_eq(BattleContext.scenario_id, "", "a story retry must not invent a scenario id")
	assert_eq(BattleContext.return_scene, "", "a story retry must not redirect to the arena")
	assert_eq(PartyManager.get_active_members()[0], dead[0])


# --- Retry with a stale/unknown scenario id ---

func test_retry_with_an_unknown_scenario_id_warns_and_falls_back_to_a_plain_reload() -> void:
	BattleContext.configure("", "", "", "", false, "deleted_scenario")
	var dead := _kill_party()

	_scene._on_retry_requested()

	assert_push_warning("deleted_scenario",
		"a stale scenario id must degrade gracefully with a warning")
	var members := PartyManager.get_active_members()
	assert_eq(members.size(), dead.size())
	for i in range(members.size()):
		assert_same(members[i], dead[i],
			"an unknown scenario id must fall back to the plain reload")
	assert_eq(BattleContext.scenario_id, "deleted_scenario",
		"the fallback must not rewrite the context")


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()


func after_all() -> void:
	PartyManager.restore_state(_party_state)
