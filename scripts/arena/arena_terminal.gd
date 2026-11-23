class_name ArenaTerminal
extends Node2D

## A dev console in the arena. Registers on its grid cell exactly like
## ExamineObject, so Player._try_interact() finds it by facing cell, and turns
## the interaction into a signal the ArenaController wires up.

const TILE_SIZE: int = 16

signal activated


func _ready() -> void:
	CellRegistry.register_interactable(get_cell(), self)


func _exit_tree() -> void:
	CellRegistry.unregister_interactable(get_cell())


func get_cell() -> Vector2i:
	return Vector2i(int(position.x) / TILE_SIZE, int(position.y) / TILE_SIZE)


func interact() -> void:
	activated.emit()
