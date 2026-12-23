extends GutTest
## Phase 3 Acceptance & Integration Tests:
## Hidden Nerve & Doubt accumulators, all 5 deterministic psychological states (liabilities + upsides),
## Binding Promise lifecycle/violations, companion traits, and COSTLY_SUCCESS Exposure/Doubt costs.


func _make_engine(include_mimic: bool = true) -> CombatEngine:
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.district_id = "ZONE_0_DRY_SLUICES"
	state.room_id = "PHASE3_TEST_ROOM"
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 3)

	var protag := CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true, CombatUnit.LANE_FRONT)
	var comp_a := CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false, CombatUnit.LANE_FRONT)
	var comp_b := CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false, CombatUnit.LANE_REAR)
	state.add_unit(protag)
	state.add_unit(comp_a)
	state.add_unit(comp_b)

	var slip_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)
	var listener_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SOUND_SENSITIVE)
	state.add_unit(CombatUnit.create_enemy("STALKER_01", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("STALKER_02", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("LISTENER_01", listener_profile, CombatUnit.LANE_MID))

	if include_mimic:
		var mimic_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_TRUST_PREDATOR)
		state.add_unit(CombatUnit.create_enemy("MIMIC_01", mimic_profile, CombatUnit.LANE_REAR))

	state.gaze_graph.set_gaze(protag, "STALKER_01")
	state.gaze_graph.set_gaze(comp_a, "STALKER_02")
	state.gaze_graph.set_gaze(comp_b, "STALKER_01")

	return CombatEngine.new(state, EventLogger.new(), D20Resolver.new(303))


func test_acceptance_tunnel_vision_ignores_tight_accepts_broad_blocks_distraction_and_adds_plus4_focus() -> void:
	var engine := _make_engine(false)
	var psych_a := engine.state.psychology.get_profile("COMPANION_A")

	# Accumulate hidden Nerve via acute threat to trigger TUNNEL_VISION deterministically.
	var nerve_res := engine.state.psychology.on_acute_threat(["COMPANION_A"] as Array[String], 25, true, engine.event_logger)
	assert_eq(nerve_res.size(), 1)
	assert_true(psych_a.has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION), "Acute threat above threshold must activate TUNNEL_VISION")
	engine.state.psychology.sync_all_to_units(engine.state.units)

	# Liability 1: Gaze locked onto STALKER_02 cannot switch to STALKER_01 during Pre-Turn Gaze.
	var lock_attempt := engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_A"), "STALKER_01", 0, false, true)
	assert_false(bool(lock_attempt["ok"]), "TUNNEL_VISION must lock Gaze onto last threat")
	assert_eq(String(lock_attempt["reason"]), "LOCKED_BY_TUNNEL_VISION")

	# Liability 2: Ignores TIGHT Hand Signal.
	var t1 := engine.resolve_turn({
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_HOLD, "", CodebookLedger.WIDTH_TIGHT)],
	})
	assert_false(bool(t1["command_outcomes"][0]["ally_obeyed"]), "TUNNEL_VISION must ignore TIGHT hand sign")
	assert_eq(String(t1["command_outcomes"][0]["missed_reason"]), "TUNNEL_VISION_MISSED_TIGHT_SIGN")

	# Counterplay: Accepts BROAD Hand Signal.
	var t2 := engine.resolve_turn({
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_HOLD, "", CodebookLedger.WIDTH_BROAD)],
	})
	assert_true(bool(t2["command_outcomes"][0]["ally_obeyed"]), "TUNNEL_VISION must accept BROAD hand sign")

	# Upside 1: Immune to distraction mechanics (even if JUMPY_EYES is also present, refuses to break Stalker pin).
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_A"), "STALKER_02", 0, false, false)
	psych_a.activate_nerve_state(CompanionPsychology.STATE_JUMPY_EYES)
	var t3 := engine.resolve_turn({
		"off_flank_sound": true,
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(t3["jumpy_snaps"].size(), 1)
	assert_false(bool(t3["jumpy_snaps"][0]["snapped"]), "TUNNEL_VISION must block off-flank distraction snap")
	assert_eq(String(t3["jumpy_snaps"][0]["blocked_by"]), CompanionPsychology.STATE_TUNNEL_VISION)
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_A"), "STALKER_02")

	# Upside 2: Adds +4 to FOCUS d20 Risk Checks.
	var focus_req := engine.build_risk_check_request(
		"HOLD_PIN_FOCUS",
		"COMPANION_A",
		D20Resolver.TRIGGER_COMBAT_IMPROVISATION,
		14,
		["FOCUS"] as Array[String]
	)
	var preview := engine.d20_resolver.preview_odds(focus_req)
	assert_eq(int(preview["net_modifier"]), 4, "TUNNEL_VISION must add +4 to FOCUS Risk Checks")
	var roll_res := engine.d20_resolver.resolve(focus_req, 10, engine.event_logger)
	assert_eq(int(roll_res["total"]), 14)
	assert_eq(String(roll_res["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)


func test_acceptance_costly_success_dc_minus_1_to_3_applies_exposure_and_doubt_cost() -> void:
	var engine := _make_engine(false)
	var psych_a := engine.state.psychology.get_profile("COMPANION_A")
	var psych_b := engine.state.psychology.get_profile("COMPANION_B")
	var initial_exposure := engine.state.room_exposure
	var initial_doubt_a := psych_a.doubt_hidden
	var initial_doubt_b := psych_b.doubt_hidden

	# Verify exact DC-1, DC-2, DC-3 band triggers COSTLY_SUCCESS while DC is CLEAN and DC-4 is HARD_FAIL.
	var req := engine.build_risk_check_request(
		"IMPROVISED_GUTTER_LEAP",
		"PROTAGONIST",
		D20Resolver.TRIGGER_EXPLORATION_GAMBLE,
		15,
		[] as Array[String],
		{},
		[] as Array[Dictionary],
		"ROOM_EXPOSURE",
		2
	)
	assert_eq(String(engine.d20_resolver.resolve(req, 15)["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)
	assert_eq(String(engine.d20_resolver.resolve(req, 14)["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS, "DC - 1 must be COSTLY_SUCCESS")
	assert_eq(String(engine.d20_resolver.resolve(req, 13)["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS, "DC - 2 must be COSTLY_SUCCESS")
	assert_eq(String(engine.d20_resolver.resolve(req, 12)["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS, "DC - 3 must be COSTLY_SUCCESS")
	assert_eq(String(engine.d20_resolver.resolve(req, 11)["outcome"]), D20Resolver.OUTCOME_HARD_FAIL, "DC - 4 must be HARD_FAIL")

	# Apply COSTLY_SUCCESS with both ROOM_EXPOSURE and DOUBT_SPIKE costs.
	req["costly_costs"] = [
		{"cost_type": "ROOM_EXPOSURE", "cost_value": 2},
		{"cost_type": "DOUBT_SPIKE", "cost_value": 20},
	]
	var costly_res := engine.d20_resolver.resolve(req, 13, engine.event_logger)
	assert_eq(String(costly_res["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS)
	assert_true(bool(costly_res["succeeded"]), "COSTLY_SUCCESS must still succeed with forward momentum")

	var applied := engine.apply_risk_check_result(costly_res)
	assert_eq(int(applied["room_exposure_added"]), 2)
	assert_eq(engine.state.room_exposure, initial_exposure + 2, "COSTLY_SUCCESS must apply ROOM_EXPOSURE cost")
	assert_eq(psych_a.doubt_hidden, initial_doubt_a + 20, "COSTLY_SUCCESS must apply DOUBT_SPIKE cost to COMPANION_A")
	assert_eq(psych_b.doubt_hidden, initial_doubt_b + 20, "COSTLY_SUCCESS must apply DOUBT_SPIKE cost to COMPANION_B")
	assert_true(
		engine.state.get_unit("COMPANION_B").has_doubt_state(CompanionPsychology.STATE_MANDATORY_VERIFICATION),
		"Spiking Clara's Doubt past 50 must deterministically trigger MANDATORY_VERIFICATION"
	)


func test_jumpy_eyes_off_flank_snap_drops_slip_and_upside_detects_hazards_and_mods() -> void:
	var engine := _make_engine(false)
	var psych_a := engine.state.psychology.get_profile("COMPANION_A")

	# Ambient noise pushes Milos (starting_nerve 20) + 25 -> 45 -> activates JUMPY_EYES.
	engine.state.psychology.on_ambient_noise(["COMPANION_A"] as Array[String], 25, engine.event_logger)
	assert_true(psych_a.has_nerve_state(CompanionPsychology.STATE_JUMPY_EYES))

	# Upside 1 & 2: d20 AMBUSH +3 and STEADY_HAND -3 modifiers.
	var ambush_mods := engine.state.psychology.collect_risk_check_modifiers("COMPANION_A", ["AMBUSH"] as Array[String])
	var steady_mods := engine.state.psychology.collect_risk_check_modifiers("COMPANION_A", ["STEADY_HAND"] as Array[String])
	assert_eq(int(ambush_mods[0]["value"]), 3, "JUMPY_EYES must grant +3 on AMBUSH checks")
	assert_eq(int(steady_mods[0]["value"]), -3, "JUMPY_EYES must inflict -3 on STEADY_HAND checks")

	# Turn with off_flank_sound + hidden stealth hazards:
	# Liability: COMPANION_A snaps Gaze off STALKER_02 -> LANE_FLANK -> STALKER_02 triggers UNWATCHED!
	# Upside: COMPANION_A auto-detects stealth hazards without rolling!
	var res := engine.resolve_turn({
		"off_flank_sound": true,
		"stealth_hazards": ["TRIPWIRE_EAST", "FLANK_SLIP_VENT"],
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(res["detected_hazards"].size(), 2, "JUMPY_EYES must auto-detect stealth hazards")
	assert_true(res["detected_hazards"][0]["detected_by"].has("COMPANION_A"))
	assert_eq(res["jumpy_snaps"].size(), 1)
	assert_true(bool(res["jumpy_snaps"][0]["snapped"]), "JUMPY_EYES must snap Gaze toward off-flank noise")
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_A"), "LANE_FLANK")
	assert_eq(res["unwatched_triggers"].size(), 1, "Snapping Gaze off STALKER_02 must trigger UNWATCHED disruption")
	assert_eq(String(res["unwatched_triggers"][0]["unit_id"]), "STALKER_02")


func test_broken_noise_mutters_feed_mimic_alert_listener_and_expose_stagger_and_tells() -> void:
	var engine := _make_engine(true)
	var comp_a := engine.state.get_unit("COMPANION_A")
	var psych_a := engine.state.psychology.get_profile("COMPANION_A")

	# Drop COMPANION_A to <= 35% HP -> on_unit_damaged pushes Nerve +30 -> BROKEN_NOISE!
	comp_a.hp = 6
	engine.state.psychology.on_unit_damaged(comp_a, engine.event_logger)
	assert_true(psych_a.has_nerve_state(CompanionPsychology.STATE_BROKEN_NOISE), "Low HP must trigger BROKEN_NOISE")

	var exposure_before := engine.state.room_exposure
	var turn_res := engine.resolve_turn({
		"protagonist_action": {"action": "HOLD"},
		"commands": [CommandChannel.make_total_silence()],
	})
	var bn: Dictionary = turn_res["broken_noise"]
	assert_eq(bn["mutterers"], ["COMPANION_A"] as Array[String], "Only wounded BROKEN_NOISE companion must emit audible muttering")
	assert_eq(engine.state.room_exposure, exposure_before + 1, "BROKEN_NOISE muttering must add +1 Room Exposure")
	assert_true(bn["listeners_alerted"].has("LISTENER_01"), "BROKEN_NOISE must alert active Bell-Ear Listeners")
	assert_eq(engine.get_bell_ear_ai("LISTENER_01").state, BellEarAI.STATE_CLOCKING)
	assert_eq(engine.state.get_mimic_voice_samples("COMPANION_A"), 1, "BROKEN_NOISE muttering must feed Stub-Walker Mimic sample")

	# Upside: passively reveals enemy stagger thresholds and Mimic tells!
	var intel: Array = bn["revealed_enemy_intel"]
	assert_gt(intel.size(), 0, "BROKEN_NOISE upside must reveal enemy stagger/tell intel")
	var found_mimic := false
	for entry in intel:
		if String(entry["enemy_id"]) == "MIMIC_01":
			found_mimic = true
			assert_gt(int(entry["stagger_threshold"]), 0)
			assert_gt(entry["tells"].size(), 0, "BROKEN_NOISE must expose Mimic tells")
	assert_true(found_mimic, "Revealed enemy intel must include MIMIC_01 tells")


func test_mandatory_verification_and_bluff_refusal_liabilities_and_mimic_upsides() -> void:
	var engine := _make_engine(true)
	var comp_a := engine.state.get_unit("COMPANION_A")
	var psych_a := engine.state.psychology.get_profile("COMPANION_A")

	# 1. Mimic fool triggers MANDATORY_VERIFICATION via PsychologyEngine.
	engine.state.psychology.on_fooled_by_mimic(comp_a, engine.event_logger)
	assert_true(psych_a.has_doubt_state(CompanionPsychology.STATE_MANDATORY_VERIFICATION))

	# High Doubt penalizes COOP d20 Risk Checks by -3.
	var coop_mods := engine.state.psychology.collect_risk_check_modifiers("COMPANION_A", ["COOP"] as Array[String])
	assert_eq(int(coop_mods[0]["value"]), -3, "High Doubt / MANDATORY_VERIFICATION must apply -3 to COOP checks")

	# Liability: Shouting at MANDATORY_VERIFICATION ally forces them to burn Gaze checking Protagonist face.
	var t1 := engine.resolve_turn({
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_true(bool(t1["command_outcomes"][0]["broke_gaze"]), "MANDATORY_VERIFICATION ally must burn Gaze on Shout")
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_A"), "PROTAGONIST")

	# Upside: Even with VERIFY_NONE choice, MANDATORY_VERIFICATION refuses to be blindly fooled by Mimic!
	engine.state.gaze_graph.set_gaze(comp_a, "STALKER_02", 0, false, false)
	engine.state.add_mimic_voice_sample("PROTAGONIST", 2)
	var mimic_ai := engine.get_stub_walker_ai("MIMIC_01")
	var fake_res := mimic_ai.resolve_fake_shout(
		engine.state.get_unit("MIMIC_01"),
		comp_a,
		CodebookLedger.SLOT_SHIFT,
		StubWalkerAI.VERIFY_NONE,
		engine.state,
		engine.event_logger
	)
	assert_false(bool(fake_res["fooled"]), "MANDATORY_VERIFICATION ally cannot be trivially tricked by unverified Mimic shout")
	assert_eq(String(fake_res["verified_via"]), "BURNED_GAZE_VISUAL_VERIFY")

	# 2. Escalate to BLUFF_REFUSAL -> Liability: refuses Tactical Bluff & defaults Silent AI to SELF_PRESERVE.
	psych_a.apply_doubt_delta(40, "BROKEN_BINDING_PROMISE", engine.event_logger)
	psych_a.sync_to_unit(comp_a)
	assert_true(comp_a.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL))
	assert_eq(String(comp_a.silent_ai_profile["priority"]), "SELF_PRESERVE")

	# Upside: Auto-rejects Mimic fake shout WITHOUT breaking Gaze on STALKER_02!
	engine.state.gaze_graph.set_gaze(comp_a, "STALKER_02", 0, false, false)
	var fake_res2 := mimic_ai.resolve_fake_shout(
		engine.state.get_unit("MIMIC_01"),
		comp_a,
		CodebookLedger.SLOT_SHIFT,
		StubWalkerAI.VERIFY_NONE,
		engine.state,
		engine.event_logger
	)
	assert_false(bool(fake_res2["fooled"]))
	assert_false(bool(fake_res2["broke_gaze"]), "BLUFF_REFUSAL must auto-reject Mimic shout WITHOUT breaking Gaze")
	assert_eq(String(fake_res2["verified_via"]), "TRAIT_OR_DOUBT_AUTO_REJECT")
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_A"), "STALKER_02")

	# Liability: Refuses Tactical Bluff even if Bluff Key was previously armed, and runs SELF_PRESERVE Silent AI.
	engine.state.set_invert_bluff("COMPANION_A")
	var t2 := engine.resolve_turn({
		"commands": [CommandChannel.make_tactical_bluff("COMPANION_A", CodebookLedger.SLOT_HOLD, "STALKER_02")],
	})
	assert_false(bool(t2["command_outcomes"][0]["bluff_succeeded"]))
	assert_eq(String(t2["command_outcomes"][0]["missed_reason"]), "BLUFF_REFUSAL")
	var ran_self_preserve := false
	for sai in t2["actions"]["silent_ai"]:
		if String(sai["actor_id"]) == "COMPANION_A" and String(sai["action"]) == "SELF_PRESERVE":
			ran_self_preserve = true
	assert_true(ran_self_preserve, "BLUFF_REFUSAL ally must default to SELF_PRESERVE Silent AI")


func test_binding_promise_lifecycle_fulfillment_and_violation_triggers_bluff_refusal() -> void:
	var engine := _make_engine(false)
	var psych_b := engine.state.psychology.get_profile("COMPANION_B") # Clara starts at Doubt 35
	var comp_b := engine.state.get_unit("COMPANION_B")

	# Accepting a Binding Promise immediately lowers Doubt by 20 (35 -> 15).
	var add_res := psych_b.add_binding_promise(CompanionPsychology.PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN, 2, 20, engine.event_logger)
	assert_true(bool(add_res["added"]))
	assert_eq(psych_b.doubt_hidden, 15, "Accepting a Binding Promise must reduce Doubt immediately")
	assert_true(psych_b.get_diegetic_tells().has("BOUND_OATH"))

	# Honoring promise: Hand Sign first -> then Shout -> zero violations!
	var t1 := engine.resolve_turn({
		"commands": [CommandChannel.make_hand_signal("COMPANION_B", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t1["promise_violations"].size(), 0)
	var t2 := engine.resolve_turn({
		"commands": [CommandChannel.make_shout("COMPANION_B", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t2["promise_violations"].size(), 0, "Shouting AFTER prior Hand Sign honors NO_BLIND_SHOUT_WITHOUT_SIGN")

	# Advancing 2 rooms fulfills and clears the Binding Promise cleanly.
	assert_true(engine.state.psychology.advance_room_for_all().is_empty())
	var fulfilled := engine.state.psychology.advance_room_for_all()
	assert_true(fulfilled.has("COMPANION_B"), "Binding Promise must fulfill after N rooms")
	assert_eq(psych_b.binding_promises.size(), 0)

	# Now make a KEEP_LANTERN_LIT promise and VIOLATE it via SNUFF_LANTERN!
	psych_b.add_binding_promise(CompanionPsychology.PROMISE_KEEP_LANTERN_LIT, 2, 10, engine.event_logger)
	var t3 := engine.resolve_turn({
		"protagonist_action": {"action": "SNUFF_LANTERN"},
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(t3["promise_violations"].size(), 1, "Extinguishing lantern must violate KEEP_LANTERN_LIT promise")
	assert_true(bool(t3["promise_violations"][0]["bluff_refusal_active"]))
	assert_true(comp_b.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL), "Violating Binding Promise must trigger BLUFF_REFUSAL")
	assert_eq(String(comp_b.silent_ai_profile["priority"]), "SELF_PRESERVE")
	var frictions := engine.event_logger.get_friction_logs()
	assert_gt(frictions.size(), 0, "Broken Binding Promise must record Camp Debrief friction log")


func test_companion_traits_clinical_calm_walking_blind_spot_doubt_immunity_and_recovery() -> void:
	DataLoader.ensure_loaded()
	var bettina := CombatUnit.create_party_member("BETTINA", DataLoader.get_playable_lead("BETTINA"))
	var joram := CombatUnit.create_party_member("JORAM", DataLoader.get_playable_lead("JORAM"))
	var grist := CombatUnit.create_party_member("GRIST", DataLoader.get_side_companion("GRIST"))
	var kes := CombatUnit.create_party_member("KES", DataLoader.get_side_companion("KES"))

	var psych := PsychologyEngine.new()
	var p_bet := psych.register_unit(bettina)
	var p_jor := psych.register_unit(joram)
	var p_gri := psych.register_unit(grist)
	var p_kes := psych.register_unit(kes)

	# CLINICAL_CALM halves visual horror Nerve gain (20 -> 10).
	var bet_before := p_bet.nerve_hidden
	var bet_res := p_bet.apply_nerve_delta(20, "ACUTE_THREAT", true)
	assert_eq(int(bet_res["effective_delta"]), 10, "CLINICAL_CALM must halve visual horror Nerve gain")
	assert_eq(p_bet.nerve_hidden, bet_before + 10)

	# WALKING_BLIND_SPOT (Joram) & SMOKED_GLASS_BUCKLER (Kes) are immune to TUNNEL_VISION; Joram gets +2 gamble bonus.
	p_jor.apply_nerve_delta(40, "ACUTE_THREAT", true)
	p_kes.apply_nerve_delta(40, "ACUTE_THREAT", true)
	assert_false(p_jor.has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION), "WALKING_BLIND_SPOT must block TUNNEL_VISION")
	assert_false(p_kes.has_nerve_state(CompanionPsychology.STATE_TUNNEL_VISION), "SMOKED_GLASS_BUCKLER must block TUNNEL_VISION")
	var jor_mods := p_jor.get_risk_check_modifiers([] as Array[String])
	assert_eq(int(jor_mods[0]["value"]), 2, "WALKING_BLIND_SPOT must grant +2 to Risk Checks")

	# GRIST is immune_to_doubt.
	var gri_res := p_gri.apply_doubt_delta(60, "BROKEN_BINDING_PROMISE")
	assert_eq(int(gri_res["effective_delta"]), 0)
	assert_false(p_gri.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL))

	# Recovery clears states AND restores original Silent AI priority after BLUFF_REFUSAL clears!
	var orig_priority := String(bettina.silent_ai_profile["priority"])
	p_bet.apply_doubt_delta(80, "BROKEN_BINDING_PROMISE")
	p_bet.sync_to_unit(bettina)
	assert_eq(String(bettina.silent_ai_profile["priority"]), "SELF_PRESERVE")
	p_bet.apply_doubt_delta(-70, "CAMP_DEBRIEF_OWN_CALL")
	p_bet.sync_to_unit(bettina)
	assert_false(p_bet.has_doubt_state(CompanionPsychology.STATE_BLUFF_REFUSAL))
	assert_eq(String(bettina.silent_ai_profile["priority"]), orig_priority, "Clearing BLUFF_REFUSAL must restore original Silent AI priority")
