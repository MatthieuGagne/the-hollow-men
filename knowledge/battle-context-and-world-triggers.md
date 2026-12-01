---
summary: BattleContext autoload handoff, BattleEncounter, Player.stepped signal, the arena as the only combat harness (issues #119, #141, #186)
tags: [battle, world, godot, gdscript, encounters, autoload]
---

# BattleContext & World Triggers

How the overworld hands off into battles and books the results on return.

## BattleContext Handoff (issue #119)

- `BattleContext` autoload (`scripts/autoload/battle_context.gd`), no `class_name` (would collide with the autoload name in Godot 4)
- `configure(p_enemies, p_background_id, p_return_scene, p_return_spawn, p_log_battle := false, p_scenario_id := "")` — fields default to `""` / `false`; always overwrites all six, so `configure()` with no args is the GUT `before_each` reset and a story battle can never inherit arena logging from a previous encounter
- `enemies` is a comma-separated string of **combatant ids** resolved via `GameData.get_definition(id)` (not .tres paths)
- Non-destructive read design: BattleScene reads fields without clearing them, so defeat→retry reload reuses the same encounter. The producer (CutsceneZone/BattleEncounter) owns clearing by always fully configuring a fresh context — a narrative-only zone CLEARS stale enemy tables rather than preserving them
- `BattleScene._spawn_enemies()` falls back to `GameData.get_definition("shade")` when `BattleContext.enemies` is empty; `BattleEncounter` (`scripts/world/battle_encounter.gd`) has the same explicit producer-side fallback (`static _resolve_enemies(custom)` → `DEFAULT_ENEMIES` "shade"), reads `scene.scene_file_path` for return_scene, then one atomic `configure(...)`
- Static methods callable via instance OR via `const C := preload(...)` in GUT tests

## Player.stepped signal (issue #141, Task 11, 2026-06-15)

- `Player` (`scripts/world/player.gd`) emits `signal stepped(cell: Vector2i)` after a committed grid move: one `stepped.emit(target_cell)` line appended to the successful-move block in `_try_move` (after the wall/blocked early-return, so blocked moves never emit). `target_cell` already computed at top of `_try_move`; reused, not recomputed
- No consumer today: its only consumer (`RandomEncounterController`) was deleted with the TestRoom harness in #186. Retained for future step-based encounters on real maps
- **Test gotcha:** `_is_wall()` treats an EMPTY cell (null `get_cell_tile_data`) as a wall → a bare `TileMapLayer` with just a TileSet blocks every move and `_try_move` early-returns BEFORE the emit. To test a committed move you MUST place a non-wall floor tile at the target: `TileSetAtlasSource` + `PlaceholderTexture2D(16×16)` + `atlas.create_tile((0,0))` + `tile_set.add_source(atlas)` + `layer.set_cell(target_cell, source_id, (0,0))`. The tile has no `class=="wall"` meta so `_is_wall` returns false
- Adding a `signal` to a `class_name` is a registry-surface change BUT did not require reimport here — the first post-impl run already saw the signal (error went from "does not have the signal" to "did not emit", which was the wall-block issue, not stale registry). See [[scene-and-resource-serialization]]

## Arena — the only combat harness (issue #186, 2026-11-30)

- The old TestRoom harness is gone: `TestRoom`, `RandomEncounterController` (`random_encounter_controller.gd`), `BossTrigger` (`boss_trigger.gd`) and its four `test_room_*` flags were all deleted with #186. No script or scene references them; `tests/test_known_flags.gd` asserts no `test_room_*` manifest entry remains
- `scenes/world/Arena.tscn` — a `BaseRoom` reachable only via DebugOverlay's arena jump (F11 `debug_arena`) — is now the only combat harness. Its behaviour lives on a child `ArenaController`, not a root script override; the root keeps `base_room.gd` (see [[scene-and-resource-serialization]])
- Harness fights are authored resources, not trigger scripts: `arena/scenarios/*.tres` (`ArenaScenario`), validated/discovered by `ArenaScenarios.load_all()`, listed by the scenario terminal, and launched through `ArenaController.prepare_launch` → `PartyManager.load_roster(scenario.party, ...)` + one full `BattleContext.configure(enemies, background_id, ARENA_SCENE, "default", true, scenario.id)` → `SceneManager.change_scene(BattleScene)`. Battles return to `res://scenes/world/Arena.tscn` at spawn `default`
- The game's own encounters still use the producers above: `BattleEncounter` (Area2D `body_entered`) and `CutsceneZone` configure `BattleContext` for story battles, which never set `log_battle` and so write no log files. `world.gd`'s `on_player_stepped()` is legacy — nothing calls it

## Related

- [[battle-scene-state-machine]] — the battle these triggers configure
- [[dialogue-and-cutscenes]] — CutsceneZone as the other BattleContext producer
- [[save-system]] — KnownFlags manifest (no harness flags remain)
- [[progression-and-party]] — `load_roster` install for arena scenarios, win-loop XP
