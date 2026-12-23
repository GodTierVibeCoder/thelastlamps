extends GutTest
## Phase 0 GUT tests: DataLoader autoload for /data/*.json and deterministic EventLogger.


func test_autoload_data_loader_loads_all_json_tables() -> void:
	assert_not_null(DataLoader, "DataLoader autoload must be registered")
	assert_true(DataLoader.ensure_loaded(), "DataLoader should load all /data/*.json cleanly")
	assert_eq(DataLoader.get_load_errors().size(), 0, "Expected zero data load errors")

	var store: GameData = DataLoader.store
	assert_eq(store.get_all_playable_lead_ids().size(), 5, "Expected 5 playable leads")
	assert_eq(store.get_all_side_companion_ids().size(), 6, "Expected 6 side companions")
	assert_eq(store.get_all_dialect_deck_ids().size(), 6, "Expected 6 dialect decks")
	assert_eq(store.get_all_base_enemy_ids().size(), 3, "Expected 3 base enemy archetypes")
	assert_eq(store.get_all_rival_avatar_ids().size(), 4, "Expected 4 rival avatars")
	assert_eq(store.get_all_item_ids().size(), 17, "Expected 17 sensory items")

	var shop := DataLoader.get_shop_config()
	assert_eq(shop.get("tiers", []).size(), 3, "Expected 3 shop tiers")
	assert_eq(shop.get("district_wagers", []).size(), 3, "Expected 3 district wagers")


func test_data_cross_references_are_valid() -> void:
	var issues := DataLoader.validate_cross_references()
	assert_eq(issues.size(), 0, "All /data/*.json cross-references should resolve cleanly: %s" % str(issues))


func test_data_loader_returns_isolated_copies() -> void:
	var enemy_a := DataLoader.get_enemy_by_archetype_type("SIGHT_SENSITIVE")
	assert_false(enemy_a.is_empty(), "Should look up enemy by archetype type without hardcoding name")
	var original_hp := int(enemy_a["max_hp"])
	enemy_a["max_hp"] = 9999

	var enemy_b := DataLoader.get_enemy_by_archetype_type("SIGHT_SENSITIVE")
	assert_eq(int(enemy_b["max_hp"]), original_hp, "Mutating returned dictionary must not mutate cached GameData")


func test_event_logger_is_deterministic_across_identical_runs() -> void:
	var logger_a := EventLogger.new()
	var logger_b := EventLogger.new()

	for lg in [logger_a, logger_b]:
		lg.set_context("ZONE_1_CHIMING_CANALS", "ROOM_02_CISTERN", 1)
		lg.record_room_sighting("ROOM_02_CISTERN", "BACKWARDS_CHALK", "PROTAGONIST")
		lg.record(EventLogger.EVT_SHOUT_ISSUED, "PROTAGONIST", {"slot_id": "HOLD", "channel": "SHOUT"})
		lg.record_friction("COMPANION_A", "DROPPED_GAZE_BLUFF", {"turn": 1})
		lg.record_sold_intel("NEXT_TARGET_WARD", "SPECULATOR_NPC")

	assert_eq(logger_a.get_count(), 4)
	assert_eq(
		logger_a.get_deterministic_digest(),
		logger_b.get_deterministic_digest(),
		"Identical event sequences must yield identical SHA-256 digests"
	)

	var events := logger_a.get_events()
	assert_eq(int(events[0]["seq"]), 1)
	assert_eq(int(events[3]["seq"]), 4)


func test_event_logger_supports_debriefs_coin_memory_and_wagers() -> void:
	var lg := EventLogger.new()
	lg.set_context("ZONE_1_CHIMING_CANALS", "ROOM_01", 1)
	lg.record_room_sighting("ROOM_01", "WET_FLAGSTONES")
	lg.record_room_sighting("ROOM_01", "DEAD_LAMP")
	lg.record_room_sighting("ROOM_02", "BACKWARDS_CHALK", "PROTAGONIST", {}, true)
	lg.record_evidence("ROOM_03", "FORGED_PIN")
	lg.record_friction("COMPANION_B", "EXPOSED_DURING_BLUFF")

	# Friction logs for Blackout Camp Debriefs
	var frictions := lg.get_friction_logs()
	assert_eq(frictions.size(), 1)
	assert_eq(String(frictions[0]["payload"]["subject_unit_id"]), "COMPANION_B")

	# Coin Memory returns 2 most recent distinct rooms
	var coin_candidates := lg.get_coin_memory_candidates(2)
	assert_eq(coin_candidates.size(), 2)
	assert_eq(String(coin_candidates[0]["room_id"]), "ROOM_03")
	assert_eq(String(coin_candidates[1]["room_id"]), "ROOM_02")
	assert_true(bool(coin_candidates[1]["payload"]["mimic_was_trailing"]))

	# Wager verification: passes before violation, fails after violation
	assert_true(lg.verify_wager_condition("CLEAR_WITHOUT_CODEBOOK_ROTATION", "ZONE_1_CHIMING_CANALS"))
	lg.record(EventLogger.EVT_CODEBOOK_ROTATED, "PROTAGONIST", {"action_type": "CYCLE", "slot_id": "HOLD"})
	assert_false(lg.verify_wager_condition("CLEAR_WITHOUT_CODEBOOK_ROTATION", "ZONE_1_CHIMING_CANALS"))

	# Passphrase wager in another district remains clean until violated
	lg.set_context("ZONE_2_TALLY_VAULTS", "VAULT_01", 1)
	assert_true(lg.verify_wager_condition("NO_PASSPHRASE_USED", "ZONE_2_TALLY_VAULTS"))
	lg.record(EventLogger.EVT_PASSPHRASE_USED, "COMPANION_A", {"passphrase_id": "PASS_1"})
	assert_false(lg.verify_wager_condition("NO_PASSPHRASE_USED", "ZONE_2_TALLY_VAULTS"))

	# Cold camp only wager
	lg.set_context("ZONE_3_SUNKEN_CISTERNS", "CISTERN_01", 1)
	lg.record(EventLogger.EVT_CAMP_POSTURE_SET, "PROTAGONIST", {"posture": "COLD_CAMP"})
	assert_true(lg.verify_wager_condition("COLD_CAMP_ONLY", "ZONE_3_SUNKEN_CISTERNS"))
	lg.record(EventLogger.EVT_CAMP_POSTURE_SET, "PROTAGONIST", {"posture": "SHUTTERED_LIGHT"})
	assert_false(lg.verify_wager_condition("COLD_CAMP_ONLY", "ZONE_3_SUNKEN_CISTERNS"))


func test_autoload_event_log_records_and_clears() -> void:
	assert_not_null(EventLog, "EventLog autoload must be registered")
	EventLog.clear()
	EventLog.set_context("ZONE_0_DRY_SLUICES", "SLUICE_01", 1)
	EventLog.record(EventLogger.EVT_ROOM_SIGHTING, "PROTAGONIST", {"sighting_code": "LOCK_GATE"})
	assert_eq(EventLog.get_events().size(), 1)
	EventLog.clear()
	assert_eq(EventLog.get_events().size(), 0)
