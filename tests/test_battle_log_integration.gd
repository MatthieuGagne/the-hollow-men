extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

## The whole recording path end-to-end: an arena-flagged battle writes exactly
## one file containing the header, one line per resolved action, and the footer;
## a story battle writes nothing; retention prunes to MAX_LOGS.
##
## The recorder is pointed at TEST_DIR before the suite runs and restored in
## teardown, so this suite never reads or deletes the developer's real battle
## logs under `user://arena/`. Teardown clears the constant, never the global:
## if before_all() never ran, the global still names the real directory.
##
## The victory path is driven through battle_ended (the production signal) but
## with BattleScene's own _on_battle_ended handler disconnected first: that
## handler awaits a 1.5s timer and then calls SceneManager.change_scene, which a
## test must never leak into a later suite. The log flush hangs off the same
## signal and stays connected.

const BATTLE := preload("res://scenes/battle/BattleScene.tscn")
const TEST_DIR: String = "user://arena_test_integration/"


func _clear_dir(path: String) -> void:
	var dir := DirAccess.open(path)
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


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()
	BattleLog.set_log_dir(TEST_DIR)


func before_each() -> void:
	_clear_dir(TEST_DIR)
	PartyManager.reset_to_new_game()


func after_all() -> void:
	_clear_dir(TEST_DIR)
	DirAccess.remove_absolute(TEST_DIR)
	BattleLog.reset_log_dir()
	PartyManager.reset_to_new_game()
	BattleContext.configure()
	PartyManager.restore_state(_party_state)


func test_arena_battle_writes_one_log_with_header_and_footer() -> void:
	BattleContext.configure("shade", "alley", "res://scenes/world/Arena.tscn",
		"default", true, "smoke")
	var scene: BattleScene = BATTLE.instantiate()
	add_child_autofree(scene)
	await wait_frames(2)
	scene._enemy_attack_without_interrupting(scene.enemies[0])
	await wait_frames(2)
	# Drop only the victory transition; the log flush is a separate listener.
	scene.battle_ended.disconnect(scene._on_battle_ended)
	scene.battle_ended.emit(true)
	await wait_frames(2)
	var logs := BattleLog.list_logs()
	assert_eq(logs.size(), 1, "one battle writes exactly one log")
	var text := BattleLog.read_log(logs[0])
	assert_string_contains(text, "smoke")
	assert_string_contains(text, "VICTORY")
	assert_eq(text.strip_edges().split("\n").size(), 5,
		"3 header lines + 1 action + 1 footer")


func test_story_battle_writes_no_log() -> void:
	BattleContext.configure("shade", "alley", "res://scenes/world/Rooftop.tscn", "")
	var scene: BattleScene = BATTLE.instantiate()
	add_child_autofree(scene)
	await wait_frames(2)
	assert_null(scene.battle_log, "story battles attach no recorder")
	scene.battle_ended.emit(false)
	await wait_frames(2)
	assert_eq(BattleLog.list_logs().size(), 0)


func test_retention_keeps_only_the_newest_ten() -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	for i in range(12):
		var f := FileAccess.open(TEST_DIR +
			"battle_20261122_0000%02d_000.log" % i, FileAccess.WRITE)
		assert_not_null(f, "could not create log %d" % i)
		f.store_string("x")
		f.close()
	assert_eq(BattleLog.list_logs().size(), 12)
	BattleLog.prune()
	var remaining := BattleLog.list_logs()
	assert_eq(remaining.size(), BattleLog.MAX_LOGS)
	assert_eq(remaining[0], "battle_20261122_000011_000.log", "newest survives")
	assert_false(remaining.has("battle_20261122_000000_000.log"), "oldest pruned")
