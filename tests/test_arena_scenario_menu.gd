extends GutTest

## The menu is a dynamic-row version of DefeatMenu: rows are built from the
## scenario list at open() time, not authored in the scene. It must also ignore
## the very first frame of input — the same `interact` press that opened it is
## still in flight and would otherwise confirm row 0 immediately.

const MENU := preload("res://scenes/ui/ArenaScenarioMenu.tscn")


func _menu(names: Array[String]) -> ArenaScenarioMenu:
	var m: ArenaScenarioMenu = MENU.instantiate()
	add_child_autofree(m)
	m.open(PackedStringArray(names))
	return m


func test_open_builds_one_row_per_scenario() -> void:
	var m := _menu(["Alpha", "Bravo", "Charlie"])
	assert_eq(m.row_count(), 3)
	assert_eq(m.row_text(0), "Alpha")
	assert_eq(m.row_text(2), "Charlie")


func test_reopening_replaces_rows_instead_of_appending() -> void:
	var m := _menu(["Alpha", "Bravo"])
	m.open(PackedStringArray(["Solo"]))
	assert_eq(m.row_count(), 1)
	assert_eq(m.row_text(0), "Solo")


func test_open_shows_the_menu_and_selects_the_first_row() -> void:
	var m := _menu(["Alpha", "Bravo"])
	assert_true(m.visible)
	assert_eq(m.selected_index(), 0)


func test_navigate_clamps_at_both_ends() -> void:
	var m := _menu(["Alpha", "Bravo"])
	m.navigate(-1)
	assert_eq(m.selected_index(), 0, "cannot move above the first row")
	m.navigate(1)
	m.navigate(1)
	assert_eq(m.selected_index(), 1, "cannot move below the last row")


func test_confirm_emits_the_selected_index() -> void:
	var m := _menu(["Alpha", "Bravo"])
	watch_signals(m)
	m.navigate(1)
	m.confirm()
	assert_signal_emitted_with_parameters(m, "scenario_chosen", [1])


func test_confirm_hides_the_menu() -> void:
	var m := _menu(["Alpha", "Bravo"])
	m.confirm()
	assert_false(m.visible)


func test_cancel_emits_cancelled_and_hides() -> void:
	var m := _menu(["Alpha"])
	watch_signals(m)
	m.cancel()
	assert_signal_emitted(m, "cancelled")
	assert_false(m.visible)


func test_opening_with_no_scenarios_does_not_show() -> void:
	var m := _menu([])
	assert_false(m.visible, "an empty arena/scenarios dir must not open an empty menu")


func test_input_is_disarmed_on_the_frame_it_opens() -> void:
	var m := _menu(["Alpha"])
	assert_false(m.is_input_armed(),
		"the interact press that opened the menu must not also confirm it")


func test_input_arms_after_one_process_frame() -> void:
	var m := _menu(["Alpha"])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(m.is_input_armed())


func _press(m: ArenaScenarioMenu, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	m._unhandled_input(ev)


func test_q_cancels_once_armed() -> void:
	var m := _menu(["Alpha"])
	m._input_armed = true
	watch_signals(m)
	_press(m, "cancel")
	assert_signal_emitted(m, "cancelled")
	assert_false(m.visible)


func test_w_no_longer_cancels() -> void:
	var m := _menu(["Alpha"])
	m._input_armed = true
	watch_signals(m)
	_press(m, "skip_turn")
	assert_signal_not_emitted(m, "cancelled")
	assert_true(m.visible)


func test_cancel_before_arming_is_ignored() -> void:
	var m := _menu(["Alpha"])
	watch_signals(m)
	_press(m, "cancel")
	assert_signal_not_emitted(m, "cancelled", "the opening frame must not cancel")
