class_name Ability
extends Resource

enum TargetMode { SELF, ONE_ALLY, ALL_ALLIES, ONE_ENEMY, ALL_ENEMIES }

@export var ability_name: String = ""
@export var pp_cost: int = 0
@export var hp_cost: int = 0
@export var target_mode: TargetMode = TargetMode.ONE_ENEMY
@export var switchable: bool = false
@export var effects: Array[AbilityEffect] = []

## How full the gauge is right after this ability resolves, as a fraction of
## ATB_MAX. 0 = empty (default). Negative = starts below empty (Overdraw, #169).
## Must stay < 1.0: party turns are checked first, so a full gauge acts forever.
@export_range(-1.0, 0.9) var atb_after: float = 0.0


func targets_party_side() -> bool:
	return target_mode in [TargetMode.SELF, TargetMode.ONE_ALLY, TargetMode.ALL_ALLIES]


func targets_enemy_side() -> bool:
	return target_mode in [TargetMode.ONE_ENEMY, TargetMode.ALL_ENEMIES]


func is_all() -> bool:
	return target_mode in [TargetMode.ALL_ALLIES, TargetMode.ALL_ENEMIES]


## Deterministic damage this ability would deal: the sum of its DamageEffects,
## no variance. Used by the balance report and balance tests.
func expected_damage(user: Combatant, target: Combatant) -> int:
	var total: int = 0
	for effect in effects:
		if effect is DamageEffect:
			total += effect.compute(user, target)
	return total
