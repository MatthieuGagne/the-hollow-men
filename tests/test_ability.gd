extends GutTest

func test_target_mode_defaults_one_enemy() -> void:
	var a := Ability.new()
	assert_eq(a.target_mode, Ability.TargetMode.ONE_ENEMY,
		"default target_mode must be ONE_ENEMY (preserves old targets_party=false default)")

func test_switchable_defaults_false() -> void:
	assert_false(Ability.new().switchable, "switchable must default to false")

func test_party_side_modes() -> void:
	var a := Ability.new()
	for m in [Ability.TargetMode.SELF, Ability.TargetMode.ONE_ALLY, Ability.TargetMode.ALL_ALLIES]:
		a.target_mode = m
		assert_true(a.targets_party_side(), "mode %d must be party-side" % m)
		assert_false(a.targets_enemy_side(), "mode %d must not be enemy-side" % m)

func test_enemy_side_modes() -> void:
	var a := Ability.new()
	for m in [Ability.TargetMode.ONE_ENEMY, Ability.TargetMode.ALL_ENEMIES]:
		a.target_mode = m
		assert_true(a.targets_enemy_side(), "mode %d must be enemy-side" % m)
		assert_false(a.targets_party_side(), "mode %d must not be party-side" % m)

func test_is_all() -> void:
	var a := Ability.new()
	a.target_mode = Ability.TargetMode.ALL_ENEMIES
	assert_true(a.is_all())
	a.target_mode = Ability.TargetMode.ONE_ENEMY
	assert_false(a.is_all())

func test_no_targets_party_property() -> void:
	# Regression: the boolean must be gone (capability replaced by target_mode).
	assert_false("targets_party" in Ability.new(),
		"targets_party must be removed in favor of target_mode")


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


const ATB_AFTER_MIN: float = -1.0
const ATB_AFTER_MAX: float = 0.9
const CHARACTER_DIR: String = "res://characters/"


## "<file>: <ability> = <value>" for every ability whose atb_after is out of range.
func _out_of_range(defs: Dictionary) -> Array[String]:
	var bad: Array[String] = []
	for file: String in defs:
		var d: CharacterDefinition = defs[file]
		for ab: Ability in d.abilities:
			if ab.atb_after < ATB_AFTER_MIN or ab.atb_after > ATB_AFTER_MAX:
				bad.append("%s: %s = %s" % [file, ab.ability_name, ab.atb_after])
	return bad


func _character_defs() -> Dictionary:
	var defs := {}
	for file in DirAccess.get_files_at(CHARACTER_DIR):
		if not file.ends_with(".tres"):
			continue
		var res := load(CHARACTER_DIR + file)
		if res is CharacterDefinition:
			defs[file] = res
	return defs


func test_atb_after_defaults_to_empty() -> void:
	assert_almost_eq(Ability.new().atb_after, 0.0, 0.0001)


func test_every_character_ability_atb_after_is_in_range() -> void:
	var defs := _character_defs()
	assert_gt(defs.size(), 0, "must find character data")
	assert_eq(_out_of_range(defs), [] as Array[String])


func test_range_check_catches_a_full_gauge() -> void:
	var ab := Ability.new()
	ab.ability_name = "Loop"
	ab.atb_after = 1.0
	var d := CharacterDefinition.new()
	d.abilities = [ab] as Array[Ability]
	assert_eq(_out_of_range({"fake.tres": d}).size(), 1,
		"atb_after >= 1.0 would let a party member act forever")
