extends GutTest

## A real OS Window, not an in-viewport overlay: the game viewport renders 6-8px
## fonts and a scrolling log would be unreadable there.
##
## The recorder is pointed at TEST_DIR so this suite never reads or deletes the
## developer's real battle logs under `user://arena/`.

const WINDOW := preload("res://scenes/ui/BattleLogWindow.tscn")
const TEST_DIR: String = "user://arena_test/"


func _clear_logs() -> void:
	var dir := DirAccess.open(BattleLog.log_dir())
	if dir == null:
		return
	for f: String in BattleLog.list_logs():
		dir.remove(f)


func _write_log(name: String, body: String) -> void:
	DirAccess.make_dir_recursive_absolute(BattleLog.log_dir())
	var f := FileAccess.open(BattleLog.log_dir() + name, FileAccess.WRITE)
	f.store_string(body)
	f.close()


func before_all() -> void:
	BattleLog.set_log_dir(TEST_DIR)


func before_each() -> void:
	_clear_logs()


func after_all() -> void:
	_clear_logs()
	BattleLog.reset_log_dir()


func _window() -> BattleLogWindow:
	var w: BattleLogWindow = WINDOW.instantiate()
	add_child_autofree(w)
	return w


func test_root_is_a_window() -> void:
	assert_true(_window() is Window)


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
