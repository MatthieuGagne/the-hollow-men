class_name ArenaScenario
extends Resource

## A repeatable arena fight: who fights, against what, on which background.
## Dev-only data — nothing in the shipping game loads these.

const MIN_LEVEL: int = 1

@export var id: String = ""
@export var display_name: String = ""
@export var party: Array[ArenaPartyEntry] = []
## Comma-separated enemy ids, matching BattleContext.enemies.
@export var enemies: String = ""
@export var background_id: String = "alley"
## When true the roster is rebuilt from scratch (full HP/PP, no statuses, no
## Pressure) so two runs are comparable. When false, members already in the
## roster keep their runtime state.
@export var reset_on_launch: bool = true


## Trimmed, non-empty enemy ids.
func enemy_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for raw: String in enemies.split(",", false):
		var token := raw.strip_edges()
		if token != "":
			out.append(token)
	return out


## "" when the scenario is usable; otherwise the first reason it is not.
func validation_error() -> String:
	if id == "":
		return "id is empty"
	if display_name == "":
		return "display_name is empty"
	if party.is_empty():
		return "party is empty"
	var seen_ids: Dictionary = {}
	for entry: ArenaPartyEntry in party:
		if entry == null:
			return "party contains a null entry"
		if not GameData.has_definition(entry.character_id):
			return "unknown character id '%s'" % entry.character_id
		if not (GameData.get_definition(entry.character_id) is CharacterDefinition):
			return "'%s' is not a player character" % entry.character_id
		if entry.level < MIN_LEVEL:
			return "level %d for '%s' is below %d" % [entry.level, entry.character_id, MIN_LEVEL]
		if seen_ids.has(entry.character_id):
			return "duplicate party character id '%s'" % entry.character_id
		seen_ids[entry.character_id] = true
	var ids := enemy_ids()
	if ids.is_empty():
		return "enemies is empty"
	for enemy_id: String in ids:
		if not GameData.has_definition(enemy_id):
			return "unknown enemy id '%s'" % enemy_id
		if not (GameData.get_definition(enemy_id) is EnemyDefinition):
			return "'%s' is not an enemy" % enemy_id
	return ""
