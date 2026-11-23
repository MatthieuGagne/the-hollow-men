# tests/test_arena_terminal.gd
extends GutTest

## The terminal is the player-facing trigger in the arena: it registers itself on
## its grid cell so Player._try_interact() finds it, and turns interact() into a
## signal the ArenaController listens to.

func after_each() -> void:
	CellRegistry.clear()


func _terminal(pos: Vector2) -> ArenaTerminal:
	var t := ArenaTerminal.new()
	t.position = pos
	add_child_autofree(t)
	return t


func test_registers_itself_on_its_cell() -> void:
	var t := _terminal(Vector2(128, 96))
	assert_eq(CellRegistry.get_interactable(Vector2i(8, 6)), t)


func test_unregisters_on_exit_tree() -> void:
	var t := ArenaTerminal.new()
	t.position = Vector2(128, 96)
	add_child(t)
	t.get_parent().remove_child(t)
	t.free()
	assert_null(CellRegistry.get_interactable(Vector2i(8, 6)))


func test_interact_emits_activated() -> void:
	var t := _terminal(Vector2(128, 96))
	watch_signals(t)
	t.interact()
	assert_signal_emitted(t, "activated")
