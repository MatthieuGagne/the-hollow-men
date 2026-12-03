class_name ActionOutcome
extends RefCounted

## What one resolved BattleAction did. Built only by ActionResolver; read by
## BattleScene for the log and the presentation.
var actor: Combatant
var ability: Ability
var hits: Array[ActionHit] = []
## Combatants the action brought in; BattleScene adds them to the field.
var summoned: Array[Combatant] = []


func any_damage() -> bool:
	return hits.any(func(h: ActionHit) -> bool: return h.damage > 0)
