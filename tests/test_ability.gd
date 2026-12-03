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
