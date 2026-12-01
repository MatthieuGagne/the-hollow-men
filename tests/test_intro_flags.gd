extends BaseRoomTest

const SLOT: int = 0
## This suite writes, reads, and deletes slot 0; never point GUT at the
## developer's real save. Teardown clears this constant, never the mutable global.
const SCRATCH_DIR: String = "user://test_saves_intro/"


func before_all() -> void:
	SaveManager.set_save_dir(SCRATCH_DIR)
	DirAccess.make_dir_recursive_absolute(SCRATCH_DIR)


func after_all() -> void:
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
	GameState.clear_flags()
	_remove_slot(SLOT)
	_install_base_room()


func after_each() -> void:
	_teardown_base_room()
	_remove_slot(SLOT)
	GameState.clear_flags()


func _remove_slot(slot: int) -> void:
	var path := SCRATCH_DIR + "hollow_men_save_%d.tres" % slot
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func test_rooftop_beat_complete_round_trips() -> void:
	GameState.set_flag("rooftop_beat_complete", true)
	assert_true(SaveManager.save(SLOT), "save must succeed with a BaseRoom current_scene")
	GameState.clear_flags()

	var data := SaveManager.read(SLOT)
	assert_not_null(data)
	assert_true(data.flags.has("rooftop_beat_complete"))
	assert_eq(data.flags["rooftop_beat_complete"], true)


func test_beat2_vera_spoken_round_trips() -> void:
	GameState.set_flag("beat2_vera_spoken", true)
	assert_true(SaveManager.save(SLOT))
	GameState.clear_flags()

	var data := SaveManager.read(SLOT)
	assert_not_null(data)
	assert_true(data.flags.has("beat2_vera_spoken"))
	assert_eq(data.flags["beat2_vera_spoken"], true)


func test_all_intro_flags_survive_save_without_warnings() -> void:
	var flags: Array[String] = [
		"rooftop_beat_complete",
		"beat2_vera_spoken",
		"heights_notice_examined",
		"heights_shopfront_examined",
		"ley_terminal_noticed",
		"zone_played_rooftop_surveillance",
	]
	for flag: String in flags:
		GameState.set_flag(flag, true)

	var result := KnownFlags.validate(GameState.snapshot_flags())
	assert_eq(result["warnings"], [], "no intro flag may be unregistered")
	assert_eq(result["errors"], [])

	assert_true(SaveManager.save(SLOT))
	var data := SaveManager.read(SLOT)
	assert_eq(data.flags.size(), flags.size())


func test_intro_complete_round_trips() -> void:
	GameState.set_flag("intro_complete", true)
	assert_true(SaveManager.save(SLOT), "save must succeed with a BaseRoom current_scene")
	GameState.clear_flags()

	var data := SaveManager.read(SLOT)
	assert_not_null(data)
	assert_true(data.flags.has("intro_complete"))
	assert_eq(data.flags["intro_complete"], true)


func test_office_encounter1_complete_round_trips() -> void:
	GameState.set_flag("office_encounter1_complete", true)
	assert_true(SaveManager.save(SLOT))
	GameState.clear_flags()

	var data := SaveManager.read(SLOT)
	assert_not_null(data)
	assert_eq(data.flags["office_encounter1_complete"], true)


func test_all_beats_3_6_flags_survive_save_without_warnings() -> void:
	var flags: Array[String] = [
		"office_encounter1_complete",
		"office_encounter2_complete",
		"intro_complete",
		"zone_played_iris_intro_exit",
		"zone_played_intro_four_winds_beat6",
	]
	for flag: String in flags:
		GameState.set_flag(flag, true)

	var result := KnownFlags.validate(GameState.snapshot_flags())
	assert_eq(result["warnings"], [], "no Beats 3-6 flag may be unregistered")
	assert_eq(result["errors"], [])

	assert_true(SaveManager.save(SLOT))
	var data := SaveManager.read(SLOT)
	assert_eq(data.flags.size(), flags.size())
