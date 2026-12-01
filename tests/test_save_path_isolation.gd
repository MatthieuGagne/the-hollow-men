extends GutTest

## SaveManager's filesystem target must be injectable for tests, mirroring
## BattleLog. These tests never touch a real slot: they prove the production
## default stays byte-identical and that redirect/reset is honoured everywhere
## a slot path is built.

const SCRATCH_DIR: String = "user://test_save_path_isolation/"


func before_each() -> void:
	SaveManager.reset_save_dir()


func after_all() -> void:
	SaveManager.reset_save_dir()


func test_default_targets_the_production_slot_path() -> void:
	assert_eq(SaveManager.save_dir(), "user://")
	assert_eq(SaveManager._save_path(0), "user://hollow_men_save_0.tres")
	assert_eq(SaveManager._save_path(3), "user://hollow_men_save_3.tres")


func test_set_dir_redirects_every_slot() -> void:
	SaveManager.set_save_dir(SCRATCH_DIR)
	assert_eq(SaveManager.save_dir(), SCRATCH_DIR)
	assert_eq(SaveManager._save_path(0), SCRATCH_DIR + "hollow_men_save_0.tres")
	assert_eq(SaveManager._save_path(3), SCRATCH_DIR + "hollow_men_save_3.tres")


func test_set_dir_normalises_a_missing_trailing_slash() -> void:
	SaveManager.set_save_dir("user://test_save_path_isolation")
	assert_eq(SaveManager.save_dir(), SCRATCH_DIR)


func test_reset_restores_the_production_default() -> void:
	SaveManager.set_save_dir(SCRATCH_DIR)
	SaveManager.reset_save_dir()
	assert_eq(SaveManager.save_dir(), "user://")
	assert_eq(SaveManager._save_path(0), "user://hollow_men_save_0.tres")


func test_refuses_empty_res_and_bare_user_paths() -> void:
	for bad: String in ["", "res://saves/", "user://"]:
		SaveManager.set_save_dir(bad)
		assert_eq(SaveManager.save_dir(), "user://", "must reject %s" % bad)
