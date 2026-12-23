extends GutTest
## Vertical Slice Integration & Persistence GUT Tests:
## Verifies the complete Exploration <-> Combat <-> Camp <-> Shop <-> Avatar Boss <-> Apotheosis
## loop plus full-fidelity JSON SaveManager round-trip and LeadSelectScene [CONTINUE] restoration.

const TEST_SAVE_A := "user://gut_vertical_slice_a.json"
const TEST_SAVE_B := "user://gut_vertical_slice_b.json"


func after_each() -> void:
	SaveManager.delete_save(TEST_SAVE_A)
	SaveManager.delete_save(TEST_SAVE_B)


func _count_nodes_of_type(node: Node, type_name: String) -> int:
	var total := 1 if node.is_class(type_name) else 0
	for child in node.get_children():
		total += _count_nodes_of_type(child, type_name)
	return total


func test_seamless_exploration_combat_victory_and_finite_patrol_removal() -> void:
	var lead_scene := LeadSelectScene.new()
	lead_scene.save_path = TEST_SAVE_A
	add_child_autofree(lead_scene)

	lead_scene.select_lead("TESSA")
	var exp_scene := lead_scene.launch_dry_sluices()
	assert_not_null(exp_scene)
	assert_eq(exp_scene.engine.state.current_room_id, "ROOM_01_NORTH_GATE")
	assert_eq(exp_scene.engine.state.patrols.size(), 5)
	assert_eq(_count_nodes_of_type(exp_scene, "ScrollContainer"), 0, "Zero ScrollContainers across full ExplorationScene stack")
	assert_eq(_count_nodes_of_type(exp_scene, "ProgressBar"), 0, "Zero numeric Sanity/ProgressBars across full ExplorationScene stack")

	# Scout Doorway into Room 2 and breach with Pre-Locked Gaze + Free Hand Sign!
	exp_scene.open_doorway_scout("DOOR_R1_TO_R2")
	exp_scene.pre_breach_lock_front = true
	exp_scene.pre_breach_flash_sign = true
	var breach := exp_scene.breach_scouted_door()
	assert_true(bool(breach["ok"]))
	assert_eq(exp_scene.engine.state.current_room_id, "ROOM_02_EAST_SLUICE")

	# Engage Room 2 patrols -> live CombatScene mounts with Turn 1 Pre-Locked Gaze & FLEE button!
	var slv_before := exp_scene.engine.state.salvage_count
	var eng_res := exp_scene.engage_room_patrols()
	assert_true(bool(eng_res["ok"]))
	assert_true(exp_scene.combat_overlay.visible)
	assert_true(exp_scene.combat_overlay.live_encounter_mode)
	assert_true(exp_scene.combat_overlay.flee_btn.visible)
	assert_false(exp_scene.combat_overlay.reset_btn.visible)
	assert_gt(int(eng_res["meta"]["handoff"]["pre_locked_count"]), 0, "Scouted breach must pre-lock Turn 1 Gaze in live CombatScene")

	# Inflict damage on Tessa, burn HOLD shout ink, and topple all enemies to trigger Victory banner!
	var cs := exp_scene.combat_overlay.engine.state
	var tessa := cs.get_unit("TESSA")
	assert_not_null(tessa)
	tessa.hp = maxi(1, tessa.hp - 6)
	var hp_after_hit := tessa.hp
	cs.codebook.record_shout_exposure(CodebookLedger.SLOT_HOLD, 1, 2, 0)
	cs.codebook.record_shout_exposure(CodebookLedger.SLOT_HOLD, 1, 2, 0)
	assert_eq(String(cs.codebook.get_slot(CodebookLedger.SLOT_HOLD)["shout_ink"]), CodebookLedger.INK_BURNED_EAR)

	for enemy in cs.get_living_enemies():
		enemy.hp = 0
		enemy.is_alive = false
	exp_scene.combat_overlay.execute_command_turn(CommandChannel.make_total_silence())
	assert_true(exp_scene.combat_overlay.outcome_panel.visible, "Victory banner must appear when all enemies fall")
	assert_eq(exp_scene.combat_overlay.outcome_title_label.text, "ROOM CLEARED")

	# Confirm Victory -> returns to Exploration, permanently removes Room 2 patrol, keeps HP & burned ink, auto-saves!
	exp_scene.combat_overlay.confirm_encounter_outcome()
	assert_false(exp_scene.combat_overlay.visible)
	assert_eq(exp_scene.engine.state.patrols.size(), 4, "Defeated patrol must be permanently removed (finite encounters)")
	assert_eq(exp_scene.engine.get_room_patrols("ROOM_02_EAST_SLUICE").size(), 0)
	assert_eq(exp_scene.engine.state.get_party_unit("TESSA").hp, hp_after_hit, "Combat HP loss must persist in ExplorationState")
	assert_eq(String(exp_scene.codebook.get_slot(CodebookLedger.SLOT_HOLD)["shout_ink"]), CodebookLedger.INK_BURNED_EAR)
	assert_gt(exp_scene.engine.state.salvage_count, slv_before, "Clearing patrol must grant finite Salvage")
	assert_true(SaveManager.has_save(TEST_SAVE_A), "Winning a live combat must auto-save to disk")


func test_patrol_contact_zero_gaze_ambush_and_tactical_retreat() -> void:
	var exp_scene := ExplorationScene.new()
	exp_scene.save_path = TEST_SAVE_A
	add_child_autofree(exp_scene)

	# Move party adjacent to PATROL_R1_SLIP at (9, 6) -> automatic contact combat!
	exp_scene.engine.state.party_cell = Vector2i(7, 6)
	var exp_before := exp_scene.engine.state.room_exposure
	var move_res := exp_scene.move_party(Vector2i(1, 0))
	assert_true(move_res["contact_patrol_ids"].has("PATROL_R1_SLIP"))
	assert_true(exp_scene.combat_overlay.visible, "Stepping within contact range of a patrol must trigger live CombatScene")

	# Trigger Tactical Retreat -> +2 Exposure, patrol survives, party nudged away cleanly!
	exp_scene.combat_overlay.trigger_tactical_retreat()
	assert_false(exp_scene.combat_overlay.visible)
	assert_eq(exp_scene.engine.state.room_exposure, exp_before + 2, "Tactical Retreat must add +2 Room Exposure")
	assert_eq(exp_scene.engine.get_room_patrols("ROOM_01_NORTH_GATE").size(), 1, "Retreated patrol must remain alive")

	# Place Waxed Chalk -> leave -> off-screen forgery -> step back onto forged mark -> 0-Gaze Ambush!
	exp_scene.engine.state.party_cell = Vector2i(2, 1)
	exp_scene.engine.place_breadcrumb(ExplorationEngine.BREADCRUMB_CHALK, Vector2i(1, 0))
	exp_scene.engine.breach_doorway("DOOR_R1_TO_R2")
	var mutated := exp_scene.engine.advance_offscreen_forgery()
	assert_eq(mutated.size(), 1)
	exp_scene.engine.breach_doorway("DOOR_R2_TO_R1")
	exp_scene.engine.state.party_cell = Vector2i(3, 1)
	var amb_move := exp_scene.move_party(Vector2i(-1, 0))
	assert_true(bool(amb_move["triggered_zero_gaze_ambush"]))
	assert_true(exp_scene.combat_overlay.visible, "Stepping on forged breadcrumb must launch live 0-Gaze Ambush combat")
	var amb_cs := exp_scene.combat_overlay.engine.state
	assert_eq(amb_cs.gaze_graph.get_primary_target(amb_cs.protagonist_id), "", "0-Gaze Ambush must wipe Turn 1 Gaze locks")


func test_save_manager_full_fidelity_round_trip_and_lead_select_continue() -> void:
	DataLoader.ensure_loaded()
	var lead_scene := LeadSelectScene.new()
	lead_scene.save_path = TEST_SAVE_B
	add_child_autofree(lead_scene)
	assert_false(lead_scene.refresh_continue_button(TEST_SAVE_B), "Continue button must start disabled with no save file")

	# Start a Joram Dredge run and mutate every persistent system!
	lead_scene.select_lead("JORAM")
	var exp_scene := lead_scene.launch_dry_sluices()
	var camp := exp_scene.active_campaign
	var est := exp_scene.engine.state

	# Recruit Grist, mutate HP, Nerve, Doubt, Binding Promise
	camp.recruit_companion("GRIST")
	est.add_party_unit(camp.party_units["GRIST"])
	est.get_party_unit("JORAM").hp = 21
	var grist_psych := est.psychology.get_profile("GRIST")
	grist_psych.apply_nerve_delta(45, "ACUTE_THREAT")
	grist_psych.apply_doubt_delta(55, "TEST_DOUBT")
	grist_psych.add_binding_promise(CompanionPsychology.PROMISE_NO_BLIND_SHOUT_WITHOUT_SIGN, 3, 10)
	est.psychology.sync_all_to_units(est.party_units)

	# Mutate Codebook (burned ink, fog, consumed passphrase)
	exp_scene.codebook.record_shout_exposure(CodebookLedger.SLOT_BREAK, 1, 2, 0)
	exp_scene.codebook.record_shout_exposure(CodebookLedger.SLOT_BREAK, 1, 2, 0)
	exp_scene.codebook.add_fog_for_unit(CodebookLedger.SLOT_SHIFT, "GRIST")
	exp_scene.codebook.consume_passphrase("TEST_VERIFY")
	var unused_passes_before := exp_scene.codebook.get_unused_passphrase_count()

	# Mutate Exploration (remove 2 patrols, scavenge crate, place chalk, sketch room, salvage)
	est.patrols.resize(3)
	est.scavenged_nodes["CRATE_R1_LOCK_BOX"] = true
	est.add_item("WAXED_CHALK", 2)
	var crumb_res := exp_scene.engine.place_breadcrumb(ExplorationEngine.BREADCRUMB_CHALK, Vector2i(0, 1))
	assert_true(bool(crumb_res["ok"]))
	exp_scene.engine.sketch_current_room("JORAM")
	est.salvage_count = 7
	est.room_exposure = 3

	# Mutate Shop & Campaign (escalate tier, lock item, accept wager, learn name, claim anchor)
	exp_scene.shop.escalate_tier()
	exp_scene.shop.locked_item_ids.append("CHIPPED_BONE_DIE")
	var wag_res := exp_scene.shop.accept_wager("WAGER_CANALS_NO_ROTATE")
	assert_true(bool(wag_res["ok"]))
	camp.learn_mortal_name("THE_PARHELION")
	camp.on_avatar_defeated("THE_PARHELION", false)
	var expected_tier := exp_scene.shop.current_tier

	var save_res := exp_scene.save_current_run(TEST_SAVE_B)
	assert_true(bool(save_res["ok"]))

	# Return to Title -> Continue button must enable and show JORAM!
	exp_scene.return_to_title_requested.emit()
	assert_true(lead_scene.refresh_continue_button(TEST_SAVE_B))
	assert_false(lead_scene._continue_btn.disabled)
	assert_true(lead_scene._continue_btn.text.contains("JORAM"))

	# Continue Saved Run -> verify exact 1:1 restoration across every system!
	var resumed := lead_scene.continue_saved_run(TEST_SAVE_B)
	assert_not_null(resumed)
	assert_eq(resumed.active_campaign.lead_id, "JORAM")
	assert_eq(resumed.engine.state.get_party_unit("JORAM").hp, 21)
	assert_eq(resumed.engine.state.salvage_count, 7)
	assert_eq(resumed.engine.state.room_exposure, 3)
	assert_eq(resumed.engine.state.patrols.size(), 3, "Cleared patrols must NEVER respawn after loading a save")
	assert_true(resumed.engine.state.scavenged_nodes.has("CRATE_R1_LOCK_BOX"))
	assert_eq(resumed.engine.state.breadcrumbs.size(), 1)
	assert_eq(resumed.engine.state.hand_drawn_map.size(), 1)
	assert_eq(resumed.engine.state.psychology.get_profile("GRIST").nerve_hidden, grist_psych.nerve_hidden)
	assert_eq(resumed.engine.state.psychology.get_profile("GRIST").doubt_hidden, grist_psych.doubt_hidden)
	assert_eq(resumed.engine.state.psychology.get_profile("GRIST").binding_promises.size(), 1)
	assert_eq(String(resumed.codebook.get_slot(CodebookLedger.SLOT_BREAK)["shout_ink"]), CodebookLedger.INK_BURNED_EAR)
	assert_true(resumed.codebook.is_foggy_for_unit(CodebookLedger.SLOT_SHIFT, "GRIST"))
	assert_eq(resumed.codebook.get_unused_passphrase_count(), unused_passes_before)
	assert_eq(resumed.shop.current_tier, expected_tier)
	assert_true(resumed.shop.is_item_locked("CHIPPED_BONE_DIE"))
	assert_eq(String(resumed.shop.active_wager.get("wager_id", "")), "WAGER_CANALS_NO_ROTATE")
	assert_true(resumed.active_campaign.knows_mortal_name("THE_PARHELION"))
	assert_eq(resumed.active_campaign.get_anchor_weight(), 2)


func test_avatar_anchor_choice_and_apotheosis_overlay_endings() -> void:
	DataLoader.ensure_loaded()
	var exp_scene := ExplorationScene.new()
	exp_scene.save_path = TEST_SAVE_A
	add_child_autofree(exp_scene)

	var camp := CampaignState.new(DataLoader.store, EventLog.logger)
	camp.start_new_run("JORAM", "CLARA")
	exp_scene.setup_campaign_session(camp)
	# Clear starting room patrol so engage_btn reflects Avatar/Assize readiness
	exp_scene.engine.state.patrols.clear()
	exp_scene.refresh_all()

	# Challenge Rival Avatar live from ExplorationScene -> topple -> verify Claim vs Shatter buttons!
	var boss_res := exp_scene.challenge_next_avatar("THE_PARHELION")
	assert_true(bool(boss_res["ok"]))
	assert_true(exp_scene.combat_overlay.visible)
	for enemy in exp_scene.combat_overlay.engine.state.get_living_enemies():
		enemy.hp = 0
		enemy.is_alive = false
	exp_scene.combat_overlay.execute_command_turn(CommandChannel.make_total_silence())
	assert_true(exp_scene.combat_overlay.outcome_panel.visible)
	assert_eq(exp_scene.combat_overlay.outcome_btn_primary.text, "[ CLAIM ANCHOR ]")
	assert_true(exp_scene.combat_overlay.outcome_btn_secondary.visible)
	assert_eq(exp_scene.combat_overlay.outcome_btn_secondary.text, "[ SHATTER ANCHOR ]")

	# Claim Parhelion's Anchor -> Joram now reaches Weight 2 (1 natural + 1 claimed)!
	exp_scene.combat_overlay.confirm_encounter_outcome(false)
	assert_eq(camp.get_anchor_weight(), 2)
	assert_eq(exp_scene.engage_btn.text, "ASSIZE", "Once Weight >= 2 and room cleared, engage button switches to ASSIZE")

	# Open Glass Belfry Apotheosis Overlay -> verify 480x270 zero-scroll zero-bar constraints!
	exp_scene.open_apotheosis_crucible()
	var apo := exp_scene.apotheosis_overlay
	assert_true(apo.visible)
	assert_eq(apo.size, Vector2(480.0, 270.0))
	assert_eq(_count_nodes_of_type(apo, "ScrollContainer"), 0)
	assert_eq(_count_nodes_of_type(apo, "ProgressBar"), 0)

	# Burn TOOL slot so we verify d20 bypass on a burned Altar Pillar alongside clean pillars!
	exp_scene.codebook.record_shout_exposure(CodebookLedger.SLOT_TOOL, 1, 2, 0)
	exp_scene.codebook.record_shout_exposure(CodebookLedger.SLOT_TOOL, 1, 2, 0)
	assert_true(bool(apo.overwrite_pillar(CodebookLedger.SLOT_HOLD)["ok"]))
	assert_true(bool(apo.overwrite_pillar(CodebookLedger.SLOT_BREAK)["ok"]))
	assert_true(bool(apo.overwrite_pillar(CodebookLedger.SLOT_SHIFT)["ok"]))
	assert_false(bool(apo.overwrite_pillar(CodebookLedger.SLOT_TOOL, 3)["ok"]), "Low roll on burned pillar must auto-counter")
	assert_true(bool(apo.overwrite_pillar(CodebookLedger.SLOT_TOOL, 17)["ok"]), "Passing d20 bypass must seal burned pillar")

	# Joram Fifth Throne: burn all passphrases + allies turned away -> triggers Epilogue Card!
	apo.burn_all_passphrases()
	apo.set_allies_gaze_witnessing(false)
	var tare_res := apo.trigger_fifth_throne(20)
	assert_true(bool(tare_res["ok"]))
	assert_eq(String(tare_res["ending_id"]), ApotheosisEngine.ENDING_FIFTH_THRONE)
	assert_true(apo._epilogue_view.visible)
	assert_eq(apo._ep_title_lbl.text, "THE FIFTH THRONE: THE TARE")

	# Verify Quiet Abort ending path with 2 shattered anchors
	camp.on_avatar_defeated("THE_CAST_TONGUE", true)
	camp.on_avatar_defeated("THE_RED_INDENTURE", true)
	apo.open_crucible(camp, exp_scene.codebook, exp_scene.engine.state)
	var abort_res := apo.trigger_quiet_abort()
	assert_true(bool(abort_res["ok"]))
	assert_eq(String(abort_res["ending_id"]), ApotheosisEngine.ENDING_QUIET_ABORT)
	assert_eq(apo._ep_title_lbl.text, "THE QUIET ABORT")
