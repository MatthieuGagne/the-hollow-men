extends GutTest


func _load(path: String) -> Combatant:
	return Combatant.from_definition(load(path))


func _reid() -> Combatant:
	return _load("res://characters/reid.tres")


func _hp(group: Array[Combatant]) -> Array:
	return group.map(func(c: Combatant) -> int: return c.current_hp)


func test_base_ai_attacks_a_living_opponent_without_mutating() -> void:
	var shade := _load("res://characters/enemies/shade.tres")
	var party: Array[Combatant] = [_reid(), _reid()]
	party[0].current_hp = 0
	var allies: Array[Combatant] = [shade]
	for _i in range(30):
		var action := shade.ai.choose(shade, allies, party)
		assert_eq(action.ability, shade.attack)
		assert_eq(action.recipients.size(), 1)
		assert_eq(action.recipients[0], party[1], "downed members are never picked")
	assert_eq(_hp(party), [0, party[1].max_hp], "choose() never changes HP")


func test_base_ai_passes_when_no_opponent_lives() -> void:
	var shade := _load("res://characters/enemies/shade.tres")
	var party: Array[Combatant] = [_reid()]
	party[0].current_hp = 0
	var allies: Array[Combatant] = [shade]
	assert_null(shade.ai.choose(shade, allies, party))


func test_captain_rallies_first_then_marks_then_attacks() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var rally := captain.ai.choose(captain, allies, party)
	assert_eq(rally.ability.ability_name, "Hold the Line")
	assert_eq(rally.recipients, allies)
	ActionResolver.resolve(rally)
	var mark := captain.ai.choose(captain, allies, party)
	assert_eq(mark.ability.ability_name, "Mark Target")
	assert_eq(mark.recipients, party)
	ActionResolver.resolve(mark)
	assert_eq(captain.ai.choose(captain, allies, party).ability, captain.attack)


func test_hold_the_line_raises_ally_def_through_the_resolver() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var before := captain.get_effective_stat(StatusEffect.StatAxis.DEF)
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	assert_eq(captain.get_effective_stat(StatusEffect.StatAxis.DEF), before + 8)


func test_mark_target_lowers_def_through_the_resolver() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	var before := party[0].get_effective_stat(StatusEffect.StatAxis.DEF)
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	assert_lt(party[0].get_effective_stat(StatusEffect.StatAxis.DEF), before)


func test_security_captain_opens_with_its_piercing_attack() -> void:
	var captain := _load("res://characters/enemies/security_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var action := captain.ai.choose(captain, allies, party)
	assert_eq(action.ability, captain.attack, "no setup turn (#199)")
	var out := ActionResolver.resolve(action)
	assert_between(out.hits[0].damage, 68, 83, "STR 38 x2.0, DEF ignored")
