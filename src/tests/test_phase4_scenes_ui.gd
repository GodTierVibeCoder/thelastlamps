extends GutTest
## Phase 4 Headless Scene Tests:
## Verifies ExplorationScene (480x270, LightOccluder2D walls, Doorway Scout modal, BLIND_TOUCH Roll Tray,
## zero scrollbars/sanity bars) and SpeculatorShopOverlay (480x270, Intel Discount toggle, d20 Haggle Roll Tray,
## [LOCKED - HAGGLE FAIL] stamp, [WAGER ACTIVE] stamp).


func _has_node_of_class(root: Node, target_class: String) -> bool:
	if root.is_class(target_class):
		return true
	for child in root.get_children():
		if _has_node_of_class(child, target_class):
			return true
	return false


func test_exploration_scene_meets_480x270_light_occluders_doorway_scout_and_blind_touch_roll_tray() -> void:
	var packed: PackedScene = load("res://src/scenes/exploration/exploration_scene.tscn")
	assert_not_null(packed)
	var scene: ExplorationScene = packed.instantiate()
	add_child_autofree(scene)

	assert_eq(scene.size, Vector2(480.0, 270.0), "ExplorationScene must target exact 480x270 viewport")
	assert_false(_has_node_of_class(scene, "ScrollContainer"), "ExplorationScene must have zero ScrollContainers")
	assert_false(_has_node_of_class(scene, "ProgressBar"), "ExplorationScene must have zero numeric Sanity/Nerve/Doubt bars")
	assert_false(_has_node_of_class(scene, "TextureProgressBar"))
	assert_gt(scene.map_view.get_occluder_count(), 0, "LDtk walls must generate real LightOccluder2D nodes")

	# Open Doorway Scout modal and breach into ROOM_02_EAST_SLUICE.
	var scout := scene.open_doorway_scout("DOOR_R1_TO_R2")
	assert_true(bool(scout["ok"]))
	assert_true(scene.doorway_modal.visible)
	assert_true(scene.door_listen_label.text.contains("[LISTEN]:"))
	assert_true(scene.door_peek_label.text.contains("[PEEK]:"))

	scene.pre_breach_lock_front = true
	scene.pre_breach_flash_sign = true
	var breach := scene.breach_scouted_door()
	assert_true(bool(breach["ok"]))
	assert_false(scene.doorway_modal.visible)
	assert_eq(scene.engine.state.current_room_id, "ROOM_02_EAST_SLUICE")
	assert_gt(scene.map_view.get_occluder_count(), 0, "LightOccluders must rebuild for Room 2")

	# Trigger BLIND_TOUCH scavenge on Room 2 container -> opens RollTrayOverlay live!
	var slv_before := scene.engine.state.salvage_count
	scene.trigger_scavenge(ExplorationEngine.SCAVENGE_BLIND_TOUCH, "CACHE_R2_SLUICE_SEAL")
	assert_true(scene.roll_tray_overlay.visible, "BLIND_TOUCH scavenging must open d20 Roll Tray Overlay")
	var roll_res := scene.roll_tray_overlay.commit_roll(16)
	assert_eq(String(roll_res["outcome"]), D20Resolver.OUTCOME_CLEAN_SUCCESS)
	assert_eq(scene.engine.state.salvage_count, slv_before + 2, "Resolving BLIND_TOUCH Roll Tray must award finite Salvage")


func test_speculator_shop_overlay_intel_discount_haggle_lock_and_wager_stamp() -> void:
	var packed: PackedScene = load("res://src/scenes/shop/speculator_shop_overlay.tscn")
	assert_not_null(packed)
	var overlay: SpeculatorShopOverlay = packed.instantiate()
	add_child_autofree(overlay)

	assert_eq(overlay.size, Vector2(480.0, 270.0), "SpeculatorShopOverlay must target exact 480x270 viewport")
	assert_false(_has_node_of_class(overlay, "ScrollContainer"))
	assert_false(_has_node_of_class(overlay, "ProgressBar"))
	assert_false(_has_node_of_class(overlay, "TextureProgressBar"))

	DataLoader.ensure_loaded()
	var exp_state := ExplorationState.new()
	exp_state.salvage_count = 3
	exp_state.add_party_unit(CombatUnit.create_party_member("PROTAGONIST", DataLoader.get_playable_lead("TESSA"), true))
	var shop := SpeculatorShop.new(DataLoader.store)
	var logger := EventLogger.new()
	var resolver := D20Resolver.new(616)

	overlay.open_alcove(shop, exp_state, resolver, logger)
	assert_true(overlay.visible)
	assert_true(exp_state.patrols_paused_in_alcove)

	# Toggle Intel Discount on CHIPPED_BONE_DIE (2 SLV -> 1 SLV) and buy!
	overlay.select_stock("CHIPPED_BONE_DIE")
	overlay.toggle_intel_discount("NEXT_TARGET_WARD")
	var buy_res := overlay.buy_selected()
	assert_true(bool(buy_res["ok"]))
	assert_eq(int(buy_res["salvage_paid"]), 1)
	assert_true(exp_state.has_sold_intel("NEXT_TARGET_WARD"))

	# Trigger d20 HAGGLE on LOCK_KEEPER_CANT -> commit HARD_FAIL (Nat 1) via RollTrayOverlay!
	overlay.select_stock("LOCK_KEEPER_CANT")
	overlay.open_haggle_for_selected()
	assert_true(overlay.roll_tray_overlay.visible)
	overlay.roll_tray_overlay.commit_roll(1)
	assert_true(shop.is_item_locked("LOCK_KEEPER_CANT"))

	var found_locked_stamp := false
	for btn in overlay._stock_buttons:
		if btn.visible and btn.text.contains("[LOCKED - HAGGLE FAIL]"):
			found_locked_stamp = true
	assert_true(found_locked_stamp, "HARD_FAIL haggle must stamp [LOCKED - HAGGLE FAIL] onto stock row")

	# Accept District Wager -> stamps [ WAGER ACTIVE ]!
	overlay.accept_displayed_wager()
	assert_eq(overlay._wager_btn.text, "[ WAGER ACTIVE ]")
	assert_true(overlay._wager_btn.disabled)
