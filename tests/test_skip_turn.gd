extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

var _scene: Node2D
var _hud: Control


func before_each() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	for path in ["res://characters/reid.tres", "res://characters/iris.tres"]:
		var c: Combatant = Combatant.from_definition(load(path))
		PartyManager.add_member(c)
	_scene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(_scene)
	_hud = _scene.get_node("UI/HUD")


func test_cursor_hidden_at_start() -> void:
	for i in range(_scene.party.size()):
		var panel: Control = _hud._panels[i]
		var cursor: Label = panel.get_node("CursorLabel")
		assert_eq(cursor.modulate.a, 0.0, "cursor must be transparent at battle start")


func test_cursor_visible_on_player_turn_started() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	await get_tree().process_frame
	var panel: Control = _hud._panels[0]
	var cursor: Label = panel.get_node("CursorLabel")
	assert_eq(cursor.modulate.a, 1.0, "cursor must be opaque during AWAITING_INPUT")


func test_cursor_hidden_on_player_turn_ended() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	await get_tree().process_frame
	_scene.player_turn_ended.emit()
	await get_tree().process_frame
	var panel: Control = _hud._panels[0]
	var cursor: Label = panel.get_node("CursorLabel")
	assert_eq(cursor.modulate.a, 0.0, "cursor must be transparent after turn ends")


func test_cursor_hidden_on_skip() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	await get_tree().process_frame
	_scene.skip_turn()
	await get_tree().process_frame
	var panel: Control = _hud._panels[0]
	var cursor: Label = panel.get_node("CursorLabel")
	assert_eq(cursor.modulate.a, 0.0, "cursor must be transparent after skip")


func test_only_active_combatant_cursor_visible() -> void:
	var iris: Combatant = _scene.party[1]
	_scene._begin_player_turn(iris)
	await get_tree().process_frame
	var reid_panel: Control = _hud._panels[0]
	var iris_panel: Control = _hud._panels[1]
	assert_eq(reid_panel.get_node("CursorLabel").modulate.a, 0.0, "Reid cursor must be transparent")
	assert_eq(iris_panel.get_node("CursorLabel").modulate.a, 1.0, "Iris cursor must be opaque")


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()


func after_all() -> void:
	PartyManager.restore_state(_party_state)
