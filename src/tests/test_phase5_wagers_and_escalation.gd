extends GutTest
## Phase 5 Acceptance Tests — District Wagers & Story Tier Escalation:
## 1. Winning a no-rotation wager unlocks reward contraband stock (+ bonus discount).
## 2. Losing a wager applies deterministic forfeit (consumable surrender + Doubt/Nerve spike).
## 3. Defeating an Avatar increments shop tier (1 -> 2 -> 3), unlocks Tier 2/3 items,
##    clears prior HARD_FAIL haggle locks, and injects off-screen fallen lead fallout stock.


func _make_wager_context() -> Dictionary:
	DataLoader.ensure_loaded()
	var exp_state := ExplorationState.new()
	exp_state.district_id = "ZONE_1_CHIMING_CANALS"
	exp_state.salvage_count = 5
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))
	exp_state.add_item("TALLOW_EARPLUGS", 2)
	exp_state.add_item("WAXED_CHALK", 3)

	var logger := EventLogger.new()
	logger.set_context("ZONE_1_CHIMING_CANALS", "CANAL_ROOM_01", 1)
	var shop := SpeculatorShop.new(DataLoader.store)
	var codebook := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)
	return {
		"state": exp_state,
		"logger": logger,
		"shop": shop,
		"codebook": codebook,
		"resolver": D20Resolver.new(555),
	}


func test_acceptance_1_winning_no_rotation_wager_unlocks_reward_stock() -> void:
	var ctx := _make_wager_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]

	# Accept Tier 1 wager: Clear Chiming Canals with 0 Codebook rotations -> reward LEAD_DAMPENER_BELL.
	var acc := shop.accept_wager("WAGER_CANALS_NO_ROTATE", logger)
	assert_true(bool(acc["ok"]))
	assert_true(shop.get_stock_entry("LEAD_DAMPENER_BELL").is_empty(), "Tier 2 reward item should not be unlocked at Tier 1 yet")

	# Complete district with ZERO EVT_CODEBOOK_ROTATED logged in ZONE_1_CHIMING_CANALS!
	logger.record_room_sighting("CANAL_ROOM_04", "CAST_TONGUE_DOWN")
	var eval := shop.evaluate_active_wager(logger, exp_state, "ZONE_1_CHIMING_CANALS")
	assert_true(bool(eval["ok"]))
	assert_true(bool(eval["won"]), "0 Codebook rotations must win WAGER_CANALS_NO_ROTATE")
	assert_eq(String(eval["status"]), SpeculatorShop.WAGER_STATUS_WON)
	assert_eq(String(eval["unlocked_reward_item_id"]), "LEAD_DAMPENER_BELL")
	assert_eq(int(eval["bonus_discount_next_visit"]), 1)
	assert_true(shop.wager_reward_stock_ids.has("LEAD_DAMPENER_BELL"))

	# Reward contraband stock is immediately unlocked at 0 Salvage and claimable in Tier 1!
	var reward_entry := shop.get_stock_entry("LEAD_DAMPENER_BELL")
	assert_false(reward_entry.is_empty(), "Winning wager must unlock reward item in shop stock")
	assert_eq(int(reward_entry["base_cost"]), 0)
	var claim := shop.purchase_item("LEAD_DAMPENER_BELL", exp_state, [] as Array[String], null, logger)
	assert_true(bool(claim["ok"]))
	assert_eq(int(claim["salvage_paid"]), 0)
	assert_true(exp_state.has_item("LEAD_DAMPENER_BELL"))


func test_acceptance_2_losing_wager_applies_consumable_and_doubt_forfeit() -> void:
	var ctx := _make_wager_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var codebook: CodebookLedger = ctx["codebook"]

	shop.accept_wager("WAGER_CANALS_NO_ROTATE", logger)

	# Rotate a Codebook slot inside ZONE_1_CHIMING_CANALS -> violates WAGER_CANALS_NO_ROTATE!
	codebook.cycle_slot(CodebookLedger.SLOT_HOLD, ["COMPANION_A", "COMPANION_B"] as Array[String], logger)

	var doubt_a_before := exp_state.psychology.get_profile("COMPANION_A").doubt_hidden
	var earplugs_before := exp_state.get_item_uses("TALLOW_EARPLUGS")

	var eval := shop.evaluate_active_wager(logger, exp_state, "ZONE_1_CHIMING_CANALS")
	assert_true(bool(eval["ok"]))
	assert_false(bool(eval["won"]), "Rotating Codebook must lose WAGER_CANALS_NO_ROTATE")
	assert_eq(String(eval["status"]), SpeculatorShop.WAGER_STATUS_LOST)
	assert_eq(String(eval["surrendered_consumable"]), "TALLOW_EARPLUGS", "Forfeit must deterministically surrender 1 consumable")
	assert_eq(exp_state.get_item_uses("TALLOW_EARPLUGS"), earplugs_before - 1)
	assert_eq(int(eval["party_doubt_delta"]), 10)
	assert_eq(
		exp_state.psychology.get_profile("COMPANION_A").doubt_hidden,
		doubt_a_before + 10,
		"Losing wager must apply companion Doubt forfeit"
	)

	# Also verify COLD_CAMP-only wager loses when SHUTTERED_LIGHT is used in camp!
	shop.active_wager.clear()
	exp_state.district_id = "ZONE_3_SUNKEN_CISTERNS"
	logger.set_context("ZONE_3_SUNKEN_CISTERNS", "CISTERN_01", 1)
	shop.accept_wager("WAGER_CISTERNS_COLD_ONLY", logger)
	var camp := CampEngine.new(exp_state, codebook, logger)
	camp.start_camp()
	camp.set_posture(CampState.POSTURE_SHUTTERED_LIGHT)
	camp.execute_watch_shift()

	var nerve_a_before := exp_state.psychology.get_profile("COMPANION_A").nerve_hidden
	var eval_cold := shop.evaluate_active_wager(logger, exp_state, "ZONE_3_SUNKEN_CISTERNS")
	assert_false(bool(eval_cold["won"]), "Using SHUTTERED_LIGHT must fail WAGER_CISTERNS_COLD_ONLY")
	assert_gt(exp_state.psychology.get_profile("COMPANION_A").nerve_hidden, nerve_a_before)


func test_acceptance_3_avatar_defeat_escalates_tier_unlocks_stock_clears_haggle_locks_and_injects_fallout() -> void:
	var ctx := _make_wager_context()
	var shop: SpeculatorShop = ctx["shop"]
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var resolver: D20Resolver = ctx["resolver"]

	# Lock CHIPPED_BONE_DIE via HARD_FAIL haggle at Tier 1.
	shop.enter_alcove(exp_state)
	shop.haggle_item("CHIPPED_BONE_DIE", exp_state, resolver, 1, logger)
	assert_true(shop.is_item_locked("CHIPPED_BONE_DIE"))
	assert_eq(shop.current_tier, 1)
	shop.accept_wager("WAGER_CANALS_NO_ROTATE", logger)

	# Defeat Avatar 1 with BETTINA fallen off-screen in an ignored ward!
	var m1 := shop.resolve_district_milestone(
		"AVATAR_DEFEATED",
		"ZONE_1_CHIMING_CANALS",
		logger,
		exp_state,
		["BETTINA"] as Array[String]
	)
	assert_true(bool(m1["wager_result"]["won"]), "Milestone must evaluate active district wager")
	assert_eq(shop.current_tier, 2, "Defeating Avatar must increment shop tier 1 -> 2")
	assert_false(shop.is_item_locked("CHIPPED_BONE_DIE"), "Tier escalation must clear prior haggle locks")
	assert_false(shop.get_stock_entry("SILVERED_CORNER_PRISM").is_empty(), "Tier 2 stock must unlock")
	assert_true(shop.fallout_stock_ids.has("BETTINA"), "Fallen unrecruited lead must inject into fallout_stock_ids")
	assert_false(shop.get_stock_entry("SUTURE_KIT").is_empty(), "Bettina's Suture Kit must appear in fallout stock")

	# Touching 2nd Ritual Anchor escalates shop tier 2 -> 3 and unlocks Tier 3 contraband!
	var m2 := shop.resolve_district_milestone(
		"ANCHOR_TOUCHED",
		"ZONE_2_TALLY_VAULTS",
		logger,
		exp_state,
		["JORAM"] as Array[String]
	)
	assert_eq(int(m2["tier_escalation"]["current_tier"]), 3)
	assert_eq(shop.current_tier, 3)
	assert_false(shop.get_stock_entry("LOADED_BRASS_DIE").is_empty(), "Tier 3 endgame contraband must unlock")
	assert_false(shop.get_stock_entry("LEAD_LINED_DREDGE_HOOK").is_empty(), "Joram's fallout tool must appear")
