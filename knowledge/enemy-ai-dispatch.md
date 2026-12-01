---
summary: Enemy AI dispatch — EnemyAI Resource virtual resolve_action interface, data-driven attack damage (power, pierces_defense), ai_state per-instance memory, TerritoryEnforcerAI and BlockCaptainAI subclasses, data-driven summon, nested lambda gotcha (issue #92)
tags: [battle, godot, gdscript, ai]
---

# Enemy AI Dispatch

## Core interface (issue #92)

- `EnemyAI` (`scripts/battle/enemy_ai.gd`) extends `Resource`; virtual interface `resolve_action(combatant, party, enemies, add_enemy_fn) -> Dictionary`; base class implements attack-random-living-target. `enemies`/`add_enemy_fn` are unused in the base but part of the signature so summoning/ally-checking subclasses match
- Returns an action descriptor or `{}` (AI declined to act). Attacks: `{"action": "attack", "target": t, "damage": d, "hp_before": hp}`. Non-attack turns return their own descriptor — `{"action": "buff"|"debuff"|"summon", "label": "...", "target": t?}` — so the arena battle log can record them (#186); before that they returned `{}` and were silently dropped. Callers that act on damage still guard with `result.get("action") == "attack"`
- **Every AI damage application goes through `EnemyAI.attack_result(target, damage)`**, the shared static helper that captures `hp_before` *before* `take_damage` and builds the dict. `take_damage` clamps at 0, so reconstructing `hp_before` as `current_hp + damage` overstates both pre-hit HP and damage on killing blows (#186). No AI file may call `take_damage` directly
- **Every AI attack's damage comes from `EnemyAI.attack_damage(attacker, target)`** (#199): `apply_damage_variance(round(base × power))`, where base is `Combatant.mitigate(STR, DEF)`, or raw STR when `pierces_defense`. `power`/`pierces_defense` are `@export`s set on the enemy's AI sub-resource in its `.tres`. No AI rolls its own variance. `base_damage(atk, def)` is the variance-free part, shared with `tools/balance_report.gd`
- `_resolve_enemy_action(combatant)` guards `if combatant.ai == null: return {}`; `_begin_enemy_turn` and `_enemy_attack_without_interrupting` both delegate to it
- `Combatant.ai_state: Dictionary` (runtime var, not @export) holds per-instance AI memory; cleared by `reset_runtime_state()` — see [[combatants-and-definitions]]

## Subclasses (`scripts/battle/ai/`)

- `TerritoryEnforcerAI` — summons backup via `Combatant.from_definition(GameData.get_definition("block_captain"))` once, guarded by `ai_state["backup_called"]`, when outnumbered; else Shakedown (`power = 1.5`, DEF applies). (Post-#128, Enforcer backup became data-driven: `EnemyDefinition.summon` holds a SummonEffect on the .tres, read via `Combatant.summon`; no enemy ids in AI scripts — a script-scan test enforces this. See [[ability-effect-system]])
- `BlockCaptainAI` — three-phase: hold_the_line buff to all → mark_target debuff → attack; uses `enemies.any(...)` so multi-enemy works
- Security Captain has no subclass since #199: plain `EnemyAI` with `power = 2.0`, `pierces_defense = true` (Override ignores DEF by design). Its Authorised Force DEF-debuff opener was removed: debuffing DEF before a DEF-piercing hit did nothing

## Testing & gotchas

- Test pattern: `_make_*_scene()` helpers seed effects via `apply_effect` directly before calling `_resolve_enemy_action`; duration-expiry tests call `tick_effects()` directly N times — see [[gut-testing]]
> Engine-generic rules promoted to the shared wiki: C:\Code\knowledge\godot-gdscript-gotchas.md (nested-lambda closing-paren gotcha)

- Embedding an EnemyAI in a `.tres`: see [[scene-and-resource-serialization]]

## Related

- [[battle-scene-state-machine]] — where enemy turns execute
- [[ability-effect-system]] — StatusEffect buffs/debuffs the AIs apply; SummonEffect
