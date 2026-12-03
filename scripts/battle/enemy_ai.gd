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
## same data the ability writes.
static func status_name(ability: Ability) -> String:
	for effect in ability.effects:
		if effect is ApplyStatusEffect and effect.status != null:
			return effect.status.effect_name
	return ""


static func has_status(c: Combatant, effect_name: String) -> bool:
	return c.active_effects.any(func(e: StatusEffect) -> bool: return e.effect_name == effect_name)
