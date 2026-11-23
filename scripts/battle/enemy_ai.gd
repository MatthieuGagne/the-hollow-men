class_name EnemyAI
extends Resource


## Applies `damage` and returns the resolved attack descriptor. `hp_before` is
## captured before take_damage (which clamps at 0), so the battle log never has
## to reconstruct it from an inflated damage number. Every AI attack — base or
## override — must go through here.
static func attack_result(target: Combatant, damage: int) -> Dictionary:
	var hp_before: int = target.current_hp
	target.take_damage(damage)
	return {"action": "attack", "target": target, "damage": damage,
		"hp_before": hp_before}


func resolve_action(combatant: Combatant, party: Array[Combatant], enemies: Array[Combatant], add_enemy_fn: Callable) -> Dictionary:
	var living: Array[Combatant] = party.filter(func(p: Combatant) -> bool: return p.is_alive())
	if living.is_empty():
		return {}
	var target: Combatant = living[randi() % living.size()]
	var damage := Combatant.calculate_damage(combatant, target)
	return attack_result(target, damage)
