extends GutTest
## Phase 1 Acceptance Criteria GUT Tests:
## Baseline Vertical-Slice Encounter: 2 Stalkers (SLIP_STALKER) + 1 Listener (BELL_EAR_LISTENER)
## vs 3 Party Members (PROTAGONIST, COMPANION_A, COMPANION_B).
##
## Verifies:
##   1. Dropping Gaze on a Stalker triggers UNWATCHED disruption.
##   2. Shouting HOLD twice triggers Listener adaptation and pre-turn interrupt.
##   3. Executing Bluff Key Turn 1 + fake Shout Turn 2 successfully baits the Listener
##      while ally executes inverted action.


func _build_vertical_slice_engine(deck_id: String = "BENCH_MARK_CANT") -> CombatEngine:
	DataLoader.ensure_loaded()
	var state := CombatState.new()
	state.district_id = "ZONE_0_DRY_SLUICES"
	state.room_id = "VERTICAL_SLICE_ARENA"
	state.codebook = CodebookLedger.new(DataLoader.get_dialect_deck(deck_id), "PROTAGONIST", 3)

	var protag := CombatUnit.create_party_member("PROTAGONIST", {}, true, CombatUnit.LANE_FRONT)
	var comp_a := CombatUnit.create_party_member("COMPANION_A", {}, false, CombatUnit.LANE_FRONT)
	var comp_b := CombatUnit.create_party_member("COMPANION_B", {}, false, CombatUnit.LANE_REAR)
	state.add_unit(protag)
	state.add_unit(comp_a)
	state.add_unit(comp_b)

	var slip_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)
	var listener_profile := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SOUND_SENSITIVE)

	state.add_unit(CombatUnit.create_enemy("STALKER_01", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("STALKER_02", slip_profile, CombatUnit.LANE_FRONT))
	state.add_unit(CombatUnit.create_enemy("LISTENER_01", listener_profile, CombatUnit.LANE_MID))

	var logger := EventLogger.new()
	var resolver := D20Resolver.new(42)
	return CombatEngine.new(state, logger, resolver)


func test_acceptance_1_dropping_gaze_on_stalker_triggers_unwatched_disruption() -> void:
	var engine := _build_vertical_slice_engine()

	# Turn 1: All Stalkers pinned -> 0 UNWATCHED triggers; both remain WATCHED and solid.
	var turn1 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "STALKER_01",
		},
		"commands": [CommandChannel.make_total_silence()],
	})

	assert_eq(turn1["unwatched_triggers"].size(), 0, "Pinned Stalkers must not trigger UNWATCHED")
	assert_eq(engine.get_slip_ai("STALKER_01").state, SlipAI.STATE_WATCHED)
	assert_eq(engine.get_slip_ai("STALKER_02").state, SlipAI.STATE_WATCHED)
	assert_true(engine.state.get_unit("STALKER_02").is_solid)

	# Turn 2: COMPANION_A drops Gaze on STALKER_02 (via Hand Signal looking at PROTAGONIST)
	# -> STALKER_02 drops to 0 Gaze locks and executes UNWATCHED off-rule disruption!
	var turn2 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "LANE_REAR",
		},
		"commands": [
			CommandChannel.make_hand_signal("COMPANION_A", CodebookLedger.SLOT_HOLD),
		],
	})

	assert_eq(engine.state.gaze_graph.get_gaze_count("STALKER_02", engine.state.units), 0)
	assert_eq(turn2["unwatched_triggers"].size(), 1, "Unwatched STALKER_02 must trigger disruption")
	var unwatched: Dictionary = turn2["unwatched_triggers"][0]
	assert_eq(String(unwatched["unit_id"]), "STALKER_02")
	assert_eq(String(unwatched["disruption"]), "SILENT_FLANK_REPOSITION")
	assert_eq(engine.get_slip_ai("STALKER_02").state, SlipAI.STATE_UNWATCHED)
	assert_false(engine.state.get_unit("STALKER_02").is_solid, "Unwatched Slip loses solid form")
	assert_eq(engine.state.get_unit("STALKER_02").lane, CombatUnit.LANE_FLANK)

	# Listener ignores Gaze locks and must NOT trigger UNWATCHED even at 0 Gaze.
	assert_eq(engine.state.gaze_graph.get_gaze_count("LISTENER_01", engine.state.units), 0)
	var unwatched_events := engine.event_logger.query_by_type(EventLogger.EVT_UNWATCHED_TRIGGERED)
	assert_eq(unwatched_events.size(), 1)

	# Turn 3: Leaving STALKER_02 unwatched again cycles to SNUFF_LANTERN.
	var turn3 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_01",
			"COMPANION_B": "LANE_REAR",
		},
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(turn3["unwatched_triggers"].size(), 1)
	assert_eq(String(turn3["unwatched_triggers"][0]["disruption"]), "SNUFF_LANTERN")
	assert_false(engine.state.lantern_lit, "SNUFF_LANTERN must extinguish party lantern")

	# Turn 4: Leaving STALKER_02 unwatched a third time triggers PREP_UNBLOCKABLE_AMBUSH.
	var turn4 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_01",
			"COMPANION_B": "LANE_REAR",
		},
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(String(turn4["unwatched_triggers"][0]["disruption"]), "PREP_UNBLOCKABLE_AMBUSH")
	assert_true(engine.state.get_unit("STALKER_02").ambush_prepped)
	assert_eq(engine.get_slip_ai("STALKER_02").state, SlipAI.STATE_AMBUSH_PREPPED)


func test_unwatched_slip_cannot_be_damaged_until_pinned() -> void:
	var engine := _build_vertical_slice_engine()
	var stalker := engine.state.get_unit("STALKER_01")
	var start_hp := stalker.hp

	# 0 Gaze on STALKER_01 -> not solid -> damage is blocked.
	engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_02",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "LANE_REAR",
		},
		"protagonist_action": {"action": "BREAK", "target_id": "STALKER_01"},
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_eq(stalker.hp, start_hp, "Unwatched Slip must evade strikes while non-solid")

	# Re-pin STALKER_01 -> solid -> BREAK deals damage cleanly.
	engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "LANE_REAR",
		},
		"protagonist_action": {"action": "BREAK", "target_id": "STALKER_01"},
		"commands": [CommandChannel.make_total_silence()],
	})
	assert_lt(stalker.hp, start_hp, "Pinned Slip is solid and takes damage")


func test_acceptance_2_shouting_hold_twice_triggers_listener_adaptation_and_pre_turn_interrupt() -> void:
	var engine := _build_vertical_slice_engine()
	var comp_a := engine.state.get_unit("COMPANION_A")
	var hp_before_t2 := comp_a.hp

	# Turn 1: First Shout of HOLD -> Listener clocks it (BLACK -> RED_UNDERLINE), NO interrupt.
	var turn1 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "STALKER_01",
		},
		"commands": [
			CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD),
		],
	})

	assert_eq(turn1["interrupts"].size(), 0, "First exposure of HOLD must NOT trigger interrupt")
	assert_eq(
		String(engine.state.codebook.get_slot("HOLD")["shout_ink"]),
		CodebookLedger.INK_RED_UNDERLINE,
		"First HOLD shout must upgrade ink to RED_UNDERLINE"
	)
	assert_true(engine.state.floor_knowledge["clocked_shouts"].has("HOLD"))
	assert_false(engine.state.floor_knowledge["burned_shouts"].has("HOLD"))
	assert_eq(engine.get_bell_ear_ai("LISTENER_01").state, BellEarAI.STATE_CLOCKING)
	assert_eq(turn1["actions"]["allies"][0]["action"], "HOLD_GUARD")
	assert_eq(turn1["unwatched_triggers"].size(), 0, "Shout must not break Gaze locks")

	# Preview confirms shouting HOLD a second time WILL trigger a Listener interrupt!
	var preview := engine.preview_command(CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD))
	assert_true(bool(preview["will_trigger_listener_interrupt"]))

	hp_before_t2 = comp_a.hp

	# Turn 2: Second Shout of HOLD -> Listener burns HOLD (RED_UNDERLINE -> BURNED_EAR)
	# and fires COUNTER_INTERRUPT_SLAM strictly BEFORE COMPANION_A resolves their action!
	var turn2 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "STALKER_01",
		},
		"commands": [
			CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD),
		],
	})

	assert_eq(
		String(engine.state.codebook.get_slot("HOLD")["shout_ink"]),
		CodebookLedger.INK_BURNED_EAR,
		"Second HOLD shout must burn slot to BURNED_EAR"
	)
	assert_true(engine.state.floor_knowledge["burned_shouts"].has("HOLD"))
	assert_eq(turn2["interrupts"].size(), 1, "Second HOLD shout must trigger Listener pre-turn interrupt")
	assert_eq(String(turn2["interrupts"][0]["action"]), BellEarAI.ACTION_INTERRUPT)
	assert_eq(String(turn2["interrupts"][0]["target_ally_id"]), "COMPANION_A")
	assert_lt(comp_a.hp, hp_before_t2, "Listener interrupt must damage commanded ally")

	# Verify execution order: Listener interrupt executes BEFORE commanded ally slot!
	var order: Array = turn2["execution_order"]
	var interrupt_idx := -1
	var ally_idx := -1
	for i in range(order.size()):
		if String(order[i]["stage"]) == CombatEngine.PHASE_ENEMY_INTERRUPT and String(order[i]["actor_id"]) == "LISTENER_01":
			interrupt_idx = i
		if String(order[i]["stage"]) == CombatEngine.PHASE_ACTION_RESOLUTION and String(order[i]["actor_id"]) == "COMPANION_A":
			ally_idx = i

	assert_true(interrupt_idx >= 0, "Interrupt must appear in execution_order")
	assert_true(ally_idx > interrupt_idx, "Listener interrupt must fire BEFORE commanded ally resolution")
	assert_true(bool(turn2["actions"]["allies"][0]["interrupted"]), "Commanded ally action must be disrupted by interrupt")


func test_listener_floor_memory_persists_into_subsequent_encounter() -> void:
	var engine1 := _build_vertical_slice_engine()
	# Burn HOLD in encounter 1
	engine1.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_02", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	engine1.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_02", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})

	# Start encounter 2 carrying over floor_knowledge
	var engine2 := _build_vertical_slice_engine()
	engine2.state.floor_knowledge = engine1.state.floor_knowledge.duplicate(true)
	engine2 = CombatEngine.new(engine2.state, EventLogger.new(), D20Resolver.new(42))

	# Very first HOLD shout in encounter 2 immediately interrupts!
	var t1 := engine2.resolve_turn({
		"gaze_assignments": {"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_02", "COMPANION_B": "STALKER_01"},
		"commands": [CommandChannel.make_shout("COMPANION_A", CodebookLedger.SLOT_HOLD)],
	})
	assert_eq(t1["interrupts"].size(), 1, "Floor memory must cause immediate interrupt on burned HOLD")


func test_acceptance_3_bluff_key_turn1_plus_fake_shout_turn2_baits_listener_and_executes_inverted_action() -> void:
	var engine := _build_vertical_slice_engine()
	var listener := engine.state.get_unit("LISTENER_01")
	var comp_b := engine.state.get_unit("COMPANION_B")

	# Pre-burn HOLD in floor memory to prove Tactical Bluff even defeats an already-burned slot!
	engine.state.mark_burned_shout(CodebookLedger.SLOT_HOLD)
	engine = CombatEngine.new(engine.state, EventLogger.new(), D20Resolver.new(42))

	# Turn 1: Flash silent BLUFF_KEY to COMPANION_B while PROTAGONIST and COMPANION_A pin both Stalkers.
	var turn1 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "STALKER_01",
		},
		"commands": [
			CommandChannel.make_bluff_key_sign("COMPANION_B"),
		],
	})

	assert_true(engine.state.has_invert_bluff("COMPANION_B"), "Bluff Key must set invert_next_shout flag")
	assert_true(bool(turn1["command_outcomes"][0]["broke_gaze"]), "Bluff Key breaks ally Gaze to look at Protagonist")
	assert_eq(engine.state.gaze_graph.get_primary_target("COMPANION_B"), "PROTAGONIST")
	assert_false(bool(turn1["command_outcomes"][0]["enemies_heard"]), "Bluff Key Hand Sign must be silent")
	assert_eq(turn1["interrupts"].size(), 0)
	assert_eq(turn1["unwatched_triggers"].size(), 0, "Stalkers stayed pinned by PROTAGONIST and COMPANION_A")

	var listener_hp_before := listener.hp
	var comp_b_hp_before := comp_b.hp

	# Turn 2: Shout fake HOLD via TACTICAL_BLUFF targeting COMPANION_B!
	# Listener is baited onto fake HOLD decoy; COMPANION_B executes inverted action (BREAK on LISTENER_01)!
	var turn2 := engine.resolve_turn({
		"gaze_assignments": {
			"PROTAGONIST": "STALKER_01",
			"COMPANION_A": "STALKER_02",
			"COMPANION_B": "STALKER_02",
		},
		"commands": [
			CommandChannel.make_tactical_bluff("COMPANION_B", CodebookLedger.SLOT_HOLD, "LISTENER_01"),
		],
	})

	assert_false(engine.state.has_invert_bluff("COMPANION_B"), "Invert flag must be consumed after Tactical Bluff")
	assert_eq(turn2["interrupts"].size(), 0, "Baited Listener must NOT interrupt COMPANION_B")
	assert_eq(turn2["baited_reactions"].size(), 1, "Listener must fire a wasted baited counter on the fake shout")
	assert_eq(String(turn2["baited_reactions"][0]["listener_id"]), "LISTENER_01")
	assert_true(bool(turn2["baited_reactions"][0]["wasted_on_decoy"]))
	assert_eq(engine.get_bell_ear_ai("LISTENER_01").state, BellEarAI.STATE_BAITED)

	# Verify COMPANION_B executed the INVERTED action (HOLD -> BREAK) cleanly without taking interrupt damage!
	assert_eq(comp_b.hp, comp_b_hp_before, "COMPANION_B must not take interrupt damage when Listener is baited")
	assert_eq(turn2["actions"]["allies"].size(), 1)
	var ally_action: Dictionary = turn2["actions"]["allies"][0]
	assert_eq(String(ally_action["slot_id"]), CodebookLedger.SLOT_BREAK, "HOLD must invert to BREAK")
	assert_eq(String(ally_action["action"]), "BREAK_STRIKE")
	assert_true(bool(ally_action["is_bluff_inverted"]))
	assert_lt(listener.hp, listener_hp_before, "Inverted BREAK strike must deal damage to LISTENER_01")
	assert_eq(turn2["unwatched_triggers"].size(), 0, "Turn 2 bluff shout must keep both Stalkers pinned")
	assert_eq(engine.event_logger.query_by_type(EventLogger.EVT_BLUFF_EXECUTED).size(), 1)
	assert_eq(engine.event_logger.query_by_type(EventLogger.EVT_LISTENER_BAITED).size(), 1)
