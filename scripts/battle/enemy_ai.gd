class_name EnemyAI
extends Resource

## Decide step only: what this enemy does this turn. Never mutates a combatant
## except the actor's own ai_state bookkeeping. Null passes the turn.
func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	var target := random_living(opponents)
	if target == null:
		return null
	var r: Array[Combatant] = [target]
	return BattleAction.new(actor, actor.attack, r)


static func living(group: Array[Combatant]) -> Array[Combatant]:
	var out: Array[Combatant] = []
	out.assign(group.filter(func(c: Combatant) -> bool: return c.is_alive()))
	return out


static func random_living(group: Array[Combatant]) -> Combatant:
	var alive := living(group)
	return null if alive.is_empty() else alive[randi() % alive.size()]


## effect_name of the first status `ability` applies, so AI checks read the
## same data the ability writes. "" means the ability cannot apply a status.
static func status_name(ability: Ability) -> String:
	if ability == null:
		return ""
	for effect in ability.effects:
		if effect is ApplyStatusEffect and effect.status != null:
			return effect.status.effect_name
	return ""


static func has_status(c: Combatant, effect_name: String) -> bool:
	return c.active_effects.any(func(e: StatusEffect) -> bool: return e.effect_name == effect_name)
