class_name BlockCaptainAI
extends EnemyAI

## Hold the Line (ALL_ALLIES DEF buff) while no ally holds it, then Mark Target
## (ONE_ENEMY DEF debuff) while no opponent is marked, then the basic attack.
@export var rally: Ability
@export var mark: Ability


func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	var side := living(allies)
	var rally_name := status_name(rally)
	if not side.any(func(c: Combatant) -> bool: return has_status(c, rally_name)):
		return BattleAction.new(actor, rally, side)
	var mark_name := status_name(mark)
	if not living(opponents).any(func(c: Combatant) -> bool: return has_status(c, mark_name)):
		var target := random_living(opponents)
		if target == null:
			return null
		var r: Array[Combatant] = [target]
		return BattleAction.new(actor, mark, r)
	return super.choose(actor, allies, opponents)
