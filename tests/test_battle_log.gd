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
