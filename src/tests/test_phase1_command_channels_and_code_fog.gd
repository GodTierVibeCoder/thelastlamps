extends GutTest
## Phase 1 GUT tests: All 5 Command Channels, Dialect Deck buffers, Vanguard Screening,
## Tight vs Broad Hand Signals, Tunnel Vision, Deterministic Code Fog, and Silent AI.


func _make_engine(deck_id: String = "BENCH_MARK_CANT") -> CombatEngine:
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck(deck_id), "PROTAGONIST", 3)
	state.add_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false, CombatUnit.LANE_REAR))
	state.add_unit(CombatUnit.create_enemy("STALKER_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)))
	state.add_unit(CombatUnit.create_enemy("LISTENER_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SOUND_SENSITIVE)))
	state.add_unit(CombatUnit.create_enemy("MIMIC_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_TRUST_PREDATOR)))
	return CombatEngine.new(state, EventLogger.new(), D20Resolver.new(77))


func test_coded_callout_with_foundry_taps_buys_extra_safe_shout_turn() -> void:
	var engine := _make_engine("FOUNDRY_TAPS")

	# Turn 1: Exposure 1 -> RED_UNDERLINE, safe
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "PROTAGONIST"},
		"commands": [CommandChannel.make_coded_callout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t1["interrupts"].size(), 0)
	assert_eq(String(engine.state.codebook.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_RED_UNDERLINE)

	# Turn 2: Exposure 2 -> Still safe thanks to Foundry Taps (+1 exposure buffer)!
	var t2 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "PROTAGONIST"},
		"commands": [CommandChannel.make_coded_callout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t2["interrupts"].size(), 0, "Foundry Taps should grant 2nd safe shouted turn")
	assert_eq(String(engine.state.codebook.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_RED_UNDERLINE)

	# Turn 3: Exposure 3 -> BURNED_EAR + Listener pre-turn interrupt!
	var t3 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "PROTAGONIST"},
		"commands": [CommandChannel.make_coded_callout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t3["interrupts"].size(), 1, "3rd exposure with Foundry Taps must burn and interrupt")
	assert_eq(String(engine.state.codebook.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_BURNED_EAR)


func test_muffled_shout_blocks_listener_and_mimic_detection() -> void:
	var engine := _make_engine()
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "PROTAGONIST"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD, "", true)],
	})
	assert_false(bool(t1["command_outcomes"][0]["enemies_heard"]))
	assert_eq(String(engine.state.codebook.get_slot("HOLD")["shout_ink"]), CodebookLedger.INK_BLACK)
	assert_eq(engine.state.get_mimic_voice_samples("PROTAGONIST"), 0)


func test_hand_signal_tight_vs_broad_tunnel_vision_and_vanguard_screening() -> void:
	var engine := _make_engine("BENCH_MARK_CANT")
	var comp_a := engine.state.get_unit("COMPANION_A")
	var comp_b := engine.state.get_unit("COMPANION_B") # CLARA (AUDIT_AND_SCREEN)
	comp_a.add_nerve_state("TUNNEL_VISION")

	# Turn 1: TIGHT sign is missed by TUNNEL_VISION ally, and unobstructed MIMIC_01 decodes +1 (+RED_UNDERLINE).
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_BREAK, "STALKER_01", CodebookLedger.WIDTH_TIGHT)],
	})
	assert_false(bool(t1["command_outcomes"][0]["ally_obeyed"]), "TUNNEL_VISION ally must miss TIGHT hand sign")
	assert_eq(String(t1["command_outcomes"][0]["missed_reason"]), "TUNNEL_VISION_MISSED_TIGHT_SIGN")
	assert_true(t1["command_outcomes"][0]["decoded_by"].has("MIMIC_01"), "Unobstructed intelligent enemy decodes sign")
	assert_eq(String(engine.state.codebook.get_slot("BREAK")["sign_ink"]), CodebookLedger.INK_RED_UNDERLINE)

	# Note: COMPANION_B (CLARA) ran Autonomous Silent AI on Turn 1 -> SCREEN_PROTAGONIST_LOS is now active!
	assert_true(comp_b.is_screening_protagonist, "Clara Silent AI should screen Protagonist sightline")

	# Turn 2: BROAD sign IS spotted by TUNNEL_VISION ally, AND Clara's screen blocks MIMIC_01 decoding!
	var t2 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_SHIFT, "", CodebookLedger.WIDTH_BROAD)],
	})
	assert_true(bool(t2["command_outcomes"][0]["ally_obeyed"]), "TUNNEL_VISION ally must spot BROAD hand sign")
	assert_eq(t2["command_outcomes"][0]["decoded_by"].size(), 0, "Screening vanguard must block enemy visual decoding")
	assert_eq(String(engine.state.codebook.get_slot("SHIFT")["sign_ink"]), CodebookLedger.INK_BLACK)

	# Turn 3: Remove screen and flash BROAD sign -> doubles enemy visual decode rate (+2 -> instant BURNED_EYE!).
	comp_b.is_screening_protagonist = false
	var t3 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_TOOL, "", CodebookLedger.WIDTH_BROAD)],
	})
	assert_true(t3["command_outcomes"][0]["decoded_by"].has("MIMIC_01"))
	assert_eq(String(engine.state.codebook.get_slot("TOOL")["sign_ink"]), CodebookLedger.INK_BURNED_EYE)


func test_deterministic_code_fog_shout_glance_arrow_and_live_clearing() -> void:
	var engine := _make_engine()
	engine.state.codebook.add_fog_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A")
	assert_true(engine.state.codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A"))

	# Set Gaze before previewing so preview can warn of UNWATCHED risk!
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("PROTAGONIST"), "LANE_REAR")
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_A"), "STALKER_01")
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_B"), "LANE_REAR")

	var preview := engine.preview_command(CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD))
	assert_true(bool(preview["will_trigger_glance_arrow"]), "Foggy shout must preview Glance Arrow")
	assert_true(bool(preview["will_break_gaze"]))
	assert_true(preview["unwatched_risk_targets"].has("STALKER_01"), "Preview must warn STALKER_01 will go UNWATCHED")

	# Execute foggy shout: ally obeys exact order, briefly glances at Protagonist (dropping STALKER_01 -> UNWATCHED),
	# and live execution permanently clears PENCIL_FOG to BLACK ink!
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "LANE_REAR", "COMPANION_A": "STALKER_01", "COMPANION_B": "LANE_REAR"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_true(bool(t1["command_outcomes"][0]["glance_arrow"]))
	assert_true(bool(t1["command_outcomes"][0]["broke_gaze"]))
	assert_eq(t1["unwatched_triggers"].size(), 1, "Uncovered Glance Arrow drop must trigger Slip UNWATCHED")
	assert_false(engine.state.codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_A"), "Live execution must clear fog")
	assert_eq(engine.event_logger.query_by_type(EventLogger.EVT_CODE_FOG_CLEARED).size(), 1)


func test_deterministic_code_fog_hand_sign_delay_tick_preserves_gaze() -> void:
	var engine := _make_engine()
	engine.state.codebook.add_fog_for_unit(CodebookLedger.SLOT_BREAK, "COMPANION_A")

	engine.state.gaze_graph.set_gaze(engine.state.get_unit("PROTAGONIST"), "LANE_REAR")
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_A"), "STALKER_01")
	engine.state.gaze_graph.set_gaze(engine.state.get_unit("COMPANION_B"), "LANE_REAR")

	var preview := engine.preview_command(CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_BREAK, "STALKER_01"))
	assert_true(bool(preview["will_trigger_delay_tick"]), "Foggy hand sign must preview Delay Tick")
	assert_false(bool(preview["will_break_gaze"]), "Foggy hand sign must NOT break ally Gaze")

	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "LANE_REAR", "COMPANION_A": "STALKER_01", "COMPANION_B": "LANE_REAR"},
		"commands": [CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_BREAK, "STALKER_01")],
	})
	assert_true(bool(t1["command_outcomes"][0]["delay_tick"]))
	assert_false(bool(t1["command_outcomes"][0]["broke_gaze"]))
	assert_eq(t1["unwatched_triggers"].size(), 0, "STALKER_01 stays pinned during foggy hand sign")
	assert_eq(t1["actions"]["delayed"].size(), 1, "Foggy hand sign must resolve in end-of-round delayed slot")
	assert_true(bool(t1["actions"]["delayed"][0]["delayed_end_of_round"]))
	assert_false(engine.state.codebook.is_foggy_for_unit(CodebookLedger.SLOT_BREAK, "COMPANION_A"))


func test_rule_breaker_companions_dual_gaze_deaf_and_blind() -> void:
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.add_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	state.add_unit(CombatUnit.create_party_member("GRIST", DataLoader.get_side_companion("GRIST"), false))
	state.add_unit(CombatUnit.create_party_member("KES", DataLoader.get_side_companion("KES"), false))

	var slip_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)
	state.add_unit(CombatUnit.create_enemy("SLIP_1", slip_profile))
	state.add_unit(CombatUnit.create_enemy("SLIP_2", slip_profile))

	var engine := CombatEngine.new(state, EventLogger.new(), D20Resolver.new(99))

	# Kes is blind (0 Gaze locks) -> cannot lock Gaze onto a Slip
	var kes_attempt := state.gaze_graph.set_gaze(state.get_unit("KES"), "SLIP_1")
	assert_false(bool(kes_attempt["ok"]))
	assert_eq(String(kes_attempt["reason"]), "UNIT_CANNOT_GAZE")

	# Grist is deaf -> ignores Shout, runs Guard Hound Silent AI pinning BOTH Slips simultaneously!
	var t1 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "LANE_REAR",
		},
		"commands": [
			CommandChannel.make_shout("GRIST", CodebookLedger.SLOT_HOLD),
		],
	})
	assert_false(bool(t1["command_outcomes"][0]["ally_obeyed"]), "Deaf companion must ignore Shouts")
	assert_eq(state.gaze_graph.get_targets_of("GRIST").size(), 2, "Grist Silent AI pins 2 Slips at once")
	assert_eq(t1["unwatched_triggers"].size(), 0, "Both Slips pinned by Grist's dual Gaze")


func test_bluff_refusal_and_mandatory_verification_doubt_states() -> void:
	var engine := _make_engine()
	var comp_a := engine.state.get_unit("COMPANION_A")
	var comp_b := engine.state.get_unit("COMPANION_B")
	comp_a.add_doubt_state("MANDATORY_VERIFICATION")
	comp_b.add_doubt_state("BLUFF_REFUSAL")

	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01", "COMPANION_B": "STALKER_01"},
		"commands": [
			CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD),
			CommandChannel.make_bluff_key_sign("COMPANION_B"),
		],
	})

	assert_true(bool(t1["command_outcomes"][0]["broke_gaze"]), "MANDATORY_VERIFICATION burns Gaze on Shout")
	assert_false(bool(t1["command_outcomes"][1]["bluff_key_armed"]), "BLUFF_REFUSAL ignores Bluff Key setup")
	assert_false(engine.state.has_invert_bluff("COMPANION_B"))
