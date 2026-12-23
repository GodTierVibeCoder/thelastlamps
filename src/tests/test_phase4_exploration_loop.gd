extends GutTest
## Phase 4 Headless Exploration Loop Tests:
## 6-room LDtk floor, Marching Watch roles, SPRINT/CREEP noise & patrol ticks,
## Doorway Scouting -> Turn 1 Pre-Locked Gaze & free Hand Sign, Sensory Scavenging (LAMP/PROBE/BLIND_TOUCH),
## Physical Breadcrumbs + off-screen Enemy Forgery -> 0-Gaze Ambush, and Anti-Automap hand sketches.


func _make_exploration(include_grist: bool = false) -> ExplorationEngine:
	DataLoader.ensure_loaded()
	var ldtk := LdtkMap.new()
	assert_true(ldtk.load_from_file("res://assets/maps/zone0_dry_sluices_floor.ldtk"))

	var st := ExplorationState.new()
	st.salvage_count = 2
	st.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	st.add_party_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	if include_grist:
		st.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_side_companion("GRIST"), false))
	else:
		st.add_party_unit(CombatUnit.create_party_member("COMPANION_B", DataLoader.get_playable_lead("CLARA"), false))

	st.add_item("WAXED_CHALK", 5)
	st.add_item("KNOTTED_TWINE", 4)
	st.add_item("IRON_FORGERY_PINS", 2)
	return ExplorationEngine.new(ldtk, st, DataLoader.store, EventLogger.new(), D20Resolver.new(404))


func test_six_room_ldtk_floor_loads_all_rooms_and_entities() -> void:
	var eng := _make_exploration()
	assert_eq(eng.map.get_room_ids().size(), 6, "Phase 4 LDtk floor must contain 6 connected rooms")
	assert_eq(eng.state.current_room_id, "ROOM_01_NORTH_GATE")
	assert_eq(eng.state.party_cell, Vector2i(2, 1))
	assert_eq(eng.state.patrols.size(), 5, "Floor should load all 5 roaming EnemyPatrol entities")
	var alcove := eng.map.find_entity_by_field("vendor_id", "THE_FACTOR")
	assert_eq(String(alcove.get("room_id", "")), "ROOM_03_FACTOR_ALCOVE")


func test_marching_watch_and_sprint_vs_creep_noise_and_patrol_ticks() -> void:
	var eng := _make_exploration()

	# Marching Watch role assignment swaps cleanly without duplicate holders.
	var assign := eng.assign_marching_watch(ExplorationState.WATCH_LISTENER, "COMPANION_A")
	assert_true(bool(assign["ok"]))
	assert_eq(String(eng.state.marching_watch[ExplorationState.WATCH_LISTENER]), "COMPANION_A")
	assert_eq(String(eng.state.marching_watch[ExplorationState.WATCH_REARGUARD]), "COMPANION_B")

	# CREEP step stays quiet (zero ripples on dry stone) and advances Sight-Sensitive Stalker patrol ticks.
	eng.set_pace(ExplorationState.PACE_CREEP)
	var creep_res := eng.move_step(Vector2i(0, 1))
	assert_true(bool(creep_res["moved"]))
	assert_eq(int(creep_res["tiles_moved"]), 1)
	assert_eq(creep_res["alerted_patrol_ids"].size(), 0, "Dry CREEP must not alert Listeners")
	assert_gt(creep_res["advanced_stalker_ids"].size(), 0, "CREEP must advance roaming Stalker patrol ticks")

	# SPRINT moves 2 tiles, raises exposure, emits noise ripple, and pre-alerts Listener in adjacent ROOM_02!
	eng.set_pace(ExplorationState.PACE_SPRINT)
	var exp_before := eng.state.room_exposure
	var sprint_res := eng.move_step(Vector2i(0, 1))
	assert_true(bool(sprint_res["moved"]))
	assert_eq(eng.state.room_exposure, exp_before + 1)
	assert_true(
		sprint_res["alerted_patrol_ids"].has("PATROL_R2_LISTENER"),
		"SPRINT noise ripple must pre-alert Bell-Ear Listener in adjacent connected room"
	)
	assert_gt(eng.state.noise_ripples.size(), 0)


func test_doorway_scouting_grants_raw_cues_turn1_pre_lock_gaze_and_free_hand_sign() -> void:
	var eng := _make_exploration()
	# Put Milos (ACOUSTIC_EAR) on LISTENER watch role.
	eng.assign_marching_watch(ExplorationState.WATCH_LISTENER, "COMPANION_A")

	var scout := eng.scout_doorway("DOOR_R1_TO_R2")
	assert_true(bool(scout["ok"]))
	assert_gt(scout["listen_cues"].size(), 0)
	assert_gt(scout["peek_cues"].size(), 0)
	assert_false(scout.has("enemy_count"), "Doorway scouting must provide raw sensory cues only, never numeric enemy counts")
	assert_true(bool(scout["acoustic_ear_confirmed"]), "Milos ACOUSTIC_EAR on LISTENER watch must confirm Bell-Ear beyond door")

	# Breach doorway with pre-locked Gaze + 1 free pre-combat Hand Sign (BLUFF_KEY).
	var breach := eng.breach_doorway(
		"DOOR_R1_TO_R2",
		{"PROTAGONIST": "STALKER_01", "COMPANION_A": "STALKER_02"},
		CommandChannel.make_bluff_key_sign("COMPANION_A")
	)
	assert_true(bool(breach["ok"]))
	assert_eq(eng.state.current_room_id, "ROOM_02_EAST_SLUICE")
	assert_true(bool(breach["was_scouted"]))

	# Apply pending Turn 1 combat handoff into a live CombatState!
	var cstate := CombatState.new()
	cstate.add_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	cstate.add_unit(CombatUnit.create_party_member("COMPANION_A", DataLoader.get_playable_lead("MILOS"), false))
	var slip := DataLoader.get_enemy_by_archetype_type(CombatUnit.ARCHETYPE_SIGHT_SENSITIVE)
	cstate.add_unit(CombatUnit.create_enemy("STALKER_01", slip))
	cstate.add_unit(CombatUnit.create_enemy("STALKER_02", slip))

	var handoff := eng.apply_pending_combat_setup(cstate)
	assert_true(bool(handoff["applied"]))
	assert_false(bool(handoff["is_zero_gaze_ambush"]))
	assert_eq(int(handoff["pre_locked_count"]), 2, "Doorway Scout breach must pre-lock Turn 1 Gaze")
	assert_true(bool(handoff["free_sign_applied"]), "Doorway Scout breach must grant 1 free pre-combat Hand Sign")
	assert_eq(cstate.gaze_graph.get_primary_target("PROTAGONIST"), "STALKER_01")
	assert_true(cstate.has_invert_bluff("COMPANION_A"), "Free pre-combat BLUFF_KEY sign must arm invert_next_shout")


func test_sensory_scavenging_modes_d20_blind_touch_and_finite_salvage() -> void:
	var eng := _make_exploration()
	var slv_start := eng.state.salvage_count

	# 1. BLIND_TOUCH Clean Success in Room 1 -> quiet finite Salvage (+2) + bonus item, zero noise/exposure!
	var exp_before := eng.state.room_exposure
	var bt_clean := eng.scavenge_node("CRATE_R1_LOCK_BOX", ExplorationEngine.SCAVENGE_BLIND_TOUCH, "PROTAGONIST", 16)
	assert_true(bool(bt_clean["ok"]))
	assert_true(bool(bt_clean["succeeded"]))
	assert_eq(int(bt_clean["salvage_gained"]), 2)
	assert_eq(eng.state.salvage_count, slv_start + 2)
	assert_eq(eng.state.room_exposure, exp_before, "Clean BLIND_TOUCH must have zero light/noise signature")

	# Finite Salvage: attempting to scavenge the same container twice is rejected.
	var repeat := eng.scavenge_node("CRATE_R1_LOCK_BOX", ExplorationEngine.SCAVENGE_LAMP_SWEEP)
	assert_false(bool(repeat["ok"]))
	assert_eq(String(repeat["reason"]), "ALREADY_SCAVENGED")

	# 2. Move to Room 2 and test PROBE_AND_TAP (alerts Listeners via clink noise ripple).
	eng.breach_doorway("DOOR_R1_TO_R2")
	var probe := eng.scavenge_node("CACHE_R2_SLUICE_SEAL", ExplorationEngine.SCAVENGE_PROBE_AND_TAP)
	assert_true(bool(probe["ok"]))
	assert_true(bool(probe["noise_emitted"]))
	assert_true(probe["alerted_patrol_ids"].has("PATROL_R2_LISTENER"))

	# 3. Move to Room 4 (via Room 1) and test BLIND_TOUCH HARD_FAIL springing trap!
	eng.breach_doorway("DOOR_R2_TO_R1")
	eng.breach_doorway("DOOR_R1_TO_R4")
	var protag := eng.state.get_party_unit("PROTAGONIST")
	var hp_before := protag.hp
	var bt_fail := eng.scavenge_node("SATCHEL_R4_COURIER", ExplorationEngine.SCAVENGE_BLIND_TOUCH, "PROTAGONIST", 2)
	assert_true(bool(bt_fail["ok"]))
	assert_true(bool(bt_fail["trap_sprung"]), "HARD_FAIL on BLIND_TOUCH must spring container trap")
	assert_eq(int(bt_fail["salvage_gained"]), 0)
	assert_lt(protag.hp, hp_before, "Sprung trap must deal HP damage to actor")


func test_physical_breadcrumbs_offscreen_forgery_iron_pin_immunity_and_zero_gaze_ambush() -> void:
	var eng := _make_exploration(false)

	# Place WAXED_CHALK at (2, 1) and IRON_FORGERY_PINS at (3, 1) in ROOM_01.
	var c1 := eng.place_breadcrumb(ExplorationEngine.BREADCRUMB_CHALK, Vector2i(1, 0))
	assert_true(bool(c1["ok"]))
	eng.move_step(Vector2i(1, 0))
	var c2 := eng.place_breadcrumb(ExplorationEngine.BREADCRUMB_PINS, Vector2i(1, 0))
	assert_true(bool(c2["ok"]))

	# Leave ROOM_01 -> off-screen enemies mutate breadcrumbs in ROOM_01!
	eng.breach_doorway("DOOR_R1_TO_R2")
	var mutated := eng.advance_offscreen_forgery()
	assert_eq(mutated.size(), 1, "Only WAXED_CHALK should be forged off-screen; IRON_FORGERY_PINS must be immune!")
	assert_eq(String(mutated[0]["item_id"]), ExplorationEngine.BREADCRUMB_CHALK)
	assert_eq(String(mutated[0]["anomaly_code"]), ExplorationEngine.ANOMALY_BACKWARDS_CHALK)
	assert_eq(mutated[0]["direction"], Vector2i(-1, 0), "Forged chalk arrow must be reversed")

	# Return to ROOM_01 and walk onto forged chalk cell (2, 1) -> triggers 0-Gaze Ambush!
	eng.breach_doorway("DOOR_R2_TO_R1")
	eng.state.party_cell = Vector2i(3, 1)
	var step := eng.move_step(Vector2i(-1, 0))
	assert_true(bool(step["triggered_zero_gaze_ambush"]), "Entering unspotted forged breadcrumb must trigger 0-Gaze Ambush")
	assert_true(bool(eng.state.pending_combat_setup.get("is_zero_gaze_ambush", false)))

	# Applying 0-Gaze Ambush clears all existing CombatState Gaze locks!
	var cstate := CombatState.new()
	var p := CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true)
	cstate.add_unit(p)
	cstate.gaze_graph.set_gaze(p, "STALKER_01")
	var handoff := eng.apply_pending_combat_setup(cstate)
	assert_true(bool(handoff["is_zero_gaze_ambush"]))
	assert_eq(cstate.gaze_graph.get_primary_target("PROTAGONIST"), "", "0-Gaze Ambush must wipe Turn 1 Gaze locks")


func test_grist_auto_sniffs_forged_chalk_and_anti_automap_sketch_reliability() -> void:
	var eng := _make_exploration(true) # Includes GRIST (DEAF_DUAL_GAZE)
	var c1 := eng.place_breadcrumb(ExplorationEngine.BREADCRUMB_CHALK, Vector2i(1, 0))
	eng.breach_doorway("DOOR_R1_TO_R2")
	eng.advance_offscreen_forgery()
	eng.breach_doorway("DOOR_R2_TO_R1")

	# Grist auto-sniffs forged chalk on inspection without needing a d20 roll!
	var inspect := eng.inspect_breadcrumb_d20(String(c1["breadcrumb"]["id"]))
	assert_true(bool(inspect["auto_sniffed"]))
	assert_true(bool(inspect["spotted_forgery"]))

	# Anti-automap: map starts empty until mapper explicitly pauses to sketch!
	assert_eq(eng.state.hand_drawn_map.size(), 0, "Anti-automap must never auto-populate rooms without sketching")
	var clean_sketch := eng.sketch_current_room("PROTAGONIST")
	assert_true(bool(clean_sketch["reliable"]))
	assert_eq(eng.state.hand_drawn_map.size(), 1)

	# Sketching while mapper has high Nerve flags unreliable notes!
	eng.state.psychology.on_acute_threat(["PROTAGONIST"] as Array[String], 30, true)
	var shaky_sketch := eng.sketch_current_room("PROTAGONIST")
	assert_false(bool(shaky_sketch["reliable"]), "High-Nerve mapper sketch must be marked unreliable")
