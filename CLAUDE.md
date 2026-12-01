# The Hollow Men

Turn-based cyberpunk noir horror JRPG. Protagonist Reid investigates a missing person in
NOX — a perpetually rain-soaked city — uncovering an ancient non-Euclidean entity.
Themes: film noir, Lovecraftian horror, corporate magic bureaucracy (Shadowrun influence).

**Engine:** Godot 4.7 / GDScript — runtime is GDScript only; C# used for editor tooling (YATI importer)

## Autoloads
SceneManager (`scripts/autoload/scene_manager.gd`) is the scene-transition autoload — use `SceneManager.change_scene(path)` for fade transitions (full list in `[autoload]` in `project.godot`).

## Architecture
- Scenes: `scenes/` — battle, world, UI
- Scripts: `scripts/` — GDScript; `scripts/autoload/` for singletons
- Dialogue: YarnSpinner (C# runtime bridge; see YarnSpinner section)
- Maps: Tiled → YATI importer (`addons/YATI`); tileset PNG at `assets/tilesets/`
  - Art sources in `art/tilesets/` (committed); `assets/tilesets/` is a gitignored build-artifact dir
  - Build pipeline: export XCF manually in GIMP → `make` (copies PNGs → Godot reimport)
- Story doc: `docs/story/two-era/history.html` — presentation-grade narrative document (chapters, cast overlays, appendices). **Any settled story/lore decision updates it in the same session**; `docs/story/two-era/discussions/` holds the arguments, the HTML holds the result. Editing rules in the `story-lore` skill §6.

## Dev Workflow
- Feature branches in worktrees: `feat/issue-<N>-<description>`
- Worktrees live at `.worktrees/<branch>` (gitignored), created with `git worktree add .worktrees/<branch> -b feat/issue-<N>-<description>` from the repo root.
- **After creating a new worktree**, run `make worktree-init` (inside it) before launching the game — this copies gitignored build artifacts (e.g. `placeholder.png`) from the main repo and runs a full headless reimport. Without it, the map renders empty.
- TDD for all GDScript logic: write failing GUT test first
- Run GUT: `make test` — the gate. Fails on a non-zero GUT exit, any `SCRIPT ERROR` / `Parse Error` / `ERROR:` line, or a script count that doesn't match `tests/test_*.gd` (a parse error silently skips a file). Full log lands in `.godot/gut_last_run.log`.
- **Never invoke `godot_console` directly** — launching it via its install symlink dies with `.NET: Assemblies not found` + signal 11. Always resolve the real Godot path via `scripts/godot_path.ps1` first.
- PR-only integration — never merge locally to master
- Dev combat harness: `scenes/world/Arena.tscn`, reachable in-game with **F11**; fights are authored as `.tres` in `arena/scenarios/`
- Use the `run` skill to launch the game or editor — handles worktree init checks and stale-instance cleanup

## Feature Lifecycle

```
idea → brainstorm → PRD (GitHub issue) → plan → worktree → implement → finish → PR → merge → cleanup
```

1. `brainstorming` skill — explore the idea
2. `prd` skill — write a GitHub issue spec
3. `writing-plans` skill — turn spec into step-by-step tasks
4. Create the worktree (`git worktree add .worktrees/<branch> -b <branch>`), then `make worktree-init` inside it
5. `executing-plans` skill — implement with checkpoints
6. `finishing-a-development-branch` skill — tests, smoketest, PR, cleanup

## Skills & Agents

| Skill | When to use |
|---|---|
| `tiled-map` | Map pipeline: creating/editing TMX/TSX, debugging imports |
| `story-lore` | Writing narrative, dialogue, lore, flavor text |

| Agent | When to use |
|---|---|
| `godot-expert` | GDScript implementation and TDD with GUT — **Claude Code only** (omp does not load `.claude/agents`; in omp sessions run the TDD workflow via the `executing-plans` skill) |

## YarnSpinner

Dialogue is YarnSpinner-based (C# runtime bridge). After editing `.yarn`, use the `run` skill — it clears the stale compiled yarnproject cache and reimports. `dialogue/*.import` build artifacts come from the main repo via `make worktree-init`.

## C# / GDScript Bridge

- Access GDScript autoloads from C# via `GetNode<Node>("/root/AutoloadName")` — **not** `Engine.GetSingleton()` (that only finds C#-registered singletons, not GDScript autoloads)

## Key Conventions
- Signal-driven UI: UI connects to autoload signals, never polls
- Static typing preferred: `var foo: int = 0`
- Test files: `tests/test_<module>.gd`
