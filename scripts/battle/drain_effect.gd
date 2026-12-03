# scripts/battle/drain_effect.gd
class_name DrainEffect
extends AbilityEffect

# Psychic Drain — the entity's damage type. Normally eats PP. Against a target
# with no PP bar there is nothing to skim, so it takes the same amount out of
# HP and ignores DEF: they bleed for it instead of going dry.
@export var amount: int = 0


func pp_loss(target: Combatant) -> int:
	return amount if target.uses_pp() else 0


func hp_loss(target: Combatant) -> int:
	return 0 if target.uses_pp() else amount
