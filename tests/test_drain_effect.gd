extends GutTest


func _combatant(max_hp: int, max_pp: int, def_stat: int) -> Combatant:
	var d := CharacterDefinition.new()
	d.max_hp = max_hp
	d.max_pp = max_pp
	d.def_stat = def_stat
	return Combatant.from_definition(d)


func _drain(amount: int) -> DrainEffect:
	var e := DrainEffect.new()
	e.amount = amount
	return e


func test_drain_against_a_pp_target_is_pp_loss_only() -> void:
	var target := _combatant(100, 40, 10)
	assert_eq(_drain(15).pp_loss(target), 15)
	assert_eq(_drain(15).hp_loss(target), 0, "a PP target never bleeds")


func test_drain_against_a_zero_pp_target_is_hp_loss_only() -> void:
	var target := _combatant(100, 0, 999)
	assert_eq(_drain(15).pp_loss(target), 0)
	assert_eq(_drain(15).hp_loss(target), 15, "DEF 999 must not reduce rerouted drain")


func test_drain_calculation_does_not_mutate() -> void:
	var target := _combatant(100, 40, 10)
	_drain(15).pp_loss(target)
	_drain(15).hp_loss(target)
	assert_eq(target.current_pp, 40)
	assert_eq(target.current_hp, 100)
