# res://tests/test_localization.gd
# Test-first unit & integration suite for Project Star Squad localization (default, en, cs).
# Verifies locale loading, switching signals, Czech 3-form plurals, grammatical gender
# agreement & fallback, msgctxt disambiguation, named placeholders, and JSON data localization.
extends RefCounted

var _signal_events: Array[String] = []


func run(t: TestContext, game_data: Node) -> bool:
	_signal_events.clear()

	# 1. Load & instantiate Loc autoload script directly for isolated verification
	var loc_script_res: Resource = ResourceLoader.load("res://scripts/autoload/loc.gd")
	t.expect_true(loc_script_res != null and loc_script_res is Script, "res://scripts/autoload/loc.gd loads as Script")
	if loc_script_res == null or not (loc_script_res is Script):
		return true

	var loc: Node = (loc_script_res as Script).new() as Node
	t.expect_true(loc != null, "Loc instantiates as Node")
	if loc == null:
		return true

	# Load all three catalogs cleanly
	var loaded_ok: bool = bool(loc.call("load_all_catalogs"))
	t.expect_true(loaded_ok, "Loc.load_all_catalogs() loads default, en, and cs cleanly")
	t.expect_eq(loc.get("LOCALES"), ["default", "en", "cs"], "Loc.LOCALES contains ['default', 'en', 'cs']")

	# 2. Dynamic locale switching & locale_changed signal emission
	loc.connect("locale_changed", _on_locale_changed)
	t.expect_true(bool(loc.call("set_locale", "default")), "set_locale('default') succeeds")
	t.expect_eq(str(loc.call("get_locale")), "default", "active locale is 'default'")

	t.expect_true(bool(loc.call("set_locale", "en")), "set_locale('en') succeeds")
	t.expect_eq(str(loc.call("get_locale")), "en", "active locale switched to 'en'")

	t.expect_true(bool(loc.call("set_locale", "cs")), "set_locale('cs') succeeds")
	t.expect_eq(str(loc.call("get_locale")), "cs", "active locale switched to 'cs'")

	t.expect_false(bool(loc.call("set_locale", "xx_invalid")), "set_locale rejects unsupported locale code")
	t.expect_eq(str(loc.call("get_locale")), "cs", "active locale unchanged after invalid locale attempt")
	t.expect_true(_signal_events.has("en") and _signal_events.has("cs"), "locale_changed emitted for dynamic switches")

	# 3. Czech 3-form plural verification across n = 0, 1, 2, 4, 5, 21
	loc.call("set_locale", "cs")
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 0, {"count": 0}, "consumable_charge")),
		"0 nábojů",
		"Czech plural n=0 -> '0 nábojů'"
	)
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 1, {"count": 1}, "consumable_charge")),
		"1 náboj",
		"Czech plural n=1 -> '1 náboj'"
	)
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 2, {"count": 2}, "consumable_charge")),
		"2 náboje",
		"Czech plural n=2 -> '2 náboje'"
	)
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 4, {"count": 4}, "consumable_charge")),
		"4 náboje",
		"Czech plural n=4 -> '4 náboje'"
	)
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 5, {"count": 5}, "consumable_charge")),
		"5 nábojů",
		"Czech plural n=5 -> '5 nábojů'"
	)
	t.expect_eq(
		str(loc.call("tn", "skill.charge_count_one", "skill.charge_count_many", 21, {"count": 21}, "consumable_charge")),
		"21 nábojů",
		"Czech plural n=21 -> '21 nábojů'"
	)

	# 4. Grammatical gender agreement in Czech (Rex: m vs. Nova: f) + English fallback to base context
	loc.call("set_locale", "cs")
	var cs_ko_m: String = str(loc.call("tg", "log.soldier_ko", "m", {"soldier": "Rex"}))
	var cs_ko_f: String = str(loc.call("tg", "log.soldier_ko", "f", {"soldier": "Nova"}))
	t.expect_true(cs_ko_m.contains("Rex"), "Czech masculine KO string formats {soldier} = Rex")
	t.expect_true(cs_ko_f.contains("Nova"), "Czech feminine KO string formats {soldier} = Nova")
	t.expect_ne(
		cs_ko_m.replace("Rex", "{soldier}"),
		cs_ko_f.replace("Nova", "{soldier}"),
		"Czech masculine and feminine KO templates differ grammatically"
	)

	var cs_fail_m: String = str(loc.call("tg", "log.tile_failed", "m", {
		"soldier": "Rex",
		"skill": "Silový průlom",
		"challenge": "Bublající kráter",
		"roll": 85,
		"chance": 60,
		"damage": 2,
		"hp": 12,
		"bonus": 10,
	}))
	var cs_fail_f: String = str(loc.call("tg", "log.tile_failed", "f", {
		"soldier": "Nova",
		"skill": "Přesný zásah",
		"challenge": "Bublající kráter",
		"roll": 85,
		"chance": 60,
		"damage": 2,
		"hp": 8,
		"bonus": 10,
	}))
	t.expect_ne(
		cs_fail_m.replace("Rex", "X").replace("Silový průlom", "S").replace("12", "H"),
		cs_fail_f.replace("Nova", "X").replace("Přesný zásah", "S").replace("8", "H"),
		"Czech masculine and feminine tile failure log templates differ grammatically"
	)

	# English does not need gendered variants -> falls back cleanly to ungendered base key
	loc.call("set_locale", "en")
	var en_ko_m: String = str(loc.call("tg", "log.soldier_ko", "m", {"soldier": "Rex"}))
	var en_ko_f: String = str(loc.call("tg", "log.soldier_ko", "f", {"soldier": "Nova"}))
	t.expect_true(en_ko_m.contains("Rex"), "English KO fallback includes Rex")
	t.expect_true(en_ko_f.contains("Nova"), "English KO fallback includes Nova")
	t.expect_eq(
		en_ko_m.replace("Rex", "{soldier}"),
		en_ko_f.replace("Nova", "{soldier}"),
		"English falls back cleanly to shared ungendered template"
	)

	# 5. Context disambiguation (msgctxt): 'term.tech' differs across role vs. attribute vs. tile_type in Czech
	loc.call("set_locale", "cs")
	var tech_role_cs: String = str(loc.call("t", "term.tech", {}, "role"))
	var tech_attr_cs: String = str(loc.call("t", "term.tech", {}, "attribute"))
	var tech_tile_cs: String = str(loc.call("t", "term.tech", {}, "tile_type"))
	t.expect_ne(tech_role_cs, "", "Czech role 'term.tech' is non-empty")
	t.expect_ne(tech_attr_cs, "", "Czech attribute 'term.tech' is non-empty")
	t.expect_ne(tech_tile_cs, "", "Czech tile_type 'term.tech' is non-empty")
	t.expect_ne(tech_role_cs, tech_attr_cs, "msgctxt disambiguates Czech Tech (role) vs Tech (attribute)")
	t.expect_ne(tech_role_cs, tech_tile_cs, "msgctxt disambiguates Czech Tech (role) vs Tech (tile_type)")

	# 6. Named placeholder formatting preserves reordered placeholders cleanly
	loc.call("set_locale", "cs")
	var cs_succ_m: String = str(loc.call("tg", "log.tile_success", "m", {
		"soldier": "Rex",
		"skill": "Plazmový granát",
		"challenge": "Laserová věž",
		"roll": 24,
		"chance": 88,
		"xp": 30,
		"credits": 40,
	}))
	t.expect_true(cs_succ_m.contains("Rex"), "named placeholder {soldier} formatted")
	t.expect_true(cs_succ_m.contains("Plazmový granát"), "named placeholder {skill} formatted")
	t.expect_true(cs_succ_m.contains("88"), "named placeholder {chance} formatted")
	t.expect_true(cs_succ_m.contains("40"), "named placeholder {credits} formatted")
	t.expect_false(cs_succ_m.contains("{"), "no unresolved named placeholders remain")

	# 7. Data localization lookup (Loc.data_str) across default, en, cs
	var breach_skill: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var crater: Dictionary = game_data.call("get_challenge", "bubbling_goo_crater") as Dictionary
	var assault_role: Dictionary = game_data.call("get_role", "assault") as Dictionary
	var approach0: Dictionary = (crater.get("approaches", []) as Array)[0] as Dictionary

	loc.call("set_locale", "default")
	t.expect_eq(
		str(loc.call("data_str", "skill", "power_breach", "name", str(breach_skill["name"]))),
		str(breach_skill["name"]),
		"default locale returns WIP skill name from data"
	)

	loc.call("set_locale", "en")
	var en_skill_name: String = str(loc.call("data_str", "skill", "power_breach", "name", str(breach_skill["name"])))
	var en_chal_name: String = str(loc.call("data_str", "challenge", "bubbling_goo_crater", "name", str(crater["name"])))
	t.expect_ne(en_skill_name, "", "en locale returns skill name")
	t.expect_ne(en_chal_name, "", "en locale returns challenge name")

	loc.call("set_locale", "cs")
	var cs_skill_name: String = str(loc.call("data_str", "skill", "power_breach", "name", str(breach_skill["name"])))
	var cs_chal_name: String = str(loc.call("data_str", "challenge", "bubbling_goo_crater", "name", str(crater["name"])))
	var cs_approach_lbl: String = str(loc.call(
		"data_str",
		"approach",
		"bubbling_goo_crater." + str(approach0["id"]),
		"label",
		str(approach0["label"])
	))
	var cs_role_name: String = str(loc.call("data_str", "role", "assault", "name", str(assault_role["name"])))

	t.expect_ne(cs_skill_name, str(breach_skill["name"]), "cs locale translates skill name into Czech")
	t.expect_ne(cs_chal_name, str(crater["name"]), "cs locale translates challenge name into Czech")
	t.expect_ne(cs_approach_lbl, str(approach0["label"]), "cs locale translates challenge approach label into Czech")
	t.expect_ne(cs_role_name, str(assault_role["name"]), "cs locale translates role name into Czech")

	# Cleanly free the temporary Loc node synchronously to avoid orphan-node leaks
	loc.free()
	return true


func _on_locale_changed(locale_code: String) -> void:
	_signal_events.append(locale_code)
