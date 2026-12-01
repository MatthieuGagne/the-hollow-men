class_name ArenaScenarioMenu
extends Control

## Dev-only scenario picker. Same cursor idiom as DefeatMenu/ActionMenu, but the
## rows are built at open() time because scenarios are discovered from disk.

signal scenario_chosen(index: int)
signal cancelled

const CURSOR_INDENT: int = 10
const ROW_FONT_SIZE: int = 6
const ROW_MIN_HEIGHT: int = 7

var _cursor: Label
var _rows: Array[Label] = []
var _selected_idx: int = 0
var _input_armed: bool = false


func _ready() -> void:
	_cursor = Label.new()
	_cursor.text = "▶"
	_cursor.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
	_cursor.modulate.a = 0.0
	add_child(_cursor)
	hide()


func row_count() -> int:
	return _rows.size()


func row_text(idx: int) -> String:
	return _rows[idx].text


func selected_index() -> int:
	return _selected_idx


func is_input_armed() -> bool:
	return _input_armed


## Rebuild the rows and show. An empty list never opens — there is nothing to pick.
func open(names: PackedStringArray) -> void:
	for row: Label in _rows:
		row.queue_free()
	_rows.clear()
	if names.is_empty():
		push_warning("ArenaScenarioMenu: no scenarios to show")
		hide()
		return
	for name: String in names:
		var row := Label.new()
		row.text = name
		row.custom_minimum_size = Vector2(0, ROW_MIN_HEIGHT)
		row.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
		$VBoxContainer.add_child(row)
		_rows.append(row)
	_selected_idx = 0
	_input_armed = false
	show()
	_move_cursor_to(0)
	_arm_next_frame()


# The `interact` press that triggered the terminal is still being delivered this
# frame and Player does not mark it handled, so a menu that accepted input
# immediately would confirm row 0 on open.
func _arm_next_frame() -> void:
	await get_tree().process_frame
	_input_armed = true


func _move_cursor_to(idx: int) -> void:
	if _rows.is_empty():
		return
	await get_tree().process_frame
	var row: Label = _rows[idx]
	var vbox_pos: Vector2 = $VBoxContainer.position
	var row_rect: Rect2 = row.get_rect()
	_cursor.position = Vector2(
		vbox_pos.x - CURSOR_INDENT,
		vbox_pos.y + row_rect.position.y + (row_rect.size.y - _cursor.size.y) * 0.5
	)
	_cursor.modulate.a = 1.0


func navigate(delta: int) -> void:
	_selected_idx = clampi(_selected_idx + delta, 0, _rows.size() - 1)
	_move_cursor_to(_selected_idx)


func confirm() -> void:
	hide()
	scenario_chosen.emit(_selected_idx)


func cancel() -> void:
	hide()
	cancelled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not _input_armed:
		return
	if event.is_action_pressed("move_up"):
		navigate(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("move_down"):
		navigate(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact"):
		confirm()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("skip_turn"):
		cancel()
		get_viewport().set_input_as_handled()
