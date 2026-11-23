extends GutTest

## BattleScene must announce every resolved action exactly once, from all six
## resolution sites, with HP before/after per target. This is what the arena log
## is built from; a missing site is a silently incomplete log.

const BATTLE := preload("res://scenes/battle/BattleScene.tscn")
const SELF_BUFFER := "res://tests/fixtures/test_self_buffer.tres"
const AOE_HEALER := "res://tests/fixtures/test_aoe_healer.tres"
const AOE_CASTER := "res://tests/fixtures/test_aoe_caster.tres"

var _scene: BattleScene


func before_each() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()


func after_each() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()


func _default_scene() -> BattleScene:
	PartyManager._permanent_members.append(
		Combatant.from_definition(load("res://characters/reid.tres")))
	return _instantiate_and_watch()


func _scene_with(caster_path: String, enemy_ids: Array) -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.enemies = ",".join(PackedStringArray(enemy_ids))
	PartyManager._permanent_members.append(Combatant.from_definition(load(caster_path)))
	return _instantiate_and_watch()


func _instantiate_and_watch() -> BattleScene:
	var s: BattleScene = BATTLE.instantiate()
	add_child_autofree(s)
	watch_signals(s)
	return s


func _last_entry() -> Dictionary:
	var calls: Variant = get_signal_parameters(_scene, "action_resolved", -1)
	if calls == null:
		return {}
	var entry: Dictionary = calls[0]
	return entry


# --- Site 1: player basic attack ---

func test_player_attack_emits_one_entry_with_hp_delta() -> void:
	_scene = _default_scene()
	var target: Combatant = _scene.enemies[0]
	var before: int = target.current_hp
	_scene._active = _scene.party[0]
	_scene._pending_action = "attack"
	_scene._state = BattleScene.BattleState.SELECTING_ENEMY
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 3.0)
	assert_signal_emit_count(_scene, "action_resolved", 1)
	var entry := _last_entry()
	assert_eq(entry["actor"], _scene.party[0].character_name)
	assert_eq(entry["action"], "Attack")
	assert_eq(entry["targets"][0]["hp_before"], before)
	assert_eq(entry["targets"][0]["hp_after"], target.current_hp)


# --- Site 5: enemy turn ---

func test_enemy_turn_emits_an_entry() -> void:
	_scene = _default_scene()
	var enemy: Combatant = _scene.enemies[0]
	_scene._begin_enemy_turn(enemy)
	await wait_frames(3)
	assert_signal_emit_count(_scene, "action_resolved", 1)
	assert_eq(_last_entry()["actor"], enemy.character_name)
	assert_eq(_last_entry()["action"], "Attack")


# --- Site 6: enemy free action during player input ---

func test_enemy_free_action_during_player_input_emits_an_entry() -> void:
	_scene = _default_scene()
	_scene._enemy_attack_without_interrupting(_scene.enemies[0])
	await wait_frames(2)
	assert_signal_emit_count(_scene, "action_resolved", 1)
	assert_eq(_last_entry()["actor"], _scene.enemies[0].character_name)


func test_enemy_free_action_reports_pre_hit_hp() -> void:
	_scene = _default_scene()
	var target: Combatant = _scene.party[0]
	var before: int = target.current_hp
	_scene._enemy_attack_without_interrupting(_scene.enemies[0])
	var entry := _last_entry()
	assert_eq(entry["targets"][0]["hp_before"], before,
		"free action must reconstruct the pre-hit HP from post-hit + damage")
	assert_eq(entry["targets"][0]["hp_after"], target.current_hp)


# --- Site 3: SELF ability ---

func test_self_ability_emits_one_entry_with_hp_before_equals_after() -> void:
	_scene = _scene_with(SELF_BUFFER, ["shade"])
	var caster: Combatant = _scene.party[0]
	_scene._begin_player_turn(caster)
	_scene.execute_action("ability")
	await wait_frames(2)
	assert_signal_emit_count(_scene, "action_resolved", 1)
	var entry := _last_entry()
	assert_eq(entry["actor"], caster.character_name)
	assert_eq(entry["action"], "Guard Up")
	assert_eq(entry["targets"].size(), 1)
	assert_eq(entry["targets"][0]["name"], caster.character_name)
	assert_eq(entry["targets"][0]["hp_before"], entry["targets"][0]["hp_after"],
		"a buff does not change HP")


# --- Site 4: ally-side ability (one entry covering all recipients) ---

func test_ally_aoe_emits_one_entry_covering_all_recipients() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.enemies = "shade"
	PartyManager._permanent_members.append(Combatant.from_definition(load(AOE_HEALER)))
	PartyManager.add_temporary(
		Combatant.from_definition(load("res://characters/reid.tres")))
	_scene = _instantiate_and_watch()
	for p: Combatant in _scene.party:
		p.current_hp = 1
	var before: Array = _scene.party.map(func(p: Combatant) -> int: return p.current_hp)
	_scene._begin_player_turn(_scene.party[0])
	_scene.execute_action("ability")
	_scene.confirm_party_target(_scene.party[0])
	await wait_frames(2)
	assert_signal_emit_count(_scene, "action_resolved", 1,
		"AoE heal is one resolved action, not one per recipient")
	var entry := _last_entry()
	assert_eq(entry["action"], "Mending Field")
	assert_eq(entry["targets"].size(), _scene.party.size())
	for i in range(entry["targets"].size()):
		assert_eq(entry["targets"][i]["hp_before"], before[i])
		assert_gt(entry["targets"][i]["hp_after"], before[i],
			"every living ally must be healed")


# --- Site 2: enemy-side ability ---

func test_enemy_aoe_ability_emits_one_entry_with_three_targets() -> void:
	_scene = _scene_with(AOE_CASTER, ["shade", "shade", "shade"])
	var caster: Combatant = _scene.party[0]
	var before: Array = _scene.enemies.map(func(e: Combatant) -> int: return e.current_hp)
	_scene._begin_player_turn(caster)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 3.0)
	assert_signal_emit_count(_scene, "action_resolved", 1,
		"an AoE cast is ONE resolved action, not one per recipient")
	var entry := _last_entry()
	assert_eq(entry["actor"], caster.character_name)
	assert_eq(entry["action"], "Chain Lightning")
	assert_eq(entry["targets"].size(), 3)
	for i in range(3):
		assert_eq(entry["targets"][i]["hp_before"], before[i])
		assert_lt(entry["targets"][i]["hp_after"], before[i],
			"every living enemy must take AoE damage")


# --- Timing ---

func test_entry_time_is_monotonic() -> void:
	_scene = _default_scene()
	_scene._enemy_attack_without_interrupting(_scene.enemies[0])
	await wait_frames(5)
	_scene._enemy_attack_without_interrupting(_scene.enemies[0])
	await wait_frames(2)
	var first_calls: Variant = get_signal_parameters(_scene, "action_resolved", 0)
	var last_calls: Variant = get_signal_parameters(_scene, "action_resolved", -1)
	assert_true(float(last_calls[0]["time"]) >= float(first_calls[0]["time"]))


func test_elapsed_frozen_while_paused() -> void:
	_scene = _default_scene()
	await wait_frames(3)
	_scene._toggle_pause()
	var frozen: float = _scene._elapsed
	await wait_frames(4)
	assert_almost_eq(_scene._elapsed, frozen, 0.0001)


func test_elapsed_frozen_while_ended() -> void:
	_scene = _default_scene()
	await wait_frames(3)
	_scene._state = BattleScene.BattleState.ENDED
	var frozen: float = _scene._elapsed
	await wait_frames(4)
	assert_almost_eq(_scene._elapsed, frozen, 0.0001)


# --- Recorder attachment ---

func test_no_recorder_is_attached_when_logging_is_off() -> void:
	_scene = _default_scene()
	assert_null(_scene.battle_log, "story battles must not record")


func test_recorder_is_attached_when_logging_is_on() -> void:
	BattleContext.configure("", "", "", "", true, "test_scenario")
	_scene = _default_scene()
	assert_not_null(_scene.battle_log, "arena launches must attach the recorder")
	assert_eq(_scene.battle_log.line_count(), 1, "begin() writes the header only")
