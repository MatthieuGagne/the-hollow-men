# Unified Action Model Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use the project `executing-plans` skill (NOT superpowers:executing-plans) to implement this plan task-by-task.

**Goal:** Every battle action — player or enemy — flows Decide → `BattleAction` → `ActionResolver` → `ActionOutcome` → present + log, with one emit point for `action_resolved` (#187, absorbs #181, #183, #178).

**Architecture:** Player input and `EnemyAI.choose()` both produce a `BattleAction` (actor, ability, recipients) and never mutate combatants. `ActionResolver.resolve()` is the only code that applies effects; it pays the cost, captures pre-hit HP, applies every effect, and returns an `ActionOutcome`. `BattleScene._perform()` adds summons, emits the log entry at resolve time, then `_present()` plays identical side-mirrored visuals (lunge if damaging, number, flash). Attacks and the AI's buffs/debuffs/summons become `Ability` data; every `AbilityEffect` is a pure calculator.

**Tech Stack:** Godot 4.7, GDScript, GUT.

## Open questions (must resolve before starting)

None — settled in grilling (scope 1, attacks-as-abilities A, symmetric presentation A, test rewrite A, pure effects A, log at resolve A).

**Conventions used below**
- Test command for one file: `$godot = & ./scripts/godot_path.ps1; & $godot --headless -s addons/gut/gut_cmdln.gd -gtest=res://tests/<file>.gd`
- Full gate: `make test`
- Enum ints in `.tres`: `Ability.TargetMode` SELF=0 ONE_ALLY=1 ALL_ALLIES=2 ONE_ENEMY=3 ALL_ENEMIES=4; `DamageEffect.Kind` PHYSICAL=0 PIERCING=1; `StatusEffect.StatAxis` DEF=0.
- Visible log changes this PR makes (all intended): entries are stamped at resolve time; Hold the Line logs every living ally as a target; Mark Target logs its target; Summon Backup logs the summoner as its (SELF) target.

---

## Batch 1 — Domain layer (nothing wired into BattleScene yet)

### Task 1: Pure DrainEffect + data-only PressureEffect

**Files:**
- Modify: `scripts/battle/drain_effect.gd`, `scripts/battle/pressure_effect.gd`, `scripts/battle/ability_effect.gd`, `scripts/battle/battle_scene.gd` (`_apply_nondamage_effects_to` only — temporary until Task 5 deletes it)
- Test: `tests/test_drain_effect.gd`, `tests/test_pressure_effect.gd`

**Depends on:** none
**Parallelizable with:** Task 2
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, rpg

**Step 1: Rewrite the tests as pure-calculator tests**

`tests/test_drain_effect.gd` (whole file):

```gdscript
extends GutTest


func _combatant(max_hp: int, max_pp: int, def_stat: int) -> Combatant:
	var d := CharacterDefinition.new()
	d.max_hp = max_hp
	d.max_pp = max_pp
	d.def_stat = def_stat
	return Combatant.from_definition(d)


func _drain(amount: int) -> DrainEffect:
	var e := DrainEffect.new()
	e.amount = amount
	return e


func test_drain_against_a_pp_target_is_pp_loss_only() -> void:
	var target := _combatant(100, 40, 10)
	assert_eq(_drain(15).pp_loss(target), 15)
	assert_eq(_drain(15).hp_loss(target), 0, "a PP target never bleeds")


func test_drain_against_a_zero_pp_target_is_hp_loss_only() -> void:
	var target := _combatant(100, 0, 999)
	assert_eq(_drain(15).pp_loss(target), 0)
	assert_eq(_drain(15).hp_loss(target), 15, "DEF 999 must not reduce rerouted drain")


func test_drain_calculation_does_not_mutate() -> void:
	var target := _combatant(100, 40, 10)
	_drain(15).pp_loss(target)
	_drain(15).hp_loss(target)
	assert_eq(target.current_pp, 40)
	assert_eq(target.current_hp, 100)
```

`tests/test_pressure_effect.gd`: delete the file (both tests exercised `resolve()`; the behaviour moves to `test_action_resolver.gd` in Task 3).

**Step 2: Run test to verify it fails**

Run: `-gtest=res://tests/test_drain_effect.gd` → FAIL (`pp_loss` not found).

**Step 3: Implementation**

`scripts/battle/drain_effect.gd`:

```gdscript
# scripts/battle/drain_effect.gd
class_name DrainEffect
extends AbilityEffect

# Psychic Drain — the entity's damage type. Normally eats PP. Against a target
# with no PP bar there is nothing to skim, so it takes the same amount out of
# HP and ignores DEF: they bleed for it instead of going dry.
@export var amount: int = 0


func pp_loss(target: Combatant) -> int:
	return amount if target.uses_pp() else 0


func hp_loss(target: Combatant) -> int:
	return 0 if target.uses_pp() else amount
```

`scripts/battle/pressure_effect.gd`: delete `func resolve(...)` (keep the two exports and the header comment).

`scripts/battle/ability_effect.gd` header becomes:

```gdscript
# Abstract base for ability effects. Every effect is data or a pure calculator:
# it says *what* an action would do and never mutates a combatant.
# ActionResolver is the only code that applies effects.
```

Temporary bridge in `battle_scene.gd::_apply_nondamage_effects_to` (deleted in Task 5):

```gdscript
		elif effect is DrainEffect:
			recipient.drain_pp(effect.pp_loss(recipient))
			if effect.hp_loss(recipient) > 0:
				recipient.take_damage(effect.hp_loss(recipient))
		elif effect is PressureEffect:
			if effect.consumes:
				recipient.consume_pressure()
			else:
				recipient.add_pressure(effect.stacks)
```

**Step 4:** Run `test_drain_effect.gd` and `test_battle_scene.gd` → PASS (`test_drain_effect_dispatches…` / `test_pressure_effect_dispatches…` still green through the bridge).

**Step 5: Refactor checkpoint** — `hp_loss` calls `uses_pp()` twice in the bridge; acceptable, bridge is deleted in Task 5.

**Step 6: Commit** — `refactor(battle): DrainEffect and PressureEffect stop mutating (#183)`

---

### Task 2: Attacks are Abilities

**Files:**
- Create: `characters/abilities/attack.tres`
- Modify: `scripts/battle/combatant_definition.gd`, `scripts/battle/combatant.gd`, `scripts/battle/ability.gd`, `characters/enemies/security_captain.tres`, `characters/enemies/territory_enforcer.tres`
- Test: `tests/test_ability.gd`

**Depends on:** none
**Parallelizable with:** Task 1
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-resources, rpg

**Step 1: Failing tests** (append to `tests/test_ability.gd`):

```gdscript
func test_combatants_default_to_the_shared_attack() -> void:
	var reid := Combatant.from_definition(load("res://characters/reid.tres"))
	var shade := Combatant.from_definition(load("res://characters/enemies/shade.tres"))
	assert_eq(reid.attack.ability_name, "Attack")
	assert_same(reid.attack, shade.attack, "both sides share one default attack")
	assert_eq(reid.attack.target_mode, Ability.TargetMode.ONE_ENEMY)


func test_expected_damage_is_plain_mitigation_for_the_default_attack() -> void:
	var shade := Combatant.from_definition(load("res://characters/enemies/shade.tres"))
	var reid := Combatant.from_definition(load("res://characters/reid.tres"))
	assert_eq(shade.attack.expected_damage(shade, reid), Combatant.mitigate(45, 30))


func test_security_captain_attack_pierces_at_double_power() -> void:
	var captain := Combatant.from_definition(load("res://characters/enemies/security_captain.tres"))
	for def_ in [0, 40, 200]:
		var d := CombatantDefinition.new()
		d.def_stat = def_
		assert_eq(captain.attack.expected_damage(captain, Combatant.from_definition(d)), 76,
			"STR 38 x2.0, DEF %d ignored" % def_)


func test_territory_enforcer_attack_is_one_and_a_half_power() -> void:
	var enforcer := Combatant.from_definition(load("res://characters/enemies/territory_enforcer.tres"))
	var d := CombatantDefinition.new()
	d.def_stat = 40
	# round(35*40/80)=18 -> x1.5 = 27
	assert_eq(enforcer.attack.expected_damage(enforcer, Combatant.from_definition(d)), 27)
```

**Step 2:** Run `-gtest=res://tests/test_ability.gd` → FAIL (`attack` not found).

**Step 3: Implementation**

`characters/abilities/attack.tres`:

```
[gd_resource type="Resource" script_class="Ability" load_steps=4 format=3]

[ext_resource type="Script" path="res://scripts/battle/ability.gd" id="1_ability"]
[ext_resource type="Script" path="res://scripts/battle/damage_effect.gd" id="2_damage"]

[sub_resource type="Resource" id="damage_attack"]
script = ExtResource("2_damage")
kind = 0
power = 1.0

[resource]
script = ExtResource("1_ability")
ability_name = "Attack"
target_mode = 3
effects = Array[AbilityEffect]([SubResource("damage_attack")])
```

`combatant_definition.gd` — add after `sigil_type`:

```gdscript
## Basic attack. Null uses the shared characters/abilities/attack.tres.
@export var attack: Ability = null
```

`combatant.gd` — add after the `abilities` property:

```gdscript
const DEFAULT_ATTACK_PATH: String = "res://characters/abilities/attack.tres"
static var _default_attack: Ability = null

var attack: Ability:
	get:
		if def.attack != null:
			return def.attack
		if _default_attack == null:
			_default_attack = load(DEFAULT_ATTACK_PATH)
		return _default_attack
```

`ability.gd` — append:

```gdscript
## Deterministic damage this ability would deal: the sum of its DamageEffects,
## no variance. Used by the balance report and balance tests.
func expected_damage(user: Combatant, target: Combatant) -> int:
	var total: int = 0
	for effect in effects:
		if effect is DamageEffect:
			total += effect.compute(user, target)
	return total
```

`security_captain.tres` — add ext_resources `ability.gd` (`3_ability`) and `damage_effect.gd` (`4_damage`), and before `[resource]`:

```
[sub_resource type="Resource" id="damage_override"]
script = ExtResource("4_damage")
kind = 1
power = 2.0

[sub_resource type="Resource" id="attack_override"]
script = ExtResource("3_ability")
ability_name = "Attack"
target_mode = 3
effects = Array[AbilityEffect]([SubResource("damage_override")])
```

and `attack = SubResource("attack_override")` in `[resource]`. `territory_enforcer.tres` — same shape with ids `damage_shakedown` (`kind = 0`, `power = 1.5`) / `attack_shakedown`. Leave the AI `power`/`pierces_defense` lines for now (Task 6 deletes them).

**Step 4:** Run `test_ability.gd` → PASS.

**Step 5: Refactor checkpoint** — default attack is data, not code; per-enemy override is one `.tres` field. Generalizes.

**Step 6: Commit** — `feat(battle): attacks are Ability data on both sides`

---

### Task 3: BattleAction, ActionHit, ActionOutcome, ActionResolver

**Files:**
- Create: `scripts/battle/battle_action.gd`, `scripts/battle/action_hit.gd`, `scripts/battle/action_outcome.gd`, `scripts/battle/action_resolver.gd`
- Modify: `scripts/battle/combatant.gd` (add `remove_effect`)
- Test: `tests/test_action_resolver.gd`

**Depends on:** Task 1, Task 2
**Parallelizable with:** none — consumes Task 1's calculators and Task 2's `attack`.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, rpg

**Step 1: Failing test** — `tests/test_action_resolver.gd`:

```gdscript
extends GutTest

const MARK := "mark_target"


func _c(str_stat: int, def_stat: int, max_pp: int = 0, hp: int = 100) -> Combatant:
	var d := CombatantDefinition.new()
	d.str_stat = str_stat
	d.def_stat = def_stat
	d.max_pp = max_pp
	d.max_hp = hp
	return Combatant.from_definition(d)


func _ability(effects: Array[AbilityEffect], pp_cost: int = 0) -> Ability:
	var a := Ability.new()
	a.ability_name = "Test"
	a.pp_cost = pp_cost
	a.effects = effects
	return a


func _act(actor: Combatant, ability: Ability, target: Combatant) -> ActionOutcome:
	var r: Array[Combatant] = [target]
	return ActionResolver.resolve(BattleAction.new(actor, ability, r))


func _status(name: String, modifier: int) -> StatusEffect:
	var s := StatusEffect.new()
	s.effect_name = name
	s.stat = StatusEffect.StatAxis.DEF
	s.modifier = modifier
	s.duration = 99
	return s


func test_attack_resolves_the_same_in_both_directions() -> void:
	# STR 45 vs DEF 15 -> 33 -> [29, 36], whichever side attacks.
	for _i in range(50):
		var a := _c(45, 15)
		var b := _c(45, 15)
		var out := _act(a, a.attack, b)
		assert_eq(out.hits[0].hp_before, 100)
		assert_between(out.hits[0].damage, 29, 36)
		assert_eq(b.current_hp, 100 - out.hits[0].damage)
		var back := _act(b, b.attack, a)
		assert_between(back.hits[0].damage, 29, 36)


func test_killing_blow_keeps_true_pre_hit_hp() -> void:
	var a := _c(45, 0)
	var b := _c(0, 0)
	b.current_hp = 1
	var out := _act(a, a.attack, b)
	assert_eq(out.hits[0].hp_before, 1)
	assert_eq(b.current_hp, 0)


func test_unpayable_cost_returns_null_and_changes_nothing() -> void:
	var a := _c(45, 0, 5)
	var b := _c(0, 0)
	var dmg := DamageEffect.new()
	assert_null(_act(a, _ability([dmg], 10), b))
	assert_eq(a.current_pp, 5)
	assert_eq(b.current_hp, 100)


func test_cost_is_paid_once() -> void:
	var a := _c(45, 0, 20)
	var b := _c(0, 0)
	_act(a, _ability([DamageEffect.new()], 7), b)
	assert_eq(a.current_pp, 13)


func test_damage_hit_consumes_mark_target() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status(MARK, -6))
	var out := _act(a, a.attack, b)
	# Mark applied to the roll: effective DEF 4 -> 36 -> [32, 39]
	assert_between(out.hits[0].damage, 32, 39)
	assert_eq(b.active_effects.size(), 0, "first damaging hit spends the mark")


func test_damage_hit_keeps_other_statuses() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status("hold_the_line", 8))
	_act(a, a.attack, b)
	assert_eq(b.active_effects.size(), 1)


func test_rerouted_drain_is_damage_but_keeps_the_mark() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	b.apply_effect(_status(MARK, -6))
	var drain := DrainEffect.new()
	drain.amount = 15
	var out := _act(a, _ability([drain]), b)
	assert_eq(out.hits[0].damage, 15, "HP drain is presented as damage (#178)")
	assert_true(out.any_damage())
	assert_eq(b.current_hp, 85)
	assert_eq(b.active_effects.size(), 1, "drain ignores DEF, so it must not spend the mark (#183)")


func test_pp_drain_is_not_damage() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0, 40)
	var drain := DrainEffect.new()
	drain.amount = 15
	var out := _act(a, _ability([drain]), b)
	assert_eq(b.current_pp, 25)
	assert_false(out.any_damage())


func test_pressure_adds_and_consumes() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	var add := PressureEffect.new()
	add.stacks = 2
	_act(a, _ability([add]), b)
	assert_eq(b.pressure, 2)
	var spend := PressureEffect.new()
	spend.consumes = true
	_act(a, _ability([spend]), b)
	assert_eq(b.pressure, 0)


func test_heal_restores_hp_and_is_not_damage() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	b.current_hp = 40
	var heal := HealEffect.new()
	heal.amount = 20
	var out := _act(a, _ability([heal]), b)
	assert_gt(b.current_hp, 40)
	assert_false(out.any_damage())


func test_status_is_applied_as_a_copy() -> void:
	var a := _c(0, 0)
	var b := _c(0, 0)
	var apply := ApplyStatusEffect.new()
	apply.status = _status("hold_the_line", 8)
	_act(a, _ability([apply]), b)
	assert_eq(b.active_effects.size(), 1)
	assert_ne(b.active_effects[0], apply.status, "the authored status is never shared")


func test_summon_is_reported_not_added() -> void:
	var a := _c(0, 0)
	var summon := SummonEffect.new()
	summon.enemy_id = "block_captain"
	var out := _act(a, _ability([summon]), a)
	assert_eq(out.summoned.size(), 1)
	assert_eq(out.summoned[0].id, "block_captain")


func test_aoe_records_every_recipient() -> void:
	var a := _c(45, 0)
	var r: Array[Combatant] = [_c(0, 0), _c(0, 0), _c(0, 0)]
	var out := ActionResolver.resolve(BattleAction.new(a, a.attack, r))
	assert_eq(out.hits.size(), 3)
	for h: ActionHit in out.hits:
		assert_eq(h.hp_before, 100)
		assert_lt(h.target.current_hp, 100)


func test_roll_damage_respects_effective_def() -> void:
	var a := _c(40, 0)
	var b := _c(0, 10)
	b.apply_effect(_status("hold_the_line", 20))
	# Effective DEF 30 -> 23 -> [20, 25]
	for _i in range(100):
		assert_between(ActionResolver.roll_damage(a.attack, a, b), 20, 25)


func test_roll_damage_floor_is_one() -> void:
	var a := _c(5, 0)
	var b := _c(0, 100)
	for _i in range(50):
		assert_gte(ActionResolver.roll_damage(a.attack, a, b), 1)
```

**Step 2:** Run `-gtest=res://tests/test_action_resolver.gd` → FAIL (classes missing).

**Step 3: Implementation**

`scripts/battle/battle_action.gd`:

```gdscript
class_name BattleAction
extends RefCounted

## Decide-step output: who does what to whom. Built by player input or
## EnemyAI.choose(); never mutates anything itself.
var actor: Combatant
var ability: Ability
var recipients: Array[Combatant]


func _init(p_actor: Combatant, p_ability: Ability, p_recipients: Array[Combatant]) -> void:
	actor = p_actor
	ability = p_ability
	recipients = p_recipients
```

`scripts/battle/action_hit.gd`:

```gdscript
class_name ActionHit
extends RefCounted

## What one resolved action did to one recipient.
var target: Combatant
## HP captured before any effect applied (never reconstructed from damage).
var hp_before: int
## HP lost to DamageEffects and rerouted drain. Presented as a damage number.
var damage: int = 0


func _init(p_target: Combatant) -> void:
	target = p_target
	hp_before = p_target.current_hp
```

`scripts/battle/action_outcome.gd`:

```gdscript
class_name ActionOutcome
extends RefCounted

## What one resolved BattleAction did. Built only by ActionResolver; read by
## BattleScene for the log and the presentation.
var actor: Combatant
var ability: Ability
var hits: Array[ActionHit] = []
## Combatants the action brought in; BattleScene adds them to the field.
var summoned: Array[Combatant] = []


func any_damage() -> bool:
	return hits.any(func(h: ActionHit) -> bool: return h.damage > 0)
```

`scripts/battle/action_resolver.gd`:

```gdscript
class_name ActionResolver
extends RefCounted

## The only code that mutates combatants for an action. No nodes, no tweens.

## Spent by the first DamageEffect hit that benefits from it.
const MARK_TARGET: String = "mark_target"


## Pays the cost, then applies every effect to every recipient in authored
## order. Returns null and changes nothing when the cost cannot be paid.
static func resolve(action: BattleAction) -> ActionOutcome:
	if not action.actor.pay_cost(action.ability):
		return null
	var outcome := ActionOutcome.new()
	outcome.actor = action.actor
	outcome.ability = action.ability
	for r: Combatant in action.recipients:
		outcome.hits.append(_apply(action, r, outcome))
	return outcome


## Sum of the ability's DamageEffects against `target`, each rolled with variance.
static func roll_damage(ability: Ability, user: Combatant, target: Combatant) -> int:
	var total: int = 0
	for effect in ability.effects:
		if effect is DamageEffect:
			total += Combatant.apply_damage_variance(effect.compute(user, target))
	return total


static func _apply(action: BattleAction, r: Combatant, outcome: ActionOutcome) -> ActionHit:
	var hit := ActionHit.new(r)
	var dmg: int = roll_damage(action.ability, action.actor, r)
	if dmg > 0:
		r.take_damage(dmg)
		r.remove_effect(MARK_TARGET)
		hit.damage += dmg
	for effect in action.ability.effects:
		if effect is HealEffect:
			r.heal(effect.compute_heal(action.actor, r))
		elif effect is ApplyStatusEffect:
			var inst: StatusEffect = effect.make_instance()
			if inst != null:
				r.apply_effect(inst)
		elif effect is SummonEffect:
			var summoned: Combatant = effect.make_summon()
			if summoned != null:
				outcome.summoned.append(summoned)
		elif effect is DrainEffect:
			r.drain_pp(effect.pp_loss(r))
			var bled: int = effect.hp_loss(r)
			if bled > 0:
				r.take_damage(bled)
				hit.damage += bled
		elif effect is PressureEffect:
			if effect.consumes:
				r.consume_pressure()
			else:
				r.add_pressure(effect.stacks)
	return hit
```

`combatant.gd` — add after `apply_effect`:

```gdscript
func remove_effect(effect_name: String) -> void:
	for i in range(active_effects.size() - 1, -1, -1):
		if active_effects[i].effect_name == effect_name:
			active_effects.remove_at(i)
```

**Step 4:** Run `test_action_resolver.gd` → PASS. (`take_damage` still strips the mark until Task 6 — the drain/mark test is expected to FAIL until then; mark it `pending("enabled in Task 6")` now and remove the pending call in Task 6.)

**Step 5: Refactor checkpoint** — no side-specific branch anywhere in the resolver; N recipients and N effects handled.

**Step 6: Commit** — `feat(battle): ActionResolver — one domain path for every action (#187)`

#### Parallel Execution Groups — Smoketest Checkpoint 1

| Group | Tasks | Notes |
|-------|-------|-------|
| A (parallel) | Task 1, Task 2 | Disjoint files (Task 1 touches battle_scene.gd's bridge only; Task 2 does not touch it) |
| B (sequential) | Task 3 | Uses Task 1 calculators and Task 2 `attack`; also edits combatant.gd after Task 2 |

### Smoketest Checkpoint 1 — game unchanged

**Step 1:** `git fetch origin && git merge origin/master`
**Step 2:** `make test` → all green.
**Step 3:** Launch via the `run` skill; F11 → Arena → any scenario.
**Step 4:** User confirms combat plays exactly as before (nothing is wired yet).

---

## Batch 2 — Cutover

### Task 4: EnemyAI becomes a chooser; enemy moves become Ability data

**Files:**
- Modify: `scripts/battle/enemy_ai.gd`, `scripts/battle/ai/block_captain_ai.gd`, `scripts/battle/ai/territory_enforcer_ai.gd`, `scripts/battle/enemy_definition.gd`, `scripts/battle/combatant.gd`, `characters/enemies/block_captain.tres`, `characters/enemies/territory_enforcer.tres`
- Test: create `tests/test_enemy_ai.gd`; modify `tests/test_territory_enforcer_ai.gd`, `tests/test_summon_effect.gd`

**Depends on:** Task 3
**Parallelizable with:** none — Task 5 consumes `choose()`; both edit enemy-path behaviour in lockstep.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-resources, ai-behavior-trees-utility-ai

**Step 1: Failing tests** — `tests/test_enemy_ai.gd`:

```gdscript
extends GutTest


func _load(path: String) -> Combatant:
	return Combatant.from_definition(load(path))


func _reid() -> Combatant:
	return _load("res://characters/reid.tres")


func _hp(group: Array[Combatant]) -> Array:
	return group.map(func(c: Combatant) -> int: return c.current_hp)


func test_base_ai_attacks_a_living_opponent_without_mutating() -> void:
	var shade := _load("res://characters/enemies/shade.tres")
	var party: Array[Combatant] = [_reid(), _reid()]
	party[0].current_hp = 0
	var allies: Array[Combatant] = [shade]
	for _i in range(30):
		var action := shade.ai.choose(shade, allies, party)
		assert_eq(action.ability, shade.attack)
		assert_eq(action.recipients.size(), 1)
		assert_eq(action.recipients[0], party[1], "downed members are never picked")
	assert_eq(_hp(party), [0, party[1].max_hp], "choose() never changes HP")


func test_base_ai_passes_when_no_opponent_lives() -> void:
	var shade := _load("res://characters/enemies/shade.tres")
	var party: Array[Combatant] = [_reid()]
	party[0].current_hp = 0
	var allies: Array[Combatant] = [shade]
	assert_null(shade.ai.choose(shade, allies, party))


func test_captain_rallies_first_then_marks_then_attacks() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var rally := captain.ai.choose(captain, allies, party)
	assert_eq(rally.ability.ability_name, "Hold the Line")
	assert_eq(rally.recipients, allies)
	ActionResolver.resolve(rally)
	var mark := captain.ai.choose(captain, allies, party)
	assert_eq(mark.ability.ability_name, "Mark Target")
	assert_eq(mark.recipients, party)
	ActionResolver.resolve(mark)
	assert_eq(captain.ai.choose(captain, allies, party).ability, captain.attack)


func test_hold_the_line_raises_ally_def_through_the_resolver() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var before := captain.get_effective_stat(StatusEffect.StatAxis.DEF)
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	assert_eq(captain.get_effective_stat(StatusEffect.StatAxis.DEF), before + 8)


func test_mark_target_lowers_def_through_the_resolver() -> void:
	var captain := _load("res://characters/enemies/block_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	var before := party[0].get_effective_stat(StatusEffect.StatAxis.DEF)
	ActionResolver.resolve(captain.ai.choose(captain, allies, party))
	assert_lt(party[0].get_effective_stat(StatusEffect.StatAxis.DEF), before)


func test_security_captain_opens_with_its_piercing_attack() -> void:
	var captain := _load("res://characters/enemies/security_captain.tres")
	var allies: Array[Combatant] = [captain]
	var party: Array[Combatant] = [_reid()]
	var action := captain.ai.choose(captain, allies, party)
	assert_eq(action.ability, captain.attack, "no setup turn (#199)")
	var out := ActionResolver.resolve(action)
	assert_between(out.hits[0].damage, 68, 83, "STR 38 x2.0, DEF ignored")
```

`tests/test_territory_enforcer_ai.gd` — replace `test_enforcer_summons_via_definition_summon` with:

```gdscript
func _enforcer_vs(party_size: int) -> Array:
	var enforcer := Combatant.from_definition(GameData.get_definition("territory_enforcer"))
	var party: Array[Combatant] = []
	for _i in range(party_size):
		party.append(Combatant.from_definition(GameData.get_definition("reid")))
	var allies: Array[Combatant] = [enforcer]
	return [enforcer, allies, party]


func test_outnumbered_enforcer_calls_backup_once() -> void:
	var s := _enforcer_vs(2)
	var enforcer: Combatant = s[0]
	var action: BattleAction = enforcer.ai.choose(enforcer, s[1], s[2])
	assert_eq(action.ability.ability_name, "Summon Backup")
	var out := ActionResolver.resolve(action)
	assert_eq(out.summoned.size(), 1)
	assert_eq(out.summoned[0].id, "block_captain", "id comes from the .tres SummonEffect")
	assert_eq(enforcer.ai.choose(enforcer, s[1], s[2]).ability, enforcer.attack,
		"backup is called once per enforcer")


func test_enforcer_attacks_when_not_outnumbered() -> void:
	var s := _enforcer_vs(1)
	var enforcer: Combatant = s[0]
	assert_eq(enforcer.ai.choose(enforcer, s[1], s[2]).ability, enforcer.attack)
```

Keep `test_enforcer_summon_id_not_in_script` as is.
`tests/test_summon_effect.gd` — delete the two tests that read `def.summon` / `c.summon` (lines 20–31).

**Step 2:** Run `test_enemy_ai.gd`, `test_territory_enforcer_ai.gd` → FAIL (`choose` missing).

**Step 3: Implementation**

`scripts/battle/enemy_ai.gd` — keep `power`, `pierces_defense`, `base_damage`, `attack_damage` until Task 6; replace `attack_result` and `resolve_action` with:

```gdscript
## Decide step only: what this enemy does this turn. Never mutates a combatant
## except the actor's own ai_state bookkeeping. Null passes the turn.
func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	var target := random_living(opponents)
	if target == null:
		return null
	var r: Array[Combatant] = [target]
	return BattleAction.new(actor, actor.attack, r)


static func living(group: Array[Combatant]) -> Array[Combatant]:
	var out: Array[Combatant] = []
	out.assign(group.filter(func(c: Combatant) -> bool: return c.is_alive()))
	return out


static func random_living(group: Array[Combatant]) -> Combatant:
	var alive := living(group)
	return null if alive.is_empty() else alive[randi() % alive.size()]


## effect_name of the first status `ability` applies, so AI checks read the
## same data the ability writes.
static func status_name(ability: Ability) -> String:
	for effect in ability.effects:
		if effect is ApplyStatusEffect and effect.status != null:
			return effect.status.effect_name
	return ""


static func has_status(c: Combatant, effect_name: String) -> bool:
	return c.active_effects.any(func(e: StatusEffect) -> bool: return e.effect_name == effect_name)
```

`scripts/battle/ai/block_captain_ai.gd`:

```gdscript
class_name BlockCaptainAI
extends EnemyAI

## Hold the Line (ALL_ALLIES DEF buff) while no ally holds it, then Mark Target
## (ONE_ENEMY DEF debuff) while no opponent is marked, then the basic attack.
@export var rally: Ability
@export var mark: Ability


func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	var side := living(allies)
	var rally_name := status_name(rally)
	if not side.any(func(c: Combatant) -> bool: return has_status(c, rally_name)):
		return BattleAction.new(actor, rally, side)
	var mark_name := status_name(mark)
	if not living(opponents).any(func(c: Combatant) -> bool: return has_status(c, mark_name)):
		var target := random_living(opponents)
		if target == null:
			return null
		var r: Array[Combatant] = [target]
		return BattleAction.new(actor, mark, r)
	return super.choose(actor, allies, opponents)
```

`scripts/battle/ai/territory_enforcer_ai.gd`:

```gdscript
class_name TerritoryEnforcerAI
extends EnemyAI

## Outnumbered and not yet reinforced: Call Backup (a SELF SummonEffect
## ability). Otherwise the basic attack.
@export var call_backup: Ability

const BACKUP_CALLED: String = "backup_called"


func choose(actor: Combatant, allies: Array[Combatant], opponents: Array[Combatant]) -> BattleAction:
	if call_backup != null and not actor.ai_state.get(BACKUP_CALLED, false) \
			and living(allies).size() < living(opponents).size():
		actor.ai_state[BACKUP_CALLED] = true
		var me: Array[Combatant] = [actor]
		return BattleAction.new(actor, call_backup, me)
	return super.choose(actor, allies, opponents)
```

`enemy_definition.gd`: delete `@export var summon`. `combatant.gd`: delete the `summon` property.

`block_captain.tres` — ext_resources add `ability.gd` (`3_ability`), `apply_status_effect.gd` (`4_apply`), `status_effect.gd` (`5_status`); sub_resources (before `ai_captain`):

```
[sub_resource type="Resource" id="status_hold_the_line"]
script = ExtResource("5_status")
effect_name = "hold_the_line"
stat = 0
modifier = 8
duration = 2

[sub_resource type="Resource" id="apply_hold_the_line"]
script = ExtResource("4_apply")
status = SubResource("status_hold_the_line")

[sub_resource type="Resource" id="ability_hold_the_line"]
script = ExtResource("3_ability")
ability_name = "Hold the Line"
target_mode = 2
effects = Array[AbilityEffect]([SubResource("apply_hold_the_line")])

[sub_resource type="Resource" id="status_mark_target"]
script = ExtResource("5_status")
effect_name = "mark_target"
stat = 0
modifier = -6
duration = 99

[sub_resource type="Resource" id="apply_mark_target"]
script = ExtResource("4_apply")
status = SubResource("status_mark_target")

[sub_resource type="Resource" id="ability_mark_target"]
script = ExtResource("3_ability")
ability_name = "Mark Target"
target_mode = 3
effects = Array[AbilityEffect]([SubResource("apply_mark_target")])
```

and `ai_captain` gains `rally = SubResource("ability_hold_the_line")` / `mark = SubResource("ability_mark_target")`.

`territory_enforcer.tres` — move `summon_backup` above `ai_enforcer`, add:

```
[sub_resource type="Resource" id="ability_summon_backup"]
script = ExtResource("4_ability")
ability_name = "Summon Backup"
target_mode = 0
effects = Array[AbilityEffect]([SubResource("summon_backup")])
```

(`4_ability` = the `ability.gd` ext_resource added in Task 2 — reuse its id), set `call_backup = SubResource("ability_summon_backup")` on `ai_enforcer`, delete `summon = SubResource("summon_backup")` from `[resource]`.

**Step 4:** Run `test_enemy_ai.gd`, `test_territory_enforcer_ai.gd`, `test_summon_effect.gd` → PASS. (BattleScene's enemy sites are broken until Task 5 — do not run the scene suites here.)

**Step 5: Refactor checkpoint** — no ability names or ids in AI scripts; status names are read from the ability data.

**Step 6: Commit** — `feat(battle): EnemyAI only chooses; enemy moves are Ability data (#181)`

---

### Task 5: BattleScene cutover — `_perform` / `_present` / one emit

**Files:**
- Modify: `scripts/battle/battle_scene.gd`
- Test: `tests/test_battle_scene.gd`, `tests/test_battle_scene_action_log.gd`, `tests/test_battle_log_integration.gd`

**Depends on:** Task 4
**Parallelizable with:** none — single owner of battle_scene.gd and its suites.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-nodes-scenes, godot-animation, godot-signals-groups, game-feel

**Step 1: Failing tests**

Add to `tests/test_battle_scene.gd`:

```gdscript
func test_enemy_lunges_toward_the_party_and_party_toward_enemies() -> void:
	assert_gt(_scene._lunge_x(_scene.enemies[0]), 0.0, "enemies stand left, lunge right")
	assert_lt(_scene._lunge_x(_scene.party[0]), 0.0, "party stands right, lunges left")


func test_hit_flash_keeps_a_downed_members_dimmed_alpha() -> void:
	var sprite: Sprite2D = _scene.get_node("PartyContainer").get_child(0)
	sprite.modulate.a = 0.4
	_scene._start_hit_flash(sprite)
	await wait_seconds(0.4)
	assert_almost_eq(sprite.modulate.a, 0.4, 0.001)


func test_enemy_hit_on_party_spawns_a_damage_number() -> void:
	var party_sprite: Node = _scene.get_node("PartyContainer").get_child(0)
	var labels_before := party_sprite.get_child_count()
	_scene._begin_enemy_turn(_scene.enemies[0])
	await wait_seconds(0.1)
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
```

Delete from `tests/test_battle_scene.gd` (behaviour now covered in `test_enemy_ai.gd` / `test_action_resolver.gd` / `test_territory_enforcer_ai.gd`):
`test_select_enemy_target_excludes_downed_members`, `test_select_enemy_target_returns_null_when_all_downed`, `test_call_backup_adds_captain_when_enemies_outnumbered`, `test_call_backup_only_fires_once_per_enforcer`, `test_call_backup_not_called_when_enemies_equal_party`, `test_enforcer_shakedown_deals_damage_when_not_outnumbered`, `test_resolve_enemy_action_default_attacks_party`, `_make_captain_scene` + the four `test_captain_*` tests, `test_hold_the_line_raises_effective_def_during_combat`, `_make_security_captain_scene`, `test_security_captain_attacks_on_its_first_turn`, `test_security_captain_override_ignores_defense`, `test_territory_enforcer_attack_respects_defense`, `test_base_enemy_ai_matches_calculate_damage`.

Rename every `_enemy_attack_without_interrupting(` → `_enemy_free_action(` in `test_battle_scene.gd`, `test_battle_scene_action_log.gd`, `test_battle_log_integration.gd`.

In `tests/test_battle_scene_action_log.gd`:
- `test_enemy_free_action_reports_true_pre_hit_hp_on_killing_blow` / `test_enemy_turn_reports_true_pre_hit_hp_on_killing_blow`: message → `"pre-hit HP is captured by the resolver"`.
- `test_enforcer_summon_turn_emits_an_entry_with_no_target` → rename `test_enforcer_summon_turn_logs_the_summoner_as_target`; replace the last assertion with
  `assert_eq(entry["targets"].size(), 1)` and `assert_eq(entry["targets"][0]["name"], enforcer.character_name, "Summon Backup is a SELF ability")`.

**Step 2:** Run `test_battle_scene.gd`, `test_battle_scene_action_log.gd` → FAIL (`_lunge_x`, `_perform`, `_enemy_free_action` missing; enemy sites call removed `resolve_action`).

**Step 3: Implementation** (`scripts/battle/battle_scene.gd`)

Delete: `ATTACK_ACTION_NAME`, `_emit_action`, `_emit_enemy_result`, `_resolve_enemy_action`, `_select_enemy_target`, `_compute_damage_for`, `_apply_nondamage_effects_to`, `_perform_ability_on`, `_start_enemy_flash`.

Signal doc (line 14–16):

```gdscript
## One resolved action: {time: float, actor: String, action: String,
## targets: Array[Dictionary{name, hp_before, hp_after, hp_max}]}.
## Emitted only by _perform(), at resolve time; BattleLog is the only consumer.
```

Add constant: `const HOME_X: float = 0.0  # both containers place sprites at x = 0`

New core (place after `_check_win_loss`'s neighbours or after `log_target`):

```gdscript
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
	if lunges:
		await _tween_x(actor_sprite, _lunge_x(outcome.actor), LUNGE_DURATION)
	for hit: ActionHit in outcome.hits:
		combatant_updated.emit(hit.target)
		var sprite := _sprite_of(hit.target)
		if hit.damage > 0 and sprite != null:
			_spawn_damage_number(hit.damage, sprite)
			_start_hit_flash(sprite)
	_spawn_ability_cost_numbers(outcome.actor, outcome.ability)
	combatant_updated.emit(outcome.actor)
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
```

`_spawn_ability_cost_numbers` becomes:

```gdscript
func _spawn_ability_cost_numbers(actor: Combatant, ability: Ability) -> void:
	var sprite := _sprite_of(actor)
	if sprite == null:
		return
	if ability.pp_cost > 0:
		_spawn_damage_number(-ability.pp_cost, sprite, PP_COST_COLOR)
	if ability.hp_cost > 0:
		_spawn_damage_number(-ability.hp_cost, sprite, HP_COST_COLOR)
```

Enemy sites:

```gdscript
func _begin_enemy_turn(combatant: Combatant) -> void:
	_active = combatant
	_state = BattleState.ANIMATING
	var action := _choose_enemy_action(combatant)
	if action != null:
		await _perform(action)
	_end_turn()
	_check_win_loss()


## An enemy whose gauge fills while a party member is choosing acts without
## taking the screen: its visuals play, the menu stays live.
func _enemy_free_action(combatant: Combatant) -> void:
	var action := _choose_enemy_action(combatant)
	if action != null:
		_perform(action, false)
	combatant.tick_effects()
	combatant.consume_atb()


func _choose_enemy_action(combatant: Combatant) -> BattleAction:
	if combatant.ai == null:
		return null
	return combatant.ai.choose(combatant, enemies, party)
```

`_process`: `_enemy_attack_without_interrupting(combatant)` → `_enemy_free_action(combatant)`.

Player sites — one helper:

```gdscript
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
	_end_turn()
	_check_win_loss()
```

```gdscript
func _cast_self() -> void:
	var me: Array[Combatant] = [_active]
	_perform_player_turn(_selected_ability, me)
```

`confirm_party_target` — keep its first two guards; replace everything after them with:

```gdscript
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
```

`confirm_enemy_target` — keep the state/alive guards and cursor-clearing emits; replace from `# Ability: unified recipient resolution` to the end with:

```gdscript
	var ability: Ability = _selected_ability \
		if _pending_action == "ability" and _selected_ability != null else _active.attack
	var living: Array[Combatant] = enemies.filter(
		func(e: Combatant) -> bool: return e.is_alive())
	var recipients := resolve_recipients(ability.target_mode, _target_all,
		_active, target, [], living)
	_perform_player_turn(ability, recipients)
```

Rename `resolve_recipients` params `living_party` → `living_allies`, `living_enemies` → `living_opponents` (actor-relative; body unchanged).

**Step 4:** Run `test_battle_scene.gd`, `test_battle_scene_action_log.gd`, `test_battle_log_integration.gd`, `test_battle_scene_aoe.gd`, `test_battle_scene_switchable.gd`, `test_skip_turn.gd`, `test_target_resolution.gd` → PASS.

**Step 5: Refactor checkpoint** — grep: `action_resolved.emit` appears exactly once; no `take_damage`/`heal`/`apply_effect` call remains in `battle_scene.gd`.

**Step 6: Commit** — `refactor(battle): every action goes through _perform (#187, #178)`

---

### Task 6: Delete the old damage paths

**Files:**
- Modify: `scripts/battle/combatant.gd`, `scripts/battle/enemy_ai.gd`, `characters/enemies/security_captain.tres`, `characters/enemies/territory_enforcer.tres`, `tools/balance_report.gd`
- Test: `tests/test_combatant.gd`, `tests/test_damage_balance.gd`, `tests/test_action_resolver.gd`

**Depends on:** Task 5
**Parallelizable with:** none — edits combatant.gd/enemy_ai.gd that Task 5's code must no longer reference first.
**Skills:** godot-gdscript, godot-gdscript-headless-testing, test-driven-development, godot-resources, rpg

**Step 1: Update tests**
- `tests/test_action_resolver.gd`: remove the `pending(...)` line from `test_rerouted_drain_is_damage_but_keeps_the_mark` (it must now FAIL until Step 3).
- `tests/test_combatant.gd`:
  - In `test_calculate_damage_within_expected_range`, `test_calculate_damage_minimum_one`, `test_calculate_damage_uses_effective_stats`, `test_calculate_damage_mark_target_increases_damage`: replace `Combatant.calculate_damage(attacker, target)` with `ActionResolver.roll_damage(attacker.attack, attacker, target)` and rename `calculate_damage` → `attack_damage` in the four test names.
  - Replace `test_take_damage_clears_mark_target` with:

```gdscript
func test_take_damage_alone_keeps_mark_target() -> void:
	var c := _make_combatant(100)
	var effect := StatusEffect.new()
	effect.effect_name = "mark_target"
	effect.stat = StatusEffect.StatAxis.DEF
	effect.modifier = -6
	effect.duration = 99
	c.apply_effect(effect)
	c.take_damage(10)
	assert_eq(c.active_effects.size(), 1, "only a DamageEffect hit spends the mark (ActionResolver)")
```

  - Delete `test_take_damage_does_not_clear_other_effects` (covered by `test_damage_hit_keeps_other_statuses`).
- `tests/test_damage_balance.gd` — in `test_no_enemy_reaches_the_damage_floor_at_any_level`, replace the inner loop body with:

```gdscript
			var member := Combatant.from_definition(c)
			member.set_level(lv)
			for e in enemies:
				var enemy := Combatant.from_definition(e)
				assert_gt(enemy.attack.expected_damage(enemy, member), 1,
					"%s STR %d vs %s DEF %d at Lv %d hits the floor" % [e.id, e.str_stat, id, def_, lv])
```

(`def_` stays for the message; create `member` once per level, outside the enemy loop.)

**Step 2:** Run `test_action_resolver.gd` → FAIL on the drain/mark test.

**Step 3: Implementation**
- `combatant.gd`: `take_damage` loses the mark-stripping loop (keeps HP + limit gauge lines); delete `calculate_damage`.
- `enemy_ai.gd`: delete `power`, `pierces_defense`, `base_damage`, `attack_damage` and their doc comments.
- `security_captain.tres`: delete `power = 2.0` / `pierces_defense = true` from `ai_sec_captain`. `territory_enforcer.tres`: delete `power = 1.5` from `ai_enforcer`.
- `tools/balance_report.gd`: header comment → "…using the live formulas (each side's attack Ability via Ability.expected_damage; variance ignored, 1-damage minimum)…"; replace `var taken := maxi(1, e.ai.base_damage(e.str_stat, def_))` with:

```gdscript
				var taken := maxi(1, enemy.attack.expected_damage(enemy, member))
```

  with `var member := Combatant.from_definition(c)` + `member.set_level(lv)` at the top of the level loop and `var enemy := Combatant.from_definition(e)` at the top of the enemy loop.

**Step 4:** `make test` → all green, script count matches. Run `"$g" --headless -s res://tools/balance_report.gd` and confirm the hits-survived column is unchanged from master for every enemy.

**Step 5: Refactor checkpoint** — `grep -rn "calculate_damage\|attack_result\|resolve_action\|base_damage\|pierces_defense\|_emit_action" scripts tests tools` → no hits.

**Step 6: Commit** — `refactor(battle): remove the duplicate enemy damage rule and take_damage mark side effect (#183)`

#### Parallel Execution Groups — Smoketest Checkpoint 2

| Group | Tasks | Notes |
|-------|-------|-------|
| A (sequential) | Task 4 | Needs Task 3 |
| B (sequential) | Task 5 | Consumes `choose()`; sole owner of battle_scene.gd |
| C (sequential) | Task 6 | Deletes APIs Task 5 stops calling |

### Smoketest Checkpoint 2 — symmetric combat

**Step 1:** `git fetch origin && git merge origin/master`
**Step 2:** `make test` → all green.
**Step 3:** Launch via the `run` skill; F11 → Arena.
**Step 4:** User confirms:
1. Enemy attacks: the enemy sprite lunges right, the hit party member flashes, damage number appears.
2. A party member killed by a hit stays dimmed after the flash.
3. An enemy acting while the action menu is open plays its lunge without closing the menu.
4. Block Captain: Hold the Line, then Mark Target, then attacks; Territory Enforcer summons a Block Captain once when outnumbered; Security Captain hits hard through DEF.
5. Arena battle log (`[arena] battle log:` path on exit) lists every action; Hold the Line lists the enemy side as targets.

---

## Self-review

| # | Check | Result |
|---|---|---|
| 1 | No hardcoded values | New constants named (`HOME_X`, `MARK_TARGET`, `BACKUP_CALLED`, `DEFAULT_ATTACK_PATH`); test numbers derive from stated formulas |
| 2 | Explicit test criteria | Every task has commands + expected PASS/FAIL |
| 3 | Parallel annotations justified | All `none` entries carry a reason |
| 4 | Groups tables present | Before both checkpoints |
| 5 | No design narrative | Rationale lives in #187 |
