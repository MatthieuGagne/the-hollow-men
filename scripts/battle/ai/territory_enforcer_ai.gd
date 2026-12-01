class_name TerritoryEnforcerAI
extends EnemyAI


func resolve_action(combatant: Combatant, party: Array[Combatant], enemies: Array[Combatant], add_enemy_fn: Callable) -> Dictionary:
	var living_enemies := enemies.filter(func(e: Combatant) -> bool: return e.is_alive())
	var living_party := party.filter(func(p: Combatant) -> bool: return p.is_alive())
	if living_enemies.size() < living_party.size() and not combatant.ai_state.get("backup_called", false):
		var summon := combatant.summon
		if summon != null:
			var backup := summon.make_summon()
			if backup != null:
				combatant.ai_state["backup_called"] = true
				add_enemy_fn.call(backup)
				return {"action": "summon", "label": "Summon Backup"}
		return {}
	if living_party.is_empty():
		return {}
	var target: Combatant = living_party[randi() % living_party.size()]
	var damage := maxi(1, floori(combatant.get_effective_stat(StatusEffect.StatAxis.STR) * 1.5 * randf_range(0.9, 1.1)))
	return EnemyAI.attack_result(target, damage)
