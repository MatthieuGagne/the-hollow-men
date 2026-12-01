class_name BattleLog
extends RefCounted

## Records one arena battle as plain text. Attached by BattleScene only when
## BattleContext.log_battle is set, so story battles write nothing.
##
## Everything except flush() is pure and unit-tested: line formatting, filename
## construction, and retention.
##
## Timestamp names carry millisecond resolution. Two battles finishing in the
## same millisecond would collide, but that is not reachable for a
## human-driven dev tool; a UUID would cost more than it saves.

const LOG_DIR: String = "user://arena/"
const MAX_LOGS: int = 10

## Every filesystem operation goes through this instead of LOG_DIR. Production
## never changes it; the test suite points it at a scratch directory so it can
## never read or delete the developer's real battle logs.
static var _log_dir: String = LOG_DIR

var _lines: PackedStringArray = []
var _action_count: int = 0


## Redirect the recorder's filesystem target. For TESTS only — production never
## calls this. A missing trailing slash is added so call sites can concatenate
## file names directly. Anything that is not a real `user://` subdirectory (empty
## path, `res://`, the bare user root) is rejected, so a stray call can never
## aim prune()/flush() at the filesystem root.
static func set_log_dir(path: String) -> void:
	var normalised: String = path if path.ends_with("/") else path + "/"
	if not normalised.begins_with("user://") or normalised == "user://":
		push_warning("BattleLog: refusing log directory %s" % path)
		return
	_log_dir = normalised


static func reset_log_dir() -> void:
	_log_dir = LOG_DIR


static func log_dir() -> String:
	return _log_dir

# --- Pure formatting ---

static func format_entry(entry: Dictionary) -> String:
	var parts: PackedStringArray = []
	for t: Dictionary in entry.get("targets", []):
		var before: int = int(t["hp_before"])
		var after: int = int(t["hp_after"])
		var delta: int = before - after
		var change: String
		if delta > 0:
			change = "%d dmg" % delta
		elif delta < 0:
			change = "+%d hp" % -delta
		else:
			change = "no hp change"
		parts.append("%s: %s (%d->%d/%d)" % [t["name"], change, before, after, int(t["hp_max"])])
	var tail: String = " | ".join(parts) if not parts.is_empty() else "(no target)"
	return "[%7.1fs] %s -> %s -> %s" % [float(entry["time"]), entry["actor"], entry["action"], tail]


static func format_header(scenario_id: String, party: PackedStringArray,
		enemies: PackedStringArray) -> String:
	return "=== arena battle | scenario: %s\n    party:   %s\n    enemies: %s" % [
		scenario_id if scenario_id != "" else "(none)",
		", ".join(party), ", ".join(enemies)]


static func format_footer(victory: bool, elapsed: float, action_count: int) -> String:
	return "=== %s after %.1fs and %d actions" % [
		"VICTORY" if victory else "DEFEAT", elapsed, action_count]


## Sortable, Windows-safe filename. `dt` is a Time.get_datetime_dict_* dictionary.
static func timestamp_name(dt: Dictionary, msec: int) -> String:
	return "battle_%04d%02d%02d_%02d%02d%02d_%03d.log" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"]), msec % 1000]


## Given log names newest-first, the ones to delete to keep only `keep`.
static func prune_targets(newest_first: PackedStringArray, keep: int) -> PackedStringArray:
	var out: PackedStringArray = []
	for i in range(keep, newest_first.size()):
		out.append(newest_first[i])
	return out


# --- Filesystem ---

## Existing log file names, newest first (timestamp names sort chronologically).
static func list_logs() -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(_log_dir)
	if dir == null:
		return out
	dir.include_navigational = false
	dir.include_hidden = false
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".log"):
			out.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	out.reverse()
	return out


static func read_log(file_name: String) -> String:
	var f := FileAccess.open(_log_dir + file_name, FileAccess.READ)
	if f == null:
		return "(cannot read %s)" % file_name
	return f.get_as_text()


static func prune() -> void:
	var dir := DirAccess.open(_log_dir)
	if dir == null:
		return
	for victim: String in prune_targets(list_logs(), MAX_LOGS):
		dir.remove(victim)


# --- Recording ---

func begin(scenario_id: String, party: PackedStringArray, enemies: PackedStringArray) -> void:
	_lines = [format_header(scenario_id, party, enemies)]
	_action_count = 0


func record(entry: Dictionary) -> void:
	_lines.append(format_entry(entry))
	_action_count += 1


func line_count() -> int:
	return _lines.size()


## Append the footer and write the file, then prune to MAX_LOGS. Returns the
## path written, or "" on failure.
func flush(victory: bool, elapsed: float) -> String:
	_lines.append(format_footer(victory, elapsed, _action_count))
	DirAccess.make_dir_recursive_absolute(_log_dir)
	var path := _log_dir + timestamp_name(
		Time.get_datetime_dict_from_system(), Time.get_ticks_msec())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("BattleLog: cannot write %s" % path)
		return ""
	f.store_string("\n".join(_lines) + "\n")
	f.close()
	prune()
	return path
