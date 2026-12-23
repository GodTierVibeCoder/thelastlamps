extends GutTest
## Phase 1 GUT tests: Stub-Walker (Mimic) voice harvesting, fake shouts,
## and all Voice Verification paths (Watching Protagonist, Passphrase, Burn Gaze, Trait Auto-Reject, Fooled).


func _build_mimic_engine(comp_a_profile: Dictionary = {}) -> CombatEngine:
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 2)
	state.add_unit(CombatUnit.create_party_member("PROTAGONIST", {}, true, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_party_member("COMPANION_A", comp_a_profile, false, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("STALKER_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)))
	state.add_unit(CombatUnit.create_enemy("MIMIC_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_TRUST_PREDATOR)))
	return CombatEngine.new(state, EventLogger.new(), D20Resolver.new(12))


func test_stub_walker_harvests_samples_and_unlocks_fake_shout_at_threshold() -> void:
	var engine := _build_mimic_engine()
	var mimic_ai := engine.get_stub_walker_ai("MIMIC_01")
	assert_eq(mimic_ai.state, StubWalkerAI.STATE_HARVESTING)
	assert_false(mimic_ai.can_issue_fake_shout("PROTAGONIST", engine.state))

	# Turn 1: 1st Shout -> 1 sample (still HARVESTING, cannot fake shout yet)
	engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(engine.state.get_mimic_voice_samples("PROTAGONIST"), 1)
	assert_eq(mimic_ai.state, StubWalkerAI.STATE_HARVESTING)

	# Turn 2: 2nd Shout -> 2 samples -> READY_MIMIC -> issues ISSUE_FAKE_SHOUT!
	# COMPANION_A chooses PASSPHRASE -> rejects without breaking Gaze!
	var t2 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_01"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_SHIFT)],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_PASSPHRASE},
	})
	assert_eq(engine.state.get_mimic_voice_samples("PROTAGONIST"), 2)
	var mimic_res: Dictionary = {}
	for e in t2["actions"]["enemies"]:
		if String(e.get("actor_id", "")) == "MIMIC_01":
			mimic_res = e
	assert_eq(String(mimic_res.get("action", "")), "ISSUE_FAKE_SHOUT")
	assert_false(bool(mimic_res.get("fooled", true)), "Passphrase must defeat fake shout")
	assert_eq(String(mimic_res.get("verified_via", "")), "PASSPHRASE_MATCH")
	assert_false(bool(mimic_res.get("broke_gaze", true)), "Passphrase verification keeps Gaze locked")
	assert_eq(engine.state.codebook.get_unused_passphrase_count(), 1, "1 Passphrase Slip consumed")
	assert_eq(mimic_ai.state, StubWalkerAI.STATE_EXPOSED)
	assert_eq(t2["unwatched_triggers"].size(), 0)


func test_stub_walker_burn_gaze_verification_exposes_stalker_to_unwatched() -> void:
	var engine := _build_mimic_engine()
	engine.state.add_mimic_voice_sample("PROTAGONIST", 2)
	engine = CombatEngine.new(engine.state, EventLogger.new(), D20Resolver.new(12))

	# Only COMPANION_A is watching STALKER_01; burning Gaze to visually verify Protagonist leaves STALKER_01 UNWATCHED!
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "LANE_REAR", "COMPANION_A": "STALKER_01"},
		"commands": [CommandChannel.make_total_silence()],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_BURN_GAZE},
	})
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_A"), "PROTAGONIST")
	assert_eq(engine.get_stub_walker_ai("MIMIC_01").state, StubWalkerAI.STATE_EXPOSED)
	assert_eq(t1["unwatched_triggers"].size(), 1, "Burning Gaze on sole Slip watcher must trigger UNWATCHED")


func test_stub_walker_unverified_fake_shout_fools_ally_and_logs_friction() -> void:
	var engine := _build_mimic_engine()
	engine.state.add_mimic_voice_sample("PROTAGONIST", 2)
	engine = CombatEngine.new(engine.state, EventLogger.new(), D20Resolver.new(12))

	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "LANE_REAR", "COMPANION_A": "STALKER_01"},
		"commands": [CommandChannel.make_total_silence()],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_NONE},
	})
	var mimic_res: Dictionary = {}
	for e in t1["actions"]["enemies"]:
		if String(e.get("actor_id", "")) == "MIMIC_01":
			mimic_res = e
	assert_true(bool(mimic_res.get("fooled", false)), "Unverified ally must be fooled by Mimic")
	assert_true(engine.state.get_unit("COMPANION_A").has_doubt_state("MANDATORY_VERIFICATION"))
	assert_eq(engine.event_logger.get_friction_logs().size(), 1, "Getting fooled must log friction for Camp Debrief")
	assert_eq(t1["unwatched_triggers"].size(), 1, "Fooled ally dropped Gaze on STALKER_01")


func test_stub_walker_auto_rejected_by_clara_suspicious_audit_without_breaking_gaze() -> void:
	DataLoader.ensure_loaded()
	var engine := _build_mimic_engine(DataLoader.get_playable_lead("CLARA"))
	engine.state.add_mimic_voice_sample("PROTAGONIST", 2)
	engine = CombatEngine.new(engine.state, EventLogger.new(), D20Resolver.new(12))

	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "LANE_REAR", "COMPANION_A": "STALKER_01"},
		"commands": [CommandChannel.make_total_silence()],
		"mimic_verification_choices": {"COMPANION_A": StubWalkerAI.VERIFY_NONE},
	})
	var mimic_res: Dictionary = {}
	for e in t1["actions"]["enemies"]:
		if String(e.get("actor_id", "")) == "MIMIC_01":
			mimic_res = e
	assert_false(bool(mimic_res.get("fooled", true)))
	assert_eq(String(mimic_res.get("verified_via", "")), "TRAIT_OR_DOUBT_AUTO_REJECT")
	assert_eq(t1["unwatched_triggers"].size(), 0, "Auto-reject must preserve Gaze pin on STALKER_01")


func test_stub_walker_skips_ally_already_locking_gaze_on_protagonist() -> void:
	var engine := _build_mimic_engine()
	engine.state.add_mimic_voice_sample("PROTAGONIST", 2)
	engine = CombatEngine.new(engine.state, EventLogger.new(), D20Resolver.new(12))

	# COMPANION_A is locking Gaze on PROTAGONIST -> Mimic has no valid fake-shout target!
	var t1 := engine.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "PROTAGONIST"},
		"commands": [CommandChannel.make_total_silence()],
	})
	var mimic_res: Dictionary = {}
	for e in t1["actions"]["enemies"]:
		if String(e.get("actor_id", "")) == "MIMIC_01":
			mimic_res = e
	assert_ne(String(mimic_res.get("action", "")), "ISSUE_FAKE_SHOUT", "Mimic cannot fake-shout ally watching Protagonist")
