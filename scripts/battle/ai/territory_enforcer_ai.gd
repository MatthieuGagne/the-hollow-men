class_name TerritoryEnforcerAI
extends EnemyAI

## Outnumbered and not yet reinforced: Call Backup (a SELF SummonEffect
## ability). Otherwise the basic attack.
@export var call_backup: Ability

const BACKUP_CALLED: String = "backup_called"


func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	if call_backup != null and not actor.ai_state.get(BACKUP_CALLED, false) \
			and living(allies).size() < living(opponents).size():
		actor.ai_state[BACKUP_CALLED] = true
		var me: Array[Combatant] = [actor]
		return BattleAction.new(actor, call_backup, me)
	return super.choose(actor, allies, opponents)
