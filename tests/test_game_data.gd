# res://tests/test_game_data.gd
# Unit tests for GameData loading, breakthrough formula, and Alien Tech liquidation (GDD v1.1).
extends RefCounted


func run(t: TestContext, game_data: Node) -> bool:
	# 1. Verify fresh load_all_data() succeeds with expected GDD v1.1 data counts
	var loaded: bool = bool(game_data.call("load_all_data"))
	t.expect_true(loaded, "GameData.load_all_data() returns true")
	t.expect_true(bool(game_data.get("is_loaded")), "GameData.is_loaded is true")

	var roles: Dictionary = game_data.get("roles_by_id") as Dictionary
	var skills: Dictionary = game_data.get("skills_by_id") as Dictionary
	var challenges: Dictionary = game_data.get("challenges_by_id") as Dictionary
	var alien_tech: Dictionary = game_data.get("alien_tech_by_id") as Dictionary
	var manufs: Dictionary = game_data.get("manufacturables_by_id") as Dictionary
	var techs: Dictionary = game_data.get("technologies_by_id") as Dictionary

	t.expect_eq(roles.size(), 4, "4 overlapping squad roles loaded")
	t.expect_eq(skills.size(), 35, "35 tactical soldier skills loaded")
	t.expect_eq(challenges.size(), 22, "22 tile challenges loaded")
	t.expect_eq(alien_tech.size(), 9, "9 binary alien tech items loaded")
	t.expect_eq(manufs.size(), 50, "50 manufacturables loaded")
	t.expect_eq(techs.size(), 20, "20 technologies loaded")
	t.expect_eq(int(game_data.get("retry_analyzed_bonus")), 10, "retry_analyzed_bonus is 10")

	# 2. Verify research breakthrough formula: P = (Scientists^0.7 * (1 + 0.05 * Hours)) / complexity
	var zero_sci: float = float(game_data.call("calculate_hourly_breakthrough_chance", "terran_field_gadgets", 0, 12.0))
	t.expect_eq(zero_sci, 0.0, "0 scientists yields 0.0 hourly breakthrough chance")

	var unknown_tech: float = float(game_data.call("calculate_hourly_breakthrough_chance", "does_not_exist", 5, 10.0))
	t.expect_eq(unknown_tech, 0.0, "unknown tech id yields 0.0 hourly breakthrough chance")

	# terran_field_gadgets has complexity = 35
	var expected_prob: float = (pow(4.0, 0.7) * (1.0 + 0.05 * 10.0)) / 35.0
	var actual_prob: float = float(game_data.call("calculate_hourly_breakthrough_chance", "terran_field_gadgets", 4, 10.0))
	t.expect_in_range(
		actual_prob,
		expected_prob - 0.0001,
		expected_prob + 0.0001,
		"breakthrough chance matches (Scientists^0.7 * (1 + 0.05 * Hours)) / complexity"
	)

	var clamped_high: float = float(game_data.call("calculate_hourly_breakthrough_chance", "terran_field_gadgets", 200, 1000.0))
	t.expect_eq(clamped_high, 1.0, "breakthrough chance clamps at upper bound 1.0")

	var clamped_neg_hours: float = float(game_data.call("calculate_hourly_breakthrough_chance", "terran_field_gadgets", 2, -25.0))
	var expected_zero_hours: float = pow(2.0, 0.7) / 35.0
	t.expect_in_range(
		clamped_neg_hours,
		expected_zero_hours - 0.0001,
		expected_zero_hours + 0.0001,
		"negative hours clamp cleanly to 0 hours spent"
	)

	# 3. Verify binary Alien Tech unlock vs. automatic duplicate Credit conversion
	var first_loot: Dictionary = game_data.call("resolve_alien_tech_loot", "alien_ray_blaster", []) as Dictionary
	t.expect_has_key(first_loot, "is_duplicate", "first alien tech loot payload has is_duplicate")
	t.expect_false(bool(first_loot.get("is_duplicate", true)), "first alien tech recovery is not duplicate")
	t.expect_eq(int(first_loot.get("credits_awarded", -1)), 0, "first alien tech recovery awards 0 duplicate credits")

	var dup_loot: Dictionary = game_data.call("resolve_alien_tech_loot", "alien_ray_blaster", ["alien_ray_blaster"]) as Dictionary
	t.expect_true(bool(dup_loot.get("is_duplicate", false)), "repeat alien tech recovery flags is_duplicate == true")
	t.expect_eq(int(dup_loot.get("credits_awarded", 0)), 200, "duplicate alien_ray_blaster converts to 200 credits")

	# 4. Verify tile challenge lookup filtering
	var landed_objectives: Array = game_data.call("get_challenges_for_tile", "objective", "landed_ufo", 2) as Array
	t.expect_true(landed_objectives.size() >= 1, "landed_ufo tier <= 2 has at least 1 objective challenge")

	return true
