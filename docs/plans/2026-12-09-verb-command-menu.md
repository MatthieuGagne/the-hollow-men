# Verb Command Menu (#191) Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use the project `executing-plans` skill (NOT superpowers:executing-plans) to implement this plan task-by-task.

**Goal:** Replace the flat battle menu (Attack + 4 fixed ability rows) with a two-level menu — `Attack` / *verb* → scrolling `AbilityPanel` — and a `cancel` (Q) action that backs out of the list and out of targeting without spending the turn. Also closes #197.

**Architecture:** `ActionMenu` gains a `Level { TOP, LIST }` state, a fixed pool of `VISIBLE_ROWS` list rows refilled on scroll, and `resume()`, which redraws without resetting level or cursor. `BattleScene` gains `cancel_targeting()` (SELECTING_* → AWAITING_INPUT + `resume()`) and closes the menu and target cursors when the acting character dies mid-input. Cost colours move to a `CostColors` const script that the menu and the floating cost numbers both read.

**Tech Stack:** Godot 4.7, GDScript, GUT.

**Branch / worktree:** `feat/issue-191-verb-command-menu` → `.worktrees/feat/issue-191-verb-command-menu`, then `make worktree-init` inside it.

## Open questions (must resolve before starting)

- **Existing tests change (approval needed).** The old row model goes away (`_rows`, `_row_count`, `_selected_idx`, `_row_affordable`, fixed `Row2`–`Row4`). These existing tests have to be rewritten to the new model, not just deleted:
  - `tests/test_action_menu.gd`: all 12 tests. They are replaced by the Task 3 suite. `test_setup_clamps_abilities_to_available_rows` is dropped on purpose: R5 supersedes it.
  - `tests/test_battle_scene.gd`: `test_execute_action_ability_uses_the_menu_selected_row` (~L1020), `test_ability_cost_failure_at_confirmation_keeps_the_turn` (~L1086), and the switch-caster cost test (~L1160–1185). Each one pokes `_selected_idx`, `_row_affordable` or `_rows`.
  - `tests/test_arena_scenario_menu.gd`: gains a W-is-ignored assertion (Task 2).
- **Cost failure at confirmation.** `_return_to_action_menu()` (the cost check that fails after an enemy hit) will call `resume()` instead of `setup()`, so the player lands back in the list on the greyed ability rather than on Attack. This is consistent with R11, but the PRD doesn't spell it out. Default: do it.
- **Abilities with both an HP and a PP cost.** None exist today: Reid's abilities have HP costs only, and Iris, Margot and Karim have one PP cost each. The cost column shows HP when `hp_cost > 0`, otherwise PP. Default: accept this until a kit actually needs both.

---

## Batch 1 — Data, input action, arena Back key

### Task 1: `cancel` action, `verb_name`, shared cost colours

**Files:**
- Modify: `project.godot` (`[input]`)
- Create: `scripts/battle/cost_colors.gd`
- Modify: `scripts/battle/character_definition.gd`, `scripts/battle/combatant.gd`, `scripts/battle/battle_scene.gd` (L36–38, L785–787)
- Modify: `characters/reid.tres`, `iris.tres`, `margot.tres`, `karim.tres`
- Test: `tests/test_combatant.gd`

**Depends on:** none
**Parallelizable with:** Task 2 (different files, no shared symbols)
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-resources, input-systems

**Step 1: Write the failing GUT tests** (append to `tests/test_combatant.gd`)

```gdscript
func test_verb_name_comes_from_the_character_definition() -> void:
	var d := CharacterDefinition.new()
	d.verb_name = "Pressure"
	assert_eq(Combatant.from_definition(d).verb_name, "Pressure")


func test_verb_name_is_empty_for_an_enemy() -> void:
	var c := Combatant.from_definition(CombatantDefinition.new())
	assert_eq(c.verb_name, "", "enemies have no verb")


func test_party_verbs_are_final_names() -> void:
	var expected := {"reid": "Pressure", "iris": "Steal", "margot": "Overdraw", "karim": "Loadout"}
	for id: String in expected:
		var d: CharacterDefinition = load("res://characters/%s.tres" % id)
		assert_eq(d.verb_name, expected[id], "%s verb" % id)


func test_cancel_action_is_bound_to_q() -> void:
	assert_true(InputMap.has_action("cancel"))
	var keys := InputMap.action_get_events("cancel").filter(
		func(e: InputEvent) -> bool: return e is InputEventKey and e.physical_keycode == KEY_Q)
	assert_eq(keys.size(), 1, "cancel must be bound to Q")
```

**Step 2: Run to verify it fails**
`$godot = & ./scripts/godot_path.ps1; & $godot --headless -s addons/gut/gut_cmdln.gd -gtest=res://tests/test_combatant.gd`
Expected: FAIL (`verb_name` not found / no `cancel` action).

**Step 3: Implement**

`project.godot`, after the `skip_turn` block. It's the same shape, with `physical_keycode` 81 (Q):
```
cancel={
"deadzone": 0.5,
"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":81,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)
]
}
```

`scripts/battle/cost_colors.gd`:
```gdscript
class_name CostColors
extends RefCounted
## The one home for cost colours: the action menu's cost column and the
## floating cost numbers both read these.

const PP := Color(0.55, 0.20, 0.85)
const HP := Color.WHITE
```

`character_definition.gd`, below `abilities`:
```gdscript
# The signature command on the top level of the battle menu (Pressure, Steal…).
@export var verb_name: String = ""
```

`combatant.gd`, below the `abilities` getter. It reuses `_char_def()` and is read each time the menu opens, so a runtime mode can override it later (#176):
```gdscript
var verb_name: String:
	get:
		var cd := _char_def()
		return cd.verb_name if cd != null else ""
```

`battle_scene.gd`: delete `PP_COST_COLOR` and `HP_COST_COLOR` (L36–38) and use `CostColors.PP` and `CostColors.HP` at L785 and L787.

`.tres`: add `verb_name = "Pressure"` / `"Steal"` / `"Overdraw"` / `"Loadout"` under `abilities = …` in each `[resource]` block.

**Step 4: Run tests** — same command → PASS. Then `grep -rn "PP_COST_COLOR\|HP_COST_COLOR" scripts tests` → no hits.

**Step 5: Refactor checkpoint** — does anything else still hard-code the colours or Q? (Nothing should.)

**Step 6: Commit**
```bash
git add project.godot scripts/battle/cost_colors.gd scripts/battle/character_definition.gd scripts/battle/combatant.gd scripts/battle/battle_scene.gd characters/*.tres tests/test_combatant.gd
git commit -m "feat(battle): cancel action, verb_name, shared cost colours (#191)"
```

### Task 2: Arena scenario menu cancels on `cancel` (R15, #197)

**Files:**
- Modify: `scripts/ui/arena_scenario_menu.gd` (L117)
- Test: `tests/test_arena_scenario_menu.gd`

**Depends on:** none at runtime. The test needs the `cancel` action from Task 1, so run the tests after Task 1 lands.
**Parallelizable with:** Task 1
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, input-systems, godot-ui-control

**Step 1: Failing tests**
```gdscript
func _press(m: ArenaScenarioMenu, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	m._unhandled_input(ev)


func test_q_cancels_once_armed() -> void:
	var m := _menu(["Alpha"])
	m._input_armed = true
	watch_signals(m)
	_press(m, "cancel")
	assert_signal_emitted(m, "cancelled")
	assert_false(m.visible)


func test_w_no_longer_cancels() -> void:
	var m := _menu(["Alpha"])
	m._input_armed = true
	watch_signals(m)
	_press(m, "skip_turn")
	assert_signal_not_emitted(m, "cancelled")
	assert_true(m.visible)


func test_cancel_before_arming_is_ignored() -> void:
	var m := _menu(["Alpha"])
	watch_signals(m)
	_press(m, "cancel")
	assert_signal_not_emitted(m, "cancelled", "the opening frame must not cancel")
```

**Step 2:** `-gtest=res://tests/test_arena_scenario_menu.gd` → FAIL on the first two.

**Step 3:** in `_unhandled_input`, change `event.is_action_pressed("skip_turn")` → `event.is_action_pressed("cancel")`. Leave `_input_armed` as it is.

**Step 4:** same command → PASS.
**Step 5:** `grep -rn '"skip_turn"' scripts` must show only `battle_scene.gd`.
**Step 6:**
```bash
git add scripts/ui/arena_scenario_menu.gd tests/test_arena_scenario_menu.gd
git commit -m "fix(arena): scenario menu cancels on the shared Back action (#197)"
```

#### Parallel Execution Groups — Smoketest Checkpoint 1

| Group | Tasks | Notes |
|-------|-------|-------|
| A (parallel) | Task 1, Task 2 | Disjoint files; run Task 2's tests after Task 1 adds `cancel` |

### Smoketest Checkpoint 1 — arena Back key

1. `git fetch origin && git merge origin/master`
2. `make test` → green, script count matches.
3. Launch with the `run` skill, press F11 to reach the Arena, open the scenario terminal with E.
4. Check with the user: the menu does not close on the opening press, W does nothing, Q closes it, and the player can walk again.

---

## Batch 2 — Two-level menu

### Task 3: `ActionMenu` top level + scrolling ability list

**Files:**
- Modify: `scenes/ui/ActionMenu.tscn`, `scripts/ui/action_menu.gd`
- Rewrite: `tests/test_action_menu.gd` (approved per Open questions)

**Depends on:** Task 1 (`verb_name`, `CostColors`, `cancel`)
**Parallelizable with:** none — Task 4 edits tests that read this task's new fields.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-ui-control, game-ui-ux, godot-nodes-scenes, input-systems

**Step 1: Failing tests.** Replace the body of `tests/test_action_menu.gd`:

```gdscript
extends GutTest

var _menu: ActionMenu


func before_each() -> void:
	_menu = load("res://scenes/ui/ActionMenu.tscn").instantiate()
	add_child_autofree(_menu)


## n abilities; pp_costs/hp_costs index-aligned (missing = 0).
func _combatant(n: int, pp_costs: Array = [], hp_costs: Array = [], pp: int = 100) -> Combatant:
	var list: Array[Ability] = []
	for i in n:
		var ab := Ability.new()
		ab.ability_name = "Ability %d" % i
		ab.pp_cost = pp_costs[i] if i < pp_costs.size() else 0
		ab.hp_cost = hp_costs[i] if i < hp_costs.size() else 0
		list.append(ab)
	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.max_pp = 100
	d.verb_name = "Pressure"
	d.abilities = list
	var c := Combatant.from_definition(d)
	c.current_pp = pp
	return c


func _press(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	_menu._unhandled_input(ev)


func _open_list(c: Combatant) -> void:
	_menu.setup(c)
	_menu.show()
	_menu.navigate(1)
	_menu.confirm()


func test_top_level_reads_attack_and_the_verb() -> void:
	_menu.setup(_combatant(2))
	assert_eq(_menu._top_rows[ActionMenu.TOP_ATTACK].text, "Attack")
	assert_eq(_menu._top_rows[ActionMenu.TOP_VERB].text, "Pressure")
	assert_true(_menu._top_rows[ActionMenu.TOP_VERB].visible)


func test_no_abilities_hides_the_verb_row() -> void:
	_menu.setup(_combatant(0))
	assert_false(_menu._top_rows[ActionMenu.TOP_VERB].visible)
	_menu.navigate(1)
	assert_eq(_menu._top_idx, ActionMenu.TOP_ATTACK, "cursor cannot reach a hidden verb row")


func test_confirm_attack_emits_attack() -> void:
	_menu.setup(_combatant(2))
	watch_signals(_menu)
	_menu.confirm()
	assert_signal_emitted_with_parameters(_menu, "action_selected", ["attack"])
	assert_eq(_menu.selected_ability_index, -1)


func test_confirm_verb_opens_list_even_with_one_ability() -> void:
	var c := _combatant(1)
	watch_signals(_menu)
	_open_list(c)
	assert_signal_not_emitted(_menu, "action_selected")
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_true(_menu._ability_panel.visible)


func test_cost_column_text_and_colour() -> void:
	_open_list(_combatant(3, [4, 0, 0], [0, 12, 0]))
	assert_eq(_menu._list_costs[0].text, "4PP")
	assert_eq(_menu._list_costs[0].modulate, CostColors.PP)
	assert_eq(_menu._list_costs[1].text, "12HP")
	assert_eq(_menu._list_costs[1].modulate, CostColors.HP)
	assert_eq(_menu._list_costs[2].text, "", "a free ability shows no cost")


func test_six_abilities_scroll_and_all_are_selectable() -> void:
	_open_list(_combatant(6))
	assert_false(_menu._more_up.visible, "no ▲ at the top")
	assert_true(_menu._more_down.visible, "▼ while rows are hidden below")
	watch_signals(_menu)
	for i in 6:
		assert_eq(_menu.selected_ability_index, i)
		_menu.confirm()
		_menu.navigate(1)
	assert_signal_emit_count(_menu, "action_selected", 6)
	assert_eq(_menu.selected_ability_index, 5, "clamped at the last ability")
	assert_eq(_menu._list_names[ActionMenu.VISIBLE_ROWS - 1].text, "Ability 5",
		"the window scrolled so the cursor row is shown")
	assert_true(_menu._more_up.visible)
	assert_false(_menu._more_down.visible)


func test_no_markers_when_everything_fits() -> void:
	_open_list(_combatant(ActionMenu.VISIBLE_ROWS))
	assert_false(_menu._more_up.visible)
	assert_false(_menu._more_down.visible)


func test_unaffordable_row_greys_and_confirm_does_nothing() -> void:
	_open_list(_combatant(2, [50, 0], [], 10))
	assert_almost_eq(_menu._list_rows[0].modulate.a, ActionMenu.GREY_ALPHA, 0.001)
	assert_almost_eq(_menu._list_rows[1].modulate.a, 1.0, 0.001)
	watch_signals(_menu)
	_menu.confirm()
	assert_signal_not_emitted(_menu, "action_selected")


func test_cancel_in_list_returns_to_verb_row() -> void:
	_open_list(_combatant(3))
	_menu.navigate(2)
	_press("cancel")
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_VERB)
	assert_false(_menu._ability_panel.visible)


func test_cancel_on_top_level_does_nothing() -> void:
	_menu.setup(_combatant(2))
	_menu.show()
	_menu.navigate(1)
	_press("cancel")
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_VERB)
	assert_true(_menu.visible)


func test_input_ignored_while_paused() -> void:
	_open_list(_combatant(3))
	_menu._on_pause_toggled(true)
	_press("cancel")
	_press("move_down")
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_eq(_menu.selected_ability_index, 0)


func test_resume_keeps_list_position_and_rechecks_cost() -> void:
	var c := _combatant(5, [0, 0, 0, 0, 30])
	_open_list(c)
	_menu.navigate(4)
	_menu.hide()
	c.current_pp = 0
	_menu.resume()
	_menu.show()
	assert_eq(_menu._level, ActionMenu.Level.LIST)
	assert_eq(_menu.selected_ability_index, 4)
	assert_false(_menu._affordable[4], "affordability is recomputed on resume")


func test_setup_resets_to_attack() -> void:
	var c := _combatant(3)
	_open_list(c)
	_menu.navigate(2)
	_menu.setup(c)
	assert_eq(_menu._level, ActionMenu.Level.TOP)
	assert_eq(_menu._top_idx, ActionMenu.TOP_ATTACK)
	assert_false(_menu._ability_panel.visible)
```

**Step 2:** `-gtest=res://tests/test_action_menu.gd` → FAIL.

**Step 3a: Scene.** Edit `scenes/ui/ActionMenu.tscn`:
- Delete `Row2`, `Row3` and `Row4`. Keep `Row0` (`text = "Attack"`) and `Row1` (verb, text set at runtime).
- Add after `VBoxContainer`, so it draws above the top panel:
```
[node name="AbilityPanel" type="Panel" parent="."]
visible = false
layout_mode = 0
offset_right = 200.0
offset_bottom = 40.0

[node name="List" type="VBoxContainer" parent="AbilityPanel"]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
offset_left = 16.0
offset_top = 6.0
offset_right = -14.0
offset_bottom = -6.0
theme_override_constants/separation = 0

[node name="MoreUp" type="Label" parent="AbilityPanel"]
visible = false
layout_mode = 0
offset_left = 190.0
offset_top = 2.0
text = "▲"

[node name="MoreDown" type="Label" parent="AbilityPanel"]
visible = false
layout_mode = 0
offset_left = 190.0
offset_top = 30.0
text = "▼"
```
`AbilityPanel` inherits the theme from the root and is 200 px wide, versus the top panel's 120 px (37.5% of 320). It covers the party HP window while open, which the PRD settled as deliberate.

**Step 3b: Script.** Replace `scripts/ui/action_menu.gd`:

```gdscript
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
```
Notes:
- The old `_notification(VISIBILITY_CHANGED)` cursor reset is removed on purpose. It would undo `resume()`. `setup()` now does the reset.
- `_navigate`/`_confirm_selection` become public `navigate`/`confirm`, matching `ArenaScenarioMenu`. `grep -rn "_confirm_selection\|_navigate(" scripts tests` must find no ActionMenu callers.
- A Q press on the top level is still marked handled. Nothing else in the battle listens for `cancel` during AWAITING_INPUT.

**Step 4:** `-gtest=res://tests/test_action_menu.gd` → PASS.
**Step 5: Refactor checkpoint:** does it break with 0 abilities, exactly `VISIBLE_ROWS`, or `VISIBLE_ROWS + 1`? The tests cover 0, 1, 4 and 6.
**Step 6:**
```bash
git add scenes/ui/ActionMenu.tscn scripts/ui/action_menu.gd tests/test_action_menu.gd
git commit -m "feat(ui): two-level battle menu with scrolling ability list (#191)"
```

### Task 4: Port `BattleScene` tests to the new menu model

**Files:**
- Modify: `tests/test_battle_scene.gd` (~L1030, ~L1093–1115, ~L1166–1184)

**Depends on:** Task 3
**Parallelizable with:** none — it needs Task 3's fields, and Task 5 edits the same test file.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development

**Step 1:** Add a helper near the top of `tests/test_battle_scene.gd`:
```gdscript
## Put the action menu's cursor on abilities[index] in the open list.
func _pick_ability(scene: BattleScene, index: int) -> void:
	var m: ActionMenu = scene._action_menu
	m.navigate(1)
	m.confirm()
	m.navigate(index)
```
Mechanical replacements:
- `_scene._action_menu._selected_idx = 2  # row 2 = abilities[1]` → `_pick_ability(_scene, 1)`
- `_scene._action_menu._selected_idx = 3   # row 3 = …` → `_pick_ability(_scene, 2)`
- `s._action_menu._selected_idx = 1` (both) → `_pick_ability(s, 0)`
- `_row_affordable[3]` → `_affordable[2]`; `_row_affordable[1]` → `_affordable[0]`
- `_rows[3].modulate.a` → `_list_rows[2].modulate.a`; `_rows[1].modulate.a` → `_list_rows[0].modulate.a`
- In the two cost-failure tests, add after `assert_true(... visible ...)`:
  `assert_eq(_scene._action_menu._level, ActionMenu.Level.LIST, "back in the list on the failed ability")` (use `s.` in the switch test).

**Step 2:** `-gtest=res://tests/test_battle_scene.gd` → FAIL. `_return_to_action_menu` still calls `setup()`, so `_level` is TOP.

**Step 3:** `battle_scene.gd` `_return_to_action_menu()`: replace `_action_menu.setup(_active)` with `_action_menu.resume()`. Change its leading comment to say the picker resumes in place with affordability recomputed.

**Step 4:** same command → PASS.
**Step 5:** `grep -rn "_selected_idx\|_row_affordable\|_rows\[" tests/test_battle_scene.gd` → no hits.
**Step 6:**
```bash
git add tests/test_battle_scene.gd scripts/battle/battle_scene.gd
git commit -m "refactor(battle): cost failure resumes the ability list (#191)"
```

#### Parallel Execution Groups — Smoketest Checkpoint 2

| Group | Tasks | Notes |
|-------|-------|-------|
| A (sequential) | Task 3 | Defines `Level`, `_affordable`, `_list_rows`, `resume()` |
| B (sequential) | Task 4 | Depends on Task 3's symbols |

### Smoketest Checkpoint 2 — the menu

1. `git fetch origin && git merge origin/master`
2. `make test` → green.
3. Launch with `run` and start a battle (Arena F11 or a story fight).
4. Check with the user (AC1, AC2, AC3, AC5, AC8): the top level shows `Attack` / `Pressure` for Reid and the matching verb for each other character. The list opens over the party HP window, HP costs are right-aligned in white, PP costs are purple, and free abilities show no cost. A 5+ ability fixture or arena entry shows ▲/▼. Q returns to the verb row. The next turn opens on Attack. The ▶ cursor sits on the right row in both panels.

---

## Batch 3 — Back out of targeting, death mid-input

### Task 5: `cancel` during enemy/ally targeting (R11)

**Files:**
- Modify: `scripts/battle/battle_scene.gd` (`_unhandled_input` L336–368; new `cancel_targeting()`)
- Test: `tests/test_battle_scene.gd`

**Depends on:** Task 4
**Parallelizable with:** none — same files as Task 4 and Task 6.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, input-systems

**Step 1: Failing tests** (append):
```gdscript
func _press_scene(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	_scene._unhandled_input(ev)


func test_cancel_attack_targeting_returns_to_attack() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	_scene._action_menu.confirm()              # Attack
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ENEMY)
	_press_scene("cancel")
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT)
	assert_eq(_scene._active, reid)
	assert_eq(reid.atb, Combatant.ATB_MAX, "the turn is not used")
	assert_true(_scene._action_menu.visible)
	assert_eq(_scene._action_menu._level, ActionMenu.Level.TOP)
	assert_eq(_scene._action_menu._top_idx, ActionMenu.TOP_ATTACK)
	assert_true(_scene._target_cursors.is_empty(), "the target cursor is cleared")


func test_cancel_ability_targeting_returns_to_same_ability_without_paying() -> void:
	var reid: Combatant = _scene.party[0]
	reid.current_hp = 50
	_scene._begin_player_turn(reid)
	_pick_ability(_scene, 2)                     # Heavy Blow (HP cost)
	_scene._action_menu.confirm()
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ENEMY)
	var hp: int = reid.current_hp
	var pp: int = reid.current_pp
	_press_scene("cancel")
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT)
	assert_eq(_scene._action_menu._level, ActionMenu.Level.LIST)
	assert_eq(_scene._action_menu.selected_ability_index, 2)
	assert_eq(reid.current_hp, hp)
	assert_eq(reid.current_pp, pp)
	assert_null(_scene._selected_ability)


func test_cancel_ally_targeting_returns_to_the_list() -> void:
	var s := _make_scene_with_self_buffer()   # use an existing ally-target fixture; swap if it is SELF-only
	var caster: Combatant = s.party[0]
	s._begin_player_turn(caster)
	_pick_ability(s, 0)
	s._action_menu.confirm()
	if s._state != s.BattleState.SELECTING_ALLY:
		pending("fixture has no ally-targeted ability; add one in this test")
		return
	var ev := InputEventAction.new()
	ev.action = "cancel"
	ev.pressed = true
	s._unhandled_input(ev)
	assert_eq(s._state, s.BattleState.AWAITING_INPUT)
	assert_eq(s._action_menu._level, ActionMenu.Level.LIST)


func test_cancel_ignored_while_paused_in_targeting() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._action_menu.confirm()
	_scene._toggle_pause()
	_press_scene("cancel")
	assert_eq(_scene._state, _scene.BattleState.PAUSED)
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ENEMY, "still targeting after unpause")
```
> Executor: before writing the ally test, check the fixtures at L945/L1064/L1119 for an ally-targeted ability (`targets_party_side()` true, not SELF). If none exists, build one inline (an `Ability` with `target_mode = Ability.TargetMode.ONE_ALLY` on a `CharacterDefinition`) instead of using `pending`. A `pending` must not ship.

**Step 2:** `-gtest=res://tests/test_battle_scene.gd` → FAIL.

**Step 3:**
In `_unhandled_input`, add a branch to both the `SELECTING_ALLY` and `SELECTING_ENEMY` blocks, before `interact`:
```gdscript
		elif event.is_action_pressed("cancel"):
			cancel_targeting()
			get_viewport().set_input_as_handled()
```
New method next to `_return_to_action_menu`:
```gdscript
## Q while choosing a target: drop the pending action and reopen the menu where
## it came from. No cost is paid and the turn stays with the player.
func cancel_targeting() -> void:
	if _state != BattleState.SELECTING_ENEMY and _state != BattleState.SELECTING_ALLY:
		return
	_close_target_selection()
	_pending_action = ""
	_state = BattleState.AWAITING_INPUT
	_action_menu.resume()
	_action_menu.show()


## Clears every target highlight, single or group, on both sides.
func _close_target_selection() -> void:
	if _target_all:
		enemy_group_target_changed.emit(false)
		party_group_target_changed.emit(false)
	_target_all = false
	_selected_ability = null
	_clear_target_cursors()
```
Then have `_return_to_action_menu()` use `_close_target_selection()` in place of its first three lines (`_target_all = false`, `_selected_ability = null`, `_clear_target_cursors()`).

**Step 4:** same command → PASS.
**Step 5:** Check that the group highlight actually clears. `_on_enemy_group_cursor(false)` / `_on_party_group_cursor(false)` must call `_clear_target_cursors()` or something equivalent; read them and confirm.
**Step 6:**
```bash
git add scripts/battle/battle_scene.gd tests/test_battle_scene.gd
git commit -m "feat(battle): Q backs out of targeting without spending the turn (#191)"
```

### Task 6: Acting character dies while the list or target cursor is open (AC13)

**Files:**
- Modify: `scripts/battle/battle_scene.gd` (`_process`, the `_active.is_dead()` branch ~L322)
- Test: `tests/test_battle_scene.gd`

**Depends on:** Task 5 (`_close_target_selection`)
**Parallelizable with:** none — same files as Task 5.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development

**Step 1: Failing tests**
```gdscript
func _kill_active_by_enemy(scene: BattleScene) -> void:
	var shade: Combatant = scene.enemies[0]
	scene._active.current_hp = 0           # the enemy's free action lands as a kill
	shade.atb = Combatant.ATB_MAX
	scene._process(0.0)


func test_death_with_list_open_closes_menu_and_ends_turn() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_pick_ability(_scene, 0)
	_kill_active_by_enemy(_scene)
	assert_false(_scene._action_menu.visible)
	assert_null(_scene._active)
	assert_ne(_scene._state, _scene.BattleState.AWAITING_INPUT)


func test_death_while_targeting_clears_the_cursor() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._action_menu.confirm()              # Attack → SELECTING_ENEMY
	_kill_active_by_enemy(_scene)
	assert_true(_scene._target_cursors.is_empty())
	assert_null(_scene._active)
	assert_ne(_scene._state, _scene.BattleState.SELECTING_ENEMY)
```
> Executor: if the default scene has more than one party member alive, `_check_win_loss` won't end the battle, so the `_state` assertions hold. If it ends the battle (`ENDED`), they still hold. Don't loosen them further.

**Step 2:** run → FAIL (menu still visible, cursor still present).

**Step 3:** in `_process`:
```gdscript
				if _active != null and _active.is_dead():
					_action_menu.hide()
					_close_target_selection()
					_end_turn()
```
**Step 4:** run → PASS.
**Step 5:** Are there other paths that end a player turn while the UI is open? `_on_battle_ended` already hides the menu. Confirm that it also clears target cursors on victory or defeat mid-targeting; if not, add `_clear_target_cursors()` there in this task.
**Step 6:**
```bash
git add scripts/battle/battle_scene.gd tests/test_battle_scene.gd
git commit -m "fix(battle): close the menu and target cursor when the actor dies mid-input (#191)"
```

#### Parallel Execution Groups — Smoketest Checkpoint 3

| Group | Tasks | Notes |
|-------|-------|-------|
| A (sequential) | Task 5 | Adds `cancel_targeting`, `_close_target_selection` |
| B (sequential) | Task 6 | Uses `_close_target_selection`; same files |

### Smoketest Checkpoint 3 — full AC11 run

1. `git fetch origin && git merge origin/master`
2. `make test` → green, no `SCRIPT ERROR` / `ERROR:` lines, script count matches.
3. Launch with `run`, start a battle as Reid.
4. Check with the user (AC6, AC7, AC9, AC11, AC13): open Pressure and scroll. Pick Heavy Blow and press Q in targeting: you're back on Heavy Blow and HP is unchanged. Pick Attack and press Q: you're back on Attack. Pause (pause key) and press Q: nothing happens. Unpause and act normally. If possible, let an enemy kill the menu-holder (arena low-HP scenario): no menu or cursor is left on screen.

---

## Plan self-review

| # | Check | Result |
|---|---|---|
| 1 | No hardcoded values | `VISIBLE_ROWS`, `ROW_HEIGHT`, `TOP_*`, `CostColors.*`, `GREY_ALPHA` are named. The panel geometry lives in `.tscn`, as the existing panel's does |
| 2 | Test criteria | Every task has a command and an expected result. Smoketests list their AC ids |
| 3 | Parallel annotations | Every `none` has a reason |
| 4 | Groups tables | Present before all 3 checkpoints |
| 5 | No design narrative | Rationale stays in #191 |
| 6 | Skills | Declared per task from the Skill Map |
