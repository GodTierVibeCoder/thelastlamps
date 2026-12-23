extends GutTest
## Phase 6 GUT Tests — Multi-Phase Rival Avatar Bosses, Mortal Name Disruption,
## Sensory Gear Combat Integration, Loaded Brass Die, Veda Cook the Docket, & Hector Decoy.

var game_data: GameData


func before_each() -> void:
	game_data = GameData.new()
	assert_true(game_data.load_all(), "GameData should load all Phase 6 JSON tables cleanly.")


func test_parhelion_witness_beam_mirror_bounce_shadow_pocket_and_naming_disruption() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("TESSA", "CLARA")
	camp.learn_mortal_name("THE_PARHELION")
	camp.add_item("BOTTLED_BLIND_SPOT", 1)
	var cs := camp.build_avatar_combat_state("THE_PARHELION")
	var engine := CombatEngine.new(cs, camp.event_logger, D20Resolver.new(101))

	# Turn 1: TESSA looks directly (NO mirror bounce) -> punished by direct Gaze penalty & Witness Beam forces BROAD!
	# MILOS bounces Gaze via Brass Plumb-Mirror -> zero direct Gaze penalty!
	var t1 := engine.resolve_turn({
		"gaze_assignments": {
			"TESSA": {"target_id": "THE_PARHELION", "mirror_bounce": false},
			"MILOS": {"target_id": "THE_PARHELION", "mirror_bounce": true},
			"CLARA": "THE_PARHELION",
		},
		"commands": [
			CommandChannel.make_hand_signal("MILOS", CodebookLedger.SLOT_HOLD, "THE_PARHELION", CodebookLedger.WIDTH_TIGHT),
		],
	})
	var sign_out: Dictionary = t1["command_outcomes"][0]
	assert_eq(sign_out["sign_width"], CodebookLedger.WIDTH_BROAD, "Witness Beam must force Hand Signs to BROAD.")
	assert_true(bool(sign_out.get("forced_broad_by_beam", false)), "forced_broad_by_beam flag should be set.")

	var pens: Array = t1["avatar_events"]["direct_gaze_penalties"]
	var penalized_ids: Array[String] = []
	for p in pens:
		penalized_ids.append(String(p["watcher_id"]))
	assert_has(penalized_ids, "TESSA", "Direct un-mirrored Gaze on Parhelion must penalize watcher.")
	assert_does_not_have(penalized_ids, "MILOS", "Mirror-bounced Gaze on Parhelion must avoid direct Gaze penalty.")

	# Bottled Blind-Spot creates a 1-turn shadow pocket letting TIGHT signs work inside Witness Beam!
	var item_res := engine.use_combat_item("TESSA", "BOTTLED_BLIND_SPOT")
	assert_true(bool(item_res["ok"]))
	var av_ai := engine.get_avatar_ai("THE_PARHELION")
	assert_false(av_ai.is_witness_beam_forcing_broad(cs), "Bottled Blind-Spot must shield party from Witness Beam.")

	# Mortal Name Disruption (DC 14) drops Witness Beam & exposes furnace (+6 bonus damage)
	var dis := engine.attempt_mortal_name_disruption("THE_PARHELION", 16)
	assert_true(bool(dis["ok"]))
	assert_true(bool(dis["disruption"]["succeeded"]))
	assert_false(av_ai.witness_beam_active, "Naming Disruption must drop Witness Beam.")
	assert_eq(av_ai.get_bonus_incoming_damage(), 6, "Exposed ribcage furnace must add +6 incoming damage.")


func test_cast_tongue_toll_cycle_earplugs_stolen_liturgy_and_naming_reset() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("MILOS", "GRIST")
	camp.learn_mortal_name("THE_CAST_TONGUE")
	camp.add_item("TALLOW_EARPLUGS", 1)
	camp.floor_knowledge["burned_shouts"] = [CodebookLedger.SLOT_HOLD] as Array[String]
	var cs := camp.build_avatar_combat_state("THE_CAST_TONGUE")
	var engine := CombatEngine.new(cs, camp.event_logger, D20Resolver.new(202))

	# Turn 1: Shouting previously burned HOLD slot triggers Stolen Liturgy preemptive interrupt!
	var t1 := engine.resolve_turn({
		"commands": [CommandChannel.make_shout("CLARA", CodebookLedger.SLOT_HOLD, "THE_CAST_TONGUE")],
	})
	assert_eq(t1["interrupts"].size(), 1, "Cast-Tongue must interrupt previously burned floor Shout.")

	# Advance to Turn 3 (Toll Cycle!) without naming disruption -> shouts drowned out!
	engine.resolve_turn({}) # Turn 2
	engine.use_combat_item("MILOS", "TALLOW_EARPLUGS")
	var clara_nerve_before := cs.psychology.get_profile("CLARA").nerve_hidden
	var t3 := engine.resolve_turn({
		"commands": [CommandChannel.make_shout("CLARA", CodebookLedger.SLOT_BREAK, "THE_CAST_TONGUE")],
	})
	assert_true(bool(t3["command_outcomes"][0].get("drowned_by_toll", false)), "Turn 3 Toll Cycle must drown out Shouts.")
	assert_false(bool(t3["command_outcomes"][0]["ally_obeyed"]), "Drowned Shout must not be obeyed.")
	assert_eq(cs.psychology.get_profile("CLARA").nerve_hidden, clara_nerve_before, "Tallow Earplugs must block Toll Cycle Nerve spike.")

	# Mortal Name Disruption cancels next Toll Cycle AND resets 1 burned Shout slot back to BLACK!
	var dis := engine.attempt_mortal_name_disruption("THE_CAST_TONGUE", 15)
	assert_true(bool(dis["disruption"]["succeeded"]))
	assert_true(engine.get_avatar_ai("THE_CAST_TONGUE").next_toll_cancelled)
	assert_eq(cs.codebook.get_slot(CodebookLedger.SLOT_HOLD)["shout_ink"], CodebookLedger.INK_BLACK, "Naming Nikodem Gudgeon must reset 1 burned slot.")


func test_red_indenture_voice_audit_subpoena_counterfeit_wax_and_shatter_boxes() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("CLARA", "BETTINA") # Clara automatically knows Ottilie Raddle's Mortal Name!
	camp.leak_name("Clara Wicket")
	camp.leak_name("Joram Dredge")
	camp.add_item("COUNTERFEIT_PROBATE_WAX", 1)
	var cs := camp.build_avatar_combat_state("THE_RED_INDENTURE")
	assert_true(cs.knows_mortal_name("THE_RED_INDENTURE"), "Clara must start knowing Ottilie Raddle's Mortal Name.")
	var engine := CombatEngine.new(cs, camp.event_logger, D20Resolver.new(303))

	# Voice Audit seeds 2 bonus voice samples from 2 leaked names!
	assert_eq(cs.get_mimic_voice_samples("CLARA"), 2, "Red Indenture Voice Audit must seed bonus voice samples from leaked names.")

	# Turn 1 -> Turn 2: Passphrase Subpoena triggers on even turn; Counterfeit Probate Wax negates it cleanly!
	engine.resolve_turn({}) # Turn 1
	engine.use_combat_item("CLARA", "COUNTERFEIT_PROBATE_WAX")
	var slips_before := cs.codebook.get_unused_passphrase_count()
	var t2 := engine.resolve_turn({"subpoena_forced_roll": 2})
	var sub_events: Array = t2["avatar_events"]["subpoena_events"]
	assert_eq(sub_events.size(), 1)
	assert_true(bool(sub_events[0].get("negated_by_wax", false)), "Counterfeit Probate Wax must negate Passphrase Subpoena.")
	assert_eq(cs.codebook.get_unused_passphrase_count(), slips_before, "No Passphrase slip should be torn when Wax protects.")

	# Turn 4: Without Wax, failed Subpoena tears 1 Passphrase slip directly off strip!
	engine.resolve_turn({}) # Turn 3
	var t4 := engine.resolve_turn({"subpoena_forced_roll": 2})
	assert_true(bool(t4["avatar_events"]["subpoena_events"][0].get("slip_torn", false)), "Failed Subpoena must tear 1 Passphrase slip.")
	assert_eq(cs.codebook.get_unused_passphrase_count(), slips_before - 1)

	# Mortal Name Disruption shatters rolling voice-boxes & clears all active Mimic voice samples!
	var dis := engine.attempt_mortal_name_disruption("THE_RED_INDENTURE", 16)
	assert_true(bool(dis["disruption"]["succeeded"]))
	assert_eq(cs.get_mimic_voice_samples("CLARA"), 0, "Naming Ottilie Raddle must clear all active Mimic voice samples.")


func test_overgraft_blackout_graft_swap_and_naming_lock() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("BETTINA", "MILOS")
	camp.learn_mortal_name("THE_OVERGRAFT")
	var cs := camp.build_avatar_combat_state("THE_OVERGRAFT")
	var engine := CombatEngine.new(cs, camp.event_logger, D20Resolver.new(404))
	var av_ai := engine.get_avatar_ai("THE_OVERGRAFT")

	assert_false(cs.lantern_lit, "Overgraft arena must start in PITCH_BLACKOUT.")
	assert_eq(av_ai.active_graft_mode, AvatarBossAI.GRAFT_EYES_UNBUTTONED)

	# Turn 1: Unwatched in EYES_UNBUTTONED -> triggers Stalker UNWATCHED disruption, then swaps to EARS_UNCOVERED!
	var t1 := engine.resolve_turn({})
	assert_eq(t1["unwatched_triggers"].size(), 1, "Unwatched Overgraft in EYES_UNBUTTONED must trigger Stalker disruption.")
	assert_eq(av_ai.active_graft_mode, AvatarBossAI.GRAFT_EARS_UNCOVERED, "Overgraft must swap to EARS_UNCOVERED after round 1.")

	# Naming Disruption locks current graft (EARS_UNCOVERED) for 2 turns!
	var dis := engine.attempt_mortal_name_disruption("THE_OVERGRAFT", 18)
	assert_true(bool(dis["disruption"]["succeeded"]))
	engine.resolve_turn({}) # Turn 2
	assert_eq(av_ai.active_graft_mode, AvatarBossAI.GRAFT_EARS_UNCOVERED, "Locked Overgraft must not swap graft while disrupted.")


func test_sensory_gear_loaded_brass_die_veda_cook_and_hector_decoy() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("TESSA", "VEDA")
	# Swap tutorial partner MILOS out for HECTOR so TESSA + VEDA + HECTOR are all in the active 3-unit combat squad.
	camp.party_order.erase("MILOS")
	camp.party_units.erase("MILOS")
	camp.recruit_companion("HECTOR")
	camp.learn_mortal_name("THE_PARHELION")
	camp.add_item("PHOSPHOR_FLARE", 1)
	camp.add_item("LEAD_DAMPENER_BELL", 1)
	camp.add_item("LOADED_BRASS_DIE", 1)

	var cs := camp.build_avatar_combat_state("THE_PARHELION", ["SLIP_STALKER", "STUB_WALKER_MIMIC"])
	var engine := CombatEngine.new(cs, camp.event_logger, D20Resolver.new(505))

	# Phosphor Flare pins Slips for 1 round with zero Gaze locks (+2 Exposure)
	var flare := engine.use_combat_item("TESSA", "PHOSPHOR_FLARE")
	assert_true(bool(flare["ok"]))
	assert_eq(cs.room_exposure, 2)
	var t1 := engine.resolve_turn({
		"commands": [
			{
				"channel": CommandChannel.SHOUT,
				"target_ally_id": "VEDA",
				"slot_id": CodebookLedger.SLOT_HOLD,
				"action_target_id": "THE_PARHELION",
				"hector_decoy": true,
			}
		],
	})
	assert_eq(t1["unwatched_triggers"].size(), 0, "Phosphor Flare must prevent Slip UNWATCHED triggers for 1 turn.")
	assert_eq(cs.get_mimic_voice_samples("TESSA"), 0, "Hector Friendly Voice Forgery decoy must not feed Mimic real Protagonist samples.")

	# Loaded Brass Die converts rolled Nat 1 into COSTLY_SUCCESS!
	var loaded_res := engine.attempt_mortal_name_disruption("THE_PARHELION", 1, [], true, false)
	assert_eq(loaded_res["d20_result"]["outcome"], D20Resolver.OUTCOME_COSTLY_SUCCESS, "Loaded Brass Die must convert Nat 1 into COSTLY_SUCCESS.")

	# Veda Kip's Cook the Docket converts a failed roll into success (once per fight) and increments Favor Tallies!
	var req := engine.build_risk_check_request("TEST_COOK", "TESSA", D20Resolver.TRIGGER_COMBAT_IMPROVISATION, 14)
	var failed := engine.d20_resolver.resolve(req, 3, engine.event_logger)
	assert_false(bool(failed["succeeded"]))
	var cooked := engine.cook_the_docket_reroll(req, failed, 16)
	assert_true(bool(cooked["ok"]))
	assert_true(bool(cooked["result"]["succeeded"]), "Veda Cook the Docket reroll should rescue failed check.")
	assert_eq(cs.veda_favor_tallies, 1, "Veda Cook the Docket must add 1 Favor Tally.")
	var second_cook := engine.cook_the_docket_reroll(req, failed, 18)
	assert_false(bool(second_cook["ok"]), "Cook the Docket must be strictly once per fight.")
