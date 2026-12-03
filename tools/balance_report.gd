extends SceneTree

## Balance table: per party member and level, hits-to-kill and hits-survived
## against every enemy, using the live formulas (enemy attacks via each enemy's
## attack Ability, Ability.expected_damage; party hits-to-kill via Combatant.mitigate
## on STR/PSY; variance ignored, 1-damage minimum) and live .tres data. Run
## headless, with $g the Godot binary resolved by scripts/godot_path.ps1:
##   "$g" --headless -s res://tools/balance_report.gd

const LEVELS: Array[int] = [1, 5, 10, 20, 30, 50, 99]
const PARTY: Array[String] = ["reid", "iris", "karim", "margot"]


func _initialize() -> void:
	var enemies: Array[EnemyDefinition] = []
	for f in DirAccess.get_files_at("res://characters/enemies"):
		if f.ends_with(".tres"):
			enemies.append(load("res://characters/enemies/" + f))
	var avg_xp: float = 0.0
	for e in enemies:
		avg_xp += e.xp_reward
	avg_xp /= enemies.size()

	print("level | xp_to_next | fights/level (avg %d xp)" % avg_xp)
	for lv in LEVELS:
		var need: int = Progression.xp_to_next(lv)
		print("%5d | %10d | %.1f" % [lv, need, need / avg_xp])

	for id in PARTY:
		var c: CharacterDefinition = load("res://characters/%s.tres" % id)
		print("\n== %s  (cells: hits-to-kill best of STR/PSY / hits-survived vs enemy STR)" % id)
		var header := "  lv |   HP  STR DEF PSY |"
		for e in enemies:
			header += " %-12s|" % e.id.left(12)
		print(header)
		for lv in LEVELS:
			var member := Combatant.from_definition(c)
			member.set_level(lv)
			var hp := Progression.grown_stat(c.max_hp, c.hp_growth, lv)
			var str_ := Progression.grown_stat(c.str_stat, c.str_growth, lv)
			var def_ := Progression.grown_stat(c.def_stat, c.def_growth, lv)
			var psy := Progression.grown_stat(c.psy_stat, c.psy_growth, lv)
			var row := "%4d | %4d %4d %3d %3d |" % [lv, hp, str_, def_, psy]
			for e in enemies:
				var enemy := Combatant.from_definition(e)
				var phys := maxi(1, Combatant.mitigate(str_, e.def_stat))
				var psych := maxi(1, Combatant.mitigate(psy, e.res_stat))
				var kill := ceili(float(e.max_hp) / maxi(phys, psych))
				var taken := maxi(1, enemy.attack.expected_damage(enemy, member))
				var survive := ceili(float(hp) / taken)
				var mark := "*" if taken == 1 else " "
				row += " %3d / %4d%s |" % [kill, survive, mark]
			print(row)
	print("\n* = enemy deals the 1-damage floor (DEFENSE_K = %d)" % Combatant.DEFENSE_K)
	quit()
