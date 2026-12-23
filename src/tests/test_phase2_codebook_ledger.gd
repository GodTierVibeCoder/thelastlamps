extends GutTest
## Phase 2 GUT tests: CodebookLedger ink transitions, Tight/Broad visual decode rates,
## PENCIL_FOG live clearing, Cycle/Authorship/Tear Card rotations, and Coin Memory passphrases.


func test_ink_state_transitions_for_shouts_and_signs_with_chancery_resistance() -> void:
	DataLoader.ensure_loaded()
	var cb := CodebookLedger.new(DataLoader.get_dialect_deck("CHANCERY_SIGN"), "PROTAGONIST", 3)

	# Shout ink: BLACK -> RED_UNDERLINE -> BURNED_EAR
	assert_eq(String(cb.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_BLACK)
	var s1 := cb.record_shout_exposure("HOLD")
	assert_eq(String(s1["ink_after"]), CodebookLedger.INK_RED_UNDERLINE)
	var s2 := cb.record_shout_exposure("HOLD")
	assert_eq(String(s2["ink_after"]), CodebookLedger.INK_BURNED_EAR)

	# Sign ink with CHANCERY_SIGN (+1 extra TIGHT exposure before burning -> burn threshold 3)
	var v1 := cb.record_sign_exposure("BREAK", CodebookLedger.WIDTH_TIGHT)
	assert_eq(String(v1["ink_after"]), CodebookLedger.INK_RED_UNDERLINE)
	var v2 := cb.record_sign_exposure("BREAK", CodebookLedger.WIDTH_TIGHT)
	assert_eq(String(v2["ink_after"]), CodebookLedger.INK_RED_UNDERLINE, "Chancery Sign TIGHT resists 2nd exposure")
	var v3 := cb.record_sign_exposure("BREAK", CodebookLedger.WIDTH_TIGHT)
	assert_eq(String(v3["ink_after"]), CodebookLedger.INK_BURNED_EYE)

	# BROAD sign doubles enemy decode rate (+2) and ignores TIGHT resistance -> instant BURNED_EYE!
	assert_eq(cb.toggle_sign_width("SHIFT"), CodebookLedger.WIDTH_BROAD)
	var vb := cb.record_sign_exposure("SHIFT")
	assert_eq(int(vb["delta"]), 2)
	assert_eq(String(vb["ink_after"]), CodebookLedger.INK_BURNED_EYE)


func test_cycle_slot_advances_dialect_entry_clears_burn_and_applies_pencil_fog() -> void:
	DataLoader.ensure_loaded()
	var logger := EventLogger.new()
	logger.set_context("ZONE_1_CHIMING_CANALS", "CAMP_01", 1)
	var cb := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)

	var initial_text_id := String(cb.get_slot("HOLD")["shout_text_id"])
	cb.record_shout_exposure("HOLD")
	cb.record_shout_exposure("HOLD")
	assert_eq(String(cb.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_BURNED_EAR)

	var res := cb.cycle_slot("HOLD", ["COMPANION_A", "COMPANION_B"] as Array[String], logger)
	assert_true(bool(res["ok"]))
	assert_ne(String(cb.get_slot("HOLD")["shout_text_id"]), initial_text_id, "Cycling slot advances to next deck phrase")
	assert_eq(String(cb.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_PENCIL_FOG)
	assert_true(cb.is_foggy_for_unit("HOLD", "COMPANION_A"))
	assert_true(cb.is_foggy_for_unit("HOLD", "COMPANION_B"))

	# Live clearing: clearing both companions restores crisp BLACK ink!
	assert_true(cb.clear_fog_for_unit("HOLD", "COMPANION_A"))
	assert_eq(String(cb.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_PENCIL_FOG, "Still foggy while COMPANION_B has fog")
	assert_true(cb.clear_fog_for_unit("HOLD", "COMPANION_B"))
	assert_eq(String(cb.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_BLACK, "Ink returns to BLACK when all fog cleared")

	# EventLogger tracks rotation for District Wager enforcement
	assert_false(logger.verify_wager_condition("CLEAR_WITHOUT_CODEBOOK_ROTATION", "ZONE_1_CHIMING_CANALS"))


func test_hand_over_the_pencil_authorship_gives_zero_fog_to_author_and_reduces_doubt() -> void:
	DataLoader.ensure_loaded()
	var logger := EventLogger.new()
	var cb := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)

	var res := cb.assign_authorship(
		"BREAK",
		"COMPANION_A",
		["COMPANION_A", "COMPANION_B"] as Array[String],
		"",
		logger
	)
	assert_true(bool(res["ok"]))
	assert_eq(String(cb.get_slot("BREAK")["author_id"]), "COMPANION_A")
	assert_false(cb.is_foggy_for_unit("BREAK", "COMPANION_A"), "Author must have zero Code Fog")
	assert_true(cb.is_foggy_for_unit("BREAK", "COMPANION_B"), "Non-author allies receive Code Fog")
	assert_lt(int(res["author_doubt_delta"]), 0, "Authorship must immediately reduce author Doubt")


func test_tear_card_with_lock_keeper_cant_applies_low_code_fog_bonus() -> void:
	DataLoader.ensure_loaded()
	var logger := EventLogger.new()
	var cb := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)
	cb.consume_passphrase("COMPANION_A")
	assert_eq(cb.get_unused_passphrase_count(), 2)

	var lock_keeper := DataLoader.get_dialect_deck("LOCK_KEEPER_CANT")
	var res := cb.tear_card(lock_keeper, ["COMPANION_A", "COMPANION_B"] as Array[String], logger)
	assert_true(bool(res["ok"]))
	assert_eq(cb.active_dialect_deck_id, "LOCK_KEEPER_CANT")
	assert_eq(cb.get_unused_passphrase_count(), 2, "Tear Card must preserve Passphrase Strip state")
	# LOW_CODE_FOG inflicts Code Fog on 1 fewer ally -> only 1 of 2 companions is fogged!
	assert_eq(res["fogged_unit_ids"].size(), 1, "Lock-Keeper Cant must inflict Code Fog on 1 fewer ally")
	assert_true(cb.is_foggy_for_unit("HOLD", "COMPANION_A"))
	assert_false(cb.is_foggy_for_unit("HOLD", "COMPANION_B"))


func test_coin_memory_passphrase_clean_vs_compromised_by_trailing_mimic() -> void:
	DataLoader.ensure_loaded()
	var logger := EventLogger.new()
	logger.set_context("ZONE_2_TALLY_VAULTS", "ROOM_CLEAN", 1)
	var clean_evt := logger.record_room_sighting("ROOM_CLEAN", "CRACKED_SEAL", "PROTAGONIST", {}, false)
	var trailed_evt := logger.record_room_sighting("ROOM_TRAILED", "OPEN_LEDGER", "PROTAGONIST", {}, true)

	# Build a combat encounter with an empty Passphrase Strip and a ready Stub-Walker Mimic
	var state := CombatState.new()
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 0)
	state.add_unit(CombatUnit.create_party_member("PROTAGONIST", {}, true))
	state.add_unit(CombatUnit.create_party_member("COMPANION_A", {}, false))
	state.add_unit(CombatUnit.create_enemy("MIMIC_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_TRUST_PREDATOR)))
	state.add_mimic_voice_sample("PROTAGONIST", 2)

	# Mint clean Coin Memory passphrase -> exposes Mimic cleanly!
	var clean_slip := state.codebook.replenish_passphrase_from_coin_memory(clean_evt, logger)
	assert_false(bool(clean_slip["compromised"]))

	var engine := CombatEngine.new(state, logger, D20Resolver.new(5))
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "MIMIC_01", "COMPANION_A": "MIMIC_01"},
		"commands": [CommandChannel.make_total_silence()],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_PASSPHRASE},
	})
	var res1: Dictionary = t1["actions"]["enemies"][0]
	assert_false(bool(res1["fooled"]))
	assert_eq(String(res1["verified_via"]), "PASSPHRASE_MATCH")

	# Mint compromised Coin Memory passphrase from room where Mimic trailed -> FAILS!
	var bad_slip := state.codebook.replenish_passphrase_from_coin_memory(trailed_evt, logger)
	assert_true(bool(bad_slip["compromised"]))

	var t2 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "MIMIC_01", "COMPANION_A": "MIMIC_01"},
		"commands": [CommandChannel.make_total_silence()],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_PASSPHRASE},
	})
	var res2: Dictionary = t2["actions"]["enemies"][0]
	assert_true(bool(res2["fooled"]), "Coin Memory from Mimic-trailed room must fail verification")
	assert_eq(String(res2["verified_via"]), "PASSPHRASE_COMPROMISED_BY_TRAILING_MIMIC")
	assert_eq(logger.get_friction_logs().size(), 1)
