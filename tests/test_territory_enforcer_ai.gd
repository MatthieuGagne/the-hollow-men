extends GutTest

func _enforcer_vs(party_size: int) -> Array:
	var enforcer := Combatant.from_definition(GameData.get_definition("territory_enforcer"))
	var party: Array[Combatant] = []
	for _i in range(party_size):
		party.append(Combatant.from_definition(GameData.get_definition("reid")))
	var allies: Array[Combatant] = [enforcer]
	return [enforcer, allies, party]


func test_outnumbered_enforcer_calls_backup_once() -> void:
	var s := _enforcer_vs(2)
	var enforcer: Combatant = s[0]
	var action: BattleAction = enforcer.ai.choose(enforcer, s[1], s[2])
	assert_eq(action.ability.ability_name, "Summon Backup")
	var out := ActionResolver.resolve(action)
	assert_eq(out.summoned.size(), 1)
	assert_eq(out.summoned[0].id, "block_captain", "id comes from the .tres SummonEffect")
	assert_eq(enforcer.ai.choose(enforcer, s[1], s[2]).ability, enforcer.attack,
		"backup is called once per enforcer")


func test_enforcer_attacks_when_not_outnumbered() -> void:
	var s := _enforcer_vs(1)
	var enforcer: Combatant = s[0]
	assert_eq(enforcer.ai.choose(enforcer, s[1], s[2]).ability, enforcer.attack)


func test_enforcer_summon_id_not_in_script() -> void:
	# Guard against regression to a hardcoded id: the AI script must not name an enemy id.
	var src := FileAccess.get_file_as_string("res://scripts/battle/ai/territory_enforcer_ai.gd")
	assert_false(src.contains("block_captain"),
		"no enemy id may be hardcoded in the AI — it comes from the .tres summon")
