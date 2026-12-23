extends GutTest
## Phase 5 Headless Blackout Camp 3-Shift OpSec Tests:
## Posture (COLD_CAMP vs SHUTTERED_LIGHT), Watch Roster (SLEEP/LIGHT_DOZE/PAIRED_WATCH/SOLO_WATCH),
## After-Action Friction Debriefs (OWN_THE_CALL/CROSS_EXAMINE/CUT_IT_SHORT),
## Codebook Swaps (Cycle/Authorship/Tear Card/Vocal Drill/Coin Memory),
## and Post-Camp exposure, Mimic sampling, and Factor leaked-intel ambush handoff.


func _make_camp_context(include_hector: bool = false, include_oma: bool = false) -> Dictionary:
	DataLoader.ensure_loaded()
	var ldtk := LdtkMap.new()
	ldtk.load_from_file("res://assets/maps/zone0_dry_sluices_floor.ldtk")

	var exp_state := ExplorationState.new()
	exp_state.district_id = "ZONE_0_DRY_SLUICES"
	exp_state.current_room_id = "ROOM_06_TALLY_BOOTH"
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	if include_hector:
		exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_side_companion("HECTOR"), false))
	elif include_oma:
		exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_side_companion("OMA"), false))
	else:
		exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))

	var logger := EventLogger.new()
	var eng := ExplorationEngine.new(ldtk, exp_state, DataLoader.store, logger, D20Resolver.new(505))
	var codebook := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 2)
	var camp := CampEngine.new(exp_state, codebook, logger)
	return {
		"exploration": eng,
		"state": exp_state,
		"codebook": codebook,
		"logger": logger,
		"camp": camp,
	}


func test_watch_roster_sleep_vs_light_doze_paired_watch_and_hector_solo_ban() -> void:
	var ctx := _make_camp_context(false, false)
	var exp_state: ExplorationState = ctx["state"]
	var camp: CampEngine = ctx["camp"]

	# Give COMPANION_A (Milos) TUNNEL_VISION with low Doubt (15 < 50) -> should get RESTED_SLEEP!
	# Give COMPANION_B (Clara) TUNNEL_VISION with high Doubt (60 >= 50) -> must degrade to LIGHT_DOZE!
	exp_state.psychology.on_acute_threat(["COMPANION_A", "COMPANION_B"] as Array[String], 30, true)
	exp_state.psychology.get_profile("COMPANION_B").apply_doubt_delta(25, "TEST_HIGH_DOUBT")
	exp_state.psychology.sync_all_to_units(exp_state.party_units)

	camp.start_camp()
	camp.set_posture(CampState.POSTURE_SHUTTERED_LIGHT)
	camp.assign_watch_role("PROTAGONIST", CampState.ROLE_SOLO_WATCH)
	camp.assign_watch_role("COMPANION_A", CampState.ROLE_SLEEP)
	camp.assign_watch_role("COMPANION_B", CampState.ROLE_SLEEP)

	var s1 := camp.execute_watch_shift()
	assert_true(bool(s1["ok"]))
	assert_eq(int(s1["shifts_remaining"]), 2)
	assert_eq(int(s1["exposure_gained_total"]), 1, "SHUTTERED_LIGHT must tick +1 exposure per shift")
	assert_eq(String(s1["unit_results"]["COMPANION_A"]["outcome"]), "RESTED_SLEEP")
	assert_false(
		exp_state.psychology.get_profile("COMPANION_A").has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION),
		"RESTED_SLEEP under SHUTTERED_LIGHT must clear TUNNEL_VISION"
	)
	assert_eq(
		String(s1["unit_results"]["COMPANION_B"]["outcome"]),
		"LIGHT_DOZE",
		"Sleeper with high Doubt toward Watchman must degrade to LIGHT_DOZE"
	)
	assert_true(
		exp_state.psychology.get_profile("COMPANION_B").has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION),
		"LIGHT_DOZE must leave TUNNEL_VISION symptoms active"
	)

	# Shift 2: PAIRED_WATCH (Anchor Method) clears JUMPY_EYES when paired with a steady ally!
	exp_state.psychology.on_ambient_noise(["COMPANION_A"] as Array[String], 35)
	assert_true(exp_state.psychology.get_profile("COMPANION_A").has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES))
	camp.assign_watch_role("PROTAGONIST", CampState.ROLE_PAIRED_WATCH)
	camp.assign_watch_role("COMPANION_A", CampState.ROLE_PAIRED_WATCH)
	var s2 := camp.execute_watch_shift()
	assert_true(bool(s2["unit_results"]["COMPANION_A"]["cleared_jumpy_eyes"]), "PAIRED_WATCH Anchor Method must remove JUMPY_EYES")
	assert_false(exp_state.psychology.get_profile("COMPANION_A").has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES))

	# Shift 3 exhausts 3-Shift budget; 4th shift must be rejected.
	var s3 := camp.execute_watch_shift()
	assert_true(bool(s3["ok"]))
	assert_eq(int(s3["shifts_remaining"]), 0)
	var s4 := camp.execute_watch_shift()
	assert_false(bool(s4["ok"]))
	assert_eq(String(s4["reason"]), "NO_SHIFTS_REMAINING")

	# Hector (UNCANNY_CAMP_PRESENCE) is forbidden from SOLO_WATCH.
	var h_ctx := _make_camp_context(true, false)
	var h_camp: CampEngine = h_ctx["camp"]
	h_camp.start_camp()
	var ban := h_camp.assign_watch_role("COMPANION_B", CampState.ROLE_SOLO_WATCH)
	assert_false(bool(ban["ok"]))
	assert_eq(String(ban["reason"]), "FORBIDDEN_FROM_SOLO_WATCH")


func test_oma_flameless_lime_stew_heals_full_in_cold_camp() -> void:
	var ctx := _make_camp_context(false, true) # Includes OMA (FLAMELESS_LIME_STEW)
	var exp_state: ExplorationState = ctx["state"]
	var camp: CampEngine = ctx["camp"]

	exp_state.psychology.on_acute_threat(["COMPANION_A"] as Array[String], 30, true)
	camp.start_camp()
	assert_eq(camp.camp_state.posture, CampState.POSTURE_COLD_CAMP)
	var s1 := camp.execute_watch_shift()
	assert_eq(int(s1["unit_results"]["COMPANION_A"]["nerve_healed"]), 22, "Oma's FLAMELESS_LIME_STEW grants full recovery in COLD_CAMP")
	assert_false(exp_state.psychology.get_profile("COMPANION_A").has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION))


func test_debrief_own_the_call_cross_examine_and_cut_it_short() -> void:
	var ctx := _make_camp_context()
	var exp_state: ExplorationState = ctx["state"]
	var logger: EventLogger = ctx["logger"]
	var camp: CampEngine = ctx["camp"]

	# Log physical evidence + 3 friction events before entering camp.
	logger.record_evidence("ROOM_01_NORTH_GATE", "FORGED_CHALK_MARK")
	logger.record_friction("COMPANION_A", "HURT_BY_BLUFF")
	logger.record_friction("COMPANION_B", "FOOLED_BY_MIMIC")
	logger.record_friction("COMPANION_A", "MISSED_SIGN")

	exp_state.psychology.get_profile("COMPANION_A").doubt_hidden = 45
	exp_state.psychology.get_profile("COMPANION_B").doubt_hidden = 45

	var open_res := camp.start_camp()
	assert_eq(int(open_res["pending_debriefs"]), 3, "Camp must auto-queue logged Friction events")

	# 1. OWN_THE_CALL: accepts Binding Promise -> -25 Doubt + 1 camp noise!
	var d1 := camp.resolve_debrief(0, CampEngine.DEBRIEF_OWN_THE_CALL, {"binding_rule": CompanionPsychology.PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN})
	assert_true(bool(d1["ok"]))
	assert_eq(exp_state.psychology.get_profile("COMPANION_A").doubt_hidden, 20)
	assert_eq(exp_state.psychology.get_profile("COMPANION_A").binding_promises.size(), 1)
	assert_eq(camp.camp_state.camp_noise, 1)

	# 2. CROSS_EXAMINE with valid logged evidence -> clears party Doubt (-18)!
	var d2 := camp.resolve_debrief(0, CampEngine.DEBRIEF_CROSS_EXAMINE, {"cited_evidence_id": "FORGED_CHALK_MARK"})
	assert_true(bool(d2["evidence_verified"]))
	assert_eq(exp_state.psychology.get_profile("COMPANION_B").doubt_hidden, 27, "Verified Cross-Examine must reduce party Doubt")
	assert_eq(camp.camp_state.camp_noise, 2)

	# 3. CUT_IT_SHORT -> zero Camp Noise, leaves Doubt unchanged!
	var doubt_a_before := exp_state.psychology.get_profile("COMPANION_A").doubt_hidden
	var d3 := camp.resolve_debrief(0, CampEngine.DEBRIEF_CUT_IT_SHORT)
	assert_eq(int(d3["noise_added"]), 0)
	assert_eq(camp.camp_state.camp_noise, 2)
	assert_eq(exp_state.psychology.get_profile("COMPANION_A").doubt_hidden, doubt_a_before)


func test_camp_codebook_authorship_vocal_drill_coin_memory_and_post_camp_ambush_handoff() -> void:
	var ctx := _make_camp_context()
	var exp_state: ExplorationState = ctx["state"]
	var codebook: CodebookLedger = ctx["codebook"]
	var logger: EventLogger = ctx["logger"]
	var camp: CampEngine = ctx["camp"]

	# Log a sighting for Coin Memory AND simulate a prior Factor Haggle camp leak!
	logger.record_room_sighting("ROOM_02_EAST_SLUICE", "DEAD_LAMP_SLUICE", "PROTAGONIST", {}, false)
	exp_state.record_rumor_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK, "THE_FACTOR")

	camp.start_camp()

	# Hand Over the Pencil (Authorship) -> 0 fog for author, fog for others, immediate -15 Doubt on author!
	var doubt_b_before := exp_state.psychology.get_profile("COMPANION_B").doubt_hidden
	var auth := camp.rotate_assign_authorship(CodebookLedger.SLOT_HOLD, "COMPANION_B")
	assert_true(bool(auth["ok"]))
	assert_false(codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_B"), "Author must have 0 Code Fog")
	assert_true(codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A"), "Other allies must get Code Fog")
	assert_eq(exp_state.psychology.get_profile("COMPANION_B").doubt_hidden, doubt_b_before - 15)

	# Vocal Drill clears all Code Fog at cost of 1 Shift + 2 Camp Noise!
	var drill := camp.run_vocal_drill_shift()
	assert_true(bool(drill["ok"]))
	assert_false(codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A"))
	assert_eq(camp.camp_state.camp_noise, 2)

	# Coin Memory replenishes Passphrase strip from logged room sighting.
	var pass_before := codebook.get_unused_passphrase_count()
	var coin := camp.mint_coin_memory_passphrase(0)
	assert_true(bool(coin["ok"]))
	assert_eq(codebook.get_unused_passphrase_count(), pass_before + 1)

	# Breaking camp wires Camp Noise (2 -> Mimic sample!), Room Exposure, AND Factor leaked intel -> 0-Gaze Post-Camp Ambush!
	var exp_before := exp_state.room_exposure
	var summary := camp.break_camp()
	assert_true(bool(summary["ok"]))
	assert_true(bool(summary["mimic_sampled"]), "Loud camp (noise >= 2) must feed LOUD_CAMP_DEBRIEF Mimic voice sample")
	assert_gt(exp_state.room_exposure, exp_before)
	assert_true(bool(summary["ambush_armed"]), "Leaked Factor camp intel must arm post-camp doorway ambush")
	assert_eq(String(summary["ambush_reason"]), "SPECULATOR_CAMP_INTEL_LEAK")
	assert_true(bool(exp_state.pending_combat_setup.get("is_zero_gaze_ambush", false)))
	assert_gt(summary["alerted_patrol_ids"].size(), 0)
