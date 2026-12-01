# tests/test_battle_log.gd
extends GutTest

## Everything about the log that can be pure, is: line formatting, filename
## construction, and retention. Only flush() touches the filesystem.

func _target(name: String, hp_before: int, hp_after: int, hp_max: int) -> Dictionary:
	return {"name": name, "hp_before": hp_before, "hp_after": hp_after, "hp_max": hp_max}


func test_format_entry_renders_damage() -> void:
	var line := BattleLog.format_entry({
		"time": 12.4, "actor": "Reid", "action": "Piercing Strike",
		"targets": [_target("Shade", 20, 6, 20)]})
	assert_string_contains(line, "Reid")
	assert_string_contains(line, "Piercing Strike")
	assert_string_contains(line, "Shade")
	assert_string_contains(line, "14 dmg")
	assert_string_contains(line, "20->6")
	assert_string_contains(line, "12.4")


func test_format_entry_renders_healing_as_a_gain() -> void:
	var line := BattleLog.format_entry({
		"time": 3.0, "actor": "Karim", "action": "Stabilize",
		"targets": [_target("Reid", 40, 70, 100)]})
	assert_string_contains(line, "+30 hp")


func test_format_entry_renders_a_zero_delta_without_a_sign() -> void:
	var line := BattleLog.format_entry({
		"time": 1.0, "actor": "Margot", "action": "Hex",
		"targets": [_target("Shade", 20, 20, 20)]})
	assert_string_contains(line, "no hp change")


func test_format_entry_joins_multiple_targets() -> void:
	var line := BattleLog.format_entry({
		"time": 5.0, "actor": "Margot", "action": "Chain Lightning",
		"targets": [_target("Shade", 20, 4, 20), _target("Rookie", 30, 11, 30)]})
	assert_string_contains(line, "Shade")
	assert_string_contains(line, "Rookie")


func test_format_entry_with_no_targets_still_names_the_action() -> void:
	var line := BattleLog.format_entry({
		"time": 2.0, "actor": "Reid", "action": "Guard", "targets": []})
	assert_string_contains(line, "Guard")


func test_format_header_names_scenario_party_and_enemies() -> void:
	var header := BattleLog.format_header("boss_captain",
		PackedStringArray(["Reid", "Iris"]), PackedStringArray(["Captain", "Rookie"]))
	assert_string_contains(header, "boss_captain")
	assert_string_contains(header, "Reid")
	assert_string_contains(header, "Captain")


func test_format_footer_reports_outcome_and_totals() -> void:
	var victory := BattleLog.format_footer(true, 42.5, 17)
	assert_string_contains(victory, "VICTORY")
	assert_string_contains(victory, "42.5")
	assert_string_contains(victory, "17")
	assert_string_contains(BattleLog.format_footer(false, 10.0, 3), "DEFEAT")


func test_timestamp_name_is_sortable_and_filesystem_safe() -> void:
	var name := BattleLog.timestamp_name(
		{"year": 2026, "month": 11, "day": 22, "hour": 9, "minute": 5, "second": 3}, 7)
	assert_eq(name, "battle_20261122_090503_007.log")
	assert_false(name.contains(":"), "Windows rejects ':' in filenames")


func test_timestamp_names_sort_chronologically() -> void:
	var early := BattleLog.timestamp_name(
		{"year": 2026, "month": 11, "day": 22, "hour": 9, "minute": 5, "second": 3}, 7)
	var late := BattleLog.timestamp_name(
		{"year": 2026, "month": 11, "day": 22, "hour": 10, "minute": 0, "second": 0}, 0)
	assert_true(early < late)


func test_prune_targets_is_empty_below_the_cap() -> void:
	var names := PackedStringArray(["c.log", "b.log", "a.log"])
	assert_eq(BattleLog.prune_targets(names, 10).size(), 0)


func test_prune_targets_returns_the_oldest_beyond_the_cap() -> void:
	# Input is newest-first.
	var names := PackedStringArray(["e.log", "d.log", "c.log", "b.log", "a.log"])
	assert_eq(BattleLog.prune_targets(names, 3), PackedStringArray(["b.log", "a.log"]))


func test_max_logs_is_ten() -> void:
	assert_eq(BattleLog.MAX_LOGS, 10)


# --- Injectable log directory ---
#
# The suite must never read or delete the developer's real logs under
# user://arena/, so the recorder's filesystem target is swappable.

const TEST_DIR: String = "user://arena_dir_test/"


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


func after_each() -> void:
	BattleLog.reset_log_dir()
	_clear_dir(TEST_DIR)
	DirAccess.remove_absolute(TEST_DIR)


func test_log_dir_defaults_to_the_production_directory() -> void:
	assert_eq(BattleLog.log_dir(), BattleLog.LOG_DIR)


func test_set_log_dir_redirects_and_normalises_the_trailing_slash() -> void:
	BattleLog.set_log_dir("user://arena_alt")
	assert_eq(BattleLog.log_dir(), "user://arena_alt/")


func test_set_log_dir_rejects_an_empty_path() -> void:
	BattleLog.set_log_dir("")
	assert_eq(BattleLog.log_dir(), BattleLog.LOG_DIR)


func test_set_log_dir_rejects_a_non_user_path() -> void:
	BattleLog.set_log_dir("res://arena/")
	assert_eq(BattleLog.log_dir(), BattleLog.LOG_DIR)


func test_set_log_dir_rejects_the_bare_user_root() -> void:
	BattleLog.set_log_dir("user://")
	assert_eq(BattleLog.log_dir(), BattleLog.LOG_DIR)


func test_reset_log_dir_restores_the_production_directory() -> void:
	BattleLog.set_log_dir(TEST_DIR)
	BattleLog.reset_log_dir()
	assert_eq(BattleLog.log_dir(), BattleLog.LOG_DIR)


func test_filesystem_reads_follow_the_injected_directory() -> void:
	BattleLog.set_log_dir(TEST_DIR)
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	var f := FileAccess.open(TEST_DIR + "battle_20261122_000001_000.log",
		FileAccess.WRITE)
	f.store_string("injected")
	f.close()
	assert_eq(BattleLog.list_logs(),
		PackedStringArray(["battle_20261122_000001_000.log"]),
		"list_logs must read the injected directory")
	assert_eq(BattleLog.read_log("battle_20261122_000001_000.log"), "injected",
		"read_log must read the injected directory")
