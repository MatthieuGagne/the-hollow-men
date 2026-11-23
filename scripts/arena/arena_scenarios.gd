# scripts/arena/arena_scenarios.gd
class_name ArenaScenarios
extends RefCounted

## Discovery of arena scenarios. Deliberately NOT an autoload: this is dev-only
## data and must cost nothing at game boot. The arena room calls load_all() once
## in _ready().
##
## Editor/dev-only: DirAccess sees authored .tres files, but an exported build
## rewrites them to .res/.remap and would list nothing. The arena does not ship,
## so that is acceptable.

const SCENARIO_DIR: String = "res://arena/scenarios/"


## Policy, pure: drop nulls and invalid scenarios, keep the first of each
## duplicate id, sort by display_name. Warns once per rejection so a typo in an
## authored .tres is visible in the console instead of silently missing.
static func select_valid(scenarios: Array) -> Array[ArenaScenario]:
	var seen: Dictionary = {}
	var out: Array[ArenaScenario] = []
	for s: ArenaScenario in scenarios:
		if s == null:
			push_warning("ArenaScenarios: skipping a null scenario")
			continue
		var err: String = s.validation_error()
		if err != "":
			push_warning("ArenaScenarios: skipping '%s' — %s" % [s.id, err])
			continue
		if seen.has(s.id):
			push_warning("ArenaScenarios: duplicate id '%s' — skipping" % s.id)
			continue
		seen[s.id] = true
		out.append(s)
	out.sort_custom(func(a: ArenaScenario, b: ArenaScenario) -> bool:
		return a.display_name < b.display_name)
	return out


## The validated scenario with this id, or null when none exists (unknown,
## stale, empty, or rejected by validation). Delegates to load_all() on purpose
## so the scan and the validation/duplicate policy stay in one place.
static func find_by_id(id: String, dir_path: String = SCENARIO_DIR) -> ArenaScenario:
	if id == "":
		return null
	for scenario: ArenaScenario in load_all(dir_path):
		if scenario.id == id:
			return scenario
	return null


static func display_names(scenarios: Array[ArenaScenario]) -> PackedStringArray:
	var out: PackedStringArray = []
	for s: ArenaScenario in scenarios:
		out.append(s.display_name)
	return out


## Filesystem wrapper: load every .tres in `dir_path`, then apply select_valid.
static func load_all(dir_path: String = SCENARIO_DIR) -> Array[ArenaScenario]:
	var raw: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_warning("ArenaScenarios: cannot open %s" % dir_path)
		return [] as Array[ArenaScenario]
	dir.include_navigational = false
	dir.include_hidden = false
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var res := load(dir_path + file_name)
			if res is ArenaScenario:
				raw.append(res)
			else:
				push_warning("ArenaScenarios: %s is not an ArenaScenario" % file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	return select_valid(raw)
