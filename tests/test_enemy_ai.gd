extends GutTest


func _load(path: String) -> Combatant:
	return Combatant.from_definition(load(path))


func _reid() -> Combatant:
	return _load("res://characters/reid.tres")


func _captain_without_rally() -> Combatant:
	var template := load("res://characters/enemies/block_captain.tres") as EnemyDefinition
	var ai := BlockCaptainAI.new()
	ai.mark = (template.ai as BlockCaptainAI).mark
	var def := EnemyDefinition.new()
	def.id = "test_captain_no_rally"
	def.character_name = "Test Captain"
	def.is_player_controlled = false
	def.max_hp = 200
	def.ai = ai
	var c := Combatant.from_definition(def)
	# The intentional misconfiguration must not print a second error line.
	c.ai_state[BlockCaptainAI.RALLY_WARNED] = true
	return c


func test_status_name_is_empty_for_a_null_ability() -> void:
	assert_eq(EnemyAI.status_name(null), "",
		"a missing ability can never match anyone's status")


func test_captain_without_rally_falls_through_to_mark_then_attack() -> void:
	var captain := _captain_without_rally()
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var first := captain.ai.choose(captain, allies, party)
	assert_eq(first.ability, (captain.ai as BlockCaptainAI).mark,
		"a null rally must fall through to Mark Target, not loop or pass")
	ActionResolver.resolve(first)
	assert_eq(captain.ai.choose(captain, allies, party).ability, captain.attack,
		"once marked, the captain attacks instead of re-issuing the missing rally")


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
