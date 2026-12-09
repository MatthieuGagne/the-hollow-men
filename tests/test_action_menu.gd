extends GutTest

var _menu: ActionMenu


func before_each() -> void:
	_menu = load("res://scenes/ui/ActionMenu.tscn").instantiate()
	add_child_autofree(_menu)


## n abilities; pp_costs/hp_costs index-aligned (missing = 0).
func _combatant(n: int, pp_costs: Array = [], hp_costs: Array = [], pp: int = 100) -> Combatant:
	var list: Array[Ability] = []
	for i in n:
		var ab := Ability.new()
		ab.ability_name = "Ability %d" % i
		ab.pp_cost = pp_costs[i] if i < pp_costs.size() else 0
		ab.hp_cost = hp_costs[i] if i < hp_costs.size() else 0
		list.append(ab)
	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.max_pp = 100
	d.verb_name = "Pressure"
	d.abilities = list
	var c := Combatant.from_definition(d)
	c.current_pp = pp
	return c


func _press(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	_menu._unhandled_input(ev)


func _open_list(c: Combatant) -> void:
	_menu.setup(c)
	_menu.show()
	_menu.navigate(1)
	_menu.confirm()


func test_top_level_reads_attack_and_the_verb() -> void:
	_menu.setup(_combatant(2))
	assert_eq(_menu._top_rows[ActionMenu.TOP_ATTACK].text, "Attack")
	assert_eq(_menu._top_rows[ActionMenu.TOP_VERB].text, "Pressure")
	assert_true(_menu._top_rows[ActionMenu.TOP_VERB].visible)


func test_no_abilities_hides_the_verb_row() -> void:
	_menu.setup(_combatant(0))
	assert_false(_menu._top_rows[ActionMenu.TOP_VERB].visible)
	_menu.navigate(1)
	assert_eq(_menu._top_idx, ActionMenu.TOP_ATTACK, "cursor cannot reach a hidden verb row")


func test_confirm_attack_emits_attack() -> void:
	_menu.setup(_combatant(2))
	watch_signals(_menu)
	_menu.confirm()
	assert_signal_emitted_with_parameters(_menu, "action_selected", ["attack"])
	assert_eq(_menu.selected_ability_index, -1)


func test_confirm_verb_opens_list_even_with_one_ability() -> void:
	var c := _combatant(1)
	watch_signals(_menu)
	_open_list(c)
	assert_signal_not_emitted(_menu, "action_selected")
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_true(_menu._ability_panel.visible)


func test_cost_column_text_and_colour() -> void:
	_open_list(_combatant(3, [4, 0, 0], [0, 12, 0]))
	assert_eq(_menu._list_costs[0].text, "4PP")
	assert_eq(_menu._list_costs[0].modulate, CostColors.PP)
	assert_eq(_menu._list_costs[1].text, "12HP")
	assert_eq(_menu._list_costs[1].modulate, CostColors.HP)
	assert_eq(_menu._list_costs[2].text, "", "a free ability shows no cost")


func test_six_abilities_scroll_and_all_are_selectable() -> void:
	_open_list(_combatant(6))
	assert_false(_menu._more_up.visible, "no ▲ at the top")
	assert_true(_menu._more_down.visible, "▼ while rows are hidden below")
	watch_signals(_menu)
	for i in 6:
		assert_eq(_menu.selected_ability_index, i)
		_menu.confirm()
		_menu.navigate(1)
	assert_signal_emit_count(_menu, "action_selected", 6)
	assert_eq(_menu.selected_ability_index, 5, "clamped at the last ability")
	assert_eq(_menu._list_names[ActionMenu.VISIBLE_ROWS - 1].text, "Ability 5",
		"the window scrolled so the cursor row is shown")
	assert_true(_menu._more_up.visible)
	assert_false(_menu._more_down.visible)


func test_no_markers_when_everything_fits() -> void:
	_open_list(_combatant(ActionMenu.VISIBLE_ROWS))
	assert_false(_menu._more_up.visible)
	assert_false(_menu._more_down.visible)


func test_unaffordable_row_greys_and_confirm_does_nothing() -> void:
	_open_list(_combatant(2, [50, 0], [], 10))
	assert_almost_eq(_menu._list_rows[0].modulate.a, ActionMenu.GREY_ALPHA, 0.001)
	assert_almost_eq(_menu._list_rows[1].modulate.a, 1.0, 0.001)
	watch_signals(_menu)
	_menu.confirm()
	assert_signal_not_emitted(_menu, "action_selected")


func test_cancel_in_list_returns_to_verb_row() -> void:
	_open_list(_combatant(3))
	_menu.navigate(2)
	_press("cancel")
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_VERB)
	assert_false(_menu._ability_panel.visible)


func test_cancel_on_top_level_does_nothing() -> void:
	_menu.setup(_combatant(2))
	_menu.show()
	_menu.navigate(1)
	_press("cancel")
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_VERB)
	assert_true(_menu.visible)


func test_input_ignored_while_paused() -> void:
	_open_list(_combatant(3))
	_menu._on_pause_toggled(true)
	_press("cancel")
	_press("move_down")
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_eq(_menu.selected_ability_index, 0)


func test_resume_keeps_list_position_and_rechecks_cost() -> void:
	var c := _combatant(5, [0, 0, 0, 0, 30])
	_open_list(c)
	_menu.navigate(4)
	_menu.hide()
	c.current_pp = 0
	_menu.resume()
	_menu.show()
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_eq(_menu.selected_ability_index, 4)
	assert_false(_menu._affordable[4], "affordability is recomputed on resume")


func test_setup_resets_to_attack() -> void:
	var c := _combatant(3)
	_open_list(c)
	_menu.navigate(2)
	_menu.setup(c)
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_ATTACK)
	assert_false(_menu._ability_panel.visible)
