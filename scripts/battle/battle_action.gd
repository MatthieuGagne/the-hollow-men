class_name BattleAction
extends RefCounted

## Decide-step output: who does what to whom. Built by player input or
## EnemyAI.choose(); never mutates anything itself.
var actor: Combatant
var ability: Ability
var recipients: Array[Combatant]


func _init(p_actor: Combatant, p_ability: Ability, p_recipients: Array[Combatant]) -> void:
	actor = p_actor
	ability = p_ability
	recipients = p_recipients
