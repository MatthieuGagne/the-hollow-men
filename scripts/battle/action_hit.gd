class_name ActionHit
extends RefCounted

## What one resolved action did to one recipient.
var target: Combatant
## HP captured before any effect applied (never reconstructed from damage).
var hp_before: int
## HP lost to DamageEffects and rerouted drain. Presented as a damage number.
var damage: int = 0


func _init(p_target: Combatant) -> void:
	target = p_target
	hp_before = p_target.current_hp
