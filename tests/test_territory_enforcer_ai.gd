extends GutTest

func _enforcer() -> Combatant:
	return Combatant.from_definition(GameData.get_definition("territory_enforcer"))


func _allies(enforcer: Combatant) -> Array[Combatant]:
	var out: Array[Combatant] = [enforcer]
	return out


func _party(party_size: int) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for _i in range(party_size):
		out.append(Combatant.from_definition(GameData.get_definition("reid")))
	return out


func test_outnumbered_enforcer_calls_backup_once() -> void:
	var enforcer := _enforcer()
	var allies := _allies(enforcer)
	var party := _party(2)
	var action: BattleAction = enforcer.ai.choose(enforcer, allies, party)
	assert_eq(action.ability.ability_name, "Summon Backup")
	var out := ActionResolver.resolve(action)
	assert_eq(out.summoned.size(), 1)
	assert_eq(out.summoned[0].id, "block_captain", "id comes from the .tres SummonEffect")
	assert_eq(enforcer.ai.choose(enforcer, allies, party).ability, enforcer.attack,
		"backup is called once per enforcer")


func test_enforcer_attacks_when_not_outnumbered() -> void:
	var enforcer := _enforcer()
	var allies := _allies(enforcer)
	var party := _party(1)
	assert_eq(enforcer.ai.choose(enforcer, allies, party).ability, enforcer.attack)


func test_enforcer_summon_id_not_in_script() -> void:
	# Guard against regression to a hardcoded id: the AI script must not name an enemy id.
	var src := FileAccess.get_file_as_string("res://scripts/battle/ai/territory_enforcer_ai.gd")
	assert_false(src.contains("block_captain"),
		"no enemy id may be hardcoded in the AI — it comes from the .tres summon")
