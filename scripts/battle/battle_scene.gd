extends Node2D
class_name BattleScene

signal battle_ended(victory: bool)
signal combatant_updated(combatant: Combatant)
signal enemy_added(combatant: Combatant)
signal enemy_target_changed(combatant: Combatant)
signal enemy_group_target_changed(active: bool)
signal player_turn_started(combatant: Combatant)
signal player_turn_ended()
signal party_target_changed(combatant: Combatant)
signal party_group_target_changed(active: bool)
signal pause_toggled(paused: bool)
## One resolved action: {time: float, actor: String, action: String,
## targets: Array[Dictionary{name, hp_before, hp_after, hp_max}]}.
## Emitted only by _perform(), at resolve time; BattleLog is the only consumer.
signal action_resolved(entry: Dictionary)

enum BattleState { TICKING, AWAITING_INPUT, ANIMATING, ENDED, SELECTING_ALLY, SELECTING_ENEMY, PAUSED }

const SPRITE_FRAME_HEIGHT: int = 24
const SPRITE_GAP_PX: int       = 1

const SLOT_POSITIONS: Array[int] = [
	-2 * (SPRITE_FRAME_HEIGHT + SPRITE_GAP_PX),
	-1 * (SPRITE_FRAME_HEIGHT + SPRITE_GAP_PX),
	 0,
	 1 * (SPRITE_FRAME_HEIGHT + SPRITE_GAP_PX),
	 2 * (SPRITE_FRAME_HEIGHT + SPRITE_GAP_PX),
]
const DAMAGE_NUMBER_FONT_SIZE:    int     = 8
const DAMAGE_NUMBER_SPAWN_OFFSET: Vector2 = Vector2(0.0, -20.0)
const DAMAGE_NUMBER_FLOAT_DIST:   float   = 20.0
const DAMAGE_NUMBER_DURATION:     float   = 1.0
const SKIP_COOLDOWN:              float   = 2.0
const LUNGE_DISTANCE:      float = 20.0
const LUNGE_DURATION:      float = 0.1
const LUNGE_RETURN_DUR:    float = 0.15
const HOME_X:              float = 0.0    # both containers place sprites at x = 0
const FLASH_PULSE_HALF:    float = 0.05   # each pulse = 2 × this (up + down)
const FLASH_PULSES:        int   = 3      # 3 pulses × 0.1s = 0.3s total
const FLASH_HOLD:          float = 0.15   # remaining flash after return (0.3 - 0.15)
const OVERBRIGHT:          Color = Color(2.0, 2.0, 2.0, 1.0)
# FF-style pointing hand, sits left of the target with the index finger toward it.
const TARGET_CURSOR_OFFSET: Vector2 = Vector2(-17.0, 2.0)
# 'X' = black outline, '#' = white fill; baked to a texture at runtime (no asset
# pipeline needed). A generic gloved hand pointing right (index finger extended,
# thumb below) — same size/gesture as a classic JRPG target cursor, not a copy.
const HAND_BITMAP: Array[String] = [
	".....XXXXX.....",
	"....X#####X....",
	"....X#####XXXX.",
	"...X##########X",
	"...X##########X",
	"...X#####XXXXX.",
	"..X#####X......",
	".X######X......",
	"X#######X......",
	".X######X......",
	"..X####X.......",
	"...XXXX........",
]
const WORLD_SCENE:   String = "res://scenes/world/Rooftop.tscn"
const BATTLE_SCENE:  String = "res://scenes/battle/BattleScene.tscn"
const VICTORY_DELAY: float  = 1.5

var party: Array[Combatant] = []
var enemies: Array[Combatant] = []
var _state: BattleState = BattleState.TICKING
var _active: Combatant = null
var _party_target_idx: int = 0
var _enemy_target_idx: int = 0
var _pending_action: String = ""
var _selected_ability: Ability = null
var _target_all: bool = false
var _target_cursors: Array[Sprite2D] = []
var _cursor_layer: Node2D
var _hand_texture: ImageTexture
var _pre_pause_state: BattleState = BattleState.TICKING
## Party members whose gauge is full, in the order they filled (#196). Turn
## selection serves the front; same-frame fills keep party order.
var _ready_queue: Array[Combatant] = []
## Seconds of non-ENDED, non-PAUSED battle time; the log's monotonic clock.
var _elapsed: float = 0.0
## Set in _ready() only when BattleContext.log_battle. Public so tests can assert
## story battles do not record.
var battle_log: BattleLog = null

@onready var _action_menu: ActionMenu = $UI/HUD/ActionMenu
@onready var _enemy_window: Panel = $UI/HUD/EnemyWindow
@onready var _victory_label: Label = $UI/VictoryLabel
@onready var _defeat_label: Label = $UI/DefeatLabel
@onready var _paused_label: Label = $UI/PausedLabel
@onready var _defeat_menu: DefeatMenu = $UI/DefeatMenu
@onready var _background: Sprite2D = $Background


# Pure: maps target_mode (+ live toggle) to the recipient list. No mutation.
# `expanded` only matters for switchable ONE_* abilities (player toggled single->all).
static func resolve_recipients(mode: int, expanded: bool, user: Combatant, picked: Combatant,
		living_allies: Array[Combatant], living_opponents: Array[Combatant]) -> Array[Combatant]:
	match mode:
		Ability.TargetMode.SELF:
			var r: Array[Combatant] = [user]
			return r
		Ability.TargetMode.ONE_ALLY:
			if expanded:
				return living_allies
			var r: Array[Combatant] = [picked]
			return r
		Ability.TargetMode.ALL_ALLIES:
			return living_allies
		Ability.TargetMode.ONE_ENEMY:
			if expanded:
				return living_opponents
			var r: Array[Combatant] = [picked]
			return r
		Ability.TargetMode.ALL_ENEMIES:
			return living_opponents
	var empty: Array[Combatant] = []
	return empty


# Builds the post-victory readout text from total XP and the level-up entries
# ({"name": String, "to": int}) returned by PartyManager.award_xp.
static func build_victory_text(total_xp: int, leveled: Array) -> String:
	var lines: PackedStringArray = ["Victory!", "Gained %d XP" % total_xp]
	for entry: Dictionary in leveled:
		lines.append("%s reached Lv %d!" % [entry["name"], entry["to"]])
	return "\n".join(lines)


# Snapshot one recipient for the action log. `hp_before` must be captured BEFORE
# the effect is applied; everything else is read at call time.
static func log_target(c: Combatant, hp_before: int) -> Dictionary:
	return {"name": c.character_name, "hp_before": hp_before,
		"hp_after": c.current_hp, "hp_max": c.max_hp}


static func _names(combatants: Array[Combatant]) -> PackedStringArray:
	var out: PackedStringArray = []
	for c: Combatant in combatants:
		out.append(c.character_name)
	return out


## Resolve -> log -> present: the only path by which an action changes a
## combatant. Returns false, changing nothing, when the actor cannot pay.
## `blocking` actions own the screen (ANIMATING while damaging); free actions
## during player input play their visuals without touching the state.
func _perform(action: BattleAction, blocking: bool = true) -> bool:
	var outcome := ActionResolver.resolve(action)
	if outcome == null:
		return false
	for s: Combatant in outcome.summoned:
		add_enemy(s)
	_emit_outcome(outcome)
	if blocking and outcome.any_damage():
		_state = BattleState.ANIMATING
	await _present(outcome)
	return true


func _emit_outcome(outcome: ActionOutcome) -> void:
	var targets: Array = []
	for hit: ActionHit in outcome.hits:
		targets.append(log_target(hit.target, hit.hp_before))
	action_resolved.emit({"time": _elapsed, "actor": outcome.actor.character_name,
		"action": outcome.ability.ability_name, "targets": targets})


## Same visuals for both sides, mirrored: lunge toward the other side if the
## action dealt damage, then per-recipient number + flash, cost numbers, return.
func _present(outcome: ActionOutcome) -> void:
	var actor_sprite := _sprite_of(outcome.actor)
	var lunges: bool = outcome.any_damage() and actor_sprite != null
	combatant_updated.emit(outcome.actor)
	if lunges:
		await _tween_x(actor_sprite, _lunge_x(outcome.actor), LUNGE_DURATION)
	for hit: ActionHit in outcome.hits:
		combatant_updated.emit(hit.target)
		var sprite := _sprite_of(hit.target)
		if hit.damage > 0 and sprite != null:
			_spawn_damage_number(hit.damage, sprite)
			_start_hit_flash(sprite)
	_spawn_ability_cost_numbers(outcome.actor, outcome.ability)
	if lunges:
		await _tween_x(actor_sprite, HOME_X, LUNGE_RETURN_DUR)
		await get_tree().create_timer(FLASH_HOLD).timeout


func _sprite_of(c: Combatant) -> Sprite2D:
	var idx := party.find(c)
	var container: Node = $PartyContainer
	if idx < 0:
		idx = enemies.find(c)
		container = $EnemyContainer
	if idx < 0 or idx >= container.get_child_count():
		return null
	return container.get_child(idx)


## Party stands on the right and lunges left; enemies the mirror.
func _lunge_x(c: Combatant) -> float:
	return HOME_X - LUNGE_DISTANCE if party.has(c) else HOME_X + LUNGE_DISTANCE


func _tween_x(sprite: Sprite2D, x: float, duration: float) -> void:
	var tween := create_tween()
	tween.tween_property(sprite, "position:x", x, duration)
	await tween.finished


## Pulses overbright and settles back on the sprite's current modulate, so a
## downed party member's dimmed alpha survives the flash.
func _start_hit_flash(sprite: Sprite2D) -> void:
	var rest := sprite.modulate
	var bright := Color(OVERBRIGHT.r, OVERBRIGHT.g, OVERBRIGHT.b, rest.a)
	var flash_tween := create_tween()
	for _i in range(FLASH_PULSES):
		flash_tween.tween_property(sprite, "modulate", bright, FLASH_PULSE_HALF)
		flash_tween.tween_property(sprite, "modulate", rest, FLASH_PULSE_HALF)


func _ready() -> void:
	_load_background()
	party = PartyManager.get_active_members()
	for member: Combatant in party:
		if BattleContext.start_reset == BattleContext.StartReset.FULL:
			member.reset_runtime_state()
		else:
			member.reset_battle_state()
	_spawn_enemies()
	if BattleContext.log_battle:
		battle_log = BattleLog.new()
		battle_log.begin(BattleContext.scenario_id, _names(party), _names(enemies))
		action_resolved.connect(battle_log.record)
		battle_ended.connect(func(victory: bool) -> void:
			var path: String = battle_log.flush(victory, _elapsed)
			if path != "":
				print("[arena] battle log: %s" % path))
	_setup_sprites()
	$UI/HUD.setup(party, enemies, self)
	_action_menu.action_selected.connect(execute_action)
	pause_toggled.connect(_action_menu._on_pause_toggled)
	battle_ended.connect(_on_battle_ended)
	_defeat_menu.retry_requested.connect(_on_retry_requested)
	_defeat_menu.quit_requested.connect(func(): get_tree().quit())
	combatant_updated.connect(_on_combatant_updated)
	# Targeting cursor renders as a finger on the target sprite (not the HUD list).
	_cursor_layer = Node2D.new()
	_cursor_layer.name = "TargetCursors"
	add_child(_cursor_layer)
	_hand_texture = _build_hand_texture()
	enemy_target_changed.connect(_on_enemy_target_cursor)
	party_target_changed.connect(_on_party_target_cursor)
	enemy_group_target_changed.connect(_on_enemy_group_cursor)
	party_group_target_changed.connect(_on_party_group_cursor)


func _spawn_enemies() -> void:
	if BattleContext.enemies != "":
		for id: String in BattleContext.enemies.split(","):
			add_enemy(Combatant.from_definition(GameData.get_definition(id.strip_edges())))
	else:
		add_enemy(Combatant.from_definition(GameData.get_definition("shade")))


func _load_background() -> void:
	var id := BattleContext.background_id if BattleContext.background_id != "" else "default"
	var path := "res://assets/battle_backgrounds/%s.png" % id
	if not ResourceLoader.exists(path):
		path = "res://assets/battle_backgrounds/default.png"
	_background.texture = load(path)


func _setup_sprites() -> void:
	for i in range(party.size()):
		var member := party[i]
		var sprite := Sprite2D.new()
		sprite.vframes = member.sprite_vframes
		sprite.frame = 2
		sprite.flip_h = false
		sprite.position = Vector2(0, SLOT_POSITIONS[i])
		sprite.texture = load(member.sprite_path)
		sprite.modulate = Color.WHITE
		$PartyContainer.add_child(sprite)



func add_enemy(combatant: Combatant) -> void:
	enemies.append(combatant)
	var sprite := Sprite2D.new()
	sprite.texture = load(combatant.sprite_path)
	var idx := enemies.size() - 1
	sprite.position = Vector2(0, idx * (SPRITE_FRAME_HEIGHT + SPRITE_GAP_PX))
	$EnemyContainer.add_child(sprite)
	enemy_added.emit(combatant)


func _process(delta: float) -> void:
	if _state != BattleState.ENDED and _state != BattleState.PAUSED:
		_elapsed += delta
	_tick_skip_cooldowns(delta)
	if _state == BattleState.PAUSED:
		return
	if _state == BattleState.TICKING:
		_tick_atb(delta)
		_check_win_loss()
	elif _state == BattleState.AWAITING_INPUT or _state == BattleState.SELECTING_ALLY \
			or _state == BattleState.SELECTING_ENEMY:
		_tick_party_atb(delta)
		for combatant in enemies:
			combatant.tick_atb(delta)
			combatant_updated.emit(combatant)
			if combatant.atb_full() and not combatant.is_dead():
				_enemy_free_action(combatant)
				_check_win_loss()
				if _state == BattleState.ENDED:
					return
				if _active != null and _active.is_dead():
					_action_menu.hide()
					_close_target_selection()
					_end_turn()
				return


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_battle"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _state == BattleState.PAUSED:
		return
	if _state == BattleState.SELECTING_ALLY:
		if event.is_action_pressed("move_up"):
			_navigate_party_target(-1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_down"):
			_navigate_party_target(1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_right"):
			expand_target_to_all()      # party is on the right — push toward it
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_left"):
			collapse_target_to_single()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("cancel"):
			cancel_targeting()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("interact"):
			confirm_party_target(party[_party_target_idx])
			get_viewport().set_input_as_handled()
		return
	if _state == BattleState.SELECTING_ENEMY:
		if event.is_action_pressed("move_up"):
			_navigate_enemy_target(-1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_down"):
			_navigate_enemy_target(1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_left"):
			expand_target_to_all()      # enemies are on the left — push toward them
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("move_right"):
			collapse_target_to_single()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("cancel"):
			cancel_targeting()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("interact"):
			confirm_enemy_target()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("skip_turn"):
		skip_turn()
		get_viewport().set_input_as_handled()


func _toggle_pause() -> void:
	if _state == BattleState.PAUSED:
		_state = _pre_pause_state
		pause_toggled.emit(false)
		_paused_label.hide()
	elif _state in [BattleState.TICKING, BattleState.AWAITING_INPUT, BattleState.SELECTING_ALLY, BattleState.SELECTING_ENEMY]:
		_pre_pause_state = _state
		_state = BattleState.PAUSED
		pause_toggled.emit(true)
		_paused_label.show()


func _tick_skip_cooldowns(delta: float) -> void:
	for combatant in party + enemies:
		if combatant.is_skipping():
			combatant.skip_cooldown = maxf(combatant.skip_cooldown - delta, 0.0)


## Fills every party gauge and queues members that are newly full. The member
## currently choosing is never queued; a skipper re-queues at the back.
func _tick_party_atb(delta: float) -> void:
	for combatant in party:
		combatant.tick_atb(delta)
		combatant_updated.emit(combatant)
	for combatant in party:
		if combatant.atb_full() and not combatant.is_dead() and combatant != _active \
				and not _ready_queue.has(combatant):
			_ready_queue.append(combatant)


## Front of the ready queue that can act now; drops dead members, leaves
## skippers in place until their cooldown ends.
func _next_ready_party_member() -> Combatant:
	var i: int = 0
	while i < _ready_queue.size():
		var c: Combatant = _ready_queue[i]
		if c.is_dead() or not c.atb_full():
			_ready_queue.remove_at(i)
			continue
		if not c.is_skipping():
			_ready_queue.remove_at(i)
			return c
		i += 1
	return null


func _tick_atb(delta: float) -> void:
	_tick_party_atb(delta)
	for combatant in enemies:
		combatant.tick_atb(delta)
		combatant_updated.emit(combatant)

	var next: Combatant = _next_ready_party_member()
	if next != null:
		_begin_player_turn(next)
		return

	for combatant in enemies:
		if combatant.atb_full() and not combatant.is_dead() and not combatant.is_skipping():
			_begin_enemy_turn(combatant)
			return


func _begin_player_turn(combatant: Combatant) -> void:
	_ready_queue.erase(combatant)
	_active = combatant
	_state = BattleState.AWAITING_INPUT
	_action_menu.setup(_active)
	_action_menu.show()
	player_turn_started.emit(combatant)


func _begin_enemy_turn(combatant: Combatant) -> void:
	_active = combatant
	_state = BattleState.ANIMATING
	var action := _choose_enemy_action(combatant)
	if action != null:
		await _perform(action)
	_end_turn(action.ability.atb_after if action != null else 0.0)
	_check_win_loss()


## An enemy whose gauge fills while a party member is choosing acts without
## taking the screen: its visuals play, the menu stays live.
func _enemy_free_action(combatant: Combatant) -> void:
	var action := _choose_enemy_action(combatant)
	if action != null:
		_perform(action, false)
	_finish_enemy_action(combatant, action)


func _finish_enemy_action(combatant: Combatant, action: BattleAction) -> void:
	combatant.tick_effects()
	combatant.consume_atb(action.ability.atb_after if action != null else 0.0)


func _choose_enemy_action(combatant: Combatant) -> BattleAction:
	if combatant.ai == null:
		return null
	return combatant.ai.choose(combatant, enemies, party)


# Picks which of the active combatant's abilities the pending action uses.
# Out-of-range indices select nothing rather than crashing.
func select_ability(index: int) -> void:
	_selected_ability = null
	if _active == null:
		return
	var list: Array[Ability] = _active.abilities
	if index >= 0 and index < list.size():
		_selected_ability = list[index]


func execute_action(action_name: String) -> void:
	if _state != BattleState.AWAITING_INPUT:
		return
	_action_menu.hide()

	# Abilities route by target_mode through the unified resolution path
	if action_name == "ability":
		var index: int = _action_menu.selected_ability_index
		# An ability action with no selected row (a synthetic invocation) falls
		# back to the first ability in the combatant's list.
		if index < 0:
			index = 0
		select_ability(index)
		if _selected_ability == null:
			return
		var ab := _selected_ability
		if ab.target_mode == Ability.TargetMode.SELF:
			_cast_self()
			return
		if ab.targets_party_side():
			_begin_party_targeting()
			return
		# Enemy-side: always show the target cursor, even for a lone enemy.
		_begin_enemy_targeting("ability")
		return

	# Attack — always pick a target so the cursor shows (even for a lone enemy).
	_begin_enemy_targeting(action_name)


# The menu caches affordability at setup(), but enemies keep attacking while the
# menu or the target cursor is open, so HP/PP can fall before confirmation. A
# failed cost check is not a spent turn: the picker resumes in place (same level
# and cursor) with affordability recomputed, instead of consuming the ATB.
func _return_to_action_menu() -> void:
	_close_target_selection()
	_state = BattleState.AWAITING_INPUT
	_action_menu.resume()
	_action_menu.show()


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


## A party member's chosen action. A failed cost check is not a spent turn:
## the picker comes back with affordability recomputed.
func _perform_player_turn(ability: Ability, recipients: Array[Combatant]) -> void:
	if _active == null or ability == null or recipients.is_empty():
		_end_turn()
		_check_win_loss()
		return
	if not await _perform(BattleAction.new(_active, ability, recipients)):
		_return_to_action_menu()
		return
	_end_turn(ability.atb_after)
	_check_win_loss()


func _cast_self() -> void:
	var me: Array[Combatant] = [_active]
	_perform_player_turn(_selected_ability, me)


func _begin_party_targeting() -> void:
	_state = BattleState.SELECTING_ALLY
	var living: Array[Combatant] = party.filter(
		func(p: Combatant) -> bool: return p.is_alive())
	if living.is_empty():
		_end_turn()
		return
	# A fixed ALL_ALLIES ability shows the whole party as the group target.
	_target_all = _active != null and _selected_ability != null and _selected_ability.is_all()
	if _target_all:
		party_group_target_changed.emit(true)
		return
	_party_target_idx = party.find(living[0])
	party_target_changed.emit(party[_party_target_idx])


func _navigate_party_target(delta: int) -> void:
	if _target_all:
		return
	var living: Array[Combatant] = party.filter(
		func(p: Combatant) -> bool: return p.is_alive())
	if living.is_empty():
		return
	var living_idx: int = living.find(party[_party_target_idx])
	if living_idx < 0:
		living_idx = 0
	living_idx = clampi(living_idx + delta, 0, living.size() - 1)
	_party_target_idx = party.find(living[living_idx])
	party_target_changed.emit(party[_party_target_idx])


func confirm_party_target(target: Combatant) -> void:
	# For a group cast the picked ally is ignored, so only the single-target
	# path requires a living pick.
	if not _target_all and not target.is_alive():
		return
	if _active == null or _selected_ability == null:
		return
	if not _active.can_pay(_selected_ability):
		_return_to_action_menu()
		return
	var living_party: Array[Combatant] = party.filter(
		func(p: Combatant) -> bool: return p.is_alive())
	var recipients := resolve_recipients(_selected_ability.target_mode, _target_all,
		_active, target, living_party, [])
	if _target_all:
		party_group_target_changed.emit(false)
	_perform_player_turn(_selected_ability, recipients)


func _begin_enemy_targeting(action_name: String) -> void:
	_pending_action = action_name
	var living: Array[Combatant] = enemies.filter(func(e: Combatant) -> bool: return e.is_alive())
	if living.is_empty():
		_end_turn()
		return
	_enemy_target_idx = enemies.find(living[0])
	_state = BattleState.SELECTING_ENEMY
	# A fixed ALL_ENEMIES ability shows the whole enemy group as the target.
	_target_all = action_name == "ability" and _active != null \
		and _selected_ability != null and _selected_ability.is_all()
	if _target_all:
		enemy_group_target_changed.emit(true)
		return
	enemy_target_changed.emit(enemies[_enemy_target_idx])


func _navigate_enemy_target(delta: int) -> void:
	if _target_all:
		return
	var living: Array[Combatant] = enemies.filter(func(e: Combatant) -> bool: return e.is_alive())
	if living.is_empty():
		return
	var living_idx: int = living.find(enemies[_enemy_target_idx])
	if living_idx < 0:
		living_idx = 0
	living_idx = clampi(living_idx + delta, 0, living.size() - 1)
	_enemy_target_idx = enemies.find(living[living_idx])
	enemy_target_changed.emit(enemies[_enemy_target_idx])


func confirm_enemy_target() -> void:
	if _state != BattleState.SELECTING_ENEMY:
		return
	var target: Combatant = enemies[_enemy_target_idx]
	if not target.is_alive():
		return

	enemy_target_changed.emit(null)
	if _target_all:
		enemy_group_target_changed.emit(false)

	var ability: Ability = _selected_ability \
		if _pending_action == "ability" and _selected_ability != null else _active.attack
	var living: Array[Combatant] = enemies.filter(
		func(e: Combatant) -> bool: return e.is_alive())
	var recipients := resolve_recipients(ability.target_mode, _target_all,
		_active, target, [], living)
	_perform_player_turn(ability, recipients)


# Switchable ONE_* abilities expand to their matching ALL_* live during selection.
func expand_target_to_all() -> void:
	if _active == null or _selected_ability == null or not _selected_ability.switchable:
		return
	if _target_all:
		return
	_target_all = true
	if _selected_ability.targets_enemy_side():
		enemy_target_changed.emit(null)          # clear single cursor
		enemy_group_target_changed.emit(true)
	else:
		party_target_changed.emit(null)
		party_group_target_changed.emit(true)


func collapse_target_to_single() -> void:
	# Only a switchable ability can collapse; a fixed ALL_* stays grouped.
	if not _target_all or _active == null or _selected_ability == null \
			or not _selected_ability.switchable:
		return
	_target_all = false
	if _selected_ability.targets_enemy_side():
		enemy_group_target_changed.emit(false)
		enemy_target_changed.emit(enemies[_enemy_target_idx])
	else:
		party_group_target_changed.emit(false)
		party_target_changed.emit(party[_party_target_idx])


func skip_turn() -> void:
	if _state != BattleState.AWAITING_INPUT:
		return
	_active.skip_cooldown = SKIP_COOLDOWN
	_active = null
	_selected_ability = null
	_action_menu.hide()
	_state = BattleState.TICKING
	player_turn_ended.emit()


func _end_turn(atb_after: float = 0.0) -> void:
	_target_all = false
	_selected_ability = null
	if _active and _active.is_player_controlled:
		player_turn_ended.emit()
	if _active:
		_active.tick_effects()
		_active.consume_atb(atb_after)
		_active = null
	_state = BattleState.TICKING


func _check_win_loss() -> void:
	var all_enemies_dead := enemies.all(func(e): return e.is_dead())
	var all_party_dead := party.all(func(p): return p.is_dead())

	if all_enemies_dead:
		_state = BattleState.ENDED
		battle_ended.emit(true)
	elif all_party_dead:
		_state = BattleState.ENDED
		battle_ended.emit(false)


# --- Target cursor: a finger rendered on the targeted sprite (FF-style) ---

func _clear_target_cursors() -> void:
	for cursor in _target_cursors:
		cursor.queue_free()
	_target_cursors.clear()


func _build_hand_texture() -> ImageTexture:
	var h: int = HAND_BITMAP.size()
	var w: int = HAND_BITMAP[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	for y in range(h):
		var row: String = HAND_BITMAP[y]
		for x in range(row.length()):
			match row[x]:
				"#":
					img.set_pixel(x, y, Color.WHITE)
				"X":
					img.set_pixel(x, y, Color.BLACK)
	return ImageTexture.create_from_image(img)


func _add_target_cursor(container: Node2D, idx: int) -> void:
	if idx < 0 or idx >= container.get_child_count():
		return
	var sprite: Node2D = container.get_child(idx)
	var hand := Sprite2D.new()
	hand.texture = _hand_texture
	hand.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Parent to a dedicated layer (not the sprite container, whose child order the
	# damage-number/flash code indexes by enemy index).
	hand.position = container.position + sprite.position + TARGET_CURSOR_OFFSET
	_cursor_layer.add_child(hand)
	_target_cursors.append(hand)


func _on_enemy_target_cursor(combatant: Combatant) -> void:
	_clear_target_cursors()
	if combatant != null:
		_add_target_cursor($EnemyContainer, enemies.find(combatant))


func _on_party_target_cursor(combatant: Combatant) -> void:
	_clear_target_cursors()
	if combatant != null:
		_add_target_cursor($PartyContainer, party.find(combatant))


func _on_enemy_group_cursor(active: bool) -> void:
	_clear_target_cursors()
	if active:
		for i in range(enemies.size()):
			if enemies[i].is_alive():
				_add_target_cursor($EnemyContainer, i)


func _on_party_group_cursor(active: bool) -> void:
	_clear_target_cursors()
	if active:
		for i in range(mini(party.size(), $PartyContainer.get_child_count())):
			if party[i].is_alive():
				_add_target_cursor($PartyContainer, i)


# Spawns the ability's cost numbers above the caster. Each cost is drawn only
# when non-zero, so a free ability shows nothing and a PP-only ability shows no
# phantom HP 0.
func _spawn_ability_cost_numbers(actor: Combatant, ability: Ability) -> void:
	var sprite := _sprite_of(actor)
	if sprite == null:
		return
	if ability.pp_cost > 0:
		_spawn_damage_number(-ability.pp_cost, sprite, CostColors.PP)
	if ability.hp_cost > 0:
		_spawn_damage_number(-ability.hp_cost, sprite, CostColors.HP)


func _spawn_damage_number(amount: int, container: Node2D, color: Color = Color.WHITE) -> void:
	var label := Label.new()
	label.text = str(amount)
	label.modulate = color
	label.position = DAMAGE_NUMBER_SPAWN_OFFSET
	label.add_theme_font_size_override("font_size", DAMAGE_NUMBER_FONT_SIZE)
	container.add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y",
		DAMAGE_NUMBER_SPAWN_OFFSET.y - DAMAGE_NUMBER_FLOAT_DIST, DAMAGE_NUMBER_DURATION)
	tween.tween_property(label, "modulate:a", 0.0, DAMAGE_NUMBER_DURATION)
	tween.finished.connect(label.queue_free)


func _on_combatant_updated(combatant: Combatant) -> void:
	var idx := party.find(combatant)
	if idx < 0:
		return
	$PartyContainer.get_child(idx).modulate.a = 0.4 if combatant.is_dead() else 1.0


## AC5 (#186): an arena retry re-runs the same scenario with a fresh roster.
## BattleScene reads PartyManager by reference, so a plain reload would re-enter
## the fight with the dead combatants. Only arena launches set scenario_id, so
## the branch below keeps that reload byte-for-byte for story battles: rebuilding
## a story party is issue #160 and out of scope here. A stale id (the .tres was
## deleted since launch) falls back to the same plain reload with a warning.
func _on_retry_requested() -> void:
	if BattleContext.scenario_id != "":
		var scenario := ArenaScenarios.find_by_id(BattleContext.scenario_id)
		if scenario != null:
			_restart_scenario(scenario)
			return
		push_warning("BattleScene: unknown arena scenario '%s' — retrying with the current roster"
			% BattleContext.scenario_id)
	SceneManager.change_scene(BATTLE_SCENE)


## Re-run `scenario` after a defeat. force_reset is deliberate: with
## reset_on_launch = false the scenario only means "carry attrition between won
## fights". A defeat ends the gauntlet, and retrying it with a dead party is
## never the useful behaviour.
func _restart_scenario(scenario: ArenaScenario) -> void:
	ArenaController.prepare_launch(scenario, true)
	SceneManager.change_scene(BATTLE_SCENE)


func _on_battle_ended(victory: bool) -> void:
	_action_menu.hide()
	_close_target_selection()
	if victory:
		# Every enemy is dead on victory; sum their bounties.
		var total_xp: int = 0
		for e: Combatant in enemies:
			total_xp += e.xp_reward
		var survivors: Array[Combatant] = party.filter(
			func(p: Combatant) -> bool: return p.is_alive())
		var leveled := PartyManager.award_xp(survivors, total_xp)
		PartyManager.remove_temporary_members()
		_victory_label.text = build_victory_text(total_xp, leveled)
		_victory_label.show()
		await get_tree().create_timer(VICTORY_DELAY).timeout
		if is_inside_tree():
			var target := BattleContext.return_scene if BattleContext.return_scene != "" else WORLD_SCENE
			SceneManager.change_scene(target, BattleContext.return_spawn)
	else:
		_defeat_label.show()
		_defeat_menu.show()
