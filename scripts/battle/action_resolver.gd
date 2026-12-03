class_name ActionResolver
extends RefCounted

## The only code that mutates combatants for an action. No nodes, no tweens.

## Spent by the first DamageEffect hit that benefits from it.
const MARK_TARGET: String = "mark_target"


## Pays the cost, then applies every effect to every recipient in authored
## order. Returns null and changes nothing when the cost cannot be paid.
static func resolve(action: BattleAction) -> ActionOutcome:
	if not action.actor.pay_cost(action.ability):
		return null
	var outcome := ActionOutcome.new()
	outcome.actor = action.actor
	outcome.ability = action.ability
	for r: Combatant in action.recipients:
		outcome.hits.append(_apply(action, r, outcome))
	return outcome


## Sum of the ability's DamageEffects against `target`, each rolled with variance.
static func roll_damage(ability: Ability, user: Combatant, target: Combatant) -> int:
	var total: int = 0
	for effect in ability.effects:
		if effect is DamageEffect:
			total += Combatant.apply_damage_variance(effect.compute(user, target))
	return total


static func _apply(action: BattleAction, r: Combatant, outcome: ActionOutcome) -> ActionHit:
	var hit := ActionHit.new(r)
	var dmg: int = roll_damage(action.ability, action.actor, r)
	if dmg > 0:
		r.take_damage(dmg)
		r.remove_effect(MARK_TARGET)
		hit.damage += dmg
	for effect in action.ability.effects:
		if effect is HealEffect:
			r.heal(effect.compute_heal(action.actor, r))
		elif effect is ApplyStatusEffect:
			var inst: StatusEffect = effect.make_instance()
			if inst != null:
				r.apply_effect(inst)
		elif effect is SummonEffect:
			var summoned: Combatant = effect.make_summon()
			if summoned != null:
				outcome.summoned.append(summoned)
		elif effect is DrainEffect:
			r.drain_pp(effect.pp_loss(r))
			var bled: int = effect.hp_loss(r)
			if bled > 0:
				r.take_damage(bled)
				hit.damage += bled
		elif effect is PressureEffect:
			if effect.consumes:
				r.consume_pressure()
			else:
				r.add_pressure(effect.stacks)
	return hit
