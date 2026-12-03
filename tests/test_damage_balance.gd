extends GutTest

## Issue #189: under subtraction, DEF growth reduced every hit to the 1-damage
## floor within a few levels. The ratio formula must keep every current enemy
## and party member above the floor in both directions, at every level.

const PARTY: Array[String] = ["reid", "iris", "karim", "margot"]
const LEVELS: Array[int] = [1, 5, 10, 20, 30, 50, 99]


func _enemies() -> Array[EnemyDefinition]:
	var out: Array[EnemyDefinition] = []
	for f in DirAccess.get_files_at("res://characters/enemies"):
		if f.ends_with(".tres"):
			out.append(load("res://characters/enemies/" + f))
	return out


func test_no_enemy_reaches_the_damage_floor_at_any_level() -> void:
	var enemies := _enemies()
	assert_gt(enemies.size(), 0, "enemy definitions must load")
	for id in PARTY:
		var c: CharacterDefinition = load("res://characters/%s.tres" % id)
		for lv in LEVELS:
			var def_ := Progression.grown_stat(c.def_stat, c.def_growth, lv)
			var member := Combatant.from_definition(c)
			member.set_level(lv)
			for e in enemies:
				var enemy := Combatant.from_definition(e)
				assert_gt(enemy.attack.expected_damage(enemy, member), 1,
					"%s STR %d vs %s DEF %d at Lv %d hits the floor" % [e.id, e.str_stat, id, def_, lv])


func test_party_never_deals_floor_damage_to_current_enemies() -> void:
	for id in PARTY:
		var c: CharacterDefinition = load("res://characters/%s.tres" % id)
		for e in _enemies():
			var phys := Combatant.mitigate(c.str_stat, e.def_stat)
			var psych := Combatant.mitigate(c.psy_stat, e.res_stat)
			assert_gt(maxi(phys, psych), 1,
				"%s at Lv 1 deals floor damage to %s" % [id, e.id])
