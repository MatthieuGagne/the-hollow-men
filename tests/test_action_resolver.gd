extends GutTest

const MARK := "mark_target"


func _c(str_stat: int, def_stat: int, max_pp: int = 0, hp: int = 100) -> Combatant:
	var d := CombatantDefinition.new()
	d.str_stat = str_stat
	d.def_stat = def_stat
	d.max_pp = max_pp
	d.max_hp = hp
	return Combatant.from_definition(d)


func _ability(effects: Array[AbilityEffect], pp_cost: int = 0) -> Ability:
	var a := Ability.new()
	a.ability_name = "Test"
	a.pp_cost = pp_cost
	a.effects = effects
	return a


func _act(actor: Combatant, ability: Ability, target: Combatant) -> ActionOutcome:
	var r: Array[Combatant] = [target]
	return ActionResolver.resolve(BattleAction.new(actor, ability, r))


func _status(name: String, modifier: int) -> StatusEffect:
	var s := StatusEffect.new()
	s.effect_name = name
	s.stat = StatusEffect.StatAxis.DEF
	s.modifier = modifier
	s.duration = 99
	return s


func test_attack_resolves_the_same_in_both_directions() -> void:
	# STR 45 vs DEF 15 -> 33 -> [29, 36], whichever side attacks.
	for _i in range(50):
		var a := _c(45, 15)
		var b := _c(45, 15)
		var out := _act(a, a.attack, b)
		assert_eq(out.hits[0].hp_before, 100)
		assert_between(out.hits[0].damage, 29, 36)
		assert_eq(b.current_hp, 100 - out.hits[0].damage)
		var back := _act(b, b.attack, a)
		assert_between(back.hits[0].damage, 29, 36)


func test_killing_blow_keeps_true_pre_hit_hp() -> void:
	var a := _c(45, 0)
	var b := _c(0, 0)
	b.current_hp = 1
	var out := _act(a, a.attack, b)
	assert_eq(out.hits[0].hp_before, 1)
	assert_eq(b.current_hp, 0)


func test_unpayable_cost_returns_null_and_changes_nothing() -> void:
	var a := _c(45, 0, 5)
	var b := _c(0, 0)
	var dmg := DamageEffect.new()
	assert_null(_act(a, _ability([dmg], 10), b))
	assert_eq(a.current_pp, 5)
	assert_eq(b.current_hp, 100)


func test_cost_is_paid_once() -> void:
	var a := _c(45, 0, 20)
	var b := _c(0, 0)
	_act(a, _ability([DamageEffect.new()], 7), b)
	assert_eq(a.current_pp, 13)


func test_damage_hit_consumes_mark_target() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status(MARK, -6))
	var out := _act(a, a.attack, b)
	# Mark applied to the roll: effective DEF 4 -> 36 -> [32, 39]
	assert_between(out.hits[0].damage, 32, 39)
	assert_eq(b.active_effects.size(), 0, "first damaging hit spends the mark")


func test_damage_hit_keeps_other_statuses() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status("hold_the_line", 8))
	_act(a, a.attack, b)
	assert_eq(b.active_effects.size(), 1)


func test_rerouted_drain_is_damage() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	var drain := DrainEffect.new()
	drain.amount = 15
	var out := _act(a, _ability([drain]), b)
	assert_eq(out.hits[0].damage, 15, "HP drain is presented as damage (#178)")
	assert_true(out.any_damage())
	assert_eq(b.current_hp, 85)


func test_rerouted_drain_keeps_the_mark() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	b.apply_effect(_status(MARK, -6))
	var drain := DrainEffect.new()
	drain.amount = 15
	_act(a, _ability([drain]), b)
	pending("enabled in Task 6")
	return
	assert_eq(b.active_effects.size(), 1, "drain ignores DEF, so it must not spend the mark (#183)")


func test_pp_drain_is_not_damage() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0, 40)
	var drain := DrainEffect.new()
	drain.amount = 15
	var out := _act(a, _ability([drain]), b)
	assert_eq(b.current_pp, 25)
	assert_false(out.any_damage())


func test_pp_drain_clamps_at_zero_and_never_spills_into_hp() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0, 20)
	var drain := DrainEffect.new()
	drain.amount = 50
	var out := _act(a, _ability([drain]), b)
	assert_eq(b.current_pp, 0, "PP drain stops at zero")
	assert_eq(b.current_hp, 100, "a PP-bearing target never bleeds HP")
	assert_eq(out.hits[0].damage, 0, "no HP was lost, so nothing is presented as damage")


func test_pressure_adds_and_consumes() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	var add := PressureEffect.new()
	add.stacks = 2
	_act(a, _ability([add]), b)
	assert_eq(b.pressure, 2)
	var spend := PressureEffect.new()
	spend.consumes = true
	_act(a, _ability([spend]), b)
	assert_eq(b.pressure, 0)


func test_heal_restores_hp_and_is_not_damage() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	b.current_hp = 40
	var heal := HealEffect.new()
	heal.amount = 20
	var out := _act(a, _ability([heal]), b)
	assert_gt(b.current_hp, 40)
	assert_false(out.any_damage())


func test_status_is_applied_as_a_copy() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	var apply := ApplyStatusEffect.new()
	apply.status = _status("hold_the_line", 8)
	_act(a, _ability([apply]), b)
	assert_eq(b.active_effects.size(), 1)
	assert_ne(b.active_effects[0], apply.status, "the authored status is never shared")


func test_summon_is_reported_not_added() -> void:
	var a := _c(0, 0)
	var summon := SummonEffect.new()
	summon.enemy_id = "block_captain"
	var out := _act(a, _ability([summon]), a)
	assert_eq(out.summoned.size(), 1)
	assert_eq(out.summoned[0].id, "block_captain")


func test_aoe_records_every_recipient() -> void:
	var a := _c(45, 0)
	var r: Array[Combatant] = [_c(0, 0), _c(0, 0), _c(0, 0)]
	var out := ActionResolver.resolve(BattleAction.new(a, a.attack, r))
	assert_eq(out.hits.size(), 3)
	for h: ActionHit in out.hits:
		assert_eq(h.hp_before, 100)
		assert_lt(h.target.current_hp, 100)


func test_roll_damage_respects_effective_def() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status("hold_the_line", 20))
	# Effective DEF 30 -> 23 -> [20, 25]
	for _i in range(100):
		assert_between(ActionResolver.roll_damage(a.attack, a, b), 20, 25)


func test_roll_damage_floor_is_one() -> void:
	var a := _c(5, 0)
	var b := _c(0, 100)
	for _i in range(50):
		assert_gte(ActionResolver.roll_damage(a.attack, a, b), 1)
