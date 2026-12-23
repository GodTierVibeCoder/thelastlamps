extends GutTest
## Phase 6 GUT Tests — Canonical Tampion Campaign Openings, NPC OpSec Encounters,
## Rumor-Graph Leaks, Side Companion Recruitment, Fallout Stock, & All 3 Apotheosis Endings.

var game_data: GameData


func before_each() -> void:
	game_data = GameData.new()
	assert_true(game_data.load_all(), "All 9 Tampion data tables must load cleanly.")


func test_all_nine_data_tables_validate_cross_references_with_zero_errors() -> void:
	var issues := game_data.validate_cross_references()
	assert_eq(issues.size(), 0, "Zero cross-reference issues expected across all Phase 6 JSON tables: %s" % str(issues))
	assert_eq(game_data.get_all_district_ids().size(), 5, "All 5 canonical Tampion districts must be loaded.")
	assert_eq(game_data.get_all_playable_lead_ids().size(), 5, "All 5 Playable Leads must be loaded.")
	assert_eq(game_data.get_all_side_companion_ids().size(), 6, "All 6 Side Companions must be loaded.")
	assert_eq(game_data.get_all_rival_avatar_ids().size(), 4, "All 4 Rival Avatars must be loaded.")
	assert_gte(game_data.get_all_npc_encounter_ids().size(), 5, "All canonical NPC OpSec encounters must be loaded.")


func test_five_canonical_openings_clara_true_name_joram_anchor_and_ferdy_drop() -> void:
	for lid in ["TESSA", "MILOS", "CLARA", "BETTINA", "JORAM"]:
		var camp := CampaignState.new(game_data, EventLogger.new())
		assert_true(camp.start_new_run(lid), "Lead %s opening should initialize cleanly." % lid)
		assert_eq(camp.party_order.size(), 2, "Opening starts with Lead + canonical tutorial partner.")
		assert_false(String(camp.opening_data.get("opening_title", "")).is_empty(), "Opening title must load from districts.json.")

	var clara_camp := CampaignState.new(game_data, EventLogger.new())
	clara_camp.start_new_run("CLARA")
	assert_true(clara_camp.knows_mortal_name("THE_RED_INDENTURE"), "Clara must start knowing Ottilie Raddle's Mortal True Name.")
	assert_eq(clara_camp.codebook.get_unused_passphrase_count(), 4, "Clara starts with 4 Passphrase Slips.")

	var joram_camp := CampaignState.new(game_data, EventLogger.new())
	joram_camp.start_new_run("JORAM")
	assert_eq(joram_camp.get_anchor_weight(), 1, "Joram starts with 1 natural Ritual Anchor Weight.")
	assert_gt(joram_camp.psychology.get_profile("BETTINA").doubt_hidden, 10, "Joram's Void-Seam static raises initial ally Doubt.")

	# Ferdy special drop on Cast-Tongue defeat + fallen unrecruited lead Fallout Stock
	var ferdy_camp := CampaignState.new(game_data, EventLogger.new())
	ferdy_camp.start_new_run("TESSA", "FERDY")
	var def_res := ferdy_camp.on_avatar_defeated("THE_CAST_TONGUE", false)
	assert_eq(def_res["special_drop_item"], "STAMPED_BRASS_AUDIT_FORK", "Defeating Cast-Tongue with Ferdy must drop Stamped Brass Audit-Fork.")
	assert_eq(def_res["shop_tier"], 2, "Defeating 1 Avatar must escalate The Factor to Tier 2.")

	var fall := ferdy_camp.record_fallen_unrecruited_lead("JORAM")
	assert_true(bool(fall["ok"]), "Unrecruited lead death must register into Fallout Stock.")
	assert_has(ferdy_camp.shop.fallout_stock_ids, "JORAM")
	assert_eq(String(fall.get("item_id", "")), "LEAD_LINED_DREDGE_HOOK")


func test_npc_opsec_encounters_street_name_vs_loose_lips_vs_clara_d20_lie_and_recruits() -> void:
	var camp := CampaignState.new(game_data, EventLogger.new())
	camp.start_new_run("CLARA", "BETTINA")
	var npc := NpcOpsecEngine.new(game_data, D20Resolver.new(612), camp.event_logger)

	# 1. Clean Street-Name response leaks zero intel
	var clean := npc.resolve_choice("NPC_SLUICE_SCAVENGER", "USE_STREET_NAME_DEFLECT", camp)
	assert_true(bool(clean["ok"]))
	assert_eq(camp.floor_knowledge["leaked_names"].size(), 0)
	assert_eq(camp.sold_intel_flags.size(), 0)

	# 2. d20 OpSec Lie uses Clara's +3 opsec_lie bonus to extract Nikodem Gudgeon's Mortal True Name!
	var req := npc.build_choice_d20_request("NPC_SLUICE_SCAVENGER", "DECEIVE_OPSEC_D20", camp)
	var has_clara_mod := false
	for m in req["modifiers"]:
		if String(m["source"]) == "CLARA_OPSEC_LIE" and int(m["value"]) == 3:
			has_clara_mod = true
	assert_true(has_clara_mod, "Clara's +3 opsec_lie modifier must be wired into NPC d20 Social Checks.")
	var lie_res := npc.resolve_choice("NPC_SLUICE_SCAVENGER", "DECEIVE_OPSEC_D20", camp, 11) # 11 + 3 = 14 >= DC 13!
	assert_eq(lie_res["d20_result"]["outcome"], D20Resolver.OUTCOME_CLEAN_SUCCESS)
	assert_true(camp.knows_mortal_name("THE_CAST_TONGUE"), "Clean d20 OpSec Lie must reveal The Cast-Tongue's Mortal True Name.")

	# 3. Loose-Lips trade leaks Protagonist's true name & camp coordinates to rumor graph
	var leak_res := npc.resolve_choice("NPC_SLUICE_SCAVENGER", "LOOSE_LIPS_TRADE", camp)
	assert_true(bool(leak_res["ok"]))
	assert_has(camp.floor_knowledge["leaked_names"], "Clara Wicket", "Loose-Lips choice must leak Lead's real name.")
	assert_has(camp.sold_intel_flags, "RIVAL_CAMP_COORDINATES", "Loose-Lips choice must write camp leak into rumor graph.")

	# 4. Recruit Grist cleanly and Oma Gresk via d20 Belfry Lie
	var grist_res := npc.resolve_choice("RECRUIT_GRIST_SLUICES", "SHARE_DRY_RATIONS", camp)
	assert_eq(grist_res["applied_effects"]["recruited_companion_id"], "GRIST")
	var oma_res := npc.resolve_choice("RECRUIT_OMA_CISTERNS", "OMA_BELFRY_LIE_D20", camp, 12)
	assert_eq(oma_res["applied_effects"]["recruited_companion_id"], "OMA")
	assert_has(camp.recruited_side_companion_ids, "OMA")


func test_apotheosis_ritual_standard_ascension_fifth_throne_and_quiet_abort() -> void:
	# Path 1: Standard Ascension (Tessa) — Pillars (including burned bypass) + Weight + Ally Gaze Witnesses
	var camp1 := CampaignState.new(game_data, EventLogger.new())
	camp1.start_new_run("TESSA", "CLARA")
	camp1.on_avatar_defeated("THE_CAST_TONGUE", false)
	camp1.on_avatar_defeated("THE_RED_INDENTURE", false)
	var apo1 := ApotheosisEngine.new(game_data, D20Resolver.new(701), camp1.event_logger)
	assert_eq(apo1.compute_naming_turn_dc(camp1), 22, "Base DC 18 + 2x2 surviving Avatars = DC 22.")

	# Burn HOLD slot to verify d20 bypass requirement on burned Altar Pillar
	camp1.codebook.slots[CodebookLedger.SLOT_HOLD]["shout_ink"] = CodebookLedger.INK_BURNED_EAR
	var failed_pillar := apo1.overwrite_altar_pillar(CodebookLedger.SLOT_HOLD, camp1.codebook, "TESSA", 5)
	assert_false(bool(failed_pillar["ok"]), "Burned Altar Pillar must auto-counter on failed d20 bypass.")
	var bypassed_pillar := apo1.overwrite_altar_pillar(CodebookLedger.SLOT_HOLD, camp1.codebook, "TESSA", 15)
	assert_true(bool(bypassed_pillar["ok"]), "Successful d20 bypass must overwrite burned Altar Pillar.")
	for s in [CodebookLedger.SLOT_BREAK, CodebookLedger.SLOT_SHIFT, CodebookLedger.SLOT_TOOL]:
		assert_true(bool(apo1.overwrite_altar_pillar(s, camp1.codebook, "TESSA")["ok"]))

	var cs1 := camp1.build_avatar_combat_state("THE_PARHELION")
	# Missing witness Gaze fails Standard Ascension
	var no_witness := apo1.attempt_standard_ascension(camp1, cs1, true, 20)
	assert_eq(no_witness["reason"], "MISSING_ALLY_WITNESS_GAZE")
	# All living companions lock Gaze onto TESSA -> Standard Ascension succeeds!
	cs1.gaze_graph.set_gaze(cs1.get_unit("MILOS"), "TESSA")
	cs1.gaze_graph.set_gaze(cs1.get_unit("CLARA"), "TESSA")
	var asc := apo1.attempt_standard_ascension(camp1, cs1, true, 19) # 19 + 4 (2 witnesses) = 23 >= DC 22
	assert_true(bool(asc["ok"]), "Standard Ascension should succeed with Weight, 4 Pillars, and Living Witnesses.")
	assert_eq(asc["ending_id"], ApotheosisEngine.ENDING_STANDARD)

	# Path 2: Fifth Throne — The Tare (Joram Inversion!)
	var camp2 := CampaignState.new(game_data, EventLogger.new())
	camp2.start_new_run("JORAM")
	camp2.on_avatar_defeated("THE_OVERGRAFT", false) # 1 natural + 1 claimed = Weight 2!
	var apo2 := ApotheosisEngine.new(game_data, D20Resolver.new(702), camp2.event_logger)
	for s in CodebookLedger.TACTICAL_SLOTS:
		apo2.overwrite_altar_pillar(s, camp2.codebook, "JORAM")
	var cs2 := camp2.build_avatar_combat_state("THE_PARHELION")
	# Rejects while Passphrases remain
	assert_eq(apo2.attempt_fifth_throne_the_tare(camp2, cs2, 20)["reason"], "PASSPHRASES_NOT_BURNED")
	while cs2.codebook.get_unused_passphrase_count() > 0:
		cs2.codebook.consume_passphrase("JORAM")
	# Rejects while ally is watching Joram
	cs2.gaze_graph.set_gaze(cs2.get_unit("BETTINA"), "JORAM")
	assert_eq(apo2.attempt_fifth_throne_the_tare(camp2, cs2, 20)["reason"], "MUST_BE_COMPLETELY_UNWITNESSED")
	# Bettina turns away (0 Gaze on Joram), 0 Passphrases, 0 Mimic samples -> Fifth Throne succeeds!
	cs2.gaze_graph.drop_gaze("BETTINA")
	var tare := apo2.attempt_fifth_throne_the_tare(camp2, cs2, 20)
	assert_true(bool(tare["ok"]), "Joram Fifth Throne inversion should succeed when completely unwitnessed & unindexed.")
	assert_eq(tare["ending_id"], ApotheosisEngine.ENDING_FIFTH_THRONE)

	# Path 3: The Quiet Abort (shatter >= 2 outer Anchors)
	var camp3 := CampaignState.new(game_data, EventLogger.new())
	camp3.start_new_run("BETTINA")
	camp3.on_avatar_defeated("THE_CAST_TONGUE", true)
	camp3.on_avatar_defeated("THE_OVERGRAFT", true)
	var apo3 := ApotheosisEngine.new(game_data, D20Resolver.new(703), camp3.event_logger)
	var abort := apo3.attempt_quiet_abort(camp3)
	assert_true(bool(abort["ok"]), "Quiet Abort must unlock after shattering >= 2 outer Ritual Anchors.")
	assert_eq(abort["ending_id"], ApotheosisEngine.ENDING_QUIET_ABORT)
