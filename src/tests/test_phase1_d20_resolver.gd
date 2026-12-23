extends GutTest
## Phase 1 GUT tests: d20_resolver.gd (live modifier stack, Push Your Luck,
## deterministic seeded RNG, Four-Tier Outcome boundaries, and Combat Improvisation integration).


func _sample_request() -> Dictionary:
	return {
		"check_id": "BLIND_TOUCH_CRATE_01",
		"actor_id": "PROTAGONIST",
		"trigger_category": D20Resolver.TRIGGER_EXPLORATION_GAMBLE,
		"target_dc": 14,
		"modifiers": [
			D20Resolver.make_modifier("DARKNESS", -3),
			D20Resolver.make_modifier("TUNNEL_VISION_FOCUS", 4),
			D20Resolver.make_modifier("RESTED_SLEEP", 2),
		],
		"push_options": [
			D20Resolver.make_push_option("STRIKE_MATCH", 3, "ROOM_EXPOSURE", 1, false),
			D20Resolver.make_push_option("ALLY_SPOT", 2, "DROP_REAR_GAZE", 1, false),
		],
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}


func test_modifier_aggregation_and_push_your_luck_preview_updates_live() -> void:
	var resolver := D20Resolver.new(100)
	var req := _sample_request()

	# Base net modifier: -3 + 4 + 2 = +3
	var p1 := resolver.preview_odds(req)
	assert_eq(int(p1["base_modifier"]), 3)
	assert_eq(int(p1["push_modifier"]), 0)
	assert_eq(int(p1["net_modifier"]), 3)
	assert_eq(p1["push_costs"].size(), 0)

	var prob_sum := (
		float(p1["probabilities"][D20Resolver.OUTCOME_CRITICAL_SUCCESS])
		+ float(p1["probabilities"][D20Resolver.OUTCOME_CLEAN_SUCCESS])
		+ float(p1["probabilities"][D20Resolver.OUTCOME_COSTLY_SUCCESS])
		+ float(p1["probabilities"][D20Resolver.OUTCOME_HARD_FAIL])
	)
	assert_almost_eq(prob_sum, 1.0, 0.0001, "Outcome probabilities across 20 faces must sum to 1.0")

	# Toggle STRIKE_MATCH (+3, +1 ROOM_EXPOSURE) and ALLY_SPOT (+2, DROP_REAR_GAZE)
	req = D20Resolver.set_push_option_selected(req, "STRIKE_MATCH", true)
	req = D20Resolver.set_push_option_selected(req, "ALLY_SPOT", true)
	var p2 := resolver.preview_odds(req)
	assert_eq(int(p2["push_modifier"]), 5)
	assert_eq(int(p2["net_modifier"]), 8)
	assert_eq(p2["push_costs"].size(), 2)


func test_four_tier_resolution_boundaries() -> void:
	var resolver := D20Resolver.new(100)
	var logger := EventLogger.new()
	var req := _sample_request() # DC 14, net_modifier +3

	# CRITICAL_SUCCESS via Total >= DC + 5 (16 + 3 = 19 >= 19)
	var crit_total := resolver.resolve(req, 16, logger)
	assert_eq(String(crit_total["outcome"]), D20Resolver.OUTCOME_CRITICAL_SUCCESS)
	assert_true(bool(crit_total["succeeded"]))
	assert_true(bool(crit_total["bonus_granted"]))

	# CRITICAL_SUCCESS via Nat 20 even against impossible DC
	var hard_req := req.duplicate(true)
	hard_req["target_dc"] = 30
	var crit_nat20 := resolver.resolve(hard_req, 20, logger)
	assert_eq(String(crit_nat20["outcome"]), D20Resolver.OUTCOME_CRITICAL_SUCCESS)

	# CLEAN_SUCCESS on DC (11 + 3 = 14) and DC + 4 (15 + 3 = 18)
	var clean_lo := resolver.resolve(req, 11, logger)
	assert_eq(String(clean_lo["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)
	assert_eq(clean_lo["applied_costs"].size(), 0)
	var clean_hi := resolver.resolve(req, 15, logger)
	assert_eq(String(clean_hi["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)

	# COSTLY_SUCCESS on DC - 1 (13), DC - 2 (12), DC - 3 (11)
	for raw in [8, 9, 10]:
		var costly := resolver.resolve(req, raw, logger)
		assert_eq(
			String(costly["outcome"]),
			D20Resolver.OUTCOME_COSTLY_SUCCESS,
			"Total %d against DC 14 must be COSTLY_SUCCESS" % (raw + 3)
		)
		assert_true(bool(costly["succeeded"]))
		assert_true(bool(costly["is_costly"]))
		assert_eq(costly["applied_costs"].size(), 1)
		assert_eq(String(costly["costly_penalty"]["cost_type"]), "ROOM_EXPOSURE")

	# HARD_FAIL on Total <= DC - 4 (7 + 3 = 10)
	var fail_margin := resolver.resolve(req, 7, logger)
	assert_eq(String(fail_margin["outcome"]), D20Resolver.OUTCOME_HARD_FAIL)
	assert_false(bool(fail_margin["succeeded"]))

	# HARD_FAIL on Nat 1 even with huge positive modifier
	var easy_req := req.duplicate(true)
	easy_req["target_dc"] = 2
	var fail_nat1 := resolver.resolve(easy_req, 1, logger)
	assert_eq(String(fail_nat1["outcome"]), D20Resolver.OUTCOME_HARD_FAIL)

	# Loaded Brass Die / Cook the Docket converts Nat 1 into COSTLY_SUCCESS
	easy_req["convert_nat1_to_costly"] = true
	var converted := resolver.resolve(easy_req, 1, logger)
	assert_eq(String(converted["outcome"]), D20Resolver.OUTCOME_COSTLY_SUCCESS)
	assert_true(bool(converted["nat1_converted"]))

	# Verify EventLogger captured all risk checks
	assert_eq(logger.query_by_type(EventLogger.EVT_RISK_CHECK).size(), 10)


func test_d20_rejects_non_gamble_baseline_triggers() -> void:
	var resolver := D20Resolver.new(55)
	var bad_req := {
		"check_id": "ILLEGAL_BASELINE_GAZE",
		"actor_id": "PROTAGONIST",
		"trigger_category": "BASELINE_GAZE_LOCK",
		"target_dc": 10,
	}
	var res := resolver.resolve(bad_req, 15)
	assert_false(bool(res["ok"]), "d20_resolver must reject baseline action triggers")
	assert_eq(String(res["error"]), "INVALID_TRIGGER_CATEGORY")


func test_seeded_rng_is_deterministic() -> void:
	var r1 := D20Resolver.new(2026)
	var r2 := D20Resolver.new(2026)
	var req := _sample_request()

	for _i in range(10):
		var a := r1.resolve(req)
		var b := r2.resolve(req)
		assert_eq(int(a["raw_roll"]), int(b["raw_roll"]), "Same seed must produce identical d20 sequence")


func test_standard_modifier_builder_and_unscripted_bluff_combat_integration() -> void:
	var mods := D20Resolver.build_standard_modifiers({
		"doorway_scouted": true,
		"pitch_darkness": true,
		"tunnel_vision_focus": true,
		"proper_tool": true,
	})
	# +3 - 3 + 4 + 2 = +6
	var sum := 0
	for m in mods:
		sum += int(m["value"])
	assert_eq(sum, 6)

	# Wire into CombatEngine for Unscripted Bluff (no Turn 1 Bluff Key!) with Push Your Luck
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.add_unit(CombatUnit.create_party_member("PROTAGONIST", {}, true))
	state.add_unit(CombatUnit.create_party_member("COMPANION_A", {}, false))
	state.add_unit(CombatUnit.create_enemy("LISTENER_01", DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SOUND_SENSITIVE)))
	var engine := CombatEngine.new(state, EventLogger.new(), D20Resolver.new(7))

	var d20_req := {
		"check_id": "UNSCRIPTED_BLUFF_TEST",
		"actor_id": "PROTAGONIST",
		"target_dc": 14,
		"modifiers": [D20Resolver.make_modifier("DREDGERS_ARGOT_BLUFF", 2)],
		"push_options": [D20Resolver.make_push_option("LOUD_ASSIST", 3, "ROOM_EXPOSURE", 1, true)],
		"costly_cost_type": "ROOM_EXPOSURE",
		"costly_cost_value": 1,
	}

	# Forced roll 7 + 5 = 12 (DC 14 -> COSTLY_SUCCESS): Bluff succeeds, baits Listener,
	# and applies Push cost (+1) + Costly cost (+1) = +2 Room Exposure!
	var t1 := engine.resolve_turn({
		"commands": [
			CommandChannel.make_tactical_bluff(
				"COMPANION_A",
				CodebookLedger.SLOT_HOLD,
				"LISTENER_01",
				"",
				true,
				d20_req,
				7
			),
		],
	})
	assert_true(bool(t1["command_outcomes"][0]["bluff_succeeded"]))
	assert_eq(t1["baited_reactions"].size(), 1, "Successful unscripted bluff baits Listener")
	assert_eq(engine.state.room_exposure, 2, "Push Your Luck + Costly Success costs apply to room_exposure")
