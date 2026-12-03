class_name BlockCaptainAI
extends EnemyAI

## Hold the Line (ALL_ALLIES DEF buff) while no ally holds it, then Mark Target
## (ONE_ENEMY DEF debuff) while no opponent is marked, then the basic attack.
@export var rally: Ability
@export var mark: Ability

const RALLY_WARNED: String = "rally_warned"
const MARK_WARNED: String = "mark_warned"


func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	var side := living(allies)
	var rally_name := status_name(rally)
	if rally_name == "":
		_warn_missing_status(actor, RALLY_WARNED, "rally")
	elif not side.any(func(c: Combatant) -> bool: return has_status(c, rally_name)):
		return BattleAction.new(actor, rally, side)
	var mark_name := status_name(mark)
	if mark_name == "":
		_warn_missing_status(actor, MARK_WARNED, "mark")
	elif not living(opponents).any(func(c: Combatant) -> bool: return has_status(c, mark_name)):
		var target := random_living(opponents)
		if target == null:
			return null
		var r: Array[Combatant] = [target]
		return BattleAction.new(actor, mark, r)
	return super.choose(actor, allies, opponents)


## An empty status name can never match a combatant, so a misconfigured branch
## would otherwise re-issue its ability every turn. Report it once per actor and
## fall through to the next priority.
func _warn_missing_status(actor: Combatant, key: String, slot: String) -> void:
	if actor.ai_state.get(key, false):
		return
	actor.ai_state[key] = true
	push_error("BlockCaptainAI: %s has no %s ability with an ApplyStatusEffect; skipping that branch"
		% [actor.character_name, slot])
