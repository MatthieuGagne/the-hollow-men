class_name EnemyAI
extends Resource

## Multiplier on the attack's mitigated (or piercing) base. 1.0 for ordinary
## enemies; bosses author theirs in their .tres (#199).
@export var power: float = 1.0
## When true the attack ignores DEF entirely (a deliberate boss hit).
@export var pierces_defense: bool = false


## Deterministic attack base, no variance: STR through Combatant.mitigate
## unless the attack pierces, then scaled by power. Shared with the balance
## report so it always shows what enemies really deal.
func base_damage(atk: int, defense: int) -> int:
	var base: int = atk if pierces_defense else Combatant.mitigate(atk, defense)
	return roundi(base * power)


## Rolled attack damage against `target` — the only damage rule an AI uses.
func attack_damage(attacker: Combatant, target: Combatant) -> int:
	return Combatant.apply_damage_variance(base_damage(
		attacker.get_effective_stat(StatusEffect.StatAxis.STR),
		target.get_effective_stat(StatusEffect.StatAxis.DEF)))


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
	return attack_result(target, attack_damage(combatant, target))
