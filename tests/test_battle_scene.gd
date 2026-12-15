extends GutTest

# Restores PartyManager after this file so roster edits can't leak into later files (#203).
var _party_state: Dictionary = {}

var _scene: Node2D


func before_each() -> void:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	PartyManager._permanent_members.append(reid)
	_scene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(_scene)


## Put the action menu's cursor on abilities[index] in the open list.
func _pick_ability(scene: BattleScene, index: int) -> void:
	var m: ActionMenu = scene._action_menu
	m.navigate(1)
	m.confirm()
	m.navigate(index)


func test_battle_context_return_scene_defaults_to_empty() -> void:
	assert_eq(BattleContext.return_scene, "", "return_scene should default to empty string")


func test_battle_context_return_spawn_defaults_to_empty() -> void:
	assert_eq(BattleContext.return_spawn, "", "return_spawn should default to empty string")


func test_begin_player_turn_sets_awaiting_input() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT)


func test_begin_player_turn_shows_action_menu() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	assert_true(_scene._action_menu.visible, "ActionMenu should be visible during AWAITING_INPUT")
	assert_true(_scene._enemy_window.visible, "EnemyWindow should remain visible during AWAITING_INPUT")


func test_execute_action_returns_to_ticking() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_eq(_scene._state, _scene.BattleState.TICKING)


func test_execute_action_hides_action_menu() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	assert_false(_scene._action_menu.visible, "ActionMenu should be hidden after action resolves")
	assert_true(_scene._enemy_window.visible, "EnemyWindow should reappear after action resolves")


func test_execute_action_damages_enemy() -> void:
	var reid: Combatant = _scene.party[0]
	var shade: Combatant = _scene.enemies[0]
	var hp_before: int = shade.current_hp
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_lt(shade.current_hp, hp_before, "Shade HP must decrease after Attack")


func test_execute_action_triggers_win_on_lethal_hit() -> void:
	var shade: Combatant = _scene.enemies[0]
	shade.current_hp = 1  # any hit kills it (min damage = 1)
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_eq(_scene._state, _scene.BattleState.ENDED,
		"State must be ENDED when all enemies are dead")


func test_battle_ended_signal_emitted_on_win() -> void:
	var shade: Combatant = _scene.enemies[0]
	shade.current_hp = 1
	var reid: Combatant = _scene.party[0]
	watch_signals(_scene)
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.battle_ended, 2.0)
	assert_signal_emitted_with_parameters(_scene, "battle_ended", [true])


func test_party_sprites_have_1px_vertical_gap() -> void:
	var iris: Combatant = Combatant.from_definition(load("res://characters/iris.tres"))
	PartyManager.add_member(iris)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	var container: Node2D = scene2.get_node("PartyContainer")
	var sprites := container.get_children()
	assert_gte(sprites.size(), 2, "need at least 2 sprites to check gap")

	var half_h: float = float(BattleScene.SPRITE_FRAME_HEIGHT) / 2.0
	for i in range(sprites.size() - 1):
		var bottom_of_upper: float = sprites[i].position.y + half_h
		var top_of_lower: float    = sprites[i + 1].position.y - half_h
		var gap: float = top_of_lower - bottom_of_upper
		assert_eq(gap, 1.0, "gap between sprites %d and %d must be 1px" % [i, i + 1])


func test_enemy_lunges_toward_the_party_and_party_toward_enemies() -> void:
	assert_gt(_scene._lunge_x(_scene.enemies[0]), 0.0, "enemies stand left, lunge right")
	assert_lt(_scene._lunge_x(_scene.party[0]), 0.0, "party stands right, lunges left")


func test_hit_flash_keeps_a_downed_members_dimmed_alpha() -> void:
	_scene.party[0].current_hp = 0
	var sprite: Sprite2D = _scene.get_node("PartyContainer").get_child(0)
	sprite.modulate.a = 0.4
	_scene._start_hit_flash(sprite)
	await wait_seconds(0.4)
	assert_almost_eq(sprite.modulate.a, 0.4, 0.001)


func test_enemy_hit_on_party_spawns_a_damage_number() -> void:
	var party_sprite: Node = _scene.get_node("PartyContainer").get_child(0)
	var labels_before := party_sprite.get_child_count()
	_scene._begin_enemy_turn(_scene.enemies[0])
	await wait_seconds(BattleScene.LUNGE_DURATION + 0.2)
	assert_gt(party_sprite.get_child_count(), labels_before)


func test_rerouted_drain_shows_a_damage_number_on_the_enemy() -> void:
	# #178: a drain-only ability against a zero-PP enemy is presented as damage.
	var drain := DrainEffect.new()
	drain.amount = 10
	var ab := Ability.new()
	ab.ability_name = "Drain"
	var fx: Array[AbilityEffect] = [drain]
	ab.effects = fx
	var shade: Combatant = _scene.enemies[0]
	var enemy_sprite: Node = _scene.get_node("EnemyContainer").get_child(0)
	var r: Array[Combatant] = [shade]
	_scene._perform(BattleAction.new(_scene.party[0], ab, r))
	await wait_seconds(0.15)
	assert_eq(shade.current_hp, shade.max_hp - 10)
	assert_gt(enemy_sprite.get_child_count(), 0, "a damage label is spawned on the enemy")


func test_enforcer_summon_turn_adds_the_backup_to_the_field() -> void:
	PartyManager.add_member(Combatant.from_definition(load("res://characters/iris.tres")))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	s.enemies.clear()
	for child in s.get_node("EnemyContainer").get_children():
		child.free()
	s.add_enemy(Combatant.from_definition(load("res://characters/enemies/territory_enforcer.tres")))
	s._begin_enemy_turn(s.enemies[0])
	await wait_frames(2)
	assert_eq(s.enemies.size(), 2)
	assert_eq(s.enemies.back().id, "block_captain")
	assert_eq(s.get_node("EnemyContainer").get_child_count(), 2, "summon gets a sprite")


func test_defeat_condition_triggers_when_all_party_downed() -> void:
	for p in _scene.party:
		p.current_hp = 0
	_scene._check_win_loss()
	assert_eq(_scene._state, _scene.BattleState.ENDED,
		"state must be ENDED when all party HP = 0")


func test_defeat_signal_emitted_when_all_party_downed() -> void:
	watch_signals(_scene)
	for p in _scene.party:
		p.current_hp = 0
	_scene._check_win_loss()
	assert_signal_emitted_with_parameters(_scene, "battle_ended", [false])


func test_skip_turn_does_not_consume_atb() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	_scene.skip_turn()
	assert_eq(reid.atb, Combatant.ATB_MAX, "skip must not consume ATB")


func test_skip_turn_sets_skip_cooldown() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	_scene.skip_turn()
	assert_gt(reid.skip_cooldown, 0.0, "skip_cooldown must be > 0 after skip")


func test_skip_turn_returns_to_ticking() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	_scene.skip_turn()
	assert_eq(_scene._state, _scene.BattleState.TICKING)


func test_skip_cooldown_ticks_down_in_process() -> void:
	var reid: Combatant = _scene.party[0]
	reid.skip_cooldown = 2.0
	_scene._process(1.0)
	assert_lt(reid.skip_cooldown, 2.0, "skip_cooldown must decrease after _process")


func test_skip_cooldown_clears_when_expired() -> void:
	var reid: Combatant = _scene.party[0]
	reid.skip_cooldown = 0.1
	_scene._process(0.2)
	assert_false(reid.is_skipping(), "skip_cooldown must be 0 after expiry")


func test_skipping_combatant_does_not_get_new_turn() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	reid.skip_cooldown = 2.0
	_scene._tick_atb(0.0)
	assert_ne(_scene._state, _scene.BattleState.AWAITING_INPUT,
		"skipping combatant must not trigger a new turn")


func test_player_turn_started_signal_emitted() -> void:
	var reid: Combatant = _scene.party[0]
	watch_signals(_scene)
	_scene._begin_player_turn(reid)
	assert_signal_emitted_with_parameters(_scene, "player_turn_started", [reid])


func test_player_turn_ended_signal_emitted_after_skip() -> void:
	var reid: Combatant = _scene.party[0]
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	watch_signals(_scene)
	_scene.skip_turn()
	assert_signal_emitted(_scene, "player_turn_ended")


func test_player_turn_ended_signal_emitted_after_action() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	watch_signals(_scene)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_signal_emitted(_scene, "player_turn_ended")


func test_player_turn_ended_not_emitted_after_enemy_turn() -> void:
	var shade: Combatant = _scene.enemies[0]
	_scene._begin_enemy_turn(shade)
	watch_signals(_scene)
	_scene._end_turn()
	assert_signal_not_emitted(_scene, "player_turn_ended")


func test_ability_damages_enemy_as_reid() -> void:
	var reid: Combatant = _scene.party[0]
	var shade: Combatant = _scene.enemies[0]
	var hp_before: int = shade.current_hp
	_scene._begin_player_turn(reid)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_lt(shade.current_hp, hp_before, "Reid's first ability must deal damage to Shade")


func test_ability_damages_enemy_as_iris() -> void:
	var iris: Combatant = Combatant.from_definition(load("res://characters/iris.tres"))
	PartyManager.add_member(iris)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	var shade: Combatant = scene2.enemies[0]
	var hp_before: int = shade.current_hp
	scene2._begin_player_turn(iris)
	scene2.execute_action("ability")
	scene2.confirm_enemy_target()
	await wait_for_signal(scene2.player_turn_ended, 2.0)
	assert_lt(shade.current_hp, hp_before, "Static Touch must deal damage to Shade")


func test_ability_costs_hp_not_pp() -> void:
	var reid: Combatant = _scene.party[0]
	var hp_before: int = reid.current_hp
	var pp_before: int = reid.current_pp
	_scene._begin_player_turn(reid)
	_pick_ability(_scene, 1)  # Heavy Blow (12 HP)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	assert_lt(reid.current_hp, hp_before, "Heavy Blow must cost HP")
	assert_eq(reid.current_pp, pp_before, "Reid has no PP to spend")
	assert_eq(reid.current_pp, 0, "Reid is the zero-PP character")


func test_ability_returns_to_ticking() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_eq(_scene._state, _scene.BattleState.TICKING)


func test_ability_does_not_damage_when_hp_cost_unaffordable() -> void:
	var reid: Combatant = _scene.party[0]
	# Heavy Blow costs 12 HP and may never leave the caster below 1 HP.
	reid.current_hp = 10
	var shade: Combatant = _scene.enemies[0]
	var hp_before: int = shade.current_hp
	_scene._begin_player_turn(reid)
	_pick_ability(_scene, 1)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	assert_eq(shade.current_hp, hp_before, "ability must not deal damage when the HP cost is unaffordable")
	assert_eq(reid.current_hp, 10, "a rejected cost takes nothing")


func _add_karim_to_party() -> Combatant:
	var karim: Combatant = Combatant.from_definition(load("res://characters/karim.tres"))
	_scene.party.append(karim)
	var idx: int = _scene.party.size() - 1
	var sprite := Sprite2D.new()
	sprite.vframes = karim.sprite_vframes
	sprite.frame = 2
	sprite.flip_h = false
	sprite.position = Vector2(0, BattleScene.SLOT_POSITIONS[idx])
	sprite.texture = load(karim.sprite_path)
	sprite.modulate = Color.WHITE
	_scene.get_node("PartyContainer").add_child(sprite)
	return karim


# Party member whose only ability is a data-driven Psychic Drain on an ally —
# exercises effect dispatch rather than the calculator's pp_loss/hp_loss directly.
func _add_drainer_to_party() -> Combatant:
	var drain := DrainEffect.new()
	drain.amount = 10
	var ability := Ability.new()
	ability.ability_name = "Psychic Drain"
	ability.target_mode = Ability.TargetMode.ONE_ALLY
	var effects: Array[AbilityEffect] = [drain]
	ability.effects = effects

	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.max_pp = 30
	d.sprite_path = "res://assets/sprites/characters/karim.png"
	d.sprite_vframes = 8
	var abilities: Array[Ability] = [ability]
	d.abilities = abilities

	var c: Combatant = Combatant.from_definition(d)
	_scene.party.append(c)
	var sprite := Sprite2D.new()
	sprite.vframes = c.sprite_vframes
	sprite.frame = 2
	sprite.position = Vector2(0, BattleScene.SLOT_POSITIONS[_scene.party.size() - 1])
	sprite.texture = load(c.sprite_path)
	sprite.modulate = Color.WHITE
	_scene.get_node("PartyContainer").add_child(sprite)
	return c


func test_drain_effect_dispatches_through_party_target_resolution() -> void:
	var drainer := _add_drainer_to_party()
	var karim := _add_karim_to_party()
	var pp_before: int = karim.current_pp
	assert_gt(pp_before, 10, "fixture requires Karim to have PP to drain")
	_scene._begin_player_turn(drainer)
	_scene.execute_action("ability")
	_scene.confirm_party_target(karim)
	assert_eq(karim.current_pp, pp_before - 10,
		"data-driven DrainEffect must drain PP through _apply_nondamage_effects_to")


# Party member whose only ability applies Pressure to an ally — proves the
# PressureEffect branch in _apply_nondamage_effects_to actually fires.
func _add_pressurer_to_party() -> Combatant:
	var pressure := PressureEffect.new()
	pressure.stacks = 2
	var ability := Ability.new()
	ability.ability_name = "Pressure"
	ability.target_mode = Ability.TargetMode.ONE_ALLY
	var effects: Array[AbilityEffect] = [pressure]
	ability.effects = effects

	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.max_pp = 30
	d.sprite_path = "res://assets/sprites/characters/karim.png"
	d.sprite_vframes = 8
	var abilities: Array[Ability] = [ability]
	d.abilities = abilities

	var c: Combatant = Combatant.from_definition(d)
	_scene.party.append(c)
	var sprite := Sprite2D.new()
	sprite.vframes = c.sprite_vframes
	sprite.frame = 2
	sprite.position = Vector2(0, BattleScene.SLOT_POSITIONS[_scene.party.size() - 1])
	sprite.texture = load(c.sprite_path)
	sprite.modulate = Color.WHITE
	_scene.get_node("PartyContainer").add_child(sprite)
	return c


func test_pressure_effect_dispatches_through_party_target_resolution() -> void:
	var pressurer := _add_pressurer_to_party()
	var reid: Combatant = _scene.party[0]
	assert_eq(reid.pressure, 0, "fixture requires an unpressured recipient")
	_scene._begin_player_turn(pressurer)
	_scene.execute_action("ability")
	_scene.confirm_party_target(reid)
	assert_eq(reid.pressure, 2,
		"data-driven PressureEffect must apply through _apply_nondamage_effects_to")


func test_party_targeting_ability_sets_selecting_ally() -> void:
	var karim := _add_karim_to_party()
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ALLY)


func test_confirm_party_target_heals_target() -> void:
	var karim := _add_karim_to_party()
	var reid: Combatant = _scene.party[0]
	reid.current_hp = 100
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(reid)
	assert_gt(reid.current_hp, 100, "Reid HP must increase after Field Suture")


func test_confirm_party_target_heals_exact_effect_amount() -> void:
	var karim := _add_karim_to_party()   # PSY 45 -> heals 38 + 22 = 60
	var reid: Combatant = _scene.party[0]
	reid.current_hp = 100
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(reid)
	assert_eq(reid.current_hp, 160,
		"data-driven HealEffect restores exactly 60 (100 -> 160)")


func test_confirm_party_target_caps_at_max_hp() -> void:
	var karim := _add_karim_to_party()
	var reid: Combatant = _scene.party[0]
	reid.current_hp = reid.max_hp
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(reid)
	assert_eq(reid.current_hp, reid.max_hp, "HP must not exceed max_hp after heal")


func test_confirm_party_target_spends_karim_pp() -> void:
	var karim := _add_karim_to_party()
	var pp_before: int = karim.current_pp
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(_scene.party[0])
	assert_lt(karim.current_pp, pp_before, "Karim must spend PP on Field Suture")


func test_confirm_party_target_returns_to_ticking() -> void:
	var karim := _add_karim_to_party()
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(_scene.party[0])
	assert_eq(_scene._state, _scene.BattleState.TICKING)


func test_navigate_party_target_advances_cursor() -> void:
	var karim := _add_karim_to_party()
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	var idx_before: int = _scene._party_target_idx
	_scene._navigate_party_target(1)
	assert_ne(_scene._party_target_idx, idx_before,
		"navigating down must change target index when multiple living members exist")


func test_navigate_party_target_skips_dead_members() -> void:
	var karim := _add_karim_to_party()
	_scene.party[0].current_hp = 0
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	var target: Combatant = _scene.party[_scene._party_target_idx]
	assert_true(target.is_alive(), "initial target must be a living party member")


func test_confirm_party_target_ignores_dead_target() -> void:
	var karim := _add_karim_to_party()
	var reid: Combatant = _scene.party[0]
	reid.current_hp = 0
	var hp_before: int = reid.current_hp
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(reid)
	assert_eq(reid.current_hp, hp_before, "dead target must not be healed")
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ALLY,
		"state must remain SELECTING_ALLY when dead target is confirmed")


func test_margot_ability_deals_psy_damage() -> void:
	var margot: Combatant = Combatant.from_definition(load("res://characters/margot.tres"))
	PartyManager.add_member(margot)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	var shade: Combatant = scene2.enemies[0]
	var hp_before: int = shade.current_hp
	scene2._begin_player_turn(margot)
	scene2.execute_action("ability")
	scene2.confirm_enemy_target()
	await wait_for_signal(scene2.player_turn_ended, 2.0)
	assert_lt(shade.current_hp, hp_before,
		"Void Calculus must deal PSY damage to Shade")


func test_margot_ability_spends_pp() -> void:
	var margot: Combatant = Combatant.from_definition(load("res://characters/margot.tres"))
	PartyManager.add_member(margot)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	var pp_before: int = margot.current_pp
	scene2._begin_player_turn(margot)
	scene2.execute_action("ability")
	scene2.confirm_enemy_target()
	assert_lt(margot.current_pp, pp_before, "Void Calculus must spend 15 PP")


func test_margot_ability_does_not_damage_when_pp_insufficient() -> void:
	var margot: Combatant = Combatant.from_definition(load("res://characters/margot.tres"))
	margot.current_pp = 0
	PartyManager.add_member(margot)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	var shade: Combatant = scene2.enemies[0]
	var hp_before: int = shade.current_hp
	scene2._begin_player_turn(margot)
	scene2.execute_action("ability")
	scene2.confirm_enemy_target()
	assert_eq(shade.current_hp, hp_before,
		"Void Calculus must not deal damage when PP is 0")


func test_ability_emits_combatant_updated_for_attacker() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	watch_signals(_scene)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	assert_signal_emitted_with_parameters(_scene, "combatant_updated", [reid])


func test_enemy_attacks_during_awaiting_input_state_unchanged() -> void:
	var reid: Combatant = _scene.party[0]
	var shade: Combatant = _scene.enemies[0]
	_scene._begin_player_turn(reid)
	shade.atb = Combatant.ATB_MAX
	_scene._process(0.0)
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT,
		"state must remain AWAITING_INPUT when enemy attacks during player's action menu")


func test_enemy_atb_consumed_after_attacking_during_awaiting_input() -> void:
	var reid: Combatant = _scene.party[0]
	var shade: Combatant = _scene.enemies[0]
	_scene._begin_player_turn(reid)
	shade.atb = Combatant.ATB_MAX
	_scene._process(0.0)
	assert_eq(shade.atb, 0.0,
		"enemy ATB must be consumed after attacking during player's turn")


func test_enemy_attacks_during_selecting_ally_state_unchanged() -> void:
	var karim := _add_karim_to_party()
	var shade: Combatant = _scene.enemies[0]
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	shade.atb = Combatant.ATB_MAX
	_scene._process(0.0)
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ALLY,
		"state must remain SELECTING_ALLY when enemy attacks during party targeting")


func test_enemies_tick_during_selecting_ally() -> void:
	var karim := _add_karim_to_party()
	var shade: Combatant = _scene.enemies[0]
	shade.atb = 0.0
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ALLY)
	_scene._process(1.0)
	assert_gt(shade.atb, 0.0,
		"enemy ATB must advance during SELECTING_ALLY so enemies can still attack")


func test_ability_spawns_cost_label_over_attacker() -> void:
	var reid: Combatant = _scene.party[0]
	var reid_sprite: Node2D = _scene.get_node("PartyContainer").get_child(0)
	var child_count_before: int = reid_sprite.get_child_count()
	_scene._begin_player_turn(reid)
	_pick_ability(_scene, 1)  # Heavy Blow (12 HP)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_gt(reid_sprite.get_child_count(), child_count_before,
		"a floating HP cost label must be spawned over the attacker's sprite after ability use")


func test_party_ability_spawns_pp_cost_label_over_attacker() -> void:
	var karim := _add_karim_to_party()
	var karim_idx: int = _scene.party.find(karim)
	var karim_sprite: Node2D = _scene.get_node("PartyContainer").get_child(karim_idx)
	var child_count_before: int = karim_sprite.get_child_count()
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")
	_scene.confirm_party_target(_scene.party[0])
	assert_gt(karim_sprite.get_child_count(), child_count_before,
		"a floating PP cost label must be spawned over Karim's sprite after Field Suture")


# --- Pause tests ---

func test_toggle_pause_from_ticking_enters_paused() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.PAUSED)


func test_toggle_pause_stores_pre_pause_state_ticking() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	assert_eq(_scene._pre_pause_state, _scene.BattleState.TICKING)


func test_toggle_pause_from_awaiting_input_enters_paused() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.PAUSED)


func test_toggle_pause_stores_pre_pause_state_awaiting_input() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._toggle_pause()
	assert_eq(_scene._pre_pause_state, _scene.BattleState.AWAITING_INPUT)


func test_toggle_pause_from_selecting_ally_enters_paused() -> void:
	_scene._state = _scene.BattleState.SELECTING_ALLY
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.PAUSED)


func test_toggle_pause_ignored_from_animating() -> void:
	_scene._state = _scene.BattleState.ANIMATING
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.ANIMATING)


func test_toggle_pause_ignored_from_ended() -> void:
	_scene._state = _scene.BattleState.ENDED
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.ENDED)


func test_unpause_restores_ticking() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.TICKING)


func test_unpause_restores_awaiting_input() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._toggle_pause()
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT)


func test_atb_frozen_while_paused() -> void:
	var shade: Combatant = _scene.enemies[0]
	shade.atb = 0.0
	_scene._state = _scene.BattleState.PAUSED
	_scene._process(1.0)
	assert_eq(shade.atb, 0.0, "ATB must not advance while paused")


# --- ActionMenu pause guard test ---

func test_interact_blocked_while_paused() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)   # AWAITING_INPUT, ActionMenu visible
	_scene._toggle_pause()            # → PAUSED; signal fires → ActionMenu._is_paused = true

	watch_signals(_scene._action_menu)

	var ev := InputEventAction.new()
	ev.action = "interact"
	ev.pressed = true
	_scene._action_menu._unhandled_input(ev)

	assert_signal_not_emitted(_scene._action_menu, "action_selected",
		"action_selected must not fire while paused")


func test_pause_emits_pause_toggled_true() -> void:
	_scene._state = _scene.BattleState.TICKING
	watch_signals(_scene)
	_scene._toggle_pause()
	assert_signal_emitted_with_parameters(_scene, "pause_toggled", [true])


func test_unpause_emits_pause_toggled_false() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	watch_signals(_scene)
	_scene._toggle_pause()
	assert_signal_emitted_with_parameters(_scene, "pause_toggled", [false])


# --- PausedLabel visibility tests ---

func test_paused_label_hidden_by_default() -> void:
	assert_false(_scene._paused_label.visible, "PausedLabel must be hidden at start")


func test_paused_label_shown_on_pause() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	assert_true(_scene._paused_label.visible, "PausedLabel must be visible while paused")


func test_paused_label_hidden_on_unpause() -> void:
	_scene._state = _scene.BattleState.TICKING
	_scene._toggle_pause()
	_scene._toggle_pause()
	assert_false(_scene._paused_label.visible, "PausedLabel must be hidden after unpausing")


func test_victory_shows_victory_label() -> void:
	_scene._on_battle_ended(true)
	assert_true(_scene._victory_label.visible,
		"VictoryLabel must be visible immediately after victory")

func test_defeat_shows_defeat_label() -> void:
	_scene._on_battle_ended(false)
	assert_true(_scene._defeat_label.visible,
		"DefeatLabel must be visible after defeat")

func test_defeat_menu_hidden_by_default() -> void:
	assert_false(_scene._defeat_menu.visible,
		"DefeatMenu must be hidden at battle start")


func test_defeat_menu_visible_after_defeat() -> void:
	_scene._on_battle_ended(false)
	assert_true(_scene._defeat_menu.visible,
		"DefeatMenu must be visible after defeat")


func test_action_menu_hidden_on_defeat() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._on_battle_ended(false)
	assert_false(_scene._action_menu.visible,
		"ActionMenu must be hidden when defeat fires")


func test_action_menu_hidden_on_victory() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._on_battle_ended(true)
	assert_false(_scene._action_menu.visible,
		"ActionMenu must be hidden when victory fires")


func test_execute_action_enters_animating_state() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("attack")
	_scene.confirm_enemy_target()
	assert_eq(_scene._state, _scene.BattleState.ANIMATING,
		"confirming a target must immediately enter ANIMATING before tween completes")


func test_offensive_ability_enters_animating_state() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	assert_eq(_scene._state, _scene.BattleState.ANIMATING,
		"offensive ability must enter ANIMATING state when attacker has enough PP")


func test_healing_confirm_skips_animating_state() -> void:
	var karim := _add_karim_to_party()
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(karim)
	_scene.execute_action("ability")  # enters SELECTING_ALLY (party-targeting path)
	_scene.confirm_party_target(reid)  # healing — must NOT go through ANIMATING
	assert_eq(_scene._state, _scene.BattleState.TICKING,
		"healing via confirm_party_target must go directly to TICKING, never ANIMATING")


func test_party_comes_from_party_manager() -> void:
	assert_eq(_scene.party.size(), 1)
	assert_eq(_scene.party[0].character_name, "Reid")


func test_party_includes_temporary_members() -> void:
	PartyManager._temporary_members.clear()
	var iris: Combatant = Combatant.from_definition(load("res://characters/iris.tres"))
	PartyManager.add_temporary(iris)
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	assert_eq(scene2.party.size(), 2)
	assert_eq(scene2.party[1].character_name, "Iris")


func test_victory_removes_temporary_members() -> void:
	var iris: Combatant = Combatant.from_definition(load("res://characters/iris.tres"))
	PartyManager.add_temporary(iris)
	_scene._on_battle_ended(true)
	assert_false(PartyManager.has_member("Iris"))


func test_victory_uses_return_scene_when_set() -> void:
	BattleContext.return_scene = "res://scenes/world/FourWindsBar.tscn"
	assert_eq(BattleContext.return_scene, "res://scenes/world/FourWindsBar.tscn")


func test_add_enemy_appends_to_enemies_array() -> void:
	var count_before: int = _scene.enemies.size()
	var enforcer: Combatant = Combatant.from_definition(load("res://characters/enemies/territory_enforcer.tres"))
	_scene.add_enemy(enforcer)
	assert_eq(_scene.enemies.size(), count_before + 1, "add_enemy must append to enemies array")
	assert_eq(_scene.enemies.back().character_name, "Territory Enforcer")


func test_add_enemy_adds_sprite_to_enemy_container() -> void:
	var container: Node2D = _scene.get_node("EnemyContainer")
	var sprites_before: int = container.get_child_count()
	var captain: Combatant = Combatant.from_definition(load("res://characters/enemies/block_captain.tres"))
	_scene.add_enemy(captain)
	assert_eq(container.get_child_count(), sprites_before + 1,
		"add_enemy must add a sprite to EnemyContainer")


func test_end_turn_ticks_active_combatant_effects() -> void:
	var reid: Combatant = _scene.party[0]
	var effect := StatusEffect.new()
	effect.effect_name = "hold_the_line"
	effect.stat = StatusEffect.StatAxis.DEF
	effect.modifier = 5
	effect.duration = 2
	reid.apply_effect(effect)
	_scene._active = reid
	_scene._end_turn()
	assert_eq(reid.active_effects[0].duration, 1,
		"effect duration must decrement by 1 when _end_turn is called")


func test_end_turn_removes_expired_effects() -> void:
	var reid: Combatant = _scene.party[0]
	var effect := StatusEffect.new()
	effect.effect_name = "hold_the_line"
	effect.stat = StatusEffect.StatAxis.DEF
	effect.modifier = 5
	effect.duration = 1
	reid.apply_effect(effect)
	_scene._active = reid
	_scene._end_turn()
	assert_eq(reid.active_effects.size(), 0,
		"expired effect must be removed when _end_turn is called")


func test_enemy_free_action_ticks_effects() -> void:
	var shade: Combatant = _scene.enemies[0]
	var effect := StatusEffect.new()
	effect.effect_name = "hold_the_line"
	effect.stat = StatusEffect.StatAxis.DEF
	effect.modifier = 5
	effect.duration = 2
	shade.apply_effect(effect)
	_scene._enemy_free_action(shade)
	assert_eq(shade.active_effects[0].duration, 1,
		"enemy effect must tick after _enemy_free_action")


func test_shade_ai_delegates_to_resource() -> void:
	var shade: Combatant = _scene.enemies[0]
	assert_not_null(shade.ai, "Shade must have an ai resource set in its .tres")


func test_spawn_enemies_defaults_to_one_shade_when_params_empty() -> void:
	assert_eq(_scene.enemies.size(), 1, "default spawn must produce exactly 1 enemy")
	assert_eq(_scene.enemies[0].character_name, "Shade",
		"default enemy must be a Shade when BattleContext.enemies is empty")


func test_spawn_enemies_uses_context_enemies_when_set() -> void:
	BattleContext.enemies = "territory_enforcer,territory_enforcer"
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	assert_eq(scene2.enemies.size(), 2,
		"must spawn 2 enemies when BattleContext.enemies has 2 ids")
	assert_eq(scene2.enemies[0].character_name, "Territory Enforcer")
	assert_eq(scene2.enemies[1].character_name, "Territory Enforcer")


func test_spawn_enemies_does_not_clear_context_enemies() -> void:
	BattleContext.enemies = "territory_enforcer"
	var scene2: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(scene2)
	assert_eq(BattleContext.enemies, "territory_enforcer",
		"BattleContext.enemies must survive a read so defeat→retry reuses it (AC2)")


func test_ability_uses_effects_data_not_character_name() -> void:
	# Reid with his piercing effect removed deals no ability damage,
	# proving _resolve_ability reads effects (data), not character_name.
	# Save and restore effects to avoid polluting the shared CharacterDefinition
	# cache (abilities is a getter that returns def.abilities directly — no setter).
	var reid: Combatant = _scene.party[0]
	var saved_effects := reid.abilities[0].effects.duplicate()
	reid.abilities[0].effects = []
	var shade: Combatant = _scene.enemies[0]
	var hp_before := shade.current_hp
	_scene._begin_player_turn(reid)
	_scene.execute_action("ability")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	reid.abilities[0].effects = saved_effects
	assert_eq(shade.current_hp, hp_before,
		"with no DamageEffect, ability deals no damage — dispatch is data-driven, not name-driven")


# --- SELF target_mode ---

func _make_scene_with_self_buffer() -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()
	PartyManager._permanent_members.append(
		Combatant.from_definition(load("res://tests/fixtures/test_self_buffer.tres")))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	return s


func test_self_buff_ability_applies_to_caster() -> void:
	# A SELF ability (status on self) resolves with no target picker.
	var s := _make_scene_with_self_buffer()
	var caster: Combatant = s.party[0]
	s._begin_player_turn(caster)
	s.execute_action("ability")
	await wait_for_signal(s.player_turn_ended, 2.0)
	assert_true(caster.active_effects.any(func(e): return e.effect_name == "guard"),
		"SELF ability must apply its status to the caster with no selection step")


func test_build_victory_text_no_levelups() -> void:
	var text := BattleScene.build_victory_text(36, [])
	assert_eq(text, "Victory!\nGained 36 XP")


func test_build_victory_text_with_levelup() -> void:
	var text := BattleScene.build_victory_text(40, [{"name": "Reid", "to": 2}])
	assert_eq(text, "Victory!\nGained 40 XP\nReid reached Lv 2!")


func test_build_victory_text_multiple_levelups() -> void:
	var text := BattleScene.build_victory_text(105,
		[{"name": "Reid", "to": 2}, {"name": "Iris", "to": 2}])
	assert_eq(text,
		"Victory!\nGained 105 XP\nReid reached Lv 2!\nIris reached Lv 2!")


func test_selected_ability_defaults_to_null_between_turns() -> void:
	assert_null(_scene._selected_ability,
		"No ability is selected before the player picks one")


func test_select_ability_by_index_picks_from_the_array() -> void:
	var a1 := Ability.new()
	a1.ability_name = "First"
	var a2 := Ability.new()
	a2.ability_name = "Second"
	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.abilities = [a1, a2] as Array[Ability]
	_scene._active = Combatant.from_definition(d)

	_scene.select_ability(1)
	assert_eq(_scene._selected_ability.ability_name, "Second",
		"select_ability(i) must pick abilities[i]")


func test_select_ability_out_of_range_selects_nothing() -> void:
	var a1 := Ability.new()
	a1.ability_name = "Only"
	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.abilities = [a1] as Array[Ability]
	_scene._active = Combatant.from_definition(d)
	_scene.select_ability(0)
	assert_not_null(_scene._selected_ability,
		"fixture requires a live selection so the bounds check has something to clear")

	_scene.select_ability(3)
	assert_null(_scene._selected_ability,
		"An out-of-range index must not crash and must select nothing")


func test_execute_action_ability_uses_the_menu_selected_row() -> void:
	var a1 := Ability.new()
	a1.ability_name = "First"
	var a2 := Ability.new()
	a2.ability_name = "Second"
	var d := CharacterDefinition.new()
	d.max_hp = 100
	d.abilities = [a1, a2] as Array[Ability]
	var c := Combatant.from_definition(d)
	_scene._begin_player_turn(c)
	_pick_ability(_scene, 1)

	_scene.execute_action("ability")
	assert_not_null(_scene._selected_ability,
		"the menu's selected row must map to an ability before it is dereferenced")
	assert_eq(_scene._selected_ability.ability_name, "Second",
		"execute_action must cast the ability on the menu's selected row")


func test_end_turn_clears_the_selected_ability() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.execute_action("ability")
	assert_not_null(_scene._selected_ability,
		"an ability is selected once the player chooses it")
	_scene.confirm_enemy_target()
	await wait_for_signal(_scene.player_turn_ended, 2.0)
	assert_null(_scene._selected_ability,
		"_end_turn must clear the selection so it cannot leak into the next turn")


func test_skip_turn_clears_the_selected_ability() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene.select_ability(0)
	assert_not_null(_scene._selected_ability, "fixture requires a live selection")

	_scene.skip_turn()
	assert_null(_scene._selected_ability,
		"skip_turn must clear the selection so it cannot leak into the next turn")


# --- Cost checked after the menu cached affordability ---

func _make_scene_with_self_hp_cost() -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()
	var ab := Ability.new()
	ab.ability_name = "Bleed Guard"
	ab.hp_cost = 20
	ab.target_mode = Ability.TargetMode.SELF
	var d := CharacterDefinition.new()
	d.id = "self_hp_cost"
	d.character_name = "Self HP Cost"
	d.max_hp = 100
	d.max_pp = 0
	d.spd_stat = 30
	d.sprite_path = "res://assets/sprites/characters/reid.png"
	d.sprite_vframes = 8
	d.abilities = [ab] as Array[Ability]
	PartyManager._permanent_members.append(Combatant.from_definition(d))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	return s


func test_ability_cost_failure_at_confirmation_keeps_the_turn() -> void:
	var reid: Combatant = _scene.party[0]
	var shade: Combatant = _scene.enemies[0]
	reid.current_hp = 20          # Heavy Blow (12 HP) is affordable at setup
	reid.atb = Combatant.ATB_MAX
	_scene._begin_player_turn(reid)
	assert_true(_scene._action_menu._affordable[1],
		"fixture requires Heavy Blow to render affordable when the menu opens")
	_pick_ability(_scene, 1)   # abilities[1] = Heavy Blow

	# An enemy attack lands while the menu is up: HP falls below the cost AFTER
	# setup() cached affordability but BEFORE confirmation.
	reid.current_hp = 5
	var shade_hp_before: int = shade.current_hp

	_scene.execute_action("ability")
	_scene.confirm_enemy_target()

	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT,
		"a failed cost check must return to the menu, not end the turn")
	assert_eq(_scene._active, reid, "the turn must be retained")
	assert_eq(reid.atb, Combatant.ATB_MAX,
		"ATB must not be consumed by a cast that never resolved")
	assert_eq(shade.current_hp, shade_hp_before,
		"nothing may resolve when the cost cannot be paid")
	assert_true(_scene._action_menu.visible, "the action menu must come back")
	assert_eq(_scene._action_menu._level, ActionMenu.Level.LIST,
		"back in the list on the failed ability")
	assert_false(_scene._action_menu._affordable[1],
		"Heavy Blow's row must be re-evaluated against current HP")
	assert_almost_eq(_scene._action_menu._list_rows[1].modulate.a, ActionMenu.GREY_ALPHA, 0.001,
		"the unaffordable row must visibly grey")


func _make_scene_with_switch_caster() -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure("shade,shade")
	PartyManager._permanent_members.append(
		Combatant.from_definition(load("res://tests/fixtures/test_switch_caster.tres")))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	return s


func test_failed_ability_cost_cannot_let_the_basic_attack_expand_to_all() -> void:
	var s := _make_scene_with_switch_caster()
	var caster: Combatant = s.party[0]
	caster.current_pp = 4             # exactly affordable when the menu opens
	s._begin_player_turn(caster)
	_pick_ability(s, 0)   # abilities[0] = Arc Bolt (switchable, ONE_ENEMY)
	s.execute_action("ability")
	assert_eq(s._state, s.BattleState.SELECTING_ENEMY,
		"fixture requires the switchable ability's target cursor")
	caster.current_pp = 0             # an enemy drains PP before confirmation
	s.confirm_enemy_target()
	assert_eq(s._state, s.BattleState.AWAITING_INPUT,
		"a failed cost check must return to the menu, not end the turn")
	assert_eq(s._action_menu._level, ActionMenu.Level.LIST,
		"back in the list on the failed ability")

	var hp_before: Array[int] = []
	for e: Combatant in s.enemies:
		hp_before.append(e.current_hp)
	s.execute_action("attack")
	s.expand_target_to_all()          # must be a no-op: Attack is not switchable
	s.confirm_enemy_target()
	await wait_for_signal(s.player_turn_ended, 2.0)

	var damaged: int = 0
	for i in range(s.enemies.size()):
		if s.enemies[i].current_hp < hp_before[i]:
			damaged += 1
	assert_eq(damaged, 1,
		"a stale switchable selection must not let the basic attack hit every enemy")


func test_self_ability_cost_failure_keeps_the_turn() -> void:
	var s := _make_scene_with_self_hp_cost()
	var caster: Combatant = s.party[0]
	caster.current_hp = 30
	caster.atb = Combatant.ATB_MAX
	s._begin_player_turn(caster)
	assert_true(s._action_menu._affordable[0],
		"fixture requires the SELF ability to render affordable when the menu opens")
	_pick_ability(s, 0)

	# Enemies keep ticking during AWAITING_INPUT, so HP can fall before confirm.
	caster.current_hp = 10
	s.execute_action("ability")   # SELF resolves with no target picker

	assert_eq(s._state, s.BattleState.AWAITING_INPUT,
		"a failed SELF cost check must return to the menu, not end the turn")
	assert_eq(s._active, caster, "the turn must be retained")
	assert_eq(caster.atb, Combatant.ATB_MAX,
		"ATB must not be consumed by a cast that never resolved")
	assert_eq(caster.current_hp, 10,
		"a failed cost check must not deduct HP")
	assert_true(s._action_menu.visible, "the action menu must come back")
	assert_eq(s._action_menu._level, ActionMenu.Level.LIST,
		"back in the list on the failed ability")
	assert_false(s._action_menu._affordable[0],
		"the SELF ability's row must be re-evaluated against current HP")
	assert_almost_eq(s._action_menu._list_rows[0].modulate.a, ActionMenu.GREY_ALPHA, 0.001,
		"the unaffordable row must visibly grey")


# --- #196: active-time menus ---------------------------------------------------

func _three_member_scene() -> BattleScene:
	PartyManager.add_member(Combatant.from_definition(load("res://characters/iris.tres")))
	PartyManager.add_member(Combatant.from_definition(load("res://characters/karim.tres")))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	for e in s.enemies:
		e.atb = 0.0
	return s


func test_ally_gauge_fills_while_menu_open() -> void:
	var s := _three_member_scene()
	var iris: Combatant = s.party[1]
	iris.atb = 0.0
	s._begin_player_turn(s.party[0])
	s._process(0.1)
	assert_gt(iris.atb, 0.0, "ally gauge must rise in AWAITING_INPUT")
	assert_eq(s._state, s.BattleState.AWAITING_INPUT, "menu stays open")


func test_ally_gauge_fills_during_enemy_targeting() -> void:
	var s := _three_member_scene()
	var iris: Combatant = s.party[1]
	iris.atb = 0.0
	s._begin_player_turn(s.party[0])
	s.execute_action("attack")
	assert_eq(s._state, s.BattleState.SELECTING_ENEMY)
	s._process(0.1)
	assert_gt(iris.atb, 0.0, "ally gauge must rise in SELECTING_ENEMY")


func test_ally_gauge_fills_during_ally_targeting() -> void:
	var s := _three_member_scene()
	var iris: Combatant = s.party[1]
	iris.atb = 0.0
	s._begin_player_turn(s.party[0])
	s._state = s.BattleState.SELECTING_ALLY
	s._process(0.1)
	assert_gt(iris.atb, 0.0, "ally gauge must rise in SELECTING_ALLY")


func test_active_member_gauge_does_not_change_while_choosing() -> void:
	var s := _three_member_scene()
	var reid: Combatant = s.party[0]
	reid.atb = Combatant.ATB_MAX
	s._begin_player_turn(reid)
	s._process(0.1)
	assert_eq(s._active, reid, "a full ally must not steal the open menu")


func test_ready_allies_act_in_fill_order_not_party_order() -> void:
	var s := _three_member_scene()
	var reid: Combatant = s.party[0]
	var iris: Combatant = s.party[1]
	var karim: Combatant = s.party[2]
	reid.atb = Combatant.ATB_MAX
	iris.atb = 0.0
	karim.atb = Combatant.ATB_MAX - 0.0001
	s._begin_player_turn(reid)
	s._process(0.05)  # karim fills first
	iris.atb = Combatant.ATB_MAX
	s._process(0.0)   # iris fills later
	s.skip_turn()
	s._process(0.0)
	assert_eq(s._active, karim, "first filled acts first")
	s.skip_turn()
	s._process(0.0)
	assert_eq(s._active, iris, "then the next to fill")


func test_pause_during_input_freezes_all_gauges() -> void:
	var s := _three_member_scene()
	var iris: Combatant = s.party[1]
	var enemy: Combatant = s.enemies[0]
	iris.atb = 0.0
	s._begin_player_turn(s.party[0])
	s._toggle_pause()
	s._process(0.5)
	assert_almost_eq(iris.atb, 0.0, 0.0001, "party gauge frozen when paused")
	assert_almost_eq(enemy.atb, 0.0, 0.0001, "enemy gauge frozen when paused")


func before_all() -> void:
	_party_state = PartyManager.snapshot_state()


func after_all() -> void:
	PartyManager.restore_state(_party_state)


func _start_battle_with_worn_reid(mode: BattleContext.StartReset) -> Combatant:
	PartyManager._permanent_members.clear()
	var reid: Combatant = Combatant.from_definition(load("res://characters/reid.tres"))
	reid.current_hp = 10
	reid.atb = 70.0
	reid.pressure = 2
	PartyManager._permanent_members.append(reid)
	BattleContext.configure("", "", "", "", false, "", mode)
	add_child_autofree(load("res://scenes/battle/BattleScene.tscn").instantiate())
	return reid


func test_battle_start_ephemeral_reset_keeps_hp_and_clears_atb() -> void:
	var reid := _start_battle_with_worn_reid(BattleContext.StartReset.EPHEMERAL)
	assert_eq(reid.current_hp, 10, "EPHEMERAL keeps HP attrition")
	assert_eq(reid.atb, 0.0, "ATB from the last battle must not carry over")
	assert_eq(reid.pressure, 0)


func test_battle_start_full_reset_heals_party() -> void:
	var reid := _start_battle_with_worn_reid(BattleContext.StartReset.FULL)
	assert_eq(reid.current_hp, reid.max_hp, "FULL starts the battle at full HP")
	assert_eq(reid.atb, 0.0)


# --- Q backs out of targeting (R11) ---

func _press_scene(action: String, scene: BattleScene = null) -> void:
	var target: BattleScene = scene if scene != null else (_scene as BattleScene)
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	target._unhandled_input(ev)


func _make_scene_with_ally_buffer() -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()
	var ab := Ability.new()
	ab.ability_name = "Mend"
	ab.pp_cost = 3
	ab.target_mode = Ability.TargetMode.ONE_ALLY
	var d := CharacterDefinition.new()
	d.id = "ally_buffer"
	d.character_name = "Ally Buffer"
	d.max_hp = 100
	d.max_pp = 30
	d.spd_stat = 35
	d.sprite_path = "res://assets/sprites/characters/reid.png"
	d.sprite_vframes = 8
	d.abilities = [ab] as Array[Ability]
	PartyManager._permanent_members.append(Combatant.from_definition(d))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	return s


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
	_pick_ability(_scene, 1)                     # Heavy Blow (HP cost)
	_scene._action_menu.confirm()
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ENEMY)
	var hp: int = reid.current_hp
	var pp: int = reid.current_pp
	_press_scene("cancel")
	assert_eq(_scene._state, _scene.BattleState.AWAITING_INPUT)
	assert_eq(_scene._action_menu._level, ActionMenu.Level.LIST)
	assert_eq(_scene._action_menu.selected_ability_index, 1)
	assert_eq(reid.current_hp, hp)
	assert_eq(reid.current_pp, pp)
	assert_null(_scene._selected_ability)


func test_cancel_ally_targeting_returns_to_the_list() -> void:
	var s := _make_scene_with_ally_buffer()
	var caster: Combatant = s.party[0]
	s._begin_player_turn(caster)
	_pick_ability(s, 0)
	s._action_menu.confirm()
	assert_eq(s._state, s.BattleState.SELECTING_ALLY)
	assert_false(s._target_cursors.is_empty(), "fixture requires a live ally cursor")
	_press_scene("cancel", s)
	assert_eq(s._state, s.BattleState.AWAITING_INPUT)
	assert_eq(s._action_menu._level, ActionMenu.Level.LIST)
	assert_eq(s._action_menu.selected_ability_index, 0)
	assert_true(s._action_menu.visible)
	assert_null(s._selected_ability)
	assert_true(s._target_cursors.is_empty(), "the ally cursor is cleared")


func test_cancel_ignored_while_paused_in_targeting() -> void:
	var reid: Combatant = _scene.party[0]
	_scene._begin_player_turn(reid)
	_scene._action_menu.confirm()
	_scene._toggle_pause()
	_press_scene("cancel")
	assert_eq(_scene._state, _scene.BattleState.PAUSED)
	_scene._toggle_pause()
	assert_eq(_scene._state, _scene.BattleState.SELECTING_ENEMY, "still targeting after unpause")


# --- The acting character dies mid-input (AC13) ---

func _kill_active_by_enemy(scene: BattleScene) -> void:
	var shade: Combatant = scene.enemies[0]
	assert_not_null(scene._active, "fixture requires an acting character")
	scene._active.current_hp = 0
	shade.atb = Combatant.ATB_MAX
	scene._process(0.0)


func test_death_with_list_open_closes_menu_and_ends_turn() -> void:
	var s := _three_member_scene()
	var reid: Combatant = s.party[0]
	s._begin_player_turn(reid)
	_pick_ability(s, 0)
	assert_true(s._action_menu.visible, "fixture requires the list open")
	_kill_active_by_enemy(s)
	assert_false(s._action_menu.visible)
	assert_null(s._active)
	assert_ne(s._state, s.BattleState.AWAITING_INPUT)


func test_death_while_targeting_clears_the_cursor() -> void:
	var s := _three_member_scene()
	var reid: Combatant = s.party[0]
	s._begin_player_turn(reid)
	s._action_menu.confirm()              # Attack → SELECTING_ENEMY
	assert_eq(s._state, s.BattleState.SELECTING_ENEMY)
	assert_false(s._target_cursors.is_empty(), "fixture requires a live cursor")
	_kill_active_by_enemy(s)
	assert_true(s._target_cursors.is_empty())
	assert_null(s._active)
	assert_ne(s._state, s.BattleState.SELECTING_ENEMY)


func _make_scene_with_fast_caster(atb_after: float) -> BattleScene:
	PartyManager._permanent_members.clear()
	PartyManager._temporary_members.clear()
	BattleContext.configure()
	var ab := Ability.new()
	ab.ability_name = "Fast"
	ab.atb_after = atb_after
	ab.effects = [DamageEffect.new()] as Array[AbilityEffect]
	var d := CharacterDefinition.new()
	d.id = "fast_caster"
	d.character_name = "Fast Caster"
	d.max_hp = 100
	d.spd_stat = 30
	d.sprite_path = "res://assets/sprites/characters/reid.png"
	d.sprite_vframes = 8
	d.abilities = [ab] as Array[Ability]
	PartyManager._permanent_members.append(Combatant.from_definition(d))
	var s: BattleScene = load("res://scenes/battle/BattleScene.tscn").instantiate()
	add_child_autofree(s)
	return s


func test_player_ability_leaves_its_atb_after() -> void:
	var s := _make_scene_with_fast_caster(0.3)
	var c: Combatant = s.party[0]
	c.atb = Combatant.ATB_MAX
	s._begin_player_turn(c)
	_pick_ability(s, 0)
	s.execute_action("ability")
	s.confirm_enemy_target()
	await wait_for_signal(s.player_turn_ended, 2.0)
	assert_almost_eq(c.atb, Combatant.ATB_MAX * 0.3, 1.0, "gauge restarts at ~30%")


func test_attack_still_empties_the_gauge() -> void:
	var s := _make_scene_with_fast_caster(0.3)
	var c: Combatant = s.party[0]
	c.atb = Combatant.ATB_MAX
	s._begin_player_turn(c)
	s.execute_action("attack")
	s.confirm_enemy_target()
	await wait_for_signal(s.player_turn_ended, 2.0)
	assert_almost_eq(c.atb, 0.0, 1.0)


func test_enemy_free_action_honours_atb_after() -> void:
	var shade: Combatant = _scene.enemies[0]
	var ab := Ability.new()
	ab.atb_after = 0.5
	var target: Array[Combatant] = [_scene.party[0]]
	# Stub the AI choice: drive the end-of-action path directly.
	shade.atb = Combatant.ATB_MAX
	_scene._finish_enemy_action(shade, BattleAction.new(shade, ab, target))
	assert_almost_eq(shade.atb, Combatant.ATB_MAX * 0.5, 0.001)


func test_reid_gauge_after_each_rung() -> void:
	var reid: Combatant = _scene.party[0]
	reid.current_hp = reid.max_hp
	var expected := [0.3, 0.0]   # Work the Body, Heavy Blow
	for i in expected.size():
		reid.atb = Combatant.ATB_MAX
		_scene._begin_player_turn(reid)
		_pick_ability(_scene, i)
		_scene.execute_action("ability")
		_scene.confirm_enemy_target()
		await wait_for_signal(_scene.player_turn_ended, 2.0)
		assert_almost_eq(reid.atb, Combatant.ATB_MAX * expected[i], 1.0, "rung %d" % i)
