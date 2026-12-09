class_name ActionMenu
extends Control

signal action_selected(action_name: String)

enum Level { TOP, LIST }

const CURSOR_INDENT: int = 10  # px reserved for the ▶ column; row containers offset_left = 6 + CURSOR_INDENT
const GREY_ALPHA: float = 0.4
const VISIBLE_ROWS: int = 4
const ROW_HEIGHT: int = 6
const TOP_ATTACK: int = 0
const TOP_VERB: int = 1

var _cursor: Label
var _top_rows: Array[Label] = []
var _list_rows: Array[HBoxContainer] = []
var _list_names: Array[Label] = []
var _list_costs: Array[Label] = []

var _combatant: Combatant
var _abilities: Array[Ability] = []
var _affordable: Array[bool] = []
var _level: Level = Level.TOP
var _top_idx: int = TOP_ATTACK
var _list_idx: int = 0
var _scroll: int = 0
var _is_paused: bool = false

@onready var _top_box: VBoxContainer = $VBoxContainer
@onready var _ability_panel: Panel = $AbilityPanel
@onready var _list_box: VBoxContainer = $AbilityPanel/List
@onready var _more_up: Label = $AbilityPanel/MoreUp
@onready var _more_down: Label = $AbilityPanel/MoreDown

## Index into the combatant's abilities for the pending "ability" action;
## -1 when the action came from the top level (Attack).
var selected_ability_index: int:
	get: return _list_idx if _level == Level.LIST else -1


func _ready() -> void:
	for child in _top_box.get_children():
		if child is Label:
			_top_rows.append(child)
	for i in VISIBLE_ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 0)
		var name_label := Label.new()
		name_label.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cost_label := Label.new()
		cost_label.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(name_label)
		row.add_child(cost_label)
		_list_box.add_child(row)
		_list_rows.append(row)
		_list_names.append(name_label)
		_list_costs.append(cost_label)
	# Added last so the cursor draws above both panels.
	_cursor = Label.new()
	_cursor.text = "▶"
	_cursor.add_theme_font_size_override("font_size", 6)
	_cursor.modulate.a = 0.0
	add_child(_cursor)


## Start of a turn: top level, cursor on Attack.
func setup(combatant: Combatant) -> void:
	_combatant = combatant
	_level = Level.TOP
	_top_idx = TOP_ATTACK
	_list_idx = 0
	_scroll = 0
	_refresh()


## Back from targeting (or a failed cost check): reopen where the action came
## from, with affordability recomputed against current HP/PP.
func resume() -> void:
	_refresh()


func _refresh() -> void:
	_abilities = _combatant.abilities
	_affordable.clear()
	for ab in _abilities:
		_affordable.append(_combatant.can_pay(ab))
	_top_rows[TOP_VERB].text = _combatant.verb_name
	_top_rows[TOP_VERB].visible = not _abilities.is_empty()
	if _abilities.is_empty():
		_level = Level.TOP
		_top_idx = TOP_ATTACK
	_list_idx = clampi(_list_idx, 0, maxi(_abilities.size() - 1, 0))
	_ability_panel.visible = _level == Level.LIST
	_render_list()
	_place_cursor()


func _render_list() -> void:
	# Keep the cursor row inside the window.
	_scroll = clampi(_scroll, maxi(_list_idx - VISIBLE_ROWS + 1, 0), _list_idx)
	for r in VISIBLE_ROWS:
		var i: int = _scroll + r
		var shown: bool = i < _abilities.size()
		_list_rows[r].visible = shown
		if not shown:
			continue
		var ab: Ability = _abilities[i]
		_list_names[r].text = ab.ability_name
		_list_costs[r].text = cost_text(ab)
		_list_costs[r].modulate = CostColors.HP if ab.hp_cost > 0 else CostColors.PP
		_list_rows[r].modulate.a = 1.0 if _affordable[i] else GREY_ALPHA
	_more_up.visible = _scroll > 0
	_more_down.visible = _scroll + VISIBLE_ROWS < _abilities.size()


static func cost_text(ab: Ability) -> String:
	if ab.hp_cost > 0:
		return "%dHP" % ab.hp_cost
	if ab.pp_cost > 0:
		return "%dPP" % ab.pp_cost
	return ""


func navigate(delta: int) -> void:
	if _level == Level.TOP:
		var last: int = TOP_VERB if _top_rows[TOP_VERB].visible else TOP_ATTACK
		_top_idx = clampi(_top_idx + delta, TOP_ATTACK, last)
	else:
		_list_idx = clampi(_list_idx + delta, 0, _abilities.size() - 1)
		_render_list()
	_place_cursor()


func confirm() -> void:
	if _level == Level.TOP:
		if _top_idx == TOP_ATTACK:
			action_selected.emit("attack")
		else:
			_level = Level.LIST
			_list_idx = 0
			_scroll = 0
			_refresh()
	elif _affordable[_list_idx]:
		action_selected.emit("ability")


func back() -> void:
	if _level != Level.LIST:
		return
	_level = Level.TOP
	_top_idx = TOP_VERB
	_refresh()


func _place_cursor() -> void:
	var row: Control
	var box: Control
	if _level == Level.TOP:
		row = _top_rows[_top_idx]
		box = _top_box
	else:
		row = _list_rows[_list_idx - _scroll]
		box = _list_box
	await get_tree().process_frame
	if not is_instance_valid(row):
		return
	var origin: Vector2 = box.get_global_rect().position - get_global_rect().position
	var rect: Rect2 = row.get_rect()
	_cursor.position = Vector2(
		origin.x - CURSOR_INDENT,
		origin.y + rect.position.y + (rect.size.y - _cursor.size.y) * 0.5)
	_cursor.modulate.a = 1.0


func _on_pause_toggled(paused: bool) -> void:
	_is_paused = paused


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _is_paused:
		return
	if event.is_action_pressed("move_up"):
		navigate(-1)
	elif event.is_action_pressed("move_down"):
		navigate(1)
	elif event.is_action_pressed("interact"):
		confirm()
	elif event.is_action_pressed("cancel"):
		back()
	else:
		return
	get_viewport().set_input_as_handled()
