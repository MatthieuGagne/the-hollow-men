class_name ArenaTerminal
extends Node2D

## A dev console in the arena. Registers on its grid cell so
## Player._try_interact() finds it by facing cell, and turns the interaction
## into a signal the ArenaController wires up.
##
## Unlike ExamineObject it ALSO registers as blocking: a terminal is a solid
## console, and walking into the middle of one reads as a missing collider.
## (ExamineObject's equivalent question is open as #153.) Interaction is
## unaffected — Player resolves the interactable by facing cell, which is the
## cell it cannot step into.

const TILE_SIZE: int = 16

signal activated


func _ready() -> void:
	var cell := get_cell()
	CellRegistry.register_interactable(cell, self)
	CellRegistry.register_blocking(cell, self)


func _exit_tree() -> void:
	var cell := get_cell()
	CellRegistry.unregister_interactable(cell)
	CellRegistry.unregister_blocking(cell)


func get_cell() -> Vector2i:
	return Vector2i(int(position.x) / TILE_SIZE, int(position.y) / TILE_SIZE)


func interact() -> void:
	activated.emit()
