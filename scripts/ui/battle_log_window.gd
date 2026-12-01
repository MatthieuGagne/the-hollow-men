class_name BattleLogWindow
extends Window

## Dev log viewer. A real OS window so the text is readable at system font size —
## the game viewport is a low-res pixel display. Lists every log the recorder
## sees (BattleLog.list_logs()) newest-first and shows the selected one.

const EMPTY_TEXT: String = "No logs yet. Fight a scenario first."

var _names: PackedStringArray = []

@onready var _list: ItemList = $Split/FileList
@onready var _body: TextEdit = $Split/Body


func _ready() -> void:
	hide()
	_list.item_selected.connect(select)
	close_requested.connect(hide)


func listed_names() -> PackedStringArray:
	return _names


func shown_text() -> String:
	return _body.text


func open() -> void:
	refresh()
	show()
	grab_focus()


func refresh() -> void:
	_names = BattleLog.list_logs()
	_list.clear()
	for n: String in _names:
		_list.add_item(n)
	if _names.is_empty():
		_body.text = EMPTY_TEXT
		return
	_list.select(0)
	select(0)


func select(index: int) -> void:
	if index < 0 or index >= _names.size():
		return
	_body.text = BattleLog.read_log(_names[index])
