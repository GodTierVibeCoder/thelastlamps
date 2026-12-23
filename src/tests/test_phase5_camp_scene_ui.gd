extends GutTest
## Phase 5 Headless Scene Tests:
## Verifies the 480x270 3-Panel BlackoutCampScene UI (zero scrollbars/sanity bars, shift counter,
## posture toggle, Watch Roster shift, drag-and-drop Authorship, Tear Card, Coin Memory, Debriefs)
## and ExplorationScene Alcove-blocks-Camp enforcement + post-camp handoff.


func _has_node_of_class(root: Node, target_class: String) -> bool:
	if root.is_class(target_class):
		return true
	for child in root.get_children():
		if _has_node_of_class(child, target_class):
			return true
	return false


func test_blackout_camp_scene_480x270_zero_scroll_drag_authorship_debrief_and_coin_memory() -> void:
	var packed: PackedScene = load("res://src/scenes/camp/blackout_camp_scene.tscn")
	assert_not_null(packed)
	var camp_ui: BlackoutCampScene = packed.instantiate()
	add_child_autofree(camp_ui)

	assert_eq(camp_ui.size, Vector2(480.0, 270.0), "BlackoutCampScene must target exact 480x270 native canvas")
	assert_false(_has_node_of_class(camp_ui, "ScrollContainer"), "BlackoutCampScene must have zero ScrollContainers")
	assert_false(_has_node_of_class(camp_ui, "ProgressBar"), "BlackoutCampScene must have zero numeric ProgressBars")
	assert_false(_has_node_of_class(camp_ui, "TextureProgressBar"))

	DataLoader.ensure_loaded()
	var exp_state := ExplorationState.new()
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	exp_state.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))
	var codebook := CodebookLedger.new(DataLoader.get_dialect_deck("BENCH_MARK_CANT"), "PROTAGONIST", 2)
	codebook.record_shout_exposure(CodebookLedger.SLOT_HOLD, 1, 2, 0)
	codebook.record_shout_exposure(CodebookLedger.SLOT_HOLD, 1, 2, 0) # BURNED_EAR!

	var logger := EventLogger.new()
	logger.record_room_sighting("ROOM_01_NORTH_GATE", "WET_FLAGS")
	logger.record_friction("COMPANION_A", "HURT_BY_BLUFF")

	var open_res := camp_ui.open_camp(exp_state, codebook, logger)
	assert_true(bool(open_res["ok"]))
	assert_true(camp_ui.visible)
	assert_eq(camp_ui._header_shifts_label.text, "SHIFTS: [1] [2] [3]")

	# Drag-and-drop companion portrait onto HOLD Codebook slot row -> Authorship (0 fog for author, -15 Doubt)!
	var hold_row: CampCodebookSlotRow = camp_ui._slot_rows[CodebookLedger.SLOT_HOLD]["panel"]
	var drag_payload := {"type": "CAMP_AUTHOR_PORTRAIT", "unit_id": "COMPANION_B"}
	assert_true(hold_row._can_drop_data(Vector2.ZERO, drag_payload))
	var doubt_b_before := exp_state.psychology.get_profile("COMPANION_B").doubt_hidden
	hold_row._drop_data(Vector2.ZERO, drag_payload)
	assert_false(codebook.is_foggy_for_unit(CodebookLedger.SLOT_HOLD, "COMPANION_B"))
	assert_eq(exp_state.psychology.get_profile("COMPANION_B").doubt_hidden, doubt_b_before - 15)

	# Execute Watch shift -> shifts header updates [1] [2] [.] and Camp Diorama poses update live!
	exp_state.psychology.get_profile("COMPANION_B").apply_doubt_delta(35, "TEST_DOUBT")
	camp_ui.run_watch_shift()
	assert_eq(camp_ui._header_shifts_label.text, "SHIFTS: [1] [2] [.]")
	assert_eq(camp_ui.diorama_view.get_character_pose("PROTAGONIST"), "watch", "Solo watchman must show watch sprite pose")
	assert_eq(camp_ui.diorama_view.get_character_pose("COMPANION_A"), "sleep_rested", "Trusted sleeper must show sleep_rested sprite pose")
	assert_eq(camp_ui.diorama_view.get_character_pose("COMPANION_B"), "light_doze", "Distrustful sleeper must show nervous light_doze sprite pose")

	camp_ui.camp_engine.assign_watch_role("PROTAGONIST", CampState.ROLE_PAIRED_WATCH)
	camp_ui.camp_engine.assign_watch_role("COMPANION_A", CampState.ROLE_PAIRED_WATCH)
	camp_ui.refresh_ui()
	assert_eq(camp_ui.diorama_view.get_character_pose("COMPANION_A"), "pair_watch", "Paired watch must show pair_watch sprite pose")

	# Resolve Debrief via OWN_THE_CALL -> shifts header updates [1] [.] [.] and queue empties!
	camp_ui.trigger_debrief(CampEngine.DEBRIEF_OWN_THE_CALL)
	assert_eq(camp_ui._header_shifts_label.text, "SHIFTS: [1] [.] [.]")
	assert_eq(camp_ui.camp_engine.camp_state.pending_debriefs.size(), 0)

	# Coin Memory mints a Passphrase slip.
	var p_before := codebook.get_unused_passphrase_count()
	camp_ui.trigger_coin_memory(0)
	assert_eq(codebook.get_unused_passphrase_count(), p_before + 1)

	# Break camp emits camp_broken signal and hides scene.
	var broken: Array[Dictionary] = []
	camp_ui.camp_broken.connect(func(s: Dictionary) -> void: broken.append(s))
	camp_ui.finish_and_break_camp()
	assert_eq(broken.size(), 1)
	assert_false(camp_ui.visible)


func test_exploration_scene_blocks_camp_inside_alcove_and_wires_post_camp_handoff() -> void:
	var packed: PackedScene = load("res://src/scenes/exploration/exploration_scene.tscn")
	var scene: ExplorationScene = packed.instantiate()
	add_child_autofree(scene)

	# Open Factor's Alcove -> attempting to open Blackout Camp while in Alcove must be blocked!
	scene.open_shop_alcove()
	assert_true(scene.engine.state.patrols_paused_in_alcove)
	var blocked := scene.open_blackout_camp()
	assert_false(bool(blocked["ok"]))
	assert_eq(String(blocked["reason"]), "ALCOVE_BLOCKS_CAMP_AND_ROTATION")

	# Leave Alcove with a leaked camp coordinate intel -> open Camp -> Break Camp -> post-camp ambush armed!
	scene.engine.state.record_rumor_intel(SpeculatorShop.INTEL_HAGGLE_CAMP_LEAK, "THE_FACTOR")
	scene.shop_overlay.close_alcove()
	var opened := scene.open_blackout_camp()
	assert_true(bool(opened["ok"]))
	assert_true(scene.camp_overlay.visible)
	var summary := scene.camp_overlay.finish_and_break_camp()
	assert_true(bool(summary["ambush_armed"]))
	assert_true(bool(scene.engine.state.pending_combat_setup.get("is_zero_gaze_ambush", false)))
