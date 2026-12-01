extends GutTest

## A real OS Window, not an in-viewport overlay: the game viewport renders 6-8px
## fonts and a scrolling log would be unreadable there.
##
## The recorder is pointed at TEST_DIR so this suite never reads or deletes the
## developer's real battle logs under `user://arena/`. Teardown clears the
## constant TEST_DIR, never BattleLog.log_dir(): if before_all() never ran, the
## global would still name the real directory.

const WINDOW := preload("res://scenes/ui/BattleLogWindow.tscn")
const TEST_DIR: String = "user://arena_test_window/"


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


func _write_log(name: String, body: String) -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	var f := FileAccess.open(TEST_DIR + name, FileAccess.WRITE)
	f.store_string(body)
	f.close()


func before_all() -> void:
	BattleLog.set_log_dir(TEST_DIR)


func before_each() -> void:
	_clear_dir(TEST_DIR)


func after_all() -> void:
	_clear_dir(TEST_DIR)
	DirAccess.remove_absolute(TEST_DIR)
	BattleLog.reset_log_dir()


func _window() -> BattleLogWindow:
	var w: BattleLogWindow = WINDOW.instantiate()
	add_child_autofree(w)
	return w


func test_open_lists_every_log_newest_first() -> void:
	_write_log("battle_20261122_000001_000.log", "older")
	_write_log("battle_20261122_000002_000.log", "newer")
	var w := _window()
	w.open()
	assert_eq(w.listed_names(), PackedStringArray([
		"battle_20261122_000002_000.log", "battle_20261122_000001_000.log"]))


func test_open_shows_the_newest_log_body() -> void:
	_write_log("battle_20261122_000001_000.log", "older")
	_write_log("battle_20261122_000002_000.log", "newer")
	var w := _window()
	w.open()
	assert_string_contains(w.shown_text(), "newer")


func test_select_shows_another_log() -> void:
	_write_log("battle_20261122_000001_000.log", "older")
	_write_log("battle_20261122_000002_000.log", "newer")
	var w := _window()
	w.open()
	w.select(1)
	assert_string_contains(w.shown_text(), "older")


func test_open_with_no_logs_shows_a_placeholder_and_does_not_crash() -> void:
	var w := _window()
	w.open()
	assert_eq(w.listed_names().size(), 0)
	assert_string_contains(w.shown_text(), "No logs")


func test_open_makes_the_window_visible() -> void:
	var w := _window()
	w.open()
	assert_true(w.visible)
