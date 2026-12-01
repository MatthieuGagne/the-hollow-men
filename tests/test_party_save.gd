extends BaseRoomTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

const SLOT: int = 0
## This suite writes, reads, and deletes slot 0; never point GUT at the
## developer's real save. Teardown clears this constant, never the mutable global.
const SCRATCH_DIR: String = "user://test_saves_party/"


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()
	SaveManager.set_save_dir(SCRATCH_DIR)
	DirAccess.make_dir_recursive_absolute(SCRATCH_DIR)


func after_all() -> void:
	PartyManager.restore_state(_party_state)
	_clear_scratch_dir()
	DirAccess.remove_absolute(SCRATCH_DIR)
	SaveManager.reset_save_dir()


func _clear_scratch_dir() -> void:
	var dir := DirAccess.open(SCRATCH_DIR)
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


func before_each() -> void:
	_remove_slot(SLOT)
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	PartyManager._progression.clear()
	PartyManager._seed_progression()
	_install_base_room()


func after_each() -> void:
	_teardown_base_room()
	_remove_slot(SLOT)
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	PartyManager._progression.clear()
	PartyManager._seed_progression()


func _remove_slot(slot: int) -> void:
	var path := SCRATCH_DIR + "hollow_men_save_%d.tres" % slot
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func test_snapshot_captures_runtime_for_permanent_members_only() -> void:
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	reid.current_hp = 7
	reid.current_pp = 3
	reid.limit_gauge = 42.0
	PartyManager.add_member(reid)

	var temp: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	PartyManager.add_temporary(temp)

	var snap := PartyManager.snapshot_party_runtime()
	assert_eq(snap.size(), 1, "only permanent members are snapshotted")
	assert_eq(snap[0].definition_id, "reid")
	assert_eq(snap[0].current_hp, 7)
	assert_eq(snap[0].current_pp, 3)
	assert_eq(snap[0].limit_gauge, 42.0)


func test_snapshot_active_effects_array_is_decoupled_from_live_member() -> void:
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	var effect := StatusEffect.new()
	effect.effect_name = "weakened"
	effect.duration = 2
	reid.active_effects = [effect]
	PartyManager.add_member(reid)

	var snap := PartyManager.snapshot_party_runtime()
	assert_eq(snap[0].active_effects.size(), 1)

	# Mutating the live member's array must not affect the snapshot (.duplicate()).
	reid.active_effects.append(StatusEffect.new())
	assert_eq(snap[0].active_effects.size(), 1, "snapshot array is decoupled")


func test_restore_overlays_runtime_onto_rebuilt_member_by_id() -> void:
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	PartyManager.add_member(reid)
	var full_hp := reid.max_hp

	var entry := PartyMemberSave.new()
	entry.definition_id = "reid"
	entry.current_hp = 9
	entry.current_pp = 2
	entry.limit_gauge = 30.0
	var effect := StatusEffect.new()
	effect.effect_name = "weakened"
	effect.stat = StatusEffect.StatAxis.DEF
	effect.modifier = -4
	effect.duration = 3
	entry.active_effects = [effect]

	PartyManager.restore_party_runtime([entry])

	var m := PartyManager.get_active_members()[0]
	assert_ne(full_hp, 9, "precondition: saved HP differs from full HP")
	assert_eq(m.current_hp, 9)
	assert_eq(m.current_pp, 2)
	assert_eq(m.limit_gauge, 30.0)
	assert_eq(m.active_effects.size(), 1)
	assert_eq(m.active_effects[0].effect_name, "weakened")
	assert_eq(m.active_effects[0].duration, 3)


func test_restore_skips_entry_with_no_matching_member() -> void:
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	PartyManager.add_member(reid)
	var full_hp := reid.max_hp

	var entry := PartyMemberSave.new()
	entry.definition_id = "iris"  # not in the roster
	entry.current_hp = 1
	PartyManager.restore_party_runtime([entry])

	assert_eq(PartyManager.get_active_members().size(), 1)
	assert_eq(PartyManager.get_active_members()[0].current_hp, full_hp, "unmatched entry skipped")


func test_full_round_trip_restores_hp_pp_limit_and_debuff_duration() -> void:
	# AC1 + AC4
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	reid.current_hp = 8
	reid.current_pp = 3
	reid.limit_gauge = 50.0
	var debuff := StatusEffect.new()
	debuff.effect_name = "weakened"
	debuff.stat = StatusEffect.StatAxis.DEF
	debuff.modifier = -5
	debuff.duration = 2
	reid.active_effects = [debuff]
	PartyManager.add_member(reid)

	SaveManager.save(SLOT)

	# Simulate a restart: wipe party runtime, then read + apply from disk.
	PartyManager._permanent_members.clear()
	PartyManager._progression.clear()
	PartyManager._seed_progression()

	var data := SaveManager.read(SLOT)
	assert_not_null(data)
	SaveManager.apply(data, false)  # navigate = false: no scene swap in tests

	var m := PartyManager.get_active_members()[0]
	assert_eq(m.current_hp, 8, "HP restored")
	assert_eq(m.current_pp, 3, "PP restored")
	assert_eq(m.limit_gauge, 50.0, "limit restored")
	assert_eq(m.active_effects.size(), 1, "debuff restored")
	assert_eq(m.active_effects[0].effect_name, "weakened")
	assert_eq(m.active_effects[0].modifier, -5)
	assert_eq(m.active_effects[0].duration, 2, "remaining duration preserved")


func test_ephemeral_atb_and_skip_cooldown_reset_on_load() -> void:
	# AC2
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	reid.atb = 90.0
	reid.skip_cooldown = 4.0
	reid.current_hp = 5
	PartyManager.add_member(reid)
	SaveManager.save(SLOT)

	PartyManager._permanent_members.clear()
	var data := SaveManager.read(SLOT)
	SaveManager.apply(data, false)

	var m := PartyManager.get_active_members()[0]
	assert_eq(m.atb, 0.0, "atb not persisted — resets to 0")
	assert_eq(m.skip_cooldown, 0.0, "skip_cooldown not persisted — resets to 0")
	assert_eq(m.current_hp, 5, "HP still restored alongside reset ephemerals")


func test_restored_member_is_independent_instance() -> void:
	# AC3
	var reid: Combatant = Combatant.from_definition(GameData.get_definition("reid"))
	reid.current_hp = 6
	PartyManager.add_member(reid)
	SaveManager.save(SLOT)

	var data := SaveManager.read(SLOT)
	SaveManager.apply(data, false)
	var restored := PartyManager.get_active_members()[0]

	assert_ne(restored, reid, "restored member is a fresh instance, not the saved object")
	restored.current_hp = 1
	assert_eq(reid.current_hp, 6, "original combatant is unaffected by the restored instance")
